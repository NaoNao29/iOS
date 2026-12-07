#!/usr/bin/env python3
"""Verify DouyinHelper v1.79: patch applied cleanly, version + keepers + new code."""
import re
import sys
from pathlib import Path

ROOT = Path.home() / "workspace" / "douyin-helper"
TWEAK = ROOT / "Tweak.xm"
CONTROL = ROOT / "control"
UPLOADED = Path.home() / "workspace" / "user" / "files" / "Tweak-9475e6a2.xm"
UPLOADED_CTL = Path.home() / "workspace" / "user" / "files" / "control-990f26d0.bin"

checks = []
def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail else ""))

src = TWEAK.read_text(errors="replace")
ctl = CONTROL.read_text(errors="replace")
up = UPLOADED.read_text(errors="replace")
upctl = UPLOADED_CTL.read_text(errors="replace")

check("Tweak.xm byte-identical to uploaded file", src == up)
check("control identical to uploaded control-990f26d0.bin", ctl == upctl)
check("version line is 1.7-9", '#define DH_PLUGIN_VERSION @"1.7-9"' in src)
check("control Version is 1.79.0", "Version: 1.79.0" in ctl)
check("no 1.7-8 version residue", '@"1.7-8"' not in src)
check("@interface AWELeftSideBarEntranceView kept", "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not added back (only v1.67 comment)", src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("v1.70 build fix 1: dhSortPanelMask is UIView *", "static UIView *dhSortPanelMask = nil;" in src)
check("v1.70 build fix 2: || parenthesised dump condition",
      'if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) ||' in src)
check("no new %hook (91)", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("no new %group (8)", len(re.findall(r"^%group ", src, re.M)) == 8)
check("line count 19457", len(src.splitlines()) == 19457)

# v1.79: label and bar must belong to the same video (full-screen feed cell)
check("kDHBarGapRightKey declared", "static char kDHBarGapRightKey;" in src)
check("DHGapCellOf defined", "static UIView *DHGapCellOf(UIView *v)" in src)
check("DHGapCellOf has callers", src.count("DHGapCellOf(") >= 4)
check("DHGapOnScreen defined", "static BOOL DHGapOnScreen(UIView *v)" in src)
check("DHGapOnScreen has callers", src.count("DHGapOnScreen(") >= 3)
check("DHGapRightColumn defined", "static UIView *DHGapRightColumn(UIView *root, UIWindow *win, UIView *block)" in src)
check("DHGapRightColumn has caller", src.count("DHGapRightColumn(") >= 2)
check("DHGapSetExtra defined", "static void DHGapSetExtra(UIView *v, CGFloat want)" in src)
check("DHGapSetExtra has callers", src.count("DHGapSetExtra(") >= 6)
check("gap skips prefetched neighbour label", "if (!DHGapOnScreen(label)) return;   // v1.7-9: prefetched neighbour, leave it alone" in src)
check("gap root prefers own feed cell", "UIView *root = gapCell ?: ([vc isKindOfClass:[UIViewController class]] ? vc.view : nil);" in src)
check("knownBar must be in same cell", "(!gapCell || [knownBar isDescendantOfView:gapCell])" in src)
check("candidates outside cell excluded", '不在同一视频' in src)
check("text hits must be in same cell", "(!gapCell || [v isDescendantOfView:gapCell])" in src)
check("prev block undone via DHGapSetExtra", "if (prev && prev != block) DHGapSetExtra(prev, 0);" in src)
check("right column follows block shift", "DHGapSetExtra(right, want);" in src)
check("right column remembered per label", "objc_setAssociatedObject(label, &kDHBarGapRightKey, want > 0 ? right : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);" in src)
check("want rounded to whole points", "want = round(want);" in src)
check("probe reports right column + bar text", "右侧栏%@；条=%@" in src)
check("label remembered on its own feed cell", "objc_setAssociatedObject(cell, &kDHPublishLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);" in src)
check("schedule skips off-screen label", src.count("if (!DHGapOnScreen(label)) return;") >= 2)
check("bar entry resolves label via cell", "UIView *cell = DHGapCellOf(bar);" in src)
# regression: v1.78 / v1.77 / v1.76 / v1.75 features still present
check("v1.78 kDHBarGapTyKey present", "static char kDHBarGapTyKey;" in src)
check("v1.77 DHMeAvatarFile present", "static NSString *DHMeAvatarFile(void)" in src)
check("v1.77 DHPrefetchMeAvatar present", "static void DHPrefetchMeAvatar(NSString *url, void (^done)(UIImage *img))" in src)
check("v1.76 DHProbeCurrentUser present", "static id DHProbeCurrentUser(void)" in src)
check("v1.76 DHSoftFadeBand present", "DHSoftFadeBand" in src)
check("v1.75 DHCommentNumber present", "DHCommentNumber" in src)

fails = [n for n, ok, _ in checks if not ok]
print(f"\n{len(checks) - len(fails)}/{len(checks)} passed")
sys.exit(1 if fails else 0)
