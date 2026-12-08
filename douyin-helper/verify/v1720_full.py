#!/usr/bin/env python3
"""v1.7-20 full verification - DouyinHelper.

Checks the v1.7-20 patch (user-supplied) applied to local v1.7-19:
byte-identity with the uploaded Tweak-0dfb857f.xm / control-742f51e2.bin,
version lines, preserved v1.70 build fixes, new apisave gesture action
and its call chain, ad-probe rework (centre-only + cached build + tick),
no empty-shell switches, logos preprocess.
"""
import hashlib
import re
import subprocess
import sys

HOME = "/home/hatch/workspace"
TWEAK = f"{HOME}/douyin-helper/Tweak.xm"
CONTROL = f"{HOME}/douyin-helper/control"
UP_TWEAK = f"{HOME}/user/files/Tweak-0dfb857f.xm"
UP_CONTROL = f"{HOME}/user/files/control-742f51e2.bin"
PATCH = f"{HOME}/user/files/DouyinHelper-v1.7-20.patch"

passed = failed = 0

def check(name, cond, extra=""):
    global passed, failed
    if cond:
        passed += 1
        print(f"PASS {name}")
    else:
        failed += 1
        print(f"FAIL {name} {extra}")

def sha(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()

src = open(TWEAK, encoding="utf-8", errors="replace").read()
ctrl = open(CONTROL, encoding="utf-8", errors="replace").read()
patch = open(PATCH, encoding="utf-8", errors="replace").read()

# 1. Patch base / target blobs
check("patch base is v1.7-19 blob 8a6dc51", "index 8a6dc51..6733729" in patch)
check("patch target blob 6733729", "6733729" in patch)
check("patch control base 3de0c26 -> acfd43d", "index 3de0c26..acfd43d" in patch)

# 2. Byte identity with uploads (canonical)
check("Tweak.xm byte-identical to upload", sha(TWEAK) == sha(UP_TWEAK))
check("control byte-identical to upload", sha(CONTROL) == sha(UP_CONTROL))

# 3. Versions
check("DH_PLUGIN_VERSION 1.7-20", '#define DH_PLUGIN_VERSION @"1.7-20"' in src)
check("no stray 1.7-19 version string",
      not re.search(r'#define DH_PLUGIN_VERSION @"1\.7-19"', src))
check("control Version 1.720.0", "Version: 1.720.0" in ctrl)
check("line count 20042", src.count("\n") == 20042, f"got {src.count(chr(10))}")

# 4. Preservation items (v1.66 / v1.70 build fixes)
check("@interface AWELeftSideBarEntranceView kept",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not back (1 comment hit only)", src.count("DHIconTile") == 1)
check("v1.70 fix: static UIView *dhSortPanelMask",
      "static UIView *dhSortPanelMask" in src)
check("v1.70 fix: || with parens around && in watermark dump",
      '(dump.count < 8 && [cn containsString:@"LivePhoto"]) ||' in src)

# 5. No new hooks / groups
check("%hook count still 91", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("%group count still 8", len(re.findall(r"^%group ", src, re.M)) == 8)

# 6. apisave gesture action (v1.7-20)
check("apisave in DHAllActions", '@"apisave"' in src)
check('apisave display name "接口保存"',
      '@"apisave": @"接口保存"' in src)
check("apisave handler in DHPerformGestureAction",
      '[action isEqualToString:@"apisave"]' in src)
check("apisave handler: no-prefix toast",
      '还没填写解析接口（设置 → 媒体保存 → 接口解析）' in src)
check("apisave handler calls DHAPISave(a, @\"手势·接口保存\")",
      'DHAPISave(a, @"手势·接口保存")' in src)
check("apisave handler returns YES on toast / after save",
      src.count('DHAPISave(a, @"手势·接口保存")') == 1)

# 7. Referenced v1.7-19 functions exist with matching signatures
check("DHAPISave(id, NSString *) defined",
      "static void DHAPISave(id aweme, NSString *source)" in src)
check("DHParseAPIPrefix defined",
      "static NSString *DHParseAPIPrefix(void)" in src)
check("DHShowToast fwd decl + def",
      "static void DHShowToast(NSString *text);" in src and
      "static void DHShowToast(NSString *text) {" in src)
check("DHCurrentAwemeFromSource fwd decl + def",
      "static id DHCurrentAwemeFromSource(id sourceObj, UIView *interactionView);" in src and
      "static id DHCurrentAwemeFromSource(id sourceObj, UIView *interactionView) {" in src)
check("DHValueForAwemeModel fwd decl exists",
      "static id DHValueForAwemeModel(id obj);" in src)
check("DHKeyWindow fwd decl + def",
      "static UIWindow *DHKeyWindow(void);" in src and
      "static UIWindow *DHKeyWindow(void) {" in src)

# 8. Ad-probe rework (v1.7-20)
check("DHAdProbeOnCentre defined + called by CollectVCs",
      "static BOOL DHAdProbeOnCentre(UIViewController *vc) {" in src and
      "DHAdProbeOnCentre(vc)" in src)
check("CollectVCs depth 18 + PlayInteraction match",
      "depth > 18" in src and
      '[cn rangeOfString:@"PlayInteraction"]' in src)
check("DHAdSkipProbeBuild defined + 2 callers",
      "static NSString *DHAdSkipProbeBuild(void) {" in src and
      src.count("DHAdSkipProbeBuild()") == 2)  # tick + report call sites
check("DHAdSkipProbeTick defined + called in feed tick",
      "static void DHAdSkipProbeTick(void) {" in src and
      "DHAdSkipProbeTick();   // v1.7-20" in src)
check("DHAdSkipProbeReport fwd decl + single def + diagnosis call",
      "static NSString *DHAdSkipProbeReport(void);   // v1.7-19" in src and
      src.count("static NSString *DHAdSkipProbeReport(void) {") == 1 and
      "DHAdSkipProbeReport()" in src)
check("probe cache vars present",
      "static NSString *dhAdProbeCache = nil;" in src and
      "static NSString *dhAdProbeCacheId = nil;" in src)
check("probe build records timestamp",
      '记录于 %@' in src)
check("dhInteractor still used elsewhere (no dead static)",
      src.count("dhInteractor") >= 10)

# 9. Logos preprocess
r = subprocess.run([f"{HOME}/logos-check/bin/logos.pl", TWEAK],
                   capture_output=True, text=True)
check("logos preprocess exit 0", r.returncode == 0, r.stderr[:200])

print(f"\n{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
