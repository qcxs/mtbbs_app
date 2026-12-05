import 'package:flutter/foundation.dart';

/// 一次解析页面捕获（内存，只保留每个目标 + 站点的**最后一份**）。
///
/// 用途：AI 通过 MCP 拿到"刚刚解析失败的那个真实页面"，而不必自己构造请求
/// （列表页需要 fid / 关键词 / 登录态，AI 无法凭空拼对）。
class ParserCapture {
  const ParserCapture({
    required this.target,
    required this.host,
    required this.path,
    required this.html,
    required this.statusCode,
    required this.time,
  });

  final String target;
  final String host;
  final String path;
  final String html;
  final int statusCode;
  final DateTime time;

  int get chars => html.length;
}

/// 页面捕获缓存（进程内）。
///
/// 不落盘：页面可能含用户可见的私密内容，诊断只需要"当前这次"。
class ParserCaptureStore {
  ParserCaptureStore._();

  static final ParserCaptureStore instance = ParserCaptureStore._();

  /// 单页最多保留的字符数（超出截断，只保留开头——列表容器通常在前面）
  static const int maxHtmlChars = 200000;

  final Map<String, ParserCapture> _last = {};

  String _key(String target, String host) => '$target@${host.toLowerCase()}';

  void record({
    required String target,
    required String host,
    required String path,
    required String html,
    required int statusCode,
    DateTime? now,
  }) {
    final capped = html.length > maxHtmlChars
        ? html.substring(0, maxHtmlChars)
        : html;
    _last[_key(target, host)] = ParserCapture(
      target: target,
      host: host.toLowerCase(),
      path: path,
      html: capped,
      statusCode: statusCode,
      time: now ?? DateTime.now(),
    );
  }

  ParserCapture? lastFor(String target, String host) =>
      _last[_key(target, host)];

  List<ParserCapture> get all => List.unmodifiable(_last.values);

  @visibleForTesting
  void clear() => _last.clear();
}
