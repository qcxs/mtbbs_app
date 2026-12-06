import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as htmlParser;
import 'package:mtbbs/core/parser/xml_helper.dart';

void main() {
  group('formhash 提取（统一入口）', () {
    test('标准写法：从 DOM 取 input[name=formhash]', () {
      final doc = htmlParser.parse(
        '<form><input type="hidden" name="formhash" value="abc123"></form>',
      );
      expect(formhashFromDoc(doc), 'abc123');
    });

    test('属性顺序无关：value 写在 name 前面也能取到', () {
      const html = '<input value="zz9" type="hidden" name="formhash" />';
      expect(formhashFromHtml(html), 'zz9');
    });

    test('没有 formhash 时返回空串（调用方据此判未登录）', () {
      expect(formhashFromDoc(htmlParser.parse('<div>hi</div>')), '');
      expect(formhashFromHtml('<div>hi</div>'), '');
    });
  });
}
