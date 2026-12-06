part of 'editor_page.dart';

/// 退出确认、提交发布与历史快照恢复。
extension on _EditorPageState {
  /// 最小化到后台：把会话与界面状态转交 [EditorDraftRegistry] 后正常退出路由。
  ///
  /// 不做「放弃/保存」确认——内容既在内存里，也刚写过自动快照。退出后用户可以
  /// 照常浏览首页/导读/帖子，再从悬浮胶囊回来继续编辑。
  void _minimizeToBackground() {
    if (_isSubmitting) {
      showToast('正在提交，请稍候');
      return;
    }
    if (!Navigator.of(context).canPop()) {
      // 极端情况：编辑器是唯一页面，退出后无处可去
      showToast('当前页面无法最小化');
      return;
    }
    try {
      _saveAutoSnapshot();
    } catch (_) {}
    final draft = LiveEditorDraft(
      sessionKey: _session.sessionKey,
      data: _captureDraftData(),
      session: _session,
      undoValue: _undoController.value,
    );
    if (!EditorDraftRegistry.instance.put(draft)) {
      showToast(
        '后台草稿已达上限（${EditorDraftRegistry.maxDrafts} 个），'
        '请先在胶囊列表中处理一个',
      );
      return;
    }
    _handedOffToBackground = true;
    _autoSaveTimer?.cancel();
    AppLogger.i('EDITOR', 'minimized to background: ${draft.sessionKey}');
    // 先让 PopScope 放行，再在下一帧 pop（同帧 pop 仍会读到旧的 canPop）
    _setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      Navigator.of(context).pop();
      // 兜底：若这一帧因路由竞争没 pop 掉（页面仍 mounted），恢复拦截，
      // 否则 `_allowPop` 会永久为 true，之后返回/Esc 都直接退出不确认。
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) _setState(() => _allowPop = false);
    });
  }

  /// 身份切换守卫的关闭回调。
  ///
  /// `saveSnapshot=true`：写手动快照（不受最短字数限制）后关闭；
  /// `saveSnapshot=false`：短内容/用户选择不保存，直接关闭。
  /// 不再收进后台胶囊：切身份后胶囊里的草稿打开也会被清空，没有保留意义。
  Future<void> _closeForIdentitySwitch({required bool saveSnapshot}) async {
    if (!mounted) return;

    // 先关掉压在这个编辑器上面的弹窗/页面（如用户管理弹窗），
    // 保证后面 pop 的是编辑器自己。
    final route = ModalRoute.of(context);
    if (route != null) {
      Navigator.of(context).popUntil((r) => r == route);
    }
    if (!mounted) return;

    if (saveSnapshot && _hasUnsavedChanges) {
      try {
        await context.read<EditorHistoryProvider>().addManualSnapshot(
          _buildSnapshot(isManual: true),
        );
      } catch (e) {
        AppLogger.w('EDITOR', 'identity switch snapshot failed: $e');
      }
    }
    _isLeavingNormally = true;

    _autoSaveTimer?.cancel();
    _allowPop = true;
    if (!mounted) return;
    _setState(() {});
    // 让 PopScope 收到放行，再 pop；最后等卸载完成
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    Navigator.of(context).pop();
    await WidgetsBinding.instance.endOfFrame;
    // 兜底：没 pop 掉就恢复拦截，避免 `_allowPop` 永久放行
    if (mounted) {
      _isLeavingNormally = false;
      _setState(() => _allowPop = false);
    }
  }

  /// 请求退出编辑器，处理未保存内容。
  /// 返回 true 确认退出，false 取消。
  Future<bool> _requestExit() async {
    if (!_hasUnsavedChanges) return true;
    final minWords = context.read<EditorHistoryProvider>().minSnapshotWordCount;
    final totalWords =
        _session.titleCtl.text.trim().length +
        _session.contentCtl.text.trim().length;
    if (totalWords < minWords) return true;
    final shouldPop = await showExitConfirmDialog(context);
    if (shouldPop == 'save') {
      await _saveManualSnapshot();
      return true;
    }
    return shouldPop == 'discard';
  }

  // ==================== 提交 ====================

  Future<void> _submit() async {
    final title = _session.titleCtl.text.trim();
    final content = _session.contentCtl.text.trim();
    if (content.isEmpty) {
      if (mounted) showToast('请输入内容');
      return;
    }
    if (widget.type == EditorType.post && title.isEmpty) {
      if (mounted) showToast('请输入标题');
      return;
    }
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) {
      if (mounted) {
        showToast('请先登录');
      }
      return;
    }
    if (_isEdit &&
        (!_session.pageData.formhash.isNotEmpty ||
            !_session.pageData.posttime.isNotEmpty)) {
      if (mounted) {
        showToast('页面数据未加载，请稍后');
      }
      return;
    }

    if (_session.seccodeRequired &&
        _session.seccodeCtl.text.trim().isEmpty) {
      if (mounted) showToast('请输入验证码');
      return;
    }
    if (_session.secqaaRequired &&
        _session.secqaaCtl.text.trim().isEmpty) {
      if (mounted) showToast('请输入验证问答答案');
      return;
    }

    // —— 发布前本地预校验（不改动服务端逻辑） ——

    // 一、不兼容 Emoji（4 字节字符）提交后会被站点截断：拦下本次提交，
    //     并提供一键删除；删除走 controller.value（整篇替换），因此可「撤销」反悔。
    final emojiCount = countIncompatibleEmoji(content);
    if (emojiCount > 0) {
      final remove = await showIncompatibleEmojiDialog(context, emojiCount);
      if (!mounted) return;
      if (remove) {
        final cleaned = stripIncompatibleEmoji(_session.contentCtl.text);
        _session.contentCtl.value = TextEditingValue(
          text: cleaned,
          selection: TextSelection.collapsed(offset: cleaned.length),
        );
        _focusContent();
        showToast('已删除 $emojiCount 个 Emoji，可用「撤销」恢复');
      }
      return;
    }

    // 二、已上传但未插入正文的图片/附件会被追加到正文末尾：先告知用户，确认后才发布
    final pending = uninsertedMedia(
      content: content,
      imageAids: _images.list.map((i) => i['aid']?.toString() ?? ''),
      attachmentAids: _attachmentList.map((i) => i['aid']?.toString() ?? ''),
    );
    final appendAids = {...pending.images, ...pending.attachments};
    if (appendAids.isNotEmpty) {
      final go = await showUninsertedMediaDialog(
        context,
        imageCount: pending.images.length,
        attachCount: pending.attachments.length,
      );
      if (!mounted || !go) return;
    }

    _setState(() => _isSubmitting = true);

    AppLogger.i(
      'EDITOR',
      jsonEncode({
        'action': 'submit',
        'type': widget.type.name,
        'titleLen': title.length,
        'contentLen': content.length,
        'formhash': _session.pageData.formhash.isNotEmpty,
        'posttime': _session.pageData.posttime.isNotEmpty,
      }),
    );

    try {
      final result = await _session.submitHelper.submit(
        _session.pageData,
        title,
        content,
        appendAids: appendAids,
        seccodeVerify: _session.seccodeCtl.text.trim(),
        secanswer: _session.secqaaCtl.text.trim(),
      );
      if (!mounted) return;
      if (result.success) {
        // 需审核：解析层只在部分响应分支标记；提示文案提到「审核」一律按需审核处理，
        // 避免审核中的帖子被当作已发布而跳转（跳过去也看不到）。
        final needsApproval =
            result.needsApproval || result.message.contains('审核');
        final msg = needsApproval ? '需要审核' : '操作成功';
        AppLogger.i(
          'EDITOR',
          jsonEncode({
            'action': 'submit_done',
            'success': true,
            'needsApproval': needsApproval,
            'type': widget.type.name,
          }),
        );
        showToast(msg);
        _isLeavingNormally = true;
        _autoSaveTimer?.cancel();
        context.read<EditorHistoryProvider>().markSubmitted(
          _session.sessionKey,
        );

        // 后台恢复的编辑器没有 push 接收方：广播结果，让仍在栈里的帖子页
        // 自行追加新楼 / 刷新被编辑楼层。
        if (_restoredFromBackground) {
          EventBus.fire(
            EditorSubmittedEvent(
              editorType: _session.editorType,
              tid: _session.tid.isNotEmpty ? _session.tid : widget.tid,
              pid: result.pid,
              needsApproval: needsApproval,
            ),
          );
        }

        // 发帖成功后的落点（覆盖编辑器路由，返回时回到来源页）：
        // - 拿到 tid（响应含 tid，含伪静态 redirect / succeedhandle 第 3 参对象）→ 直接打开新帖
        // - 拿不到 tid（响应里无任何 tid 线索）→ 打开「我的帖子」：刚发布的必是第一条
        // - 需审核 → 什么都不做（帖子尚未上架，跳过去也看不到）
        if (widget.type == EditorType.post && !needsApproval) {
          if (result.tid.isNotEmpty) {
            AppLogger.i(
              'EDITOR',
              jsonEncode({'action': 'open_new_thread', 'tid': result.tid}),
            );
            context.replace('/thread/${result.tid}');
          } else {
            AppLogger.i('EDITOR', jsonEncode({'action': 'open_my_threads'}));
            context.replace('/my-threads');
          }
          return;
        }
        Navigator.of(context).pop({'success': true, 'result': result});
      } else {
        _setState(() => _isSubmitting = false);
        AppLogger.w(
          'EDITOR',
          jsonEncode({
            'action': 'submit_done',
            'success': false,
            'error': result.message,
          }),
        );
        // 验证码 / 验证问答错误后旧答案已失效，清空输入并换一张
        if (result.message.contains('验证码') ||
            result.message.contains('验证问答')) {
          _session.resetCaptcha();
        }
        showToast('操作失败: ${result.message}');
      }
    } catch (e) {
      if (mounted) {
        _setState(() => _isSubmitting = false);
        AppLogger.e(
          'EDITOR',
          jsonEncode({'action': 'submit_error', 'error': e.toString()}),
        );
        showToast('网络错误: $e');
      }
    }
  }

  // ==================== 快照方法 ====================

  Future<void> _openHistoryPage() async {
    final result = await context.push<Map<String, dynamic>>(
      '/editor/history?key=$_session.sessionKey',
    );
    if (result == null || !mounted) return;
    final action = result['action'] as String?;
    if (action == 'restore') {
      final snapshotId = result['snapshotId'] as String?;
      if (snapshotId != null) _restoreSnapshot(snapshotId);
    }
  }

  /// 把一份快照数据应用到当前编辑器：媒体 / 界面状态 / 基线。
  ///
  /// 两条恢复路径（initState 恢复草稿、历史快照恢复）逐字段搬运的内容完全相同，
  /// 差异只有四件事，全部参数化，避免"新增一个会话字段要改两处"：
  /// - [applySession]：是否写入标题/正文/附件等会话字段（初始化时 session
  ///   已由 `EditorSession.fromState` 构造好，无需再写）；
  /// - [scrollAfterFrame]：初始化阶段只记偏移、等首帧后再滚；历史恢复立即排队；
  /// - [baselineFallback]：v1 快照没有基线，按"快照内容即初始内容"兜底；
  /// - [legacyImages]：v1 快照只在 `pageData.images` 里有图片映射。
  void _applyDraftData(
    EditorDraftData data, {
    required bool applySession,
    required bool scrollAfterFrame,
    required bool baselineFallback,
    Iterable<Map<String, dynamic>> legacyImages = const [],
  }) {
    if (applySession) {
      final state = data.session;
      _session.titleCtl.text = state.title;
      _session.contentCtl.text = state.content;
      _session.contentCtl.pendingAids = state.pendingAids.toSet();
      _session.pageData = state.pageData.toPageFormData();
      _session.quotedPost = state.quotedPost?.map(
        (k, v) => MapEntry(k, v as dynamic),
      );
      if (state.emojiMap.isNotEmpty) {
        _session.emojiMap = Map.from(state.emojiMap);
      }
      _session.seccodeCtl.text = state.seccodeAnswer;
      _session.secqaaCtl.text = state.secqaaAnswer;
    }

    final media = data.media;
    _images.restoreState(
      list: media.images,
      ignoredAids: media.ignoredAids,
      srcByAid: media.aidToSrc,
    );
    if (media.images.isEmpty) {
      for (final img in legacyImages) {
        final aid = img['aid'];
        final src = img['src'];
        if (aid != null && src != null && aid.isNotEmpty && src.isNotEmpty) {
          _images.addAidSrc(aid, src);
        }
      }
    }

    // 附件列表与 [attach] 预览映射一并恢复：恢复后不再请求附件接口
    _attachmentList = List<Map<String, dynamic>>.from(media.attachments);
    _aidToAttachment = {
      for (final e in media.aidToAttachment.entries)
        e.key: Map<String, String>.from(e.value),
    };
    _attachmentSheetDataNotifier.value = _AttachmentSheetData(
      _attachmentList,
      false,
    );

    // 界面状态
    final ui = data.ui;
    _showPreview = ui.showPreview;
    _showImagePanel = ui.showImagePanel;
    _dismissedHints.addAll(ui.dismissedHints);
    _hasEmojiWarning = ui.hasEmojiWarning;
    if (scrollAfterFrame) {
      if (ui.scrollOffset > 0) {
        _restoredScrollOffset = ui.scrollOffset;
        _restoreScrollAfterFrame();
      }
    } else {
      _restoredScrollOffset = ui.scrollOffset;
    }

    // 光标 / 选区（越界时丢弃）
    final base = ui.selectionBase;
    final extent = ui.selectionExtent;
    final textLength = _session.contentCtl.text.length;
    if (base != null &&
        extent != null &&
        base >= 0 &&
        extent >= 0 &&
        base <= textLength &&
        extent <= textLength) {
      _session.contentCtl.selection = TextSelection(
        baseOffset: base,
        extentOffset: extent,
      );
    }

    // 基线
    final baseline = data.baseline;
    final hasBaseline =
        baseline.initialTitle.isNotEmpty || baseline.initialContent.isNotEmpty;
    if (baselineFallback && !hasBaseline) {
      // v1：没有基线，按旧行为以快照内容作为初始内容
      _initialTitle = data.session.title;
      _initialContent = data.session.content;
      _updateHasChanges();
    } else {
      _initialTitle = baseline.initialTitle;
      _initialContent = baseline.initialContent;
      _initialPendingAids = Set.of(baseline.initialPendingAids);
      _lastSavedTitle = baseline.lastSavedTitle;
      _lastSavedContent = baseline.lastSavedContent;
      _lastSavedPendingAids = Set.of(baseline.lastSavedPendingAids);
      _hasUnsavedChanges = baseline.hasUnsavedChanges;
    }
  }

  void _restoreSnapshot(String snapshotId) {
    final historyProv = context.read<EditorHistoryProvider>();
    final snapshot = historyProv.getSnapshotById(snapshotId);
    if (snapshot == null) {
      showToast('快照不存在');
      return;
    }

    // 校验编辑器类型一致性，防止跨类型恢复导致 fid/tid/pid 错乱
    if (snapshot.editorType != widget.type.name) {
      if (!mounted) return;
      showToast(
        '无法恢复：快照类型为"${_typeLabel(snapshot.editorType)}"，'
        '当前为"$_pageTitle"',
      );
      return;
    }

    _saveManualSnapshot();
    _applyDraftData(
      snapshot.data,
      applySession: true,
      scrollAfterFrame: true,
      baselineFallback: true,
      legacyImages: snapshot.pageData.images,
    );

    _setState(() {});
    // 只刷新会话（formhash / 验证码），不重新拉图片/附件：媒体已从快照恢复
    _doFetchPage(preserveContent: true, fetchMedia: false, soft: true);
    showToast('已恢复快照');
    AppLogger.i('EDITOR', 'restored snapshot: $snapshotId');
  }
}

String _typeLabel(String type) {
  switch (type) {
    case 'post':
      return '发帖';
    case 'comment':
      return '评论';
    case 'reply':
      return '回复';
    case 'editPost':
      return '编辑帖子';
    case 'editReply':
      return '编辑评论';
    default:
      return type;
  }
}
