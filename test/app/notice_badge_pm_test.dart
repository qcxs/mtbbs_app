import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/notice/notice_badge.dart';

/// 私信未读的"会话级"状态与乐观清除（点开会话加载成功即清该会话）。
void main() {
  final badge = NoticeBadgeController.instance;

  setUp(badge.clear);
  tearDown(badge.clear);

  group('私信未读会话', () {
    test('两个未读会话：点开一个只清一个，两个都清完才没有红点', () {
      badge.applyPmUnreadUids({'152009', '145182'});
      expect(badge.hasNewPm, true);
      expect(badge.isPmConversationUnread('152009'), true);
      expect(badge.isPmConversationUnread('145182'), true);

      badge.markPmConversationRead('152009');
      expect(badge.isPmConversationUnread('152009'), false);
      expect(badge.isPmConversationUnread('145182'), true);
      // 底栏 / 我的消息的红点仍在（还有另一个用户的未读）
      expect(badge.hasNewPm, true);

      badge.markPmConversationRead('145182');
      expect(badge.hasNewPm, false);
      expect(badge.pmUnreadUids, isEmpty);
    });

    test('清除不存在的会话不改变状态；空 uid 直接忽略', () {
      badge.applyPmUnreadUids({'152009'});
      badge.markPmConversationRead('999999');
      badge.markPmConversationRead('');
      expect(badge.hasNewPm, true);
      expect(badge.pmUnreadUids, {'152009'});
    });

    test('私信列表页快照覆盖未读集合（已全部读掉即清空）', () {
      badge.applyPmUnreadUids({'152009', '145182'});
      badge.applyPmUnreadUids({'145182'});
      expect(badge.pmUnreadUids, {'145182'});
      badge.applyPmUnreadUids(<String>{});
      expect(badge.hasNewPm, false);
    });
  });
}
