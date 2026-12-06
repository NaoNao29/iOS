# DouyinHelper v1.51 CHECK — 删三批功能 + 全代码优化

基线：v1.49（commit 7fefbc1c，Tweak.xm 17,282 行）。结果：Tweak.xm 15,913 行（-1,369 行，-7.9%）。
control Version: 1.49.0 → 1.51.0；DH_PLUGIN_VERSION @"1.49" → @"1.51"；4 处旧版本字样（主 footer v1.22、About footer v1.22、About 版本行 v1.18、section 10 footer v1.28）→ v1.51。
本地 Logos 预处理 exit 0（输出 15,946 行）。删除后 grep 残留全 0（见下）。

## 1. 删除：相关搜索 / 合集（全部，v1.39–v1.49 的条代码）

删掉的符号/位置（Tweak.xm v1.49 行号）：
- 计数器块 1599–1686：dhRelatedSearch* / dhNormalSearch* / dhCollection* / dhBar* / dhHost* 全部。
- DHColorIsGreyish（9837，条专用；DHGreyColorDesc 保留，排序按钮外观共用）。
- 大段 15385–16310：DHGradientLayerClass、DHBarNodeDesc、DHBarSubtreeProbe、DHBarFullChainProbe、DHBarHideGreyGradients、DHBarClearOneView、DHBarClearSubtree、DHBarBehindSiblingsProbe、DHBarReadyForProbe、DHBarProbeThrottleOK、DHBarFindPlayerWalk、DHBarFrameProbe、DHBarDescendantGreyWalk/Probe、DHBarClearGrey、DHBarGuardGreySet、DHBarMethodExists、DHBarInstallProbeString、DHBarRecordPlayerLayout，以及 %hook AWEFeedBottomBarRelatedSearchTipView / AWEFeedRelatedSearchTipView / AWEFeedBottomBarTipView / AWEPlayInteractionNewRelatedSearchElement / TTPlayerView / TTPlayerView2（探查）。
- 诊断格式块 2449–2469 → 只留“排序按钮外观”一行。
- AWEElementStackView layoutSubviews 里的 v1.48 探查块（9 行）。
- %ctor 里 dhBarInstallProbe = DHBarInstallProbeString(); 一行。
- 设置页里条功能无开关行（常开、无开关），已确认；“底栏”（DHBottomBarHidden，底部 tab 栏隐藏）是另一功能，保留。
- 未动：DHFullscreen.xm 直播抬升、全屏、进度条底边。

残留 grep（Tweak.xm + DHFullscreen.xm）：DHBar / RelatedSearch / BottomBarTip / 合集 = 0。

## 2. 删除：变身小丑（v1.15）

删掉的符号/位置：
- 前置声明 DHClownImage；状态 dhClownOn / dhClownReplaceCount；DHClownEnabled；DHClownImage 实现；DHToggleClown；手势动作 @"clowntoggle"（DHAllActions + 名称字典）；dispatch；switch case 201（并把其后 else if 改成 if）；设置 section 10 row 0，rows 1–7 重编号为 0–6，row 数 8→7，didSelect rows 3→2、5→4；主页面分类副标题里的“· 小丑开/关”；诊断行“变身小丑：关（已替换 0 次）”；%ctor 恢复；UIImageView setImage: 整个 %hook 块（小丑专用）；相关注释。
残留 grep：小丑 / Clown / clown / joker / DHClown / dhClown / clowntoggle / DouyinHelperClownEnabled = 0。

## 3. 删除：截图“评论文字样式”页 9 个功能

- 发布样式：DHPublishStyle、DHPublishStyleDisplayName、dhPickPublishStyle、key DouyinHelperCommentPublishStyle、子页面 §2、主引擎 switch 相关分支。
- 自定义蓝色符号（6 个）：DHBlueSymbolMarkers、DHBlueSymbolEnabled、DHColorizeBlueSymbolsInModel 及其在 DHApplyCommentTextFeaturesForModel 里的调用（展开部分保留）、dhBlueColoredCount、key DouyinHelperBlueSymbol0–5、子页面 §3、switch cases 242–247。
- 操作确认（2 个）：点赞前确认 / 点踩前确认：confirm hooks 整块（14525–14607：三个 Swift 组件 @interface + bypass statics + DHCommentComponentLiked + 三个 %hook）、主引擎 section 1（改为 0 行 + nil header/footer，不重编号引擎 section）、switch cases 202/203、key DouyinHelperCommentLikeConfirm / DouyinHelperCommentDislikeConfirm。
- 注意保留：static char kDHHiddenByUsKey（14532）仍在，精简代码在用（14780、15045 行附近）。
- 子页面 DHCommentSettingsViewController：5 sections → 2（§0 排序开关+模式、§1 展开），其余方法同步改写。
- 另删死声明 dhCommentSettingsProbe（声明过、从未使用，grep 为证）。
残留 grep：蓝字 / 发布样式 / 点赞前确认 / 点踩前确认 / DHBlueSymbol / DHPublishStyle / DHColorizeBlue / dhLikeConfirmBypass / dhDislikeConfirmBypass = 0。
保留：评论排序（5 档）完整——DHCommentSortEnabled / DHApplyCurrentSort / DHSortMode 均在，排序按钮外观探查行保留。

## 4. 优化（只删能证明没人用的东西）

已删：
- dhCommentAudioSavedCount：声明 1 行 + 自增 1 行。grep：全文件仅声明+自增 2 处，从无读取（诊断里不读、逻辑里不用）。
- dhPreviewSaveCount：声明 1 行 + 自增 2 行。grep：全文件仅声明+自增 3 处，从无读取。
合计 5 行。

已查、刻意不动（grep 为证）：
- 全部 406 个 static 函数：每个至少有一处真实调用；173 个前置声明的函数都有定义+调用。
- %hook BDECPigeonConversationManager 出现 2 次：两次 hook 的方法不重叠（sendReadMesssage/sendConversationAllReadMesssage vs markAllMessagesAsRead），是已读链路的一部分，不动。
- v1.33 的两个 pigeon 拦截（sendReadMesssageInConversation / sendConversationAllReadMesssage）：诊断里拦截 0 次，但它们是已读回执链路的纵深拦截，且用户只说了不动 v1.36 TIMX 拦法、没让删这层；改动隐私链路风险大于 10 行收益，不动。
- 诊断里“恒为 0”的计数：复查后多为 NSString* 探查（用 = 赋值，如 dhDownloadProbe / dhGlobalScaleProbe / dhBadgeTabProbe）或 += 累加（如 dhProfileTabRemovedCount += removed），是活的；诊断格式不动（保留功能的计数继续正常计数）。
- DHCountViewsWithNameSubstring 调用点：都在分享面板应用路径上，不是每帧遍历；keyWindow 0.5s tick 带 3-miss  disarm + 60s 上限，是分享扫描的设计，不动。
- 全窗扫描：v1.47 已删，复查无残留（无每 layoutSubviews 全窗扫描）。
- DHFullscreen.xm（1,139 行）：38 个 static 函数无死函数；条/小丑/蓝字残留 0。
- 胶囊代码：本次任务外，一行未动。
- 未改任何保留功能的逻辑、hook 签名、TIMX 拦法、GIF 保存链路、分享面板、四区手势、排序、全屏/直播抬升、黑块隐藏、分页·评价。

本次优化真正的性能收益在删除本身：条 hook（每 layoutSubviews 跑）、小丑 UIImageView setImage: hook（每张图跑）、蓝字 colorize（每个评论 model 跑）全部不再执行；文件 -1,369 行。

## 5. 编辑脚本问题记录（已修，文件已验）

- v151_edit.py 曾因 chunk 间行号过期（sub_impl / _eng）找错方法：已改为每次现算。
- 子页面 didSelect 删除 publish 分支时多删了一个 `}`（该分支是链里最后一个）：已补回。
- AWEElementStackView 探查块是 9 行，脚本只删了 8 行、留下一个 `}`：已删。
- 修完后 Logos exit 0；%group 深度全 0；花括号/方括号平衡；圆括号差 -1 与 v1.49 原文件一致（字符串/注释里的括号，原有）。

## 6. 保留功能清单（回归用）

评论排序 5 档、分享面板建群移除（主视频 + 评论长按）、长按下载/保存图片/打开分享/打开评论、双击、已读回执（v1.36 TIMX）、表情包 GIF 保存、直播文案不重叠、排序按钮深色、黑块隐藏、分页·评价、顶栏频道隐藏、发布时间地区、视频时长、全屏、设置页 8 大类；相关搜索/合集/小丑/蓝字/发布样式/点赞点踩确认在设置页里已看不到。
