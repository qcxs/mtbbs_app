import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:mtbbs/api/helpers.dart';
import 'package:mtbbs/core/app/nav/page_helper.dart';

/// [extractPaginationFromLinks] 的行为契约 —— 从 `<a>` 链接兜底推断分页。
///
/// 关键约束：**帖子正文 / 楼层里的链接属于用户内容，不能当分页依据**。
/// 回归来源：tid=174316 单页帖子正文里引用了别的帖子（`...?tid=174230&page=2`），
/// 被误判成 2 页，进而重复拉取并显示重复评论。
void main() {
  group('分页链接兜底提取', () {
    test('正文里的 page=N 链接不得污染分页（单页帖子 → 1 页）', () {
      // 真实结构：单页帖子没有 .pg，正文里有跨帖引用链接（page=2），
      // 每个楼层还带"回复/只看该作者"按钮（page=1）。
      final doc = html_parser.parse('''
<html><body>
<div id="postlist">
  <table id="pid11934419">
    <tr>
      <td class="t_f"><a href="https://bbs.binmt.cc/forum.php?mod=viewthread&tid=174230&page=2&mobile=2">帖子</a></td>
      <td><a href="forum.php?mod=post&action=reply&fid=50&tid=174316&page=1">回复</a></td>
    </tr>
  </table>
  <table id="pid11934436">
    <tr><td class="t_f"><div class="t_fsz">正文</div></td></tr>
  </table>
</div>
</body></html>
''');
      final p = extractPaginationFromLinks(doc);
      expect(p['currentPage'], 1);
      expect(p['totalPages'], 1);
    });

    test('正文单元格（td.t_f / .t_fsz）内的链接同样排除', () {
      final doc = html_parser.parse('''
<html><body>
<table><tr><td class="t_f"><a href="/forum.php?mod=viewthread&tid=1&page=5">x</a>
<div class="t_fsz"><a href="/forum.php?mod=viewthread&tid=2&page=7">y</a></div></td></tr></table>
</body></html>
''');
      final p = extractPaginationFromLinks(doc);
      expect(p['totalPages'], 1);
    });

    test('正文外的真实分页链接仍能识别（多页帖子 → 2 页）', () {
      final doc = html_parser.parse('''
<html><body>
<div class="pgbtn"><a class="bm_h" href="thread-174230-2-1.html">下一页 »</a></div>
<div id="postlist">
  <table id="pid1"><tr><td class="t_f">hi</td></tr></table>
</div>
</body></html>
''');
      final p = extractPaginationFromLinks(doc);
      expect(p['currentPage'], 1);
      expect(p['totalPages'], 2);
    });
  });

  group('hasNextPage（链接式分页的结束信号）', () {
    test('个人空间列表：只有 .pg + 下一页链接时判为还有下一页', () {
      // 实测结构：没有「共 N 页」，只有 <div class="pg"><a href="...page=2">下一页</a>
      final doc = html_parser.parse('''
<html><body>
<div class="pgs cl mtm"><div class="pg">
  <a href="https://bbs.binmt.cc/home.php?mod=space&uid=1&do=thread&view=me&type=reply&order=dateline&page=2">下一页</a>
</div></div>
</body></html>
''');
      expect(hasNextPage(doc), isTrue);
    });

    test('末页「下一页」是 span（无链接）时判为结束', () {
      final doc = html_parser.parse('''
<html><body>
<div class="pg"><a href="...&page=4">上一页</a><span class="nxt">下一页</span></div>
</body></html>
''');
      expect(hasNextPage(doc), isFalse);
    });

    test('伪静态 thread-TID-PAGE-1.html 的下一页也能识别', () {
      final doc = html_parser.parse('''
<html><body>
<a class="nxt" href="thread-174230-3-1.html">下一页 »</a>
</body></html>
''');
      expect(hasNextPage(doc), isTrue);
    });

    test('克米下拉框：最后一项大于当前项才算有下一页', () {
      final multi = html_parser.parse('''
<html><body>
<div class="comiis_page"><select id="dumppage">
  <option value="1" selected>第1页</option><option value="3">第3页</option>
</select></div>
</body></html>
''');
      expect(hasNextPage(multi), isTrue);

      final last = html_parser.parse('''
<html><body>
<div class="comiis_page"><select id="dumppage">
  <option value="1">第1页</option><option value="3" selected>第3页</option>
</select></div>
</body></html>
''');
      expect(hasNextPage(last), isFalse);
    });

    test('完全没有分页控件时判为结束', () {
      expect(hasNextPage(html_parser.parse('<html><body>hi</body></html>')), isFalse);
    });
  });

  group('pagedFields：totalPages=0 表示未知，hasMore 才可靠', () {
    test('个人空间列表只有下一页：totalPages=0，hasMore=true', () {
      final pg = pagedFields(html_parser.parse('''
<html><body>
<div class="pgs cl mtm"><div class="pg">
  <a href="https://bbs.binmt.cc/home.php?mod=space&uid=1&do=thread&view=me&type=reply&order=dateline&page=2">下一页</a>
</div></div>
</body></html>
'''));
      expect(pg['currentPage'], 1);
      expect(pg['totalPages'], 0);
      expect(pg['hasMore'], isTrue);
    });

    test('末页只有上一页：totalPages=当前页，hasMore=false', () {
      final pg = pagedFields(html_parser.parse('''
<html><body>
<div class="pg"><strong>3</strong><a href="...&page=2">上一页</a><span class="nxt">下一页</span></div>
</body></html>
'''));
      expect(pg['currentPage'], 3);
      expect(pg['totalPages'], 3);
      expect(pg['hasMore'], isFalse);
    });

    test('标准 Discuz「共 N 页」仍然给出真实总页数', () {
      final pg = pagedFields(html_parser.parse('''
<html><body>
<div class="pg">
  <strong>2</strong>
  <a href="...&page=3">3</a>
  <label><span title="共 9 页">/ 9 页</span></label>
  <a class="nxt" href="...&page=3">下一页</a>
</div>
</body></html>
'''));
      expect(pg['currentPage'], 2);
      expect(pg['totalPages'], 9);
      expect(pg['hasMore'], isTrue);
    });

    test('只有数字页码链接时用最大页码当总页数', () {
      final pg = pagedFields(html_parser.parse('''
<html><body>
<div class="pg"><strong>2</strong>
  <a href="...&page=3">3</a><a href="...&page=4">4</a>
</div>
</body></html>
'''));
      expect(pg['totalPages'], 4);
      expect(pg['hasMore'], isTrue);
    });

    test('单页（无分页控件）仍然是一页', () {
      final pg = pagedFields(html_parser.parse('<html><body>hi</body></html>'));
      expect(pg['currentPage'], 1);
      expect(pg['totalPages'], 1);
      expect(pg['hasMore'], isFalse);
    });
  });
}
