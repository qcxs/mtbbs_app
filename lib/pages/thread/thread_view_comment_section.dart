import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/models/thread_detail.dart';
import 'package:mtbbs/widgets/layout/state_views.dart';
import 'package:mtbbs/widgets/thread/thread_post_card.dart';

/// 评论区粘性头部委托
class CommentHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  CommentHeaderDelegate({required this.child});

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;

  @override
  double get minExtent => 44;

  @override
  double get maxExtent => 44;

  @override
  bool shouldRebuild(CommentHeaderDelegate oldDelegate) => true;
}

/// 单条评论卡片（列表项）。
///
/// 抽成独立 Widget 是为了让评论区能懒加载（SliverList / ListView.builder）：
/// 原先 `...posts.map(...)` 会把一页 20 层一次性全部构建。
class CommentPostTile extends StatelessWidget {
  final PostItem post;
  final int currentPage;
  final String tid;

  /// 楼主（主题作者）uid，用于评论卡片显示"楼主"标志
  final String opUid;

  /// 只读模式（缓存快照页）：隐藏互动入口
  final bool readOnly;

  /// 页面级"全局禁用样式"开关（顶栏 toggle），开启时禁用所有样式
  final bool globalDisableStyle;

  final void Function(PostItem post)? onReply;
  final void Function(PostItem post)? onRecommend;
  final void Function(PostCardAction action, PostItem post)? onPopupAction;

  const CommentPostTile({
    super.key,
    required this.post,
    required this.currentPage,
    required this.tid,
    this.opUid = '',
    this.readOnly = false,
    this.globalDisableStyle = false,
    this.onReply,
    this.onRecommend,
    this.onPopupAction,
  });

  @override
  Widget build(BuildContext context) {
    final isLoggedIn = context.select<AuthProvider, bool>((a) => a.isLoggedIn);
    final currentUid = context.select<AuthProvider, String>((a) => a.uid);
    final disabledTags = context.select<SettingsProvider, Set<String>>(
      (s) => s.disabledBbcodeTags,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: ThreadPostCard(
        post: post,
        index: currentPage,
        tid: tid,
        isLiked: false,
        isLoggedIn: isLoggedIn,
        currentUid: currentUid,
        opUid: opUid,
        globalDisabledTags: disabledTags,
        globalDisableStyle: globalDisableStyle,
        readOnly: readOnly,
        onReply: () => onReply?.call(post),
        onRecommend: () => onRecommend?.call(post),
        onPopupAction: (action) => onPopupAction?.call(action, post),
      ),
    );
  }
}

/// 评论列表的渲染参数（窄屏 sliver 与宽屏 ListView 共用同一份）。
class CommentSectionData {
  final List<PostItem> posts;
  final Map<String, GlobalKey> postKeys;
  final int currentPage;
  final String tid;
  final String opUid;
  final bool readOnly;
  final bool globalDisableStyle;
  final void Function(PostItem post)? onReply;
  final void Function(PostItem post)? onRecommend;
  final void Function(PostCardAction action, PostItem post)? onPopupAction;

  const CommentSectionData({
    required this.posts,
    required this.postKeys,
    required this.currentPage,
    required this.tid,
    this.opUid = '',
    this.readOnly = false,
    this.globalDisableStyle = false,
    this.onReply,
    this.onRecommend,
    this.onPopupAction,
  });
}

/// 评论区的空态 / 加载态与列表构建。
///
/// 评论区按需构建：窄屏用 [sliverList]（嵌进帖子的 CustomScrollView），
/// 宽屏用 [list]（右栏独立滚动），每项共用 [CommentPostTile]。
abstract final class CommentSection {
  CommentSection._();

  static Widget empty() =>
      const EmptyView(icon: Icons.forum_outlined, text: '暂无评论');

  static Widget loading() => const Padding(
    padding: EdgeInsets.all(32),
    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
  );

  static Widget _tile(CommentSectionData data, int index) {
    final post = data.posts[index];
    return CommentPostTile(
      key: data.postKeys.putIfAbsent(post.pid, () => GlobalKey()),
      post: post,
      currentPage: data.currentPage,
      tid: data.tid,
      opUid: data.opUid,
      readOnly: data.readOnly,
      globalDisableStyle: data.globalDisableStyle,
      onReply: data.onReply,
      onRecommend: data.onRecommend,
      onPopupAction: data.onPopupAction,
    );
  }

  /// 窄屏：作为帖子 CustomScrollView 的一段 sliver（懒加载）
  static Widget sliverList(CommentSectionData data) => SliverList.builder(
    itemCount: data.posts.length,
    itemBuilder: (_, i) => _tile(data, i),
  );

  /// 宽屏：评论区自己的滚动列表（懒加载）
  static Widget list(CommentSectionData data, {ScrollController? controller}) =>
      ListView.builder(
        controller: controller,
        itemCount: data.posts.length,
        itemBuilder: (_, i) => _tile(data, i),
      );

  /// 评论区头部（标题 + 分页控件 + 刷新）
  static Widget buildHeader({
    required BuildContext context,
    required int currentPage,
    required int totalPages,
    required bool pageLoading,
    required VoidCallback? onPrev,
    required VoidCallback? onNext,
    required VoidCallback? onPageTap,
    required VoidCallback? onRefresh,
    VoidCallback? onTitleTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: cs.surface,
      child: Row(
        children: [
          Icon(Icons.forum_outlined, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onTitleTap,
            behavior: HitTestBehavior.opaque,
            child: Text(
              '评论区',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
                // 下划线表示可点击（点击后输入楼层并跳转）
                decoration: onTitleTap == null
                    ? null
                    : TextDecoration.underline,
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.refresh, size: 18),
            onPressed: onRefresh,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            tooltip: '刷新当前页',
          ),
          const SizedBox(width: 2),
          IconButton(
            icon: const Icon(Icons.chevron_left, size: 20),
            onPressed: onPrev,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            tooltip: '上一页',
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onPageTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: pageLoading
                  ? SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: cs.onSurfaceVariant,
                      ),
                    )
                  : Text(
                      '$currentPage / $totalPages',
                      style: TextStyle(fontSize: 12, color: cs.onSurface),
                    ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: const Icon(Icons.chevron_right, size: 20),
            onPressed: onNext,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            tooltip: '下一页',
          ),
        ],
      ),
    );
  }
}
