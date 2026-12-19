# AGENTS.md — 给 AI 的项目导航

> 本文件供无项目上下文的 AI/人类在开始改代码前快速建立认知。
> **修改任何代码前，先查「任务 → 文档」路由表，读对应文档，再动手。**
> 新增/修改文档本身，先读 `docs/00-文档编写规范.md`。

## 项目一句话

Discuz（MT 论坛克米模板）的 Flutter 客户端。Discuz 无官方 API：`lib/api/` 按三文件规范（http/parse/export）抓取并解析 HTML/XML 为结构化 JSON；帖子正文走 `BBCode → BBCode2Html → flutter_widget_from_html` 渲染，`[code]`/图片用**占位元素**注入组件。分层与管线见 `docs/01-概述与架构.md`。

## 相关项目

- **鸿蒙独立版**：[qcxs/mtbbs_app_ohos](https://github.com/qcxs/mtbbs_app_ohos)
  - 只面向 Flutter-OH；`lib/` 的上游文件与本仓库保持一致
  - 跨平台能力开关与降级见 `docs/23-可选能力与平台降级.md`
  - **鸿蒙专属功能不要写进本仓库的 `lib/`**：Dart 实现放鸿蒙仓库的 `lib/ohos/`（该目录
    上游永不存在，合并零冲突）；原生实现（通知、权限、窗口、系统 API）放 `ohos/`。
    与本仓库共享的通用能力（如 MCP 通知的通道契约）才在 `lib/` 里做，
    平台判定用 `Platform.operatingSystem == 'ohos'` 字符串。

## 了解项目

用户说"了解项目"、或你首次接触本仓库时，按这三步读；**07 不能跳过**：

| 步骤 | 读 | 读完能回答 |
|---|---|---|
| 1 | `docs/01-概述与架构.md` | 分层怎么切？请求怎么走？图片缓存 / Referer 为什么这么设计？ |
| 2 | `docs/02-开发规范.md` | 新增 API / 文件 / UI 守什么约定？数据层与渲染层边界在哪？ |
| 3 | `docs/07-经验教训.md`（编号索引）→ `docs/lessons/*` | 前人踩过哪些坑？（**按编号检索**：索引定位编号 → 对应分册读正文） |

- **必读**：01、02、07 —— 知识密度最高，决定代码是否"符合项目气质"
- **按需**：03~06、08~21 —— 遇到对应任务再读，**别通读**（省上下文）
- **经验教训已分册**：`docs/07` 是编号索引，正文在 `docs/lessons/{解析与渲染,编辑器,状态与UI架构,图片与网络,写操作-搜索-消息,通用}.md`；临时笔记在 `docs/notes/`（不进索引）
- 每篇头部有 `> 适用：…`，先看它再决定是否深入

## 铁律（违反会被打回）

1. **改代码前先读文档**：按下方路由表选读，`docs/07-经验教训.md` 收录全部踩坑，务必优先
2. **日志用 `AppLogger.{d/i/w/e}(tag, msg)`**，禁 `print`/`debugPrint`（lint 未强制，靠约定执行）
3. **import 用 `package:mtbbs/...` 绝对路径**，禁 `../` 相对导入（仅 barrel 文件的同目录 `export` 例外）
4. **网络图片必须走 `CachedNetworkImage` + 指定 `cacheManager`**（image/avatar/emoji/medal 四层），禁 `Image.network()`、禁不带 cacheManager 的默认缓存
5. **持久化统一走 `DatabaseHelper`（sembast 单库）**，禁新增 SharedPreferences 依赖；**例外只有两个**——帖子缓存独立库 `threads.sembast`（见 `docs/24`）与本地资料库独立库 `social.sembast`（见 `docs/30`），两者都是可重建的派生数据，损坏/清空不影响主库
6. **新增 API 必须三文件**：http 只管请求 / parse 纯解析（不打印列表日志）/ export 走 `parseWithLog` 统一输出日志
7. **验证闭环**：改完跑 `flutter analyze lib`；涉及真实请求用探针 `tool/api_probe_test.dart`（见 docs/10）
8. **文档与代码同步**：新增/修改能力时更新对应 `docs/`；新增文档要挂进下方路由表 + `README.md`（见 `docs/00-文档编写规范.md`）
9. **平台差异先自查**：涉及文件/权限/通知/WebView/剪贴板/路径/进程生命周期的功能，先过 `docs/23` 的「平台差异检查清单」——本文只提醒，具体取舍由开发者判断
10. **仓库文件里不写本机绝对路径**（`C:\Users\…`、`D:\…`）：脚本与探针用环境变量或相对路径推导（如字体走 `SystemRoot`、Flutter SDK 走 `FLUTTER_ROOT` 或从可执行文件上溯），文档里写仓库内路径或占位符。仓库随开源分发，本机路径对他人无意义且泄露环境信息（见 `docs/00` 第 8 条）

## 任务 → 文档路由表

> 按「角色」分组。**编号是稳定 ID**：新篇只 append（23、24…），不重排、不改旧号。

### 架构与规范
| 任务类型 | 必读文档 |
|---------|---------|
| 首次接触项目 / 用户说"了解项目" | 01 + 02 + 07（见上方「了解项目」） |
| 架构 / 分层 / 渲染管线 / 图片缓存 / Referer | 01 |
| 开发规范（API 流程 / 文件 / UI 约定 / 数据↔渲染边界） | 02 |
| 状态管理 / 站点切换 / 持久化 | 04 |
| 跨站点打开页面 / 多站点多用户 / 默认用户 / `site=` 参数 | 27 |
| 可选能力 / 平台降级 / 平台差异检查（鸿蒙等） | 23 + 02 |
| 主题 / 夜间模式 / 配色 | 08 |
| 通用组件 / 弹层 / 列表分页 / 状态视图复用 | 26 + 02 |
| 依赖行为确认 / 升级 | 09 |

### 流程与清单
| 任务类型 | 必读文档 |
|---------|---------|
| 新增 API（http / parse / export） | 02 + 10 + 11 |
| 写操作 API（发帖 / 评论 / 回复 / 修改 / 收藏） | 12 + 13 + 14 |
| 新增页面 / 功能 | 11（AI 冷启动手册） |
| 编辑器 / 快捷键与撤销 | 06 + 12 + 05 |
| 版本发布 / 打包（本地 + GitHub Release） | 15 |
| 应用图标（改比例 / 换色 / 重出各尺寸） | 16 |

### 专题实现
| 任务类型 | 必读文档 |
|---------|---------|
| UA / 解析策略 | 03 |
| 站内搜索（search.php） | 18 + 07 #74 |
| 圈子（Discuz 群组，只读） | 19 |
| 留言板（do=wall：发布/编辑/回复/删除） | 21 |
| 人机验证 / 站点防护（挑战页、`acw_*` cookie、验证弹窗） | 20 + 07 #80 |
| 网页改版解析失效 / 解析规则热替换 | 29 + 17 |
| MCP 服务端（新增工具 / 能力开关 / 安全策略） | 17 + 09 |
| 生成图片 / 分享图（截图保存、长图拼接、新页面接入、二维码、勾选项） | 22 + 07 #91 |
| 帖子缓存 / 离线帖子（自动/离线 Tab、导入导出、损坏恢复、只读缓存页） | 24 + 25 + 07 |
| 本地资料库（关注/粉丝/好友/收藏、我的帖子/最近回复的本地搜索与闲时逐页同步） | 30 + 04 |
| 稍后再看（本地书签、无自动淘汰、阅读进度、跨站条目） | 28 |

### 经验与笔记
| 任务类型 | 必读文档 |
|---------|---------|
| **任何改动前** / 解析渲染 Bug（BBCode、空白、布局） | 07（编号索引）→ 对应 `docs/lessons/*`（含三层测试诊断法） |
| 编写 / 修改文档 | 00（文档编写规范） |

## 验证闭环

- 静态检查：`flutter analyze lib`
- 真实请求：`flutter test tool/api_probe_test.dart --dart-define=cmd=help` 查看全部探针命令（docs/10）
- 渲染单测：`flutter test`（`test/` 按 `lib/` 分域镜像：`api/ app/ parser/ render/ editor/ widgets/ services/ mcp/ models/ utils/ diagnostics/`，分层约定见 docs/02）；BBCode 渲染链路的三层 dump 方法见 docs/07 #15、#17、#18
- 用户文档站配图（组件细节图，离线渲染）：`flutter test tool/docshot/shot_test.dart`，产物写进 `../mtbbs_app_docs/docs/public/shots/`（说明见 `tool/docshot/README.md`）

## 用户文档站（`../mtbbs_app_docs`）

面向**使用者**的 VitePress 站点（不是本仓库的 `docs/`）。那边有自己的 `AGENTS.md` 与 `WRITING.md`，改之前读它。

- **分工**：本仓库 `docs/` 讲"怎么改代码"；文档站讲"怎么用 + 为什么这么设计"。技术细节在文档站只做一句指路，不复制。
- **改了功能顺手同步**（否则文档必然漂移）：
  - 新增/改名设置项 → 文档站 `settings/*`
  - 新增页面/功能 → `features/*` + 首页能力卡 + `appendix/coverage` 那一行
  - UI 外观变化 → 重跑 `tool/docshot/shot_test.dart`；界面图按 `docs/public/shots` 的 `<!-- shot: -->` 标记重拍
  - 快捷键/工具栏默认项 → `appendix/shortcuts`（数据源是 `assets/config/toolbar.json`、`shortcuts.json`）
  - 平台能力差异 → `guide/install`、`appendix/known-issues`
- **验证**：在文档站仓库跑 `npm run docs:build` + `npm run check:shots`（缺图会拦）。
