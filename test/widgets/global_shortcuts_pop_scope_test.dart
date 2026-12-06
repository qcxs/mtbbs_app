import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/layout/global_shortcuts.dart';
import 'package:provider/provider.dart';

/// 回归：全局 Esc 必须用 `maybePop`，且要作用在**焦点所在的内层 Navigator**。
///
/// 历史 bug：`_backStack` 用 `Navigator.pop()` 强制出栈，绕过路由的 `PopScope`；
/// 编辑器有未保存内容时（`PopScope(canPop: false)` + 确认弹窗）会被直接关掉，
/// 表现为"先点返回取消、再按 Esc 就直接退出/不弹窗"。
void main() {
  testWidgets('Esc 触发 PopScope 而不是强制关闭页面', (tester) async {
    var popInvoked = false;
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: SettingsProvider(),
        child: MaterialApp(
          // 与真实结构一致：外层 Navigator（路由）→ wrapper → 内层 Navigator（shell）
          home: GlobalShortcutsWrapper(
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => PopScope(
                  canPop: false,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) popInvoked = true;
                  },
                  child: const Scaffold(
                    body: Focus(autofocus: true, child: Text('editor')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(popInvoked, isTrue, reason: 'Esc 必须先让 PopScope 收到返回请求');
    expect(
      find.text('editor'),
      findsOneWidget,
      reason: '页面被 PopScope 拦下时不应被强制关闭',
    );
  });
}
