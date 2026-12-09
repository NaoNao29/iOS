#!/usr/bin/env python3
"""v1.9-6 revision 2 / NSURLSession probe (2026-12-09) full verification.
Run from ~/workspace/douyin-helper. The user uploaded only a full Tweak.xm
(Tweak-f6c53cb7.xm, no patch, no control); it is based on the pre-revision
state, so it re-introduced the build #199 problems. The local Tweak.xm is
the upload PLUS only the re-applied build #199 fixes (third time):
duplicate NSURLSession hook merged (probe + tag inject + watermark rewrite
chained in one block, uploadTask probes only) + && parenthesised.
Exits non-zero on any failure.
"""
import re, subprocess, sys, os, shutil, tempfile

PASS = []
FAIL = []

def check(name, ok, detail=""):
    (PASS if ok else FAIL).append(name)
    print(("PASS " if ok else "FAIL ") + name + ((" — " + detail) if detail else ""))

TWEAK = "Tweak.xm"
UPLOAD = "/home/hatch/workspace/user/files/Tweak-f6c53cb7.xm"
CONTROL = "control"
s = open(TWEAK, encoding="utf-8", errors="replace").read()
lines = s.splitlines()
up = open(UPLOAD, encoding="utf-8", errors="replace").read()

# 0. uploaded file vs delivered v1.9-6 revision: 66 diff lines, version unchanged
import difflib as _dl
delivered = open("Tweak.xm.v196r.bak", encoding="utf-8", errors="replace").read()
d0 = list(_dl.unified_diff(delivered.splitlines(), up.splitlines(), lineterm=""))
# plain `diff` output was 66 lines total: 10 removed + 42 added + 14 hunk headers
check("upload differs from delivered revision by 10 removed / 42 added lines",
      len([l for l in d0 if l.startswith("-") and not l.startswith("---")]) == 10 and
      len([l for l in d0 if l.startswith("+") and not l.startswith("+++")]) == 42)
check("upload is still version 1.9-6 (no version bump in this round)",
      '#define DH_PLUGIN_VERSION @"1.9-6"' in up)
check("upload has two %hook NSURLSession blocks (build #199 problem re-introduced)",
      len(re.findall(r"^%hook NSURLSession", up, re.M)) == 2)
check("upload has the bare && inside || (build #199 problem re-introduced)",
      "[escaped length] && [body containsString:escaped]) return body;" in up and
      "([escaped length] && [body containsString:escaped])" not in up)

# 1. local file vs the uploaded file: differs ONLY by the re-applied build fixes
import difflib
udiff = list(difflib.unified_diff(up.splitlines(), s.splitlines(), lineterm=""))
added = [l[1:] for l in udiff if l.startswith("+") and not l.startswith("+++")]
removed = [l[1:] for l in udiff if l.startswith("-") and not l.startswith("---")]
check("local differs from upload only by the re-applied build fixes",
      len(added) == 15 and len(removed) == 20 and
      any("re-applied a third time in the v1.9-6 revision 2" in l for l in added) and
      any("DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)), completionHandler" in l for l in added) and
      any("DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)))" in l for l in added) and
      any("([escaped length] && [body containsString:escaped])" in l for l in added) and
      any("uploadTaskWithRequest:(NSURLRequest *)request fromData:(NSData *)data" in l for l in added) and
      any("return %orig(DHCommentTagInjectRequest(request), completionHandler);" in l for l in removed) and
      any("return %orig(DHCommentTagInjectRequest(request));" in l for l in removed) and
      any("[escaped length] && [body containsString:escaped]) return body;" in l for l in removed),
      f"+{len(added)} -{len(removed)} lines")

# 2. version unchanged (revision, not a new version)
check("DH_PLUGIN_VERSION is still 1.9-6",
      '#define DH_PLUGIN_VERSION @"1.9-6"' in s)
check("no @\"1.9-5\" version string remains",
      '@"1.9-5"' not in s)
check("control Version is still 1.906.0",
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
      re.search(r"if \(\(dump\.count < 8 && \[cn containsString:@\"LivePhoto\"\]\).* \|\|", s) is not None)

# 5. preservation items
check("@interface AWELeftSideBarEntranceView retained",
      "@interface AWELeftSideBarEntranceView : UIView @end" in s)
check("DHIconTile not back (only the v1.67 comment)",
      s.count("DHIconTile") == 1)

# 6. Logos balance (merged NSURLSession block: 90/98/8, same as delivered v1.9-6 revision)
check("hook/end/group balance 90/98/8 (end = hook + group)",
      len(re.findall(r"^%hook", s, re.M)) == 90 and
      len(re.findall(r"^%end", s, re.M)) == 98 and
      len(re.findall(r"^%group", s, re.M)) == 8)
check("only one %hook NSURLSession block (build #199 redefinition fix, re-applied)",
      len(re.findall(r"^%hook NSURLSession", s, re.M)) == 1)
check("only one %hook AWENetworkService block",
      len(re.findall(r"^%hook AWENetworkService", s, re.M)) == 1)
check("comment-tag inject chains after watermark rewrite in dataTask hooks",
      "DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)), completionHandler" in s and
      "DHCommentTagInjectRequest(DHShareLiveRewriteRequest(request)))" in s)
check("no bare && inside || in tag-inject fast bail (build #199 -Werror fix, re-applied)",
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

# 8. revision additions: publish probe ("发布探测")
for sym in ["dhCommentPostSeen", "dhCommentPostLastURL", "dhCommentPostUrlLog"]:
    check(f"publish probe var defined: {sym}", sym in s)
check("publish probe vars incremented/recorded in AWENetworkService post hook",
      "dhCommentPostSeen++;" in s and "dhCommentPostLastURL = " in s and
      "dhCommentPostUrlLog = [dhCommentPostUrlLog stringByAppendingFormat:" in s)
check("diagnosis shows publish probe lines (renamed this round)",
      "发布探测: AWENetworkService POST %ld 次" in s and "评论类 POST: %@" in s)
check("AWENetworkService post hook exists (class method, id return)",
      "+ (id)postWithURLString:(NSString *)URLString params:(id)params completion:(id)completion {" in s)
check("AWENetworkService get hook exists (class method, id return)",
      "+ (id)getWithURLString:(NSString *)URLString params:(id)params completion:(id)completion {" in s)
check("AWENetworkService post hook records every POST and injects tag on match",
      "if (DHCommentPublishURLMatches(URLString)) params = DHCommentTagInjectParams(params);" in s)
check("post hook still returns %orig with possibly-replaced params",
      "return %orig(URLString, params, completion);" in s)

# 9. revision additions: params-dict injection (primary route) + ShouldPaint
for sym in ["DHCommentTagInjectParams", "DHMyCommentShouldPaint"]:
    check(f"revision function defined: {sym}", sym in s)
check("DHCommentTagInjectParams has a caller (AWENetworkService post)",
      len(re.findall(r"DHCommentTagInjectParams\(", s)) >= 2)
check("DHMyCommentShouldPaint has a caller (UILabel setText:)",
      len(re.findall(r"DHMyCommentShouldPaint\(", s)) >= 2)
check("DHMyCommentShouldPaint defined before its use in setText:",
      s.index("static BOOL DHMyCommentShouldPaint(NSString *text) {") <
      s.index("if (DHMyCommentShouldPaint(text))"))
check("DHCommentTagInjectParams defined before its use in AWENetworkService post",
      s.index("static id DHCommentTagInjectParams(id params) {") <
      s.index("if (DHCommentPublishURLMatches(URLString)) params = DHCommentTagInjectParams(params);"))
check("DHCommentTagInjectParams copies the dict, never mutates caller's object",
      "NSMutableDictionary *m = [(NSDictionary *)params mutableCopy];" in s)
check("DHCommentTagInjectParams tags text/content fields only, skips already-tagged",
      '[keyLower isEqualToString:@"text"]' in s and
      '[keyLower isEqualToString:@"content"]' in s and
      "[s containsString:DH_TAG_RED] || [s containsString:DH_TAG_BLUE]" in s)
check("DHCommentTagInjectParams increments the injected counter",
      "dhMyCommentTagInjected++;" in s)
check("setText: forwards tagged bodies to setAttributedText: so they colour",
      "NSAttributedString *painted = DHMyCommentPaint([[NSAttributedString alloc] initWithString:text]);" in s and
      "[self setAttributedText:painted]; return;" in s)
check("DHMyCommentKey exists (used by DHMyCommentShouldPaint)",
      "static NSString *DHMyCommentKey(NSString *t) {" in s)

# 10. KNOWN OPEN ISSUE (NOT fixed in this revision — awaiting user decision):
# DHCommentTagInjectInBody still re-encodes with URLQueryAllowedCharacterSet,
# which does NOT escape & = +. A body containing & (e.g. A&B) breaks the field
# boundary server-side and the tag is lost; a literal + reads back as a space.
# This check pins the current state so nobody silently claims it fixed.
check("KNOWN OPEN: tag-inject body re-encode still uses URLQueryAllowedCharacterSet (not fixed)",
      s.count("URLQueryAllowedCharacterSet") == 2 and
      "[tag stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]]" in s and
      "[tagged stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]]" in s)

# 11. v1.9-6 cross-device tag machinery still present
for sym in ["DH_TAG_RED", "DH_TAG_BLUE", "dhMyCommentTagInjected",
            "DHMyCommentStripTag", "DHMyCommentTagColor", "DHMyCommentTag",
            "DHMyCommentCrossDeviceEnabled", "dhMyCommentTagColors",
            "DHCommentPublishURLMatches", "DHCommentTagInjectInBody",
            "DHCommentTagInjectRequest"]:
    check(f"v1.9-6 tag machinery present: {sym}", sym in s)
check("tag code points U+2063 red / U+2064 blue",
      '#define DH_TAG_RED   @"\\u2063"' in s and '#define DH_TAG_BLUE  @"\\u2064"' in s)
check("settings switch case 288 -> DouyinHelperMyCommentCrossDevice",
      'case 288: key = @"DouyinHelperMyCommentCrossDevice";' in s)

# 12. retention of v1.9-5 features
for sym in ["DHIconSpecs", "DHIconPickerDelegate", "DHHotBarTransparentEnabled",
            "DHAdSkipEnabled", "DHAdSkipTick", "DHAdSkipTimerEnsure",
            "DHParseAPIPrefix", "DHAPISave"]:
    check(f"retained from v1.9-5/v1.7-22: {sym}", sym in s)

# 13. NSURLSession hooks (both overloads, in the single merged block)
check("NSURLSession dataTaskWithRequest:completionHandler: hook",
      "- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(id)completionHandler {" in s)
check("NSURLSession dataTaskWithRequest: hook",
      "- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request {" in s)
check("NSURLSession downloadTask hooks untouched (watermark rewrite only)",
      s.count("DHShareLiveRewriteRequest(request), completionHandler") >= 1)

# 13b. revision 2 additions: NSURLSession probe
for sym in ["dhSessionSeen", "dhSessionLastURL", "dhSessionCommentLog"]:
    check(f"session probe var defined: {sym}", sym in s)
check("DHProbeRecordRequest defined",
      "static void DHProbeRecordRequest(NSURLRequest *req) {" in s)
check("DHProbeRecordRequest defined before its uses in the merged block",
      s.index("static void DHProbeRecordRequest(NSURLRequest *req) {") <
      s.index("    DHProbeRecordRequest(request);"))
check("DHProbeRecordRequest has 3 callers (both dataTasks + uploadTask)",
      s.count("    DHProbeRecordRequest(request);") == 3)
check("probe counts every task and records last URL (90-char cap)",
      "dhSessionSeen++;" in s and "dhSessionLastURL = u.length > 90" in s)
check("probe collects comment/reply URLs, 800-char cap, deduped",
      'dhSessionCommentLog.length < 800' in s and
      '![dhSessionCommentLog containsString:shortU]' in s)
check("diagnosis shows NSURLSession probe lines",
      "NSURLSession: 共 %ld 次" in s and "NSURLSession 评论类: %@" in s)
check("diagnosis publish-probe line renamed to AWENetworkService POST",
      "发布探测: AWENetworkService POST %ld 次" in s)
check("uploadTask hook exists and only probes (no inject, no watermark rewrite)",
      "- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)request fromData:(NSData *)data completionHandler:(id)completionHandler {" in s and
      "return %orig(request, data, completionHandler);" in s)

# 14. logos preprocess exit 0
r = subprocess.run(["/home/hatch/workspace/logos-check/bin/logos.pl", TWEAK],
                   capture_output=True, text=True)
check("local Logos preprocess exit 0", r.returncode == 0, f"exit {r.returncode}")

print(f"\n{len(PASS)} passed, {len(FAIL)} failed")
if FAIL:
    print("FAILED:", ", ".join(FAIL))
    sys.exit(1)
