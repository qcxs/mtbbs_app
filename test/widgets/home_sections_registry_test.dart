import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/models/settings/settings_defaults.dart';
import 'package:mtbbs/pages/home/home_page.dart';

/// 首页区块的「默认定义」在 models 层、「构建器」在页面层（models 不能
/// 反向依赖 Widget）。两张表靠这里校验一一对应，避免出现
/// 「设置面板里能勾选、首页却是空白」的区块。
void main() {
  test('每个默认首页区块都有构建器，且没有多余构建器', () {
    expect(homeSectionBuilderIds, homeSectionIds);
  });
}
