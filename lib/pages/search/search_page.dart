import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/utils/url/url_router.dart';
import 'package:mtbbs/core/utils/format/username_validator.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/providers/search_history_provider.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/services/social_library_service.dart';
import 'package:mtbbs/api/home/space/export.dart' as space_api;
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/models/user_profile.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';

part 'search_page_history.dart';

/// 搜索页面
///
/// 独立路由页面，避免 AlertDialog 的布局限制。
/// 独立使用 SearchHistoryProvider 存储搜索历史，不与浏览历史混淆。
///
/// 除「站内搜索 / Bing / 打开链接 / 找用户」外，输入时还会顺带搜**本地资料库**
/// （关注/粉丝/好友/收藏/我的帖子，见 `social.sembast`）：这些页面加载时已顺带
/// 入库，所以能搜到服务器"只能翻页"的旧条目。可在
/// 设置 → 存储与工具 → 本地资料库 →「搜索页显示本地结果」关掉。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  /// 本地资料库结果最多预览几条（完整搜索在「本地资料库」页）
  static const int _kSocialPreview = 6;

  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _isUrl = false;

  Timer? _socialDebounce;
  String _socialQuery = '';
  List<SocialSearchHit> _socialHits = const [];
  int _socialTotal = 0;

  @override
  void initState() {
    super.initState();
    _focusNode.requestFocus();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _socialDebounce?.cancel();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    setState(() {
      _isUrl = UrlRouter.looksLikeUrl(_controller.text);
    });
    _scheduleSocialSearch(_controller.text.trim());
  }

  // ==================== 本地资料库（只读本机，不发请求） ====================

  /// 输入防抖后再查本地库；URL 与空输入不查
  void _scheduleSocialSearch(String text) {
    _socialDebounce?.cancel();
    final enabled = context.read<SettingsProvider>().socialSearchInSearchPage;
    if (text.isEmpty || _isUrl || !enabled) {
      if (_socialHits.isNotEmpty || _socialQuery.isNotEmpty) {
        setState(() {
          _socialQuery = '';
          _socialHits = const [];
          _socialTotal = 0;
        });
      }
      return;
    }
    _socialDebounce = Timer(
      const Duration(milliseconds: 250),
      () => _runSocialSearch(text),
    );
  }

  Future<void> _runSocialSearch(String text) async {
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) return;
    final hits = await SocialLibraryService.instance.search(
      host: SiteStore.instance.host,
      viewerUid: auth.uid,
      query: text,
    );
    if (!mounted) return;
    setState(() {
      _socialQuery = text;
      _socialTotal = hits.length;
      _socialHits = hits.take(_kSocialPreview).toList();
    });
  }

  /// 输入是否可能是某个用户（UID 或用户名）—— 搜索建议用的**宽松判定**。
  ///
  /// 刻意不套用 [UsernameValidator]：那是**注册**规则（3~15 字符、仅汉字/字母/数字/
  /// 下划线），而论坛里真实存在的用户名可能更短、更长，或是一串数字（如手机号）；
  /// 按注册规则过滤会让这些用户"搜不到"。这里只排除明显不像用户名的输入：
  /// 带空白（Discuz 用户名不允许空格）或过长（多半是一句话 / 关键词）。
  bool _hasUserMatch(String text) {
    if (text.isEmpty || text.length > 30) return false;
    return !text.contains(RegExp(r'\s'));
  }

  /// 用户搜索建议的显示文字（不区分 UID / 用户名——数字也可能是用户名）
  String _userSearchLabel(String text) => '查看用户 "$text"';

  /// 纯数字输入可能是帖子 ID（tid）。
  ///
  /// 上限 10 位（Discuz 的 tid 是无符号 32 位整数），避免把手机号之类
  /// 的长数字也提示成帖子；数字同样可能是用户名，所以用户建议仍并列显示。
  bool _isTidCandidate(String text) =>
      UsernameValidator.isNumeric(text) && text.length <= 10;

  // ==================== 动作 ====================

  /// 打开链接 —— **落地页全部交给 [UrlRouter.resolveTarget]**。
  ///
  /// 能识别为 App 页面就进 App（跨站已支持页面带 `site=` 临时身份），
  /// 识别不了才退内置浏览器。页面自己不再判断"是不是 App 可识别的页面"，
  /// 避免与 URL 路由的判定口径漂移。
  Future<void> _openLink(String input) async {
    await _addHistory(input);
    if (!mounted) return;

    final fullUrl = input.contains('://')
        ? input
        : '${SiteStore.instance.baseUrl}/$input';
    final target = UrlRouter.resolveTarget(fullUrl);
    if (target != null && mounted) {
      context.push(target);
    }
  }

  /// 按帖子 ID 直接打开帖子（纯数字输入的快捷入口）
  Future<void> _openThread(String tid) async {
    await _addHistory(tid);
    if (!mounted) return;
    context.push('/thread/$tid');
  }

  Future<void> _performBingSearch(String query) async {
    await _addHistory(query);
    if (!mounted) return;
    final domain = Uri.tryParse(SiteStore.instance.baseUrl)?.host ?? '';
    // `form=QBRE` 是 Bing 搜索框表单的固定参数，必须带上：Bing 据此判断"用户是从
    // 搜索框提交的"，才会正确解析 `site:` 限定。缺了它，直连 URL 会被 Bing 当作
    // 外部跳转改写查询（URL 追加 rdr=1），`site:` 被静默丢弃——品牌词（如「MT管理器」）
    // 必现，返回全网结果；这是"结果不准"的根因。
    final q = Uri.encodeComponent('$query site:$domain');
    final url = 'https://www.bing.com/search?q=$q&form=QBRE';
    context.push('/browser?url=${Uri.encodeComponent(url)}');
  }

  Future<void> _performSiteSearch(String query) async {
    final kw = query.trim();
    if (kw.isEmpty) return;
    await _addHistory(kw);
    if (!mounted) return;
    context.push('/search/result?kw=${Uri.encodeComponent(kw)}');
  }

  /// 去「本地资料库」搜索：把当前关键词带过去自动填充（`/social?q=`）。
  ///
  /// 只读本机、不发请求；这里也不写搜索历史——资料库是"翻自己收过的东西"，
  /// 不该污染站内搜索历史。
  void _openSocialLibrary(String query) {
    final kw = query.trim();
    context.push('/social${kw.isEmpty ? '' : '?q=${Uri.encodeComponent(kw)}'}');
  }

  Future<void> _addHistory(String text) async {
    if (text.isEmpty) return;
    try {
      await context.read<SearchHistoryProvider>().add(text);
    } catch (_) {}
  }

  /// 按 uid 或用户名查一次用户，命中则返回其 uid
  Future<String?> _resolveUid({String? uid, String? username}) async {
    try {
      final raw = await space_api.getUserProfile(
        ApiService().dio,
        uid: uid ?? '',
        username: username ?? '',
      );
      if (raw['success'] != true || raw['profile'] == null) return null;
      final profile = UserProfile.fromMap(
        raw['profile'] as Map<String, dynamic>,
      );
      return profile.uid.isNotEmpty ? profile.uid : uid;
    } catch (_) {
      return null;
    }
  }

  /// 通过 UID 或用户名查找用户并跳转。
  ///
  /// 纯数字**不能直接当 UID**：论坛里「用户名就是一串数字（如手机号）」真实存在，
  /// 因此数字输入先按 UID 查、查不到再按用户名查一次，都失败才提示未找到。
  Future<void> _lookupUser(String input) async {
    await _addHistory(input);
    if (!mounted) return;

    final uid = UsernameValidator.isNumeric(input)
        ? (await _resolveUid(uid: input) ?? await _resolveUid(username: input))
        : await _resolveUid(username: input);

    if (!mounted) return;

    if (uid == null || uid.isEmpty) {
      showToast('未找到该用户');
      return;
    }

    context.push('/user/$uid');
  }

  void _fillFromHistory(String text) {
    _controller.text = text;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _controller.text.length),
    );
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final searchHistory = context.watch<SearchHistoryProvider>();
    final allItems = searchHistory.getAll();
    final text = _controller.text.trim();
    final socialEnabled = context
        .watch<SettingsProvider>()
        .socialSearchInSearchPage;

    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: cs.surface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: TextField(
          controller: _controller,
          focusNode: _focusNode,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '搜索或输入链接...',
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 8),
          ),
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          if (text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear, size: 20),
              onPressed: () => _controller.clear(),
            ),
        ],
      ),
      body: text.isNotEmpty
          ? _buildSuggestions(text, socialEnabled: socialEnabled)
          : _buildHistory(allItems),
    );
  }

  // ==================== 搜索建议 ====================

  Widget _buildSuggestions(String text, {required bool socialEnabled}) {
    final cs = Theme.of(context).colorScheme;
    final domain = Uri.tryParse(SiteStore.instance.baseUrl)?.host ?? '';
    final showSocial = socialEnabled &&
        !_isUrl &&
        _socialHits.isNotEmpty &&
        _socialQuery == text;

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      children: [
        if (_isUrl) ...[
          _suggestionCard(
            icon: Icons.open_in_new,
            iconColor: cs.onSurfaceVariant,
            label: '打开链接',
            subtitle: 'App 页面优先，识别不了时用内置浏览器',
            onTap: () => _openLink(text),
          ),
          const Divider(height: 16),
        ],
        // 纯数字：优先当帖子 ID，数字也可能是用户名，故与用户建议并列
        if (_isTidCandidate(text) && !_isUrl) ...[
          _suggestionCard(
            icon: Icons.article_outlined,
            iconColor: cs.primary,
            label: '打开帖子 tid=$text',
            subtitle: '按帖子 ID 直接打开',
            onTap: () => _openThread(text),
          ),
          const Divider(height: 16),
        ],
        // 链接输入交给上面的「打开链接」建议，不再当作用户名
        if (_hasUserMatch(text) && !_isUrl) ...[
          _suggestionCard(
            icon: Icons.person,
            iconColor: cs.onSurfaceVariant,
            label: _userSearchLabel(text),
            subtitle: '查看用户主页',
            onTap: () => _lookupUser(text),
          ),
          const Divider(height: 16),
        ],
        // 本地资料库命中（关注/粉丝/好友/收藏/我的帖子）：只读本机，不发请求。
        // 放在"搜索"之前：用户想找自己收藏过的东西时，本地命中通常比站内搜索更准。
        if (showSocial) ...[
          Row(
            children: [
              Text(
                '本地资料库',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '共 $_socialTotal 条',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // 去资料库搜索：带上当前关键词自动填充（`/social?q=`）
              TextButton.icon(
                onPressed: () => _openSocialLibrary(text),
                icon: const Icon(Icons.manage_search, size: 16),
                label: const Text('资料库搜索', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final hit in _socialHits) _socialHitCard(hit),
          if (_socialTotal > _socialHits.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
              child: Text(
                '仅显示前 ${_socialHits.length} 条，点「资料库搜索」查看全部 $_socialTotal 条',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
          const Divider(height: 16),
        ],
        Text(
          '搜索',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        _suggestionCard(
          icon: Icons.forum,
          iconColor: cs.onSurfaceVariant,
          label: '站内搜索"$text"',
          subtitle: '$domain · Discuz 搜索',
          onTap: () => _performSiteSearch(text),
        ),
        _suggestionCard(
          icon: Icons.search,
          iconColor: const Color(0xFF00BCD4),
          label: 'Bing 搜索"$text"',
          subtitle: '限定站点 $domain',
          onTap: () => _performBingSearch(text),
        ),
      ],
    );
  }

  /// 本地资料库命中卡片：用户 → 主页，帖子/收藏 → 帖子详情
  Widget _socialHitCard(SocialSearchHit hit) {
    final cs = Theme.of(context).colorScheme;
    final isUser = hit.kind == SocialHitKind.user;
    final listLabel = hit.listLabel;
    final parts = <String>[
      if (listLabel.isNotEmpty) listLabel,
      if (hit.subtitle.isNotEmpty) hit.subtitle,
      if (hit.time.isNotEmpty) hit.time,
    ];
    // 命中在回复正文/摘要里时（标题看不出来），补一行上下文，解释"为什么搜到"
    final meta = parts.join(' · ');
    final snippet = hit.snippetLine;
    final subtitleText = snippet.isEmpty ? meta : '$meta\n$snippet';
    final icon = switch (hit.kind) {
      SocialHitKind.user => Icons.person,
      SocialHitKind.favorite => Icons.bookmark_outline,
      SocialHitKind.thread => Icons.article_outlined,
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: isUser
            ? UserAvatar(uid: hit.id, nickname: hit.title)
            : CircleAvatar(
                radius: 18,
                backgroundColor: cs.onSurfaceVariant.withValues(alpha: 0.1),
                child: Icon(icon, size: 20, color: cs.onSurfaceVariant),
              ),
        title: Text(
          hit.title,
          style: const TextStyle(fontSize: 14),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: subtitleText.isEmpty
            ? null
            : Text(
                subtitleText,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: () =>
            context.push(isUser ? '/user/${hit.id}' : '/thread/${hit.id}'),
      ),
    );
  }

  Widget _suggestionCard({
    required IconData icon,
    required Color iconColor,
    required String label,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: iconColor.withValues(alpha: 0.1),
          child: Icon(icon, size: 20, color: iconColor),
        ),
        title: Text(label, style: const TextStyle(fontSize: 14)),
        subtitle: subtitle != null
            ? Text(
                subtitle,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            : null,
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: onTap,
      ),
    );
  }
}
