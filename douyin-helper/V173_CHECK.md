# v1.73 check notes

- Date: 2026-12-07 03:0x CST. User's own patch: `~/workspace/user/files/DouyinHelper-v1.73.patch` (263 lines, Tweak.xm + control) + already-patched `~/workspace/user/files/Tweak-bb8d5112.xm` (19,049 lines) + `~/workspace/user/files/control.bin` (plain-text control despite the .bin suffix, Version 1.73.0).
- Base: local v1.70 (18,932 lines, `@"1.7-0"`, control 1.70.0, commit 840f86f9, build #173).
- Version jump: 1.70 -> 1.73 in one patch (v1.71 + v1.73 content in the patch comments; no v1.7-2 marker appears anywhere — the patch comments only tag v1.7-1 and v1.7-3).
- Patch base index a91ca33: `git apply --check` against local v1.70 PASSED, and the apply result is byte-identical to the uploaded Tweak-bb8d5112.xm (SHA-256 bb8d51124ec1dce4d035e6948c114a2ff411077e4b708a9c78dde79bb13ed075). Control apply result identical to control.bin (Version 1.73.0). No conflict, no merge needed — the user's patch base already contains the v1.70 state.
- Two v1.70 build fixes RETAINED in the uploaded file (verified, not lost):
  - 1678: `static UIView *dhSortPanelMask = nil;` (UIView, not UIButton — #171 fix).
  - 16102: `if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) || ...` (`||` + parens — #171/#172 fixes).
- `@interface AWELeftSideBarEntranceView : UIView @end` retained at 17645.
- DHIconTile NOT added back (only the v1.67 comment at 2788).
- New %hook blocks: 2 (89 -> 91; %group still 8). Both are Apple system classes, NOT Douyin classes, so no AwemeCore binary check applies:
  - `%hook NSURLSession` (18919): dataTaskWithRequest:completionHandler:, downloadTaskWithRequest:completionHandler:, dataTaskWithRequest:, downloadTaskWithRequest: — standard Foundation signatures; completionHandler declared as (id), safe.
  - `%hook AVAssetExportSession` (18933): exportAsynchronouslyWithCompletionHandler: — standard AVFoundation signature.
- No new Douyin-class hooks; no new %group.
- Local logos preprocess exit 0 (logos.pl, no type check — build machine is the real check).
- verify/v173_full.py: 20 checks, all pass.

## v1.71–v1.73 changes (from the patch)

v1.7-1 (share live-photo no-watermark, diagnosis + robustness):
1. `dhShareLiveURLLog` + `DHShareLiveRewriteRequest`: while armed (45 s after tapping 实况照片）, log what NSURLSession fetches (host + path truncated to 60 + query keys, max 8 entries) and rewrite known watermark addresses to clean ones (`/playwm/` -> `/play/`, `watermark=1` -> `watermark=0`); a rewrite counts as a hit (`NSURLSession.水印地址改写`). New diagnostic line「实况期间请求」.
2. `%hook AVAssetExportSession`: while armed, drop the CoreAnimation overlay (logo layer) from an export composition (`animationTool = nil`); record hit or "有合成无叠加层"/"无合成". Douyin's own flow otherwise untouched.
3. forbid fix: `forbidWatermark` / `shouldForbidWartermark` mean "no watermark" when YES; v1.7-0 returned NO there (which asked for the watermark). Now int getters return `forbid ? 1 : 0`, BOOL getters `forbid ? YES : NO`.
4. Watermark scan also matches the typo spelling "wartermark" in selector names.
5. Two-finger gesture: a share panel closed by 实况照片 / save never gives the feed a viewDidAppear, so `dhBarFeedVisible` stayed NO. Now, if the flag is NO, re-check whether the feed VC (`AWEFeedTableViewController`) is loaded, in the window, and under the finger's hit point; if so, `DHBarFeedVisibilityChanged(YES)`.
6. `DHTightenPublishBarGap` rework: knownBar no longer needs to be a descendant of the play VC's view (just in-window + not hidden); if no candidates, fall back to a whole-window sweep; bar selection now skips the label itself/descendants, requires the bar top within labelBottom-80..+200 and horizontal overlap with the label; the block to move is now the highest label ancestor that does not contain the bar and is no taller than 45% of screen height (stops at cell/scroll view).

v1.7-3 (panel card corners):
7. `DHFixedCornerClipView`: iOS 26 glass draws itself as a capsule whatever the layer radius says. A plain clip view with a fixed radius holds the glass, and the glass is made much taller than the row (capsule ends far outside the clip), so only its straight middle shows — a rounded rectangle. Radius re-applied on every layout in case the cell resets it.
8. `DHPanelCardBackgroundViewR`: when style==1 && radius>=0, wrap the glass in the clip view (+ 0.5pt border, white 0.28 alpha); when style==1 && radius<0, keep the old plain effect view (list rows pass 14 so they are not capsules; radius<0 = style default).

## Test list for the user

- Share a live photo: check the diagnostic「实况期间请求」line shows the fetched URLs and whether any were marked「已改无水印」; saved live photo should have no watermark (the forbid fix is the actual behaviour change — v1.7-0 had it backwards for forbid* getters).
- Two-finger long press on the feed right after closing a share panel via 实况照片 / save: settings should still open (previously the flag stayed NO).
- Publish line / related-search bar gap: same test as v1.70 (bar below the publish line, gap tightened); the rework should also find bars that are not inside the play VC's view.
- Panel cards: list rows should be rounded rectangles, not capsules, on iOS 26 glass; radius<0 (style default) rows unchanged.
- Regression: v1.70 (sort outside catcher, DHSetFixedCorners, live-watermark per-hook hits, gap probe lines), v1.69 (fullscreen entry 3-state, card radii, back gesture), v1.68 (sort 6 modes glass popover, compact panel); v1.59 long-press speed on-device test still owed.
