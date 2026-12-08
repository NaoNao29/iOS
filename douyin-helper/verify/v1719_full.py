#!/usr/bin/env python3
"""v1.7-19 full verification - DouyinHelper.

Checks the v1.7-19 patch (user-supplied) applied to local v1.7-18:
byte-identity with the uploaded Tweak-276f09d2.xm / control-f84f2c03.bin,
version lines, preserved v1.70 build fixes, new parse-API + ad-probe
symbols and their callers, no empty-shell switches, logos preprocess.
"""
import hashlib
import re
import subprocess
import sys

HOME = "/home/hatch/workspace"
TWEAK = f"{HOME}/douyin-helper/Tweak.xm"
CONTROL = f"{HOME}/douyin-helper/control"
UP_TWEAK = f"{HOME}/user/files/Tweak-276f09d2.xm"
UP_CONTROL = f"{HOME}/user/files/control-f84f2c03.bin"
PATCH = f"{HOME}/user/files/DouyinHelper-v1.7-19.patch"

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
check("patch base is v1.7-18 blob 519751f", "index 519751f..8a6dc51" in patch)
check("patch target blob 8a6dc51", "8a6dc51" in patch)
check("patch control base 3319d75 -> 3de0c26", "index 3319d75..3de0c26" in patch)

# 2. Byte identity with uploads (canonical)
check("Tweak.xm byte-identical to upload", sha(TWEAK) == sha(UP_TWEAK))
check("control byte-identical to upload", sha(CONTROL) == sha(UP_CONTROL))

# 3. Versions
check("DH_PLUGIN_VERSION 1.7-19", '#define DH_PLUGIN_VERSION @"1.7-19"' in src)
check("no stray 1.7-18 version string",
      not re.search(r'#define DH_PLUGIN_VERSION @"1\.7-18"', src))
check("control Version 1.719.0", "Version: 1.719.0" in ctrl)
check("line count 20003", src.count("\n") == 20003, f"got {src.count(chr(10))}")

# 4. Preservation items (v1.66 / v1.70 build fixes)
check("@interface AWELeftSideBarEntranceView kept",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not back (1 comment hit only)", src.count("DHIconTile") == 1)
check("v1.70 fix: static UIView *dhSortPanelMask",
      "static UIView *dhSortPanelMask" in src)
check("v1.70 fix: || with parens around &&",
      re.search(r'if \(\(dump\.count < 8 && \[cn containsString:@"LivePhoto"\]\) \|\|', src) is not None)

# 5. No new %hook / %group (pure ObjC/UIKit; no AwemeCore sig check needed)
check("hook count 91", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("group count 8", len(re.findall(r"^%group ", src, re.M)) == 8)

# 6. New parse-API symbols exist and have callers (definition + >=1 use)
for sym, mincount in [
    ("DHParseAPIPrefix", 4), ("DHParseAPIShowQualityEnabled", 3),
    ("DHAPIStr", 4), ("DHAPIStrList", 3), ("DHAPISaveVideoURL", 3),
    ("DHAPISaveImageURLs", 3), ("DHAPIHandleData", 2), ("DHAPISave", 3),
    ("DHSaveMusicURL", 3),
]:
    check(f"{sym} has callers", src.count(sym) >= mincount, f"count={src.count(sym)}")

# 7. Ad-probe symbols exist and have callers
for sym, mincount in [
    ("DHAdSkipProbeReport", 3), ("DHAdProbeNameHit", 3),
    ("DHAdProbeValue", 2), ("DHAdProbeProps", 4), ("DHAdProbeMethods", 4),
    ("DHAdProbeCollectVCs", 3), ("DHAdProbeCollectSliders", 3),
]:
    check(f"{sym} has callers", src.count(sym) >= mincount, f"count={src.count(sym)}")
check("DHAdSkipProbeReport fwd decl before its use in DHDiagnosisReport",
      src.index("static NSString *DHAdSkipProbeReport(void);") <
      src.index("DHAdSkipProbeReport()]; } @catch"))
check("diagnosis report has ad-probe section",
      "【插播广告探查（v1.7-19）】" in src)

# 8. Parse-API wiring
check("feed panel gate includes DHParseAPIPrefix",
      "!DHParseAPIPrefix()) return groups;" in src)
check("new save item 接口保存 kind 7706/5",
      'DHFeedPanelSaveItem(aweme, @"接口保存", 7706, 5, panel)' in src)
check("kind 5 -> DHAPISave",
      "else if (kind == 5) DHAPISave(aweme, source);" in src)
check("DHSaveMusic refactored via DHSaveMusicURL",
      "DHSaveMusicURL(urlString, source);" in src and
      "static void DHSaveMusicURL(NSString *urlString, NSString *source);" in src)
check("picker uses DHGlassOptionPanelViewController",
      '[DHGlassOptionPanelViewController showFrom:top title:@"接口解析"' in src)
check("GlassOptionPanel showFrom declared before use",
      src.index("+ (void)showFrom:(UIViewController *)vc title:") <
      src.index('[DHGlassOptionPanelViewController showFrom:top title:@"接口解析"'))
check("API JSON keys handled",
      all(k in src for k in ['@"video_list"', '"videos"', '"video_url"', '"music_url"', '"images"', '"cover"']))
check("API diagnostic records via DHMediaSaveRecord",
      src.count("DHMediaSaveRecord(source,") >= 5)

# 9. Settings UI - new section, no empty shell
check("media-save sections 4 -> 5", "return 5;" in src)
check('section 3 header "接口解析"', 'return @"接口解析";' in src)
check('nav cell "接口解析保存媒体"',
      'DHSettingsNavCell(tableView, @"接口解析保存媒体"' in src)
check('switch "接口显示清晰选项" tag 284',
      'DHSettingsSwitchCell(tableView, @"接口显示清晰选项"' in src and src.count("284") == 2)
check("case 284 -> DouyinHelperParseAPIShowQuality",
      'case 284: key = @"DouyinHelperParseAPIShowQuality";' in src)
check("didSelectRow only once in DHMediaSaveSettingsViewController",
      len(re.findall(r"@implementation DHMediaSaveSettingsViewController.*?didSelectRowAtIndexPath", src, re.S)) == 1)
check("URL field validates http(s) prefix",
      'hasPrefix:@"http://"' in src and 'hasPrefix:@"https://"' in src)
check("prefix pref key written + cache reset",
      'setObject:text forKey:@"DouyinHelperParseAPI"' in src and
      'removeObjectForKey:@"DouyinHelperParseAPI"' in src)

# 10. Logos preprocess
r = subprocess.run([f"{HOME}/logos-check/bin/logos.pl", TWEAK],
                   capture_output=True, text=True)
check("logos preprocess exit 0", r.returncode == 0, r.stderr[:200])

print(f"\n{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
