import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/models/editor_snapshot.dart';

/// 已打开编辑器向守卫暴露的最小信息。
class OpenEditorHandle {
  OpenEditorHandle({
    required this.wordCount,
    required this.hasUnsavedChanges,
    required this.close,
  });

  /// 正文纯文本字数（与快照门槛同一口径）
  final int Function() wordCount;

  /// 相对初始内容是否有未保存修改
  final bool Function() hasUnsavedChanges;

  /// 关闭编辑器；saveSnapshot=true 时先写手动快照
  final Future<void> Function({required bool saveSnapshot}) close;
}

/// 编辑器活跃状态 —— 身份切换守卫的唯一事实源。
///
/// 活跃 = 完整编辑器页面打开（[openEditors]）或后台草稿存在（[backgroundDrafts]）。
/// 迷你编辑器不参与拦截，但在切换前会通过快照回调落自动快照。
abstract final class EditorActivity {
  EditorActivity._();

  static final ValueNotifier<int> openEditors = ValueNotifier<int>(0);
  static final ValueNotifier<int> backgroundDrafts = ValueNotifier<int>(0);

  static bool get isActive =>
      openEditors.value > 0 || backgroundDrafts.value > 0;

  static int get activeCount => openEditors.value + backgroundDrafts.value;

  /// 应用退出前的编辑器确认（返回 true 才允许退出）。
  ///
  /// 由 [EditorWindowCloseGuard] 注册：Windows 窗口关闭直接调用；Android
  /// 双击返回退出也复用同一套判定，避免"最小化草稿 → 返回键退出"时绕过确认。
  static Future<bool> Function()? exitGuard;

  /// 已打开编辑器的句柄（由 EditorPage 注册）。
  static final List<OpenEditorHandle> _openEditorHandles = [];

  static List<OpenEditorHandle> get openEditorHandles =>
      List.unmodifiable(_openEditorHandles);

  static void registerOpenEditor(OpenEditorHandle handle) {
    if (!_openEditorHandles.contains(handle)) _openEditorHandles.add(handle);
  }

  static void unregisterOpenEditor(OpenEditorHandle handle) {
    _openEditorHandles.remove(handle);
  }

  /// 迷你编辑器的快照回调（帖子页等注册）。
  ///
  /// 迷你编辑器不参与身份切换拦截，但切换前会把它当前内容落成自动快照
  /// （由 [EditorHistoryProvider] 按最短字数过滤）。
  static final List<EditorSnapshot Function()> _miniSnapshotters = [];

  static void registerMiniEditorSnapshotter(EditorSnapshot Function() build) {
    if (!_miniSnapshotters.contains(build)) _miniSnapshotters.add(build);
  }

  static void unregisterMiniEditorSnapshotter(EditorSnapshot Function() build) {
    _miniSnapshotters.remove(build);
  }

  /// 收集当前迷你编辑器的快照（内容不足的由调用方/Provider 过滤）
  static List<EditorSnapshot> buildMiniEditorSnapshots() {
    final result = <EditorSnapshot>[];
    for (final build in List.of(_miniSnapshotters)) {
      try {
        result.add(build());
      } catch (e) {
        AppLogger.w('EDITOR', '迷你编辑器快照失败: $e');
      }
    }
    return result;
  }

  /// 关闭所有打开的编辑器（后打开的优先），并等待路由完成卸载。
  static Future<void> closeOpenEditors({required bool saveSnapshot}) async {
    for (final handle in List.of(_openEditorHandles.reversed)) {
      try {
        await handle.close(saveSnapshot: saveSnapshot);
      } catch (e) {
        AppLogger.w('EDITOR', '身份切换时关闭编辑器失败: $e');
      }
    }
    // 让 pop / dispose 在帧末完成，避免切站时编辑器仍在监听身份变化
    await WidgetsBinding.instance.endOfFrame;
  }

  @visibleForTesting
  static void resetForTest() {
    openEditors.value = 0;
    backgroundDrafts.value = 0;
    _openEditorHandles.clear();
    _miniSnapshotters.clear();
  }
}
