# DouyinHelper v1.7-16 check (display v1.7-16, control 1.716.0)

- User-supplied patch: `~/workspace/user/files/DouyinHelper-v1.7-16.patch`
  (122 lines, Tweak.xm + control), base index `f77694a..4353730`.
- Uploaded full file: `~/workspace/user/files/Tweak-d8a1c750.xm`
  (19,777 lines, `DH_PLUGIN_VERSION @"1.7-16"`).
- Uploaded control: `~/workspace/user/files/control-fe731ac2.bin`
  (`.bin` is only the phone-upload suffix; content is plain-text control,
  Version: 1.716.0 — used as-is, NOT 1.7.16.0).
- Local base: v1.7-15 (`douyin-helper/Tweak.xm`, 19,738 lines, `@"1.7-15"`,
  control 1.715.0, commit 5867ef21, build #188 run 48052005369,
  artifact 16163257101, verified and delivered).

## Verification

- Backups made: `Tweak.xm.v1715.bak`, `control.v1715.bak`.
- `git apply --check` passes; apply to the v1.7-15 backup is byte-identical
  to the uploaded `Tweak-d8a1c750.xm` (SHA-256 `d8a1c7506227…`); local
  `Tweak.xm` and `control` are byte-identical to the uploads. Uploaded
  file is canonical; no diffs to reconcile.
- Patch base `f77694a` is exactly the v1.7-15 target blob
  (`git hash-object` on the backup starts with `f77694a`).
- Version: `DH_PLUGIN_VERSION @"1.7-16"`, no `@"1.7-15"` residue;
  control `Version: 1.716.0`, no `1.7.16.0`.
- Preservation: `@interface AWELeftSideBarEntranceView : UIView @end`
  kept at line 17984; `DHIconTile` not re-added (only the v1.67 comment,
  1 hit); both v1.70 build fixes kept (`static UIView *dhSortPanelMask`
  line 1682, `||` with parens watermark-dump condition line 16397).
- No new `%hook` / `%group` (91 / 8, unchanged; only line shifts), pure
  ObjC/UIKit code — no AwemeCore signature check needed.
- New `DHGapCellAtRest` (19289) has one caller (19330, the `rest`
  computation); `kDHGapRestTriesKey` declared 19287, used 4 times;
  `DHSchedulePublishBarGapWithBar` forward-declared at 19288 (and again
  19478) before its use in the retry block, defined exactly once (19498);
  `DHGapOnScreen` (19164) defined before use. No unused static function.
- Local logos preprocess exits 0.
- `verify/v1716_full.py`: **42/42 passed**.

## What v1.7-16 changes (user's patch)

1. **Bar not always inside the video's own cell** (diag: 本视频文字扫
   116 个视图，含“相关搜索” 0 个): new `DHGapCellAtRest(cell, win)` —
   NO while the enclosing scroll view is dragging/decelerating, and the
   cell's top must sit within ±10% of the window height.
2. **Once the current video is at rest on screen, look in the whole
   window**: `rest = gapCell && DHGapOnScreen(label) &&
   DHGapCellAtRest(gapCell, win)`; the window-wide sweep now also runs
   when `rest`, and the text fallback starts from all windows instead of
   the cell only.
3. **A neighbour's bar never pairs**: when `rest` and a candidate is
   outside the cell, it must really intersect the window
   (`CGRectIntersectsRect(CGRectInset(win.bounds, 0, 1), wf)`), else it
   is rejected as “不在屏上”. The old “不在同一视频” rejection is
   skipped when `rest`.
4. **Still-moving video waits and retries**: if no bar, has a cell, not
   at rest, and the label is on screen, retry every 0.15 s (up to 30
   times) via `DHSchedulePublishBarGapWithBar`; counter
   (`kDHGapRestTriesKey`) is cleared once it rests or is exhausted.
   Diagnostic label now says “全窗” when the sweep was window-wide.
5. v1.7-15 (hidden video waits/retries, on-screen-only diag),
   v1.7-14 (measure inside the cell, text-only block bottom, narrow
   content-span guard, DHGapWaitSettled deleted) and earlier gap work
   are untouched.

## Push / Build

- (filled in after push)
