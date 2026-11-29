/// 用户个人资料强类型模型
///
/// 对应 home.php?mod=space&uid={uid}&do=profile 返回的个人资料。
import 'package:mtbbs/core/utils/format/string_utils.dart';

class UserProfile {
  // === 基本信息 ===
  final String uid;
  final String nickname;
  final String avatar;
  final String spaceUrl;
  final bool online;
  final bool emailVerified;
  final String signature;
  final String customTitle;

  /// 等级文本（如 `Lv.8`）——克米移动模板独有，PC 模板为空
  final String level;

  /// 当前登录用户是否已关注（收听）该用户
  final bool followed;

  /// 关注所需 formhash（仅未关注时有值；已关注时为空）
  final String followHash;

  // === 勋章 ===
  final List<Medal> medals;

  // === 统计概览 ===
  // 可空：null = 当前数据源未提供该字段，供"按数据源差异渲染"用（0 是合法值）
  final int? friends;
  final int? replies;
  final int? threads;
  final int? shares;

  // === 社交（克米移动模板独有）===
  final int? following;
  final int? followers;
  final int? popularity;

  // === 详细资料 ===
  final String qq;
  final String gender;
  final String birthday;
  final String occupation;
  final String realName;
  final String residence;
  final String birthplace;

  // === 活动概况 ===
  final String userGroup;
  final String adminGroup;
  final String onlineTime;
  final String registerTime;
  final String lastVisit;
  final String registerIp;
  final String lastVisitIp;
  final String lastActivityTime;
  final String lastPostTime;
  final String timezone;

  // === 积分 ===
  final int credits;
  final int reputation;
  final int goldCoins;
  final int credit;
  final String usedSpace;

  const UserProfile({
    this.uid = '',
    this.nickname = '',
    this.avatar = '',
    this.spaceUrl = '',
    this.online = false,
    this.emailVerified = false,
    this.signature = '',
    this.customTitle = '',
    this.level = '',
    this.followed = false,
    this.followHash = '',
    this.medals = const [],
    this.friends,
    this.replies,
    this.threads,
    this.shares,
    this.following,
    this.followers,
    this.popularity,
    this.qq = '',
    this.gender = '',
    this.birthday = '',
    this.occupation = '',
    this.realName = '',
    this.residence = '',
    this.birthplace = '',
    this.userGroup = '',
    this.adminGroup = '',
    this.onlineTime = '',
    this.registerTime = '',
    this.lastVisit = '',
    this.registerIp = '',
    this.lastVisitIp = '',
    this.lastActivityTime = '',
    this.lastPostTime = '',
    this.timezone = '',
    this.credits = 0,
    this.reputation = 0,
    this.goldCoins = 0,
    this.credit = 0,
    this.usedSpace = '',
  });

  /// 从 space API 返回的 profile Map 构建
  factory UserProfile.fromMap(Map<String, dynamic> p) {
    final stats = (p['stats'] as Map<String, dynamic>?) ?? {};
    final details = (p['details'] as Map<String, dynamic>?) ?? {};
    final activity = (p['activity'] as Map<String, dynamic>?) ?? {};
    final points = (p['points'] as Map<String, dynamic>?) ?? {};
    final medalsList = (p['medals'] as List<dynamic>?) ?? [];

    return UserProfile(
      uid: _s(p['uid']),
      nickname: _s(p['nickname']),
      avatar: _s(p['avatar']),
      spaceUrl: _s(p['spaceUrl']),
      online: p['online'] as bool? ?? false,
      emailVerified: p['emailVerified'] as bool? ?? false,
      signature: _s(p['signature']),
      customTitle: _s(p['customTitle']),
      level: _s(p['level']),
      followed: p['followed'] == true,
      followHash: _s(p['followHash']),
      medals: medalsList
          .map((m) => Medal.fromMap(m as Map<String, dynamic>))
          .toList(),
      friends: _iOpt(stats['friends']),
      replies: _iOpt(stats['replies']),
      threads: _iOpt(stats['threads']),
      shares: _iOpt(stats['shares']),
      following: _iOpt(p['following'] ?? stats['following']),
      followers: _iOpt(p['followers'] ?? stats['followers']),
      popularity: _iOpt(p['popularity'] ?? stats['popularity']),
      qq: _s(details['qq']),
      gender: _s(details['gender']),
      birthday: _s(details['birthday']),
      occupation: _s(details['occupation']),
      realName: _s(details['realName']),
      residence: _s(details['residence']),
      birthplace: _s(details['birthplace']),
      userGroup: _s(activity['userGroup']),
      adminGroup: _s(activity['adminGroup']),
      onlineTime: _s(activity['onlineTime']),
      registerTime: _s(activity['registerTime']),
      lastVisit: _s(activity['lastVisit']),
      registerIp: _s(activity['registerIp']),
      lastVisitIp: _s(activity['lastVisitIp']),
      lastActivityTime: _s(activity['lastActivityTime']),
      lastPostTime: _s(activity['lastPostTime']),
      timezone: _s(activity['timezone']),
      credits: _i(points['credits']),
      reputation: _i(points['reputation']),
      goldCoins: _i(points['goldCoins']),
      credit: _i(points['credit']),
      usedSpace: _s(points['usedSpace']),
    );
  }

  Map<String, dynamic> toMap() => {
    'uid': uid,
    'nickname': nickname,
    'avatar': avatar,
    'spaceUrl': spaceUrl,
    'online': online,
    'emailVerified': emailVerified,
    'signature': signature,
    'customTitle': customTitle,
    'level': level,
    'followed': followed,
    'followHash': followHash,
    'medals': medals.map((m) => m.toMap()).toList(),
    'stats': {
      'friends': friends,
      'replies': replies,
      'threads': threads,
      'shares': shares,
    },
    'following': following,
    'followers': followers,
    'popularity': popularity,
    'details': {
      'qq': qq,
      'gender': gender,
      'birthday': birthday,
      'occupation': occupation,
      'realName': realName,
      'residence': residence,
      'birthplace': birthplace,
    },
    'activity': {
      'userGroup': userGroup,
      'adminGroup': adminGroup,
      'onlineTime': onlineTime,
      'registerTime': registerTime,
      'lastVisit': lastVisit,
      'lastVisitIp': lastVisitIp,
      'registerIp': registerIp,
      'lastActivityTime': lastActivityTime,
      'lastPostTime': lastPostTime,
      'timezone': timezone,
    },
    'points': {
      'credits': credits,
      'reputation': reputation,
      'goldCoins': goldCoins,
      'credit': credit,
      'usedSpace': usedSpace,
    },
  };

  static String _s(dynamic v) => v?.toString() ?? '';
  static int _i(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    return parseIntWithComma(v);
  }

  /// 可空整型：字段缺失/空串 → null（区别于合法值 0）
  static int? _iOpt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    return parseIntWithComma(s);
  }
}

/// 勋章模型
class Medal {
  final String name;
  final String icon;

  const Medal({required this.name, required this.icon});

  factory Medal.fromMap(Map<String, dynamic> m) =>
      Medal(name: _s(m['name']), icon: _s(m['icon']));

  Map<String, dynamic> toMap() => {'name': name, 'icon': icon};

  static String _s(dynamic v) => v?.toString() ?? '';
}
