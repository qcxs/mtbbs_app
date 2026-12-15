import 'package:html/dom.dart' as dom;
import 'package:mtbbs/api/helpers.dart';
import 'package:mtbbs/core/app/nav/page_helper.dart';
import 'package:mtbbs/core/parser/notice_segments.dart';
import 'package:mtbbs/core/utils/logger.dart';

/// 提醒条目的容器选择器：已处理提醒 + 两种待处理行（见 [parseResponse] 注释）
const _itemSelector =
    'dl[id^="notice_"], dl[id^="pokeQuery_"], dl[id^="pendingFriend_"]';

/// 提醒 HTML 解析（`do=notice` 各视图通用）
///
/// 解析 `home.php?mod=space&do=notice&view={system|manage|interactive|mypost}` 页面
/// ——各视图共用同一张模板与 DOM 结构，差别只在正文内容：
/// - `system`：评分 / 操作等系统通知
/// - `manage`：管理工作待办（正文是 `admin.php` 处理链接），或举报处理反馈
///   （正文含 `space-uid-` 用户链接，并以 `<br>` 分行）
/// - `interactive`：坛友互动（留言 / 打招呼 / 好友…）
///
/// 条目正文千变万化（几十套消息模板），统一交给
/// [extractNoticeSegments] 递归解析，避免任一类模板丢内容。
///
/// 每条提醒的 DOM 结构：
/// ```html
/// <dl class="cl" notice="6739069" id="notice_6739069">
///   <dd class="m avt mbn">
///     <img src="...systempm.png" alt="systempm">
///   </dd>
///   <dt>
///     <span class="xg1 xw0"><span title="2026-7-16 04:50">3 天前</span></span>
///   </dt>
///   <dd class="ntc_body">
///     您在主题 <a href="...ptid=169295" target="_blank">帖子标题</a> 的帖子被
///     <a href="...space-uid-xxx.html">用户名</a> 评分 金币 +1
///   </dd>
/// </dl>
/// ```
///
/// **待处理行是另外两套 id**（已处理提醒才是 `notice_{id}`），结构一致：
/// `dl#pokeQuery_{uid}`（打招呼待回）/ `dl#pendingFriend_{uid}`（好友申请待批），
/// 正文尾部多出「回打招呼 / 忽略 / 批准申请」这类 `spacecp` 动作链接，
/// 见 [_splitPendingActions]。

Map<String, dynamic> parseResponse(String body, int statusCode) {
  final pre = prepareDoc(body, statusCode);
  if (pre.error != null) return pre.error!;
  final doc = pre.doc!;

  final items = <Map<String, dynamic>>[];
  final dls = doc.querySelectorAll(_itemSelector);

  for (final dl in dls) {
    final item = _parseItem(dl);
    if (item != null) items.add(item);
  }

  return {
    'success': true,
    'items': items,
    'count': items.length,
    '_health': const {'parser': 'notice', 'missing': <String>[]},
    ...pagedFields(doc),
    // 页面自带导航：站点实际有哪些视图 / 子类型（用于裁剪 Tab，见 parseNoticeNav）
    'nav': parseNoticeNav(doc),
  };
}

Map<String, dynamic>? _parseItem(dom.Element dl) {
  try {
    final id = dl.attributes['id'] ?? '';
    // 待处理行的主键在 id 前缀里（`pokeQuery_` / `pendingFriend_`），
    // 三条路径的真值都在 `notice` 属性上。
    final noticeId =
        dl.attributes['notice'] ??
        (id.startsWith('notice_') ? id.substring(7) : '');
    final pending = _pendingKindOf(id);
    final time = noticeTime(dl);

    // 对方头像 uid（interactive/mypost 是对方头像；system/manage 为系统图标 → 空）
    final avatarUid = noticeAvatarUid(dl);

    final bodyEl = dl.querySelector('dd.ntc_body');
    if (bodyEl == null) return null;

    // 保留完整 bodyHtml（含 quote 留言）供内联渲染
    final bodyHtml = bodyEl.nodes.map((n) {
      if (n is dom.Element) return n.outerHtml;
      if (n is dom.Text) return n.text;
      return n.toString();
    }).join();

    var segments = extractNoticeSegments(bodyEl);
    // 待处理行：把尾部的「回打招呼 / 批准申请」摘成 actions（破坏性动作丢弃）
    var actions = const <Map<String, dynamic>>[];
    if (pending.isNotEmpty) {
      final split = _splitPendingActions(segments);
      segments = split.segments;
      actions = split.actions;
    }

    // 纯文本兜底（去掉 quote 内容），供旧字段使用
    final bodyTextClone = bodyEl.clone(true);
    bodyTextClone
        .querySelectorAll('.quote, blockquote')
        .forEach((e) => e.remove());
    final fullText = sanitizeText(bodyTextClone.text);

    // 用户名 / uid / 帖子链接：从结构化段落里回取，避免与渲染口径不一致
    String username = '';
    String userUid = '';
    String threadTitle = '';
    String threadUrl = '';
    for (final seg in segments) {
      final type = seg['type'] as String?;
      if (type == 'user') {
        if (username.isEmpty) {
          username = seg['text'] as String? ?? '';
          userUid = seg['uid'] as String? ?? '';
        }
      } else if (type == 'thread' && threadUrl.isEmpty) {
        threadUrl = seg['url'] as String? ?? '';
        threadTitle = seg['text'] as String? ?? '';
      }
    }

    return {
      'noticeId': noticeId,
      'time': time.text,
      'timeTitle': time.title,
      // 待处理行去掉动作链接后的正文（动作见 actions，不重复算进正文）
      'message': pending.isEmpty ? fullText : _segmentsText(segments),
      'bodyHtml': bodyHtml,
      'segments': segments,
      'actions': actions,
      'pending': pending,
      'avatarUid': avatarUid,
      'fromNum': noticeHasFromNum(dl),
      // 兼容字段（同一条正文，旧调用方仍在读）
      'threadTitle': threadTitle,
      'threadUrl': threadUrl,
      'username': username,
      'userUid': userUid,
    };
  } catch (e) {
    AppLogger.w('PARSE', 'notice item parse error: $e');
    return null;
  }
}

/// 待处理行的类型（`''` 表示普通提醒）
String _pendingKindOf(String id) {
  if (id.startsWith('pokeQuery_')) return 'poke';
  if (id.startsWith('pendingFriend_')) return 'friend';
  return '';
}

/// 把待处理行正文尾部的动作链接摘成 `actions`。
///
/// 正文形如 `ptr: 微笑, 说:… <a>回打招呼</a>|<a>忽略</a>`：动作不是内容，
/// 混在段落里会被当普通链接渲染，其中「忽略 / 删除」还是点一下就生效的
/// 破坏性 GET，直接丢弃不给入口。
({List<Map<String, dynamic>> segments, List<Map<String, dynamic>> actions})
_splitPendingActions(List<Map<String, dynamic>> segments) {
  final kept = <Map<String, dynamic>>[];
  final actions = <Map<String, dynamic>>[];
  for (final seg in segments) {
    if (seg['type'] == 'thread' && seg['kind'] == 'action') {
      final url = seg['url'] as String? ?? '';
      if (!_isDestructiveAction(url)) {
        actions.add({'label': seg['text'] ?? '', 'url': url});
      }
      continue;
    }
    // 动作之间的 `|` 分隔符（动作全部摘掉后只剩一个孤零零的竖线）
    if (seg['type'] == 'text' && (seg['text'] as String? ?? '').trim() == '|') {
      continue;
    }
    kept.add(seg);
  }
  while (kept.isNotEmpty && kept.last['type'] == 'br') {
    kept.removeLast();
  }
  return (segments: kept, actions: actions);
}

/// 「忽略 / 删除」这类动作点一下就生效，不给 App 内入口
bool _isDestructiveAction(String url) =>
    url.contains('op=ignore') ||
    url.contains('op=del') ||
    url.contains('handlekey=noticeignore');

/// 把段落拼回纯文本（用于待处理行的 `message`）
String _segmentsText(List<Map<String, dynamic>> segments) {
  final buf = StringBuffer();
  for (final seg in segments) {
    if (seg['type'] == 'br') {
      buf.write('\n');
    } else {
      buf.write(seg['text'] ?? '');
    }
  }
  return buf.toString().replaceAll(RegExp(r'[ \t]+'), ' ').trim();
}
