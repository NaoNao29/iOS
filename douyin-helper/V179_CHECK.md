# DouyinHelper v1.79 — check

- Base: v1.78 local (`Tweak.xm` 19,401 lines, `@"1.7-8"`, commit ed852e21, build #179).
- Patch: `~/workspace/user/files/DouyinHelper-v1.79.patch` (189 lines, Tweak.xm + control, base index `2d7e098` = v1.78 target blob).
- Uploaded file: `~/workspace/user/files/Tweak-9475e6a2.xm` (19,457 lines). Control: `~/workspace/user/files/control-990f26d0.bin` (text control, Version 1.79.0; `.bin` is only the phone-upload suffix).
- `git apply --check` passed; apply result **byte-identical** to uploaded file (SHA-256 `9475e6a2783051421cc7c20f55f368bb3cdf7a5fe3100b40f6088710e21f9a76`). Control identical to uploaded `.bin`.
- Version: `DH_PLUGIN_VERSION @"1.7-9"` (display v1.7-9), control 1.79.0, no `@"1.7-8"` residue.
- Keepers: `@interface AWELeftSideBarEntranceView : UIView @end` kept (line 17948); DHIconTile not added back (only the v1.67 comment, 1 occurrence); both v1.70 build fixes present (line 1679 `static UIView *dhSortPanelMask`, line 16362 `||` parenthesised dump condition).
- No new %hook / %group (91 / 8, same as v1.78). Pure ObjC/UIKit — no AwemeCore signature check needed.
- New static functions all have callers: DHGapCellOf (def + 3 calls), DHGapOnScreen (def + 2 calls), DHGapRightColumn (def + 1 call), DHGapSetExtra (def + 5 calls). `kDHBarGapRightKey` declared before use. `DHBarTextOf` (used in the new probe string) already defined at line 18990; `kDHBarGapTyKey` (v1.78) declared at line 889.
- Local Logos preprocess exit 0. `verify/v179_full.py` **40/40 passed**.
- Backups: `Tweak.xm.v178.bak`, `control.v178.bak`.

## What v1.79 changes

1. **Label and bar must belong to the same video.** The full-screen feed cell is the unit. New `DHGapCellOf` climbs to the enclosing UITableViewCell/UICollectionViewCell ≥ 60% of window height; new `DHGapOnScreen` checks the view's midpoint is inside the window. Prefetched neighbour cells (diag: 发布行 y-2024) used to overwrite the visible video's label and pair with its bar — now `DHTightenPublishBarGap` returns early for an off-screen label, roots the search in the label's own cell, requires the known bar / candidates / text hits to be descendants of that cell (probe exclusion reason "不在同一视频"), and `DHSchedulePublishBarGapWithBar` / `DHPublishBarGapFromBar` remember and resolve the label on its own feed cell instead of "the current play VC".
2. **Right-hand button column follows the caption block.** New `DHGapRightColumn` finds the AWEElementStackView right column (avatar / like / comment / share, x > 60% width, height > 120) and `DHGapSetExtra` moves it down by the same `want` as the block; the previous right column is undone when it changes (tracked per label under new key `kDHBarGapRightKey`). Previous-block undo now also goes through `DHGapSetExtra`.
3. **Whole-point shifts.** `want = round(want)` — no back-and-forth on sub-point jitter.
4. **Richer probe string.** Now reports right-column status (跟随/没找到) and the bar's text (`条=%@`).

## Regression

v1.78 (gap shift rides on global scale, opaque diagnosis nav bar, top fade to 100%, rows 6pt higher, swipe-back haptic), v1.77 (avatar cached on disk, 44pt badge fix, richer gap probe), v1.76 (panel header nickname+avatar, pinned header/footer, soft fade bands), v1.75 (time sort works, multi-field sort, swipe-back doesn't grab switches, author-forbidden Live Photo takeover) unchanged. v1.59 long-press speed on-device test still owed.

## Push / Build

(TODO — filled in after push.)
