import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show DioException;
import 'package:mcp_dart/mcp_dart.dart';
import 'package:mtbbs/config/build_config.dart';
import 'package:mtbbs/core/app/site/browse_mode.dart';
import 'package:mtbbs/core/app/runtime/stagger_queue.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/mcp/mcp_audit.dart';
import 'package:mtbbs/mcp/mcp_sanitizer.dart';
import 'package:mtbbs/mcp/mcp_scope.dart';
import 'package:mtbbs/mcp/mcp_types.dart';
import 'package:mtbbs/mcp/tools/mcp_payloads.dart';
import 'package:mtbbs/mcp/tools/mcp_resources.dart';
import 'package:mtbbs/mcp/tools/mcp_tool_definition.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_app.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_editor.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_forum.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_navigation.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_parser.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_saved.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_user.dart';
import 'package:mtbbs/mcp/tools/mcp_tools_utils.dart';

/// MCP 工具注册表 —— 全部为**只读**工具，绝不提供写操作。
///
/// 职责边界：
/// - 本文件：组装 Server、统一调用包装（超时 / 审计 / 脱敏）
/// - `tools/mcp_tools_*.dart`：各分组的具体工具
/// - `tools/mcp_payloads.dart`：出站数据结构（字段白名单）
/// - `mcp_sanitizer.dart`：流式脱敏兜底
class McpToolRegistry {
  McpToolRegistry._();

  /// 单次工具调用的硬超时（防止 AI 侧挂死拖住 App）
  static const Duration callTimeout = Duration(seconds: 30);

  /// 错峰排队上限（不计入 [callTimeout]，但必须封顶）
  static const Duration queueTimeout = Duration(seconds: 10);

  /// 创建 MCP Server 实例。
  ///
  /// **关闭的分组依然注册**：工具表保持稳定，客户端（Trae/Claude 等）
  /// 缓存的 `tools/list` 不会因用户开关而失效；调用时才拒绝并提示如何开启。
  /// 否则用户一改开关就得让客户端重连，体验很差。
  static McpServer createServer({
    required bool Function(McpToolGroup group) isGroupEnabled,
    required McpAccountInfoProvider accountInfo,
    McpPageOpener? openPage,
    bool allowCrossSite = true,
    bool allowAccountSwitch = false,
  }) {
    final server = McpServer(
      Implementation(name: 'mtbbs', version: BuildConfig.versionName),
      options: const McpServerOptions(
        protocol: McpProtocol.stable,
        // 连接时就把"先看 help + 只读边界"注入 AI 上下文，
        // 避免 AI 上来就乱猜工具用法。
        instructions:
            'MTBBS：Discuz 论坛的**只读数据接口**，另提供本地编解码与 App 页面导航。'
            '第一次使用请先调用 help 工具，它会给出能力清单、'
            '几类典型任务（总结最近帖子 / 总结某账号 / 读编辑器草稿）的工具组合方式，'
            '以及参数约定。没有任何发帖/回复/修改/收藏类操作；'
            '跨站点访问与切换账号视角需用户在设置里手动开启（默认关闭），'
            '未开启时不要传 site / account。'
            '会发请求的工具会自动错峰排队，连续大量调用时变慢属正常保护。',
      ),
    );

    for (final def in buildTools(
      accountInfo,
      openPage: openPage,
      allowCrossSite: allowCrossSite,
      allowAccountSwitch: allowAccountSwitch,
    )) {
      server.registerTool(
        def.name,
        description: def.description,
        inputSchema: JsonSchema.object(
          properties: {
            ...def.properties,
            // 跨工具通用选项：本次调用临时换用「浏览模式」（UA 换模板）。
            // 省略 = 跟随 App 当前站点设置；便于"某套模板解析出问题时换 UA 复测"。
            'browse_mode': JsonSchema.string(
              description:
                  '可选：本次调用临时换用浏览模式（mobile 移动模板 / desktop 桌面模板）。'
                  '省略 = 跟随 App 当前的站点「浏览模式」。'
                  '注意：仅少数工具支持 mobile（list_forum_threads / list_guide_threads / '
                  'search_forum_threads / list_user_threads / get_user_profile），'
                  '其余为 PC-only，传 mobile 会被明确拒绝。',
              enumValues: const ['mobile', 'desktop'],
            ),
            // 跨站点 / 换账号视角：仅在用户于设置里开启对应权限后才出现在
            // 入参 schema 里（关闭时不暴露，避免 AI 误以为随时可用）。
            if (allowCrossSite)
              'site': JsonSchema.string(
                description:
                    '可选：以另一个**已配置站点**读取（填域名或站点名，如 52pojie）。'
                    '省略 = 当前站点。仅对公开只读数据生效，返回里 source 字段仍标明数据来源。',
              ),
            if (allowAccountSwitch)
              'account': JsonSchema.string(
                description:
                    '可选：以该站点的另一个**已登录账号**读取（填账号名）。'
                    '省略 = 当前账号或该站点默认账号。只读视角，不会写入任何数据。',
              ),
          },
          required: def.requiredArgs,
        ),
        annotations: ToolAnnotations(readOnlyHint: def.readOnlyHint),
        callback: (args, extra) => _invoke(
          def,
          args,
          enabled: isGroupEnabled(def.group),
          allowCrossSite: allowCrossSite,
          allowAccountSwitch: allowAccountSwitch,
        ),
      );
    }

    registerResources(
      server: server,
      isGroupEnabled: isGroupEnabled,
      accountInfo: accountInfo,
    );

    return server;
  }

  /// 全部工具定义（按能力分组聚合），供注册与统计使用
  static List<McpToolDefinition> buildTools(
    McpAccountInfoProvider accountInfo, {
    McpPageOpener? openPage,
    bool allowCrossSite = true,
    bool allowAccountSwitch = false,
  }) => [
    ...appTools(
      accountInfo,
      allowCrossSite: allowCrossSite,
      allowAccountSwitch: allowAccountSwitch,
    ),
    ...forumTools(accountInfo),
    ...userTools(),
    ...savedTools(),
    ...editorTools(),
    ...utilTools(),
    ...navigationTools(openPage),
    ...parserLabTools(),
  ];

  /// 分组 → 工具数（设置页展示"已开启/全部"用，与账号信息无关）
  static Map<McpToolGroup, int> toolCountByGroup() {
    final counts = <McpToolGroup, int>{};
    for (final def in buildTools(() => const McpAccountInfo.guest())) {
      counts.update(def.group, (v) => v + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  // ==================== 调用包装（审计 + 超时 + 脱敏） ====================

  static Future<CallToolResult> _invoke(
    McpToolDefinition def,
    Map<String, dynamic> args, {
    required bool enabled,
    required bool allowCrossSite,
    required bool allowAccountSwitch,
  }) async {
    final sw = Stopwatch()..start();

    // 跨工具通用选项：本次调用临时换用浏览模式（Zone 级，仅本次有效；非法/缺省=不覆盖）
    final browseMode = normalizeBrowseMode(args['browse_mode']?.toString());

    if (!enabled) {
      return _fail(
        def.name,
        sw,
        '能力「${def.group.label}」已在 App 中关闭，暂不可用。'
        '请让用户在「设置 → MCP 服务 → 能力开关」中开启后重试。',
        auditError: '能力已关闭',
      );
    }

    // 跨站点 / 换账号视角：用户在设置里手动开启对应权限后才会进入解析；
    // 关闭时明确拒绝并告诉用户去哪开，而不是静默忽略参数。
    McpScope? scope;
    if (args.containsKey('site') || args.containsKey('account')) {
      try {
        scope = await McpScope.resolve(
          args: args,
          allowCrossSite: allowCrossSite,
          allowAccountSwitch: allowAccountSwitch,
        );
      } catch (e) {
        return _fail(def.name, sw, '$e', auditError: '跨站点/身份参数被拒绝');
      }
    }

    // 浏览模式白名单：默认 PC-only 的接口不接受 mobile —— 明确拒绝，
    // 而不是静默按移动 UA 请求、把移动模板解析出的错数据当正常结果返回
    // （避免 AI 误以为该接口 PC / 移动两套等价）。
    if (browseMode == 'mobile' && !def.mobileSupported) {
      return _fail(
        def.name,
        sw,
        '工具 ${def.name} 仅支持桌面模板（PC），不支持 browse_mode=mobile：'
        '该接口的数据来自 Discuz PC 页面，移动模板下结构不同或不存在。'
        '请省略 browse_mode（跟随 App「浏览模式」）或改传 browse_mode=desktop 后重试。'
        '支持移动模板的工具仅：list_forum_threads、list_guide_threads、'
        'search_forum_threads、list_user_threads、get_user_profile。',
        auditError: '不支持 browse_mode=mobile',
      );
    }

    // 会真正发请求的工具先过全局错峰队列：AI 可能并发调用多个工具，
    // 这里逐个放行，避免短时间打出一串请求被站点风控。
    // 排队等待不计入下面的执行超时，但必须有上限：队列异常时不能让
    // 客户端无限挂起（否则"30 秒硬超时"对外根本不成立）。
    if (def.network) {
      final slot = enqueueStagger();
      try {
        await slot.ready.timeout(queueTimeout);
      } on TimeoutException {
        slot.cancel();
        return _fail(
          def.name,
          sw,
          '请求排队超过 ${queueTimeout.inSeconds} 秒（错峰队列拥堵），请稍后重试。',
          auditError: '排队超时',
        );
      }
    }

    try {
      final activeScope = scope;
      final raw = await runWithRequestContext(
        browseMode: browseMode,
        site: activeScope?.requestSite,
        // 作用域必须进 Zone：工具层读 McpScope.effectiveDio/effectiveHost，
        // 不激活就会静默退回全局单例（跨站点/换账号参数形同虚设）。
        body: () {
          final exec = () => def.run(args).timeout(callTimeout);
          return activeScope == null ? exec() : activeScope.activate(exec);
        },
      );
      final safe = McpSanitizer.sanitize(raw);
      return _ok(def.name, safe, sw);
    } on TimeoutException {
      return _fail(
        def.name,
        sw,
        '工具 ${def.name} 超过 ${callTimeout.inSeconds} 秒未返回，已中止。'
        '可稍后重试或缩小请求范围（如减小 max_posts）。',
        auditError: '超时',
      );
    } on DioException catch (e) {
      // 论坛对不存在的帖子/用户会直接返回 4xx，Dio 默认会抛异常。
      // 这里转成 AI 能理解的说明，而不是把 DioException 原文丢出去。
      return _fail(def.name, sw, McpPayloads.describeDioError(e));
    } catch (e) {
      return _fail(def.name, sw, '工具 ${def.name} 执行失败：$e');
    }
  }

  static CallToolResult _ok(String tool, Object? data, Stopwatch sw) {
    sw.stop();
    McpAuditLog.instance.add(
      McpAuditEntry(
        time: DateTime.now(),
        tool: tool,
        ok: true,
        elapsedMs: sw.elapsedMilliseconds,
      ),
    );
    AppLogger.i('MCP', '$tool ok (${sw.elapsedMilliseconds}ms)');
    return CallToolResult(content: [TextContent(text: jsonEncode(data))]);
  }

  static CallToolResult _fail(
    String tool,
    Stopwatch sw,
    String message, {
    String? auditError,
  }) {
    sw.stop();
    McpAuditLog.instance.add(
      McpAuditEntry(
        time: DateTime.now(),
        tool: tool,
        ok: false,
        elapsedMs: sw.elapsedMilliseconds,
        error: auditError ?? message,
      ),
    );
    AppLogger.w('MCP', '$tool 失败: ${auditError ?? message}');
    return CallToolResult(isError: true, content: [TextContent(text: message)]);
  }
}
