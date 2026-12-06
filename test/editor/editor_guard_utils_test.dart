import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/pages/editor/editor_guard_utils.dart';
import 'package:mtbbs/pages/editor/editor_session.dart';

/// 回归：最小化到后台的草稿，只要 dirty 就必须参与拦截，不看字数。
///
/// 历史 bug：草稿也套用「最短字数」过滤，短草稿最小化后关窗口会被直接关掉。
void main() {
  test('最小化的短草稿仍然需要确认', () {
    final session = EditorSession(editorType: EditorType.comment, tid: '1');
    session.contentCtl.text = '短';
    final draft = LiveEditorDraft(
      sessionKey: 'guard_test_draft',
      data: EditorDraftData(
        session: session.toState(),
        baseline: const EditorBaselineState(hasUnsavedChanges: true),
      ),
      session: session,
    );
    EditorDraftRegistry.instance.put(draft);

    // 字数远低于阈值，但草稿 dirty → 仍需确认
    expect(hasEditorsWorthSaving(50), isTrue);

    EditorDraftRegistry.instance.discard(draft.sessionKey);
    expect(hasEditorsWorthSaving(50), isFalse);
  });

  test('干净的后台草稿不打断用户', () {
    final session = EditorSession(editorType: EditorType.comment, tid: '2');
    final draft = LiveEditorDraft(
      sessionKey: 'guard_test_clean',
      data: EditorDraftData(session: session.toState()),
      session: session,
    );
    EditorDraftRegistry.instance.put(draft);

    expect(hasEditorsWorthSaving(0), isFalse);

    EditorDraftRegistry.instance.discard(draft.sessionKey);
  });
}
