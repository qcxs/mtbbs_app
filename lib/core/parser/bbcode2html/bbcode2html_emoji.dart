part of 'bbcode2html.dart';

extension on BBCode2Html {
  /// 替换表情文本为 <img>
  String _replaceEmoji(String html) {
    final map = _emojiMap;
    if (map == null || map.isEmpty) return html;

    // 构建解析映射：insertText → imageUrl
    final resolved = <String, String>{};

    // 1. 直接从 _emojiMap 获取（insertText → imageUrl）
    for (final entry in map.entries) {
      resolved[entry.key] = entry.value;
    }

    // 2. 通过 _smilieIdMap 补充 [emoji_N] 格式映射
    if (_smilieIdMap != null && _smilieIdMap.isNotEmpty) {
      for (final entry in _smilieIdMap.entries) {
        final smilieId = entry.key;
        final insertText = entry.value;
        final imageUrl = map[insertText];
        if (imageUrl != null) {
          resolved['[emoji_$smilieId]'] = imageUrl;
        }
      }
    }

    // 3. 按长度降序替换（避免短匹配先行）。
    // 一次扫描：把所有表情拼成一个 alternation 正则，而不是"每个表情都
    // 全文 replaceAll 一遍"（表情表数十~数百条时是 O(条目数 × 正文长度)）。
    // 前置条件：RegExp 交替按书写顺序取首个匹配，故必须保持长度降序。
    final sortedEntries = resolved.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    if (sortedEntries.isEmpty) return html;
    final pattern = sortedEntries.map((e) => RegExp.escape(e.key)).join('|');
    final regex = RegExp(pattern);
    return html.replaceAllMapped(regex, (m) {
      final url = resolved[m[0]] ?? '';
      return '<img src="$url" data-type="emoji" style="height:20px;vertical-align:middle;" />';
    });
  }
}
