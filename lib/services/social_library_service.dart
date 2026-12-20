import 'package:flutter/foundation.dart';
import 'package:mtbbs/core/utils/db/social_database.dart';
import 'package:mtbbs/core/utils/db/social_policy.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/services/social_relation_index.dart';

/// 本地资料库：唯一写入口 + 本地搜索。
///
/// 写入有两条来源：
/// 1. 列表页加载成功时顺带落库（零额外请求，见各页面里的 `recordXxxPage`）；
/// 2. 后台同步服务逐页抓取（见 `SocialSyncService`）。
///
/// 所有数据按 `host + viewer` 隔离：切站点 / 切账号不会串味。
class SocialLibraryService {
  SocialLibraryService._();
  static final SocialLibraryService instance = SocialLibraryService._();

  SocialDatabase get _db => SocialDatabase.instance;

  /// 数据库健康状态（损坏时 UI 提示重建）
  ValueListenable<SocialDbHealth> get health => _db.health;

  /// 记录一页用户列表（关注 / 粉丝 / 好友）。
  ///
  /// 未登录（游客）直接跳过：这几个列表语义上都是"我的"，游客数据无意义。
  /// 返回该页新增的关系条数（增量追平据此判断是否继续翻页）。
  Future<int> recordUserPage({
    required String host,
    required String viewerUid,
    required SocialListType type,
    required List<Map<String, dynamic>> items,
    int runId = 0,
    int? nowMillis,
  }) async {
    if (!type.isUserList) return 0;
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty) return 0;
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;

    final entities = <SocialEntity>[];
    final edges = <SocialEdge>[];
    for (final item in items) {
      final entity = socialEntityFromItem(host: host, item: item, now: now);
      if (entity != null) entities.add(entity);
      final edge = socialEdgeFromItem(
        host: host,
        viewer: viewer,
        type: type,
        item: item,
        now: now,
        runId: runId,
      );
      if (edge != null) edges.add(edge);
    }
    if (entities.isEmpty && edges.isEmpty) return 0;
    final added = await _db.writeUserPage(
      host: host,
      viewer: viewer,
      type: type,
      entities: entities,
      edges: edges,
    );
    // 只有关系集合真的变了才作废徽章缓存：后台逐页同步时绝大多数页是 0 新增，
    // 每页都作废会让列表页的徽章反复重读全表。
    if (added > 0) SocialRelationIndex.instance.invalidate();
    return added;
  }

  /// 撤销单条关系：用户在页面上取关 / 移除好友后调用。
  ///
  /// 页面操作是权威动作，本地快照必须跟着退，否则徽章会与页面状态自相矛盾。
  Future<void> removeUserEdge({
    required String host,
    required String viewerUid,
    required SocialListType type,
    required String target,
  }) async {
    if (!type.isUserList || host.isEmpty || target.isEmpty) return;
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest') return;
    final ok = await _db.removeEdge(
      host: host,
      viewer: viewer,
      type: type,
      target: target,
    );
    if (ok) SocialRelationIndex.instance.invalidate();
  }

  /// 记录一页收藏。返回新增条数。
  Future<int> recordFavoritePage({
    required String host,
    required String viewerUid,
    required List<Map<String, dynamic>> items,
    int runId = 0,
    int? nowMillis,
  }) async {
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty) return 0;
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    final favorites = <SocialFavorite>[];
    for (final item in items) {
      final fav = socialFavoriteFromItem(
        host: host,
        viewer: viewer,
        item: item,
        now: now,
        runId: runId,
      );
      if (fav != null) favorites.add(fav);
    }
    if (favorites.isEmpty) return 0;
    return _db.writeFavoritePage(
      host: host,
      viewer: viewer,
      favorites: favorites,
    );
  }

  /// 把「帖子列表上看到的状态」补写到资料库：带关闭徽标的 tid 标记为已关闭。
  ///
  /// 收藏页模板不输出主题状态（实测），状态只能来自帖子列表的标题徽标
  /// （`statusLabels`：回收站 / 关闭 / 已关闭 / 审核中 / 待审核 / 已忽略）；
  /// 列表页渲染后与后台同步（我的帖子 / 最近回复）顺带调用，零额外请求。
  ///
  /// **只做正向标记**：没有关闭徽标不代表"已知开放"（搜索结果等模板根本不解析
  /// 状态），因此不反向清除已有的 `closed`。
  ///
  /// 返回真正改动的记录条数。
  Future<int> recordThreadStatuses({
    required String host,
    required String viewerUid,
    required List<Map<String, dynamic>> items,
  }) async {
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty || items.isEmpty) return 0;
    final closedTids = <String>{};
    for (final item in items) {
      if (!socialClosedFromItem(item)) continue;
      final tid = socialTidFromItem(item);
      if (tid.isNotEmpty) closedTids.add(tid);
    }
    if (closedTids.isEmpty) return 0;
    return _db.markClosedTids(host: host, viewer: viewer, tids: closedTids);
  }

  /// 记录一页「我的帖子 / 最近回复」。返回新增条数。
  Future<int> recordThreadPage({
    required String host,
    required String viewerUid,
    required SocialListType list,
    required List<Map<String, dynamic>> items,
    int runId = 0,
    int? nowMillis,
  }) async {
    if (!list.isThread) return 0;
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty) return 0;
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    final threads = <SocialThread>[];
    for (final item in items) {
      final thread = socialThreadFromItem(
        host: host,
        viewer: viewer,
        list: list,
        item: item,
        now: now,
        runId: runId,
      );
      if (thread != null) threads.add(thread);
    }
    if (threads.isEmpty) return 0;
    return _db.writeThreadPage(
      host: host,
      viewer: viewer,
      threads: threads,
    );
  }

  Future<SocialLibraryStats> stats({
    required String host,
    required String viewerUid,
  }) async {
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty) return const SocialLibraryStats();
    return _db.stats(host: host, viewer: viewer);
  }

  /// 本地搜索：用户（关注/粉丝/好友）、收藏、我的帖子 / 最近回复。
  ///
  /// [types] 为空 = 全部；否则只返回命中这些列表的条目。
  Future<List<SocialSearchHit>> search({
    required String host,
    required String viewerUid,
    required String query,
    Set<SocialListType> types = const {},
  }) async {
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty) return const [];
    final q = socialNormalizeQuery(query);
    final edges = await _db.loadEdges(host: host, viewer: viewer);

    // uid → 命中的列表（同一用户可能同时在关注与粉丝里）
    final byUid = <String, Set<SocialListType>>{};
    for (final edge in edges) {
      if (!edge.type.isUserList) continue;
      byUid.putIfAbsent(edge.target, () => <SocialListType>{}).add(edge.type);
    }

    final hits = <SocialSearchHit>[];
    final wantUsers = types.isEmpty || types.any((t) => t.isUserList);
    if (wantUsers) {
      final entities = await _db.loadEntities(host);
      for (final entity in entities) {
        final lists = byUid[entity.uid];
        if (lists == null) continue;
        final selected = types.isEmpty
            ? lists
            : lists.intersection(types);
        if (selected.isEmpty) continue;
        if (!socialEntityMatches(entity, q)) continue;
        hits.add(
          SocialSearchHit(
            kind: SocialHitKind.user,
            id: entity.uid,
            title: entity.username.isEmpty ? entity.uid : entity.username,
            subtitle: _userSubtitle(entity),
            avatar: entity.avatar,
            lists: selected,
          ),
        );
      }
    }

    if (types.isEmpty || types.contains(SocialListType.favorite)) {
      final favorites = await _db.loadFavorites(host: host, viewer: viewer);
      for (final fav in favorites) {
        // 已关闭的帖子不进搜索结果：收藏页模板不带状态，这里只过滤"已知关闭"
        // 的条目（由列表页补写）；**自己的帖子（我的帖子 / 最近回复）不参与
        // 该过滤**，它们仍照常命中。
        if (fav.closed) continue;
        if (!socialFavoriteMatches(fav, q)) continue;
        hits.add(
          SocialSearchHit(
            kind: SocialHitKind.favorite,
            id: fav.tid,
            title: fav.title.isEmpty ? '帖子 ${fav.tid}' : fav.title,
            subtitle: fav.note,
            time: fav.time,
            lists: const {SocialListType.favorite},
          ),
        );
      }
    }

    final wantThreads = types.isEmpty || types.any((t) => t.isThread);
    if (wantThreads) {
      final threads = await _db.loadThreads(host: host, viewer: viewer);
      for (final thread in threads) {
        if (types.isNotEmpty && !types.contains(thread.list)) continue;
        // 已关闭的帖子不进搜索结果；**自己的主题（我的帖子）除外**。
        // 「最近回复」里别人的关闭帖（如已关闭的签到帖）照常过滤。
        if (socialThreadHiddenFromSearch(thread)) continue;
        if (!socialThreadMatches(thread, q)) continue;
        hits.add(
          SocialSearchHit(
            kind: SocialHitKind.thread,
            id: thread.tid,
            title: thread.title.isEmpty ? '帖子 ${thread.tid}' : thread.title,
            subtitle: thread.boardName,
            time: thread.time,
            // 命中可能落在摘要/回复正文里（标题看不出来），给出上下文片段
            snippet: socialMatchSnippet(thread.summary, q),
            lists: {thread.list},
          ),
        );
      }
    }

    hits.sort((a, b) {
      if (a.kind != b.kind) {
        return a.kind.index.compareTo(b.kind.index);
      }
      final aPrefix = q.isNotEmpty && a.title.toLowerCase().startsWith(q);
      final bPrefix = q.isNotEmpty && b.title.toLowerCase().startsWith(q);
      if (aPrefix != bPrefix) return aPrefix ? -1 : 1;
      return a.title.compareTo(b.title);
    });
    return hits.length > 300 ? hits.sublist(0, 300) : hits;
  }

  /// 用户副标题优先级：备注 > 来自 > 最近动作 > uid
  String _userSubtitle(SocialEntity e) {
    if (e.note.isNotEmpty) return e.note;
    if (e.from.isNotEmpty) return '来自 ${e.from}';
    if (e.recentAction.isNotEmpty) return e.recentAction;
    return 'UID ${e.uid}';
  }

  /// 清空本地资料库（不动主库与登录态）
  Future<void> clear() => _db.clearAll();
}
