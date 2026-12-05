import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/utils/db/database_helper.dart';
import 'package:mtbbs/core/utils/logger.dart';

/// 解析规则库（本地持久化在 `DatabaseHelper` 主库的 meta 键里）。
///
/// 只保存**数据**，启动时加载到内存；`parseWithLog` 的命中判定必须是同步的，
/// 因此规则库不提供异步查询。
class ParserRuleStore {
  ParserRuleStore._();

  static final ParserRuleStore instance = ParserRuleStore._();

  /// 存储键（v1：规则格式升级时换键，避免旧数据把新版本卡住）
  static const String metaKey = 'parser_rules_v1';

  List<ParserRule> _rules = const [];

  /// AI 通过 MCP 提交的候选（**仅内存**，用户确认前不生效、不落盘）
  final List<ParserRule> _pending = [];
  bool _loaded = false;

  /// 最近一次加载失败的原因（UI 展示用；null = 无错误）
  String? loadError;

  /// 测试用：替换持久化实现（默认写 `DatabaseHelper`）。
  /// 只影响 [_persist]，不改变任何线上行为。
  @visibleForTesting
  Future<void> Function(String raw)? persistOverride;

  List<ParserRule> get rules => List.unmodifiable(_rules);

  /// 待用户确认的候选（最新在前）
  List<ParserRule> get pending => List.unmodifiable(_pending);

  bool get loaded => _loaded;

  /// 启动时调用一次（见 `main.dart`）。失败按「无规则」运行，不影响内置解析。
  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    loadError = null;
    try {
      final raw = await DatabaseHelper.instance.getMeta(metaKey);
      if (raw == null || raw.trim().isEmpty) {
        _rules = const [];
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) throw const FormatException('规则库根节点必须是数组');
      final rules = <ParserRule>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        try {
          rules.add(ParserRule.fromJson(Map<String, dynamic>.from(item)));
        } on ParserRuleException catch (e) {
          AppLogger.w('PARSE', '跳过无效解析规则：$e');
        }
      }
      _rules = List.unmodifiable(rules);
      AppLogger.i('PARSE', '解析规则库已加载：${_rules.length} 条');
    } catch (e) {
      loadError = e.toString();
      _rules = const [];
      AppLogger.w('PARSE', '解析规则库加载失败，按无规则运行：$e');
    }
  }

  /// 命中当前目标 + 站点的启用规则（先精确站点，再通用规则）
  ParserRule? activeFor(String target, String host) {
    final h = host.toLowerCase();
    ParserRule? fallback;
    for (final rule in _rules) {
      if (!rule.enabled || rule.target != target) continue;
      if (rule.site == h) return rule;
      if (rule.site.isEmpty) fallback ??= rule;
    }
    return fallback;
  }

  /// 新增或覆盖（同一 `target@site` 只保留一条）
  Future<void> upsert(ParserRule rule) async {
    final next = [
      for (final r in _rules)
        if (r.id != rule.id) r,
      rule,
    ];
    _rules = List.unmodifiable(next);
    await _persist();
  }

  Future<void> remove(String id) async {
    _rules = List.unmodifiable(_rules.where((r) => r.id != id));
    await _persist();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    _rules = List.unmodifiable([
      for (final r in _rules)
        if (r.id == id) r.copyWith(enabled: enabled) else r,
    ]);
    await _persist();
  }

  Future<void> clear() async {
    _rules = const [];
    await _persist();
  }

  /// 提交候选：只进内存，**不改行为、不落盘**。
  ///
  /// 生效必须由用户在 App 内点「应用」（[applyPending]），
  /// 因此 MCP 不能悄悄改变解析行为。
  void propose(ParserRule rule) {
    _pending.removeWhere((r) => r.id == rule.id);
    _pending.insert(0, rule);
  }

  /// 用户确认：候选转为正式规则并持久化
  Future<void> applyPending(ParserRule rule) async {
    await upsert(rule.copyWith(enabled: true));
    _pending.removeWhere((r) => r.id == rule.id);
  }

  void discardPending(String id) {
    _pending.removeWhere((r) => r.id == id);
  }

  @visibleForTesting
  void clearPendingForTest() => _pending.clear();

  Future<void> _persist() async {
    final raw = jsonEncode([for (final r in _rules) r.toJson()]);
    final override = persistOverride;
    if (override != null) return override(raw);
    await DatabaseHelper.instance.setMeta(metaKey, raw);
  }

  @visibleForTesting
  void setRulesForTest(List<ParserRule> rules) {
    _rules = List.unmodifiable(rules);
    _loaded = true;
  }
}
