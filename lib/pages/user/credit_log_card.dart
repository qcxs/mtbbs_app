part of 'credit_log_page.dart';

/// 单条积分记录卡片：操作 + 积分变更（增减着色）+ 详情 + 时间。
///
/// 「操作」为纯文字；「详情」在服务端带链接时可点（[onDetailTap]，经 URL 路由落地）。
/// 从宿主搬到 part 只为控制单文件行数（docs/02「大文件拆分」）。
class _CreditCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback? onDetailTap;

  const _CreditCard({required this.item, this.onDetailTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final action = item['action'] as String? ?? '';
    final creditType = item['creditType'] as String? ?? '';
    final delta = item['delta'] as String? ?? '';
    final detail = item['detail'] as String? ?? '';
    final time = item['time'] as String? ?? '';

    // 积分变更着色：增加用主题色、减少用错误色（数值本身带 +/- 号）
    final Color? deltaColor = delta.startsWith('+')
        ? cs.primary
        : delta.startsWith('-')
        ? cs.error
        : null;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    action,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$creditType $delta'.trim(),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: deltaColor ?? cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 4),
              _linkable(
                context,
                text: detail,
                onTap: onDetailTap,
                trailingIcon: true,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                  height: 1.3,
                ),
              ),
            ],
            if (time.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                time,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 可点文本：有链接时用主题色 + 下划线提示并处理点击，无链接时纯文本。
  Widget _linkable(
    BuildContext context, {
    required String text,
    required VoidCallback? onTap,
    required TextStyle style,
    bool trailingIcon = false,
  }) {
    if (onTap == null) return Text(text, style: style);
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Text(
              text,
              style: style.copyWith(
                color: cs.primary,
                decoration: TextDecoration.underline,
                decorationColor: cs.primary.withValues(alpha: 0.4),
              ),
            ),
          ),
          if (trailingIcon) ...[
            const SizedBox(width: 2),
            Icon(Icons.open_in_new, size: 12, color: cs.primary),
          ],
        ],
      ),
    );
  }
}
