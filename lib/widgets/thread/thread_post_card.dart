import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mtbbs/api/home/follow/export.dart' as follow_api;
import 'package:mtbbs/api/home/follow/parse.dart' show parseFollowHref;
import 'package:mtbbs/config/brand_colors.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/models/thread_detail.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/services/social_library_service.dart';
import 'package:mtbbs/core/app/site/site_scope.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/utils/url/url_builder.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/bbcode/post_html_widget.dart';
import 'package:mtbbs/widgets/common/app_sheet.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/common/social_relation_chips.dart';
import 'package:mtbbs/widgets/dialog/confirm_dialog.dart';

part 'thread_post_card_header.dart';
part 'thread_post_card_rating.dart';

/// 帖子卡片操作类型（PopupMenu）
enum PostCardAction { showBbcode, editPost, viewTime, rate, saveImage }

/// 帖子/评论卡片组件
///
/// 接收 BBCode 字符串和所有必要的回调，不持有任何业务状态。
class ThreadPostCard extends StatefulWidget {
  final PostItem post;
  final int index;
  final String tid;
  final bool isLiked;
  final bool isLoggedIn;
  final String currentUid;

  /// 楼主（主题作者）uid；评论作者与之相同时显示"楼主"标志
  final String opUid;

  /// 全局禁用的样式标签（从 SettingsProvider 传入）
  final Set<String>? globalDisabledTags;

  /// 页面级"全局禁用样式"开关（顶栏 toggle），开启时禁用所有样式
  final bool globalDisableStyle;

  /// 只读模式（离线/缓存快照页）：隐藏回复、评分、编辑等互动入口
  final bool readOnly;

  final VoidCallback? onReply;
  final VoidCallback? onRecommend;
  final void Function(PostCardAction action)? onPopupAction;

  const ThreadPostCard({
    super.key,
    required this.post,
    required this.index,
    required this.tid,
    this.isLiked = false,
    this.isLoggedIn = false,
    this.currentUid = '',
    this.opUid = '',
    this.globalDisabledTags,
    this.globalDisableStyle = false,
    this.readOnly = false,
    this.onReply,
    this.onRecommend,
    this.onPopupAction,
  });

  @override
  State<ThreadPostCard> createState() => _ThreadPostCardState();
}

class _ThreadPostCardState extends State<ThreadPostCard> {
  /// 单帖临时禁用所有样式
  bool _disableStyle = false;

  /// 关注状态本地覆盖（服务端 followUrl 为准，操作成功后立即切换）
  bool? _followedOverride;

  /// 关注请求进行中
  bool _followBusy = false;

  @override
  void didUpdateWidget(covariant ThreadPostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 换帖（翻页/刷新）后以新服务端数据为准
    if (oldWidget.post.pid != widget.post.pid ||
        oldWidget.post.followUrl != widget.post.followUrl) {
      _followedOverride = null;
      _followBusy = false;
    }
  }

  /// 合并全局设置 + 单帖开关 + 页面级全局开关的禁用标签
  Set<String> get _effectiveDisabledTags {
    if (!_disableStyle && !widget.globalDisableStyle) {
      return widget.globalDisabledTags ?? const {};
    }
    final combined = Set<String>.from(widget.globalDisabledTags ?? const {});
    combined.addAll(bbcodeStyleTags);
    return combined;
  }

  /// part 扩展里改状态用（扩展不能直接调用 `State.setState`）
  void _setState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 楼层解析失败：显示降级提示，别让用户把"空白楼层"当成帖子本来就是空的
    if (widget.post.degraded) {
      return Container(
        padding: const EdgeInsets.all(12),
        color: cs.surface,
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '该楼层（${widget.post.floorText}）解析失败，可能页面结构已变更',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(12),
      color: cs.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context),
          const SizedBox(height: 8),
          if (widget.post.bbcode.isNotEmpty)
            PostHtmlWidget(
              bbcode: widget.post.bbcode,
              disabledTags: _effectiveDisabledTags,
              // 统一跟随设置：原先只在传了 globalDisabledTags 时才读，
              // 其它场景硬编码 true，导致关闭设置后部分页面仍自动链接
              autoDetectUrls: context.select<SettingsProvider, bool>(
                (s) => s.autoDetectUrls,
              ),
            )
          else
            Text(
              widget.post.bbcode,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          if (widget.post.comments.isNotEmpty) _buildComments(context),
          if (widget.post.rating != null) _buildRating(context),
          if (!widget.readOnly && !widget.post.isOp)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 评分（文字入口，显示在底部而非"更多"菜单）
                    _textAction(
                      cs,
                      '评分',
                      () => widget.onPopupAction?.call(PostCardAction.rate),
                    ),
                    const SizedBox(width: 8),
                    _textAction(cs, '回复', widget.onReply),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

}

/// 评分表格：帖内传截断后的 [entries]，弹层传全量。
class _RatingTable extends StatelessWidget {
  const _RatingTable({
    required this.columns,
    required this.entries,
    required this.hasReason,
  });

  final List<dynamic> columns;
  final List<dynamic> entries;
  final bool hasReason;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Table(
        border: TableBorder(
          top: BorderSide(color: cs.outlineVariant, width: 0.5),
          bottom: BorderSide(color: cs.outlineVariant, width: 0.5),
          horizontalInside: BorderSide(color: cs.outlineVariant, width: 0.5),
        ),
        defaultColumnWidth: const IntrinsicColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          // 表头行
          TableRow(
            decoration: BoxDecoration(color: cs.surfaceContainerHigh),
            children: [
              _cell(Text('用户', style: _headerStyle(cs))),
              ...columns.map(
                (c) => _cell(Text(c.toString(), style: _headerStyle(cs))),
              ),
              if (hasReason) _cell(Text('理由', style: _headerStyle(cs))),
            ],
          ),
          // 数据行（斑马纹便于横向阅读）
          ...entries.asMap().entries.map((pair) {
            final index = pair.key;
            final m = pair.value as Map<String, dynamic>;
            final username = m['username'] as String? ?? '';
            final uid = m['uid'] as String? ?? '';
            final scores = m['scores'] as List<dynamic>? ?? [];
            final reason = m['reason'] as String? ?? '';
            return TableRow(
              decoration: BoxDecoration(
                color: index.isOdd ? cs.surfaceContainer : null,
              ),
              children: [
                _cell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      UserAvatar(uid: uid, nickname: username, radius: 10),
                      const SizedBox(width: 4),
                      Text(
                        username,
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                ...scores.map(
                  (s) => _cell(
                    Text(
                      s.toString(),
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                if (hasReason)
                  _cell(
                    ConstrainedBox(
                      // 理由列限宽后自动换行：不截断、不加省略号
                      // （默认只展示前 10 行，行高增长可接受）
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: Text(
                        reason,
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }

  TextStyle _headerStyle(ColorScheme cs) => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    color: cs.onSurfaceVariant,
  );

  /// 评分表格单元格
  Widget _cell(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: child,
    );
  }
}
