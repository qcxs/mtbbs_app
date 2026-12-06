import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/providers/editor_history_provider.dart';

/// 是否存在值得保存/需要确认的编辑内容。
///
/// - **打开的编辑器**：有未保存修改且字数达到「最短字数」才打断用户
///   （短内容/未改动直接清理，切身份、关窗口都遵循）。
/// - **最小化到后台的草稿**：只要 dirty 就确认，不看字数——最小化是用户
///   "先放着、稍后继续"的明确意图，若按字数过滤会出现"最小化后关窗口
///   直接消失"（内容虽在编辑历史里，但用户没有预期）。
bool hasEditorsWorthSaving(int minWords) {
  bool worth(int words, bool dirty) => dirty && words >= minWords;

  final handles = EditorActivity.openEditorHandles;
  if (handles.any((h) => worth(h.wordCount(), h.hasUnsavedChanges()))) {
    return true;
  }
  return EditorDraftRegistry.instance.drafts.any(
    (d) => d.data.baseline.hasUnsavedChanges,
  );
}

/// 保存（可选）并清空全部后台草稿。
Future<void> saveAndDiscardBackgroundDrafts(
  EditorHistoryProvider history, {
  required bool saveSnapshot,
}) async {
  for (final draft in EditorDraftRegistry.instance.drafts) {
    if (saveSnapshot && draft.data.baseline.hasUnsavedChanges) {
      final now = DateTime.now();
      final snapshot = EditorSnapshot(
        id: 'guard_${now.microsecondsSinceEpoch}_${draft.order}',
        sessionKey: draft.sessionKey,
        label: draft.displayTitle,
        createdAt: now,
        isManual: true,
        data: draft.data,
      );
      try {
        await history.addManualSnapshot(snapshot);
      } catch (e) {
        AppLogger.w('EDITOR', '后台草稿快照保存失败: $e');
      }
    }
    EditorDraftRegistry.instance.discard(draft.sessionKey);
  }
}
