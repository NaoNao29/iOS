#!/usr/bin/env python3
"""Verify DouyinHelper v1.77: patch applied cleanly, version + keepers + new code."""
import re
import sys
from pathlib import Path

ROOT = Path.home() / "workspace" / "douyin-helper"
TWEAK = ROOT / "Tweak.xm"
CONTROL = ROOT / "control"
UPLOADED = Path.home() / "workspace" / "user" / "files" / "Tweak-073a79d1.xm"
UPLOADED_CTL = Path.home() / "workspace" / "user" / "files" / "control-8046b6fd.bin"

checks = []
def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail else ""))

src = TWEAK.read_text(errors="replace")
ctl = CONTROL.read_text(errors="replace")
up = UPLOADED.read_text(errors="replace")
upctl = UPLOADED_CTL.read_text(errors="replace")

check("Tweak.xm byte-identical to uploaded file", src == up)
check("control identical to uploaded control-8046b6fd.bin", ctl == upctl)
check("version line is 1.7-7", '#define DH_PLUGIN_VERSION @"1.7-7"' in src)
check("control Version is 1.77.0", "Version: 1.77.0" in ctl)
check("no 1.7-6 version residue (only comments)", '@"1.7-6"' not in src)
check("@interface AWELeftSideBarEntranceView kept", "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not added back (only v1.67 comment)", src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("v1.70 build fix 1: dhSortPanelMask is UIView *", "static UIView *dhSortPanelMask = nil;" in src)
check("v1.70 build fix 2: || parenthesised dump condition",
      'if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) ||' in src)
check("no new %hook (91)", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("no new %group (8)", len(re.findall(r"^%group ", src, re.M)) == 8)
check("line count 19359", len(src.splitlines()) == 19359)

# v1.77: avatar bytes on disk so the panel shows it instantly
check("DHMeAvatarFile present", "static NSString *DHMeAvatarFile(void)" in src)
check("DHPrefetchMeAvatar present", "static void DHPrefetchMeAvatar(NSString *url, void (^done)(UIImage *img))" in src)
check("avatar cache file name", '"DouyinHelperMeAvatar.img"' in src)
check("avatar saved key", '"DouyinHelperMeAvatarSaved"' in src)
check("DHMeAvatarFile has callers", src.count("DHMeAvatarFile()") >= 2)  # def uses (void); 2 call sites
check("DHPrefetchMeAvatar has callers", src.count("DHPrefetchMeAvatar(") >= 3)
check("DHCacheMeUser prefetches on URL change", "DHPrefetchMeAvatar(av, nil)" in src)
check("avatar uses NSCachesDirectory", "NSCachesDirectory" in src)
# v1.77: avatar pinned to the 44pt badge (was doubled to 88pt)
check("avatar init without frame", "UIImageView *avatar = [[UIImageView alloc] init];" in src)
check("avatar pinned by constraints", "avatar.translatesAutoresizingMaskIntoConstraints = NO;" in src)
check("avatar clipsToBounds", "avatar.clipsToBounds = YES;" in src)
check("avatar loads cached bytes first", "NSData *cached = [NSData dataWithContentsOfFile:DHMeAvatarFile()];" in src)
check("avatar re-prefetches when stale", 'if (!cimg || ![[DHDefaults() stringForKey:@"DouyinHelperMeAvatarSaved"] isEqualToString:meAvatar]) {' in src)
# v1.77: gap probe diagnostics
check("gap probe why list", "NSMutableArray *why = [NSMutableArray array];   // v1.7-7 diag" in src)
check("gap probe tall-container text line", "if (CGRectGetHeight(f) > 80 && CGRectGetMaxY(f) > labelBottom0) {" in src)
check("gap fallback scans all visible windows", "for (UIWindow *w in UIApplication.sharedApplication.windows) if (!w.hidden) [stack addObject:w];" in src)
check("gap fallback checks text selector", 'else if ([v respondsToSelector:@selector(text)])' in src)
check("gap fallback counts text hits", 'if ([t containsString:@"相关搜索"]) textHits++;' in src)
check("gap probe string carries why", '发布行 %@ y%.0f-%.0f；%@' in src)
# v1.76 features still present (regression)
check("v1.76 DHProbeCurrentUser present", "static id DHProbeCurrentUser(void)" in src)
check("v1.76 DHRelayoutTree present", "DHRelayoutTree" in src)
check("v1.76 dhPinChrome present", "dhPinChrome" in src)
check("v1.76 DHSoftFadeBand present", "DHSoftFadeBand" in src)

fails = [n for n, ok, _ in checks if not ok]
print(f"\n{len(checks) - len(fails)}/{len(checks)} passed")
sys.exit(1 if fails else 0)
