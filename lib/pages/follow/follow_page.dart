import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/api/home/follow/export.dart' as follow_api;
import 'package:mtbbs/api/home/space/export.dart' as space_api;
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/services/social_library_service.dart';
import 'package:mtbbs/widgets/common/account_header.dart';
import 'package:mtbbs/widgets/common/filter_search_field.dart';
import 'package:mtbbs/widgets/common/page_actions.dart';
import 'package:mtbbs/widgets/common/social_relation_chips.dart';
import 'package:mtbbs/widgets/common/read_later_page_action.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';
import 'package:mtbbs/widgets/layout/page_error_widget.dart';
import 'package:mtbbs/widgets/layout/pagination_bar.dart';
import 'package:mtbbs/widgets/layout/state_views.dart';
import 'package:provider/provider.dart';

/// 关注/粉丝列表页面（移动端命名：关注=following、粉丝=follower）
///
/// 顶部展示账号（头像 + 昵称 + UID + 用户组），下方为关注/粉丝的瀑布流
/// （列数随宽度自适应，各列高度独立），支持按用户名/UID 搜索，底部支持翻页。
class FollowPage extends StatefulWidget {
  /// 'following'（关注/我收听的人）| 'follower'（粉丝/我的听众）
  final String type;

  /// 账号 UID；空 = 当前登录用户自己的列表
  final String? uid;

  /// 初始页码（URL 路由进入时携带）
  final int initialPage;

  const FollowPage({
    super.key,
    required this.type,
    this.uid,
    this.initialPage = 1,
  });

  /// 当前是否为关注（following）页
  bool get isFollowing => type == 'following';

  @override
  State<FollowPage> createState() => _FollowPageState();
}

class _FollowPageState extends State<FollowPage> {
  final _items = <Map<String, dynamic>>[];
  final _searchController = TextEditingController();
  String _searchQuery = '';
  Map<String, dynamic>? _account;
  int _page = 1;

  /// 0 = 服务器未提供总页数（只有上一页/下一页）
  int _totalPages = 0;
  bool _hasMore = true;
  bool _isLoading = false;
  String? _error;

  String get _uid => widget.uid ?? '';
  String get _title => widget.isFollowing ? '关注' : '粉丝';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 本地搜索过滤（用户名 / UID）
  List<Map<String, dynamic>> get _filteredItems =>
      filterUserItems(_items, _searchQuery);

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    await Future.wait([_fetchAccount(), _fetchList(widget.initialPage)]);
  }

  /// 顶部账号资料（uid 空 = 当前登录用户）
  Future<void> _fetchAccount() async {
    if (_account != null) return;
    try {
      final result = await space_api.getUserProfile(
        ApiService().dio,
        uid: _uid,
      );
      if (!mounted) return;
      final profile = result['profile'];
      if (result['success'] == true && profile is Map) {
        setState(() => _account = Map<String, dynamic>.from(profile));
      }
    } catch (e) {
      AppLogger.w('PAGE', 'FollowPage account error: $e');
    }
  }

  Future<void> _fetchList(int page) async {
    try {
      final result = await follow_api.getFollowList(
        ApiService().dio,
        type: widget.type,
        uid: _uid,
        page: page,
      );
      if (!mounted) return;
      if (result['success'] != true) {
        setState(() {
          // 已有内容时保留旧列表（刷新失败不切错误页），无内容才报错
          if (_items.isEmpty) {
            _error = result['message'] as String? ?? '加载失败';
          }
          _isLoading = false;
        });
        return;
      }
      setState(() {
        _items
          ..clear()
          ..addAll(
            (result['items'] as List<dynamic>).map(
              (e) => Map<String, dynamic>.from(e as Map),
            ),
          );
        _page = (result['currentPage'] as num?)?.toInt() ?? page;
        _totalPages = (result['totalPages'] as num?)?.toInt() ?? 0;
        _hasMore = result['hasMore'] as bool? ?? _totalPages > 1;
        _error = null;
        _isLoading = false;
      });

      // 顺带落库（零额外请求）：只有"我的"列表入库，他人列表不碰
      if (_uid.isEmpty && mounted) {
        unawaited(
          SocialLibraryService.instance.recordUserPage(
            host: SiteStore.instance.host,
            viewerUid: context.read<AuthProvider>().uid,
            type: widget.isFollowing
                ? SocialListType.following
                : SocialListType.follower,
            items: _items,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      AppLogger.w('PAGE', 'FollowPage error: $e');
      setState(() {
        if (_items.isEmpty) _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _onRefresh() async {
    // 不清空 _items：刷新失败时保留旧内容
    setState(() => _account = null);
    await _load();
  }

  void _goToPage(int page) {
    if (page == _page) return;
    setState(() => _isLoading = true);
    _fetchList(page);
  }

  /// 打开某用户的关注/粉丝页（列表项里的“听众/收听”数字点击跳转）
  void _openUserFollow(String uid, {required bool following}) {
    if (uid.isEmpty) return;
    context.push(
      '/follow?type=${following ? 'following' : 'follower'}&uid=$uid',
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.uid ?? '';
    final routePath =
        '/follow?type=${widget.type}${uid.isEmpty ? '' : '&uid=$uid'}';
    final url =
        '${SiteStore.instance.baseUrl}/home.php?mod=follow&do=${widget.type}'
        '${uid.isEmpty ? '' : '&uid=$uid'}';
    final accountName = _account?['nickname']?.toString() ?? '';
    final pageTitle = accountName.isEmpty ? _title : '$accountName · $_title';
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          PageActions(
            url: url,
            onRefresh: _onRefresh,
            loading: _isLoading,
            copyLabel: '复制${widget.isFollowing ? '关注' : '粉丝'}链接',
            actions: [
              pageReadLaterAction(
                routePath: routePath,
                title: pageTitle,
                url: url,
                subtitle: _title,
                page: () => _page,
                onToggled: () {
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _buildAccountHeader(),
          _buildSearchBar(),
          Expanded(child: _buildBody()),
          if ((_totalPages > 1 || _hasMore || _page > 1) &&
              !_isLoading &&
              _error == null)
            BottomPaginationBar(
              page: _page,
              totalPages: _totalPages,
              hasMore: _hasMore,
              onGoToPage: _goToPage,
            ),
        ],
      ),
    );
  }

  /// 搜索框：本地过滤用户名 / UID
  Widget _buildSearchBar() => FilterSearchField(
    controller: _searchController,
    query: _searchQuery,
    onChanged: (v) => setState(() => _searchQuery = v),
  );

  /// 顶部账号卡片
  Widget _buildAccountHeader() =>
      AccountHeader(profile: _account, uid: _uid, fallbackLabel: _title);

  /// 关注/粉丝列表（Wrap 自适应：窄屏单列整行卡片，宽屏多列）
  Widget _buildBody() {
    if (_isLoading && _items.isEmpty) return const LoadingView();

    if (_error != null) {
      return PageErrorWidget(message: _error!, onRetry: _onRefresh);
    }

    if (_items.isEmpty) {
      return EmptyView(
        icon: _searchQuery.isNotEmpty ? Icons.search_off : Icons.people_outline,
        text: _searchQuery.isNotEmpty
            ? '未找到匹配结果'
            : (widget.isFollowing ? '暂无关注' : '暂无粉丝'),
      );
    }

    final shown = _filteredItems;

    // 瀑布流（SliverMasonryGrid）：每项约 240 宽自适应列数，各列按内容高度独立增长，
    // 矮卡片不会被同行高卡片撑出下方空白；窄屏单列时整行卡片铺满无空白。
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = ((constraints.maxWidth - 16) / 240).floor().clamp(1, 8);
        const spacing = 6.0;

        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(8),
              sliver: SliverMasonryGrid.count(
                crossAxisCount: cols,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                itemBuilder: (context, index) => _buildItem(shown[index]),
                childCount: shown.length,
              ),
            ),
          ],
        );
      },
    );
  }

  /// 关注/粉丝卡片
  Widget _buildItem(Map<String, dynamic> item) {
    final cs = Theme.of(context).colorScheme;
    final username = item['username'] as String? ?? '';
    final uid = item['uid'] as String? ?? '';
    final note = item['note'] as String? ?? '';
    final from = item['from'] as String? ?? '';
    final recentAction = item['recentAction'] as String? ?? '';
    final followerCount = item['followerCount'] as String? ?? '';
    final followingCount = item['followingCount'] as String? ?? '';

    // 副标题优先级：备注 > 来自 > 最近动作
    final subtitle = note.isNotEmpty
        ? note
        : (from.isNotEmpty ? '来自 $from' : recentAction);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // uid 为空（老站点/异常模板）时不跳转，避免进入 `/user/` 这种非法路由
        onTap: uid.isEmpty ? null : () => context.push('/user/$uid'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              UserAvatar(uid: uid, nickname: username, radius: 15),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      username,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    // 本地资料库的其它关系：本页已有的列表不再重复标注
                    // （widget.type 是 URL 侧的 wire 值，不是 SocialListType）
                    SocialRelationChips(
                      uid: uid,
                      viewerUid: context.read<AuthProvider>().uid,
                      host: SiteStore.instance.host,
                      showFollowing:
                          widget.type != SocialListType.following.wire,
                      showFollower:
                          widget.type != SocialListType.follower.wire,
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 10,
                          color: cs.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (followerCount.isNotEmpty ||
                        followingCount.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (followerCount.isNotEmpty)
                            _countChip(
                              '听众',
                              followerCount,
                              following: false,
                              uid: uid,
                            ),
                          if (followingCount.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            _countChip(
                              '收听',
                              followingCount,
                              following: true,
                              uid: uid,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 听众/收听 数字徽标（点击跳转对应用户的关注/粉丝页）
  Widget _countChip(
    String label,
    String count, {
    required bool following,
    required String uid,
  }) {
    final cs = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 10, color: cs.onSurfaceVariant);
    return InkWell(
      onTap: count.isNotEmpty && uid.isNotEmpty
          ? () => _openUserFollow(uid, following: following)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text.rich(
          TextSpan(
            text: '$label ',
            style: style,
            children: [
              TextSpan(
                text: count,
                style: style.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
