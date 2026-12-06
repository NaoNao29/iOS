# DouyinHelper v1.66 CHECK

- 日期：2026-12-06 22:23 CST（用户 22:23 亲口确认“继续做 v1.66”后执行；上一轮 agent 被系统执行风险检查拦下，只做了只读核对）
- 来源：用户自己写的 patch `~/workspace/user/files/0001-DouyinHelper-v1.66-card-panel-blur-liquid-glass-them.patch` + 已打好补丁的 `~/workspace/user/files/Tweak-829b40c4.xm`
- 版本：`DH_PLUGIN_VERSION @"1.66"`，control 1.66.0

## 核对

- patch 在本地 v1.65 上 `git apply --check` 通过，apply 后版本行 1.66，17,414 行。
- **apply 结果与上传的 Tweak-829b40c4.xm 逐字节一致（diff 0 行，cmp IDENTICAL）**——这次没有像 v1.64 那样的额外代码；上传文件 = patch 结果。
- `verify/v166_glass.py`（394 行）从 patch 还原入库。脚本能跑（输出 ok），但**只覆盖 patch 的一部分**：16 个 rep，只做玻璃面板/主题/淡入淡出/强调色那块；与 patch 结果差 261 行（218 个新增行缺失）：版本行 1.65→1.66、评论黑块首次打开修复（dhCoverRestoring、DHCommentCoverGateOpen、DHNoteCommentOpenIntent）、三横线按钮 hook（DHApplyHomeLeftSide、DHHomeLeftSideRefresh、DouyinHelperHomeLeftSideMode）、无死区（DHHandleGestureAtPoint）、卡片 cell（DHCardCell、DHPanelCardBackgroundView、dhCards）等都不在脚本里。**以 Tweak.xm 为准，脚本原样保留**（v1.60/v1.62/v1.63/v1.64 同款问题；脚本名 v166_glass.py，本身只做玻璃那块）。
- 二进制核验（v1.34 签名教训）：`AWELeftSideBarEntranceView` 在 AwemeCore 里存在（54 个实例方法 + 1 个类方法）。hook 只用了 4 个继承自 UIView 的标准方法，无抖音特有签名可核：layoutSubviews、didMoveToWindow、setAlpha:、setFrame:；类本身另有一处 NSClassFromString 查找。逻辑是按 `DouyinHelperHomeLeftSideMode` 三态（显示/隐藏/移除）调 alpha、交互和宽度，带 setAlpha: 防抖回写 guard。
- 玻璃/液态玻璃/淡入淡出动画是纯 UIKit，无新增抖音类 hook。
- `perl logos.pl Tweak.xm` exit 0（输出 17,442 行）。
- `@"1.65"` 残留 0 处。
- 括号：{} 2652=2652、[] 4439=4439、() 11126/11127——±1 与 v1.65 基线（10836/10837）一致，是基线原有。
- 新符号在位：DHIconTintColor 10、DHPanelStyle 8、DHLiquidGlassEffect 3（定义+2 调用）、DHPanelCardBackgroundView 2（定义+1 调用）、dhCards 9、DHApplyHomeLeftSide 4、DHHomeLeftSideRefresh 3、DHLeftSideIsHome 4、DHDisplayModeForKey 19、DHCommentCoverGateOpen 3、DHNoteCommentOpenIntent 3、dhCoverRestoring 4、DHSettingsMainSubtitle 3（定义+2 调用）。DHCardCell 是 cell 复用标识字符串，不是函数。
- v1.65 保留项在位：DHBlockUpgradeAlertEnabled 7、DHTreeHasUpgradeText 6、DHGlassBackgroundView 3、DHTwoFingerPress 7、DHBarKindOfRow 4、DHDSpeed 2、TIMXMarkReadSendToServerManager 4、setDataSource: 4、DHPrefObject 44、DHPrefBool 47。%hook 总数 87。

## v1.66 内容（用户 patch，按她的来）

1. 卡片面板 + 模糊/液态玻璃主题：玻璃面板内每页全透明、只留一个背景；主题颜色（item 6）：图标、开关、面板卡片统一强调色 DHIconTintColor()；面板样式 DouyinHelperPanelStyle：0 毛玻璃（DYYY dark blur），1 液态玻璃（iOS 26+ UIGlassEffect 运行时查找，旧 iOS 用 thin material）。
2. 淡入淡出导航过渡（item 7）：玻璃面板自己的 push/pop 动画。
3. 子页标题：DHSettingsMainSubtitle，各子页副标题。
4. 倍速/四区无死区：DHNoteCommentOpenIntent / DHHandleGestureAtPoint 相关。
5. 评论黑块首次打开闪现修复：dhCoverRestoring（setHidden: guard 绕过恢复）、DHCommentCoverGateOpen（评论容器一上屏就开门，不等 viewWillAppear）。
6. 首页左上角三横线按钮（AWELeftSideBarEntranceView）：显示 / 隐藏 / 移除 三态（item 4），key DouyinHelperHomeLeftSideMode。
7. 强调色（accent colour）：dhPickAccent。

## 其余保持 v1.65 原样

v1.64 升级弹窗屏蔽（tag 282）、抖音主题、设置入口卡片、插件页抖音灰/卡片色、发布信息、timestampLabel hook、字体滑块；v1.63 排序圆盘、四大类设置页、双指长按、偏好缓存；v1.62 两个条开关、元素分类清除；v1.59 DPlayer 倍速；setDataSource 过滤；排序；分享建群移除；手势；TIMX 已读拦法；表情包 GIF；黑块；分页·评价；直播抬升；全屏；胶囊代码未动。已删的蓝字/小丑/发布样式未加回。

## 备份

- Tweak.xm.v165.bak、control.v165.bak（本地 ~/workspace/douyin-helper/）

## 推送与构建

- （待填：commit、运行号、artifact、大小）
