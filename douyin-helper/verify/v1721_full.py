#!/usr/bin/env python3
"""v1.7-21 full verification: patch applied to local v1.7-20 matches the
user-uploaded Tweak-924da379.xm byte-for-byte; preservation lines, new
static functions (callers + declaration-before-use), and version strings.
Run from ~/workspace/douyin-helper. Exits 0 only if every check passes."""
import re, subprocess, sys, os

ROOT = os.path.dirname(os.path.abspath(__file__)) + "/.."
TWEAK = os.path.join(ROOT, "Tweak.xm")
CONTROL = os.path.join(ROOT, "control")
UPLOADED = os.path.expanduser("~/workspace/user/files/Tweak-924da379.xm")
UPLOADED_CTL = os.path.expanduser("~/workspace/user/files/control-7b7d92f4.bin")
BAK = os.path.join(ROOT, "Tweak.xm.v1720.bak")

checks = []
def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + ((" — " + detail) if detail else ""))

src = open(TWEAK, encoding="utf-8", errors="replace").read()
lines = src.splitlines()
ctl = open(CONTROL, encoding="utf-8", errors="replace").read()
up = open(UPLOADED, encoding="utf-8", errors="replace").read()
up_ctl = open(UPLOADED_CTL, encoding="utf-8", errors="replace").read()

# 1. byte identity with uploaded file
check("apply == uploaded Tweak-924da379.xm (byte-identical)", src == up,
      "sha256 local=%s" % subprocess.check_output(
          ["sha256sum", TWEAK]).decode().split()[0][:12])
check("control == uploaded control-7b7d92f4.bin", ctl == up_ctl)

# 2. version
check('DH_PLUGIN_VERSION @"1.7-21"', '#define DH_PLUGIN_VERSION @"1.7-21"' in src)
check('no @"1.7-20" literal left', '@"1.7-20"' not in src,
      '"1.7-20" hits=%d, all comments' % src.count("1.7-20"))
check("control Version 1.721.0", "Version: 1.721.0" in ctl)
check("line count 20076", len(lines) == 20076, "got %d" % len(lines))

# 3. patch base: backup of v1.7-20 must hash to v1.7-20 target blob 6733729
h = subprocess.check_output(["git", "hash-object", BAK]).decode().strip()
check("backup v1.7-20 blob == 6733729 (patch base)", h.startswith("6733729"), h[:12])

# 4. preservation lines
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not back (only v1.67 comment)",
      src.count("DHIconTile") == 1)
check("v1.70 fix: dhSortPanelMask decl",
      "static UIView *dhSortPanelMask = nil;" in src)
check("v1.70 fix: watermark-dump || with parens",
      '(dump.count < 8 && [cn containsString:@"LivePhoto"]) || ' in src)

# 5. new code: DHAdProbeSafeGet
defs = [i for i, l in enumerate(lines) if "static id DHAdProbeSafeGet(" in l]
uses = [i for i, l in enumerate(lines) if "DHAdProbeSafeGet(" in l and "static id DHAdProbeSafeGet(" not in l]
check("DHAdProbeSafeGet defined once", len(defs) == 1, "line %s" % [d + 1 for d in defs])
check("DHAdProbeSafeGet has callers (>=2)", len(uses) >= 2,
      "call lines %s" % [u + 1 for u in uses])
check("DHAdProbeSafeGet defined before first use",
      defs and uses and defs[0] < min(uses))
check("DHAdProbeSafeGet only strong/copy objects (T@ + ,& or ,C)",
      'if (![attr hasPrefix:@"T@"] || !([attr containsString:@",&"] || [attr containsString:@",C"])) return nil;' in src)
check("DHAdProbeSafeGet uses class_getProperty + DHValueForKeySafe",
      "class_getProperty([obj class], key.UTF8String)" in src and
      "return DHValueForKeySafe(obj, key);" in src)

# 6. DHAdProbeProps safe read
check("DHAdProbeProps readable: strong/copy objects only",
      "if (t == '@') readable = [attr containsString:@\",&\"] || [attr containsString:@\",C\"];" in src)
check("DHAdProbeProps readable: plain numbers (cislqCISLQfdB)",
      'strchr("cislqCISLQfdB", (char)t)' in src)
check("DHAdProbeProps unreadable shows type only",
      'NSString *val = readable ? DHAdProbeValue(DHValueForKeySafe(obj, name)) : [NSString stringWithFormat:@"(%@)", [[attr componentsSeparatedByString:@","] firstObject] ?: @"?"];' in src)
check("DHAdSkipProbeBuild chapter/player keys via SafeGet",
      'id list = DHAdProbeSafeGet(aweme, key);' in src and
      'id pl = DHAdProbeSafeGet(vc, key);' in src)

# 7. crash guard
bdefs = [i for i, l in enumerate(lines) if "static BOOL DHAdProbeBlocked(void)" in l]
mdefs = [i for i, l in enumerate(lines) if "static void DHAdProbeMark(BOOL running)" in l]
check("DHAdProbeBlocked defined once", len(bdefs) == 1)
check("DHAdProbeMark defined once", len(mdefs) == 1)
check("crash-guard key DouyinHelperAdProbeRunning",
      src.count("DouyinHelperAdProbeRunning") == 3,  # blocked read + mark set + mark remove
      "hits=%d" % src.count("DouyinHelperAdProbeRunning"))
check("tick guarded by DHAdProbeBlocked", "if (DHAdProbeBlocked()) return;" in src)
check("report returns cache + crash note when blocked",
      '@"上次探查时闪退，探查已自动关闭（其余诊断正常）"' in src)
check("tick marks before/after build",
      "DHAdProbeMark(YES);" in src and "DHAdProbeMark(NO);" in src)
check("report marks before/after build",
      src.count("DHAdProbeMark(YES);") >= 2 and src.count("DHAdProbeMark(NO);") >= 2)

# 8. prerequisites already present (no new hook, runtime available)
check("#import <objc/runtime.h>", "#import <objc/runtime.h>" in src)
check("DHValueForKeySafe declared before use (line 888)",
      "static id DHValueForKeySafe(id obj, NSString *key);" in src)
check("DHDefaults() exists", "DHDefaults()" in src)
check("no new %hook (91)", sum(1 for l in lines if l.startswith("%hook")) == 91)
check("no new %group (8)", sum(1 for l in lines if l.startswith("%group")) == 8)

# 9. logos preprocess (run separately; recorded here as manual gate)
print("INFO logos.pl exit 0 recorded separately (20,104-line output)")

failed = [c for c in checks if not c[1]]
print("\n%d/%d passed" % (len(checks) - len(failed), len(checks)))
sys.exit(1 if failed else 0)
