import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/parser/parse_diagnostics.dart';

/// 解析诊断：`_health` → 告警模型 → 可复制的诊断文本。
///
/// 这是「用户把问题交给 AI」的起点，必须保证：
/// - 只把真正的结构告警当问题（空 missing 不算）
/// - 诊断文本不含 query（搜索词等用户输入不进诊断）
void main() {
  test('没有健康告警时不出诊断', () {
    expect(ParseIssue.tryFromResult({'success': true}), isNull);
    expect(
      ParseIssue.tryFromResult({
        'success': true,
        '_health': {'parser': 'comiis_card', 'missing': <String>[]},
      }),
      isNull,
    );
    expect(
      ParseIssue.tryFromResult({'success': true, '_health': 'oops'}),
      isNull,
    );
  });

  test('记录解析器、缺失字段、站点与接口', () {
    final issue = ParseIssue.tryFromResult(
      {
        '_health': {
          'parser': 'discuz_table',
          'missing': ['mainPost.username', '  ', '1 个楼层解析失败（已降级显示）'],
        },
      },
      path: '/forum.php',
      host: 'bbs.binmt.cc',
      statusCode: 200,
      now: DateTime(2026, 12, 5, 10, 30),
    )!;

    expect(issue.parser, 'discuz_table');
    expect(issue.missing, ['mainPost.username', '1 个楼层解析失败（已降级显示）']);
    expect(issue.isNoParser, isFalse);

    final text = issue.toDiagnosticText();
    expect(text, contains('discuz_table'));
    expect(text, contains('mainPost.username'));
    expect(text, contains('bbs.binmt.cc'));
    expect(text, contains('/forum.php'));
    expect(text, contains('App: '));
    expect(text, isNot(contains('searchid')));
  });

  test('NoParser 可识别（没有任何解析器匹配）', () {
    final issue = ParseIssue.tryFromResult({
      '_health': {'parser': 'NoParser', 'missing': ['列表容器存在但未解析出帖子']},
    })!;
    expect(issue.isNoParser, isTrue);
  });

  test('环形缓冲最多 20 条，最新的在前', () {
    final diagnostics = ParseDiagnostics.instance;
    diagnostics.resetForTest();

    for (var i = 0; i < 25; i++) {
      diagnostics.record(
        ParseIssue(
          parser: 'p$i',
          missing: const ['x'],
          time: DateTime(2026, 12, 5),
        ),
      );
    }

    expect(diagnostics.issues.length, ParseDiagnostics.maxEntries);
    expect(diagnostics.issues.first.parser, 'p24');
    expect(diagnostics.issues.last.parser, 'p5');
    expect(diagnostics.latest?.parser, 'p24');

    diagnostics.clear();
    expect(diagnostics.issues, isEmpty);
    expect(diagnostics.latest, isNull);
  });
}
