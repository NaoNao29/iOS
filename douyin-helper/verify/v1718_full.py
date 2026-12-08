#!/usr/bin/env python3
"""Full verification for DouyinHelper v1.7-18.

Checks, against douyin-helper/Tweak.xm and douyin-helper/control:
- version bump, control version, preservation lines (v1.70 fixes, @interface)
- deleted symbols have zero remaining references (except DHDismissSortPanel,
  whose patch only removed a duplicate forward declaration)
- new/renamed symbols exist with forward decl + definition + callers
- surviving helpers referenced by the refactored gap code still exist
- no new %hook / %group counts vs v1.7-17 (91 / 8)
"""
import re
import sys
from pathlib import Path

ROOT = Path.home() / "workspace" / "douyin-helper"
TWEAK = ROOT / "Tweak.xm"
CONTROL = ROOT / "control"

checks = []


def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))
    print(("PASS " if ok else "FAIL ") + name + (f" — {detail}" if detail else ""))


def count(pat, text):
    return len(re.findall(pat, text))


def main():
    src = TWEAK.read_text(errors="replace")
    ctl = CONTROL.read_text(errors="replace")

    # --- version / control ---
    check("version is 1.7-18", '@"1.7-18"' in src)
    check("no 1.7-17 version string", '@"1.7-17"' not in src)
    check("control Version 1.718.0", "Version: 1.718.0" in ctl)
    check("line count 19709 (wc -l)", src.count("\n") == 19709,
          f"got {src.count(chr(10))}")

    # --- preservation lines ---
    check("@interface AWELeftSideBarEntranceView kept",
          "@interface AWELeftSideBarEntranceView : UIView @end" in src)
    check("DHIconTile only the v1.67 comment",
          count(r"DHIconTile", src) == 1)
    check("v1.70 fix: dhSortPanelMask decl",
          "static UIView *dhSortPanelMask" in src)
    check("v1.70 fix: watermark || with parens",
          "(dump.count < 8 && [cn containsString:@\"LivePhoto\"]) ||" in src)

    # --- deleted symbols: zero refs ---
    deleted = [
        "DHReloadVisibleSettingsTable",
        "dhCommentOpenPollProbe",
        "dhUpgradeBlockedCount",
        "dhTwoFingerOpenCount",
        "DHPublishBarGapFromBar",
        "DHGapPokeFromView",
        "DHGapPokeForBar",
        "DHSchedulePublishBarGapWithBar",
        "DHBarContentSpanAcc",
    ]
    for sym in deleted:
        check(f"deleted {sym}: 0 refs", count(re.escape(sym), src) == 0,
              f"got {count(re.escape(sym), src)}")
    # DHBarContentSpanAcc is a substring of DHBarContentSpan checks; check the
    # base name separately without double counting the Acc variant.
    base = len(re.findall(r"DHBarContentSpan(?!Acc)", src))
    check("deleted DHBarContentSpan: 0 refs", base == 0, f"got {base}")
    check("no '内容太窄' exclusion left", "内容太窄" not in src)
    check("no (void)knownBar left", "(void)knownBar" not in src)
    check("no knownBar param left", "knownBar" not in src)

    # --- DHDismissSortPanel: only the duplicate fwd decl was removed ---
    check("DHDismissSortPanel def exists",
          re.search(r"static void DHDismissSortPanel\(void\) \{", src) is not None)
    check("DHDismissSortPanel fwd decl exists",
          "static void DHDismissSortPanel(void);" in src)
    calls = len(re.findall(r"DHDismissSortPanel\(\);", src))
    check("DHDismissSortPanel has callers", calls >= 1, f"{calls} calls")

    # --- new / renamed symbols ---
    check("DHGapMeasureSoon fwd decl", "static void DHGapMeasureSoon(UIView *label);" in src)
    check("DHGapMeasureSoon def",
          re.search(r"static void DHGapMeasureSoon\(UIView \*label\) \{", src) is not None)
    check("DHGapMeasureSoon has callers",
          len(re.findall(r"DHGapMeasureSoon\(l\)", src)) >= 1)
    check("DHGapPoke fwd decl", "static void DHGapPoke(UIView *v);" in src)
    check("DHGapPoke def",
          re.search(r"static void DHGapPoke\(UIView \*v\) \{", src) is not None)
    check("DHGapPoke has callers", len(re.findall(r"DHGapPoke\(", src)) >= 5)
    check("DHGapIsClearedBar def",
          "static BOOL DHGapIsClearedBar(UIView *v)" in src)
    check("DHGapIsClearedBar used in hooks",
          len(re.findall(r"DHGapIsClearedBar\(", src)) >= 5)
    check("kDHGapBarKindKey decl + set + read",
          count(r"kDHGapBarKindKey", src) == 3, f"got {count(r'kDHGapBarKindKey', src)}")
    check("barRow tracked in Core", "barRow" in src)
    check("kind from associated object",
          "objc_getAssociatedObject(barRow, &kDHGapBarKindKey)" in src)

    # --- surviving helpers still referenced ---
    for sym, minimum in [
        ("DHBarTextOf", 2), ("DHGapCellOf", 2), ("DHGapOnScreen", 2),
        ("DHGapBarReallyVisible", 2), ("DHBarTextView", 2),
        ("DHBarKindOfRow", 2), ("DHGapCellAtRest", 2),
        ("DHGapCurrentLabel", 2), ("DHGapChainHidden", 2),
        ("DHSchedulePublishBarGap", 3),
    ]:
        check(f"helper {sym} still present",
              count(re.escape(sym), src) >= minimum,
              f"got {count(re.escape(sym), src)}")
    check("kDHGapRestTriesKey still used",
          count(r"kDHGapRestTriesKey", src) >= 3)
    check("gDHGapClearedBars still used",
          count(r"gDHGapClearedBars", src) >= 4)

    # --- hook/group counts unchanged vs v1.7-17 (line-anchored, like grep ^%hook) ---
    hooks = len(re.findall(r"^%hook", src, re.MULTILINE))
    groups = len(re.findall(r"^%group", src, re.MULTILINE))
    check("%hook count 91", hooks == 91, f"got {hooks}")
    check("%group count 8", groups == 8, f"got {groups}")

    failed = [c for c in checks if not c[1]]
    print(f"\n{len(checks) - len(failed)}/{len(checks)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
