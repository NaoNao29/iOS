#!/usr/bin/env python3
"""Verify DouyinHelper v1.7-12 (display v1.7-12, control 1.712.0).

Checks the user-supplied patch against the local v1.7-11 base and the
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
PATCH = os.path.join(WS, "user", "files", "DouyinHelper-v1.7-12.patch")
UPLOADED = os.path.join(WS, "user", "files", "Tweak-576ceeb9.xm")
UPLOADED_CONTROL = os.path.join(WS, "user", "files", "control-a4ec890b.bin")
BACKUP = os.path.join(WS, "douyin-helper", "Tweak.xm.v1711.bak")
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

    # 1. patch base is the v1.7-11 target blob
    base = open(PATCH, encoding="utf-8", errors="replace").read()
    check("patch base index is 7f1c60f (v1.7-11 target blob)",
          "index 7f1c60f..19df1f8" in base)
    r = subprocess.run(["git", "hash-object", BACKUP],
                       capture_output=True, text=True)
    check("v1.7-11 backup hash-object starts with 7f1c60f",
          r.stdout.strip().startswith("7f1c60f"), r.stdout.strip()[:12])

    # 2. apply patch to v1.7-11 backup, result byte-identical to uploaded file
    with tempfile.TemporaryDirectory() as td:
        d = os.path.join(td, "douyin-helper")
        os.makedirs(d)
        for f in ("Tweak.xm", "control"):
            with open(os.path.join(d, f), "wb") as out:
                out.write(open(os.path.join(WS, "douyin-helper",
                                            f + ".v1711.bak"), "rb").read())
        r = subprocess.run(["git", "apply", PATCH], cwd=td,
                           capture_output=True, text=True)
        check("git apply --check/apply clean", r.returncode == 0, r.stderr.strip()[:120])
        applied = open(os.path.join(d, "Tweak.xm"), "rb").read()
        check("apply result byte-identical to uploaded Tweak-576ceeb9.xm",
              applied == open(UPLOADED, "rb").read())
        check("apply result control identical to uploaded control-a4ec890b.bin",
              open(os.path.join(d, "control"), "rb").read() ==
              open(UPLOADED_CONTROL, "rb").read())

    # 3. local file == uploaded file
    check("local Tweak.xm == uploaded file",
          sha256(LOCAL) == sha256(UPLOADED),
          sha256(LOCAL)[:12])
    check("local control == uploaded control", ctl == upctl)

    # 4. version
    check('DH_PLUGIN_VERSION is @"1.7-12"',
          '#define DH_PLUGIN_VERSION @"1.7-12"' in src)
    check('no @"1.7-11" residue', '@"1.7-11"' not in src)
    check("control Version is 1.712.0", "Version: 1.712.0" in ctl)

    # 5. preservation lines
    check("@interface AWELeftSideBarEntranceView present",
          "@interface AWELeftSideBarEntranceView : UIView @end" in src)
    check("DHIconTile not re-added (only v1.67 comment)",
          src.count("DHIconTile") == 1)
    check("v1.70 fix: dhSortPanelMask is UIView *",
          "static UIView *dhSortPanelMask = nil;" in src)
    check("v1.70 fix: watermark-dump || with parens",
          '(dump.count < 8 && [cn containsString:@"LivePhoto"]) || ' in src)

    # 6. no new hooks/groups
    check("%hook count still 91", len(re.findall(r"^%hook ", src, re.M)) == 91,
          str(len(re.findall(r"^%hook ", src, re.M))))
    check("%group count still 8", len(re.findall(r"^%group ", src, re.M)) == 8,
          str(len(re.findall(r"^%group ", src, re.M))))

    # 7. v1.7-12 new code
    check("DHGapBarReallyVisible defined",
          "static BOOL DHGapBarReallyVisible(UIView *v, UIView *cell, UIWindow *win) {" in src)
    check("DHBlockContentBottom defined",
          "static CGFloat DHBlockContentBottom(UIView *v, UIWindow *win, int depth) {" in src)
    check("DHGapBarReallyVisible called twice in candidate filter",
          src.count("DHGapBarReallyVisible(v0, gapCell, win)") == 1
          and src.count("DHGapBarReallyVisible(v, gapCell, win)") == 2)
    check("DHBlockContentBottom called from gap math (plus recursion)",
          src.count("DHBlockContentBottom(") == 3)
    m_top = re.search(r"static CGFloat DHBarContentTop\(UIView \*bar, UIWindow \*win, int depth\) \{", src)
    m_vis = re.search(r"static BOOL DHGapBarReallyVisible\(UIView \*v, UIView \*cell, UIWindow \*win\) \{", src)
    check("DHBarContentTop defined before DHGapBarReallyVisible",
          bool(m_top) and bool(m_vis) and m_top.start() < m_vis.start())
    check("hidden-bar exclusion reason recorded",
          'stringByAppendingString:@" 不可见"' in src)
    check("gap measured from block's lowest visible text line",
          "if (blockBottom > labelBottomRaw && blockBottom < barTop + shift + 2) labelBottomRaw = blockBottom;" in src)
    check("text-hit path also requires really visible",
          "&& DHGapBarReallyVisible(v, gapCell, win)) { bar = v; barTop = CGRectGetMinY(f); }" in src)
    check("ancestor walk checks hidden/alpha/layer.opacity",
          "u.hidden || u.alpha < 0.05 || u.layer.opacity < 0.05" in src)
    check("bar frame must be >= 20x8 and intersect window",
          "f.size.width < 20 || f.size.height < 8" in src
          and "CGRectIntersectsRect(f, win.bounds)" in src)
    check("label bar needs non-empty text",
          "return t.length > 0;" in src)
    check("block bottom ignores tall backgrounds (>60pt)",
          "b = f.size.height <= 60 ? CGRectGetMaxY(f) : -CGFLOAT_MAX;" in src)

    # 8. logos preprocess
    r = subprocess.run([LOGOS, LOCAL], capture_output=True, text=True,
                       timeout=120)
    check("logos.pl preprocess exit 0", r.returncode == 0, r.stderr.strip()[:120])

    failed = [n for n, ok, _ in results if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} passed")
    if failed:
        print("FAILED: " + ", ".join(failed))
        sys.exit(1)


if __name__ == "__main__":
    main()
