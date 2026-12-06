part of 'bbcode2html.dart';

// 预编译正则：convert() 是每帖渲染的热路径，Dart 不会把函数内的 RegExp
// 字面量提升为常量，每次调用都会重新编译（一帖 20+ 次）。统一提到顶层，
// 整个进程只编译一次；语义与原来的内联写法逐字一致。
final _reCodeBlock = RegExp(
  r'\[code\]([\s\S]*?)\[/code\]',
  caseSensitive: false,
);
final _reAppdataBlock = RegExp(
  r'\[appdata\]([\s\S]*?)\[/appdata\]',
  caseSensitive: false,
);
final _reMdBlock = RegExp(r'\[md\]([\s\S]*?)\[/md\]', caseSensitive: false);
final _reBold = RegExp(r'\[b\]', caseSensitive: false);
final _reBoldEnd = RegExp(r'\[\/b\]', caseSensitive: false);
final _reItalic = RegExp(r'\[i\]', caseSensitive: false);
final _reItalicEnd = RegExp(r'\[\/i\]', caseSensitive: false);
final _reUnderline = RegExp(r'\[u\]', caseSensitive: false);
final _reUnderlineEnd = RegExp(r'\[\/u\]', caseSensitive: false);
final _reStrike = RegExp(r'\[s\]', caseSensitive: false);
final _reStrikeEnd = RegExp(r'\[\/s\]', caseSensitive: false);
final _reHr = RegExp(r'\[hr\]', caseSensitive: false);
final _reQuote = RegExp(r'\[quote\]([\s\S]*?)\[/quote\]', caseSensitive: false);
final _reFree = RegExp(r'\[free\]([\s\S]*?)\[/free\]', caseSensitive: false);
final _reHide = RegExp(
  r'\[hide(?:=[^\]]*)?\]([\s\S]*?)\[/hide\]',
  caseSensitive: false,
);
final _reEmailWithValue = RegExp(
  r'\[email=([^\]]+)\]([\s\S]*?)\[\/email\]',
  caseSensitive: false,
);
final _reEmail = RegExp(r'\[email\]([\s\S]*?)\[\/email\]', caseSensitive: false);
final _reQq = RegExp(r'\[qq\](\d+)\[\/qq\]', caseSensitive: false);
final _reMedia = RegExp(
  r'\[media(?:=[^\]]+)?\]([\s\S]+?)\[\/media\]',
  caseSensitive: false,
);
final _reAudio = RegExp(r'\[audio\]([\s\S]*?)\[\/audio\]', caseSensitive: false);
final _reFlash = RegExp(r'\[flash\]([\s\S]*?)\[\/flash\]', caseSensitive: false);
final _reImg = RegExp(
  r'\[img(?:=([^\]]*))?\]([\s\S]*?)\[\/img\]',
  caseSensitive: false,
);
final _reUrl = RegExp(
  r'\[url(?:=([^\]]*))?\]([\s\S]*?)\[\/url\]',
  caseSensitive: false,
);
final _reBrRun = RegExp(r'(<br>\s*){3,}', caseSensitive: false);

// [md] 块内 Markdown → HTML 后的后处理正则（同样在每帖热路径上）
final _rePreCode = RegExp(r'<pre><code[^>]*>([\s\S]*?)</code></pre>');
final _reTrailingNewline = RegExp(r'\r?\n$');
final _reHtmlImgTag = RegExp(r'<img\b[^>]*>');
final _reHtmlImgSrc = RegExp(r'''src=["']([^"']*)["']''');
final _reHtmlHref = RegExp(r'''<a href=["']([^"']*)["']''');

/// [BBCode2Html.convert] 的实现（命名扩展，跨库可用）。
///
/// 匿名扩展不会被导出，外部 `import bbcode2html.dart` 后需能直接调用
/// `converter.convert(...)`，因此这里必须显式命名。
extension BBCode2HtmlConvert on BBCode2Html {
  /// 转换主入口
  String convert(String input) {
    var html = htmlEscape(input);
    final appdataList = <String>[];
    // codeBlocks / imageUrls / mathBlocks 为公开输出字段，每次转换前清空
    codeBlocks.clear();
    imageUrls.clear();
    mathBlocks.clear();
    _imageSlots.clear();

    // ========== 0. 保护 [code] 块（内部一律按纯文本处理） ==========
    // 必须早于 [appdata]：`[code][appdata]{…}[/appdata][/code]` 里的 appdata
    // 属于"被展示的代码原文"，不该被解析。若让 [appdata] 先替换，它会变成
    // `\x00APPDATA*` 占位符，而该占位符只在 HTML 中还原——此刻它已被收进
    // codeBlocks（一个 Dart 字符串，不在 HTML 里），于是永远还原不了，
    // 代码块里就只剩一个占位符。
    html = html.replaceAllMapped(
      _reCodeBlock,
      (m) {
        // 存原始代码文本（codeBlocks 供高亮组件使用，还原时才转 HTML）。
        // 注意：此处的 m.group(1) 已被开头 htmlEscape 转义，须反转义还原，
        // 否则占位元素分支（高亮组件不经 HTML 实体解码）会显示
        // &gt;/&lt; 等实体原文。
        codeBlocks.add(unescapeHtml(m.group(1)!));
        return '\x00CODE${codeBlocks.length - 1}\x00';
      },
    );

    // ========== 1. 保护 [appdata] 块（JSON 不应被 HTML 转义） ==========
    html = html.replaceAllMapped(
      _reAppdataBlock,
      (m) {
        final raw = m.group(1) ?? '';
        // 此时 raw 已被 htmlEscape 转义过，需要还原才能解析 JSON
        final json = unescapeHtml(raw);
        appdataList.add(_renderAppdata(json));
        return '\x00APPDATA${appdataList.length - 1}\x00';
      },
    );

    // ========== 1.5 保护 [md] 块（Markdown 原文，渲染时再转 HTML） ==========
    // 必须晚于 [code]/[appdata]：公式与附件以 [appdata] 内嵌在 Markdown 里，
    // 先变成占位符，Markdown 解析器就不会看到 JSON 里的 `*` / `_` / `[]`。
    //
    // 只有服务端原生支持 `[md]` 的站点（52pojie）才解析 Markdown；其它站点
    // （含 MT）保持原样：标签本身作为文字显示出来，内容不做 Markdown 解析。
    // 不要把标签删掉 —— 用户需要看到"这里有 [md]"，否则会以为标签凭空消失。
    final mdBlocks = <String>[];
    if (_supportsMd) {
      html = html.replaceAllMapped(
        _reMdBlock,
        (m) {
          mdBlocks.add(unescapeHtml(m.group(1)!));
          return '\x00MD${mdBlocks.length - 1}\x00';
        },
      );
    }

    // ========== 2. 移除被禁用的标签（保留内容） ==========
    // 放在 [code]/[appdata] 保护之后：两者都已是占位符，既不会被剥离误伤，
    // 代码块内部也保持原样（代码要原样显示，不该被样式标签清理）
    if (_disabledTags != null && _disabledTags.isNotEmpty) {
      html = _stripDisabledTags(html);
    }

    // ========== 3. 替换 BBCode 标签 ==========

    // 字体尺寸 [size=N] — 1~9 映射到 CSS px，支持直接写 xxpx
    html = _replaceTag(html, 'size', (_, v) {
      final trimmed = v.trim();
      if (trimmed.endsWith('px')) {
        return '<span style="font-size:$trimmed">';
      }
      final px = switch (trimmed) {
        '1' => '10',
        '2' => '12',
        '3' => '14',
        '4' => '18',
        '5' => '24',
        '6' => '32',
        '7' => '48',
        '8' => '64',
        '9' => '80',
        _ => trimmed,
      };
      return '<span style="font-size:${px}px">';
    }, '</span>');

    // 颜色 [color=...]
    // 使用 <span style="color:..."> 而非 <font color="...">：
    // inline style 是 CSS 标准，且能统一承载 _normalizeColor 的归一化结果
    // 非法颜色值（_normalizeColor 返回空串）时省略样式，避免渲染器解析异常
    html = _replaceTag(html, 'color', (_, v) {
      final c = BBCode2Html._normalizeColor(v);
      return c.isEmpty ? '<span>' : '<span style="color:$c">';
    }, '</span>');

    // 背景色 [backcolor=...]
    html = _replaceTag(html, 'backcolor', (_, v) {
      final c = BBCode2Html._normalizeColor(v);
      return c.isEmpty ? '<span>' : '<span style="background-color:$c">';
    }, '</span>');

    // 对齐 [align=...]
    // 使用 CSS text-align 而非已废弃的 HTML align 属性
    html = _replaceTag(
      html,
      'align',
      (_, v) => '<div style="text-align:$v">',
      '</div>',
    );

    // 粗体
    html = html.replaceAllMapped(_reBold, (_) => '<strong>');
    html = html.replaceAllMapped(_reBoldEnd, (_) => '</strong>');

    // 斜体
    html = html.replaceAllMapped(_reItalic, (_) => '<i>');
    html = html.replaceAllMapped(_reItalicEnd, (_) => '</i>');

    // 字体 [font=xxx]
    html = _replaceTag(
      html,
      'font',
      (_, v) => '<span style="font-family:${v.trim()}">',
      '</span>',
    );

    // 下划线
    html = html.replaceAllMapped(_reUnderline, (_) => '<u>');
    html = html.replaceAllMapped(_reUnderlineEnd, (_) => '</u>');

    // 删除线
    html = html.replaceAllMapped(_reStrike, (_) => '<strike>');
    html = html.replaceAllMapped(_reStrikeEnd, (_) => '</strike>');

    // 分割线
    html = html.replaceAllMapped(_reHr, (_) => '<hr>');

    // 引用 [quote]...[/quote]
    html = html.replaceAllMapped(
      _reQuote,
      (m) => '<blockquote>${m.group(1)!.trim()}</blockquote>',
    );

    // 免费信息 [free]...[/free]
    html = html.replaceAllMapped(
      _reFree,
      (m) => '<blockquote class="bbcode-free">${m.group(1)!.trim()}</blockquote>',
    );

    // 隐藏内容 [hide]...[/hide]（支持 [hide=参数]）
    html = html.replaceAllMapped(
      _reHide,
      (m) =>
          '<blockquote>${_labelBlock('隐藏内容', m.group(1)!.trim())}</blockquote>',
    );

    // 列表 [list] / [list=1] / [list=a] → 带内联前缀的段落（见 _convertLists）
    html = _convertLists(html);

    // email
    html = html.replaceAllMapped(
      _reEmailWithValue,
      (m) => '<a href="mailto:${m.group(1)}">${m.group(2)}</a>',
    );
    html = html.replaceAllMapped(
      _reEmail,
      (m) => '<a href="mailto:${m.group(1)}">${m.group(1)}</a>',
    );

    // QQ
    html = html.replaceAllMapped(
      _reQq,
      (m) =>
          '<a href="http://wpa.qq.com/msgrd?v=3&uin=${m.group(1)}&site=discuz&from=discuz&menu=yes" target="_blank">QQ: ${m.group(1)}</a>',
    );

    // 表格（嵌套安全）：栈式匹配最外层 [table]，td 内容递归处理嵌套表格
    html = _convertTables(html);

    // [media] / [audio] / [flash] → 统一占位符 [标签] 内容
    String _placeholder(String label, String content) =>
        '<a href="$content" target="_blank">[$label] $content</a>';

    html = html.replaceAllMapped(
      _reMedia,
      (m) => _placeholder('视频', m.group(1)!.trim()),
    );

    html = html.replaceAllMapped(
      _reAudio,
      (m) => _placeholder('音频', m.group(1)!.trim()),
    );

    html = html.replaceAllMapped(
      _reFlash,
      (m) => _placeholder('Flash', m.group(1)?.trim() ?? ''),
    );

    // [img=W,H]...[/img] 和 [img]...[/img]
    html = html.replaceAllMapped(
      _reImg,
      (m) {
        var src = m.group(2)?.trim() ?? '';
        final dims = m.group(1);
        var width = '';
        if (dims != null) {
          final parts = dims.split(',');
          if (parts.isNotEmpty) {
            final w = parts[0].trim();
            if (w.isNotEmpty && double.tryParse(w) != null) {
              width = ' width="$w"';
            }
          }
        }
        final tag = '<img src="$src"$width />';
        // src 在开头 htmlEscape 时已被转义，数据层负责还原成可直接使用的
        // URL 交给渲染层（渲染层不碰实体解码）
        return src.isEmpty ? tag : _emitContentImage(unescapeHtml(src), tag);
      },
    );

    // URL [url=href]text[/url] 和 [url]href[/url]
    html = html.replaceAllMapped(
      _reUrl,
      (m) {
        final rawHref = (m.group(1) ?? m.group(2) ?? '').trim();
        final text = (m.group(2) ?? '').trim();
        // 作者可能直接发相对地址（如 forum.php?mod=viewthread&tid=1）。
        // 解析层保留原文，这里按注入的站点 base 补全，供点击时直接打开。
        final base = _baseUrl;
        final href = base == null || base.isEmpty
            ? rawHref
            : resolveContentUrl(rawHref, base: base);
        return '<a href="$href" target="_blank">$text</a>';
      },
    );

    // 注意：Discuz 的背景色标签是 [backcolor]，`[background=…]` 不是合法标签，
    // 按纯文本原样显示，不在此转换。

    // ========== 4. 表情替换 ==========
    html = _replaceEmoji(html);

    // ========== 4.5 展开 [md] 块：Markdown → HTML ==========
    for (int i = 0; i < mdBlocks.length; i++) {
      html = html.replaceFirst(
        '\x00MD$i\x00',
        _renderMarkdownBlock(mdBlocks[i]),
      );
    }

    // ========== 5. 换行 ==========
    html = html.replaceAll('\n', '<br>');

    // 折叠连续 3+ 的 <br> 为最多 2 个，防止因格式化换行导致大量空白
    html = html.replaceAll(_reBrRun, '<br><br>');

    // 清理块级 HTML 容器前后的格式化 <br>
    html = _removeAdjacentLineBreaks(html);

    // ========== 6. 自动识别纯文本 URL ==========
    if (_autoDetectUrls) {
      html = _autoLinkUrls(html);
    }

    // ========== 7. 恢复 [code] 块 ==========
    for (int i = 0; i < codeBlocks.length; i++) {
      html = html.replaceFirst(
        '\x00CODE$i\x00',
        _emitCodePlaceholder
            // 占位元素：保持容器结构完整，由渲染层
            // 按 data-code-index 原地替换为代码高亮组件
            ? '<div class="bbcode-code" data-code-index="$i"></div>'
            : _codeToHtml(codeBlocks[i]),
      );
    }

    // ========== 7. 恢复 [appdata] 块 ==========
    for (int i = 0; i < appdataList.length; i++) {
      html = html.replaceFirst('\x00APPDATA$i\x00', appdataList[i]);
    }

    // ========== 8. 落地正文图片（按文档顺序编号） ==========
    html = _resolveContentImages(html);

    return html;
  }

  /// `[md]` 块内容 → HTML（交给 flutter_widget_from_html 渲染）
  ///
  /// 代码块与图片复用正文既有占位机制，保证高亮、图片缓存与画廊顺序一致：
  /// - `<pre><code>` → `\x00CODE*`（step 7 落地为 `data-code-index`）
  /// - `<img>` → 图片发射点（step 8 落地并登记 [imageUrls]）
  String _renderMarkdownBlock(String markdown) {
    var html = md.markdownToHtml(
      markdown,
      extensionSet: md.ExtensionSet.gitHubFlavored,
    );
    // 列表展平为「带前缀的普通段落」：渲染器自带的列表标记会整体左缩进，
    // 与网页的 `1. xxx` 不一致（见 _flattenMarkdownLists）。
    html = _flattenMarkdownLists(html);
    html = html.replaceAllMapped(_rePreCode, (m) {
      // 围栏代码块按 CommonMark 在 `</code>` 前带一个收尾换行；
      // 原样交给高亮组件会多渲染一行空行（含行号），这里只去掉这一个换行
      final code = unescapeHtml(m.group(1)!)
          .replaceFirst(_reTrailingNewline, '');
      codeBlocks.add(code);
      return '\x00CODE${codeBlocks.length - 1}\x00';
    });
    html = html.replaceAllMapped(_reHtmlImgTag, (m) {
      final tag = m.group(0)!;
      final src = _reHtmlImgSrc.firstMatch(tag);
      final url = _resolveUrl(unescapeHtml(src?.group(1) ?? ''));
      if (url.isEmpty) return '';
      return _emitContentImage(url, '<img src="$url" />');
    });
    html = html.replaceAllMapped(
      _reHtmlHref,
      (m) =>
          '<a href="${_resolveUrl(unescapeHtml(m.group(1)!))}" target="_blank"',
    );
    // 块间换行按 HTML 语义当空格；否则会在 step 5 被转成多余的 <br>
    return html.replaceAll('\r\n', '\n').replaceAll('\n', ' ');
  }
}
