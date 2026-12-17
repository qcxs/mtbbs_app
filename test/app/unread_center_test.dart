import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/notice/unread_center.dart';

/// 未读中心的聚合与"逐级递减"：子类型 → 一级 Tab → 底栏；私信按会话。
void main() {
  final center = UnreadCenter.instance;

  setUp(center.clear);
  tearDown(center.clear);

  group('提醒：读子类型后逐级递减', () {
    test('子类型 → 组计数 → 底栏合计', () {
      center.syncNoticeNav({
        'views': [
          {'id': 'interactive', 'label': '坛友互动', 'count': 3},
        ],
        'activeView': 'interactive',
        'hasSubBar': true,
        'subtypes': [
          {'id': 'poke', 'label': '打招呼', 'count': 1},
          {'id': 'friend', 'label': '好友', 'count': 2},
        ],
        'activeSubtype': 'poke',
      }, requestedView: 'interactive');

      expect(center.subtypeCount('interactive', 'poke'), 1);
      expect(center.noticeCount('interactive'), 3);
      expect(center.totalFor({'interactive'}), 3);

      center.markRead(const NoticeSubtypeRead('interactive', 'poke'));
      expect(center.subtypeCount('interactive', 'poke'), 0);
      expect(center.noticeCount('interactive'), 2);
      expect(center.totalFor({'interactive'}), 2);

      center.markRead(const NoticeSubtypeRead('interactive', 'friend'));
      expect(center.noticeCount('interactive'), 0);
      expect(center.totalFor({'interactive'}), 0);
    });

    test('无子类型视图（系统提醒）：读整组清零', () {
      center.syncNoticeNav({
        'views': [
          {'id': 'system', 'label': '系统提醒', 'count': 2},
        ],
        'activeView': 'system',
        'hasSubBar': true,
        'subtypes': [],
        'activeSubtype': '',
      }, requestedView: 'system');

      expect(center.noticeCount('system'), 2);
      center.markRead(const NoticeViewRead('system'));
      expect(center.noticeCount('system'), 0);
    });
  });

  group('私信：按会话逐级递减', () {
    test('两个未读会话：读一个只清一个，读完为无', () {
      center.applyPmUnreadUids({'152009', '145182'});
      expect(center.pmUnread, true);
      expect(center.isPmUnread('152009'), true);
      expect(center.isPmUnread('145182'), true);

      center.markRead(const PmConversationRead('152009'));
      expect(center.isPmUnread('152009'), false);
      expect(center.isPmUnread('145182'), true);
      // 还有另一个会话未读 → 底栏 / 「我的消息」红点仍在
      expect(center.pmUnread, true);

      center.markRead(const PmConversationRead('145182'));
      expect(center.pmUnread, false);
    });
  });
}
