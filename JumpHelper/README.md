# JumpHelper 1.1.0 — 微信「跳一跳」iOS 自动跳跃插件（lcsign 注入版）

适用：**微信 8.0.81 / iPhone 18 Pro Max（arm64，iOS 14+）/ 用 lcsign 把 dylib 注入砸壳后的微信 IPA 再签名安装**。

不 Hook 微信的任何类和方法，不依赖微信版本号：只做「截屏 → 识别棋子和目标方块 → 合成一次长按」。所以微信小版本更新不影响使用。

---

## 1. 目录

```
JumpHelper-1.1.0/
├── build.sh                 # macOS 一键构建 libJumpHelper.dylib（xcrun clang）
├── Makefile                 # 可选：Theos 构建
├── README.md                # 本文件
├── VERIFICATION.md          # 已验证 / 未运行项
├── RECORD.md                # MODIFIED / DIFF / VERIFICATION / ROLLBACK
├── lcsign/README.md         # lcsign 注入 8.0.81 详细步骤
├── src/
│   ├── JumpHelper.m         # 入口、悬浮控制条、自动循环、截图、调试图
│   ├── JumpDetect.h/.c      # 纯 C 画面识别（模板找棋子 + 行背景扫描 + 顶面泛洪）
│   ├── JumpTemplate.h       # 内嵌 27×75 棋子模板（RGB，自动生成）
│   └── JHTouch.h/.m         # 进程内长按注入（私有 UITouch/UIEvent + IOHID）
├── testdata/                # 离线测试截图（真实 2 张 + 合成 2 张 + 空白负例）
│   ├── real_375x812.png / real_1320x2858.png
│   ├── synth_375x812.png / synth_1320x2858.png
│   └── blank_375x812.png
└── tools/
    ├── detect_test.cjs      # 离线识别测试（与 C 同算法的 JS 版）
    ├── run_tests.cjs        # 回归测试（5 例：4 正 1 负）
    ├── c_harness.cjs        # 把 JumpDetect.c 编成本机小程序与 JS 结果对比（无编译器则 SKIP）
    ├── png.cjs              # 无依赖 PNG 读写（Node 内置 zlib）
    ├── pack.cjs             # 纯 Node 打 tar.gz 源码包
    └── gen_template.cjs     # 重新生成 JumpTemplate.h（需 npm i jpeg-js，已放在 tools/node_modules）
```

## 2. 原理

1. **截屏**：`UIWindow drawViewHierarchyInRect:afterScreenUpdates:YES` 截微信主窗口（失败时回退私有 `UIGetScreenImage`）。
2. **棋子**：把截图双线性缩放到 375 宽，用内嵌模板做掩码 SAD 匹配（只比棋子深色像素，抗背景变化）；匹配分差超过 62 时改用「深蓝紫色、窄高、连通域」兜底。
3. **目标方块**：从画面上 24% 向下逐行扫描，取每行背景中位数；找到第一个明显异于背景的横向连续段（下一方块顶面的上沿），再从里面做同色泛洪，得到整个顶面（菱形/椭圆都适用）的包围盒，**包围盒中心即得分中心**（比只用上沿顶点准）。
4. **按压**：`按压秒数 = 距离(375宽归一化像素) × 系数 ÷ 375`，默认系数 **1.45**。用进程内合成的 `UITouch`/`UIEvent` 在棋子脚下长按 → 松手 → 等落稳 → 下一跳。

所有坐标都归一化到 375 宽，所以对不同分辨率/尺寸自动适配；系数可现场 ±0.05 微调并持久化。

## 3. 构建

需要一台装有 Xcode 命令行工具的 Mac（`xcrun --sdk iphoneos --show-sdk-path` 能出路径即可）：

```bash
cd JumpHelper-1.1.0
bash build.sh
# 产物：build/libJumpHelper.dylib（arm64，install name = @executable_path/Frameworks/libJumpHelper.dylib）
```

或已装 Theos 时：

```bash
make            # 产物在 .theos/obj/libJumpHelper.dylib
```

> 这个包里**没有预编译 dylib**：本会话所在的 iOS 沙箱没有 clang/iPhoneOS SDK，无法在这里编译。在 Mac 上跑一遍 `bash build.sh` 即可，约 2 秒。

## 4. lcsign 注入

1. 准备**已砸壳**的微信 8.0.81 IPA（未砸壳的 App Store IPA 不能直接注入）。
2. lcsign 导入 IPA → 选择「注入 dylib / 添加动态库」→ 选 `build/libJumpHelper.dylib`。
   install name 是 `@executable_path/Frameworks/libJumpHelper.dylib`；如果 lcsign 让你选放入路径，放 `Payload/WeChat.app/Frameworks/`（或直接让它自动处理）。
3. 用你自己的证书签名并安装。
4. 打开微信（首次打开会自动弹一次相册权限请求——那是微信自身保存图片的权限，调试存图会用到；拒绝也能正常自动跳）。

不需要额外 entitlements，不需要越狱，不需要 libsubstrate。

## 5. 使用

1. 微信 → 发现 → 游戏 → 跳一跳，进入游戏界面（棋子站好、画面静止）。
2. 屏幕**顶部安全区下方**会出现悬浮条：`[自动跳] [−] [1.45] [+]`。按住条上空白处可拖动，位置会记住。
   放在顶部是为了不压住识别扫描区（0.22H~0.62H），也不挡微信底部 tab。
   除悬浮条本身之外，微信其余地方照常点得动（v1.1 已修）。
3. 点 **自动跳**：按钮变红「停止」，开始识别并连跳；每跳约 2.1 ~ 4.7 秒（按住时间 + 2.05 秒落稳等待，落稳等待 ≥2 秒能让特殊方块加分）。
4. 再点 **停止** 随时结束。切出微信、离开跳一跳、连续 4 次识别失败会自动停止。
5. **校准系数**（第一次用建议先试 2~3 跳）：
   - 落点**偏近**（差一点才到）→ 点 `+` 把系数调大 0.05，再试；
   - 落点**偏远**（冲过头）→ 点 `−` 调小 0.05，再试。
   - 默认 1.45；常见范围 1.25 ~ 1.75。调好后自动保存，下次还在。
6. **调试存图**：不在自动跳时，**长按中间的系数数字（如 1.45）** → 当前画面加上棋子红框/起跳点、目标蓝框/绿十字、黄连线，存到相册「最近项目」（同时写一份到微信沙盒 `Documents/JumpHelper_debug.png`），并弹出识别出的坐标、距离和建议按压时间。
7. 连续识别失败时也会自动存一张原始调试图到 Documents（不打扰）。

### 首次自检清单

- 进游戏后先别点自动跳：长按系数 → 相册看调试图。
  - 红框应框住紫色小人，红叉在脚底；绿叉应落在目标方块顶面中心；黄线连接两者。
  - 若红框跑到别处/找不到：确认是跳一跳静止画面、悬浮条没被拖到画面中部，再试。仍不对就把这张调试图拿给开发者看。
- 再点自动跳试 2~3 跳，按第 5 步调系数。

## 6. 已知边界

- 只支持竖屏全屏的微信界面；分屏/横屏/浮窗不保证。
- 悬浮条请留在顶部或边缘；拖到 0.22H~0.62H 的识别扫描区会遮挡识别。
- 自动跳依赖进程内私有 `UITouch/UIEvent` 接口（setWindow:、_setLocationInWindow:resetPrevious:、_setHidEvent: 等）和 IOKit 的 `IOHIDEvent*` 符号；必需集（_touchesEvent / _clearTouches / _addTouch:forDelayedDelivery: / setWindow: / setView: / setPhase: / _setLocationInWindow:resetPrevious:）缺失时，点「自动跳」会弹明细诊断；可选接口与 IOKit 符号都有多路径降级。
- 识别算法基于经典跳一跳画面（浅色渐变背景 + 3D 方块 + 深蓝紫棋子），也兼容圆柱/圆形顶面方块（取的是顶面颜色区域中心）。若某个新皮肤/新玩法导致识别失败，长按系数存图即可定位。
- 自动跳只是替你完成「按住屏幕」这一下，分数、排行榜、特殊方块加分逻辑仍由微信端决定。
