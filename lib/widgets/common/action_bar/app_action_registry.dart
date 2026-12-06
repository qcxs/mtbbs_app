import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/mcp/mcp.dart';
import 'package:mtbbs/pages/editor/new_thread_entry.dart';
import 'package:mtbbs/pages/settings/site/site_management.dart';
import 'package:mtbbs/pages/settings/site/user_management_dialog.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:mtbbs/widgets/dialog/mcp_quick_dialog.dart';
import 'package:provider/provider.dart';

/// 全局功能注册表 —— 与站点/页面无关、任何地方都成立的动作。
///
/// 同一份声明同时供：
/// - Windows 自绘标题栏（`ActionSlot.titleBar`，按 `WindowSettings` 的顺序/显隐渲染）；
/// - 内容页顶栏的**可选**动作（用户在设置里显式加入 `contentPage` 槽位后才出现，
///   见 `ResponsiveActionBar.optionalActions`）。
///
/// id 与 `models/settings/settings_defaults.dart` 里的默认项一一对应
/// （`titleBarActionIds` / `contentPageActionIds`），测试会校验。
final Map<String, ActionSpec> kGlobalActions = {
  'mcp': ActionSpec(
    id: 'mcp',
    label: 'MCP 服务',
    icon: Icons.hub_outlined,
    canInline: true,
    // 平台没有 MCP 能力时整个入口不出现（见 docs/23 能力开关）
    available: (_) => AppCapabilities.isAvailable(AppCapability.mcpServer),
    iconBuilder: (_) => McpServerController.instance.isRunning
        ? Icons.hub
        : Icons.hub_outlined,
    active: (_) => McpServerController.instance.isRunning,
    tooltipBuilder: (_) => McpServerController.instance.isRunning
        ? 'MCP 服务运行中，点击查看 / 快捷关闭'
        : 'MCP 服务已关闭，点击开启',
    onTap: (_) => showMcpQuickDialog(),
  ),
  'post': ActionSpec(
    id: 'post',
    label: '发帖',
    icon: Icons.edit_outlined,
    canInline: true,
    // 当前站点没有版块时置灰（而不是点了才 toast）
    enabled: (_) => SiteStore.instance.forums.isNotEmpty,
    onTap: startNewThread,
  ),
  'search': ActionSpec(
    id: 'search',
    label: '搜索',
    icon: Icons.search,
    canInline: true,
    onTap: (context) => context.push('/search'),
  ),
  'site': ActionSpec(
    id: 'site',
    label: '切换站点',
    icon: Icons.dns_outlined,
    onTap: (context) =>
        SiteManagement.showPicker(context, context.read<SettingsProvider>()),
  ),
  'account': ActionSpec(
    id: 'account',
    label: '切换账号',
    icon: Icons.swap_horiz,
    onTap: (context) => showDialog<void>(
      context: context,
      builder: (_) => const UserManagementDialog(),
    ),
  ),
  'settings': ActionSpec(
    id: 'settings',
    label: '设置',
    icon: Icons.settings_outlined,
    onTap: (context) => context.push('/settings'),
  ),
};
