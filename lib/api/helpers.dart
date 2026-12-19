import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:mtbbs/core/app/runtime/event_bus.dart';
import 'package:mtbbs/core/app/nav/page_helper.dart';
import 'package:mtbbs/core/parser/parse_diagnostics.dart';
import 'package:mtbbs/core/parser/rules/parser_capture.dart';
import 'package:mtbbs/core/parser/rules/rule_override.dart';
import 'package:mtbbs/core/parser/thread_parser.dart';
import 'package:mtbbs/core/utils/logger.dart';

/// 从 Dio Response 中安全解码响应体
String safeDecode(Response<String> resp) => resp.data ?? '';

/// 响应的**最终地址**（保证是绝对 URI）
///
/// `Response.realUri` 直接取 `redirects.last.location`，而 Discuz 的 302 常返回
/// **相对** Location（如 `search.php?mod=forum&searchid=346&…`）：此时取不到
/// scheme，`.origin` 会抛 `Bad state: Cannot use origin without a scheme`，
/// `.host` 也会是空串（规则 host 匹配、解析诊断归属全失效）。
/// 凡是需要 host / origin / 完整地址，一律用它，不要直接用 `realUri`。
Uri finalUri(Response<dynamic> resp) {
  final real = resp.realUri;
  if (real.hasScheme) return real;
  final base = resp.requestOptions.uri;
  return base.hasScheme ? base.resolveUri(real) : real;
}

/// 帖子列表页解析（版块列表 / 导读共用）。
///
/// 从完整 HTML 页面中提取帖子列表与分页，复用 thread_parser 解析帖子列表。
/// 容器不存在时返回空列表（`_health.parser = 'skipped'`）；
/// 容器存在却解析不出帖子时给出健康告警（结构可能变了，不报错——见下）。
Map<String, dynamic> parseThreadListPage(String body, int statusCode) {
  final pre = prepareDoc(body, statusCode);
  if (pre.error != null) return pre.error!;
  final doc = pre.doc!;

  final pg = pagedFields(doc);

  // 检测是否包含帖子列表（兼容三种模板）
  final hasThreadList =
      doc.querySelector(
        '[class*="forumlist_li"], #threadlist, [class*="comiis_postlist"]',
      ) !=
      null;

  if (!hasThreadList) {
    return {
      'success': true,
      'threads': <Map<String, dynamic>>[],
      'count': 0,
      'currentPage': pg['currentPage'],
      'totalPages': pg['totalPages'],
      'hasMore': false,
      '_health': const {'parser': 'skipped', 'missing': <String>[]},
    };
  }

  // 复用已解析的 DOM：列表页动辄上百 KB，别再全文 parse 一遍
  final info = parseThreadListInfo(body, doc: doc);
  final threads = info.items;

  return {
    'success': true,
    'threads': threads.map((t) => t.toJson()).toList(),
    'count': threads.length,
    'currentPage': pg['currentPage'],
    'totalPages': pg['totalPages'],
    'hasMore': pg['hasMore'],
    '_health': {
      'parser': info.parser,
      // 容器存在却解析不出帖子 = 结构可能变了（区别于"版块确实没帖子"）。
      // 这里只告警不报错：空列表无法与"真的没帖子"区分，误报一个错误页更糟。
      'missing': (threads.isEmpty && hasThreadList)
          ? const ['列表容器存在但未解析出帖子']
          : const <String>[],
    },
  };
}

/// 标准分页字段：`{currentPage, totalPages, hasMore}`
///
/// parse 层返回结构里用 `...pagedFields(doc)` 展开，统一避免各文件重复同一段样板代码。
///
/// **`totalPages = 0` 表示未知**：个人空间帖子列表（我的帖子/最近回复）只渲染
/// 「上一页/下一页」，拿不到总页数；这时不要用 1 冒充——调用方会以为真的只有一页。
/// `hasMore` 才是"还有下一页"的可靠信号（见 [hasNextPage]）。
Map<String, dynamic> pagedFields(dom.Document doc) {
  final pagination = extractPagination(doc, honestUnknown: true);
  final currentPage = pagination['currentPage'] ?? 1;
  final totalPages = pagination['totalPages'] ?? 0;
  return {
    'currentPage': currentPage,
    'totalPages': totalPages,
    'hasMore':
        (totalPages > 0 && currentPage < totalPages) || hasNextPage(doc),
  };
}

/// 取 API 结果的错误文案：成功返回 `null`，失败优先用服务端 message，
/// 兜底「加载失败」。
///
/// 页面里统一写成：
/// ```dart
/// final err = apiErrorText(result);
/// if (err != null) {
///   setState(() { _error = err; _isLoading = false; });
///   return;
/// }
/// ```
String? apiErrorText(Map<String, dynamic> result) =>
    result['success'] == true ? null : (result['message'] as String? ?? '加载失败');

/// parse.dart 统一前置：HTTP 状态码校验 + 解析 DOM + Discuz 错误页/登录页检测。
///
/// 失败时 [error] 非空，应直接作为 `parseResponse` 的返回值；
/// 通过时 [doc] 非空，可继续解析。
///
/// 用法：
/// ```dart
/// final pre = prepareDoc(body, statusCode);
/// if (pre.error != null) return pre.error!;
/// final doc = pre.doc!;
/// ```
({dom.Document? doc, Map<String, dynamic>? error}) prepareDoc(
  String body,
  int statusCode, {
  String? contentType,
}) {
  if (statusCode != 200) {
    return (
      doc: null,
      error: {'success': false, 'message': 'HTTP $statusCode'},
    );
  }
  final doc = html_parser.parse(body);
  final pageError = checkPageError(doc, body);
  if (pageError.isError) {
    return (
      doc: null,
      error: {
        'success': false,
        'message': pageError.message ?? '页面错误',
        'loginRequired': pageError.loginRequired,
      },
    );
  }
  // 未知拦截页（人机验证 / 防火墙）：既不是 Discuz 错误页，也不是能用的论坛页。
  // Dio 拦截器已尝试过自动恢复（弹窗验证 + 重放）；到这里说明未恢复，给出可读提示。
  // content-type 缺省按 HTML 处理 —— prepareDoc 只服务"整页 HTML"类解析器。
  if (looksLikeInterstitialPage(body, contentType ?? 'text/html')) {
    AppLogger.w('PARSE', '响应疑似拦截页（${body.length}B），非论坛页结构');
    return (
      doc: null,
      error: {
        'success': false,
        'message': '页面被拦截，可能需要人机验证',
        'interstitial': true,
      },
    );
  }
  return (doc: doc, error: null);
}

/// 解析响应并自动输出解析日志
///
/// 自动提取关键摘要 + 列表数据前 3 项。debug 模式输出，release 零开销。
/// 所有 export 层统一使用此函数替代手写的 parseResponse 调用。
///
/// [parseFn] 接收 (body, statusCode)，返回解析结果 Map。
/// 如果 parse 函数有其他参数，用闭包包装：
/// ```dart
/// parseWithLog(resp, (b, s) => parse.parseResponse(b, s, extra: val));
/// ```
///
/// [ruleTarget]（可选）：声明该调用属于哪个可热替换目标（见
/// `ParserRuleTargets`）。存在生效规则时先用规则产出**同契约** JSON；
/// 规则缺失或执行失败则回退 [parseFn]。
T parseWithLog<T>(
  Response<String> resp,
  T Function(String body, int statusCode) parseFn, {
  String? ruleTarget,
}) {
  final body = safeDecode(resp);
  // 供 MCP 解析实验室取"刚刚失败的那个真实页面"（不落盘，见 ParserCaptureStore）
  if (ruleTarget != null) {
    ParserCaptureStore.instance.record(
      target: ruleTarget,
      host: finalUri(resp).host,
      path: resp.requestOptions.path,
      html: body,
      statusCode: resp.statusCode ?? 0,
    );
  }
  final result =
      _applyRuleOverride<T>(resp, body, ruleTarget) ??
      parseFn(body, resp.statusCode ?? 0);
  // 仅在 result 是 Map<String, dynamic> 时自动输出日志
  if (result is Map<String, dynamic>) {
    final map = result as Map<String, dynamic>;
    // 服务器明确返回“需要登录”的页面（登录过期/未登录被拦截）→ 广播登录过期事件
    // 幂等性由订阅端保证（AuthProvider.markSessionExpired + UI 节流）
    if (map['loginRequired'] == true) {
      EventBus.fire(LoginExpiredEvent());
    }
    // 解析健康告警 → 诊断记录（界面可展示、可复制给 AI；见 docs/02）
    final issue = ParseIssue.tryFromResult(
      map,
      path: resp.requestOptions.path,
      host: finalUri(resp).host,
      statusCode: resp.statusCode ?? 0,
    );
    if (issue != null) ParseDiagnostics.instance.record(issue);
    _logParseResult(map, resp.requestOptions.path);
  }
  return result;
}

/// 规则命中时返回同契约结果；未命中/类型不符/执行失败返回 null（回退内置解析）
T? _applyRuleOverride<T>(
  Response<String> resp,
  String body,
  String? ruleTarget,
) {
  if (ruleTarget == null) return null;
  final uri = finalUri(resp);
  final applied = tryApplyParserRule(
    target: ruleTarget,
    host: uri.host,
    origin: uri.origin,
    body: body,
    statusCode: resp.statusCode ?? 0,
  );
  if (applied == null) return null;
  if (applied is T) return applied as T;
  AppLogger.w('PARSE', '规则产物类型与 $T 不符，回退内置解析');
  return null;
}

/// 输出解析结果日志
void _logParseResult(Map<String, dynamic> result, String path) {
  if (result['success'] != true) {
    AppLogger.w('PARSE', '$path failed: ${result['message'] ?? '?'}');
    return;
  }

  // 摘要：完整 JSON，列表/Map 缩略为 "[N items]" / "{N entries}"
  final summary = <String, dynamic>{};
  for (final entry in result.entries) {
    if (entry.key == '_health' || entry.key == '_rule') continue;
    final v = entry.value;
    if (v is List) {
      summary[entry.key] = '[${v.length} items]';
    } else if (v is Map) {
      summary[entry.key] = '{${v.length} entries}';
    } else {
      summary[entry.key] = v;
    }
  }
  AppLogger.i('PARSE', '$path ← ${jsonEncode(summary)}');

  // 健康自检：结构解析成功但关键字段为空 → 明确告警
  // （区别于"页面本身没有数据"：这里表示"页面结构可能变了"，见 docs/07 静默失败）
  final health = result['_health'];
  if (health is Map) {
    final missing = health['missing'];
    if (missing is List && missing.isNotEmpty) {
      AppLogger.w(
        'PARSE',
        '$path 解析健康告警（${health['parser'] ?? '?'}）：${missing.join('；')}',
      );
    }
  }

  // 详情：首个列表/Map 展示实际内容
  for (final k in result.keys) {
    final v = result[k];
    if (v is List && v.isNotEmpty) {
      final items = v.take(3).map((e) => '  ${jsonEncode(e)}').join('\n');
      final rest = v.length > 3 ? '\n  ... (${v.length - 3} more)' : '';
      AppLogger.d('PARSE', '$k:\n$items$rest');
      return;
    }
    if (v is Map && v.isNotEmpty) {
      final lines = v.entries
          .take(5)
          .map((e) {
            final val = e.value is String
                ? '"${e.value}"'
                : jsonEncode(e.value);
            return '  "${e.key}": $val';
          })
          .join('\n');
      AppLogger.d('PARSE', '$k:\n$lines');
      return;
    }
  }
}
