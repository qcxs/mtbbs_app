import 'package:dio/dio.dart';
import 'package:mtbbs/api/helpers.dart';
import 'package:mtbbs/core/utils/url/url_util.dart';
import 'package:mtbbs/api/forum/rss/http.dart' as http;
import 'package:mtbbs/api/forum/rss/parse.dart' as parse;

/// 获取 RSS 订阅列表
///
/// 自动将 RSS 中的相对链接归一化为绝对 URL（基于当前站点 baseUrl）。
Future<Map<String, dynamic>> getRssFeed(Dio dio) async {
  final resp = await http.getRssFeed(dio);
  final result = parseWithLog(resp, parse.parseResponse);
  if (result['success'] == true && result['items'] != null) {
    final items = result['items'] as List<dynamic>;
    for (final item in items) {
      if (item is Map<String, dynamic> && item['link'] != null) {
        item['link'] = normalizeUrl(item['link'].toString());
      }
    }
  }
  return result;
}
