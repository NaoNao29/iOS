#!/usr/bin/env python3
"""Verify DouyinHelper v1.7-16 (display v1.7-16, control 1.716.0).

Checks the user-supplied patch against the local v1.7-15 base and the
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
PATCH = os.path.join(WS, "user", "files", "DouyinHelper-v1.7-16.patch")
UPLOADED = os.path.join(WS, "user", "files", "Tweak-d8a1c750.xm")
UPLOADED_CONTROL = os.path.join(WS, "user", "files", "control-fe731ac2.bin")
BACKUP = os.path.join(WS, "douyin-helper", "Tweak.xm.v1715.bak")
LOGOS = os.path.join(WS, "logos-check", "bin", "logos.pl")

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + ((" -- " + detail) if detail else ""))


def main():
    src = open(LOCAL, encoding="utf-8", errors="replace").read()
    ctl = open(CONTROL, encoding="utf-8", errors="replace").read()
    upctl = open(UPLOADED_CONTROL, encoding="utf-8", errors="replace").read()

    # 1. patch base is the v1.7-15 target blob
    base = open(PATCH, encoding="utf-8", errors="replace").read()
    check("patch base index is f77694a..4353730 (v1.7-15 target blob)",
          "index f77694a..4353730" in base)
    r = subprocess.run(["git", "hash-object", BACKUP],
                       capture_output=True, text=True)
    check("v1.7-15 backup hash-object starts with f77694a",
          r.stdout.strip().startswith("f77694a"), r.stdout.strip()[:12])

    # 2. apply patch to v1.7-15 backup, result byte-identical to uploaded file
    with tempfile.TemporaryDirectory() as td:
        d = os.path.join(td, "douyin-helper")
        os.makedirs(d)
        for f in ("Tweak.xm", "control"):
            with open(os.path.join(d, f), "wb") as out:
                out.write(open(os.path.join(WS, "douyin-helper",
                                            f + ".v1715.bak"), "rb").read())
        r = subprocess.run(["git", "apply", PATCH], cwd=td,
                           capture_output=True, text=True)
        check("git apply to v1.7-15 backup succeeds", r.returncode == 0,
              r.stderr.strip()[:200])
        applied = open(os.path.join(d, "Tweak.xm"), "rb").read()
        uploaded = open(UPLOADED, "rb").read()
        check("apply result byte-identical to uploaded Tweak-d8a1c750.xm",
              applied == uploaded,
              "sha256 " + hashlib.sha256(applied).hexdigest()[:12])
        check("local Tweak.xm byte-identical to uploaded file",
              open(LOCAL, "rb").read() == uploaded)
        check("local control identical to uploaded control-fe731ac2.bin",
              ctl == upctl)

    # 3. version
    check("DH_PLUGIN_VERSION is 1.7-16",
          '#define DH_PLUGIN_VERSION @"1.7-16"' in src)
    check("no 1.7-15 residue anywhere",
          '@"1.7-15"' not in src)
    check("control Version is 1.716.0", "Version: 1.716.0" in ctl)
    check("control is not 1.7.16.0", "1.7.16.0" not in ctl)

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

    # 5. v1.7-16 changes
    check("new kDHGapRestTriesKey exists",
          "static char kDHGapRestTriesKey;" in src)
    check("new DHGapCellAtRest helper exists",
          "static BOOL DHGapCellAtRest(UIView *cell, UIWindow *win) {" in src)
    check("DHGapCellAtRest rejects dragging/decelerating scroll view",
          "if (sv.isDragging || sv.isDecelerating) return NO;" in src)
    check("DHGapCellAtRest checks cell minY within +-10% window height",
          "return CGRectGetMinY(f) > -h * 0.1 && CGRectGetMinY(f) < h * 0.1;" in src)
    check("rest computed from gapCell + on-screen + at-rest",
          "BOOL rest = gapCell && DHGapOnScreen(label) && DHGapCellAtRest(gapCell, win);" in src)
    check("window-wide sweep also runs when rest",
          "if (!views.count && (!gapCell || rest))" in src)
    check("same-video rejection skipped when rest",
          'if (gapCell && ![v isDescendantOfView:gapCell] && !rest)' in src)
    check("outside-cell candidate must intersect window when rest",
          "if (!CGRectIntersectsRect(CGRectInset(win.bounds, 0, 1), wf))" in src)
    check("text fallback starts from cell only when not rest",
          "if (gapCell && !rest) [stack addObject:gapCell];" in src)
    check("text match allows outside-cell when rest",
          "(!gapCell || rest || [v isDescendantOfView:gapCell])" in src)
    check("diag label is whole-window when rest",
          '(gapCell && !rest) ? @"本视频" : @"全窗"' in src)
    check("rest retry only when no bar, has cell, not rest, on screen",
          "if (!bar && gapCell && !rest && DHGapOnScreen(label)) {" in src)
    check("rest retry capped below 30 tries",
          "if (n < 30) {" in src)
    check("rest retry re-schedules after 0.15s",
          "(int64_t)(0.15 * NSEC_PER_SEC)" in src)
    check("rest counter cleared after retry block",
          "objc_setAssociatedObject(label, &kDHGapRestTriesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);" in src)
    check("forward decl of DHSchedulePublishBarGapWithBar precedes retry use",
          src.index("static void DHSchedulePublishBarGapWithBar(UIView *label, UIView *bar);")
          < src.index("if (l.window) DHSchedulePublishBarGapWithBar(l, nil);"))
    check("DHSchedulePublishBarGapWithBar defined exactly once",
          len(re.findall(r"static void DHSchedulePublishBarGapWithBar\(UIView \*label, UIView \*bar\) \{", src)) == 1)
    check("DHGapOnScreen defined before DHGapCellAtRest uses it",
          src.index("static BOOL DHGapOnScreen(UIView *v) {")
          < src.index("static BOOL DHGapCellAtRest(UIView *cell, UIWindow *win) {"))

    # 6. new statics have callers (no -Werror unused-function)
    check("DHGapCellAtRest has a caller",
          src.count("DHGapCellAtRest(gapCell, win)") == 1)
    check("kDHGapRestTriesKey has users",
          src.count("kDHGapRestTriesKey") == 4)

    # 7. no new hooks/groups
    check("hook count unchanged at 91",
          len(re.findall(r"^%hook ", src, re.M)) == 91)
    check("group count unchanged at 8",
          len(re.findall(r"^%group ", src, re.M)) == 8)

    # 8. logos preprocesses cleanly
    r = subprocess.run([LOGOS, LOCAL], capture_output=True, text=True)
    check("logos.pl exits 0", r.returncode == 0, r.stderr.strip()[:200])

    # 9. v1.7-15 features still present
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
