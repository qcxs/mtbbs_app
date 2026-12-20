import 'package:flutter/material.dart';
import 'package:mtbbs/models/social_library.dart';
import 'package:mtbbs/services/social_relation_index.dart';

/// 本地资料库的「关系徽章」：`好友` / `关注` / `粉丝`。
///
/// 数据只来自本机（`social.sembast`），**不发任何请求**，因此可以安全地铺在
/// 列表里。三条使用约定（见 `docs/30`）：
///
/// 1. **只做正向标识**：本地有记录才显示，没有就什么都不显示——
///    缺记录只代表"本地不知道"，不能据此判断"不是好友"；
/// 2. **不覆盖服务端状态**：页面自己已经有权威状态的（如用户主页的「已关注」按钮、
///    楼主的「关注」胶囊），调用方用 `showFollowing: false` 让位，避免同一信息两个控件；
/// 3. **性能**：关系由 [SocialRelationIndex] 一次读入内存，卡片里只做 O(1) 查表，
///    不会因为一页 20 个楼层就查 20 次库。
class SocialRelationChips extends StatefulWidget {
  const SocialRelationChips({
    super.key,
    required this.uid,
    required this.viewerUid,
    required this.host,
    this.showFriend = true,
    this.showFollowing = true,
    this.showFollower = true,
    this.spacing = 4,
    this.leadingSpacing = 0,
    this.fontSize = 10,
  });

  /// 被观察的用户
  final String uid;

  /// 当前登录用户（游客 / 空串 = 不显示）
  final String viewerUid;

  /// 站点 host（关系按 `host + viewer` 隔离）
  final String host;

  /// 是否显示「好友」
  final bool showFriend;

  /// 是否显示「关注」（我关注了 ta）
  final bool showFollowing;

  /// 是否显示「粉丝」（ta 关注了我）
  final bool showFollower;

  final double spacing;

  /// 与左侧内容的间距（只有真的画出徽章时才占位，空态不影响布局）
  final double leadingSpacing;
  final double fontSize;

  @override
  State<SocialRelationChips> createState() => _SocialRelationChipsState();
}

class _SocialRelationChipsState extends State<SocialRelationChips> {
  bool get _enabled =>
      widget.uid.isNotEmpty &&
      widget.viewerUid.isNotEmpty &&
      widget.viewerUid != widget.uid &&
      widget.host.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _ensure();
  }

  @override
  void didUpdateWidget(SocialRelationChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid ||
        oldWidget.viewerUid != widget.viewerUid ||
        oldWidget.host != widget.host) {
      _ensure();
    }
  }

  /// 懒加载：索引已就绪时是空操作
  void _ensure() {
    if (!_enabled) return;
    SocialRelationIndex.instance.ensureLoaded(
      host: widget.host,
      viewerUid: widget.viewerUid,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return const SizedBox.shrink();
    final index = SocialRelationIndex.instance;
    return ListenableBuilder(
      listenable: index,
      builder: (context, _) {
        final relations = index.relationsOf(
          host: widget.host,
          viewerUid: widget.viewerUid,
          uid: widget.uid,
        );
        if (relations.isEmpty) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final chips = <Widget>[
          if (widget.showFriend && relations.contains(SocialListType.friend))
            _chip(cs, '好友', cs.tertiary),
          if (widget.showFollowing &&
              relations.contains(SocialListType.following))
            _chip(cs, '关注', cs.primary),
          if (widget.showFollower &&
              relations.contains(SocialListType.follower))
            _chip(cs, '粉丝', cs.secondary),
        ];
        if (chips.isEmpty) return const SizedBox.shrink();
        final wrap = Wrap(
          spacing: widget.spacing,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: chips,
        );
        if (widget.leadingSpacing <= 0) return wrap;
        return Padding(
          padding: EdgeInsets.only(left: widget.leadingSpacing),
          child: wrap,
        );
      },
    );
  }

  Widget _chip(ColorScheme cs, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: widget.fontSize,
        height: 1.3,
        color: color,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
