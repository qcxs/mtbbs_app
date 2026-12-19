part of 'editor_library_panel.dart';

/// 资料库面板 — 构建相关 UI 方法。
extension on _EditorLibraryPanelState {
  /// 面板本体：TabBar + 内容区（外层是 [AppSheetScaffold]，不再建 Scaffold）
  Widget _buildPanel() {
    return DefaultTabController(
      length: _LibTab.values.length,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelPadding: const EdgeInsets.symmetric(horizontal: 12),
            tabs: [
              for (final tab in _LibTab.values) Tab(text: tab.label),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                for (final tab in _LibTab.values) _buildTab(tab),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTab(_LibTab tab) {
    // 历史 tab：本机浏览记录（不需要登录）
    if (tab == _LibTab.history) return _buildHistoryTab();
    if (!_loggedIn) {
      return const EmptyView(
        icon: Icons.lock_outline,
        text: '请先登录：本地资料库只保存当前账号自己的列表',
      );
    }
    if (tab == _LibTab.search) return _buildSearchTab();
    if (_loading) return const LoadingView();

    final hits = _hits[tab] ?? const <SocialSearchHit>[];
    if (hits.isEmpty) {
      return const EmptyView(icon: Icons.inbox_outlined, text: _kEmptyHint);
    }
    // 帖子 tab：按「我的帖子 / 最近回复」分区，只显示有内容的区
    if (tab == _LibTab.threads) return _buildThreadSections(hits);
    return _buildHitList(hits, showSource: false);
  }

  // ==================== 历史（浏览记录） ====================

  Widget _buildHistoryTab() {
    final history = context.watch<HistoryProvider>();
    final all = history
        .getAll()
        .where((r) => r.type == 'thread' || r.type == 'user')
        .toList();
    final records = switch (_historyFilter) {
      1 => all.where((r) => r.type == 'thread').toList(),
      2 => all.where((r) => r.type == 'user').toList(),
      _ => all,
    };

    return Column(
      children: [
        _historyFilterBar(all),
        Expanded(
          child: records.isEmpty
              ? const EmptyView(icon: Icons.history, text: '暂无浏览记录')
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: records.length + 1,
                  itemBuilder: (_, index) => index == 0
                      ? _insertHint()
                      : _historyTile(records[index - 1]),
                ),
        ),
      ],
    );
  }

  /// 轻量筛选（不嵌套 TabBar）：全部 / 帖子 / 用户
  Widget _historyFilterBar(List<BrowseRecord> all) {
    final cs = Theme.of(context).colorScheme;
    final labels = ['全部', '帖子', '用户'];
    final counts = [
      all.length,
      all.where((r) => r.type == 'thread').length,
      all.where((r) => r.type == 'user').length,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text('${labels[i]} (${counts[i]})'),
                labelStyle: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                ),
                selected: _historyFilter == i,
                onSelected: (_) => _setState(() => _historyFilter = i),
              ),
            ),
        ],
      ),
    );
  }

  Widget _historyTile(BrowseRecord record) {
    final cs = Theme.of(context).colorScheme;
    final isThread = record.type == 'thread';
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: cs.surfaceContainerHighest,
        child: Icon(
          isThread ? Icons.article_outlined : Icons.person_outline,
          size: 16,
          color: cs.onSurfaceVariant,
        ),
      ),
      title: Text(
        _historyTitle(record),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13),
      ),
      subtitle: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(2),
            ),
            child: Text(
              isThread ? '帖子' : '用户',
              style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            formatRelativeTime(record.timestamp),
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ],
      ),
      onTap: () => _insertHistory(record),
    );
  }

  // ==================== 搜索 ====================

  Widget _buildSearchTab() {
    return Column(
      children: [
        FilterSearchField(
          controller: _searchController,
          query: _query,
          onChanged: _onQueryChanged,
          hint: '搜索关注 / 收藏 / 帖子…',
        ),
        Expanded(
          child: _searching
              ? const LoadingView()
              : _searchHits.isEmpty
              ? EmptyView(
                  icon: Icons.search_off,
                  text: _query.isEmpty
                      ? '输入关键字搜索关注 / 粉丝 / 好友 / 收藏 / 帖子'
                      : '未找到匹配结果',
                )
              : _buildHitList(_searchHits, showSource: true),
        ),
      ],
    );
  }

  // ==================== 列表 ====================

  /// 帖子 tab 的分区列表
  Widget _buildThreadSections(List<SocialSearchHit> hits) {
    final mine = hits
        .where((h) => h.lists.contains(SocialListType.myThread))
        .toList();
    final replies = hits
        .where((h) => h.lists.contains(SocialListType.myReply))
        .toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _insertHint(),
        if (mine.isNotEmpty) ...[
          _sectionHeader('我的帖子', mine.length),
          for (final hit in mine) _hitTile(hit, showSource: false),
        ],
        if (replies.isNotEmpty) ...[
          _sectionHeader('最近回复', replies.length),
          for (final hit in replies) _hitTile(hit, showSource: false),
        ],
      ],
    );
  }

  Widget _buildHitList(
    List<SocialSearchHit> hits, {
    required bool showSource,
  }) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: hits.length + 1,
      itemBuilder: (_, index) => index == 0
          ? _insertHint()
          : _hitTile(hits[index - 1], showSource: showSource),
    );
  }

  Widget _insertHint() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: Text(
        '点按条目插入到编辑器光标处',
        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
      ),
    );
  }

  Widget _sectionHeader(String title, int count) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
      child: Text(
        '$title（$count）',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _hitTile(SocialSearchHit hit, {required bool showSource}) {
    if (hit.kind == SocialHitKind.user) {
      return ListTile(
        dense: true,
        leading: UserAvatar(
          uid: hit.id,
          nickname: hit.title,
          radius: 16,
          // 头像本身不跳个人空间：整行点击是"插入 @用户名"
          tapAction: AvatarTapAction.none,
        ),
        title: Text(
          hit.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: hit.subtitle.isEmpty
            ? null
            : Text(
                hit.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: showSource ? _sourceLabel(hit) : null,
        onTap: () => _insertHit(hit),
      );
    }

    final subtitle = [
      if (hit.subtitle.isNotEmpty) hit.subtitle,
      if (hit.time.isNotEmpty) hit.time,
    ].join(' · ');
    return ListTile(
      dense: true,
      leading: Icon(
        hit.kind == SocialHitKind.favorite
            ? Icons.bookmark_outline
            : Icons.article_outlined,
        size: 20,
      ),
      title: Text(hit.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: showSource ? _sourceLabel(hit) : null,
      onTap: () => _insertHit(hit),
    );
  }

  /// 搜索 tab 的来源标注（如「关注 / 粉丝」「收藏」「我的帖子」）
  Widget _sourceLabel(SocialSearchHit hit) {
    final cs = Theme.of(context).colorScheme;
    final text = hit.listLabel;
    if (text.isEmpty) return const SizedBox.shrink();
    return Text(
      text,
      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
    );
  }
}
