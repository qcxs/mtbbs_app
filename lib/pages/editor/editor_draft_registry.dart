import 'dart:collection';

import 'package:flutter/material.dart';

import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_session.dart';

/// 编辑器恢复来源 —— 内存草稿或磁盘快照。
sealed class EditorRestoreSource {
  EditorDraftData get data;
}

/// 内存中的后台草稿：连 `EditorSession` 与撤销栈一起接管，恢复时零请求。
class LiveEditorDraft extends EditorRestoreSource {
  LiveEditorDraft({
    required this.sessionKey,
    required this.data,
    required this.session,
    this.undoValue,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now(),
       order = _nextOrder++;

  static int _nextOrder = 0;

  final String sessionKey;

  @override
  final EditorDraftData data;

  /// 真正的编辑实例（控制器、页面数据、验证码等）
  final EditorSession session;

  /// 撤销栈只在内存中有效，不能序列化
  final UndoHistoryValue? undoValue;

  final DateTime updatedAt;

  /// 放入注册表的顺序（时间戳相同时用它稳定排序）
  final int order;

  EditorType get type => data.session.type;

  /// 列表展示用：标题优先，其次正文摘要
  String get displayTitle {
    final title = data.session.title.trim();
    if (title.isNotEmpty) return title;
    final preview = data.session.preview;
    if (preview.isNotEmpty) {
      return preview.length > 30 ? '${preview.substring(0, 30)}...' : preview;
    }
    return '未命名草稿';
  }
}

/// 磁盘快照恢复：从完整实例状态重建编辑器。
class SnapshotEditorDraft extends EditorRestoreSource {
  SnapshotEditorDraft({
    required this.data,
    required this.snapshotId,
    this.refreshSession = true,
  });

  @override
  final EditorDraftData data;
  final String snapshotId;

  /// 是否在恢复后请求一次页面数据以刷新 formhash / uploadHash / 验证码
  final bool refreshSession;
}

/// 后台编辑器注册表 —— 支持多个编辑器实例同时最小化为草稿。
///
/// key = `EditorSession.sessionKey`（comment/reply/edit 按目标唯一，
/// post 为每次新建的随机 key）。同一目标再次打开时通过
/// [takeByTarget] 自动续写，不再开空白编辑器。
class EditorDraftRegistry {
  EditorDraftRegistry._();

  static final EditorDraftRegistry instance = EditorDraftRegistry._();

  /// 后台草稿上限；满时最小化会被拒绝（调用方提示先处理一个）
  static const int maxDrafts = 5;

  final LinkedHashMap<String, LiveEditorDraft> _drafts =
      LinkedHashMap<String, LiveEditorDraft>();

  /// 后台草稿数量（胶囊显隐 / 角标）；与 [EditorActivity] 共用同一 notifier
  ValueNotifier<int> get count => EditorActivity.backgroundDrafts;

  /// 当前打开着的完整编辑器数量（>0 时胶囊隐藏）；与 [EditorActivity] 共用
  ValueNotifier<int> get openEditors => EditorActivity.openEditors;

  bool get isEmpty => _drafts.isEmpty;

  bool get isFull => _drafts.length >= maxDrafts;

  /// 按放入顺序倒序（最新在前）
  List<LiveEditorDraft> get drafts {
    final list = _drafts.values.toList()
      ..sort((a, b) {
        final byTime = b.updatedAt.compareTo(a.updatedAt);
        return byTime != 0 ? byTime : b.order.compareTo(a.order);
      });
    return List.unmodifiable(list);
  }

  LiveEditorDraft? findByKey(String sessionKey) => _drafts[sessionKey];

  /// 放入后台草稿。同 key 覆盖；达到上限且是新 key 时返回 false。
  bool put(LiveEditorDraft draft) {
    final existing = _drafts[draft.sessionKey];
    if (existing == null && isFull) return false;
    _drafts[draft.sessionKey] = draft;
    if (existing != null && !identical(existing, draft)) {
      existing.session.dispose();
    }
    _syncCount();
    return true;
  }

  /// 按会话 key 取出（胶囊列表 / 显式恢复）。
  LiveEditorDraft? takeByKey(String sessionKey, {bool deferNotify = false}) {
    final draft = _drafts.remove(sessionKey);
    if (draft == null) return null;
    _syncCount(defer: deferNotify);
    return draft;
  }

  /// 按编辑目标取出（打开编辑器时自动续写）。
  ///
  /// 在路由构建期调用，因此计数通知推迟到帧末，避免 build 期 setState。
  LiveEditorDraft? takeByTarget({
    required EditorType type,
    required String fid,
    required String tid,
    required String pid,
  }) {
    for (final entry in _drafts.entries) {
      final s = entry.value.data.session;
      if (s.type != type ||
          s.fid != fid ||
          s.tid != tid ||
          s.pid != pid) {
        continue;
      }
      _drafts.remove(entry.key);
      _syncCount(defer: true);
      return entry.value;
    }
    return null;
  }

  void discard(String sessionKey) {
    final draft = _drafts.remove(sessionKey);
    if (draft == null) return;
    draft.session.dispose();
    _syncCount();
  }

  void discardAll() {
    final all = _drafts.values.toList();
    _drafts.clear();
    for (final draft in all) {
      draft.session.dispose();
    }
    _syncCount();
  }

  void markEditorOpened() => EditorActivity.openEditors.value++;

  /// dispose 处于 finalizeTree（树锁定）阶段：计数通知必须推迟到帧末。
  void markEditorClosed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (EditorActivity.openEditors.value > 0) {
        EditorActivity.openEditors.value--;
      }
    });
  }

  void _syncCount({bool defer = false}) {
    final next = _drafts.length;
    if (count.value == next) return;
    if (!defer) {
      count.value = next;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      count.value = next;
    });
  }

  @visibleForTesting
  void resetForTest() {
    final all = _drafts.values.toList();
    _drafts.clear();
    for (final draft in all) {
      draft.session.dispose();
    }
    count.value = 0;
    openEditors.value = 0;
  }
}
