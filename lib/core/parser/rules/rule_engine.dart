import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:mtbbs/core/app/nav/page_helper.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';

/// 声明式规则引擎 —— 把 HTML 按规则映射成「帖子列表」契约 JSON。
///
/// 契约与 `helpers.dart` 的 `parseThreadListPage` 完全一致：
/// `{success, threads, count, currentPage, totalPages, hasMore, _health}`，
/// 因此规则产物可以直接交给 `ThreadItem.fromJson` 与列表页消费。
///
/// 失败一律抛 [ParserRuleException]，由调用方回退内置解析（不半途返回脏数据）。
Map<String, dynamic> applyThreadListRule({
  required ParserRule rule,
  required String html,
  required int statusCode,
  required String origin,
}) {
  if (statusCode >= 400) {
    throw ParserRuleException('HTTP $statusCode（规则不处理错误页，交回内置解析）');
  }

  final doc = html_parser.parse(html);

  final dom.Element? root;
  if (rule.root.isEmpty) {
    root = null;
  } else {
    root = doc.querySelector(rule.root);
    if (root == null) throw ParserRuleException('root 选择器未命中：${rule.root}');
  }

  final nodes = _query(rule.items, doc, root);

  final threads = <Map<String, dynamic>>[];
  var skipped = 0;
  for (final node in nodes) {
    final item = _buildItem(node, rule, origin);
    if (item == null) {
      skipped++;
      continue;
    }
    threads.add(item);
  }

  final missing = <String>[
    if (nodes.isEmpty) '列表选择器未命中任何节点（items: ${rule.items}）',
    if (skipped > 0 && nodes.isNotEmpty) '$skipped 个条目缺少必填字段（已丢弃）',
  ];

  final pagination = _resolvePagination(rule, doc, root);
  final currentPage = pagination['currentPage'] ?? 1;
  final totalPages = pagination['totalPages'] ?? 1;

  return {
    'success': true,
    'threads': threads,
    'count': threads.length,
    'currentPage': currentPage,
    'totalPages': totalPages,
    'hasMore': currentPage < totalPages,
    '_health': {
      'parser': 'rule:${rule.target}',
      'missing': missing,
    },
    // 诊断用：让「复制诊断」能带上是哪条规则在生效
    '_rule': {
      'id': rule.id,
      'name': rule.name,
      'site': rule.site,
      'source': rule.source,
    },
  };
}

Map<String, dynamic>? _buildItem(
  dom.Element node,
  ParserRule rule,
  String origin,
) {
  final out = <String, dynamic>{};
  for (final entry in rule.fields.entries) {
    final value = _evalField(entry.value, node, origin);
    final empty = value == null || (value is List && value.isEmpty);
    if (empty && entry.value.required) return null;
    if (!empty) out[entry.key] = value;
  }
  // 契约要求 threadId 是 int：取不到就丢弃该条，别让列表页拿到无效条目
  if (out['threadId'] is! int) return null;
  return out;
}

Object? _evalField(ParserRuleField field, dom.Element item, String origin) {
  final nodes = field.select.isEmpty
      ? <dom.Element>[item]
      : item.querySelectorAll(field.select);

  if (field.multi) {
    final values = <Object>[];
    for (final node in nodes) {
      final v = _convert(_rawOf(field, node), field, origin);
      if (v != null) values.add(v);
    }
    return values.isEmpty ? null : values;
  }

  for (final node in nodes) {
    final v = _convert(_rawOf(field, node), field, origin);
    if (v != null) return v;
  }
  return null;
}

String? _rawOf(ParserRuleField field, dom.Element node) {
  if (field.attr != null) return node.attributes[field.attr!];
  if (field.exclude.isEmpty) return node.text;
  // 剔除徽标等子元素后再取文本（如标题里的「精」），不改动原 DOM
  final clone = node.clone(true);
  for (final e in clone.querySelectorAll(field.exclude)) {
    e.remove();
  }
  return clone.text;
}

/// 文本 → 值：regex → map → absUrl → type
Object? _convert(String? raw, ParserRuleField field, String origin) {
  var v = raw?.trim() ?? '';
  if (v.isEmpty) return null;

  final pattern = field.regex;
  if (pattern != null) {
    final match = RegExp(pattern).firstMatch(v);
    if (match == null) return null;
    v = ((field.group <= match.groupCount ? match.group(field.group) : null) ??
            match.group(0) ??
            '')
        .trim();
    if (v.isEmpty) return null;
  }

  if (field.map.isNotEmpty) v = field.map[v] ?? v;
  if (field.absUrl) v = _absoluteUrl(origin, v);

  if (field.type == 'int') {
    return int.tryParse(v) ?? _firstInt(v);
  }
  return v;
}

int? _firstInt(String v) {
  final m = RegExp(r'\d+').firstMatch(v);
  return m == null ? null : int.tryParse(m.group(0)!);
}

String _absoluteUrl(String origin, String value) {
  if (value.startsWith('http://') || value.startsWith('https://')) return value;
  if (value.startsWith('//')) return 'https:$value';
  final base = Uri.tryParse(origin);
  if (base == null || !base.hasScheme) return value;
  return base.resolve(value).toString();
}

List<dom.Element> _query(
  String selector,
  dom.Document doc,
  dom.Element? root,
) => root == null ? doc.querySelectorAll(selector) : root.querySelectorAll(selector);

/// 分页：优先用规则显式声明，否则复用内置 [extractPagination]
Map<String, int> _resolvePagination(
  ParserRule rule,
  dom.Document doc,
  dom.Element? root,
) {
  final override = rule.pagination;
  if (override == null) return extractPagination(doc);

  final current = _asInt(_evalInScope(override.current, doc, root));
  final totalRaw = _evalInScope(override.total, doc, root);
  final total = _asInt(totalRaw, pickMax: override.total?.multi == true);

  final cp = current ?? 1;
  final tp = total ?? cp;
  return {'currentPage': cp, 'totalPages': tp};
}

Object? _evalInScope(
  ParserRuleField? field,
  dom.Document doc,
  dom.Element? root,
) {
  if (field == null || field.select.isEmpty) return null;
  final nodes = _query(field.select, doc, root);
  if (field.multi) {
    final values = <Object>[];
    for (final node in nodes) {
      final v = _convert(_rawOf(field, node), field, '');
      if (v != null) values.add(v);
    }
    return values.isEmpty ? null : values;
  }
  for (final node in nodes) {
    final v = _convert(_rawOf(field, node), field, '');
    if (v != null) return v;
  }
  return null;
}

int? _asInt(Object? value, {bool pickMax = false}) {
  if (value is int) return value;
  if (value is String) return int.tryParse(value) ?? _firstInt(value);
  if (value is List) {
    final ints = [
      for (final v in value) _asInt(v),
    ].whereType<int>().toList();
    if (ints.isEmpty) return null;
    return pickMax
        ? ints.reduce((a, b) => a > b ? a : b)
        : ints.first;
  }
  return null;
}
