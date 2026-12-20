import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/utils/db/social_database.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/services/social_library_service.dart';
import 'package:mtbbs/services/social_sync_service.dart';
import 'package:mtbbs/widgets/common/filter_search_field.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';
import 'package:provider/provider.dart';

/// 本地资料库：关注 / 粉丝 / 好友 / 收藏的本地搜索与后台补全。
///
/// 后台补全**默认开启**（可关闭）；开启后只在用户安静时逐页抓取自己的列表，
/// 库为空时节奏积极，有数据后放慢，抓完即停（只定期刷新第 1 页）。
class SocialLibraryPage extends StatefulWidget {
  const SocialLibraryPage({super.key, this.initialQuery = ''});

  /// 从搜索页等入口带入的关键词：自动填进搜索框并立即搜一次
  /// （路由 `/social?q=关键词`，见 `config/router.dart`）
  final String initialQuery;

  @override
  State<SocialLibraryPage> createState() => _SocialLibraryPageState();
}

class _SocialLibraryPageState extends State<SocialLibraryPage> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  Set<SocialListType> _types = {};
  List<SocialSearchHit> _hits = const [];
  bool _searching = false;
  SocialLibraryStats _stats = const SocialLibraryStats();
  bool _loadingStats = true;

  @override
  void initState() {
    super.initState();
    // 带入的关键词先落到 state 再首次搜索：不要等 onChanged 的防抖
    final initial = widget.initialQuery.trim();
    if (initial.isNotEmpty) {
      _searchController.text = initial;
      _query = initial;
    }
    _reloadStats();
    SocialSyncService.instance.progress.addListener(_onProgress);
    // 直接读本地库，不发请求
    unawaited(_runSearch());
  }

  @override
  void dispose() {
    SocialSyncService.instance.progress.removeListener(_onProgress);
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onProgress() {
    // 每页抓完刷新一次统计（进度回到空闲即视为一轮结束）
    if (!SocialSyncService.instance.progress.value.active) _reloadStats();
  }

  Future<void> _reloadStats() async {
    final host = SiteStore.instance.host;
    final uid = context.read<AuthProvider>().uid;
    final stats = await SocialLibraryService.instance.stats(
      host: host,
      viewerUid: uid,
    );
    if (!mounted) return;
    setState(() {
      _stats = stats;
      _loadingStats = false;
    });
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() => _query = value);
      _runSearch();
    });
  }

  Future<void> _runSearch() async {
    if (!mounted) return;
    setState(() => _searching = true);
    final hits = await SocialLibraryService.instance.search(
      host: SiteStore.instance.host,
      viewerUid: context.read<AuthProvider>().uid,
      query: _query,
      types: _types,
    );
    if (!mounted) return;
    setState(() {
      _hits = hits;
      _searching = false;
    });
  }

  Future<void> _toggleSync(bool enabled) async {
    final settings = context.read<SettingsProvider>();
    await settings.setSocialSyncEnabled(enabled);
    if (enabled) {
      SocialSyncService.instance.wake();
      await _reloadStats();
    }
  }

  Future<void> _syncNow() async {
    if (!_canManualSync()) return;
    await SocialSyncService.instance.retryNow();
    SocialSyncService.instance.wake();
    if (mounted) showToast('已开始同步');
  }

  /// 强制一次全量（抓到末页并清理陈旧项）
  Future<void> _syncFull() async {
    if (!_canManualSync()) return;
    await SocialSyncService.instance.retryNow(full: true);
    SocialSyncService.instance.wake();
    if (mounted) showToast('已开始完整同步（重新抓取全部页）');
  }

  /// 手动同步的前置条件：开关开着且已登录。
  /// 否则调度循环根本不会跑，点按钮只会"看起来没反应"。
  bool _canManualSync() {
    final settings = context.read<SettingsProvider>();
    if (!settings.socialSyncEnabled) {
      showToast('请先开启「后台自动补全」');
      return false;
    }
    if (!context.read<AuthProvider>().isLoggedIn) {
      showToast('请先登录（只同步当前账号自己的列表）');
      return false;
    }
    return true;
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空本地资料库'),
        content: const SingleChildScrollView(
          child: Text('将删除本机保存的关注 / 粉丝 / 好友 / 收藏快照。不影响账号与服务器数据，之后可重新同步。'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await SocialLibraryService.instance.clear();
    await _reloadStats();
    if (!mounted) return;
    setState(() => _hits = const []);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final loggedIn = context.select<AuthProvider, bool>((a) => a.isLoggedIn);

    return Scaffold(
      appBar: AppBar(
        title: const Text('本地资料库'),
        actions: [
          if (settings.socialSyncEnabled)
            IconButton(
              tooltip: '立即同步',
              onPressed: _syncNow,
              icon: const Icon(Icons.sync),
            ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'full') _syncFull();
              if (v == 'clear') _confirmClear();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'full', child: Text('完整同步（重新抓全部页）')),
              PopupMenuItem(value: 'clear', child: Text('清空本地资料库')),
            ],
          ),
        ],
      ),
      body: ValueListenableBuilder<SocialDbHealth>(
        valueListenable: SocialDatabase.instance.health,
        builder: (context, health, _) => CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (health == SocialDbHealth.corrupted)
                      _corruptedCard()
                    else ...[
                      _settingsCard(settings, loggedIn),
                      const SizedBox(height: 8),
                      _statsCard(),
                      const SizedBox(height: 8),
                      _searchBar(),
                      const SizedBox(height: 8),
                      _typeChips(),
                      const SizedBox(height: 4),
                      _hintLine(),
                    ],
                  ],
                ),
              ),
            ),
            if (_searching)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (health != SocialDbHealth.corrupted)
              ..._buildHits(),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  // ==================== 顶部卡片 ====================

  Widget _corruptedCard() {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, color: cs.error),
                const SizedBox(width: 8),
                const Expanded(child: Text('本地资料库文件损坏，已禁用')),
              ],
            ),
            const SizedBox(height: 8),
            const Text('里面只是可重建的本地快照，删除后重新同步即可。'),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () async {
                  await SocialDatabase.instance.rebuild();
                  await _reloadStats();
                  if (mounted) setState(() {});
                },
                child: const Text('重建'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 开关卡片：后台补全（会发请求）+ 搜索页是否展示本地结果（纯本地）
  Widget _settingsCard(SettingsProvider settings, bool loggedIn) {
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('后台自动补全'),
            subtitle: Text(
              settings.socialSyncEnabled
                  ? '空闲时逐页抓取自己的列表；库为空时积极，有数据后放慢'
                  : '已关闭。开启后只在你不使用 App 时逐步抓取',
            ),
            secondary: const Icon(Icons.cloud_sync_outlined),
            value: settings.socialSyncEnabled,
            onChanged: loggedIn ? _toggleSync : null,
          ),
          if (!loggedIn)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('登录后可同步（只抓当前账号自己的列表）'),
              ),
            ),
          const Divider(height: 1),
          SwitchListTile(
            title: const Text('搜索页显示本地结果'),
            subtitle: const Text(
              '在搜索页输入关键字时，顺带列出本地库里的关注/粉丝/好友/收藏/我的帖子；'
              '只读本机，不发请求',
            ),
            secondary: const Icon(Icons.search_outlined),
            value: settings.socialSearchInSearchPage,
            onChanged: (v) => settings.setSocialSearchInSearchPage(v),
          ),
          ValueListenableBuilder<SocialSyncProgress>(
            valueListenable: SocialSyncService.instance.progress,
            builder: (context, p, _) {
              if (!p.active) return const SizedBox.shrink();
              return Column(
                children: [
                  LinearProgressIndicator(
                    value: p.totalPages > 0 ? p.page / p.totalPages : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(p.text),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _statsCard() {
    final labels = <String>[
      '关注 ${_stats.following}',
      '粉丝 ${_stats.follower}',
      '好友 ${_stats.friend}',
      '收藏 ${_stats.favorites}',
      '主题 ${_stats.myThread}',
      '回复 ${_stats.myReply}',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _loadingStats
                  ? '统计中…'
                  : '共 ${_stats.entities} 人 · ${labels.join(' · ')}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              _stats.lastSyncAt > 0
                  ? '上次完整同步：${_formatTime(_stats.lastSyncAt)}'
                  : '尚未完成一次完整同步',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              '本地库可能不是最新：服务端没有跨页搜索接口，这里的数据来自逐页抓取。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchBar() => FilterSearchField(
    controller: _searchController,
    query: _query,
    onChanged: _onQueryChanged,
    hint: '搜索用户名 / 标题 / 备注…',
    padding: const EdgeInsets.fromLTRB(0, 4, 0, 4),
  );

  Widget _typeChips() {
    return Wrap(
      spacing: 8,
      children: [
        FilterChip(
          label: const Text('全部'),
          selected: _types.isEmpty,
          onSelected: (_) {
            setState(() => _types = {});
            _runSearch();
          },
        ),
        for (final type in SocialListType.values)
          FilterChip(
            label: Text(type.label),
            selected: _types.contains(type),
            onSelected: (selected) {
              setState(() {
                final next = {..._types};
                if (selected) {
                  next.add(type);
                } else {
                  next.remove(type);
                }
                _types = next;
              });
              _runSearch();
            },
          ),
      ],
    );
  }

  Widget _hintLine() {
    if (_query.isEmpty && _hits.isEmpty) {
      if (_stats.isEmpty) {
        return Text(
          '本地库为空：开启后台补全，或先浏览关注/粉丝/收藏页',
          style: Theme.of(context).textTheme.bodySmall,
        );
      }
      return const SizedBox.shrink();
    }
    return Text(
      '${_hits.length} 条结果（最多显示 300 条）',
      style: Theme.of(context).textTheme.bodySmall,
    );
  }

  // ==================== 结果 ====================

  List<Widget> _buildHits() {
    if (_hits.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Center(
              child: Text(
                _query.isEmpty ? '暂无本地数据' : '未找到匹配结果',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        ),
      ];
    }
    return [
      SliverList.builder(
        itemCount: _hits.length,
        itemBuilder: (context, index) => _hitTile(_hits[index]),
      ),
    ];
  }

  Widget _hitTile(SocialSearchHit hit) {
    if (hit.kind == SocialHitKind.favorite ||
        hit.kind == SocialHitKind.thread) {
      // 命中在回复正文/摘要里时，补一行上下文，解释"为什么搜到"
      final subtitle = hit.snippetLine.isEmpty
          ? hit.subtitle
          : [
              if (hit.subtitle.isNotEmpty) hit.subtitle,
              hit.snippetLine,
            ].join('\n');
      return ListTile(
        leading: Icon(
          hit.kind == SocialHitKind.thread
              ? Icons.article_outlined
              : Icons.bookmark_outline,
        ),
        title: Text(hit.title),
        subtitle: subtitle.isEmpty ? null : Text(subtitle),
        trailing: hit.time.isEmpty ? null : Text(hit.time),
        onTap: () => context.push('/thread/${hit.id}'),
      );
    }
    return ListTile(
      leading: UserAvatar(uid: hit.id, nickname: hit.title),
      title: Text(hit.title),
      subtitle: hit.subtitle.isEmpty ? null : Text(hit.subtitle),
      trailing: Text(
        hit.listLabel,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      onTap: () => context.push('/user/${hit.id}'),
    );
  }

  String _formatTime(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} '
        '${two(d.hour)}:${two(d.minute)}';
  }
}
