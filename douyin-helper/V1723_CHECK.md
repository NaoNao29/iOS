# DouyinHelper v1.7-23 check

- Source: user patch `~/workspace/user/files/DouyinHelper-v1.7-23.patch`
(1,444 lines, 92.5 KB), uploaded full file
`~/workspace/user/files/Tweak-cf1d093c.xm`, control
`~/workspace/user/files/control-91872742.bin` (content is plain-text
control, Version 1.723.0; `.bin` is only the phone-upload suffix).
- Base: patch `index 45b0236..` = v1.7-22 target blob. `git apply --check`
passes; apply onto local v1.7-22 is **byte-identical** to the uploaded
`Tweak-cf1d093c.xm` (SHA-256 `cf1d093c9b41…`); control identical to
`control-91872742.bin`. Uploaded file is canonical (no diff to resolve).
- Version: `#define DH_PLUGIN_VERSION @"1.7-23"` (line 432), display
v1.7-23; no `@"1.7-22"` define left. control Version 1.723.0.
- Size: 20,207 → 19,076 lines (−1,131). Backups kept:
`Tweak.xm.v1722.bak`, `control.v1722.bak`.

## Change classification

### 1. Comment deletion (bulk of the −1,131)

- File-top v1.37 comment header (~858 lines, from line 10) replaced by a
10-line header: version history lives in git; inline comments explain
why each hook exists.
- DHG32 / read-receipt comment blocks trimmed to a 3-line summary.
- Ad-probe section header comments trimmed when the probe code was
renamed to skip helpers.

### 2. Dead-code deletion (all verified: 0 remaining references)

Read-receipt probe (v1.34, record-only; the v1.36 block is kept):

- `DHReadReceiptProbeReport`, `DHReadProbeInitIfNeeded`,
`DHNoteReadReceiptProbe`, `DHNoteReadReceiptNetURL`,
`dhReadProbeCounts`, `dhReadProbeTimes`, `dhReadProbeNetURLs`,
`dhReadProbeLock`, `dhReadProbeInstall` (fwd decl, vars, definition,
both diagnostic lines, both `AWENetworkService` post/get probe calls).
- Record-only hooks in `%group DHG32`: `TIMX addTask:withId:`,
`AWEIMNewMessageDataController` (5 methods),
`IESIMMessageDataManager` (2 methods),
`BDECPigeonConversationManager markAllMessagesAsReadInConversation:`
(probe), `BDECPigeonClient` (2 methods). %hook count 91 → 87.
- Kept: `TIMX runTaskWithTaskId:` block, pigeon send blocks
(`sendReadMesssageInConversation:`,
`sendConversationAllReadMesssageWithBizConversationID:`),
`%group DHG32` + `%init(DHG32)` (simplified to one try/catch line).
The remaining `markConversationRead` / `markAllMessagesAsRead…`
hits are comments only, plus class names in the `DHHookTargetNames`
diagnostic list.

In-video ad probe (v1.7-19–v1.7-21, superseded by the v1.7-22 skip):

- `DHAdProbeNameHit`, `DHAdProbeValue`, `DHAdProbeProps`,
`DHAdProbeMethods`, `DHAdProbeCollectSliders`,
`DHAdSkipProbeBuild`, `DHAdSkipProbeTick`, `DHAdSkipProbeReport`,
`DHAdProbeBlocked`, `DHAdProbeMark`, `dhAdProbeCache`,
`dhAdProbeCacheId`, and the diagnostic `` section
(fwd decl + try/catch call). The `DHAdSkipProbeTick()` call in
`DHBarTickTimerEnsure` is gone with it.
- Note: the v1.7-21 crash-guard flag `DouyinHelperAdProbeRunning` is
now orphaned in NSUserDefaults (nothing reads it any more); harmless.

### 3. Functional changes

- **Per-segment skip limit** (the only user-facing change): new
`DHAdSkipTimes()` (pref `DouyinHelperAdSkipTimes`, default 1, 0 =
every time, clamped 0–99 on save) and `DHAdSkipTimesName()`
("每次都跳" / "N 次"). `dhAdSkipDone` changed from
`NSMutableSet` to `NSMutableDictionary<NSString *, NSNumber *>`
(segment key `awemeId#start` → times skipped); `DHAdSkipTick`
returns without seeking once `done >= limit` (limit 0 = unlimited).
Diagnostic `` line now shows 每段次数. Settings:
new row 13 "每段跳过次数" (`DHRows(7, @[@11, @12, @13])`), nav cell
returns early before the generic `titles[i]` fallback, `didSelect`
row 13 → new `dhPickAdSkipTimes` (number-pad alert, empty = delete
pref = default 1). Default 1 preserves the v1.7-22 "once per
segment" behaviour.
- **Probe helpers renamed to skip helpers** (same bodies, new names):
`DHAdProbeSafeGet` → `DHAdSkipSafeGet` (still the only reader of
`aweme.chapterList`), `DHAdProbeOnCentre` → `DHAdSkipOnCentre`,
`DHAdProbeCollectVCs` → `DHAdSkipCollectVCs`. All call sites updated
(`DHAdSkipFindPlayer`, `DHAdSkipTick`).

## Preservation / survival checks

- `@interface AWELeftSideBarEntranceView: UIView @end` kept (line
17385). DHIconTile not back (1 hit = v1.67 comment).
- v1.70 build fixes kept: line 813 `static UIView *dhSortPanelMask`,
line 15800 watermark-dump `||` with parens around `&&`.
- v1.7-22 ad skip intact: `DHAdSkipEnabled`, `DHAdSkipTick`,
`DHAdSkipTimerEnsure`, `DHAdSkipFindPlayer`, `DHAdSkipAwemeNear`,
`DHAdSkipKeywords`, `DHAdSkipDefaultKeywords`.
- v1.7-19 parse API intact: `DHParseAPIPrefix`, `DHAPISave`,
`DHAPISaveVideoURL`, `DHAPISaveImageURLs`.
- New symbols all have callers: `DHAdSkipTimes` (7 hits),
`DHAdSkipTimesName` (3), `dhPickAdSkipTimes` (2),
`DHAdSkipSafeGet` (2), `DHAdSkipOnCentre` (3),
`DHAdSkipCollectVCs` (4). No new %hook / %group (87 / 8).
- %end balance: 87 hooks + 8 groups = 95 %end.
- Local Logos preprocess exit 0 (19,104 lines out).
- `verify/v1723_full.py`: **77/77 passed** (two script-counting fixes
during the run were script bugs, not code: wc -l line-count
semantics, and a `markAllMessagesAsReadInConversation:` check that
matched comment lines — the remaining hook is the intentional
v1.33 pigeon send block, verified separately).

## Push / Build

(TODO after push)
