import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/parser/rules/parser_capture.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/parser_rule_store.dart';
import 'package:mtbbs/mcp/tools/mcp_tool_definition.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_parser.dart';

/// 解析实验室：AI 拿页面 → 试规则 → 提交候选；**候选未生效**，必须用户确认。
void main() {
  const html = '''
<html><body><ul>
  <li class="list"><a href="/thread-11-1-1.html">A</a></li>
  <li class="list"><a href="/thread-22-1-1.html">B</a></li>
</ul></body></html>
''';

  final tools = parserLabTools();
  McpToolDefinition tool(String name) =>
      tools.firstWhere((t) => t.name == name);

  String ruleJson({String target = 'forum.forumdisplay'}) => jsonEncode({
    'schema': 1,
    'target': target,
    'site': 'bbs.binmt.cc',
    'name': 'AI 候选规则',
    'source': 'ai',
    'items': 'li.list',
    'fields': {
      'threadId': {
        'select': 'a',
        'attr': 'href',
        'regex': r'thread-(\d+)',
        'type': 'int',
        'required': true,
      },
      'title': {'select': 'a', 'text': true},
    },
  });

  setUp(() {
    SiteStore.instance.init();
    ParserCaptureStore.instance.clear();
    ParserRuleStore.instance.clearPendingForTest();
  });

  tearDown(() {
    ParserCaptureStore.instance.clear();
    ParserRuleStore.instance.clearPendingForTest();
  });

  test('list_parser_targets：列出目标、契约与工作流', () async {
    final result = await tool('list_parser_targets').run(const {});
    expect(result['site'], 'bbs.binmt.cc');
    final targets = (result['targets'] as List).cast<Map<String, dynamic>>();
    expect(targets.map((t) => t['id']), [
      'forum.forumdisplay',
      'forum.guide',
      'forum.search',
      'home.mythread',
    ]);
    expect('${result['workflow']}', contains('propose_parser_rule'));
  });

  test('get_last_page_capture：返回真实页面，擦除 formhash 并可截断', () async {
    ParserCaptureStore.instance.record(
      target: 'forum.forumdisplay',
      host: 'bbs.binmt.cc',
      path: '/forum.php',
      html: '<html>formhash=abc123 $html</html>',
      statusCode: 200,
    );

    final result = await tool('get_last_page_capture').run({
      'target': 'forum.forumdisplay',
      'max_chars': 2000,
    });

    expect(result['found'], isTrue);
    expect(result['path'], '/forum.php');
    expect('${result['html']}', contains('formhash=[已隐去]'));
    expect('${result['html']}', isNot(contains('abc123')));
  });

  test('get_last_page_capture：没有捕获时给出可执行提示', () async {
    final result = await tool('get_last_page_capture').run({
      'target': 'forum.guide',
    });
    expect(result['found'], isFalse);
    expect('${result['hint']}', contains('fetch_parser_page'));
  });

  test('test_parser_rule：用传入 HTML 试解析', () async {
    final result = await tool('test_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
      'html': html,
    });

    expect(result['ok'], isTrue);
    expect(result['source'], 'argument');
    expect(result['count'], 2);
    final sample = (result['sample'] as List).cast<Map<String, dynamic>>();
    expect(sample.first['threadId'], 11);
    expect(result['health'], isNotNull);
  });

  test('test_parser_rule：规则非法 / target 不一致都返回 ok=false', () async {
    final invalid = await tool('test_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': '{"schema":9}',
      'html': html,
    });
    expect(invalid['ok'], isFalse);
    expect(invalid['stage'], 'validation');

    final mismatch = await tool('test_parser_rule').run({
      'target': 'forum.guide',
      'rule': ruleJson(),
      'html': html,
    });
    expect(mismatch['ok'], isFalse);
    expect('${mismatch['error']}', contains('不一致'));
  });

  test('test_parser_rule：没有 HTML 来源时明确提示', () async {
    final result = await tool('test_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
    });
    expect(result['ok'], isFalse);
    expect(result['stage'], 'no_html');
  });

  test('propose_parser_rule：有捕获且能解析 → 只进候选，不生效', () async {
    ParserCaptureStore.instance.record(
      target: 'forum.forumdisplay',
      host: 'bbs.binmt.cc',
      path: '/forum.php',
      html: html,
      statusCode: 200,
    );

    final result = await tool('propose_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
      'note': '适配改版',
    });

    expect(result['ok'], isTrue);
    expect(result['verified'], isTrue);
    expect(ParserRuleStore.instance.pending, hasLength(1));
    expect(
      ParserRuleStore.instance.rules,
      isEmpty,
      reason: '候选绝不能自动进入生效规则',
    );
    expect('${result['next']}', contains('应用'));
  });

  test('propose_parser_rule：解析出 0 条 → 拒绝提交', () async {
    ParserCaptureStore.instance.record(
      target: 'forum.forumdisplay',
      host: 'bbs.binmt.cc',
      path: '/forum.php',
      html: '<html><body>没有列表</body></html>',
      statusCode: 200,
    );

    final result = await tool('propose_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
    });

    expect(result['ok'], isFalse);
    expect(result['stage'], 'engine');
    expect(ParserRuleStore.instance.pending, isEmpty);
  });

  test('propose_parser_rule：候选覆盖同 id、可丢弃', () async {
    ParserRule rule() => ParserRule.decode(ruleJson());
    expect(rule().id, 'forum.forumdisplay@bbs.binmt.cc');

    await tool('propose_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
    });
    await tool('propose_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
    });
    expect(ParserRuleStore.instance.pending, hasLength(1));

    ParserRuleStore.instance.discardPending(rule().id);
    expect(ParserRuleStore.instance.pending, isEmpty);
  });

  test('fetch_parser_page：只允许当前站点（跨站直接拒绝，不发请求）', () async {
    await expectLater(
      tool('fetch_parser_page').run({
        'url': 'https://evil.example.com/admin',
      }),
      throwsArgumentError,
    );
  });

  test('list_parser_rules：返回生效与候选两组', () async {
    ParserRuleStore.instance.setRulesForTest([ParserRule.decode(ruleJson())]);
    await tool('propose_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
    });

    final result = await tool('list_parser_rules').run(const {});
    expect(result['active'], hasLength(1));
    expect(result['pending'], hasLength(1));

    ParserRuleStore.instance.setRulesForTest(const []);
  });

  test('脚本规则：平台不支持时 test/propose 都返回 stage=platform', () async {
    AppCapabilities.resetForTest(
      overrides: {AppCapability.scriptParser: false},
    );
    final scriptRule = jsonEncode({
      'schema': 1,
      'target': 'forum.forumdisplay',
      'name': '脚本候选',
      'script': 'return {threads: []};',
    });

    final tested = await tool('test_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': scriptRule,
      'html': html,
    });
    expect(tested['ok'], isFalse);
    expect(tested['stage'], 'platform');
    expect('${tested['error']}', contains('声明式'));

    final proposed = await tool('propose_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': scriptRule,
    });
    expect(proposed['ok'], isFalse);
    expect(proposed['stage'], 'platform');
    expect(ParserRuleStore.instance.pending, isEmpty);

    AppCapabilities.resetForTest();
  });
}
