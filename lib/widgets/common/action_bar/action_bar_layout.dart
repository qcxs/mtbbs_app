import 'package:mtbbs/models/managed_item.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';

/// 动作按钮的标准占用宽度（`IconButton` 默认 48，估计值略小以免过度保守）
const double kActionBarItemWidth = 44;

/// 窄于该宽度时不做外露（全部进「更多」），避免和标题抢空间。
///
/// 手机竖屏（< 560）保持"菜单优先"的既有习惯；平板/桌面才逐步外露。
const double kActionBarInlineMinWidth = 560;

/// 默认最多外露多少个动作（含固定外露的刷新）。
///
/// 不设上限时，用户把全局功能都加进来、窗口又够宽，会一排图标把标题挤没。
const int kActionBarMaxInline = 4;

/// 各槽位的外露上限默认值（编辑器可外露项更多，单独放宽）。
int defaultActionBarMaxInline(ActionSlot slot) =>
    slot == ActionSlot.editor ? 5 : kActionBarMaxInline;

/// 各槽位标题区预留宽度的默认值（`AppBar` 测不到标题实际宽度，用保守常量）
double defaultActionBarReservedWidth(ActionSlot slot) => switch (slot) {
  // 浏览器左侧只有关闭按钮；消息栏本身就挤在 TabBar 右侧
  ActionSlot.browser || ActionSlot.message => 120,
  // 编辑器还有身份头像、预览切换、发布按钮
  ActionSlot.editor => 280,
  // 标题栏由自身处理窗口三键与标题预留
  ActionSlot.titleBar => 0,
  ActionSlot.contentPage => 220,
};

/// 用户对"是否允许外露"的逐动作覆盖（存 `ManagedItem.data['inline']`）
bool? actionItemInlineOverride(ManagedItem item) {
  final v = item.data?['inline'];
  return v is bool ? v : null;
}

/// 把用户的"允许外露"覆盖应用到动作声明上。
///
/// 只对 [ActionSpec.allowsUserInline] 为 true 的动作生效：危险动作即便配置里
/// 写了 `inline: true` 也不会外露（白名单优先级高于用户配置）。
List<ActionSpec> applyActionInlineOverrides(
  List<ActionSpec> specs,
  List<ManagedItem> config,
) {
  if (config.isEmpty) return specs;
  final byId = {for (final item in config) item.id: item};
  return [
    for (final spec in specs)
      if (spec.allowsUserInline &&
          byId[spec.id] != null &&
          actionItemInlineOverride(byId[spec.id]!) != null &&
          actionItemInlineOverride(byId[spec.id]!) != spec.canInline)
        spec.copyWith(
          canInline: actionItemInlineOverride(byId[spec.id]!)!,
        )
      else
        spec,
  ];
}

/// 给定可用宽度，能外露多少个动作（其余进「更多」）。
///
/// 规则：能全放就全放；放不下时必须额外留出一个「更多」按钮的位置；
/// 连一个都放不下返回 0（调用方不显示「更多」，避免继续挤压标题）。
int actionBarInlineCount({
  required double width,
  required int itemCount,
  double itemWidth = kActionBarItemWidth,
}) {
  if (itemCount <= 0 || width < itemWidth) return 0;
  final fitAll = (width / itemWidth).floor();
  if (fitAll >= itemCount) return itemCount;
  return ((width - itemWidth) / itemWidth).floor().clamp(0, itemCount);
}

/// 按用户配置给动作排序并过滤显隐。
///
/// [config] 为空（未配置）时保持页面声明顺序；配置里出现、但本页没有的 id
/// 直接忽略；本页声明、但配置里没有的 id（新版本新增动作）追加到末尾——
/// 与 `ActionSettings.fromMap` 的"老配置自愈"语义一致。
List<ActionSpec> orderActionSpecs(
  List<ActionSpec> specs,
  List<ManagedItem> config,
) {
  if (config.isEmpty) return List<ActionSpec>.from(specs);
  final remaining = {for (final spec in specs) spec.id: spec};
  final ordered = <ActionSpec>[];
  for (final item in config) {
    final spec = remaining.remove(item.id);
    if (spec == null) continue; // 本页没有这个动作
    if (!item.visible) continue; // 用户隐藏
    ordered.add(spec);
  }
  for (final spec in specs) {
    if (remaining.containsKey(spec.id)) ordered.add(spec);
  }
  return ordered;
}

/// 一次动作条排布的结果：外露哪些、进「更多」哪些（都按配置顺序）
class ActionBarLayout {
  const ActionBarLayout({required this.inline, required this.menu});

  final List<ActionSpec> inline;
  final List<ActionSpec> menu;
}

/// 动作条的唯一排布决策（真实渲染与设置页预览**共用**，避免两边漂移）。
///
/// [actions] 需已排序（`orderActionSpecs`）并过滤掉不可用（`isAvailable`）。
ActionBarLayout resolveActionBarLayout({
  required List<ActionSpec> actions,
  required double width,
  required double reservedWidth,
  double minInlineWidth = kActionBarInlineMinWidth,
  int maxInline = kActionBarMaxInline,
}) {
  final alwaysInline = [
    for (final spec in actions)
      if (spec.alwaysInline) spec,
  ];
  final candidates = [
    for (final spec in actions)
      if (spec.canInline && !spec.alwaysInline) spec,
  ];
  final allowedOthers = (maxInline - alwaysInline.length).clamp(0, maxInline);
  final usable =
      width - reservedWidth - alwaysInline.length * kActionBarItemWidth;
  final fit = width < minInlineWidth
      ? 0
      : actionBarInlineCount(
          width: usable,
          itemCount: candidates.length,
        ).clamp(0, allowedOthers);
  final inlineIds = {
    for (final spec in alwaysInline) spec.id,
    for (final spec in candidates.take(fit)) spec.id,
  };
  return ActionBarLayout(
    inline: [
      for (final spec in actions)
        if (inlineIds.contains(spec.id)) spec,
    ],
    menu: [
      for (final spec in actions)
        if (!inlineIds.contains(spec.id)) spec,
    ],
  );
}
