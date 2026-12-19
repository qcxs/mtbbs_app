part of 'search_page.dart';

/// 搜索页 — 搜索历史列表的构建。
///
/// 从宿主搬出来只是为了控制单文件行数（docs/02「大文件拆分」）；历史条目点击
/// 仍复用宿主的 `_fillFromHistory`（扩展与宿主同一库，可直接访问私有成员）。
extension on _SearchPageState {
  // ==================== 历史记录（点击填充搜索框） ====================

  Widget _buildHistory(List<SearchHistoryItem> items) {
    final cs = Theme.of(context).colorScheme;
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search, size: 48, color: cs.surfaceContainerHigh),
            const SizedBox(height: 12),
            Text(
              '暂无搜索历史',
              style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: items.length + 1,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 56),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Text(
                  '搜索历史',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () {
                    context.read<SearchHistoryProvider>().clear();
                  },
                  child: Text(
                    '清空',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          );
        }
        final item = items[i - 1];
        return ListTile(
          dense: true,
          leading: Icon(Icons.history, size: 18, color: cs.onSurfaceVariant),
          title: Text(
            item.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14),
          ),
          subtitle: Text(
            '点击填充到搜索框',
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
          trailing: IconButton(
            icon: Icon(Icons.close, size: 16, color: cs.onSurfaceVariant),
            onPressed: () {
              context.read<SearchHistoryProvider>().remove(item.text);
            },
          ),
          onTap: () => _fillFromHistory(item.text),
        );
      },
    );
  }
}
