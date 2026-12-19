part of 'thread_view_page.dart';

/// 帖子页 — 顶栏动作条。
///
/// 从宿主 `build` 里搬出来（原 `actions` 列表 ~110 行），只为控制单文件行数
/// （docs/02「大文件拆分」）；布局判定仍在宿主算好、以参数传入，行为不变。
extension on _ThreadViewPageState {
  List<Widget> _buildAppBarActions({
    required bool isWide,
    required bool wideVertical,
    required bool isVertical,
    required bool inReadLater,
    required int? tidNum,
  }) {
    final cs = Theme.of(context).colorScheme;
    return [
      if (!_isCacheMode && isVertical && _data != null && _commentPages.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.forum_outlined, size: 20),
          tooltip: '滚动到评论区',
          onPressed: _scrollToComments,
        ),
      // 宽屏布局方向切换：左右（主帖 | 评论）↔ 上下（主帖 / 评论）
      // 仅本页临时生效，不改设置项
      if (isWide)
        IconButton(
          icon: Icon(
            wideVertical ? Icons.swap_horiz : Icons.swap_vert,
            size: 20,
          ),
          tooltip: wideVertical ? '切换为左右布局' : '切换为上下布局',
          onPressed: () => _toggleWideLayout(wideVertical),
        ),
      // 全局禁用样式 toggle（刷新按钮左侧）。
      // 激活态用 primary（切换生效），不用 error（非错误语义）
      IconButton(
        icon: Text(
          _globalDisableStyle ? 'T̶' : 'T',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _globalDisableStyle ? cs.primary : cs.onSurfaceVariant,
          ),
        ),
        tooltip: _globalDisableStyle ? '恢复样式渲染（全局）' : '全局禁用样式',
        onPressed: () =>
            _setState(() => _globalDisableStyle = !_globalDisableStyle),
      ),
      PageActions(
        url: _threadUrl,
        group: ContentPageGroup.thread,
        onRefresh: _isCacheMode ? _loadCacheInitial : () => _loadInitial(),
        loading: _loading,
        copyLabel: '复制帖子链接',
        actions: [
          if (_isCacheMode) ...[
            ActionSpec(
              id: 'switch_version',
              label: '切换版本',
              icon: Icons.layers_outlined,
              onTap: (_) => _switchCachedVersion(),
            ),
            ActionSpec(
              id: 'reload_latest',
              label: '重新加载最新',
              icon: Icons.refresh_rounded,
              onTap: (_) => _reloadLatestFromCache(),
            ),
          ] else ...[
            ActionSpec(
              id: 'read_later',
              label: '稍后再看',
              icon: Icons.bookmark_add_outlined,
              labelBuilder: (_) => inReadLater ? '移出稍后再看' : '稍后再看',
              iconBuilder: (_) => inReadLater
                  ? Icons.bookmark_added_outlined
                  : Icons.bookmark_add_outlined,
              enabled: (_) => _data != null,
              onTap: (_) => _toggleReadLater(),
            ),
            ActionSpec(
              id: 'view_cache',
              label: '查看历史缓存',
              icon: Icons.history,
              onTap: (_) => _handleViewCached(),
            ),
            ActionSpec(
              id: 'save_offline',
              label: '保存离线副本',
              icon: Icons.download_outlined,
              enabled: (_) => _data?.mainPost != null,
              onTap: (_) => _handleSaveOffline(),
            ),
            ActionSpec(
              id: 'codec_tool',
              label: '编解码工具',
              icon: Icons.code,
              onTap: (ctx) => ctx.push('/tools/codec'),
            ),
            if (tidNum != null) ...[
              ActionSpec(
                id: 'prev_thread',
                label: '上一篇',
                icon: Icons.chevron_left,
                enabled: (_) => tidNum > 1,
                onTap: (_) {
                  if (tidNum > 1) {
                    GoRouter.of(context).replace('/thread/${tidNum - 1}');
                  }
                },
              ),
              ActionSpec(
                id: 'next_thread',
                label: '下一篇',
                icon: Icons.chevron_right,
                onTap: (_) =>
                    GoRouter.of(context).replace('/thread/${tidNum + 1}'),
              ),
            ],
          ],
        ],
      ),
    ];
  }
}
