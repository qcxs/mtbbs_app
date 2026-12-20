import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';

/// 取当前登录用户 uid；上下文里没有 [AuthProvider] 时返回空串。
///
/// 用于**可能脱离 App 根部 Provider** 渲染的组件（帖子列表卡片、列表网格在
/// 只读页与 widget 测试里也会渲染）：拿不到登录态时应当静默降级为"不显示
/// 本地资料相关的东西"，而不是抛 `ProviderNotFoundException` 把整个页面打崩。
///
/// **必须是非监听读取**（`listen: false`）：本函数也会在监听回调里被调用
/// （如 `ThreadGrid._onStateChanged` 收到 `ThreadListController` 通知时），
/// 而 `context.select` / `context.watch` 只允许在 `build` 里用，否则会抛
/// `Tried to use context.select outside of the build method of a widget` 崩掉整页。
String currentViewerUid(BuildContext context) {
  try {
    return Provider.of<AuthProvider>(context, listen: false).uid;
  } on ProviderNotFoundException {
    return '';
  }
}
