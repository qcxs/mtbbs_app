import 'package:flutter/material.dart';
import 'package:mtbbs/core/parser/parse_diagnostics.dart';
import 'package:mtbbs/core/utils/clipboard_helper.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';

/// 解析健康告警条 —— 页面结构可能变了时的显式提示。
///
/// 出现的场景：解析器命中但关键字段为空、楼层降级、没有任何解析器匹配
/// （`_health.missing` 非空）。提供「复制诊断」，用户可直接把结果发给 AI
/// 排查（对应 docs/02「解析健康与诊断」）。
class ParseHealthBanner extends StatelessWidget {
  const ParseHealthBanner({super.key, required this.issue, this.onDismiss});

  final ParseIssue issue;

  /// 忽略本次提示（用户不想被持续打扰时）
  final VoidCallback? onDismiss;

  Future<void> _copy() async {
    final ok = await ClipboardHelper.write(issue.toDiagnosticText());
    // 复制失败不能提示成功（docs/07 #107）
    showToast(ok ? '诊断信息已复制，可发给 AI 排查' : '复制失败，请检查剪贴板权限');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final detail = issue.missing.join('；');
    return Material(
      color: cs.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: [
            Icon(Icons.rule_folder_outlined, size: 18, color: cs.tertiary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    issue.isNoParser
                        ? '页面结构可能变了（没有解析器匹配）'
                        : '页面结构可能变了（解析器：${issue.parser}）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    ),
                ],
              ),
            ),
            TextButton(
              onPressed: _copy,
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('复制诊断', style: TextStyle(fontSize: 12)),
            ),
            if (onDismiss != null)
              IconButton(
                icon: const Icon(Icons.close, size: 16),
                tooltip: '忽略',
                visualDensity: VisualDensity.compact,
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}
