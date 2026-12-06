import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/core/utils/clipboard_helper.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:mtbbs/widgets/common/action_bar/app_action_registry.dart';
import 'package:mtbbs/widgets/common/action_bar/responsive_action_bar.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';

/// 通用页面顶部操作组件
///
/// ```dart
/// AppBar(
///   actions: [
///     PageActions(
///       url: _pageUrl,
///       onRefresh: () => _fetch(page: 1),
///       loading: _loading,
///       copyLabel: '复制帖子链接',
///       actions: [ ...页面专属动作（ActionSpec） ],
///     ),
///   ],
/// )
/// ```
///
/// 布局与配置：
/// - 窗口够宽时按用户配置的顺序外露（刷新强制外露；搜索等可竞争）；
/// - 放不下的收进「更多」；窄屏（< [kActionBarInlineMinWidth]）全部进菜单；
/// - 顺序与显隐来自 设置 → 外观与启动 →「内容页操作按钮」
///   （`ActionSlot.contentPage`，见 docs/26）。
///
/// [extraItems] / [onExtraSelected] 是旧接口：菜单项不参与配置与排序，
/// 原样追加在「更多」末尾。新页面请改用 [actions]。
class PageActions extends StatelessWidget {
  /// 当前页面 URL，用于"在浏览器打开"和"复制链接"
  final String url;

  /// 刷新回调，为 null 时不显示刷新按钮
  final VoidCallback? onRefresh;

  /// 加载中，为 true 时禁用刷新按钮
  final bool? loading;

  /// 复制链接时的提示文字，如"复制帖子链接"、"复制个人主页链接"
  final String? copyLabel;

  /// 页面专属动作（参与排序 / 显隐配置）
  final List<ActionSpec> actions;

  /// 独立配置分组（帖子 / 个人空间）；null = 使用通用内容页配置
  final ContentPageGroup? group;

  /// 旧接口：直接拼菜单项（不参与配置），追加到「更多」末尾
  final List<PopupMenuEntry<String>>? extraItems;

  /// 旧接口：[extraItems] 的选中回调
  final void Function(String)? onExtraSelected;

  const PageActions({
    super.key,
    required this.url,
    this.onRefresh,
    this.loading,
    this.copyLabel,
    this.actions = const [],
    this.group,
    this.extraItems,
    this.onExtraSelected,
  });

  void _openInBrowser(BuildContext context) {
    context.push('/browser?url=${Uri.encodeComponent(url)}&intercept=false');
  }

  Future<void> _copyLink(BuildContext context) async {
    final ok = await ClipboardHelper.write(url);
    showToast(
      ok ? (copyLabel ?? '链接已复制') : '复制到剪切板失败',
      duration: const Duration(seconds: 1),
    );
  }

  void _openSearch(BuildContext context) {
    context.push('/search');
  }

  /// 通用动作（刷新 / 搜索 / 浏览器打开 / 复制链接）+ 页面专属动作
  List<ActionSpec> _buildActions() => [
    if (onRefresh != null)
      ActionSpec(
        id: 'refresh',
        label: '刷新',
        icon: Icons.refresh_rounded,
        // 窄屏也保留一键刷新（原行为）；用户可在设置里隐藏
        alwaysInline: true,
        enabled: (_) => loading != true,
        onTap: (_) => onRefresh!.call(),
      ),
    if (url.isNotEmpty) ...[
      ActionSpec(
        id: 'search',
        label: '搜索',
        icon: Icons.search,
        canInline: true,
        onTap: _openSearch,
      ),
      ActionSpec(
        id: 'openBrowser',
        label: '在浏览器中打开',
        icon: Icons.open_in_browser,
        canInline: true,
        onTap: _openInBrowser,
      ),
      ActionSpec(
        id: 'copyLink',
        label: copyLabel ?? '复制链接',
        icon: Icons.link,
        canInline: true,
        onTap: _copyLink,
      ),
    ],
    ...actions,
  ];

  @override
  Widget build(BuildContext context) {
    return ResponsiveActionBar(
      slot: ActionSlot.contentPage,
      groupKey: group?.key,
      actions: _buildActions(),
      // 全局功能（MCP / 发帖 / 切换站点…）：只在用户把它们加进本槽位时才出现
      optionalActions: kGlobalActions.values.toList(growable: false),
      legacyMenuItems: extraItems,
      onLegacySelected: onExtraSelected,
    );
  }
}
