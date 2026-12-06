import 'package:flutter/material.dart';
import 'package:mtbbs/models/managed_item.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';

/// 动作的**预览元数据**：设置页据此画出图标/外露规则标签与预览条。
///
/// 只描述展示信息，不影响真实行为（真实声明在各页面/注册表里）。
/// id 必须与 `settings_defaults.dart` 的默认项对应
/// （`test/widgets/action_bar_test.dart` 会校验缺失）。
class ActionMeta {
  const ActionMeta({
    required this.icon,
    this.canInline = false,
    this.alwaysInline = false,
    this.allowUserInline = true,
    this.stateHint,
  });

  final IconData icon;
  final bool canInline;
  final bool alwaysInline;

  /// 是否允许用户在设置页切换"允许外露"（危险动作设 false）
  final bool allowUserInline;

  /// 动作何时出现/变化（设置页给用户看的说明）
  final String? stateHint;
}

const Map<String, ActionMeta> kActionMeta = {
  // 全局功能（标题栏 / 内容页可选）
  'mcp': ActionMeta(
    icon: Icons.hub_outlined,
    canInline: true,
    stateHint: '运行中图标变实心并高亮',
  ),
  'post': ActionMeta(
    icon: Icons.edit_outlined,
    canInline: true,
    stateHint: '当前站点没有版块时置灰',
  ),
  'site': ActionMeta(icon: Icons.dns_outlined),
  'account': ActionMeta(icon: Icons.swap_horiz),
  'settings': ActionMeta(icon: Icons.settings_outlined),
  // 内容页通用
  'refresh': ActionMeta(
    icon: Icons.refresh_rounded,
    canInline: true,
    alwaysInline: true,
  ),
  'search': ActionMeta(icon: Icons.search, canInline: true),
  'openBrowser': ActionMeta(icon: Icons.open_in_browser, canInline: true),
  'copyLink': ActionMeta(icon: Icons.link, canInline: true),
  // 帖子页
  'read_later': ActionMeta(
    icon: Icons.bookmark_add_outlined,
    stateHint: '已加入时变为「移出稍后再看」',
  ),
  'switch_version': ActionMeta(
    icon: Icons.layers_outlined,
    stateHint: '仅离线缓存模式',
  ),
  'reload_latest': ActionMeta(
    icon: Icons.refresh_rounded,
    stateHint: '仅离线缓存模式',
  ),
  'view_cache': ActionMeta(icon: Icons.history),
  'save_offline': ActionMeta(
    icon: Icons.download_outlined,
    stateHint: '正文已加载后可用',
  ),
  'codec_tool': ActionMeta(icon: Icons.code),
  'prev_thread': ActionMeta(
    icon: Icons.chevron_left,
    stateHint: 'tid > 1 时可用',
  ),
  'next_thread': ActionMeta(icon: Icons.chevron_right),
  // 个人空间
  'save_image': ActionMeta(
    icon: Icons.save_alt,
    stateHint: '平台支持保存图片时出现',
  ),
  'src_follow': ActionMeta(icon: Icons.sync, stateHint: '单选：当前数据源打勾'),
  'src_mobile': ActionMeta(icon: Icons.smartphone_outlined),
  'src_desktop': ActionMeta(icon: Icons.desktop_windows_outlined),
  'prev_user': ActionMeta(
    icon: Icons.chevron_left,
    stateHint: 'uid > 1 时可用',
  ),
  'next_user': ActionMeta(icon: Icons.chevron_right),
  // 编辑器
  'editor_minimize': ActionMeta(
    icon: Icons.picture_in_picture_alt_outlined,
    canInline: true,
    stateHint: '提交中禁用',
  ),
  'editor_save': ActionMeta(icon: Icons.save_outlined, canInline: true),
  'editor_history': ActionMeta(icon: Icons.history),
  'editor_markdown': ActionMeta(icon: Icons.article_outlined),
  'editor_toolbar': ActionMeta(icon: Icons.tune),
  'editor_info': ActionMeta(icon: Icons.info_outline, canInline: true),
  'editor_browser': ActionMeta(icon: Icons.open_in_browser, canInline: true),
  'editor_refresh': ActionMeta(
    icon: Icons.refresh_rounded,
    canInline: true,
    stateHint: '页面数据加载中禁用',
  ),
  // 内置浏览器
  'browser_refresh': ActionMeta(
    icon: Icons.refresh,
    alwaysInline: true,
  ),
  'browser_intercept': ActionMeta(
    icon: Icons.shield_outlined,
    canInline: true,
    stateHint: '启用时图标变实心',
  ),
  'browser_desktop': ActionMeta(
    icon: Icons.desktop_windows,
    stateHint: '当前模式菜单里打勾',
  ),
  'browser_copyUrl': ActionMeta(icon: Icons.copy, canInline: true),
  'browser_openExternal': ActionMeta(icon: Icons.open_in_new, canInline: true),
  // 破坏性 / 退出类：不提供"允许外露"开关，避免误触
  'browser_clearCache': ActionMeta(
    icon: Icons.cached,
    allowUserInline: false,
  ),
  'browser_exit': ActionMeta(
    icon: Icons.exit_to_app,
    allowUserInline: false,
  ),
  // 消息页
  'message_probe': ActionMeta(
    icon: Icons.notifications_active_outlined,
    canInline: true,
  ),
  'message_refresh': ActionMeta(icon: Icons.refresh, canInline: true),
};

/// 设置页预览用的动作（无副作用：点击不执行真实操作，由预览模式禁用）
ActionSpec previewActionSpec(ManagedItem item) {
  final meta = kActionMeta[item.id];
  return ActionSpec(
    id: item.id,
    label: item.name,
    icon: meta?.icon ?? Icons.circle_outlined,
    canInline: meta?.canInline ?? false,
    allowsUserInline: meta?.allowUserInline ?? true,
    alwaysInline: meta?.alwaysInline ?? false,
    onTap: (_) {},
  );
}
