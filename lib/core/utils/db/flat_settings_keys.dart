/// 扁平 KV（`settings` store）的键命名空间登记表。
///
/// 用户设置一律走 `SettingsRepository` 的作用域存储（app / site / account，
/// 见 docs/04）；`DatabaseHelper.setSetting*` 这套扁平键**只允许**存放
/// "不属于用户设置"的运行时数据与迁移标记，并且必须带下列前缀之一。
///
/// 为什么要集中登记：扁平 store 里混着 MCP 配置、窗口状态与历史遗留键，
/// 谁都可以往同一个命名空间写任意 key，一旦与设置项撞名或被整表清理，
/// 排查成本极高（docs/07 #135 同类问题）。新增一类扁平数据时在这里加前缀，
/// 而不是随手起一个 key。
abstract final class FlatSettingsKeys {
  FlatSettingsKeys._();

  /// 允许的键前缀（小写比较）。
  ///
  /// - `mcp`：MCP 服务开关 / 端口 / 令牌 / 能力开关
  /// - `window`：Windows 窗口尺寸、位置、最大化状态
  static const List<String> prefixes = ['mcp', 'window'];

  /// 该扁平键是否落在已登记的命名空间里。
  static bool isAllowed(String key) {
    final lower = key.toLowerCase();
    return prefixes.any(lower.startsWith);
  }
}
