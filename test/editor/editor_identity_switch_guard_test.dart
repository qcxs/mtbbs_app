import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/pages/editor/editor_identity_switch_guard.dart';
import 'package:mtbbs/providers/editor_history_provider.dart';

OpenEditorHandle _handle({int words = 100, bool dirty = true}) {
  return OpenEditorHandle(
    wordCount: () => words,
    hasUnsavedChanges: () => dirty,
    close: ({required bool saveSnapshot}) async {},
  );
}

void main() {
  late EditorHistoryProvider history;

  setUp(() {
    EditorActivity.resetForTest();
    history = EditorHistoryProvider();
  });

  tearDown(() {
    history.dispose();
    EditorActivity.resetForTest();
  });

  Future<void> pumpApp(
    WidgetTester tester,
    void Function(IdentitySwitchDecision?) onResult,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<EditorHistoryProvider>.value(
        value: history,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    onResult(
                      await ensureIdentitySwitchAllowed(
                        context,
                        action: '切换站点',
                      ),
                    );
                  },
                  child: const Text('触发切换'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('无编辑器时不弹窗，直接放行', (tester) async {
    IdentitySwitchDecision? result;
    await pumpApp(tester, (r) => result = r);

    await tester.tap(find.text('触发切换'));
    await tester.pumpAndSettle();

    expect(find.text('有未完成的编辑'), findsNothing);
    expect(result, IdentitySwitchDecision.proceed);
  });

  testWidgets('内容都短时不弹窗，直接放行', (tester) async {
    EditorActivity.openEditors.value = 1;
    EditorActivity.registerOpenEditor(_handle(words: 3, dirty: true));
    IdentitySwitchDecision? result;
    await pumpApp(tester, (r) => result = r);

    await tester.tap(find.text('触发切换'));
    await tester.pumpAndSettle();

    expect(find.text('有未完成的编辑'), findsNothing);
    expect(result, IdentitySwitchDecision.proceed);
  });

  testWidgets('有长内容时弹窗；继续切换返回 proceed', (tester) async {
    EditorActivity.openEditors.value = 1;
    EditorActivity.registerOpenEditor(_handle());
    IdentitySwitchDecision? result;
    await pumpApp(tester, (r) => result = r);

    await tester.tap(find.text('触发切换'));
    await tester.pumpAndSettle();
    expect(find.text('有未完成的编辑'), findsOneWidget);

    await tester.tap(find.text('继续切换'));
    await tester.pumpAndSettle();
    expect(result, IdentitySwitchDecision.proceed);
  });

  testWidgets('放弃编辑器（不保存）返回 discarded', (tester) async {
    EditorActivity.openEditors.value = 1;
    EditorActivity.registerOpenEditor(_handle());
    IdentitySwitchDecision? result;
    await pumpApp(tester, (r) => result = r);

    await tester.tap(find.text('触发切换'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('放弃编辑器（不保存）'));
    await tester.pumpAndSettle();
    expect(result, IdentitySwitchDecision.discarded);
  });

  testWidgets('回到编辑器返回 cancel', (tester) async {
    EditorActivity.openEditors.value = 1;
    EditorActivity.registerOpenEditor(_handle());
    IdentitySwitchDecision? result;
    await pumpApp(tester, (r) => result = r);

    await tester.tap(find.text('触发切换'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('回到编辑器'));
    await tester.pumpAndSettle();
    expect(result, IdentitySwitchDecision.cancel);
  });
}
