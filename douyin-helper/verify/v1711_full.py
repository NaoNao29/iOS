#!/usr/bin/env python3
"""Verify DouyinHelper v1.7-11 (display v1.7-11, control 1.711.0).

Checks the user-supplied patch against the local v1.7-10 base and the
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
PATCH = os.path.join(WS, "user", "files", "DouyinHelper-v1.7-11.patch")
UPLOADED = os.path.join(WS, "user", "files", "Tweak-dc439809.xm")
UPLOADED_CONTROL = os.path.join(WS, "user", "files", "control-6dd36dcd.bin")
BACKUP = os.path.join(WS, "douyin-helper", "Tweak.xm.v1710.bak")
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

    # 1. patch base is the v1.7-10 target blob
    base = open(PATCH, encoding="utf-8", errors="replace").read()
    check("patch base index is 9807136 (v1.7-10 target blob)",
          "index 9807136..7f1c60f" in base)
    r = subprocess.run(["git", "hash-object", BACKUP],
                       capture_output=True, text=True)
    check("v1.7-10 backup hash-object starts with 9807136",
          r.stdout.strip().startswith("9807136"), r.stdout.strip()[:12])

    # 2. apply patch to v1.7-10 backup, result byte-identical to uploaded file
    with tempfile.TemporaryDirectory() as td:
        d = os.path.join(td, "douyin-helper")
        os.makedirs(d)
        for f in ("Tweak.xm", "control"):
            with open(os.path.join(d, f), "wb") as out:
                out.write(open(os.path.join(WS, "douyin-helper",
                                            f + ".v1710.bak"), "rb").read())
        r = subprocess.run(["git", "apply", PATCH], cwd=td,
                           capture_output=True, text=True)
        check("git apply --check/apply clean", r.returncode == 0, r.stderr.strip()[:120])
        applied = open(os.path.join(d, "Tweak.xm"), "rb").read()
        check("apply result byte-identical to uploaded Tweak-dc439809.xm",
              applied == open(UPLOADED, "rb").read())
        check("apply result control identical to uploaded control-6dd36dcd.bin",
              open(os.path.join(d, "control"), "rb").read() ==
              open(UPLOADED_CONTROL, "rb").read())

    # 3. local file == uploaded file
    check("local Tweak.xm == uploaded file",
          sha256(LOCAL) == sha256(UPLOADED),
          sha256(LOCAL)[:12])
    check("local control == uploaded control", ctl == upctl)

    # 4. version
    check('DH_PLUGIN_VERSION is @"1.7-11"',
          '#define DH_PLUGIN_VERSION @"1.7-11"' in src)
    check('no @"1.7-10" residue', '@"1.7-10"' not in src)
    check("control Version is 1.711.0", "Version: 1.711.0" in ctl)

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

    # 7. v1.7-11 new code
    check("forward decl DHGapRefreshForController present",
          "static void DHGapRefreshForController(UIViewController *vc);" in src)
    check("DHApplyCapsuleGlass defined",
          "static BOOL DHApplyCapsuleGlass(UIView *capsule, UIVisualEffectView *blur) {" in src)
    check("DHCapsuleDropIn defined",
          "static void DHCapsuleDropIn(UIView *capsule, BOOL glass) {" in src)
    check("DHApplyCapsuleGlass called in toast and download card",
          src.count("DHApplyCapsuleGlass(capsule, blur)") == 2)
    check("DHCapsuleDropIn called twice",
          src.count("DHCapsuleDropIn(capsule, glass)") == 2)
    check("DHGapRefreshForController defined and called from viewDidAppear",
          "static void DHGapRefreshForController(UIViewController *vc) {" in src
          and "DHGapRefreshForController(self);" in src)
    m_decl = re.search(r"static void DHGapRefreshForController\(UIViewController \*vc\);", src)
    m_call = src.find("DHGapRefreshForController(self);")
    m_def = re.search(r"static void DHGapRefreshForController\(UIViewController \*vc\) \{", src)
    check("forward decl precedes call and definition",
          bool(m_decl) and m_call > 0 and bool(m_def)
          and m_decl.start() < m_call < m_def.start())
    check("capsule glass: shadow + spring drop-in",
          "shadowOpacity = 0.18" in src
          and "usingSpringWithDamping:0.72" in src)
    check("right-column cache key declared and used",
          "static char kDHGapRightCacheKey;" in src
          and "objc_getAssociatedObject(root, &kDHGapRightCacheKey)" in src)
    check("sweep prunes offscreen clipping views",
          "if (v.clipsToBounds || [v isKindOfClass:[UITableViewCell class]]" in src)
    check("window-wide sweep skipped when gapCell exists",
          "if (!views.count && !gapCell)" in src)
    check("text fallback scans gapCell only when present",
          "if (gapCell) [stack addObject:gapCell];" in src)
    check("delayed re-check deduped per label",
          "static NSHashTable *later = nil;" in src
          and "[later containsObject:label]" in src)
    check("gap refresh delays 0.05/0.3/0.8",
          "@[@0.05, @0.3, @0.8]" in src)
    check("refresh throttled to one round per label per 0.25s",
          "kDHGapRefreshAtKey" in src and "< 0.25" in src)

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
