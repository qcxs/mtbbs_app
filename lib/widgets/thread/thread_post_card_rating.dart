part of 'thread_post_card.dart';

/// 帖子卡片 — 评分与点评区块。
///
/// 从宿主搬出来控制单文件行数（docs/02「大文件拆分」）；只读 `widget.post` 与
/// 设置项，不涉及状态修改，因此无需 `_setState` 桥接。
extension on _ThreadPostCardState {
  Widget _buildRating(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rating = widget.post.rating!;
    final totalScore = rating['totalScore'] as String? ?? '';
    final columns = rating['columns'] as List<dynamic>? ?? [];
    final entries = rating['entries'] as List<dynamic>? ?? [];

    if (columns.isEmpty && entries.isEmpty) return const SizedBox.shrink();
    final hasReason = entries.any(
      (e) => (e['reason'] as String? ?? '').isNotEmpty,
    );
    // 最多显示的评分条数（设置项，0 = 全部显示）；其余收进「查看全部」
    final maxRows = context.select<SettingsProvider, int>(
      (s) => s.ratingMaxRows,
    );
    final preview = maxRows > 0 && entries.length > maxRows
        ? entries.sublist(0, maxRows)
        : entries;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 标题行：图标 + 「评分」 + 汇总（克米是金额汇总，52pojie 是参与人数）
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(
              children: [
                Icon(Icons.star_rounded, size: 14, color: cs.primary),
                const SizedBox(width: 4),
                const Text(
                  '评分',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                if (totalScore.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      totalScore,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (entries.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _RatingTable(
                columns: columns,
                entries: preview,
                hasReason: hasReason,
              ),
            ),
          if (entries.length > preview.length)
            _ratingViewAllButton(context, entries.length),
        ],
      ),
    );
  }

  /// 本楼「点评」（楼中楼）：作者 + 内容 + 时间
  Widget _buildComments(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final comments = widget.post.comments;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(
              children: [
                Icon(Icons.chat_bubble_outline, size: 14, color: cs.primary),
                const SizedBox(width: 4),
                const Text(
                  '点评',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 6),
                Text(
                  '${comments.length}',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          for (final c in comments)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: cs.outlineVariant, width: 0.5),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UserAvatar(uid: c.uid, nickname: c.username, radius: 12),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                c.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (c.time.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Text(
                                c.time,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (c.message.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              c.message,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 「查看全部 N 条评分」入口
  Widget _ratingViewAllButton(BuildContext context, int total) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showAllRatings(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: cs.outlineVariant, width: 0.5),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.format_list_bulleted, size: 14, color: cs.primary),
              const SizedBox(width: 6),
              Text(
                '查看全部 $total 条评分',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: cs.primary,
                ),
              ),
              const Spacer(),
              Icon(Icons.chevron_right, size: 16, color: cs.primary),
            ],
          ),
        ),
      ),
    );
  }

  /// 弹层展示完整评分列表（可上下滚动，列超宽时横向滚动）
  void _showAllRatings(BuildContext context) {
    final rating = widget.post.rating;
    if (rating == null) return;
    final totalScore = rating['totalScore'] as String? ?? '';
    final columns = rating['columns'] as List<dynamic>? ?? [];
    final entries = rating['entries'] as List<dynamic>? ?? [];
    if (entries.isEmpty) return;
    final hasReason = entries.any(
      (e) => (e['reason'] as String? ?? '').isNotEmpty,
    );

    showAppSheet(
      context: context,
      maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AppSheetScaffold(
          title: '评分记录（${entries.length} 人）',
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (totalScore.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      totalScore,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _RatingTable(
                    columns: columns,
                    entries: entries,
                    hasReason: hasReason,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
