part of 'wall_page.dart';

/// 留言板 — 单条留言的卡片与操作行。
///
/// 从宿主搬出来控制单文件行数（docs/02「大文件拆分」）；操作都是宿主方法
/// （`_editComment` / `_deleteComment` / `_replyComment`、`_busy`），扩展同库可直接访问。
extension on _WallPageState {
  Widget _buildComment(WallComment c) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UserAvatar(uid: c.authorUid, nickname: c.authorName, radius: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        c.authorName,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      c.time,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (c.hasQuote) ...[const SizedBox(height: 4), _buildQuote(c)],
                const SizedBox(height: 4),
                PostHtmlWidget(bbcode: c.message, fontSize: 14),
                _buildActions(c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuote(WallComment c) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        border: Border(left: BorderSide(color: cs.outlineVariant, width: 3)),
      ),
      child: Text(
        '${c.quotedUser}: ${c.quotedText}',
        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  /// 操作行：按解析出的权限展示编辑 / 删除 / 回复
  Widget _buildActions(WallComment c) {
    if (!c.canEdit && !c.canDelete && !c.canReply) {
      return const SizedBox.shrink();
    }
    return Row(
      children: [
        if (c.canEdit) _action('编辑', () => _editComment(c)),
        if (c.canDelete) _action('删除', () => _deleteComment(c)),
        if (c.canReply) _action('回复', () => _replyComment(c)),
      ],
    );
  }

  Widget _action(String label, VoidCallback onTap) {
    return TextButton(
      onPressed: _busy ? null : onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}
