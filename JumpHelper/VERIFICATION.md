# VERIFICATION — JumpHelper 1.0.0

本文件记录哪些步骤已真实运行、哪些尚未运行。未运行的项以 **NOT RUN** 标注并给出下一条可复现命令。

## 已在当前环境真实运行

| 项 | 命令 | 结果 |
|---|---|---|
| JS 工具语法 | `node -e` 逐个 `new vm.Script(...)` 读取 `tools/{detect_test,png,gen_template,run_tests}.cjs` | 4 个全部 OK |
| 模板块生成 | `cd tools && node gen_template.cjs ../../../_assets/template.jpg ../src/JumpTemplate.h` | `wrote ../src/JumpTemplate.h (6075 bytes)`，实际文件 22096 字节（含 C 数组文本） |
| 识别回归（真实截图 375×812） | `node tools/run_tests.cjs` | PASS：棋子 (239.5,450.0)，目标 (148.0,385.0)，距离 112.2 |
| 识别回归（真实截图 1320×2858） | 同上 | PASS：同上，缩放不影响结果 |
| 识别回归（合成截图 375×812） | 同上 | PASS：棋子 (163.5,505.0)，目标 (285.0,260.0)，距离 273.5 |
| 识别回归（合成截图 1320×2858） | 同上 | PASS：同上 |
| 负例（空白截图） | 同上 | PASS：返回识别失败 |
| 棋子兜底（强制深色块） | `node tools/detect_test.cjs ../../_assets/real_375x812.png --force-blob` | 棋子 (239.5,448.0)，目标 (148.0,385.0)，距离 111.1，与模板结果一致 |
| `build.sh` 语法 | `sh -n build.sh` | OK |
| C 源括号配平 | `node -e` 统计 `{}` | `JumpDetect.c` / `JumpHelper.m` / `JHTouch.m` 均为 0 差值 |

## NOT RUN（本会话受限，需在 Mac + Xcode 命令行工具上执行）

| 项 | 原因 | 下一条可复现命令 |
|---|---|---|
| 编译 `libJumpHelper.dylib` | 当前 iOS 沙箱没有 clang / iPhoneOS SDK / Theos | `cd JumpHelper-1.0.0 && sh build.sh`（期望输出 `[ok] build/libJumpHelper.dylib`） |
| 编译期警告检查 | 同上 | `xcrun --sdk iphoneos clang -fsyntax-only -arch arm64 -miphoneos-version-min=14.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -fobjc-arc -Isrc src/JumpDetect.c src/JHTouch.m src/JumpHelper.m` |
| lcsign 注入微信 8.0.81 IPA | 当前环境无 lcsign、无砸壳微信 IPA | 见 `lcsign/README.md` 第 2 步 |
| 真机启动悬浮条 | 需要注入并安装后的微信 | 安装后打开微信，底部应出现 `[自动跳] [−] [1.45] [+]` |
| 真机调试存图 | 需要注入并安装后的微信 | 进入跳一跳静止画面，长按系数数字 0.5 秒，到相册「最近项目」看 `JumpHelper_debug.png` |
| 真机自动跳 + 校准系数 | 同上 | 点「自动跳」试 2~3 跳，按落点远近点 `+` / `−` 每次 0.05 调系数 |
| 触摸注入接口可用性 | 需要真机 | 点「自动跳」若不报「触摸注入不可用」即通过；报错则记录 iOS 版本与报错文案 |

## 已知需要真机确认的假设

1. 微信主窗口是普通层级窗口（`windowLevel < UIWindowLevelAlert - 1`），`activeGameWindow` 取面积最大者。
2. 跳一跳对「在起跳点坐标处按住」响应跳跃（等价于屏幕任意位置按住），按压时间即跳跃距离。
3. iOS 18 / iPhone 18 Pro Max 上 `UITouch` 私有方法集合与 KIF/FTFakeTouch 相同；`JHTouch.isAvailable` 会在开始前逐项 `respondsToSelector:` 检查，缺哪项就拒绝开始，不会盲点。
4. 连续跳跃间隔 `pressure + 2.05s` 足够落稳并吃到特殊方块加分（≥2s 停留）。
5. 默认系数 1.45 是按 375 宽归一化标定的起点值；不同 iOS 版本/机型可能需要 `±0.05` 微调（悬浮条上可直接调并持久化）。