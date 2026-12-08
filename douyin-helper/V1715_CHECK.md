# DouyinHelper v1.7-15 check (display v1.7-15, control 1.715.0)

Note: this is v1.7-15, not v1.71. File named V1715 to avoid confusion.

## Files received (2026-12-08 19:39 CST)

- `~/workspace/user/files/DouyinHelper-v1.7-15.patch` (74 lines, Tweak.xm + control)
- `~/workspace/user/files/Tweak-e9e8aca5.xm` (19,738 lines, canonical)
- `~/workspace/user/files/control-9bafaeb1.bin` (text control, Version 1.715.0;
  `.bin` is only the phone-upload suffix)

## Base / apply

- Patch base `87c862d` is exactly the v1.7-14 target blob (local v1.7-14
  backup hash-object `87c862df44d1...`).
- `git apply --check` passed; apply to local v1.7-14 is **byte-identical**
  to the uploaded `Tweak-e9e8aca5.xm` (SHA-256 `e9e8aca50288...`).
- Local control is identical to `control-9bafaeb1.bin` (Version 1.715.0,
  not 1.7.15.0).
- Backups: `Tweak.xm.v1714.bak`, `control.v1714.bak`.

## Version

- `DH_PLUGIN_VERSION @"1.7-15"` (line 1293); no `@"1.7-14"` residue anywhere.
- control Version 1.715.0.

## Preservation

- `@interface AWELeftSideBarEntranceView : UIView @end` kept (line 17984).
- v1.70 build fixes kept: `static UIView *dhSortPanelMask` (1682) and the
  `||` with parens watermark-dump condition (16397).
- DHIconTile not re-added (only the v1.67 comment, 1 occurrence).
- No new %hook / %group (91 / 8, same as v1.7-14); pure ObjC/UIKit.

## v1.7-15 changes

1. `DHTightenPublishBarGap` renamed to `DHTightenPublishBarGapCore`; a new
   wrapper keeps the old name and signature, so existing callers are
   untouched.
2. New `DHGapChainHidden` + `kDHGapHiddenTriesKey`: a coming-up video's cell
   is hidden / transparent until it shows. Measuring then found nothing
   ("本视频文字扫 1 个视图，候选 0") and cleared the shift, and nothing
   re-measured once it showed. Now a hidden label waits and retries every
   0.2s via `DHSchedulePublishBarGapWithBar`, capped at 30 tries; the counter
   is cleared once the label becomes visible.
3. Only the on-screen video writes diag lines: the wrapper snapshots
   `dhBarGapProbe` / `dhBarGapProbeRelated` / `dhBarGapProbeCollection`
   before calling Core and restores them when `DHGapOnScreen(label)` is NO.

## Code review (per skill)

- New statics all have callers: Core (called by wrapper), DHGapChainHidden
  (called by wrapper), wrapper (called by `DHSchedulePublishBarGapWithBar`
  at 19481). No unused static function for -Werror to trip on.
- `DHSchedulePublishBarGapWithBar` forward-declared before the wrapper
  (19439) and defined exactly once (19459).
- `DHGapOnScreen` defined at 19164, before the wrapper uses it.
- `objc_getAssociatedObject` / `objc_setAssociatedObject` already used in
  the file (v1.78 `kDHGapBarGapTyKey`); runtime import already present.
- Logos preprocess exit 0; `verify/v1715_full.py` **35/35 passed**.
- v1.7-14 features still present: `DHBarContentSpan`/`DHBarContentSpanAcc`,
  `DHGapWaitSettled` still absent (deleted in v1.7-14), `DHGapCurrentLabel`
  forward decl present.
- No security-check block at start of work.

## Push / Build

- (filled in after push)
