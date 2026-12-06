import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/parser_rule_store.dart';
import 'package:mtbbs/core/utils/clipboard_helper.dart';
import 'package:mtbbs/widgets/common/app_sheet.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/dialog/confirm_dialog.dart';

/// 解析规则面板 —— 导入 / 启停 / 删除 / 复制声明式规则。
///
/// 规则由 AI 生成（JSON），用户复制后在这里「导入剪贴板」；**不会执行任意
/// 代码**，只按数据解释，因此可以安全地在手机上热替换解析。
Future<void> showParserRulesSheet(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    builder: (_) => const _ParserRulesSheet(),
  );
}

/// 给 AI 的规则格式示例（复制后按真实页面改选择器）
const String kParserRuleTemplate = '''
{
  "schema": 1,
  "target": "forum.forumdisplay",
  "site": "bbs.binmt.cc",
  "name": "示例：版块列表",
  "source": "ai",
  "items": "li.forumlist_li",
  "fields": {
    "threadId": {"select": "a", "attr": "href", "regex": "tid=(\\\\d+)", "type": "int", "required": true},
    "title": {"select": "a", "text": true, "exclude": "span.digest"},
    "threadUrl": {"select": "a", "attr": "href", "absUrl": true},
    "nickname": {"select": ".by cite a", "text": true},
    "time": {"select": ".by em", "text": true},
    "views": {"select": ".num", "text": true, "regex": "\\\\d+", "type": "int"}
  }
}''';

class _ParserRulesSheet extends StatefulWidget {
  const _ParserRulesSheet();

  @override
  State<_ParserRulesSheet> createState() => _ParserRulesSheetState();
}

class _ParserRulesSheetState extends State<_ParserRulesSheet> {
  List<ParserRule> _rules = const [];
  List<ParserRule> _pending = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    await ParserRuleStore.instance.load();
    if (!mounted) return;
    setState(() {
      _rules = ParserRuleStore.instance.rules;
      _pending = ParserRuleStore.instance.pending;
    });
  }

  Future<void> _importFromClipboard() async {
    final text = await ClipboardHelper.read();
    if (text == null || text.trim().isEmpty) {
      showToast('剪贴板为空，先复制 AI 生成的规则 JSON');
      return;
    }
    setState(() => _busy = true);
    try {
      final rule = ParserRule.decode(text);
      if (rule.usesScript &&
          !AppCapabilities.isAvailable(AppCapability.scriptParser)) {
        showToast('当前平台不支持脚本规则，请改用声明式规则（items + fields）');
        return;
      }
      await ParserRuleStore.instance.upsert(rule);
      showToast('已导入：${rule.name}');
      await _reload();
    } on ParserRuleException catch (e) {
      showToast('规则无效：${e.message}');
    } catch (e) {
      showToast('导入失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyTemplate() async {
    await copyWithToast(
      kParserRuleTemplate,
      successText: '规则模板已复制，可发给 AI 参考',
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _copyRule(ParserRule rule) async {
    final json = const JsonEncoder.withIndent('  ').convert(rule.toJson());
    await copyWithToast(
      json,
      successText: '规则 JSON 已复制',
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _toggle(ParserRule rule, bool enabled) async {
    await ParserRuleStore.instance.setEnabled(rule.id, enabled);
    await _reload();
  }

  Future<void> _remove(ParserRule rule) async {
    final ok = await showConfirmDialog(
      context,
      title: '删除解析规则',
      message: '「${rule.name}」删除后该目标回退内置解析。',
      danger: true,
    );
    if (ok != true) return;
    await ParserRuleStore.instance.remove(rule.id);
    showToast('已删除');
    await _reload();
  }

  Future<void> _applyPending(ParserRule rule) async {
    await ParserRuleStore.instance.applyPending(rule);
    showToast('已应用：${rule.name}');
    await _reload();
  }

  Future<void> _discardPending(ParserRule rule) async {
    ParserRuleStore.instance.discardPending(rule.id);
    showToast('已丢弃候选');
    await _reload();
  }

  String _subtitleOf(ParserRule rule) {
    final parts = [
      ParserRuleTargets.labelOf(rule.target),
      rule.site.isEmpty ? '所有站点' : rule.site,
      rule.source == 'ai' ? 'AI 生成' : '手动导入',
    ];
    return parts.join(' · ');
  }

  Widget _sectionHeader(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppSheetScaffold(
      title: '解析规则',
      actions: [
        TextButton(
          onPressed: _busy ? null : _copyTemplate,
          child: const Text('模板'),
        ),
        TextButton(
          onPressed: _busy ? null : _importFromClipboard,
          child: const Text('导入剪贴板'),
        ),
      ],
      child: _pending.isEmpty && _rules.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  '还没有规则。\n\n'
                  '流程：把「解析诊断」里复制的内容和页面 HTML 交给 AI → '
                  '让 AI 按规则模板生成 JSON → 复制 JSON → 点右上角「导入剪贴板」。\n\n'
                  '规则只作用于指定目标与站点，可随时停用或删除；'
                  '导入无效规则会直接提示原因，不会影响内置解析。',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                // AI 通过 MCP 提交的候选：必须用户点「应用」才生效
                if (_pending.isNotEmpty) ...[
                  _sectionHeader('AI 提议（未应用）'),
                  for (final rule in _pending)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.auto_awesome,
                        size: 18,
                        color: cs.primary,
                      ),
                      title: Text(rule.name),
                      subtitle: Text(
                        '${_subtitleOf(rule)}\n应用后立即生效，可随时停用',
                        style: const TextStyle(fontSize: 11),
                      ),
                      isThreeLine: true,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () => _applyPending(rule),
                            child: const Text('应用'),
                          ),
                          IconButton(
                            tooltip: '丢弃',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => _discardPending(rule),
                          ),
                        ],
                      ),
                    ),
                  Divider(height: 1, color: cs.outlineVariant),
                ],
                if (_rules.isNotEmpty) ...[
                  _sectionHeader('已生效规则'),
                  for (final rule in _rules)
                    ListTile(
                      dense: true,
                      title: Text(rule.name),
                      subtitle: Text(
                        _subtitleOf(rule),
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch(
                            value: rule.enabled,
                            onChanged: (v) => _toggle(rule, v),
                          ),
                          PopupMenuButton<String>(
                            tooltip: '更多',
                            onSelected: (action) {
                              switch (action) {
                                case 'copy':
                                  _copyRule(rule);
                                case 'delete':
                                  _remove(rule);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'copy',
                                child: Text('复制 JSON'),
                              ),
                              PopupMenuItem(value: 'delete', child: Text('删除')),
                            ],
                          ),
                        ],
                      ),
                      onTap: () => _copyRule(rule),
                    ),
                ],
              ],
            ),
    );
  }
}
