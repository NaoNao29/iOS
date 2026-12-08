# DouyinHelper v1.7-11 check (display v1.7-11, control 1.711.0)

## Sources (user-supplied, 2026-12-08 08:05 CST)

- Patch: `~/workspace/user/files/DouyinHelper-v1.7-11.patch` (234 lines,
  Tweak.xm + control)
- Full patched file: `~/workspace/user/files/Tweak-dc439809.xm` (19,583 lines)
- Control: `~/workspace/user/files/control-6dd36dcd.bin` (text control,
  Version 1.711.0 — `.bin` is only the phone-upload suffix)
- Local base: v1.7-10 (`~/workspace/douyin-helper/Tweak.xm`, 19,498 lines,
  `@"1.7-10"`, control 1.710.0, commit 1bad2138, build #181 delivered)

## Patch application

- Patch base index `9807136` is exactly the v1.7-10 target blob.
- `git apply --check` clean; applying to the local v1.7-10 gives a result
  **byte-identical** to the uploaded `Tweak-dc439809.xm`
  (SHA-256 `dc439809cf772e42ad8b30f687d2846462adc84caa6188afd30db4c53a8a9474`),
  and control identical to `control-6dd36dcd.bin`.
- The uploaded file is canonical; local files were replaced with it.
- Backups: `Tweak.xm.v1710.bak` / `control.v1710.bak`.

## Version

- `DH_PLUGIN_VERSION @"1.7-11"` (display v1.7-11), control 1.711.0.
- No `@"1.7-10"` residue.

## Preservation lines (all present in the uploaded file)

- `@interface AWELeftSideBarEntranceView : UIView @end` at line 17984.
- DHIconTile not re-added (only the v1.67 comment, 1 occurrence).
- v1.70 build fixes retained: line 1682
  `static UIView *dhSortPanelMask = nil;`, line 16397 `||` with parentheses
  around the `&&` expression in the watermark-dump condition.

## Code review (new code only)

- No new %hook / %group (91 / 8, same as v1.7-10). Pure ObjC/UIKit, so no
  AwemeCore signature check was needed.
- New static functions all have callers:
  - `DHApplyCapsuleGlass` — definition + 2 calls (toast, download card).
  - `DHCapsuleDropIn` — definition + 2 calls.
  - `DHGapRefreshForController` — forward declaration (line 973) + 1 call
    (viewDidAppear feed branch, line 17056, `self` is a UIViewController)
    + definition; declaration precedes both.
  - `kDHGapRightCacheKey` — declaration + read + write.
- Prereqs already in the file: `DHGapCellOf`, `kDHPublishLabelKey`,
  `DHLiquidGlassEffect`.
- Local logos preprocess (`~/workspace/logos-check/bin/logos.pl`) exit 0.
- Verify script `verify/v1711_full.py`: all checks passed (see Push/Build).

## v1.7-11 changes (from the patch)

1. **Item 1 — re-measure the gap when a feed video becomes current**
   (`DHGapRefreshForController`, called from `viewDidAppear:` for the feed
   VCs): the first pass often ran while the video was still a prefetched
   neighbour (skipped as offscreen) or before the bar / ×0.95 scale had
   settled, and nothing re-ran it until the cell laid out again (hence
   "swipe away and back fixes it"). Now it re-measures at 0.05 / 0.3 / 0.8 s
   after the video becomes current, throttled to one round per label per
   0.25 s (`kDHGapRefreshAtKey`).
2. **Item 2 — top tip capsules use system liquid glass**
   (`DHApplyCapsuleGlass` + `DHCapsuleDropIn`): toast and download-progress
   capsules use `UIGlassEffect` (iOS 26+, via existing `DHLiquidGlassEffect`)
   with a soft shadow (opacity 0.18, radius 10, offset 0/4) and a springy
   drop-in (scale 0.7 + translate -14, damping 0.72). Older iOS keeps the
   material + hairline border; the fade-out shrinks to 0.85 when glass.
3. **Perf — bar sweep prunes offscreen clipping views**: `DHBarSweepFind`
   now also skips any `clipsToBounds` view fully outside the window.
4. **Perf — right column cached per cell**: `DHGapRightColumn` reuses the
   column found last time for the same cell (`kDHGapRightCacheKey`,
   weak box), after validity checks.
5. **Perf — same-video only**: when a feed cell is known, the window-wide
   bar sweep is skipped and the text fallback scans only that cell
   ("本视频" instead of "全窗" in the probe string).
6. **Perf — one delayed re-check per label**: `DHSchedulePublishBarGap`
   dedupes with a weak-object `NSHashTable` instead of one delayed
   re-check per layout pass.

## Regression

- v1.7-10 (split gap probe by related/collection, content-top gap
  measurement), v1.79 (same-video label/bar pairing, right column follows
  block, whole-point shifts), v1.78 (gap shift rides on global scale,
  opaque diagnosis nav bar, top fade to 100%, rows 6pt higher, swipe-back
  haptic), v1.77 (avatar cached on disk, 44pt badge fix, richer gap probe),
  v1.76 (panel header shows signed-in user, pinned header/footer, soft fade
  bands, gap text fallback), v1.75 (time sort effective, multi-field sort,
  back gesture no longer grabs switches/sliders, Live Photo fallback when
  author forbids saving) unaffected.
- v1.59 long-press speed on-device test still owed.

## Push/Build

- (filled in after push)
