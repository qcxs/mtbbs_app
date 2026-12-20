import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:mtbbs/api/home/pm/export.dart' as pm_api;
import 'package:mtbbs/core/app/notice/unread_center.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/app/site/viewer_uid.dart';
import 'package:mtbbs/pages/message/paged_list_state.dart';
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/widgets/common/social_relation_chips.dart';
import 'package:mtbbs/widgets/common/user_avatar.dart';
import 'package:mtbbs/widgets/layout/state_views.dart';

/// 私人消息 Tab
class PmTab extends StatefulWidget {
  const PmTab({super.key});

  @override
  State<PmTab> createState() => _PmTabState();
}

class _PmTabState extends State<PmTab> with PagedListStateMixin<PmTab> {
  @override
  Future<Map<String, dynamic>> fetchPage(int page) =>
      pm_api.getPmList(ApiService().dio, page: page);

  /// 列表第 1 页是服务端的未读快照（`isNew`）→ 覆盖未读会话集合。
  ///
  /// 只在首页应用：`loadMore` 不会调用本钩子；未读会话总在最新一页。
  @override
  void onPageFetched(Map<String, dynamic> result) {
    final uids = <String>{};
    for (final raw in (result['items'] as List<dynamic>? ?? const [])) {
      if (raw is Map && raw['isNew'] == true) {
        final uid = '${raw['uid'] ?? ''}';
        if (uid.isNotEmpty) uids.add(uid);
      }
    }
    UnreadCenter.instance.applyPmUnreadUids(uids);
  }

  /// 打开与某用户的聊天页
  void _openChat(Map<String, dynamic> item) {
    final uid = item['uid'] as String? ?? '';
    if (uid.isEmpty || uid == '0') return;
    final username = item['username'] as String? ?? '';
    context.push(
      '/pm/chat?touid=$uid&username=${Uri.encodeComponent(username)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return buildPagedList(
      emptyView: const EmptyView(icon: Icons.forum_outlined, text: '暂无消息'),
      itemBuilder: (_, i) => _buildItem(items[i]),
    );
  }

  Widget _buildItem(Map<String, dynamic> item) {
    final cs = Theme.of(context).colorScheme;
    final uid = item['uid'] as String? ?? '';
    final username = item['username'] as String? ?? '';
    // 红点以未读中心的会话集合为准（不是列表快照的 isNew）：
    // 点开会话后乐观清除，返回本页时红点要立刻消失，无需重新拉列表。
    final unread = context.watch<UnreadCenter>().isPmUnread(uid);
    final lastMessage = item['lastMessage'] as String? ?? '';
    final messageCount = item['messageCount'] as String? ?? '';
    final time = item['time'] as String? ?? '';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openChat(item),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  UserAvatar(uid: uid, radius: 20),
                  if (unread)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.error,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            username,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: unread
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              fontSize: 14,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        if (messageCount.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          Text(
                            '$messageCount 条',
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const Spacer(),
                        Text(
                          time,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      lastMessage,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    // 底部行：左侧放关系徽章（不占用用户名行宽度），右侧「回复」
                    Row(
                      children: [
                        Expanded(
                          child: SocialRelationChips(
                            uid: uid,
                            viewerUid: currentViewerUid(context),
                            host: SiteStore.instance.host,
                            fontSize: 10,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _openChat(item),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '回复',
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
