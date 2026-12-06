# v1.69 Check

- Patch: `~/workspace/user/files/DouyinHelper-v1.69-full.patch` (1,318 lines,
  Tweak.xm + control). Uploaded file: `~/workspace/user/files/Tweak-df9980a4.xm`
  (18,821 lines).
- **Patch base is v1.67, not v1.68**: Tweak.xm base index `c037e84` — the same
  base as the v1.68 full patch. `git apply --check` against local v1.68
  FAILS at Tweak.xm:968 and control:1 (v1.68 hunks already present).
- Verification: patch applied cleanly to the v1.67 backup
  (`Tweak.xm.v167.bak` / `control.v167.bak`); the result is **byte-identical**
  to the uploaded `Tweak-df9980a4.xm` (diff empty, SHA-256
  `df9980a45884f333e478ee1dfda4dc6fc695b00eade1ace13a7c208d73554c3d`).
  Per the standing rule the uploaded file is canonical and was installed as-is.
  Control in the patch result is Version 1.69.0.
- Version: `DH_PLUGIN_VERSION @"1.6-9"` (user's vX.Y-Z style, displays v1.6-9);
  control 1.69.0. No `@"1.6-8"` residue.
- Retained: `@interface AWELeftSideBarEntranceView : UIView @end` (line 17496);
  DHIconTile still deleted (only the v1.67 comment at line 2722 mentions it).
- New hooks vs v1.68 (2): `%hook AWELandscapeFeedEntryView`
  (`setHidden:` / `didMoveToWindow` / `layoutSubviews` — all standard UIView
  methods) and `%hook AWEPlayInteractionLandscapeFeedController`
  (`enableShowEntryView`). Binary-verified with dh_method_enc.py on AwemeCore:
  `AWELandscapeFeedEntryView` exists (35 instance methods),
  `setHidden:` encoding `v20@0:8B16` (void, BOOL) — matches;
  `AWEPlayInteractionLandscapeFeedController` exists (145 instance + 3 class),
  `enableShowEntryView` encoding `B16@0:8` (BOOL, no args) — matches.
  No other new %hook/%group (v1.69 adds 2 hooks; total 97 vs v1.68's 95).
- Local Logos preprocess (`logos.pl`) exit 0.
- v1.69 changes vs v1.68 (from diff, 403 lines):
  1. 全屏观看按钮 (item 8): new 3-state mode for the landscape "全屏观看"
     entry button in the middle of landscape videos — key
     `DouyinHelperFullscreenEntryMode`, settings row in 播放 page. Hide =
     empty layer mask (invisible but still tappable at the same spot);
     remove = hidden + `enableShowEntryView` returns NO.
  2. Share Live Photo no-watermark diagnostic: `dhShareLiveWMProbe2`
     (last tap) + `dhShareLiveHits` counter in the diagnostic line.
  3. Card corner radius parameterised: `DHPanelCardBackgroundViewR(radius)`;
     cards 18/16/14pt, search box 18→14pt to match rows.
  4. Floating-panel nav-bar appearance fix (floating uses `ap`).
  5. Panel open/close animation tuning (0.1/0.3s, AllowUserInteraction,
     effect fades out on close).
  6. Back gesture: `UIScreenEdgePanGestureRecognizer` replaced by
     `UIPanGestureRecognizer` (`dhBackPan`) with custom logic (started in
     left part, horizontal velocity check).
  7. Floating panel skips pages 9 / -10 / -3.
  8. Top fade `dhTopFade` / `dhTopFadeMask` on the settings nav.
  9. Publish-row/bar gap: `DHTightenPublishBarGap` now takes a known bar,
     formula tightened (`gap > 6 && gap < 140` → `MIN(gap - 2, 64)`); bar
     hooks trigger `DHPublishBarGapFromBar` directly; 0.6s re-schedule added.
- Backups: `Tweak.xm.v168.bak` / `control.v168.bak`.
