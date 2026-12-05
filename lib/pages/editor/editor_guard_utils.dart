import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/providers/editor_history_provider.dart';

/// 是否存在值得保存/需要确认的编辑内容。
///
/// 口径：有未保存修改且字数达到「最短字数」。短内容/未改动的编辑器
/// 不打断用户（切身份、关窗口都直接清理）。
bool hasEditorsWorthSaving(int minWords) {
  bool worth(int words, bool dirty) => dirty && words >= minWords;

  final handles = EditorActivity.openEditorHandles;
  if (handles.any((h) => worth(h.wordCount(), h.hasUnsavedChanges()))) {
    return true;
  }
  return EditorDraftRegistry.instance.drafts.any(
    (d) => worth(
      d.data.session.wordCount,
      d.data.baseline.hasUnsavedChanges,
    ),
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
