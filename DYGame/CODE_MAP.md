# DYGame CODE_MAP

- 版本源 `DG_PLUGIN_VERSION`（0.0-1）→ Tweak.xm 顶部；control Version 0.0.1
- 开关偏好键 `DYGameGreenTapEnabled`（默认关），面板/设置页共用，改动发 `DYGameSettingsChanged`
- 绿色判定 `DGIsVividGreen`（G>150 且 G>R+60 且 G>B+35，按截图取样，排除内圈青色）；触发阈值占比 0.35%，重新待命 0.15% 以下持续 0.4 秒
- 检测器 `DGDetector`：目标是小程序/兴趣卡小游戏画面，检测整块屏幕。优先 `CARenderServerRenderDisplay` 整屏画进 IOSurface 直接扫像素（dlsym 查找，`scanRenderServer`/`scanBGRA:`，无弹窗）；整屏渲染+扫描在主线程自适应限速（后台调渲染服务器闪退、主线程每帧做卡死，2026-12-26 两次真机反馈；按实测耗时隔两倍再扫）；启动强制关开关防卡死循环，阶段标记 DYGameStage 显示在状态行；连续 3 次拿不到降级窗口快照缩小扫描（约 40 次/秒，面板开着不扫）
- 边沿触发/防重复点：`handleRatio:centroidInWindow:source:`，点过置 `_armed=NO`，绿消失才重新待命；面板/设置页开着时不触发
- 模拟点击 `DGSimulateTap`：私有 UITouch 合成（began 立刻发，20ms 后 ended），不在时退回触发命中视图点按手势 target/action（抄 DYGlow DHFavFireTap）
- 面板 `DGPanelViewController`：悬浮玻璃卡（UIGlassEffect 运行时查找，老系统深色材质），开关行+状态行；双指双击手势装在每个正常窗口上（`DGInstallGestureOnWindow`），再双指双击关闭
- 抖音设置入口 `DGEntryCard` + hook `AWESettingBaseViewController viewDidLayoutSubviews`（只认 AWESettingsTableViewController 根页，抄 DYGlow 顶部卡片并跟随原生行配色）；DYGlow 占了 header 时放 footer
- 设置页 `DGSettingsViewController`：开关+检测状态+呼出方式，跟随抖音深浅色

## 版本记录
- 0.0-1：首版。双指双击面板、设置入口、绿圈自动点击（当时误按视频帧检测）。
- 0.0-2（已作废）：用户纠正目标是小程序/兴趣卡小游戏不是视频，曾改 ReplayKit 屏幕帧检测；真机弹录屏授权、点允许闪退、点不允许没效果，用户要求版本号回到 0.0-1 不变。
- 0.0-1（同号新版）：删 ReplayKit，改渲染服务器整屏 IOSurface 扫像素+窗口快照降级，无弹窗。靠构建时间和运行页与旧 0.0-1 区分。

- 启动清除配置：`DYGameClearOnLaunch` 默认开，ctor 时清全部 DYGame* 偏好（保留该开关本身），面板/设置页第二行开关。残留配置曾让旧版启动闪退。
- 2026-12-26：渲染服务器读屏一开绿圈开关就闪退（真机确认），已整段删除，改窗口快照 drawViewHierarchy 缩小扫描；清除配置保留 DYGameStage 阶段标记。
- 2026-12-26：快照版开开关仍闪退。加分阶段启动（计数3秒→只截图3秒→正式扫描），阶段标记定位闪退步；定位后去掉分阶段。
- 2026-12-26：分阶段版不闪退、阶段正常，但绿圈出现绿色占比 0.00% 不点击。去掉分阶段延迟，加诊断：点面板状态行复制三截图方式对比报告，长按复制插件看到的画面。
- 2026-12-26 诊断（绿圈状态）：drawHierarchy 像素被 alpha 预乘压暗（绿 G 只剩 ~57、B=0），亮绿 0%。截图前先填黑底合成，扫描时按 alpha 反预乘还原。
- 2026-12-26 用户要求再加识别「GO！点它！」：文字带亮青白像素占比 ≥0.8% 与绿圈双重保障、任意一个识别到就触发（用户 2026-12-26 定），只有 GO 命中时点文字上方圆心；状态行显示 GO 占比。
- 2026-12-26 真机：已点击 1 次，绿圈识别成功（亮绿 2.955%）；GO 占比 36% 异常高（反预乘顶格纯白误判），GO 判定加 G/B 高于 R 25 的青色条件收紧。
- 2026-12-26：已点击 1 次但游戏没反应。点击点改绿色包围盒中心、按压延长 60ms，状态/诊断记录上次点击坐标与命中视图类名。
- 2026-12-26 用户定：点击绿色本身（最靠上的绿色像素，绿环顶部），不是圆心；只有 GO 命中时点 GO 文字本身。
- 2026-12-26 诊断：点击 (220,0) 顶部边缘（顶部绿光冒充绿环顶部）、方式为触发点按手势（私有触摸合成不可用）。绿扫描限游戏区 y12-62%；触摸改逐个 selector 尝试+直送 touchesBegan/Ended；诊断加触摸 API 可用性；GO 阈值按实测 0.20% 降到 0.12%。
- 2026-12-26 诊断：触摸 API location/touchesEvent 在，phase/window/view setter 没了（iOS 27）；点击 (276,116) 仍是顶部绿光。改直接写 UITouch ivar（_phase/_view/_window/_timestamp/_locationInWindow），游戏区收紧 y16-62%，诊断列 UITouch ivars。
- 2026-12-26 用户要求直接从游戏改：优先找 WKWebView 在页面内派发 touch/pointer/click 事件，诊断加视图树。
- 2026-12-26 视图树：BDPWebViewPage + WKContentView + BDPKryptonCanvasDrawableView，无 WKWebView 类名。改从 BDPWebViewPage 的属性/ivar 里找 webView 对象再 JS 点击；诊断报是否找到。
- 2026-12-26 用户要求诊断做成 txt 文件保存：长按状态行把诊断存成带时间戳 txt 到 Documents 并分享存「文件」，不再带 png。
- 2026-12-26 txt 诊断：游戏 WebView 没找到。改查视图自身/父类 ivar；找不到就直送触摸给 WKContentView（网页内容真实触摸目标），补 _responder 等 ivar。
- 2026-12-26 用户质问一直猜：承认点击投递未证实。探针版：JS 点击捕获返回/报错（元素/canvas数/视口/scrollY/url），swizzle 记录真手指触摸经过 WKContentView/PlatformCanvasView/BDPKryptonCanvasDrawableView/BDPWebViewPage。
- 2026-12-26 用户要求开开关后全程记录：绿圈/GO 出现消失时刻、真手指按下抬起时刻/坐标/当时绿GO占比/点中图层链、插件自动点击时刻，全部进诊断 txt。
- 2026-12-26 全程记录证据：JS 返回 el=DIV.tt-_-view canvas=0 scrollY=184（小程序视图层，DOM 合成事件无效）；真手指触摸全走 WKContentView；绿圈持续 4% 不消失。点击改窗口 sendEvent 送 WKContentView（真手指同路径），JS 点击移除优先。
- 2026-12-26 记录证据：插件点击 (236,180) 图层是 UIView<UITransitionView<AWEMaskWindow（遮罩），真手指点游戏区图层是 WKContentView 链。改 GO 命中优先点 GO 文字处。
- 2026-12-26 用户要求换方案（多次点击从未成功）：自动点击图层始终是遮罩层，窗口事件被重新 hitTest。改系统级 IOHID digitizer 触摸注入优先，窗口事件兜底。
- 2026-12-26 用户要求查判定点击时机：记录显示绿圈出现与自动点击同毫秒；扫描间隔=max(16.7ms,2倍截图耗时)，诊断加扫描耗时/间隔实测。
- 2026-12-26 用户指出还没出现绿色就被识别/误判：记录占比时间线（>0.05% 时每 50ms 一条），看绿是渐变还是跳满。
- 2026-12-26 用户要求更深一步识别游戏特征（不只颜色）：开开关注入 MutationObserver 记录页面文字/class/style 变化，诊断读页面文字+变化记录。
- 2026-12-26 txt：扫描耗时14ms间隔28ms；HID 失败走了窗口事件兜底（原因未记录）；DOM 注入成功但读取异步没赶上写 txt。加 HID 状态记录，存 txt 前先读 DOM 并延迟写入。
- 2026-12-26 用户新方案：可拖动点击按钮（最高级窗口，点按钮手动模拟点击）+吸色笔选目标颜色（最高级覆盖层点选）+识别到目标色按钮自动点击+可设点击次数（面板第三行）。目标色/次数/按钮位置持久化。
- 2026-12-26 用户细化：按钮位置识别到目标颜色就直接模拟点击。目标色只扫按钮 64pt 区域，占比≥5% 触发、<2% 重新待命。
- 2026-12-26 真机：按钮窗口全屏挡住所有点击。改窗口只有按钮 64x64 大小，拖动移窗口。
