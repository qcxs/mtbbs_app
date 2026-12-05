import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/pages/editor/editor_session.dart';

LiveEditorDraft _makeDraft({
  EditorType type = EditorType.comment,
  String fid = '',
  String tid = '1',
  String pid = '',
  String title = '标题',
  String content = '正文',
}) {
  final session = EditorSession(editorType: type, fid: fid, tid: tid, pid: pid);
  session.titleCtl.text = title;
  session.contentCtl.text = content;
  return LiveEditorDraft(
    sessionKey: '${type.name}_${tid}_$pid',
    data: EditorDraftData(
      session: EditorSessionState(
        editorType: type.name,
        fid: fid,
        tid: tid,
        pid: pid,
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

  testWidgets('可同时保存多个草稿，并按最近更新排序', (tester) async {
    registry.put(_makeDraft(tid: '1', title: '第一个'));
    registry.put(_makeDraft(tid: '2', title: '第二个'));
    await tester.pump();

    expect(registry.count.value, 2);
    expect(registry.drafts.length, 2);
    expect(registry.drafts.first.data.session.title, '第二个');
  });

  testWidgets('按目标取出草稿（同目标自动续写）', (tester) async {
    final draft = _makeDraft(tid: '7', pid: '9');
    registry.put(draft);
    await tester.pump();

    final taken = registry.takeByTarget(
      type: EditorType.comment,
      fid: '',
      tid: '7',
      pid: '9',
    );
    expect(taken, same(draft));
    expect(registry.findByKey(draft.sessionKey), isNull);

    tester.binding.scheduleFrame();
    await tester.pump();
    expect(registry.count.value, 0);
  });

  testWidgets('目标不匹配时不取走任何草稿', (tester) async {
    final draft = _makeDraft(tid: '1');
    registry.put(draft);

    final taken = registry.takeByTarget(
      type: EditorType.comment,
      fid: '',
      tid: '2',
      pid: '',
    );
    expect(taken, isNull);
    expect(registry.findByKey(draft.sessionKey), same(draft));
  });

  testWidgets('达到上限后拒绝新草稿', (tester) async {
    for (var i = 0; i < EditorDraftRegistry.maxDrafts; i++) {
      expect(registry.put(_makeDraft(tid: '$i')), isTrue);
    }
    expect(registry.put(_makeDraft(tid: 'overflow')), isFalse);
    expect(registry.count.value, EditorDraftRegistry.maxDrafts);
  });

  testWidgets('discard / discardAll 清空草稿', (tester) async {
    final a = _makeDraft(tid: '1');
    final b = _makeDraft(tid: '2');
    registry.put(a);
    registry.put(b);

    registry.discard(a.sessionKey);
    expect(registry.findByKey(a.sessionKey), isNull);
    expect(registry.findByKey(b.sessionKey), isNotNull);

    registry.discardAll();
    expect(registry.count.value, 0);
    expect(registry.drafts, isEmpty);
  });

  testWidgets('编辑器打开计数用于隐藏胶囊', (tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    expect(registry.openEditors.value, 0);
    registry.markEditorOpened();
    registry.markEditorOpened();
    expect(registry.openEditors.value, 2);

    // 关闭通知推迟到帧末（dispose 处于树锁定阶段）
    registry.markEditorClosed();
    expect(registry.openEditors.value, 2);
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(registry.openEditors.value, 1);

    registry.markEditorClosed();
    registry.markEditorClosed();
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(registry.openEditors.value, 0);
  });
}
