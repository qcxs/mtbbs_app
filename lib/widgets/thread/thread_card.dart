import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/config/brand_colors.dart';
import 'package:mtbbs/models/thread_item.dart';
import 'package:mtbbs/models/thread_detail.dart';
import 'package:mtbbs/core/app/site/site_scope.dart';
import 'package:mtbbs/core/app/site/viewer_uid.dart';
import 'package:mtbbs/core/utils/cache_utils.dart';
import 'package:mtbbs/widgets/common/highlighted_text.dart';
import 'package:mtbbs/widgets/common/social_relation_chips.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';
import 'package:mtbbs/widgets/image_preview/image_preview.dart';
import 'package:mtbbs/widgets/bbcode/post_html_widget.dart';

part 'thread_card_build.dart';

/// 帖子卡片 Widget
///
/// 布局（从上到下）：
///   用户行 | 标题 | 摘要 | 图片(固定高度/裁剪) | 底部栏(版块+统计)
///   查看回复(可选) | 展开的回复列表(可选)
/// 图片区总是固定高度 + BoxFit.cover 裁剪，卡片高度可预期。
class ThreadCard extends StatelessWidget {
  final ThreadItem item;
  final VoidCallback? onTap;
  final VoidCallback? onViewReplies;
  final List<PostItem>? replies;
  final bool repliesLoading;
  final String? replyError;

  /// 关键词高亮：非空时在标题/摘要中强调该词（搜索场景使用）
  final String highlight;

  const ThreadCard({
    super.key,
    required this.item,
    this.onTap,
    this.onViewReplies,
    this.replies,
    this.repliesLoading = false,
    this.replyError,
    this.highlight = '',
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildUserRow(context),
              const SizedBox(height: 6),
              _buildTitle(context),
              if (item.summary != null && item.summary!.isNotEmpty) ...[
                const SizedBox(height: 4),
                _buildSummary(context),
              ],
              if (item.images != null && item.images!.isNotEmpty) ...[
                const SizedBox(height: 6),
                _buildImages(context),
              ],
              const SizedBox(height: 6),
              _buildBottomBar(context),
              if (onViewReplies != null) ...[
                const SizedBox(height: 6),
                if (repliesLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Center(
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else if (replyError != null) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: cs.errorContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, size: 14, color: cs.error),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            replyError!,
                            style: TextStyle(fontSize: 11, color: cs.error),
                          ),
                        ),
                        GestureDetector(
                          onTap: onViewReplies,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '收起',
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (replies != null && replies!.isNotEmpty) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 顶部：标题 + 收起按钮
                        Row(
                          children: [
                            Text(
                              '回复 (${replies!.length})',
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            GestureDetector(
                              onTap: onViewReplies,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerLow,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '收起',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        for (final reply in replies!)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                UserAvatar(
                                  uid: reply.uid,
                                  nickname: reply.username,
                                  radius: 12,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        reply.username,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                      PostHtmlWidget(
                                        bbcode: reply.bbcode,
                                        fontSize: 11,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ] else ...[
                  // 铺满卡片宽度：比右侧小胶囊更易点，也和底部栏形成明确层次
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: onViewReplies,
                      icon: const Icon(Icons.forum_outlined, size: 18),
                      label: const Text('查看回复'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

}
