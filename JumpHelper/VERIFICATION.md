# VERIFICATION — JumpHelper 1.1.0

本文件记录哪些步骤已真实运行、哪些尚未运行。未运行的项以 **NOT RUN** 标注并给出下一条可复现命令。

## v1.1 修复点（本轮）

| 问题 | 修复位置 | 自检 |
|---|---|---|
| 悬浮条吞掉全屏触摸，微信其余地方点不动 | `src/JumpHelper.m`：新增 `JHOverlayWindow` 覆写 `hitTest:withEvent:`，命中 window 自身/根视图返回 `nil` | `node tools/hittest_check.cjs` → **11 passed, 0 failed** |
| 点「自动跳」弹「触摸注入不可用」 | `src/JHTouch.m`：必需项收缩到最小集、可选项按「有就用」、IOKit 四路径 dlopen、finger 事件三选一、HID 失败降级纯 UITouch、新增 `+diagnostics` | 逻辑自检 + 失败时弹窗显示明细 |

## 已在当前环境真实运行

| 项 | 命令 | 结果 |
|---|---|---|
| 识别回归（真实 375×812） | `node tools/run_tests.cjs` | PASS：棋子 (239.5,450.0)、目标 (148.0,385.0)、距离 112.2 |
| 识别回归（真实 1320×2858） | 同上 | PASS（缩放不影响结果） |
| 识别回归（合成 375×812） | 同上 | PASS：棋子 (163.5,505.0)、目标 (285.0,260.0)、距离 273.5 |
| 识别回归（合成 1320×2858） | 同上 | PASS |
| 负例（空白截图） | 同上 | PASS：正确拒绝 |
| **悬浮窗命中判定** | `node tools/hittest_check.cjs` | **11 passed**：5 处微信区域穿透、4 个按钮命中、条空白边命中、悬浮条底边 105pt 在识别扫描区 188pt 之上 |
| JS 工具语法 | `new vm.Script(...)` 逐个解析 | 6 个工具文件全部 OK |
| `build.sh` 语法 | `sh -n build.sh` | OK |
| C/ObjC 括号配平 | `node -e` 统计 | `JumpDetect.c` / `JumpHelper.m`（706 行）/ `JHTouch.m`（337 行）均 0 差 |
| 打包 | `node tools/pack.cjs` | 34 个文件，`JumpHelper-1.1.0.tar.gz` 991,562 字节 |

## NOT RUN（需 Mac + Xcode 命令行工具 + 真机）

| 项 | 原因 | 下一条可复现命令 |
|---|---|---|
| 编译 `libJumpHelper.dylib` | 当前 iOS 沙箱无 clang / iPhoneOS SDK | `cd JumpHelper-1.1.0 && sh build.sh` |
| 编译期警告检查 | 同上 | `xcrun --sdk iphoneos clang -fsyntax-only -arch arm64 -miphoneos-version-min=14.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -fobjc-arc -Isrc src/JumpDetect.c src/JHTouch.m src/JumpHelper.m` |
| C 版识别与 JS 版一致性 | 沙箱禁用 `child_process`，无法编译跑 | `node tools/c_harness.cjs`（有编译器时会自动编 `JumpDetect.c` 并逐图比对；无则 SKIP） |
| lcsign 注入微信 8.0.81 IPA | 无 lcsign、无砸壳 IPA | 见 `lcsign/README.md` |
| 真机：其余区域能否正常点击 | 需安装后实测 | 装好后点聊天列表/tab/顶部＋，应全部正常；只有悬浮条本身拦截 |
| 真机：触摸注入是否被接收 | 需安装后实测 | 进跳一跳点「自动跳」，若弹「触摸事件已发送但棋子没有移动」即为系统未接收，需换注入方式 |
| 真机：系数校准 | 需安装后实测 | 试 2~3 跳，落点偏近点 `+`、偏远点 `−`，每次 0.05 |

## 已知需要真机确认的假设

1. **悬浮层穿透**：`UIWindow.hitTest` 返回 `nil` 后 `UIApplication` 会继续向低层级窗口派发 —— 这是通行做法，但需在 iOS 26 上实测一次（点聊天列表应能正常进会话）。
2. **触摸注入**：iOS 26 的微信是否接收进程内合成 `UITouch`/`UIEvent`。若不接收，`runLoop` 会检测到「连续 2 跳棋子没动」并停下报错，不会静默空转。
3. **必需集存在性**：`_touchesEvent`、`_clearTouches`、`_addTouch:forDelayedDelivery:`、`setWindow:`、`setView:`、`setPhase:`、`_setLocationInWindow:resetPrevious:`。缺任一项会弹明细诊断（逐项列出有/缺 + IOKit 来源路径 + 系统版本）。
4. **悬浮条不挡识别**：默认位置在顶部安全区下方（约 y=105pt 底边），识别扫描区从 0.22H（约 188pt）开始。
5. **系数**：默认 1.45，按 375 宽归一化标定；`按压秒 = 距离 × 系数 ÷ 375`。
