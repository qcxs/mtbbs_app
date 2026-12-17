import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mtbbs/core/app/nav/tab_retap.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/config/notice_config.dart';
import 'package:mtbbs/core/app/notice/unread_center.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:mtbbs/widgets/common/action_bar/app_action_registry.dart';
import 'package:mtbbs/widgets/common/action_bar/responsive_action_bar.dart';
import 'package:mtbbs/models/settings/settings_defaults.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/pages/message/message_pm_tab.dart';
import 'package:mtbbs/pages/message/message_mypost_tab.dart';
import 'package:mtbbs/pages/message/message_notice_tab.dart';

/// 消息页面 — 私人消息 + `do=notice` 的各提醒分组
///
/// 路径: /message
/// 分组与顺序来自 [noticeGroups]（唯一数据源）：新增一类提醒只需在配置里加一行，
/// 这里自动多出一个 Tab。
/// 每个 Tab 独立管理加载状态和分页，各自封装在独立的 Widget 中。
/// AppBar 由 AppShell 提供，此处只返回内容体。
class MessagePage extends StatefulWidget {
  const MessagePage({super.key, this.activeTab, this.tabIndex = 1});

  /// 当前可见的主 Tab 下标（IndexedStack 会缓存全部 Tab 页面，
  /// 本页必须据此判断自己是否真的在屏幕上）。
  ///
  /// 为空表示独立打开（非主壳缓存），始终视为可见。
  final ValueListenable<int>? activeTab;

  /// 消息页在主 Tab 中的下标
  final int tabIndex;

  @override
  State<MessagePage> createState() => _MessagePageState();
}

/// 未读分组前移：**第 1 项固定**，其余「有未读」稳定前置（保持原相对顺序）。
///
/// 第 1 项是默认进入项，位置一变用户感知最强；新消息只需要保证不被藏在
/// 横向滚动区外，因此只重排第 1 项之后的 Tab。
@visibleForTesting
List<NoticeType> prioritizeUnreadTabs(
  List<NoticeType> tabs,
  bool Function(NoticeType tab) isUnread,
) {
  if (tabs.length < 2) return tabs;
  final unread = <NoticeType>[];
  final read = <NoticeType>[];
  for (final tab in tabs.skip(1)) {
    (isUnread(tab) ? unread : read).add(tab);
  }
  return [tabs.first, ...unread, ...read];
}

/// 私信列表是否需要重新拉取。
///
/// 只在"**出现了新的**未读会话"时重拉（新私信 → 列表里还没有这个会话）；
/// 读取导致集合变小则不用——那一行红点由 [UnreadCenter] 派生，自己会消失。
/// 探测只给出布尔（模板拿不到会话 uid）时，用 false→true 的跃变兜底。
@visibleForTesting
bool pmListNeedsReload({
  required Set<String> previousUids,
  required Set<String> currentUids,
  required bool wasUnread,
  required bool isUnread,
}) {
  if (currentUids.difference(previousUids).isNotEmpty) return true;
  return !wasUnread && isUnread && currentUids.isEmpty;
}

class _MessagePageState extends State<MessagePage>
        // 消息页会随"站点实际视图"增删**重建 TabController**（见 [_syncTabController]），
        // 需要支持多个 ticker —— SingleTickerProviderStateMixin 只允许一个，
        // 第二次创建会直接抛 "multiple tickers were created"。
        with
        TickerProviderStateMixin {
  late TabController _tabCtl;

  /// 主动探测进行中（按钮转圈）
  bool _checking = false;

  /// 分组页重建计数：手动刷新、或"探测发现新消息→子类型数据过期"时 +1，
  /// 通过 widget key 整体重建当前分组页（重新拉取）。
  int _reloadTick = 0;

  /// 已消费的 [UnreadCenter.dropRevision]
  int _lastDropRev = 0;

  /// 后台期间攒下的"需要重建拉取"标记，等本页真正可见时再执行。
  ///
  /// 不可见的消息页若因未读探测（`_dropStaleSubtypeCounts`）而重新请求
  /// `do=notice`，服务端会把提醒置为已读 —— 表现为用户还在导读/首页时
  /// 消息 Tab 的小红点闪一下就被清掉。因此后台只记账、不重建。
  bool _pendingReload = false;

  /// 私信 Tab 重建计数：出现**新的**未读会话时 +1，让私信列表重新拉取，
  /// 否则"Tab 亮了红点、列表里却没有这个会话"（私信列表页非破坏性，可放心重拉）。
  int _pmReloadTick = 0;
  bool _pendingPmReload = false;
  Set<String> _knownPmUids = const {};
  bool _wasPmUnread = false;

  bool get _isActive =>
      widget.activeTab == null || widget.activeTab!.value == widget.tabIndex;

  /// 主 Tab 切换：回到消息页时解除结构冻结；若后台攒了重建标记，此时才真正重建拉取
  void _onActiveChanged() {
    if (!mounted || !_isActive) return;
    if (_pendingReload) {
      _pendingReload = false;
      _reloadTick++;
    }
    if (_pendingPmReload) {
      _pendingPmReload = false;
      _pmReloadTick++;
    }
    // 重新按最新未读计算 Tab 顺序（后台期间冻结了结构）
    setState(() {});
  }

  /// 重复点击「消息」Tab：整体没有统一主列表（各分组页各有自己的），故直接刷新当前分组
  late final Future<void> Function() _reTap = () async => _refreshCurrentTab();

  @override
  void initState() {
    super.initState();
    TabReTap.instance.register('/message', _reTap);
    UnreadCenter.instance.addListener(_onUnreadChanged);
    widget.activeTab?.addListener(_onActiveChanged);
    _tabCtl = TabController(length: _tabs.length, vsync: this);
    _tabCtl.addListener(_onTabChanged);
  }

  @override
  void dispose() {
    TabReTap.instance.unregister('/message', _reTap);
    _tabCtl.removeListener(_onTabChanged);
    UnreadCenter.instance.removeListener(_onUnreadChanged);
    widget.activeTab?.removeListener(_onActiveChanged);
    _tabCtl.dispose();
    super.dispose();
  }

  /// 记录一次 Tab 使用（「常用项自动前排」用）。跳跃过程中不记，稳定后记一次。
  void _onTabChanged() {
    if (_tabCtl.indexIsChanging) return;
    // 使用最近一次 build 实际渲染的顺序（未读前移后与 _tabs 可能不同）
    final tabs = _displayTabs;
    final i = _tabCtl.index;
    if (i < 0 || i >= tabs.length) return;
    unawaited(
      context.read<SettingsProvider>().recordTabUsage(
        kTabUsageNotice,
        tabs[i].id,
      ),
    );
  }

  /// 主动探测未读：绕过 [UnreadCenter] 内部 5 分钟节流立刻拉一次。
  ///
  /// 除测试方便外，它也是"立即刷新"的入口——平时的检查只在冷启动/回前台/
  /// 返回主壳/切 Tab 时触发（最多 5 分钟一次）。
  Future<void> _probeNotices() async {
    if (_checking) return;
    if (!context.read<AuthProvider>().isLoggedIn) {
      showToast('请先登录');
      return;
    }
    setState(() => _checking = true);
    await UnreadCenter.instance.check(force: true);
    if (!mounted) return;
    setState(() => _checking = false);
    final c = UnreadCenter.instance;
    final total = c.probeNoticeTotal;
    if (total == 0 && !c.pmUnread) {
      showToast('暂无新提醒');
    } else {
      showToast('未读提醒 $total 条${c.pmUnread ? '，有新私信' : ''}');
    }
  }

  /// 站点实际有的提醒视图（未同步前回退配置）
  List<NoticeType> get _availableViews {
    final c = UnreadCenter.instance;
    if (c.synced) return c.views;
    return [for (final g in noticeGroups) NoticeType(g.id, g.label)];
  }

  /// Tab 顺序的"冻结键"（用户设置 / 站点视图变化时才重排）
  String _tabOrderKey = '';
  List<NoticeType> _orderedTabs = const [];

  /// 最近一次 build 实际使用的顺序（= TabController 下标对应的列表）。
  /// 未读前移会改变它，因此不能再用 [_tabs] 直接换算下标。
  List<NoticeType> _displayTabs = const [];

  /// TabBarView 的重建代次（作为它的 key，变化即整体重建 PageView）。
  ///
  /// PageView 的子页按**位置**复用（TabBarView 会给 children 加上下标 key），
  /// 所以重排后「当前页下标上的 Tab」会换人：旧槽位被原地改写成另一个分组页，
  /// 新 State 的 `initState` 立刻请求 `do=notice`，把用户**没点开**的提醒
  /// 误置已读（未读前移 + 返回消息页时最易复现）。
  /// 因此只要当前页下标上的 Tab id 变了，就换 key 让 PageView 连 PageController
  /// 一起重建，初始页直接落在保住的选中项上——只挂载选中页，不碰其它分组。
  int _tabViewEpoch = 0;

  /// 消息页 Tab 列表：用户设置（顺序/显隐）+ 站点实际有的视图 + 常用项自动前排。
  ///
  /// - `pm` = 私信，恒可用
  /// - 设置里没有、站点新出现的视图 → 追加在后面（否则会"看不见"）
  /// - 「常用项自动前排」只重排**第 1 项之后**的（第 1 项是默认进入项，固定）；
  ///   且顺序**在挂载/设置变化时冻结**：否则点一下就把自己顶上来，
  ///   Tab 栏会在手指底下跳；累计的使用次数在下次进入时生效
  List<NoticeType> get _tabs {
    final s = context.read<SettingsProvider>();
    final available = _availableViews;
    final byId = <String, NoticeType>{
      'pm': const NoticeType('pm', '我的消息'),
      for (final t in available) t.id: t,
    };
    final setting = [
      for (final id in s.noticeTabOrder)
        if (byId.containsKey(id)) id,
    ];
    final base = [
      ...setting,
      for (final t in available)
        if (!setting.contains(t.id)) t.id,
    ];
    final key = '${base.join(',')}|${s.autoFrequentTabs}';
    if (key != _tabOrderKey) {
      _tabOrderKey = key;
      _orderedTabs = [
        for (final id in s.orderedTabIds(kTabUsageNotice, base)) byId[id]!,
      ];
    }
    return _orderedTabs;
  }

  /// 手动刷新当前分组：换 key 重建（重新拉取，回到站点默认子类型），
  /// 并顺带对一次未读 —— **自动探测与手动刷新并存**。
  void _refreshCurrentTab() {
    setState(() {
      _reloadTick++;
      _pmReloadTick++;
    });
    unawaited(UnreadCenter.instance.check(force: true));
  }

  /// 未读中心变化：视图增删 / 子类型计数变化 / 私信未读变化 → 触发相应重建。
  ///
  /// **不在通知回调里创建 TabController**：各分组页会把各自的页面导航同步进
  /// [UnreadCenter]，集合可能在不同页之间 5/6 交替；若在这里按"当前长度"
  /// 建控制器，会与随后 build 实际用的 Tab 列表脱节。长度对齐统一交给
  /// [build] 里的 [_syncTabController]。
  void _onUnreadChanged() {
    if (!mounted) return;
    final c = UnreadCenter.instance;
    _checkNewPmConversations(c);
    if (c.dropRevision != _lastDropRev) {
      _lastDropRev = c.dropRevision;
      if (_isActive) {
        // 正在看消息页：子类型计数已过期，重建当前分组并重新拉取
        _reloadTick++;
      } else {
        // 在其它主 Tab（如导读/首页）：只记账。绝不在这里重建——
        // IndexedStack 里不可见的消息页一旦重新请求 do=notice，
        // 服务端就会把那批提醒置为已读，徽标随之被"自动清掉"
        _pendingReload = true;
      }
    }
    setState(() {});
  }

  /// 新私信会话 → 重建私信列表（私信列表页非破坏性，重拉安全）。
  void _checkNewPmConversations(UnreadCenter c) {
    final needsReload = pmListNeedsReload(
      previousUids: _knownPmUids,
      currentUids: c.pmUnreadUids,
      wasUnread: _wasPmUnread,
      isUnread: c.pmUnread,
    );
    _knownPmUids = {...c.pmUnreadUids};
    _wasPmUnread = c.pmUnread;
    if (!needsReload) return;
    if (_isActive) {
      _pmReloadTick++;
    } else {
      _pendingPmReload = true;
    }
  }

  /// 保证 TabController 的长度与顺序 == 当前 Tab 列表（在 [build] 里调用）。
  ///
  /// 视图增删（不同分组页同步来的导航集合可能 5/6 交替）会改长度；未读前移会改
  /// 顺序。两者都必须**按 id 找回当前选中的 Tab**，否则 TabBar/TabBarView 会
  /// 长度不匹配，或内容跟着下标漂到别的分组。旧控制器延迟到帧末再 dispose，
  /// 避免仍被本帧使用。
  TabController _syncTabController(List<NoticeType> tabs) {
    final length = tabs.length;
    if (length == 0) {
      _displayTabs = tabs;
      return _tabCtl;
    }

    final old = _tabCtl;
    // 上一帧的顺序（首次 build 时 _displayTabs 还是空，按新列表处理）
    final previous = _displayTabs.isEmpty ? tabs : _displayTabs;
    // 当前页下标上换了分组 → 旧槽位会被原地改写，必须重建 PageView
    // （见 [_tabViewEpoch]）。下标越界（视图被删）同理。
    if (old.index >= 0 && old.index < previous.length) {
      if (old.index >= tabs.length ||
          previous[old.index].id != tabs[old.index].id) {
        _tabViewEpoch++;
      }
    }
    final selectedId = old.index >= 0 && old.index < previous.length
        ? previous[old.index].id
        : '';
    final found = selectedId.isEmpty
        ? -1
        : tabs.indexWhere((t) => t.id == selectedId);
    final target = found >= 0 ? found : old.index.clamp(0, length - 1);

    _displayTabs = tabs;
    if (old.length == length && old.index == target) return old;

    old.removeListener(_onTabChanged);
    _tabCtl = TabController(length: length, vsync: this, initialIndex: target);
    _tabCtl.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    return _tabCtl;
  }

  /// 视图 → 页面。我的帖子有「预览 / 回复」等额外能力，单独实现；
  /// 其余视图（坛友互动 / 系统提醒 / 管理工作 / 应用提醒）共用同一份列表实现。
  ///
  /// key 里带重建代次：手动刷新 / 子类型数据过期 → [_reloadTick]；
  /// 出现新私信会话 → [_pmReloadTick]（列表要重新拉取才看得到新会话）。
  Widget _tabPage(NoticeType t) {
    if (t.id == 'pm') return PmTab(key: ValueKey('pm#$_pmReloadTick'));
    final key = ValueKey('${t.id}#$_reloadTick');
    if (t.id == 'mypost') return MypostTab(key: key);
    return NoticeTab(key: key, view: t.id, emptyText: '暂无${t.label}');
  }

  /// Tab 标签；有未读时叠加徽标（数字封顶 99+）
  Widget _tabLabel(String label, int count) {
    if (count <= 0) return Tab(text: label);
    return Tab(
      child: Badge(
        label: Text(count > 99 ? '99+' : '$count'),
        child: Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // 未读的**唯一**读口：组计数（子类型求和优先）、子类型计数、私信未读
    final unread = context.watch<UnreadCenter>();
    final enabled = context.watch<SettingsProvider>().noticeCheckEnabled;
    // 一级 Tab：第 1 项固定；其余「有未读」的稳定前移，避免藏在横向滚动区外
    final baseTabs = _tabs;
    // 后台（IndexedStack 中不可见）时冻结上次的结构：未读计数变化会引起重排，
    // 重排会让 PageView 重新挂载当前分组页 → 请求 do=notice 把提醒误置已读。
    // 回到消息页（_isActive）时再按最新未读重新计算。
    final tabs = (!_isActive && _displayTabs.isNotEmpty)
        ? _displayTabs
        : (enabled
              ? prioritizeUnreadTabs(
                  baseTabs,
                  (t) => t.id == 'pm'
                      ? unread.pmUnread
                      : unread.noticeCount(t.id) > 0,
                )
              : baseTabs);
    // 数量或顺序都可能变化 → 先对齐控制器（保留当前选中 Tab）再交给 TabBarView
    final tabCtl = _syncTabController(tabs);
    return Column(
      children: [
        Container(
          color: cs.surface,
          child: Row(
            children: [
              Expanded(
                child: TabBar(
                  controller: tabCtl,
                  // 顶栏有 5 个分组，窄屏放不下 → 横向可滚动
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  labelColor: cs.onSurfaceVariant,
                  unselectedLabelColor: cs.onSurfaceVariant,
                  indicatorColor: cs.onSurfaceVariant,
                  tabs: [
                    for (final t in tabs)
                      t.id == 'pm'
                          // 私信只知"有/无"，故用红点（无数字）
                          ? Tab(
                              child: Badge(
                                isLabelVisible: enabled && unread.pmUnread,
                                child: Text(t.label),
                              ),
                            )
                          : _tabLabel(
                              t.label,
                              enabled ? unread.noticeCount(t.id) : 0,
                            ),
                  ],
                ),
              ),
              ResponsiveActionBar(
                slot: ActionSlot.message,
                // 全局功能按配置显示
                optionalActions: kGlobalActions.values.toList(growable: false),
                actions: [
                  // 主动探测：绕过 5 分钟节流立刻检查一次（方便测试，也是"立即刷新"入口）
                  ActionSpec(
                    id: 'message_probe',
                    label: '立即检查新提醒',
                    icon: Icons.notifications_active_outlined,
                    canInline: true,
                    enabled: (_) => !_checking,
                    inlineBuilder: (_) => _checking
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : null,
                    onTap: (_) => _probeNotices(),
                  ),
                  // 手动刷新当前分组（重新拉取页面内容；与"自动探测未读"并存）
                  ActionSpec(
                    id: 'message_refresh',
                    label: '刷新当前分组',
                    icon: Icons.refresh,
                    canInline: true,
                    onTap: (_) => _refreshCurrentTab(),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            // 顺序变化（当前下标换了分组）时整体重建，避免旧槽位被改写成
            // 别的分组页并触发一次"未看先已读"的请求（见 [_tabViewEpoch]）。
            key: ValueKey<int>(_tabViewEpoch),
            controller: tabCtl,
            // 一级 Tab（我的消息 / 我的帖子…）**只点击切换**，不响应左右滑动；
            // 滑动留给分组内的二级子类型（帖子 / 评分 / 点评…，见 message_mypost_tab）。
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final t in tabs) _tabPage(t)],
          ),
        ),
      ],
    );
  }
}
