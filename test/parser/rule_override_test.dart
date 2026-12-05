import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/api/helpers.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/parser_rule_store.dart';

/// 覆盖链路：parseWithLog → 规则命中 → 同契约产物；任何不满足都回退内置解析。
void main() {
  const html = '''
<html><body><ul>
  <li class="list"><a href="/thread-11-1-1.html">A</a></li>
  <li class="list"><a href="/thread-22-1-1.html">B</a></li>
</ul></body></html>
''';

  ParserRule rule({bool enabled = true}) {
    final base = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.forumdisplay',
      'site': 'bbs.binmt.cc',
      'name': '集成测试规则',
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
    return enabled ? base : base.copyWith(enabled: false);
  }

  Response<String> response({
    String host = 'bbs.binmt.cc',
    String path = '/forum.php',
    String body = html,
    int status = 200,
  }) => Response<String>(
    requestOptions: RequestOptions(
      path: path,
      baseUrl: 'https://$host',
    ),
    statusCode: status,
    data: body,
  );

  Map<String, dynamic> builtin(String body, int status) => {
    'success': true,
    'threads': <dynamic>[],
    'count': 0,
    '_health': {'parser': 'builtin', 'missing': <String>[]},
  };

  tearDown(() => ParserRuleStore.instance.setRulesForTest(const []));

  test('命中规则：用规则产物替代内置解析', () {
    ParserRuleStore.instance.setRulesForTest([rule()]);

    final result = parseWithLog(
      response(),
      builtin,
      ruleTarget: 'forum.forumdisplay',
    );

    expect(result['count'], 2);
    expect((result['threads'] as List).first['title'], 'A');
    expect((result['_rule'] as Map)['name'], '集成测试规则');
  });

  test('站点不匹配 → 回退内置', () {
    ParserRuleStore.instance.setRulesForTest([rule()]);

    final result = parseWithLog(
      response(host: 'other.example.com'),
      builtin,
      ruleTarget: 'forum.forumdisplay',
    );

    expect(result['count'], 0);
    expect(result['_rule'], isNull);
  });

  test('规则停用 / 未声明 target → 回退内置', () {
    ParserRuleStore.instance.setRulesForTest([rule(enabled: false)]);

    expect(
      parseWithLog(response(), builtin, ruleTarget: 'forum.forumdisplay')['count'],
      0,
    );

    ParserRuleStore.instance.setRulesForTest([rule()]);
    expect(parseWithLog(response(), builtin)['count'], 0);
  });

  test('规则执行失败（root 未命中）→ 回退内置，不抛到调用方', () {
    final broken = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.forumdisplay',
      'root': '#missing',
      'items': 'li',
      'fields': {
        'threadId': {'select': 'a', 'attr': 'href', 'type': 'int'},
      },
    });
    ParserRuleStore.instance.setRulesForTest([broken]);

    final result = parseWithLog(
      response(),
      builtin,
      ruleTarget: 'forum.forumdisplay',
    );

    expect(result['count'], 0);
    expect(result['_health'], isNotNull);
  });

  test('store 只取启用规则，站点优先精确匹配', () {
    final generic = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.guide',
      'items': 'li',
      'fields': {
        'threadId': {'select': 'a', 'attr': 'href', 'type': 'int'},
      },
    });
    final exact = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.guide',
      'site': 'bbs.binmt.cc',
      'items': 'li',
      'fields': {
        'threadId': {'select': 'a', 'attr': 'href', 'type': 'int'},
      },
    });
    ParserRuleStore.instance.setRulesForTest([generic, exact]);

    expect(
      ParserRuleStore.instance.activeFor('forum.guide', 'bbs.binmt.cc')!.site,
      'bbs.binmt.cc',
    );
    expect(
      ParserRuleStore.instance.activeFor('forum.guide', 'other.example.com')!.site,
      '',
    );
  });
}
