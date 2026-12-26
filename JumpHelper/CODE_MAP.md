# JumpHelper CODE_MAP

微信「跳一跳」自动跳跃插件 1.2.0（双参数 K+M 在线自校准、双指双击面板、诊断 CSV）。不 Hook 微信类：截屏识别棋子/目标方块，进程内合成长按。lcsign 注入砸壳微信 IPA。

| 功能 | 文件 |
|---|---|
| 入口 constructor、悬浮条、自动循环、截图、调试图 | src/JumpHelper.m |
| 画面识别（模板找棋子+行背景扫描+顶面泛洪） | src/JumpDetect.c / .h |
| 内嵌棋子模板 | src/JumpTemplate.h |
| 长按注入（私有 UITouch/UIEvent + IOHID） | src/JHTouch.m / .h |
| 构建（xcrun clang，无 Theos） | build.sh → build/libJumpHelper.dylib |
| 离线识别测试 | tools/run_tests.cjs（需 testdata，未入库） |
| 使用/注入说明 | README.md、lcsign/README.md、VERIFICATION.md、RECORD.md |

构建：.github/workflows/build-jumphelper.yml，产物 artifact JumpHelper-dylib。
