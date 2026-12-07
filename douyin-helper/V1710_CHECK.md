# DouyinHelper v1.7-10 check (display v1.7-10, control 1.710.0)

> 注意：这个版本是 v1.7-10（不是 v1.71），control 是 1.710.0。文件命名 V1710_CHECK.md / v1710_full.py 是为避免和 v1.71 混淆。

## Uploads (2026-12-08 05:26 CST)
- `~/workspace/user/files/DouyinHelper-v1.7-10.patch` — 103 lines, Tweak.xm + control
- `~/workspace/user/files/Tweak-f1f8816c.xm` — 19,498 lines, `DH_PLUGIN_VERSION @"1.7-10"`
- `~/workspace/user/files/control-2cd39e78.bin` — text control, Version: 1.710.0 (`.bin` is just the phone-upload suffix)

## Verification
- Patch base index `5b15582` is exactly the v1.79 target blob; `git apply --check` clean.
- Apply result **byte-identical** to uploaded `Tweak-f1f8816c.xm` (SHA-256 `f1f8816c812d2f3426fc880cae8e15ca383f8144c3c1a046804e7d595cfbfdf6`); control identical to uploaded `control-2cd39e78.bin`.
- Version: `DH_PLUGIN_VERSION @"1.7-10"`, no `@"1.7-9"` residue; control 1.710.0.
- `@interface AWELeftSideBarEntranceView : UIView @end` present (line 17951).
- DHIconTile not re-added (1 occurrence, v1.67 comment only).
- Both v1.70 build fixes retained: line 1681 `static UIView *dhSortPanelMask = nil;`, line 16365 `||` with parens around the `&&` expression.
- No new %hook / %group (91 / 8, same as v1.79) — pure ObjC/UIKit, no AwemeCore signature check needed.
- New static function `DHBarContentTop` has a caller (in `DHTightenPublishBarGap`); `DHBarKindOfRow` (line 10920) and `barTop` (line 19178) are defined before their new uses.
- Local Logos preprocess exit 0.
- `verify/v1710_full.py`: **26/26 passed**.
- No execution-risk block on start (v1.68–v1.79 also clean).

## Changes in v1.7-10 (from patch)
1. **诊断报告里相关搜索间隙分两行**：新全局变量 `dhBarGapProbeRelated`（最近一次相关搜索结果）和 `dhBarGapProbeCollection`（最近一次合集结果）；诊断报告在“相关搜索间隙”下面加了“相关搜索最近”和“合集最近”两行（未对上过时显示“（未对上过）”）。
2. **间隙按内容顶算，不按行框顶**：新 `DHBarContentTop(bar, win, depth)`——相关搜索的文字不是 UILabel 画的（窗口文字扫描找到 0 个），所以之前用行框顶（上面一段透明带）算间隙，读出来偏小；现在取条里可见叶子内容（图标/文字）的顶。`DHTightenPublishBarGap` 里条没有内含文字标签时（`v == v0`）用内容顶重算 frame。
3. **probe 串带条顶 y**：成功时 probe 串末尾加“顶y%.0f”（`barTop`）。
4. **按条种类分流记录**：成功后沿 bar 上溯分类——`AWEPlayInteractionSearchAnchorView` → 相关搜索；`AWEBaseElementView` 行走 `DHBarKindOfRow`；否则看文字（“相关搜索”/“合集”开头）；相关搜索写 `dhBarGapProbeRelated`，合集写 `dhBarGapProbeCollection`。

## Regression
v1.79（同视频 label/bar 配对、右侧栏跟随、整点位移）、v1.78（间隙位移叠在全局缩放上、诊断页不透明导航栏、顶部渐隐到底、行上移 6pt、返回手势震动）、v1.77（头像存磁盘、44pt 徽章）、v1.76（面板头部昵称+头像、头部/底部钉住、软渐隐带）、v1.75（时间分类生效、多字段排序、返回手势不抢开关、作者禁存接管实况照片）不受影响。v1.59 长按倍速真机测试仍待用户做。

## Backups
- `douyin-helper/Tweak.xm.v179.bak` / `control.v179.bak`

## Push / Build
- (to fill: commit, run, artifact)
