import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/models/settings/app_settings.dart';

/// 「存储与工具」里的本地资料库相关开关：默认值 + JSON 往返。
void main() {
  test('搜索页本地资料库开关：默认开启、可往返、旧文档缺字段按默认', () {
    final d = StorageSettings.defaults();
    expect(d.socialSearchInSearchPage, isTrue);
    // 后台补全仍然默认关闭（会发请求），只有"搜索页顺带搜本地"默认开（纯本地）
    expect(d.socialSyncEnabled, isFalse);

    final round = StorageSettings.fromMap(
      (jsonDecode(jsonEncode(d.toMap())) as Map).cast<String, dynamic>(),
    );
    expect(round.socialSearchInSearchPage, isTrue);

    final off = StorageSettings.fromMap({'socialSearchInSearchPage': false});
    expect(off.socialSearchInSearchPage, isFalse);

    // 老版本没这个键：升级后按默认开启，不需要迁移
    expect(StorageSettings.fromMap(const {}).socialSearchInSearchPage, isTrue);
  });
}
