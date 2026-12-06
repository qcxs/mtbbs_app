import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/runtime/app_capabilities.dart';

void main() {
  setUp(() {
    AppCapabilities.resetForTest();
  });

  test('非鸿蒙平台默认启用 JS 引擎与全部可选能力', () {
    final isOhos =
        defaultTargetPlatform.name == 'ohos' ||
        Platform.operatingSystem == 'ohos';
    expect(AppCapabilities.isOhos, isOhos);

    final isMobile = Platform.isAndroid || Platform.isIOS;
    // 相册路径只在 Android/iOS 启用（鸿蒙待系统 API 可用后再打开）
    expect(
      AppCapabilities.isAvailable(AppCapability.saveToGallery),
      isMobile,
    );

    for (final capability in AppCapability.values) {
      if (capability == AppCapability.saveToGallery) continue;
      expect(
        AppCapabilities.isAvailable(capability),
        isTrue,
        reason: '${capability.name} 应在当前平台默认可用',
      );
    }
  });

  test('JS 引擎与脚本解析默认全平台启用', () {
    // 鸿蒙的 QuickJS 实现在下游独立仓库 fork 里（flutter_qjs_next + ohos 原生构建），
    // 因此这里不再按平台关闭。
    expect(AppCapabilities.isAvailable(AppCapability.localJsSolver), isTrue);
    expect(AppCapabilities.isAvailable(AppCapability.scriptParser), isTrue);
  });

  test('运行时失败可关闭单个能力', () {
    expect(
      AppCapabilities.isAvailable(AppCapability.mcpServer),
      isTrue,
    );
    AppCapabilities.disable(AppCapability.mcpServer);
    expect(
      AppCapabilities.isAvailable(AppCapability.mcpServer),
      isFalse,
    );
    // 其它能力不受影响
    expect(
      AppCapabilities.isAvailable(AppCapability.webView),
      isTrue,
    );
  });

  test('测试覆盖可强制指定能力状态', () {
    AppCapabilities.resetForTest(
      overrides: {
        AppCapability.webView: false,
        AppCapability.saveImage: false,
      },
    );
    expect(AppCapabilities.isAvailable(AppCapability.webView), isFalse);
    expect(AppCapabilities.isAvailable(AppCapability.saveImage), isFalse);
    expect(AppCapabilities.isAvailable(AppCapability.filePicker), isTrue);
  });
}
