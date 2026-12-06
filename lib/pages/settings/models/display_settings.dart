import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/config/nav_config.dart';
import 'package:mtbbs/core/app/assets/avatar_url.dart';
import 'package:mtbbs/pages/settings/site/default_tab_dialog.dart';
import 'package:mtbbs/pages/settings/site/home_sections_sheet.dart';
import 'package:mtbbs/pages/settings/models/settings_model.dart';
import 'package:mtbbs/pages/settings/widgets/dialogs.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/dialog/managed_list_dialog.dart';

/// 外观组设置项
List<SettingsModel> displaySettings() => [
  NormalSetting(
    title: '主题模式',
    icon: Icons.brightness_6,
    subtitleBuilder: (s) => themeModeLabel(s.themeMode),
    onTap: (ctx, s) => showThemeModeDialog(ctx, s),
  ),
  NormalSetting(
    title: '主题色',
    icon: Icons.palette,
    subtitleBuilder: (s) => _colorNameFor(s.seedColor),
    onTap: (ctx, s) => showColorPickerDialog(ctx, s),
  ),
  SwitchSetting(
    title: '纯黑主题',
    subtitle: '深色模式下使用纯黑背景',
    icon: Icons.dark_mode,
    value: (s) => s.isPureBlackTheme,
    onChanged: (ctx, s, v) => s.setPureBlackTheme(v),
  ),
  NormalSetting(
    title: '默认启动页',
    icon: Icons.tab,
    subtitleBuilder: (s) => _tabNameFor(s.defaultTabIndex),
    onTap: (ctx, s) => DefaultTabDialog.show(ctx, s),
  ),
  // 各顶栏动作的统一入口（独立页面）：帖子 / 个人空间 / 其它内容页 / 编辑器 /
  // 浏览器 / 消息页 / 标题栏（仅 Windows）。页面内可排序、显隐、预览。
  NormalSetting(
    title: '页面操作按钮',
    icon: Icons.more_horiz,
    subtitle: Platform.isWindows
        ? '标题栏 / 帖子 / 个人空间 / 编辑器 / 浏览器 / 消息页：分别配置并可预览'
        : '帖子 / 个人空间 / 编辑器 / 浏览器 / 消息页：分别配置并可预览',
    onTap: (ctx, s) => ctx.push('/settings/actions'),
  ),
  SwitchSetting(
    title: '返回键双击退出',
    subtitle: '关闭后，在默认页按一次返回键即退出（仅 Android）',
    icon: Icons.keyboard_return,
    value: (s) => s.doubleBackExit,
    onChanged: (ctx, s, v) => s.setDoubleBackExit(v),
  ),
  NormalSetting(
    title: '首页区块',
    icon: Icons.dashboard_customize,
    subtitleBuilder: (s) => '${s.visibleHomeSections.length} 个区块，可调顺序与默认展开',
    onTap: (ctx, s) => showHomeSectionsSheet(ctx),
  ),
  NormalSetting(
    title: '导读 Tab',
    icon: Icons.view_agenda_outlined,
    subtitleBuilder: (s) => '${s.tabOrder.length} 个 Tab，可调顺序与显隐',
    onTap: (ctx, s) => _showGuideTabOrderDialog(ctx, s),
  ),
  NormalSetting(
    title: '消息页 Tab',
    icon: Icons.tab_unselected_outlined,
    subtitleBuilder: (s) => '${s.noticeTabOrder.length} 个 Tab，可调顺序与显隐',
    onTap: (ctx, s) => _showNoticeTabOrderDialog(ctx, s),
  ),
  SwitchSetting(
    title: '常用项自动前排',
    subtitle: '第 1 个固定（默认进入项），其余的按使用次数靠前；手工排序后重新统计',
    icon: Icons.auto_awesome_motion,
    value: (s) => s.autoFrequentTabs,
    onChanged: (ctx, s, v) => s.setAutoFrequentTabs(v),
  ),
  NormalSetting(
    title: '图片最大宽度',
    icon: Icons.photo_size_select_large,
    subtitleBuilder: (s) => '${s.maxImageWidth}px，窄屏自动占满',
    onTap: (ctx, s) => showNumberDialog(
      context: ctx,
      title: '图片最大宽度',
      description: '宽屏下帖子图片的最大宽度（100-2000px）。窄屏（手机）不受限制，自动占满宽度。',
      initValue: s.maxImageWidth,
      min: 100,
      max: 2000,
      helperText: '默认 600px',
      onSave: (v) => s.setMaxImageWidth(v),
    ),
  ),
  SwitchSetting(
    title: '显示头像',
    subtitle: '关闭后不再请求头像图片，仅显示文字',
    icon: Icons.face,
    value: (s) => s.showAvatars,
    onChanged: (ctx, s, v) => s.setShowAvatars(v),
  ),
  NormalSetting(
    title: '头像尺寸',
    icon: Icons.photo_size_select_actual,
    subtitleBuilder: (s) => s.avatarSizeMode.label,
    onTap: (ctx, s) => _showAvatarSizeDialog(ctx, s),
  ),
];

/// 导读 Tab 的排序 / 显隐（与导读页里"Tab 排序"入口共用同一份设置）。
/// 手动排序会清空常用记录，之后按使用习惯重新累计。
Future<void> _showGuideTabOrderDialog(
  BuildContext context,
  SettingsProvider settings,
) => showManagedListDialog(
  context: context,
  title: '导读 Tab',
  items: settings.guideTabs,
  allowAdd: false,
  allowDelete: false,
  allowEdit: false,
  allowReorder: true,
  allowToggleVisibility: true,
  onReorder: (from, to) => settings.moveTab(from, to),
  onToggleVisibility: (id) => settings.toggleTab(id),
  emptyHint: '暂无 Tab',
);

/// 消息页 Tab 的排序 / 显隐
Future<void> _showNoticeTabOrderDialog(
  BuildContext context,
  SettingsProvider settings,
) => showManagedListDialog(
  context: context,
  title: '消息页 Tab',
  items: settings.noticeTabs,
  allowAdd: false,
  allowDelete: false,
  allowEdit: false,
  allowReorder: true,
  allowToggleVisibility: true,
  onReorder: (from, to) => settings.moveNoticeTab(from, to),
  onToggleVisibility: (id) => settings.toggleNoticeTab(id),
  emptyHint: '暂无 Tab',
);

Future<void> _showAvatarSizeDialog(
  BuildContext context,
  SettingsProvider settings,
) async {
  final picked = await showSelectDialog<AvatarSizeMode>(
    context: context,
    title: '头像尺寸',
    options: [
      for (final mode in AvatarSizeMode.values)
        SelectOption(
          value: mode,
          icon: _avatarSizeIcon(mode),
          label: mode.label,
          description: _avatarSizeDesc(mode),
        ),
    ],
    selected: settings.avatarSizeMode,
  );
  if (picked != null) await settings.setAvatarSizeMode(picked);
}

String _tabNameFor(int index) {
  if (index < 0 || index >= navItems.length) return '';
  return navItems[index].label;
}

String _colorNameFor(Color color) {
  for (final entry in SettingsProvider.presetColors.entries) {
    if (entry.value.toARGB32() == color.toARGB32()) return entry.key;
  }
  return '自定义';
}

IconData _avatarSizeIcon(AvatarSizeMode mode) {
  switch (mode) {
    case AvatarSizeMode.auto:
      return Icons.auto_awesome;
    case AvatarSizeMode.small:
      return Icons.photo_size_select_small;
    case AvatarSizeMode.middle:
      return Icons.photo_size_select_actual;
    case AvatarSizeMode.big:
      return Icons.photo_size_select_large;
  }
}

String _avatarSizeDesc(AvatarSizeMode mode) {
  switch (mode) {
    case AvatarSizeMode.auto:
      return '按头像显示大小自动选择 small / middle / big（原行为）';
    case AvatarSizeMode.small:
      return '所有头像统一加载小尺寸';
    case AvatarSizeMode.middle:
      return '所有头像统一加载中尺寸（默认）';
    case AvatarSizeMode.big:
      return '所有头像统一加载大尺寸';
  }
}
