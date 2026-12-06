import 'package:dio/dio.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/parser/parse_diagnostics.dart';
import 'package:mtbbs/core/parser/rules/parser_capture.dart';
import 'package:mtbbs/core/parser/rules/parser_rule.dart';
import 'package:mtbbs/core/parser/rules/parser_rule_store.dart';
import 'package:mtbbs/core/parser/rules/rule_override.dart';
import 'package:mtbbs/mcp/mcp_sanitizer.dart';
import 'package:mtbbs/mcp/mcp_scope.dart';
import 'package:mtbbs/mcp/mcp_types.dart';
import 'package:mtbbs/mcp/tools/mcp_tool_definition.dart';

/// 解析实验室（`McpToolGroup.parserLab`）。
///
/// 目标：网页改版导致内置解析失效时，AI 能拿到真实页面、试声明式规则，
/// 并把候选交给用户确认。**AI 只能提议，不能直接改行为**：
/// `propose_parser_rule` 只写内存候选，固化必须在 App 内点「应用」。
List<McpToolDefinition> parserLabTools() => [
  McpToolDefinition(
    name: 'list_parser_targets',
    group: McpToolGroup.parserLab,
    description:
        '列出可热替换的解析目标（当前只开放帖子列表契约）、每个目标的生效规则、'
        '已捕获的页面与最近的解析告警。排查"页面结构可能变了"时先调用它。',
    properties: const {},
    network: false,
    run: (args) async {
      final host = McpScope.effectiveHost;
      final latest = ParseDiagnostics.instance.latest;
      return {
        'site': host,
        'contract':
            'threads[{threadId:int,title,threadUrl,...}] + count / currentPage / '
            'totalPages / hasMore / _health',
        'targets': [
          for (final entry in ParserRuleTargets.threadList.entries)
            {
              'id': entry.key,
              'label': entry.value,
              'activeRule': _ruleBrief(
                ParserRuleStore.instance.activeFor(entry.key, host),
              ),
              'lastCapture': _captureBrief(
                ParserCaptureStore.instance.lastFor(entry.key, host),
              ),
            },
        ],
        'pendingProposals': ParserRuleStore.instance.pending.length,
        if (latest != null)
          'lastParseIssue': {
            'parser': latest.parser,
            'missing': latest.missing,
            'host': latest.host,
            'time': latest.time.toIso8601String(),
          },
        'workflow': [
          '1. get_last_page_capture(target) 取刚失败的真实 HTML（或 fetch_parser_page 重新抓）',
          '2. test_parser_rule(target, rule) 反复试选择器，直到 count>0 且字段正确',
          '3. propose_parser_rule(target, rule) 提交候选',
          '4. 让用户在 App「设置 → 开发者选项 → 解析规则」里点「应用」',
          '复杂页面可在规则里改用 script（JS 沙箱，仅非鸿蒙；失败自动回退内置解析）',
        ],
      };
    },
  ),
  McpToolDefinition(
    name: 'get_last_page_capture',
    group: McpToolGroup.parserLab,
    description:
        '取 App 最近一次为该目标抓到的真实页面 HTML（内存缓存，按目标 + 站点保留最后一份）。'
        '用于排查解析失效，无需自己构造 fid / 关键词 / 登录态。',
    properties: {
      'target': JsonSchema.string(
        description: '解析目标 id',
        enumValues: ParserRuleTargets.threadList.keys.toList(),
      ),
      'max_chars': JsonSchema.integer(
        minimum: 2000,
        maximum: 60000,
        description: '返回 HTML 的最大字符数，默认 20000',
      ),
    },
    requiredArgs: const ['target'],
    network: false,
    run: (args) async {
      final target = _requireTarget(args);
      final maxChars = McpArgs.integer(
        args,
        'max_chars',
        fallback: 20000,
        min: 2000,
        max: 60000,
      );
      final capture = ParserCaptureStore.instance.lastFor(
        target,
        McpScope.effectiveHost,
      );
      if (capture == null) {
        return {
          'found': false,
          'target': target,
          'hint':
              '当前进程还没有该目标的页面。先让 App 打开一次对应页面，'
              '或调用 fetch_parser_page 重新抓取。',
        };
      }
      return _capturePayload(capture, maxChars);
    },
  ),
  McpToolDefinition(
    name: 'fetch_parser_page',
    group: McpToolGroup.parserLab,
    description:
        '用 App 当前站点与登录态抓取一个页面 HTML（仅允许当前站点，'
        '且只放行列表/帖子结构页：forumdisplay、viewthread、guide、'
        'search.php、space 的 thread/profile、伪静态 forum-*/thread-*），'
        '用于规则试验或验证改版后的结构。传 target 时同时写入该目标的捕获缓存。',
    properties: {
      'url': JsonSchema.string(
        description:
            '站内地址：相对路径（如 /forum.php?mod=forumdisplay&fid=2）或同站点绝对 URL',
      ),
      'target': JsonSchema.string(
        description: '可选：写入哪个目标的捕获缓存',
        enumValues: ParserRuleTargets.threadList.keys.toList(),
      ),
      'max_chars': JsonSchema.integer(
        minimum: 2000,
        maximum: 60000,
        description: '返回 HTML 的最大字符数，默认 20000',
      ),
    },
    requiredArgs: const ['url'],
    run: (args) async {
      final raw = McpArgs.requireStr(args, 'url');
      final maxChars = McpArgs.integer(
        args,
        'max_chars',
        fallback: 20000,
        min: 2000,
        max: 60000,
      );
      final target = McpArgs.str(args, 'target');
      if (target.isNotEmpty) _requireTarget(args);

      final base = Uri.parse(McpScope.effectiveBaseUrl);
      final uri = _sameSiteUri(raw, base);
      _assertParserLabPage(uri);
      final resp = await McpScope.effectiveDio.get<String>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      final html = resp.data ?? '';
      final statusCode = resp.statusCode ?? 0;

      if (target.isNotEmpty) {
        ParserCaptureStore.instance.record(
          target: target,
          host: base.host,
          path: uri.path,
          html: html,
          statusCode: statusCode,
        );
      }

      final capture = ParserCapture(
        target: target.isEmpty ? '-' : target,
        host: base.host,
        path: uri.path,
        html: html,
        statusCode: statusCode,
        time: DateTime.now(),
      );
      return {
        ..._capturePayload(capture, maxChars),
        'url': uri.toString(),
        if (target.isEmpty) 'hint': '未传 target，这次页面没有写入捕获缓存。',
      };
    },
  ),
  McpToolDefinition(
    name: 'test_parser_rule',
    group: McpToolGroup.parserLab,
    description:
        '用声明式规则试解析一段 HTML（不发网络请求）：返回条目数、前几条结果、'
        '分页与健康告警。html 省略时使用 get_last_page_capture 的缓存。'
        '规则格式见 propose_parser_rule 的说明。',
    properties: {
      'target': JsonSchema.string(
        description: '解析目标 id（必须与规则里的 target 一致）',
        enumValues: ParserRuleTargets.threadList.keys.toList(),
      ),
      'rule': JsonSchema.string(
        description:
            '规则 JSON 文本（schema=1）：声明式用 items + fields（必须含 threadId），'
            '或脚本规则用 script（JS 函数体，返回 {threads,...}；仅非鸿蒙）',
      ),
      'html': JsonSchema.string(
        description: '可选：直接提供 HTML；省略时用该目标最近一次捕获',
      ),
      'max_items': JsonSchema.integer(
        minimum: 1,
        maximum: 10,
        description: '返回前几条解析结果，默认 3',
      ),
    },
    requiredArgs: const ['target', 'rule'],
    network: false,
    run: (args) async {
      final target = _requireTarget(args);
      final maxItems = McpArgs.integer(
        args,
        'max_items',
        fallback: 3,
        min: 1,
        max: 10,
      );

      final ParserRule rule;
      try {
        rule = _decodeRule(args);
      } on ParserRuleException catch (e) {
        return {'ok': false, 'stage': 'validation', 'error': e.message};
      }
      if (rule.target != target) {
        return {
          'ok': false,
          'stage': 'validation',
          'error': 'rule.target=${rule.target} 与 target=$target 不一致',
        };
      }
      final unsupported = _scriptUnsupported(rule);
      if (unsupported != null) return unsupported;

      final provided = McpArgs.str(args, 'html');
      String html;
      String source;
      if (provided.isNotEmpty) {
        if (provided.length > 200000) {
          return {
            'ok': false,
            'stage': 'input',
            'error': 'html 过长（${provided.length} 字符，上限 200000），请截取',
          };
        }
        html = provided;
        source = 'argument';
      } else {
        final capture = ParserCaptureStore.instance.lastFor(
          target,
          McpScope.effectiveHost,
        );
        if (capture == null) {
          return {
            'ok': false,
            'stage': 'no_html',
            'error':
                '没有可用 HTML：先 get_last_page_capture(target) 或 '
                'fetch_parser_page(target=..., url=...)，也可直接传 html。',
          };
        }
        html = capture.html;
        source = 'capture';
      }

      try {
        final result = applyParserRule(
          rule: rule,
          html: html,
          statusCode: 200,
          origin: McpScope.effectiveBaseUrl,
        );
        return {
          'ok': true,
          'source': source,
          'htmlChars': html.length,
          'count': result['count'],
          'currentPage': result['currentPage'],
          'totalPages': result['totalPages'],
          'hasMore': result['hasMore'],
          'health': result['_health'],
          'sample': (result['threads'] as List).take(maxItems).toList(),
          'next': '结果符合预期后调用 propose_parser_rule 提交候选。',
        };
      } on ParserRuleException catch (e) {
        return {'ok': false, 'stage': 'engine', 'error': e.message};
      }
    },
  ),
  McpToolDefinition(
    name: 'propose_parser_rule',
    group: McpToolGroup.parserLab,
    description:
        '提交规则候选（**只进内存，不会立即生效**）。若已有该目标页面捕获，'
        '会先用它试解析：解析出 0 条或抛错则拒绝提交。'
        '提交成功后，必须让用户在 App 内确认应用。',
    properties: {
      'target': JsonSchema.string(
        description: '解析目标 id（必须与规则里的 target 一致）',
        enumValues: ParserRuleTargets.threadList.keys.toList(),
      ),
      'rule': JsonSchema.string(
        description:
            '规则 JSON 文本（schema=1）：声明式（items + fields）或脚本（script）',
      ),
      'note': JsonSchema.string(
        description: '可选：给用户看的说明（例如"适配 2026-12 改版"）',
      ),
    },
    requiredArgs: const ['target', 'rule'],
    network: false,
    readOnlyHint: false,
    run: (args) async {
      final target = _requireTarget(args);
      final ParserRule rule;
      try {
        rule = _decodeRule(args);
      } on ParserRuleException catch (e) {
        return {'ok': false, 'stage': 'validation', 'error': e.message};
      }
      if (rule.target != target) {
        return {
          'ok': false,
          'stage': 'validation',
          'error': 'rule.target=${rule.target} 与 target=$target 不一致',
        };
      }

      final unsupported = _scriptUnsupported(rule);
      if (unsupported != null) return unsupported;

      // 有捕获就先跑一遍：避免把明显无效的规则推给用户
      final capture = ParserCaptureStore.instance.lastFor(
        target,
        McpScope.effectiveHost,
      );
      var verified = false;
      if (capture != null) {
        try {
          final preview = applyParserRule(
            rule: rule,
            html: capture.html,
            statusCode: 200,
            origin: McpScope.effectiveBaseUrl,
          );
          final count = preview['count'] as int;
          if (count == 0) {
            return {
              'ok': false,
              'stage': 'engine',
              'error': '规则在当前页面解析出 0 条，未提交；可先用 test_parser_rule 调整选择器。',
              'health': preview['_health'],
            };
          }
          verified = true;
        } on ParserRuleException catch (e) {
          return {'ok': false, 'stage': 'engine', 'error': e.message};
        }
      }

      ParserRuleStore.instance.propose(rule);
      final note = McpArgs.str(args, 'note');
      return {
        'ok': true,
        'verified': verified,
        'pending': _ruleBrief(rule),
        if (note.isNotEmpty) 'note': note,
        'next':
            '候选已提交（未生效）。请用户在 App「设置 → 开发者选项 → 解析规则」里'
            '点「应用」后才生效；AI 不能自动应用。',
      };
    },
  ),
  McpToolDefinition(
    name: 'list_parser_rules',
    group: McpToolGroup.parserLab,
    description: '列出本机生效的解析规则与待确认的 AI 候选（不含页面 HTML）。',
    properties: const {},
    network: false,
    run: (args) async => {
      'site': McpScope.effectiveHost,
      'active': [
        for (final rule in ParserRuleStore.instance.rules) _ruleBrief(rule),
      ],
      'pending': [
        for (final rule in ParserRuleStore.instance.pending) _ruleBrief(rule),
      ],
    },
  ),
];

// ==================== 局部逻辑 ====================

/// 脚本规则在当前平台不可用时的统一拒绝（如鸿蒙没有 QuickJS）
Map<String, dynamic>? _scriptUnsupported(ParserRule rule) {
  if (!rule.usesScript) return null;
  if (AppCapabilities.isAvailable(AppCapability.scriptParser)) return null;
  return {
    'ok': false,
    'stage': 'platform',
    'error': '当前平台不支持脚本规则（脚本依赖本地 JS 引擎，如鸿蒙不可用）；'
        '请改用声明式选择器规则（items + fields）。',
  };
}

String _requireTarget(Map<String, dynamic> args) {
  final target = McpArgs.requireStr(args, 'target');
  if (!ParserRuleTargets.isKnown(target)) {
    throw ArgumentError(
      '未知的 target=$target；可用：'
      '${ParserRuleTargets.threadList.keys.join(' / ')}',
    );
  }
  return target;
}

ParserRule _decodeRule(Map<String, dynamic> args) =>
    ParserRule.decode(McpArgs.requireStr(args, 'rule', label: 'rule（规则 JSON）'));

Map<String, dynamic>? _ruleBrief(ParserRule? rule) => rule == null
    ? null
    : {
        'id': rule.id,
        'name': rule.name,
        'target': rule.target,
        'site': rule.site,
        'source': rule.source,
        'enabled': rule.enabled,
        if (rule.createdAt != null)
          'createdAt': rule.createdAt!.toIso8601String(),
      };

Map<String, dynamic>? _captureBrief(ParserCapture? capture) => capture == null
    ? null
    : {
        'path': capture.path,
        'chars': capture.chars,
        'statusCode': capture.statusCode,
        'capturedAt': capture.time.toIso8601String(),
      };

Map<String, dynamic> _capturePayload(ParserCapture capture, int maxChars) {
  final safe = _scrubHtml(capture.html);
  final out = McpSanitizer.clampText(safe, maxChars);
  return {
    'found': true,
    'target': capture.target,
    'host': capture.host,
    'path': capture.path,
    'statusCode': capture.statusCode,
    'capturedAt': capture.time.toIso8601String(),
    'chars': capture.chars,
    'returnedChars': out.length,
    'truncated': out.length < safe.length,
    'html': out,
    'hint':
        'html 已脱敏并截断。用 test_parser_rule 试选择器；'
        '需要更多片段时调大 max_chars（上限 60000）。',
  };
}

/// 擦除 HTML 里可能残留的凭据参数（`formhash` / `sid` / `auth` 等）
String _scrubHtml(String html) => html.replaceAllMapped(
  RegExp(r'((?:formhash|sid|auth|hash)=)([^&\s"<>]+)', caseSensitive: false),
  (m) => '${m[1]}[已隐去]',
);

/// 只允许当前站点的 http(s) 地址（相对路径按站点 baseUrl 解析）
Uri _sameSiteUri(String raw, Uri base) {
  final parsed = Uri.tryParse(raw);
  if (parsed == null) throw ArgumentError('无法解析 url=$raw');
  final uri = parsed.hasScheme ? parsed : base.resolve(raw);
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    throw ArgumentError('只允许 http/https 地址');
  }
  if (uri.host != base.host) {
    throw ArgumentError(
      '只允许抓取当前站点 ${base.host} 的页面（收到 ${uri.host}）；'
      '跨站点请先在 App 内切换站点。',
    );
  }
  return uri;
}

/// 解析实验室只放行的页面类型（列表 / 帖子结构）。
///
/// 实验室的用途是"看到真实 HTML 调选择器"，不需要私密页；放行整站会让
/// 只读工具能抓到私信（`do=pm`）、账号设置（`mod=spacecp`）等（docs/17）。
const Set<String> _labAllowedMods = {'forumdisplay', 'viewthread', 'guide'};

void _assertParserLabPage(Uri uri) {
  final path = uri.path.toLowerCase();
  final mod = _queryValue(uri, 'mod');
  final action = _queryValue(uri, 'do');
  // 兼容子目录安装（如 /bbs/forum.php）与伪静态（/thread-123-1-1.html）
  final pseudoStatic = RegExp(r'/(forum|thread)-\d+').hasMatch(path);
  final allowed = pseudoStatic ||
      (path.endsWith('/forum.php') && _labAllowedMods.contains(mod)) ||
      path.endsWith('/search.php') ||
      (path.endsWith('/home.php') &&
          mod == 'space' &&
          (action == 'thread' || action == 'profile'));
  if (!allowed) {
    throw ArgumentError(
      'fetch_parser_page 只允许列表/帖子结构页：'
      '/forum.php?mod=forumdisplay|viewthread|guide、/search.php、'
      '/home.php?mod=space&do=thread|profile、伪静态 /forum-* /thread-*；'
      '收到 ${uri.path}${uri.query.isEmpty ? '' : '?${uri.query}'}',
    );
  }
}

/// 从 query 串取参数（不用 [Uri.queryParameters]：GBK 站点会抛解码异常，docs/07 #111）
String _queryValue(Uri uri, String name) {
  for (final part in uri.query.split('&')) {
    final i = part.indexOf('=');
    if (i <= 0) continue;
    if (part.substring(0, i).toLowerCase() == name) {
      return part.substring(i + 1).toLowerCase();
    }
  }
  return '';
}
