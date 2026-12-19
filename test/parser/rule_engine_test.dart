import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/rule_engine.dart';
import 'package:mtbbs/models/thread_item.dart';

/// 规则引擎：产物必须与内置列表解析是**同一契约**，否则列表页会静默空白。
void main() {
  const html = '''
<html><body>
<div id="threadlist">
  <ul>
    <li class="list">
      <a class="xst" href="/thread-123-1-1.html"><span class="badge">精</span>帖子标题A</a>
      <cite><a href="space-uid-9.html">用户甲</a></cite>
      <em>2026-12-01</em>
      <span class="num">123</span>
      <img src="//cdn.example.com/a.png"><img src="/b.png">
      <span class="digest">精</span>
    </li>
    <li class="list"><a class="xst" href="thread-456-1-1.html">帖子B</a></li>
    <li class="list">坏条目（没有链接）</li>
  </ul>
  <div class="pg"><span class="cur">2</span><a href="forum.php?page=7">7</a></div>
</div>
</body></html>
''';

  ParserRule ruleOf({Map<String, dynamic>? pagination}) => ParserRule.fromJson({
    'schema': 1,
    'target': 'forum.forumdisplay',
    'site': 'bbs.binmt.cc',
    'name': '测试规则',
    'root': '#threadlist',
    'items': 'li.list',
    'fields': {
      'threadId': {
        'select': 'a.xst',
        'attr': 'href',
        'regex': r'thread-(\d+)',
        'type': 'int',
        'required': true,
      },
      'title': {'select': 'a.xst', 'text': true, 'exclude': 'span.badge'},
      'threadUrl': {'select': 'a.xst', 'attr': 'href', 'absUrl': true},
      'nickname': {'select': 'cite a', 'text': true},
      'time': {'select': 'em', 'text': true},
      'views': {'select': '.num', 'text': true, 'type': 'int'},
      'images': {'select': 'img', 'attr': 'src', 'absUrl': true, 'multi': true},
      'digest': {
        'select': '.digest',
        'text': true,
        'type': 'int',
        'map': {'精': '1'},
      },
    },
    'pagination': ?pagination,
  });

  Map<String, dynamic> run(ParserRule rule) => applyThreadListRule(
    rule: rule,
    html: html,
    statusCode: 200,
    origin: 'https://bbs.binmt.cc',
  );

  test('提取字段、丢弃坏条目、产出契约字段', () {
    final result = run(ruleOf());

    expect(result['success'], isTrue);
    expect(result['count'], 2);

    final threads = (result['threads'] as List).cast<Map<String, dynamic>>();
    final first = threads.first;
    expect(first['threadId'], 123);
    expect(first['title'], '帖子标题A', reason: 'exclude 应剔除徽标子元素文本');
    expect(
      first['threadUrl'],
      'https://bbs.binmt.cc/thread-123-1-1.html',
      reason: '相对地址必须补全为可直接请求的绝对地址',
    );
    expect(first['nickname'], '用户甲');
    expect(first['time'], '2026-12-01');
    expect(first['views'], 123);
    expect(first['images'], [
      'https://cdn.example.com/a.png',
      'https://bbs.binmt.cc/b.png',
    ]);
    expect(first['digest'], 1);

    // 产物必须能被列表页模型直接消费
    final item = ThreadItem.fromJson(first);
    expect(item.threadId, 123);
    expect(item.title, '帖子标题A');

    final health = result['_health'] as Map;
    expect(health['parser'], 'rule:forum.forumdisplay');
    expect('${health['missing']}', contains('1 个条目缺少必填字段'));
    expect((result['_rule'] as Map)['name'], '测试规则');
  });

  test('未声明分页时复用内置 extractPagination（数字页码推断总页数）', () {
    final result = run(ruleOf());
    // 内置分页会从分页栏里的数字页码（这里是 7）推断总页数，
    // 不再一律按"只有 1 页"处理（见 docs/07 #142）
    expect(result['currentPage'], 1);
    expect(result['totalPages'], 7);
    expect(result['hasMore'], isTrue);
  });

  test('显式分页规则：多值取最大页码', () {
    final result = run(
      ruleOf(
        pagination: {
          'current': {'select': '.pg .cur', 'text': true, 'type': 'int'},
          'total': {
            'select': 'a[href*=page]',
            'text': true,
            'type': 'int',
            'multi': true,
          },
        },
      ),
    );
    expect(result['currentPage'], 2);
    expect(result['totalPages'], 7);
    expect(result['hasMore'], isTrue);
  });

  test('items 选择器不命中 → 空列表 + 健康告警（不抛异常）', () {
    final rule = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.guide',
      'name': '空规则',
      'items': 'li.not-exist',
      'fields': {
        'threadId': {'select': 'a', 'attr': 'href', 'type': 'int'},
      },
    });
    final result = applyThreadListRule(
      rule: rule,
      html: html,
      statusCode: 200,
      origin: 'https://bbs.binmt.cc',
    );
    expect(result['count'], 0);
    expect('${(result['_health'] as Map)['missing']}', contains('未命中任何节点'));
  });

  test('root 不命中 / HTTP 错误 → 抛异常交给内置解析', () {
    final badRoot = ParserRule.fromJson({
      'schema': 1,
      'target': 'forum.forumdisplay',
      'root': '#missing',
      'items': 'li',
      'fields': {
        'threadId': {'select': 'a', 'attr': 'href', 'type': 'int'},
      },
    });
    expect(
      () => run(badRoot),
      throwsA(
        isA<ParserRuleException>().having(
          (e) => e.message,
          'message',
          contains('root 选择器未命中'),
        ),
      ),
    );

    expect(
      () => applyThreadListRule(
        rule: ruleOf(),
        html: html,
        statusCode: 500,
        origin: 'https://bbs.binmt.cc',
      ),
      throwsA(isA<ParserRuleException>()),
    );
  });
}
