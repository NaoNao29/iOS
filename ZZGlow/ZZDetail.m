// ZZGlow detail capture + 「补全 iOS」
// Grounded (static analysis, build 1861):
//   * Native detail data: -[ZZGoodsDetailProxy requestGoodsDetailDateWithRequestModel:success:failure:] (IMP 0x10036f748)
//     builds params {infoId(=requestModel.infoID), from, mthemeid, extra, metric, fm, adticket, extraparam, activityfrom,
//     isNineVersion="B", detailtest?} and calls +[ZZBaseRequest requestWithMethod:0 url:"<httpsServerUrl>/zz/transfer/getgoodsdetaildata" params:]
//     then -startWithCompletionBlockWithSuccess:failure: (→ -setCompletionBlockWithSuccess:failure: + -start).
//     Caller: -[ZZInfoDetailViewController loadData]. ZZInfoDetailViewController is pushed by router core/infoDetail/jump.
//   * ZZBaseRequest success block = void(^)(ZZBaseRequest *req) (block 0x10036fd5c reads [req responseJSONObject]).
//   * ZZInfoDetailViewController may hand off to an H5 detail (webController: ModuleWebView.ZZWebViewController, which has
//     -webView (WKWebView)); H5 ajax goes through ZZJSBridgeScriptMessageHandler msgHandler_onAjaxRequest: (Swift).
//   * The strings 机况/系统版本 are NOT in the binary → server/H5 driven. Which response carries 系统版本 is UNVERIFIED,
//     so we watch three places: native detail JSON, JS evaluated into web views, and the detail page DOM text.
#import "ZZShared.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <WebKit/WebKit.h>
// 0.0-5: the detail H5 GETs https://app.zhuanzhuan.com/zzopen/waresshow/moreInfo (carries full 系统版本). The WKUserScript captures
//   that request as a template (URL+query, explicit headers, body, UA/Referer/Origin, cookies incl. HttpOnly from the web view
//   store) → Documents/ZZGlow/moreinfo_template.json; 补全 replays it per infoId with NSURLSession.

@interface ZZDetail () <WKScriptMessageHandler>
@end

static const void *kZZH5InstalledKey = &kZZH5InstalledKey;

static id ZZCall(id obj, const char *sel) {
    SEL s = sel_registerName(sel);
    if (!obj || ![obj respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, s);
}

static NSString *ZZS(id v) {
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v length] ? v : nil;
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    return nil;
}

static NSString *ZZRe(NSString *pattern, NSString *text, NSInteger group) {
    if (!text.length) return nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, MIN(text.length, (NSUInteger)400000))];
    if (!m || (NSInteger)m.numberOfRanges <= group) return nil;
    NSRange r = [m rangeAtIndex:group];
    return r.location == NSNotFound ? nil : [text substringWithRange:r];
}

static NSString *ZZJSONText(id obj, BOOL pretty) {
    if (!obj) return nil;
    if ([obj isKindOfClass:[NSString class]]) return obj;
    @try {
        if (![NSJSONSerialization isValidJSONObject:obj]) return [obj description];
        NSData *d = [NSJSONSerialization dataWithJSONObject:obj options:pretty ? NSJSONWritingPrettyPrinted : 0 error:nil];
        return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
    } @catch (__unused NSException *e) { return nil; }
}

// key paths where the detail labels appear + sibling-based extraction
static void ZZWalk(id obj, NSString *path, NSMutableArray *paths, NSMutableDictionary *found, int depth) {
    if (!obj || depth > 14 || paths.count > 12) return;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d = obj;
        for (id k in d) {
            id v = d[k];
            NSString *p = [NSString stringWithFormat:@"%@.%@", path, k];
            if ([v isKindOfClass:[NSString class]]) {
                NSString *s = v;
                BOOL lab = [s rangeOfString:@"系统版本"].location != NSNotFound || [s rangeOfString:@"激活时间"].location != NSNotFound || [s rangeOfString:@"电池更换"].location != NSNotFound;
                BOOL ver = !lab && s.length < 40 && ZZRe(@"^\\s*i(?:Pad)?OS\\s*\\d{1,2}(\\.\\d{1,2}){0,2}\\s*$", s, 0) != nil;
                if (lab || ver) {
                    if (paths.count < 12) [paths addObject:[NSString stringWithFormat:@"%@ = %@", p, s.length > 60 ? [s substringToIndex:60] : s]];
                    if (lab) {
                        NSMutableString *combo = [NSMutableString stringWithString:s];
                        for (id k2 in d) { if (k2 == k) continue; NSString *o = ZZS(d[k2]); if (o && o.length < 80) [combo appendFormat:@" ｜%@", o]; }
                        NSDictionary *r = ZZExtractDetailFromText(combo);
                        for (NSString *rk in r) if (!found[rk]) found[rk] = r[rk];
                        if (r[@"ios"] && !found[@"iosPath"]) found[@"iosPath"] = p;
                    }
                }
            } else ZZWalk(v, p, paths, found, depth + 1);
        }
    } else if ([obj isKindOfClass:[NSArray class]]) {
        NSArray *a = obj;
        for (NSUInteger i = 0; i < a.count && i < 400; i++) {
            id v = a[i];
            NSString *p = [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i];
            if ([v isKindOfClass:[NSString class]] && [(NSString *)v rangeOfString:@"系统版本"].location != NSNotFound && i + 1 < a.count && [a[i + 1] isKindOfClass:[NSString class]]) {
                NSDictionary *r = ZZExtractDetailFromText([NSString stringWithFormat:@"%@ ｜%@", v, a[i + 1]]);
                for (NSString *rk in r) if (!found[rk]) found[rk] = r[rk];
                if (paths.count < 12) [paths addObject:[NSString stringWithFormat:@"%@ = %@", p, v]];
            } else ZZWalk(v, p, paths, found, depth + 1);
        }
    }
}


#pragma mark 0.0-3 structured extraction

// "iOS 26" / "iOS 26.6.1" / "26.6.1" → "26" / "26.6.1"; nil when not a plausible iOS version
static NSString *ZZIOSFromValue(NSString *v) {
    if (!v.length || v.length > 40 || ZZRe(@"\\d{3,}", v, 0)) return nil;   // years / capacities are not versions
    NSString *n = ZZRe(@"(?<![\\d.])(\\d{1,2}(?:\\.\\d{1,2}){0,2})(?![\\d.])(?!\\s*[GgTt%年月])", v, 1);
    if (!n) return nil;
    NSInteger maj = [n integerValue];
    return (maj >= 9 && maj <= 40) ? n : nil;
}
static NSString *ZZActivationFromValue(NSString *v) {
    NSString *y = ZZRe(@"(20\\d{2})\\s*[-/.年]\\s*(\\d{1,2})", v, 1), *m = ZZRe(@"(20\\d{2})\\s*[-/.年]\\s*(\\d{1,2})", v, 2);
    return (y && m) ? [NSString stringWithFormat:@"%@/%02ld", y, (long)[m integerValue]] : nil;
}
static NSUInteger ZZDots(NSString *v) { return v.length ? [v componentsSeparatedByString:@"."].count - 1 : 0; }

static NSString *ZZPickKey(NSDictionary *d, NSArray<NSString *> *needles, NSString *exclude) {
    NSString *best = nil;
    for (NSString *needle in needles) {
        for (id k in d) {
            if (![k isKindOfClass:[NSString class]] || [k isEqual:exclude]) continue;
            NSString *lk = [(NSString *)k lowercaseString];
            if ([lk rangeOfString:needle].location == NSNotFound) continue;
            if ([needles.firstObject isEqualToString:@"name"] && [lk rangeOfString:@"value"].location != NSNotFound) continue;
            NSString *v = ZZS(d[k]);
            if (!v.length) continue;
            if (!best || [(NSString *)k length] < best.length) best = k;
        }
        if (best) return best;
    }
    return nil;
}

// every dict with a name-like key and a value-like key → @[name, value, path]; also every bare iOS-looking string
static void ZZCollectPairs(id obj, NSString *path, NSMutableArray *pairs, NSMutableArray *iosStrings, int depth) {
    if (!obj || depth > 16 || pairs.count > 600) return;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d = obj;
        NSString *nk = ZZPickKey(d, @[@"name", @"title", @"label", @"key"], nil);
        NSString *vk = nk ? ZZPickKey(d, @[@"value", @"val", @"content", @"text", @"desc"], nk) : nil;
        if (nk && vk) [pairs addObject:@[ZZS(d[nk]), ZZS(d[vk]), [NSString stringWithFormat:@"%@.%@", path, vk]]];
        for (id k in d) {
            id v = d[k];
            NSString *p = [NSString stringWithFormat:@"%@.%@", path, k];
            if ([v isKindOfClass:[NSString class]]) {
                NSString *sv = v;
                if (sv.length < 30 && ZZRe(@"^\\s*i(?:Pad)?OS\\s*\\d{1,2}(\\.\\d{1,2}){0,2}\\s*$", sv, 0)) [iosStrings addObject:@[sv, p]];
            } else ZZCollectPairs(v, p, pairs, iosStrings, depth + 1);
        }
    } else if ([obj isKindOfClass:[NSArray class]]) {
        NSArray *a = obj;
        for (NSUInteger i = 0; i < a.count && i < 600; i++) {
            id v = a[i];
            NSString *p = [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i];
            if ([v isKindOfClass:[NSString class]]) {
                NSString *sv = v;
                if (sv.length < 30 && ZZRe(@"^\\s*i(?:Pad)?OS\\s*\\d{1,2}(\\.\\d{1,2}){0,2}\\s*$", sv, 0)) [iosStrings addObject:@[sv, p]];
            } else ZZCollectPairs(v, p, pairs, iosStrings, depth + 1);
        }
    }
}

// detail JSON (e.g. $.respData.param[i].{paramName?, paramValue}) → {ios, activation, batteryReplace, iosPath}
static NSDictionary *ZZExtractFromParams(id env, NSMutableArray *pairsOut) {
    NSMutableArray *pairs = [NSMutableArray array], *iosStrings = [NSMutableArray array];
    @try { ZZCollectPairs(env, @"$", pairs, iosStrings, 0); } @catch (__unused NSException *e) {}
    if (pairsOut) [pairsOut addObjectsFromArray:pairs];
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    for (NSArray *pr in pairs) {
        NSString *name = pr[0], *val = pr[1];
        if (!r[@"ios"]) {
            BOOL lab = [name rangeOfString:@"系统版本"].location != NSNotFound || [name rangeOfString:@"iOS版本" options:NSCaseInsensitiveSearch].location != NSNotFound
                    || [name rangeOfString:@"系统"].location != NSNotFound;
            NSString *v = lab ? ZZIOSFromValue(val) : nil;
            if (v && ([name rangeOfString:@"系统版本"].location != NSNotFound || [name rangeOfString:@"iOS" options:NSCaseInsensitiveSearch].location != NSNotFound
                      || [val rangeOfString:@"iOS" options:NSCaseInsensitiveSearch].location != NSNotFound)) { r[@"ios"] = v; r[@"iosPath"] = pr[2]; }
        }
        if (!r[@"activation"] && [name rangeOfString:@"激活"].location != NSNotFound) { NSString *a = ZZActivationFromValue(val); if (a) r[@"activation"] = a; }
        if (!r[@"batteryReplace"] && [name rangeOfString:@"电池更换"].location != NSNotFound) {
            NSString *t = [val stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (t.length && t.length <= 20) r[@"batteryReplace"] = t;
        }
    }
    if (!r[@"ios"]) {
        for (NSArray *x in iosStrings) { NSString *v = ZZIOSFromValue(x[0]); if (v) { r[@"ios"] = v; r[@"iosPath"] = x[1]; break; } }
    }
    return r;
}

// DOM innerText: the value line sits ABOVE its label ("iOS 26.6.1" then "系统版本")
static NSDictionary *ZZExtractFromLines(NSString *text, NSMutableArray *dbg) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *l in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *t = [l stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (t.length) [lines addObject:t];
    }
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    NSArray *labels = @[@"系统版本", @"激活时间", @"电池更换情况", @"存储容量"];
    for (NSUInteger i = 0; i < lines.count; i++) {
        NSString *L = lines[i];
        NSString *lab = nil;
        for (NSString *x in labels) if ([L isEqualToString:x] || ([L hasPrefix:x] && L.length <= x.length + 2)) { lab = x; break; }
        if (!lab) continue;
        NSString *prev = i > 0 ? lines[i - 1] : nil, *next = i + 1 < lines.count ? lines[i + 1] : nil;
        BOOL prevIsLabel = NO;
        for (NSString *x in labels) if ([prev hasPrefix:x]) prevIsLabel = YES;
        NSString *got = nil, *how = nil;
        if ([lab isEqualToString:@"系统版本"] && !r[@"ios"]) {
            for (NSInteger j = (NSInteger)i - 1; j >= 0 && j >= (NSInteger)i - 3 && !got; j--) {
                if (ZZRe(@"^i(?:Pad)?OS\\s*\\d{1,2}(\\.\\d{1,2})*$", lines[(NSUInteger)j], 0)) { got = ZZIOSFromValue(lines[(NSUInteger)j]); how = @"上一行"; }
            }
            if (!got && next && ZZRe(@"^i(?:Pad)?OS\\s*\\d{1,2}(\\.\\d{1,2})*$", next, 0)) { got = ZZIOSFromValue(next); how = @"下一行"; }
            if (got) r[@"ios"] = got;
        } else if ([lab isEqualToString:@"激活时间"] && !r[@"activation"]) {
            if (prev && !prevIsLabel) { got = ZZActivationFromValue(prev); how = @"上一行"; }
            if (!got && next) { got = ZZActivationFromValue(next); how = @"下一行"; }
            if (got) r[@"activation"] = got;
        } else if ([lab isEqualToString:@"电池更换情况"] && !r[@"batteryReplace"]) {
            if (prev && !prevIsLabel && prev.length <= 12 && ZZRe(@"[\\u4e00-\\u9fa5]", prev, 0)) { got = prev; how = @"上一行"; }
            if (got) r[@"batteryReplace"] = got;
        } else if ([lab isEqualToString:@"存储容量"] && !r[@"storage"]) {
            if (prev && !prevIsLabel && ZZRe(@"^\\d+\\s*(G|GB|T|TB)$", prev, 0)) { got = prev; how = @"上一行"; }
            if (got) r[@"storage"] = got;
        }
        if (dbg && dbg.count < 12) [dbg addObject:[NSString stringWithFormat:@"%@: 上=「%@」 下=「%@」 → %@%@", lab, prev ?: @"", next ?: @"", got ?: @"(未取到)", how && got ? [NSString stringWithFormat:@"（%@）", how] : @""]];
    }
    return r;
}

#pragma mark 0.0-5 moreInfo template + JSON helpers

static NSString *ZZTplPath(void) { return [[ZZStore dir] stringByAppendingPathComponent:@"moreinfo_template.json"]; }

static BOOL ZZSensitiveKey(NSString *k) {
    NSString *l = k.lowercaseString;
    for (NSString *n in @[@"cookie", @"token", @"ticket", @"ppu", @"sign", @"auth", @"session", @"secret", @"passport", @"tk", @"sid", @"key"])
        if ([l rangeOfString:n].location != NSNotFound) return YES;
    return NO;
}

// "$.respData.list[3].value" → object
static id ZZValueAtPath(id root, NSString *path) {
    if (!root || ![path hasPrefix:@"$"]) return nil;
    id cur = root;
    NSScanner *sc = [NSScanner scannerWithString:[path substringFromIndex:1]];
    sc.charactersToBeSkipped = nil;
    NSCharacterSet *stop = [NSCharacterSet characterSetWithCharactersInString:@".["];
    while (!sc.isAtEnd && cur) {
        if ([sc scanString:@"." intoString:NULL]) {
            NSString *k = nil;
            if (![sc scanUpToCharactersFromSet:stop intoString:&k]) return nil;
            cur = [cur isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)cur)[k] : nil;
        } else if ([sc scanString:@"[" intoString:NULL]) {
            NSInteger i = 0;
            if (![sc scanInteger:&i] || ![sc scanString:@"]" intoString:NULL]) return nil;
            cur = ([cur isKindOfClass:[NSArray class]] && i >= 0 && i < (NSInteger)[(NSArray *)cur count]) ? ((NSArray *)cur)[(NSUInteger)i] : nil;
        } else return nil;
    }
    return cur;
}

// 成色 from a value: "99新A" / "95新" / "准新" / "全新" / "A级"
static NSString *ZZGradeFromValue(NSString *v) {
    if (!v.length || v.length > 24) return nil;
    NSString *t = [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *g = ZZRe(@"^(?:成色[:：]?\\s*)?((?:[5-9]\\d|100)\\s*新\\s*[A-Ea-e+]?|准新|全新|[A-E][+]?\\s*级)$", t, 1);
    if (!g) g = ZZRe(@"(?<!\\d)((?:[5-9]\\d)新[A-Ea-e+]?)(?![\\u4e00-\\u9fa5])", t, 1);
    return g ? [[g stringByReplacingOccurrencesOfString:@" " withString:@""] uppercaseString] : nil;
}

static void ZZGradeWalk(id o, NSString *p, int depth, NSString **bg, NSString **bp) {
    if (*bg || !o || depth > 14) return;
    if ([o isKindOfClass:[NSDictionary class]]) {
        for (id k in (NSDictionary *)o) {
            if (*bg) return;
            if ([k isKindOfClass:[NSString class]] && [(NSString *)k isEqualToString:@"conditionIntro"]) continue;   // 0.0-7: handled by ZZCondIntroGrade
            id v = ((NSDictionary *)o)[k];
            NSString *kp = [NSString stringWithFormat:@"%@.%@", p, k];
            if ([v isKindOfClass:[NSString class]]) {
                NSString *lk = [[k description] lowercaseString];
                BOOL keyHint = [lk rangeOfString:@"quality"].location != NSNotFound || [lk rangeOfString:@"condition"].location != NSNotFound
                             || [lk rangeOfString:@"grade"].location != NSNotFound || [lk rangeOfString:@"chengse"].location != NSNotFound
                             || [lk rangeOfString:@"newold"].location != NSNotFound || [lk rangeOfString:@"degree"].location != NSNotFound;
                NSString *g = ZZGradeFromValue(v);
                if (g && (keyHint || ZZRe(@"^\\s*[5-9]\\d新[A-E]?\\s*$", v, 0))) { *bg = g; *bp = kp; return; }
            } else ZZGradeWalk(v, kp, depth + 1, bg, bp);
        }
    } else if ([o isKindOfClass:[NSArray class]]) {
        NSArray *a = o;
        for (NSUInteger i = 0; i < a.count && i < 400 && !*bg; i++) ZZGradeWalk(a[i], [NSString stringWithFormat:@"%@[%lu]", p, (unsigned long)i], depth + 1, bg, bp);
    }
}

// pairs (name/value) + bare strings → 成色 and its path
static void ZZFindGrade(id env, NSArray *pairs, NSString **gradeOut, NSString **pathOut) {
    for (NSArray *pr in pairs) {
        NSString *name = pr[0], *val = pr[1];
        if ([name rangeOfString:@"成色"].location != NSNotFound || [name rangeOfString:@"品相"].location != NSNotFound || [name rangeOfString:@"新旧"].location != NSNotFound) {
            NSString *g = ZZGradeFromValue(val);
            if (g) { *gradeOut = g; *pathOut = pr[2]; return; }
        }
    }
    // keyed fields (qualityName / conditionDesc / levelName…) or any bare "99新A"-shaped string
    NSString *bg = nil, *bp = nil;
    @try { ZZGradeWalk(env, @"$", 0, &bg, &bp); } @catch (__unused NSException *e) {}
    if (bg) { *gradeOut = bg; *pathOut = bp; }
}

static BOOL ZZTruthy(id v) {
    if ([v isKindOfClass:[NSNumber class]]) return [v boolValue];
    if ([v isKindOfClass:[NSString class]]) { NSString *l = [(NSString *)v lowercaseString]; return [l isEqualToString:@"1"] || [l isEqualToString:@"true"] || [l isEqualToString:@"yes"]; }
    return NO;
}

static NSString *ZZEntryName(NSDictionary *d) {
    for (NSString *k in @[@"conditionName", @"name", @"levelName", @"conditionLevel", @"title", @"gradeName", @"text"]) {
        NSString *v = [ZZS(d[k]) stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (v.length && v.length <= 12) return v;
    }
    return nil;
}

static NSString *ZZShortGrade(NSString *cn) {
    NSString *g = ZZGradeFromValue(cn);
    if (!g && cn.length && cn.length <= 8 && [cn rangeOfString:@"新"].location != NSNotFound) g = cn;
    return g;
}

// 0.0-7: the real per-item 成色. 0.0-6 read conditionIntro.data[0].conditionName, which came back "99新" for every item:
// data[] is likely the grade-scale list (99新 / 95新 / 90新 …) with the item's own grade flagged. Returns
// {grade, path, how(selected|intro|single|data0), names(all data[] names joined), flags, letter, condKeys}.
static NSDictionary *ZZCondIntroGrade(id env) {
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    id ci = ZZValueAtPath(env, @"$.respData.report.conditionIntro");
    if (![ci isKindOfClass:[NSDictionary class]]) return r;
    NSDictionary *cd = ci;
    // intro-level field naming the item's grade (currentCondition / conditionName / levelName / grade …)
    for (id k in [[cd allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![k isKindOfClass:[NSString class]] || [k isEqualToString:@"data"]) continue;
        NSString *lk = [k lowercaseString];
        BOOL hint = [lk rangeOfString:@"name"].location != NSNotFound || [lk rangeOfString:@"level"].location != NSNotFound || [lk rangeOfString:@"grade"].location != NSNotFound
                 || [lk rangeOfString:@"cur"].location != NSNotFound || [lk rangeOfString:@"select"].location != NSNotFound || [lk rangeOfString:@"condition"].location != NSNotFound;
        NSString *v = ZZS(cd[k]);
        NSString *g = hint ? ZZGradeFromValue(v) : nil;
        if (g) { r[@"grade"] = g; r[@"path"] = [@"$.respData.report.conditionIntro." stringByAppendingString:k]; r[@"how"] = @"intro"; break; }
    }
    NSArray *data = [cd[@"data"] isKindOfClass:[NSArray class]] ? cd[@"data"] : nil;
    NSMutableArray *names = [NSMutableArray array], *flags = [NSMutableArray array];
    NSInteger selIdx = -1, selCount = 0;
    NSArray *selNeedles = @[@"select", @"check", @"current", @"highlight", @"active", @"choose", @"chosen", @"hit", @"match", @"light", @"focus", @"mark", @"own"];
    for (NSUInteger i = 0; i < data.count && i < 30; i++) {
        NSDictionary *e = [data[i] isKindOfClass:[NSDictionary class]] ? data[i] : nil;
        if (!e) continue;
        [names addObject:ZZEntryName(e) ?: @"?"];
        BOOL sel = NO;
        for (id k in e) {
            if (![k isKindOfClass:[NSString class]]) continue;
            NSString *lk = [k lowercaseString];
            for (NSString *n in selNeedles) if ([lk rangeOfString:n].location != NSNotFound) {
                [flags addObject:[NSString stringWithFormat:@"[%lu].%@=%@", (unsigned long)i, k, ZZS(e[k]) ?: @"<obj>"]];
                if (ZZTruthy(e[k])) sel = YES;
                break;
            }
        }
        if (sel) { selCount++; if (selIdx < 0) selIdx = (NSInteger)i; }
    }
    if (names.count) r[@"names"] = [names componentsJoinedByString:@"/"];
    if (flags.count) r[@"flags"] = [[flags subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)8, flags.count))] componentsJoinedByString:@", "];
    NSDictionary *pick = nil; NSString *pickHow = nil; NSUInteger pickIdx = 0;
    if (selIdx >= 0 && selCount < (NSInteger)names.count) { pick = data[(NSUInteger)selIdx]; pickHow = @"selected"; pickIdx = (NSUInteger)selIdx; }
    else if (data.count == 1 && [data[0] isKindOfClass:[NSDictionary class]]) { pick = data[0]; pickHow = @"single"; }
    else if (data.count && [data[0] isKindOfClass:[NSDictionary class]]) { pick = data[0]; pickHow = @"data0"; }
    if (pick && !r[@"grade"]) {
        NSString *g = ZZShortGrade(ZZEntryName(pick));
        if (g) { r[@"grade"] = g; r[@"path"] = [NSString stringWithFormat:@"$.respData.report.conditionIntro.data[%lu].conditionName", (unsigned long)pickIdx]; r[@"how"] = pickHow; }
    }
    // letter / 功能 grade in the picked entry
    if (pick) {
        NSMutableArray *ck = [NSMutableArray array];
        NSString *letter = nil;
        for (id k in [[pick allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            if (![k isKindOfClass:[NSString class]]) continue;
            id v = pick[k];
            NSString *vs = ZZS(v);
            [ck addObject:vs ? [NSString stringWithFormat:@"%@=%@", k, vs.length > 30 ? [[vs substringToIndex:30] stringByAppendingString:@"…"] : vs]
                             : [NSString stringWithFormat:@"%@=<%@>", k, [v isKindOfClass:[NSArray class]] ? @"array" : @"obj"]];
            NSString *lk = [k lowercaseString];
            if (!letter && vs && ([lk rangeOfString:@"level"].location != NSNotFound || [lk rangeOfString:@"grade"].location != NSNotFound
                                  || [lk rangeOfString:@"func"].location != NSNotFound || [lk rangeOfString:@"rank"].location != NSNotFound))
                letter = ZZRe(@"^\\s*(?:功能)?\\s*([A-Ea-e][+]?)\\s*级?\\s*$", vs, 1);
        }
        NSString *cn = ZZEntryName(pick);
        if (!letter && cn.length) letter = ZZRe(@"新\\s*([A-Ea-e][+]?)$", cn, 1);
        if (letter) r[@"letter"] = [letter uppercaseString];
        r[@"condKeys"] = [ck componentsJoinedByString:@", "];
    }
    return r;
}

// every leaf under conditionIntro as path = value (dump summary)
static void ZZFlatten(id o, NSString *p, NSMutableArray *out, int depth) {
    if (!o || depth > 10 || out.count > 120) return;
    if ([o isKindOfClass:[NSDictionary class]]) {
        for (id k in [[(NSDictionary *)o allKeys] sortedArrayUsingSelector:@selector(compare:)]) ZZFlatten(((NSDictionary *)o)[k], [NSString stringWithFormat:@"%@.%@", p, k], out, depth + 1);
    } else if ([o isKindOfClass:[NSArray class]]) {
        NSArray *a = o;
        for (NSUInteger i = 0; i < a.count && i < 40; i++) ZZFlatten(a[i], [NSString stringWithFormat:@"%@[%lu]", p, (unsigned long)i], out, depth + 1);
    } else {
        NSString *v = ZZS(o) ?: ([o isKindOfClass:[NSNull class]] ? @"null" : [o description]);
        if (v.length > 80) v = [[v substringToIndex:80] stringByAppendingString:@"…"];
        [out addObject:[NSString stringWithFormat:@"%@ = %@", p, v]];
    }
}

// grade-looking fields anywhere else in the response (95新/90新, A–E, 等级/levelName/conditionLevel …)
static void ZZGradeCandidates(id o, NSString *p, NSMutableArray *out, int depth) {
    if (!o || depth > 14 || out.count > 40) return;
    if ([o isKindOfClass:[NSDictionary class]]) {
        for (id k in (NSDictionary *)o) {
            if (![k isKindOfClass:[NSString class]]) continue;
            if ([k isEqualToString:@"conditionIntro"]) continue;
            id v = ((NSDictionary *)o)[k];
            NSString *kp = [NSString stringWithFormat:@"%@.%@", p, k];
            NSString *vs = ZZS(v);
            if (vs) {
                NSString *lk = [k lowercaseString];
                BOOL keyHit = [lk rangeOfString:@"grade"].location != NSNotFound || [lk rangeOfString:@"level"].location != NSNotFound || [lk rangeOfString:@"condition"].location != NSNotFound
                           || [lk rangeOfString:@"quality"].location != NSNotFound || [k rangeOfString:@"成色"].location != NSNotFound || [k rangeOfString:@"等级"].location != NSNotFound;
                BOOL valHit = vs.length < 30 && (ZZRe(@"(?<!\\d)[5-9]\\d\\s*新", vs, 0) != nil || ZZRe(@"^\\s*[A-E][+]?\\s*级?\\s*$", vs, 0) != nil || [vs rangeOfString:@"成色"].location != NSNotFound);
                if ((keyHit && vs.length < 60) || valHit) [out addObject:[NSString stringWithFormat:@"%@ = %@%@", kp, vs.length > 60 ? [vs substringToIndex:60] : vs, keyHit ? @" [键]" : @" [值]"]];
            } else ZZGradeCandidates(v, kp, out, depth + 1);
        }
    } else if ([o isKindOfClass:[NSArray class]]) {
        NSArray *a = o;
        for (NSUInteger i = 0; i < a.count && i < 200; i++) ZZGradeCandidates(a[i], [NSString stringWithFormat:@"%@[%lu]", p, (unsigned long)i], out, depth + 1);
    }
}

// 0.0-8: real per-item 成色. Device (0.0-7): conditionIntro.data[] is the platform grade TABLE (same for every item:
// {valueId:1080623, conditionName:"99新"}, {1080624,"95新"}, 9成新, 8成新, 7成新). The item's own grade id is
// respData.report.surfaceLevelId → match data[].valueId → that row's conditionName.
// Letter grade (A/B/C) looked for in report.dtGrade / conditionLevel / levelName / gradeName / grade / qualityLevel / surfaceLevel.
static NSString *ZZScalarStr(id v) {
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    return nil;
}
static NSString *ZZLetterFrom(id v) {
    NSString *s = ZZScalarStr(v);
    if (!s && [v isKindOfClass:[NSDictionary class]]) {
        for (NSString *k in @[@"name", @"desc", @"text", @"value", @"grade", @"level", @"title", @"label"]) { s = ZZScalarStr(((NSDictionary *)v)[k]); if (s.length) break; }
    }
    if (!s.length || s.length > 12) return nil;
    NSString *l = ZZRe(@"^\\s*(?:等级|功能)?\\s*([A-Ea-e][+]?)\\s*级?\\s*$", s, 1);
    if (!l) l = ZZRe(@"新\\s*([A-Ea-e][+]?)\\s*$", s, 1);
    if (!l) l = ZZRe(@"^\\s*([SA-Ea-e][+]?)\\s*(?:级|档)?\\s*$", s, 1);
    return l ? [l uppercaseString] : nil;
}
static NSDictionary *ZZSurfaceGrade(id env) {
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    id rep = ZZValueAtPath(env, @"$.respData.report");
    if (![rep isKindOfClass:[NSDictionary class]]) return r;
    NSDictionary *report = rep;
    NSString *sid = ZZScalarStr(report[@"surfaceLevelId"]);
    if (sid.length) r[@"sid"] = sid;
    id ci = report[@"conditionIntro"];
    NSArray *data = ([ci isKindOfClass:[NSDictionary class]] && [((NSDictionary *)ci)[@"data"] isKindOfClass:[NSArray class]]) ? ((NSDictionary *)ci)[@"data"] : nil;
    NSMutableArray *table = [NSMutableArray array];
    for (NSUInteger i = 0; i < data.count && i < 30; i++) {
        NSDictionary *e = [data[i] isKindOfClass:[NSDictionary class]] ? data[i] : nil;
        if (!e) continue;
        NSString *vid = ZZScalarStr(e[@"valueId"]) ?: ZZScalarStr(e[@"id"]);
        NSString *cn = ZZScalarStr(e[@"conditionName"]) ?: ZZEntryName(e);
        [table addObject:[NSString stringWithFormat:@"%@=%@", vid ?: @"?", cn ?: @"?"]];
        if (sid.length && vid.length && [vid isEqualToString:sid] && cn.length && !r[@"grade"]) {
            r[@"grade"] = cn;
            r[@"path"] = [NSString stringWithFormat:@"$.respData.report.surfaceLevelId=%@ → conditionIntro.data[%lu].conditionName", sid, (unsigned long)i];
        }
    }
    if (table.count) r[@"table"] = [table componentsJoinedByString:@" "];
    // letter grade + raw values of candidate keys (diag)
    NSMutableArray *raw = [NSMutableArray array];
    for (NSString *k in @[@"dtGrade", @"conditionLevel", @"levelName", @"gradeName", @"grade", @"qualityLevel", @"surfaceLevel", @"surfaceLevelName", @"levelDesc", @"dtGradeName", @"dtLevel"]) {
        id v = report[k];
        if (!v || [v isKindOfClass:[NSNull class]]) continue;
        NSString *vs = ZZScalarStr(v);
        [raw addObject:[NSString stringWithFormat:@"%@=%@", k, vs ? (vs.length > 40 ? [vs substringToIndex:40] : vs) : ([v isKindOfClass:[NSDictionary class]] ? @"<obj>" : @"<array>")]];
        if (!r[@"letter"]) { NSString *l = ZZLetterFrom(v); if (l) { r[@"letter"] = l; r[@"letterKey"] = k; } }
    }
    // any other report key mentioning grade/level/surface (scalar) → diag only
    for (id k in [[report allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![k isKindOfClass:[NSString class]] || raw.count > 16) continue;
        NSString *lk = [k lowercaseString];
        if ([k isEqualToString:@"surfaceLevelId"] || [k isEqualToString:@"dtGrade"]) continue;
        if ([lk rangeOfString:@"grade"].location == NSNotFound && [lk rangeOfString:@"level"].location == NSNotFound && [lk rangeOfString:@"surface"].location == NSNotFound) continue;
        NSString *vs = ZZScalarStr(report[k]);
        if (!vs) continue;
        NSString *line = [NSString stringWithFormat:@"%@=%@", k, vs.length > 40 ? [vs substringToIndex:40] : vs];
        if (![raw containsObject:line]) [raw addObject:line];
    }
    if (raw.count) r[@"raw"] = [raw componentsJoinedByString:@", "];
    return r;
}

// full field extraction from a moreInfo envelope: learned path → pairs → deep scan
static NSDictionary *ZZParseMoreInfo(id env, NSString *text, NSString *iosPath, NSString *gradePath) {
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    // label-validated name/value pairs first (array indices can shift between items); learned path only as a fallback
    NSMutableArray *pairs = [NSMutableArray array];
    NSDictionary *pr = ZZExtractFromParams(env, pairs);
    for (NSString *k in pr) if (!r[k]) r[k] = pr[k];
    if (r[@"ios"]) r[@"iosHow"] = @"pairs";
    if (!r[@"ios"] && iosPath.length) {
        NSString *v = ZZS(ZZValueAtPath(env, iosPath));
        NSString *iv = (v && [v rangeOfString:@"英寸"].location == NSNotFound) ? ZZIOSFromValue(v) : nil;
        if (iv) { r[@"ios"] = iv; r[@"iosPath"] = iosPath; r[@"iosHow"] = @"learned"; }
    }
    // battery health from pairs ("电池健康"/"电池效率"/"最大容量" = 87%)
    for (NSArray *x in pairs) {
        NSString *name = x[0], *val = x[1];
        if (!r[@"battery"] && ([name rangeOfString:@"电池健康"].location != NSNotFound || [name rangeOfString:@"电池效率"].location != NSNotFound || [name rangeOfString:@"最大容量"].location != NSNotFound)) {
            NSString *b = ZZRe(@"(\\d{2,3})\\s*%", val, 1);
            if (b && b.integerValue >= 50 && b.integerValue <= 100) r[@"battery"] = b;
        }
    }
    NSDictionary *tx = ZZExtractDetailFromText(text);
    for (NSString *k in tx) if (!r[k]) r[k] = tx[k];
    if (!r[@"ios"]) {   // generic "iOS x.y.z" anywhere
        NSString *m = ZZRe(@"i(?:Pad)?OS\\s*(\\d{1,2}(?:\\.\\d{1,2}){1,2})", text, 1);
        if (m && ZZIOSFromValue(m)) { r[@"ios"] = m; r[@"iosHow"] = @"deepscan"; }
    } else if (!r[@"iosHow"]) r[@"iosHow"] = @"text";
    // 0.0-8 成色 order: surfaceLevelId → conditionIntro.data[valueId] (real per-item) → conditionIntro selected/intro/single
    //   → other grade-shaped field outside conditionIntro. The data[0] fallback is GONE (it is the head of the platform table → always 99新).
    NSDictionary *sg = ZZSurfaceGrade(env);
    NSDictionary *cg = ZZCondIntroGrade(env);
    NSString *g = nil, *gp = nil, *how = nil;
    NSString *cHow = cg[@"how"];
    if (sg[@"grade"]) { g = sg[@"grade"]; gp = sg[@"path"]; how = @"surface"; }
    if (!g && !sg[@"sid"] && cg[@"grade"] && ([cHow isEqualToString:@"selected"] || [cHow isEqualToString:@"intro"] || [cHow isEqualToString:@"single"])) { g = cg[@"grade"]; gp = cg[@"path"]; how = cHow; }
    if (!g) { ZZFindGrade(env, pairs, &g, &gp); if (g) how = @"other"; }
    if (!g && gradePath.length && [gradePath rangeOfString:@"conditionIntro"].location == NSNotFound) {
        NSString *v = ZZS(ZZValueAtPath(env, gradePath)); g = ZZGradeFromValue(v); if (g) { gp = gradePath; how = @"learned"; }
    }
    if (!g) how = sg[@"sid"] ? @"surface-miss" : @"none";
    if (sg[@"letter"]) { r[@"grade"] = sg[@"letter"]; r[@"letterKey"] = sg[@"letterKey"]; }
    else if (cg[@"letter"] && ![cHow isEqualToString:@"data0"]) r[@"grade"] = cg[@"letter"];
    if (sg[@"sid"]) r[@"sid"] = sg[@"sid"];
    if (sg[@"table"]) r[@"condTable"] = sg[@"table"];
    if (sg[@"raw"]) r[@"gradeRaw"] = sg[@"raw"];
    if (cg[@"condKeys"]) r[@"condKeys"] = cg[@"condKeys"];
    if (cg[@"names"]) r[@"condNames"] = cg[@"names"];
    if (cg[@"flags"]) r[@"condFlags"] = cg[@"flags"];
    if (how) r[@"gradeHow"] = how;
    if (g) { r[@"chengse"] = g; r[@"gradePath"] = gp; }
    return r;
}

static id ZZRedactJSON(id o, int depth) {
    if (depth > 20) return o;
    if ([o isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *m = [NSMutableDictionary dictionary];
        for (id k in (NSDictionary *)o) {
            id v = ((NSDictionary *)o)[k];
            if ([k isKindOfClass:[NSString class]] && ZZSensitiveKey(k) && [v isKindOfClass:[NSString class]]) m[k] = [NSString stringWithFormat:@"<redacted len %lu>", (unsigned long)[(NSString *)v length]];
            else m[k] = ZZRedactJSON(v, depth + 1);
        }
        return m;
    }
    if ([o isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [NSMutableArray array];
        for (id v in (NSArray *)o) [a addObject:ZZRedactJSON(v, depth + 1)];
        return a;
    }
    return o;
}

static NSString *ZZQueryValue(NSString *url, NSString *name) {
    NSURLComponents *c = [NSURLComponents componentsWithString:url ?: @""];
    for (NSURLQueryItem *q in c.queryItems) if ([q.name caseInsensitiveCompare:name] == NSOrderedSame && q.value.length) return q.value;
    return nil;
}


@implementation ZZDetail {
    // dumps
    NSMutableDictionary<NSString *, NSMutableArray *> *_dumped;   // kind → infoIds
    NSMutableArray<NSString *> *_dumpPaths;
    NSMutableArray<NSString *> *_keyPaths;
    NSMutableArray<NSString *> *_events;
    NSInteger _nativeDetailResp, _nativeWithIOS, _jsCalls, _jsHits, _domScrapes, _domHits;
    NSMutableSet<NSString *> *_detailAPIs;
    NSMutableSet<NSString *> *_scraping;
    // enrichment
    NSMutableArray<NSString *> *_queue;
    NSString *_pending;
    BOOL _gotJSON, _unavailable;
    NSUInteger _token;
    NSInteger _okCount, _foundCount, _timeouts, _noJSON, _sessionDone, _missStreak;
    BOOL _paramsDumped;
    NSMutableArray<NSString *> *_domParse;
    id _proxy;
    // 0.0-4 H5 endpoint discovery
    NSInteger _h5Msgs, _h5WithSV, _h5Dumped, _enrichRowFills;
    NSMutableSet<NSString *> *_h5SeenEndpoints;
    NSMutableArray<NSString *> *_h5EndpointList, *_h5LogBuf;
    // 0.0-5 moreInfo template + native replay
    NSDictionary *_miTpl;
    BOOL _miTplStale, _miRespDumped;
    NSInteger _miLearnCount, _miTplRespDumped, _miSent, _miOK, _miWithIOS, _miWithGrade, _miFail, _miRisk, _miFailStreak;
    NSMutableArray<NSString *> *_miFailNotes, *_miIOSHow;
    NSString *_miGradePath, *_miFirstResp;
    NSURLSession *_miSession;
    // 0.0-6 concurrent pool + 风控 backoff
    NSMutableSet<NSString *> *_inflight;
    NSMutableDictionary<NSString *, NSNumber *> *_failCount;
    NSInteger _conc, _ceil, _okStreak, _runPeak, _miPeak, _runRisk, _runSent, _runOK, _runIOS, _runGrade, _runFail, _latN, _sessRiskLevel, _sessCeil, _riskEcho, _miWithLetter;
    BOOL _userPaused, _riskPaused, _statusPending;
    NSTimeInterval _prioAt, _runStart, _lastRiskAt, _pauseStart, _pausedTotal, _riskGraceUntil;
    double _latSum;
    NSDate *_resumeAt;
    NSTimer *_cooldownTimer;
    NSMutableArray<NSString *> *_backoffLog;
    NSString *_lastRun, *_miCondKeys;
    // 0.0-7 成色 real-grade discovery
    NSInteger _gradeDumps;
    NSMutableArray<NSString *> *_gradeDumpNotes;
    NSCountedSet *_gradeHowCS, *_gradeValCS, *_condNamesCS, *_letterCS;
    NSString *_condFlagsSample;
}

+ (instancetype)shared {
    static ZZDetail *d; static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [ZZDetail new]; });
    return d;
}

- (instancetype)init {
    if ((self = [super init])) {
        _dumped = [NSMutableDictionary dictionary]; _dumpPaths = [NSMutableArray array]; _keyPaths = [NSMutableArray array];
        _events = [NSMutableArray array]; _detailAPIs = [NSMutableSet set]; _scraping = [NSMutableSet set]; _queue = [NSMutableArray array]; _domParse = [NSMutableArray array];
        _h5SeenEndpoints = [NSMutableSet set]; _h5EndpointList = [NSMutableArray array]; _h5LogBuf = [NSMutableArray array];
        _miFailNotes = [NSMutableArray array]; _miIOSHow = [NSMutableArray array];
        _inflight = [NSMutableSet set]; _failCount = [NSMutableDictionary dictionary]; _backoffLog = [NSMutableArray array]; _sessCeil = 24;
        _enrichOn = YES;   // 0.0-7: 补全 is automatic (no user toggle): runs after a crawl completes / 检查上新 adds items
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"zzg_enrich"];
        _gradeDumpNotes = [NSMutableArray array]; _gradeHowCS = [NSCountedSet set]; _gradeValCS = [NSCountedSet set]; _condNamesCS = [NSCountedSet set]; _letterCS = [NSCountedSet set];
        [self loadTemplateFromDisk];
    }
    return self;
}

- (void)event:(NSString *)s {
    [_events addObject:s];
    if (_events.count > 40) [_events removeObjectAtIndex:0];
    [[ZZStore shared] log:@"detail: %@", s];
}

- (void)resetDumps { @synchronized (self) { _gradeDumps = 0; } [_gradeDumpNotes removeAllObjects]; [_domParse removeAllObjects]; _paramsDumped = NO; [_dumped removeAllObjects]; [_dumpPaths removeAllObjects]; [_keyPaths removeAllObjects]; [_events removeAllObjects];
    _h5Msgs = 0; _h5WithSV = 0; _h5Dumped = 0; [_h5SeenEndpoints removeAllObjects]; [_h5EndpointList removeAllObjects]; [_h5LogBuf removeAllObjects]; }

#pragma mark 0.0-4 detail H5 endpoint discovery

// injected at documentStart into every WKWebView; self-gates to the detail H5 URL and reports each fetch/XHR
- (NSString *)h5Source {
    return
    @"(function(){try{"
     "var u=location.href||'';"
     "if(u.indexOf('new-goods-detail')<0&&u.indexOf('streamline_detail')<0)return;"
     "if(window.__zzg)return;window.__zzg=1;"
     "function P(o){try{window.webkit.messageHandlers.zzglowH5.postMessage(o);}catch(e){}}"
     "function F(t){if(!t)return{sv:false,m:null};var s=(t.indexOf('系统版本')>=0);var r=t.match(/iOS\\s*\\d+\\.\\d+\\.\\d+/);return{sv:s||!!r,m:r?r[0]:null};}"
     "function ABS(x){try{return new URL(x,location.href).href;}catch(e){return x||'';}}"
     "function ISTPL(x){return (x||'').indexOf('waresshow/moreInfo')>=0;}"
     "function HD(h){var o={};try{if(!h)return o;if(typeof Headers!=='undefined'&&h instanceof Headers){h.forEach(function(v,k){o[k]=v;});}else if(Array.isArray(h)){for(var i=0;i<h.length;i++){if(h[i]&&h[i].length>=2)o[h[i][0]]=h[i][1];}}else if(typeof h==='object'){for(var k in h){if(Object.prototype.hasOwnProperty.call(h,k))o[k]=String(h[k]);}}}catch(e){}return o;}"
     "function TPL(kind,url,method,headers,body,status,resp,wc){try{P({type:'tpl',kind:kind,url:ABS(url),method:(method||'GET').toUpperCase(),headers:headers||{},body:(typeof body==='string')?body:'',bodyType:body==null?'none':(typeof body),status:status||0,resp:(resp||'').slice(0,300000),ua:navigator.userAgent||'',ref:location.href,origin:location.origin||'',cookie:document.cookie||'',wc:!!wc});}catch(e){}}"
     "try{var of=window.fetch;if(of){window.fetch=function(){var a=arguments,url='',m='GET',h={},b=null,wc=false;try{if(typeof a[0]==='string'){url=a[0];}else if(a[0]){url=a[0].url||'';m=a[0].method||m;h=HD(a[0].headers);}var o=a[1]||{};if(o.method)m=o.method;if(o.headers){var h2=HD(o.headers);for(var k in h2)h[k]=h2[k];}if(o.body!=null)b=o.body;wc=(o.credentials==='include');}catch(e){}return of.apply(this,a).then(function(resp){try{resp.clone().text().then(function(t){var f=F(t);P({type:'fetch',url:url,sv:f.sv,m:f.m,cookie:document.cookie,body:f.sv?t.slice(0,4000):''});if(ISTPL(url))TPL('fetch',url,m,h,b,resp.status,t,wc);});}catch(e){}return resp;});};}}catch(e){}"
     "try{var oo=XMLHttpRequest.prototype.open,os=XMLHttpRequest.prototype.send,oh=XMLHttpRequest.prototype.setRequestHeader;"
     "XMLHttpRequest.prototype.open=function(m,url){this.__zu=url;this.__zm=m;this.__zh={};return oo.apply(this,arguments);};"
     "XMLHttpRequest.prototype.setRequestHeader=function(k,v){try{if(!this.__zh)this.__zh={};this.__zh[k]=String(v);}catch(e){}return oh.apply(this,arguments);};"
     "XMLHttpRequest.prototype.send=function(bd){var x=this;try{x.addEventListener('load',function(){try{var t='';try{t=x.responseText||'';}catch(e){}var f=F(t);P({type:'xhr',url:x.__zu||'',method:x.__zm||'',sv:f.sv,m:f.m,cookie:document.cookie,body:f.sv?t.slice(0,4000):''});if(ISTPL(x.__zu))TPL('xhr',x.__zu,x.__zm,x.__zh,bd,x.status,t,x.withCredentials);}catch(e){}});}catch(e){}return os.apply(this,arguments);};}catch(e){}"
     "P({type:'init',url:u,cookie:document.cookie});"
     "}catch(e){}})();";
}

- (void)installH5HooksIntoWebViewConfig:(id)config {
    Class CFG = NSClassFromString(@"WKWebViewConfiguration");
    if (!CFG || ![config isKindOfClass:CFG]) return;
    WKWebViewConfiguration *c = config;
    WKUserContentController *ucc = c.userContentController;
    if (!ucc) { ucc = [WKUserContentController new]; c.userContentController = ucc; }
    if (objc_getAssociatedObject(ucc, kZZH5InstalledKey)) return;   // one install per content controller
    objc_setAssociatedObject(ucc, kZZH5InstalledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        WKUserScript *s = [[WKUserScript alloc] initWithSource:[self h5Source] injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO];
        [ucc addUserScript:s];
        @try { [ucc removeScriptMessageHandlerForName:@"zzglowH5"]; } @catch (__unused NSException *e) {}
        [ucc addScriptMessageHandler:self name:@"zzglowH5"];
    } @catch (__unused NSException *e) {}
}

- (void)userContentController:(WKUserContentController *)ucc didReceiveScriptMessage:(WKScriptMessage *)message {
    @try { [self h5Message:message.body webView:message.webView]; } @catch (__unused NSException *e) {}
}

- (void)h5Log:(NSString *)line {
    [_h5LogBuf addObject:[NSString stringWithFormat:@"%@ %@", [NSDate date].description, line]];
    if (_h5LogBuf.count > 400) [_h5LogBuf removeObjectsInRange:NSMakeRange(0, _h5LogBuf.count - 400)];
    NSString *txt = [[_h5LogBuf componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
    NSString *path = [[ZZStore dir] stringByAppendingPathComponent:@"h5_endpoints.log"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [txt writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
}

- (void)h5Message:(id)body webView:(id)wv {
    if (![body isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *d = body;
    NSString *type = ZZS(d[@"type"]);
    if ([type isEqualToString:@"tpl"]) { _h5Msgs++; @try { [self learnTemplate:d webView:wv]; } @catch (NSException *e) { [self event:[NSString stringWithFormat:@"学习模板异常 %@", e.name]]; } return; }
    NSString *url = ZZS(d[@"url"]) ?: @"";
    NSString *method = ZZS(d[@"method"]) ?: ([type isEqualToString:@"fetch"] ? @"FETCH" : @"?");
    BOOL sv = [d[@"sv"] boolValue];
    NSString *jsVer = ZZS(d[@"m"]);          // "iOS x.y.z" matched in JS
    NSString *bodyText = ZZS(d[@"body"]);
    NSString *cookie = ZZS(d[@"cookie"]);
    NSString *iid = [self infoIdFromURL:ZZCall(wv, "URL")] ?: ZZRe(@"infoId[=/](\\d{6,})", url, 1);
    _h5Msgs++;

    if ([type isEqualToString:@"init"]) {
        [self h5Log:[NSString stringWithFormat:@"[init] infoId=%@ page=%@", iid ?: @"?", url.length > 200 ? [url substringToIndex:200] : url]];
        if (cookie.length) [self h5Log:[NSString stringWithFormat:@"   cookie(%lu): %@", (unsigned long)cookie.length, cookie.length > 300 ? [cookie substringToIndex:300] : cookie]];
        return;
    }

    NSString *parsedVer = nil, *versionPath = nil;
    if (sv && bodyText.length) {
        id env = nil;
        @try { env = [NSJSONSerialization JSONObjectWithData:[bodyText dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]; } @catch (__unused NSException *e) {}
        if (env) {
            NSMutableArray *pairs = [NSMutableArray array];
            NSDictionary *pr = ZZExtractFromParams(env, pairs);
            if (pr[@"ios"]) { parsedVer = pr[@"ios"]; versionPath = pr[@"iosPath"]; }
        }
        if (!parsedVer) { NSDictionary *rx = ZZExtractDetailFromText(bodyText); if (rx[@"ios"]) parsedVer = rx[@"ios"]; }
        if (!parsedVer && jsVer) parsedVer = ZZIOSFromValue(jsVer);
        if (_h5Dumped < 2) {
            _h5Dumped++;
            NSString *name = [NSString stringWithFormat:@"h5_detail_%@.json", iid ?: [NSString stringWithFormat:@"n%ld", (long)_h5Dumped]];
            NSString *path = [[ZZStore dir] stringByAppendingPathComponent:name];
            NSString *t = bodyText;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [t writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
        }
        _h5WithSV++;
        if (parsedVer && iid) [self record:@{@"ios": parsedVer} infoId:iid src:@"H5"];
    }

    NSString *pathOnly = url;
    NSRange q = [pathOnly rangeOfString:@"?"];
    if (q.location != NSNotFound) pathOnly = [pathOnly substringToIndex:q.location];
    NSString *key = [NSString stringWithFormat:@"%@|%@", method, pathOnly];
    if (![_h5SeenEndpoints containsObject:key]) {
        [_h5SeenEndpoints addObject:key];
        [self h5Log:[NSString stringWithFormat:@"%@ %@ sv=%@ ver=%@ jsonPath=%@", method, pathOnly, sv ? @"是" : @"否", parsedVer ?: @"-", versionPath ?: @"-"]];
        if (_h5EndpointList.count < 40) [_h5EndpointList addObject:[NSString stringWithFormat:@"%@ %@%@%@", method, pathOnly, sv ? @" ★系统版本" : @"", versionPath ? [@" @" stringByAppendingString:versionPath] : @""]];
    } else if (sv) {
        [self h5Log:[NSString stringWithFormat:@"   ↑含系统版本 完整URL=%@ ver=%@ jsonPath=%@", url.length > 300 ? [url substringToIndex:300] : url, parsedVer ?: @"-", versionPath ?: @"-"]];
    }
}

- (void)dump:(NSString *)text kind:(NSString *)kind infoId:(NSString *)iid ext:(NSString *)ext {
    if (!text.length) return;
    NSString *key = iid.length ? iid : @"unknown";
    NSMutableArray *done = _dumped[kind] ?: (_dumped[kind] = [NSMutableArray array]);
    if (done.count >= 3 || [done containsObject:key]) return;
    [done addObject:key];
    NSString *name = [kind isEqualToString:@"json"] ? [NSString stringWithFormat:@"detail_%@.json", key] : [NSString stringWithFormat:@"detail_%@_%@.%@", key, kind, ext];
    NSString *path = [[ZZStore dir] stringByAppendingPathComponent:name];
    NSString *t = text.length > 200 * 1024 ? [[text substringToIndex:200 * 1024] stringByAppendingString:@"\n…(截断 200KB)"] : text;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [t writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
    [_dumpPaths addObject:[NSString stringWithFormat:@"%@ (%lu 字)", name, (unsigned long)text.length]];
}

- (void)record:(NSDictionary *)found infoId:(NSString *)iid src:(NSString *)src {
    if (!iid.length) return;
    NSMutableDictionary *m = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"ios", @"activation", @"batteryReplace", @"battery", @"chengse", @"grade"]) if (found[k]) m[k] = found[k];
    // keep the fuller version: DOM "26.6.1" beats API major-only "26" regardless of arrival order
    NSString *old = [[ZZStore shared] detailFor:iid][@"ios"];
    if (m[@"ios"] && old.length && [old integerValue] == [m[@"ios"] integerValue] && ZZDots(old) > ZZDots(m[@"ios"])) m[@"ios"] = old;
    if (!m.count && ![src isEqualToString:@"补全"]) return;
    m[@"src"] = src;
    // 0.0-8: gv 8 = 成色 from surfaceLevelId lookup. A moreInfo parse (补全 / H5 template page) that found no grade
    // overwrites the stale 0.0-7 "99新" with "" so the old wrong value is never shown again.
    BOOL moreInfoSrc = [src isEqualToString:@"补全"] || [src isEqualToString:@"H5模板"];
    if (moreInfoSrc) { if (!m[@"chengse"]) m[@"chengse"] = @""; if (!m[@"grade"]) m[@"grade"] = @""; m[@"gv"] = @8; }
    else if (m[@"chengse"]) m[@"gv"] = @8;
    if ([src isEqualToString:@"补全"]) { m[@"tried"] = @1; m[@"tv"] = @8; }   // tv 8 = moreInfo replay with 0.0-8 成色 parse (surfaceLevelId)
    [[ZZStore shared] setDetail:m forInfoId:iid];
}

#pragma mark native detail responses

- (void)requestSucceeded:(id)req {
    NSString *url = ZZS(ZZCall(req, "requestUrl")) ?: ZZS(ZZCall(req, "url"));
    [[ZZStore shared] noteURL:url];
    if (!url) return;
    NSString *path = url;
    NSRange q = [path rangeOfString:@"?"];
    if (q.location != NSNotFound) path = [path substringToIndex:q.location];
    if ([path rangeOfString:@"detail" options:NSCaseInsensitiveSearch].location == NSNotFound) return;
    if ([path rangeOfString:@"recommend" options:NSCaseInsensitiveSearch].location != NSNotFound) return;
    NSString *tail = [path lastPathComponent];
    [_detailAPIs addObject:tail ?: path];

    id args = ZZCall(req, "requestArguments");
    NSString *iid = nil;
    if ([args isKindOfClass:[NSDictionary class]]) iid = ZZS(args[@"infoId"]) ?: ZZS(args[@"infoID"]) ?: ZZS(args[@"infoid"]);
    id env = ZZCall(req, "responseJSONObject");
    NSString *text = ZZJSONText(env, NO);
    if (!iid) iid = ZZRe(@"\"infoId\"\\s*:\\s*\"?(\\d{6,})", text, 1);
    BOOL isMain = [tail isEqualToString:@"getgoodsdetaildata"];
    if (isMain) _nativeDetailResp++;

    NSMutableArray *paths = [NSMutableArray array];
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    @try { ZZWalk(env, @"$", paths, found, 0); } @catch (__unused NSException *e) {}
    NSMutableArray *pairs = [NSMutableArray array];
    NSDictionary *pr = ZZExtractFromParams(env, pairs);
    for (NSString *k in pr) found[k] = pr[k];                  // structured param match wins over text regex
    if (pr[@"iosPath"]) found[@"iosPath"] = pr[@"iosPath"];
    NSDictionary *t = ZZExtractDetailFromText(text);
    for (NSString *k in t) if (!found[k]) found[k] = t[k];
    if (found[@"ios"] && isMain) _nativeWithIOS++;
    if (isMain && !_paramsDumped && pairs.count) {
        _paramsDumped = YES;
        NSMutableArray *ls = [NSMutableArray array];
        for (NSArray *x in pairs) [ls addObject:[NSString stringWithFormat:@"%@ = %@  (%@)", x[0], [x[1] length] > 80 ? [x[1] substringToIndex:80] : x[1], x[2]]];
        [[ZZStore shared] oneShot:@"detail-param-list" text:[NSString stringWithFormat:@"infoId=%@ 共 %lu 项 · 解析 iOS=%@ (%@) 激活=%@ 电池更换=%@\n%@", iid ?: @"?", (unsigned long)pairs.count,
            found[@"ios"] ?: @"-", found[@"iosPath"] ?: @"-", found[@"activation"] ?: @"-", found[@"batteryReplace"] ?: @"-", [ls componentsJoinedByString:@"\n"]]];
    }
    for (NSString *p in paths) if (_keyPaths.count < 20 && ![_keyPaths containsObject:p]) [_keyPaths addObject:[NSString stringWithFormat:@"[%@] %@", tail, p]];

    BOOL enrichHit = NO;   // 0.0-5: 补全 no longer goes through getgoodsdetaildata
    [self event:[NSString stringWithFormat:@"%@ infoId=%@ 长度=%lu iOS=%@ 激活=%@ 电池更换=%@%@", tail, iid ?: @"?", (unsigned long)text.length,
                 found[@"ios"] ?: @"-", found[@"activation"] ?: @"-", found[@"batteryReplace"] ?: @"-", enrichHit ? @" (补全)" : @""]];
    if (isMain || found[@"ios"]) [self dump:ZZJSONText(env, YES) kind:@"json" infoId:iid ext:@"json"];

    [self record:found infoId:iid src:@"详情"];
}

#pragma mark JS evaluated into web views

- (void)scriptEvaluated:(NSString *)js webView:(id)wv {
    _jsCalls++;
    if (js.length < 8) return;
    BOOL plain = [js rangeOfString:@"系统版本"].location != NSNotFound;
    BOOL esc = !plain && [js rangeOfString:@"\\u7cfb\\u7edf\\u7248\\u672c" options:NSCaseInsensitiveSearch].location != NSNotFound;
    if (!plain && !esc) return;
    _jsHits++;
    NSString *text = js;
    if (esc) text = [js stringByApplyingTransform:@"Any-Hex/Java" reverse:YES] ?: js;
    NSString *iid = ZZRe(@"infoId[\\\\\"']*\\s*[:=]\\s*[\\\\\"']*(\\d{6,})", text, 1);
    if (!iid) iid = [self infoIdFromURL:ZZCall(wv, "URL")];
    NSDictionary *found = ZZExtractDetailFromText(text);
    [self event:[NSString stringWithFormat:@"JS 含系统版本 infoId=%@ 长度=%lu iOS=%@", iid ?: @"?", (unsigned long)text.length, found[@"ios"] ?: @"-"]];
    NSUInteger at = [text rangeOfString:@"系统版本"].location;
    if (at != NSNotFound && _keyPaths.count < 20) {
        NSUInteger s = at > 120 ? at - 120 : 0;
        NSString *ctx = [text substringWithRange:NSMakeRange(s, MIN((NSUInteger)260, text.length - s))];
        [_keyPaths addObject:[NSString stringWithFormat:@"[JS] …%@…", [ctx stringByReplacingOccurrencesOfString:@"\n" withString:@" "]]];
    }
    [self dump:text kind:@"js" infoId:iid ext:@"txt"];
    [self record:found infoId:iid src:@"详情JS"];
}

- (NSString *)infoIdFromURL:(id)u {
    NSURL *url = [u isKindOfClass:[NSURL class]] ? u : nil;
    if (!url) return nil;
    NSURLComponents *c = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    for (NSURLQueryItem *qi in c.queryItems) if ([qi.name caseInsensitiveCompare:@"infoId"] == NSOrderedSame && qi.value.length) return qi.value;
    NSString *s = url.absoluteString;
    return ZZRe(@"infoId(?:%3D|=)(\\d{6,})", s, 1);
}

#pragma mark detail page DOM

static UIView *ZZFindWeb(UIView *v, int depth) {
    Class wk = NSClassFromString(@"WKWebView");
    if (!v || !wk || depth > 12) return nil;
    if ([v isKindOfClass:wk]) return v;
    for (UIView *s in v.subviews) { UIView *r = ZZFindWeb(s, depth + 1); if (r) return r; }
    return nil;
}

- (void)detailVCAppeared:(UIViewController *)vc {
    NSString *cls = NSStringFromClass([vc class]);
    NSString *iid = nil;
    id rm = ZZCall(vc, "requestModel");
    if ([rm respondsToSelector:sel_registerName("infoID")]) iid = ZZS(ZZCall(rm, "infoID"));
    id wv = ZZCall(vc, "webView");
    if (![wv isKindOfClass:[UIView class]]) wv = nil;
    if (!iid && wv) iid = [self infoIdFromURL:ZZCall(wv, "URL")];
    NSString *urlS = wv ? [ZZCall(wv, "URL") description] : nil;
    BOOL isDetailWeb = urlS && ([urlS rangeOfString:@"detail" options:NSCaseInsensitiveSearch].location != NSNotFound || iid);
    if ([cls rangeOfString:@"WebViewController"].location != NSNotFound && !isDetailWeb) return;
    [[ZZStore shared] oneShot:[@"detail-vc-" stringByAppendingString:cls] text:[NSString stringWithFormat:@"infoId=%@ url=%@", iid ?: @"?", urlS.length > 300 ? [urlS substringToIndex:300] : (urlS ?: @"-")]];
    NSString *key = [NSString stringWithFormat:@"%p", vc];
    if ([_scraping containsObject:key]) return;
    if (iid && [[ZZStore shared] detailFor:iid][@"ios"]) return;
    [_scraping addObject:key];
    __weak UIViewController *wvc = vc;
    NSArray *delays = @[@1.5, @3.5, @6.0, @10.0];
    __block BOOL done = NO;
    for (NSUInteger i = 0; i < delays.count; i++) {
        BOOL last = i == delays.count - 1;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([delays[i] doubleValue] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *v = wvc;
            if (done || !v || !v.viewIfLoaded.window) { if (last) [self->_scraping removeObject:key]; return; }
            [self scrape:v infoId:iid last:last completion:^(BOOL ok) { if (ok) done = YES; if (ok || last) [self->_scraping removeObject:key]; }];
        });
    }
}

- (void)scrape:(UIViewController *)vc infoId:(NSString *)iid0 last:(BOOL)last completion:(void (^)(BOOL))completion {
    id wv = ZZCall(vc, "webView");
    if (![wv isKindOfClass:[UIView class]]) wv = ZZFindWeb(vc.view, 0);
    SEL sEval = sel_registerName("evaluateJavaScript:completionHandler:");
    if (!wv || ![wv respondsToSelector:sEval]) { if (last) [self event:[NSString stringWithFormat:@"DOM: %@ 无 WKWebView", NSStringFromClass([vc class])]]; completion(NO); return; }
    NSString *iid = iid0 ?: [self infoIdFromURL:ZZCall(wv, "URL")];
    _domScrapes++;
    NSString *js = @"(function(){try{return (document.body?document.body.innerText:'').slice(0,80000);}catch(e){return '';}})()";
    void (^handler)(id, NSError *) = ^(id result, NSError *err) {
        NSString *text = [result isKindOfClass:[NSString class]] ? result : nil;
        BOOL has = [text rangeOfString:@"系统版本"].location != NSNotFound;
        NSMutableArray *dbg = [NSMutableArray array];
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        if (has) {
            [found addEntriesFromDictionary:ZZExtractFromLines(text, dbg)];
            NSDictionary *rx = ZZExtractDetailFromText(text);
            for (NSString *k in rx) if (!found[k]) found[k] = rx[k];
            if (self->_domParse.count < 24) {
                [self->_domParse addObject:[NSString stringWithFormat:@"infoId=%@ → iOS=%@ 激活=%@ 电池更换=%@ 容量=%@", iid ?: @"?", found[@"ios"] ?: @"-", found[@"activation"] ?: @"-", found[@"batteryReplace"] ?: @"-", found[@"storage"] ?: @"-"]];
                for (NSString *d in dbg) if (self->_domParse.count < 24) [self->_domParse addObject:[@"   " stringByAppendingString:d]];
            }
        }
        if (has || last) {
            if (has) self->_domHits++;
            [self event:[NSString stringWithFormat:@"DOM infoId=%@ 长度=%lu 系统版本=%@ iOS=%@ 激活=%@ 电池更换=%@%@", iid ?: @"?", (unsigned long)text.length,
                         has ? @"有" : @"无", found[@"ios"] ?: @"-", found[@"activation"] ?: @"-", found[@"batteryReplace"] ?: @"-", err ? [@" err=" stringByAppendingString:err.localizedDescription ?: @""] : @""]];
            if (text.length && ([text rangeOfString:@"机况"].location != NSNotFound || has || last)) [self dump:text kind:@"dom" infoId:iid ext:@"txt"];
        }
        if (found[@"ios"]) [self record:found infoId:iid src:@"详情页"];
        completion(found[@"ios"] != nil);
    };
    @try {
        ((void (*)(id, SEL, id, id))objc_msgSend)(wv, sEval, js, handler);
    } @catch (NSException *e) {
        [self event:[NSString stringWithFormat:@"DOM 异常 %@", e.name]];
        completion(NO);
    }
}


#pragma mark template learning (from the detail H5's own moreInfo request)

- (void)learnTemplate:(NSDictionary *)d webView:(id)wv {
    NSString *url = ZZS(d[@"url"]);
    if (!url.length || [url rangeOfString:@"waresshow/moreInfo"].location == NSNotFound) return;
    NSString *resp = ZZS(d[@"resp"]) ?: @"";
    NSInteger status = [d[@"status"] integerValue];
    id env = nil;
    @try { env = [NSJSONSerialization JSONObjectWithData:[resp dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data] options:0 error:nil]; } @catch (__unused NSException *e) {}
    NSString *pageUrl = ZZS(d[@"ref"]) ?: @"";
    NSString *tplId = ZZQueryValue(url, @"infoId") ?: ZZQueryValue(pageUrl, @"infoId");
    NSString *tplMetric = ZZQueryValue(url, @"metric") ?: ZZQueryValue(pageUrl, @"metric");
    NSDictionary *parsed = env ? ZZParseMoreInfo(env, resp, nil, nil) : @{};
    if (env) [self gradeDump:env infoId:ZZQueryValue(url, @"infoId") ?: ZZQueryValue(ZZS(d[@"ref"]), @"infoId") parsed:parsed src:@"H5模板"];

    NSMutableDictionary *t = [NSMutableDictionary dictionary];
    t[@"v"] = @1;
    t[@"kind"] = ZZS(d[@"kind"]) ?: @"?";
    t[@"method"] = ZZS(d[@"method"]) ?: @"GET";
    t[@"url"] = url;
    t[@"headers"] = [d[@"headers"] isKindOfClass:[NSDictionary class]] ? d[@"headers"] : @{};
    t[@"body"] = ZZS(d[@"body"]) ?: @"";
    t[@"bodyType"] = ZZS(d[@"bodyType"]) ?: @"none";
    t[@"ua"] = ZZS(d[@"ua"]) ?: @"";
    t[@"referer"] = pageUrl;
    t[@"origin"] = ZZS(d[@"origin"]) ?: @"";
    t[@"docCookie"] = ZZS(d[@"cookie"]) ?: @"";
    t[@"withCredentials"] = @([d[@"wc"] boolValue]);
    t[@"tplInfoId"] = tplId ?: @"";
    t[@"tplMetric"] = tplMetric ?: @"";
    t[@"status"] = @(status);
    t[@"learnedAt"] = @((long long)[[NSDate date] timeIntervalSince1970]);
    t[@"session"] = @YES;
    if (parsed[@"iosPath"]) t[@"iosPath"] = parsed[@"iosPath"];
    if (parsed[@"gradePath"]) t[@"gradePath"] = parsed[@"gradePath"];
    t[@"tplIos"] = parsed[@"ios"] ?: @"";
    t[@"tplGrade"] = parsed[@"chengse"] ?: @"";
    _miLearnCount++;

    // what the template page itself told us → record onto that item
    if (tplId.length && (parsed[@"ios"] || parsed[@"chengse"])) [self record:parsed infoId:tplId src:@"H5模板"];
    if (_miTplRespDumped < 1 && resp.length) {
        _miTplRespDumped++;
        NSString *path = [[ZZStore dir] stringByAppendingPathComponent:[NSString stringWithFormat:@"h5_moreinfo_tpl_%@.json", tplId ?: @"x"]];
        NSString *txt = env ? (ZZJSONText(ZZRedactJSON(env, 0), YES) ?: resp) : resp;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [txt writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
    }

    // HttpOnly cookies are invisible to document.cookie → take the web view's cookie store for the API host
    NSString *host = [NSURL URLWithString:url].host ?: @"app.zhuanzhuan.com";
    WKHTTPCookieStore *store = nil;
    @try {
        WKWebView *w = [wv isKindOfClass:[WKWebView class]] ? wv : nil;
        store = w.configuration.websiteDataStore.httpCookieStore;
    } @catch (__unused NSException *e) { store = nil; }
    __weak ZZDetail *ws = self;
    void (^finish)(NSArray *) = ^(NSArray *cookies) {
        ZZDetail *s = ws; if (!s) return;
        NSMutableArray *cl = [NSMutableArray array];
        for (NSHTTPCookie *c in cookies) {
            if (![c isKindOfClass:[NSHTTPCookie class]]) continue;
            NSString *dom = [c.domain hasPrefix:@"."] ? [c.domain substringFromIndex:1] : c.domain;
            if (!dom.length || !([host isEqualToString:dom] || [host hasSuffix:[@"." stringByAppendingString:dom]])) continue;
            if (c.expiresDate && [c.expiresDate timeIntervalSinceNow] < 0) continue;
            [cl addObject:@{@"n": c.name ?: @"", @"v": c.value ?: @"", @"d": c.domain ?: @""}];
        }
        t[@"cookies"] = cl;
        [s adoptTemplate:t];
    };
    if (store) {
        @try { [store getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) { dispatch_async(dispatch_get_main_queue(), ^{ finish(cookies ?: @[]); }); }]; }
        @catch (__unused NSException *e) { finish(@[]); }
    } else finish(@[]);
}

- (void)adoptTemplate:(NSDictionary *)t {
    BOOL firstLearn = (_miTpl == nil) || _miTplStale;
    _miTpl = [t copy];
    _miTplStale = NO;
    _miFailStreak = 0;
    NSDictionary *disk = t;
    NSString *path = ZZTplPath();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSData *data = [NSJSONSerialization isValidJSONObject:disk] ? [NSJSONSerialization dataWithJSONObject:disk options:NSJSONWritingPrettyPrinted error:nil] : nil;
        if (data) [data writeToFile:path atomically:YES];
    });
    [self event:[NSString stringWithFormat:@"学习 moreInfo 模板 %@ infoId=%@ 参数=%lu 头=%lu cookie=%lu iOS路径=%@ 成色路径=%@ (样本 iOS=%@ 成色=%@)",
                 t[@"method"], t[@"tplInfoId"], (unsigned long)[NSURLComponents componentsWithString:t[@"url"]].queryItems.count,
                 (unsigned long)[t[@"headers"] count], (unsigned long)[t[@"cookies"] count], t[@"iosPath"] ?: @"-", t[@"gradePath"] ?: @"-",
                 [t[@"tplIos"] length] ? t[@"tplIos"] : @"-", [t[@"tplGrade"] length] ? t[@"tplGrade"] : @"-"]];
    if (self.enrichOn && firstLearn && !self.enriching && ![ZZCrawler shared].running) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self startEnrich:@"已学习接口"]; });
    }
}

- (void)loadTemplateFromDisk {
    @try {
        NSData *data = [NSData dataWithContentsOfFile:ZZTplPath()];
        id t = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([t isKindOfClass:[NSDictionary class]] && [ZZS(t[@"url"]) length]) {
            NSMutableDictionary *m = [t mutableCopy]; m[@"session"] = @NO;
            _miTpl = m; _miTplStale = YES;   // from an earlier launch: usable, refreshed on the next detail open
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark per-item request

- (NSURLRequest *)requestForItem:(ZZItem *)it {
    NSDictionary *t = _miTpl;
    NSString *tid = t[@"tplInfoId"], *tm = t[@"tplMetric"];
    NSString *iid = it.infoId;
    NSString *metric = it.metric.length ? it.metric : ZZQueryValue(it.jumpUrl, @"metric");
    NSString *(^swap)(NSString *) = ^NSString *(NSString *s) {
        if (!s.length) return s;
        if (tid.length && iid.length) s = [s stringByReplacingOccurrencesOfString:tid withString:iid];
        if (tm.length && metric.length && tm.length >= 6) s = [s stringByReplacingOccurrencesOfString:tm withString:metric];
        return s;
    };
    NSURLComponents *c = [NSURLComponents componentsWithString:t[@"url"]];
    if (!c) return nil;
    NSMutableArray *qs = [NSMutableArray array];
    long long nowMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000);
    for (NSURLQueryItem *q in c.queryItems) {
        NSString *v = q.value ?: @"";
        NSString *ln = q.name.lowercaseString;
        if ([ln isEqualToString:@"infoid"]) v = iid;
        else if ([ln isEqualToString:@"metric"]) v = metric ?: v;
        else if (([ln isEqualToString:@"t"] || [ln isEqualToString:@"_t"] || [ln isEqualToString:@"_"] || [ln isEqualToString:@"ts"] || [ln isEqualToString:@"timestamp"])
                 && ZZRe(@"^\\d{13}$", v, 0)) v = [NSString stringWithFormat:@"%lld", nowMs];
        else v = swap(v);
        [qs addObject:[NSURLQueryItem queryItemWithName:q.name value:v]];
    }
    c.queryItems = qs.count ? qs : nil;
    NSURL *url = c.URL;
    if (!url) return nil;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    r.HTTPMethod = t[@"method"] ?: @"GET";
    NSDictionary *h = t[@"headers"];
    for (NSString *k in h) { NSString *v = ZZS(h[k]); if (v) [r setValue:swap(v) forHTTPHeaderField:k]; }
    if ([t[@"ua"] length] && ![r valueForHTTPHeaderField:@"User-Agent"]) [r setValue:t[@"ua"] forHTTPHeaderField:@"User-Agent"];
    if ([t[@"referer"] length]) [r setValue:swap(t[@"referer"]) forHTTPHeaderField:@"Referer"];
    if ([t[@"origin"] length] && ![t[@"origin"] isEqualToString:@"null"]) [r setValue:t[@"origin"] forHTTPHeaderField:@"Origin"];
    // cookies: web view store (incl. HttpOnly) + document.cookie, de-duplicated by name
    NSMutableDictionary *ck = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    for (NSString *pair in [t[@"docCookie"] componentsSeparatedByString:@";"]) {
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *n = [[pair substringToIndex:eq.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (!n.length) continue;
        if (!ck[n]) [order addObject:n];
        ck[n] = [pair substringFromIndex:eq.location + 1];
    }
    for (NSDictionary *cd in t[@"cookies"]) { NSString *n = cd[@"n"]; if (!n.length) continue; if (!ck[n]) [order addObject:n]; ck[n] = cd[@"v"] ?: @""; }
    if (order.count) {
        NSMutableArray *parts = [NSMutableArray array];
        for (NSString *n in order) [parts addObject:[NSString stringWithFormat:@"%@=%@", n, ck[n]]];
        [r setValue:[parts componentsJoinedByString:@"; "] forHTTPHeaderField:@"Cookie"];
        r.HTTPShouldHandleCookies = NO;
    }
    if (![r.HTTPMethod isEqualToString:@"GET"] && [t[@"body"] length]) r.HTTPBody = [swap(t[@"body"]) dataUsingEncoding:NSUTF8StringEncoding];
    return r;
}

- (NSURLSession *)miSession {
    if (!_miSession) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 12; cfg.timeoutIntervalForResource = 20;
        cfg.HTTPMaximumConnectionsPerHost = 32;   // 0.0-6: pool size is governed by _conc (hard cap 24), not the session
        cfg.URLCache = nil; cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.HTTPShouldSetCookies = NO;   // never pollute the host's cookie jar
        NSOperationQueue *q = [NSOperationQueue new];
        q.maxConcurrentOperationCount = 4; q.qualityOfService = NSQualityOfServiceUtility; q.name = @"zzglow.moreinfo";
        _miSession = [NSURLSession sessionWithConfiguration:cfg delegate:nil delegateQueue:q];   // parse off main
    }
    return _miSession;
}

#pragma mark 0.0-7 成色 discovery dumps

// First 3 moreInfo responses (any thread): full conditionIntro + every leaf under it + grade-shaped fields elsewhere
// → Documents/ZZGlow/grade_dump_<infoId>.json, and a one-line summary for the diag.
- (void)gradeDump:(id)env infoId:(NSString *)iid parsed:(NSDictionary *)parsed src:(NSString *)src {
    @synchronized (self) {
        if (_gradeDumps >= 2) return;   // 0.0-8: first 2 responses → grade2_<infoId>.json
        _gradeDumps++;
    }
    id ci = ZZValueAtPath(env, @"$.respData.report.conditionIntro");
    NSMutableArray *leaves = [NSMutableArray array];
    ZZFlatten(ci, @"conditionIntro", leaves, 0);
    NSMutableArray *cands = [NSMutableArray array];
    ZZGradeCandidates(env, @"$", cands, 0);
    id report = ZZValueAtPath(env, @"$.respData.report");
    NSArray *reportKeys = [report isKindOfClass:[NSDictionary class]] ? [[(NSDictionary *)report allKeys] sortedArrayUsingSelector:@selector(compare:)] : @[];
    // itemId2AttrInfo: attribute names (系统版本 lives at 1123169) — a 成色 attribute might sit beside it
    NSMutableArray *attrs = [NSMutableArray array];
    id ia = ZZValueAtPath(env, @"$.respData.report.itemId2AttrInfo");
    if ([ia isKindOfClass:[NSDictionary class]]) for (id k in ia) {
        NSDictionary *e = [((NSDictionary *)ia)[k] isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)ia)[k] : nil;
        NSString *nm = ZZS(e[@"name"]) ?: ZZS(e[@"attrName"]) ?: ZZS(e[@"title"]) ?: ZZS(e[@"label"]);
        NSString *ct = ZZS(e[@"content"]) ?: ZZS(e[@"value"]);
        [attrs addObject:[NSString stringWithFormat:@"%@:%@=%@", k, nm ?: @"?", ct.length > 30 ? [ct substringToIndex:30] : (ct ?: @"-")]];
        if (attrs.count >= 60) break;
    }
    NSMutableDictionary *dump = [NSMutableDictionary dictionary];
    dump[@"infoId"] = iid ?: @"";
    dump[@"src"] = src ?: @"";
    dump[@"zzglow"] = ZZG_VERSION;
    dump[@"conditionIntro"] = (ci && [NSJSONSerialization isValidJSONObject:@[ci]]) ? ci : [NSNull null];
    dump[@"conditionIntroLeaves"] = leaves;
    dump[@"gradeCandidatesOutsideConditionIntro"] = cands;
    dump[@"reportKeys"] = reportKeys;
    dump[@"itemId2AttrInfo"] = attrs;
    dump[@"parsed"] = @{@"chengse": parsed[@"chengse"] ?: @"", @"how": parsed[@"gradeHow"] ?: @"", @"path": parsed[@"gradePath"] ?: @"", @"letter": parsed[@"grade"] ?: @"", @"letterKey": parsed[@"letterKey"] ?: @""};
    // 0.0-8: the per-item grade id and letter candidates, raw
    NSDictionary *repD = [report isKindOfClass:[NSDictionary class]] ? report : nil;
    id sidV = repD[@"surfaceLevelId"], dtV = repD[@"dtGrade"];
    dump[@"surfaceLevelId"] = (sidV && [NSJSONSerialization isValidJSONObject:@[sidV]]) ? sidV : [NSNull null];
    dump[@"dtGrade"] = (dtV && [NSJSONSerialization isValidJSONObject:@[dtV]]) ? dtV : [NSNull null];
    dump[@"gradeTable(valueId=conditionName)"] = parsed[@"condTable"] ?: @"";
    dump[@"gradeKeysRaw"] = parsed[@"gradeRaw"] ?: @"";
    NSMutableDictionary *rtk = [NSMutableDictionary dictionary];   // report top-level: scalar values (≤60 chars) or type
    for (NSString *k in reportKeys) {
        id v = repD[k]; NSString *vs = [v isKindOfClass:[NSString class]] ? v : ([v isKindOfClass:[NSNumber class]] ? [v stringValue] : nil);
        rtk[[k description]] = vs ? (vs.length > 60 ? [[vs substringToIndex:60] stringByAppendingString:@"…"] : vs) : [NSString stringWithFormat:@"<%@>", [v isKindOfClass:[NSArray class]] ? @"array" : ([v isKindOfClass:[NSDictionary class]] ? @"obj" : @"null")];
    }
    dump[@"reportTopLevel"] = rtk;
    NSString *txt = ZZJSONText(ZZRedactJSON(dump, 0), YES) ?: [dump description];
    NSString *name = [NSString stringWithFormat:@"grade2_%@.json", iid.length ? iid : @"x"];
    NSString *path = [[ZZStore dir] stringByAppendingPathComponent:name];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [txt writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
    NSString *note = [NSString stringWithFormat:@"%@ (%@) → 成色=%@ 字母=%@(%@) how=%@ path=%@ · surfaceLevelId=%@ dtGrade=%@ · 等级表=%@ · 等级键=%@\n     conditionIntro 叶子(%lu): %@\n     其他候选(%lu): %@\n     report 键: %@\n     itemId2AttrInfo: %@",
        name, src, parsed[@"chengse"] ?: @"-", parsed[@"grade"] ?: @"-", parsed[@"letterKey"] ?: @"-", parsed[@"gradeHow"] ?: @"-", parsed[@"gradePath"] ?: @"-",
        ZZScalarStr(sidV) ?: @"(无)", ZZScalarStr(dtV) ?: (dtV ? [NSString stringWithFormat:@"<%@>", NSStringFromClass([dtV class])] : @"(无)"), parsed[@"condTable"] ?: @"-", parsed[@"gradeRaw"] ?: @"-",
        (unsigned long)leaves.count, leaves.count ? [[leaves subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)40, leaves.count))] componentsJoinedByString:@" ; "] : @"(无 conditionIntro)",
        (unsigned long)cands.count, cands.count ? [cands componentsJoinedByString:@" ; "] : @"(无)",
        [reportKeys componentsJoinedByString:@","], attrs.count ? [attrs componentsJoinedByString:@" ; "] : @"(无)"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self->_gradeDumpNotes addObject:note];
        [[ZZStore shared] log:@"成色转储 %@", note];
    });
}

- (NSString *)gradeDiag {
    NSMutableString *s = [NSMutableString stringWithString:@"\n[成色 真实等级 0.0-8 surfaceLevelId]\n"];
    NSString *(^fmt)(NSCountedSet *) = ^NSString *(NSCountedSet *cs) {
        NSMutableArray *a = [NSMutableArray array];
        NSArray *keys = [[cs allObjects] sortedArrayUsingComparator:^NSComparisonResult(id x, id y) { NSUInteger cx = [cs countForObject:x], cy = [cs countForObject:y]; return cx == cy ? NSOrderedSame : (cx > cy ? NSOrderedAscending : NSOrderedDescending); }];
        for (id k in keys) { [a addObject:[NSString stringWithFormat:@"%@×%lu", k, (unsigned long)[cs countForObject:k]]]; if (a.count >= 12) break; }
        return a.count ? [a componentsJoinedByString:@", "] : @"(无)";
    };
    [s appendFormat:@"来源分布(how: surface=report.surfaceLevelId 匹配 conditionIntro.data[].valueId · surface-miss=有 surfaceLevelId 但等级表无此 valueId(不显示) · selected/intro/single=conditionIntro 其他路径 · other=其他字段 · none=无): %@\n", fmt(_gradeHowCS)];
    [s appendFormat:@"成色取值分布: %@\n", fmt(_gradeValCS)];
    [s appendFormat:@"字母等级分布(dtGrade 等): %@\n", fmt(_letterCS)];
    [s appendFormat:@"等级表(valueId=conditionName)分布: %@\n", fmt(_condNamesCS)];
    NSUInteger vals = [_gradeValCS allObjects].count;
    NSUInteger sf = [_gradeHowCS countForObject:@"surface"], tot = 0;
    for (id k in _gradeHowCS) tot += [_gradeHowCS countForObject:k];
    NSString *verdict = !tot ? @"尚无本版 moreInfo 响应（下次搜索后补全会把全部商品重新请求一次）"
        : (sf == 0 ? @"surfaceLevelId 未匹配到任何等级 → 看 grade2_*.json 的 surfaceLevelId / 等级表"
        : (vals > 1 ? @"surfaceLevelId 生效，成色在商品间有差异 → 已写入行与成色筛选"
                    : @"surfaceLevelId 生效，但本次所有商品同一成色（可能该关键词下确实如此）"));
    [s appendFormat:@"结论: %@ (surface %lu / %lu)\n", verdict, (unsigned long)sf, (unsigned long)tot];
    [s appendFormat:@"转储 grade2_*.json (%lu):\n  %@\n", (unsigned long)_gradeDumpNotes.count, _gradeDumpNotes.count ? [_gradeDumpNotes componentsJoinedByString:@"\n  "] : @"(无)"];
    return s;
}

#pragma mark 补全 (0.0-6: concurrent adaptive moreInfo pool with 风控 auto-backoff)

static const NSInteger kZZConcStart = 12, kZZConcHardCap = 24, kZZRampEvery = 20, kZZRiskStopAfter = 3, kZZFailStreakStop = 5;

- (void)setEnrichOn:(BOOL)on {
    _enrichOn = on;
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"zzg_enrich"];
    if (!on && _enriching) [self stopEnrich:@"补全已关闭"];
    if (on) { _userPaused = NO; if (![ZZCrawler shared].running) [self startEnrich:@"开关打开"]; }
}

- (BOOL)enrichPaused { return _enriching && (_userPaused || _riskPaused); }
- (NSInteger)enrichConcurrency { return _enriching ? _conc : 0; }

- (void)setStatus:(NSString *)s {
    _enrichStatus = [s copy];
    // coalesce: at most ~3 UI notifications/s from the pool
    if (_statusPending) return;
    _statusPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_statusPending = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
    });
}

static BOOL ZZNeedsEnrich(ZZItem *it, NSDictionary *det) {
    if (!it.infoId.length) return NO;
    if (det[@"tried"] && [det[@"tv"] integerValue] >= 8) return NO;   // already replayed with the 0.0-8 parser (persisted)
    return YES;   // 0.0-8: replay once more even with a full iOS known, so the real per-item 成色 (surfaceLevelId) is collected
}

- (NSString *)progress {
    NSArray *items = [ZZStore shared].items;
    NSUInteger n = 0;
    for (ZZItem *it in items) if (!ZZNeedsEnrich(it, [[ZZStore shared] detailFor:it.infoId])) n++;
    return [NSString stringWithFormat:@"%lu/%lu", (unsigned long)n, (unsigned long)items.count];
}

- (void)refreshStatus {
    if (!_enriching) return;
    NSString *p = [self progress];
    if (_riskPaused) {
        NSInteger left = MAX(0, (NSInteger)ceil([_resumeAt timeIntervalSinceNow]));
        [self setStatus:[NSString stringWithFormat:@"已触发风控，已降速暂停 %lds · 补全 %@", (long)left, p]];
    } else if (_userPaused) [self setStatus:[NSString stringWithFormat:@"补全已暂停 %@", p]];
    else [self setStatus:[NSString stringWithFormat:@"补全 %@ · 并发%ld", p, (long)_conc]];
}

- (void)backoffLog:(NSString *)s {
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss";
    [_backoffLog addObject:[NSString stringWithFormat:@"%@ %@", [f stringFromDate:[NSDate date]], s]];
    if (_backoffLog.count > 30) [_backoffLog removeObjectAtIndex:0];
    [self event:s];
}

- (void)startEnrich:(NSString *)why {
    if (!_enrichOn) return;
    if (_enriching) { if (_userPaused) [self resumeEnrich]; return; }
    if ([ZZCrawler shared].running) { [self setStatus:@"补全：等待爬取结束"]; return; }
    if (!_miTpl) {
        [self setStatus:@"请先打开任一商品详情页一次(学习接口)"];
        [self event:@"补全: 尚未学习 moreInfo 模板，打开详情页时 DOM 抓取照常进行"];
        return;
    }
    [_queue removeAllObjects]; [_inflight removeAllObjects]; [_failCount removeAllObjects];
    _prioAt = 0;
    [self rebuildQueue];
    if (!_queue.count) { [self setStatus:[NSString stringWithFormat:@"补全已完成 %@", [self progress]]]; return; }
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (_sessRiskLevel > 0 && now - _lastRiskAt > 600) { _sessRiskLevel = 0; _sessCeil = kZZConcHardCap; }   // 10 min quiet → forgive
    BOOL wary = _sessRiskLevel > 0;
    _conc = wary ? 2 : kZZConcStart;
    _ceil = wary ? MAX(2, MIN(_sessCeil, kZZConcHardCap)) : kZZConcHardCap;
    _enriching = YES; _token++; _miFailStreak = 0; _sessionDone = 0; _okStreak = 0; _userPaused = NO; _riskPaused = NO;
    _runRisk = 0; _runSent = 0; _runOK = 0; _runIOS = 0; _runGrade = 0; _runFail = 0; _runPeak = _conc; _latSum = 0; _latN = 0;
    _runStart = now; _pausedTotal = 0;
    [[ZZStore shared] crawlLog:[NSString stringWithFormat:@"补全开始（%@，moreInfo 模板%@），待补 %lu 条，并发 %ld（上限 %ld）%@", why ?: @"",
        _miTplStale ? @"·上次启动" : @"·本次", (unsigned long)_queue.count, (long)_conc, (long)_ceil, wary ? @"·近期风控，谨慎起步" : @""]];
    [self backoffLog:[NSString stringWithFormat:@"开始 并发=%ld 上限=%ld 待补=%lu%@", (long)_conc, (long)_ceil, (unsigned long)_queue.count, wary ? @" (近期风控)" : @""]];
    [self refreshStatus];
    [self pump];
}

- (void)stopEnrich:(NSString *)reason {
    [_cooldownTimer invalidate]; _cooldownTimer = nil;
    if (!_enriching) { if (reason) [self setStatus:reason]; return; }
    [self finishRunStats];
    _enriching = NO; _riskPaused = NO; _userPaused = NO; _token++;
    [_inflight removeAllObjects]; [_queue removeAllObjects];
    [[ZZStore shared] crawlLog:[NSString stringWithFormat:@"补全停止：%@（%@）", reason ?: @"", [self progress]]];
    [self backoffLog:[NSString stringWithFormat:@"停止：%@", reason ?: @"-"]];
    _enrichStatus = [[NSString stringWithFormat:@"%@ · %@", reason ?: @"补全已停止", [self progress]] copy];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
}

- (void)pauseEnrich {
    if (!_enriching || _userPaused) return;
    _userPaused = YES;
    [self backoffLog:@"用户暂停"];
    [self refreshStatus];
}

- (void)resumeEnrich {
    if (!_enriching) { [self startEnrich:@"继续"]; return; }
    if (!_userPaused) return;
    _userPaused = NO;
    [self backoffLog:[NSString stringWithFormat:@"用户继续 并发=%ld", (long)_conc]];
    _prioAt = 0;
    [self refreshStatus];
    [self pump];
}

- (void)finishRunStats {
    NSTimeInterval el = [NSDate timeIntervalSinceReferenceDate] - _runStart;
    _lastRun = [NSString stringWithFormat:@"并发峰值=%ld 发送=%ld 成功=%ld 含iOS=%ld 含成色=%ld 失败=%ld 风控=%ld 平均耗时=%.0fms 总耗时=%.0fs(暂停 %.0fs)",
        (long)_runPeak, (long)_runSent, (long)_runOK, (long)_runIOS, (long)_runGrade, (long)_runFail, (long)_runRisk,
        _latN ? _latSum / _latN * 1000.0 : 0.0, el, _pausedTotal];
}

// visible rows first (sheet on screen), then the filtered set in view order, then everything else
- (void)rebuildQueue {
    NSMutableOrderedSet *order = [NSMutableOrderedSet orderedSet];
    @try { NSArray *p = [[ZZPanel shared] priorityInfoIds]; if (p.count) [order addObjectsFromArray:p]; } @catch (__unused NSException *e) {}
    for (ZZItem *it in [ZZStore shared].items) if (it.infoId.length) [order addObject:it.infoId];
    NSMutableArray *head = [NSMutableArray array], *tail = [NSMutableArray array];
    ZZStore *st = [ZZStore shared];
    for (NSString *iid in order) {
        if ([_inflight containsObject:iid]) continue;
        NSInteger fc = [_failCount[iid] integerValue];
        if (fc >= 2) continue;   // gave up for this run (resumable next run)
        ZZItem *it = [st itemForId:iid];
        if (!it || !ZZNeedsEnrich(it, [st detailFor:iid])) continue;
        [(fc ? tail : head) addObject:iid];
    }
    [_queue setArray:head]; [_queue addObjectsFromArray:tail];
    _prioAt = [NSDate timeIntervalSinceReferenceDate];
}

- (NSString *)pickNext {
    if ([NSDate timeIntervalSinceReferenceDate] - _prioAt > 1.5 || !_queue.count) [self rebuildQueue];
    ZZStore *st = [ZZStore shared];
    while (_queue.count) {
        NSString *iid = _queue.firstObject; [_queue removeObjectAtIndex:0];
        if ([_inflight containsObject:iid]) continue;
        ZZItem *it = [st itemForId:iid];
        if (it && ZZNeedsEnrich(it, [st detailFor:iid])) return iid;
    }
    return nil;
}

- (void)pump {
    if (!_enriching || _userPaused || _riskPaused) return;
    NSUInteger tok = _token;
    while ((NSInteger)_inflight.count < _conc) {
        NSString *iid = [self pickNext];
        if (!iid) break;
        [_inflight addObject:iid];
        double jit = _conc <= 2 ? 0.25 + arc4random_uniform(351) / 1000.0 : arc4random_uniform(101) / 1000.0;   // desync; slower while wary
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(jit * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self launch:iid token:tok]; });
    }
    if (!_inflight.count && !_queue.count) {
        [self rebuildQueue];
        if (!_queue.count) {
            NSInteger gaveUp = 0; for (NSNumber *n in _failCount.allValues) if (n.integerValue >= 2) gaveUp++;
            [self stopEnrich:gaveUp ? [NSString stringWithFormat:@"补全完成（%ld 条失败，下次重试）", (long)gaveUp] : @"补全完成"];
        }
        else [self pump];
    }
}

- (void)launch:(NSString *)iid token:(NSUInteger)tok {
    if (!_enriching || tok != _token) return;
    if (_riskPaused || _userPaused) { [_inflight removeObject:iid]; return; }   // paused between pick and launch → back to the pool
    ZZItem *it = [[ZZStore shared] itemForId:iid];
    NSURLRequest *req = nil;
    @try { req = it ? [self requestForItem:it] : nil; } @catch (NSException *e) { req = nil; [self event:[NSString stringWithFormat:@"构造请求异常 %@", e.name]]; }
    if (!req) {
        [_inflight removeObject:iid];
        if (!it) { [self pump]; return; }
        [self stopEnrich:@"moreInfo 模板无法构造请求"]; return;
    }
    _miSent++; _runSent++;
    NSString *iosPath = _miTpl[@"iosPath"], *gradePath = _miTpl[@"gradePath"];
    NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
    __weak ZZDetail *ws = self;
    NSURLSessionDataTask *task = [[self miSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        // runs on the session's background queue: parse here, apply on main
        NSTimeInterval lat = [NSDate timeIntervalSinceReferenceDate] - t0;
        NSInteger http = [resp isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
        NSString *text = data.length ? ([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"") : @"";
        id env = nil;
        @try { env = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil; } @catch (__unused NSException *e) { env = nil; }
        NSDictionary *found = nil;
        @try { found = env ? ZZParseMoreInfo(env, text, iosPath, gradePath) : nil; } @catch (__unused NSException *e) { found = nil; }
        @try { if (env) [ws gradeDump:env infoId:iid parsed:found src:@"补全"]; } @catch (__unused NSException *e) {}
        NSString *errS = err.localizedDescription;
        NSInteger errCode = err ? err.code : 0;
        NSString *fp = resp.URL.path ?: @"";
        BOOL redirected = resp.URL && [fp rangeOfString:@"moreInfo"].location == NSNotFound;   // silently followed to a captcha/login page
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [ws replayDone:iid http:http env:env text:text found:found error:errS errCode:errCode redirected:redirected latency:lat token:tok]; } @catch (__unused NSException *e) {}
        });
    }];
    [task resume];
}

// 风控 signals. Returns a short reason or nil.
static NSString *ZZRiskReason(NSInteger http, NSUInteger bytes, id env, NSString *text, BOOL codeBad, NSString *msg, BOOL gotData, NSInteger errCode) {
    if (http == 403 || http == 418 || http == 429) return [NSString stringWithFormat:@"HTTP %ld", (long)http];
    if (http >= 200 && http < 300 && bytes == 0 && !errCode) return @"空响应体";
    if (http >= 300 && http < 400) return [NSString stringWithFormat:@"HTTP %ld 重定向", (long)http];   // redirect to captcha/login page
    BOOL hard = codeBad || !env || http >= 400;
    if (!hard && gotData) return nil;   // a normal envelope that carried the item's data is never 风控
    NSString *head = text.length > 2000 ? [text substringToIndex:2000] : (text ?: @"");
    if (!hard) {   // respCode 0 but no item data: only unambiguous Chinese phrases (JSON keys like verifyStatus must not trip it)
        for (NSString *k in @[@"验证码", @"滑块", @"人机验证", @"安全验证", @"访问过于频繁", @"请求过于频繁", @"操作频繁", @"请重新登录", @"登录失效", @"登录过期", @"请先登录"])
            if ([head rangeOfString:k].location != NSNotFound) return [@"文案:" stringByAppendingString:k];
        if ([env isKindOfClass:[NSDictionary class]] && ![(NSDictionary *)env objectForKey:@"respData"]) return @"缺 respData";
        return nil;
    }
    for (NSString *k in @[@"captcha", @"verify", @"slider", @"验证码", @"滑块", @"人机验证", @"安全验证", @"身份验证", @"访问过于频繁", @"操作频繁", @"请求频繁", @"过于频繁",
                          @"风控", @"异常访问", @"非法请求", @"请重新登录", @"重新登录", @"请先登录", @"未登录", @"登录失效", @"登录过期", @"needLogin", @"relogin"])
        if ([head rangeOfString:k options:NSCaseInsensitiveSearch].location != NSNotFound) return [@"文案:" stringByAppendingString:k];
    if (codeBad && msg) for (NSString *k in @[@"风险", @"频繁", @"稍后", @"验证", @"拦截", @"登录", @"限制", @"禁止", @"异常", @"繁忙"])
        if ([msg rangeOfString:k].location != NSNotFound) return [NSString stringWithFormat:@"respCode 拒绝:%@", k];
    return nil;
}

- (void)replayDone:(NSString *)iid http:(NSInteger)http env:(id)env text:(NSString *)text found:(NSDictionary *)found
             error:(NSString *)errS errCode:(NSInteger)errCode redirected:(BOOL)redirected latency:(NSTimeInterval)lat token:(NSUInteger)tok {
    if (!_enriching || tok != _token) {   // stale run: keep good data, no flow control
        if (found[@"ios"] || found[@"chengse"]) [self record:found infoId:iid src:@"补全"];
        return;
    }
    [_inflight removeObject:iid];
    _latSum += lat; _latN++;
    if (!_miRespDumped && (env || text.length)) {
        _miRespDumped = YES;
        NSString *path = [[ZZStore dir] stringByAppendingPathComponent:[NSString stringWithFormat:@"moreinfo_resp_%@.json", iid]];
        NSString *txt = env ? (ZZJSONText(ZZRedactJSON(env, 0), YES) ?: text) : [NSString stringWithFormat:@"HTTP %ld (非 JSON)\n%@", (long)http, text.length > 20000 ? [text substringToIndex:20000] : text];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [txt writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
        _miFirstResp = [NSString stringWithFormat:@"infoId=%@ HTTP=%ld 长度=%lu 顶层键=%@ → moreinfo_resp_%@.json", iid, (long)http, (unsigned long)text.length,
                        [env isKindOfClass:[NSDictionary class]] ? [[[(NSDictionary *)env allKeys] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","] : @"-", iid];
    }
    NSDictionary *e = [env isKindOfClass:[NSDictionary class]] ? env : nil;
    id code = e[@"respCode"] ?: e[@"code"];
    NSString *msg = ZZS(e[@"errMsg"]) ?: ZZS(e[@"errorMsg"]) ?: ZZS(e[@"msg"]) ?: ZZS(e[@"message"]);
    BOOL codeBad = code && [code respondsToSelector:@selector(integerValue)] && [code integerValue] != 0 && [code integerValue] != 200;
    BOOL gotData = found[@"ios"] || found[@"chengse"];
    NSString *risk = errCode ? nil : ZZRiskReason(http, text.length, env, text, codeBad, msg, gotData, errCode);
    if (!risk && !errCode && redirected && !gotData) risk = @"被重定向离开 moreInfo";
    if (risk) { [self riskHit:risk infoId:iid http:http code:code msg:msg]; return; }

    BOOL fail = errS != nil || !env || codeBad || (http && (http < 200 || http >= 300));
    if (fail) {
        _miFail++; _runFail++; _miFailStreak++; _okStreak = 0;
        _failCount[iid] = @([_failCount[iid] integerValue] + 1);
        if (_miFailNotes.count < 6) [_miFailNotes addObject:[NSString stringWithFormat:@"infoId=%@ HTTP=%ld code=%@ %@%@", iid, (long)http, code ?: @"-", msg ?: @"", errS ? [@" err=" stringByAppendingString:errS] : @""]];
        [self event:[NSString stringWithFormat:@"补全失败 infoId=%@ HTTP=%ld code=%@ %@ %@", iid, (long)http, code ?: @"-", msg ?: @"", errS ?: @""]];
        NSInteger nc = MAX(1, _conc / 2);
        if (nc != _conc) { [self backoffLog:[NSString stringWithFormat:@"失败降速 %ld→%ld (HTTP=%ld %@)", (long)_conc, (long)nc, (long)http, errS ?: (msg ?: @"")]]; _conc = nc; }
        if (_miFailStreak >= kZZFailStreakStop) {
            [self stopEnrich:_miTplStale ? @"连续失败：模板可能已过期，请打开任一详情页刷新" : @"连续失败，已停止"];
            return;
        }
        [self refreshStatus];
        [self pump];
        return;
    }
    _miOK++; _runOK++; _miFailStreak = 0; _sessionDone++; _okCount++; _okStreak++;
    if (found[@"ios"]) { _miWithIOS++; _runIOS++; _foundCount++; if (_miIOSHow.count < 4 && found[@"iosHow"]) [_miIOSHow addObject:[NSString stringWithFormat:@"%@ via %@ %@", found[@"ios"], found[@"iosHow"], found[@"iosPath"] ?: @""]]; }
    if (found[@"chengse"]) { _miWithGrade++; _runGrade++; if (!_miGradePath && found[@"gradePath"]) _miGradePath = [NSString stringWithFormat:@"%@ = %@", found[@"gradePath"], found[@"chengse"]]; }
    if (found[@"grade"]) _miWithLetter++;
    if (!_miCondKeys && found[@"condKeys"]) _miCondKeys = found[@"condKeys"];
    if (found[@"gradeHow"]) [_gradeHowCS addObject:found[@"gradeHow"]];
    if (found[@"chengse"]) [_gradeValCS addObject:found[@"chengse"]];
    if (found[@"condTable"]) [_condNamesCS addObject:found[@"condTable"]];
    if (found[@"grade"]) [_letterCS addObject:[NSString stringWithFormat:@"%@(%@)", found[@"grade"], found[@"letterKey"] ?: @"?"]];
    if (!_condFlagsSample && found[@"condFlags"]) _condFlagsSample = found[@"condFlags"];
    if (found[@"ios"] && !_miTpl[@"iosPath"] && found[@"iosPath"]) { NSMutableDictionary *m = [_miTpl mutableCopy]; m[@"iosPath"] = found[@"iosPath"]; _miTpl = m; }
    [self record:found infoId:iid src:@"补全"];
    ZZItem *it = [[ZZStore shared] itemForId:iid];
    if (found[@"ios"] && it.iosVer.length) _enrichRowFills++;
    // adaptive ramp
    if (_okStreak >= kZZRampEvery && _conc < _ceil) {
        NSInteger step = _sessRiskLevel > 0 ? 1 : 2;
        NSInteger nc = MIN(_ceil, _conc + step);
        [self backoffLog:[NSString stringWithFormat:@"提速 %ld→%ld (连续成功 %ld)", (long)_conc, (long)nc, (long)_okStreak]];
        _conc = nc; _okStreak = 0;
        if (_conc > _runPeak) _runPeak = _conc;
        if (_conc > _miPeak) _miPeak = _conc;
    }
    [self refreshStatus];
    [self pump];
}

- (void)riskHit:(NSString *)why infoId:(NSString *)iid http:(NSInteger)http code:(id)code msg:(NSString *)msg {
    // one hit per episode: responses already in flight that also come back risky don't count again
    if (_riskPaused || [NSDate timeIntervalSinceReferenceDate] < _riskGraceUntil) {
        _riskEcho++;
        [self refreshStatus];
        return;
    }
    _miRisk++; _runRisk++;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (_sessRiskLevel > 0 && now - _lastRiskAt > 600) _sessRiskLevel = 0;
    _sessRiskLevel++; _lastRiskAt = now;
    NSInteger atConc = _conc;
    _sessCeil = MAX(2, atConc / 2);
    _ceil = MIN(_ceil, _sessCeil);
    _conc = 1; _okStreak = 0;
    [self event:[NSString stringWithFormat:@"风控 #%ld infoId=%@ %@ HTTP=%ld code=%@ %@", (long)_runRisk, iid, why, (long)http, code ?: @"-", msg ?: @""]];
    if (_runRisk >= kZZRiskStopAfter) {
        [self backoffLog:[NSString stringWithFormat:@"风控 #%ld (%@) 并发 %ld → 停止补全", (long)_runRisk, why, (long)atConc]];
        [self stopEnrich:@"多次触发风控，已停止补全，请稍后再试"];
        dispatch_async(dispatch_get_main_queue(), ^{ [[ZZPanel shared] toast:@"多次触发风控，已停止补全，请稍后再试" success:NO]; });
        return;
    }
    NSInteger cool = MIN(240, 30 * (1 << MIN(3, (int)_sessRiskLevel - 1)));   // 30 → 60 → 120 → 240 s
    _riskPaused = YES;
    _resumeAt = [NSDate dateWithTimeIntervalSinceNow:cool];
    _pauseStart = now;
    [self backoffLog:[NSString stringWithFormat:@"风控 #%ld (%@) 并发 %ld→1，暂停 %lds，之后上限 %ld", (long)_runRisk, why, (long)atConc, (long)cool, (long)_ceil]];
    [[ZZPanel shared] toast:[NSString stringWithFormat:@"已触发风控，已降速暂停 %lds", (long)cool] success:NO];
    [_cooldownTimer invalidate];
    __weak ZZDetail *ws = self;
    NSUInteger tok = _token;
    _cooldownTimer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        ZZDetail *s = ws;
        if (!s || !s->_enriching || tok != s->_token) { [t invalidate]; return; }
        if ([s->_resumeAt timeIntervalSinceNow] <= 0) { [t invalidate]; s->_cooldownTimer = nil; [s riskResume]; }
        else [s refreshStatus];
    }];
    [[NSRunLoop mainRunLoop] addTimer:_cooldownTimer forMode:NSRunLoopCommonModes];   // keeps ticking while the user scrolls
    [self refreshStatus];
}

- (void)riskResume {
    if (!_enriching || !_riskPaused) return;
    _riskPaused = NO;
    _pausedTotal += [NSDate timeIntervalSinceReferenceDate] - _pauseStart;
    _riskGraceUntil = [NSDate timeIntervalSinceReferenceDate] + 3;   // late echoes of the old burst are not a new hit
    _conc = 1; _okStreak = 0; _miFailStreak = 0; _prioAt = 0;
    [self backoffLog:[NSString stringWithFormat:@"冷却结束，以并发 1 恢复（上限 %ld，每 %ld 次连续成功 +1）", (long)_ceil, (long)kZZRampEvery]];
    [self refreshStatus];
    [self pump];
}

- (NSString *)moreInfoDiag {
    NSMutableString *s = [NSMutableString stringWithString:@"\n[moreInfo 补全]\n"];
    NSDictionary *t = _miTpl;
    if (!t) [s appendString:@"moreinfo-template: 未学习（打开任一商品详情页一次）\n"];
    else {
        NSURLComponents *c = [NSURLComponents componentsWithString:t[@"url"]];
        NSMutableArray *pk = [NSMutableArray array];
        for (NSURLQueryItem *q in c.queryItems) [pk addObject:ZZSensitiveKey(q.name) ? [NSString stringWithFormat:@"%@(len %lu)", q.name, (unsigned long)q.value.length] : q.name];
        NSMutableArray *hk = [NSMutableArray array];
        NSDictionary *h = t[@"headers"];
        for (NSString *k in h) [hk addObject:[NSString stringWithFormat:@"%@(len %lu)", k, (unsigned long)[ZZS(h[k]) length]]];
        NSMutableArray *ckn = [NSMutableArray array];
        for (NSDictionary *cd in t[@"cookies"]) [ckn addObject:[NSString stringWithFormat:@"%@(len %lu)", cd[@"n"], (unsigned long)[cd[@"v"] length]]];
        [s appendFormat:@"moreinfo-template: 已学习=是 来源=%@ 本次学习=%ld 方式=%@ method=%@ host=%@ path=%@ HTTP=%@ body=%@(len %lu)\n",
            _miTplStale ? @"上次启动(磁盘)" : @"本次会话", (long)_miLearnCount, t[@"kind"], t[@"method"], c.host ?: @"-", c.path ?: @"-", t[@"status"], t[@"bodyType"], (unsigned long)[t[@"body"] length]];
        [s appendFormat:@"   param keys(%lu): %@\n", (unsigned long)pk.count, [pk componentsJoinedByString:@", "]];
        [s appendFormat:@"   header keys(%lu): %@\n", (unsigned long)hk.count, hk.count ? [hk componentsJoinedByString:@", "] : @"(无显式头)"];
        [s appendFormat:@"   cookies(%lu, 值仅长度): %@ · document.cookie len %lu · UA len %lu · tplInfoId=%@ metric=%@\n", (unsigned long)ckn.count, [ckn componentsJoinedByString:@", "],
            (unsigned long)[t[@"docCookie"] length], (unsigned long)[t[@"ua"] length], [t[@"tplInfoId"] length] ? @"有" : @"无", [t[@"tplMetric"] length] ? @"有" : @"无"];
        [s appendFormat:@"moreinfo-iospath: %@ （样本 iOS=%@）\n", t[@"iosPath"] ?: @"(未找到)", [t[@"tplIos"] length] ? t[@"tplIos"] : @"-"];
        [s appendFormat:@"moreinfo-gradepath: %@ （样本 成色=%@）\n", t[@"gradePath"] ?: @"(未找到)", [t[@"tplGrade"] length] ? t[@"tplGrade"] : @"-"];
    }
    [s appendFormat:@"补全 replay: 发送=%ld 成功=%ld 含iOS=%ld 含成色=%ld 失败=%ld 风控=%ld 连续失败=%ld 写入行=%ld 进度=%@\n",
        (long)_miSent, (long)_miOK, (long)_miWithIOS, (long)_miWithGrade, (long)_miFail, (long)_miRisk, (long)_miFailStreak, (long)_enrichRowFills, [self progress]];
    // 0.0-6 pool stats
    NSTimeInterval el = _enriching ? [NSDate timeIntervalSinceReferenceDate] - _runStart : 0;
    NSInteger remain = 0;
    for (ZZItem *it in [ZZStore shared].items) if (ZZNeedsEnrich(it, [[ZZStore shared] detailFor:it.infoId])) remain++;
    double rate = (_enriching && el - _pausedTotal > 1 && _runOK > 0) ? _runOK / (el - _pausedTotal) : 0;
    [s appendFormat:@"补全并发池: 起步=%ld 硬上限=%ld 每%ld次连续成功+2(风控后+1) 当前并发=%ld 上限=%ld 在途=%lu 本次峰值=%ld 历史峰值=%ld 暂停=%@ 会话风控级=%ld 回声风控=%ld\n",
        (long)kZZConcStart, (long)kZZConcHardCap, (long)kZZRampEvery, (long)_conc, (long)_ceil, (unsigned long)_inflight.count, (long)_runPeak, (long)_miPeak,
        _riskPaused ? [NSString stringWithFormat:@"风控冷却(剩 %.0fs)", MAX(0.0, [_resumeAt timeIntervalSinceNow])] : (_userPaused ? @"用户" : @"否"), (long)_sessRiskLevel, (long)_riskEcho];
    if (_enriching) [s appendFormat:@"   本次运行: 并发峰值=%ld 发送=%ld 成功=%ld 含iOS=%ld 含成色=%ld 失败=%ld 风控=%ld 平均耗时=%.0fms 已用=%.0fs(暂停 %.0fs) 速率=%.1f条/s 剩余=%ld 预计还需≈%@\n",
        (long)_runPeak, (long)_runSent, (long)_runOK, (long)_runIOS, (long)_runGrade, (long)_runFail, (long)_runRisk, _latN ? _latSum / _latN * 1000.0 : 0.0, el, _pausedTotal, rate, (long)remain,
        rate > 0 ? [NSString stringWithFormat:@"%.0fs", remain / rate] : @"-"];
    if (_lastRun) [s appendFormat:@"   上次运行: %@\n", _lastRun];
    [s appendFormat:@"   功能等级(字母)命中=%ld · conditionIntro.data[0] 键: %@\n", (long)_miWithLetter, _miCondKeys ?: @"(未见)"];
    [s appendFormat:@"   降速/风控日志:\n   %@\n", _backoffLog.count ? [_backoffLog componentsJoinedByString:@"\n   "] : @"(无)"];
    if (_miIOSHow.count) [s appendFormat:@"   iOS 解析样本: %@\n", [_miIOSHow componentsJoinedByString:@" ｜ "]];
    if (_miGradePath) [s appendFormat:@"   成色 路径: %@\n", _miGradePath];
    if (_miFailNotes.count) [s appendFormat:@"   失败样本:\n   %@\n", [_miFailNotes componentsJoinedByString:@"\n   "]];
    [s appendFormat:@"   首个原生响应: %@\n", _miFirstResp ?: @"(无)"];
    return s;
}

#pragma mark diag

- (NSString *)diagSection {
    NSMutableString *s = [NSMutableString string];
    [s appendString:@"[详情 / iOS]\n"];
    [s appendFormat:@"getgoodsdetaildata 响应=%ld（含 iOS %ld）· JS 注入=%ld（含系统版本 %ld）· DOM 抓取=%ld（含系统版本 %ld）\n",
        (long)_nativeDetailResp, (long)_nativeWithIOS, (long)_jsCalls, (long)_jsHits, (long)_domScrapes, (long)_domHits];
    [s appendFormat:@"见过的 detail 接口: %@\n", _detailAPIs.count ? [[_detailAPIs allObjects] componentsJoinedByString:@", "] : @"(无)"];
    [s appendFormat:@"补全: 开关=%@ 运行=%@ 状态=%@ 进度=%@ 本次成功=%ld 含iOS=%ld 累计ok=%ld\n",
        _enrichOn ? @"开" : @"关", _enriching ? (self.enrichPaused ? @"暂停中" : @"是") : @"否", _enrichStatus ?: @"-", [self progress], (long)_sessionDone, (long)_foundCount, (long)_okCount];
    [s appendFormat:@"转储(%lu):\n%@\n", (unsigned long)_dumpPaths.count, _dumpPaths.count ? [_dumpPaths componentsJoinedByString:@"\n"] : @"(无)"];
    [s appendFormat:@"系统版本/激活/电池更换 出现位置:\n%@\n", _keyPaths.count ? [_keyPaths componentsJoinedByString:@"\n"] : @"(无)"];
    [s appendFormat:@"DOM 解析结果（值在标签上一行）:\n%@\n", _domParse.count ? [_domParse componentsJoinedByString:@"\n"] : @"(无)"];
    [s appendString:[self moreInfoDiag]];
    [s appendString:[self gradeDiag]];
    [s appendString:@"\n[H5 接口发现]\n"];
    [s appendFormat:@"H5 消息=%ld（含系统版本 %ld，已转储 %ld）· 发现接口 %lu 个\n", (long)_h5Msgs, (long)_h5WithSV, (long)_h5Dumped, (unsigned long)_h5SeenEndpoints.count];
    [s appendFormat:@"接口清单（★=响应含系统版本，@=版本的 JSON 路径）:\n%@\n", _h5EndpointList.count ? [_h5EndpointList componentsJoinedByString:@"\n"] : @"(无——打开商品详情页触发)"];
    [s appendString:@"（完整记录见 ZZGlow/h5_endpoints.log，含系统版本的响应体见 h5_detail_<infoId>.json）\n"];
    [s appendFormat:@"详情事件:\n%@\n", _events.count ? [_events componentsJoinedByString:@"\n"] : @"(无)"];
    return s;
}
@end
