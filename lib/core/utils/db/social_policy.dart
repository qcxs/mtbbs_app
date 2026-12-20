import 'package:mtbbs/core/utils/db/thread_cache_policy.dart' show viewerTag;
import 'package:mtbbs/core/utils/url/url_builder.dart';
import 'package:mtbbs/models/social_library.dart';

/// 本地资料库的纯策略（无 IO、无状态，便于单测）。
///
/// 这里只放"怎么归一、怎么算下一轮、什么情况才允许删数据"这类规则；
/// 读写编排在 `SocialLibraryService` / `SocialSyncService`。

/// 账号标识：与帖子缓存共用同一套归一规则（`uid:<uid>` / `guest`）。
String socialViewerTag(String uid) => viewerTag(uid);

/// 用户实体键：`{host}|{uid}`
String socialEntityKey(String host, String uid) => '$host|$uid';

/// 关系键：`{host}|{viewer}|{type}|{target}`
String socialEdgeKey(
  String host,
  String viewer,
  SocialListType type,
  String target,
) => '$host|$viewer|${type.wire}|$target';

/// 收藏键：`{host}|{viewer}|{tid}`
String socialFavoriteKey(String host, String viewer, String tid) =>
    '$host|$viewer|$tid';

/// 帖子键：`{host}|{viewer}|{list}|{tid}`
///
/// 同一帖可能同时出现在「我的帖子」与「最近回复」里，按列表分开存，
/// 各自独立做失效清理。
String socialThreadKey(
  String host,
  String viewer,
  SocialListType list,
  String tid,
) => '$host|$viewer|${list.wire}|$tid';

/// 同步状态键：`{host}|{viewer}|{type}`
String socialSyncKey(String host, String viewer, SocialListType type) =>
    '$host|$viewer|${type.wire}';

/// 从列表项构造用户实体（缺 uid 返回 null）。
SocialEntity? socialEntityFromItem({
  required String host,
  required Map<String, dynamic> item,
  required int now,
  SocialEntity? existing,
}) {
  final uid = item['uid']?.toString().trim() ?? '';
  if (uid.isEmpty) return null;
  final incoming = SocialEntity(
    host: host,
    uid: uid,
    username: item['username']?.toString() ?? '',
    avatar: item['avatar']?.toString() ?? '',
    note: item['note']?.toString() ?? '',
    from: item['from']?.toString() ?? '',
    followerCount: item['followerCount']?.toString() ?? '',
    followingCount: item['followingCount']?.toString() ?? '',
    recentAction: item['recentAction']?.toString() ?? '',
    userGroup: item['userGroup']?.toString() ?? '',
    credits: item['credits']?.toString() ?? '',
    hot: item['hot']?.toString() ?? '',
    firstSeenAt: existing?.firstSeenAt ?? now,
    lastSeenAt: now,
  );
  return existing == null ? incoming : existing.merge(incoming);
}

/// 从列表项构造关系（缺 uid 返回 null）。
SocialEdge? socialEdgeFromItem({
  required String host,
  required String viewer,
  required SocialListType type,
  required Map<String, dynamic> item,
  required int now,
  required int runId,
}) {
  final uid = item['uid']?.toString().trim() ?? '';
  if (uid.isEmpty) return null;
  return SocialEdge(
    host: host,
    viewer: viewer,
    type: type,
    target: uid,
    firstSeenAt: now,
    lastSeenAt: now,
    lastRunId: runId,
  );
}

/// 从收藏列表项构造条目（缺 tid 返回 null）。
SocialFavorite? socialFavoriteFromItem({
  required String host,
  required String viewer,
  required Map<String, dynamic> item,
  required int now,
  required int runId,
}) {
  final tid = item['tid']?.toString().trim() ?? '';
  if (tid.isEmpty) return null;
  return SocialFavorite(
    host: host,
    viewer: viewer,
    tid: tid,
    favid: item['favid']?.toString() ?? '',
    title: item['title']?.toString() ?? '',
    note: item['note']?.toString() ?? '',
    time: item['time']?.toString() ?? '',
    firstSeenAt: now,
    lastSeenAt: now,
    lastRunId: runId,
  );
}

/// 从「我的帖子 / 最近回复」列表项构造帖子记录（缺 tid 返回 null）。
///
/// 列表项来自 `ThreadItem.toJson()`：`threadId` 是 int，`time` / `title` /
/// `boardName` / `summary` / `threadUrl` 可能为空。
SocialThread? socialThreadFromItem({
  required String host,
  required String viewer,
  required SocialListType list,
  required Map<String, dynamic> item,
  required int now,
  required int runId,
}) {
  final tid = item['threadId']?.toString().trim() ?? '';
  if (tid.isEmpty) return null;
  return SocialThread(
    host: host,
    viewer: viewer,
    list: list,
    tid: tid,
    title: item['title']?.toString() ?? '',
    boardName: item['boardName']?.toString() ?? '',
    summary: item['summary']?.toString() ?? '',
    time: item['time']?.toString() ?? '',
    url: item['threadUrl']?.toString() ?? '',
    // 我的帖子 / 最近回复的列表项带标题状态徽标（已关闭 / 回收站…）
    closed: socialClosedFromItem(item),
    firstSeenAt: now,
    lastSeenAt: now,
    lastRunId: runId,
  );
}

/// 搜索词归一：去首尾空白、转小写。
String socialNormalizeQuery(String raw) => raw.trim().toLowerCase();

/// `@用户名` + 末尾空格：论坛会把 `@用户名 ` 自动转成 uid 链接。
///
/// 末尾空格是 Discuz 的识别条件，缺了不会变成提及，因此必须保留。
String socialUserMention(String username) => '@$username ';

/// 帖子 / 收藏引用：`[url=绝对地址]标题[/url]`。
///
/// 标题为空时用 `帖子 {tid}` 兜底，避免插入一个点不开的裸链接。
String socialThreadQuote({
  required String baseUrl,
  required String tid,
  required String title,
}) => '[url=${threadUrl(baseUrl, tid)}]'
    '${title.isEmpty ? '帖子 $tid' : title}[/url]';

bool socialEntityMatches(SocialEntity entity, String normalizedQuery) =>
    normalizedQuery.isEmpty || entity.searchText.contains(normalizedQuery);

bool socialFavoriteMatches(SocialFavorite fav, String normalizedQuery) =>
    normalizedQuery.isEmpty || fav.searchText.contains(normalizedQuery);

bool socialThreadMatches(SocialThread thread, String normalizedQuery) =>
    normalizedQuery.isEmpty || thread.searchText.contains(normalizedQuery);

/// 命中片段：截取 [normalizedQuery] 在 [text] 里前后各 [radius] 个字符。
///
/// 用途：解释"为什么这条命中"。例如「最近回复」按**回复正文**（`summary`）命中，
/// 卡片只显示标题，用户会以为搜错了；把上下文片段显示出来即可自证。
/// 未命中 / 空查询 / 空文本返回空串。
String socialMatchSnippet(
  String text,
  String normalizedQuery, {
  int radius = 24,
}) {
  if (text.isEmpty || normalizedQuery.isEmpty) return '';
  final at = text.toLowerCase().indexOf(normalizedQuery);
  if (at < 0) return '';
  final start = (at - radius).clamp(0, text.length);
  final end = (at + normalizedQuery.length + radius).clamp(0, text.length);
  final body = text
      .substring(start, end)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (body.isEmpty) return '';
  return '${start > 0 ? '…' : ''}$body${end < text.length ? '…' : ''}';
}

/// 失败退避：20s 起，指数增长，上限 2 小时。
int socialBackoffMs(int failCount) {
  final n = failCount.clamp(0, 10);
  final ms = 20000 * (1 << n);
  return ms > 2 * 3600 * 1000 ? 2 * 3600 * 1000 : ms;
}

/// 逐页间隔：库为空时积极抓取，有数据后放慢。
int socialPageIntervalMs({required bool coldStart}) =>
    coldStart ? 1500 : 4500;

/// 用户空闲门槛：库为空时只等 2.5s，有数据后等 9s。
int socialIdleThresholdMs({required bool coldStart}) =>
    coldStart ? 2500 : 9000;

/// 单轮最多抓多少页（防"hasMore 永远为真"导致死循环）。
const int kSocialMaxPagesPerRun = 500;

/// 增量追平的检查间隔：每 6 小时刷一次各列表的第 1 页
/// （遇到 0 新增就停，无变化时每列表只花 1 个请求）。
const int kSocialRefreshIntervalMs = 6 * 3600 * 1000;

/// 自动全量的最短间隔（距离上次完整同步）。
///
/// 这几类列表"新增在最前、删除极少"，全量只是清理陈旧项；
/// 30 天足够，平时靠增量追平。
const int kSocialFullRefreshIntervalMs = 30 * 24 * 3600 * 1000;

/// 是否该做一次全量（而不是增量）。
bool socialFullRefreshDue(int lastCompleteAt, int now) =>
    lastCompleteAt <= 0 || now - lastCompleteAt >= kSocialFullRefreshIntervalMs;

/// 本轮是否抓完。
///
/// 先看列表的页数上限（「最近回复」只抓前 5 页）；收藏只看 `hasMore`；
/// 其它列表优先用 `totalPages`，**拿不到总页数时退回 `hasMore`**
/// （个人空间帖子列表只渲染「下一页」，`totalPages` 恒为 1）。
bool socialRunComplete({
  required SocialListType type,
  required int page,
  required int totalPages,
  required bool hasMore,
}) {
  if (page >= kSocialMaxPagesPerRun) return true;
  if (type.maxPages > 0 && page >= type.maxPages) return true;
  if (type.kind == SocialItemKind.favorite) return !hasMore;
  if (totalPages > 1) return page >= totalPages;
  return !hasMore;
}

/// 是否允许做失效清理。
///
/// 只有"全量跑完 + 没出现过空页"才允许删：增量追平只覆盖到第一个 0 新增的
/// 页码，后面的页没看，不能据此判断"用户取关"。中断、失败、疑似验证页同样不删。
bool socialShouldPrune({
  required bool incremental,
  required bool runComplete,
  required bool sawEmptyPage,
}) => !incremental && runComplete && !sawEmptyPage;

/// 列表标题状态徽标里，哪些算"已关闭"（资料库搜索时把收藏隐藏）。
///
/// 与 `core/app/thread_parsers/parser_utils.dart` 的 `_titleStatusWords` 同源：
/// 只在**列表**上出现（收藏页模板不输出状态），所以这是"已知关闭"的唯一来源。
const Set<String> kSocialClosedStatusWords = {
  '回收站',
  '关闭',
  '已关闭',
  '审核中',
  '待审核',
  '已忽略',
};

/// 由标题状态徽标判断帖子是否已关闭（空 / null = 未关闭）。
bool socialThreadClosedFromLabels(Iterable<String>? labels) {
  if (labels == null) return false;
  for (final label in labels) {
    if (kSocialClosedStatusWords.contains(label.trim())) return true;
  }
  return false;
}

/// 帖子列表项 → `tid`（`ThreadItem.toJson()` 用 `threadId`）。
String socialTidFromItem(Map<String, dynamic> item) =>
    item['threadId']?.toString().trim() ?? '';

/// 帖子列表项 → 是否已关闭（读 `statusLabels`）。
bool socialClosedFromItem(Map<String, dynamic> item) {
  final raw = item['statusLabels'];
  if (raw is! List) return false;
  return socialThreadClosedFromLabels(raw.map((e) => e.toString()));
}

/// 搜索结果是否隐藏该帖子：已关闭的不显示，但**自己的帖子（我的帖子）除外**。
///
/// 「最近回复」里的关闭帖（例如被关闭的历史签到帖）属于别人的主题，照常过滤。
bool socialThreadHiddenFromSearch(SocialThread thread) =>
    thread.closed && thread.list != SocialListType.myThread;
