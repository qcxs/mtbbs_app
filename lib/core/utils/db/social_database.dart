import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mtbbs/core/app/runtime/app_paths.dart';
import 'package:mtbbs/core/utils/db/social_policy.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:path/path.dart' as p;
import 'package:sembast/sembast_io.dart';

/// 本地资料库数据库健康状态
enum SocialDbHealth {
  /// 尚未打开
  unknown,

  /// 可正常读写
  ready,

  /// 文件级损坏：整体禁用，等待用户清空重建
  corrupted,
}

/// 本地资料库独立数据库（`social.sembast`）
///
/// 与主库 [DatabaseHelper] 隔离：里面全是**可重建的派生数据**（服务端才是真相），
/// 损坏或清空都不影响登录态、设置与历史。
///
/// - `meta`：schema 版本
/// - `entity`：用户实体（`{host}|{uid}`）
/// - `edge`：用户关系（`{host}|{viewer}|{type}|{uid}`）
/// - `favorite`：收藏帖子（`{host}|{viewer}|{tid}`）
/// - `sync`：每个列表的同步游标（`{host}|{viewer}|{type}`）
///
/// 所有公开方法自行吞掉异常：失败只记日志并返回空值，不向 UI 抛异常。
class SocialDatabase {
  SocialDatabase._();
  static final SocialDatabase instance = SocialDatabase._();

  static final _metaStore = stringMapStoreFactory.store('meta');
  static final _entityStore = stringMapStoreFactory.store('entity');
  static final _edgeStore = stringMapStoreFactory.store('edge');
  static final _favoriteStore = stringMapStoreFactory.store('favorite');
  static final _threadStore = stringMapStoreFactory.store('thread');
  static final _syncStore = stringMapStoreFactory.store('sync');

  /// 全局健康状态（App 壳层监听以提示一次）
  final ValueNotifier<SocialDbHealth> health = ValueNotifier(
    SocialDbHealth.unknown,
  );

  Database? _db;
  Future<void>? _opening;

  bool get isReady => _db != null;
  bool get isCorrupted => health.value == SocialDbHealth.corrupted;

  /// 数据库文件路径
  Future<String> get path => AppPaths.socialDatabasePath;

  // ==================== 打开 / 关闭 ====================

  /// 确保数据库可用；失败（含已损坏）返回 false
  Future<bool> ensureReady() async {
    if (isCorrupted) return false;
    if (_db != null) return true;
    final pending = _opening;
    if (pending != null) {
      await pending;
      return _db != null;
    }
    final future = _open();
    _opening = future;
    try {
      await future;
    } finally {
      _opening = null;
    }
    return _db != null;
  }

  Future<void> _open() async {
    try {
      final dbPath = await AppPaths.socialDatabasePath;
      final dir = Directory(p.dirname(dbPath));
      if (!await dir.exists()) await dir.create(recursive: true);
      final db = await databaseFactoryIo.openDatabase(dbPath);
      final schema = await _metaStore.record('schema').get(db);
      if (schema == null) {
        await _metaStore.record('schema').put(db, {
          'version': 1,
          'createdAt': DateTime.now().millisecondsSinceEpoch,
        });
      }
      _db = db;
      health.value = SocialDbHealth.ready;
      AppLogger.i('SOCIAL', 'opened: $dbPath');
    } catch (e) {
      health.value = SocialDbHealth.corrupted;
      AppLogger.e('SOCIAL', '打开本地资料库失败: $e');
    }
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null) {
      try {
        await db.close();
      } catch (_) {}
    }
  }

  // ==================== 同步状态 ====================

  Future<Map<String, dynamic>?> readSync(String key) async {
    if (!await ensureReady()) return null;
    try {
      return await _syncStore.record(key).get(_db!);
    } catch (e) {
      AppLogger.w('SOCIAL', '读同步状态失败($key): $e');
      return null;
    }
  }

  Future<void> writeSync(String key, Map<String, Object?> value) async {
    if (!await ensureReady()) return;
    try {
      await _syncStore.record(key).put(_db!, value);
    } catch (e) {
      AppLogger.w('SOCIAL', '写同步状态失败($key): $e');
    }
  }

  // ==================== 写入 ====================

  /// 写入一页用户列表（关注 / 粉丝 / 好友）。
  ///
  /// 实体按 uid 合并（非空字段覆盖），关系按 `(viewer,type,uid)` 幂等 upsert。
  /// 返回**新增的关系条数**（已存在的不计），供增量追平判断"本页是否 0 新增"。
  Future<int> writeUserPage({
    required String host,
    required String viewer,
    required SocialListType type,
    required List<SocialEntity> entities,
    required List<SocialEdge> edges,
  }) async {
    if (!await ensureReady()) return 0;
    var added = 0;
    try {
      await _db!.transaction((txn) async {
        for (final entity in entities) {
          final key = socialEntityKey(host, entity.uid);
          final raw = await _entityStore.record(key).get(txn);
          final prev = raw == null ? null : SocialEntity.fromMap(raw);
          final merged = prev == null ? entity : prev.merge(entity);
          await _entityStore.record(key).put(txn, merged.toMap());
        }
        for (final edge in edges) {
          final key = socialEdgeKey(host, viewer, type, edge.target);
          final raw = await _edgeStore.record(key).get(txn);
          if (raw == null) added++;
          final map = edge.toMap();
          if (raw != null) {
            map['firstSeenAt'] =
                (raw['firstSeenAt'] as num?)?.toInt() ?? edge.firstSeenAt;
          }
          await _edgeStore.record(key).put(txn, map);
        }
      });
    } catch (e) {
      AppLogger.w('SOCIAL', '写入用户列表失败: $e');
      return 0;
    }
    return added;
  }

  /// 写入一页收藏。返回新增条数（供增量追平判断）。
  Future<int> writeFavoritePage({
    required String host,
    required String viewer,
    required List<SocialFavorite> favorites,
  }) async {
    if (!await ensureReady()) return 0;
    var added = 0;
    try {
      await _db!.transaction((txn) async {
        for (final fav in favorites) {
          final key = socialFavoriteKey(host, viewer, fav.tid);
          final raw = await _favoriteStore.record(key).get(txn);
          if (raw == null) added++;
          final prev = raw == null ? null : SocialFavorite.fromMap(raw);
          final merged = prev?.merge(fav) ?? fav;
          await _favoriteStore.record(key).put(txn, merged.toMap());
        }
      });
    } catch (e) {
      AppLogger.w('SOCIAL', '写入收藏失败: $e');
      return 0;
    }
    return added;
  }

  /// 写入一页「我的帖子 / 最近回复」。返回新增条数。
  Future<int> writeThreadPage({
    required String host,
    required String viewer,
    required List<SocialThread> threads,
  }) async {
    if (!await ensureReady()) return 0;
    var added = 0;
    try {
      await _db!.transaction((txn) async {
        for (final thread in threads) {
          final key = socialThreadKey(host, viewer, thread.list, thread.tid);
          final raw = await _threadStore.record(key).get(txn);
          if (raw == null) added++;
          final prev = raw == null ? null : SocialThread.fromMap(raw);
          final merged = prev?.merge(thread) ?? thread;
          await _threadStore.record(key).put(txn, merged.toMap());
        }
      });
    } catch (e) {
      AppLogger.w('SOCIAL', '写入帖子列表失败: $e');
      return 0;
    }
    return added;
  }

  /// 删除单条关系（用户在页面上取关 / 移除好友后调用）。
  ///
  /// 页面操作是**权威动作**，本地快照必须跟着撤销，否则徽章会与页面状态矛盾。
  Future<bool> removeEdge({
    required String host,
    required String viewer,
    required SocialListType type,
    required String target,
  }) async {
    if (!await ensureReady()) return false;
    try {
      final key = socialEdgeKey(host, viewer, type, target);
      await _edgeStore.record(key).delete(_db!);
      return true;
    } catch (e) {
      AppLogger.w('SOCIAL', '删除关系失败: $e');
      return false;
    }
  }

  /// 把一批帖子标记为「已关闭」（**正向标记**：只把 false 改 true，不反向清除）。
  ///
  /// 收藏页模板不输出主题状态（实测），状态只能来自帖子列表的标题徽标；
  /// 列表页 / 后台同步看到关闭徽标时顺带调用。只更新**已存在**的记录：
  /// - 收藏记录（`favorite` 表）；
  /// - 「我的帖子 / 最近回复」记录（`thread` 表，两个列表各查一次）。
  ///
  /// 不做反向清除：搜索结果页等模板不带状态字段，不能用"没看到关闭徽标"
  /// 推断"已重新开放"，否则会把已知关闭的条目误清掉。
  /// 返回真正改动的记录条数。
  Future<int> markClosedTids({
    required String host,
    required String viewer,
    required Iterable<String> tids,
  }) async {
    final ids = tids.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    if (ids.isEmpty || !await ensureReady()) return 0;
    var changed = 0;
    try {
      await _db!.transaction((txn) async {
        for (final tid in ids) {
          final favKey = socialFavoriteKey(host, viewer, tid);
          final fav = await _favoriteStore.record(favKey).get(txn);
          if (fav != null && fav['closed'] != true) {
            fav['closed'] = true;
            await _favoriteStore.record(favKey).put(txn, fav);
            changed++;
          }
          for (final list in const [
            SocialListType.myThread,
            SocialListType.myReply,
          ]) {
            final key = socialThreadKey(host, viewer, list, tid);
            final raw = await _threadStore.record(key).get(txn);
            if (raw != null && raw['closed'] != true) {
              raw['closed'] = true;
              await _threadStore.record(key).put(txn, raw);
              changed++;
            }
          }
        }
      });
    } catch (e) {
      AppLogger.w('SOCIAL', '写入帖子关闭状态失败: $e');
      return 0;
    }
    return changed;
  }

  // ==================== 失效清理 ====================

  /// 删除本轮没见到的旧关注/粉丝/好友关系，返回删除条数。
  ///
  /// 只删除 `lastSeenAt < runStartedAt` 的记录：同步期间用户手动浏览写入的
  /// 新记录不会被误删。
  Future<int> pruneUserEdges({
    required String host,
    required String viewer,
    required SocialListType type,
    required int runStartedAt,
  }) async {
    if (!await ensureReady()) return 0;
    try {
      final records = await _edgeStore.find(_db!);
      final keys = <String>[];
      for (final r in records) {
        final v = r.value;
        if (v['host'] != host ||
            v['viewer'] != viewer ||
            v['type'] != type.wire) {
          continue;
        }
        final lastSeen = (v['lastSeenAt'] as num?)?.toInt() ?? 0;
        if (lastSeen < runStartedAt) keys.add(r.key);
      }
      if (keys.isEmpty) return 0;
      await _db!.transaction((txn) async {
        for (final key in keys) {
          await _edgeStore.record(key).delete(txn);
        }
      });
      return keys.length;
    } catch (e) {
      AppLogger.w('SOCIAL', '清理失效关系失败: $e');
      return 0;
    }
  }

  /// 删除本轮没见到的旧收藏，返回删除条数。
  Future<int> pruneFavorites({
    required String host,
    required String viewer,
    required int runStartedAt,
  }) async {
    if (!await ensureReady()) return 0;
    try {
      final records = await _favoriteStore.find(_db!);
      final keys = <String>[];
      for (final r in records) {
        final v = r.value;
        if (v['host'] != host || v['viewer'] != viewer) continue;
        final lastSeen = (v['lastSeenAt'] as num?)?.toInt() ?? 0;
        if (lastSeen < runStartedAt) keys.add(r.key);
      }
      if (keys.isEmpty) return 0;
      await _db!.transaction((txn) async {
        for (final key in keys) {
          await _favoriteStore.record(key).delete(txn);
        }
      });
      return keys.length;
    } catch (e) {
      AppLogger.w('SOCIAL', '清理失效收藏失败: $e');
      return 0;
    }
  }

  /// 删除本轮没见到的旧「我的帖子 / 最近回复」，返回删除条数。
  ///
  /// 按列表分别清理：`myThread` 与 `myReply` 的游标各自独立。
  Future<int> pruneThreads({
    required String host,
    required String viewer,
    required SocialListType list,
    required int runStartedAt,
  }) async {
    if (!await ensureReady()) return 0;
    try {
      final records = await _threadStore.find(_db!);
      final keys = <String>[];
      for (final r in records) {
        final v = r.value;
        if (v['host'] != host ||
            v['viewer'] != viewer ||
            v['list'] != list.wire) {
          continue;
        }
        final lastSeen = (v['lastSeenAt'] as num?)?.toInt() ?? 0;
        if (lastSeen < runStartedAt) keys.add(r.key);
      }
      if (keys.isEmpty) return 0;
      await _db!.transaction((txn) async {
        for (final key in keys) {
          await _threadStore.record(key).delete(txn);
        }
      });
      return keys.length;
    } catch (e) {
      AppLogger.w('SOCIAL', '清理失效帖子失败: $e');
      return 0;
    }
  }

  // ==================== 读取 ====================

  Future<List<SocialEntity>> loadEntities(String host) async {
    if (!await ensureReady()) return const [];
    try {
      final records = await _entityStore.find(_db!);
      return records
          .where((r) => r.value['host'] == host)
          .map((r) => SocialEntity.fromMap(r.value))
          .where((e) => e.uid.isNotEmpty)
          .toList(growable: false);
    } catch (e) {
      AppLogger.w('SOCIAL', '读取用户实体失败: $e');
      return const [];
    }
  }

  Future<List<SocialEdge>> loadEdges({
    required String host,
    required String viewer,
  }) async {
    if (!await ensureReady()) return const [];
    try {
      final records = await _edgeStore.find(_db!);
      return records
          .where(
            (r) => r.value['host'] == host && r.value['viewer'] == viewer,
          )
          .map((r) => SocialEdge.fromMap(r.value))
          .where((e) => e.target.isNotEmpty)
          .toList(growable: false);
    } catch (e) {
      AppLogger.w('SOCIAL', '读取关系失败: $e');
      return const [];
    }
  }

  Future<List<SocialFavorite>> loadFavorites({
    required String host,
    required String viewer,
  }) async {
    if (!await ensureReady()) return const [];
    try {
      final records = await _favoriteStore.find(_db!);
      return records
          .where(
            (r) => r.value['host'] == host && r.value['viewer'] == viewer,
          )
          .map((r) => SocialFavorite.fromMap(r.value))
          .where((f) => f.tid.isNotEmpty)
          .toList(growable: false);
    } catch (e) {
      AppLogger.w('SOCIAL', '读取收藏失败: $e');
      return const [];
    }
  }

  Future<List<SocialThread>> loadThreads({
    required String host,
    required String viewer,
    SocialListType? list,
  }) async {
    if (!await ensureReady()) return const [];
    try {
      final records = await _threadStore.find(_db!);
      return records
          .where(
            (r) =>
                r.value['host'] == host &&
                r.value['viewer'] == viewer &&
                (list == null || r.value['list'] == list.wire),
          )
          .map((r) => SocialThread.fromMap(r.value))
          .where((t) => t.tid.isNotEmpty)
          .toList(growable: false);
    } catch (e) {
      AppLogger.w('SOCIAL', '读取帖子列表失败: $e');
      return const [];
    }
  }

  Future<SocialLibraryStats> stats({
    required String host,
    required String viewer,
  }) async {
    if (!await ensureReady()) return const SocialLibraryStats();
    try {
      final edges = await loadEdges(host: host, viewer: viewer);
      final favorites = await loadFavorites(host: host, viewer: viewer);
      final threads = await loadThreads(host: host, viewer: viewer);
      var following = 0;
      var follower = 0;
      var friend = 0;
      var myThread = 0;
      var myReply = 0;
      final targets = <String>{};
      for (final e in edges) {
        switch (e.type) {
          case SocialListType.following:
            following++;
          case SocialListType.follower:
            follower++;
          case SocialListType.friend:
            friend++;
          case SocialListType.favorite:
          case SocialListType.myThread:
          case SocialListType.myReply:
            break;
        }
        targets.add(e.target);
      }
      for (final t in threads) {
        if (t.list == SocialListType.myThread) {
          myThread++;
        } else if (t.list == SocialListType.myReply) {
          myReply++;
        }
      }
      var lastSync = 0;
      for (final type in SocialListType.values) {
        final raw = await readSync(socialSyncKey(host, viewer, type));
        final at = (raw?['lastCompleteAt'] as num?)?.toInt() ?? 0;
        if (at > lastSync) lastSync = at;
      }
      return SocialLibraryStats(
        entities: targets.length,
        following: following,
        follower: follower,
        friend: friend,
        favorites: favorites.length,
        myThread: myThread,
        myReply: myReply,
        lastSyncAt: lastSync,
      );
    } catch (e) {
      AppLogger.w('SOCIAL', '统计本地资料库失败: $e');
      return const SocialLibraryStats();
    }
  }

  // ==================== 清空 ====================

  /// 清空全部本地资料（不动同步状态以外的主库数据）。
  Future<void> clearAll() async {
    if (!await ensureReady()) return;
    try {
      await _db!.transaction((txn) async {
        await _entityStore.delete(txn);
        await _edgeStore.delete(txn);
        await _favoriteStore.delete(txn);
        await _threadStore.delete(txn);
        await _syncStore.delete(txn);
      });
      AppLogger.i('SOCIAL', '本地资料库已清空');
    } catch (e) {
      AppLogger.w('SOCIAL', '清空本地资料库失败: $e');
    }
  }

  /// 损坏恢复：关闭并删除数据库文件后重新打开。
  ///
  /// 里面全是可重建的派生数据，删掉没有数据损失（下次同步/浏览会重新填）。
  Future<bool> rebuild() async {
    await close();
    try {
      final dbPath = await path;
      final file = File(dbPath);
      if (await file.exists()) await file.delete();
    } catch (e) {
      AppLogger.w('SOCIAL', '删除损坏的本地资料库失败: $e');
      return false;
    }
    health.value = SocialDbHealth.unknown;
    return ensureReady();
  }
}
