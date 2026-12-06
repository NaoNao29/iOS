#!/usr/bin/env python3
"""Verify DouyinHelper v1.68 (full patch) markers in douyin-helper/Tweak.xm.

Checks: version line, control version, retained v1.66 @interface fix,
DHIconTile still deleted, no new %hook/%group vs v1.67, and the new v1.68
symbols / call sites are present exactly once (definition) with callers.
Usage: python3 verify/v168_full.py [path/to/Tweak.xm]
"""
import re
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "Tweak.xm"
src = open(path, encoding="utf-8", errors="replace").read()
fails = []


def check(name, cond):
    print(("ok  " if cond else "FAIL") + " " + name)
    if not cond:
        fails.append(name)


check('version @"1.6-8"', '#define DH_PLUGIN_VERSION @"1.6-8"' in src)
check('no @"1.6-7" residue', '@"1.6-7"' not in src)
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not re-added (comment only)",
      "DHIconTile" in src and "static UIImage *DHIconTile" not in src)
check("DHFixedBoxSymbol defined", "static UIImage *DHFixedBoxSymbol(" in src)
check("DHCardHost defined", "static UIView *DHCardHost(UIView *card)" in src)
check("kDHSortModeTime", 'kDHSortModeTime = @"time"' in src)
check("sort 6 modes", "kDHSortModeTime, kDHSortModeImage" in src)
check("sort display 热度分类/默认分类", "热度分类" in src and "默认分类" in src)
check("sort popover target", "@implementation DHSortMenuTarget" in src)
check("DHAttachSortMenu deleted", "DHAttachSortMenu" not in src)
check("DHShareLiveTapTarget deleted", "DHShareLiveTapTarget" not in src)
check("DHSaveVideoAsLivePhotoNoWatermark deleted",
      "DHSaveVideoAsLivePhotoNoWatermark" not in src)
check("runtime watermark patch installed",
      "static void DHInstallShareLiveNoWatermark(void)" in src)
check("watermark patch called in share panel appear",
      "DHInstallShareLiveNoWatermark();" in src)
check("publish bar gap", "static void DHTightenPublishBarGap(UIView *label)" in src)
check("compact row height 50", "? 50 : UITableViewAutomaticDimension" in src)
check("compact card max 340", "MIN(CGRectGetWidth(b) - 64, 340)" in src)
check("table margins 14pt", "UIEdgeInsetsMake(0, 14, 0, 14)" in src)
check("no new %hook directives vs v1.67 (87, line-start)",
      len(re.findall(r"(?m)^%hook ", src)) == 87)
check("no new %group (8, line-start)",
      len(re.findall(r"(?m)^%group ", src)) == 8)

print("FAILURES: %d" % len(fails))
sys.exit(1 if fails else 0)
