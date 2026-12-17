import 'package:dio/dio.dart';
import 'package:mtbbs/api/helpers.dart';
import 'package:mtbbs/api/home/notice_unread/http.dart' as http;
import 'package:mtbbs/api/home/notice_unread/parse.dart' as parse;
import 'package:mtbbs/core/utils/logger.dart';

/// 未读计数（非破坏性）：`{noticeTotal, byGroup, hasNewPm, follower}`
///
/// **两次请求**：`/forum.php` 取提醒计数；私信单独读私信列表页——
/// 克米 PC（MT 论坛）头部完全不渲染私信未读（docs/07 #139）。
/// 私信探测失败时保留头部结果，不影响提醒计数。
Future<Map<String, dynamic>> getNoticeUnread(Dio dio) async {
  final resp = await http.getNoticeUnreadPage(dio);
  final result = parseWithLog(resp, parse.parseUnread);
  if (result['success'] != true) return result;
  try {
    final pmResp = await http.getPmUnreadPage(dio);
    final pm = parseWithLog(pmResp, parse.parsePmUnread);
    if (pm['success'] == true) result['hasNewPm'] = pm['hasNewPm'] == true;
  } catch (e) {
    AppLogger.w('PAGE', 'pm unread probe failed: $e');
  }
  return result;
}
