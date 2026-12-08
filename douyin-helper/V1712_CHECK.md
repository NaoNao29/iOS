# DouyinHelper v1.7-12 CHECK (display v1.7-12, control 1.712.0)

User-supplied patch, applied 2026-12-08 08:42 CST.

## Files

- Patch: `~/workspace/user/files/DouyinHelper-v1.7-12.patch` (93 lines,
  Tweak.xm + control)
- Uploaded full file (canonical): `~/workspace/user/files/Tweak-576ceeb9.xm`
  (19,619 lines)
- Uploaded control: `~/workspace/user/files/control-a4ec890b.bin`
  (`.bin` is only a phone-upload suffix; contents are plain-text control,
  Version 1.712.0)
- Local base: v1.7-11 (`Tweak.xm.v1711.bak` / `control.v1711.bak`,
  commit 9fed0e90, build #182)

## Verification (verify/v1712_full.py, 29/29 passed)

- Patch base `7f1c60f` is exactly the v1.7-11 target blob; `git apply --check`
  clean; apply result byte-identical to uploaded `Tweak-576ceeb9.xm`
  (SHA-256 `576ceeb91ff70b8da01c335cae8553e4437ad000edd86226b993ae6aaf73450c`);
  control identical to `control-a4ec890b.bin`.
- Version: `DH_PLUGIN_VERSION @"1.7-12"`, no `@"1.7-11"` residue;
  control Version 1.712.0.
- Preservation: `@interface AWELeftSideBarEntranceView : UIView @end`
  kept at line 17984; DHIconTile not re-added (only the v1.67 comment,
  1 occurrence); both v1.70 build fixes present (`static UIView
  *dhSortPanelMask` line 1682; `||` with parens around the `&&`
  expression line 16397).
- No new %hook / %group (91 / 8, same as v1.7-11); pure ObjC/UIKit,
  no AwemeCore signature check needed.
- New code review:
  - `DHGapBarReallyVisible` (19200) defined after `DHBarContentTop`
    (19181), which it calls; used at 19267 (candidate filter, both
    v0 and v) and 19295 (text-hit path). All variables in scope
    (`v0`, `gapCell`, `win`).
  - `DHBlockContentBottom` (19214) recursive, used at 19333;
    `block` is defined at ~19305 (`UIView *block = nil;`) before use;
    `barTop` defined earlier in the function.
  - No unused static functions (both new functions have callers).
- Local logos preprocess exit 0.

## v1.7-12 changes (user patch)

1. **Hidden bars don't count** (item 1): new `DHGapBarReallyVisible` —
   a bar kept in the tree under a hidden / transparent container
   (videos with no 相关搜索 / 合集) is not a bar. Walks up to the cell
   requiring every ancestor shown (not hidden, alpha >= 0.05,
   layer.opacity >= 0.05); frame in window must be >= 20x8 and
   intersect the window; a UILabel bar needs non-empty text; otherwise
   it needs no subviews or a reachable content top via
   `DHBarContentTop`. Candidates failing this are recorded with the
   exclusion reason " 不可见"; the text-hit path requires it too.
2. **Gap measured from the block's lowest visible text line** (item 2):
   new `DHBlockContentBottom` — the caption block can hold more lines
   under the publish line (作者声明 etc.); the gap is measured from
   the lowest visible text line of the block, not from the publish
   label. Only lines above the bar count
   (`blockBottom < barTop + shift + 2`); leaves taller than 60pt are
   treated as backgrounds, not text lines.

## Regression

v1.7-11 (gap re-measure on current video, liquid-glass capsules, sweep
perf), v1.7-10 (gap probe split by related/collection, content-top
measurement), v1.79 (same-video label/bar pairing, right column
follows block, whole-point shifts), v1.78 (gap shift rides on global
scale, opaque diagnosis nav bar, top fade to 100%, rows 6pt higher,
swipe-back haptic), v1.77 (avatar cached on disk, 44pt badge fix),
v1.76 (panel header nickname+avatar, pinned header/footer, soft fade
bands), v1.75 (time sort really works, multi-field sort, back gesture
doesn't grab switches, Live Photo fallback when author forbids saving)
unaffected. v1.59 long-press speed on-device test still owed.

## Push / Build

(to be filled after push)
