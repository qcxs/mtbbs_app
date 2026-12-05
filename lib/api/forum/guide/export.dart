import 'package:dio/dio.dart';
import 'package:mtbbs/api/helpers.dart';
import 'package:mtbbs/api/forum/guide/http.dart' as http;
import 'package:mtbbs/api/forum/guide/parse.dart' as parse;

/// 导读 API 导出

Future<Map<String, dynamic>> getThreadList(
  Dio dio, {
  String view = 'newthread',
  int page = 1,
}) async {
  final resp = await http.getThreadList(dio, view: view, page: page);
  return parseWithLog(resp, parse.parseResponse, ruleTarget: 'forum.guide');
}
