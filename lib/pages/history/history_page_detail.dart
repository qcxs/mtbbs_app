part of 'history_page.dart';

/// 浏览记录详情弹窗：先看信息，再决定「前往查看」或「删除」
class _RecordDetailSheet extends StatelessWidget {
  final BrowseRecord record;
  const _RecordDetailSheet({required this.record});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final info = record.info;
    final title = record.displayTitle(
      _titleTemplateFor(context.read<SettingsProvider>(), record.type),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 标题栏
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '记录详情',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // 信息列表（可滚动区域，仅内容超出时显示滚动条）
          Flexible(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                _infoRow(context, '标题', title),
                _infoRow(context, '类型', _RecordList._typeLabel(record.type)),
                if (record.effectiveHost.isNotEmpty)
                  _infoRow(
                    context,
                    '站点',
                    context.read<HistoryProvider>().siteLabel(
                      record.effectiveHost,
                    ),
                  ),
                _infoRow(context, '路由', record.routePath),
                _infoRow(context, 'ID', record.id),
                _infoRow(context, '时间', formatDateTimeFull(record.timestamp)),
                if (info.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                  Text(
                    '原始数据',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final entry in info.entries)
                    _infoRow(context, entry.key, entry.value?.toString() ?? ''),
                ],
              ],
            ),
          ),

          // 操作按钮
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      context.read<HistoryProvider>().remove(record.id);
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('删除'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: cs.error,
                      side: BorderSide(color: cs.error),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      final host = record.effectiveHost;
                      final foreign =
                          host.isNotEmpty && host != SiteStore.instance.host;
                      // 只允许带 `site=` 在 App 内打开的类型；「我的帖子 / 回复」
                      // 走 `/my-threads`，页面未接入站点作用域，跨站会看到当前站点数据
                      final canOpen =
                          !foreign ||
                          _HistoryPageState._crossSiteTypes.contains(
                            record.type,
                          );
                      // 先取路由与 ScaffoldMessenger：pop 之后本 context 已失效
                      final router = GoRouter.of(context);
                      final messenger = ScaffoldMessenger.of(context);
                      Navigator.of(context).pop();
                      if (!canOpen) {
                        messenger.showSnackBar(
                          const SnackBar(content: Text('该记录来自其它站点，暂不支持跨站打开')),
                        );
                        return;
                      }
                      router.push(
                        foreign
                            ? withSiteParam(record.routePath, host)
                            : record.routePath,
                      );
                    },
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('前往查看'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}

/// 稍后再看详情弹窗：先看信息，再决定「前往查看」或「删除」
class _ReadLaterDetailSheet extends StatelessWidget {
  final ReadLaterItem item;
  const _ReadLaterDetailSheet({required this.item});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final readLater = context.read<ReadLaterProvider>();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '稍后再看详情',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                _infoRow(context, '标题', item.title.isEmpty ? '（无标题）' : item.title),
                _infoRow(
                  context,
                  '类型',
                  _ReadLaterList._typeLabel(item.type),
                ),
                if (item.host.isNotEmpty)
                  _infoRow(context, '站点', readLater.siteLabel(item.host)),
                _infoRow(context, '路由', item.routePath),
                _infoRow(
                  context,
                  '加入时间',
                  formatDateTimeFull(item.addedAt),
                ),
                _infoRow(
                  context,
                  '状态',
                  item.read ? '已读' : '未读',
                ),
                if (item.type == 'thread' || item.page > 1)
                  _infoRow(context, '阅读进度', '第 ${item.page} 页'),
                if (item.url.isNotEmpty) _infoRow(context, '链接', item.url),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      readLater.remove(item.id);
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('删除'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: cs.error,
                      side: BorderSide(color: cs.error),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _open(context),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('前往查看'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 置已读后按站点规则打开（跨站仅帖子/空间支持）
  void _open(BuildContext context) {
    final readLater = context.read<ReadLaterProvider>();
    readLater.markRead(item.id);
    final host = item.host;
    final foreign = host.isNotEmpty && host != SiteStore.instance.host;
    final canOpen = !foreign || const {'thread', 'user'}.contains(item.type);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    if (!canOpen) {
      messenger.showSnackBar(
        const SnackBar(content: Text('该条目来自其它站点，暂不支持跨站打开')),
      );
      return;
    }
    var path = item.routePath;
    if (item.page > 1) {
      path = '$path${path.contains('?') ? '&' : '?'}page=${item.page}';
    }
    router.push(foreign ? withSiteParam(path, host) : path);
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}
