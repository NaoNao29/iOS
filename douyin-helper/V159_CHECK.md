# V1.59 CHECK

用户自己写的 patch（2026-12-06 17:10 上传，From: NaoNao29）：
`~/workspace/user/files/0001-DouyinHelper-v1.59-speed-edge-on-41.x-DPlayer-path-A.patch`
（579 行）+ 打好补丁的 `~/workspace/user/files/Tweak.xm`（17,177 行）。

## 1. diff 核对（本地 v1.58 → 上传的 Tweak.xm）
- `diff Tweak.xm Tweak.xm.v158.bak` 前：新增 192 行，删除 1 行（版本行），共 205 行 diff。
- 内容与 patch 一致，无别的东西混入：
  - 版本行 `DH_PLUGIN_VERSION @"1.58"` → `@"1.59"`。
  - v1.59 图层级清除计数器 5 个 + 诊断行“图层级清除(v1.59)”。
  - v1.59 DPlayer 倍速计数器 3 个 + 探查串 2 个 + 诊断行“新版倍速(AWEDSpeedCoreContainer)”。
  - `DHRelatedBarClearLayersOf` / `DHRelatedBarClearLayerSubtree` /
    `DHRelatedBarRestoreLayers`（层底色/层内容/装饰子层/≥60% 条尺寸背景图，
    内容视图不动，UIControl 子树跳过）。
  - `DHViewTreeHasTipBar` + `DHRelatedBarBottomStackClearIfNeeded`（底部容器清除，
    容器里确实有 tip 条时才跑）。
  - `%group DHDSpeed` + `AWEDSpeedCoreContainer handleFastSpeed:` hook；
    %ctor 里先查类和方法存在才 %init。
- 上传的 Tweak.xm 拷入 repo 后 SHA-256 与上传文件完全一致：
  `6e710d3ba0d2ebec1f1e12cb5a449faa33236ebad31a3e200cfaeefa4638050b`。
- control：Version 1.58.0 → 1.59.0（按 patch）。
- `verify/v159_edit.py` 从 patch 里还原（275 行，与 patch stat 一致），放进 repo verify/。

## 2. 二进制签名核验（v1.34 教训，先核验再构建）
- `python3 tools/dh_method_enc.py <AwemeCore> AWEDSpeedCoreContainer`：
  `handleFastSpeed: :: v24@0:8@16` —— void，一个对象参数，与 patch 的
  `- (void)handleFastSpeed:(id)gesture` 一致。✓
- 附带：该类上 `handleLongPressFastSpeedStart:` 编码是 `v24@0:8@16`（对象参数，
  不是 CGPoint），`handleLongPressFastSpeedEnd:` 是 `v32@0:8{CGPoint=dd}16`。

## 3. 本地核查
- `perl logos.pl Tweak.xm`：exit 0，输出 17,205 行。
- `@"1.58"` 残留：仅历史注释（5 处 v1.58 字样）+ v159_edit.py 里的 rep() 旧串
  （查找目标，合理）。无生效的旧版本号。
- 新增 static 都有调用点：
  - ClearLayersOf 2 次（定义 + ClearLayerSubtree 内调用）
  - ClearLayerSubtree 3 次（定义 + ApplyClear 内调用 + 递归）
  - RestoreLayers 2 次（定义 + DYRelatedBarRestoreAll 内调用 @9846）
  - ViewTreeHasTipBar 3 次（定义 + BottomStack 内调用 + 递归）
  - BottomStackClearIfNeeded 2 次（定义 + AWEElementStackView layoutSubviews 内调用 @15655）
  - dhDSpeedBlockedGesture 5 次；DHSpeedEdgeWidth / DHPointInSpeedEdgeStrip 为既有函数。
- 调用点所在函数核实：RestoreLayers 在 `DYRelatedBarRestoreAll`（9844）内；
  ClearLayerSubtree 在 `DHRelatedBarApplyClear`（9891）内；
  BottomStackClearIfNeeded 在 `%hook AWEElementStackView layoutSubviews` 内（@try 包着）。
- `DYRelatedBarIsBottomStack` 前向声明在 DHViewTreeHasTipBar 之前（patch 内含）。
- 括号：{} 2631=2631，[] 4259=4259，() 差 -1 —— 与 v1.58 基线完全一致
  （字符串/注释里的括号），无新增不平衡。

## 4. 备份
- `Tweak.xm.v158.bak`、`control.v158.bak` 已留。

## 5. 其余保持 v1.58 原样
v1.57 setDataSource 过滤 + generate 只记数 probe、v1.52 清色和开关、宿主挂载计数、
定时扫描、高层覆盖扫描、底部容器探查、穿透链、渐变深查、灰色重写拦截、v1.58 条子层
深查均未动；排序、建群隐藏、手势、TIMX 已读拦截、GIF、黑块、分页·评价、直播抬升、
全屏、胶囊未动；蓝字/小丑/发布样式未加回。
