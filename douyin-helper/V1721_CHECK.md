# DouyinHelper v1.7-21 check

- Version: `DH_PLUGIN_VERSION @"1.7-21"` (display v1.7-21), control **1.721.0**.
- Base: patch `DouyinHelper-v1.7-21.patch` (113 lines) base index `6733729` = v1.7-20
  target blob. Backup `Tweak.xm.v1720.bak` hashes to `67337294040b…` (patch base
  confirmed). `git apply --check` passed; apply result **byte-identical** to
  uploaded `Tweak-924da379.xm` (SHA-256 `924da37902d19ed9aada3310e91f36420cd13adb8f1e69d8954a3092df25e599`).
  control identical to uploaded `control-7b7d92f4.bin` (Version 1.721.0; `.bin` is
  just the phone-upload suffix for plain-text control, not changed to 1.7.21.0).
- Lines: 20,042 → 20,076 (+34).
- Preservation: `@interface AWELeftSideBarEntranceView : UIView @end` retained at
  line 18177. DHIconTile not back (1 hit = v1.67 comment). Both v1.70 build fixes
  present (1680 `static UIView *dhSortPanelMask`, 16592 `||` with parens).
- No new %hook / %group (91 / 8, same as v1.7-20). Pure ObjC/UIKit + runtime;
  no AwemeCore signature check needed. `#import <objc/runtime.h>` at line 7.
- New code (all in the ad-probe area, ~19715–19880):
  - `DHAdProbeSafeGet` (19719, defined once): reads a key only when it is a
    declared strong/copy object property (`T@` prefix and `,&` or `,C` in
    attributes), via `class_getProperty` + `DHValueForKeySafe` (declared line
    888, defined 2195). Callers: 19812 (chapter lists), 19829 (player keys);
    definition precedes both uses.
  - `DHAdProbeProps` safe read: objects readable only if strong/copy; plain
    numbers (`cislqCISLQfdB`) readable; everything else shows its type only
    (`(T@...)` / `(q)` etc.) instead of calling the getter. This fixes the
    diag page crash: calling an arbitrary getter on an assign/unsafe pointer
    to a freed object is a hard crash `@try` cannot catch.
  - `DHAdSkipProbeBuild` chapter/player keys now go through `DHAdProbeSafeGet`.
  - Crash guard: `DHAdProbeBlocked` / `DHAdProbeMark` (19854–19855) with
    NSUserDefaults flag `DouyinHelperAdProbeRunning`. The flag is set while a
    probe runs; if the app dies mid-probe the flag survives and the probe stays
    off from then on. Tick returns early when blocked; report returns the
    cached probe or "上次探查时闪退，探查已自动关闭（其余诊断正常）".
    Tick and report both mark YES before and NO after the build.
- Logos preprocess (`~/workspace/logos-check/bin/logos.pl`) exit 0 (20,104-line
  output, no errors).
- Verify script `verify/v1721_full.py`: **32/32 passed**.
- No security-check block at start of work.

## Push / Build

(to be filled after push)
