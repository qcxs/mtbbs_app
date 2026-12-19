/// 站内网页地址统一拼接。
///
/// **用户可见的帖子链接**默认用伪静态格式（MT / 52pojie 都支持）：
/// `{base}/thread-{tid}-{page}-1.html`，不要再手写
/// `forum.php?mod=viewthread&tid=...`。
///
/// 伪静态依赖服务端 rewrite，**不是所有 Discuz 都开了**，因此格式由站点设置
/// `SiteContentSettings.prettyThreadLinks` 决定（内置站点默认开、第三方论坛
/// 默认关，可在「站点设置 → 伪静态帖子链接」里改）。关闭时 [threadUrl] 自动
/// 退回 `forum.php?mod=viewthread&tid=...`。
///
/// 注意区分：
/// - **展示 / 复制 / 分享 / 浏览器打开** → 用本文件的 [threadUrl]；
/// - **API 请求**（`lib/api/**/http.dart`）→ 仍用
///   `forum.php?mod=viewthread&tid=...`，不要改（请求路径是另一回事）。
library;

import 'package:mtbbs/core/settings/settings_repository.dart';

/// 去掉 baseUrl 末尾多余的 `/`，避免拼出 `//thread-...`。
String _trimBase(String baseUrl) {
  var base = baseUrl.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  return base;
}

/// 拼接站内路径（自动处理 baseUrl 末尾斜杠）。
///
/// [path] 允许以 `/` 开头；为空时返回 baseUrl。
String siteUrl(String baseUrl, String path) {
  final base = _trimBase(baseUrl);
  final p = path.trim();
  if (p.isEmpty) return base;
  return p.startsWith('/') ? '$base$p' : '$base/$p';
}

/// 该 baseUrl 对应的站点是否用伪静态帖子链接（读站点设置）。
///
/// host 解析不出来（非法 baseUrl）时按"不支持"处理，退回 query 形式。
bool prettyThreadLinksFor(String baseUrl) {
  final host = Uri.tryParse(baseUrl.trim())?.host ?? '';
  if (host.isEmpty) return false;
  return SettingsRepository.instance.site(host).content.prettyThreadLinks;
}

/// 帖子详情页的网页地址。
///
/// - 站点开启伪静态（内置 MT / 52pojie 默认开启）：
///   `threadUrl('https://bbs.binmt.cc', '178692')`
///   → `https://bbs.binmt.cc/thread-178692-1-1.html`
/// - 未开启（第三方论坛默认）：退回
///   `https://forum.example.com/forum.php?mod=viewthread&tid=178692`
/// - `page` 小于 1 时按第 1 页处理（query 形式第 1 页省略 `page`）。
String threadUrl(String baseUrl, Object tid, {int page = 1}) {
  final id = tid.toString().trim();
  final p = page < 1 ? 1 : page;
  if (!prettyThreadLinksFor(baseUrl)) {
    return siteUrl(
      baseUrl,
      '/forum.php?mod=viewthread&tid=$id${p > 1 ? '&page=$p' : ''}',
    );
  }
  return siteUrl(baseUrl, '/thread-$id-$p-1.html');
}

/// 定位到具体楼层的网页地址（Discuz 通用 findpost 重定向）。
///
/// 不用 `thread-…-1.html#pid…`：楼层锚点只在「该楼所在的页」有效，而这里通常
/// 拿不到页码；findpost 会由服务端自行算出页码并 302 过去，因此更可靠。
String postUrl(String baseUrl, Object tid, Object pid) {
  final t = tid.toString().trim();
  final p = pid.toString().trim();
  return siteUrl(baseUrl, '/forum.php?mod=redirect&goto=findpost&ptid=$t&pid=$p');
}
