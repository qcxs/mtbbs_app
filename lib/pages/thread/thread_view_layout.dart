part of 'thread_view_page.dart';

/// 帖子浏览页 — 布局与区块构建。
///
/// 通过 `part of` 与 thread_view_page.dart 共享库内私有成员。
extension on _ThreadViewPageState {
  // ==================== 布局 ====================

  Widget _buildWideLayout() {
    final cs = Theme.of(context).colorScheme;
    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: ListView(
            // 与窄屏共用同一 controller：点标题"回顶部"在两种布局下都生效；
            // 两种布局互斥（只挂一个），不会同时 attach 同一 controller。
            controller: _scrollController,
            padding: const EdgeInsets.all(8),
            children: [
              if (_data!.title.isNotEmpty) _buildTitleSection(),
              if (_data!.mainPost != null) _buildMainPostSection(),
            ],
          ),
        ),
        Container(width: 1, color: cs.outlineVariant),
        Expanded(flex: 2, child: _buildCommentColumn()),
      ],
    );
    final issue = _parseIssue;
    if (issue == null) return body;
    return Column(
      children: [
        ParseHealthBanner(
          issue: issue,
          onDismiss: () => _setState(() => _parseIssue = null),
        ),
        Expanded(child: body),
      ],
    );
  }

  Widget _buildNarrowLayout() {
    final currentPosts = _commentPages[_currentPage];
    if ((currentPosts == null || currentPosts.isEmpty) &&
        _data!.mainPost == null &&
        !_pageLoading) {
      return const EmptyView(text: '暂无数据');
    }
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          if (_isCacheMode) SliverToBoxAdapter(child: _buildCacheBanner()),
          if (_parseIssue != null)
            SliverToBoxAdapter(
              child: ParseHealthBanner(
                issue: _parseIssue!,
                onDismiss: () => _setState(() => _parseIssue = null),
              ),
            ),
          if (_data!.title.isNotEmpty)
            SliverToBoxAdapter(child: _buildTitleSection()),
          if (_data!.mainPost != null) ...[
            SliverToBoxAdapter(child: _buildMainPostSection()),
            SliverToBoxAdapter(child: const Divider(height: 1)),
            // 评论区锚点 — 窄屏"滚动到评论区"的目标
            SliverToBoxAdapter(
              child: SizedBox(key: _commentAnchorKey, height: 1),
            ),
          ],
          SliverPersistentHeader(
            pinned: true,
            delegate: CommentHeaderDelegate(
              child: CommentSection.buildHeader(
                context: context,
                currentPage: _currentPage,
                totalPages: _totalPages,
                pageLoading: _pageLoading,
                onPrev: _canGoPrev ? _goPrevPage : null,
                onNext: _canGoNext ? _goNextPage : null,
                onPageTap: _showPagePicker,
                onRefresh: _isCacheMode ? null : _refreshCurrentPage,
                onTitleTap: _isCacheMode ? null : _showFloorJumpDialog,
              ),
            ),
          ),
          _buildCommentSliver(),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.of(context).padding.bottom + 60),
          ),
        ],
      ),
    );
  }

  // ==================== 跨站点提示 ====================

  /// 跨站点临时身份提示条 —— 明确"这是别的站点的只读视图"
  Widget _buildCrossSiteBanner() {
    final cs = Theme.of(context).colorScheme;
    final siteName = SessionRegistry.instance.siteNameForHost(_session.host);
    final who = _session.username.isNotEmpty ? _session.username : '游客';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: cs.surfaceContainerHigh,
      child: Row(
        children: [
          Icon(Icons.public, size: 14, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '正在以「$siteName」$who 身份只读浏览 · 发帖/评论请先切换站点',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: _switchToSessionSite,
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('立即切换站点', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  /// 把全局当前站点切换成这条跨站记录的来源站点，并在全局身份下重开本页
  Future<void> _switchToSessionSite() async {
    final index = SiteStore.instance.sites.indexWhere(
      (s) => s.host == _session.host,
    );
    if (index < 0) return;
    // 守卫可能把调用方页面一起 pop，provider 先取好
    final settings = context.read<SettingsProvider>();
    final auth = context.read<AuthProvider>();
    final decision = await ensureIdentitySwitchAllowed(
      context,
      action: '切换站点',
    );
    if (decision == IdentitySwitchDecision.cancel) return;
    final orchestrator = AppOrchestrator(settings: settings, auth: auth);
    final ok = await orchestrator.switchSite(index, force: true);
    if (!ok || !mounted) return;
    // 当前 location 仍带旧的 site= 参数（指向刚变成作用域会话的站点），
    // 换成不带 site= 的同一帖子，即用新当前站点 + 全局账号打开
    final page = _currentPage > 1 ? '?page=$_currentPage' : '';
    context.pushReplacement('/thread/${widget.tid}$page');
  }

  // ==================== 评论区 ====================

  /// 评论列表参数；null = 应展示空态/加载态（见 [_commentPlaceholder]）。
  CommentSectionData? _commentData() {
    final currentPosts = _commentPages[_currentPage];
    if (currentPosts == null || currentPosts.isEmpty) return null;
    return CommentSectionData(
      posts: currentPosts,
      postKeys: _postKeys,
      currentPage: _currentPage,
      tid: widget.tid,
      opUid: _data?.mainPost?.uid ?? '',
      globalDisableStyle: _globalDisableStyle,
      readOnly: _isCacheMode || _session.temporary,
      onReply: (post) => _replyToPost(post),
      onRecommend: _handleRecommend,
      onPopupAction: (action, post) {
        switch (action) {
          case PostCardAction.showBbcode:
            _showPostSource(post);
          case PostCardAction.editPost:
            _editPost(post);
          case PostCardAction.viewTime:
            _fetchPostDetailInfo(post);
          case PostCardAction.rate:
            _handleRate(post);
          case PostCardAction.saveImage:
            _showShareImage(post);
        }
      },
    );
  }

  /// 空态 / 加载态（与评论列表互斥）
  Widget _commentPlaceholder() {
    // 只读缓存：缺失页 = 未缓存，与「已缓存但无评论」区分
    if (_isCacheMode &&
        _cacheSnapshot?.commentPages.containsKey(_currentPage) != true) {
      return const SizedBox(
        height: 200,
        child: EmptyView(text: '该页未缓存'),
      );
    }
    if (_pageLoading) return CommentSection.loading();
    return CommentSection.empty();
  }

  /// 窄屏：评论区作为一段 sliver（懒加载，只构建可见楼层）
  Widget _buildCommentSliver() {
    final data = _commentData();
    return data == null
        ? SliverToBoxAdapter(child: _commentPlaceholder())
        : CommentSection.sliverList(data);
  }

  /// 宽屏：评论区自己的滚动列表（懒加载）
  Widget _buildCommentList() {
    final data = _commentData();
    return data == null
        ? _commentPlaceholder()
        : CommentSection.list(data, controller: _commentScrollController);
  }

  Widget _buildCommentColumn() {
    return Column(
      children: [
        CommentSection.buildHeader(
          context: context,
          currentPage: _currentPage,
          totalPages: _totalPages,
          pageLoading: _pageLoading,
          onPrev: _canGoPrev ? _goPrevPage : null,
          onNext: _canGoNext ? _goNextPage : null,
          onPageTap: _showPagePicker,
          onRefresh: _isCacheMode ? null : _refreshCurrentPage,
          onTitleTap: _isCacheMode ? null : _showFloorJumpDialog,
        ),
        const Divider(height: 1),
        Expanded(child: _buildCommentList()),
      ],
    );
  }

  // ==================== 主帖 ====================

  Widget _buildMainPostSection() {
    final post = _data!.mainPost!;
    return MainPostSection(
      post: post,
      isLoaded: _isCacheMode || _mainPostLoaded,
      isLiked: _liked,
      tid: widget.tid,
      globalDisableStyle: _globalDisableStyle,
      readOnly: _isCacheMode || _session.temporary,
      onTap: () => _setState(() => _mainPostLoaded = true),
      onRecommend: () => _handleRecommend(post),
      onPopupAction: (action) {
        switch (action) {
          case PostCardAction.showBbcode:
            _showPostSource(post);
          case PostCardAction.editPost:
            _editPost(post);
          case PostCardAction.viewTime:
            _fetchPostDetailInfo(post);
          case PostCardAction.rate:
            _handleRate(post);
          case PostCardAction.saveImage:
            _showShareImage(post);
        }
      },
    );
  }

  // ==================== 杂项组件 ====================

  // ==================== 迷你编辑器 ====================

  /// 底部内嵌迷你编辑器（评论 / 回复某评论，可收起读帖、可展开为完整版）
  Widget _buildMiniEditor() {
    return MiniEditorBar(
      contentCtl: _editorSession.contentCtl,
      toolbarContext: MiniToolbarContext.thread,
      hintText: _replyTargetPid != null ? '回复评论…' : '说点什么…',
      submitting: _editorSubmitting,
      autofocus: true,
      onSubmit: _submitMiniEditor,
      onImage: _showForumImageUpload,
      onMtImage: _showMtImage,
      onCollapse: _collapseEditor,
      onExpandToFull: _expandToFull,
      targetLabel: _replyTargetName != null ? '回复 ${_replyTargetName}' : null,
      onTapTarget: _replyTargetPid != null ? _showReplyTargetPreview : null,
      // 图片角标：已上传的图片数（有角标时该项强制显示，与完整编辑器一致）
      badges: {if (_images.list.isNotEmpty) 'image': _images.list.length},
      captchaField: _editorSession.captchaRequired
          ? CaptchaFields(session: _editorSession)
          : null,
    );
  }

  Widget _buildReplyBar() {
    final cs = Theme.of(context).colorScheme;
    if (_data == null) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.only(
        left: 12,
        right: 8,
        top: 6,
        bottom: MediaQuery.of(context).padding.bottom + 6,
      ),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: _favoriting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _favorited ? Icons.bookmark : Icons.bookmark_border,
                    size: 20,
                    color: _favorited ? cs.primary : cs.onSurfaceVariant,
                  ),
            tooltip: _favorited ? '已收藏' : '收藏帖子（可备注）',
            onPressed: _favoriting ? null : _handleFavorite,
          ),
          // 点赞（对帖子的操作，移到收藏旁）
          IconButton(
            icon: Icon(
              _liked ? Icons.thumb_up : Icons.thumb_up_outlined,
              size: 20,
              color: _liked ? cs.primary : cs.onSurfaceVariant,
            ),
            tooltip: _liked ? '已点赞' : '点赞',
            onPressed: () {
              final mainPost = _data?.mainPost;
              if (mainPost != null) _handleRecommend(mainPost);
            },
          ),
          // 评分（文字入口，移到收藏旁）
          if (_data?.mainPost != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _handleRate(_data!.mainPost!),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '评分',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Icon(Icons.reply_rounded, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: _navigateComment,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '说点什么...',
                  style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            icon: Icon(Icons.send_rounded, color: cs.onSurfaceVariant),
            onPressed: _navigateComment,
          ),
        ],
      ),
    );
  }

  Widget _buildTitleSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Text(
        _data!.title,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          height: 1.3,
        ),
      ),
    );
  }
}
