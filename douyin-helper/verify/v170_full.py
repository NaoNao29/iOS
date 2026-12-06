#!/usr/bin/env python3
"""Verify DouyinHelper v1.70 markers in douyin-helper/Tweak.xm.

Checks: version line, retained v1.66 @interface fix, DHIconTile still
deleted, no new %hook/%group vs v1.69 (89 %hook / 8 %group), the v1.70
diagnostic + sort-catcher + watermark-patch + gap-probe additions, and
v1.69 keepers still present.
Usage: python3 verify/v170_full.py [path/to/Tweak.xm]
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


check('version @"1.7-0"', '#define DH_PLUGIN_VERSION @"1.7-0"' in src)
check('no @"1.6-9" version residue', '@"1.6-9"' not in src)
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in src)
check("DHIconTile not re-added (comment only)",
      "DHIconTile" in src and "static UIImage *DHIconTile" not in src)
check("no new %hook vs v1.69 (89)",
      len(re.findall(r"^%hook ", src, re.M)) == 89)
check("no new %group vs v1.69 (8)",
      len(re.findall(r"^%group ", src, re.M)) == 8)
check("per-hook hit map", "dhShareLiveHitMap" in src)
check("DHShareLiveHit helper",
      "static void DHShareLiveHit(NSString *k)" in src)
check("method dump var", "dhShareLiveMethodDump" in src)
check("sort tap probe", "dhSortTapProbe" in src)
check("diagnostic lines: hit detail + method dump + sort tap",
      "实况拦截明细" in src and "实况配置类方法" in src
      and "排序按钮点击" in src)
check("DHSetFixedCorners (iOS 26 glass corners)",
      "static void DHSetFixedCorners(UIView *v, CGFloat radius)" in src)
check("card bg uses DHSetFixedCorners",
      "DHSetFixedCorners(card, radius)" in src)
check("DHSortOutsideCatcher class",
      "@interface DHSortOutsideCatcher : UIView" in src)
check("catcher hitTest returns nil",
      "- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event" in src)
check("dhMask deleted", "dhMask" not in src)
check("mask is DHSortOutsideCatcher",
      "DHSortOutsideCatcher *mask = [[DHSortOutsideCatcher alloc] initWithFrame:win.bounds];" in src)
check("integer watermark getters patched",
      "integer watermark switches / types -> 0 while armed" in src)
check("AWEMediaDownloadConfig* scan",
      'strncmp(names[i], "AWEMediaDownloadConfig", 22)' in src)
check("gap probe strings",
      "发布行不在屏上" in src and "找不到播放页" in src
      and "没对上底部条" in src)
check("gap fallback climbs to feed cell",
      "isKindOfClass:[UITableViewCell class]" in src)
check("v1.69 keepers: fullscreen entry mode key",
      '@"DouyinHelperFullscreenEntryMode"' in src)
check("v1.69 keepers: back pan gesture", "dhBackPan" in src)
check("v1.68 keepers: DHFixedBoxSymbol",
      "static UIImage *DHFixedBoxSymbol(" in src)
check("v1.68 keepers: kDHSortModeTime",
      'kDHSortModeTime = @"time"' in src)

print("FAILURES: %d" % len(fails) if fails else "ALL OK")
sys.exit(1 if fails else 0)
