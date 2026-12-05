import 'package:flutter/material.dart';
import 'package:mtbbs/core/parser/parse_diagnostics.dart';
import 'package:mtbbs/core/utils/clipboard_helper.dart';
import 'package:mtbbs/widgets/common/app_sheet.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/dialog/parser_rules_sheet.dart';

/// 解析诊断面板 —— 开发者选项入口，列出最近解析健康告警。
///
/// 页面横幅被忽略后，仍可在这里回看；每条都能单独复制给 AI 排查。
Future<void> showParseDiagnosticsSheet(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    builder: (_) => const _ParseDiagnosticsSheet(),
  );
}

class _ParseDiagnosticsSheet extends StatefulWidget {
  const _ParseDiagnosticsSheet();

  @override
  State<_ParseDiagnosticsSheet> createState() => _ParseDiagnosticsSheetState();
}

class _ParseDiagnosticsSheetState extends State<_ParseDiagnosticsSheet> {
  Future<void> _copy(ParseIssue issue) async {
    final ok = await ClipboardHelper.write(issue.toDiagnosticText());
    showToast(ok ? '诊断信息已复制' : '复制失败，请检查剪贴板权限');
  }

  String _timeOf(ParseIssue issue) {
    final t = issue.time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final issues = ParseDiagnostics.instance.issues;
    final cs = Theme.of(context).colorScheme;
    return AppSheetScaffold(
      title: '解析诊断',
      actions: [
        TextButton(
          onPressed: () => showParserRulesSheet(context),
          child: const Text('解析规则'),
        ),
        if (issues.isNotEmpty)
          TextButton(
            onPressed: () {
              ParseDiagnostics.instance.clear();
              setState(() {});
            },
            child: const Text('清空'),
          ),
      ],
      child: issues.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  '暂无解析告警。\n页面解析异常（关键字段为空 / 无解析器匹配）时，'
                  '这里会记录最近 20 条。',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: issues.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                color: cs.outlineVariant,
              ),
              itemBuilder: (context, index) {
                final issue = issues[index];
                return ListTile(
                  dense: true,
                  title: Text(
                    '${issue.parser}${issue.path.isEmpty ? '' : ' · ${issue.path}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                  subtitle: Text(
                    '${_timeOf(issue)}${issue.host.isEmpty ? '' : ' · ${issue.host}'}\n'
                    '${issue.missing.join('；')}',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    icon: const Icon(Icons.copy_all_outlined, size: 18),
                    tooltip: '复制诊断',
                    onPressed: () => _copy(issue),
                  ),
                );
              },
            ),
    );
  }
}
