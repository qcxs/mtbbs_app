import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/config/site_config.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/app/nav/app_page_gate.dart';
import 'package:mtbbs/core/utils/clipboard_helper.dart';
import 'package:mtbbs/core/app/site/cookie_sync.dart';
import 'package:mtbbs/core/app/site/session_registry.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/core/utils/url/url_router.dart';
import 'package:mtbbs/pages/editor/editor_identity_switch_guard.dart';
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:mtbbs/widgets/common/action_bar/app_action_registry.dart';
import 'package:mtbbs/widgets/common/action_bar/responsive_action_bar.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';
import 'package:mtbbs/widgets/layout/page_error_widget.dart';
import 'package:mtbbs/widgets/dialog/confirm_dialog.dart';

part 'browser_page_actions.dart';
part 'browser_page_build.dart';
part 'browser_page_widgets.dart';

/// 内置浏览器页面
///
/// 自动携带当前用户的 Cookie，支持多站点多账号切换。
/// 与 WebLoginPage 职责分离：本页不做登录检测、不清除 Cookie。
///
/// [enableUrlIntercept] 为 true 时，URL 发生变化会尝试匹配 App 路由，
/// 匹配成功则拦截并在 App 内打开。从 App 内打开浏览器时应传入 false 避免循环。
class BrowserPage extends StatefulWidget {
  final String initialUrl;
  final bool enableUrlIntercept;

  /// 是否以"桌面模式"（PC UA）打开 —— 调用方通过路由 `?ua=pc` 传入。
  ///
  /// 用于 Discuz 的 PC 专属页（在线用户 / 小黑屋）：移动模板通常没有对应实现，
  /// 用移动 UA 打开只会看到残缺/空页。进页后仍可用「桌面模式」菜单手动切回。
  final bool desktopUa;

  const BrowserPage({
    super.key,
    this.initialUrl = '',
    this.enableUrlIntercept = true,
    this.desktopUa = false,
  });

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  InAppWebViewController? _controller;
  String _currentUrl = '';
  bool _desktopMode = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  double _progress = 0;
  bool _cookiesSynced = false;
  bool _cookiesReady = false;
  bool _urlInterceptEnabled = true;

  /// 最近一次把 Cookie 注入 WebView 的**已添加站点**宿主（未添加的站点为 null）。
  ///
  /// 离开该宿主时要把 WebView 里新增的 Cookie 回流到它自己的罐；进入另一个宿主
  /// 前要换成对方的账号 Cookie。见 `browser_page_actions.dart`。
  String? _syncedHost;

  /// 主框架加载失败信息（null = 正常）。只做覆盖层展示，不销毁 WebView
  /// （销毁会丢掉前进/后退历史）。
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _urlInterceptEnabled = widget.enableUrlIntercept;
    _desktopMode = widget.desktopUa;
    _currentUrl = widget.initialUrl.isNotEmpty
        ? widget.initialUrl
        : SiteStore.instance.baseUrl;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_cookiesSynced) {
      _cookiesSynced = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // 按**当前要浏览的站点**注入 Cookie（不再是"永远注入全局当前站点"）：
        // 浏览 52 时注入 52 的默认账号，浏览 App 当前站点时注入当前活跃账号。
        final host = _host;
        _syncedHost = SessionRegistry.instance.siteForHost(host) == null
            ? null
            : host;
        _syncCookiesToWebView(_syncedHost).then((_) {
          if (mounted) setState(() => _cookiesReady = true);
        });
      });
    }
  }

  @override
  void dispose() {
    // 离开浏览器时把 WebView 里新增的 Cookie 回流给对应站点的罐。
    // dispose 是同步的，这里不能 await；失败只记日志，不影响关闭。
    unawaited(_syncCookiesBackForHost(_syncedHost));
    super.dispose();
  }

  String get _host => Uri.tryParse(_currentUrl)?.host ?? '';

  /// 供 part 内的 extension 调用：扩展无法访问 State 受保护的 setState。
  void _setState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  Widget build(BuildContext context) => _buildPage(context);
}
