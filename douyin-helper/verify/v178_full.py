#!/usr/bin/env python3
"""Verify DouyinHelper v1.78: patch applied cleanly, version + keepers + new code."""
import re
import sys
from pathlib import Path

ROOT = Path.home() / "workspace" / "douyin-helper"
TWEAK = ROOT / "Tweak.xm"
CONTROL = ROOT / "control"
UPLOADED = Path.home() / "workspace" / "user" / "files" / "Tweak-04df153f.xm"
UPLOADED_CTL = Path.home() / "workspace" / "user" / "files" / "control-8ef459f7.bin"

checks = []
def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail else ""))

src = TWEAK.read_text(errors="replace")
ctl = CONTROL.read_text(errors="replace")
up = UPLOADED.read_text(errors="replace")
upctl = UPLOADED_CTL.read_text(errors="replace")

check("Tweak.xm byte-identical to uploaded file", src == up)
check("control identical to uploaded control-8ef459f7.bin", ctl == upctl)
check("version line is 1.7-8", '#define DH_PLUGIN_VERSION @"1.7-8"' in src)
check("control Version is 1.78.0", "Version: 1.78.0" in ctl)
check("no 1.7-7 version residue (only comments)", '@"1.7-7"' not in src)
check("@interface AWELeftSideBarEntranceView kept", "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not added back (only v1.67 comment)", src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("v1.70 build fix 1: dhSortPanelMask is UIView *", "static UIView *dhSortPanelMask = nil;" in src)
check("v1.70 build fix 2: || parenthesised dump condition",
      'if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) ||' in src)
check("no new %hook (91)", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("no new %group (8)", len(re.findall(r"^%group ", src, re.M)) == 8)
check("line count 19401", len(src.splitlines()) == 19401)

# v1.78: bar-gap shift rides on top of the global scale (kDHBarGapTyKey)
check("kDHBarGapTyKey declared", "static char kDHBarGapTyKey;" in src)
check("kDHBarGapTyKey declared before first use", src.index("static char kDHBarGapTyKey;") < src.index("DHGlobalScaleApplyStack"))
check("scale apply adds stored extra ty", "t.ty += [objc_getAssociatedObject(stack, &kDHBarGapTyKey) doubleValue];" in src)
check("gap reads stored shift", "CGFloat shift = [objc_getAssociatedObject(block, &kDHBarGapTyKey) doubleValue];" in src)
check("gap adds delta on top of existing transform", "nt.ty += want - shift;" in src)
check("gap stores new want under kDHBarGapTyKey", "objc_setAssociatedObject(block, &kDHBarGapTyKey, want > 0 ? @(want) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);" in src)
check("gap undo subtracts stored ty", "pt.ty -= old; prev.transform = pt;" in src)
check("gap probe notes stacked-on-scale", 'nt.a != 1 ? @"，叠在缩放上" : @""' in src)
# v1.78 (item 5): rows start 6pt higher, right under the search field
check("contentInset top 146", "UIEdgeInsetsMake(146, ins.left, 74, ins.right)" in src)
check("no 152 inset left", "UIEdgeInsetsMake(152," not in src)
check("header frame offset -146", "off.y + adj.top - 146, W, 152" in src)
# v1.78 (item 2): diagnosis nav bar stays opaque, never white when scrolled
check("diagnosis viewWillAppear added", "nav.navigationBar.standardAppearance = ap;" in src)
check("opaque nav appearance", "[ap configureWithOpaqueBackground];" in src)
check("nav style follows page trait", "nav.overrideUserInterfaceStyle = self.traitCollection.userInterfaceStyle;" in src)
check("single viewWillAppear in DHDiagnosisViewController",
      len(re.findall(r"-\s*\(void\)viewWillAppear:\(BOOL\)animated", src[ src.index("@implementation DHDiagnosisViewController"): src.index("@implementation DHDiagnosisViewController") + 3000 ])) == 1)
# v1.78 (item 1): top fade blur 100% -> 0%, hide iOS 26 scroll-edge band
check("top fade strength 1", "DHSoftFadeBand(YES, 1)" in src)
check("no 0.7 top fade left", "DHSoftFadeBand(YES, 0.7)" not in src)
check("topEdgeEffect hidden", '[[sv valueForKey:@"topEdgeEffect"] setValue:@YES forKey:@"hidden"];' in src)
# v1.78 (item 4): haptic on swipe-back finish
check("swipe-back haptic", "UIImpactFeedbackGenerator" in src and "UIImpactFeedbackStyleMedium" in src)
# regression: v1.77 / v1.76 features still present
check("v1.77 DHMeAvatarFile present", "static NSString *DHMeAvatarFile(void)" in src)
check("v1.77 DHPrefetchMeAvatar present", "static void DHPrefetchMeAvatar(NSString *url, void (^done)(UIImage *img))" in src)
check("v1.76 DHProbeCurrentUser present", "static id DHProbeCurrentUser(void)" in src)
check("v1.76 DHSoftFadeBand present", "DHSoftFadeBand" in src)
check("v1.76 dhPinChrome present", "dhPinChrome" in src)

fails = [n for n, ok, _ in checks if not ok]
print(f"\n{len(checks) - len(fails)}/{len(checks)} passed")
sys.exit(1 if fails else 0)
