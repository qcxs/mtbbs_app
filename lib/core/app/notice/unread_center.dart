import 'package:flutter/foundation.dart';
import 'package:mtbbs/config/notice_config.dart';
import 'package:mtbbs/core/app/notice/notice_badge.dart';
import 'package:mtbbs/core/app/notice/notice_nav_store.dart';

/// 未读的**唯一读写入口**（UI 只依赖它，见 docs/04「未读体系」）。
///
/// 未读数据来自两处，但聚合口径只在这里：
/// - [NoticeBadgeController] —— 探测结果：组级计数 + 私信未读**会话**（对方 uid）
/// - [NoticeNavStore] —— 提醒页自带导航：子类型计数及其"打开即已读"的乐观清零
///
/// 聚合规则：`noticeCount(view) = 子类型之和 ?? 探测的组计数`
/// （Discuz 的 `category_num[view]` 本就是各子类型之和，所以子类型一清零，
/// 一级 Tab 与底栏会跟着降，不需要再等一次探测）。
///
/// **"已读"一律走 [markRead] + [ReadScope]**：不要在页面里直接清零某个计数，
/// 否则很容易出现"清了子类型却没清组/底栏"或反之。
class UnreadCenter extends ChangeNotifier {
  UnreadCenter._() {
    // 两个 store 仍然各自持有状态；这里只做通知的合并转发，
    // 让 UI 只需 watch 一个对象（避免"这个计数该 watch 谁"的隐式知识）。
    NoticeBadgeController.instance.addListener(notifyListeners);
    NoticeNavStore.instance.addListener(notifyListeners);
  }

  static final UnreadCenter instance = UnreadCenter._();

  NoticeBadgeController get _badge => NoticeBadgeController.instance;
  NoticeNavStore get _nav => NoticeNavStore.instance;

  // ==================== 读：提醒 ====================

  /// 提醒分组未读（有子类型数据时 = 子类型之和，否则 = 探测的组计数）
  int noticeCount(String view) => _badge.countOf(view);

  /// 某子类型的未读（提醒页子栏的权威计数）
  int subtypeCount(String view, String type) => _nav.subtypeCount(view, type);

  /// 用户勾选的分组未读之和（底栏数字用）
  int totalFor(Set<String> groups) => _badge.countFor(groups);

  /// 探测给出的分组未读之和（只用于"立即检查新提醒"的提示文案）
  int get probeNoticeTotal =>
      _badge.byGroup.values.fold(0, (sum, n) => sum + n);

  // ==================== 读：私信 ====================

  /// 是否有未读私信（私信没有"总数"，只有会话级红点）
  bool get pmUnread => _badge.hasNewPm;

  /// 未读私信的会话（对方 uid），供私信列表逐行标红点
  Set<String> get pmUnreadUids => _badge.pmUnreadUids;

  /// 某个用户的会话是否有未读私信
  bool isPmUnread(String uid) => _badge.isPmConversationUnread(uid);

  // ==================== 读：站点导航（视图 / 子类型结构） ====================

  List<NoticeType> get views => _nav.views;
  bool get synced => _nav.synced;
  List<NoticeType>? subtypesOf(String view) => _nav.subtypesOf(view);
  String activeSubtypeFor(String view) => _nav.activeSubtypeFor(view);

  /// 子类型计数被判定过期并丢弃的代数（消息页据此重建分组页）
  int get dropRevision => _nav.dropRevision;

  // ==================== 写：已读 ====================

  /// 唯一的"已读"入口：各级计数由聚合规则自动递减。
  void markRead(ReadScope scope) {
    switch (scope) {
      case NoticeSubtypeRead(:final view, :final type):
        _nav.markSubtypeRead(view, type);
      case NoticeViewRead(:final view):
        _badge.markViewRead(view);
      case PmConversationRead(:final uid):
        _badge.markPmConversationRead(uid);
    }
  }

  // ==================== 写：快照 / 探测 ====================

  /// 同步一次提醒页自带导航（视图 / 子类型 / 计数），并用页面侧栏计数覆盖组未读。
  void syncNoticeNav(
    Map<String, dynamic>? nav, {
    required String requestedView,
  }) {
    if (nav == null) return;
    _nav.syncFromPage(nav, requestedView: requestedView);
    _badge.applyViewCounts(_nav.viewCounts);
  }

  /// 用私信列表页（`isNew`）的会话集合覆盖未读会话。
  void applyPmUnreadUids(Set<String> uids) => _badge.applyPmUnreadUids(uids);

  /// 触发一次未读探测（受 5 分钟节流，[force] 跳过）
  Future<void> check({bool force = false}) => _badge.check(force: force);

  /// 退出登录 / 切换站点 / 关掉开关：清空全部未读状态
  void clear() {
    _badge.clear();
    _nav.clear();
  }
}

/// "已读"的作用域（命令对象）：新增一类未读时加一个子类即可。
sealed class ReadScope {
  const ReadScope();
}

/// 读完了某提醒子类型（页面加载成功 = 服务端已置已读）
final class NoticeSubtypeRead extends ReadScope {
  final String view;
  final String type;
  const NoticeSubtypeRead(this.view, this.type);
}

/// 读完了无子类型的提醒视图（系统提醒 / 管理工作 / 应用提醒）
final class NoticeViewRead extends ReadScope {
  final String view;
  const NoticeViewRead(this.view);
}

/// 打开了某个用户的私信会话并加载成功
final class PmConversationRead extends ReadScope {
  final String uid;
  const PmConversationRead(this.uid);
}
