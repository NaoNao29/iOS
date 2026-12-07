#!/usr/bin/env python3
"""v1.74 verification: patch apply result == uploaded file, version, build-fix
retention, no new hooks, logos preprocess. Run from ~/workspace/douyin-helper.
Usage: python3 verify/v174_full.py"""
import hashlib
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
TWEAK = HERE / "Tweak.xm"
CONTROL = HERE / "control"
UPLOADED = Path.home() / "workspace/user/files/Tweak-20b2c3ea.xm"
UPLOADED_CONTROL = Path.home() / "workspace/user/files/control-92a6558d.bin"
PATCH = Path.home() / "workspace/user/files/DouyinHelper-v1.74.patch"

checks = []


def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + (f" — {detail}" if detail else ""))


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


src = TWEAK.read_text(errors="replace")
ctl = CONTROL.read_text(errors="replace")

check("version is 1.7-4", '#define DH_PLUGIN_VERSION @"1.7-4"' in src)
check("no 1.7-3 version residue", '@"1.7-3"' not in src)
check("control version 1.74.0", "Version: 1.74.0" in ctl)
check("control package", "Package: com.naonao.douyinhelper" in ctl)
check("local Tweak == uploaded Tweak-20b2c3ea.xm",
      sha(TWEAK) == sha(UPLOADED), sha(TWEAK)[:12])
check("local control == uploaded control-92a6558d.bin",
      CONTROL.read_bytes() == UPLOADED_CONTROL.read_bytes())
check("patch base 048e42f -> target 7284570",
      "index 048e42f..7284570" in PATCH.read_text(errors="replace"))
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("build fix 1 retained: dhSortPanelMask is UIView *",
      "static UIView *dhSortPanelMask = nil;" in src)
check("build fix 2 retained: || with parens at dump.count",
      '(dump.count < 8 && [cn containsString:@"LivePhoto"]) || [cn isEqualToString:@"AWEMediaDownloadConfig"] || [cn containsString:@"NoWatermark"]' in src)
check("DHIconTile not back (only v1.67 comment)",
      src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("hook count still 91 (no new hooks)",
      len(re.findall(r"^%hook ", src, re.M)) == 91,
      str(len(re.findall(r"^%hook ", src, re.M))))
check("group count still 8",
      len(re.findall(r"^%group ", src, re.M)) == 8)
check("DHFixedCornerCell interface + impl present",
      "@interface DHFixedCornerCell : UITableViewCell" in src
      and "@implementation DHFixedCornerCell" in src)
check("DHFixedCornerCell keeps 14pt (MIN(14, height/2))",
      "CGFloat r = MIN(14, self.bounds.size.height / 2);" in src)
check("card cells use DHFixedCornerCell",
      "cell = [[DHFixedCornerCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];" in src)
check("card cells clear backgroundConfiguration",
      "cell.backgroundConfiguration = [UIBackgroundConfiguration clearConfiguration];" in src)
check("search row gets glass card background",
      "UIView *searchBg = DHPanelCardBackgroundViewR(14);" in src
      and "search.backgroundColor = [UIColor clearColor];" in src)
check("back gesture: right swipe anywhere (no left-part gate)",
      "return v.x > 0 && fabs(v.x) > fabs(v.y);" in src
      and "began in the left part" not in src)
check("live-photo Download selectors return NO while armed",
      'if ([NSStringFromSelector(sel) rangeOfString:@"Download"].location != NSNotFound) forbid = NO;' in src)
check("scanner includes isForbidDownload / checkShouldForbidDownload",
      'BOOL dlForbid = [sn isEqualToString:@"isForbidDownload"] || [sn hasPrefix:@"checkShouldForbidDownload"];' in src)
check("bar gap measured to text (DHBarTextView)",
      "static UIView *DHBarTextView(UIView *v, int depth)" in src
      and "UIView *v = DHBarTextView(v0, 0) ?: v0;" in src)
check("bar gap formula text-to-text 6pt",
      "CGFloat want = (gap > 8 && gap < 160) ? MIN(gap - 6, 90) : 0;" in src)

r = subprocess.run(
    [str(Path.home() / "workspace/logos-check/bin/logos.pl"), str(TWEAK)],
    capture_output=True, text=True)
check("logos preprocess exit 0", r.returncode == 0,
      (r.stderr.strip()[:200] if r.returncode else ""))

failed = [c for c in checks if not c[1]]
print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
sys.exit(1 if failed else 0)
