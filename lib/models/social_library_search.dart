part of 'social_library.dart';

/// 本地搜索结果类型。
enum SocialHitKind { user, favorite, thread }

class SocialSearchHit {
  const SocialSearchHit({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle = '',
    this.avatar = '',
    this.time = '',
    this.snippet = '',
    this.lists = const <SocialListType>{},
  });

  final SocialHitKind kind;

  /// 用户 = uid；收藏 / 帖子 = tid
  final String id;
  final String title;
  final String subtitle;
  final String avatar;

  /// 帖子时间（原文）；用户为空
  final String time;

  /// 命中片段（关键词在**摘要/回复正文**里的上下文）。
  ///
  /// 标题里看不出来的命中（如"最近回复"按回复内容命中）靠它解释，空串 = 不需要展示。
  final String snippet;
  final Set<SocialListType> lists;

  /// 来源标签（如「关注 / 粉丝」）；无来源时为空串。
  String get listLabel => lists.map((t) => t.label).join(' / ');

  /// 命中片段展示行（带「回复 / 内容」前缀）；无片段时为空串。
  String get snippetLine {
    if (snippet.isEmpty) return '';
    return '${lists.contains(SocialListType.myReply) ? '回复' : '内容'}：$snippet';
  }
}
