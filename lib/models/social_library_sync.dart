part of 'social_library.dart';

/// 单个列表的同步状态。
enum SocialSyncStatus {
  /// 从未同步过
  idle,
  running,
  complete,

  /// 需要人工完成人机验证（后台无法弹窗）
  needsVerification,

  /// 登录失效 / 无权限
  authRequired,

  /// 对方隐私设置拒绝（好友列表）
  privacy,

  /// 多次失败后暂停，等待用户手动重试
  error;

  static SocialSyncStatus fromWire(String wire) {
    for (final s in values) {
      if (s.name == wire) return s;
    }
    return SocialSyncStatus.idle;
  }
}

class SocialSyncState {
  const SocialSyncState({
    required this.host,
    required this.viewer,
    required this.list,
    this.nextPage = 1,
    this.totalPages = 0,
    this.hasMore = true,
    this.runId = 0,
    this.runStartedAt = 0,
    this.incremental = false,
    this.pagesDone = 0,
    this.sawEmptyPage = false,
    this.lastPageAt = 0,
    this.lastCompleteAt = 0,
    this.refreshAt = 0,
    this.failCount = 0,
    this.backoffUntil = 0,
    this.forceFull = false,
    this.status = SocialSyncStatus.idle,
  });

  final String host;
  final String viewer;
  final SocialListType list;

  /// 本轮下一页（1 起）
  final int nextPage;
  final int totalPages;

  /// 收藏列表没有总页数，用 hasMore 判定结束
  final bool hasMore;
  final int runId;
  final int runStartedAt;

  /// true = 增量追平：从第 1 页起逐页抓，**遇到「本页 0 新增」即停**
  /// （不做失效清理）；false = 全量（抓到末页，允许清理失效项）
  final bool incremental;
  final int pagesDone;

  /// 本轮出现过空页（疑似验证页 / 解析失效）：禁止做失效清理
  final bool sawEmptyPage;
  final int lastPageAt;
  final int lastCompleteAt;
  final int refreshAt;
  final int failCount;
  final int backoffUntil;

  /// 用户手动点了「完整同步」：下次调度直接开一轮全量（从第 1 页抓到末页）。
  ///
  /// 不把 `lastCompleteAt` 清零来"暗示"全量——那样在真正跑完前就丢掉了
  /// 「上次完整同步」时间，若本轮因开关关闭 / 空闲闸门没跑成，界面会永远
  /// 显示"尚未完成一次完整同步"。标志在开跑时由调度器消耗并清掉。
  final bool forceFull;
  final SocialSyncStatus status;

  bool get isBlocked =>
      status == SocialSyncStatus.needsVerification ||
      status == SocialSyncStatus.authRequired ||
      status == SocialSyncStatus.privacy;

  bool get isRunning => status == SocialSyncStatus.running;

  SocialSyncState copyWith({
    int? nextPage,
    int? totalPages,
    bool? hasMore,
    int? runId,
    int? runStartedAt,
    bool? incremental,
    int? pagesDone,
    bool? sawEmptyPage,
    int? lastPageAt,
    int? lastCompleteAt,
    int? refreshAt,
    int? failCount,
    int? backoffUntil,
    bool? forceFull,
    SocialSyncStatus? status,
  }) => SocialSyncState(
    host: host,
    viewer: viewer,
    list: list,
    nextPage: nextPage ?? this.nextPage,
    totalPages: totalPages ?? this.totalPages,
    hasMore: hasMore ?? this.hasMore,
    runId: runId ?? this.runId,
    runStartedAt: runStartedAt ?? this.runStartedAt,
    incremental: incremental ?? this.incremental,
    pagesDone: pagesDone ?? this.pagesDone,
    sawEmptyPage: sawEmptyPage ?? this.sawEmptyPage,
    lastPageAt: lastPageAt ?? this.lastPageAt,
    lastCompleteAt: lastCompleteAt ?? this.lastCompleteAt,
    refreshAt: refreshAt ?? this.refreshAt,
    failCount: failCount ?? this.failCount,
    backoffUntil: backoffUntil ?? this.backoffUntil,
    forceFull: forceFull ?? this.forceFull,
    status: status ?? this.status,
  );

  Map<String, Object?> toMap() => {
    'host': host,
    'viewer': viewer,
    'list': list.wire,
    'nextPage': nextPage,
    'totalPages': totalPages,
    'hasMore': hasMore,
    'runId': runId,
    'runStartedAt': runStartedAt,
    'incremental': incremental,
    'pagesDone': pagesDone,
    'sawEmptyPage': sawEmptyPage,
    'lastPageAt': lastPageAt,
    'lastCompleteAt': lastCompleteAt,
    'refreshAt': refreshAt,
    'failCount': failCount,
    'backoffUntil': backoffUntil,
    'forceFull': forceFull,
    'status': status.name,
  };

  factory SocialSyncState.fromMap(
    String host,
    String viewer,
    SocialListType list,
    Map<String, dynamic>? map,
  ) {
    if (map == null) {
      return SocialSyncState(host: host, viewer: viewer, list: list);
    }
    return SocialSyncState(
      host: host,
      viewer: viewer,
      list: list,
      nextPage: (map['nextPage'] as num?)?.toInt() ?? 1,
      totalPages: (map['totalPages'] as num?)?.toInt() ?? 0,
      hasMore: map['hasMore'] as bool? ?? true,
      runId: (map['runId'] as num?)?.toInt() ?? 0,
      runStartedAt: (map['runStartedAt'] as num?)?.toInt() ?? 0,
      // 兼容上一版字段名（headerRun），缺省按全量处理
      incremental:
          map['incremental'] as bool? ?? map['headerRun'] as bool? ?? false,
      pagesDone: (map['pagesDone'] as num?)?.toInt() ?? 0,
      sawEmptyPage: map['sawEmptyPage'] as bool? ?? false,
      lastPageAt: (map['lastPageAt'] as num?)?.toInt() ?? 0,
      lastCompleteAt: (map['lastCompleteAt'] as num?)?.toInt() ?? 0,
      refreshAt: (map['refreshAt'] as num?)?.toInt() ?? 0,
      failCount: (map['failCount'] as num?)?.toInt() ?? 0,
      backoffUntil: (map['backoffUntil'] as num?)?.toInt() ?? 0,
      forceFull: map['forceFull'] as bool? ?? false,
      status: SocialSyncStatus.fromWire(map['status']?.toString() ?? ''),
    );
  }
}

/// 本地库统计（按当前 host + viewer）。
class SocialLibraryStats {
  const SocialLibraryStats({
    this.entities = 0,
    this.following = 0,
    this.follower = 0,
    this.friend = 0,
    this.favorites = 0,
    this.myThread = 0,
    this.myReply = 0,
    this.lastSyncAt = 0,
  });

  final int entities;
  final int following;
  final int follower;
  final int friend;
  final int favorites;
  final int myThread;
  final int myReply;
  final int lastSyncAt;

  int get userEdges => following + follower + friend;

  int get threads => myThread + myReply;

  bool get isEmpty => entities == 0 && favorites == 0 && threads == 0;

  SocialLibraryStats copyWith({
    int? entities,
    int? following,
    int? follower,
    int? friend,
    int? favorites,
    int? myThread,
    int? myReply,
    int? lastSyncAt,
  }) => SocialLibraryStats(
    entities: entities ?? this.entities,
    following: following ?? this.following,
    follower: follower ?? this.follower,
    friend: friend ?? this.friend,
    favorites: favorites ?? this.favorites,
    myThread: myThread ?? this.myThread,
    myReply: myReply ?? this.myReply,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
  );
}
