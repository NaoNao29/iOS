# DouyinHelper v1.7-18 check

- Source: user patch `~/workspace/user/files/DouyinHelper-v1.7-18.patch` (438 lines),
  uploaded `Tweak-aa10d7a6.xm` (19,709 lines), uploaded `control-c9038a0c.bin`
  (plain-text control, Version 1.718.0 — the `.bin` suffix is only from the phone upload).
- Base: patch index `c2d1d8a` = v1.7-17 target blob. `git apply --check` passed;
  apply to local v1.7-17 is **byte-identical** to the uploaded file
  (SHA-256 `aa10d7a6efe4078d2c4ed6ab50e2df43cf703566d0264f4b98a4af7a1958498a`),
  control identical. Uploaded file is canonical; no diff.
- Version: `DH_PLUGIN_VERSION @"1.7-18"` (line 1292), no `@"1.7-17"` residue
  (remaining "1.7-17" hits are comments only). Control Version 1.718.0.
- `@interface AWELeftSideBarEntranceView : UIView @end` kept (line 17985).
  DHIconTile not re-added (1 grep hit, the v1.67 comment).
- v1.70 build fixes kept: `static UIView *dhSortPanelMask` (line 1680),
  watermark-dump `||` with parenthesised `&&` (line 16400).
- No new %hook / %group (91 / 8, same as v1.7-17). Pure ObjC/UIKit; no AwemeCore
  signature check needed. Local logos preprocess exit 0.
- Verify script: `douyin-helper/verify/v1718_full.py` — see counts below.

## What v1.7-18 changes (net deletion + gap-pairing refactor)

- Gap pairing now rides on the cleared-bar registry only: new
  `kDHGapBarKindKey` (bar kind stored as associated object in
  `DHBarClearFromAnchor`), new `DHGapIsClearedBar` guard, `DHGapPokeForBar` /
  `DHGapPokeFromView` merged into one `DHGapPoke(UIView *v)` (bar in a feed
  cell → its own video; bar outside any cell → current on-screen video).
- `DHSchedulePublishBarGapWithBar(label, bar)` → `DHGapMeasureSoon(label)`
  (bar arg was always nil since v1.7-17); `DHTightenPublishBarGapCore(label,
  knownBar)` / `DHTightenPublishBarGap(label, knownBar)` drop the unused
  `knownBar` arg; bar kind in the probe now comes from the associated object
  on `barRow` instead of walking ancestors.
- v1.7-14 narrow-content guard deleted (`DHBarContentSpan` /
  `DHBarContentSpanAcc` + the "内容太窄" exclusion) — cleared-bar registry
  replaces the geometry guess.
- Dead-code deletions (see table). `DHPublishBarGapFromBar` call sites in the
  anchor/row hooks now call `DHGapPoke` only when `DHGapIsClearedBar`.

## Deleted symbols — remaining-reference audit (uploaded file)

| Symbol | Kind | Remaining refs | Verdict |
|---|---|---|---|
| `DHReloadVisibleSettingsTable` | fwd decl + def (v1.22) | 0 | dead: no callers in v1.7-17 either (settings refresh moved on); safe |
| `dhCommentOpenPollProbe` | static var + 2 writes | 0 | diag-only probe; no reader left; safe |
| `DHDismissSortPanel` | fwd decl only (one of two) | def at 10546, fwd decl at 979, 4 call sites (10501/10506/10524/10576) | **NOT deleted**: patch removed only the duplicate fwd decl before `@implementation DHSortMenuTarget`; function + callers intact |
| `dhUpgradeBlockedCount` | static var + 4 increments | 0 | diag counter, no reader; safe |
| `dhTwoFingerOpenCount` | static var + 1 increment | 0 | diag counter, no reader; safe |
| `DHPublishBarGapFromBar` | fwd decl + def | 0 | superseded by `DHGapPoke`; hook call sites rewritten; safe |
| `DHGapPokeFromView` | fwd decl + def (v1.7-13) | 0 | merged into `DHGapPoke`; safe |
| `DHGapPokeForBar` | fwd decl + def (v1.7-17) | 0 | merged into `DHGapPoke`; safe |
| `DHSchedulePublishBarGapWithBar` | fwd decls + def | 0 | renamed `DHGapMeasureSoon`; all 7+ call sites rewritten; safe |
| `DHBarContentSpan` / `DHBarContentSpanAcc` | defs (v1.7-14) | 0 | narrow-content guard removed with its only use; safe |

## New / renamed symbols — caller audit

- `DHGapMeasureSoon`: fwd decl 19269, def 19443, 7 call sites — all present.
- `DHGapPoke`: fwd decl 10958, def 19510, 9 call sites (1 in `DHBarClearFromAnchor`, 8 in anchor/row hooks).
- `DHGapIsClearedBar`: def 10959, 8 call sites in hooks; defined before first hook use.
- `kDHGapBarKindKey`: decl 10957, set in `DHBarClearFromAnchor`, read in `DHTightenPublishBarGapCore`.
- Surviving helpers still referenced: `DHBarTextOf` (4), `DHGapCellOf` (5),
  `DHGapOnScreen` (8), `DHGapBarReallyVisible` (2), `DHBarTextView` (4),
  `DHBarKindOfRow` (4), `DHSchedulePublishBarGap` (fwd + def + 1 caller),
  `DHGapCellAtRest` (def + 1 call), `kDHGapRestTriesKey` (decl + 3 uses),
  `DHGapCurrentLabel` (fwd + def + 2 calls), `DHGapChainHidden` (fwd + def + 2 calls).
  No static function left without a caller.

## Push / Build

- (filled in after push)
