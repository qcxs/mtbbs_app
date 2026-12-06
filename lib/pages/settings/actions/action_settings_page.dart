import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mtbbs/models/managed_item.dart';
import 'package:mtbbs/models/settings/settings_defaults.dart';
import 'package:mtbbs/pages/settings/actions/action_setting_tile.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/common/action_bar/action_bar_layout.dart';
import 'package:mtbbs/widgets/common/action_bar/action_meta.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:mtbbs/widgets/common/action_bar/app_action_registry.dart';
import 'package:mtbbs/widgets/common/action_bar/responsive_action_bar.dart';
import 'package:provider/provider.dart';

/// 页面操作按钮 —— 独立设置页。
///
/// 按区域（帖子 / 个人空间 / 其它内容页 / 编辑器 / 浏览器 / 消息页 / 标题栏）
/// 分别配置：上区"已显示"可拖拽排序，下区"已隐藏"点一下即可显示；
/// 顶部预览条按**当前窗口宽度**实时展示外露/收起效果。
class ActionSettingsPage extends StatefulWidget {
  const ActionSettingsPage({super.key});

  @override
  State<ActionSettingsPage> createState() => _ActionSettingsPageState();
}

class _ActionSettingsPageState extends State<ActionSettingsPage> {
  int _index = 0;

  List<({ActionSlot slot, String? group, String title})> get _entries => [
    if (Platform.isWindows)
      (slot: ActionSlot.titleBar, group: null, title: '标题栏'),
    (slot: ActionSlot.contentPage, group: 'thread', title: '帖子'),
    (slot: ActionSlot.contentPage, group: 'profile', title: '个人空间'),
    (slot: ActionSlot.contentPage, group: null, title: '其它内容页'),
    (slot: ActionSlot.editor, group: null, title: '编辑器'),
    (slot: ActionSlot.browser, group: null, title: '内置浏览器'),
    (slot: ActionSlot.message, group: null, title: '消息页'),
  ];

  @override
  void initState() {
    super.initState();
    final i = _entries.indexWhere((e) => e.group == 'thread');
    if (i >= 0) _index = i;
  }

  ({ActionSlot slot, String? group, String title}) get _entry =>
      _entries[_index];

  String get _slotKey => _entry.group == null
      ? _entry.slot.key
      : '${_entry.slot.key}@${_entry.group}';

  /// 所有槽位都允许配置全局功能（默认不显示，从「已隐藏」拖上来才出现）
  bool get _allowsGlobal => true;

  bool _overridden(SettingsProvider s) =>
      _entry.group != null && s.hasActionBarGroup(_entry.slot.key, _entry.group!);

  Future<void> _ensureGroup(SettingsProvider s) async {
    final group = _entry.group;
    if (group == null) return;
    await s.ensureActionBarGroup(_entry.slot.key, group);
  }

  /// 拖到「已显示」区的某张卡片上：先确保显示，再按可见子序列移动到位
  Future<void> _onDropOnTile(
    SettingsProvider s,
    String draggedId,
    String targetId,
  ) async {
    if (draggedId == targetId) return;
    await _ensureGroup(s);
    await _setVisible(s, draggedId, true);
    final items = s.actionBarItemsFor(_entry.slot.key, group: _entry.group);
    final visible = items.where((e) => e.visible).toList();
    final from = visible.indexWhere((e) => e.id == draggedId);
    final to = visible.indexWhere((e) => e.id == targetId);
    if (from < 0 || to < 0 || from == to) return;
    final r = reorderVisibleToFull(items, from, to);
    if (r == null) return;
    await s.moveActionBarItem(_slotKey, r.from, r.to);
  }

  /// 拖到分区空白处：拖进「已显示」= 显示（追加到末尾），拖进「已隐藏」= 隐藏
  Future<void> _onDropOnSection(
    SettingsProvider s,
    String id, {
    required bool visible,
  }) async {
    await _ensureGroup(s);
    await _setVisible(s, id, visible);
  }

  /// 显示 / 隐藏一个动作（含尚未加入配置的全局功能：只有显示时才加入）
  Future<void> _setVisible(
    SettingsProvider s,
    String id,
    bool visible,
  ) async {
    final items = s.actionBarItemsFor(_entry.slot.key, group: _entry.group);
    final i = items.indexWhere((e) => e.id == id);
    if (i >= 0) {
      if (items[i].visible != visible) {
        await s.toggleActionBarItem(_slotKey, id);
      }
      return;
    }
    if (!visible) return;
    final action = kGlobalActions[id];
    if (action == null) return;
    await s.addActionBarItem(
      _slotKey,
      ManagedItem(id: id, name: action.label, visible: true),
    );
  }

  Future<void> _onToggle(SettingsProvider s, ManagedItem item) async {
    await _ensureGroup(s);
    await _setVisible(s, item.id, !item.visible);
  }

  /// 切换"是否允许外露"（仅白名单内的动作才有这个入口）
  Future<void> _onToggleInline(SettingsProvider s, ManagedItem item) async {
    final meta = kActionMeta[item.id];
    if (meta == null || !meta.allowUserInline) return;
    final current =
        actionItemInlineOverride(item) ?? meta.canInline;
    await _ensureGroup(s);
    await s.setActionBarItemInline(_slotKey, item.id, !current);
  }

  Future<void> _onReset(SettingsProvider s) async {
    final group = _entry.group;
    if (group != null) {
      await s.removeActionBarGroup(_entry.slot.key, group);
    } else {
      await s.resetActionBarSlot(_entry.slot.key);
    }
  }

  /// 完整动作集：配置里的（含隐藏）+ 内容页可添加但尚未加入的全局功能
  List<ManagedItem> _allItems(SettingsProvider s) {
    final items = s.actionBarItemsFor(_entry.slot.key, group: _entry.group);
    if (!_allowsGlobal) return items;
    final ids = items.map((e) => e.id).toSet();
    return [
      ...items,
      for (final action in kGlobalActions.values)
        if (!ids.contains(action.id))
          ManagedItem(id: action.id, name: action.label, visible: false),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>();
    final cs = Theme.of(context).colorScheme;
    final all = _allItems(s);
    return Scaffold(
      appBar: AppBar(title: const Text('页面操作按钮')),
      body: SafeArea(
        child: Column(
          children: [
            _buildGroupSelector(),
            _buildPreviewCard(context, s, all),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSection(
                      context,
                      title: '已显示',
                      items: [for (final e in all) if (e.visible) e],
                      s: s,
                      visibleSection: true,
                    ),
                    const SizedBox(height: 16),
                    _buildSection(
                      context,
                      title: '已隐藏',
                      items: [for (final e in all) if (!e.visible) e],
                      s: s,
                      visibleSection: false,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '把卡片拖到「已隐藏」即隐藏，反向拖回即显示；同一区内拖到别的卡片上可排序。'
                      '窗口宽度决定外露数量；窗口 < ${kActionBarInlineMinWidth.toInt()} 时全部收进「更多」，刷新固定外露。'
                      '预览假定动作都可用，实际页面会按状态隐藏/置灰。',
                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyHint(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _buildGroupSelector() {
    return SizedBox(
      height: 52,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        scrollDirection: Axis.horizontal,
        itemCount: _entries.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final entry = _entries[i];
          return ChoiceChip(
            label: Text(entry.title),
            selected: i == _index,
            onSelected: (_) => setState(() => _index = i),
          );
        },
      ),
    );
  }

  Widget _buildPreviewCard(
    BuildContext context,
    SettingsProvider s,
    List<ManagedItem> all,
  ) {
    final cs = Theme.of(context).colorScheme;
    final canReset = _entry.group == null || _overridden(s);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 24;
        final layout = _layoutFor(all, width);
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _overridden(s)
                          ? '${_entry.title}（已独立配置）'
                          : '${_entry.title}（跟随通用）',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (canReset)
                    TextButton.icon(
                      onPressed: () => _onReset(s),
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('恢复默认'),
                    ),
                  Text(
                    '外露 ${layout.inline.length} / 菜单 ${layout.menu.length}',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 56,
                child: Container(
                  decoration: BoxDecoration(
                    color: cs.surfaceContainer,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Icon(
                        Icons.article_outlined,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '页面标题',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: cs.onSurface),
                        ),
                      ),
                      ResponsiveActionBar(
                        slot: _entry.slot,
                        groupKey: _entry.group,
                        actions: _previewSpecs(),
                        optionalActions: kGlobalActions.values.toList(
                          growable: false,
                        ),
                        configOverride: all,
                        previewMode: true,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 与真实渲染共用同一决策函数（外露/菜单数量与真实页面一致）
  ActionBarLayout _layoutFor(List<ManagedItem> all, double width) {
    final declared = _previewSpecs();
    final declaredIds = {for (final spec in declared) spec.id};
    final configuredIds = {for (final item in all) item.id};
    final merged = [
      ...declared,
      for (final spec in kGlobalActions.values)
        if (configuredIds.contains(spec.id) && !declaredIds.contains(spec.id))
          spec,
    ];
    return resolveActionBarLayout(
      actions: applyActionInlineOverrides(orderActionSpecs(merged, all), all),
      width: width,
      reservedWidth: defaultActionBarReservedWidth(_entry.slot),
      maxInline: defaultActionBarMaxInline(_entry.slot),
    );
  }

  List<ActionSpec> _previewSpecs() {
    final defaults = actionSlotDefaults(_slotKey) ?? const <ManagedItem>[];
    return [for (final item in defaults) previewActionSpec(item)];
  }

  Widget _buildSection(
    BuildContext context, {
    required String title,
    required List<ManagedItem> items,
    required SettingsProvider s,
    required bool visibleSection,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '$title（${items.length}）',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        // 整块分区都是放置目标：拖进来 = 显示 / 隐藏（拖到具体卡片上则顺带排序）
        ActionDropZone(
          onAccept: (id) => _onDropOnSection(s, id, visible: visibleSection),
          // 宽度在放置区内量（已扣掉高亮内边距），否则算出的列宽会多 8px 导致掉列
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (items.isEmpty) return _emptyHint('暂无');
              final columns = constraints.maxWidth >= 900
                  ? 3
                  : constraints.maxWidth >= 620
                  ? 2
                  : 1;
              final tileWidth =
                  (constraints.maxWidth - (columns - 1) * 8) / columns;
              final configuredIds = {
                for (final e in s.actionBarItemsFor(
                  _entry.slot.key,
                  group: _entry.group,
                ))
                  e.id,
              };
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in items)
                    ActionSettingTile(
                      item: item,
                      width: tileWidth,
                      onToggle: () => _onToggle(s, item),
                      canToggleInline:
                          configuredIds.contains(item.id) &&
                          (kActionMeta[item.id]?.allowUserInline ?? false) &&
                          kActionMeta[item.id]?.alwaysInline != true,
                      onToggleInline: () => _onToggleInline(s, item),
                      onAcceptDrop: visibleSection
                          ? (dragged) => _onDropOnTile(s, dragged, item.id)
                          : null,
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
