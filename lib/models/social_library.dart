/// 本地资料库模型：关注 / 粉丝 / 好友 / 收藏 的本地快照。
///
/// 与帖子缓存（`thread_snapshot.dart`）同属"可重建的派生数据"：服务端才是唯一
/// 真相，本地库只用于跨页搜索与离线查看，**允许小范围偏差**（翻页期间列表变化
/// 会造成个别条目缺失或多出，下次同步自愈）。
///
/// 按用途分三个 part（保持单一 import 路径 `models/social_library.dart`）：
/// - 本文件：列表类型 + 用户实体 / 关系；
/// - `social_library_items.dart`：收藏 / 我的帖子 / 最近回复条目；
/// - `social_library_sync.dart`：同步状态与统计；
/// - `social_library_search.dart`：本地搜索结果。
library;

part 'social_library_items.dart';
part 'social_library_search.dart';
part 'social_library_sync.dart';

/// 列表里的条目类型（决定写到哪张表、搜索怎么呈现）。
enum SocialItemKind {
  /// 用户（关注 / 粉丝 / 好友）
  user,

  /// 收藏的帖子
  favorite,

  /// 自己发过 / 回复过的帖子
  thread,
}

/// 可本地化的列表。
enum SocialListType {
  following('关注', 'following', SocialItemKind.user, 0),
  follower('粉丝', 'follower', SocialItemKind.user, 0),
  friend('好友', 'friend', SocialItemKind.user, 0),
  favorite('收藏', 'favorite', SocialItemKind.favorite, 0),
  myThread('我的帖子', 'mythread', SocialItemKind.thread, 0),
  myReply('最近回复', 'myreply', SocialItemKind.thread, 5);

  const SocialListType(this.label, this.wire, this.kind, this.maxPages);

  /// 中文名（UI）
  final String label;

  /// 与存储一致的标识（不直接等于 URL 参数）
  final String wire;

  final SocialItemKind kind;

  /// 单轮最多抓多少页；0 = 不限制（抓到末页为止）
  ///
  /// 「最近回复」按需求只保留最近活动的前 5 页。
  final int maxPages;

  /// true = 用户列表（关注/粉丝/好友）
  bool get isUserList => kind == SocialItemKind.user;

  /// true = 帖子列表（我的帖子 / 最近回复）
  bool get isThread => kind == SocialItemKind.thread;

  static SocialListType? fromWire(String wire) {
    for (final t in values) {
      if (t.wire == wire) return t;
    }
    return null;
  }
}

/// 用户实体：同一 uid 在关注 / 粉丝 / 好友里只存一份。
class SocialEntity {
  const SocialEntity({
    required this.host,
    required this.uid,
    this.username = '',
    this.avatar = '',
    this.note = '',
    this.from = '',
    this.followerCount = '',
    this.followingCount = '',
    this.recentAction = '',
    this.userGroup = '',
    this.credits = '',
    this.hot = '',
    required this.firstSeenAt,
    required this.lastSeenAt,
  });

  final String host;
  final String uid;
  final String username;
  final String avatar;

  /// 备注（仅「我关注的人」页有）
  final String note;
  final String from;
  final String followerCount;
  final String followingCount;
  final String recentAction;
  final String userGroup;
  final String credits;
  final String hot;
  final int firstSeenAt;
  final int lastSeenAt;

  /// 本地搜索文本（小写）：用户名 / 备注 / uid。
  String get searchText => '$username $note $uid'.toLowerCase();

  /// 合并：新数据非空字段覆盖旧值，首次见到时间保持不变。
  SocialEntity merge(SocialEntity incoming) => SocialEntity(
    host: host,
    uid: uid,
    username: incoming.username.isNotEmpty ? incoming.username : username,
    avatar: incoming.avatar.isNotEmpty ? incoming.avatar : avatar,
    note: incoming.note.isNotEmpty ? incoming.note : note,
    from: incoming.from.isNotEmpty ? incoming.from : from,
    followerCount: incoming.followerCount.isNotEmpty
        ? incoming.followerCount
        : followerCount,
    followingCount: incoming.followingCount.isNotEmpty
        ? incoming.followingCount
        : followingCount,
    recentAction: incoming.recentAction.isNotEmpty
        ? incoming.recentAction
        : recentAction,
    userGroup: incoming.userGroup.isNotEmpty ? incoming.userGroup : userGroup,
    credits: incoming.credits.isNotEmpty ? incoming.credits : credits,
    hot: incoming.hot.isNotEmpty ? incoming.hot : hot,
    firstSeenAt: firstSeenAt,
    lastSeenAt: incoming.lastSeenAt,
  );

  Map<String, Object?> toMap() => {
    'host': host,
    'uid': uid,
    'username': username,
    'avatar': avatar,
    'note': note,
    'from': from,
    'followerCount': followerCount,
    'followingCount': followingCount,
    'recentAction': recentAction,
    'userGroup': userGroup,
    'credits': credits,
    'hot': hot,
    'firstSeenAt': firstSeenAt,
    'lastSeenAt': lastSeenAt,
  };

  factory SocialEntity.fromMap(Map<String, dynamic> map) => SocialEntity(
    host: map['host']?.toString() ?? '',
    uid: map['uid']?.toString() ?? '',
    username: map['username']?.toString() ?? '',
    avatar: map['avatar']?.toString() ?? '',
    note: map['note']?.toString() ?? '',
    from: map['from']?.toString() ?? '',
    followerCount: map['followerCount']?.toString() ?? '',
    followingCount: map['followingCount']?.toString() ?? '',
    recentAction: map['recentAction']?.toString() ?? '',
    userGroup: map['userGroup']?.toString() ?? '',
    credits: map['credits']?.toString() ?? '',
    hot: map['hot']?.toString() ?? '',
    firstSeenAt: (map['firstSeenAt'] as num?)?.toInt() ?? 0,
    lastSeenAt: (map['lastSeenAt'] as num?)?.toInt() ?? 0,
  );
}

/// 用户关系：谁（viewer）与谁（target）在哪个列表里。
class SocialEdge {
  const SocialEdge({
    required this.host,
    required this.viewer,
    required this.type,
    required this.target,
    required this.firstSeenAt,
    required this.lastSeenAt,
    required this.lastRunId,
    this.active = true,
  });

  final String host;
  final String viewer;
  final SocialListType type;

  /// 目标 uid
  final String target;
  final int firstSeenAt;
  final int lastSeenAt;

  /// 写入时所属的同步轮次（0 = 页面浏览触发，不属于任何轮次）
  final int lastRunId;
  final bool active;

  Map<String, Object?> toMap() => {
    'host': host,
    'viewer': viewer,
    'type': type.wire,
    'target': target,
    'firstSeenAt': firstSeenAt,
    'lastSeenAt': lastSeenAt,
    'lastRunId': lastRunId,
    'active': active,
  };

  factory SocialEdge.fromMap(Map<String, dynamic> map) {
    final type =
        SocialListType.fromWire(map['type']?.toString() ?? '') ??
        SocialListType.following;
    return SocialEdge(
      host: map['host']?.toString() ?? '',
      viewer: map['viewer']?.toString() ?? '',
      type: type,
      target: map['target']?.toString() ?? '',
      firstSeenAt: (map['firstSeenAt'] as num?)?.toInt() ?? 0,
      lastSeenAt: (map['lastSeenAt'] as num?)?.toInt() ?? 0,
      lastRunId: (map['lastRunId'] as num?)?.toInt() ?? 0,
      active: map['active'] as bool? ?? true,
    );
  }
}
