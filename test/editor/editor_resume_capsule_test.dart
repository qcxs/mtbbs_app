import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/pages/editor/editor_resume_capsule.dart';
import 'package:mtbbs/pages/editor/editor_session.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';

LiveEditorDraft _draft({
  String tid = '1',
  String title = '标题',
  String content = '正文',
}) {
  final session = EditorSession(editorType: EditorType.comment, tid: tid);
  session.titleCtl.text = title;
  session.contentCtl.text = content;
  return LiveEditorDraft(
    sessionKey: 'comment_$tid',
    data: EditorDraftData(
      session: EditorSessionState(
        editorType: EditorType.comment.name,
        tid: tid,
        title: title,
        content: content,
        pageLoaded: true,
      ),
    ),
    session: session,
  );
}

void main() {
  final registry = EditorDraftRegistry.instance;

  setUp(registry.resetForTest);
  tearDown(registry.resetForTest);

  testWidgets('单草稿：显示胶囊、可拖动且拖动不触发点击', (tester) async {
    var tappedUnder = false;
    final router = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => tappedUnder = true,
                  child: const Text('底层按钮'),
                ),
                const Text('首页'),
              ],
            ),
          ),
        ),
        GoRoute(
          path: '/editor',
          builder: (_, __) => const Scaffold(body: Text('编辑器页')),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [child!, EditorResumeCapsule(router: router)],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('编辑中'), findsNothing);

    registry.put(_draft());
    await tester.pump();

    expect(find.text('编辑中'), findsOneWidget);

    // 拖动：位置改变，且绝不能因此触发「打开编辑器」
    final before = tester.getTopLeft(find.text('编辑中'));
    await tester.drag(find.text('编辑中'), const Offset(-200, 60));
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(find.text('编辑中'));
    expect(after.dx, lessThan(before.dx));
    expect(after.dy, greaterThan(before.dy));
    expect(find.text('编辑器页'), findsNothing);

    // 胶囊外区域的点击必须穿透到下层页面
    await tester.tap(find.text('底层按钮'));
    expect(tappedUnder, isTrue);

    await tester.tap(find.text('编辑中'));
    await tester.pumpAndSettle();

    expect(find.text('编辑器页'), findsOneWidget);
    expect(registry.count.value, 0);
  });

  testWidgets('多草稿：胶囊显示数量，点按弹出列表并可选择继续', (tester) async {
    final router = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, __) => const Text('首页')),
        GoRoute(
          path: '/editor',
          builder: (_, __) => const Scaffold(body: Text('编辑器页')),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [child!, EditorResumeCapsule(router: router)],
        ),
      ),
    );
    await tester.pumpAndSettle();

    registry.put(_draft(tid: '1', title: '第一个'));
    registry.put(_draft(tid: '2', title: '第二个'));
    await tester.pump();

    expect(find.text('编辑中 2'), findsOneWidget);

    await tester.tap(find.text('编辑中 2'));
    await tester.pumpAndSettle();

    expect(find.text('后台草稿（2）'), findsOneWidget);
    expect(find.text('第一个'), findsOneWidget);
    expect(find.text('第二个'), findsOneWidget);

    await tester.tap(find.text('第一个'));
    await tester.pumpAndSettle();

    expect(find.text('编辑器页'), findsOneWidget);
    expect(registry.count.value, 1);
  });

  testWidgets('编辑器在 finalizeTree 中关闭时不抛异常，胶囊随后出现', (tester) async {
    final editorVisible = ValueNotifier<bool>(true);
    addTearDown(editorVisible.dispose);

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => ValueListenableBuilder<bool>(
            valueListenable: editorVisible,
            builder: (_, visible, __) =>
                visible ? const _FakeEditor() : const Text('浏览页'),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [child!, EditorResumeCapsule(router: router)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(registry.openEditors.value, 1);

    registry.put(_draft());
    await tester.pump();
    // 编辑器还开着：胶囊必须隐藏
    expect(find.text('编辑中'), findsNothing);

    // 移除编辑器 → dispose 发生在 finalizeTree（树锁定）阶段
    editorVisible.value = false;
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(registry.openEditors.value, 0);
    expect(find.text('编辑中'), findsOneWidget);
  });
}

/// 模拟完整编辑器：打开时登记、dispose 时注销（复现树锁定期的通知）。
class _FakeEditor extends StatefulWidget {
  const _FakeEditor();

  @override
  State<_FakeEditor> createState() => _FakeEditorState();
}

class _FakeEditorState extends State<_FakeEditor> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) EditorDraftRegistry.instance.markEditorOpened();
    });
  }

  @override
  void dispose() {
    EditorDraftRegistry.instance.markEditorClosed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Text('假编辑器');
}
