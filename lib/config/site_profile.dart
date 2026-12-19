/// 站点画像 — 内置站点「非通用差异」的唯一声明处。
///
/// 新增论坛时只在这里加一条，而不是在 `SiteStore` / `SiteConfig` / 解析层
/// 各写一遍 `host == ...`。字段只允许对应**已存在**的差异，不预留空位
/// （项目原则：不为假设需求做抽象）。
class SiteProfile {
  const SiteProfile({
    required this.id,
    required this.hosts,
    this.markdownTag = false,
    this.groups = false,
    this.legacyCharset = 'utf-8',
    this.prettyThreadLinks = false,
  });

  /// 稳定 id（日志 / 调试用，勿改）
  final String id;

  /// 命中该画像的主机名。
  ///
  /// **精确匹配**（小写、不含端口、不匹配子域名）：与收敛前的判定保持一致，
  /// 避免把 `52pojie.cn` 这类非 www 主机意外算作同一种站点。
  final List<String> hosts;

  /// 该站点由服务端原生渲染 `[md]…[/md]`（如 52pojie 的 Markdown 插件）。
  /// 解析层（`html2markdown`）与渲染层（`BBCode2Html.supportsMd`）共用。
  final bool markdownTag;

  /// 该站点有可用的 Discuz 群组（圈子，`group.php`）。
  final bool groups;

  /// 旧持久化数据缺 `charset` 字段时的兜底编码。
  final String legacyCharset;

  /// 该站点的**默认**是否使用伪静态帖子链接（`thread-{tid}-{page}-1.html`）。
  ///
  /// 只有确认支持的内置站点（MT / 52pojie）为 true；第三方论坛默认关闭，
  /// 沿用 `forum.php?mod=viewthread&tid=` 形式——伪静态由服务端 rewrite 支持，
  /// 不是所有 Discuz 都开了。用户可在「站点设置 → 伪静态帖子链接」里覆盖
  /// （见 `SiteContentSettings.prettyThreadLinks`）。
  final bool prettyThreadLinks;

  bool matches(String host) => hosts.contains(host);
}

/// 站点画像注册表。
abstract final class SiteProfiles {
  SiteProfiles._();

  /// 未命中任何内置画像的站点（自定义 / 其它 Discuz 论坛）
  static const SiteProfile generic = SiteProfile(id: 'generic', hosts: []);

  static const SiteProfile mt = SiteProfile(
    id: 'mt',
    hosts: ['bbs.binmt.cc'],
    groups: true,
    prettyThreadLinks: true,
  );

  static const SiteProfile pojie = SiteProfile(
    id: '52pojie',
    hosts: ['www.52pojie.cn'],
    markdownTag: true,
    legacyCharset: 'gbk',
    prettyThreadLinks: true,
  );

  static const List<SiteProfile> all = [mt, pojie];

  /// 按主机名取画像；未命中返回 [generic]。
  static SiteProfile forHost(String host) {
    final h = host.trim().toLowerCase();
    if (h.isEmpty) return generic;
    for (final profile in all) {
      if (profile.matches(h)) return profile;
    }
    return generic;
  }

  /// 该站点是否由服务端原生渲染 `[md]…[/md]`（见 `SiteProfile.markdownTag`）
  static bool supportsMdTag(String host) => forHost(host).markdownTag;

  /// 该站点是否有可用的圈子（Discuz 群组）入口
  static bool supportsGroups(String host) => forHost(host).groups;

  /// 旧站点数据缺 `charset` 时按画像兜底
  static String legacyCharsetFor(String host) => forHost(host).legacyCharset;

  /// 该站点默认是否支持伪静态帖子链接（第三方论坛默认 false）
  static bool prettyThreadLinksFor(String host) =>
      forHost(host).prettyThreadLinks;
}
