import 'package:mtbbs/config/notice_config.dart';
import 'package:mtbbs/core/app/runtime/default_config.dart';
import 'package:mtbbs/models/managed_item.dart';

/// 导读 Tab 默认 id（顺序即默认顺序）
const List<String> kDefaultGuideTabIds = [
  'newthread',
  'hot',
  'new',
  'digest',
  'sofa',
];

/// 导读 Tab 显示名
const Map<String, String> kSettingsTabLabels = {
  'newthread': '最新发表',
  'hot': '热门',
  'new': '最新回复',
  'digest': '精华',
  'sofa': '抢沙发',
  'my': '我的帖子',
};

/// 首页区块默认定义
const List<Map<String, dynamic>> kHomeSectionDefaults = [
  {'id': 'shortcuts', 'name': '快捷链接', 'visible': true, 'expanded': true},
  {'id': 'forums', 'name': '版块', 'visible': true, 'expanded': true},
  {'id': 'rank', 'name': '帖子排行', 'visible': true, 'expanded': true},
  {'id': 'rss', 'name': 'RSS 订阅', 'visible': false, 'expanded': false},
];

/// 合法首页区块 id
Set<String> get homeSectionIds => {
  for (final d in kHomeSectionDefaults) d['id'] as String,
};

/// 默认导读 Tab（全量含可见性）
List<ManagedItem> defaultGuideTabs() => [
  for (final id in kDefaultGuideTabIds)
    ManagedItem(id: id, name: kSettingsTabLabels[id] ?? id),
];

/// 默认首页区块
List<ManagedItem> defaultHomeSections() => [
  for (final d in kHomeSectionDefaults)
    ManagedItem(
      id: d['id'] as String,
      name: d['name'] as String,
      visible: d['visible'] as bool,
      data: {'expanded': d['expanded'] as bool},
    ),
];

/// 默认消息页 Tab
List<ManagedItem> defaultNoticeTabs() => [
  const ManagedItem(id: 'pm', name: '我的消息'),
  for (final g in noticeGroups) ManagedItem(id: g.id, name: g.label),
];

/// 合法消息页 Tab id
Set<String> get noticeTabIds => {'pm', for (final g in noticeGroups) g.id};

/// Windows 自绘标题栏的全局功能按钮默认定义（顺序 + 默认显隐）
///
/// 只声明「有哪些动作、叫什么」；点击行为在
/// `widgets/common/action_bar/app_action_registry.dart` 的注册表里
/// （models 层不依赖 UI）。
const List<Map<String, dynamic>> kTitleBarActionDefaults = [
  {'id': 'mcp', 'name': 'MCP 服务', 'visible': true},
  {'id': 'settings', 'name': '设置', 'visible': true},
  {'id': 'search', 'name': '搜索', 'visible': true},
  {'id': 'post', 'name': '发帖', 'visible': true},
  {'id': 'site', 'name': '切换站点', 'visible': true},
  {'id': 'account', 'name': '切换账号', 'visible': true},
];

/// 合法标题栏动作 id
Set<String> get titleBarActionIds => {
  for (final d in kTitleBarActionDefaults) d['id'] as String,
};

/// 默认标题栏按钮（全量含可见性）
List<ManagedItem> defaultTitleBarItems() =>
    _managedFrom(kTitleBarActionDefaults);

/// 内容页顶栏的**通用动作**（所有内容页共享，见 `PageActions`）
const List<Map<String, dynamic>> kContentPageCommonActions = [
  {'id': 'refresh', 'name': '刷新', 'visible': true},
  {'id': 'search', 'name': '搜索', 'visible': true},
  {'id': 'copyLink', 'name': '复制链接', 'visible': true},
  {'id': 'openBrowser', 'name': '在浏览器中打开', 'visible': true},
  {'id': 'mcp', 'name': 'MCP 服务', 'visible': true},
  {'id': 'settings', 'name': '设置', 'visible': true},
];

/// 帖子详情页默认动作（`contentPage@thread`，含通用项，顺序即默认顺序）
const List<Map<String, dynamic>> kThreadPageActions = [
  {'id': 'refresh', 'name': '刷新', 'visible': true},
  {'id': 'search', 'name': '搜索', 'visible': true},
  {'id': 'copyLink', 'name': '复制链接', 'visible': true},
  {'id': 'read_later', 'name': '稍后再看', 'visible': true},
  {'id': 'openBrowser', 'name': '在浏览器中打开', 'visible': true},
  {'id': 'switch_version', 'name': '切换缓存版本', 'visible': true},
  {'id': 'mcp', 'name': 'MCP 服务', 'visible': true},
  {'id': 'reload_latest', 'name': '重新加载最新', 'visible': true, 'inline': false},
  {'id': 'codec_tool', 'name': '编解码工具', 'visible': true},
  {'id': 'view_cache', 'name': '查看历史缓存', 'visible': true},
  {'id': 'save_offline', 'name': '保存离线副本', 'visible': true},
  {'id': 'prev_thread', 'name': '上一篇', 'visible': true},
  {'id': 'next_thread', 'name': '下一篇', 'visible': true},
  {'id': 'post', 'name': '发帖', 'visible': false},
  {'id': 'settings', 'name': '设置', 'visible': true},
];

/// 个人空间（用户主页）默认动作（`contentPage@profile`，含通用项）
const List<Map<String, dynamic>> kProfilePageActions = [
  {'id': 'refresh', 'name': '刷新', 'visible': true},
  {'id': 'search', 'name': '搜索', 'visible': true},
  {'id': 'copyLink', 'name': '复制链接', 'visible': true},
  {'id': 'openBrowser', 'name': '在浏览器中打开', 'visible': true},
  {'id': 'read_later', 'name': '稍后再看', 'visible': true},
  {'id': 'mcp', 'name': 'MCP 服务', 'visible': true},
  {'id': 'save_image', 'name': '生成图片', 'visible': true},
  {'id': 'src_follow', 'name': '数据源：跟随浏览模式', 'visible': true},
  {'id': 'src_mobile', 'name': '数据源：移动版', 'visible': true},
  {'id': 'src_desktop', 'name': '数据源：桌面版', 'visible': true},
  {'id': 'prev_user', 'name': '上一个用户', 'visible': true},
  {'id': 'next_user', 'name': '下一个用户', 'visible': true},
  {'id': 'settings', 'name': '设置', 'visible': true},
];

/// 内容页**分组**默认配置（key 与 `ContentPageGroup.key` 对应；null = 通用）
Map<String, List<ManagedItem>> contentPageGroupDefaults() => {
  'thread': _managedFrom(kThreadPageActions),
  'profile': _managedFrom(kProfilePageActions),
};

/// 默认内容页动作（通用）
List<ManagedItem> defaultContentPageActions() =>
    _managedFrom(kContentPageCommonActions);

/// 槽位默认配置；key 可为 `contentPage@thread` 这类分组槽位，未知返回 null
List<ManagedItem>? actionSlotDefaults(String key) {
  final base = defaultActionSlots()[key];
  if (base != null) return base;
  final at = key.indexOf('@');
  if (at <= 0 || key.substring(0, at) != 'contentPage') return null;
  return contentPageGroupDefaults()[key.substring(at + 1)];
}

/// 槽位允许的动作 id（默认项 + 所有全局功能）
Set<String>? actionSlotAllowedIds(String key) {
  final defaults = actionSlotDefaults(key);
  if (defaults == null) return null;
  return {
    for (final item in defaults) item.id,
    ...titleBarActionIds,
  };
}

/// 编辑器顶栏默认动作（顺序 + 默认显隐）
const List<Map<String, dynamic>> kEditorActionDefaults = [
  {'id': 'editor_minimize', 'name': '最小化，去浏览', 'visible': true},
  {'id': 'editor_save', 'name': '手动保存', 'visible': true},
  {'id': 'editor_history', 'name': '编辑历史', 'visible': true},
  {'id': 'editor_markdown', 'name': '导入 Markdown', 'visible': true},
  {'id': 'editor_toolbar', 'name': '工具栏设置', 'visible': true},
  {'id': 'editor_info', 'name': '页面信息', 'visible': true},
  {'id': 'editor_browser', 'name': '在浏览器中打开', 'visible': true},
  {'id': 'editor_refresh', 'name': '刷新页面数据', 'visible': true},
];

/// 内置浏览器顶栏默认动作（顺序 + 默认显隐）
const List<Map<String, dynamic>> kBrowserActionDefaults = [
  {'id': 'browser_refresh', 'name': '刷新', 'visible': true},
  {'id': 'browser_intercept', 'name': 'URL 拦截', 'visible': true},
  {'id': 'browser_desktop', 'name': '桌面模式', 'visible': true},
  {'id': 'browser_copyUrl', 'name': '复制链接', 'visible': true},
  {'id': 'browser_openExternal', 'name': '用外部浏览器打开', 'visible': true},
  {'id': 'browser_clearCache', 'name': '清除缓存', 'visible': true},
  // 与全局「设置」是同一个入口；逃生阀开启时由 pinnedActionIds 强制常驻
  {'id': 'settings', 'name': '设置', 'visible': true},
  {'id': 'browser_exit', 'name': '退出浏览器', 'visible': true},
  // 全局功能
  {'id': 'mcp', 'name': 'MCP 服务', 'visible': true},
];

/// 消息页顶栏默认动作（顺序 + 默认显隐）
const List<Map<String, dynamic>> kMessageActionDefaults = [
  {'id': 'message_probe', 'name': '立即检查新提醒', 'visible': true},
  {'id': 'message_refresh', 'name': '刷新当前分组', 'visible': true},
  {'id': 'search', 'name': '搜索', 'visible': true},
];

List<ManagedItem> _managedFrom(List<Map<String, dynamic>> defaults) => [
  for (final d in defaults)
    ManagedItem(
      id: d['id'] as String,
      name: d['name'] as String,
      visible: d['visible'] as bool,
      // 默认就带"仅菜单/允许外露"覆盖（如帖子页的"重新加载最新"）
      data: d['inline'] is bool ? {'inline': d['inline'] as bool} : null,
    ),
];

/// 动作条各槽位的默认配置（key 与 `ActionSlot.key` 对应）
Map<String, List<ManagedItem>> defaultActionSlots() => {
  'titleBar': defaultTitleBarItems(),
  'contentPage': defaultContentPageActions(),
  'editor': _managedFrom(kEditorActionDefaults),
  'browser': _managedFrom(kBrowserActionDefaults),
  'message': _managedFrom(kMessageActionDefaults),
};

/// 默认常用语
List<ManagedItem> defaultQuickReplies() {
  final fromConfig = DefaultConfig.instance.quickReplies;
  if (fromConfig.isNotEmpty) return fromConfig;
  return const [
    ManagedItem(id: 'qr_thanks', name: '感谢分享'),
    ManagedItem(id: 'qr_hidden', name: '看看隐藏'),
    ManagedItem(id: 'qr_awesome', name: '论坛有你更精彩'),
  ];
}

/// 常用语显示文本长度上限
const int kQuickReplyMaxLength = 100;

/// 常用语插入内容长度上限
const int kQuickReplyInsertMaxLength = 500;

/// 「常用项自动前排」作用域 key
const String kTabUsageGuide = 'guide';
const String kTabUsageNotice = 'notice';
