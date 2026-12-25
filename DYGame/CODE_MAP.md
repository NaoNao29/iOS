# DYGame CODE_MAP

- 版本源 `DG_PLUGIN_VERSION`（0.0-2）→ Tweak.xm 顶部；control Version 0.0.2
- 开关偏好键 `DYGameGreenTapEnabled`（默认关），面板/设置页共用，改动发 `DYGameSettingsChanged`
- 绿色判定 `DGIsVividGreen`（G>150 且 G>R+60 且 G>B+35，按截图取样，排除内圈青色）；触发阈值占比 0.35%，重新待命 0.15% 以下持续 0.4 秒
- 检测器 `DGDetector`：目标是小程序/兴趣卡小游戏画面，检测整块屏幕。优先 ReplayKit `startCaptureWithHandler` 逐帧扫 BGRA 屏幕帧（`scanBGRA:`，重心归一化换算到窗口坐标）；不可用/启动失败降级窗口快照缩小扫描（CADisplayLink 约 40 次/秒，面板开着不扫）
- 边沿触发/防重复点：`handleRatio:centroidInWindow:source:`，点过置 `_armed=NO`，绿消失才重新待命；面板/设置页开着时不触发
- 模拟点击 `DGSimulateTap`：私有 UITouch 合成（began 立刻发，20ms 后 ended），不在时退回触发命中视图点按手势 target/action（抄 DYGlow DHFavFireTap）
- 面板 `DGPanelViewController`：悬浮玻璃卡（UIGlassEffect 运行时查找，老系统深色材质），开关行+状态行；双指双击手势装在每个正常窗口上（`DGInstallGestureOnWindow`），再双指双击关闭
- 抖音设置入口 `DGEntryCard` + hook `AWESettingBaseViewController viewDidLayoutSubviews`（只认 AWESettingsTableViewController 根页，抄 DYGlow 顶部卡片并跟随原生行配色）；DYGlow 占了 header 时放 footer
- 设置页 `DGSettingsViewController`：开关+检测状态+呼出方式，跟随抖音深浅色

## 版本记录
- 0.0-1：首版。双指双击面板、设置入口、绿圈自动点击（当时误按视频帧检测）。
- 0.0-2：用户纠正目标是小程序/兴趣卡小游戏不是视频，检测改整块屏幕：ReplayKit 屏幕帧优先+窗口快照降级，删 AVPlayer 路径。
