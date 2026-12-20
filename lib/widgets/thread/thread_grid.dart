import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/controllers/thread_list_controller.dart';
import 'package:mtbbs/core/app/site/site_scope.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/app/site/viewer_uid.dart';
import 'package:mtbbs/core/parser/parse_diagnostics.dart';
import 'package:mtbbs/models/thread_item.dart';
import 'package:mtbbs/models/thread_detail.dart';
import 'package:mtbbs/services/social_library_service.dart';
import 'package:mtbbs/widgets/common/parse_health_banner.dart';
import 'package:mtbbs/widgets/thread/thread_card.dart';
import 'package:mtbbs/widgets/dialog/page_jump_dialog.dart';
import 'package:mtbbs/widgets/layout/page_error_widget.dart';
import 'package:mtbbs/widgets/layout/state_views.dart';

part 'thread_grid_build.dart';
part 'thread_grid_paginator.dart';

/// 通用帖子列表网格
///
/// 功能：
/// - 下拉刷新
/// - 分页器（上一页 / 页码 / 下一页），切换时滚动到顶部
/// - 响应式列数（手机 1 列，平板 2 列，桌面 3 列）
/// - 加载中骨架屏
/// - 空状态、错误状态显示
class ThreadGrid extends StatefulWidget {
  final ThreadListController controller;
  final bool visible;
  final void Function(ThreadItem item)? onViewReplies;
  final Map<int, List<PostItem>> expandedReplies;
  final Set<int> loadingReplies;
  final Map<int, String> errorReplies;

  /// 空列表时的提示文案 / 图标（搜索等场景可定制）
  final String emptyText;
  final IconData emptyIcon;

  /// 关键词高亮：非空时透传给 [ThreadCard]（搜索场景使用）
  final String highlight;

  /// 供"重复点击 Tab 回到顶部"取用：列表控制器 → 该列表的滚动控制器
  /// （滚动控制器在 State 里是私有的，外面够不着，只能这样暴露）
  static final Map<ThreadListController, ScrollController> scrollControllers =
      {};

  const ThreadGrid({
    super.key,
    required this.controller,
    this.visible = true,
    this.onViewReplies,
    this.expandedReplies = const {},
    this.loadingReplies = const {},
    this.errorReplies = const {},
    this.emptyText = '暂无帖子',
    this.emptyIcon = Icons.inbox_outlined,
    this.highlight = '',
  });

  @override
  State<ThreadGrid> createState() => _ThreadGridState();
}

class _ThreadGridState extends State<ThreadGrid>
    with AutomaticKeepAliveClientMixin {
  bool _everLoaded = false;
  final ScrollController _scrollController = ScrollController();
  List<ThreadItem>? _lastItems;
  int _lastPage = 1;
  LoadState _lastState = LoadState.initial;
  ParseIssue? _lastIssue;
  bool _issueDismissed = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    ThreadGrid.scrollControllers[widget.controller] = _scrollController;
    widget.controller.addListener(_onStateChanged);
  }

  @override
  void didUpdateWidget(ThreadGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onStateChanged);
      widget.controller.addListener(_onStateChanged);
    }
    if (!oldWidget.visible && widget.visible) {
      _checkLoad();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.visible) {
      _checkLoad();
    }
  }

  @override
  void dispose() {
    ThreadGrid.scrollControllers.remove(widget.controller);
    widget.controller.removeListener(_onStateChanged);
    _scrollController.dispose();
    super.dispose();
  }

  void _checkLoad() {
    if (_everLoaded) return;
    if (widget.controller.state == LoadState.initial) {
      _everLoaded = true;
      widget.controller.loadInitial();
    }
  }

  void _onStateChanged() {
    if (!mounted) return;
    final ctrl = widget.controller;
    // 数据或状态任一变化时触发重建。列表用「对象身份」判断而非条数：
    // 刷新后新数据条数可能完全相同，只比条数会漏判 → UI 保留旧内容。
    if (identical(ctrl.items, _lastItems) &&
        ctrl.page == _lastPage &&
        ctrl.state == _lastState &&
        identical(ctrl.parseIssue, _lastIssue))
      return;
    // 新的解析告警 = 新问题，上一次的「忽略」不再适用
    if (!identical(ctrl.parseIssue, _lastIssue)) _issueDismissed = false;
    // 新的一批数据：顺带把「已关闭」状态补写进本地资料库（只影响已收藏的帖子）
    if (!identical(ctrl.items, _lastItems)) _recordThreadStatuses(ctrl.items);
    _lastIssue = ctrl.parseIssue;
    _lastItems = ctrl.items;
    _lastPage = ctrl.page;
    _lastState = ctrl.state;
    setState(() {});
  }

  /// 把列表上的标题状态徽标（回收站 / 关闭 / 已关闭…）写进本地资料库。
  ///
  /// 收藏页模板不输出主题状态，这是"已知关闭"的唯一来源（见 docs/30）。
  /// 零额外请求；任何异常都不影响列表渲染。
  void _recordThreadStatuses(List<ThreadItem> items) {
    if (items.isEmpty) return;
    final viewerUid = currentViewerUid(context);
    if (viewerUid.isEmpty) return;
    SocialLibraryService.instance
        .recordThreadStatuses(
          host: SiteStore.instance.host,
          viewerUid: viewerUid,
          items: items.map((e) => e.toJson()).toList(),
        )
        .catchError((Object _) => 0);
  }

  /// 页面切换时滚动到顶部
  void _handlePageChange() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // AutomaticKeepAliveClientMixin 要求 build 调用 super.build 以注册 keep-alive
    super.build(context);
    return _buildPage(context);
  }

  /// 供 part 扩展使用（扩展无法直接访问受保护的 setState）
  void _setState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  // ==================== 响应式列数 ====================

  int _crossAxisCount(double width) {
    if (width >= 900) return 3;
    if (width >= 600) return 2;
    return 1;
  }

  double _gridSpacing(double width) {
    return width >= 600 ? 8 : 0;
  }
}
