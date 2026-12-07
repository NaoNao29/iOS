#!/usr/bin/env python3
"""Verify DouyinHelper v1.7-10 (display v1.7-10, control 1.710.0).

Checks the user-supplied patch against the local v1.79 base and the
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
PATCH = os.path.join(WS, "user", "files", "DouyinHelper-v1.7-10.patch")
UPLOADED = os.path.join(WS, "user", "files", "Tweak-f1f8816c.xm")
UPLOADED_CONTROL = os.path.join(WS, "user", "files", "control-2cd39e78.bin")
BACKUP = os.path.join(WS, "douyin-helper", "Tweak.xm.v179.bak")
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
    up = open(UPLOADED, encoding="utf-8", errors="replace").read()
    ctl = open(CONTROL, encoding="utf-8", errors="replace").read()
    upctl = open(UPLOADED_CONTROL, encoding="utf-8", errors="replace").read()

    # 1. patch base is the v1.79 target blob
    base = open(PATCH, encoding="utf-8", errors="replace").read()
    check("patch base index is 5b15582 (v1.79 target blob)",
          "index 5b15582..9807136" in base)
    r = subprocess.run(["git", "hash-object", BACKUP],
                       capture_output=True, text=True)
    check("v1.79 backup hash-object starts with 5b15582",
          r.stdout.strip().startswith("5b15582"), r.stdout.strip()[:12])

    # 2. apply patch to v1.79 backup, result byte-identical to uploaded file
    with tempfile.TemporaryDirectory() as td:
        d = os.path.join(td, "douyin-helper")
        os.makedirs(d)
        for f in ("Tweak.xm", "control"):
            with open(os.path.join(d, f), "wb") as out:
                out.write(open(os.path.join(WS, "douyin-helper",
                                            f + ".v179.bak"), "rb").read())
        r = subprocess.run(["git", "apply", PATCH], cwd=td,
                           capture_output=True, text=True)
        check("git apply --check/apply clean", r.returncode == 0, r.stderr.strip()[:120])
        applied = open(os.path.join(d, "Tweak.xm"), "rb").read()
        check("apply result byte-identical to uploaded Tweak-f1f8816c.xm",
              applied == open(UPLOADED, "rb").read())
        check("apply result control identical to uploaded control-2cd39e78.bin",
              open(os.path.join(d, "control"), "rb").read() ==
              open(UPLOADED_CONTROL, "rb").read())

    # 3. local file == uploaded file
    check("local Tweak.xm == uploaded file",
          sha256(LOCAL) == sha256(UPLOADED),
          sha256(LOCAL)[:12])
    check("local control == uploaded control", ctl == upctl)

    # 4. version
    check('DH_PLUGIN_VERSION is @"1.7-10"',
          '#define DH_PLUGIN_VERSION @"1.7-10"' in src)
    check('no @"1.7-9" residue', '@"1.7-9"' not in src)
    check("control Version is 1.710.0", "Version: 1.710.0" in ctl)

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

    # 7. v1.7-10 new code
    check("dhBarGapProbeRelated defined",
          "static NSString *dhBarGapProbeRelated = nil;" in src)
    check("dhBarGapProbeCollection defined",
          "static NSString *dhBarGapProbeCollection = nil;" in src)
    check("diagnosis adds 相关搜索最近/合集最近 lines",
          "相关搜索最近:" in src and "合集最近:" in src)
    check("DHBarContentTop defined and called",
          "static CGFloat DHBarContentTop(UIView *bar, UIWindow *win, int depth)" in src
          and "DHBarContentTop(v0, win, 0)" in src)
    check("probe string carries bar top y",
          "条=%@ 顶y%.0f" in src)
    check("per-kind probe assignment present",
          "dhBarGapProbeRelated = dhBarGapProbe" in src
          and "dhBarGapProbeCollection = dhBarGapProbe" in src)
    check("kind classification uses AWEPlayInteractionSearchAnchorView",
          'NSClassFromString(@"AWEPlayInteractionSearchAnchorView")' in src)
    m_def = re.search(r"static NSInteger DHBarKindOfRow", src)
    m_use = src.find("kind = DHBarKindOfRow(u)")
    check("DHBarKindOfRow defined before its new use",
          bool(m_def) and m_use > 0 and m_def.start() < m_use)
    m_bt = re.search(r"CGFloat barTop = 0;", src)
    m_bt_use = src.find("顶y%.0f")
    check("barTop defined before probe use",
          bool(m_bt) and m_bt_use > 0 and m_bt.start() < m_bt_use)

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
