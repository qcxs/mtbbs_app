import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/api/helpers.dart';

/// 回归：Discuz 的 302 常返回**相对** Location（如 `search.php?mod=forum&searchid=…`），
/// Dio 的 `Response.realUri` 原样取该相对地址 → `.origin` 抛
/// `Bad state: Cannot use origin without a scheme`，搜索整页加载失败。
Response<String> _resp(List<RedirectRecord> redirects) => Response<String>(
  requestOptions: RequestOptions(
    path: '/search.php?mod=forum&searchsubmit=yes&srchtxt=%E9%80%86%E5%90%91',
    baseUrl: 'https://bbs.binmt.cc',
  ),
  redirects: redirects,
  statusCode: 200,
  data: '<html><body>ok</body></html>',
);

void main() {
  test('相对 Location 的 302：finalUri 解析成绝对地址', () {
    final resp = _resp([
      RedirectRecord(
        302,
        'GET',
        Uri.parse(
          'search.php?mod=forum&searchid=346&orderby=lastpost&ascdesc=desc'
          '&searchsubmit=yes&kw=%E9%80%86%E5%90%91&mobile=2',
        ),
      ),
    ]);

    final uri = finalUri(resp);

    expect(uri.hasScheme, isTrue);
    expect(uri.origin, 'https://bbs.binmt.cc');
    expect(uri.path, '/search.php');
    expect(uri.queryParameters['searchid'], '346');
  });

  test('绝对 Location 原样使用', () {
    final resp = _resp([
      RedirectRecord(302, 'GET', Uri.parse('https://www.bing.com/search?q=x')),
    ]);

    expect(finalUri(resp).toString(), 'https://www.bing.com/search?q=x');
  });

  test('无重定向时用请求地址', () {
    expect(finalUri(_resp(const [])).origin, 'https://bbs.binmt.cc');
  });

  test('parseWithLog 带 ruleTarget 时不被相对重定向地址打断', () {
    final resp = _resp([
      RedirectRecord(
        302,
        'GET',
        Uri.parse('search.php?mod=forum&searchid=346&mobile=2'),
      ),
    ]);

    expect(
      () => parseWithLog(resp, (_, _) => {'success': true},
          ruleTarget: 'forum.search'),
      returnsNormally,
    );
  });
}
