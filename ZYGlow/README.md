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

### v25
- **底栏改为系统原生 UITabBar**：v23/v24 的自绘悬浮玻璃胶囊全部删除。新开关「界面 → 原生玻璃底栏」（`zvip_nativebar`，默认关）：打开后藏起 `_footerView` / `_footerBgView` / `ZYTabBar`，在底部放一条系统 `UITabBar`（iOS 26 未开兼容模式时由系统画液态玻璃），只放可见 tab（系统均分），点选调宿主真实的 `clickHomeButton:` / `clickDiscoveryButton:` / `clickMessageButton:` / `clickProfileButton:`，选中态跟随 `selectedIndex`；⊕ 变成右侧独立圆形玻璃按钮（有 `+[UIButtonConfiguration glassButtonConfiguration]` 就用它，否则玻璃视图背景），点按触发原 `_publisherButton` 的 target-action。五个隐藏开关保留，仅在此模式生效。关闭时不碰任何东西（从开切到关只恢复我们改过的视图）。
  - 由 UITabBarController 管理的 tabBar 不能直接改 items、也没有公开的单项隐藏，所以用的是独立 UITabBar 而不是给 ZYTabBar 填 items。
- **面板**：删除「系统液态玻璃」（`zvip_forceglass`）及启动时改信息字典的代码；改为只读状态行「兼容模式：开/关」（读 .app 里的 Info.plist）。兼容模式开 = 玻璃会变成模糊，需在重签前删掉 Info.plist 的 `UIDesignRequiresCompatibility`。
- **涂鸦**：每一笔一条 `UIBezierPath`（二次贝塞尔中点平滑，圆头圆角），合并触摸密集采样（≈0.5pt）；实时预览与原图导出共用同一份路径代码。

### v24
- **真液态玻璃**：v23 给 `UIGlassEffect` 视图设了 `clipsToBounds=YES`，会让玻璃退化成普通模糊。现在玻璃视图不裁剪，圆角走 iOS 26 `setCornerConfiguration:`（运行时探测 `UICornerConfiguration` / `UICornerRadius` 的选择器及参数类型），探测不到退回 `_setContinuousCornerRadius:` / `layer.cornerRadius`（仍不裁剪）；只有 `UIBlurEffect` 回退时才裁剪。设置面板、双指菜单、编辑器工具条、悬浮底栏、提示统一走它；面板分组行改为半透明。
  - **注意**：最右 7.5.11 的 Info.plist 带 `UIDesignRequiresCompatibility = YES`（SDK 26.2 构建），系统会以旧设计运行整个 App，原生玻璃很可能只画成模糊。两种解法：① 重签前把 IPA 里 `Info.plist` 的这个键删掉或改成 NO（最稳）；② 面板「界面 → 系统液态玻璃（重启生效）」，启动时在 UIApplicationMain 前把信息字典里的值改成 NO（会改变全 App 系统控件外观，默认关）。
- **悬浮底栏白条**：胶囊下方露出的是系统 `ZYTabBar`（不透明白底）和 footer 背景。悬浮时 tabBar 改透明 + translucent（子页面铺到屏幕底，底部安全区仍是 tabBar 高度，列表末行不被挡），footer / `_footerBgView` 的背景色与 layer.contents 清空；子页面仍短于屏幕时兜底拉长。关闭悬浮全部还原。
- **双指长按视频**：v23 在帖子流里命中的是视频封面 `ZYPostlistMediaItemView`（UIImageView 子类），所以存成了封面图。现在先认视频格子（`imageModel` 为 `ZYPostImageModel` 且 `isVideo`），地址取自 `ZYPostListMediaWallView.layout.videoInfos[imageId]`（键优先 `urlext` → `url` → `urlsrc` → `url_high` → `urlwm`），其次 `cell.sectionBean.beanObject.videos`，最后交给 App 的 `-[ZYMedia initWithMediaImageModel:andVideosDic:post:]`。命中视频但拿不到地址时不出「保存」，只提示并记 `zy 2f video nourl`；下载结果是图片/文本 MIME 也拒存。
- **编辑器**：选中色环改为独立圆环（正方形帧 + 半径一半，不再在 transform 下设 frame → 正圆）；涂鸦 Catmull-Rom 平滑 + 抽稀 + 圆头圆角；新增 **文本**（点按添加、点按编辑/删除、拖动、颜色、大小）与 **裁剪**（自由 / 原始 / 1:1 / 4:3 / 16:9，再点比例可翻转横竖，拖角 / 边 / 整体，应用后进撤销栈）；打码去掉毛玻璃，只留马赛克、模糊，默认粗细 26（≈30%）、强度 0.05（≈5%，按截图量取）；复制 / 保存移到底部动作条（顶栏只剩取消），完成后玻璃提示（SF 符号 + 主色文字）并自动关闭编辑器。撤销改为快照式。
- **tab 标题乱码**：`%s` 拼 UTF-8 C 字符串被按 MacRoman 解码（「ÈúÄÄè≥」），改用 NSString 字面量：最右 / 右友 / 发布 / 消息 / 我的。
- 提示（toast）重做：玻璃胶囊 + 半透明可读底色，按窗口明暗配色，宽度随文字。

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
`zvip_enabled` `zvip_hidepromo` `zvip_verbose` `zvip_diag` `zvip_mediamenu` `zvip_nativebar`（v25；`zvip_floatbar` / `zvip_forceglass` 已废弃不再读取）`zvip_tabhide_0..4`（0 最右 / 1 右友 / 2 ⊕发布 / 3 消息 / 4 我的，仅原生底栏下生效）

### 诊断行（诊断模式下写入 Documents/ZYGlow/ZVip_log.txt）
- `zy v25 boot hooks=… nativebar=… tabhide=… mediamenu=… glass=native|blur`
- `zy compat UIDesignRequiresCompatibility=<1|0|-1> → legacy design (glass→blur)|new design`（启动一次）
- `zy nativebar install items=N frame=… sb=… plus=0|1 zyTabBar=… vcs=… sel=… compat=…`（只记一次）/ `zy nativebar plus created mode=config|effect UIGlassEffect=… size=…`（只记一次）/ `zy nativebar restored stock` / `zy nativebar selected tab hidden → slot N` / `zy nativebar miss <sel>`
- `zy glass cls=<effect> view=<cls> corner=<cfg.xxx|_setContinuousCornerRadius|layer.noclip|blur.clip> compat=YES|NO|unset ios=… tree=<子视图类> ccsel=<UICornerConfiguration 类方法>`（只记一次）
- `zy 2f video url via=<路径> scheme=… ext=… host=…`（每条路径一次）/ `zy 2f video nourl cls=<父链>` / `zy video download notvideo mime=…`
- `zy editor crop applied=0|1 rect=x,y,WxH`
- `zy 2f hit=image|video|panel cls=…`
- `zy editor copy result=ok|fail size=WxH ops=N` / `zy editor save result=ok|fail …` / `zy menu save result=…` / `zy video save result=…`
