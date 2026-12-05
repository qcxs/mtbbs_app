import 'dart:convert';

/// 解析规则的可替换目标。
///
/// 目标 id 稳定、勿改（规则 JSON 里持久化）。当前只收「帖子列表」契约
/// （`{success, threads, count, currentPage, totalPages, hasMore, _health}`）；
/// 详情页等复杂契约暂不开放，避免规则表达力不足时产出错误数据。
abstract final class ParserRuleTargets {
  ParserRuleTargets._();

  static const Map<String, String> threadList = {
    'forum.forumdisplay': '版块帖子列表',
    'forum.guide': '导读列表',
    'forum.search': '搜索结果',
    'home.mythread': '我的帖子',
  };

  static bool isKnown(String id) => threadList.containsKey(id);

  static String labelOf(String id) => threadList[id] ?? id;
}

/// 规则本身的格式/语义错误（展示给用户，不抛到 UI 之外）
class ParserRuleException implements Exception {
  ParserRuleException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 单个字段的提取规则。
///
/// 处理顺序：`select` → `attr` / `text` → `regex`（取 `group`）→ `map` →
/// `absUrl` → `type`。
class ParserRuleField {
  const ParserRuleField({
    this.select = '',
    this.attr,
    this.text = false,
    this.exclude = '',
    this.regex,
    this.group = 1,
    this.type = 'string',
    this.absUrl = false,
    this.multi = false,
    this.required = false,
    this.map = const {},
  });

  /// CSS 选择器（相对列表项）；空 = 列表项自身
  final String select;

  /// 取该属性（与 [text] 二选一，优先 attr）
  final String? attr;

  /// 取文本内容
  final bool text;

  /// 取文本前先剔除匹配的子元素（如标题里的「精」徽标 `span.digest`）
  final String exclude;

  /// 提取正则（配合 [group]）
  final String? regex;

  /// 正则捕获组（默认 1；无捕获组时用 0）
  final int group;

  /// `string` | `int`
  final String type;

  /// 相对地址补全为绝对地址（用本次请求的 origin）
  final bool absUrl;

  /// 多值（如图片列表）：返回 List&lt;String&gt; 或 List&lt;int&gt;
  final bool multi;

  /// 必填：为空时丢弃该条目
  final bool required;

  /// 文本映射（如 `{"精": "1"}`）
  final Map<String, String> map;

  factory ParserRuleField.fromJson(Map<String, dynamic> json) {
    final type = json['type']?.toString() ?? 'string';
    if (type != 'string' && type != 'int') {
      throw ParserRuleException('不支持的字段类型：$type（只支持 string / int）');
    }
    final regex = json['regex']?.toString();
    if (regex != null && regex.isNotEmpty) {
      try {
        RegExp(regex);
      } on FormatException catch (e) {
        throw ParserRuleException('正则表达式无效：$regex（${e.message}）');
      }
    }
    final attr = json['attr']?.toString();
    return ParserRuleField(
      select: json['select']?.toString() ?? '',
      attr: (attr == null || attr.isEmpty) ? null : attr,
      text: json['text'] == true,
      exclude: json['exclude']?.toString() ?? '',
      regex: (regex == null || regex.isEmpty) ? null : regex,
      group: (json['group'] as num?)?.toInt() ?? 1,
      type: type,
      absUrl: json['absUrl'] == true,
      multi: json['multi'] == true,
      required: json['required'] == true,
      map: {
        for (final e in (json['map'] as Map? ?? const {}).entries)
          e.key.toString(): e.value.toString(),
      },
    );
  }

  Map<String, dynamic> toJson() => {
    if (select.isNotEmpty) 'select': select,
    if (attr != null) 'attr': attr,
    if (text) 'text': true,
    if (exclude.isNotEmpty) 'exclude': exclude,
    if (regex != null) 'regex': regex,
    if (group != 1) 'group': group,
    if (type != 'string') 'type': type,
    if (absUrl) 'absUrl': true,
    if (multi) 'multi': true,
    if (required) 'required': true,
    if (map.isNotEmpty) 'map': map,
  };
}

/// 分页规则的显式覆盖（缺省时走内置 [extractPagination]）
class ParserRulePagination {
  const ParserRulePagination({this.current, this.total});

  /// 当前页（在整页文档上取值，而不是列表项）
  final ParserRuleField? current;

  /// 总页数；`multi: true` 时取所有匹配里的最大值
  final ParserRuleField? total;

  factory ParserRulePagination.fromJson(Map<String, dynamic> json) {
    ParserRuleField? fieldOf(Object? v) {
      if (v is! Map) return null;
      return ParserRuleField.fromJson(Map<String, dynamic>.from(v));
    }

    return ParserRulePagination(
      current: fieldOf(json['current']),
      total: fieldOf(json['total']),
    );
  }

  Map<String, dynamic> toJson() => {
    if (current != null) 'current': current!.toJson(),
    if (total != null) 'total': total!.toJson(),
  };
}

/// 一条可热替换的解析规则。
///
/// 载体是**数据**而非代码：Flutter release（AOT）不能加载 Dart 代码，
/// 规则由本地解释器执行（见 `rule_engine.dart`）。
class ParserRule {
  const ParserRule({
    required this.target,
    required this.site,
    required this.name,
    required this.items,
    required this.fields,
    this.script,
    this.root = '',
    this.pagination,
    this.source = 'manual',
    this.createdAt,
    this.enabled = true,
  });

  static const int schemaVersion = 1;

  /// 脚本上限（字符）。脚本是数据的一部分，过长直接拒绝，避免拖慢启动与执行。
  static const int maxScriptChars = 50000;

  /// 目标契约 id，见 [ParserRuleTargets]
  final String target;

  /// 生效站点 host（小写）；空 = 所有站点
  final String site;

  /// 展示名（AI 通常写清「站点 + 改版日期」）
  final String name;

  /// 作用域选择器（可空）：先缩小到该容器再找列表项
  final String root;

  /// 列表项选择器（必填）
  final String items;

  /// 字段映射（声明式规则必须包含 threadId；脚本规则可空）
  final Map<String, ParserRuleField> fields;

  /// 脚本规则（阶段 3）：一段 JS 函数体，入参 `(html, absUrl, decodeEntities, origin)`，
  /// 必须返回 `{threads:[...], currentPage, totalPages}`。
  ///
  /// 非空时**忽略** [root] / [items] / [fields] / [pagination]，由脚本自行产出。
  /// 依赖 QuickJS（鸿蒙不可用，见 `AppCapability.scriptParser`）。
  final String? script;

  bool get usesScript => script != null && script!.trim().isNotEmpty;

  final ParserRulePagination? pagination;

  /// `ai` | `manual`
  final String source;

  final DateTime? createdAt;
  final bool enabled;

  /// 唯一键：同一目标 + 站点只保留一条（重新导入即覆盖）
  String get id => '$target@$site';

  bool appliesTo(String targetId, String host) =>
      enabled && target == targetId && (site.isEmpty || site == host);

  factory ParserRule.fromJson(Map<String, dynamic> json) {
    final schema = json['schema'];
    if (schema != schemaVersion) {
      throw ParserRuleException(
        '不支持的规则版本：${schema ?? '缺失'}（当前支持 $schemaVersion）',
      );
    }

    final target = json['target']?.toString().trim() ?? '';
    if (!ParserRuleTargets.isKnown(target)) {
      throw ParserRuleException(
        '未知的解析目标：${target.isEmpty ? '缺失' : target}'
        '（可用：${ParserRuleTargets.threadList.keys.join(' / ')}）',
      );
    }

    final scriptRaw = json['script']?.toString().trim() ?? '';
    if (scriptRaw.length > ParserRule.maxScriptChars) {
      throw ParserRuleException(
        'script 过长（${scriptRaw.length} 字符，上限 ${ParserRule.maxScriptChars}）',
      );
    }
    final script = scriptRaw.isEmpty ? null : scriptRaw;

    final items = json['items']?.toString().trim() ?? '';
    final fieldsRaw = json['fields'];
    final fields = <String, ParserRuleField>{};

    // 脚本规则自己产出契约，不要求 items / fields；声明式规则两者必需
    if (script == null) {
      if (items.isEmpty) {
        throw ParserRuleException('缺少 items（列表项选择器）');
      }
      if (fieldsRaw is! Map || fieldsRaw.isEmpty) {
        throw ParserRuleException('缺少 fields（字段映射）');
      }
      for (final entry in fieldsRaw.entries) {
        final value = entry.value;
        if (value is! Map) {
          throw ParserRuleException('字段 ${entry.key} 的规则必须是对象');
        }
        fields[entry.key.toString()] = ParserRuleField.fromJson(
          Map<String, dynamic>.from(value),
        );
      }
      if (!fields.containsKey('threadId')) {
        throw ParserRuleException('fields 必须包含 threadId（列表跳转依赖它）');
      }
    } else if (fieldsRaw is Map) {
      // 脚本规则也允许附带 fields（便于 AI 复用同一份规则草稿），但不参与执行
      for (final entry in fieldsRaw.entries) {
        final value = entry.value;
        if (value is Map) {
          fields[entry.key.toString()] = ParserRuleField.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      }
    }

    final paginationRaw = json['pagination'];
    final createdAtRaw = json['createdAt']?.toString();

    return ParserRule(
      target: target,
      site: (json['site']?.toString() ?? '').trim().toLowerCase(),
      name: (json['name']?.toString() ?? '').trim().isEmpty
          ? ParserRuleTargets.labelOf(target)
          : json['name'].toString().trim(),
      root: json['root']?.toString().trim() ?? '',
      items: items,
      fields: fields,
      script: script,
      pagination: paginationRaw is Map
          ? ParserRulePagination.fromJson(
              Map<String, dynamic>.from(paginationRaw),
            )
          : null,
      source: json['source']?.toString() == 'ai' ? 'ai' : 'manual',
      createdAt: DateTime.tryParse(createdAtRaw ?? ''),
      enabled: json['enabled'] != false,
    );
  }

  /// 从 JSON 文本解析（导入用），格式错误统一转成 [ParserRuleException]
  static ParserRule decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw ParserRuleException('不是合法的 JSON：${e.message}');
    }
    if (decoded is! Map) throw ParserRuleException('规则根节点必须是 JSON 对象');
    return ParserRule.fromJson(Map<String, dynamic>.from(decoded));
  }

  Map<String, dynamic> toJson() => {
    'schema': schemaVersion,
    'target': target,
    'site': site,
    'name': name,
    if (root.isNotEmpty) 'root': root,
    'items': items,
    'fields': {for (final e in fields.entries) e.key: e.value.toJson()},
    if (script != null) 'script': script,
    if (pagination != null) 'pagination': pagination!.toJson(),
    'source': source,
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    if (!enabled) 'enabled': false,
  };

  ParserRule copyWith({bool? enabled}) => ParserRule(
    target: target,
    site: site,
    name: name,
    root: root,
    items: items,
    fields: fields,
    script: script,
    pagination: pagination,
    source: source,
    createdAt: createdAt,
    enabled: enabled ?? this.enabled,
  );
}
