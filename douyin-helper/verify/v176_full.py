#!/usr/bin/env python3
"""Verify DouyinHelper v1.76: patch applied cleanly, version + keepers + new code."""
import re
import sys
from pathlib import Path

ROOT = Path.home() / "workspace" / "douyin-helper"
TWEAK = ROOT / "Tweak.xm"
CONTROL = ROOT / "control"
UPLOADED = Path.home() / "workspace" / "user" / "files" / "Tweak-d73e67f6.xm"
UPLOADED_CTL = Path.home() / "workspace" / "user" / "files" / "control-e100452e.bin"

checks = []
def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"  ({detail})" if detail else ""))

src = TWEAK.read_text(errors="replace")
ctl = CONTROL.read_text(errors="replace")
up = UPLOADED.read_text(errors="replace")
upctl = UPLOADED_CTL.read_text(errors="replace")

check("Tweak.xm byte-identical to uploaded file", src == up)
check("control identical to uploaded control-e100452e.bin", ctl == upctl)
check("version line is 1.7-6", '#define DH_PLUGIN_VERSION @"1.7-6"' in src)
check("control Version is 1.76.0", "Version: 1.76.0" in ctl)
check("no 1.7-5 version residue (only comments)", '@"1.7-5"' not in src)
check("@interface AWELeftSideBarEntranceView kept", "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not added back (only v1.67 comment)", src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("v1.70 build fix 1: dhSortPanelMask is UIView *", "static UIView *dhSortPanelMask = nil;" in src)
check("v1.70 build fix 2: || parenthesised dump condition",
      'if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) ||' in src)
check("no new %hook (91)", len(re.findall(r"^%hook ", src, re.M)) == 91)
check("no new %group (8)", len(re.findall(r"^%group ", src, re.M)) == 8)

# v1.76 item 5: panel header shows signed-in user's nickname + avatar
check("DHProbeCurrentUser present", "static id DHProbeCurrentUser(void)" in src)
check("DHCacheMeUser present", "static void DHCacheMeUser(id user)" in src)
check("DHUserAvatarURL present", "static NSString *DHUserAvatarURL(id user)" in src)
check("avatar cache keys present", '"DouyinHelperMeNick"' in src and '"DouyinHelperMeAvatar"' in src)
check("profile page caches own user", "DHCacheMeUser(DHValueForKeySafe(ctx, @\"user\")" in src)
check("header uses cached nickname, fallback DouYinHelper",
      'name.text = meNick.length ? meNick : @"DouYinHelper";' in src)
check("header version text is DouYinHelper v%@",
      'ver.text = [NSString stringWithFormat:@"DouYinHelper v%@", DH_PLUGIN_VERSION];' in src)

# v1.76 item 1: rows take glass shape on appear
check("DHRelayoutTree present", "static void DHRelayoutTree(UIView *v, int depth)" in src)
check("DHRelayoutVisibleCells present", "static void DHRelayoutVisibleCells(UITableView *tv)" in src)
check("viewDidAppear re-lays out visible cells", "DHRelayoutVisibleCells(tv);" in src
      and "DHRelayoutVisibleCells(wtv);" in src)
check("willDisplayCell re-lays out cell", "DHRelayoutTree(c, 0); [c layoutIfNeeded];" in src)

# v1.76 item 3: header/footer pinned, not table header/footer
check("dhPinChrome present", "- (void)dhPinChrome {" in src)
check("chrome tags 9301-9304", "header.tag = 9301;" in src and "footer.tag = 9302;" in src
      and "hb.tag = 9303;" in src and "fb.tag = 9304;" in src)
check("contentInset top 152 / bottom 74", "UIEdgeInsetsMake(152, ins.left, 74, ins.right)" in src)
check("scrollViewDidScroll pins chrome", "- (void)scrollViewDidScroll:(UIScrollView *)sv" in src)

# v1.76 item 4: soft fade band
check("DHSoftFadeBand present", "static UIVisualEffectView *DHSoftFadeBand(BOOL fromTop, CGFloat strength)" in src)
check("top fade uses DHSoftFadeBand strength 0.7", "UIVisualEffectView *fade = DHSoftFadeBand(YES, 0.7);" in src)
check("top fade height +48", "CGRectGetMaxY(self.navigationBar.frame) + 48" in src)

# v1.76 item 2: gap probe falls back to finding the text itself
check("gap fallback scans window for related-search text",
      '[t containsString:@"相关搜索"] || [t hasPrefix:@"合集"]' in src)

# every new static has a caller (def + at least one call site)
for fn in ["DHUserAvatarURL", "DHCacheMeUser", "DHProbeCurrentUser",
           "DHRelayoutTree", "DHRelayoutVisibleCells", "DHSoftFadeBand"]:
    check(f"new static {fn} has a caller", src.count(fn) >= 2, f"{src.count(fn)} occurrences")
check("dhPinChrome has callers", src.count("dhPinChrome") >= 3, f"{src.count('dhPinChrome')} occurrences")

failed = [c for c in checks if not c[1]]
print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
sys.exit(1 if failed else 0)
