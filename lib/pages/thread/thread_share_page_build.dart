part of 'thread_share_page.dart';

/// 分享卡片 — 头部（作者）/ 底部（站点与二维码）/ 定位信息。
///
/// 从 `_ShareCard` 搬出来控制单文件行数（docs/02「大文件拆分」）；字段读取与
/// 宿主一致，不改变任何布局与文案。
extension on _ShareCard {
  Widget _header(BuildContext context, ColorScheme cs) {
    final isOp = post.isOp || (post.uid.isNotEmpty && post.uid == opUid);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UserAvatar(uid: post.uid, nickname: post.username, radius: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      post.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (post.usergroup.isNotEmpty)
                    _badge(
                      post.usergroup,
                      levelColor,
                      levelColor.withValues(alpha: 0.12),
                    ),
                  if (isOp) _badge('楼主', cs.onPrimary, cs.primary),
                ],
              ),
              if (post.postTime.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    post.postTime,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              if (post.ipLocation.isNotEmpty)
                Text(
                  post.ipLocation,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (!post.isOp && post.floor > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              post.floorText,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _footer(BuildContext context, ColorScheme cs) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.asset('assets/icon/app_icon.png', width: 24, height: 24),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MTBBS · ${siteHost ?? SiteStore.instance.host}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (threadTitle.isNotEmpty)
                Text(
                  threadTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                ),
              Text(
                _locator(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (renderQr) ...[
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ShareQrCode(data: _qrUrl),
              const SizedBox(height: 2),
              Text(
                '扫码直达',
                style: TextStyle(fontSize: 9, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// 二维码内容：帖子的 findpost 直达链接（无 pid 时退回帖子链接）
  String get _qrUrl {
    final base = siteBaseUrl ?? SiteStore.instance.baseUrl;
    if (post.pid.isNotEmpty) {
      return postUrl(base, tid, post.pid);
    }
    return threadUrl(base, tid);
  }

  /// 站内定位信息：tid + pid（+ 楼层），凭此可在论坛定位到该楼
  String _locator() {
    final parts = <String>['tid=$tid'];
    if (post.pid.isNotEmpty) parts.add('pid=${post.pid}');
    if (post.floor > 0) parts.add(post.floorText);
    return parts.join('   ·   ');
  }

  Widget _badge(String text, Color textColor, Color bgColor) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, color: textColor)),
      ),
    );
  }
}
