part of 'thread_view_page.dart';

/// 帖子浏览页 — 编辑器与发布结果回写（迷你编辑器 / 全屏编辑器共用）。
extension on _ThreadViewPageState {
  /// 打开编辑器并处理发布结果
  ///
  /// 只有发布成功才动作——用户返回/放弃时 pop 为 null，什么都不做。
  /// - 编辑类：用已知 pid 取回内容，原地覆盖那一楼
  /// - 回复/评论：取回新楼追加到当前评论页末尾（对齐网页追加行为，不整页刷新），
  ///   并检查是否需要重新取一次主帖
  /// - 审核中：不追加（与网页一致，只由编辑器提示）
  Future<bool> _openEditor(String path, {String? editingPid}) async {
    if (_guardReadOnly()) return false;
    final r = await context.push<Map<String, dynamic>>(path);
    if (!mounted || r == null || r['success'] != true) return false;
    final result = r['result'] as SubmitResult?;
    if (result == null) return false;

    if (editingPid != null && editingPid.isNotEmpty) {
      await _replacePost(editingPid);
      return true;
    }
    if (result.needsApproval || result.pid.isEmpty) return true;
    // 主帖含"回复可见"占位时，本次回复的目的就是解锁隐藏内容，
    // 此时不滚动定位到刚发出的回复，把视野留给即将解锁的主帖
    final unlocking = _mainPostHasLockedContent();
    await _appendPost(result.pid, scroll: !unlocking);
    await _reloadMainPostIfLocked();
    return true;
  }

  /// 后台编辑器（从胶囊恢复）提交成功：`push` 的接收方已不存在，改用广播回写。
  void _onEditorSubmitted(AppEvent event) {
    if (!mounted || _isCacheMode) return;
    final e = event as EditorSubmittedEvent;
    if (e.tid != widget.tid) return;
    if (e.pid.isEmpty) return;
    if (e.editorType == EditorType.editPost ||
        e.editorType == EditorType.editReply) {
      unawaited(_replacePost(e.pid));
      return;
    }
    if (e.editorType != EditorType.comment &&
        e.editorType != EditorType.reply) {
      return;
    }
    if (e.needsApproval) return;
    unawaited(_appendPost(e.pid, scroll: false));
    unawaited(_reloadMainPostIfLocked());
  }

  // ==================== 迷你编辑器 ====================

  /// 展开迷你编辑器，目标 = 评论帖子
  Future<void> _startComment() async {
    if (_data == null) return;
    if (_guardReadOnly()) return;
    if (!context.read<AuthProvider>().isLoggedIn) {
      showToast('请先登录');
      return;
    }
    _editorSession.switchTarget(EditorType.comment);
    _setState(() {
      _editorExpanded = true;
      _replyTargetName = null;
      _replyTargetPid = null;
    });
    await _ensureEditorPageData(force: true);
  }

  /// 展开迷你编辑器，目标 = 回复某条评论
  Future<void> _startReply(PostItem post) async {
    if (_guardReadOnly()) return;
    if (!context.read<AuthProvider>().isLoggedIn) {
      showToast('请先登录');
      return;
    }
    _editorSession.switchTarget(
      EditorType.reply,
      tid: widget.tid,
      pid: post.pid,
    );
    _setState(() {
      _editorExpanded = true;
      _replyTargetName = post.username;
      _replyTargetPid = post.pid;
    });
    if (!await _ensureEditorPageData(force: true)) return;
    // 预取被回复评论，供"点击目标芯片 → 弹窗预览"
    final quoted = await _editorSession.fetchQuotedPost();
    if (mounted && quoted != null) {
      _editorSession.quotedPost = quoted;
      _setState(() {});
    }
  }

  /// 点击"回复 xxx"芯片：弹窗预览被回复的评论内容
  Future<void> _showReplyTargetPreview() async {
    var quoted = _editorSession.quotedPost;
    if (quoted == null && _replyTargetPid != null) {
      quoted = await _editorSession.fetchQuotedPost();
      if (quoted != null) _editorSession.quotedPost = quoted;
    }
    if (!mounted) return;
    final bbcode = quoted?['bbcode']?.toString() ?? '';
    final author = quoted?['username']?.toString() ?? _replyTargetName ?? '';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 480),
        title: Row(
          children: [
            Expanded(
              child: Text(
                '回复 $author',
                style: const TextStyle(fontSize: 15),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => Navigator.of(ctx).pop(),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: bbcode.trim().isEmpty
              ? const Text('（无内容）')
              : PostHtmlWidget(bbcode: bbcode),
        ),
      ),
    );
  }

  /// 收起迷你编辑器（= 关闭）；若处于"回复评论"，同时重置回"评论帖子"，
  /// 避免下次展开时目标不明（回复评论还是回复帖子）。
  void _collapseEditor() {
    _editorSession.switchTarget(EditorType.comment);
    _setState(() {
      _replyTargetName = null;
      _replyTargetPid = null;
      _editorExpanded = false;
    });
  }

  /// 抓取当前目标所需的页面数据（formhash / 引用信息）。
  ///
  /// 失败时**立即收起迷你编辑器**：页面数据取不到（如帖子已超出编辑/回复时间、
  /// 版块关闭、无权限）时，编辑器发不出去，却会一直占着底部挡住正文，
  /// 用户还得再手动点一次「收起」。正文草稿保留在控制器里，下次展开仍在。
  Future<bool> _ensureEditorPageData({bool force = false}) async {
    if (!force && _editorSession.pageData.formhash.isNotEmpty) return true;
    await EmojiService().load();
    final result = await _editorSession.fetchPage();
    if (!mounted) return false;
    _editorSession.pageData = result;
    _setState(() {});
    if (!result.success) {
      showToast(result.error ?? '页面数据加载失败');
      _collapseEditor();
      return false;
    }
    // 同步图片列表与映射（供预览替换 [attachimg] 与工具栏角标）
    _images.setFromPageImages(result.images);
    _images.refresh();
    if (result.captchaRequired) {
      _editorSession.loadCaptcha();
    }
    return true;
  }

  /// 提交迷你编辑器内容（评论 / 回复某评论）
  Future<void> _submitMiniEditor() async {
    final content = _editorSession.contentCtl.text.trim();
    if (content.isEmpty) {
      showToast('请输入内容');
      return;
    }
    if (!context.read<AuthProvider>().isLoggedIn) {
      showToast('请先登录');
      return;
    }
    if (_editorSession.pageData.formhash.isEmpty) {
      showToast('页面数据未加载，请稍候');
      return;
    }
    if (_editorSession.seccodeRequired &&
        _editorSession.seccodeCtl.text.trim().isEmpty) {
      showToast('请输入验证码');
      return;
    }
    if (_editorSession.secqaaRequired &&
        _editorSession.secqaaCtl.text.trim().isEmpty) {
      showToast('请输入验证问答答案');
      return;
    }
    _setState(() => _editorSubmitting = true);
    try {
      final result = await _editorSession.submit('', content);
      if (!mounted) return;
      _setState(() => _editorSubmitting = false);
      if (!result.success) {
        // 验证码 / 验证问答可当场重试：不收起编辑器，清空输入并换一张
        if (result.message.contains('验证码') ||
            result.message.contains('验证问答')) {
          _editorSession.resetCaptcha();
          showToast(
            result.message.isNotEmpty ? result.message : '验证码错误，请重试',
          );
          return;
        }
        showToast(result.message.isNotEmpty ? result.message : '提交失败');
        // 服务端拒绝（超出编辑/回复时间、无权限、版块已关闭等）时收起编辑器：
        // 错误提示不会被展开的编辑框挡住，也让用户立刻回到正常读帖态。
        // 草稿仍保留在 contentCtl，重新展开可继续处理可修复的错误。
        _collapseEditor();
        return;
      }
      _editorSession.contentCtl.clear();
      // 连同图片/待绑定附件一起清空：控制器在本页复用，不清会把上一次回复的
      // `attachnew` 附件带到下一次回复（见 ForumImageController.reset）
      _images.reset();
      showToast(result.message.isNotEmpty ? result.message : '提交成功');
      // 成功后自动收起（同时重置回复目标，恢复浏览态）
      _collapseEditor();
      if (result.needsApproval || result.pid.isEmpty) return;
      final unlocking = _mainPostHasLockedContent();
      await _appendPost(result.pid, scroll: !unlocking);
      await _reloadMainPostIfLocked();
    } catch (e) {
      if (!mounted) return;
      _setState(() => _editorSubmitting = false);
      showToast('网络错误: $e');
      // 与业务失败一致：收起编辑器，避免一直占着底部；草稿保留
      _collapseEditor();
    }
  }

  /// 迷你编辑器图片：打开"图片管理"抽屉（与完整编辑器一致）
  void _showForumImageUpload() {
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) {
      showToast('请先登录');
      return;
    }
    showForumImageDrawer(context, controller: _images);
  }

  /// 迷你编辑器图片：插入 MT 图床外链（论坛附件上传走「完整版」）
  void _showMtImage() {
    showMtImageSheet(
      context,
      hosting: _mtImageHosting,
      onInsert: (bbcode) =>
          _editorSession.contentCtl.wrapInline('', '', ' $bbcode '),
    );
  }

  /// 展开为完整版编辑器：先写快照保底，再内存交接草稿
  Future<void> _expandToFull() async {
    try {
      final history = context.read<EditorHistoryProvider>();
      await history.addManualSnapshot(
        _editorSession.buildSnapshot(isManual: true),
      );
    } catch (e) {
      AppLogger.w('PAGE', 'expandToFull snapshot failed: $e');
    }
    EditorDraftHandoff.put(
      type: _editorSession.editorType,
      tid: _editorSession.tid,
      pid: _editorSession.pid,
      content: _editorSession.contentCtl.text,
    );
    if (!mounted) return;
    final type = _editorSession.editorType == EditorType.reply
        ? 'reply'
        : 'comment';
    final pidQ = _editorSession.pid.isNotEmpty
        ? '&pid=${_editorSession.pid}'
        : '';
    final ok = await _openEditor('/editor?type=$type&tid=${widget.tid}$pidQ');
    if (!mounted) return;
    if (ok) {
      _editorSession.contentCtl.clear();
      // 完整版已发布成功：清掉迷你编辑器侧的图片/待绑定附件，避免带到下一次回复
      _images.reset();
    }
    _collapseEditor();
  }

  /// 主帖正文是否含"回复可见"占位（未回复时的 🔒 提示）
  bool _mainPostHasLockedContent() =>
      _lockedAppdataRe.hasMatch(_data?.mainPost?.bbcode ?? '');

  /// 回复成功后重取主帖以解锁"回复可见"内容
  ///
  /// 隐藏内容是**服务端按当前用户是否已回复**渲染的：未回复时主帖正文里只有
  /// `[appdata] locked` 占位（🔒 请回复可见），回复成功后才会换成真正的正文。
  /// 所以回复后只追加评论是不够的——主帖还是旧的那份，用户依然看到 🔒 提示。
  ///
  /// 只在主帖确实存在 locked 占位时才重取，普通帖子回复不产生额外请求。
  Future<void> _reloadMainPostIfLocked() async {
    if (!_mainPostHasLockedContent()) return;

    final ok = await _reloadMainPost();
    if (!mounted || !ok) return;
    // 重取后占位确实消失了才算解锁成功——隐藏内容还可能带积分门槛，
    // 只回复并没有放开，那就别报喜（用户看到的仍是 🔒 提示）
    if (!_lockedAppdataRe.hasMatch(_data?.mainPost?.bbcode ?? '')) {
      showToast('隐藏内容已解锁');
    }
  }

  /// 取回单个楼层（网页追加回复时请求的 viewpid 接口）
  Future<PostItem?> _fetchPost(String pid) async {
    try {
      await EmojiService().load();
      final raw = await viewpid_api.getPostByPid(
        _dio,
        tid: widget.tid,
        viewpid: pid,
      );
      if (raw['success'] != true || raw['post'] == null) return null;
      final map = Map<String, dynamic>.from(raw['post'] as Map);
      map['floor'] = _resolveFloor(map);
      return PostItem.fromMap(map);
    } catch (e) {
      AppLogger.w('PAGE', 'fetch post $pid error: $e');
      return null;
    }
  }

  /// 楼层号兜底
  ///
  /// 解析层已从 postnum 标签取到楼层（数字 `16#` 或中文名 沙发/椅子…），
  /// 这里只在取不到时顺延末楼。
  int _resolveFloor(Map<String, dynamic> post) {
    final floor = (post['floor'] as int?) ?? 0;
    if (floor > 0) return floor;
    final posts = _commentPages[_currentPage];
    if (posts != null && posts.isNotEmpty) return posts.last.floor + 1;
    return 0;
  }

  /// 把新楼追加到当前评论页末尾（按 pid 去重）；[scroll] 为 true 时滚动过去
  Future<void> _appendPost(String pid, {bool scroll = true}) async {
    final post = await _fetchPost(pid);
    if (post == null || !mounted) return;
    final posts = _commentPages[_currentPage] ??= <PostItem>[];
    if (posts.any((p) => p.pid == post.pid)) return;
    _setState(() => posts.add(post));
    if (scroll) _scrollToPost(post.pid);
  }

  /// 用取回的内容原地覆盖指定楼层（编辑成功后使用）
  Future<void> _replacePost(String pid) async {
    // 楼主帖不在评论列表里，单独刷新主帖区
    if (_data?.mainPost?.pid == pid) {
      await _reloadMainPost();
      return;
    }
    final post = await _fetchPost(pid);
    if (post == null || !mounted) return;
    final posts = _commentPages[_currentPage];
    if (posts == null) return;
    final index = posts.indexWhere((p) => p.pid == post.pid);
    if (index < 0) return;
    _setState(() => posts[index] = post);
  }

  /// 重新加载第 1 页以刷新主帖（不动已加载的评论页）
  ///
  /// 返回是否成功（调用方据此决定要不要给用户反馈）。
  Future<bool> _reloadMainPost() async {
    try {
      await EmojiService().load();
      final raw = await detail_api.getThreadDetail(
        _dio,
        tid: widget.tid,
        page: 1,
        authorid: widget.authorid,
      );
      if (raw['success'] != true || !mounted) return false;
      final data = ThreadViewData.fromMap(raw, widget.tid);
      if (!mounted) return false;
      _setState(() {
        _data = data;
        _totalPages = data.totalPages;
        _liked = data.mainPost?.isLiked ?? false;
      });
      _writeAutoCache(data);
      return true;
    } catch (e) {
      AppLogger.w('PAGE', 'reload main post error: $e');
      return false;
    }
  }
}
