import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/api/home/notice/parse.dart' as notice_parse;

/// 提醒列表解析（`home.php?mod=space&do=notice`）
///
/// 真实样本来自 MT 论坛（2026-12-15）：
/// - `view=interactive&type=poke` 的「待回打招呼」行 → `dl#pokeQuery_{uid}`
/// - `view=interactive&type=friend` 的「好友申请」行 → `dl#pendingFriend_{uid}`
/// 两者都不是已处理提醒的 `dl#notice_{id}`，但共用同一套 `dd.avt` + `dd.ntc_body`。
void main() {
  const head =
      '<html><body><div id="ct">'
      '<input type="hidden" name="formhash" value="abc12345" />';
  const tail = '</div></body></html>';

  group('提醒列表解析', () {
    test('打招呼待处理行（pokeQuery_）能解析，动作摘成 actions', () {
      const html =
          '$head'
          '<dl class="cl " id="pokeQuery_161163" notice="7056272">'
          '<dd class="m avt mbn">'
          '<a href="https://bbs.binmt.cc/space-uid-161163.html">'
          '<img src="https://cdn.binmt.cc/uc_server/images/noavatar_small.gif"></a>'
          '</dd>'
          '<dt>'
          '<a class="d b" href="home.php?mod=spacecp&amp;ac=common&amp;op=ignore'
          '&amp;authorid=161163&amp;type=poke&amp;handlekey=noticeignore">屏蔽</a>'
          '<span class="xg1 xw0"><span title="2026-12-15 19:39">半小时前</span></span>'
          '</dt>'
          '<dd class="ntc_body">'
          '<a href="https://bbs.binmt.cc/space-uid-161163.html" class="xi2">ptr</a>: '
          '<span class="xw0"><img alt="wx" '
          'src="https://cdn.binmt.cc/static/image/poke/wx.gif" class="vm"> '
          '微笑, 说:大佬，打扰了。请问github.com/q&nbsp;</span>'
          '<a href="https://bbs.binmt.cc/home.php?mod=spacecp&amp;ac=poke'
          '&amp;op=reply&amp;uid=161163&amp;from=notice" class="xw1">回打招呼</a>'
          '<span class="pipe">|</span>'
          '<a href="https://bbs.binmt.cc/home.php?mod=spacecp&amp;ac=poke'
          '&amp;op=ignore&amp;uid=161163&amp;from=notice">忽略</a>'
          '</dd>'
          '</dl>'
          '$tail';

      final r = notice_parse.parseResponse(html, 200);

      expect(r['success'], true);
      final items = r['items'] as List<dynamic>;
      expect(items.length, 1);
      final item = items.first as Map<String, dynamic>;

      expect(item['pending'], 'poke');
      expect(item['noticeId'], '7056272');
      expect(item['avatarUid'], '161163');
      expect(item['time'], '半小时前');
      expect(item['timeTitle'], '2026-12-15 19:39');
      expect(item['username'], 'ptr');
      expect(item['userUid'], '161163');

      // 动作单独给出：只保留「回打招呼」，破坏性的「忽略」不给入口
      final actions = item['actions'] as List<dynamic>;
      expect(actions.length, 1);
      final action = actions.first as Map<String, dynamic>;
      expect(action['label'], '回打招呼');
      expect((action['url'] as String).contains('op=reply'), true);

      // 正文里不能再混入动作链接与分隔符
      final segments = item['segments'] as List<dynamic>;
      expect(segments.any((s) => (s as Map)['type'] == 'user'), true);
      expect((item['message'] as String).contains('回打招呼'), false);
      expect((item['message'] as String).contains('忽略'), false);
      expect((item['message'] as String).contains('大佬，打扰了'), true);
    });

    test('好友申请待处理行（pendingFriend_）能解析', () {
      const html =
          '$head'
          '<dl class="cl " id="pendingFriend_161163" notice="7056273">'
          '<dd class="m avt mbn">'
          '<a href="https://bbs.binmt.cc/space-uid-161163.html">'
          '<img src="https://cdn.binmt.cc/uc_server/images/noavatar_small.gif"></a>'
          '</dd>'
          '<dt><span class="xg1 xw0">'
          '<span title="2026-12-15 19:39">半小时前</span></span></dt>'
          '<dd class="ntc_body">'
          '<a href="https://bbs.binmt.cc/space-uid-161163.html">ptr</a> '
          '请求加您为好友&nbsp;&nbsp;'
          '<a class="xw1" href="home.php?mod=spacecp&amp;ac=friend&amp;op=add'
          '&amp;uid=161163&amp;from=notice">批准申请</a>'
          '</dd>'
          '</dl>'
          '$tail';

      final r = notice_parse.parseResponse(html, 200);

      expect(r['success'], true);
      final items = r['items'] as List<dynamic>;
      expect(items.length, 1);
      final item = items.first as Map<String, dynamic>;

      expect(item['pending'], 'friend');
      expect(item['noticeId'], '7056273');
      final actions = item['actions'] as List<dynamic>;
      expect(actions.length, 1);
      expect((actions.first as Map)['label'], '批准申请');
      expect((actions.first as Map)['url'], contains('op=add'));
      expect((item['message'] as String).contains('请求加您为好友'), true);
      expect((item['message'] as String).contains('批准申请'), false);
    });

    test('已处理提醒（notice_）行为不变：无 actions、不标 pending', () {
      const html =
          '$head'
          '<dl class="cl" notice="6739069" id="notice_6739069">'
          '<dd class="m avt mbn">'
          '<a href="https://bbs.binmt.cc/space-uid-123456.html"><img src="x.png"></a>'
          '</dd>'
          '<dt><span class="xg1 xw0">'
          '<span title="2026-7-16 04:50">3 天前</span></span></dt>'
          '<dd class="ntc_body">'
          '您在主题 <a href="https://bbs.binmt.cc/thread-169295-1-1.html">帖子标题</a> '
          '的帖子被 <a href="https://bbs.binmt.cc/space-uid-123456.html">用户名</a> '
          '评分 金币 +1'
          '</dd>'
          '</dl>'
          '$tail';

      final r = notice_parse.parseResponse(html, 200);

      expect(r['success'], true);
      final items = r['items'] as List<dynamic>;
      expect(items.length, 1);
      final item = items.first as Map<String, dynamic>;

      expect(item['pending'], '');
      expect(item['noticeId'], '6739069');
      expect(item['actions'], isEmpty);
      expect(item['threadTitle'], '帖子标题');
      expect(item['username'], '用户名');
      expect(item['message'], contains('评分 金币 +1'));
    });
  });
}
