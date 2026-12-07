# DouyinHelper v1.78 检查记录

- 日期：2026-12-08 04:47 CST
- 来源：用户自己写的 patch（`~/workspace/user/files/DouyinHelper-v1.78.patch`，168 行）
- 上传文件：`Tweak-04df153f.xm`（19,401 行）、`control-8ef459f7.bin`（内容为纯文本 control，Version 1.78.0；`.bin` 只是手机上传改的后缀）
- 基线：本地 v1.77（19,359 行，版本 `@"1.7-7"`，control 1.77.0，commit 31efec0f，构建 #178）

## 核对结论

- Patch base `92045bf` 正好是 v1.77 的目标 blob；`git apply --check` 通过。
- Apply 到本地 v1.77 的结果与用户上传的 `Tweak-04df153f.xm` **逐字节一致**
  （SHA-256 `04df153fea30b3f535996a3c711e85dc8a030fc9f548f18fa9999ce5d21ce3fb`，blob `2d7e098` = patch 目标）。
- control 与 `control-8ef459f7.bin` 内容一致（Version 1.78.0）。
- 版本：`DH_PLUGIN_VERSION @"1.7-8"`（显示 v1.7-7 → v1.7-8），无 `@"1.7-7"` 残留（3 处均为版本历史注释）。
- `@interface AWELeftSideBarEntranceView : UIView @end` 保留在 17948 行。
- DHIconTile 未加回（仅 2805 行 v1.67 注释，1 处）。
- 两处 v1.70 构建修复都在上传文件里（1679 行 `static UIView *dhSortPanelMask`，
  16362 行 `||` 加括号版），没有丢失，不用额外修。
- 无新增 %hook / %group（91 / 8，与 v1.77 相同），纯 ObjC/UIKit 代码，
  不用对 AwemeCore 查二进制签名。
- 新增的 `viewWillAppear:` 在 `DHDiagnosisViewController`（14984–15039 行）内唯一，
  与 `DHSettingsMainViewController`（14470 行）和 `DHTwoFingerHelper`（15856 行）
  的同名方法是不同类，不冲突。
- `static char kDHBarGapTyKey;` 在 889 行声明，早于两处使用
  （18291 行 `DHGlobalScaleApplyStack`、19162–19182 行 `DHTightenPublishBarGap`）。
- 本地 logos 预处理 exit 0；`verify/v178_full.py` **36/36 全过**。
- 开工时没有被安全检查拦下。
- 备份：`Tweak.xm.v177.bak` / `control.v177.bak` 已留。

## v1.78 改动摘要

1. **顶部渐隐改到底**：`DHSoftFadeBand(YES, 0.7)` → `(YES, 1)`，顶部模糊 100% → 0%；
   另藏掉 iOS 26 自己在滚动边缘画的那条硬边带（`topEdgeEffect.hidden = YES`，KVC + @try/@catch），
   只留插件自己的软渐隐。
2. **诊断页导航栏不再滑着变白**：`DHDiagnosisViewController` 新增 `viewWillAppear:`，
   导航栏用 `configureWithOpaqueBackground` 的不透明 appearance，背景取页面自身底色、
   标题/ tint 取 labelColor，`overrideUserInterfaceStyle` 跟随页面 trait（之前系统亮色
   standardAppearance 在深色页上滑一下就把栏变白）。
3. **面板行上移 6pt，紧贴搜索框**（item 5）：contentInset 上边 152 → 146，
   头部 frame 偏移同步 -152 → -146。
4. **返回手势完成时震一下**（item 4）：`dhEdgePan` 结束判定通过后
   `UIImpactFeedbackGenerator`（Medium）`impactOccurred`。
5. **发布行间隙位移叠在全局缩放上**：新关联 key `kDHBarGapTyKey`，存“间隙修复额外加的 ty”；
   `DHGlobalScaleApplyStack` 在算好的 transform 上再加这个 ty；`DHTightenPublishBarGap`
   不再因块已有 transform 就跳过，而是读已存的 shift、在现有 transform 上加 `want - shift`；
   撤销时从 transform.ty 里减掉旧值再清 key；probe 串在叠在缩放上时标注“，叠在缩放上”。
   （之前块带 ×0.95 全局缩放时 transform 非单位阵，间隙修复直接跳过。）
6. **回归**：v1.77（头像存磁盘立刻显示、44pt 徽章、间隙探查诊断）、v1.76（面板头部昵称+头像、
   头部/底部钉住、软渐隐带、行出现时取玻璃形状）、v1.75（时间分类生效、多字段排序、
   返回手势不抢开关、作者禁存接管实况照片）不受影响。

## 构建历史
