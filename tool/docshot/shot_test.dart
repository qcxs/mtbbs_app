import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/widgets/bbcode/post_html_widget.dart';
import 'package:provider/provider.dart';

/// ============================================================
/// 文档站「组件细节图」离线渲染器（L2 流水线）
///
/// 为什么不截真机：这几类内容（代码块、表格、行内代码、列表/引用）
/// 在真机截图上要看清楚就得放大裁切，而它们全是**确定性渲染**——
/// 用同一份 BBCode 在测试里渲染，尺寸、配色、行号都是可复现的，
/// 而且天然不含任何真人内容。
///
/// 用法：
///   flutter test tool/docshot/shot_test.dart
/// 产物：
///   ../mtbbs_app_docs/docs/public/shots/*.png（浅色 + `-dark` 成对）
///
/// 路径一律由环境或 SDK 位置推导（`SystemRoot` / `FLUTTER_ROOT` / 可执行文件上溯），
/// 不要写死 `C:\\Users\\<用户名>\\...`：仓库会随开源分发。
///
/// 三个必须知道的约束（踩过就懂）：
///   1. 测试环境默认字体是 Ahem（每个字符 1em 宽，中文变方块），
///      必须 FontLoader 载入真实字体；而 `.ttc`（msyh/simsun）**不能**加载，
///      所以界面用 Noto Sans SC / SimHei，等宽用 Cascadia Mono。
///   2. 图片占位是无限动画，`pumpAndSettle` 永不收敛 —— 一律用固定帧。
///   3. `toImage` 必须在 `tester.runAsync` 里跑。
/// ============================================================

/// 输出目录（工作目录 = 包根）
const String _outDir = '../mtbbs_app_docs/docs/public/shots';

/// 系统字体目录：由 `SystemRoot` 推得，**不写死本机路径**
/// （仓库随开源分发，`C:\Users\<用户名>\...` 对他人无意义，也泄露本机信息）
String get _systemFontsDir {
  final root = Platform.environment['SystemRoot'] ?? Platform.environment['windir'];
  if (root == null || root.isEmpty) return '';
  return '$root${Platform.pathSeparator}Fonts${Platform.pathSeparator}';
}

/// 界面字体候选：换机器时依次尝试，都不在就直接报错，不静默出方块图
List<String> get _uiFontCandidates {
  final dir = _systemFontsDir;
  if (dir.isEmpty) return const [];
  return ['NotoSansSC-VF.ttf', 'Deng.ttf', 'simhei.ttf'].map((f) => '$dir$f').toList();
}

/// 等宽字体候选
List<String> get _monoFontCandidates {
  final dir = _systemFontsDir;
  if (dir.isEmpty) return const [];
  return ['CascadiaMono.ttf', 'consola.ttf'].map((f) => '$dir$f').toList();
}

/// Flutter SDK 根目录候选：`FLUTTER_ROOT` → 由 dart 可执行文件上溯到 `bin/cache`
List<String> get _flutterRootCandidates {
  final out = <String>[];
  final envRoot = Platform.environment['FLUTTER_ROOT'];
  if (envRoot != null && envRoot.isNotEmpty) out.add(envRoot);

  // C:\...\flutter\bin\cache\dart-sdk\bin\dart.exe → 上溯到含 bin/cache 的目录
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 6 && dir.parent.path != dir.path; i++) {
    final cache = Directory('${dir.path}${Platform.pathSeparator}cache');
    final bin = Directory('${dir.path}${Platform.pathSeparator}bin');
    if (dir.path.endsWith('bin') && cache.existsSync()) {
      out.add(dir.parent.path);
      break;
    }
    if (bin.existsSync() && cache.existsSync()) {
      out.add(dir.path);
      break;
    }
    dir = dir.parent;
  }
  return out;
}

/// Material 图标字体（不载入时截图里的图标会渲染成方块）
/// 可用环境变量直接指定：
///   set DOCSHOT_ICON_FONT=<SDK>\bin\cache\artifacts\material_fonts\materialicons-regular.otf
List<String> get _iconFontCandidates {
  final out = <String>[];
  final override = Platform.environment['DOCSHOT_ICON_FONT'];
  if (override != null && override.isNotEmpty) out.add(override);
  for (final root in _flutterRootCandidates) {
    out.add(
      '$root${Platform.pathSeparator}bin${Platform.pathSeparator}cache'
      '${Platform.pathSeparator}artifacts${Platform.pathSeparator}material_fonts'
      '${Platform.pathSeparator}materialicons-regular.otf',
    );
  }
  return out;
}

const String _uiFamily = 'DocSans';

final GlobalKey _boundaryKey = GlobalKey();

/// 一个截图场景：固定的逻辑尺寸 + 一棵真实的组件子树
class _Scene {
  const _Scene({
    required this.name,
    required this.width,
    required this.height,
    required this.build,
    this.settings,
  });

  final String name;
  final double width;
  final double height;
  final Widget Function(ThemeData theme) build;

  /// 需要特定设置值时才传（如代码块折叠行数）
  final SettingsProvider? settings;
}

/// 只覆盖代码块行数与字号的设置，避免测试触发数据库读写
class _CodeSettings extends SettingsProvider {
  _CodeSettings(this._maxLines);

  final int _maxLines;

  @override
  int get codeBlockMaxLines => _maxLines;

  @override
  double get fontSize => 16;
}

Future<void> _loadFont(String family, List<String> candidates) async {
  for (final path in candidates) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
    await loader.load();
    // ignore: avoid_print
    print('[DOCSHOT] 字体 $family ← $path');
    return;
  }
  throw StateError('找不到可用字体，候选：$candidates');
}

ThemeData _theme({required bool dark}) {
  final seed = const Color(0xFF3F7D5B);
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: dark ? Brightness.dark : Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: _uiFamily,
    fontFamilyFallback: const [_uiFamily, 'Segoe UI'],
    scaffoldBackgroundColor: scheme.surface,
  );
}

/// 统一外壳：固定尺寸 + 内边距，背景取主题表面色（图片自带"卡片"感，不加设备外框）
Widget _frame(_Scene scene, ThemeData theme) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    home: Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: _boundaryKey,
          child: Container(
            width: scene.width,
            height: scene.height,
            color: theme.colorScheme.surface,
            padding: const EdgeInsets.all(20),
            child: ChangeNotifierProvider<SettingsProvider>.value(
              value: scene.settings ?? SettingsProvider(),
              child: SingleChildScrollView(child: scene.build(theme)),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _shoot(
  WidgetTester tester,
  _Scene scene, {
  required bool dark,
}) async {
  final theme = _theme(dark: dark);
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = Size(scene.width * 2, scene.height * 2);

  await tester.pumpWidget(_frame(scene, theme));
  // 固定帧（见文件头约束 2）
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 160));

  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_boundaryKey));

  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('编码 PNG 失败：${scene.name}');
    final dir = Directory(_outDir)..createSync(recursive: true);
    final file = File('${dir.path}/${scene.name}${dark ? '-dark' : ''}.png');
    file.writeAsBytesSync(data.buffer.asUint8List());
    // ignore: avoid_print
    print('[DOCSHOT] ${file.path}  ${image.width}×${image.height}');
  });

  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
}

/// 代码块用的示例代码（Kotlin，纯 ASCII —— 等宽字体没有中文字形，
/// 中文注释会渲染成方块；真实代码里的中文注释确实少见，此处保持可读）
const String _codeSample = '''
fun diff(old: ByteArray, next: ByteArray): Patch {
    // skip the common head / tail first
    val head = commonPrefix(old, next)
    val tail = commonSuffix(old, next, head)

    val removed = old.copyOfRange(head, old.size - tail)
    val added   = next.copyOfRange(head, next.size - tail)

    return Patch(
        offset = head,
        removed = removed,
        added = added,
        tail = tail,
    )
}''';

/// 折叠示例：30 行
String _longCode() {
  final b = StringBuffer('class PatchBuilder {\n');
  for (var i = 1; i <= 26; i++) {
    b.writeln('    val step$i = diffAt(old, next, offset = $i * 64)');
  }
  b.writeln('}');
  return b.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SiteStore.instance.init();
    await _loadFont(_uiFamily, _uiFontCandidates);
    await _loadFont('Cascadia Mono', _monoFontCandidates);
    await _loadFont('Consolas', _monoFontCandidates);
    // 图标缺失不致命（只是按钮变方块），单独兜一下不阻断流程
    try {
      await _loadFont('MaterialIcons', _iconFontCandidates);
    } on StateError catch (e) {
      // ignore: avoid_print
      print('[DOCSHOT] 警告：$e —— 图标会渲染成方块');
    }
  });

  final scenes = <_Scene>[
    // ① 代码块（完整展开）
    _Scene(
      name: 'thread-03-code-block',
      width: 720,
      height: 440,
      settings: _CodeSettings(0),
      build: (_) => PostHtmlWidget(
        bbcode: '[code]$_codeSample[/code]',
        fontSize: 15,
        selectable: false,
      ),
    ),

    // ② 代码块（超过 18 行折叠）
    _Scene(
      name: 'thread-04-code-block-folded',
      width: 720,
      height: 540,
      settings: _CodeSettings(18),
      build: (_) => PostHtmlWidget(
        bbcode: '[code]${_longCode()}[/code]',
        fontSize: 15,
        selectable: false,
      ),
    ),

    // ③ 表格（宽）
    _Scene(
      name: 'thread-05-table-wide',
      width: 720,
      height: 410,
      build: (_) => PostHtmlWidget(
        bbcode: '[table][tr][td]设置项[/td][td]默认[/td][td]什么时候动它[/td][/tr]'
            '[tr][td]代码块最大行数[/td][td]18 行[/td][td]想一眼看到更多代码就调大；0 = 完整展开[/td][/tr]'
            '[tr][td]评分区最多显示[/td][td]10 条[/td][td]常在帖子里核对评分明细时调大[/td][/tr]'
            '[tr][td]自动识别链接[/td][td]开[/td][td]裸链接误触时关掉[/td][/tr][/table]',
        fontSize: 15,
        selectable: false,
      ),
    ),

    // ④ 表格（窄，验证折行策略）
    _Scene(
      name: 'thread-06-table-narrow',
      width: 360,
      height: 240,
      build: (_) => PostHtmlWidget(
        // 窄屏用两列表：三列在 320 逻辑宽里会被挤成一列一列的字
        bbcode: '[table][tr][td]设置项[/td][td]什么时候动它[/td][/tr]'
            '[tr][td]代码块最大行数[/td][td]想一眼看到更多代码就调大；0 = 完整展开[/td][/tr]'
            '[tr][td]评分区最多显示[/td][td]常在帖子里核对评分明细时调大[/td][/tr][/table]',
        fontSize: 15,
        selectable: false,
      ),
    ),
  ];

  for (final scene in scenes) {
    for (final dark in [false, true]) {
      testWidgets(
        '${scene.name}${dark ? '（深色）' : ''}',
        (tester) async => _shoot(tester, scene, dark: dark),
      );
    }
  }
}
