# lcsign 注入步骤（微信 8.0.81 / iPhone 18 Pro Max）

lcsign 不捆绑在本包里；这里给出按它常规流程操作时每一步该选什么，以及失败的排查命令。

## 0. 前置

- 已**砸壳**的微信 8.0.81 IPA（App Store 原版 IPA 带 FairPlay 加密，无法直接注入重签）。
  - 砸壳来源可以是你自己的设备（如 dumpdecrypted / frida-ios-dump / TrollStore 砸壳工具）。
  - 文件确认：`unzip -l WeChat-8.0.81.ipa | grep -E 'Payload/WeChat.app/(WeChat|Info.plist)'`
- 已用 `sh build.sh` 编译出的 `build/libJumpHelper.dylib`（arm64）。
- 你自己的签名证书与描述文件（个人开发者、企业证书或自签描述文件）。

## 1. 在 lcsign 里导入 IPA

打开 lcsign → 导入 IPA → 选 `WeChat-8.0.81.ipa`。等它解包完成（工作区里会生成 `Payload/WeChat.app/`）。

## 2. 注入 dylib

lcsign 里点「注入 dylib / 添加动态库」→ 选 `build/libJumpHelper.dylib`。

- 目标路径必须是 `Payload/WeChat.app/Frameworks/libJumpHelper.dylib`
  （dylib 的 install name 是 `@executable_path/Frameworks/libJumpHelper.dylib`）。
- 如果 lcsign 会自动改主二进制 LC_LOAD_DYLIB，直接确认即可；若要求手工填路径，就填上面这一行。
- 注入后检查主可执行文件里已写入这个依赖（手工检查命令，在 Mac 上执行）：
  ```sh
  otool -L Payload/WeChat.app/WeChat | grep JumpHelper
  # 期望：@executable_path/Frameworks/libJumpHelper.dylib (compatibility version 0.0.0, current version 0.0.0)
  ```
- 如果 lcsign 对 arm64e 主程序要求 `arm64e` 的 dylib：`build.sh` 目前只出 `arm64`；微信 8.0.81 主程序为 `arm64`（含 arm64e 兼容）时 `arm64` 可直接加载。若报架构不匹配，在 `build.sh` 的 `-arch arm64` 后追加 `-arch arm64e` 重新编译。

不需要额外 entitlements。若 lcsign 可选「启用调试 / get-task-allow」，自动跳不需要它。

## 3. 设置 Info.plist（可选，仅调试存图到相册时有用）

微信自带的 `Info.plist` 通常已有 `NSPhotoLibraryAddUsageDescription`（8.x 微信保存图片会用到）。
缺的话在 lcsign 的 Info.plist 编辑里追加两项：

```xml
<key>NSPhotoLibraryAddUsageDescription</key>
<string>保存跳一跳调试截图</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>保存跳一跳调试截图</string>
```

不加也不影响自动跳；长按系数存图会写到微信沙盒 `Documents/JumpHelper_debug.png`，弹窗会说明。

## 4. 签名并安装

lcsign 里选证书和描述文件 → 签名 → 导出 IPA → 用爱思助手 / TrollStore / 自签工具安装。
首次启动微信如提示「未受信任的开发者」，到 设置 → 通用 → VPN与设备管理 里信任证书。

## 5. 启动自检

1. 打开微信 → 进入任意页面。底部应出现半透明悬浮条：`[自动跳] [−] [1.45] [+]`。
2. **看不到悬浮条**的排查：
   - 在 Mac 上 `xcrun --sdk iphoneos nm -gU build/libJumpHelper.dylib | grep JHJumpHelperInit`，确认有导出符号 `JHJumpHelperInit`（是 constructor，加载即执行）。
   - 在 lcsign 里确认 dylib 确实在 `Payload/WeChat.app/Frameworks/` 且 `otool -L Payload/WeChat.app/WeChat` 有它。
   - 用控制台看微信启动日志里是否有 `libJumpHelper` 的加载记录。
3. **点「自动跳」弹「触摸注入不可用」**：说明当前 iOS 改掉了 `UITouch` 某个私有方法或 IOKit 符号；记下报错时的 iOS 版本与 lcsign 日志，用 Xcode 的 `nm` 检查 UIKit 私有符号（如 `_setLocationInWindow:resetPrevious:`）是否存在。

## 6. 首次进游戏

1. 微信 → 发现 → 游戏 → 跳一跳，停在棋子站好的静止画面。
2. 长按系数数字 0.5 秒：应弹「调试截图已保存」并显示棋子/目标坐标、距离、建议按压秒数。
3. 相册「最近项目」里查看 `JumpHelper_debug.png`：红框框住紫色小人、红叉在脚底、蓝框是目标顶面、绿叉在顶面中心、黄线连接两点。
4. 图正确 → 点「自动跳」试 2~3 跳，按落点偏近/偏远用 `+` / `−` 每次 0.05 校准系数。
5. 再点「停止」结束。

## 7. 回滚

- 退出跳一跳即可停止自动跳（或点「停止」）。
- 彻底移除：lcsign 里不注入 dylib 重新签名安装，或用备份的未注入 IPA 重装。
- 本插件持久化数据只有 3 个 NSUserDefaults 键：`DSHJumpHelper.coeff`、`DSHJumpHelper.centerX`、`DSHJumpHelper.centerY`，删 App 即清。