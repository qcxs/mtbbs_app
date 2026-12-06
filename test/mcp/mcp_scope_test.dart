import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/mcp/mcp_scope.dart';

McpScope _scope(Dio dio) => McpScope(
  host: 'example.com',
  baseUrl: 'https://example.com',
  siteName: 'Example',
  charset: 'utf-8',
  userAgent: 'ua',
  isMobileUA: false,
  dio: dio,
  uid: '42',
  username: 'tester',
  isLoggedIn: true,
  crossSite: true,
);

void main() {
  test('activate 在调用链上生效，链外回退全局', () async {
    final dio = Dio();
    final scope = _scope(dio);
    expect(McpScope.current, isNull, reason: '未激活时不应有作用域');

    await scope.activate(() async {
      // 作用域必须可被工具层读到，否则 effectiveDio 会静默退回全局单例，
      // 跨站点 / 换账号参数形同虚设（docs/17「跨站点与身份权限」）。
      expect(identical(McpScope.current, scope), isTrue);
      expect(identical(McpScope.effectiveDio, dio), isTrue);
      expect(McpScope.effectiveHost, 'example.com');
      expect(McpScope.effectiveUid, '42');
    });

    expect(McpScope.current, isNull, reason: '链外必须恢复无作用域');
  });
}
