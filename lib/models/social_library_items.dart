part of 'social_library.dart';

/// 收藏条目（帖子，不是用户）。
class SocialFavorite {
  const SocialFavorite({
    required this.host,
    required this.viewer,
    required this.tid,
    this.favid = '',
    this.title = '',
    this.note = '',
    this.time = '',
    this.closed = false,
    required this.firstSeenAt,
    required this.lastSeenAt,
    required this.lastRunId,
  });

  final String host;
  final String viewer;
  final String tid;
  final String favid;
  final String title;
  final String note;

  /// 站点显示的收藏时间（原文）
  final String time;

  /// 帖子是否已关闭 / 回收站等（**已知**才为 true）。
  ///
  /// 收藏页模板本身不输出主题状态，因此这个字段只由
  /// [SocialListType] 之外的来源补写（浏览到带状态徽标的帖子列表时，
  /// 见 `SocialLibraryService.recordThreadStatuses`）；
  /// 页面浏览写入（`recordFavoritePage`）**不携带**该信息，
  /// 合并时保留已有值，不会被"不知道"覆盖成 false。
  final bool closed;
  final int firstSeenAt;
  final int lastSeenAt;
  final int lastRunId;

  String get searchText => '$title $note $tid'.toLowerCase();

  SocialFavorite merge(SocialFavorite incoming) => SocialFavorite(
    host: host,
    viewer: viewer,
    tid: tid,
    favid: incoming.favid.isNotEmpty ? incoming.favid : favid,
    title: incoming.title.isNotEmpty ? incoming.title : title,
    note: incoming.note.isNotEmpty ? incoming.note : note,
    time: incoming.time.isNotEmpty ? incoming.time : time,
    // 收藏页不知道自己是否关闭：这里保持已有的已知状态
    closed: closed,
    firstSeenAt: firstSeenAt,
    lastSeenAt: incoming.lastSeenAt,
    lastRunId: incoming.lastRunId,
  );

  Map<String, Object?> toMap() => {
    'host': host,
    'viewer': viewer,
    'tid': tid,
    'favid': favid,
    'title': title,
    'note': note,
    'time': time,
    'closed': closed,
    'firstSeenAt': firstSeenAt,
    'lastSeenAt': lastSeenAt,
    'lastRunId': lastRunId,
  };

  factory SocialFavorite.fromMap(Map<String, dynamic> map) => SocialFavorite(
    host: map['host']?.toString() ?? '',
    viewer: map['viewer']?.toString() ?? '',
    tid: map['tid']?.toString() ?? '',
    favid: map['favid']?.toString() ?? '',
    title: map['title']?.toString() ?? '',
    note: map['note']?.toString() ?? '',
    time: map['time']?.toString() ?? '',
    closed: map['closed'] as bool? ?? false,
    firstSeenAt: (map['firstSeenAt'] as num?)?.toInt() ?? 0,
    lastSeenAt: (map['lastSeenAt'] as num?)?.toInt() ?? 0,
    lastRunId: (map['lastRunId'] as num?)?.toInt() ?? 0,
  );
}

/// 自己发过 / 回复过的帖子（我的帖子、最近回复）。
///
/// 同一 tid 可能同时出现在两个列表里，因此记录按 `列表 + tid` 分开存，
/// 各自独立做失效清理。
class SocialThread {
  const SocialThread({
    required this.host,
    required this.viewer,
    required this.list,
    required this.tid,
    this.title = '',
    this.boardName = '',
    this.summary = '',
    this.time = '',
    this.url = '',
    this.closed = false,
    required this.firstSeenAt,
    required this.lastSeenAt,
    required this.lastRunId,
  });

  final String host;
  final String viewer;
  final SocialListType list;
  final String tid;
  final String title;
  final String boardName;
  final String summary;

  /// 列表显示的时间（原文）
  final String time;

  /// 站内链接（可能为空，点击时按 tid 兜底）
  final String url;

  /// 帖子是否已关闭（来自列表标题状态徽标 `statusLabels`）。
  ///
  /// 「我的帖子 / 最近回复」的列表解析器（`SpaceThreadParser` / `ComiisCardParser`）
  /// 会带出 `回收站 / 关闭 / 已关闭 / 审核中…` 徽标，完整同步抓这些列表时据此落库。
  /// 缺省 false = 列表里没有关闭徽标（视为未关闭）。
  final bool closed;
  final int firstSeenAt;
  final int lastSeenAt;
  final int lastRunId;

  String get searchText => '$title $boardName $summary $tid'.toLowerCase();

  SocialThread merge(SocialThread incoming) => SocialThread(
    host: host,
    viewer: viewer,
    list: list,
    tid: tid,
    title: incoming.title.isNotEmpty ? incoming.title : title,
    boardName: incoming.boardName.isNotEmpty ? incoming.boardName : boardName,
    summary: incoming.summary.isNotEmpty ? incoming.summary : summary,
    time: incoming.time.isNotEmpty ? incoming.time : time,
    url: incoming.url.isNotEmpty ? incoming.url : url,
    // 列表状态是权威值：本轮列表没带关闭徽标即视为已重新开放
    closed: incoming.closed,
    firstSeenAt: firstSeenAt,
    lastSeenAt: incoming.lastSeenAt,
    lastRunId: incoming.lastRunId,
  );

  Map<String, Object?> toMap() => {
    'host': host,
    'viewer': viewer,
    'list': list.wire,
    'tid': tid,
    'title': title,
    'boardName': boardName,
    'summary': summary,
    'time': time,
    'url': url,
    'closed': closed,
    'firstSeenAt': firstSeenAt,
    'lastSeenAt': lastSeenAt,
    'lastRunId': lastRunId,
  };

  factory SocialThread.fromMap(Map<String, dynamic> map) => SocialThread(
    host: map['host']?.toString() ?? '',
    viewer: map['viewer']?.toString() ?? '',
    list:
        SocialListType.fromWire(map['list']?.toString() ?? '') ??
        SocialListType.myThread,
    tid: map['tid']?.toString() ?? '',
    title: map['title']?.toString() ?? '',
    boardName: map['boardName']?.toString() ?? '',
    summary: map['summary']?.toString() ?? '',
    time: map['time']?.toString() ?? '',
    url: map['url']?.toString() ?? '',
    closed: map['closed'] as bool? ?? false,
    firstSeenAt: (map['firstSeenAt'] as num?)?.toInt() ?? 0,
    lastSeenAt: (map['lastSeenAt'] as num?)?.toInt() ?? 0,
    lastRunId: (map['lastRunId'] as num?)?.toInt() ?? 0,
  );
}
