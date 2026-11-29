import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/parser/convert/html2bbcode.dart';

void main() {
  setUpAll(() {
    SiteStore.instance.init();
  });

  group('Html2BBCode - 表格转换', () {
    test('基础表格', () {
      const html = '<table><tr><td>单元格1</td><td>单元格2</td></tr></table>';
      final converter = Html2BBCode();
      final result = converter.convert(html);
      expect(result, '[table][tr][td]单元格1[/td][td]单元格2[/td][/tr][/table]');
    });

    test('带 <tbody> 的表格（无额外空白）', () {
      const html =
          '<table><tbody><tr>'
          '<td width="20%"><div align="center"><strong>网盘名称</strong></div></td>'
          '<td width="30%"><div align="center"><strong>官方网址</strong></div></td>'
          '</tr></tbody></table>';
      final converter = Html2BBCode();
      final result = converter.convert(html);
      expect(
        result,
        '[table][tr]'
        '[td][align=center][b]网盘名称[/b][/align][/td]'
        '[td][align=center][b]官方网址[/b][/align][/td]'
        '[/tr][/table]',
      );
    });

    test('表格中含链接', () {
      const html =
          '<table><tr>'
          '<td><a href="https://www.feejii.com/" target="_blank">https://www.feejii.com</a></td>'
          '<td>小飞机网盘</td>'
          '</tr></table>';
      final converter = Html2BBCode();
      final result = converter.convert(html);
      expect(
        result,
        '[table][tr]'
        '[td][url=https://www.feejii.com/]https://www.feejii.com[/url][/td]'
        '[td]小飞机网盘[/td]'
        '[/tr][/table]',
      );
    });

    test('多行多列表格（推荐清单）', () {
      const html =
          '<table><tbody><tr>'
          '<td><div align="center"><strong>网盘名称</strong></div></td>'
          '<td><div align="center"><strong>必须登录下载</strong></div></td>'
          '</tr><tr>'
          '<td><div align="center">小飞机网盘</div></td>'
          '<td><div align="center">❌ 否</div></td>'
          '</tr><tr>'
          '<td><div align="center">蓝奏云</div></td>'
          '<td><div align="center">❌ 否</div></td>'
          '</tr></tbody></table>';
      final converter = Html2BBCode();
      final result = converter.convert(html);
      expect(
        result,
        '[table]'
        '[tr]'
        '[td][align=center][b]网盘名称[/b][/align][/td]'
        '[td][align=center][b]必须登录下载[/b][/align][/td]'
        '[/tr]'
        '[tr]'
        '[td][align=center]小飞机网盘[/align][/td]'
        '[td][align=center]❌ 否[/align][/td]'
        '[/tr]'
        '[tr]'
        '[td][align=center]蓝奏云[/align][/td]'
        '[td][align=center]❌ 否[/align][/td]'
        '[/tr]'
        '[/table]',
      );
    });

    test('真实帖子 HTML 表格片段', () {
      // 从实际帖子 HTML 提取的表格片段（无标签间空白）
      const html =
          ''
          '<font size="4"><strong>一、论坛推荐网盘清单（附金币奖励机制）</strong></font><br>'
          '<br>'
          '<table cellspacing="0" class="t_table" style="width:98%">'
          '<tbody>'
          '<tr>'
          '<td width="20%"><div align="center"><strong>网盘名称</strong></div></td>'
          '<td width="30%"><div align="center"><strong>官方网址</strong></div></td>'
          '<td width="15%"><div align="center"><strong>必须登录下载</strong></div></td>'
          '<td width="15%"><div align="center"><strong>非会员限速</strong></div></td>'
          '<td width="20%"><div align="center"><strong>备注说明</strong></div></td>'
          '</tr>'
          '<tr>'
          '<td><div align="center">小飞机网盘</div></td>'
          '<td><a href="https://www.feejii.com/" target="_blank">https://www.feejii.com</a></td>'
          '<td><div align="center">❌ 否</div></td>'
          '<td><div align="center">❌ 全程不限速</div></td>'
          '<td>论坛签约合作网盘，用户可通过专属通道免费扩容至 1TB，支持大文件稳定传输</td>'
          '</tr>'
          '</tbody>'
          '</table>';
      final converter = Html2BBCode();
      final result = converter.convert(html);
      expect(result, contains('[size=4][b]一、论坛推荐网盘清单（附金币奖励机制）[/b][/size]'));
      expect(
        result,
        contains(
          '[table][tr]'
          '[td][align=center][b]网盘名称[/b][/align][/td]'
          '[td][align=center][b]官方网址[/b][/align][/td]'
          '[td][align=center][b]必须登录下载[/b][/align][/td]'
          '[td][align=center][b]非会员限速[/b][/align][/td]'
          '[td][align=center][b]备注说明[/b][/align][/td]'
          '[/tr]'
          '[tr]'
          '[td][align=center]小飞机网盘[/align][/td]'
          '[td][url=https://www.feejii.com/]https://www.feejii.com[/url][/td]'
          '[td][align=center]❌ 否[/align][/td]'
          '[td][align=center]❌ 全程不限速[/align][/td]'
          '[td]论坛签约合作网盘，用户可通过专属通道免费扩容至 1TB，支持大文件稳定传输[/td]'
          '[/tr][/table]',
        ),
      );
    });
  });

  group('Html2BBCode - 现有功能回归', () {
    test('加粗 strong', () {
      final result = Html2BBCode().convert('<strong>重要内容</strong>');
      expect(result, '[b]重要内容[/b]');
    });

    test('链接 a', () {
      final result = Html2BBCode().convert(
        '<a href="https://example.com" target="_blank">示例</a>',
      );
      expect(result, '[url=https://example.com]示例[/url]');
    });

    test('字体大小 font size', () {
      final result = Html2BBCode().convert('<font size="4">大号文字</font>');
      expect(result, '[size=4]大号文字[/size]');
    });

    test('字体颜色 font color', () {
      final result = Html2BBCode().convert('<font color="Red">红色文字</font>');
      expect(result, '[color=Red]红色文字[/color]');
    });

    test('居中对齐 div align', () {
      final result = Html2BBCode().convert('<div align="center">居中</div>');
      expect(result, '[align=center]居中[/align]');
    });

    test('有序列表 ul.litype_1', () {
      const html =
          '<ul type="1" class="litype_1">'
          '<li>第一项</li>'
          '<li>第二项</li>'
          '</ul>';
      final result = Html2BBCode().convert(html);
      expect(result, '[list=1]\n[*]第一项\n[*]第二项\n[/list]');
    });

    test('水平线 hr', () {
      final result = Html2BBCode().convert('前文<hr>后文');
      expect(result, '前文[hr]后文');
    });
  });

  group('Html2BBCode - blockcode 代码块', () {
    test('省略 </li> 且 <br /> 后带源码换行时不多出空行', () {
      // Discuz 实际结构：<li> 不闭合，<br /> 后的换行会被归入当前 li
      const html =
          '<div class="blockcode"><div id="code_X"><ol>'
          '<li>#!/bin/sh<br />\n'
          '<li>echo hello<br />\n'
          '<li><br />\n'
          '<li>true<br />\n'
          '</ol></div><em>复制代码</em></div>';
      final result = Html2BBCode().convert(html);
      expect(result, contains('[code]#!/bin/sh\necho hello\n\ntrue[/code]'));
    });

    test('正常闭合的 </li> 保持逐行输出', () {
      const html =
          '<div class="blockcode"><div id="code_X"><ol>'
          '<li>a</li><li>b</li>'
          '</ol></div></div>';
      final result = Html2BBCode().convert(html);
      expect(result, contains('[code]a\nb[/code]'));
    });
  });

  group('Html2BBCode - 内联样式属性提取', () {
    test('背景色不误提取 color（background-color 含 color 后缀）', () {
      final result = Html2BBCode().convert(
        '<font style="background-color:green">背景绿</font>',
      );
      expect(result, '[backcolor=green]背景绿[/backcolor]');
    });

    test('color 与 background-color 并存（color 在前）', () {
      final result = Html2BBCode().convert(
        '<font style="color:red;background-color:green">文字</font>',
      );
      expect(result, '[backcolor=green][color=red]文字[/color][/backcolor]');
    });

    test('color 与 background-color 并存（background-color 在前）', () {
      final result = Html2BBCode().convert(
        '<font style="background-color:green;color:red">文字</font>',
      );
      expect(result, '[backcolor=green][color=red]文字[/color][/backcolor]');
    });

    test('font-size 与 color 并存', () {
      final result = Html2BBCode().convert(
        '<font style="font-size:16px;color:red">文字</font>',
      );
      expect(result, '[size=16px][color=red]文字[/color][/size]');
    });

    test('background-color 内部不应被单独提取出 color', () {
      final result = Html2BBCode().convert(
        '<font style="background-color:rgb(0,128,0)">文字</font>',
      );
      expect(result, '[backcolor=rgb(0,128,0)]文字[/backcolor]');
    });
  });

  group('Html2BBCode - 52pojie 代码块转换', () {
    test('parsedown-markdown 带 hljs 高亮的代码块', () {
      // 52pojie（https://www.52pojie.cn/）的代码块样式
      // <code data-highlighted="yes" class="hljs language-smali"> 内含 &amp; 等 HTML 实体
      const html =
          ''
          '<div class="parsedown-markdown">'
          '<pre>'
          '<em class="CopyMyCode" style="cursor: pointer; font-size: 12px; color: rgb(51, 102, 153) !important;"> 复制代码</em>'
          '<em class="hideCode" style="cursor: pointer; font-size: 12px; color: rgb(51, 102, 153) !important;"> 隐藏代码<br></em>'
          '<code data-highlighted="yes" class="hljs language-smali">'
          'v33 = sub_3E398(&amp;v483); \n'
          '   if ( v33 ) \n'
          '     v34 = (time(nullptr) - v33) &gt; 0x4F19FF; \n'
          '   else \n'
          '     v34 = 1; \n'
          '   v452 = v34;'
          '</code>'
          '</pre>'
          '</div>';
      final converter = Html2BBCode();
      final result = converter.convert(html);
      // 应跳过 <em> 按钮文本（复制代码/隐藏代码），只提取 <code> 内代码
      expect(result, contains('[code]'));
      expect(result, contains('[/code]'));
      expect(result, isNot(contains('复制代码')));
      expect(result, isNot(contains('隐藏代码')));
      // HTML 实体应被解码（&amp; → &, &gt; → >）
      expect(result, contains('&v483'));
      expect(result, contains('> 0x4F19FF'));
      // 代码内容应完整包含
      expect(result, contains('v33 = sub_3E398'));
      expect(result, contains('v452 = v34'));
    });

    test('SyntaxHighlighter 插件代码块（td.gutter 行号 + div.line 逐行）', () {
      // 52pojie 的 SyntaxHighlighter 插件把 [code] 渲染成
      // div.syntaxhighlighter > table > tr > [td.gutter 行号, td.code 代码]，
      // 每行一个 div.line，缩进用 &nbsp; 表示；头部还有
      // 「[Python] 纯文本查看 复制代码」工具行。
      // 回归点：不能变成 [table]（行号成列、代码各行挤成一行），
      // 也不能残留工具行文案。
      const html =
          '<div style="padding:15px 0;">'
          '<div style="font-size:12px;">[Python] '
          '<em class="viewsource" num="0">纯文本查看</em> '
          '<em class="copycode" num="0">复制代码</em></div>'
          '<div>'
          '<div id="highlighter_1" class="syntaxhighlighter notranslate python">'
          '<div class="toolbar"><span>'
          '<a href="#" class="toolbar_item command_help help">?</a>'
          '</span></div>'
          '<table><tbody><tr>'
          '<td class="gutter">'
          '<div class="line number1 index0 alt2">01</div>'
          '<div class="line number2 index1 alt1">02</div>'
          '</td>'
          '<td class="code"><div class="container">'
          '<div class="line number1 index0 alt2">'
          '<code class="python keyword">def</code> '
          '<code class="python plain">f():</code></div>'
          '<div class="line number2 index1 alt1">'
          '<code class="python spaces">&nbsp;&nbsp;&nbsp;&nbsp;</code>'
          '<code class="python keyword">return</code> '
          '<code class="python plain">1</code></div>'
          '</div></td>'
          '</tr></tbody></table>'
          '</div>'
          '</div>'
          '</div>';
      final result = Html2BBCode().convert(html);
      expect(result, '[code]def f():\n    return 1[/code]');
      expect(result, isNot(contains('[table]')));
      expect(result, isNot(contains('复制代码')));
      expect(result, isNot(contains('纯文本查看')));
    });

    test('SyntaxHighlighter 原始 HTML（<pre class="brush: …">）：代码在头部容器内', () {
      // App 拿到的是**未执行插件 JS** 的服务端 HTML：代码是头部 div 里的
      // <pre class="brush: …">，而不是浏览器 DOM 里的 div.syntaxhighlighter 表格。
      // 回归点：丢弃「[Python] 纯文本查看 复制代码」时不能连整块代码一起丢掉。
      const html =
          '<div style="padding:15px 0;">'
          '<div style="font-size:12px;">[Python] '
          '<em class="viewsource">纯文本查看</em> '
          '<em class="copycode">复制代码</em></div>'
          '<pre class="brush: python; gutter: true">    def f():\n        return 1</pre>'
          '</div>';
      final result = Html2BBCode().convert(html);
      expect(result, '[code]    def f():\n        return 1[/code]');
      expect(result, isNot(contains('复制代码')));
      expect(result, isNot(contains('纯文本查看')));
      expect(result, isNot(contains('[Python]')));
    });

    test('parsedown-markdown 无 <code> 时回退到子节点', () {
      // 如果 parsedown-markdown 内没有 <code>，不应产生 [code]
      const html = '<div class="parsedown-markdown"><p>普通内容</p></div>';
      final result = Html2BBCode().convert(html);
      expect(result, isNot(contains('[code]')));
      expect(result, contains('普通内容'));
    });
  });

  group('Html2BBCode - 52pojie [md] 站点分支', () {
    tearDown(() => SiteStore.instance.switchTo(0));

    test('52pojie 站点输出 [md] 包裹的 Markdown', () {
      SiteStore.instance.switchTo(1);
      final result = Html2BBCode().convert(
        '<div class="parsedown-markdown"><h2>标题</h2><p>正文</p></div>',
      );
      expect(result, startsWith('[md]'));
      expect(result, endsWith('[/md]'));
      expect(result, contains('## 标题'));
      expect(result, contains('正文'));
    });

    test('其它站点仍输出 BBCode', () {
      final result = Html2BBCode().convert(
        '<div class="parsedown-markdown"><h2>标题</h2></div>',
      );
      expect(result, isNot(contains('[md]')));
      expect(result, contains('标题'));
    });

    test('[md] 内的空行 / 缩进不被空白收敛规则破坏', () {
      // _format 原本把 \n{2,} 收敛成 \n、[ \t]+ 收敛成空格，
      // 会把 Markdown 的段落分隔和嵌套缩进抹掉，导致渲染层解析失败。
      SiteStore.instance.switchTo(1);
      final result = Html2BBCode().convert(
        '<div class="parsedown-markdown">'
        '<h2>标题</h2><p>正文</p>'
        '<ul><li>甲<ul><li>乙</li></ul></li></ul>'
        '<pre><em class="CopyMyCode">复制代码</em>'
        '<code class="language-plain">line1\nline2</code></pre>'
        '</div>',
      );
      expect(result, contains('## 标题\n\n正文'));
      expect(result, contains('    - 乙'));
      expect(result, contains('```plain\nline1\nline2\n```'));
    });
  });

  group('Html2BBCode - 真实帖子段落转换', () {
    test('段落 + 加粗 + 字体', () {
      const html =
          '各位论坛用户：<br>'
          '<br>'
          '近期，我们集中收集并梳理了大家关于网盘使用的意见与建议，'
          '发现用户在“是否需登录下载”“非会员传输速度”等核心体验维度存在较多关切。'
          '为进一步优化资源分享效率与使用体验，现结合相关实测数据及用户反馈，'
          '正式发布论坛<strong>推荐 / 非推荐网盘清单</strong>，'
          '同步明确奖励机制与使用要求，具体内容如下：<br>'
          '<br>'
          '<font size="4"><strong>一、论坛推荐网盘清单（附金币奖励机制）</strong></font><br>';
      final result = Html2BBCode().convert(html);
      expect(result, contains('[b]推荐 / 非推荐网盘清单[/b]'));
      expect(result, contains('[size=4]'));
      expect(result, contains('一、论坛推荐网盘清单（附金币奖励机制）'));
    });
  });
}
