# DouyinHelper v1.52 — check notes

## Baseline
v1.51 (Tweak.xm 15,913 lines, control 1.51.0). Result: Tweak.xm 16,123 lines (+210), control 1.52.0.

## What changed (user 2026-12-06 12:43 + 12:45)

### 1. Related-search / collection bar background transparency (doc "4. 背景透明的实现")
- Only the doc's method: subtree walk + backdrop test + clear/restore + skip UIControl + switch + diagnostic. v1.39–v1.50 probe set (ancestor chain, three-frame, height, behind-sibling, pixel probes, DHBar*) stays deleted — none of it came back.
- `DYRelatedBarViewIsBackdrop(v)`: bg visible (alpha > 0.01) AND one of: has subviews (container) / has attributedText (label capsule) / blank view covering a visible sibling's centre point. Separator dots fail all three and stay.
- `DYRelatedBarClearBackground(v)`: saves the original colour in an associated object (`static char kDHRelatedBarOrigColorKey`, same pattern as kDHDownloadBatchKey; nil saved as NSNull), sets clearColor, records the view in the weak table `gDYRelatedBarClearedViews`, sets `gDYRelatedBarEverApplied = YES`. A re-clear keeps the first saved original.
- `DYRelatedBarRestoreAll()`: restores only views whose colour is still clearColor (never overwrites a Douyin repaint), clears the associations, resets the ever-applied flag, returns the restored count.
- Walk `DHRelatedBarClearSubtree` (depth ≤ 4): UIControl subtrees skipped entirely (collection bar's "下一集" DUXButton untouched) and counted; only backgroundColor is ever touched — images (`_backgroundImageView`) are never cleared, so if the grey is an image this clears 0 views and the diagnostic says so.
- Hooks: `layoutSubviews` + `didMoveToWindow` on `AWEFeedBottomBarRelatedSearchTipView` and `AWEFeedBottomBarTipView` (both UIView-inherited, v16@0:8 — the same methods the v1.39–v1.50 code hooked on these classes and ran on-device; the ad-bar class's own method table was re-checked with dh_method_enc.py: 41 instance methods, incl. configureUI v16@0:8, bgColor @16@0:8; layoutSubviews/didMoveToWindow are inherited from UIView). Switch ON: clear pass. Switch OFF: if ever applied, restore pass on the next bar layout (per the doc). Collection bar only clears when titleLabel contains 合集 (AWEFeedBottomBarTipView is the generic tip class); seen-counts count distinct instances via __weak last-bar pointers.
- Switch: section 11 (界面精简） row 3, tag 279, key `DouyinHelperRelatedBarTransparent`, default ON (`DHRelatedBarTransparentEnabled`, same nil-means-default pattern as DHShareHideEnabled). Section 11 rows 3 → 4; didSelect guarded so row 3 does not open the comment-menu subpage; footer notes the switch.
- Diagnostic (new section 【相关搜索/合集背景透明】): switch state, ad bar seen/cleared, collection bar seen/cleared (notes "只清颜色，不清背景图"), currently still cleared (weak-table size), restored total, UIControls skipped in the last pass, up to 5 sample class names. Throttled by design: the walk is the bar subtree only (depth ≤ 4), and views already cleared fail the alpha test immediately, so steady-state passes cost ~20 trivial checks; no full-window scan, no per-layout logging.

### 2. Settings version display follows the version (user 2026-12-06 12:45)
- The About page "版本" row and the three footers (main menu, About, section 10) used hardcoded `v1.51` strings. All four now read `DH_PLUGIN_VERSION` (the same single source the diagnostic header has used since v1.27). Next bump changes the display automatically. control Version and DH_PLUGIN_VERSION both 1.52.0.

## Verification (local, before push)
- Edit script `verify/v152_edit.py` (all replacements assert exactly 1 occurrence); run: OK, 15,913 → 16,123 lines (+210).
- `perl ~/workspace/logos-check/bin/logos.pl Tweak.xm`: exit 0, 16,151 output lines.
- Brace balance: `{` 2393 = `}` 2393; `[` 4006 = `]` 4006. Paren count 10306/10307 — same ±1 offset as the v1.51 baseline (10167/10168, a paren inside a string/comment); the change adds exactly +139/+139.
- Every new static symbol has a caller (grep counts ≥ 2; no dead statics).
- No hardcoded `v1.51` left in user-visible strings (grep `@"v1.51"` / `v1.51 ·` empty). File header comment "DouyinHelper v1.37" left alone (historical comment, not user-visible).
- Untouched: sorting, share, gestures, read-receipt TIMX block, sticker GIF, black block, profile tabs, fullscreen/live lift, capsule code, deleted blue-text/clown/publish-style (not restored).
- Encoding notes: `handleLongPressFastSpeedStart:` etc. untouched; new hooks are UIView-inherited methods already proven on these classes in v1.39–v1.50.

## Build
- (filled after push)
