import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as htmlParser;
import 'package:mtbbs/core/app/nav/page_helper.dart';
import 'package:mtbbs/core/utils/format/string_utils.dart';

/// Discuz inajax 响应解析结果
class InajaxResult {
  final String cdataHtml;
  final dom.Document htmlDoc;

  InajaxResult(this.cdataHtml, this.htmlDoc);
}

/// 解析 Discuz inajax XML/CDATA 响应
/// 格式: <?xml...?><root><![CDATA[ HTML ]]></root>
InajaxResult? parseInajaxXml(String body) {  try {
    final cdataMatch = RegExp(r'<!\[CDATA\[([\s\S]*?)\]\]>').firstMatch(body);
    if (cdataMatch == null) return null;
    final cdataContent = cdataMatch.group(1)!.trim();
    if (cdataContent.isEmpty) return null;
    final htmlDoc = htmlParser.parse(cdataContent);
    return InajaxResult(cdataContent, htmlDoc);
  } catch (_) {
    return null;
  }
}

/// 提取 Discuz 表单的 formhash。
///
/// 一个页面的所有表单共用一个 formhash，取任意 `<input name="formhash">` 即可
/// （docs/07 #29）。**统一走这里**，不要再各写 `querySelector('input[name=…]')`
/// 或属性顺序敏感的正则（`value` 写在 `name` 前面时会取到空串）。
String formhashFromDoc(dom.Document doc) =>
    doc.querySelector('input[name="formhash"]')?.attributes['value'] ?? '';

/// 从 HTML 原文提取 formhash（无 DOM 时用；属性顺序无关）。
String formhashFromHtml(String html) {
  final parsed = formhashFromDoc(htmlParser.parse(html));
  if (parsed.isNotEmpty) return parsed;
  final tag = RegExp(
    r'<input\b[^>]*name=["\x27]formhash["\x27][^>]*>',
    caseSensitive: false,
  ).firstMatch(html)?.group(0);
  if (tag == null) return '';
  return RegExp(
        r'value=["\x27]([^"\x27]*)["\x27]',
        caseSensitive: false,
      ).firstMatch(tag)?.group(1) ??
      '';
}

// ============================================================
// 提交操作响应（统一解析）
// ============================================================

/// 统一提交操作结果
class SubmitResult {
  final bool success;
  final String message;

  /// 发帖/回复成功时从 redirect URL 中提取的 tid
  final String tid;

  /// 发帖/回复成功时从 redirect URL 中提取的 pid
  final String pid;

  /// 发帖/回复需要审核
  final bool needsApproval;

  const SubmitResult({
    required this.success,
    this.message = '',
    this.tid = '',
    this.pid = '',
    this.needsApproval = false,
  });
}

/// 解析 inajax XML 提交响应，统一处理各种 Discuz 响应格式
///
/// 检测顺序（优先级从高到低）：
/// 1. Discuz Mobile System Error（`#message li` 中的系统错误）
/// 2. `succeedhandle_` 标准成功（包含 tid/pid/needsApproval）
/// 3. `errorhandle_` 标准失败（克米模板 `errorhandle_('ok')` 作为成功）
/// 4. `showDialog(...)` 消息提示
/// 5. `#messagetext p` 文本（用 DOM textContent 提取，干净无标签）
/// 6. 去标签后文本兜底
SubmitResult parseSubmitResponse(String body) {
  final xml = parseInajaxXml(body);
  final cdata = xml?.cdataHtml ?? body;
  final doc = xml?.htmlDoc;

  // 1. Discuz Mobile System Error
  // 格式: <table id="container"><tr><td class="bodytext" id="message"><ul><li>错误信息</li></ul></td></tr></table>
  if (doc != null) {
    final sysError = doc.querySelector('#message li, .bodytext#message li');
    if (sysError != null) {
      return SubmitResult(
        success: false,
        message: extractElementText(sysError),
      );
    }
  }

  // 1.5 Discuz! System Error（重复评分等被系统拒绝）
  // 已评分场景在 fetchDialog 阶段就被"非表单"检测拦截，不会走到提交；
  // 这里仅做兜底，返回固定文案而非解析堆栈。
  if (cdata.contains('System Error')) {
    return const SubmitResult(success: false, message: '系统错误，请求被拒绝');
  }

  // 2. succeedhandle_ — Discuz 标准成功
  //    格式1: succeedhandle_('redirect', 'message')
  //    格式2: succeedhandle_('redirect', 'message', {params})（第 3 参为结构化字段）
  //    格式3: succeedhandle_rate('redirect', 'message', {})（带函数后缀）
  final successMatch = RegExp(
    r"succeedhandle_(?:\w+)?\('([^']+)',\s*'([^']*)'(?:,\s*(\{[^}]*\}))?",
  ).firstMatch(cdata);
  if (successMatch != null) {
    final redirect = successMatch.group(1) ?? '';
    final message = successMatch.group(2) ?? '';
    final params = successMatch.group(3) ?? '';
    // tid/pid 可能只在伪静态 redirect（thread-{tid}-…html，无 `tid=`）或第 3 参对象里。
    // 结构化对象最可靠（与站点 URL 风格无关），优先；再退到查询串与伪静态路径。
    final tid = _extractSubmitField(params, redirect, const [
      r"""['"]?tid['"]?\s*:\s*['"]?(\d+)""",
      r'[?&]tid=(\d+)',
      r'[?&]ptid=(\d+)', // mod=redirect&goto=findpost 回复场景
      r'thread-(\d+)', // 伪静态路径 thread-{tid}-{page}-…
    ]);
    final pid = _extractSubmitField(params, redirect, const [
      r"""['"]?pid['"]?\s*:\s*['"]?(\d+)""",
      r'[?&]pid=(\d+)',
      r'#pid(\d+)',
    ]);
    final needsApproval = message.contains('审核');
    return SubmitResult(
      success: true,
      message: message.isNotEmpty ? message : '操作成功',
      tid: tid,
      pid: pid,
      needsApproval: needsApproval,
    );
  }

  // 3. errorhandle_ — Discuz 标准错误 / 克米模板特例
  final errorMatch = RegExp(r"errorhandle_\('([^']+)'").firstMatch(cdata);
  if (errorMatch != null) {
    final msg = errorMatch.group(1) ?? '';
    if (msg == 'ok' || msg == 'OK') {
      return const SubmitResult(success: true, message: '操作成功');
    }
    // "已评价"是点赞 toggle 的确认信息，视为成功
    if (msg.contains('已评价') || msg.contains('评价指数')) {
      return SubmitResult(success: true, message: msg);
    }
    return SubmitResult(success: false, message: msg);
  }

  // 4. showDialog 消息
  final dialogMatch = RegExp(r"showDialog\('([^']+)'\)").firstMatch(cdata);
  if (dialogMatch != null) {
    return SubmitResult(success: true, message: dialogMatch.group(1) ?? '操作成功');
  }

  // 5. #messagetext p — 用 DOM textContent 提取干净文本
  if (doc != null) {
    final msgText = doc.getElementById('messagetext');
    if (msgText != null) {
      final text = extractElementText(msgText);
      if (text.isNotEmpty) {
        if (text == 'ok' || text == 'OK') {
          return const SubmitResult(success: true, message: '操作成功');
        }
        if (text.contains('成功') ||
            text.contains('感谢') ||
            text.contains('已评价')) {
          return SubmitResult(success: true, message: text);
        }
        if (text.contains('抱歉') ||
            text.contains('无权') ||
            text.contains('没有权限')) {
          return SubmitResult(success: false, message: text);
        }
        return SubmitResult(success: false, message: text);
      }
    }

    // 也试一下 .comiis_tip dt 内的文本（克米模板的通用提示）
    final tipText = doc.querySelector('.comiis_tip dt');
    if (tipText != null) {
      final text = extractElementText(tipText);
      if (text.isNotEmpty && text != 'ok' && text != 'OK') {
        if (text.contains('成功') || text.contains('感谢')) {
          return SubmitResult(success: true, message: text);
        }
        return SubmitResult(success: false, message: text);
      }
    }
  }

  // 6. 去标签后文本兜底
  final clean = stripTags(cdata).trim();
  if (clean.isNotEmpty) {
    if (clean == 'ok' || clean == 'OK') {
      return const SubmitResult(success: true, message: '操作成功');
    }
    if (clean.contains('成功') || clean.contains('感谢') || clean.contains('已评价')) {
      return SubmitResult(success: true, message: clean);
    }
    if (clean.contains('抱歉') ||
        clean.contains('无权') ||
        clean.contains('没有权限')) {
      return SubmitResult(success: false, message: clean);
    }
    return SubmitResult(success: false, message: clean);
  }

  return const SubmitResult(success: false, message: '未知响应');
}

/// 从提交响应的结构化字段 [structured]（`succeedhandle_` 第 3 参 JS 对象）
/// 与 [url]（redirect 地址）中按优先级提取数字字段。
///
/// 先整体扫 [structured]，再整体扫 [url]；每个来源内按 [patterns] 顺序取首个命中。
/// 均未命中返回空串。
String _extractSubmitField(String structured, String url, List<String> patterns) {
  for (final source in [structured, url]) {
    if (source.isEmpty) continue;
    for (final p in patterns) {
      final g = RegExp(p).firstMatch(source)?.group(1);
      if (g != null && g.isNotEmpty) return g;
    }
  }
  return '';
}
