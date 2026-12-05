import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/api/helpers.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/parser/rules/parser_capture.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/parser_rule_store.dart';
import 'package:mtbbs/mcp/tools/mcp_tool_definition.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_parser.dart';
import 'package:mtbbs/models/thread_item.dart';

/// 端到端演练「AI 提议规则」：App 解析失败 → AI 取页面 → 试规则 → 提交候选
/// → 用户确认应用 → 规则生效。
///
/// 测试输出会打印每一步的 MCP 返回（便于人工核对），断言保证：
/// 候选在用户确认前**绝不生效**，确认后才替换内置解析。
void main() {
  const pageHtml = '''
<html><body>
<div class="comiis_postlist">
  <ul>
    <li class="forumlist_li comiis_znalist">
      <a class="comiis_tit" href="thread-123-1-1.html"><span class="digest">精</span>安卓逆向入门</a>
      <cite><a href="space-uid-9.html">用户甲</a></cite>
      <em>2026-12-01</em>
      <span class="comiis_num">阅读 120 · 评论 8</span>
    </li>
    <li class="forumlist_li comiis_znalist">
      <a class="comiis_tit" href="thread-456-1-1.html">Flutter 性能优化</a>
      <cite><a href="space-uid-10.html">用户乙</a></cite>
      <em>2026-12-02</em>
      <span class="comiis_num">阅读 88 · 评论 3</span>
    </li>
  </ul>
  <div class="pg">
    <a href="forum.php?mod=forumdisplay&fid=2&page=2">2</a>
    <a href="forum.php?mod=forumdisplay&fid=2&page=5">5</a>
  </div>
</div>
</body></html>
''';

  final tools = parserLabTools();
  McpToolDefinition tool(String name) =>
      tools.firstWhere((t) => t.name == name);

  String ruleJson({bool brokenItems = false}) => jsonEncode({
    'schema': 1,
    'target': 'forum.forumdisplay',
    'site': 'bbs.binmt.cc',
    'name': 'MT 版块列表（AI 候选）',
    'source': 'ai',
    'items': brokenItems ? 'li.not-exist' : 'li.forumlist_li',
    'fields': {
      'threadId': {
        'select': 'a.comiis_tit',
        'attr': 'href',
        'regex': r'thread-(\d+)',
        'type': 'int',
        'required': true,
      },
      'title': {
        'select': 'a.comiis_tit',
        'text': true,
        'exclude': 'span.digest',
      },
      'threadUrl': {'select': 'a.comiis_tit', 'attr': 'href', 'absUrl': true},
      'nickname': {'select': 'cite a', 'text': true},
      'time': {'select': 'em', 'text': true},
      'views': {
        'select': '.comiis_num',
        'text': true,
        'regex': r'阅读\s*(\d+)',
        'type': 'int',
      },
      'comments': {
        'select': '.comiis_num',
        'text': true,
        'regex': r'评论\s*(\d+)',
        'type': 'int',
      },
      'digest': {
        'select': '.digest',
        'text': true,
        'type': 'int',
        'map': {'精': '1'},
      },
    },
    'pagination': {
      'total': {
        'select': 'a[href*=page]',
        'text': true,
        'type': 'int',
        'multi': true,
      },
    },
  });

  Response<String> pageResponse() => Response<String>(
    requestOptions: RequestOptions(
      path: '/forum.php',
      baseUrl: 'https://bbs.binmt.cc',
    ),
    statusCode: 200,
    data: pageHtml,
  );

  var builtinCalls = 0;
  Map<String, dynamic> builtinParse(String body, int status) {
    builtinCalls++;
    return {
      'success': true,
      'threads': <dynamic>[],
      'count': 0,
      '_health': {
        'parser': 'NoParser',
        'missing': ['列表容器存在但未解析出帖子'],
      },
    };
  }

  String persisted = '';

  setUp(() {
    SiteStore.instance.init();
    ParserCaptureStore.instance.clear();
    ParserRuleStore.instance.clearPendingForTest();
    ParserRuleStore.instance.setRulesForTest(const []);
    ParserRuleStore.instance.persistOverride = (raw) async => persisted = raw;
    persisted = '';
    builtinCalls = 0;
  });

  tearDown(() {
    ParserRuleStore.instance.persistOverride = null;
    ParserCaptureStore.instance.clear();
    ParserRuleStore.instance.clearPendingForTest();
    ParserRuleStore.instance.setRulesForTest(const []);
  });

  test('AI 提议 → 用户应用 → 规则生效（全链路）', () async {
    // ===== 0. 现状：内置解析失效，App 页面给出告警 =====
    final broken = parseWithLog(
      pageResponse(),
      builtinParse,
      ruleTarget: 'forum.forumdisplay',
    );
    expect(broken['count'], 0);
    expect('${(broken['_health'] as Map)['missing']}', contains('未解析出帖子'));
    print('[0] App 内置解析：count=0，健康告警='
        '${(broken['_health'] as Map)['missing']}');

    // ===== 1. AI: list_parser_targets =====
    final targets = await tool('list_parser_targets').run(const {});
    final forumdisplayTarget = (targets['targets'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((t) => t['id'] == 'forum.forumdisplay');
    expect(forumdisplayTarget['lastCapture'], isNotNull);
    print('[1] list_parser_targets → lastCapture='
        '${jsonEncode(forumdisplayTarget['lastCapture'])}');

    // ===== 2. AI: get_last_page_capture =====
    final capture = await tool('get_last_page_capture').run({
      'target': 'forum.forumdisplay',
      'max_chars': 4000,
    });
    expect(capture['found'], isTrue);
    expect('${capture['html']}', contains('comiis_postlist'));
    print('[2] get_last_page_capture → path=${capture['path']} '
        'chars=${capture['chars']} truncated=${capture['truncated']}');

    // ===== 3. AI: 第一次规则选择器写错 → 0 条（还能继续试） =====
    final wrong = await tool('test_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(brokenItems: true),
    });
    expect(wrong['ok'], isTrue);
    expect(wrong['count'], 0);
    print('[3] test_parser_rule（错选择器）→ count=0 health=${wrong['health']}');

    // ===== 4. AI: 修正规则 → 2 条，字段正确 =====
    final tested = await tool('test_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
      'max_items': 2,
    });
    expect(tested['ok'], isTrue);
    expect(tested['count'], 2);
    expect(tested['totalPages'], 5);
    final sample = (tested['sample'] as List).cast<Map<String, dynamic>>();
    expect(sample.first['threadId'], 123);
    expect(sample.first['title'], '安卓逆向入门', reason: '徽标文本应被 exclude 剔除');
    expect(sample.first['views'], 120);
    expect(sample.first['comments'], 8);
    expect(sample.first['digest'], 1);
    expect(sample.first['threadUrl'], startsWith('https://bbs.binmt.cc/'));

    // 产物能被列表页模型直接消费
    final item = ThreadItem.fromJson(sample.first);
    expect(item.threadId, 123);
    print('[4] test_parser_rule → count=${tested['count']} '
        'totalPages=${tested['totalPages']} '
        'sample[0]=${jsonEncode(sample.first)}');

    // ===== 5. AI: propose_parser_rule（只进候选） =====
    final proposed = await tool('propose_parser_rule').run({
      'target': 'forum.forumdisplay',
      'rule': ruleJson(),
      'note': '适配 2026-12 改版',
    });
    expect(proposed['ok'], isTrue);
    expect(proposed['verified'], isTrue);
    expect(ParserRuleStore.instance.pending, hasLength(1));
    expect(ParserRuleStore.instance.rules, isEmpty);
    print('[5] propose_parser_rule → pending=1，生效规则=0；next=${proposed['next']}');

    // ===== 6. 未确认前：App 仍走内置解析（规则不生效） =====
    final stillBroken = parseWithLog(
      pageResponse(),
      builtinParse,
      ruleTarget: 'forum.forumdisplay',
    );
    expect(stillBroken['count'], 0);
    expect(builtinCalls, 2);
    print('[6] 未应用时再次解析 → count=${stillBroken['count']}，'
        '内置解析调用次数=$builtinCalls（说明规则未生效）');

    // ===== 7. 用户在 App 里点「应用」 =====
    final pendingRule = ParserRuleStore.instance.pending.single;
    await ParserRuleStore.instance.applyPending(pendingRule);
    expect(ParserRuleStore.instance.pending, isEmpty);
    expect(ParserRuleStore.instance.rules, hasLength(1));
    expect(persisted, contains('MT 版块列表（AI 候选）'));
    print('[7] 用户确认应用 → 生效规则=${ParserRuleStore.instance.rules.length}，'
        '已持久化=${persisted.isNotEmpty}');

    // ===== 8. 规则生效：仍走同一 parseWithLog，不再调用内置解析 =====
    final fixed = parseWithLog(
      pageResponse(),
      builtinParse,
      ruleTarget: 'forum.forumdisplay',
    );
    expect(fixed['count'], 2);
    expect((fixed['_rule'] as Map)['name'], 'MT 版块列表（AI 候选）');
    expect(builtinCalls, 2, reason: '规则命中后不应再调用内置解析');
    print('[8] 应用后解析 → count=${fixed['count']} '
        'totalPages=${fixed['totalPages']} rule=${(fixed['_rule'] as Map)['name']}');
  });
}
