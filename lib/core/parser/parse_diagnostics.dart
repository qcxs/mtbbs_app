import 'package:flutter/foundation.dart';
import 'package:mtbbs/config/build_config.dart';

/// 一次解析健康自检的结果（对应 parse 层返回的 `_health`）。
///
/// 出现条件：解析器命中但关键字段为空 / 楼层降级 / 没有解析器匹配。
/// 用于把原来只写日志的「静默解析失败」冒泡到界面，让用户能把诊断信息
/// 交给 AI 排查（见 docs/02「解析健康与诊断」）。
@immutable
class ParseIssue {
  const ParseIssue({
    required this.parser,
    required this.missing,
    required this.time,
    this.path = '',
    this.host = '',
    this.statusCode = 0,
  });

  /// 命中的解析器名；`'NoParser'` 表示没有任何解析器匹配页面结构
  final String parser;

  /// 缺失字段 / 结构变化说明（`_health.missing`）
  final List<String> missing;

  /// 请求路径。**不含 query**：搜索词等用户输入不写进诊断信息
  final String path;

  /// 请求站点 host（跨站点会话时是目标站点）
  final String host;

  final int statusCode;

  final DateTime time;

  bool get isNoParser => parser == 'NoParser';

  /// 从 parse 结果提取；没有健康告警时返回 null。
  static ParseIssue? tryFromResult(
    Map<String, dynamic> result, {
    String path = '',
    String host = '',
    int statusCode = 0,
    DateTime? now,
  }) {
    final health = result['_health'];
    if (health is! Map) return null;
    final parser = health['parser']?.toString() ?? '';
    final missing = <String>[
      for (final e in (health['missing'] as List? ?? const []))
        if (e.toString().trim().isNotEmpty) e.toString(),
    ];
    if (missing.isEmpty) return null;
    return ParseIssue(
      parser: parser,
      missing: List.unmodifiable(missing),
      path: path,
      host: host,
      statusCode: statusCode,
      time: now ?? DateTime.now(),
    );
  }

  /// 可直接粘贴给 AI / 反馈的纯文本
  String toDiagnosticText() {
    final when = time.toIso8601String();
    final lines = <String>[
      '[MTBBS 解析诊断]',
      '时间: $when',
      if (host.isNotEmpty) '站点: $host',
      if (path.isNotEmpty) '接口: $path',
      if (statusCode > 0) '状态码: $statusCode',
      '解析器: $parser',
      '缺失: ${missing.join('；')}',
      'App: ${BuildConfig.versionName} (${BuildConfig.commitHash})',
    ];
    return lines.join('\n');
  }
}

/// 解析诊断记录（内存环形缓冲，最多 [maxEntries] 条）。
///
/// 只记录**健康告警**，不记录成功解析；不落盘（诊断是排障用的临时信息，
/// 落盘会引入隐私与清理成本）。
class ParseDiagnostics {
  ParseDiagnostics._();

  static final ParseDiagnostics instance = ParseDiagnostics._();

  static const int maxEntries = 20;

  final List<ParseIssue> _issues = [];

  /// 最近的在前
  List<ParseIssue> get issues => List.unmodifiable(_issues.reversed);

  ParseIssue? get latest => _issues.isEmpty ? null : _issues.last;

  void record(ParseIssue issue) {
    _issues.add(issue);
    if (_issues.length > maxEntries) _issues.removeAt(0);
  }

  void clear() => _issues.clear();

  @visibleForTesting
  void resetForTest() => _issues.clear();
}
