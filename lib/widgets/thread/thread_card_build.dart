part of 'thread_card.dart';

/// 帖子卡片 — 用户行 / 标题 / 摘要 / 图片 / 底部信息栏。
///
/// 从 `ThreadCard.build` 的辅助方法集中搬出（docs/02「大文件拆分」）；
/// `ThreadCard` 是无状态组件，扩展里只读字段，不涉及 `setState`。
extension on ThreadCard {
  // ==================== 用户信息行 ====================

  Widget _buildUserRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasUid = item.uid != null && '${item.uid}'.isNotEmpty;
    final hasNick = item.nickname != null && item.nickname!.isNotEmpty;
    final hasTime = item.time != null && item.time!.isNotEmpty;

    // 精华帖：右上角盖「精」章（与网页的印章式一致），不再挤在标题前
    final stamp = (item.digest ?? 0) > 0
        ? Padding(
            padding: const EdgeInsets.only(left: 8),
            child: digestColor.toStamp('精', fontSize: 12),
          )
        : null;

    // 无发帖人信息时，仅在有时间/印章时显示
    if (!hasUid && !hasNick) {
      if (!hasTime && stamp == null) return const SizedBox.shrink();
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (hasTime)
            Text(
              item.time!,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ?stamp,
        ],
      );
    }

    return Row(
      children: [
        UserAvatar(
          uid: '${item.uid ?? ''}',
          nickname: item.nickname,
          radius: 18,
        ),
        const SizedBox(width: 8),
        // 左侧：昵称 + 等级标签
        Expanded(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: GestureDetector(
                  onTap: () => context.push(
                    SiteScope.pathFor(context, '/user/${item.uid ?? ''}'),
                  ),
                  child: Text(
                    item.nickname ?? '匿名',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (item.level != null && item.level!.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: levelColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    item.level!,
                    style: const TextStyle(fontSize: 11, color: levelColor),
                  ),
                ),
              ],
              // 本地资料库的关系徽章（好友 / 关注 / 粉丝）：只读本机、不发请求。
              // 列表卡片密度高，无记录时完全不占位（不显示「不是好友」这类反向结论）。
              if (hasUid)
                SocialRelationChips(
                  uid: '${item.uid}',
                  viewerUid: currentViewerUid(context),
                  host: SiteScope.of(context).host,
                  leadingSpacing: 6,
                  fontSize: 10,
                ),
            ],
          ),
        ),
        if (hasTime) ...[
          const SizedBox(width: 8),
          Text(
            item.time!,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        ?stamp,
      ],
    );
  }

  // ==================== 标题 ====================

  Widget _buildTitle(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final title = HighlightedText(
      item.title ?? '',
      keyword: highlight,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.3,
      ),
      highlightStyle: TextStyle(
        color: cs.searchHighlightColor,
        fontWeight: FontWeight.w700,
      ),
      maxLines: 2,
    );
    final labels = item.statusLabels ?? const <String>[];
    if (labels.isEmpty) return title;
    // 状态（回收站 / 关闭…）独立成一行：标题常为两行且要关键词高亮，
    // 混排会把标题挤窄，也不利于一眼看到「回收站」。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [for (final label in labels) _statusChip(cs, label)],
        ),
        const SizedBox(height: 4),
        title,
      ],
    );
  }

  /// 状态徽标：「回收站」用 error 色强调（内容已不可见），其余用中性色。
  Widget _statusChip(ColorScheme cs, String label) {
    final color = label.contains('回收站') ? cs.error : cs.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // ==================== 摘要 ====================

  Widget _buildSummary(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return HighlightedText(
      item.summary!,
      keyword: highlight,
      style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant, height: 1.4),
      highlightStyle: TextStyle(
        color: cs.searchHighlightColor,
        fontWeight: FontWeight.w700,
      ),
      maxLines: 2,
    );
  }

  // ==================== 图片区（固定高度 + 自动裁剪）====================

  Widget _buildImages(BuildContext context) {
    final images = item.images!;
    final onTapImage = onTap; // 点击图片 = 进入帖子
    if (images.length == 1) {
      return GestureDetector(
        onTap: () => onTapImage?.call(),
        onLongPress: () => showImageActions(
          context,
          imageUrls: images,
          initialIndex: 0,
          sourceInfo: '帖子图片',
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: CachedNetworkImage(
            imageUrl: images.first,
            cacheManager: imageCacheManager,
            width: double.infinity,
            height: 140,
            memCacheWidth: 280,
            memCacheHeight: 280,
            fit: BoxFit.cover,
            placeholder: (_, __) => _buildPlaceholder(140, context),
            errorWidget: (_, __, ___) => _buildPlaceholder(140, context),
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: () => onTapImage?.call(),
      onLongPress: () => showImageActions(
        context,
        imageUrls: images,
        initialIndex: 0,
        sourceInfo: '帖子图片',
      ),
      child: SizedBox(
        height: 90,
        child: Row(
          children: images
              .take(3)
              .map(
                (url) => Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: CachedNetworkImage(
                        imageUrl: url,
                        cacheManager: imageCacheManager,
                        width: double.infinity,
                        height: 90,
                        memCacheWidth: 180,
                        memCacheHeight: 180,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => _buildPlaceholder(90, context),
                        errorWidget: (_, __, ___) =>
                            _buildPlaceholder(90, context),
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(double height, BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: height,
      color: cs.surfaceContainerLow,
      child: Center(
        child: Icon(Icons.image_outlined, color: cs.outlineVariant, size: 28),
      ),
    );
  }

  // ==================== 底部：左板块 + 右统计 ====================

  Widget _buildBottomBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fid = item.boardId;
    final name = item.boardName;
    final showBoard = (name != null && name.isNotEmpty) || fid != null;
    return Row(
      children: [
        // 板块标签 — 可点击，过长时截断
        if (showBoard)
          Flexible(
            child: GestureDetector(
              onTap: () {
                if (fid == null) return;
                // 板块页尚未迁移到作用域会话：跨站点时提示切站，避免用全局身份打开
                if (SiteScope.read(context).temporary) {
                  showToast('跨站点浏览为只读：板块页请先切换到目标站点');
                  return;
                }
                context.push('/forum?fid=$fid');
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: forumColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  name ?? '未知板块（$fid）',
                  style: const TextStyle(fontSize: 11, color: forumColor),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        const Spacer(),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _statItem(Icons.favorite_border, item.likes, cs),
            const SizedBox(width: 10),
            _statItem(Icons.chat_bubble_outline, item.comments, cs),
            const SizedBox(width: 10),
            _statItem(Icons.visibility_outlined, item.views, cs),
          ],
        ),
      ],
    );
  }

  Widget _statItem(IconData icon, int? count, ColorScheme cs) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: cs.onSurfaceVariant),
        const SizedBox(width: 3),
        Text(
          _formatCount(count ?? 0),
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  String _formatCount(int count) {
    if (count >= 10000) return '${(count / 10000).toStringAsFixed(1)}w';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}k';
    return count.toString();
  }
}
