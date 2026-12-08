# DouyinHelper v1.7-17 check (display v1.7-17, control 1.717.0)

- Patch: `~/workspace/user/files/DouyinHelper-v1.7-17.patch` (144 lines),
  base index `4353730..c2d1d8a` = v1.7-16 target blob.
- Uploaded full file: `~/workspace/user/files/Tweak-36367227.xm` (19,783 lines),
  canonical. Control: `~/workspace/user/files/control-f856cf80.bin`
  (content is plain-text control, Version 1.717.0; `.bin` is only the
  phone-upload suffix — NOT 1.7.17.0).
- Backups: `Tweak.xm.v1716.bak` / `control.v1716.bak`.

## Apply result

- `git apply --check` clean; apply to local v1.7-16 result is
  byte-identical to the uploaded `Tweak-36367227.xm`
  (SHA-256 `363672272e7439910141352514ba20d87c57ae91058aaed6b5c1cd1b071f95d9`).
- Local `control` identical to `control-f856cf80.bin`.
- Version: `DH_PLUGIN_VERSION @"1.7-17"`; no `@"1.7-16"` residue
  (remaining "1.7-16" hits are only comments referring to v1.7-16).
- Control Version 1.717.0.

## v1.7-17 changes (user's idea)

- New `gDHGapClearedBars` (NSHashTable, weak objects): only bars whose
  grey background we actually cleared are gap candidates. A bar whose
  grey background we cleared is the one and only thing the publish-line
  gap pairs with — no geometry or text guessing any more.
- New `DHBarTopHasClearedBackground(top)`: checks the four cleared sets
  `gDYRelatedBarClearedViews` / `gDHRelatedBarLayerClearedViews` /
  `gDHRelatedBarHiddenImageViews` / `gDHRelatedBarHiddenLayers`
  (all declared at lines 10798–10801, before the new code).
- `DHBarClearFromAnchor`: after clearing, if the top has a cleared
  background, register it in `gDHGapClearedBars`; if new, call
  `DHGapPokeForBar(top)` to re-measure.
- `DHTightenPublishBarGapCore`: candidates now come only from
  `gDHGapClearedBars` (same window, not chain-hidden, still has cleared
  background, same cell unless at rest). `knownBar` is now `(void)`.
  The whole text fallback scan ("文字扫 … 个视图") is deleted; the
  two remaining "文字扫" hits are comments only.
- New `DHGapPokeForBar(bar)`: bar inside a feed cell → `DHGapPokeFromView`;
  otherwise re-measure the on-screen video via the current label.
- `DHGapChainHidden` forward-declared (19308) before its first use in Core
  (19349); defined once (19468).

## Preservation / safety

- `@interface AWELeftSideBarEntranceView : UIView @end` kept (line 18004).
- DHIconTile NOT re-added (only the v1.67 comment, 1 hit).
- Both v1.70 build fixes kept: `static UIView *dhSortPanelMask` (1682),
  watermark-dump `||` with parens (16417).
- No new %hook / %group (91 / 8, unchanged) — pure ObjC/UIKit, no
  AwemeCore signature check needed.
- New statics all have callers: `DHBarTopHasClearedBackground` (2 call
  sites + definition), `DHGapPokeForBar` (called once, defined once),
  `gDHGapClearedBars` (6 occurrences), `DHGapChainHidden` (forward decl +
  2 uses + 1 definition). `DHBarSweepFind` still used by `DHBarSweepRun`.
- Logos preprocess (`logos-check/bin/logos.pl`) exit 0.
- `verify/v1717_full.py`: **51/51 passed** (one check fixed mid-run: my
  script miscounted `gDHGapClearedBars` occurrences — line 10997 holds it
  twice, so the count is 6, not 5; the code itself was correct).

## Regression (still present)

- v1.7-16: `DHGapCellAtRest`, `kDHGapRestTriesKey`, rest retry (0.15 s,
  max 30).
- v1.7-15: `DHTightenPublishBarGapCore`, `DHGapChainHidden`,
  `kDHGapHiddenTriesKey`.
- v1.7-14: `DHBarContentSpan`; `DHGapWaitSettled` still absent (deleted).

## Push / Build

- (to be filled after push)
