# V161_CHECK.md — DouyinHelper v1.61 核查记录

## 来源
用户自己的 patch（2026-12-06 17:46 上传）：
- `~/workspace/user/files/0001-DouyinHelper-v1.61-clear-AWEPlayInteractionSearchAnc.patch`（181 行，From: NaoNao29）
- `~/workspace/user/files/Tweak-f2c46aaa.xm`（17,329 行，已打好补丁，DH_PLUGIN_VERSION @"1.61"）
- 基线：本地 v1.60（Tweak.xm 17,290 行，SHA 34b325a2a200c1c5dabf8bfb7ca8ffd16083caa4a76cac98f48fb3e19c18f40a）

## 功能（patch 原文，按她的来）
v1.60 诊断找到了真正可见的条：`AWEPlayInteractionSearchAnchorView` {{0,834},{440,40}} 里的 YYLabel（带 2 个 image view），在 AWEBaseElementView / AWEElementStackView 440x40 之下。扫描清掉了它，但只在 2 秒 tick 上清，所以灰先闪 1-2 秒。v1.61 直接 hook 锚点视图本身（%hook AWEPlayInteractionSearchAnchorView，layoutSubviews + didMoveToWindow），跑和扫描一样的锚点清除（DHRelatedBarSweepClearFromAnchor）：布局时、入窗时各清一次，入窗后再在下一个 runloop 再清一次。走同一条已记录的清色路径，开关关时恢复仍有效。扫描的锚点查找（DHSweepFindAnchors）也加上这个锚点类。新增计数 dhSearchAnchorHookRuns；诊断新增“搜索锚点条即时清除(v1.61): 触发 N 次”行。

## 核对
- diff 上传文件 vs 本地 v1.60：仅 patch 的改动，无别物混入。
  - 版本行 1.60 → 1.61（1 处）
  - 新增计数 `dhSearchAnchorHookRuns`（声明 1611 行，诊断 2407 行，递增 17136 行）
  - DHSweepFindAnchors 增加 anchorCls（17051-17053 行）
  - 新增 DHSearchAnchorClearNow（17134 行）+ %hook AWEPlayInteractionSearchAnchorView（17140 行：layoutSubviews + didMoveToWindow）
  - 17,290 → 17,329 行（+39 净；patch 说 Tweak.xm 43 增 3 删）
- 拷入后 SHA-256 与上传文件完全一致：`f2c46aaa68660a15f6d6660ee5010c38baf1764f94f4ea097fcc75361ae0ab9e`
- control：1.60.0 → 1.61.0
- verify/v161_edit.py：从 patch 还原，65 行，Python 语法通过

## 二进制核验（v1.34 签名教训）
- `python3 tools/dh_method_enc.py <AwemeCore> AWEPlayInteractionSearchAnchorView`：
  类存在，122 个实例方法 + 2 个类方法。layoutSubviews / didMoveToWindow 是标准 UIView 方法（v16@0:8），无新奇签名。
- logos.pl 生成的 hook 代码用 `objc_getClass("AWEPlayInteractionSearchAnchorView")` + MSHookMessageEx，与文件里其他未分组 hook 同 pattern；`@class AWEPlayInteractionSearchAnchorView;` 已在前向声明列表里。无“undefined class”类编译风险（v1.49 的 TTPlayerView 失败是把它当类型用在 category 声明里，本次没有）。

## 本地核查
- `perl logos.pl Tweak.xm`：exit 0，输出 17,357 行
- `@"1.60"` 残留：0 处
- 新 static 都有调用点：DHSearchAnchorClearNow 在 layoutSubviews（17148）、didMoveToWindow（17154）、next-runloop dispatch（17156）三处调用；anchorCls 在 finder 里使用
- 括号：{} 2666=2666、[] 4305=4305、() 11053/11054——±1 与 v1.60 基线（11024/11025）一致，是基线原有（字符串/注释里的括号），增量 +10/+10、+2/+2、+29/+29 均平衡
- 其余全部保持 v1.60 原样（v1.59 DPlayer 倍速 hook、setDataSource 过滤、v1.52 清色、宿主计数、定时扫描、高层覆盖、底部容器、穿透链、渐变深查、灰色重写拦截、v1.58 条子层深查、v1.59 图层级清除+底部容器清除、v1.60 屏上扫描均未动）

## 推送
- （待填：commit、运行号、artifact）
- 路径教训（v1.59）：必须用 `--source-dir /home/hatch/workspace` + `douyin-helper/...` 路径，相对路径就是仓库路径；推完读回校验远端 douyin-helper/Tweak.xm 确实是新版。

## 备份
- Tweak.xm.v160.bak、control.v160.bak 已留（~/workspace/douyin-helper/）
