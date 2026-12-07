# DouyinHelper v1.75 — check notes

- Date: 2026-12-07 10:16 CST
- Source: user's own patch `~/workspace/user/files/DouyinHelper-v1.75.patch` (151 lines,
  Tweak.xm + control) + already-patched `~/workspace/user/files/Tweak-1d53b1f3.xm`
  (19,156 lines) + `~/workspace/user/files/control-6ad3865c.bin`
  (.bin is only a phone-upload suffix; content is plain-text control, Version 1.75.0).
- Base: patch index 7284570 = v1.74 target blob, i.e. based on local v1.74.
  `git apply --check` passed; apply result is **byte-identical** to the uploaded
  Tweak.xm (diff empty, SHA-256 `1d53b1f36a7810fe7827320cacb991a6965372339c10eb41392de6438925afc1`);
  control diff vs control-6ad3865c.bin empty.
- Version: `DH_PLUGIN_VERSION @"1.7-5"` (displays v1.7-5), control 1.75.0.
  No `@"1.7-4"` residue in Tweak.xm, no 1.74.0 in control.
- Retained:
  - `@interface AWELeftSideBarEntranceView : UIView @end` at line 17740.
  - DHIconTile NOT added back (only the v1.67 comment at line 2804).
  - Both v1.70 build fixes preserved in the uploaded file, no extra repair needed:
    line 1678 `static UIView *dhSortPanelMask = nil;`,
    line 16158 `||` parenthesised version of the watermark dump condition.
- Hooks: 91 %hook / 8 %group, unchanged from v1.74 — **no new %hook / %group**.
  The only new runtime patch is `UILabel setText:` via `method_setImplementation`
  (standard UIKit method, in `DHShareLiveInstallToastWatch`), no Douyin binary
  signature check needed. All helpers called by the new code already exist in the
  file (forward decl + definition): DHCurrentAwemeFromSource, DHSelectVideoCandidates,
  DHSelectImageCandidates, DHDownloadLivePhotoCandidates, DHShowToast, DHShareLiveArmed,
  DHValueForKeySafe.
- Local Logos preprocess (`~/workspace/logos-check/bin/logos.pl`) exit 0.
- Verify script: `verify/v175_full.py`, 20 checks, all pass.

## v1.75 changes (from the patch)

1. **"time" 时间分类放出来**：`DHSortMode` 里 "time" 自 v1.16–v1.17 起还被映射回
   default（DY778 时代的遗留映射），选了等于没选；v1.68 已在菜单里加了时间分类
   （最新在前），现在映射只剩 replies / imagelive，选时间分类真正按时间排。
2. **排序读多个字段名**：新 `DHCommentNumber(m, keys)`，按顺序读第一个非 0 的值。
   点赞排序读 diggCount / digg_count / likeCount / likedCount（诊断曾显示某些列表
   diggCount 全 0）；时间排序读 createTime / create_time / createdAt。
3. **返回手势不再抢开关/滑块**：新
   `gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:`
   （只跟非 scroll 的 recogniser 并行）和 `shouldReceiveTouch:`
   （触摸起点落在 UISwitch / UISlider 上时不接手）——之前带开关的分组行会把滑动
   抢走，现在拨开关/拖滑块不受影响。
4. **作者禁存时插件接管实况照片保存**：作者把保存关了（保存至相册变灰），抖音弹
   “此类型视频暂不支持下载”。新 `DHShareLiveFallback`：取当前 aweme 的视频候选
   （DHSelectVideoCandidates）+ 封面候选（originCover / coverURL / cover 的
   URLList / originURLList → DHSelectImageCandidates），两个都有就
   `DHDownloadLivePhotoCandidates` 存成 Live Photo（每次点按只接管一次，
   `dhShareLiveFallbackDone`）；取不到地址就 toast“作者禁止保存，插件也没取到地址”。
   触发是新 `DHShareLiveInstallToastWatch`：UILabel setText: 的 method swizzle
   （dispatch_once），实况照片 armed 时看到含“暂不支持下载”的文本就异步跑 fallback；
   arm 时重置 `dhShareLiveFallbackDone = NO` 并安装 toast watch。诊断
   `dhShareLiveWMProbe2` 写“作者禁存，插件接管：视频候选 N 个，封面候选 M 个”。

## Build history

- (to fill: run # / artifact after the build finishes)
