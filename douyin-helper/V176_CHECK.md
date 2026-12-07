# DouyinHelper v1.76 check notes

## Patch verification
- Patch: `~/workspace/user/files/DouyinHelper-v1.76.patch` (282 lines,
  Tweak.xm + control, base `00dcba9` = v1.75 target blob).
- `git apply --check` against local v1.75: pass. Apply result is
  **byte-identical** to the uploaded `Tweak-d73e67f6.xm`
  (SHA-256 `d73e67f6739c120fb919a1d5c48d86c3eaea14065192eae9b6988af15c6cbb06`).
- control is byte-identical to uploaded `control-e100452e.bin`
  (`.bin` is just the phone upload renaming the suffix; content is plain
  control text, Version 1.76.0).
- Version: `DH_PLUGIN_VERSION @"1.7-6"` (displays v1.7-6), control 1.76.0.
  No `@"1.7-5"` residue (only v1.7-5 comment lines remain).

## Keepers
- `@interface AWELeftSideBarEntranceView : UIView @end` kept (line 17884).
- DHIconTile not added back (only the v1.67 comment, 1 occurrence).
- Both v1.70 build fixes preserved in the uploaded file:
  - line 1678 `static UIView *dhSortPanelMask = nil;`
  - line 16298 `||` parenthesised dump condition.
- No new %hook / %group (91 / 8, same as v1.75) — pure ObjC/UIKit, no
  binary signature checks needed.

## New code review (per skill: callers, declarations, duplicates)
- New statics, all with callers (verified by grep):
  `DHUserAvatarURL` (2), `DHCacheMeUser` (3), `DHProbeCurrentUser` (2),
  `DHRelayoutTree` (4), `DHRelayoutVisibleCells` (3), `DHSoftFadeBand` (4),
  `dhPinChrome` method (4).
- New methods on `DHSettingsMainViewController`: `dhPinChrome`,
  `scrollViewDidScroll:`, `viewDidAppear:`,
  `tableView:willDisplayCell:forRowAtIndexPath:` — none duplicates an
  existing method in the same @implementation (the other `viewDidAppear:`
  at line 13638 belongs to `DHSettingsViewController`).
- `DHDefaults()` returns `NSUserDefaults *` (forward-declared line 1012,
  defined line 1715); the new `stringForKey:` calls are after the definition.
- `dhTopFadeMask` is `CAGradientLayer *`; the patch casts
  `(CAGradientLayer *)fade.layer.mask` — matches.
- Local Logos preprocess exit 0.
- `verify/v176_full.py`: 37/37 passed.

## Review observation (not changed — user's patch is authoritative)
- v1.76 adds a direct `tableView:willDisplayCell:forRowAtIndexPath:` to
  `DHSettingsMainViewController`. The %ctor installs `DHGlassWillDisplayCell`
  via `class_addMethod` "only where the page does not implement it itself",
  so on the main page the runtime glass restyle (cell bg / text colours /
  switch tint / selected background, glass-sheet only) will no longer be
  added — the new method only re-layouts. The main page's rows are custom
  glass cards that draw themselves, so this may be intentional; watch the
  on-device test for whether main-page rows lose their glass-sheet colours.

## v1.76 changes (user's patch, items 1–5)
1. Rows take their 14pt glass shape on appear: `DHRelayoutTree` /
   `DHRelayoutVisibleCells`, re-layout in `viewDidAppear:` (immediately +
   0.25s later) and in `willDisplayCell:`.
2. Publish-line / related-bar gap probe: if no bar is found by the old
   search, scan the whole window for a UILabel whose text contains
   相关搜索 or starts with 合集， just below the caption.
3. Panel header/footer pinned: header (tag 9301) and footer (tag 9302) are
   no longer `tableHeaderView`/`tableFooterView`; they are pinned subviews
   via `dhPinChrome` (called from `viewDidLayoutSubviews`,
   `scrollViewDidScroll:` and after setup), contentInset top 152 /
   bottom 74, with soft fade bands (tags 9303/9304, `DHSoftFadeBand`).
4. Top fade lighter with a long smooth falloff: `DHSoftFadeBand(YES, 0.7)`,
   height nav bottom + 48 (was +26).
5. Panel header shows the signed-in user's nickname + avatar:
   `DHProbeCurrentUser` (account services via class/instance getters),
   else cached from the user's own profile page (`DHCacheMeUser`,
   keys `DouyinHelperMeNick` / `DouyinHelperMeAvatar`); avatar loaded
   async via NSURLSession, 44pt; header name falls back to `DouYinHelper`,
   version line now `DouYinHelper v%@`.

## Push
- Commit: (filled after push)
- Build: (filled after build check)
