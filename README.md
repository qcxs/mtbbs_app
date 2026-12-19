<p align="center">
  <img src="assets/icon/app_icon.png" width="112" alt="MTBBS">
</p>

<h1 align="center">MTBBS</h1>

<p align="center">
  <b>MT 论坛（BBS）的跨平台客户端</b><br>
  Android · Windows · 鸿蒙（独立仓库）<br>
  论坛没有开放接口，所以它先把网页完整还原成结构化数据，再用原生界面读给你
</p>

<p align="center">
  <a href="https://github.com/qcxs/mtbbs_app/releases"><img src="https://img.shields.io/github/v/release/qcxs/mtbbs_app?label=release&color=3f7d5b" alt="release"></a>
  <a href="https://github.com/qcxs/mtbbs_app/releases"><img src="https://img.shields.io/github/downloads/qcxs/mtbbs_app/total?label=downloads&color=3f7d5b" alt="downloads"></a>
  <a href="https://github.com/qcxs/mtbbs_app/stargazers"><img src="https://img.shields.io/github/stars/qcxs/mtbbs_app?label=stars&color=3f7d5b" alt="stars"></a>
  <img src="https://img.shields.io/badge/platform-Android%20%7C%20Windows%20%7C%20HarmonyOS-informational" alt="platform">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPLv3-blue" alt="license"></a>
</p>

<p align="center">
  <a href="https://qcxs.github.io/mtbbs_app_docs/"><b>用户手册</b></a> ·
  <a href="https://github.com/qcxs/mtbbs_app/releases">下载</a> ·
  <a href="https://bbs.binmt.cc/thread-174520-1-1.html">设计说明</a> ·
  <a href="https://qcxs.github.io/mtbbs/">油猴脚本与工具</a> ·
  <a href="docs/01-概述与架构.md">架构文档</a>
</p>


## 这是什么

Discuz 论坛（主要是 **MT 论坛** `bbs.binmt.cc`，克米模板）的客户端。Discuz 没有开放 API，所以 `lib/api/` 干的是另一件事：**抓页面 → 解析成结构化数据 → 原生界面渲染**。

帖子正文走 `BBCode → BBCode2Html → flutter_widget_from_html`：一次转换生成 HTML，代码块 / 图片 / 公式 / 附件用**占位元素**交回 App 自己画。离线、重排版、编辑器实时预览都建立在"语义能双向还原"之上。

另外适配 **52 破解**（`www.52pojie.cn`）：能读、能评论、能发帖，但**不保证完全兼容**（GBK、模板与插件都不同）。

## 和同类客户端的差别

| | 网页套壳 + 油猴脚本 | 常见的原生解析客户端 | **MTBBS** |
|---|---|---|---|
| 渲染 | 网页 | 简单结构能画，嵌套/表格容易崩 | 占位元素 + 成熟 HTML 渲染器，嵌套/表格/公式都稳 |
| 平台 | 以手机为主 | 多数集中在手机端 | **Android + Windows**（鸿蒙另有独立仓库），Linux 理论支持 |
| 编辑器 | 用网页那套 | 有，但预览多半"另开一页" | 边写边渲染、锚点对齐、Markdown 导入 |
| 深度页面 | 靠脚本补 | 基本只有列表 + 详情 | 在线用户、小黑屋、排行榜、留言板、积分详情、关注粉丝… |
| 消息 | 跳网页 | 常常只有提醒 | 私信 + 全部提醒类型 + 只读 header 的未读探测 |
| 给 AI 用 | — | — | MCP（只读）：本机 AI 直接读论坛 |

来路与取舍写在设计说明里：[《我是如何设计 MT 论坛 app 的》](https://bbs.binmt.cc/thread-174520-1-1.html)；逐页的适配情况见[网页支持情况](https://qcxs.github.io/mtbbs_app_docs/appendix/coverage)。

## 功能

**读**：导读（最新/热门/精华/抢沙发）、版块、帖子详情（代码块高亮与行号、表格自适应、图片画廊、公式）、评论/点评/评分、个人空间、圈子、排行榜、在线用户、小黑屋、RSS、站内搜索。

**写**：发帖、评论、回复、编辑（四种写操作共用一套编辑器）、评分、收藏、留言板、私信；工具栏可自定义，图片可粘贴上传，支持 Markdown → BBCode，草稿自动快照并支持多实例最小化。

**离线**：帖子自动缓存（默认 1 天）、离线副本永不过期、导出明文 JSON（格式冻结，可自己解析）。

**深度适配**：我的帖子 / 最近回复（可看**某个用户**的回复）、积分记录与积分分析、关注/粉丝、好友、收藏、浏览历史与稍后再看。

**消息**：私信气泡会话（乐观发送、失败重发）、全部提醒子类型、只读 header 的未读探测（不误置已读）。

**给 AI**：内置只读 MCP 服务，本机 AI 客户端可读版块/帖子/用户/草稿；解析实验室可让 AI 抓页试规则，但规则必须你在 App 里点「应用」才生效。

**兜底**：16 个页面可逐页回退内置浏览器；站点整体不对劲可一键全站降级，设置永远进得去。

## 平台与产物

| 平台 | 状态 | Release 产物 |
|---|---|---|
| Android | 主要目标 | `MTBBS_android_<版本>_<abi>.apk`（arm64-v8a / armeabi-v7a / x86_64） |
| Windows | 主要目标 | `MTBBS_windows_<版本>_x64_setup.exe` / `..._x64_portable.zip` |
| 鸿蒙 | [独立仓库](https://github.com/qcxs/mtbbs_app_ohos)，共用业务代码 | `.hap` |
| Linux | 理论支持（Flutter 桌面），**未测试** | 需自行构建 |

## 下载与安装

只从 [GitHub Releases](https://github.com/qcxs/mtbbs_app/releases) 下载。Android 绝大多数机型选 `arm64-v8a`；未上架任何商店，需要手动允许安装。覆盖升级保留设置/账号/缓存，换签名则需卸载重装。

详细步骤、更新检查规则与"为什么可以放心装"（开源 + CI 可追溯 + 只连论坛与 GitHub）：[安装与更新](https://qcxs.github.io/mtbbs_app_docs/guide/install)。

## 从源码运行

```bash
flutter pub get
flutter run -d windows        # 桌面
flutter run -d <device_id>    # Android

flutter analyze lib           # 静态检查
flutter test                  # 单测（test/ 按 lib/ 分域镜像）
```

需要 Flutter 3.44+ / Dart 3.12+；Windows 构建用 **Visual Studio 2022**（VS2026 会触发 STL1011，见 `docs/15`）。

## 打包与发布

版本号由 `scripts/version.ps1` 从 `pubspec.yaml` + git 提交数生成，不要手改。

```powershell
powershell -ExecutionPolicy Bypass -File scripts\version.ps1          # Windows
flutter build windows --release --dart-define-from-file=mtbbs_release.json `
  --build-name=$env:MTBBS_VERSION_NAME --build-number=$env:MTBBS_VERSION_CODE
iscc installer\setup.iss                                             # 安装包

powershell -ExecutionPolicy Bypass -File scripts\version.ps1 android  # Android
flutter build apk --release --dart-define-from-file=mtbbs_release.json `
  --build-name=$env:MTBBS_VERSION_NAME --build-number=$env:MTBBS_VERSION_CODE `
  --target-platform android-arm64
```

也可以在 Actions 里手动触发 **Release**：`tag` 留空 = 只打包不上架，填 `v1.0.0` = 构建并发布。未配置签名密钥时使用仓库内置的公开测试签名（与 MT 管理器补签同证），跨次构建可覆盖安装。完整流程见 `docs/15-版本发布.md`。

## 文档

**面向用户**：[用户手册](https://qcxs.github.io/mtbbs_app_docs/)（用 VitePress 写，含截图、设置地图、网页支持情况与设计理念）。

**面向开发 / AI**：仓库内 `docs/`，入口是 [AGENTS.md](AGENTS.md) 的任务路由表。最该先读的三篇：

| 文档 | 内容 |
|---|---|
| [01-概述与架构](docs/01-概述与架构.md) | 分层、请求链路、渲染管线、图片缓存与 Referer |
| [02-开发规范](docs/02-开发规范.md) | API 三文件、命名、UI 约定、数据↔渲染边界 |
| [07-经验教训](docs/07-经验教训.md) | 编号索引 → `docs/lessons/*`，全部踩坑与诊断法 |

其余按需：03 UA 与解析 · 04 状态管理 · 06 编辑器 · 10 API 探针 · 12 写操作 · 17 MCP 服务端 · 20 人机验证 · 24 帖子缓存 · 27 跨站点会话 · 29 解析热替换 · 30 本地资料库与后台同步。

## 技术栈

Flutter + Dart · Dio + cookie_jar · GoRouter · Provider · sembast · cached_network_image · flutter_inappwebview · flutter_widget_from_html · highlight / re_highlight · markdown · flutter_math_fork · mcp_dart。完整依赖与"升级前必读的行为"见 `docs/09-依赖清单.md`。

## 相关项目

- [qcxs/mtbbs](https://github.com/qcxs/mtbbs)：MT 论坛移动端的油猴脚本与工具集合（[在线文档](https://qcxs.github.io/mtbbs/)、[MT Convert 互转工具](https://qcxs.github.io/mtbbs/mt-convert/)）。App 的 BBCode ⇄ HTML 方案就是从这里的 `require/Html2BBCode.js`、`require/BBCode2Html.js` 长出来的。
- [qcxs/mtbbs_app_ohos](https://github.com/qcxs/mtbbs_app_ohos)：鸿蒙独立版，`lib/` 与本仓库保持一致；平台差异见 `docs/23`。

## Fork 与自建

Fork 后按顺序改四处（细节见 `docs/03-UA与解析策略.md`、`docs/15-版本发布.md`）：

1. `lib/config/site_config.dart` 与 `assets/config/sites.json`：换成你的论坛；
2. `android/app/build.gradle.kts` 的 `applicationId`：**必须改**，否则与官方包冲突；
3. 打包时 `-Repo <你的 owner/repo>`：让更新检查指向你自己的 Release；不发 Release 就别传（不会检查更新）；
4. 站点之间不通用：克米模板与标准 Discuz 的解析器不同，新站点可能需要补解析器（见 `docs/29`）。

## Star 趋势

如果 mtbbs_app 对你有用，欢迎在 GitHub 上点亮 Star。这是对项目最直接的支持，也能让更多人发现它。
<p align="center">
  <img src="https://api.star-history.com/svg?repos=qcxs/mtbbs_app&type=Date" width="620" alt="Star history">
</p>

## 致谢

- **[flutter_widget_from_html](https://github.com/daohoangson/flutter_widget_from_html)**：正文渲染的地基。初版自编渲染树在嵌套上反复出错，现在是"它排版 + 我们画特殊件"。
- **[PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)**：版本号规则、GitHub Actions 发布与打包流程参考了它的实践。
- **MT 论坛的几位朋友**：笑（[BBCode 语法总汇](https://bbs.binmt.cc/thread-161119-1-1.html)）、小白·马（[UBB 代码分享](https://bbs.binmt.cc/thread-79809-1-1.html)）、JiGuro（[超长嵌套大帖](https://bbs.binmt.cc/thread-167438-1-1.html)）——真实样本比自造用例管用。完整名单见 App「关于 → 特别感谢」，与 [用户手册·鸣谢](https://qcxs.github.io/mtbbs_app_docs/design/credits)。
- **DeepSeek API** 与 **Trae**：本项目大量开发、调试与文档工作的工具链。

## 许可

[GPLv3](LICENSE)。允许自由使用、修改与分发，但必须保留版权声明与仓库地址、以同等许可发布修改版并提供源代码。

本项目是非官方客户端，与 Discuz 官方及 MT 论坛运营方无隶属关系；所有内容与账号归站点所有，App 只是阅读与提交的工具。