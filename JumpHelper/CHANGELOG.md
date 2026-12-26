# CHANGELOG

## v1.1.0 — 修复「其他地方点不动」+「触摸注入不可用」

### 1. 悬浮条挡住全屏触摸（严重）

**现象**：注入后底部出现悬浮条，但除条上几个按钮外，微信其余地方点了没反应。

**原因**：悬浮条挂在 `UIWindowLevelAlert + 100` 的独立 `UIWindow` 上，全屏尺寸。
v1.0 只在 `rootViewController.view`（`JHOverlayRootView`）里让 `hitTest` 返回 nil，
但 `UIWindow` 自身的 `hitTest` 在子视图都没命中时会返回 **window 自己**，
于是整屏触摸都被这个高层级窗口吃掉，永远到不了下面的微信窗口。

**修复**（`src/JumpHelper.m`）：
- 新增 `JHOverlayWindow : UIWindow`，覆写 `hitTest:withEvent:`：
  - 命中悬浮条 / 弹窗 → 正常返回该视图；
  - 命中 window 自身或根视图 → 返回 `nil`。
  返回 nil 后 `UIApplication` 会继续往低层级窗口找命中目标，触摸即穿透。
- `JHOverlayRootView` 的 `hitTest` 改为只遍历子视图，不再兜底返回自身。
- 弹窗（`UIAlertController`）挂在 presentation 容器上，仍可正常点击。

**自检**：`tools/hittest_check.cjs` 5 例全通过（空白穿透 / 按钮命中）。

### 2. 点「自动跳」弹「触摸注入不可用」

**现象**：`无法开始 — 当前系统缺少所需的私有 UITouch/UIEvent 接口或 IOKit 符号`。

**原因**：v1.0 的 `isAvailable` 把一堆**可选**私有接口当成必需项，
并且 IOKit 只试了一条路径、finger 事件只试了 `...WithQuality` 一个函数。
iOS 26 上只要其中任一项改名/挪位置，就整体判定不可用。

**修复**（`src/JHTouch.m`）：
- **必需项收缩到最小集**：`_touchesEvent`、`_clearTouches`、
  `_addTouch:forDelayedDelivery:`、`setWindow:`、`setView:`、`setPhase:`、
  `_setLocationInWindow:resetPrevious:`。
- **可选项全部按「有就用」**：`_setHidEvent:`、`_setIsFirstTouchForView:`、
  `setGestureView:`、`setTapCount:`、`setTimestamp:`、`setIsTap:`、`_setHIDEvent:`。
- **IOKit 四条路径依次 dlopen**：
  `/System/Library/PrivateFrameworks/IOKit.framework/IOKit`、
  `/System/Library/Frameworks/IOKit.framework/IOKit`、
  `/usr/lib/libIOKit.dylib`、
  `.../IOKit.framework/Versions/A/IOKit`。
- **finger 事件三选一**：`IOHIDEventCreateDigitizerFingerEventWithQuality` →
  `IOHIDEventCreateDigitizerFingerEvent`，任一可用即可。
- **HID 造不出来也继续发纯 UITouch 事件**，不再整体判死。
- 新增 `+diagnostics`：失败时把「每个符号有/缺 + IOKit 来自哪个路径 + 系统版本」
  原样显示在弹窗里，直接截图反馈即可定位。

### 3. 其他改进

| 项 | 改动 |
|---|---|
| 「按了但没动」检测 | 连续 2 跳棋子位置没变（<3 pt）就停下报错，避免以为在跑其实无效 |
| 悬浮条默认位置 | 从底部（压住 tab bar）改到**顶部安全区下方**，避开识别扫描区 0.22H~0.62H |
| 旧位置缓存失效 | 新增 `DSHJumpHelper.ver = 2`，旧版的错误坐标自动清除 |
| 兜底整屏抓图 | `UIGetScreenImage` 抓图前临时隐藏悬浮窗，避免悬浮条被识别成棋子/方块 |
| 拖动与点击冲突 | `pan.cancelsTouchesInView = NO`，位移 <3 pt 不算拖动，按钮点击不再被吞 |
| 多次尝试安装 | constructor 里 0s / 1.5s / 4s 三次尝试挂载悬浮条 |
| 弹窗可重复 | 已有弹窗时先关闭再弹，不会堆积 |
| 长按系数 | 弹窗额外显示「触摸注入：可用/不可用」 |

## v1.0.0 — 首版

纯 C 识别 + 进程内触摸注入 + 悬浮条 + lcsign 注入文档。
离线回归 5 例全通过（真实 375×812 / 真实 1320×2858 / 合成 375×812 / 合成 1320×2858 / 空白负例）。
