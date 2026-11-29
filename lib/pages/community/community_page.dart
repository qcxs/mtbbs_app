import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/api/forum/forumdisplay/export.dart' as forum_api;
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/controllers/thread_list_controller.dart';
import 'package:mtbbs/widgets/thread/thread_grid.dart';
import 'package:mtbbs/widgets/common/page_actions.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/models/read_later_item.dart';
import 'package:mtbbs/providers/read_later_provider.dart';
import 'package:mtbbs/widgets/layout/tab_page_layout.dart';

/// 版块页面
///
/// 路径: /forum?fid=xxx
/// - 带 fid：显示对应版块的帖子列表，标题为版块名
/// - 不带 fid：显示所有版块标签页（仅通过直接导航访问）
///
/// 圈子只读复用（/groups/content?gid=&name=）：圈子的「讨论区」就是
/// `forumdisplay&fid={gid}`，故传 [title] 覆盖标题（gid 不在本地板块表里）、
/// [readOnly] 隐藏发帖入口。
class CommunityPage extends StatefulWidget {
  final String fid;
  final String title;

  /// 只读模式：隐藏发帖入口（圈子只读复用）
  final bool readOnly;

  const CommunityPage({
    super.key,
    this.fid = '',
    this.title = '',
    this.readOnly = false,
  });

  @override
  State<CommunityPage> createState() => _CommunityPageState();
}

class _CommunityPageState extends State<CommunityPage> {
  static final Map<String, ThreadListController> _ctrlMap = {};

  /// [_ctrlMap] 归属的站点。静态表跨页面实例存活，切站后必须整表作废，
  /// 否则同 fid 会命中旧站点的列表/页码（docs/07 #106，导读页同款处理）。
  static String _ctrlHost = '';

  final Map<String, String> _orderbyMap = {};
  final Map<String, String> _filterMap = {};
  String _activeKey = '';

  List<TabInfo> get _tabs => SiteStore.instance.defaultForumOrder
      .where((fid) => SiteStore.instance.forums.containsKey(fid))
      .map((fid) => TabInfo(SiteStore.instance.forums[fid]!, fid))
      .toList();

  /// 站点变化时先作废静态控制器与按 fid 的筛选状态
  void _ensureHost() {
    final host = SiteStore.instance.host;
    if (host == _ctrlHost) return;
    _ctrlMap.clear();
    _orderbyMap.clear();
    _filterMap.clear();
    _activeKey = '';
    _ctrlHost = host;
  }

  void _ensureCtls() {
    _ensureHost();
    for (final t in _tabs) {
      _ctrlMap.putIfAbsent(
        t.key,
        () => ThreadListController(
          fetchFn: ({required int page}) => forum_api.getForumThreads(
            ApiService().dio,
            fid: t.key,
            orderby: _orderbyMap[t.key] ?? '',
            filter: _filterMap[t.key] ?? '',
            page: page,
          ),
        ),
      );
    }
  }

  void _loadTab(String key) {
    final ctrl = _ctrlMap[key];
    if (ctrl != null && ctrl.state == LoadState.initial) ctrl.loadInitial();
  }

  void _showFilterDialog() {
    final activeKey = _activeKey;
    String tO = _orderbyMap[activeKey] ?? '';
    String tF = _filterMap[activeKey] ?? '';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('筛选排序'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '排序',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _chip('默认', tO == '', () => setD(() => tO = '')),
                  _chip(
                    '发布时间',
                    tO == 'dateline',
                    () => setD(() => tO = 'dateline'),
                  ),
                  _chip(
                    '回复数',
                    tO == 'replies',
                    () => setD(() => tO = 'replies'),
                  ),
                  _chip('浏览次数', tO == 'views', () => setD(() => tO = 'views')),
                  _chip(
                    '推荐数',
                    tO == 'recommends',
                    () => setD(() => tO = 'recommends'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '筛选',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _chip('全部', tF == '', () => setD(() => tF = '')),
                  _chip('精华', tF == 'digest', () => setD(() => tF = 'digest')),
                  _chip('热门', tF == 'hot', () => setD(() => tF = 'hot')),
                  _chip(
                    '推荐',
                    tF == 'recommend',
                    () => setD(() => tF = 'recommend'),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                _orderbyMap[activeKey] = tO;
                _filterMap[activeKey] = tF;
                Navigator.of(ctx).pop();
                _ctrlMap.remove(activeKey);
                _ensureCtls();
                setState(() {});
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _loadTab(activeKey),
                );
              },
              child: const Text('应用'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }

  // ==================== 单版块模式 ====================

  Widget _buildSingleForum() {
    final fid = widget.fid;
    _activeKey = fid;
    // fid 不在本地板块列表时也创建 controller，确保可以加载
    if (!_ctrlMap.containsKey(fid) && fid.isNotEmpty) {
      _ctrlMap[fid] = ThreadListController(
        fetchFn: ({required int page}) =>
            forum_api.getForumThreads(ApiService().dio, fid: fid, page: page),
      );
    }
    _ensureCtls();
    final ctrl = _ctrlMap[fid];
    if (ctrl != null && ctrl.state == LoadState.initial) {
      WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.loadInitial());
    }
    if (ctrl == null) {
      return const Center(child: Text('版块不存在'));
    }
    return ThreadGrid(controller: ctrl, visible: true);
  }

  // ==================== 标签页模式 ====================

  Widget _buildTabs() {
    final tabs = _tabs;
    if (_activeKey.isEmpty && tabs.isNotEmpty) _activeKey = tabs.first.key;
    _ensureCtls();
    return TabPageLayout(
      tabs: tabs,
      initialKey: tabs.isNotEmpty ? tabs.first.key : '',
      tabTuneIcon: Icons.filter_list,
      onTabTune: _showFilterDialog,
      onFocusChanged: (key) => _activeKey = key,
      buildPage: (key, _, isActive) {
        final ctrl = _ctrlMap[key];
        if (ctrl == null) return const SizedBox.shrink();
        return ThreadGrid(controller: ctrl, visible: isActive);
      },
    );
  }

  /// 加入 / 移出「稍后再看」：版块记 `forum`，圈子讨论区（只读）记 `group`
  void _toggleReadLater(String title) {
    final fid = widget.fid;
    if (fid.isEmpty) return;
    final host = SiteStore.instance.host;
    final type = widget.readOnly ? 'group' : 'forum';
    final id = ReadLaterItem.buildId(host, type, fid);
    final provider = context.read<ReadLaterProvider>();
    if (provider.contains(id)) {
      provider.remove(id);
      showToast('已移出稍后再看');
    } else {
      provider.add(
        ReadLaterItem(
          id: id,
          host: host,
          type: type,
          targetId: fid,
          routePath: widget.readOnly
              ? '/groups/content?gid=$fid&name=${Uri.encodeQueryComponent(title)}'
              : '/forum?fid=$fid',
          title: title,
          subtitle: widget.readOnly ? '圈子' : '版块',
          url: widget.readOnly
              ? '${SiteStore.instance.baseUrl}/group.php?gid=$fid'
              : '${SiteStore.instance.baseUrl}/forum.php?mod=forumdisplay&fid=$fid',
          addedAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      showToast('已加入稍后再看');
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // 监听 SiteStore 变化（如论坛列表加载完成后重建标签页）
    context.watch<SiteStore>();
    // 切站后先作废静态控制器，避免后续 _buildSingleForum 命中旧站点缓存
    _ensureHost();
    final cs = Theme.of(context).colorScheme;
    // 带 fid 时使用单版块模式
    if (widget.fid.isNotEmpty) {
      final ctrl = _ctrlMap[widget.fid];
      final title = widget.title.isNotEmpty
          ? widget.title
          : (SiteStore.instance.forums[widget.fid] ??
                (widget.readOnly ? '圈子' : '未知板块（${widget.fid}）'));
      final readLaterId = ReadLaterItem.buildId(
        SiteStore.instance.host,
        widget.readOnly ? 'group' : 'forum',
        widget.fid,
      );
      final inReadLater = context
          .watch<ReadLaterProvider>()
          .contains(readLaterId);
      return Scaffold(
        appBar: AppBar(
          title: Text(title),
          surfaceTintColor: cs.surface,
          elevation: 0.5,
          actions: [
            PageActions(
              url:
                  '${SiteStore.instance.baseUrl}/forum.php?mod=forumdisplay&fid=${widget.fid}',
              onRefresh: ctrl != null ? () => ctrl.refresh() : null,
              copyLabel: '复制版块链接',
              extraItems: [
                PopupMenuItem<String>(
                  value: 'read_later',
                  child: Row(
                    children: [
                      Icon(
                        inReadLater
                            ? Icons.bookmark_added_outlined
                            : Icons.bookmark_add_outlined,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(inReadLater ? '移出稍后再看' : '稍后再看'),
                    ],
                  ),
                ),
              ],
              onExtraSelected: (action) {
                if (action == 'read_later') _toggleReadLater(title);
              },
            ),
            IconButton(
              icon: const Icon(Icons.filter_list, size: 20),
              tooltip: '筛选排序',
              onPressed: _showFilterDialog,
            ),
            if (!widget.readOnly)
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 20),
                tooltip: '发帖',
                onPressed: () =>
                    context.push('/editor?type=post&fid=${widget.fid}'),
              ),
          ],
        ),
        body: _buildSingleForum(),
      );
    }
    // 不带 fid 时显示所有版块标签页
    return Scaffold(
      appBar: AppBar(
        title: const Text('社区'),
        surfaceTintColor: cs.surface,
        elevation: 0.5,
      ),
      body: _buildTabs(),
    );
  }
}
