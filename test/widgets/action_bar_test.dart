import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/models/managed_item.dart';
import 'package:mtbbs/models/settings/app_settings.dart';
import 'package:mtbbs/models/settings/settings_defaults.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/common/action_bar/action_bar_layout.dart';
import 'package:mtbbs/widgets/common/action_bar/action_meta.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:mtbbs/widgets/common/page_actions.dart';
import 'package:provider/provider.dart';

ActionSpec _spec(String id, {bool canInline = true}) => ActionSpec(
  id: id,
  label: id,
  icon: Icons.circle_outlined,
  canInline: canInline,
  onTap: (_) {},
);

Widget _host({
  List<ActionSpec> actions = const [],
  List<PopupMenuEntry<String>>? extraItems,
  SettingsProvider? settings,
}) {
  return ChangeNotifierProvider<SettingsProvider>.value(
    value: settings ?? SettingsProvider(),
    child: MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: const Text('标题'),
          actions: [
            PageActions(
              url: 'https://bbs.example.com/forum.php?mod=viewthread&tid=1',
              onRefresh: () {},
              copyLabel: '复制帖子链接',
              actions: actions,
              extraItems: extraItems,
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  group('动作条排布', () {
    test('宽度够时全部外露', () {
      expect(actionBarInlineCount(width: 1000, itemCount: 4), 4);
    });

    test('放不下时留出「更多」的位置', () {
      // 200 / 44 = 4 → 4 个放得下；要显示 6 个则 (200-44)/44 = 3
      expect(actionBarInlineCount(width: 200, itemCount: 6), 3);
    });

    test('连一个都放不下返回 0', () {
      expect(actionBarInlineCount(width: 40, itemCount: 3), 0);
      expect(actionBarInlineCount(width: 0, itemCount: 0), 0);
    });

    test('外露数量受 maxInline 限制，其余进「更多」', () {
      final specs = [for (var i = 0; i < 8; i++) _spec('a$i')];
      final layout = resolveActionBarLayout(
        actions: specs,
        width: 2000,
        reservedWidth: 0,
        maxInline: 3,
      );
      expect(layout.inline.length, 3);
      expect(layout.menu.length, 5);
    });

    test('用户"允许外露"覆盖：白名单内生效，危险动作不生效', () {
      final safe = ActionSpec(
        id: 'safe',
        label: 'safe',
        icon: Icons.circle,
        onTap: (_) {},
      );
      final dangerous = ActionSpec(
        id: 'danger',
        label: 'danger',
        icon: Icons.circle,
        allowsUserInline: false,
        onTap: (_) {},
      );
      final config = [
        const ManagedItem(id: 'safe', name: 'safe', data: {'inline': true}),
        const ManagedItem(id: 'danger', name: 'danger', data: {'inline': true}),
      ];
      final result = applyActionInlineOverrides([safe, dangerous], config);
      expect(result[0].canInline, isTrue);
      expect(result[1].canInline, isFalse, reason: '危险动作忽略用户覆盖');
    });
  });

  group('配置排序与显隐', () {
    test('配置为空时保持页面声明顺序', () {
      final specs = [_spec('a'), _spec('b')];
      expect(
        orderActionSpecs(specs, const []).map((e) => e.id).toList(),
        ['a', 'b'],
      );
    });

    test('按配置排序、隐藏配置项、忽略未知 id、补齐新动作', () {
      final specs = [_spec('a'), _spec('b'), _spec('c')];
      final ordered = orderActionSpecs(specs, const [
        ManagedItem(id: 'c', name: 'c'),
        ManagedItem(id: 'gone', name: '已删除'),
        ManagedItem(id: 'a', name: 'a', visible: false),
      ]);
      // c 提前；a 被隐藏；b 未配置 → 追加到末尾
      expect(ordered.map((e) => e.id).toList(), ['c', 'b']);
    });
  });

  group('动作条配置自愈', () {
    test('每个动作槽位都有默认配置', () {
      expect(
        defaultActionSlots().keys.toSet(),
        {for (final slot in ActionSlot.values) slot.key},
      );
    });

    test('默认包含通用四项与常用全局功能', () {
      final items = ActionSettings.defaults().slots['contentPage']!;
      final ids = items.map((e) => e.id).toList();
      expect(ids, ['refresh', 'search', 'copyLink', 'openBrowser', 'mcp', 'settings']);
      expect(ids.toSet().length, ids.length, reason: 'id 不能重复');
    });

    test('老配置：保留自定义顺序与显隐，补齐新动作', () {
      final parsed = ActionSettings.fromMap({
        'slots': {
          'contentPage@thread': [
            {'id': 'search', 'name': '搜索', 'visible': false},
            {'id': 'read_later', 'name': '稍后再看', 'visible': true},
          ],
        },
      });
      final items = parsed.slots['contentPage@thread']!;
      expect(items.first.id, 'search');
      expect(items.first.visible, isFalse);
      // 缺失的默认动作补到末尾，且不重复
      expect(items.map((e) => e.id).toSet().length, items.length);
      expect(items.any((e) => e.id == 'openBrowser'), isTrue);
      // 通用槽位里不应该出现帖子专属动作（分组白名单隔离）
      final common = parsed.slots['contentPage']!;
      expect(common.any((e) => e.id == 'read_later'), isFalse);
    });

    test('分组槽位缺失时继承通用配置，加载时不凭空创建', () {
      final settings = ActionSettings.defaults();
      expect(settings.slots.containsKey('contentPage@thread'), isFalse);
      expect(settings.slots['contentPage']!.map((e) => e.id), [
        'refresh',
        'search',
        'copyLink',
        'openBrowser',
        'mcp',
        'settings',
      ]);
    });

    test('每个槽位都能加入全局功能；浏览器设置已统一为全局「设置」', () {
      for (final slot in [
        'titleBar',
        'contentPage',
        'editor',
        'browser',
        'message',
      ]) {
        final parsed = ActionSettings.fromMap({
          'slots': {
            slot: [
              {'id': 'mcp', 'name': 'MCP 服务', 'visible': true},
            ],
          },
        });
        final items = parsed.slots[slot]!;
        expect(items.any((e) => e.id == 'mcp'), isTrue, reason: slot);
        // 默认项仍会补齐
        expect(
          items.map((e) => e.id).toSet(),
          containsAll(actionSlotDefaults(slot)!.map((e) => e.id)),
          reason: slot,
        );
      }

      // 浏览器不再有独立的 browser_settings，统一走全局 settings
      final browser = ActionSettings.fromMap({
        'slots': {
          'browser': [
            {'id': 'settings', 'name': '设置', 'visible': true},
          ],
        },
      });
      expect(browser.slots['browser']!.any((e) => e.id == 'settings'), isTrue);
      expect(
        browser.slots['browser']!.any((e) => e.id == 'browser_settings'),
        isFalse,
      );

      // 出厂默认：编辑器没有全局功能；标题栏/浏览器等按配置带上
      final defaults = ActionSettings.defaults().slots;
      expect(defaults['editor']!.any((e) => e.id == 'mcp'), isFalse);
      expect(defaults['titleBar']!.any((e) => e.id == 'mcp'), isTrue);
      expect(defaults['browser']!.any((e) => e.id == 'mcp'), isTrue);
      expect(defaults['message']!.any((e) => e.id == 'search'), isTrue);
    });

    test('每个默认动作都有预览元数据', () {
      final ids = <String>{
        for (final items in defaultActionSlots().values)
          for (final item in items) item.id,
        for (final items in contentPageGroupDefaults().values)
          for (final item in items) item.id,
      };
      for (final id in ids) {
        expect(kActionMeta.containsKey(id), isTrue, reason: '缺少元数据：$id');
      }
    });

    test('AppSettings 往返保留动作条配置', () {
      final settings = AppSettings.defaults();
      final restored = AppSettings.fromMap(settings.toMap());
      expect(
        restored.actions.slots['contentPage']!.map((e) => e.id).toList(),
        settings.actions.slots['contentPage']!.map((e) => e.id).toList(),
      );
    });
  });

  group('PageActions 布局', () {
    testWidgets('宽窗口：按上限外露，其余进「更多」', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_host());
      await tester.pump();

      // 默认内容页配置：refresh/search/copyLink/openBrowser 外露（上限 4），
      // mcp / settings 进「更多」
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget);
      expect(find.byIcon(Icons.link), findsOneWidget);
      expect(find.byIcon(Icons.open_in_browser), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });

    testWidgets('全局功能按配置出现：未加入不显示，加入后进「更多」', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // 只配通用四项：没有全局功能
      final withoutGlobal = SettingsProvider()
        ..setActionBarItemsForTest(ActionSlot.contentPage.key, const [
          ManagedItem(id: 'refresh', name: '刷新'),
          ManagedItem(id: 'search', name: '搜索'),
          ManagedItem(id: 'copyLink', name: '复制链接'),
          ManagedItem(id: 'openBrowser', name: '在浏览器中打开'),
        ]);
      await tester.pumpWidget(_host(settings: withoutGlobal));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.hub_outlined), findsNothing);

      // 加入 MCP 后：外露名额已满 → 出现在「更多」里
      final withGlobal = SettingsProvider()
        ..setActionBarItemsForTest(ActionSlot.contentPage.key, const [
          ManagedItem(id: 'refresh', name: '刷新'),
          ManagedItem(id: 'search', name: '搜索'),
          ManagedItem(id: 'copyLink', name: '复制链接'),
          ManagedItem(id: 'openBrowser', name: '在浏览器中打开'),
          ManagedItem(id: 'mcp', name: 'MCP 服务'),
        ]);
      await tester.pumpWidget(_host(settings: withGlobal));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.hub_outlined), findsOneWidget);
    });

    testWidgets('窄窗口：只保留刷新，其余进「更多」', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(
          actions: [_spec('read_later', canInline: false)],
          extraItems: const [
            PopupMenuItem<String>(value: 'legacy', child: Text('旧菜单项')),
          ],
        ),
      );
      await tester.pump();

      // 刷新始终外露；其余（含页面动作、旧接口项）都在菜单里
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
      expect(find.byIcon(Icons.search), findsNothing);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('在浏览器中打开'), findsOneWidget);
      expect(find.text('搜索'), findsOneWidget);
      expect(find.text('read_later'), findsOneWidget);
      expect(find.text('旧菜单项'), findsOneWidget);
    });
  });
}
