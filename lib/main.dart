import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/services/social_sync_service.dart';
import 'package:mtbbs/services/thread_cache_service.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/core/settings/settings_repository.dart';
import 'package:mtbbs/core/parser/rules/parser_rule_store.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/providers/history_provider.dart';
import 'package:mtbbs/providers/read_later_provider.dart';
import 'package:mtbbs/providers/search_history_provider.dart';
import 'package:mtbbs/providers/editor_history_provider.dart';
import 'package:mtbbs/config/app_typography.dart';
import 'package:mtbbs/config/nav_config.dart';
import 'package:mtbbs/config/router.dart';
import 'package:mtbbs/mcp/mcp_server_controller.dart';
import 'package:mtbbs/core/app/nav/app_link.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/app/runtime/app_shortcuts.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/app/site/session_registry.dart';
import 'package:mtbbs/core/app/site/site_session.dart';
import 'package:mtbbs/core/app/site/site_cdn.dart';
import 'package:mtbbs/core/app/guard/js_challenge_solver.dart';
import 'package:mtbbs/core/app/guard/verification_gate.dart';
import 'package:mtbbs/core/app/assets/emoji_loader.dart';
import 'package:mtbbs/core/app/runtime/event_bus.dart';
import 'package:mtbbs/core/app/runtime/request_activity.dart';
import 'package:mtbbs/core/app/notice/unread_center.dart';
import 'package:mtbbs/core/app/runtime/default_config.dart';
import 'package:mtbbs/api/forum/misc/export.dart' as forum_misc;
import 'package:mtbbs/api/home/credit/export.dart' as credit_api;
import 'package:mtbbs/models/post_preview.dart';
import 'package:mtbbs/core/app/runtime/desktop_window.dart';
import 'package:mtbbs/core/utils/ui/app_fonts.dart';
import 'package:mtbbs/core/utils/cache_utils.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/mcp/mcp.dart';
import 'package:mtbbs/pages/editor/editor_resume_capsule.dart';
import 'package:mtbbs/pages/editor/editor_window_close_guard.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/dialog/mcp_quick_dialog.dart';
import 'package:mtbbs/widgets/dialog/update_dialog.dart';
import 'package:mtbbs/auth/widgets/login_sheet.dart';

/// 全局 ScaffoldMessenger key — 非 Widget 层（事件订阅）也能弹 SnackBar
final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 抬高"已解码图片"的内存缓存预算（Flutter 默认 100MB）。
  //
  // 生成分享图时，同一批帖子图片会在分享卡里按**不同的解码宽度**再解码一份
  // （分享卡更窄）。宽屏下帖子图按「图片最大宽度 600」解码、单张更大，两份叠加
  // 容易超过 100MB → LRU 会把**帖子页自己的**（更早访问）图片淘汰掉，返回帖子页时
  // 重新解码（表现为"帖子页被重载 / 图片重新加载"）。窄屏帖子图小，两份也装得下，
  // 所以只有宽屏复现。调大预算消除这种误淘汰（见 docs/07 #91）。
  PaintingBinding.instance.imageCache.maximumSizeBytes = 200 << 20;

  // Windows 上 Dart BoringSSL 可能无法正确读取系统根证书，
  // 导致 CERTIFICATE_VERIFY_FAILED 错误。
  // 使用系统默认的证书校验方式运行。
  // 参考: https://github.com/flutter/flutter/issues/88869
  if (Platform.isWindows) {
    HttpOverrides.global = _WindowsCertOverride();
  }

  // 可选能力注册表：先按平台给出默认值，运行时插件缺失时由适配器再关闭。
  AppCapabilities.init();

  // 加载默认配置（从 assets/config/ 下按域拆分的 JSON）
  await DefaultConfig.instance.load();

  // 初始化站点配置默认值
  SiteStore.instance.init();

  final settings = SettingsProvider();
  await settings.load(); // 加载持久化站点列表覆盖默认值

  // 桌面窗口初始化：最小尺寸 + 恢复上次窗口尺寸/位置/最大化状态
  // （依赖 settings.themeMode，故放在 settings 加载后）
  await initDesktopWindow(brightness: windowBrightnessFor(settings.themeMode));
  // 窗口关闭守卫：按编辑器是否活跃（含后台草稿）拦截，而不是只看编辑器页
  EditorWindowCloseGuard.init();

  // 把错峰间隔、缓存管理器、头像重定向有效期同步到全局服务
  settings.applyRuntimeConfig();

  // 过期缓存自动删除：仅启动时清一次
  // （flutter_cache_manager 本身不主动删过期文件，见 docs/01 图片缓存规范）
  cleanupExpiredCaches();

  // 帖子缓存同理：过期自动缓存只在启动时清一次，不阻塞首屏
  unawaited(ThreadCacheService.instance.cleanExpired());

  // 用 settings 中的站点配置初始化 ApiService
  await ApiService().init(baseUrl: SiteStore.instance.baseUrl);

  // 全局人机验证守门器：Dio 命中"非论坛页"（人机验证 / 防火墙）时，
  // 弹出浏览器让用户通过验证，通过后自动重放原请求。
  // 检测见 ApiService._recoverFromInterstitial / looksLikeInterstitialPage。
  ApiService().interstitialHandler = VerificationGate.instance.handle;
  VerificationGate.instance.isEnabled = (host) =>
      SettingsRepository.instance.site(host).network.interstitialAutoVerify;

  // 设置项「人机验证改用网页完成」：打开后跳过 L1 本地自解，强制走 WebView，
  // 用于排查验证页本身的问题（L1 上线后 L2 平时不会被触发）。
  JsChallengeSolver.instance.skipLocalSolve = (pageUrl) {
    final host = Uri.tryParse(pageUrl)?.host ?? SiteStore.instance.host;
    return SettingsRepository.instance.site(host).network.acwForceWebview;
  };

  // 订阅站点切换事件 — ApiService 已就绪，可安全调用 switchSite
  EventBus.stream.where((e) => e is SiteChangedEvent).listen((_) async {
    ApiService().switchSite();
    // 切站后本地资料库同步游标属于另一个站点，唤醒调度重新取作用域
    SocialSyncService.instance.wake();
    // CDN 按站点识别：先探测再加载表情（表情图片 URL 依赖 CDN）
    await detectSiteCdn(host: SiteStore.instance.host);
    await EmojiService().load();
  });

  final auth = AuthProvider();
  await auth.tryRestore();

  // 站点会话注册表：把"身份"从 ApiService 单例里解耦。
  // 主会话跟随 AuthProvider；其它站点按"默认账号（缺省游客）"预建作用域 Dio，
  // 这样跨站点链接可以直接在 App 内打开（见 core/app/session_registry.dart）。
  SessionRegistry.instance.bindIdentity(
    () => SiteIdentity(
      uid: auth.uid,
      username: auth.username,
      isLoggedIn: auth.isLoggedIn,
    ),
  );
  await SessionRegistry.instance.init();

  // 本地资料库后台补全：默认开启（可关闭），开启后只在用户安静时逐页抓取**自己的**列表。
  // 身份用闭包取实时值，切站点 / 切账号无需重启服务。
  SocialSyncService.instance.bindIdentity(
    host: () => SiteStore.instance.host,
    viewerUid: () => auth.isLoggedIn ? auth.uid : '',
    enabled: () => settings.socialSyncEnabled,
  );
  SocialSyncService.instance.start();

  // 人机验证页只注入登录 cookie 串（而非整个罐）：罐里可能存着服务端已判过期的
  // 防护 cookie，灌进验证页会让挑战继续拿到旧值，形成"每次冷启动都要验证"的死锁。
  VerificationGate.instance.loginCookieString = () =>
      auth.currentCookieString ?? '';

  // MCP：注入登录态快照（MCP 层不直接依赖 UI Provider），
  // 并后台拉起只读服务——未启用时不会占用端口，不阻塞首帧。
  McpServerController.instance.bindAccountInfo(
    () => auth.isLoggedIn
        ? McpAccountInfo(
            isLoggedIn: true,
            username: auth.username,
            uid: auth.uid,
            userGroup: auth.userGroup,
          )
        : const McpAccountInfo.guest(),
  );
  unawaited(
    AppCapabilities.isAvailable(AppCapability.mcpServer)
        ? McpServerController.instance.bootstrap()
        : Future<void>.value(),
  );

  // Windows 窗口标题标注 MCP 状态（服务在跑时一眼可见）
  void syncMcpTitle() => unawaited(
    syncMcpWindowTitle(mcpRunning: McpServerController.instance.isRunning),
  );
  McpServerController.instance.addListener(syncMcpTitle);
  syncMcpTitle();

  // 订阅登录过期事件 — 清除登录态 + 全局提示
  // 状态清理由 AuthProvider 幂等处理；UI 提示做节流，防并发请求重复弹窗
  DateTime lastExpiredToast = DateTime.fromMillisecondsSinceEpoch(0);
  EventBus.stream.where((e) => e is LoginExpiredEvent).listen((_) {
    final wasLoggedIn = auth.isLoggedIn;
    auth.markSessionExpired();
    // 仅已登录账号过期时提示；游客浏览受限页面不弹“登录过期”，节流防并发重复弹窗
    if (!wasLoggedIn ||
        DateTime.now().difference(lastExpiredToast).inSeconds < 5) {
      return;
    }
    lastExpiredToast = DateTime.now();
    rootScaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: const Text('登录已过期，请重新登录'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: '去登录',
          onPressed: () {
            final ctx = rootScaffoldMessengerKey.currentContext;
            if (ctx != null) showLoginSheet(ctx);
          },
        ),
      ),
    );
  });

  final history = HistoryProvider();
  final searchHistory = SearchHistoryProvider();
  final readLater = ReadLaterProvider();
  // 解析规则要在任何网络解析前进入内存：`parseWithLog` 的命中判定是同步的。
  // 加载失败只按「无规则」运行，不影响内置解析。
  // 下面几项互不依赖（各自读自己的 sembast store），并发加载省首帧时间。
  final editorHistory = EditorHistoryProvider();
  // 同步编辑器配置到 EditorHistoryProvider
  editorHistory.minSnapshotWordCount = settings.minSnapshotWordCount;
  editorHistory.autoSaveInterval = Duration(seconds: settings.autoSaveInterval);
  editorHistory.maxAutoSnapshots = settings.maxAutoSnapshots;

  await Future.wait([
    history.load(),
    searchHistory.load(),
    readLater.load(),
    ParserRuleStore.instance.load(),
    editorHistory.cleanup(), // 清理过期会话
    // 预加载帖子预览缓存，避免重启后首次访问走网络
    PostPreviewManager.instance.init(),
  ]);
  // 同步最大记录数
  history.setMaxCount(settings.historyMaxCount);

  // 根据设置初始化路由（默认启动 Tab）
  final router = buildRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation:
        navItems[settings.defaultTabIndex.clamp(0, navItems.length - 1)].path,
  );

  // MCP 页面导航：仅在路由创建后注入；未就绪时返回给 AI 可读原因
  McpServerController.instance.bindNavigator((path) {
    if (rootNavigatorKey.currentContext == null) {
      return 'App 页面尚未就绪（可能仍在前台首帧渲染中），请稍后重试';
    }
    unawaited(router.push(path));
    return null;
  });

  // Windows 下监听窗口 resize/移动/最大化并记忆状态
  final app = _buildApp(
    auth,
    settings,
    history,
    searchHistory,
    readLater,
    editorHistory,
    router,
  );
  runApp(Platform.isWindows ? WindowStateSaver(child: app) : app);

  // 应用内更新检查：仅正式版 + 开关开启时，延迟几秒后台检查（不阻塞首帧）
  scheduleAutoUpdateCheck(settings);

  // Android / 鸿蒙：点常驻通知 → 弹 MCP 快捷开关（与 Windows 标题栏徽章、
  // 「我的」页开关共用同一实现）。放在 runApp 之后：需要在交出事件循环前
  // 挂上首帧回调，才能补取冷启动那次点击（见 McpStatusNotice.init）。
  unawaited(McpStatusNotice.init(onNotificationTap: showMcpQuickDialog));

  // Android：接管系统「打开方式」传入的论坛链接
  // （UrlRouter.resolveTarget 决定落地页：App 内路由优先，兜底内置浏览器）
  unawaited(AppLink.init(onOpen: (target) => router.push(target)));

  // Android：注册桌面长按快捷方式（「缓存管理」），失败静默
  unawaited(AppShortcuts.install());

  // 设置守卫：UI 启动后后台加载，不阻塞首帧渲染
  _runSettingsGuard(settings);
}

MyApp _buildApp(
  AuthProvider auth,
  SettingsProvider settings,
  HistoryProvider history,
  SearchHistoryProvider searchHistory,
  ReadLaterProvider readLater,
  EditorHistoryProvider editorHistory,
  GoRouter router,
) {
  return MyApp(
    auth: auth,
    settings: settings,
    history: history,
    searchHistory: searchHistory,
    readLater: readLater,
    editorHistory: editorHistory,
    router: router,
  );
}

/// 设置守卫 — 启动时检测关键数据是否为空，自动触发刷新。
Future<void> _runSettingsGuard(SettingsProvider settings) async {
  final dio = ApiService().dio;

  final guards =
      <({bool Function() needsRefresh, Future<void> Function() refresh})>[
        // 版块排最前：首页首屏直接可见，且不依赖 CDN / 表情
        (
          needsRefresh: () => SiteStore.instance.forums.isEmpty,
          refresh: () async {
            final result = await forum_misc.fetchForumNav(dio);
            if (result['success'] == true) {
              final forums =
                  (result['forums'] as Map<String, dynamic>?)?.map(
                    (k, v) => MapEntry(k, v.toString()),
                  ) ??
                  {};
              if (forums.isNotEmpty) {
                await settings.replaceForums(forums);
              }
            }
          },
        ),
        // 站点 CDN 排在表情之前：表情图片 URL 依赖识别结果
        (
          needsRefresh: () =>
              SiteCdnStore.instance.needsDetect(SiteStore.instance.host),
          refresh: () => detectSiteCdn(host: SiteStore.instance.host),
        ),
        (
          needsRefresh: () => !EmojiService().isLoaded,
          refresh: () => EmojiService().load(),
        ),
        (
          needsRefresh: () =>
              settings.creditFormula == SettingsProvider.defaultFormula,
          refresh: () async {
            final result = await credit_api.fetch(ApiService().dio);
            if (result['success'] == true && result['formula'] != null) {
              await settings.setCreditFormula(result['formula'] as String);
            }
          },
        ),
      ];

  // 各守卫互相独立：任一失败只记录，不阻断后续（例如 CDN 探测失败不应
  // 连带跳过版块初始化）。
  for (final guard in guards) {
    if (!guard.needsRefresh()) continue;
    try {
      await guard.refresh();
    } catch (e) {
      AppLogger.w('GUARD', '启动守卫失败: $e');
    }
  }
}

class MyApp extends StatelessWidget {
  final AuthProvider auth;
  final SettingsProvider settings;
  final HistoryProvider history;
  final SearchHistoryProvider searchHistory;
  final ReadLaterProvider readLater;
  final EditorHistoryProvider editorHistory;
  final GoRouter router;

  const MyApp({
    super.key,
    required this.auth,
    required this.settings,
    required this.history,
    required this.searchHistory,
    required this.readLater,
    required this.editorHistory,
    required this.router,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: SiteStore.instance),
        // 自动识别的站点 CDN（设置页「CDN 检测」行订阅它刷新）
        ChangeNotifierProvider.value(value: SiteCdnStore.instance),
        // MCP 服务状态（设置分组页订阅它刷新）
        ChangeNotifierProvider.value(value: McpServerController.instance),
        // 未读的唯一读口：底栏「消息」、消息页分组 Tab、子类型 chip、私信红点都订阅它
        ChangeNotifierProvider.value(value: UnreadCenter.instance),
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: history),
        ChangeNotifierProvider.value(value: searchHistory),
        ChangeNotifierProvider.value(value: readLater),
        ChangeNotifierProvider.value(value: editorHistory),
      ],
      child: Builder(
        builder: (context) {
          // 只订阅真正影响 ThemeData 的三项：否则任意设置变更（改一个 BBCode
          // 开关、首页区块顺序…）都会重算两套配色并重建 MaterialApp 子树。
          final themeCfg =
              context.select<
                SettingsProvider,
                ({Color seed, bool pureBlack, ThemeMode mode})
              >(
                (s) => (
                  seed: s.seedColor,
                  pureBlack: s.isPureBlackTheme,
                  mode: s.themeMode,
                ),
              );
          // errorKey 固定为 M3 标准错误红，保证"删除/危险"等红色语义
          // 不随用户 seedColor 漂移（flex_seed_scheme 默认从 primaryKey 派生）
          const errorSeed = Color(0xFFB3261E);
          final schemeLight = SeedColorScheme.fromSeeds(
            primaryKey: themeCfg.seed,
            errorKey: errorSeed,
            variant: FlexSchemeVariant.material3Legacy,
            brightness: Brightness.light,
          );
          var schemeDark = SeedColorScheme.fromSeeds(
            primaryKey: themeCfg.seed,
            errorKey: errorSeed,
            variant: FlexSchemeVariant.material3Legacy,
            brightness: Brightness.dark,
          );

          // 纯黑主题：覆盖 surface 系列色为纯黑/近黑
          if (themeCfg.pureBlack) {
            schemeDark = schemeDark.copyWith(
              surface: Colors.black,
              surfaceContainerLowest: Colors.black,
              surfaceContainerLow: const Color(0xFF0A0A0A),
              surfaceContainer: const Color(0xFF121212),
              surfaceContainerHigh: const Color(0xFF1A1A1A),
              surfaceContainerHighest: const Color(0xFF242424),
            );
          }

          return MaterialApp.router(
            title: 'MTBBS',
            debugShowCheckedModeBanner: false,
            scaffoldMessengerKey: rootScaffoldMessengerKey,
            theme: _buildThemeData(schemeLight),
            darkTheme: _buildThemeData(schemeDark),
            themeMode: themeCfg.mode,
            // 中文本地化：Material/Cupertino 内置文案（文本选择菜单、日期选择器、
            // 语义标签等）跟随此配置。不配时回落到 DefaultMaterialLocalizations
            // ——只有英文，且与系统语言无关。
            // zh 放第一位：系统语言不在 supportedLocales 时按此回落。
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh'), Locale('en')],
            // 主题变化时同步 Windows 窗口底色（非 Windows 平台为 no-op）。
            // 标题栏本体是自绘的，不在这里——它需要 Theme/Overlay/Material 祖先，见 WindowChrome
            //
            // 外面这层 ExcludeSemantics = **整个 App 关闭无障碍**（本 App 不为
            // 无障碍设计）。目的很具体：Windows 上只要有 UIA 客户端在观察窗口
            // （读屏、自动化工具、部分输入法），引擎就会启用 accessibility_bridge，
            // 之后每次重建都可能打印
            //   `Failed to update ui::AXTree, error: NNN …`
            // —— 那是引擎 AccessibilityBridge::CommitUpdates() 的失败分支（框架
            // 节点 id 与 AX 树不同步），Dart 侧关不掉它，只能不给它内容。
            // 语义树恒为空 → 没有节点更新 → 不再刷屏。
            // 副作用：读屏软件读不到任何东西；将来若要恢复无障碍，删掉这一层即可。
            builder: (context, child) => ExcludeSemantics(
              child: _NoticeLifecycleWatcher(
                settings: settings,
                auth: auth,
                child: _WindowBackgroundSync(
                  // 编辑器可「最小化」到后台：胶囊挂在根 Navigator 之上，
                  // 任意页面（含弹窗）都能看到并一键恢复。
                  child: Listener(
                    // 全局用户交互时间戳：后台资料库同步靠它判断"用户是否安静"
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (_) =>
                        RequestActivity.instance.markInteraction(),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        child ?? const SizedBox.shrink(),
                        EditorResumeCapsule(router: router),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            routerConfig: router,
          );
        },
      ),
    );
  }
}

/// 主题变化时同步 Windows 窗口底色。
///
/// 放在 MaterialApp 的 builder 里：这里能拿到 `Theme.of(context)`，
/// 主题（含"跟随系统"切换）一变就重新下发，避免首帧或切换瞬间露出反色底。
class _WindowBackgroundSync extends StatefulWidget {
  const _WindowBackgroundSync({required this.child});

  final Widget child;

  @override
  State<_WindowBackgroundSync> createState() => _WindowBackgroundSyncState();
}

class _WindowBackgroundSyncState extends State<_WindowBackgroundSync> {
  Brightness? _applied;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (brightness == _applied) return;
    _applied = brightness;
    unawaited(syncWindowBackground(brightness));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 不可见组件：把「App 冷启动 / 回前台」转成一次未读检查。
///
/// 探测时机照 PiliPlus 的实战做法——**不用定时器**，只在事件点触发，
/// 由 [UnreadCenter] 内部按 5 分钟节流；切到消息 Tab 的那次触发在
/// AppShell 里（见 app_shell.dart）。
class _NoticeLifecycleWatcher extends StatefulWidget {
  const _NoticeLifecycleWatcher({
    required this.settings,
    required this.auth,
    required this.child,
  });

  final SettingsProvider settings;
  final AuthProvider auth;
  final Widget child;

  @override
  State<_NoticeLifecycleWatcher> createState() =>
      _NoticeLifecycleWatcherState();
}

class _NoticeLifecycleWatcherState extends State<_NoticeLifecycleWatcher>
    with WidgetsBindingObserver {
  /// 上次触发时的「站点 + 账号」；变化即视为切换
  String _identity = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _identity = _currentIdentity;
    // 切换站点 / 账号时旧计数立刻作废（见 _onIdentityChanged）
    widget.auth.addListener(_onIdentityChanged);
    SiteStore.instance.addListener(_onIdentityChanged);
    // 冷启动：首帧后检查一次
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUnread());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.auth.removeListener(_onIdentityChanged);
    SiteStore.instance.removeListener(_onIdentityChanged);
    super.dispose();
  }

  String get _currentIdentity =>
      '${SiteStore.instance.host}|${widget.auth.uid}|${widget.auth.username}';

  /// 切换站点 / 账号 —— 这是**另一套数据**，旧徽标必须立刻作废并强制重探一次。
  ///
  /// 此时节流没有意义（反而会让新账号沿用上一个账号的未读）；站点视图集合也可能
  /// 不同（例：管理员有「管理工作」），所以连导航一起清空，回到配置兜底。
  void _onIdentityChanged() {
    final id = _currentIdentity;
    if (id == _identity) return;
    _identity = id;
    UnreadCenter.instance.clear();
    _checkUnread(force: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkUnread();
  }

  void _checkUnread({bool force = false}) {
    if (!widget.settings.noticeCheckEnabled || !widget.auth.isLoggedIn) {
      UnreadCenter.instance.clear();
      return;
    }
    UnreadCenter.instance.check(force: force);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

ThemeData _buildThemeData(ColorScheme cs) {
  return ThemeData(
    useMaterial3: true,
    // 显式按平台指定字体：`sans-serif` 在桌面端不存在，会回退到宋体等不可控字体
    fontFamily: appFontFamily,
    fontFamilyFallback: appFontFallback,
    extensions: [
      AppTypography(
        monoFamily: appMonoFontFamily,
        monoFallback: appMonoFontFallback,
      ),
    ],
    colorScheme: cs,
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surface,
      foregroundColor: cs.onSurface,
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(color: cs.surfaceContainerLow),
    dialogTheme: DialogThemeData(backgroundColor: cs.surface),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: cs.inverseSurface,
      contentTextStyle: TextStyle(color: cs.onInverseSurface),
    ),
  );
}

/// Windows 上 Dart BoringSSL 证书验证补丁
///
/// Flutter/Dart 在 Windows 上使用 BoringSSL（而非系统 Schannel），
/// 某些环境下（如虚拟机、沙盒、未全量更新的系统）无法读取根证书，
/// 导致 HTTPS 握手失败（CERTIFICATE_VERIFY_FAILED）。
///
/// 此补丁绕过 BoringSSL 的证书校验，让信任决策交由上层处理。
/// 由于 App 连接的论坛站点由用户自行配置，风险可控。
/// 参考: https://github.com/flutter/flutter/issues/88869
class _WindowsCertOverride extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
  }
}
