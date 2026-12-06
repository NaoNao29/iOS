# v1.70 CHECK

- 来源：用户自己写的 patch `~/workspace/user/files/DouyinHelper-v1.70.patch`
  （290 行，Tweak.xm + control）+ 已打好补丁的完整文件
  `~/workspace/user/files/Tweak-5f266d01.xm`（18,932 行）。
- Base：patch 的 Tweak.xm base index 是 53888c6，正好是 v1.69 的目标
  blob——这次是基于本地 v1.69 做的。`git apply --check` 通过；
  apply 到本地 v1.69 的结果与上传的 Tweak-5f266d01.xm **逐字节一致**
  （diff 为空，SHA-256 `5f266d01335c4530ee00a6b17324463f004468629e3635086ea5742e2856e8ab`）。
  上传文件原样安装为本地 `douyin-helper/Tweak.xm`；control 按 patch 改为 1.70.0。
- 版本：`DH_PLUGIN_VERSION @"1.7-0"`（显示 v1.7-0，用户写法），control 1.70.0；
  无 `@"1.6-9"` 版本残留。
- 保留项：`@interface AWELeftSideBarEntranceView : UIView @end` 在 17598 行；
  DHIconTile 未加回（仅 2755 行 v1.67 注释）。
- 无新增 %hook / %group：行首真实指令 v1.69 与 v1.70 都是 89 个 %hook、8 个 %group。
  新增内容是纯 ObjC/UIKit + 运行时 method_setImplementation（既有机制），
  不用对二进制查新签名。唯一的新类是 `DHSortOutsideCatcher : UIView`
  （hitTest 返回 nil 的普通子类）。
- 本地 logos 预处理 exit 0；`verify/v170_full.py` 25 项全过。
- 备份：`Tweak.xm.v169.bak` / `control.v169.bak`。

## v1.70 改动摘要

1. 分享实况照片去水印诊断增强：按 hook 分开计命中
   （`dhShareLiveHitMap` + `DHShareLiveHit(k)`，key 是 `类名.方法名`），
   诊断新增「实况拦截明细」「实况配置类方法」两行；排序按钮点击探查
   （`dhSortTapProbe`，第几次 @ 几点几秒）。
2. 实况去水印拦截面扩大：`DHPatchLiveWatermarkSelector` 除对象/BOOL 外，
   整型返回值（q/Q/i/I/l/L）的 getter 也 patch，armed 时返回 0；
   `DHInstallShareLiveNoWatermark` 新增扫描：所有 `AWEMediaDownloadConfig*`
   类及其超类链上、无参数、名字含 watermark 的 getter 全部 patch，
   方法 dump 记进 `dhShareLiveMethodDump`（LivePhoto / AWEMediaDownloadConfig /
   NoWatermark 类各取前 40 个方法，最多 8 条）。
3. 排序弹层外侧遮罩重做：删掉 v1.68/1.69 的全屏 UIButton mask（它会吞掉
   关闭那一下触摸，触摸中途被抽走后评论面板和排序按钮会失灵一阵），
   改成 `DHSortOutsideCatcher`（UIView 子类，hitTest 返回 nil，触摸透传给
   下层，只在非按钮区域点按时异步关弹层；`dhMask` 方法已删）。
4. iOS 26 玻璃圆角：新增 `DHSetFixedCorners`，玻璃 effect view 自绘胶囊形状
   会忽略 layer.cornerRadius，改走运行时查到的 `UICornerConfiguration` /
   `UICornerRadius`（`fixedRadius:` + `configurationWithUniformRadius:`），
   查不到就只设 cornerRadius；卡片背景改用它。
5. 发布行与相关搜索/合集条间隙探查增强：失败路径都写进 `dhBarGapProbe`
   （发布行不在屏上 / 找不到播放页 / 没对上底部条 / 正被抖音位移 / 已是目标）；
   拿不到播放页 VC 时改爬到 feed cell；跳过不在发布行下方的候选条
   （条顶 < 发布行底 − 80）。

## 已知风险（构建前已发现，待构建验证）

- `dhSortPanelMask` 声明仍是 `static UIButton *`（1676 行），但 patch 把
  `DHSortOutsideCatcher *`（UIView 子类，不是 UIButton）赋给它（10502 行）。
  构建机开 `-Werror`，`incompatible pointer types` 很可能报错（同类前例 v1.45）。
  按一贯做法先按上传文件原样推、等构建日志定罪；若报错，修法就是把声明
  改成 `static UIView *dhSortPanelMask = nil;` 一行（其余用法都是 UIView 级别：
  10473 行 `UIView *mask = dhSortPanelMask`、removeFromSuperview、判等）。

## 构建修复（运行 #171 失败后，3 处报错只修这两处）
- 运行 #171（run 47685725756，commit 255b5ab7）3 个错误：1676 行 `static UIButton *dhSortPanelMask` 与 10502 行 `DHSortOutsideCatcher *` 赋值类型不兼容；16056 行两处按位或 `|` 接 BOOL 操作数（-Werror）。
- 修法：1676 行声明改成 `static UIView *dhSortPanelMask = nil;`；16056 行两个 `|` 改成 `||`。版本号 `@"1.7-0"` / control 1.70.0 不动，不升版。
- diff 核对：与用户上传的 Tweak-5f266d01.xm 相比只差这两行；logos 预处理 exit 0。

## 构建修复（运行 #172 失败后，1 个错误只修这一行）
- 运行 #172（run 47686049082，commit afa74314）1 个错误：16056 行 `'&&' within '||' [-Werror,-Wlogical-op-parentheses]`——上一轮把两个按位或 `|` 改成逻辑或 `||` 后，`&&` 出现在 `||` 表达式里，编译器要求加括号。
- 修法：只改 16056 行，给 `dump.count < 8 && [cn containsString:@"LivePhoto"]` 加一对括号（`&&` 本来就比 `||` 先算，只是把隐含分组写明，逻辑不变）。版本号 `@"1.7-0"` / control 1.70.0 不动，不升版。
- diff 核对：与远程 commit afa74314 的 Tweak.xm 相比只差这一行；logos 预处理 exit 0。
