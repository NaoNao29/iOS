# DouyinHelper v1.60 核查记录

## 来源
- 用户自己写的 patch：`~/workspace/user/files/0001-DouyinHelper-v1.60-on-screen-related-search-collecti.patch`（326 行，From: NaoNao29）
- 打好补丁的 Tweak.xm：`~/workspace/user/files/Tweak-34b325a2.xm`（17,290 行，DH_PLUGIN_VERSION @"1.60"）
- 基线：本地 v1.59（Tweak.xm 17,177 行，control 1.59.0）

## Diff 核对（上传文件 vs 本地 v1.59）
- 新增 114 行、删除 1 行（版本行 1.59→1.60），与 patch hunk 完全一致，无别的东西混入。
- 新增：计数器 dhRelatedBarSweepCount / dhRelatedBarSweepAnchors / dhRelatedBarSweepCleared / dhRelatedBarSweepProbe；诊断“屏上扫描(v1.60)”行 + “屏上实况”链；函数 DHSweepTextOf、DHSweepFindAnchors、DHSweepLine、DHRelatedBarSweepClearFromAnchor、DHRelatedBarSweep；DHBarBandScanRun 内加一行 `@try { DHRelatedBarSweep(win); }` 调用。
- 新增 %hook/%group/%init：0 个——v1.60 只在已有函数内加一行调用，无新增 hook 签名，无二进制核验需求。
- 引用的已有 helper 在 v1.59 里都存在：DYRelatedBarClearBackground、DHRelatedBarClearSubtree、DHRelatedBarClearLayerSubtree、DHRelatedBarClearLayersOf、DHRelatedBarLiveClearedCount、DYRelatedBarRestoreAll、gDYRelatedBarEverApplied、DHRelatedBarTransparentEnabled、DHGreyColorDesc、DHValueForKeySafe。
- DHBarBandScanRun 内 `UIWindow *win = DHKeyWindow();` 在作用域内，调用行编译无问题。

## hunk 与脚本版的出入（已按上传文件为准，不“修正”）
- DHRelatedBarSweep 开关关分支：patch 的 Tweak.xm hunk 版是“关时若 gDYRelatedBarEverApplied 则调 DYRelatedBarRestoreAll 恢复再 return”；patch 自带的 v160_edit.py 脚本版是“关时直接 return”。
- 上传的 Tweak-34b325a2.xm 采用 hunk 版（带恢复），已核实；入库文件即上传文件原样（SHA-256 34b325a2a200c1c5dabf8bfb7ca8ffd16083caa4a76cac98f48fb3e19c18f40a）。

## 本地核查
- `perl ~/workspace/logos-check/bin/logos.pl Tweak.xm`：exit 0，输出 17,318 行。
- `@"1.59"` 残留：0 处。
- 新 static 都有调用点（DHSweepTextOf 在 DHSweepFindAnchors 内；DHSweepFindAnchors/DHSweepLine/DHRelatedBarSweepClearFromAnchor 在 DHRelatedBarSweep 内；DHRelatedBarSweep 在 DHBarBandScanRun 内）。
- 括号：{} 2656=2656、[] 4303=4303、() 11024/11025——±1 与 v1.59 基线（10928/10929）一致，是基线原有（字符串/注释里的括号），无新增不平衡。
- control：1.59.0 → 1.60.0（仅版本行）。
- verify/v160_edit.py 从 patch 里还原入库（132 行，Python 语法通过）。
- 备份：Tweak.xm.v159.bak、control.v159.bak。

## 推送
- （待填：commit、运行号、artifact）
