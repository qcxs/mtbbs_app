import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/config/nav_config.dart';
import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/core/utils/shortcut_helper.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';

/// 包裹所有路由，提供全局快捷键（Esc 返回）。
/// 独立于 AppShell，确保设置页、帖子详情、编辑器等所有页面都能响应。
class GlobalShortcutsWrapper extends StatefulWidget {
  final Widget child;
  const GlobalShortcutsWrapper({super.key, required this.child});

  @override
  State<GlobalShortcutsWrapper> createState() => _GlobalShortcutsWrapperState();
}

class _GlobalShortcutsWrapperState extends State<GlobalShortcutsWrapper>
    with WidgetsBindingObserver {
  DateTime? _lastBackPress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 仅拦截 Tab 页面返回（非 Tab 页面放行给 GoRouter 默认处理），
  /// 避免 GoRouter shell navigatorKey.currentState 为 null 时崩溃。
  @override
  Future<bool> didPopRoute() async {
    final uri = GoRouterState.of(context).uri.toString();
    final tabIdx = navItems.indexWhere((e) => e.path == uri);
    if (tabIdx < 0) return false; // 非 Tab 页面，放行给 GoRouter
    await _handleAndroidBack(context);
    return true;
  }

  /// Android 返回键 — 栈后退 + tab 切换 + 双击退出
  Future<void> _handleAndroidBack(BuildContext context) async {
    if (await _backStack(context)) return;
    // 无导航可返回 → 判断 Tab 页面行为
    final uri = GoRouterState.of(context).uri.toString();
    final tabIdx = navItems.indexWhere((e) => e.path == uri);
    if (tabIdx < 0) return; // 非 tab 页面，忽略
    // 默认启动 Tab 以设置为准（不一定是首页）
    final defaultIdx = context.read<SettingsProvider>().defaultTabIndex.clamp(
      0,
      navItems.length - 1,
    );
    if (tabIdx != defaultIdx) {
      // 非默认 tab → 切回默认
      context.go(navItems[defaultIdx].path);
      return;
    }
    // 默认 tab → 双击退出（设置里可关闭，关闭后单次返回即退出）
    if (!context.read<SettingsProvider>().doubleBackExit) {
      if (!await _canExitApp()) return;
      SystemNavigator.pop();
      return;
    }
    final now = DateTime.now();
    if (_lastBackPress != null &&
        now.difference(_lastBackPress!).inMilliseconds < 2000) {
      if (!await _canExitApp()) return;
      SystemNavigator.pop();
      return;
    }
    _lastBackPress = now;
    showToast('再按一次退出');
  }

  /// 退出应用前让编辑器守卫确认（含最小化草稿）；无守卫时直接放行。
  Future<bool> _canExitApp() async {
    final guard = EditorActivity.exitGuard;
    if (guard == null) return true;
    return guard();
  }

  /// Esc 键 — 只做栈式后退，不做页面级行为
  Future<Object?> _handleEscBack(BuildContext context) async {
    await _backStack(context);
    return null;
  }

  /// 通用栈后退：优先「当前焦点所在的 Navigator」→ 外层 Navigator → GoRouter。
  ///
  /// 两个硬要求：
  /// 1. **必须用 `maybePop`**：`Navigator.pop()` 是强制出栈，不触发 `PopScope`，
  ///    编辑器（未保存时 `canPop:false` + 确认弹窗）会被直接关掉。
  /// 2. **必须从焦点所在 context 取 Navigator**：wrapper 挂在 ShellRoute builder，
  ///    它的 context 在**外层** Navigator 之下，直接 `Navigator.of(context)`
  ///    拿到的是根导航，拿不到装着当前页面的内层 shell 导航，`maybePop` 也就
  ///    拦不到页面自己的 `PopScope`。
  Future<bool> _backStack(BuildContext context) async {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext != null && focusContext.mounted) {
      try {
        if (await Navigator.of(focusContext).maybePop()) return true;
      } catch (_) {
        // 焦点不在任何 Navigator 子树内：继续走下面的兜底
      }
    }
    try {
      if (await Navigator.of(context).maybePop()) return true;
      final rootNav = Navigator.of(context, rootNavigator: true);
      if (!identical(rootNav, Navigator.of(context)) &&
          await rootNav.maybePop()) {
        return true;
      }
      final router = GoRouter.of(context);
      if (router.canPop()) {
        router.pop();
        return true;
      }
    } catch (_) {}
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final goBackKey = context.select<SettingsProvider, String?>(
      (s) => s.shortcut('goBack'),
    );

    final shortcuts = <ShortcutActivator, Intent>{};
    final backKey = ShortcutHelper.parse(goBackKey ?? '');
    if (backKey != null) shortcuts[backKey] = GoBackIntent();

    return Actions(
      actions: {
        GoBackIntent: CallbackAction<GoBackIntent>(
          onInvoke: (_) => _handleEscBack(context),
        ),
      },
      child: Shortcuts(
        shortcuts: shortcuts,
        child: Focus(autofocus: true, child: widget.child),
      ),
    );
  }
}
