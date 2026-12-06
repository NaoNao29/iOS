#!/usr/bin/env python3
"""Verify DouyinHelper v1.69 markers in douyin-helper/Tweak.xm.

Checks: version line, control version (checked separately), retained v1.66
@interface fix, DHIconTile still deleted, the two new v1.69 hooks and their
new symbols / call sites, and v1.68 keepers still present.
Usage: python3 verify/v169_full.py [path/to/Tweak.xm]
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


check('version @"1.6-9"', '#define DH_PLUGIN_VERSION @"1.6-9"' in src)
check('no @"1.6-8" residue', '@"1.6-8"' not in src)
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not re-added (comment only)",
      "DHIconTile" in src and "static UIImage *DHIconTile" not in src)
check("new hook AWELandscapeFeedEntryView",
      "%hook AWELandscapeFeedEntryView" in src)
check("new hook AWEPlayInteractionLandscapeFeedController",
      "%hook AWEPlayInteractionLandscapeFeedController" in src)
check("enableShowEntryView hook",
      "- (BOOL)enableShowEntryView" in src)
check("DHApplyFullscreenEntry defined",
      "static void DHApplyFullscreenEntry(UIView *v)" in src)
check("fullscreen entry mode key",
      '@"DouyinHelperFullscreenEntryMode"' in src)
check("fullscreen entry settings row",
      "全屏观看按钮" in src)
check("share live probe2 + hits",
      "dhShareLiveWMProbe2" in src and "dhShareLiveHits" in src)
check("card radius param",
      "static UIView *DHPanelCardBackgroundViewR(CGFloat radius)" in src)
check("back pan gesture", "dhBackPan" in src)
check("top fade", "dhTopFadeMask" in src)
check("publish gap with bar",
      "static void DHPublishBarGapFromBar(UIView *bar, NSInteger kind)" in src)
check("v1.68 keepers: DHFixedBoxSymbol",
      "static UIImage *DHFixedBoxSymbol(" in src)
check("v1.68 keepers: kDHSortModeTime",
      'kDHSortModeTime = @"time"' in src)
check("v1.68 keepers: needClientWaterMark hook",
      "%hook AWECommentMediaDownloadConfigLivePhoto" in src)
check("v1.68 keepers: sort 6 modes",
      "kDHSortModeTime, kDHSortModeImage" in src)

print("FAILURES: %d" % len(fails) if fails else "ALL OK")
sys.exit(1 if fails else 0)
