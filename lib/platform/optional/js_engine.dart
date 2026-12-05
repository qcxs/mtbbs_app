import 'package:flutter/services.dart';
import 'package:flutter_qjs_next/flutter_qjs.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';
import 'package:mtbbs/core/utils/logger.dart';

/// 一次 JS 执行的结果（只暴露 ACW 自解需要的两个字段）。
class JsRunResult {
  const JsRunResult({required this.isError, required this.stringResult});

  final bool isError;
  final String stringResult;
}

/// 本地 JS 引擎适配器。
///
/// **唯一** import `flutter_qjs_next` 的地方。平台没有该插件实现时返回 null，
/// 由 `JsChallengeSolver` 切到纯 Dart 算法；调用异常时同时关闭
/// [AppCapability.localJsSolver]，避免后续请求反复尝试。
abstract final class JsEngine {
  JsEngine._();

  /// JS 栈上限。**必须显式调小**：挑战脚本里的反调试分支会故意无限递归直到栈
  /// 溢出，靠 `catch` 吞掉该错误来区分“原生/解释执行”。若用引擎默认的 1 MiB，
  /// 原生线程栈会先炸，整个进程以 `0xC00000FD`（STATUS_STACK_OVERFLOW）崩溃。
  static const int _stackSize = 256 * 1024;

  /// 单次自解的最长墙上时间（毫秒）。挑战脚本是瞬时计算，5 秒足够；超时即中断。
  static const int _timeout = 5000;

  /// 单次运行时的堆上限（字节）。挑战脚本极小，32 MiB 足够，兼作 OOM 护栏。
  static const int _memoryLimit = 32 * 1024 * 1024;

  /// 执行一段脚本并返回 `document.cookie` 的值；不可用或失败时返回 null。
  static JsRunResult? run(String script) {
    if (!AppCapabilities.isAvailable(AppCapability.localJsSolver)) return null;
    JavascriptRuntime? js;
    try {
      js = getJavascriptRuntime(
        stackSize: _stackSize,
        timeout: _timeout,
        memoryLimit: _memoryLimit,
      );
      final result = js.evaluate(script);
      return JsRunResult(
        isError: result.isError,
        stringResult: result.stringResult,
      );
    } on MissingPluginException catch (e) {
      // 平台没有原生实现：`MissingPluginException implements Exception`，
      // 不会被下面的 `on Error` 捕获，必须单独处理并关闭能力，否则每次请求
      // 都会重试并刷日志（鸿蒙等平台）。
      AppLogger.w('DIO', '本地 JS 引擎不可用，改用纯 Dart 兜底: $e');
      AppCapabilities.disable(AppCapability.localJsSolver);
      return null;
    } on Error catch (e) {
      // 插件在部分平台直接抛 UnimplementedError（Error 子类）
      AppLogger.w('DIO', '本地 JS 引擎不可用，改用纯 Dart 兜底: $e');
      AppCapabilities.disable(AppCapability.localJsSolver);
      return null;
    } catch (e) {
      AppLogger.w('DIO', '本地 JS 引擎执行异常: $e');
      return null;
    } finally {
      js?.dispose();
    }
  }

  /// 解析规则脚本的堆上限（字节）。页面 HTML 会作为参数进入 JS，
  /// 64 MiB 足够容纳字符串与中间结果，同时兼作 OOM 护栏。
  static const int _parserMemoryLimit = 64 * 1024 * 1024;

  /// 执行一段「解析规则脚本」，返回脚本产出的 JSON 字符串；失败返回 null。
  ///
  /// 与 [run] 的区别：脚本是**用户/AI 生成**的，超时放宽到 8 秒；出错只返回
  /// null（由调用方回退内置解析），**不关闭**能力——脚本写错不该停用整个能力。
  /// 平台缺实现时才关闭 [AppCapability.scriptParser]。
  static String? runParserScript(String source, {int timeoutMs = 8000}) {
    if (!AppCapabilities.isAvailable(AppCapability.scriptParser)) return null;
    JavascriptRuntime? js;
    try {
      js = getJavascriptRuntime(
        stackSize: _stackSize,
        timeout: timeoutMs,
        memoryLimit: _parserMemoryLimit,
      );
      final result = js.evaluate(source);
      if (result.isError) {
        AppLogger.w('PARSE', '规则脚本执行失败：${result.stringResult}');
        return null;
      }
      return result.stringResult;
    } on MissingPluginException catch (e) {
      AppLogger.w('PARSE', '本地 JS 引擎不可用，脚本规则停用: $e');
      AppCapabilities.disable(AppCapability.scriptParser);
      return null;
    } on Error catch (e) {
      AppLogger.w('PARSE', '本地 JS 引擎不可用，脚本规则停用: $e');
      AppCapabilities.disable(AppCapability.scriptParser);
      return null;
    } catch (e) {
      AppLogger.w('PARSE', '规则脚本异常: $e');
      return null;
    } finally {
      js?.dispose();
    }
  }
}
