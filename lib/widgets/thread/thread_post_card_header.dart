part of 'thread_post_card.dart';

/// 帖子卡片 — 作者头部、关注胶囊与底部文字操作。
///
/// 从宿主搬出来控制单文件行数（docs/02「大文件拆分」）。扩展里不能直接调用
/// `State.setState`，改状态一律走宿主的 `_setState`（自带 `mounted` 判断）。
extension on _ThreadPostCardState {
  Widget _buildHeader(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        UserAvatar(
          uid: widget.post.uid,
          nickname: widget.post.username,
          radius: 18,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // 昵称 + 标签：用 Wrap 允许换行，避免标签多（楼主/置顶回复…）时横向溢出
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          widget.post.username,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        if (widget.post.usergroup.isNotEmpty)
                          _badge(
                            widget.post.usergroup,
                            levelColor,
                            levelColor.withValues(alpha: 0.12),
                          ),
                        // 楼主标志：主帖本身（isOp）或评论作者与楼主 uid 相同
                        if (widget.post.isOp ||
                            (widget.post.uid.isNotEmpty &&
                                widget.post.uid == widget.opUid))
                          _badge('楼主', cs.onPrimary, cs.primary),
                        // 置顶回复（管理员置顶的评论）
                        if (widget.post.isStickReply)
                          _badge(
                            '置顶回复',
                            stickTopColor,
                            stickTopColor.withValues(alpha: 0.12),
                          ),
                        // 楼主关注入口（仅主帖、非本人、可写场景）
                        if (_showFollowChip) _buildFollowChip(context),
                        // 本地资料库的关系徽章（好友 / 关注 / 粉丝）：只读本机、不发请求。
                        // 楼主已有「关注」胶囊时跳过「关注」，避免同一信息两个控件；
                        // 只读场景（离线缓存 / 跨站临时会话）不画。
                        if (!widget.readOnly)
                          SocialRelationChips(
                            uid: widget.post.uid,
                            viewerUid: widget.currentUid,
                            host: SiteStore.instance.host,
                            showFollowing: !_showFollowChip,
                          ),
                      ],
                    ),
                  ),
                  // 主题印章（如「精华」）：右侧盖章式渲染，比普通标签更突出
                  if (widget.post.stamp.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    digestColor.toStamp(widget.post.stamp, fontSize: 13),
                  ],
                ],
              ),
              if (widget.post.postTime.isNotEmpty)
                Text(
                  widget.post.postTime,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              if (widget.post.ipLocation.isNotEmpty)
                Text(
                  widget.post.ipLocation,
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (!widget.post.isOp && widget.post.floor > 0)
          GestureDetector(
            onTap: () async {
              final url = postUrl(
                SiteStore.instance.baseUrl,
                widget.tid,
                widget.post.pid,
              );
              await copyWithToast(
                url,
                successText:
                    '复制楼层成功：tid：${widget.tid}，pid：${widget.post.pid}',
                duration: const Duration(seconds: 2),
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(2),
              ),
              child: Text(
                widget.post.floorText,
                style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
              ),
            ),
          ),
        // 单帖样式禁用 toggle
        IconButton(
          icon: Text(
            _disableStyle ? 'T̶' : 'T',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _disableStyle ? cs.error : cs.onSurfaceVariant,
            ),
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          tooltip: _disableStyle ? '恢复样式渲染' : '禁用样式渲染',
          onPressed: () => _setState(() => _disableStyle = !_disableStyle),
        ),
        const SizedBox(width: 2),
        // 编辑按钮（仅自己可见）
        if (!widget.readOnly &&
            widget.post.pid.isNotEmpty &&
            widget.post.uid == widget.currentUid &&
            widget.post.uid.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: IconButton(
              icon: Icon(
                Icons.edit_outlined,
                size: 16,
                color: cs.onSurfaceVariant,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: '编辑',
              onPressed: () =>
                  widget.onPopupAction?.call(PostCardAction.editPost),
            ),
          ),
        // 更多操作（只读模式隐藏）
        if (!widget.readOnly)
          PopupMenuButton<PostCardAction>(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(Icons.more_horiz, size: 16, color: cs.onSurfaceVariant),
            onSelected: (action) => widget.onPopupAction?.call(action),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: PostCardAction.showBbcode,
                child: Text('借鉴一下', style: TextStyle(fontSize: 13)),
              ),
              if (widget.post.postTime.length < 15)
                PopupMenuItem(
                  value: PostCardAction.viewTime,
                  enabled: widget.post.pid.isNotEmpty,
                  child: const Text('查看时间', style: TextStyle(fontSize: 13)),
                ),
              if (AppCapabilities.isAvailable(AppCapability.saveImage))
                const PopupMenuItem(
                  value: PostCardAction.saveImage,
                  child: Text('生成图片', style: TextStyle(fontSize: 13)),
                ),
            ],
          ),
      ],
    );
  }

  /// 是否展示楼主关注入口：仅主帖、已登录、非本人、非只读（离线/跨站点临时会话）
  bool get _showFollowChip =>
      widget.post.isOp &&
      !widget.readOnly &&
      widget.isLoggedIn &&
      widget.post.uid.isNotEmpty &&
      widget.post.uid != widget.currentUid &&
      widget.post.followUrl.isNotEmpty;

  bool get _followedNow =>
      _followedOverride ?? parseFollowHref(widget.post.followUrl).followed;

  /// 作者关注小胶囊：「关注」/「已关注」，操作成功后本地即时切换
  Widget _buildFollowChip(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final followed = _followedNow;
    final fg = followed ? cs.onSurfaceVariant : cs.primary;
    return GestureDetector(
      onTap: _followBusy ? null : _toggleFollowAuthor,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: followed
              ? cs.surfaceContainerHigh
              : cs.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: followed
                ? cs.outlineVariant.withValues(alpha: 0.6)
                : cs.primary.withValues(alpha: 0.35),
            width: 0.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(followed ? Icons.check : Icons.add, size: 10, color: fg),
            const SizedBox(width: 2),
            Text(
              _followBusy ? '处理中' : (followed ? '已关注' : '关注'),
              style: TextStyle(fontSize: 10, color: fg),
            ),
          ],
        ),
      ),
    );
  }

  /// 关注 / 取消关注楼主（取消需二次确认）
  Future<void> _toggleFollowAuthor() async {
    if (_followBusy) return;
    if (!widget.isLoggedIn) {
      showToast('请先登录');
      return;
    }
    final followed = _followedNow;
    if (followed) {
      final ok = await showConfirmDialog(
        context,
        title: '取消关注',
        message: '确定不再关注 ${widget.post.username} 吗？',
        confirmText: '取消关注',
        danger: true,
      );
      if (ok != true) return;
      if (!mounted) return;
    }

    _setState(() => _followBusy = true);
    final dio = SiteScope.read(context).dio;
    try {
      final result = followed
          ? await follow_api.unfollowUser(dio, uid: widget.post.uid)
          : await follow_api.followUser(
              dio,
              uid: widget.post.uid,
              formhash: parseFollowHref(widget.post.followUrl).formhash,
            );
      if (!mounted) return;
      final success = result['success'] == true;
      // 取关是权威动作：同步撤销本地资料库里的「关注」关系，避免徽章过期
      if (success && followed) {
        SocialLibraryService.instance.removeUserEdge(
          host: SiteStore.instance.host,
          viewerUid: widget.currentUid,
          type: SocialListType.following,
          target: widget.post.uid,
        );
      }
      _setState(() {
        _followBusy = false;
        if (success) _followedOverride = !followed;
      });
      showToast(
        success
            ? (followed ? '已取消关注' : '已关注')
            : (result['message']?.toString() ?? '操作失败'),
      );
    } catch (e) {
      if (!mounted) return;
      _setState(() => _followBusy = false);
      showToast('操作失败：$e');
    }
  }

  Widget _badge(String text, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(text, style: TextStyle(fontSize: 10, color: textColor)),
    );
  }

  /// 底部文字操作按钮（评分/回复等）
  ///
  /// 点赞/评分等对帖子的操作统一放到页面底部回复栏（收藏旁），
  /// 卡片底部只保留"评分"与"回复"两个文字入口。
  Widget _textAction(ColorScheme cs, String label, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
      ),
    );
  }
}
