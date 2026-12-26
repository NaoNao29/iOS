# RECORD — JumpHelper 1.0.0 交付四件套

## MODIFIED（本包内全部文件，均为新建）

| 文件 | 说明 | 字节 | SHA-256 前 16 位 |
|---|---|---|---|
| `src/JumpDetect.c` | 纯 C 识别：缩放→模板找棋子→行背景扫上沿→顶面泛洪 | 16658 | `0cbd6d60e75771a9` |
| `src/JumpDetect.h` | 识别接口 + `JHDetectResult` 结构 | 1590 | `4080e1289318b10d` |
| `src/JumpTemplate.h` | 内嵌 27×75 棋子模板 RGB（`tools/gen_template.cjs` 生成） | 22096 | `7b213181804d32f4` |
| `src/JHTouch.h` | 触摸注入接口 | 585 | `8a55fe822d09605a` |
| `src/JHTouch.m` | 私有 `UITouch/UIEvent` + IOKit `IOHIDEvent*` 长按注入 | 9041 | `480489b407f49b7d` |
| `src/JumpHelper.m` | 悬浮条、截图、调试存图、自动跳循环、入口 constructor | 25149 | `30c9f81c80882b99` |
| `build.sh` | macOS 一键编译 `libJumpHelper.dylib` | 975 | `906762287e3d80be` |
| `Makefile` | Theos 可选构建 | 486 | `d89bf77cd8a6c711` |
| `tools/detect_test.cjs` | 离线识别测试（与 C 同算法 JS 版） | 12732 | `f16a7897e8d6fb8f` |
| `tools/png.cjs` | 无依赖 PNG 编解码 | 3418 | `862441757362b758` |
| `tools/gen_template.cjs` | 重新生成模板头（需 jpeg-js） | 1339 | `b343ad94a3338783` |
| `tools/run_tests.cjs` | 回归测试脚本 | 2208 | `2867488c0be6153b` |
| `tools/c_harness.cjs` | 把 `JumpDetect.c` 编成本机小程序与 JS 结果对比（无编译器/无 child_process 时 SKIP） | 4448 | `67a26312c493bb67` |
| `tools/pack.cjs` | 纯 Node 打 tar.gz 源码包 | — | — |
| `README.md` | 总说明与使用手册 | — | — |
| `VERIFICATION.md` | 已运行/未运行清单 | — | — |
| `lcsign/README.md` | lcsign 注入 8.0.81 步骤与排查 | — | — |

`testdata/` 为离线测试用截图（真实/合成各 2 张 + 空白负例）；`tools/node_modules/jpeg-js` 仅为重新生成模板用，运行插件不需要。

未修改宿主环境任何已存在文件，未写入 `/workspace/DSH-Go` 以外的持久目录。

## DIFF

本包为新建项目，无上游文件被改，因此没有 unified diff。若要回看每个文件的改动，直接看上面 MODIFIED 表；关键设计点：

- 识别坐标全部归一化到 **375 宽**：`distance` 与屏幕分辨率无关，按压秒 = `distance × 系数 / 375`。
- 棋子走 **模板掩码 SAD 匹配**（只比 1375 个深色像素），失败才退回深蓝紫色连通域兜底。
- 目标走 **行背景中位数 + 顶面同色泛洪**，泛洪得到的是顶面菱形/椭圆包围盒的真实中心，不是只看上沿顶点。
- 不 Hook 微信任何类/方法：不依赖 8.0.81 的内部类名，后续小版本升级照样工作。
- 触摸注入前逐项 `respondsToSelector:` 检查私有接口，缺接口时弹窗拒绝而不是盲点。

## VERIFICATION

已在当前环境真实运行（详见 `VERIFICATION.md`）：

- JS 工具语法检查：4 个文件全部通过。
- 模板生成：`JumpTemplate.h` 已生成（6075 字节数组）。
- 识别回归 5 例：真实 375×812、真实 1320×2858、合成 375×812、合成 1320×2858、空白负例 **全部 PASS**。
- 棋子兜底路径（强制 blob）：结果与模板路径一致（距离 111.1 vs 112.2）。
- `sh -n build.sh` 通过；三个 C/ObjC 源括号配平为 0。

NOT RUN（需 Mac + Xcode 命令行工具）：

- `sh build.sh` 编译 dylib。
- lcsign 注入、安装、真机悬浮条 / 调试存图 / 自动跳 / 系数校准。
- 下一条可复现命令：`cd DSH-Go/JumpHelper-1.0.0 && sh build.sh`

## ROLLBACK

1. **插件层**：点悬浮条「停止」或退出跳一跳；长按电源键结束微信即可停掉所有长按循环。
2. **持久化数据**：`NSUserDefaults` 键 `DSHJumpHelper.coeff` / `centerX` / `centerY`（存于微信沙盒）——卸载重装微信或删除这三个键即恢复默认。
3. **文件层**：本包是独立目录，整目录删除即可：
   ```sh
   rm -rf DSH-Go/JumpHelper-1.0.0
   ```
4. **签名后安装层**：用注入前的原始砸壳 IPA 重新签名安装，或备份的旧 IPA 覆盖安装，即恢复纯净微信。
5. **编译产物**：`rm -rf JumpHelper-1.0.0/build` 删除 dylib 与中间产物。