import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/models/settings/app_settings.dart';
import 'package:mtbbs/models/settings/settings_defaults.dart';
import 'package:mtbbs/widgets/common/action_bar/app_action_registry.dart';
import 'package:mtbbs/widgets/layout/window_title_bar.dart';

/// Windows 自绘标题栏按钮：默认定义（models）与全局动作实现（widgets）靠这里
/// 校验一一对应，避免出现「设置里能勾选、标题栏却没反应」的按钮。
/// 另覆盖窄窗口时的排布规则：窗口三键永远优先，放不下的进「更多」。
void main() {
  test('每个默认标题栏动作都有实现，且没有多余实现', () {
    expect(kGlobalActions.keys.toSet(), titleBarActionIds);
  });

  test('默认全部可见，顺序即默认顺序', () {
    final items = ActionSettings.defaults().slots['titleBar']!;
    expect(items.map((e) => e.id).toList(), [
      for (final def in kTitleBarActionDefaults) def['id'],
    ]);
    expect(items.every((e) => e.visible), isTrue);
  });

  test('老配置能自愈：丢掉失效 id、补齐缺失动作、保留显隐', () {
    final parsed = ActionSettings.fromMap({
      'slots': {
        'titleBar': [
          {'id': 'post', 'name': '发帖', 'visible': false},
          {'id': 'gone', 'name': '已删除的动作', 'visible': true},
        ],
      },
    });
    final items = parsed.slots['titleBar']!;
    final ids = items.map((e) => e.id).toList();
    expect(ids.contains('gone'), isFalse);
    expect(ids.first, 'post');
    expect(ids.toSet(), titleBarActionIds);
    expect(items.first.visible, isFalse);
  });

  test('旧文档 window.titleBarItems 迁移到 actions.slots[titleBar]', () {
    final restored = AppSettings.fromMap({
      'window': {
        'titleBarItems': [
          {'id': 'search', 'name': '搜索', 'visible': false},
          {'id': 'mcp', 'name': 'MCP 服务', 'visible': true},
        ],
      },
    });
    final items = restored.actions.slots['titleBar']!;
    // 迁移后保留用户顺序与显隐，并补齐其余默认项
    expect(items.first.id, 'search');
    expect(items.first.visible, isFalse);
    expect(items.map((e) => e.id).toSet(), titleBarActionIds);
  });

  test('AppSettings 往返保留标题栏按钮配置', () {
    final base = ActionSettings.defaults();
    final custom = ActionSettings(
      slots: {
        ...base.slots,
        'titleBar': [
          ...defaultTitleBarItems().skip(1),
          defaultTitleBarItems().first.copyWith(visible: false),
        ],
      },
    );
    final restored = AppSettings.fromMap({
      ...AppSettings.defaults().toMap(),
      'actions': custom.toMap(),
    });
    expect(
      restored.actions.slots['titleBar']!.map((e) => e.id).toList(),
      custom.slots['titleBar']!.map((e) => e.id).toList(),
    );
    expect(restored.actions.slots['titleBar']!.last.visible, isFalse);
  });

  group('窄窗口排布', () {
    // 每个动作 36、窗口三键共 132、标题区最少预留 64
    test('宽度充裕时全部显示', () {
      expect(titleBarVisibleActionCount(width: 1280, itemCount: 6), 6);
      expect(titleBarVisibleActionCount(width: 480, itemCount: 5), 5);
    });

    test('放不下时挤出一个「更多」的位置', () {
      // 400（窗口最小宽度）- 132 - 64 = 204 → 直接算能放 5 个，
      // 但要显示 6 个就必须留出「更多」→ (204-36)/36 = 4
      expect(titleBarVisibleActionCount(width: 400, itemCount: 6), 4);
      expect(titleBarVisibleActionCount(width: 400, itemCount: 5), 5);
    });

    test('连一个动作都放不下时不显示「更多」，优先保障窗口三键', () {
      expect(titleBarVisibleActionCount(width: 190, itemCount: 3), 0);
      expect(titleBarVisibleActionCount(width: 400, itemCount: 0), 0);
    });
  });
}
