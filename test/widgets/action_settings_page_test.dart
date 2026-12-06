import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/pages/settings/actions/action_settings_page.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:provider/provider.dart';

/// 设置页冒烟测试：分组切换、预览区与动作列表能正常渲染。
void main() {
  testWidgets('分组切换后预览与列表跟随', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: SettingsProvider(),
        child: const MaterialApp(home: ActionSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('页面操作按钮'), findsOneWidget);
    // 默认落在「帖子」，未配置时标注"跟随通用"
    expect(find.text('帖子（跟随通用）'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);

    await tester.tap(find.text('个人空间'));
    await tester.pumpAndSettle();
    expect(find.text('个人空间（跟随通用）'), findsOneWidget);
    expect(find.text('生成图片'), findsOneWidget);
  });
}
