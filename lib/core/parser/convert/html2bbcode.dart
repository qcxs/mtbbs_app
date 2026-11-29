import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as htmlParser;
import 'package:mtbbs/core/app/nav/page_helper.dart';
import 'package:mtbbs/core/app/assets/emoji_loader.dart';
import 'package:mtbbs/core/parser/convert/html2markdown.dart';
import 'package:mtbbs/core/utils/url/url_util.dart';

/// Html2BBCode — 将 Discuz 帖子 HTML 转换为 BBCode 字符串
///
/// 专注于 PC 模板的 Discuz 帖子内容解析。
///
/// [smilieIdMap] 可选（测试/特殊场景注入），smilieId → insertText 映射。
/// [smileyUrlMap] 可选（测试/特殊场景注入），表情图片路径 → insertText 映射，
/// 用于 `<img>` 缺 `smilieid` 时的保底匹配（如私信页）。
/// 未传入时从 [EmojiService] 直接读取当前站点的表情数据（按站点隔离，
/// 不依赖加载时序）；站点数据为空时不还原表情，静默跳过。
class Html2BBCode {
  static final _noRecurseTags = <String>{'code'};
  final List<String> tips = [];
  final Map<String, String>? _customMap;
  final Map<String, String>? _customUrlMap;

  Html2BBCode({
    Map<String, String>? smilieIdMap,
    Map<String, String>? smileyUrlMap,
  }) : _customMap = smilieIdMap,
       _customUrlMap = smileyUrlMap;

  Map<String, String> get _effectiveMap =>
      _customMap ?? EmojiService().smilieIdMap;

  /// 表情图片路径 → insertText：smilieid 缺失时的保底匹配（见 [EmojiService.urlPathMap]）
  Map<String, String> get _effectiveUrlMap =>
      _customUrlMap ?? EmojiService().urlPathMap;

  void _reset() => tips.clear();

  String convert(String html) {
    _reset();
    final doc = htmlParser.parse(html);
    final body = doc.body;
    if (body == null) return '';
    final result = _parseNode(body);
    return _format(result);
  }

  String convertElement(dom.Element el) {
    _reset();
    final result = _parseNode(el);
    return _format(result);
  }

  /// 同 [convertElement]，但只处理 [el] 的子节点，不匹配 [el] 自身的标签。
  /// 用于处理布局容器（如 `<td class="t_f">`）内的内容，避免输出 [td] 等布局标签。
  String convertElementContent(dom.Element el) {
    _reset();
    final result = el.nodes.map((c) => _parseNode(c)).join();
    return _format(result);
  }

  String _parseNode(dom.Node node) {
    if (node.nodeType == dom.Node.TEXT_NODE) return node.text ?? '';
    if (node.nodeType != dom.Node.ELEMENT_NODE) return '';
    final el = node as dom.Element;
    final classResult = _matchByClass(el);
    if (classResult != null) return classResult;
    final complexResult = _matchByOthers(el);
    if (complexResult != null) return complexResult;
    final tagResult = _matchByTagAndAttr(el);
    if (tagResult != null) return tagResult;
    return _parseChildren(el);
  }

  String _parseChildren(dom.Element el) {
    final tag = el.localName ?? '';
    if (_noRecurseTags.contains(tag)) {
      return el.text.trim();
    }
    return el.nodes.map((c) => _parseNode(c)).join();
  }

  String _format(String text) {
    // [code]/[md] 内部空行与缩进属于语义，不能进空白收敛规则：
    // - [code] 的缩进/空行是代码本身
    // - [md] 的 `\n\n` 是 Markdown 段落 / 列表 / 表格的分隔，缩进是嵌套层级
    final blocks = <String>[];
    var out = text.replaceAllMapped(
      RegExp(r'\[md\][\s\S]*?\[/md\]', caseSensitive: false),
      (m) {
        blocks.add(m.group(0)!);
        return '\x00BLOCK${blocks.length - 1}\x00';
      },
    );
    out = out.replaceAllMapped(
      RegExp(r'\[code\][\s\S]*?\[/code\]', caseSensitive: false),
      (m) {
        blocks.add(m.group(0)!);
        return '\x00BLOCK${blocks.length - 1}\x00';
      },
    );
    out = out
        .replaceAll(RegExp(r'\n{2,}'), '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    for (var i = 0; i < blocks.length; i++) {
      out = out.replaceFirst('\x00BLOCK$i\x00', blocks[i]);
    }
    return out;
  }

  /// 从 CSS 内联样式字符串中提取指定属性的值。
  ///
  /// 例如 `_extractStyleValue("color:red; font-size:16px", "color")` → `"red"`。
  /// 属性名不区分大小写，未找到时返回 `null`。
  String? _extractStyleValue(String style, String property) {
    // 锚定属性名起点（^ 或 ;），避免匹配其他属性的后缀，
    // 如 background-color:green 中误提取 color（"color" 是 "background-color" 的后缀）
    final regex = RegExp(
      '(?:^|;)\\s*${RegExp.escape(property)}\\s*:\\s*([^;]+)',
      caseSensitive: false,
    );
    final match = regex.firstMatch(style);
    return match?.group(1)?.trim();
  }

  // ==================== class 匹配 ====================

  String? _matchByClass(dom.Element el) {
    final cls = el.className;
    // 忽略区域
    if (cls.contains('f_a')) return '';
    // 编辑记录：pstatus → [appdata]
    if (cls.contains('pstatus')) {
      final msg = sanitizeText(el.text).trim();
      if (msg.isNotEmpty) {
        return '\n[appdata]${jsonEncode({"type": "pstatus", "message": msg})}[/appdata]\n';
      }
      return '';
    }

    // PC 模板引用：.quote > blockquote → [quote]
    if (cls == 'quote') {
      final bq = el.querySelector('blockquote');
      if (bq != null) return '\n[quote]${_parseChildren(bq)}[/quote]\n';
      return '\n[quote]${_parseChildren(el)}[/quote]\n';
    }
    // PC 模板隐藏内容：.showhide → [hide]（去除标题）
    if (cls == 'showhide') {
      final content = el.nodes
          .where((n) => !(n is dom.Element && n.localName == 'h4'))
          .map((n) => _parseNode(n))
          .join();
      return '\n[hide]$content[/hide]\n';
    }
    // PC 模板隐藏内容（未回复）：.locked → [appdata]
    if (cls == 'locked') {
      final msg = sanitizeText(el.text).trim();
      if (msg.isNotEmpty) {
        return '[appdata]${jsonEncode({"type": "locked", "message": msg})}[/appdata]\n';
      }
      return '';
    }
    // 52pojie Markdown 插件：<div class="parsedown-markdown"> 内是 Parsedown
    // **服务端渲染后的 HTML**（页面里没有 md 原文）。先逆向还原为 Markdown，
    // 再复用既有 markdownToBbcode 转成标准 BBCode 走渲染管线。
    if (el.classes.contains('parsedown-markdown')) {
      return '\n${parsedownHtmlToBbcode(el)}\n';
    }
    // 结束标记：<div class="parsedown-markdown-end_FLAG_xxx">（隐藏、无内容）
    if (cls.contains('parsedown-markdown-end')) return '';

    // PC 模板代码块：.blockcode → [code]
    if (cls == 'blockcode') {
      // 从 <ol><li> 逐行提取，保留换行
      final ol = el.querySelector('ol');
      if (ol != null) {
        // Discuz 的 <li> 常省略闭合标签：`<li>代码<br />` 后面的源码换行
        // 会被 DOM 归入当前 <li>。若原样 join('\n')，每个代码行之间会多出
        // 一个空行；这里只裁掉每行首尾的换行，保留行内缩进与空代码行。
        final lines = ol
            .querySelectorAll('li')
            .map((li) => li.text.replaceAll(RegExp(r'^[\r\n]+|[\r\n]+$'), ''))
            .join('\n');
        return '\n[code]$lines[/code]\n';
      }
      // 无 ol/li 时回退到 el.text
      final codeText = el.text.trim();
      final clean = codeText.replaceAll(RegExp(r'复制代码\s*$'), '').trim();
      return '\n[code]$clean[/code]\n';
    }

    // 52pojie 的 SyntaxHighlighter 插件把 [code] 渲染成
    // <div class="syntaxhighlighter python">：左列 td.gutter 是行号，
    // 右列 td.code 里每行一个 div.line（内部是若干 <code> 片段，
    // 缩进用 &nbsp; 表示）。必须逐行取 .text —— 走通用解析会把每个
    // <code> 的文本 trim 掉并首尾相接，整块代码挤成一行、缩进全丢。
    if (el.classes.contains('syntaxhighlighter')) {
      final code = _extractSyntaxHighlighter(el);
      if (code != null) return '\n[code]$code[/code]\n';
      return '';
    }

    // 代码块头部工具行：「[Python] 纯文本查看 复制代码」。
    // 52pojie 服务端返回的结构是
    // `<div><div>[Python] <em class=viewsource>…</em> <em class=copycode>…</em></div>
    //  <pre class="brush: python">代码</pre></div>`，代码在**同一个** div 里；
    // 只有浏览器执行 SyntaxHighlighter 插件 JS 后，才会变成紧随其后的
    // div.syntaxhighlighter 表格。因此必须确认容器里没有 pre/code/高亮块，
    // 否则会把整块代码一起丢掉。
    if (el.querySelector('div.syntaxhighlighter') == null &&
        el.querySelector('pre, code') == null &&
        el.querySelector('em.copycode, em.viewsource') != null) {
      return '';
    }

    // Discuz 分类信息（threadtype，如 52pojie「招聘」版）：帖子正文不在
    // td.t_f，而是 div.typeoption > table.cgtl（caption 为分类名，每行
    // th 标签 + td 值）。转成「分类名 + 两列表格」，由帖子解析层前置到正文。
    if (cls == 'typeoption') {
      final table = el.querySelector('table');
      if (table == null) return _parseChildren(el);
      final caption = sanitizeText(
        table.querySelector('caption')?.text ?? '',
      ).trim();
      final rows = StringBuffer();
      for (final tr in table.querySelectorAll('tr')) {
        final td = tr.querySelector('td');
        if (td == null) continue;
        final value = _parseChildren(
          td,
        ).replaceAll(RegExp(r'[ \t]*\n[ \t]*'), '\n').trim();
        // 空值项（性别/年龄/有效期等留空字段）不占一行
        if (value.isEmpty) continue;
        final label = sanitizeText(tr.querySelector('th')?.text ?? '').trim();
        rows.write('[tr][td]$label[/td][td]$value[/td][/tr]');
      }
      if (rows.isEmpty) return '';
      final head = caption.isEmpty ? '' : '[b]$caption[/b]\n';
      return '\n$head[table]$rows[/table]\n';
    }
    return null;
  }

  /// 从 52pojie SyntaxHighlighter 容器中逐行提取代码（保留缩进与空行）。
  ///
  /// 只取右列 `td.code` 的行（左列 gutter 是行号）；每行
  /// `div.line` 的 `text` 已按文档顺序拼接好行内 `<code>` 片段，
  /// `&nbsp;` 需还原为空格。返回 null 表示没找到行结构，交回通用解析。
  String? _extractSyntaxHighlighter(dom.Element el) {
    final lineEls = el.querySelectorAll('td.code div.line');
    final lines = lineEls.isNotEmpty
        ? lineEls
        : el.querySelectorAll('div.container div.line');
    if (lines.isEmpty) return null;
    final text = lines
        .map(
          (line) => line.text
              .replaceAll('\u00A0', ' ')
              .replaceAll(RegExp(r'[ \t]+$'), ''),
        )
        .toList();
    // 去掉首尾空行（插件偶尔多渲染空行）
    while (text.isNotEmpty && text.first.trim().isEmpty) {
      text.removeAt(0);
    }
    while (text.isNotEmpty && text.last.trim().isEmpty) {
      text.removeLast();
    }
    if (text.isEmpty) return null;
    return text.join('\n');
  }

  // ==================== 复杂匹配 ====================

  /// 解析图片真实 URL
  ///
  /// 优先级：PC 模板 `file`/`zoomfile` → `src`（跳过占位图）
  String _resolveImageSrc(dom.Element img) {
    // PC 模板：zoom 类图片，file 属性为真实 URL
    if (img.className.contains('zoom')) {
      final file = (img.attributes['file'] ?? '').trim();
      if (file.isNotEmpty && !_isPlaceholder(file)) return file;
      final zoomfile = (img.attributes['zoomfile'] ?? '').trim();
      if (zoomfile.isNotEmpty && !_isPlaceholder(zoomfile)) return zoomfile;
    }
    // 兜底：src
    final src = (img.attributes['src'] ?? '').trim();
    if (src.isNotEmpty && !_isPlaceholder(src)) return src;
    return '';
  }

  bool _isPlaceholder(String url) => isPlaceholderImageUrl(url);

  /// 处理 ignore_js_op 包装器内的各类内容
  String? _handleIgnoreJsOp(dom.Element el) {
    // 1. 图片附件：<img class="zoom" aid="...">
    //    既有真实图片 URL，也有附件元数据（文件名、大小等）
    final zoomImg = el.querySelector('img.zoom[aid]');
    if (zoomImg != null) {
      final src = _resolveImageSrc(zoomImg);
      if (src.isNotEmpty) {
        final url = normalizeUrl(src);
        if (url.isNotEmpty) {
          // 提取元数据：文件名、大小、下载数、上传时间
          String name = '', size = '', downloads = '', uploadTime = '';
          final tip = el.querySelector('.aimg_tip');
          if (tip != null) {
            final strong = tip.querySelector('strong');
            if (strong != null) name = sanitizeText(strong.text);
            final em = tip.querySelector('em.xg1');
            if (em != null) {
              final et = sanitizeText(em.text);
              final sm = RegExp(r'\(([^,]+)').firstMatch(et);
              if (sm != null) size = sm.group(1)!.trim();
              final dm = RegExp(r'下载次数[：:]\s*(\d+)').firstMatch(et);
              if (dm != null) downloads = dm.group(1)!;
            }
            final timeEl = tip.querySelector('p.xg1.y');
            if (timeEl != null) {
              uploadTime = sanitizeText(
                timeEl.text,
              ).replaceAll(RegExp(r'上传\s*$'), '').trim();
            }
          }
          // 兜底：从 attach 链接提取文件名
          if (name.isEmpty) {
            final link = el.querySelector('a[href*="mod=attachment"]');
            if (link != null) name = sanitizeText(link.text);
          }
          if (name.isEmpty) name = '图片';

          // 图片附件布局由渲染层统一控制（占满/封顶），原图 width/height 无布局价值，不再提取
          final aid = zoomImg.attributes['aid'] ?? '';

          final data = jsonEncode({
            'type': 'image_attach',
            'url': url,
            'aid': aid,
            'name': name,
            if (size.isNotEmpty) 'size': size,
            if (downloads.isNotEmpty) 'downloads': downloads,
            if (uploadTime.isNotEmpty) 'uploadTime': uploadTime,
          });
          return '\n[appdata]$data[/appdata]\n';
        }
      }
    }

    // 2. 普通附件检测
    // <img src="...filetype/xxx.gif"> <span id="attach_N">
    //   <a href="...aid=XXX">name.ext</a>
    //   <em class="xg1">(size, 下载次数: N)</em>
    // </span>
    final attachLink = el.querySelector('a[href*="mod=attachment"]');
    if (attachLink != null) {
      final href = attachLink.attributes['href'] ?? '';
      final aidMatch = RegExp(r'aid=([^&]+)').firstMatch(href);
      final name = sanitizeText(attachLink.text);
      final em = el.querySelector('em.xg1');
      final emText = em != null ? sanitizeText(em.text) : '';
      final sizeMatch = RegExp(r'\(([^,]+)').firstMatch(emText);
      final size = sizeMatch?.group(1)?.trim() ?? '';
      final dlMatch = RegExp(r'下载次数[：:]\s*(\d+)').firstMatch(emText);
      final downloads = dlMatch?.group(1) ?? '';

      final data = jsonEncode({
        'type': 'attach',
        'aid': aidMatch?.group(1) ?? '',
        'name': name,
        if (size.isNotEmpty) 'size': size,
        'url': normalizeUrl(href),
        if (downloads.isNotEmpty) 'downloads': downloads,
      });
      return '\n[appdata]$data[/appdata]\n';
    }

    // ---- 非附件内容：由子节点处理器处理（script → detectPlayer / flv_ 等）----
    return null;
  }

  String? _matchByOthers(dom.Element el) {
    final cls = el.className;

    // PC 模板隐藏内容：comiis_p10 bg_e f14（登录提示）
    if (cls.contains('comiis_p10 bg_e f14')) {
      if (el.querySelector('h3.f_c') != null &&
          el.querySelector('a[href*="action=login"]') != null)
        return '\n[color=#999][size=2]需要登录查看，点击上方「登录」按钮[/size][/color]\n';
    }
    return null;
  }

  // ==================== 标签属性匹配 ====================

  String? _matchByTagAndAttr(dom.Element el) {
    final tag = el.localName ?? '';
    final cls = el.className;

    if (tag == 'script') {
      final sc = el.text;
      // Bilibili 视频嵌入
      if (sc.contains('flv_') && sc.contains('player.bilibili.com')) {
        final idx = sc.indexOf('bvid=');
        if (idx >= 0) {
          final after = sc.substring(idx + 5);
          final end = after.indexOf(RegExp("[&'\" ]"));
          if (end > 0)
            return '[media=x,500,375]https://b23.tv/BV${after.substring(0, end)}[/media]';
        }
      }
      // 音频嵌入（detectPlayer）
      if (sc.contains('detectPlayer')) {
        final audioMatch = RegExp(
          "detectPlayer\\([^,]+,[^,]+,\\s*[\"']([^\"']+)[\"']",
        ).firstMatch(sc);
        if (audioMatch != null) return '[audio]${audioMatch.group(1)}[/audio]';
      }
      // Flash 嵌入（AC_FL_RunContent）→ [flash]reload值[/flash]
      if (sc.contains('AC_FL_RunContent')) {
        final reload = el.attributes['reload'] ?? '';
        if (reload.isNotEmpty) {
          return '\n[flash]$reload[/flash]\n';
        }
        return '';
      }
      return '';
    }

    // PC 模板媒体嵌入容器
    if (cls.contains('media')) return '';
    // 提示区域
    if (cls.contains('tip')) return '';

    // PC 模板：ignore_js_op 包装器
    if (tag == 'ignore_js_op') {
      final handled = _handleIgnoreJsOp(el);
      if (handled != null) return handled;
      // 回退：处理子节点（script → media/audio, span → bilibili 等）
      return _parseChildren(el);
    }

    // 代码块原始形态：52pojie SyntaxHighlighter 插件的
    // `<pre class="brush: python; gutter: true">`。浏览器里由插件 JS 转成
    // div.syntaxhighlighter 表格，App 拿到的是**未执行 JS** 的原始 HTML。
    // 必须原样取 text 并包进 [code]：走通用解析会被 _format 压掉缩进，
    // 也拿不到「整块代码」的语义。
    if (tag == 'pre') {
      final text = el.text
          .replaceAll('\u00A0', ' ')
          .replaceAll(RegExp(r'^[\r\n]+'), '')
          .replaceAll(RegExp(r'[\r\n]+$'), '');
      if (text.trim().isEmpty) return '';
      return '\n[code]$text[/code]\n';
    }

    // 文本样式
    if (tag == 'strong' || tag == 'b') return '[b]${_parseChildren(el)}[/b]';
    if (tag == 'i') return '[i]${_parseChildren(el)}[/i]';
    if (tag == 'u') return '[u]${_parseChildren(el)}[/u]';
    if (tag == 'strike') return '[s]${_parseChildren(el)}[/s]';

    // 链接
    if (tag == 'a') {
      final href = el.attributes['href'] ?? '';
      final content = _parseChildren(el);
      if (href.startsWith('mailto:'))
        return '[email=${href.replaceFirst('mailto:', '')}]$content[/email]';
      if (href.contains('wpa.qq.com')) {
        final qqMatch = RegExp(r'uin=(\d+)').firstMatch(href);
        return qqMatch != null ? '[qq]${qqMatch.group(1)}[/qq]' : '';
      }
      if (href.startsWith('javascript:')) return content;
      return '[url=$href]$content[/url]';
    }

    // 字体
    if (tag == 'font') {
      var res = _parseChildren(el);
      final styleAttr = el.attributes['style'] ?? '';

      // HTML 属性（<font color="red" size="3" face="Arial">）
      final attrColor = el.attributes['color'];
      final attrSize = el.attributes['size'];
      final attrFace = el.attributes['face'];

      // 内联样式（<font style="color:rgb(...);font-size:16px">）兜底
      final styleColor = attrColor ?? _extractStyleValue(styleAttr, 'color');
      final styleSize = attrSize ?? _extractStyleValue(styleAttr, 'font-size');
      final styleFace =
          attrFace ?? _extractStyleValue(styleAttr, 'font-family');
      final bg = _extractStyleValue(styleAttr, 'background-color');

      if (styleColor != null) res = '[color=$styleColor]$res[/color]';
      if (styleSize != null) res = '[size=$styleSize]$res[/size]';
      if (styleFace != null) res = '[font=$styleFace]$res[/font]';
      if (bg != null && bg.isNotEmpty)
        res = '[backcolor=$bg]$res[/backcolor]';
      return res;
    }

    // 对齐
    if (tag == 'div' && el.attributes.containsKey('align')) {
      return '[align=${el.attributes['align']}]${_parseChildren(el)}[/align]';
    }

    // 列表
    if (tag == 'ul') {
      final type = el.attributes['type'] ?? '';
      final cn = el.className;
      String listType = '';
      if (cn.contains('litype_1'))
        listType = '1';
      else if (cn.contains('litype_2'))
        listType = 'a';
      else if (type.isNotEmpty)
        listType = type;
      var li = '';
      for (final child in el.children) {
        if (child.localName == 'li') li += '[*]${_parseChildren(child)}\n';
      }
      // 无 <li> 时的保底：直接输出子节点内容
      if (li.trim().isEmpty) {
        li = _parseChildren(el).trim();
        if (li.isEmpty) return '';
      }
      return listType.isNotEmpty
          ? '[list=$listType]\n$li[/list]'
          : '[list]\n$li[/list]';
    }

    // 图片
    if (tag == 'img') {
      // 表情：优先用 smilieid 精确匹配
      final smilieId = el.attributes['smilieid'];
      if (smilieId != null && smilieId.isNotEmpty) {
        final entry = _effectiveMap[smilieId];
        if (entry != null) return entry;
        return '';
      }
      final imgSrc = _resolveImageSrc(el);
      if (imgSrc.isEmpty) return '';
      final src = normalizeUrl(imgSrc);
      if (src.isEmpty) return '';
      // 表情保底：部分页面（如私信）不输出 smilieid，按图片路径反查。
      // 用 path 而非完整 URL，避免原站 / CDN 域名差异导致匹配失败。
      final smiley = _effectiveUrlMap[Uri.tryParse(src)?.path];
      if (smiley != null) return smiley;
      // 普通图片
      final w = el.attributes['width'];
      final h = el.attributes['height'];
      if (w != null && h != null) return '[img=$w,$h]$src[/img]';
      return '[img]$src[/img]';
    }

    // 水平线
    if (tag == 'hr') return '[hr]';
    // 表格
    if (tag == 'table') return '[table]${_parseChildren(el)}[/table]';
    if (tag == 'tr') return '[tr]${_parseChildren(el)}[/tr]';
    if (tag == 'td' || tag == 'th') {
      return '[$tag]${_parseChildren(el)}[/$tag]';
    }
    if (tag == 'tbody') return _parseChildren(el);
    // 嵌入对象（跳过）
    if (tag == 'embed' || tag == 'object') return '';
    // 换行
    if (tag == 'br') return '\n';

    return null;
  }
}
