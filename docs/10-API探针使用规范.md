# 10-API 探针使用规范

> 适用：用探针真实请求 API（只读验证、调试），新增场景前先看第 7 节。按需。

> 以"命令 + 参数"方式真实请求 Discuz API，复用 App 的 Cookie 登录态，输出机器可解析的 JSON 协议，供 AI 与人类快速上手只读探针。

## 1. 架构

```
调用层（跨平台，无 shell 依赖）
  flutter test tool/api_probe_test.dart --dart-define=cmd=<命令> --dart-define=key=value
  flutter test tool/api_probe_test.dart --dart-define=argsFile=tool/args.example.json   ← 推荐

规范层（自描述）
  cmd=help            → 动态生成全部命令/参数/示例/踩坑提示（永不过期）
  cmd=coverage        → 探针场景 ↔ MCP 工具覆盖矩阵
  docs/10-API探针使用规范.md（本文件）→ 架构、上手引导、踩坑记录

实现层（Dart，复杂逻辑全部在此，shell 只做转发）
  tool/api_bootstrap.dart  模拟 App 初始化序列（真实 HttpOverrides + Windows 证书 + 站点 + Cookie + 人机验证自解）
  tool/acw_challenge.dart  阿里云 ESA `acw_sc__v2` 挑战的自解算法（纯 Dart，无 JS 引擎）
  tool/api_scenarios.dart  场景聚合器（合并 scenarios/ 下四个子模块，对外接口不变）
  tool/scenarios/scenario_types.dart   ApiScenario 类型定义
  tool/scenarios/read_scenarios.dart   只读场景（含 Cookie 目录扫描）
  tool/scenarios/write_scenarios.dart  写操作场景（发帖/评论/回复/修改/评分/收藏）
  tool/scenarios/debug_scenarios.dart  调试场景（debug.http）
  tool/scenarios/cache_scenarios.dart  本地帖子缓存场景（不联网）
  tool/scenarios/mcp_coverage.dart     探针 ↔ MCP 工具覆盖矩阵
  tool/args.example.json   参数文件模板（argsFile 用）
  tool/api_probe_test.dart 入口：参数解析、执行场景、输出协议
```

- 旧的 `api_probe.ps1` 便捷层已移除（Windows-only，且 PowerShell 5.1 有编码/解析坑），跨平台一律直接调用 `flutter test`（见 help 的 `invoke` 字段）。
- 每个场景都真实调用 `lib/api/**/export.dart`，非 mock，解析管线与 App 完全一致。

## 2. 快速上手（三步）

```bash
# 1) 查看全部命令、参数、示例、踩坑提示
flutter test tool/api_probe_test.dart --dart-define=cmd=help

# 2) 查看本机已持久化的登录状态（游客 Cookie + 各账号名）
flutter test tool/api_probe_test.dart --dart-define=cmd=session.list

# 3) 执行具体命令（无需登录的示例）
flutter test tool/api_probe_test.dart --dart-define=cmd=guide.list --dart-define=view=newthread --dart-define=log=off

# 4) 推荐：参数写进 JSON 文件，彻底绕开 shell 转义与参数白名单
flutter test tool/api_probe_test.dart --dart-define=argsFile=tool/args.example.json

# 5) 覆盖矩阵 / 本地缓存（都不联网）
flutter test tool/api_probe_test.dart --dart-define=cmd=coverage
flutter test tool/api_probe_test.dart --dart-define=cmd=cache.list
```

## 3. 全局参数

| 参数 | 说明 |
|---|---|
| `cmd` | 场景命令（默认 `session.list`），见第 4 节清单；`coverage` 输出覆盖矩阵 |
| `argsFile` | **推荐**：参数 JSON 文件路径（如 `tool/args.example.json`）。文件内可写任意场景参数键，无白名单限制、不受 `& \| ; 空格` 影响；显式 `--dart-define` 优先于文件 |
| `maxList` | 结果列表保留项数（默认 3，上限 50）；输出里的 `compact` 回显实际取值 |
| `maxStr` | 字符串截断长度（默认 160，上限 100000；`raw` 场景不受限） |
| `account` | 登录账号名（空 = 游客）。先跑 `session.list` 查看可用账号，再追加 `account=<账号名>` |
| `site` | 站点（索引数字或名称，空 = 第一个站点），如 `site=1` 切到吾爱破解 |
| `baseUrl` | 指定任意站点 URL（测试站等不在默认列表中的站点）；传入时站点列表替换为单站，Cookie 目录自动跟随 host |
| `siteName` | 与 `baseUrl` 配合的站点名（空则用域名） |
| `cookie` | 临时注入 Cookie，格式 `k=v,k2=v2`（也兼容浏览器复制出来的 `k=v; k2=v2`）。写入**当前账号**的 CookieJar，用于防盗链 / 站点特定 Cookie；**人机验证不需要它**（探针会自动自解，见 5.1） |
| `header` | 临时注入请求头，格式 `Name:Value,Name2:Value2`，加进 Dio 默认头，如 `header=Referer:https://bbs.binmt.cc/` |
| `ua` | 临时换用「浏览模式」：`mobile`（移动模板）/ `desktop` 或 `pc`（桌面模板）。空 = 跟随站点设置。**对本次运行的所有请求生效**（含本不显式设站点 UA 的接口），用于"换 UA 复测解析" |
| `log` | `off` / `info` / `debug`（默认 `info`；`off` 只输出协议 JSON，`debug` 输出 PARSE 明细） |
| 其余键 | 透传给场景的 `params`（见 help 中每个场景的 `params` 字段） |

## 4. 场景命令清单

| 命令 | 说明 | 需登录 |
|---|---|---|
| `session.list` | 查看本机 Cookie 目录（游客 + 各账号） | 否 |
| `session.status` | 当前会话用户状态（uid/用户名/积分/用户组） | 否 |
| `site.cdn` | 自动识别站点 CDN（读 PC 帮助页内联的 `STATICURL`，失败回退首页） | 否 |
| `forum.nav` | 论坛导航（版块/子版块列表；App 与 MCP `list_forums` 的缓存来源） | 否 |
| `guide.list` | 导读列表（默认移动端 UA），`view=newthread/hot/digest/...` | 否 |
| `forum.list` | 版块帖子列表，`fid=*`（必填） | 否 |
| `ranklist.thread` | 帖子排行（PC UA），`view`、`orderby` | 否 |
| `ranklist.member` | 用户排行（PC UA），`view` | 否 |
| `ranklist.forum` | 版块排行（PC UA），`view` | 否 |
| `online.list` | 在线会员列表与统计（PC 专属页，移动模板通常无实现） | 否 |
| `rss.list` | 站点 RSS 最新条目（标题/链接/发布时间） | 否 |
| `darkroom.list` | 小黑屋（违规用户/处理记录，PC 专属页），`cid`（可空） | 否 |
| `group.index` | 圈子首页（推荐圈子 + 分类 + 积分排行） | 否 |
| `group.category` | 圈子分类下的圈子列表，`gid=*`、`page` | 否 |
| `search.list` | 站内搜索帖子列表，`kw=*`、`page`、`searchid`（翻页） | 否 |
| `thread.detail` | 帖子详情（楼主 + 楼层，自动截断），`tid=*` | 否 |
| `post.byPid` | 按 pid 取单个楼层（viewpid 接口），`tid=*`/`pid=*` | 否 |
| `post.findTid` | 按 pid 解析所在帖子 tid（findpost 301 跳转，供 App 内帖子页定位），`pid=*` | 否 |
| `user.info` | 用户空间信息，`uid`/`username` 二选一，空则查自己 | 否 |
| `wall.list` | 用户留言板，`uid`（空=自己）、`page` | 否 |
| `friend.list` | 好友列表，`uid`（空=自己） | 否 |
| `follow.list` | 关注/粉丝列表，`type=*`（following/follower），`uid`（空=自己） | 否 |
| `favorite.list` | 收藏列表（含 favid，供删除用） | 是 |
| `credit.log` | 积分记录（当前登录用户的积分变更记录，`page` 分页，可按 `exttype`/`income`/`optype`/`starttime`/`endtime` 筛选） | 是 |
| `message.system` | 系统提醒列表 | 是 |
| `message.manage` | 管理工作提醒列表（管理员/版主为待办；普通用户仅举报处理反馈） | 是 |
| `message.interactive` | 坛友互动提醒列表，`type`（poke/friend/wall/comment/click/sharenotice，默认 wall） | 是 |
| `notice.counts` | 未读提醒计数（非破坏性：读页面 header，不打开通知页） | 是 |
| `message.pm` | 私人消息列表 | 是 |
| `message.pm.view` | 私信会话详情，`touid=*`；`page` 空=最新页，`1`=最旧页 | 是 |
| `message.mypost` | 帖子提醒列表，`type=post/at` | 是 |
| `my.threads` | 我的主题列表（默认移动端 UA），`type`、`uid` | 是 |
| `post.new` | 发布新帖（写操作），`fid=*`、`subject=*`、`message=*` | 是 |
| `post.reply` | 评论/回复帖子（写操作），`tid=*`、`message=*`、`reppid` | 是 |
| `post.edit` | 修改帖子/评论（写操作），`tid=*`、`pid=*`、`message=*` | 是 |
| `post.captcha` | 发帖页人机验证探针（只读），`fid=*`、`refresh=1` 换图；自动区分图片验证码 / 验证问答 | 是 |
| `favorite.add` | 收藏帖子（写操作），`tid=*`、`note` | 是 |
| `favorite.delete` | 删除收藏（写操作），`favid=*` | 是 |
| `score.form` | 解析评分弹窗（写操作前奏），`tid=*`、`pid=*` | 是 |
| `score.submit` | 提交评分（写操作），`tid=*`、`pid=*`、`scores` | 是 |
| `message.pm.send` | 发送私信（写操作），`touid=*`、`message=*` | 是 |
| `wall.post` | 发布/回复留言（写操作），`uid=*`、`message=*`、`cid`（回复某条） | 是 |
| `wall.edit` | 编辑自己的留言（写操作），`uid=*`、`cid=*`、`message=*` | 是 |
| `wall.delete` | 删除留言（写操作，破坏性），`uid=*`、`cid=*` | 是 |
| `debug.http` | 调试：GET 指定路径，输出状态码/响应头/原始正文（携带当前会话 Cookie） | 否 |
| `cache.list` | 列出当前站点本机的帖子缓存索引（自动缓存 / 离线保存），`kind`、`limit`；**不联网** | 否 |
| `cache.thread` | 读取某帖本地缓存快照摘要（`tid=*`、`page`、`kind`）；**不联网**，用于验证快照字段与页码完整性 | 否 |

> `coverage` 不是场景，而是与 `help` 同级的元命令：输出「场景 → MCP 工具」映射、`mcpToolsWithoutScenario`、`scenariosWithoutMcpTool`、`mappingUnknownTools`。新增工具/场景后跑一次即可发现契约与实现的缺口。

> 完整参数与说明以 `cmd=help` 实时输出为准（本表可能滞后）。

## 5. 调用规范与参数约定

- **输出协议**：`=== API_PROBE_BEGIN ===` + JSON + `=== API_PROBE_END ===`。`ok=true` = 管线无异常；`status` 细分：`ok`（正常）/ `invalid_args`（命令未知或缺必填参数，`ok=false`）/ `blocked`（缺登录态）/ `business`（业务层失败，`ok=true` + `result.success=false`）/ `failed`（异常或初始化失败）。缺登录态时 `blocked=true` + `reminder` 提示先运行 App 登录。
- **大结果压缩**：列表默认保留前 3 项 + `__more__`，长字符串截断 160 字符；用 `maxList` / `maxStr` 调整，非默认值时输出带 `compact:{maxList,maxStr}`（`debug.http` 等 `raw` 场景不受 `maxStr` 限制）。
- **参数传递优先级**：`--dart-define` 非空值 > `argsFile` 文件值 > 默认值。含特殊字符或键很多时**一律用 `argsFile`**，不要再拼 `--dart-define`。
- **浏览模式（UA）**：默认跟随站点「浏览模式」（探针加载的是默认站点，通常即移动 UA）；加 `--dart-define=ua=desktop`（或 `mobile`）可临时换 UA 复测，**整次运行生效**、覆盖所有接口。**白名单**：仅 `guide.list` / `forum.list` / `search.list` / `my.threads` / `user.info` / `debug.http` 支持 `ua=mobile`；其余场景为 PC-only，传 `mobile` 会被明确拒绝（见各场景 `mobileSupported` 标记、docs/03）。
- **`debug.http` 的 query 参数**：用 `q=k1=v1,k2=v2` 逗号分隔（逗号在各类 shell 中均安全），禁止直接传含 `&` 的完整 URL：
  ```
  --dart-define=cmd=debug.http --dart-define=path=/forum.php --dart-define=q=mod=guide,index=1,view=newthread
  ```
- **登录态复用**：探针读取 `%APPDATA%\qcxs\mtbbs_debug\cookies\{host}`（与 App 共享目录）。首次使用前先运行一次 App（`flutter run -d windows`）并登录生成 Cookie；无 Cookie 时 `needsLogin` 场景会自动拦截并提示。

### 5.1 站点开启人机验证 / 防火墙时（探针自动自解，无需人工）

挑战机制、两级恢复设计与硬约束见 `docs/20-人机验证与站点防护.md`；这里只说**探针侧表现**：

- **正常**：日志出现 `命中人机验证，已自算 acw_sc__v2 并重放（第 1 次）`，输出多一个
  `acwSolved` 字段（本次自解次数），请求照常拿到真页；自解得到的 token 落盘复用。
- **失败**：连续自解 3 次仍被拦（或挑战结构变化、认不出 `arg1`）才在输出里带 `reminder`，
  此时按提示核对 [tool/acw_challenge.dart](tool/acw_challenge.dart)。
- `cookie=acw_sc__v2=<值>` 手动注入**已不需要**：该值只与服务端**本轮**下发的 `arg1` 配对，
  跨轮次 / 跨客户端复制过来的必然失效（见下方踩坑表）。
- 探针跑的是 App 完整链路，`ApiService` 内还有一层**内嵌 JS 引擎自解**
  （`lib/core/app/guard/js_challenge_solver.dart`）。引擎可用时挑战先被它解掉，`acwSolved` 会是 0
  （探针的纯 Dart 兜底未被动用），属正常；引擎不可用时日志打 `acw 自解失败` 再走纯 Dart。

## 6. 踩坑记录（历史教训，勿重蹈）

| 坑 | 表现 | 规避 |
|---|---|---|
| `&` 被 cmd 拆分 | URL 直接传参被拆成多条命令 | 用 `path=` + `q=` 逗号分隔，或改用 `argsFile` |
| 双引号被 shell 剥离 | JSON 参数引号丢失，解析静默失败 | 改用 `argsFile`（JSON 由 Dart 读取，不经过 shell） |
| `String.fromEnvironment` 循环变量失效 | 运行时求值取默认值，参数丢失 | 必须逐键显式 `const` 读取 |
| args 白名单固定 | 新参数键没读进 map，请求缺参数 | 新键补进 `envArgs`，或直接用 `argsFile`（无白名单） |
| 列表只留前 3 项 | 看不到完整列表就误判数据缺失 | 调 `maxList`（上限 50），或看 `__more__` 计数 |
| PowerShell 5.1 中文注释编码 | 无 BOM UTF-8 按 ANSI 解码，脚本解析失败 | ps1 已移除；如需脚本保持纯 ASCII |
| flutter_test 自动装 mock HttpOverrides | 所有请求返回 400 | bootstrap 里用真实 `HttpOverrides.global` 覆盖 |
| Dio 对 Map 数据不自动加 Content-Type | PHP 收不到 `$_POST`，表单校验失败 | 显式 `Headers.formUrlEncodedContentType` |
| 站点开了人机验证，探针"请求成功却解析不出内容" | 200 + 几 KB 非论坛页（阿里云 ESA 的 `acw_sc__v2` 挑战） | 探针已自动自解并重放（见 5.1）；输出 `acwSolved` 即自解次数 |
| 手工复制浏览器里的 `acw_sc__v2` 给探针却仍被拦 | 该值只与服务端**本轮**为同一 `acw_tc` 下发的 `arg1` 配对，换客户端 / 换轮次即失效 | 不要复制；交给探针自解（见 5.1） |
| 注入 Cookie 不生效 | cookie_jar 按 `domain` 归档，`dart:io` 的 `Cookie` 默认无 domain | 注入时显式 `..domain='.{host}'`（与 `cookie_sync.dart` 同款） |
| `cookie` 值含非法字符导致整次探测失败 | `dart:io` 的 `Cookie` 按 RFC 6265 严格校验（值含 `,` 会抛） | 单条 try/catch 跳过并记 WARN，不影响其余（见 docs/07 #26） |

## 7. 扩展指南（新增 API 场景）

新增一个只读 API 的测试：

1. 在对应子模块注册一条 `ApiScenario`：`desc`（说明用途，AI 可读）、`params`（参数说明，`*` 前缀 = 必填，自动校验）、`needsLogin`（需登录设 true，无 Cookie 自动拦截）、`run`（调用对应 `lib/api/**/export.dart` 函数）。
2. 参数键推荐直接用 `argsFile` 传入（无白名单）；若要支持 `--dart-define` 快捷方式，再补一行 `const String.fromEnvironment('键')`。
3. 在 `tool/scenarios/mcp_coverage.dart` 补上该场景对应的 MCP 工具（没有就留空）。
4. 跑 `cmd=help` 确认新场景已自动出现（含 `required` / `minimal`），再跑 `cmd=coverage` 检查缺口，最后实际执行验证。

开发新 API（http/parse/export 未完成时）的调试循环：

```
debug.http 拿原始响应（含登录态 Cookie） → 对照 Chrome MCP 渲染 DOM → 写 parse → 注册场景验证
```

## 8. 相关文件

| 文件 | 作用 |
|---|---|
| `tool/api_probe_test.dart` | 探针入口：参数解析、执行、协议输出、help 自描述 |
| `tool/api_scenarios.dart` | 场景聚合器（合并 `tool/scenarios/` 四个子模块） |
| `tool/scenarios/scenario_types.dart` | `ApiScenario` 类型定义 |
| `tool/scenarios/read_scenarios.dart` | 只读场景 + Cookie 目录扫描 |
| `tool/scenarios/write_scenarios.dart` | 写操作场景 |
| `tool/scenarios/debug_scenarios.dart` | 调试场景（`debug.http`） |
| `tool/scenarios/cache_scenarios.dart` | 本地帖子缓存场景（不联网） |
| `tool/scenarios/mcp_coverage.dart` | 探针 ↔ MCP 工具覆盖矩阵 |
| `tool/args.example.json` | `argsFile` 参数文件模板 |
| `tool/api_bootstrap.dart` | 初始化序列（真实网络 + Windows 证书 + 站点 + Cookie 切换 + 临时 cookie/header 注入 + 拦截页探测与自解） |
| `tool/acw_challenge.dart` | 人机验证（阿里云 ESA `acw_sc__v2`）自解算法：`extractAcwArg1` / `acwScV2` |
| `lib/api/**/export.dart` | 被测 API 层（http 请求 + parse 解析） |
| `lib/core/app/runtime/app_paths.dart` | Cookie 目录定位（Windows 分支） |
