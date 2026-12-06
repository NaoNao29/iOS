#!/usr/bin/env python3
"""v1.73 verification: patch apply result == uploaded file, version, build-fix
retention, new hooks, logos preprocess. Run from ~/workspace/douyin-helper.
Usage: python3 verify/v173_full.py"""
import hashlib
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
TWEAK = HERE / "Tweak.xm"
CONTROL = HERE / "control"
UPLOADED = Path.home() / "workspace/user/files/Tweak-bb8d5112.xm"
UPLOADED_CONTROL = Path.home() / "workspace/user/files/control.bin"
PATCH = Path.home() / "workspace/user/files/DouyinHelper-v1.73.patch"

checks = []


def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + (f" — {detail}" if detail else ""))


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


src = TWEAK.read_text(errors="replace")
ctl = CONTROL.read_text(errors="replace")

check("version is 1.7-3", '#define DH_PLUGIN_VERSION @"1.7-3"' in src)
check("no 1.7-0 version residue", '@"1.7-0"' not in src)
check("control version 1.73.0", "Version: 1.73.0" in ctl)
check("control package", "Package: com.naonao.douyinhelper" in ctl)
check("local Tweak == uploaded Tweak-bb8d5112.xm",
      sha(TWEAK) == sha(UPLOADED), sha(TWEAK)[:12])
check("local control == uploaded control.bin",
      CONTROL.read_bytes() == UPLOADED_CONTROL.read_bytes())
check("patch base a91ca33 -> target 048e42f",
      "index a91ca33..048e42f" in PATCH.read_text(errors="replace"))
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("build fix 1 retained: dhSortPanelMask is UIView *",
      "static UIView *dhSortPanelMask = nil;" in src)
check("build fix 2 retained: || with parens at dump.count",
      '(dump.count < 8 && [cn containsString:@"LivePhoto"]) || [cn isEqualToString:@"AWEMediaDownloadConfig"] || [cn containsString:@"NoWatermark"]' in src)
check("DHIconTile not back (only v1.67 comment)",
      src.count("DHIconTile") == 1 and "v1.67 build fix" in src)
check("new hook NSURLSession", "%hook NSURLSession" in src)
check("new hook AVAssetExportSession", "%hook AVAssetExportSession" in src)
check("hook count 91 (v1.70 was 89, +2 system hooks)",
      len(re.findall(r"^%hook ", src, re.M)) == 91,
      str(len(re.findall(r"^%hook ", src, re.M))))
check("group count still 8",
      len(re.findall(r"^%group ", src, re.M)) == 8)
check("DHFixedCornerClipView present",
      "@interface DHFixedCornerClipView : UIView" in src
      and "@implementation DHFixedCornerClipView" in src)
check("dhShareLiveURLLog + rewrite present",
      "dhShareLiveURLLog" in src and "DHShareLiveRewriteRequest" in src)
check("forbid fix present",
      'return forbid ? 1 : 0;' in src and 'return forbid ? YES : NO;' in src)
check("wartermark typo scan present",
      '"wartermark"' in src)
check("diagnostic line 实况期间请求 present", "实况期间请求" in src)

r = subprocess.run(
    [str(Path.home() / "workspace/logos-check/bin/logos.pl"), str(TWEAK)],
    capture_output=True, text=True)
check("logos preprocess exit 0", r.returncode == 0,
      (r.stderr.strip()[:200] if r.returncode else ""))

failed = [c for c in checks if not c[1]]
print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
sys.exit(1 if failed else 0)
