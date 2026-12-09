#!/usr/bin/env python3
"""v1.7-23 full check: patch applies to local v1.7-22, result == uploaded file,
version/control, preservation lines, deleted-symbol zero refs, new-symbol callers,
ad-skip + parse-API survival, hook/group balance, logos preprocess."""
import hashlib
import os
import re
import subprocess
import sys

HOME = os.path.expanduser("~")
WS = os.path.join(HOME, "workspace")
NEW = os.path.join(WS, "user/files/Tweak-cf1d093c.xm")
OLD = os.path.join(WS, "douyin-helper/Tweak.xm.v1722.bak")
CUR = os.path.join(WS, "douyin-helper/Tweak.xm")
NEWCTL = os.path.join(WS, "user/files/control-91872742.bin")
CURCTL = os.path.join(WS, "douyin-helper/control")
PATCH = os.path.join(WS, "user/files/DouyinHelper-v1.7-23.patch")
LOGOS = os.path.join(WS, "logos-check/bin/logos.pl")

passed = failed = 0


def check(name, ok, detail=""):
    global passed, failed
    if ok:
        passed += 1
        print(f"PASS {name} {detail}")
    else:
        failed += 1
        print(f"FAIL {name} {detail}")


def read(p):
    with open(p, encoding="utf-8", errors="replace") as f:
        return f.read()


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


new = read(NEW)
old = read(OLD)
cur = read(CUR)
patch = read(PATCH)

# 1. patch base is v1.7-22
check("patch base is v1.7-22 blob", "index 45b0236..c" in patch or "45b0236" in patch)
check("patch targets v1.7-23", 'DH_PLUGIN_VERSION @"1.7-23"' in patch)
check("old local is v1.7-22", '#define DH_PLUGIN_VERSION @"1.7-22"' in old)
check("new file is v1.7-23", '#define DH_PLUGIN_VERSION @"1.7-23"' in new)
check("no v1.7-22 version define left",
      '#define DH_PLUGIN_VERSION @"1.7-22"' not in new)
check("new file line count", new.count("\n") == 19076,
      f"got {new.count(chr(10))}")
check("old file line count", old.count("\n") == 20207,
      f"got {old.count(chr(10))}")
check("net shrink 1131 lines", old.count("\n") - new.count("\n") == 1131)

# 2. control
newctl = read(NEWCTL)
check("control version 1.723.0", "Version: 1.723.0" in newctl)
check("control package", "Package: com.naonao.douyinhelper" in newctl)

# 3. preservation lines (v1.66 / v1.70)
check("@interface AWELeftSideBarEntranceView kept",
      "@interface AWELeftSideBarEntranceView : UIView @end" in new)
check("DHIconTile not back (1 comment hit only)",
      new.count("DHIconTile") == 1)
check("v1.70 fix dhSortPanelMask decl",
      "static UIView *dhSortPanelMask" in new)
check("v1.70 fix watermark-dump || parens",
      '(dump.count < 8 && [cn containsString:@"LivePhoto"]) ||' in new)

# 4. deleted symbols: zero remaining refs in new file
deleted = [
    "DHReadReceiptProbeReport", "DHReadProbeInitIfNeeded",
    "DHNoteReadReceiptProbe", "DHNoteReadReceiptNetURL",
    "dhReadProbeCounts", "dhReadProbeTimes", "dhReadProbeNetURLs",
    "dhReadProbeLock", "dhReadProbeInstall",
    "DHAdProbeNameHit", "DHAdProbeValue", "DHAdProbeProps",
    "DHAdProbeMethods", "DHAdProbeCollectSliders",
    "DHAdSkipProbeBuild", "DHAdSkipProbeTick", "DHAdSkipProbeReport",
    "DHAdProbeBlocked", "DHAdProbeMark", "dhAdProbeCache",
    "dhAdProbeCacheId", "DHAdProbeSafeGet", "DHAdProbeOnCentre",
    "DHAdProbeCollectVCs",
]
for s in deleted:
    check(f"deleted symbol gone: {s}", s not in new)

# 5. record-only read-receipt hooks gone, block kept
check("TIMX runTask block kept",
      "runTaskWithTaskId:" in new and "DHBlockChatReadReceiptEnabled()" in new)
check("TIMX addTask probe hook gone",
      "addTask:(id)task withId:" not in new)
check("NewMsg probe hooks gone (only comments + target list left)",
      "- (void)markConversationRead" not in new
      and "%hook AWEIMNewMessageDataController" not in new
      and "%hook IESIMMessageDataManager" not in new
      and "%hook BDECPigeonClient" not in new
      and "- (void)markAllMessagesAsReadInConversation:" not in new)
check("pigeon send block kept (not the deleted probe hook)",
      "sendReadMesssageInConversation:" in new
      and "sendConversationAllReadMesssageWithBizConversationID:" in new)
check("DHG32 group still exists", "%group DHG32" in new)
check("%init(DHG32) still runs", "%init(DHG32)" in new)
check("DHG32 is the only remaining group mention of read-receipt probe",
      new.count("DHG32") == 2)

# 6. renamed probe helpers (used by skip)
renamed = {
    "DHAdSkipSafeGet": 2, "DHAdSkipOnCentre": 3, "DHAdSkipCollectVCs": 4,
}
for s, want in renamed.items():
    check(f"renamed helper {s} present ({want})", new.count(s) == want,
          f"got {new.count(s)}")
check("DHAdSkipSafeGet called in DHAdSkipTick",
      'DHAdSkipSafeGet(aweme, @"chapterList")' in new)

# 7. new v1.7-23 symbols have callers
check("DHAdSkipTimes defined + used", new.count("DHAdSkipTimes") >= 3,
      f"count={new.count('DHAdSkipTimes')}")
check("DHAdSkipTimes default 1",
      "MAX(0, [v integerValue]) : 1" in new or
      "? MAX(0, [v integerValue]) : 1" in new)
check("DHAdSkipTimesName used in diag + settings",
      new.count("DHAdSkipTimesName") == 3)
check("dhPickAdSkipTimes defined + called",
      new.count("dhPickAdSkipTimes") == 2)
check("row 13 in ad group", "DHRows(7, @[@11, @12, @13])" in new)
check("row 13 nav cell returns early",
      'if (indexPath.row == 13) {   // v1.7-23' in new)
check("row 13 didSelect", "else if (indexPath.row == 13) [self dhPickAdSkipTimes];" in new)
check("ad-skip diag line has per-segment count",
      "每段 %@，已跳 %ld 次" in new)
check("probe diag section removed", "插播广告探查" not in new)

# 8. v1.7-22 ad skip + v1.7-19 parse API survive
for s in ["DHAdSkipEnabled", "DHAdSkipTick", "DHAdSkipTimerEnsure",
          "DHAdSkipFindPlayer", "DHAdSkipAwemeNear", "dhAdSkipDone",
          "DHParseAPIPrefix", "DHAPISave", "DHAPISaveVideoURL",
          "DHAdSkipKeywords", "DHAdSkipDefaultKeywords"]:
    check(f"surviving feature symbol: {s}", s in new)
check("dhAdSkipDone is dict (segment -> times)",
      "NSMutableDictionary<NSString *, NSNumber *> *dhAdSkipDone" in new)
check("skip limit logic", "if (limit > 0 && done >= limit) return;" in new)

# 9. hook/group balance
hooks = len(re.findall(r"^%hook ", new, re.M))
ends = len(re.findall(r"^%end", new, re.M))
groups = len(re.findall(r"^%group ", new, re.M))
check("hooks 91 -> 87 (4 record-only probe hooks removed)",
      hooks == 87, f"got {hooks}")
check("groups still 8", groups == 8, f"got {groups}")
check("%end == hooks + groups", ends == hooks + groups,
      f"ends={ends} hooks={hooks} groups={groups}")

# 10. apply result == uploaded file (done by caller; re-verify sha here)
applied = "/tmp/v1723apply/douyin-helper/Tweak.xm"
if os.path.exists(applied):
    check("apply result == uploaded Tweak.xm",
          sha(applied) == sha(NEW), sha(NEW)[:12])
    check("apply result control == uploaded control",
          sha("/tmp/v1723apply/douyin-helper/control") == sha(NEWCTL))
else:
    check("apply result exists", False)

# 11. logos preprocess
r = subprocess.run([LOGOS, NEW], capture_output=True, text=True)
check("logos preprocess exit 0", r.returncode == 0, r.stderr[:200])

print(f"\n{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
