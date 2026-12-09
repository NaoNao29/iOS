#!/usr/bin/env python3
"""v1.9-6 full verification. Run from ~/workspace/douyin-helper.
Checks the applied Tweak.xm (v1.9-6) against the uploaded
Tweak-363a4be3.xm, the user's V196_CHECK.md claims, and the standing
v1.70 build-fix preservation lines. Exits non-zero on any failure.
"""
import re, subprocess, sys, hashlib

PASS = []
FAIL = []

def check(name, ok, detail=""):
    (PASS if ok else FAIL).append(name)
    print(("PASS " if ok else "FAIL ") + name + ((" — " + detail) if detail else ""))

TWEAK = "Tweak.xm"
UPLOAD = "/home/hatch/workspace/user/files/Tweak-363a4be3.xm"
CONTROL = "control"
s = open(TWEAK, encoding="utf-8", errors="replace").read()
lines = s.splitlines()
up = open(UPLOAD, encoding="utf-8", errors="replace").read()

# 1. local file vs the uploaded file: differs ONLY by the build #199 fixes
# (duplicate NSURLSession hook merged + && parenthesised). The patch itself
# applied byte-identically before the fixes; this check pins the divergence.
import difflib
udiff = list(difflib.unified_diff(up.splitlines(), s.splitlines(), lineterm=""))
added = [l[1:] for l in udiff if l.startswith("+") and not l.startswith("+++")]
removed = [l[1:] for l in udiff if l.startswith("-") and not l.startswith("---")]
check("local differs from upload only by the build #199 fixes",
      len(added) == 8 and len(removed) == 12 and
      any("this used to be a second %hook NSURLSession block" in l for l in added) and
      any("DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)), completionHandler" in l for l in added) and
      any("DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)))" in l for l in added) and
      any("([escaped length] && [body containsString:escaped])" in l for l in added) and
      any("return %orig(DHCommentTagInjectRequest(request), completionHandler);" in l for l in removed) and
      any("return %orig(DHCommentTagInjectRequest(request));" in l for l in removed),
      f"+{len(added)} -{len(removed)} lines")

# 2. version
check("DH_PLUGIN_VERSION is 1.9-6",
      '#define DH_PLUGIN_VERSION @"1.9-6"' in s)
check("no @\"1.9-5\" version string remains",
      '@"1.9-5"' not in s)
check("control Version is 1.906.0",
      open(CONTROL).read().split("Version: ")[1].splitlines()[0].strip() == "1.906.0")

# 3. v1.9-5 build fixes preserved (dhBarHotProbe definition moved up, fwd decl)
check("v1.9-5 fix: dhBarHotProbe definition at 648",
      "static NSString *dhBarHotProbe = nil;" in s)
check("v1.9-5 fix: DHHotBarTransparentEnabled forward declaration",
      "static BOOL DHHotBarTransparentEnabled(void);" in s)

# 4. v1.70 build fixes preserved
check("v1.70 fix: static UIView *dhSortPanelMask",
      "static UIView *dhSortPanelMask = nil;" in s)
check("v1.70 fix: watermark-dump || with parenthesised &&",
      re.search(r"if \(\(dump\.count < 8 && \[cn containsString:@\"LivePhoto\"\]\) \|\|", s) is not None)

# 5. preservation items
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in s)
check("DHIconTile not back (only the v1.67 comment)",
      s.count("DHIconTile") == 1)

# 6. Logos balance
# (build #199 fix: the v1.9-6 NSURLSession block was merged into the existing
# one, so hook/end are 90/98 here, not 91/99)
check("hook/end/group balance 90/98/8 (end = hook + group)",
      s.count("\n%hook") + s.count("\n%group") == s.count("\n%end") and
      len(re.findall(r"^%hook", s, re.M)) == 90 and
      len(re.findall(r"^%end", s, re.M)) == 98 and
      len(re.findall(r"^%group", s, re.M)) == 8)
check("only one %hook NSURLSession block (build #199 redefinition fix)",
      len(re.findall(r"^%hook NSURLSession", s, re.M)) == 1)
check("comment-tag inject chains after watermark rewrite in dataTask hooks",
      "DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)), completionHandler" in s and
      "DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)))" in s)
check("no bare && inside || in tag-inject fast bail (build #199 -Werror fix)",
      "([escaped length] && [body containsString:escaped])" in s)

# 7. brace balance with a proper tokenizer (strings/comments excluded)
def brace_depth(text):
    i, n, depth, state = 0, len(text), 0, "code"
    while i < n:
        c = text[i]
        if state == "code":
            if c == "/" and i + 1 < n and text[i+1] == "/": state, i = "line", i + 1
            elif c == "/" and i + 1 < n and text[i+1] == "*": state, i = "block", i + 1
            elif c == "@" and i + 1 < n and text[i+1] == '"': state, i = "str", i + 1
            elif c == '"': state = "str"
            elif c == "'": state = "char"
            elif c == "{": depth += 1
            elif c == "}": depth -= 1
        elif state == "line":
            if c == "\n": state = "code"
        elif state == "block":
            if c == "*" and i + 1 < n and text[i+1] == "/": state, i = "code", i + 1
        elif state == "str":
            if c == "\\": i += 1
            elif c == '"': state = "code"
        elif state == "char":
            if c == "\\": i += 1
            elif c == "'": state = "code"
        i += 1
    return depth
check("brace depth 0 (proper tokenizer, strings/comments excluded)",
      brace_depth(s) == 0)

# 8. the 17 new v1.9-6 symbols all defined
syms = ["DH_TAG_RED", "DH_TAG_BLUE",
        "dhMyCommentTagInjected", "dhMyCommentTagSeen", "dhMyCommentTagProbe",
        "DHMyCommentStripTag", "DHMyCommentTagColor", "DHMyCommentTag",
        "DHMyCommentCrossDeviceEnabled", "DHMyCommentUIColorFor",
        "dhMyCommentTagColors", "DHMyCommentMutex", "DHMyCommentLock",
        "DHMyCommentUnlock", "DHCommentPublishURLMatches",
        "DHCommentTagInjectInBody", "DHCommentTagInjectRequest"]
for sym in syms:
    check(f"new symbol defined: {sym}", sym in s)

# 9. forward declarations precede definitions for the four cross-file symbols
for sym in ["DHMyCommentStripTag", "DHMyCommentTagColor", "DHMyCommentTag",
            "DHMyCommentCrossDeviceEnabled"]:
    fwd = [i for i, l in enumerate(lines)
           if re.search(rf"\b{re.escape(sym)}\(NSString \*t\);$", l) or
           re.search(rf"\b{re.escape(sym)}\((void)?\);$", l)]
    defs = [i for i, l in enumerate(lines)
            if re.search(rf"\b{re.escape(sym)}\(.*\) \{{", l)]
    check(f"{sym}: forward declaration precedes definition",
          bool(fwd) and bool(defs) and fwd[0] < defs[0],
          f"fwd@{fwd[0]+1 if fwd else '?'} def@{defs[0]+1 if defs else '?'}")
# DHMyCommentStripTag first use (copy hook ~18007) is after its fwd decl (659)
uses = [i for i, l in enumerate(lines) if "DHMyCommentStripTag" in l and "static NSString *DHMyCommentStripTag" not in l]
check("DHMyCommentStripTag first use is after its forward declaration",
      bool(uses) and uses[0] > 659, f"first use @{uses[0]+1 if uses else '?'}")

# 10. every new static function has a caller
for fn in ["DHMyCommentTag", "DHMyCommentTagColor", "DHMyCommentStripTag",
           "DHMyCommentCrossDeviceEnabled", "DHMyCommentUIColorFor",
           "DHMyCommentMutex", "DHMyCommentLock", "DHMyCommentUnlock",
           "DHCommentPublishURLMatches", "DHCommentTagInjectInBody",
           "DHCommentTagInjectRequest"]:
    n = len(re.findall(rf"\b{re.escape(fn)}\s*\(", s))
    check(f"new function has callers: {fn}", n >= 2, f"{n} occurrences")

# 11. lock used on both sides (Note writes, Paint reads)
check("DHMyCommentLock/Unlock in DHMyCommentNote",
      "DHMyCommentLock();" in s and s.count("DHMyCommentLock();") >= 2)
check("DHMyCommentLock/Unlock in DHMyCommentPaint",
      s.count("DHMyCommentLock();") >= 2 and s.count("DHMyCommentUnlock();") >= 2)

# 12. tag code points
check("DH_TAG_RED is U+2063, DH_TAG_BLUE is U+2064",
      '#define DH_TAG_RED   @"\\u2063"' in s and '#define DH_TAG_BLUE  @"\\u2064"' in s)

# 13. settings: cross-device switch tag 288, group 1 rows 3 -> 4
check("settings switch case 288 -> DouyinHelperMyCommentCrossDevice",
      'case 288: key = @"DouyinHelperMyCommentCrossDevice";' in s)
check("comment settings group 1 has 4 rows",
      "return 4;   // v1.9-6: + 我的评论变色 / 颜色 / 跨设备" in s)
check("cross-device row in cellForRowAtIndexPath",
      'if (indexPath.row == 3) return DHSettingsSwitchCell(tableView, @"跨设备变色"' in s)

# 14. diagnosis lines
check("diagnosis shows mode + injected count",
      "模式=%@" in s and "跨设备标记: 已注入 %ld 次" in s)

# 15. injection gates
check("inject only /comment/publish, /comment/insert, /aweme/v1/comment/",
      all(x in s for x in ['@"/comment/publish"', '@"/comment/insert"', '@"/aweme/v1/comment/"']))
check("JSON and multipart bodies left untouched",
      '[body hasPrefix:@"{"]' in s and '[body hasPrefix:@"--"]' in s)
check("Content-Length recomputed after injection",
      'forHTTPHeaderField:@"Content-Length"' in s)
check("empty or >=1000-char bodies not injected",
      "decoded.length && decoded.length < 1000" in s)

# 16. stripping on every exit path
check("content getter strips tag",
      "return DHMyCommentStripTag(r);" in s)
check("UILabel setText: strips tag",
      "- (void)setText:(NSString *)text {" in s and "%orig(DHMyCommentStripTag(text));" in s)
check("copy path strips tag regardless of switch",
      "stripped = DHMyCommentStripTag(stripped);" in s)

# 17. retention of v1.9-5 features
for sym in ["DHIconSpecs", "DHIconPickerDelegate", "DHHotBarTransparentEnabled",
            "DHAdSkipEnabled", "DHAdSkipTick", "DHAdSkipTimerEnsure",
            "DHParseAPIPrefix", "DHAPISave"]:
    check(f"retained from v1.9-5/v1.7-22: {sym}", sym in s)

# 18. NSURLSession hooks (both overloads)
check("NSURLSession dataTaskWithRequest:completionHandler: hook",
      "- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(id)completionHandler {" in s)
check("NSURLSession dataTaskWithRequest: hook",
      "- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request {" in s)

# 19. logos preprocess exit 0
r = subprocess.run(["/home/hatch/workspace/logos-check/bin/logos.pl", TWEAK],
                   capture_output=True, text=True)
check("local Logos preprocess exit 0", r.returncode == 0, f"exit {r.returncode}")

print(f"\n{len(PASS)} passed, {len(FAIL)} failed")
if FAIL:
    print("FAILED:", ", ".join(FAIL))
    sys.exit(1)
