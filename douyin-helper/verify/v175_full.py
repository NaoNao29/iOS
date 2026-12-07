#!/usr/bin/env python3
"""Verify DouyinHelper v1.75: patch applied cleanly, version + keepers + new code."""
import re
import sys
from pathlib import Path

ROOT = Path.home() / "workspace" / "douyin-helper"
TWEAK = ROOT / "Tweak.xm"
CONTROL = ROOT / "control"
UPLOADED = Path.home() / "workspace" / "user" / "files" / "Tweak-1d53b1f3.xm"
UPLOADED_CTL = Path.home() / "workspace" / "user" / "files" / "control-6ad3865c.bin"

checks = []
def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail else ""))

src = TWEAK.read_text(errors="replace")
ctl = CONTROL.read_text(errors="replace")
up = UPLOADED.read_text(errors="replace")
upctl = UPLOADED_CTL.read_text(errors="replace")

check("Tweak.xm byte-identical to uploaded file", src == up)
check("control identical to uploaded control-6ad3865c.bin", ctl == upctl)
check("version line is 1.7-5", '#define DH_PLUGIN_VERSION @"1.7-5"' in src)
check("control Version is 1.75.0", "Version: 1.75.0" in ctl)
check("no 1.7-4 version residue", '@"1.7-4"' not in src)
check("@interface AWELeftSideBarEntranceView kept", "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not added back (only v1.67 comment)", src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("v1.70 build fix 1: dhSortPanelMask is UIView *", "static UIView *dhSortPanelMask = nil;" in src)
check("v1.70 build fix 2: || parenthesised dump condition",
      'if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) ||' in src)
check("no new %hook (91)", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("no new %group (8)", len(re.findall(r"^%group ", src, re.M)) == 8)
check('"time" no longer mapped to default',
      '[m isEqualToString:@"replies"] || [m isEqualToString:@"imagelive"]' in src
      and '[m isEqualToString:@"time"]' not in src.split("static NSString *DHSortMode")[1].split("return m;")[0])
check("DHCommentNumber helper present", "static long long DHCommentNumber(id m, NSArray<NSString *> *keys)" in src)
check("likes sort reads 4 key spellings", '@"diggCount", @"digg_count", @"likeCount", @"likedCount"' in src)
check("time sort reads 3 key spellings", '@"createTime", @"create_time", @"createdAt"' in src)
check("back-swipe shouldRecognizeSimultaneously present",
      "shouldRecognizeSimultaneouslyWithGestureRecognizer:" in src)
check("back-swipe shouldReceiveTouch guards UISwitch/UISlider",
      "[u isKindOfClass:[UISwitch class]] || [u isKindOfClass:[UISlider class]]" in src)
check("DHShareLiveFallback present", "static void DHShareLiveFallback(void)" in src)
check("DHShareLiveInstallToastWatch present (UILabel setText: swizzle)",
      "DHShareLiveInstallToastWatch" in src and 'class_getInstanceMethod([UILabel class], @selector(setText:))' in src)
check("fallback resets on arm + installs toast watch",
      "dhShareLiveFallbackDone = NO;" in src and "DHShareLiveInstallToastWatch();" in src)

failed = [c for c in checks if not c[1]]
print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
sys.exit(1 if failed else 0)
