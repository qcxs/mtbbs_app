import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/utils/db/flat_settings_keys.dart';

void main() {
  group('扁平 KV 命名空间', () {
    test('已登记前缀放行（大小写不敏感）', () {
      for (final key in [
        'mcpEnabled',
        'mcpPort',
        'mcpToken',
        'windowWidth',
        'windowMaximized',
        'MCPTokens',
      ]) {
        expect(FlatSettingsKeys.isAllowed(key), isTrue, reason: key);
      }
    });

    test('作用域设置键不在扁平命名空间', () {
      for (final key in ['themeMode', 'seedColor', 'fontSize', 'siteSettings']) {
        expect(FlatSettingsKeys.isAllowed(key), isFalse, reason: key);
      }
    });
  });
}
