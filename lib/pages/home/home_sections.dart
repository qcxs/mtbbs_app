part of 'home_page.dart';

/// 首页区块构建参数（避免把 `_refreshCounter`、settings 等散在闭包里）
class _HomeSectionArgs {
  const _HomeSectionArgs({
    required this.context,
    required this.settings,
    required this.refreshSeed,
  });

  final BuildContext context;
  final SettingsProvider settings;

  /// 下拉刷新计数：排行 / RSS 用它作 key，刷新时重建
  final int refreshSeed;
}

/// 区块 id → 内容构建器。
///
/// 新增区块：这里加一项，并在 `kHomeSectionDefaults` 加一条默认定义；
/// `test/widgets/home_sections_registry_test.dart` 会校验两边 id 一致，
/// 漏加不会变成首页空白区块。
final Map<String, Widget Function(_HomeSectionArgs)> _homeSectionBuilders = {
  'shortcuts': (args) => _ShortcutGrid(
    links: args.settings.shortcutLinks.where((e) => e.visible).toList(),
  ),
  'forums': (args) => const _ForumList(),
  'rank': (args) => RanklistSection(key: ValueKey('rank_${args.refreshSeed}')),
  'rss': (args) => RssSection(key: ValueKey('rss_${args.refreshSeed}')),
};

/// 区块标题右侧的管理入口（没有则不显示）
final Map<String, Widget Function(_HomeSectionArgs)> _homeSectionTrailing = {
  'shortcuts': (args) => _SectionEditButton(
    tooltip: '管理快捷链接',
    onPressed: () => ShortcutLinksDialog.show(args.context, args.settings),
  ),
  'forums': (args) => _SectionEditButton(
    tooltip: '管理版块',
    onPressed: () => ForumManagement.showPicker(args.context, args.settings),
  ),
  // 排行区块的入口按钮：跳到独立的「用户排行」页
  'rank': (args) => IconButton(
    icon: const Icon(Icons.emoji_events_outlined, size: 18),
    tooltip: '用户排行榜',
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    onPressed: () => args.context.push('/ranklist'),
  ),
};

/// 已注册构建器的区块 id（仅供测试校验与默认定义一一对应）
Set<String> get homeSectionBuilderIds => _homeSectionBuilders.keys.toSet();
