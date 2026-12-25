# DYGame CODE_MAP

- 版本源 `DG_PLUGIN_VERSION`（0.0-1）→ Tweak.xm 顶部；control Version 0.0.1
- 开关偏好键 `DYGameGreenTapEnabled`（默认关），面板/设置页共用，改动发 `DYGameSettingsChanged`
- 绿色判定 `DGIsVividGreen`（G>150 且 G>R+60 且 G>B+35，按截图取样，排除内圈青色）；触发阈值占比 0.35%，重新待命 0.15% 以下持续 0.4 秒
- 检测器 `DGDetector`：CADisplayLink 80–120Hz；找最大 AVPlayerLayer → 挂 AVPlayerItemVideoOutput 读 BGRA 帧扫描（`scanBGRA:`），重心经 videoRect 换算到窗口坐标；无帧时降级窗口缩小截图扫描（约 30 次/秒，需大面积视频层）
- 边沿触发/防重复点：`handleRatio:centroidInWindow:source:`，点过置 `_armed=NO`，绿消失才重新待命；面板/设置页开着时不触发
- 模拟点击 `DGSimulateTap`：私有 UITouch 合成（began 立刻发，20ms 后 ended），不在时退回触发命中视图点按手势 target/action（抄 DYGlow DHFavFireTap）
- 面板 `DGPanelViewController`：悬浮玻璃卡（UIGlassEffect 运行时查找，老系统深色材质），开关行+状态行；双指双击手势装在每个正常窗口上（`DGInstallGestureOnWindow`），再双指双击关闭
- 抖音设置入口 `DGEntryCard` + hook `AWESettingBaseViewController viewDidLayoutSubviews`（只认 AWESettingsTableViewController 根页，抄 DYGlow 顶部卡片并跟随原生行配色）；DYGlow 占了 header 时放 footer
- 设置页 `DGSettingsViewController`：开关+检测状态+呼出方式，跟随抖音深浅色

## 版本记录
- 0.0-1：首版。双指双击面板、设置入口、绿圈自动点击（视频帧优先+截图降级）。
