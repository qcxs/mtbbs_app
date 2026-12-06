import 'package:flutter/material.dart';
import 'package:mtbbs/models/managed_item.dart';
import 'package:mtbbs/mcp/mcp.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/common/action_bar/action_bar_layout.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:provider/provider.dart';

/// 通用响应式动作条：宽度够就外露成图标按钮，放不下的收进「更多」。
///
/// 三个输入决定最终形态：
/// 1. **页面声明**（[actions]）——有哪些动作、点击做什么、是否允许外露；
/// 2. **用户配置**（`SettingsProvider.actionBarItemsFor`）——顺序与显隐，
///    内容页可按 [groupKey] 独立覆盖；
/// 3. **窗口宽度**——外露几个（[resolveActionBarLayout]）。
///
/// [legacyMenuItems] 是旧 `PageActions.extraItems` 的兼容入口：这些菜单项
/// 不参与配置与排序，原样追加在「更多」菜单末尾。
class ResponsiveActionBar extends StatelessWidget {
  const ResponsiveActionBar({
    super.key,
    required this.slot,
    required this.actions,
    this.optionalActions,
    this.groupKey,
    this.legacyMenuItems,
    this.onLegacySelected,
    this.reservedWidth,
    this.minInlineWidth = kActionBarInlineMinWidth,
    this.maxInline,
    this.pinnedActionIds = const {},
    this.configOverride,
    this.previewMode = false,
  });

  final ActionSlot slot;
  final List<ActionSpec> actions;

  /// 可选动作（如全局功能）：**只有出现在槽位配置里才显示**，
  /// 避免"默认给每个内容页塞一堆全局按钮"。
  final List<ActionSpec>? optionalActions;

  /// 内容页独立配置的分组（`ContentPageGroup.key`）；null = 用通用配置
  final String? groupKey;

  /// 旧接口：不参与配置，直接追加到菜单末尾
  final List<PopupMenuEntry<String>>? legacyMenuItems;
  final void Function(String value)? onLegacySelected;

  /// 预留给 leading + 标题的宽度；null 时按槽位取默认值
  final double? reservedWidth;

  /// 低于该宽度不做外露（全部进「更多」）
  final double minInlineWidth;

  /// 外露上限；null 时按槽位取 [defaultActionBarMaxInline]
  final int? maxInline;

  /// **强制常驻**的动作 id：忽略用户的隐藏配置，且固定外露。
  /// 用于安全逃生阀（如"全部改用内置浏览器"时的「设置」入口）。
  final Set<String> pinnedActionIds;

  /// 设置页预览用：直接给配置，不读 Provider
  final List<ManagedItem>? configOverride;

  /// 预览模式：按钮不可点（tooltip 仍可见）
  final bool previewMode;

  @override
  Widget build(BuildContext context) {
    final config =
        configOverride ??
        context.watch<SettingsProvider>().actionBarItemsFor(
          slot.key,
          group: groupKey,
        );
    final declaredIds = {for (final spec in actions) spec.id};
    final configuredIds = {
      for (final item in config) item.id,
      ...pinnedActionIds,
    };
    // 可选动作只在配置里出现、且页面没有同名动作时才加（防止重复 id）
    final merged = [
      ...actions,
      for (final spec in optionalActions ?? const <ActionSpec>[])
        if (configuredIds.contains(spec.id) && !declaredIds.contains(spec.id))
          spec,
    ];
    // 强制常驻项：忽略用户的隐藏配置
    final orderingConfig = pinnedActionIds.isEmpty
        ? config
        : [
            for (final item in config)
              pinnedActionIds.contains(item.id)
                  ? item.copyWith(visible: true)
                  : item,
          ];
    var specs = orderActionSpecs(
      merged.where((a) => a.isAvailable(context)).toList(growable: false),
      orderingConfig,
    );
    // 用户在设置里逐动作改过"允许外露"的话，按白名单覆盖默认策略
    var effective = applyActionInlineOverrides(specs, orderingConfig);
    if (pinnedActionIds.isNotEmpty) {
      // 逃生阀：固定外露，不参与宽度竞争，也不受外露上限限制
      effective = [
        for (final spec in effective)
          pinnedActionIds.contains(spec.id)
              ? spec.copyWith(canInline: true, alwaysInline: true)
              : spec,
      ];
    }
    final width = MediaQuery.sizeOf(context).width;
    final layout = resolveActionBarLayout(
      actions: effective,
      width: width,
      reservedWidth: reservedWidth ?? defaultActionBarReservedWidth(slot),
      minInlineWidth: minInlineWidth,
      maxInline: maxInline ?? defaultActionBarMaxInline(slot),
    );

    // MCP 运行态会影响图标/颜色，订阅一次即可（标题栏与内容页共用同一注册表）
    return ListenableBuilder(
      listenable: McpServerController.instance,
      builder: (context, _) {
        final hasLegacy = legacyMenuItems != null && legacyMenuItems!.isNotEmpty;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final spec in layout.inline)
              _ActionIconButton(action: spec, previewMode: previewMode),
            if (layout.menu.isNotEmpty || hasLegacy)
              _ActionMenuButton(
                actions: layout.menu,
                legacyItems: legacyMenuItems,
                onLegacySelected: onLegacySelected,
                previewMode: previewMode,
              ),
          ],
        );
      },
    );
  }
}

/// 外露的动作按钮
class _ActionIconButton extends StatelessWidget {
  const _ActionIconButton({required this.action, this.previewMode = false});

  final ActionSpec action;
  final bool previewMode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final custom = action.inlineBuilder?.call(context);
    if (custom != null) {
      return SizedBox(
        width: kActionBarItemWidth,
        height: 48,
        child: Center(child: custom),
      );
    }
    return IconButton(
      icon: Icon(
        action.iconFor(context),
        size: 20,
        color: action.isActive(context) ? cs.primary : null,
      ),
      tooltip: action.tooltipFor(context),
      onPressed: !previewMode && action.isEnabled(context)
          ? () => action.onTap(context)
          : null,
    );
  }
}

/// 「更多」菜单
class _ActionMenuButton extends StatelessWidget {
  const _ActionMenuButton({
    required this.actions,
    this.legacyItems,
    this.onLegacySelected,
    this.previewMode = false,
  });

  final List<ActionSpec> actions;
  final List<PopupMenuEntry<String>>? legacyItems;
  final void Function(String value)? onLegacySelected;
  final bool previewMode;

  void _onSelected(BuildContext context, String value) {
    if (previewMode) return;
    for (final action in actions) {
      if (action.id == value) {
        action.onTap(context);
        return;
      }
    }
    onLegacySelected?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final legacy = legacyItems;
    final hasLegacy = legacy != null && legacy.isNotEmpty;
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 20),
      padding: EdgeInsets.zero,
      tooltip: '更多',
      onSelected: (value) => _onSelected(context, value),
      itemBuilder: (_) => [
        for (final action in actions)
          PopupMenuItem<String>(
            value: action.id,
            enabled: !previewMode && action.isEnabled(context),
            child: Row(
              children: [
                Icon(action.iconFor(context), size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(action.labelFor(context))),
                if (action.isSelected(context))
                  const Icon(Icons.check, size: 16),
              ],
            ),
          ),
        if (hasLegacy) ...[
          if (actions.isNotEmpty) const PopupMenuDivider(),
          ...legacy,
        ],
      ],
    );
  }
}
