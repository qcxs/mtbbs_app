import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:mtbbs/api/home/favorite/export.dart' as favorite_api;
import 'package:mtbbs/api/home/follow/export.dart' as follow_api;
import 'package:mtbbs/api/home/friend/export.dart' as friend_api;
import 'package:mtbbs/api/home/mythread/export.dart' as mythread_api;
import 'package:mtbbs/core/app/runtime/request_activity.dart';
import 'package:mtbbs/core/utils/db/social_database.dart';
import 'package:mtbbs/core/utils/db/social_policy.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/services/social_library_service.dart';
import 'package:mtbbs/services/social_relation_index.dart';

/// 后台同步进度（UI 只读）
class SocialSyncProgress {
  const SocialSyncProgress({
    this.active = false,
    this.type,
    this.page = 0,
    this.totalPages = 0,
  });

  final bool active;
  final SocialListType? type;
  final int page;
  final int totalPages;

  String get text {
    if (!active || type == null) return '';
    final t = type!;
    return totalPages > 0
        ? '正在同步「${t.label}」$page/$totalPages'
        : '正在同步「${t.label}」第 $page 页';
  }
}

/// 后台资料库同步服务。
///
/// 原则：
/// - **默认开启**，用户可在设置里关闭；
/// - 库为空时节奏积极（1.5s/页），有数据后放慢（4.5s/页）；
/// - 只在用户安静（无触摸、无在途用户请求）且 App 前台时抓取；
/// - 只抓自己的列表，失败就退避，连续失败就停（绝不重试风暴）；
/// - 只有"完整跑完且没出现空页"才允许清理失效项。
class SocialSyncService with WidgetsBindingObserver {
  SocialSyncService._();
  static final SocialSyncService instance = SocialSyncService._();

  /// 当前同步进度（本地资料库页订阅）
  final ValueNotifier<SocialSyncProgress> progress = ValueNotifier(
    const SocialSyncProgress(),
  );

  String Function()? _host;
  String Function()? _viewerUid;
  bool Function()? _enabled;

  bool _started = false;
  bool _busy = false;
  int _nextAllowedAt = 0;

  /// 用户手动触发（立即同步 / 完整同步）后为 true：
  /// 本次调度**不等待空闲门槛**（否则点完按钮要静坐 9 秒才开始，看起来像没反应）；
  /// 仍要求没有在途用户请求，仍守逐页间隔。手动任务排空后自动复位。
  bool _manual = false;
  String _scope = '';
  bool _coldStart = true;
  int _coldStartPages = 0;
  int _rotate = 0;
  Map<SocialListType, SocialSyncState> _states = {};
  AppLifecycleState? _lifecycle;
  final Random _random = Random();

  bool get isBusy => _busy;

  /// 注入运行时身份（main.dart 调用；服务层不反向依赖 UI Provider）。
  void bindIdentity({
    required String Function() host,
    required String Function() viewerUid,
    required bool Function() enabled,
  }) {
    _host = host;
    _viewerUid = viewerUid;
    _enabled = enabled;
  }

  /// 启动调度循环（幂等）
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    Timer.periodic(
      const Duration(milliseconds: 1200),
      (_) => unawaited(_tick()),
    );
  }

  /// 允许立刻尝试（开关打开 / 回到前台时调用）
  void wake() => _nextAllowedAt = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    if (state == AppLifecycleState.resumed) wake();
  }

  /// 用户手动「立即同步」：清掉退避与暂停状态，重新排队。
  ///
  /// [full] 为 true 时强制一次全量（抓到末页并清理陈旧项）；
  /// 否则按常规策略（距上次全量不足 30 天就做增量追平）。
  ///
  /// 开关没开时直接返回：调度循环不会运行，改状态只会留下脏状态。
  Future<void> retryNow({bool full = false}) async {
    if (_enabled?.call() != true) return;
    final host = _host?.call() ?? '';
    final rawUid = _viewerUid?.call() ?? '';
    if (host.isEmpty || rawUid.trim().isEmpty) return;
    final viewer = socialViewerTag(rawUid);
    if (viewer == 'guest') return;
    await _loadStates(host, viewer);
    for (final entry in _states.entries.toList()) {
      final s = entry.value;
      final blocked = s.isBlocked || s.status == SocialSyncStatus.error;
      _states[entry.key] = s.copyWith(
        // 强制全量 / 退避 / 出错：回到 idle，_pickJob 会重新开一轮
        status: (full || blocked) ? SocialSyncStatus.idle : s.status,
        failCount: 0,
        backoffUntil: 0,
        refreshAt: 0,
        // 强制全量用标志位表达，**不动 lastCompleteAt**：
        // 只有本轮真的跑完，才由 _runPage 把它更新为完成时间
        forceFull: full ? true : s.forceFull,
      );
      await _persist(_states[entry.key]!);
    }
    _manual = true;
    _nextAllowedAt = 0;
  }

  // ==================== 调度 ====================

  Future<void> _tick() async {
    if (_busy) return;
    if (_enabled?.call() != true) {
      _manual = false;
      return;
    }
    final host = _host?.call() ?? '';
    final rawUid = _viewerUid?.call() ?? '';
    if (host.isEmpty || rawUid.trim().isEmpty) return;
    if (_lifecycle != null && _lifecycle != AppLifecycleState.resumed) return;
    if (DateTime.now().millisecondsSinceEpoch < _nextAllowedAt) return;

    final viewer = socialViewerTag(rawUid);
    if (viewer == 'guest') return;
    if (!await SocialDatabase.instance.ensureReady()) return;

    await _ensureScope(host, viewer);
    final threshold = socialIdleThresholdMs(coldStart: _coldStart);
    // 手动触发不等空闲门槛（但仍避开在途用户请求）；后台同步必须安静
    final idleOk = _manual
        ? RequestActivity.instance.userInFlight == 0
        : RequestActivity.instance.idleFor(threshold);
    if (!idleOk) return;

    final job = await _pickJob(host, viewer);
    if (job == null) {
      // 没有可跑的页：手动任务已排空，之后退回正常空闲门槛
      _manual = false;
      return;
    }

    _busy = true;
    progress.value = SocialSyncProgress(
      active: true,
      type: job.type,
      page: job.page,
      totalPages: job.state.totalPages,
    );
    try {
      await _runPage(job, host, viewer);
    } catch (e) {
      AppLogger.w('SOCIAL', '后台同步异常: $e');
    } finally {
      _busy = false;
      progress.value = const SocialSyncProgress();
    }
  }

  Future<void> _ensureScope(String host, String viewer) async {
    final scope = '$host|$viewer';
    if (_scope == scope && _states.length == SocialListType.values.length) {
      return;
    }
    _scope = scope;
    _rotate = 0;
    _nextAllowedAt = 0;
    _coldStartPages = 0;
    await _loadStates(host, viewer);
    final stats = await SocialLibraryService.instance.stats(
      host: host,
      viewerUid: viewer,
    );
    _coldStart = stats.isEmpty;
  }

  Future<void> _loadStates(String host, String viewer) async {
    final states = <SocialListType, SocialSyncState>{};
    for (final type in SocialListType.values) {
      final raw = await SocialDatabase.instance.readSync(
        socialSyncKey(host, viewer, type),
      );
      states[type] = SocialSyncState.fromMap(host, viewer, type, raw);
    }
    _states = states;
  }

  Future<_SocialJob?> _pickJob(String host, String viewer) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < SocialListType.values.length; i++) {
      final type = SocialListType.values[(_rotate + i) %
          SocialListType.values.length];
      var state = _states[type];
      if (state == null || state.isBlocked) continue;
      if (state.status == SocialSyncStatus.error) continue;
      if (now < state.backoffUntil) continue;

      if (state.forceFull) {
        // 用户点了「完整同步」：无视 refreshAt、无视当前进度，重开一轮全量
        state = _startRun(state, now, incremental: false);
        await _persist(state);
      } else if (state.status == SocialSyncStatus.idle) {
        // 首次同步：全量
        state = _startRun(state, now, incremental: false);
        await _persist(state);
      } else if (state.status == SocialSyncStatus.complete) {
        if (now < state.refreshAt) continue;
        // 到期后：平时做增量追平（遇到 0 新增即停）；
        // 距离上次完整同步超过 30 天才再做一次全量（清理陈旧项）
        state = _startRun(
          state,
          now,
          incremental: !socialFullRefreshDue(state.lastCompleteAt, now),
        );
        await _persist(state);
      } else if (state.status != SocialSyncStatus.running) {
        continue;
      }

      _rotate = (_rotate + i + 1) % SocialListType.values.length;
      return _SocialJob(
        type: type,
        page: state.nextPage,
        state: state,
      );
    }
    return null;
  }

  SocialSyncState _startRun(
    SocialSyncState state,
    int now, {
    required bool incremental,
  }) => state.copyWith(
    runId: now,
    runStartedAt: now,
    nextPage: 1,
    pagesDone: 0,
    sawEmptyPage: false,
    incremental: incremental,
    totalPages: 0,
    hasMore: true,
    // 标志位在开跑时消耗掉，避免每轮都重新触发全量
    forceFull: false,
    status: SocialSyncStatus.running,
  );

  // ==================== 单页 ====================

  Future<void> _runPage(
    _SocialJob job,
    String host,
    String viewer,
  ) async {
    final type = job.type;
    var state = _states[type]!;
    final page = job.page;

    Map<String, dynamic> result;
    try {
      result = await runAsBackgroundRequest(() => _fetch(type, page));
    } catch (e) {
      await _fail(state, '网络错误: $e');
      return;
    }

    if (result['success'] != true) {
      final message = result['message']?.toString() ?? '未知错误';
      if (result['privacyBlocked'] == true) {
        await _setStatus(state, SocialSyncStatus.privacy);
        return;
      }
      if (message.contains('登录') || message.contains('权限')) {
        await _setStatus(state, SocialSyncStatus.authRequired);
        return;
      }
      await _fail(state, message);
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    // 用户/收藏列表是 items，帖子列表（我的帖子/最近回复）是 threads
    final rawItems =
        (result['items'] as List<dynamic>?) ??
        (result['threads'] as List<dynamic>?) ??
        const <dynamic>[];
    final items = rawItems
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final totalPages = (result['totalPages'] as num?)?.toInt() ?? 0;
    // 解析层统一给 hasMore（链接式分页也能判定）；缺失时保守地按"没有更多"处理
    final hasMore = result['hasMore'] as bool? ?? false;

    // 结尾空页：服务端的「下一页」可能指向一页空列表（实测：Discuz 统计含
    // 未审核/已删帖，末页之后仍渲染下一页链接）。这属于正常结束，不是失败：
    // 保留旧数据（不清理），记为完成，稍后（6h）再做首页刷新。
    if (items.isEmpty && page > 1) {
      await _finishAtEmptyPage(state, now);
      return;
    }

    // 第 1 页声称还有多页却整页为空：更可能是验证页 / 解析改版，按失败退避
    if (items.isEmpty && totalPages > 1) {
      await _fail(state, '首页为空但声称多页（可能触发站点验证或页面改版）');
      return;
    }

    var newCount = 0;
    if (type.kind == SocialItemKind.favorite) {
      newCount = await SocialLibraryService.instance.recordFavoritePage(
        host: host,
        viewerUid: viewer,
        items: items,
        runId: state.runId,
      );
    } else if (type.isThread) {
      newCount = await SocialLibraryService.instance.recordThreadPage(
        host: host,
        viewerUid: viewer,
        list: type,
        items: items,
        runId: state.runId,
      );
      // 我的帖子 / 最近回复的列表项带「已关闭 / 回收站」徽标：
      // 顺带把同 tid 的收藏记录也标成已关闭，完整同步因此能识别关闭帖
      await SocialLibraryService.instance.recordThreadStatuses(
        host: host,
        viewerUid: viewer,
        items: items,
      );
    } else {
      newCount = await SocialLibraryService.instance.recordUserPage(
        host: host,
        viewerUid: viewer,
        type: type,
        items: items,
        runId: state.runId,
      );
    }

    // 增量追平：从第 1 页起，遇到「本页 0 新增」就停（说明后面都是旧数据）；
    // 全量：按分页规则抓到末页。
    final complete = state.incremental
        ? (newCount == 0 || page >= kSocialMaxPagesPerRun)
        : socialRunComplete(
            type: type,
            page: page,
            totalPages: totalPages,
            hasMore: hasMore,
          );
    final prune = socialShouldPrune(
      incremental: state.incremental,
      runComplete: complete,
      sawEmptyPage: state.sawEmptyPage || items.isEmpty,
    );

    state = state.copyWith(
      lastPageAt: now,
      totalPages: totalPages > 0 ? totalPages : state.totalPages,
      hasMore: hasMore,
      pagesDone: page,
      sawEmptyPage: state.sawEmptyPage || items.isEmpty,
      failCount: 0,
      backoffUntil: 0,
    );

    if (complete) {
      if (prune) {
        if (type.kind == SocialItemKind.favorite) {
          await SocialDatabase.instance.pruneFavorites(
            host: host,
            viewer: viewer,
            runStartedAt: state.runStartedAt,
          );
        } else if (type.isThread) {
          await SocialDatabase.instance.pruneThreads(
            host: host,
            viewer: viewer,
            list: type,
            runStartedAt: state.runStartedAt,
          );
        } else {
          final removed = await SocialDatabase.instance.pruneUserEdges(
            host: host,
            viewer: viewer,
            type: type,
            runStartedAt: state.runStartedAt,
          );
          // 清掉了取关 / 删好友的旧关系：徽章缓存必须跟着作废
          if (removed > 0) SocialRelationIndex.instance.invalidate();
        }
      }
      state = state.copyWith(
        status: SocialSyncStatus.complete,
        nextPage: 1,
        incremental: false,
        // 增量检查很便宜：统一 6 小时后再看一次首页
        refreshAt: now + kSocialRefreshIntervalMs,
        // 只有全量跑完才更新「上次完整同步」（增量不覆盖深页）
        lastCompleteAt: state.incremental ? state.lastCompleteAt : now,
      );
    } else {
      state = state.copyWith(nextPage: page + 1);
    }
    await _persist(state);

    // 库为空时积极；抓过一批（或库本来就有数据）后放慢，避免长期高频
    if (_coldStart && ++_coldStartPages >= 40) _coldStart = false;

    // 库为空时积极，有数据后放慢；带 ±25% 抖动，避免机器式等间隔
    final base = socialPageIntervalMs(coldStart: _coldStart);
    final jitter = (base * 0.25 * (_random.nextDouble() * 2 - 1)).round();
    _nextAllowedAt = now + base + jitter;
  }

  /// 结尾空页：结束本轮，**不做失效清理**，并记为完成。
  ///
  /// 不做清理是硬约束：空页可能是验证页或解析改版，删数据无法恢复；
  /// 保留旧数据最多是多几条陈旧记录，下次同步自愈。
  Future<void> _finishAtEmptyPage(SocialSyncState state, int now) async {
    await _persist(
      state.copyWith(
        status: SocialSyncStatus.complete,
        nextPage: 1,
        incremental: false,
        sawEmptyPage: true,
        failCount: 0,
        backoffUntil: 0,
        lastPageAt: now,
        lastCompleteAt: state.incremental ? state.lastCompleteAt : now,
        refreshAt: now + kSocialRefreshIntervalMs,
      ),
    );
    AppLogger.i(
      'SOCIAL',
      '${state.list.label} 在结尾遇到空页，本轮结束（未清理旧数据）',
    );
  }

  Future<void> _fail(SocialSyncState state, String reason) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final failCount = state.failCount + 1;
    final backoff = socialBackoffMs(failCount);
    final status = failCount >= 5
        ? SocialSyncStatus.error
        : SocialSyncStatus.running;
    await _persist(
      state.copyWith(
        failCount: failCount,
        backoffUntil: now + backoff,
        status: status,
      ),
    );
    AppLogger.w('SOCIAL', '${state.list.label}同步失败($failCount): $reason');
    _nextAllowedAt = now + backoff;
  }

  Future<void> _setStatus(
    SocialSyncState state,
    SocialSyncStatus status,
  ) async {
    await _persist(
      state.copyWith(status: status, failCount: 0, backoffUntil: 0),
    );
    AppLogger.w('SOCIAL', '${state.list.label}同步暂停: ${status.name}');
  }

  Future<void> _persist(SocialSyncState state) async {
    _states[state.list] = state;
    await SocialDatabase.instance.writeSync(
      socialSyncKey(state.host, state.viewer, state.list),
      state.toMap(),
    );
  }

  Future<Map<String, dynamic>> _fetch(SocialListType type, int page) {
    final dio = ApiService().dio;
    switch (type) {
      case SocialListType.following:
      case SocialListType.follower:
        return follow_api.getFollowList(
          dio,
          type: type.wire,
          page: page,
        );
      case SocialListType.friend:
        return friend_api.getFriendList(dio, page: page);
      case SocialListType.favorite:
        return favorite_api.fetchFavorites(dio, page: page);
      case SocialListType.myThread:
        return mythread_api.getMyThreads(dio, page: page);
      case SocialListType.myReply:
        return mythread_api.getMyThreads(dio, page: page, type: 'reply');
    }
  }
}

class _SocialJob {
  const _SocialJob({
    required this.type,
    required this.page,
    required this.state,
  });

  final SocialListType type;
  final int page;
  final SocialSyncState state;
}
