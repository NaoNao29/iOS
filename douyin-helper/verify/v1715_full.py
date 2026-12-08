#!/usr/bin/env python3
"""Verify DouyinHelper v1.7-15 (display v1.7-15, control 1.715.0).

Checks the user-supplied patch against the local v1.7-14 base and the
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
PATCH = os.path.join(WS, "user", "files", "DouyinHelper-v1.7-15.patch")
UPLOADED = os.path.join(WS, "user", "files", "Tweak-e9e8aca5.xm")
UPLOADED_CONTROL = os.path.join(WS, "user", "files", "control-9bafaeb1.bin")
BACKUP = os.path.join(WS, "douyin-helper", "Tweak.xm.v1714.bak")
LOGOS = os.path.join(WS, "logos-check", "bin", "logos.pl")

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + ((" -- " + detail) if detail else ""))


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    src = open(LOCAL, encoding="utf-8", errors="replace").read()
    ctl = open(CONTROL, encoding="utf-8", errors="replace").read()
    upctl = open(UPLOADED_CONTROL, encoding="utf-8", errors="replace").read()

    # 1. patch base is the v1.7-14 target blob
    base = open(PATCH, encoding="utf-8", errors="replace").read()
    check("patch base index is 87c862d..f77694a (v1.7-14 target blob)",
          "index 87c862d..f77694a" in base)
    r = subprocess.run(["git", "hash-object", BACKUP],
                       capture_output=True, text=True)
    check("v1.7-14 backup hash-object starts with 87c862d",
          r.stdout.strip().startswith("87c862d"), r.stdout.strip()[:12])

    # 2. apply patch to v1.7-14 backup, result byte-identical to uploaded file
    with tempfile.TemporaryDirectory() as td:
        d = os.path.join(td, "douyin-helper")
        os.makedirs(d)
        for f in ("Tweak.xm", "control"):
            with open(os.path.join(d, f), "wb") as out:
                out.write(open(os.path.join(WS, "douyin-helper",
                                            f + ".v1714.bak"), "rb").read())
        r = subprocess.run(["git", "apply", PATCH], cwd=td,
                           capture_output=True, text=True)
        check("git apply to v1.7-14 backup succeeds", r.returncode == 0,
              r.stderr.strip()[:200])
        applied = open(os.path.join(d, "Tweak.xm"), "rb").read()
        uploaded = open(UPLOADED, "rb").read()
        check("apply result byte-identical to uploaded Tweak-e9e8aca5.xm",
              applied == uploaded,
              "sha256 " + hashlib.sha256(applied).hexdigest()[:12])
        check("local Tweak.xm byte-identical to uploaded file",
              open(LOCAL, "rb").read() == uploaded)
        check("local control identical to uploaded control-9bafaeb1.bin",
              ctl == upctl)

    # 3. version
    check("DH_PLUGIN_VERSION is 1.7-15",
          '#define DH_PLUGIN_VERSION @"1.7-15"' in src)
    check("no 1.7-14 residue anywhere",
          '@"1.7-14"' not in src)
    check("control Version is 1.715.0", "Version: 1.715.0" in ctl)
    check("control is not 1.7.15.0", "1.7.15.0" not in ctl)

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

    # 5. v1.7-15 changes
    check("DHTightenPublishBarGap renamed to ...Core",
          "static void DHTightenPublishBarGapCore(UIView *label, UIView *knownBar) {" in src)
    check("new wrapper DHTightenPublishBarGap exists",
          "static void DHTightenPublishBarGap(UIView *label, UIView *knownBar) {" in src)
    check("new DHGapChainHidden helper exists",
          "static BOOL DHGapChainHidden(UIView *v) {" in src)
    check("new kDHGapHiddenTriesKey exists",
          "static char kDHGapHiddenTriesKey;" in src)
    check("hidden retry capped at 30 tries",
          "if (n >= 30) return;" in src)
    check("hidden retry re-schedules after 0.2s",
          "(int64_t)(0.2 * NSEC_PER_SEC)" in src)
    check("hidden counter cleared once visible",
          "objc_setAssociatedObject(label, &kDHGapHiddenTriesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);" in src)
    check("off-screen video does not overwrite diag probes",
          "if (!onScreen) { dhBarGapProbe = p0; dhBarGapProbeRelated = p1; dhBarGapProbeCollection = p2; }" in src)
    check("wrapper calls Core",
          "DHTightenPublishBarGapCore(label, knownBar);" in src)
    check("forward decl of DHSchedulePublishBarGapWithBar before wrapper",
          src.index("static void DHSchedulePublishBarGapWithBar(UIView *label, UIView *bar);")
          < src.index("static void DHTightenPublishBarGap(UIView *label, UIView *knownBar) {"))
    check("DHSchedulePublishBarGapWithBar defined exactly once",
          len(re.findall(r"static void DHSchedulePublishBarGapWithBar\(UIView \*label, UIView \*bar\) \{", src)) == 1)
    check("DHGapOnScreen defined before wrapper uses it",
          src.index("static BOOL DHGapOnScreen(UIView *v) {")
          < src.index("static void DHTightenPublishBarGap(UIView *label, UIView *knownBar) {"))

    # 6. new statics have callers (no -Werror unused-function)
    check("DHTightenPublishBarGapCore has a caller",
          src.count("DHTightenPublishBarGapCore(label, knownBar);") == 1)
    check("DHGapChainHidden has a caller",
          src.count("DHGapChainHidden(label)") == 1)
    check("wrapper DHTightenPublishBarGap has a caller",
          src.count("DHTightenPublishBarGap(l, wb);") == 1)

    # 7. no new hooks/groups
    check("hook count unchanged at 91",
          len(re.findall(r"^%hook ", src, re.M)) == 91)
    check("group count unchanged at 8",
          len(re.findall(r"^%group ", src, re.M)) == 8)

    # 8. logos preprocesses cleanly
    r = subprocess.run([LOGOS, LOCAL], capture_output=True, text=True)
    check("logos.pl exits 0", r.returncode == 0, r.stderr.strip()[:200])

    # 9. v1.7-14 features still present
    check("DHBarContentSpan still present (v1.7-14)",
          "DHBarContentSpan" in src)
    check("DHGapWaitSettled still absent (v1.7-14 deleted it)",
          "DHGapWaitSettled" not in src)
    check("DHGapCurrentLabel forward decl present (v1.7-14)",
          "DHGapCurrentLabel" in src)

    failed = [n for n, ok, _ in results if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
