import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/utils/db/social_policy.dart';
import 'package:mtbbs/core/utils/format/formatters.dart';
import 'package:mtbbs/models/browse_record.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/providers/history_provider.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/services/social_library_service.dart';
import 'package:mtbbs/widgets/common/app_sheet.dart';
import 'package:mtbbs/widgets/common/filter_search_field.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';
import 'package:mtbbs/widgets/layout/state_views.dart';

part 'editor_library_panel_build.dart';

/// 资料库面板的 tab（顺序即 TabBar 顺序，搜索放第一个）。
enum _LibTab {
  search('搜索', {}),
  history('历史', null),
  following('关注', {SocialListType.following}),
  follower('粉丝', {SocialListType.follower}),
  friend('好友', {SocialListType.friend}),
  favorite('收藏', {SocialListType.favorite}),
  threads('帖子', {SocialListType.myThread, SocialListType.myReply});

  const _LibTab(this.label, this.types);

  final String label;

  /// 该 tab 读本地资料库的类型；`null` = 历史（读本机浏览记录
  /// [HistoryProvider]，不是本地资料库数据），空集合 = 搜索（全部类型）。
  final Set<SocialListType>? types;
}

/// 空数据提示（编辑器内没法直接跳设置，用文字指路）
const String _kEmptyHint = '本地资料库暂无数据'
    '（设置 → 存储与工具 → 本地资料库 可开启后台补全）';

/// 打开编辑器「资料库」底部面板，返回选中的插入内容。
///
/// 返回 `{'action': 'insert', 'text': '...'}`；用户直接关闭面板时为 null。
Future<Map<String, dynamic>?> showEditorLibrarySheet(BuildContext context) {
  return showAppSheet<Map<String, dynamic>>(
    context: context,
    maxHeight: MediaQuery.sizeOf(context).height * 0.85,
    builder: (_) => const AppSheetScaffold(
      title: '资料库',
      child: EditorLibraryPanel(),
    ),
  );
}

/// 编辑器「资料库」面板：搜索 / 历史 / 关注 / 粉丝 / 好友 / 收藏 / 帖子。
///
/// 自身不建 Scaffold / AppBar，由 [showEditorLibrarySheet] 的底部面板承载。
/// - 历史 tab 读 [HistoryProvider]（本机浏览记录，只列 `thread` / `user`）；
/// - 其余 tab 只读本地资料库（`social.sembast`），**不发任何网络请求**。
///
/// 点条目把对应 BBCode 交回编辑器：`{'action': 'insert', 'text': '...'}`。
class EditorLibraryPanel extends StatefulWidget {
  const EditorLibraryPanel({super.key});

  @override
  State<EditorLibraryPanel> createState() => _EditorLibraryPanelState();
}

class _EditorLibraryPanelState extends State<EditorLibraryPanel> {
  final _searchController = TextEditingController();
  Timer? _debounce;

  /// 各数据 tab 的本地库结果（打开面板时一次性读，切 tab 不再查）
  final Map<_LibTab, List<SocialSearchHit>> _hits = {};

  bool _loading = true;
  bool _loggedIn = false;

  /// 历史 tab 的类型筛选：0 全部 / 1 帖子 / 2 用户
  int _historyFilter = 0;

  // 搜索 tab
  String _query = '';
  List<SocialSearchHit> _searchHits = const [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loggedIn = context.read<AuthProvider>().isLoggedIn;
    unawaited(_loadAll());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// 供 part 扩展使用（扩展无法直接访问受保护的 setState）
  void _setState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  /// 读本地库各 tab（并行，只读，不触发后台同步）
  Future<void> _loadAll() async {
    if (!_loggedIn) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final host = SiteStore.instance.host;
    final uid = context.read<AuthProvider>().uid;
    final pending = <_LibTab, Future<List<SocialSearchHit>>>{
      for (final tab in _LibTab.values)
        if (tab.types != null && tab != _LibTab.search)
          tab: SocialLibraryService.instance.search(
            host: host,
            viewerUid: uid,
            query: '',
            types: tab.types!,
          ),
    };
    final results = <_LibTab, List<SocialSearchHit>>{};
    for (final entry in pending.entries) {
      results[entry.key] = await entry.value;
    }
    if (!mounted) return;
    setState(() {
      _hits.addAll(results);
      _loading = false;
    });
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() => _query = value);
      unawaited(_runSearch());
    });
  }

  /// 搜索 tab：types 为空 = 全部（仍只读本地库）
  Future<void> _runSearch() async {
    if (!_loggedIn) return;
    setState(() => _searching = true);
    final hits = await SocialLibraryService.instance.search(
      host: SiteStore.instance.host,
      viewerUid: context.read<AuthProvider>().uid,
      query: _query,
    );
    if (!mounted) return;
    setState(() {
      _searchHits = hits;
      _searching = false;
    });
  }

  /// 点条目 → 生成插入文本，关闭面板交回编辑器决定落点（面板不做插入）
  void _insertHit(SocialSearchHit hit) {
    final text = hit.kind == SocialHitKind.user
        ? socialUserMention(hit.title)
        : socialThreadQuote(
            baseUrl: SiteStore.instance.baseUrl,
            tid: hit.id,
            title: hit.title,
          );
    Navigator.of(context).pop({'action': 'insert', 'text': text});
  }

  /// 浏览记录标题：按「设置 → 历史记录」的标题格式模板渲染
  String _historyTitle(BrowseRecord record) {
    final settings = context.read<SettingsProvider>();
    final template = record.type == 'thread'
        ? settings.historyTitleFormatThread
        : settings.historyTitleFormatUser;
    return record.displayTitle(template);
  }

  /// 浏览记录 → 插入文本：帖子按 tid 拼站内绝对地址，缺 tid 时退回记录里的 url
  void _insertHistory(BrowseRecord record) {
    final title = _historyTitle(record);
    final String text;
    if (record.type == 'user') {
      final nickname = record.info['nickname']?.toString() ?? '';
      text = socialUserMention(nickname.isNotEmpty ? nickname : title);
    } else {
      final tid = record.info['tid']?.toString() ?? '';
      text = tid.isNotEmpty
          ? socialThreadQuote(
              baseUrl: SiteStore.instance.baseUrl,
              tid: tid,
              title: title,
            )
          : '[url=${record.info['url'] ?? ''}]$title[/url]';
    }
    Navigator.of(context).pop({'action': 'insert', 'text': text});
  }

  @override
  Widget build(BuildContext context) => _buildPanel();
}
