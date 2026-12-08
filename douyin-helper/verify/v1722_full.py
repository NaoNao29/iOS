#!/usr/bin/env python3
"""v1.7-22 full check: patch base, byte-identity vs user upload, preservation
lines, new-symbol callers, referenced helpers, settings wiring, logos."""
import hashlib
import re
import subprocess
import sys

WS = "/home/hatch/workspace"
LOCAL = f"{WS}/douyin-helper/Tweak.xm"
UPLOADED = f"{WS}/user/files/Tweak-09c1f227.xm"
LOCAL_CTL = f"{WS}/douyin-helper/control"
UP_CTL = f"{WS}/user/files/control-c08705f9.bin"
PATCH = f"{WS}/user/files/DouyinHelper-v1.7-22.patch"
BACKUP = f"{WS}/douyin-helper/Tweak.xm.v1721.bak"

passed = failed = 0


def check(name, ok, detail=""):
    global passed, failed
    if ok:
        passed += 1
        print(f"PASS {name}")
    else:
        failed += 1
        print(f"FAIL {name} {detail}")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


src = open(LOCAL, encoding="utf-8", errors="replace").read()
up = open(UPLOADED, encoding="utf-8", errors="replace").read()
patch = open(PATCH, encoding="utf-8", errors="replace").read()

check("patch base c62831a in header", "index c62831a..45b0236" in patch)
bh = subprocess.run(["git", "hash-object", BACKUP], capture_output=True,
                    text=True, cwd=WS).stdout.strip()
check("backup hash starts c62831a", bh.startswith("c62831a"), bh)

check("Tweak.xm byte-identical to upload", src == up)
check("Tweak.xm sha256 matches upload", sha256(LOCAL) == sha256(UPLOADED))
ctl = open(LOCAL_CTL, encoding="utf-8").read()
upctl = open(UP_CTL, encoding="utf-8").read()
check("control identical to upload", ctl == upctl)

check('version is 1.7-22', '#define DH_PLUGIN_VERSION @"1.7-22"' in src)
check('no @"1.7-21" residue', '@"1.7-21"' not in src)
check("control Version 1.722.0", "Version: 1.722.0" in ctl)

check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile only in v1.67 comment",
      src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("dhSortPanelMask decl intact",
      "static UIView *dhSortPanelMask = nil;" in src)
check("v1.70 watermark-dump || fix intact",
      '(dump.count < 8 && [cn containsString:@"LivePhoto"]) || ' in src)

check("91 %hook", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("8 %group", len(re.findall(r"^%group ", src, re.M)) == 8)

for sym, min_refs in [
        ("DHAdSkipEnabled", 4), ("DHAdSkipDefaultKeywords", 3),
        ("DHAdSkipKeywords", 4), ("DHAdSkipFindPlayer", 2),
        ("DHAdSkipAwemeNear", 2), ("DHAdSkipNumber", 5),
        ("DHAdSkipTick", 2), ("DHAdSkipTimerEnsure", 3),
        ("dhPickAdSkipKeywords", 2), ("dhAdSkipTimer", 3),
        ("dhAdSkipPlayer", 3), ("dhAdSkipDone", 4),
        ("dhAdSkipCount", 3), ("dhAdSkipProbe", 5)]:
    check(f"{sym} refs >= {min_refs}", src.count(sym) >= min_refs,
          f"got {src.count(sym)}")

for sym in ["DHAdProbeOnCentre", "DHAdProbeCollectVCs", "DHValueForAwemeModel",
            "DHValueForKeySafe", "DHAdProbeSafeGet", "DHShowToast",
            "DHKeyWindow", "DHBarTickTimerEnsure", "DHBarTickTimerStop",
            "DHSettingsSwitchCell", "DHSettingsNavCell", "DHRows",
            "DHPrefObject", "DHPrefBool", "DHDefaults", "DHPrefCacheReset"]:
    check(f"helper {sym} exists", sym in src)

check("switch tag 285 -> DouyinHelperAdSkip",
      'case 285: key = @"DouyinHelperAdSkip"; break;' in src)
check("row 11 switch cell tag 285",
      'DHSettingsSwitchCell(tableView, @"跳过插播广告"' in src and
      "DHAdSkipEnabled(), 285)" in src)
check("row 12 keywords nav cell",
      'DHSettingsNavCell(tableView, @"广告章节关键词"' in src)
check("didSelect section 7 row 12 -> dhPickAdSkipKeywords",
      "else if (indexPath.row == 12) [self dhPickAdSkipKeywords];" in src)
check("settings group 插播广告 with rows 11,12",
      '@{@"t": @"插播广告"' in src and "DHRows(7, @[@11, @12])" in src)
check("keywords picker saves DouyinHelperAdSkipKeywords",
      'setObject:text forKey:@"DouyinHelperAdSkipKeywords"' in src)
check("diagnosis line 跳过插播广告",
      "【跳过插播广告】" in src and "dhAdSkipCount" in src)

for frag in ['DHAdProbeSafeGet(aweme, @"chapterList")',
             '@"currentPlaybackTime"', '@"seekToTime:completion:"',
             '@"timestamp"', '@"endTime"', '@"desc"',
             "method_getArgumentType(m, 2, at, sizeof(at))",
             "DHAdSkipTimerEnsure();   // v1.7-22",
             "timerWithTimeInterval:0.7", "end - 0.5",
             "已跳过插播：%@", "dhAdSkipDone"]:
    check(f"skip chain: {frag[:40]}", frag in src)

check("DHAdSkipEnabled defaults NO",
      'if (DHPrefObject(@"DouyinHelperAdSkip") == nil) return NO;' in src)
check("default keywords present",
      "广告 推广 赞助 恰饭 植入 安利 口播 软广 商务合作 品牌合作" in src)

r = subprocess.run([f"{WS}/logos-check/bin/logos.pl", LOCAL],
                   capture_output=True, text=True)
check("logos preprocess exit 0", r.returncode == 0, r.stderr[:200])

print(f"\n{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
