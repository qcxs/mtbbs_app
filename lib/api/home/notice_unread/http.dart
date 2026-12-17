import 'package:dio/dio.dart';

/// 未读计数探测：拉一个**轻量且必定存在**的登录页，只为读页面头部的提醒菜单。
///
/// 为什么不用通知页本身：`do=notice` 一打开就会把未读置为已读
/// （`source/include/space/space_notice.php` 的 `ignore()` + `update_newprompt()`），
/// 拿它轮询会让徽标永远归零、用户永远看不到"新"。而 Discuz 在**每个**登录页的
/// 头部都渲染 `#myprompt_menu`（各分组计数）与 `#myprompt`（总数）
/// （`template/default/common/header.htm` + `header_userstatus.htm`），
/// 且不改变已读状态——这是唯一非破坏性的计数来源。
///
/// 选 `forum.php`：各站点必然存在，体积可控（实测测试站约 16KB）。
/// 站点若装了 Discuz 移动插件，`mobile.php?module=...&submodule=checkpost`
/// 也能给 JSON 计数，但插件可选，不作依赖。
Future<Response<String>> getNoticeUnreadPage(Dio dio) =>
    dio.get<String>('/forum.php');

/// 私信未读：拉**私信列表页**（`filter=privatepm`）。
///
/// 为什么必须单独发一次：克米 PC（MT 论坛）的头部「消息」链接是
/// `<a href="...do=pm">消息</a>`，**没有任何未读标记**（无 class / title /
/// `<em class="prompt_news_N">` / `id="pm_ntc"`），头部永远读不出私信状态。
///
/// 为什么这个页面是安全的：打开列表**不会**把私信置为已读（置已读发生在
/// `subop=view` 打开会话时）。实测连续抓两次，顶部仍是「1 条未读消息」。
/// 计数只认顶部提示条（`.tbms` 里的 `N 条未读消息`）与未读会话行
/// `dl[id^="pmlist_"].newpm`；`div.newpm_avt` 是无条件渲染的装饰层，不能当信号。
Future<Response<String>> getPmUnreadPage(Dio dio) =>
    dio.get<String>('/home.php?mod=space&do=pm&filter=privatepm');
