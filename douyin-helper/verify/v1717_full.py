#!/usr/bin/env python3
"""Verify DouyinHelper v1.7-17 (display v1.7-17, control 1.717.0).

Checks the user-supplied patch against the local v1.7-16 base and the
uploaded full file (canonical). Run from ~/workspace.
"""
import hashlib
import os
import re
import subprocess
import sys
import tempfile

WS = os.path.expanduser("~/workspace")
LOCAL = os.path.join(WS, "douyin-helper", "Tweak.xm")
CONTROL = os.path.join(WS, "douyin-helper", "control")
PATCH = os.path.join(WS, "user", "files", "DouyinHelper-v1.7-17.patch")
UPLOADED = os.path.join(WS, "user", "files", "Tweak-36367227.xm")
UPLOADED_CONTROL = os.path.join(WS, "user", "files", "control-f856cf80.bin")
BACKUP = os.path.join(WS, "douyin-helper", "Tweak.xm.v1716.bak")
LOGOS = os.path.join(WS, "logos-check", "bin", "logos.pl")

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + ((" -- " + detail) if detail else ""))


def main():
    src = open(LOCAL, encoding="utf-8", errors="replace").read()
    ctl = open(CONTROL, encoding="utf-8", errors="replace").read()
    upctl = open(UPLOADED_CONTROL, encoding="utf-8", errors="replace").read()

    # 1. patch base is the v1.7-16 target blob
    base = open(PATCH, encoding="utf-8", errors="replace").read()
    check("patch base index is 4353730..c2d1d8a (v1.7-16 target blob)",
          "index 4353730..c2d1d8a" in base)
    r = subprocess.run(["git", "hash-object", BACKUP],
                       capture_output=True, text=True)
    check("v1.7-16 backup hash-object starts with 4353730",
          r.stdout.strip().startswith("4353730"), r.stdout.strip()[:12])

    # 2. apply patch to v1.7-16 backup, result byte-identical to uploaded file
    with tempfile.TemporaryDirectory() as td:
        d = os.path.join(td, "douyin-helper")
        os.makedirs(d)
        for f in ("Tweak.xm", "control"):
            with open(os.path.join(d, f), "wb") as out:
                out.write(open(os.path.join(WS, "douyin-helper",
                                            f + ".v1716.bak"), "rb").read())
        r = subprocess.run(["git", "apply", PATCH], cwd=td,
                           capture_output=True, text=True)
        check("git apply to v1.7-16 backup succeeds", r.returncode == 0,
              r.stderr.strip()[:200])
        applied = open(os.path.join(d, "Tweak.xm"), "rb").read()
        uploaded = open(UPLOADED, "rb").read()
        check("apply result byte-identical to uploaded Tweak-36367227.xm",
              applied == uploaded,
              "sha256 " + hashlib.sha256(applied).hexdigest()[:12])
        check("local Tweak.xm byte-identical to uploaded file",
              open(LOCAL, "rb").read() == uploaded)
        check("local control identical to uploaded control-f856cf80.bin",
              ctl == upctl)

    # 3. version
    check("DH_PLUGIN_VERSION is 1.7-17",
          '#define DH_PLUGIN_VERSION @"1.7-17"' in src)
    check("no 1.7-16 version residue (comments may mention it)",
          '@"1.7-16"' not in src)
    check("control Version is 1.717.0", "Version: 1.717.0" in ctl)
    check("control is not 1.7.17.0", "1.7.17.0" not in ctl)

    # 4. v1.70 build fixes preserved
    check("dhSortPanelMask is UIView * (v1.70 fix)",
          "static UIView *dhSortPanelMask = nil;" in src)
    check("watermark dump condition uses || with parens (v1.70 fix)",
          'if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) || '
          '[cn isEqualToString:@"AWEMediaDownloadConfig"]' in src)
    check("@interface AWELeftSideBarEntranceView preserved",
          "@interface AWELeftSideBarEntranceView : UIView @end" in src)
    check("DHIconTile not re-added (only v1.67 comment)",
          src.count("DHIconTile") == 1)

    # 5. v1.7-17 changes
    check("new gDHGapClearedBars weak hash table exists",
          "static NSHashTable<UIView *> *gDHGapClearedBars = nil;" in src)
    check("DHGapPokeForBar forward decl exists",
          "static void DHGapPokeForBar(UIView *bar);" in src)
    check("DHBarTopHasClearedBackground helper exists",
          "static BOOL DHBarTopHasClearedBackground(UIView *top) {" in src)
    check("cleared check reads gDYRelatedBarClearedViews",
          "for (UIView *v in [gDYRelatedBarClearedViews allObjects])" in src)
    check("cleared check reads gDHRelatedBarLayerClearedViews",
          "for (UIView *v in [gDHRelatedBarLayerClearedViews allObjects])" in src)
    check("cleared check reads gDHRelatedBarHiddenImageViews",
          "for (UIView *v in [gDHRelatedBarHiddenImageViews allObjects])" in src)
    check("cleared check reads gDHRelatedBarHiddenLayers",
          "for (CALayer *l in [gDHRelatedBarHiddenLayers allObjects])" in src)
    check("four cleared sets declared before new code (line 10798-10801)",
          src.index("static NSHashTable<UIView *> *gDYRelatedBarClearedViews = nil;")
          < src.index("static BOOL DHBarTopHasClearedBackground(UIView *top) {"))
    check("DHBarClearFromAnchor registers cleared bar",
          "if (DHBarTopHasClearedBackground(top)) {" in src)
    check("cleared bar table created lazily as weak",
          "if (!gDHGapClearedBars) gDHGapClearedBars = [NSHashTable weakObjectsHashTable];" in src)
    check("newly cleared bar pokes for re-measure",
          "if (isNew) DHGapPokeForBar(top);" in src)
    check("gap candidates come only from cleared bars",
          "for (UIView *b in [gDHGapClearedBars allObjects]) {" in src)
    check("cleared candidate must be in same window and not chain-hidden",
          "if (b.window != win || DHGapChainHidden(b)) continue;" in src)
    check("restored bar re-checked for cleared background",
          "if (!DHBarTopHasClearedBackground(b)) continue;" in src)
    check("knownBar no longer used by Core",
          "(void)knownBar;" in src)
    check("text fallback scan code removed (no '文字扫 %ld' format)",
          "文字扫 %ld 个视图" not in src)
    check("DHGapChainHidden forward decl precedes Core use",
          src.index("static BOOL DHGapChainHidden(UIView *v);")
          < src.index("if (b.window != win || DHGapChainHidden(b)) continue;"))
    check("DHGapChainHidden defined exactly once",
          len(re.findall(r"static BOOL DHGapChainHidden\(UIView \*v\) \{", src)) == 1)
    check("DHGapPokeForBar defined after DHGapPokeFromView",
          src.index("static void DHGapPokeFromView(UIView *v) {")
          < src.index("static void DHGapPokeForBar(UIView *bar) {"))
    check("DHGapPokeForBar uses cell when bar has one",
          "if (DHGapCellOf(bar)) { DHGapPokeFromView(bar); return; }" in src)
    check("DHGapPokeForBar falls back to current label",
          "UIView *label = DHGapCurrentLabel(nil, NO);" in src)
    check("DHGapPokeForBar defined exactly once",
          len(re.findall(r"static void DHGapPokeForBar\(UIView \*bar\) \{", src)) == 1)

    # 6. new statics have callers (no -Werror unused-function)
    check("DHBarTopHasClearedBackground has callers",
          src.count("DHBarTopHasClearedBackground(") >= 3)
    check("DHGapPokeForBar has a caller",
          src.count("DHGapPokeForBar(top)") == 1)
    check("gDHGapClearedBars has users (6 occurrences, line 10997 has it twice)",
          src.count("gDHGapClearedBars") == 6)
    check("DHBarSweepFind still used by DHBarSweepRun",
          "DHBarSweepFind(win, win, 0, &visited, views, kinds);" in src)

    # 7. no new hooks/groups
    check("hook count unchanged at 91",
          len(re.findall(r"^%hook ", src, re.M)) == 91)
    check("group count unchanged at 8",
          len(re.findall(r"^%group ", src, re.M)) == 8)

    # 8. logos preprocesses cleanly
    r = subprocess.run([LOGOS, LOCAL], capture_output=True, text=True)
    check("logos.pl exits 0", r.returncode == 0, r.stderr.strip()[:200])

    # 9. v1.7-16 / v1.7-15 features still present
    check("DHGapCellAtRest still present (v1.7-16)",
          "static BOOL DHGapCellAtRest(UIView *cell, UIWindow *win) {" in src)
    check("kDHGapRestTriesKey still present (v1.7-16)",
          "static char kDHGapRestTriesKey;" in src)
    check("rest retry still present (v1.7-16)",
          "if (!bar && gapCell && !rest && DHGapOnScreen(label)) {" in src)
    check("DHGapChainHidden still present (v1.7-15)",
          "static BOOL DHGapChainHidden(UIView *v) {" in src)
    check("kDHGapHiddenTriesKey still present (v1.7-15)",
          "static char kDHGapHiddenTriesKey;" in src)
    check("DHTightenPublishBarGapCore still present (v1.7-15)",
          "static void DHTightenPublishBarGapCore(UIView *label, UIView *knownBar) {" in src)
    check("DHBarContentSpan still present (v1.7-14)",
          "DHBarContentSpan" in src)
    check("DHGapWaitSettled still absent (v1.7-14 deleted it)",
          "DHGapWaitSettled" not in src)

    failed = [n for n, ok, _ in results if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
