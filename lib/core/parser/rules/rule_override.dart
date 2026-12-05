import 'package:mtbbs/core/parser/parse_diagnostics.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/parser_rule_store.dart';
import 'package:mtbbs/core/parser/rules/rule_engine.dart';
import 'package:mtbbs/core/parser/rules/script_rule_engine.dart';
import 'package:mtbbs/core/utils/logger.dart';

/// 按规则类型分派：声明式（默认）→ 选择器引擎；带 `script` → JS 沙箱引擎。
///
/// 失败统一抛 [ParserRuleException]，由调用方决定回退。
Map<String, dynamic> applyParserRule({
  required ParserRule rule,
  required String html,
  required int statusCode,
  required String origin,
}) => rule.usesScript
    ? applyScriptRule(
        rule: rule,
        html: html,
        statusCode: statusCode,
        origin: origin,
      )
    : applyThreadListRule(
        rule: rule,
        html: html,
        statusCode: statusCode,
        origin: origin,
      );

/// 解析规则的介入点：命中则产出与内置解析一致的契约；任何失败都返回 null，
/// 由调用方（`parseWithLog`）回退内置解析。
///
/// 设计约束：
/// - **绝不半途返回脏数据**：规则执行失败 = 本次当作没规则，同时记一条诊断；
/// - 规则只是数据，不执行任意代码，因此可以安全地在移动端热替换。
Map<String, dynamic>? tryApplyParserRule({
  required String target,
  required String host,
  required String origin,
  required String body,
  required int statusCode,
}) {
  final rule = ParserRuleStore.instance.activeFor(target, host);
  if (rule == null) return null;

  try {
    final result = applyParserRule(
      rule: rule,
      html: body,
      statusCode: statusCode,
      origin: origin,
    );
    AppLogger.i(
      'PARSE',
      '规则命中 ${rule.id}（${result['count']} 条，${rule.name}）',
    );
    return result;
  } on ParserRuleException catch (e) {
    AppLogger.w('PARSE', '规则 ${rule.id} 执行失败，回退内置解析：${e.message}');
    ParseDiagnostics.instance.record(
      ParseIssue(
        parser: 'rule:${rule.id}',
        missing: ['规则执行失败：${e.message}'],
        host: host,
        time: DateTime.now(),
      ),
    );
    return null;
  } catch (e) {
    AppLogger.w('PARSE', '规则 ${rule.id} 异常，回退内置解析：$e');
    ParseDiagnostics.instance.record(
      ParseIssue(
        parser: 'rule:${rule.id}',
        missing: ['规则执行异常：$e'],
        host: host,
        time: DateTime.now(),
      ),
    );
    return null;
  }
}
