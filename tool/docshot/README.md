# docshot —— 文档站「组件细节图」离线渲染器

把**真实的 BBCode 渲染组件**在测试环境里渲染成 PNG，直接写进文档站仓库。

```powershell
flutter test tool/docshot/shot_test.dart
# 产物：../mtbbs_app_docs/docs/public/shots/*.png（浅色 + `-dark` 成对）
```

## 为什么不用真机截图

代码块、表格这几类内容：

- 真机上要看清楚就得放大裁切，一张图只说明一个点；
- 它们都是**确定性渲染**，同一份 BBCode 每次渲染结果一致 → 可回归、可批量重生成；
- 离线渲染天然不含任何真人内容（不需要打码、不需要演示账号）。

界面全景/首屏那种"要看真实布局与密度"的图，还是应该用真机截图（`SHOTS.md` 里的 L1 轨道）。

## 只做"能看出差别"的图

纯文字的示例（行内样式、列表展平）**不做图**——文字读起来更快，截图只会让页面变长。
判断标准：这张图能不能说明"布局、密度、交互位置"这类读文字看不出来的事？不能就不做。

当前只有 4 个场景：代码块完整态、代码块折叠态、表格宽屏、表格窄屏。

## 三个必须知道的坑

| 现象 | 原因 | 处理 |
|---|---|---|
| 中文全是方块 | 测试环境默认字体是 Ahem（每字符 1em） | `FontLoader` 载入真实 CJK 字体；**`.ttc`（msyh/simsun）不能加载**，用 `NotoSansSC-VF.ttf` / `Deng.ttf` / `simhei.ttf` |
| 按钮图标全是 □ | Material 图标字体没载入 | 载入 SDK 里的 `materialicons-regular.otf`，路径随 SDK 变，可用环境变量 `DOCSHOT_ICON_FONT` 覆盖 |
| 代码块里的中文注释变方块 | 等宽字体（Cascadia Mono/Consolas）没有中文字形 | 示例代码保持 ASCII；真实截图也别指望等宽字体显示中文 |
| `pumpAndSettle` 永不收敛 | 图片占位是无限动画 | 用固定帧 `pump()` + `pump(Duration)` |
| `toImage` 报错 | 未在 `runAsync` 里 | `await tester.runAsync(() async { … })` |

## 新增一张图

1. 在 `shot_test.dart` 的 `scenes` 里加一个 `_Scene`（名字按 `SHOTS.md` 的命名规范：`<章节>-<序号>-<slug>`）；
2. 需要特定设置值时传 `settings:`（例如代码块折叠行数用 `_CodeSettings(n)`，`0` = 不限制）；
3. 跑一次，用 `read_image`/看图确认**没有裁切、没有方块、留白不过分**；
4. 尺寸是逻辑像素（`physicalSize = 逻辑 × 2`，`pixelRatio = 2`），图片 = 逻辑 × 2 像素 —— 高度按内容调，多试两次即可。

## 与文档站的约定

- 文档里用 `shot shot-auto` + `shot-light` / `shot-dark` 两个 `<img>`，CSS 按主题自动切换，读者不用点 tab；
- 图注写**结论**（"折叠在第 18 行"），不写"截图"；
- 改完 UI 后重跑本测试即可刷新全部细节图，不需要重拍。