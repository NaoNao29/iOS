#!/usr/bin/env python3
"""v1.9-5 full verification: patch applied byte-identically, preservation lines,
new-feature wiring, forward declarations, hook balance, logos pre-check.
Run: python3 douyin-helper/verify/v195_full.py
Exit 0 = all pass."""
import re, sys

TWEAK = "/home/hatch/workspace/douyin-helper/Tweak.xm"
CONTROL = "/home/hatch/workspace/douyin-helper/control"
MAKEFILE = "/home/hatch/workspace/douyin-helper/Makefile"
UP_TWEAK = "/home/hatch/workspace/user/files/Tweak-3d7392d8.xm"
UP_CONTROL = "/home/hatch/workspace/user/files/control-2f808a9f.bin"
UP_MAKEFILE = "/home/hatch/workspace/user/files/Makefile.bin"

fails = []
def check(name, ok, extra=""):
    print(("PASS " if ok else "FAIL ") + name + ((" — " + extra) if extra else ""))
    if not ok:
        fails.append(name)

t = open(TWEAK, encoding="utf-8", errors="replace").read()
c = open(CONTROL, encoding="utf-8", errors="replace").read()
m = open(MAKEFILE, encoding="utf-8", errors="replace").read()
ut = open(UP_TWEAK, encoding="utf-8", errors="replace").read()
uc = open(UP_CONTROL, encoding="utf-8", errors="replace").read()
um = open(UP_MAKEFILE, encoding="utf-8", errors="replace").read()

# 1. byte identity vs uploads (except the build fix in Tweak.xm:
#    +1 fwd decl for DHHotBarTransparentEnabled, and the dhBarHotProbe
#    definition moved up to the probe block from before DHBarKindEnabled)
_fwd = "static BOOL DHHotBarTransparentEnabled(void);   // v1.9-5 build fix: used by DHDiagnosisReport (line ~1617), defined near line 10145; without this the build fails on undeclared identifier\n"
_moved = "static NSString *dhBarHotProbe = nil;   // v1.8-0: how the last 上升热点 bar was recognised (v1.9-5 build fix: definition moved up here from near line 10154 — DHDiagnosisReport at line ~1619 reads it before that point; a tentative declaration + later = nil definition is a redefinition error in ObjC++, which is what failed build #197)\n"
_orig_def = "static NSString *dhBarHotProbe = nil;   // v1.8-0: how the last 上升热点 bar was recognised\n"
_reconstructed = t.replace(_fwd, "").replace(_moved, "").replace(
    "static BOOL DHBarKindEnabled(NSInteger kind) {",
    _orig_def + "static BOOL DHBarKindEnabled(NSInteger kind) {", 1)
check("Tweak.xm differs from upload only by the build fix",
      _reconstructed == ut)
check("control byte-identical to upload", c == uc)
check("Makefile byte-identical to upload", m == um)

# 2. version
check("version is 1.9-5", '#define DH_PLUGIN_VERSION @"1.9-5"' in t)
check("no 1.7-23 version line left", '#define DH_PLUGIN_VERSION @"1.7-23"' not in t)
check("control Version 1.905.0", "Version: 1.905.0" in c)
check("Makefile links PhotosUI", "PhotosUI" in m and "DouyinHelper_FRAMEWORKS = UIKit Foundation Photos PhotosUI AVFoundation ImageIO CoreMedia" in m)
check("PhotosUI import", "#import <PhotosUI/PhotosUI.h>" in t)

# 3. preservation lines (by content, not line number)
check("@interface AWELeftSideBarEntranceView kept", "@interface AWELeftSideBarEntranceView : UIView @end" in t)
check("DHIconTile not back (only v1.67 comment)", t.count("DHIconTile") == 1)
check("v1.70 fix 1: dhSortPanelMask decl", "static UIView *dhSortPanelMask" in t)
check("v1.70 fix 2: || with parens", bool(re.search(r"dump\.count < 8 && \[cn containsString:@\"LivePhoto\"\]\) \|\|", t)))

# 4. v1.9-5 build fix: the two forward declarations
check("fwd decl DHHotBarTransparentEnabled exists",
      "static BOOL DHHotBarTransparentEnabled(void);" in t)
check("dhBarHotProbe defined exactly once (moved up, no duplicate)",
      t.count("static NSString *dhBarHotProbe") == 1)
fwd_fn = t.index("static BOOL DHHotBarTransparentEnabled(void);")
use_fn = t.index("DHHotBarTransparentEnabled() ?")
check("fwd decl precedes first use (diagnosis)", fwd_fn < use_fn)
def_v = t.index("static NSString *dhBarHotProbe = nil;")
use_v = t.index("dhBarHotProbe ?:")
check("dhBarHotProbe definition precedes first use (diagnosis)", def_v < use_v)

# 5. no stale old-style calls
check("no old DHGlobalScaleValue() call (only comment)", t.count("DHGlobalScaleValue()") == 1 and "DHGlobalScaleValue() and build" in t)
check("no dhPickGlobalScale refs", "dhPickGlobalScale" not in t)
check("DHGlobalScaleValue(BOOL right) fwd decl + def",
      "static CGFloat DHGlobalScaleValue(BOOL right);" in t and "static CGFloat DHGlobalScaleValue(BOOL right) {" in t)
check("scale call sites use BOOL arg", "DHGlobalScaleValue(isRight)" in t and "DHGlobalScaleValue(right)" in t)

# 6. hook / group / end balance
hooks = len(re.findall(r"^%hook ", t, re.M))
groups = len(re.findall(r"^%group ", t, re.M))
ends = len(re.findall(r"^%end", t, re.M))
check("hook/group/end balance 90/8/98", (hooks, groups, ends) == (90, 8, 98), f"{hooks}/{groups}/{ends}")
check("new hook AWEFeedVideoButton setImage:", "%hook AWEFeedVideoButton" in t and "- (void)setImage:(id)image {" in t)
check("new hook AWENormalModeTabBarGeneralPlusButton setImage:forState:",
      "%hook AWENormalModeTabBarGeneralPlusButton" in t and "- (void)setImage:(UIImage *)image forState:(UIControlState)state {" in t)
check("new hook UILabel setAttributedText:", "%hook UILabel" in t and "- (void)setAttributedText:(NSAttributedString *)text {" in t)
check("AWECommentModel content getter added", "- (NSString *)content {" in t)

# 7. new static functions all have callers (count >= 2: def + >=1 use)
for fn in ["DHIconSpecs", "DHIconPath", "DHIconCacheReset", "DHIconDir", "DHIconImage",
           "DHIconFileForButtonName", "DHScaleKey", "DHScaleRaw", "DHScaleDisplay",
           "DHHotBarTransparentEnabled", "DHAnyBarTransparentEnabled", "DHBarSubtreeHasHotText",
           "DHMyCommentColorEnabled", "DHMyCommentColorRed", "DHMyCommentUIColor",
           "DHMyCommentKey", "DHCommentIsMine", "DHMyCommentNote", "DHMyCommentPaint"]:
    n = t.count(fn)
    check(f"static fn {fn} has caller(s) (n={n})", n >= 2)
check("dhPickScaleRight: has callers", t.count("dhPickScaleRight:") >= 3)
check("dhPickIconAtIndex: has callers", t.count("dhPickIconAtIndex:") >= 2)
check("DHIconPickerDelegate @interface + @implementation",
      "@interface DHIconPickerDelegate : NSObject <PHPickerViewControllerDelegate>" in t
      and "@implementation DHIconPickerDelegate" in t)
check("DHIconSpecs has 7 entries", t.count("DHIconSpecs") >= 2 and len([x for x in t.splitlines() if x.strip().startswith('@[@"') and '.png", @"' in x]) == 7)
check("icon settings rows 5-11 match 7 specs", "@[@5, @6, @7, @8, @9, @10, @11]" in t)

# 8. hot bar (v1.8-0) wiring
check("DHBarKindHot = 4 in enum", "DHBarKindHot = 4" in t)
check("hot switch tag 286 wired", 'case 286: key = @"DouyinHelperHotBarTransparent"; break;' in t)
check("hot bar default ON (user's choice, differs from hide-switch default-off rule)",
      bool(re.search(r"DHHotBarTransparentEnabled\(void\) \{\n    if \(DHPrefObject\(@\"DouyinHelperHotBarTransparent\"\) == nil\) return YES;", t)))
check("hot bar diagnosis lines", "dhBarGapProbeHot" in t and "上升热点最近" in t and "上升热点: 开关=" in t)

# 9. my comment color (v1.9-5) wiring
check("my-comment switch tag 287 wired", 'case 287: key = @"DouyinHelperMyCommentColor"; break;' in t)
check("my-comment color toggle red/blue", 'DouyinHelperMyCommentColorName' in t)
check("my uid remembered in DHCacheMeUser", 'DouyinHelperMeUID' in t)
check("my-comment diagnosis line", "我的评论变色:" in t)

# 10. regression: v1.7-22 ad skip + v1.7-19 parse API still present
for sym in ["DHAdSkipEnabled", "DHAdSkipTick", "DHAdSkipTimerEnsure", "DHAdSkipTimes",
            "DHParseAPIPrefix", "DHAPISave", "DHAdSkipKeywords"]:
    check(f"regression symbol present: {sym}", sym in t)
check("v1.36 read-receipt block still present", "runTaskWithTaskId:" in t)

# 11. settings groups reference the new rows
check("bottom-bar group includes row 7 (hot)", "DHRows(11, @[@3, @4, @7])" in t)
check("appearance split: 缩放与大小 group", "缩放与大小" in t and "DHRows(6, @[@2, @4])" in t)
check("appearance split: 图标自定义 group", "图标自定义" in t)

print()
if fails:
    print(f"{len(fails)} FAILURES: {fails}")
    sys.exit(1)
print("ALL CHECKS PASSED")
