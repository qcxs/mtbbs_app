part of 'editor_page.dart';

/// 变更跟踪与自动保存 — 内容监听、脏状态计算、预览防抖与快照落盘。
extension on _EditorPageState {
  void _onContentChanged() {
    // TextEditingController 在**选区变化**时也会 notifyListeners —— 拖拽选择手柄
    // 时这里每帧都会被调到。若无条件 `_setState`，TextField 每帧都会拿到新的
    // `contextMenuBuilder` 闭包，`EditableText.didUpdateWidget` 据此把选区 overlay
    // dispose 再重建，手柄拖拽的手势随即被打断（安卓上表现为拖不动 / 抖动）。
    // 因此只有文本真的变了才重建；选区变化只刷新预览高亮（防抖）。
    final title = _session.titleCtl.text;
    final content = _session.contentCtl.text;
    final titleChanged = title != _lastSeenTitle;
    final contentChanged = content != _lastSeenText;
    if (titleChanged || contentChanged) {
      _lastSeenTitle = title;
      final wasDirty = _hasUnsavedChanges;
      final hadWarning = _hasEmojiWarning;
      _updateHasChanges();
      _updateEmojiWarning();
      // 正文变化不再无条件整页重建：打字过程中"_hasUnsavedChanges /
      // _hasEmojiWarning"通常不变，工具栏、预览、标记槽无需每键重算
      // （预览由 _schedulePreviewUpdate 的 300ms 防抖经 ValueNotifier 驱动）。
      // 标题变化仍重建：页内按钮/文案会读标题。
      if (titleChanged ||
          wasDirty != _hasUnsavedChanges ||
          hadWarning != _hasEmojiWarning) {
        _setState(() {});
      }
      _resetAutoSaveTimer();
    }
    // 选区变化也要让预览高亮跟上（拖选时手柄位置由框架自己管）
    _schedulePreviewUpdate();
  }

  void _schedulePreviewUpdate() {
    _previewDebounce?.cancel();
    _previewDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final title = _session.titleCtl.text.trim();
      final selection = _session.contentCtl.selection;
      final color = _previewHighlightColor();
      // 预览与编辑区**共用同一份锚点表**：第 i 个块就是第 i 个锚点。
      // 这里只负责把每个锚点自己的源码切片加工成"渲染用的 BBCode"：
      //   1. 选区落在本锚点内的部分 → [backcolor] 包裹（偏移是切片内的，
      //      所以选区跨锚点时各块各取交集，不需要做全局偏移换算）
      //   2. [attachimg]/[attach] → [appdata]（页面自己的资源映射）
      // 两步都只作用于**切片内部**，因此不可能改变锚点结构。
      final blocks = <EditorPreviewBlock>[
        for (final a in _anchors)
          EditorPreviewBlock(
            _preparePreviewBbcode(_highlightInAnchor(a, selection, color)),
            a.label,
          ),
      ];
      final newData = EditorPreviewData(title, blocks);
      if (_previewData.value != newData) _previewData.value = newData;
    });
  }

  /// 选区落在 [a] 区间内的部分用 `[backcolor]` 包起来。
  ///
  /// 偏移换算在切片内完成（`- a.start`），所以编辑器里选中跨段的文字也能逐段
  /// 高亮，且不依赖任何全局偏移补偿。
  String _highlightInAnchor(BbAnchor a, TextSelection selection, String color) {
    if (!selection.isValid || selection.isCollapsed) return a.raw;
    // Markdown 源里插入 `[backcolor]` 会被 Markdown 原样当文本渲染（还会破坏
    // 代码围栏），所以这类锚点不高亮 —— 宁可少一层视觉提示，也不能改坏内容。
    if (a.kind == BbBlockKind.markdown) return a.raw;
    final from = selection.start.clamp(a.start, a.end) - a.start;
    final to = selection.end.clamp(a.start, a.end) - a.start;
    if (from >= to) return a.raw;
    return bbcodeHighlightSelection(a.raw, from, to, color);
  }

  /// 预览高亮色：主题色与背景**混成不透明色**。
  ///
  /// 刻意不用 8 位带 alpha 的 hex（`#RRGGBBAA`）：渲染层的 CSS 颜色解析
  /// 不一定认，混成不透明色在任何情况下都能解析。
  String _previewHighlightColor() {
    final cs = Theme.of(context).colorScheme;
    final blended = Color.alphaBlend(
      cs.primary.withValues(alpha: 0.22),
      cs.surface,
    );
    final rgb = blended.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  void _updateHasChanges() {
    final titleChanged =
        _session.titleCtl.text != _initialTitle && _session.titleCtl.text.isNotEmpty;
    final contentChanged = _session.contentCtl.text != _initialContent;
    final aidsChanged = !_setEquals(
      _session.contentCtl.pendingAids,
      _initialPendingAids,
    );
    _hasUnsavedChanges = titleChanged || contentChanged || aidsChanged;
  }

  bool _setEquals(Set<String> a, Set<String> b) {
    if (a.length != b.length) return false;
    return a.every(b.contains);
  }

  void _updateLastSaved() {
    _lastSavedTitle = _session.titleCtl.text;
    _lastSavedContent = _session.contentCtl.text;
    _lastSavedPendingAids = Set.from(_session.contentCtl.pendingAids);
  }

  bool get _hasChangesSinceLastSave {
    if (_session.titleCtl.text != _lastSavedTitle && _session.titleCtl.text.isNotEmpty)
      return true;
    if (_session.contentCtl.text != _lastSavedContent) return true;
    if (!_setEquals(_session.contentCtl.pendingAids, _lastSavedPendingAids))
      return true;
    return false;
  }

  // ==================== 自动保存 ====================

  void _resetAutoSaveTimer() {
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer.periodic(
      context.read<EditorHistoryProvider>().autoSaveInterval,
      (_) => _saveAutoSnapshot(),
    );
  }

  void _saveAutoSnapshot() {
    if (!_hasUnsavedChanges || !_hasChangesSinceLastSave) return;
    final snapshot = _buildSnapshot(isManual: false);
    context.read<EditorHistoryProvider>().addAutoSnapshot(snapshot);
    _updateLastSaved();
    AppLogger.d('EDITOR', 'auto-snapshot saved: ${snapshot.wordCount} chars');
  }

  Future<void> _saveManualSnapshot() async {
    final snapshot = _buildSnapshot(isManual: true);
    await context.read<EditorHistoryProvider>().addManualSnapshot(snapshot);
    _updateLastSaved();
    AppLogger.i('EDITOR', 'manual snapshot saved: ${snapshot.wordCount} chars');
    if (mounted) showToast('已手动保存');
  }

  EditorSnapshot _buildSnapshot({required bool isManual}) => EditorSnapshot(
    id: DateTime.now().millisecondsSinceEpoch.toString(),
    sessionKey: _session.sessionKey,
    label: _pageTitle,
    createdAt: DateTime.now(),
    isManual: isManual,
    data: _captureDraftData(),
  );

  /// 捕获完整编辑器实例状态（内存草稿与磁盘快照共用）。
  EditorDraftData _captureDraftData() {
    final auth = _authRef ?? context.read<AuthProvider>();
    final selection = _session.contentCtl.selection;
    return EditorDraftData(
      session: _session.toState(
        identityKey: _currentIdentityKey(),
        siteHost: SiteStore.instance.host,
        uid: auth.uid,
        pageLoaded:
            !_loadingPage && _pageError == null && _session.pageData.success,
      ),
      media: EditorMediaState(
        images: List<Map<String, dynamic>>.from(_images.list),
        ignoredAids: Set.of(_images.ignoredAids),
        aidToSrc: Map.of(_images.aidToSrc),
        attachments: List<Map<String, dynamic>>.from(_attachmentList),
        aidToAttachment: {
          for (final e in _aidToAttachment.entries)
            e.key: Map<String, String>.from(e.value),
        },
      ),
      ui: EditorUiState(
        scrollOffset: _editorScrollCtl.hasClients
            ? _editorScrollCtl.offset
            : 0,
        showPreview: _showPreview,
        showImagePanel: _showImagePanel,
        dismissedHints: _dismissedHints.toList(),
        hasEmojiWarning: _hasEmojiWarning,
        selectionBase: selection.isValid ? selection.baseOffset : null,
        selectionExtent: selection.isValid ? selection.extentOffset : null,
      ),
      baseline: EditorBaselineState(
        initialTitle: _initialTitle,
        initialContent: _initialContent,
        initialPendingAids: _initialPendingAids.toList(),
        lastSavedTitle: _lastSavedTitle,
        lastSavedContent: _lastSavedContent,
        lastSavedPendingAids: _lastSavedPendingAids.toList(),
        hasUnsavedChanges: _hasUnsavedChanges,
      ),
    );
  }
}
