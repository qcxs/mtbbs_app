import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/pages/editor/editor_guard_utils.dart';
import 'package:mtbbs/providers/editor_history_provider.dart';

/// 身份切换被编辑器拦截时的用户选择。
enum IdentitySwitchDecision {
  /// 可以继续切换（编辑器已按选择关闭）
  proceed,

  /// 已不保存地放弃编辑器/后台草稿
  discarded,

  /// 取消切换
  cancel,
}

enum _SwitchChoice { continueSwitch, discard, back }

/// 切换站点 / 账号 / 退出登录前的统一守卫。
///
/// - 所有编辑器内容都短（低于「最短字数」或没有未保存修改）→ **不弹窗**，
///   直接关闭编辑器/后台草稿并切换；
/// - 否则弹三选一：
///   - 继续切换：保存快照并关闭所有编辑器与后台草稿，然后切换；
///   - 放弃编辑器（不保存）：直接关闭，不写快照，然后切换；
///   - 回到编辑器：取消切换（只有胶囊时直接打开草稿/草稿列表）。
Future<IdentitySwitchDecision> ensureIdentitySwitchAllowed(
  BuildContext context, {
  required String action,
}) async {
  // 迷你编辑器不参与拦截，但内容够长时先落自动快照（Provider 内按字数过滤）
  final history = context.read<EditorHistoryProvider>();
  await _saveMiniEditorSnapshots(history);

  if (!EditorActivity.isActive) return IdentitySwitchDecision.proceed;

  final minWords = history.minSnapshotWordCount;
  final needsConfirm = hasEditorsWorthSaving(minWords);

  // 都是短内容/无改动：不打断，直接清掉并切换
  if (!needsConfirm) {
    await EditorActivity.closeOpenEditors(saveSnapshot: false);
    await saveAndDiscardBackgroundDrafts(history, saveSnapshot: false);
    return IdentitySwitchDecision.proceed;
  }

  final choice = await showDialog<_SwitchChoice>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => AlertDialog(
      constraints: const BoxConstraints(maxWidth: 420),
      title: const Text('有未完成的编辑'),
      // 文案可能随草稿数量变化：必须可滚动
      content: SingleChildScrollView(
        child: Text(
          '当前有 ${EditorActivity.activeCount} 个编辑器/后台草稿。'
          '$action前请选择如何处理：\n\n'
          '· 继续切换：保存快照并关闭所有编辑器与后台草稿，'
          '之后可在编辑历史找回。\n'
          '· 放弃编辑器（不保存）：直接关闭，不写快照。\n'
          '· 回到编辑器：取消本次操作。',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(_SwitchChoice.back),
          child: const Text('回到编辑器'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(_SwitchChoice.discard),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(ctx).colorScheme.error,
          ),
          child: const Text('放弃编辑器（不保存）'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(ctx).pop(_SwitchChoice.continueSwitch),
          child: const Text('继续切换'),
        ),
      ],
    ),
  );

  switch (choice) {
    case _SwitchChoice.continueSwitch:
      // 保存快照并关闭所有编辑器实例与后台草稿；切完不留胶囊
      await EditorActivity.closeOpenEditors(saveSnapshot: true);
      await saveAndDiscardBackgroundDrafts(history, saveSnapshot: true);
      return IdentitySwitchDecision.proceed;

    case _SwitchChoice.discard:
      await EditorActivity.closeOpenEditors(saveSnapshot: false);
      await saveAndDiscardBackgroundDrafts(history, saveSnapshot: false);
      return IdentitySwitchDecision.discarded;

    case _SwitchChoice.back:
      _returnToEditor(context);
      return IdentitySwitchDecision.cancel;

    case null:
      // 点遮罩/返回键：只取消，不主动跳编辑器
      return IdentitySwitchDecision.cancel;
  }
}

Future<void> _saveMiniEditorSnapshots(EditorHistoryProvider history) async {
  for (final snapshot in EditorActivity.buildMiniEditorSnapshots()) {
    try {
      await history.addAutoSnapshot(snapshot);
    } catch (e) {
      AppLogger.w('EDITOR', '迷你编辑器快照保存失败: $e');
    }
  }
}

/// “回到编辑器”：有打开的编辑器时只取消切换；只有胶囊时打开草稿/草稿列表。
void _returnToEditor(BuildContext context) {
  if (EditorActivity.openEditors.value > 0) return;
  final drafts = EditorDraftRegistry.instance.drafts;
  if (drafts.isEmpty) return;
  if (drafts.length > 1) {
    context.push('/editor/history');
    return;
  }
  final taken = EditorDraftRegistry.instance.takeByKey(drafts.first.sessionKey);
  if (taken == null) return;
  final s = taken.data.session;
  final query = <String, String>{
    'type': s.editorType,
    if (s.fid.isNotEmpty) 'fid': s.fid,
    if (s.tid.isNotEmpty) 'tid': s.tid,
    if (s.pid.isNotEmpty) 'pid': s.pid,
  };
  context.push(
    Uri(path: '/editor', queryParameters: query).toString(),
    extra: taken,
  );
}
