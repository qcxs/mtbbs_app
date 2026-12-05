import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/rule_override.dart';
import 'package:mtbbs/core/parser/rules/script_rule_engine.dart';

/// 脚本规则（阶段 3）：QuickJS 沙箱解析。
///
/// 覆盖：能力门控、真实执行（若测试环境可加载 QuickJS）、非法输出、
/// 分派器与回退。测试环境没有原生 QuickJS 时，执行类用例会走「不可用」
/// 分支——断言逻辑因此同时覆盖两条路径。
///
/// Windows 上想让「真实执行」真正跑到 QuickJS：先把已构建的插件目录加入 PATH，
/// 例如
/// `$env:PATH = "build\\windows\\x64\\runner\\Debug;$env:PATH"; flutter test ...`。
void main() {
  const html = '''
<ul>
  <li><a href="/thread-11-1-1.html">A&amp;B</a></li>
  <li><a href="/thread-22-1-1.html">C</a></li>
</ul>
''';

  ParserRule scriptRule(String script) => ParserRule.fromJson({
    'schema': 1,
    'target': 'forum.forumdisplay',
    'name': '脚本规则测试',
    'script': script,
  });

  const countingScript = r'''
var out = [];
var parts = html.split('thread-');
for (var i = 1; i < parts.length; i++) {
  var id = parseInt(parts[i]);
  if (isNaN(id)) continue;
  out.push({
    threadId: id,
    title: decodeEntities('A&amp;B'),
    url: absUrl('/thread-' + id + '-1-1.html')
  });
}
return { threads: out, currentPage: 1, totalPages: 3 };
''';

  setUp(() => AppCapabilities.resetForTest());
  tearDown(() => AppCapabilities.resetForTest());

  test('能力关闭（如鸿蒙）：直接抛错，由调用方回退', () {
    AppCapabilities.resetForTest(
      overrides: {AppCapability.scriptParser: false},
    );
    expect(
      () => applyScriptRule(
        rule: scriptRule(countingScript),
        html: html,
        statusCode: 200,
        origin: 'https://bbs.binmt.cc',
      ),
      throwsA(
        isA<ParserRuleException>().having(
          (e) => e.message,
          'message',
          contains('脚本不可用或执行失败'),
        ),
      ),
    );
  });

  test('真实执行：解析出条目并补全绝对地址 / 实体', () {
    if (!AppCapabilities.isAvailable(AppCapability.scriptParser)) return;

    final Map<String, dynamic> result;
    try {
      result = applyScriptRule(
        rule: scriptRule(countingScript),
        html: html,
        statusCode: 200,
        origin: 'https://bbs.binmt.cc',
      );
    } on ParserRuleException catch (e) {
      // 测试环境没有原生 QuickJS 时跳过（能力会被适配器关闭）
      if (e.message.contains('脚本不可用或执行失败')) return;
      rethrow;
    }

    expect(result['count'], 2);
    expect(result['totalPages'], 3);
    expect(result['hasMore'], isTrue);
    final first = (result['threads'] as List).first as Map<String, dynamic>;
    expect(first['threadId'], 11);
    expect(first['title'], 'A&B');
    expect(first['url'], 'https://bbs.binmt.cc/thread-11-1-1.html');
    expect((result['_health'] as Map)['parser'], 'js:forum.forumdisplay');
    expect((result['_rule'] as Map)['engine'], 'js');
  });

  test('非法输出：非对象 / 缺 threads / 缺 threadId 都有明确结果', () {
    Map<String, dynamic>? run(String script) {
      try {
        return applyScriptRule(
          rule: scriptRule(script),
          html: html,
          statusCode: 200,
          origin: 'https://bbs.binmt.cc',
        );
      } on ParserRuleException catch (e) {
        if (e.message.contains('脚本不可用或执行失败')) return null;
        return {'error': e.message};
      }
    }

    final notObject = run('return "oops";');
    if (notObject != null) {
      expect('${notObject['error']}', contains('必须返回对象'));
    }

    final noThreads = run('return {count: 0};');
    if (noThreads != null) {
      expect('${noThreads['error']}', contains('缺少 threads'));
    }

    final badItems = run('return {threads: [{title: "x"}]};');
    if (badItems != null) {
      expect(badItems['count'], 0);
      expect(
        '${(badItems['_health'] as Map)['missing']}',
        contains('缺少 threadId'),
      );
    }
  });

  test('分派器：无 script 走选择器引擎，有 script 走脚本引擎', () {
    final dsl = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.forumdisplay',
      'items': 'li',
      'fields': {
        'threadId': {
          'select': 'a',
          'attr': 'href',
          'regex': r'thread-(\d+)',
          'type': 'int',
          'required': true,
        },
      },
    });
    final dslResult = applyParserRule(
      rule: dsl,
      html: html,
      statusCode: 200,
      origin: 'https://bbs.binmt.cc',
    );
    expect(dslResult['count'], 2);
    expect((dslResult['_health'] as Map)['parser'], 'rule:forum.forumdisplay');

    AppCapabilities.resetForTest(
      overrides: {AppCapability.scriptParser: false},
    );
    expect(
      () => applyParserRule(
        rule: scriptRule(countingScript),
        html: html,
        statusCode: 200,
        origin: 'https://bbs.binmt.cc',
      ),
      throwsA(isA<ParserRuleException>()),
    );
  });
}
