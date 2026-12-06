import 'package:flutter/material.dart';
import 'package:mtbbs/models/managed_item.dart';
import 'package:mtbbs/widgets/common/action_bar/action_bar_layout.dart';
import 'package:mtbbs/widgets/common/action_bar/action_meta.dart';

/// 分区放置目标：拖入时高亮，松手回调；空分区也能接住拖拽
class ActionDropZone extends StatelessWidget {
  const ActionDropZone({
    super.key,
    required this.onAccept,
    required this.child,
  });

  final void Function(String id) onAccept;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DragTarget<String>(
      onAcceptWithDetails: (details) => onAccept(details.data),
      builder: (context, candidate, rejected) {
        final highlight = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: highlight ? cs.primary : Colors.transparent,
            ),
            color: highlight ? cs.primary.withValues(alpha: 0.06) : null,
          ),
          child: child,
        );
      },
    );
  }
}

/// 一个动作卡片：图标 + 名称 + 外露规则/状态说明 + 显隐。
/// 拖拽手柄可把卡片拖到另一分区（显示 / 隐藏）或本分区其它卡片上（排序）。
class ActionSettingTile extends StatelessWidget {
  const ActionSettingTile({
    super.key,
    required this.item,
    required this.width,
    required this.onToggle,
    this.canToggleInline = false,
    this.onToggleInline,
    this.onAcceptDrop,
  });

  final ManagedItem item;
  final double width;
  final VoidCallback onToggle;

  /// 是否显示"允许外露"开关（白名单内 + 已在配置里）
  final bool canToggleInline;
  final VoidCallback? onToggleInline;

  /// 「已显示」区的卡片才接收拖放（用于排序），「已隐藏」区交给分区处理
  final void Function(String draggedId)? onAcceptDrop;

  ActionMeta? get _meta => kActionMeta[item.id];

  /// 当前是否允许外露：用户覆盖优先，否则用动作默认策略
  bool get _inline =>
      actionItemInlineOverride(item) ?? _meta?.canInline ?? false;

  String get _hint {
    final meta = _meta;
    final rule = meta?.alwaysInline == true
        ? '固定外露'
        : _inline
        ? '可外露'
        : '仅菜单';
    final state = meta?.stateHint;
    return state == null ? rule : '$rule · $state';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final meta = _meta;
    final tile = Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.outlineVariant),
        color: item.visible ? null : cs.surfaceContainerHighest,
      ),
      child: Row(
        children: [
          Draggable<String>(
            data: item.id,
            feedback: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(meta?.icon ?? Icons.circle_outlined, size: 16),
                    const SizedBox(width: 6),
                    Text(item.name, style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                Icons.drag_handle,
                size: 18,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Icon(
            meta?.icon ?? Icons.circle_outlined,
            size: 18,
            color: item.visible ? null : cs.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: item.visible ? null : cs.onSurfaceVariant,
                  ),
                ),
                Text(
                  _hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (canToggleInline)
            IconButton(
              icon: Icon(
                _inline ? Icons.unfold_less : Icons.unfold_more,
                size: 18,
                color: _inline ? cs.primary : cs.onSurfaceVariant,
              ),
              tooltip: _inline ? '设为仅菜单' : '允许外露',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              onPressed: onToggleInline,
            ),
          IconButton(
            icon: Icon(
              item.visible ? Icons.visibility : Icons.visibility_off,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
            tooltip: item.visible ? '隐藏' : '显示',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: onToggle,
          ),
        ],
      ),
    );
    final accept = onAcceptDrop;
    if (accept == null) return tile;
    return DragTarget<String>(
      onAcceptWithDetails: (details) => accept(details.data),
      builder: (context, candidate, rejected) => tile,
    );
  }
}
