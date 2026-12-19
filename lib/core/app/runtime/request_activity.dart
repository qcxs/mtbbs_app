import 'dart:async';

/// 后台请求标记（Zone 级）。
///
/// 后台同步发出的请求必须与"用户操作触发的请求"区分开，否则空闲闸门会把自己
/// 的抓取当成用户正在使用 App，形成自我抑制。用 Zone 而不是全局变量：同步任务
/// 与用户操作可能并发，全局开关会串味（与 `browse_mode.dart` 的 MCP 覆盖同理）。
const Symbol kBackgroundRequestZoneKey = #mtbbsBackgroundRequest;

/// 当前是否处于后台请求上下文
bool inBackgroundRequest() => Zone.current[kBackgroundRequestZoneKey] == true;

/// 在"后台请求"上下文里执行 [body]
Future<T> runAsBackgroundRequest<T>(Future<T> Function() body) {
  if (inBackgroundRequest()) return body();
  return runZoned(body, zoneValues: {kBackgroundRequestZoneKey: true});
}

/// 用户活跃度：最近一次触摸时间 + 在途的"用户请求"数量。
///
/// 后台同步只在这两个信号都安静时才发请求（阈值见 `social_policy.dart`）。
class RequestActivity {
  RequestActivity._();
  static final RequestActivity instance = RequestActivity._();

  int _userInFlight = 0;
  int _lastInteractionMs = DateTime.now().millisecondsSinceEpoch;

  /// 在途的用户请求数（不含后台同步请求）
  int get userInFlight => _userInFlight;

  /// 最近一次用户交互的时间戳（毫秒）
  int get lastInteractionMs => _lastInteractionMs;

  /// 记录一次用户交互（根节点 Listener 调用）
  void markInteraction() {
    _lastInteractionMs = DateTime.now().millisecondsSinceEpoch;
  }

  void beginUserRequest() => _userInFlight++;

  void endUserRequest() {
    if (_userInFlight > 0) _userInFlight--;
  }

  /// 是否已安静 [ms] 毫秒（含"没有在途用户请求"）
  bool idleFor(int ms) {
    if (_userInFlight > 0) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    return now - _lastInteractionMs >= ms;
  }
}
