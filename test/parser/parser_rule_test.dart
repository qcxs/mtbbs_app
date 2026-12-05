import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';

/// 规则模型：只接受"安全的、可解释的"数据；任何格式/语义问题都必须
/// 变成可读的 [ParserRuleException]，用于导入时的即时反馈。
void main() {
  Map<String, dynamic> validJson() => {
    'schema': 1,
    'target': 'forum.forumdisplay',
    'site': ' BBS.BinMT.cc ',
    'name': 'MT 版块列表',
    'items': 'li.list',
    'fields': {
      'threadId': {
        'select': 'a',
        'attr': 'href',
        'regex': r'tid=(\d+)',
        'type': 'int',
        'required': true,
      },
      'title': {'select': 'a', 'text': true, 'exclude': 'span.digest'},
      'images': {'select': 'img', 'attr': 'src', 'absUrl': true, 'multi': true},
    },
    'pagination': {
      'current': {'select': '.pg .cur', 'text': true, 'type': 'int'},
      'total': {
        'select': 'a[href*=page]',
        'text': true,
        'type': 'int',
        'multi': true,
      },
    },
    'source': 'ai',
    'createdAt': '2026-12-05T12:00:00Z',
  };

  test('合法规则：字段与站点归一化', () {
    final rule = ParserRule.fromJson(validJson());
    expect(rule.target, 'forum.forumdisplay');
    expect(rule.site, 'bbs.binmt.cc', reason: '站点统一小写匹配');
    expect(rule.id, 'forum.forumdisplay@bbs.binmt.cc');
    expect(rule.source, 'ai');
    expect(rule.fields['threadId']!.type, 'int');
    expect(rule.fields['threadId']!.required, isTrue);
    expect(rule.fields['images']!.multi, isTrue);
    expect(rule.fields['title']!.exclude, 'span.digest');
    expect(rule.pagination!.total!.multi, isTrue);
  });

  test('JSON 往返不丢字段', () {
    final rule = ParserRule.fromJson(validJson());
    final restored = ParserRule.decode(jsonEncode(rule.toJson()));
    expect(restored.toJson(), rule.toJson());
    expect(restored.id, rule.id);
  });

  test('空站点 = 所有站点，appliesTo 按目标 + 站点判断', () {
    final json = validJson()..remove('site');
    final rule = ParserRule.fromJson(json);
    expect(rule.site, '');
    expect(rule.appliesTo('forum.forumdisplay', 'any.example.com'), isTrue);
    expect(rule.appliesTo('forum.guide', 'any.example.com'), isFalse);
    expect(rule.copyWith(enabled: false).appliesTo('forum.forumdisplay', 'x'), isFalse);
  });

  test('拒绝：版本 / 目标 / items / fields / threadId / 正则 / 类型', () {
    void expectError(
      void Function(Map<String, dynamic>) mutate,
      String messagePart,
    ) {
      final json = validJson();
      mutate(json);
      expect(
        () => ParserRule.fromJson(json),
        throwsA(
          isA<ParserRuleException>().having(
            (e) => e.message,
            'message',
            contains(messagePart),
          ),
        ),
      );
    }

    expectError((j) => j['schema'] = 2, '不支持的规则版本');
    expectError((j) => j['schema'] = null, '不支持的规则版本');
    expectError((j) => j['target'] = 'forum.unknown', '未知的解析目标');
    expectError((j) => j['items'] = '  ', '缺少 items');
    expectError((j) => j['fields'] = <String, dynamic>{}, '缺少 fields');
    expectError(
      (j) => (j['fields'] as Map).remove('threadId'),
      '必须包含 threadId',
    );
    expectError(
      (j) => (j['fields'] as Map)['threadId'] = {
        'select': 'a',
        'regex': '(',
      },
      '正则表达式无效',
    );
    expectError(
      (j) => (j['fields'] as Map)['threadId'] = {'select': 'a', 'type': 'bool'},
      '不支持的字段类型',
    );
  });

  test('拒绝非 JSON / 非对象根节点', () {
    expect(
      () => ParserRule.decode('not json'),
      throwsA(isA<ParserRuleException>()),
    );
    expect(
      () => ParserRule.decode('[1,2,3]'),
      throwsA(
        isA<ParserRuleException>().having(
          (e) => e.message,
          'message',
          contains('根节点必须是 JSON 对象'),
        ),
      ),
    );
  });

  test('脚本规则：无需 items/fields，script 往返保留', () {
    final rule = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.forumdisplay',
      'name': '脚本规则',
      'script': 'return {threads: []};',
    });
    expect(rule.usesScript, isTrue);
    expect(rule.items, isEmpty);
    expect(rule.fields, isEmpty);
    expect(
      ParserRule.decode(jsonEncode(rule.toJson())).script,
      'return {threads: []};',
    );
  });

  test('脚本超长直接拒绝', () {
    expect(
      () => ParserRule.fromJson({
        'schema': 1,
        'target': 'forum.forumdisplay',
        'script': 'x' * (ParserRule.maxScriptChars + 1),
      }),
      throwsA(
        isA<ParserRuleException>().having(
          (e) => e.message,
          'message',
          contains('script 过长'),
        ),
      ),
    );
  });

  test('目标注册表覆盖四个列表接口', () {
    expect(ParserRuleTargets.threadList.keys, [
      'forum.forumdisplay',
      'forum.guide',
      'forum.search',
      'home.mythread',
    ]);
    expect(ParserRuleTargets.labelOf('forum.guide'), '导读列表');
  });
}
