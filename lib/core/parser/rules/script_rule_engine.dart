import 'dart:convert';

import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/platform/optional/js_engine.dart';

/// 脚本规则引擎（阶段 3）—— 声明式选择器覆盖不了的复杂页面用。
///
/// 脚本运行在 QuickJS 沙箱里（`JsEngine.runParserScript`）：
/// - 入参：`html` 原文、`absUrl(url)`、`decodeEntities(text)`、`origin`；
/// - 返回：`{threads:[{threadId:int, ...}], currentPage?, totalPages?}`；
/// - 不暴露网络 / 文件 / 平台 API，超时 8 秒、堆 64 MiB。
///
/// 任何失败都抛 [ParserRuleException]，由调用方回退内置解析。
Map<String, dynamic> applyScriptRule({
  required ParserRule rule,
  required String html,
  required int statusCode,
  required String origin,
}) {
  if (statusCode >= 400) {
    throw ParserRuleException('HTTP $statusCode（规则不处理错误页，交回内置解析）');
  }
  final script = rule.script;
  if (script == null || script.trim().isEmpty) {
    throw ParserRuleException('脚本规则缺少 script');
  }

  final raw = JsEngine.runParserScript(_wrap(script, html, origin));
  if (raw == null) {
    throw ParserRuleException(
      '脚本不可用或执行失败（平台可能不支持 JS 引擎，或脚本抛错；'
      '可先用 test_parser_rule 的 html 参数本地验证）',
    );
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException catch (e) {
    throw ParserRuleException('脚本返回值不是合法 JSON：${e.message}');
  }
  if (decoded is! Map) {
    throw ParserRuleException('脚本必须返回对象 {threads:[...], currentPage, totalPages}');
  }

  final rawThreads = decoded['threads'];
  if (rawThreads is! List) {
    throw ParserRuleException('脚本返回缺少 threads 数组');
  }

  final threads = <Map<String, dynamic>>[];
  var dropped = 0;
  for (final item in rawThreads) {
    if (item is! Map) {
      dropped++;
      continue;
    }
    final map = Map<String, dynamic>.from(item);
    // 契约要求 threadId 是 int（列表跳转依赖），其余字段原样透传
    if (map['threadId'] is! int) {
      dropped++;
      continue;
    }
    threads.add(map);
  }

  final currentPage = _asInt(decoded['currentPage']) ?? 1;
  final totalPages = _asInt(decoded['totalPages']) ?? currentPage;
  final missing = <String>[
    if (threads.isEmpty) '脚本返回 0 条（检查选择器 / 正则 / 返回值）',
    if (dropped > 0) '$dropped 个条目缺少 threadId（已丢弃）',
  ];

  return {
    'success': true,
    'threads': threads,
    'count': threads.length,
    'currentPage': currentPage,
    'totalPages': totalPages,
    'hasMore': currentPage < totalPages,
    '_health': {'parser': 'js:${rule.target}', 'missing': missing},
    '_rule': {
      'id': rule.id,
      'name': rule.name,
      'site': rule.site,
      'source': rule.source,
      'engine': 'js',
    },
  };
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

/// 把 HTML / origin 作为 JSON 字面量注入，再把脚本包成函数体。
///
/// **不要把 HTML 拼进 JS 字符串字面量**（转义会出错）；JSON 字符串在 ES 里
/// 就是合法的字符串字面量，这里只额外把 U+2028/U+2029 转义掉以兼容旧引擎。
String _wrap(String script, String html, String origin) {
  final htmlLiteral = jsonEncode(html)
      .replaceAll('\u2028', r'\u2028')
      .replaceAll('\u2029', r'\u2029');
  final originLiteral = jsonEncode(origin);
  return '''
(function () {
  var __html = $htmlLiteral;
  var __origin = $originLiteral;
  function absUrl(u) {
    if (u === null || u === undefined) return null;
    u = String(u);
    if (/^https?:\\/\\//i.test(u)) return u;
    if (u.indexOf('//') === 0) return 'https:' + u;
    var o = __origin;
    while (o.length > 0 && o.charAt(o.length - 1) === '/') {
      o = o.slice(0, -1);
    }
    if (u.charAt(0) === '/') return o + u;
    return o + '/' + u;
  }
  function decodeEntities(s) {
    if (s === null || s === undefined) return s;
    return String(s)
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"')
      .replace(/&#39;/g, "'")
      .replace(/&nbsp;/g, ' ');
  }
  var __result = (function (html, absUrl, decodeEntities, origin) {
$script
  })(__html, absUrl, decodeEntities, __origin);
  return JSON.stringify(__result === undefined ? null : __result);
})()
''';
}
