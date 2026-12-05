import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/parser/parse_diagnostics.dart';
import 'package:mtbbs/widgets/common/parse_health_banner.dart';

/// 解析告警条：文案要说清"哪个解析器、缺了什么"，并支持忽略。
void main() {
  ParseIssue issueOf({String parser = 'discuz_table'}) => ParseIssue(
    parser: parser,
    missing: const ['mainPost.bbcode'],
    host: 'bbs.binmt.cc',
    path: '/forum.php',
    statusCode: 200,
    time: DateTime(2026, 12, 5),
  );

  testWidgets('显示解析器与缺失字段，可忽略', (tester) async {
    var dismissed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ParseHealthBanner(
            issue: issueOf(),
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );

    expect(find.textContaining('页面结构可能变了'), findsOneWidget);
    expect(find.textContaining('discuz_table'), findsOneWidget);
    expect(find.textContaining('mainPost.bbcode'), findsOneWidget);
    expect(find.text('复制诊断'), findsOneWidget);

    await tester.tap(find.byTooltip('忽略'));
    expect(dismissed, isTrue);
  });

  testWidgets('NoParser 用「没有解析器匹配」文案', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ParseHealthBanner(issue: issueOf(parser: 'NoParser')),
        ),
      ),
    );

    expect(find.textContaining('没有解析器匹配'), findsOneWidget);
    // 没有 onDismiss 时不显示关闭按钮
    expect(find.byTooltip('忽略'), findsNothing);
  });
}
