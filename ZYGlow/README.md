# 最右 VIP 解锁 Tweak — lcsign 注入与签名流程

## 0. 前置条件
- iPhone（本例 iPhone18 Pro Max / iOS 27.0.1）
- 已安装 **lcsign**（或 lcsign 的 IPA 注入 + 自签工具链）
- iSH / 越狱环境或 macOS 上的 Theos（交叉编译 arm64e）
- 解密后的 `Zuiyou.ipa`（App Store 原包内 `Zuiyou` Mach-O 为加密的，需先 dumpdecrypted / frida-ipa-dump 解密）

## 1. 编译 dylib
```sh
export THEOS=~/theos
cd /var/minis/workspace/zuiyou_vip
make package            # 产出 .deb 与 .
# 或只编译 dylib：
make
# 结果：./.theos/obj/debug/arm64e/ZuiyouVip.dylib
```

## 2. 准备注入包
1. 解压 IPA：`unzip Zuiyou.ipa -d payload` → `payload/Payload/Zuiyou.app/`
2. 拷贝 dylib 进主包：
   `cp ZuiyouVip.dylib payload/Payload/Zuiyou.app/ZuiyouVip.dylib`
3. 用 lcsign 注入（把 LC_LOAD_DYLIB 写进主二进制并完成签名）：
   ```sh
   lcsign --inject ZuiyouVip.dylib --ipa Zuiyou.ipa --bundleid com.zuiyou.app --output ZuiyouVip.ipa
   ```
   > 不同 lcsign 版本参数名可能为 `--dylib` / `-i` / `--sign`，请先 `lcsign -h` 确认。

## 3. 签名并安装
```sh
lcsign --sign ZuiyouVip.ipa --p12 my.p12 --mobileprovision my.mobileprovision --output ZuiyouVip-signed.ipa
# 或走 lcsign 的一步式：lcsign --all ...
```
用 AltStore / TrollStore / 自签工具安装到设备。

## 4. 验证
- 启动 App 后看 Console 日志：`log stream --predicate 'process == "Zuiyou"' | grep ZVIP`
- 应看到 `[ZVIP] scan done: +N hooks` 与 `json fix isVip -> 1`
- 打开「最右会员」页：应显示已开通 / 无广告 / 会员皮肤可用
- 若某项未生效：
  1. 打开 verbose 日志确认对应类是否被扫到（可能类名不含 vip/member 关键字）
  2. 用 `dump` 或 ida/frida 找到真实字段，补进 `zvip_vip_keys()` 或精准 `%hook`
  3. 也可能是服务端强校验（接口签名 / 时间戳校验），需自行抓包对比响应

## 5. 开关配置（NSUserDefaults）
```sh
defaults write com.zuiyou.app zvip_enabled -bool YES
defaults write com.zuiyou.app zvip_verbose -bool YES
```

## 6. 更新记录

### v23
- **双指长按（统一入口，三指已移除）**：按住约 0.55 秒、两指不移动（>12pt 视为捏合/滑动而取消）。
  - 命中图片/视频 → 从触点长出的液态玻璃菜单。图片：保存到相册 / 复制图片 / 编辑图片 / 分享；视频：保存视频 / 复制链接 / 分享（m3u8 不提供保存）。
  - 其它位置 → 设置面板。
  - 识别顺序：ZYVideoPlayerView（asset.URL）→ ZYMediaGalleryContentView/VideoView（mediaGalleryItem.videoURL，备选 media.videoDownloadUrl 等）→ ZYMediaGalleryContentImageView / ZYMediaGalleryImageView（image）→ 任意 AVPlayerLayer（player.currentItem.asset.URL）→ 大图 UIImageView（像素短边 ≥120，屏上 ≥90pt）。
- **设置面板重做**：液态玻璃卡片，分组「会员 / 界面 / 手势与编辑 / 诊断」，每项一个开关，全部持久化并在启动时读取（修复 v22 底栏开关重启丢失）。
- **图片编辑器重写**：顶栏 取消 / 复制 / 保存；底部玻璃工具条 涂鸦 / 形状（矩形 圆形 箭头 直线）/ 打码（马赛克 毛玻璃 模糊，CoreImage + 笔刷蒙版）；撤销 / 重做完整栈；预设色 + 系统取色器；坐标按 aspect-fit 图片区域换算；复制、保存均输出原图分辨率。
- **底栏**：旧「悬浮底栏 / 隐藏＋」删除重做。可见底栏是 `ZYTabBarController._footerView`（五个按钮各占 1/5 宽）。
  - 悬浮底栏（默认关）：footer 变为悬浮玻璃胶囊，选中 tab 下有滑动的玻璃气泡。
  - 五个 tab 各自隐藏（默认都不隐藏）：剩余 tab 均分；至少保留一个页面 tab；当前选中 tab 被隐藏时自动切到第一个可见 tab。
- 玻璃效果：运行时有 `UIGlassEffect` 用原生液态玻璃，否则退回 `UIBlurEffect`。

### 偏好键（NSUserDefaults）
`zvip_enabled` `zvip_hidepromo` `zvip_verbose` `zvip_diag` `zvip_mediamenu` `zvip_floatbar` `zvip_tabhide_0..4`（0 最右 / 1 右友 / 2 ⊕发布 / 3 消息 / 4 我的）

### 诊断行（诊断模式下写入 Documents/ZYGlow/ZVip_log.txt）
- `zy v23 boot hooks=… floatbar=… tabhide=… mediamenu=… glass=native|blur`
- `zy tabbar dump cls=ZYTabBarController footer=… frame=… tabBar=… vcs=… sel=… items=<cls:x,y,w,h>…`（只记一次）
- `zy 2f hit=image|video|panel cls=…`
- `zy editor copy result=ok|fail size=WxH ops=N` / `zy editor save result=ok|fail …` / `zy menu save result=…` / `zy video save result=…`
