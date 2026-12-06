import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/pages/editor/editor_guard_utils.dart';
import 'package:mtbbs/providers/editor_history_provider.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';

/// Windows 窗口关闭守卫 —— 基于「编辑器是否活跃」拦截，而不是只看当前编辑器页。
///
/// 后台草稿（胶囊）存在时关窗口同样会拦：用户可选保存快照后退出 / 放弃并退出 /
/// 取消。短内容或无改动直接关闭，与编辑器自身的退出确认口径一致。
class EditorWindowCloseGuard with WindowListener {
  EditorWindowCloseGuard._();

  static EditorWindowCloseGuard? _instance;

  /// 在 `initDesktopWindow` 之后调用（窗口已初始化、preventClose 已开启）
  static void init() {
    if (_instance != null) return;
    final guard = EditorWindowCloseGuard._();
    _instance = guard;
    // 退出前确认统一走同一份判定（Android 返回键退出也复用它）
    EditorActivity.exitGuard = guard._confirmExit;
    if (!Platform.isWindows) return;
    windowManager.addListener(guard);
  }

  bool _handling = false;

  @override
  void onWindowClose() async {
    if (_handling) return;
    _handling = true;
    try {
      final shouldClose = await _confirmExit();
      if (!shouldClose) return;
      await windowManager.setPreventClose(false);
      await windowManager.close();
    } catch (e) {
      AppLogger.w('WINDOW', '窗口关闭守卫异常: $e');
    } finally {
      _handling = false;
    }
  }

  Future<bool> _confirmExit() async {
    if (!EditorActivity.isActive) return true;

    final context = rootNavigatorKey.currentContext;
    if (context == null) {
      // 应用尚未就绪：保持窗口打开，避免无提示丢内容
      AppLogger.w('WINDOW', '根上下文未就绪，保持窗口打开');
      return false;
    }
    final history = context.read<EditorHistoryProvider>();
    final needsConfirm = hasEditorsWorthSaving(history.minSnapshotWordCount);

    if (!needsConfirm) {
      // 短内容/无改动：与编辑器退出确认一致，不打断
      await EditorActivity.closeOpenEditors(saveSnapshot: false);
      await saveAndDiscardBackgroundDrafts(history, saveSnapshot: false);
      return true;
    }

    final choice = await showDialog<_ExitChoice>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        constraints: const BoxConstraints(maxWidth: 420),
        title: const Text('有未完成的编辑'),
        content: SingleChildScrollView(
          child: Text(
            '退出应用会关闭 ${EditorActivity.activeCount} 个编辑器/后台草稿：\n\n'
            '· 保存快照并退出：写入编辑历史后关闭。\n'
            '· 放弃并退出：不写快照，直接关闭。\n'
            '· 取消：继续留在应用。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_ExitChoice.cancel),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_ExitChoice.discard),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('放弃并退出'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(_ExitChoice.save),
            child: const Text('保存快照并退出'),
          ),
        ],
      ),
    );

    switch (choice) {
      case _ExitChoice.save:
        await EditorActivity.closeOpenEditors(saveSnapshot: true);
        await saveAndDiscardBackgroundDrafts(history, saveSnapshot: true);
        return true;

      case _ExitChoice.discard:
        await EditorActivity.closeOpenEditors(saveSnapshot: false);
        await saveAndDiscardBackgroundDrafts(history, saveSnapshot: false);
        return true;

      case _ExitChoice.cancel:
      case null:
        return false;
    }
  }
}

enum _ExitChoice { save, discard, cancel }
