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
    firstSeenAt: (map['firstSeenAt'] as num?)?.toInt() ?? 0,
    lastSeenAt: (map['lastSeenAt'] as num?)?.toInt() ?? 0,
    lastRunId: (map['lastRunId'] as num?)?.toInt() ?? 0,
  );
}
