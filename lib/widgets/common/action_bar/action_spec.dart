import 'package:flutter/material.dart';

/// 顶栏动作槽位：不同区域的配置与宽度预算互不影响。
///
/// [key] 用于持久化（`ActionSettings.slots`），**稳定不可改**。
enum ActionSlot {
  /// Windows 自绘标题栏（仅 Windows 渲染，见 `docs/23`）
  titleBar('titleBar'),

  /// 内容页 AppBar（`PageActions`）
  contentPage('contentPage'),

  /// 编辑器 AppBar（`editor_page_layout.dart`）
  editor('editor'),

  /// 内置浏览器 AppBar（`browser_page_build.dart`）
  browser('browser'),

  /// 消息页顶栏（TabBar 右侧的操作）
  message('message');

  const ActionSlot(this.key);

  final String key;
}

/// 内容页的**独立配置分组**：这些页面可以各自排序/显隐，未配置时继承
/// `ActionSlot.contentPage`（通用）。
enum ContentPageGroup {
  /// 帖子详情页
  thread('thread'),

  /// 个人空间（用户主页）
  profile('profile');

  const ContentPageGroup(this.key);

  final String key;
}

/// 一个可出现在顶栏/动作条上的动作声明。
///
/// 设计约束（见 docs/02「动作条」）：
/// - **顺序与显隐**由用户配置（`SettingsProvider.actionBarItems`）决定；
/// - **能不能用**由 [available] 决定（配置显式打开也不会在不可用的页面出现）；
/// - **外露还是进「更多」**由宽度 + [canInline] / [alwaysInline] 决定。
class ActionSpec {
  const ActionSpec({
    required this.id,
    required this.label,
    required this.icon,
    required this.onTap,
    this.canInline = false,
    this.allowsUserInline = true,
    this.alwaysInline = false,
    this.available,
    this.enabled,
    this.selected,
    this.active,
    this.labelBuilder,
    this.iconBuilder,
    this.tooltipBuilder,
    this.inlineBuilder,
  });

  /// 全局唯一 id（配置按 id 存；新增/改名都要同步 `settings_defaults.dart`）
  final String id;

  /// 菜单文案（[labelBuilder] 优先）
  final String label;

  final IconData icon;

  /// 点击行为
  final void Function(BuildContext context) onTap;

  /// 是否允许在宽度足够时外露成图标按钮；false = 永远在「更多」菜单里
  final bool canInline;

  /// 是否允许用户改 [canInline]（白名单）：危险动作（清缓存/退出等）设 false，
  /// 设置页不提供"允许外露"开关
  final bool allowsUserInline;

  /// 强制外露、不参与宽度竞争（如刷新：窄屏也要一键可达）。
  /// 优先于 [canInline]。
  final bool alwaysInline;

  /// 运行时可用性：false = 该动作在**当前页面**完全不出现
  final bool Function(BuildContext context)? available;

  /// 运行时禁用态：出现但置灰
  final bool Function(BuildContext context)? enabled;

  /// 选中态（如"数据源：跟随浏览模式 / 移动版 / 桌面版"单选），菜单里显示对勾
  final bool Function(BuildContext context)? selected;

  /// 激活态（如 MCP 正在运行）：外露按钮用主题色表示
  final bool Function(BuildContext context)? active;

  /// 动态菜单文案（如「稍后再看 / 移出稍后再看」）
  final String Function(BuildContext context)? labelBuilder;

  /// 动态图标（与 [labelBuilder] 配套）
  final IconData Function(BuildContext context)? iconBuilder;

  /// 动态 tooltip（默认用 [label]；如 MCP 需要显示运行状态）
  final String Function(BuildContext context)? tooltipBuilder;

  /// 外露时改用自定义小部件（如加载中的 spinner）；返回 null 时用默认图标按钮
  final Widget? Function(BuildContext context)? inlineBuilder;

  String labelFor(BuildContext context) =>
      labelBuilder?.call(context) ?? label;

  /// 仅用于"用户配置覆盖默认外露策略"时复制一份
  ActionSpec copyWith({bool? canInline, bool? alwaysInline}) => ActionSpec(
    id: id,
    label: label,
    icon: icon,
    onTap: onTap,
    canInline: canInline ?? this.canInline,
    allowsUserInline: allowsUserInline,
    alwaysInline: alwaysInline ?? this.alwaysInline,
    available: available,
    enabled: enabled,
    selected: selected,
    active: active,
    labelBuilder: labelBuilder,
    iconBuilder: iconBuilder,
    tooltipBuilder: tooltipBuilder,
    inlineBuilder: inlineBuilder,
  );

  IconData iconFor(BuildContext context) =>
      iconBuilder?.call(context) ?? icon;

  String tooltipFor(BuildContext context) =>
      tooltipBuilder?.call(context) ?? labelFor(context);

  bool isAvailable(BuildContext context) => available?.call(context) ?? true;

  bool isEnabled(BuildContext context) => enabled?.call(context) ?? true;

  bool isSelected(BuildContext context) => selected?.call(context) ?? false;

  bool isActive(BuildContext context) => active?.call(context) ?? false;
}
