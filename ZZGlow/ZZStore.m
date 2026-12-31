// ZZGlow store: capture, label parsing, filters, persistence, crawler, diagnostics
#import "ZZShared.h"
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const ZZStoreChangedNote = @"ZZGlowStoreChanged";

#pragma mark - helpers

static NSString *ZZStr(id v) {
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v length] ? v : nil;
    if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    return nil;
}

NSComparisonResult ZZCompareVersion(NSString *a, NSString *b) {
    NSArray *pa = [a componentsSeparatedByString:@"."], *pb = [b componentsSeparatedByString:@"."];
    NSUInteger n = MAX(pa.count, pb.count);
    for (NSUInteger i = 0; i < n; i++) {
        NSInteger x = i < pa.count ? [pa[i] integerValue] : 0;
        NSInteger y = i < pb.count ? [pb[i] integerValue] : 0;
        if (x < y) return NSOrderedAscending;
        if (x > y) return NSOrderedDescending;
    }
    return NSOrderedSame;
}

NSString *ZZNorm(NSString *s) {
    if (!s.length) return @"";
    NSMutableString *m = [[s lowercaseString] mutableCopy];
    CFStringTransform((__bridge CFMutableStringRef)m, NULL, kCFStringTransformFullwidthHalfwidth, false);
    NSArray *parts = [m componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [parts componentsJoinedByString:@""];
}

static void ZZCollectStrings(id obj, NSMutableArray *out, int depth) {
    if (!obj || depth > 8 || out.count > 400) return;
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *s = obj;
        if (s.length == 0 || s.length > 200) return;
        if ([s hasPrefix:@"http"] || [s hasPrefix:@"zhuanzhuan:"] || [s hasPrefix:@"//"]) return;
        [out addObject:s];
    } else if ([obj isKindOfClass:[NSDictionary class]]) {
        for (id k in (NSDictionary *)obj) ZZCollectStrings(((NSDictionary *)obj)[k], out, depth + 1);
    } else if ([obj isKindOfClass:[NSArray class]]) {
        for (id v in (NSArray *)obj) ZZCollectStrings(v, out, depth + 1);
    }
}

static NSString *ZZFirstMatch(NSString *pattern, NSString *text, NSInteger group) {
    if (!text.length) return nil;
    static NSMutableDictionary *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSRegularExpression *re;
    @synchronized (cache) { re = cache[pattern]; }
    if (!re) {
        re = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
        if (!re) return nil;
        @synchronized (cache) { cache[pattern] = re; }
    }
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!m || (NSInteger)m.numberOfRanges <= group) return nil;
    NSRange r = [m rangeAtIndex:group];
    return r.location == NSNotFound ? nil : [text substringWithRange:r];
}

static NSString *ZZURLEnc(NSString *s) {
    NSMutableCharacterSet *cs = [[NSCharacterSet URLQueryAllowedCharacterSet] mutableCopy];
    [cs removeCharactersInString:@"&=+?#"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:cs] ?: @"";
}

static BOOL ZZValidIOS(NSString *v) {
    NSInteger maj = [v integerValue];
    return v.length && maj >= 9 && maj <= 40;
}

// detail text → fields (used for JSON-as-text, JS payloads, DOM innerText)
NSDictionary *ZZExtractDetailFromText(NSString *t) {
    if (!t.length) return @{};
    NSMutableDictionary *r = [NSMutableDictionary dictionary];
    NSString *ios = ZZFirstMatch(@"系统版本[^0-9]{0,40}?(\\d{1,2}(?:\\.\\d{1,2}){0,2})(?![\\d.]*[GgTt%])", t, 1);
    if (!ios) ios = ZZFirstMatch(@"系统版本[^0-9]{0,40}?(\\d{1,2}(?:\\.\\d{1,2}){1,2})", t, 1);
    if (ZZValidIOS(ios)) r[@"ios"] = ios;
    NSString *y = ZZFirstMatch(@"激活时间[^0-9]{0,40}?(\\d{4})\\s*[-/.年]\\s*(\\d{1,2})", t, 1);
    NSString *mo = ZZFirstMatch(@"激活时间[^0-9]{0,40}?(\\d{4})\\s*[-/.年]\\s*(\\d{1,2})", t, 2);
    if (y && mo) r[@"activation"] = [NSString stringWithFormat:@"%@/%02ld", y, (long)[mo integerValue]];
    NSString *br = ZZFirstMatch(@"电池更换(?:情况)?[^\\u4e00-\\u9fa5]{0,40}?([\\u4e00-\\u9fa5]{2,10})", t, 1);
    if (br) r[@"batteryReplace"] = br;
    NSString *bh = ZZFirstMatch(@"电池(?:健康度?|效率|容量)[^0-9]{0,20}?(\\d{2,3})\\s*%", t, 1);
    if (bh && [bh integerValue] >= 50 && [bh integerValue] <= 100) r[@"battery"] = bh;
    return r;
}

#pragma mark - ZZItem

@implementation ZZItem
- (BOOL)guohang { return [self.region isEqualToString:@"国行"]; }
- (NSString *)textLine {
    NSMutableArray *p = [NSMutableArray array];
    [p addObject:self.title ?: @"(无标题)"];
    if (self.price) [p addObject:self.price];
    [p addObject:self.iosVer ? [@"iOS " stringByAppendingString:self.iosVer] : @"iOS ?"];
    if (self.batteryText) [p addObject:self.batteryText];
    if (self.charge >= 0) [p addObject:[NSString stringWithFormat:@"充%ld次", (long)self.charge]];
    if (self.capacity) [p addObject:self.capacity];
    if (self.color) [p addObject:self.color];
    if (self.region) [p addObject:self.region];
    if (self.chengse && self.grade) [p addObject:[NSString stringWithFormat:@"%@ %@", self.chengse, self.grade]];   // 0.0-8 "99新 A"
    else if (self.chengse) [p addObject:self.chengse];
    else if (self.grade) [p addObject:[@"等级" stringByAppendingString:self.grade]];
    if (self.batteryReplace) [p addObject:self.batteryReplace];
    if (self.activation) [p addObject:[self.activation stringByAppendingString:@"激活"]];
    [p addObject:self.webLink ?: @""];
    return [p componentsJoinedByString:@" ｜ "];
}
@end

static NSString *ZZNormModel(NSString *title) {
    NSString *num = ZZFirstMatch(@"iPhone\\s*(\\d{1,2}|SE\\s*\\d?|X[SR]?)", title, 1);
    if (num) {
        NSString *suf = ZZFirstMatch(@"iPhone\\s*(?:\\d{1,2}|SE\\s*\\d?|X[SR]?)\\s*(Pro\\s*Max|Pro|Plus|mini|Max|Air|e)(?![a-z])", title, 1);
        NSString *n = [[num stringByReplacingOccurrencesOfString:@" " withString:@""] uppercaseString];
        NSString *m = [@"iPhone " stringByAppendingString:n];
        if (suf.length) {
            NSString *l = [[suf lowercaseString] stringByReplacingOccurrencesOfString:@" " withString:@""];
            NSDictionary *map = @{@"promax": @"Pro Max", @"pro": @"Pro", @"plus": @"Plus", @"mini": @"mini", @"max": @"Max", @"air": @"Air", @"e": @"e"};
            NSString *s = map[l];
            if ([s isEqualToString:@"e"]) m = [m stringByAppendingString:s];
            else if (s) m = [m stringByAppendingFormat:@" %@", s];
        }
        return m;
    }
    if (ZZFirstMatch(@"(iPad)", title, 1)) {
        NSString *t = ZZFirstMatch(@"iPad\\s*(Pro|Air|mini)", title, 1);
        if (!t) return @"iPad";
        NSString *l = [t lowercaseString];
        return [l isEqualToString:@"mini"] ? @"iPad mini" : [@"iPad " stringByAppendingString:[[l substringToIndex:1].uppercaseString stringByAppendingString:[l substringFromIndex:1]]];
    }
    NSArray *tok = [[title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray *keep = [NSMutableArray array];
    for (NSString *t in tok) { if (t.length) [keep addObject:t]; if (keep.count == 2) break; }
    NSString *s = [keep componentsJoinedByString:@" "];
    return s.length > 16 ? [s substringToIndex:16] : (s.length ? s : nil);
}

// derived model equal, or normalized title contains model at a boundary
BOOL ZZModelMatch(ZZItem *it, NSString *model) {
    NSString *m = ZZNorm(model);
    if (!m.length) return YES;
    if ([ZZNorm(it.model) isEqualToString:m]) return YES;
    NSString *t = ZZNorm(it.title);
    NSRange r = [t rangeOfString:m];
    while (r.location != NSNotFound) {
        NSUInteger e = NSMaxRange(r);
        if (e >= t.length) return YES;
        unichar nx = [t characterAtIndex:e], last = [m characterAtIndex:m.length - 1];
        BOOL nxLetter = (nx >= 'a' && nx <= 'z'), nxDigit = (nx >= '0' && nx <= '9');
        BOOL lastDigit = (last >= '0' && last <= '9');
        if (!nxLetter && !(lastDigit && nxDigit)) return YES;
        r = [t rangeOfString:m options:0 range:NSMakeRange(r.location + 1, t.length - r.location - 1)];
    }
    return NO;
}

// 0.0-4 (Task 5): find any field that might carry the 成色 grade (99新A / 95新B …). Reports path = value for
// keys named like quality/level/grade/成色/cond/score, and any short string value shaped like a grade (NN新[A-E]).
static void ZZGradeScan(id obj, NSString *path, NSMutableArray *hits, int depth) {
    if (!obj || depth > 10 || hits.count > 40) return;
    NSArray *keyNeedles = @[@"quality", @"level", @"grade", @"成色", @"cond", @"score", @"degree", @"rank"];
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d = obj;
        for (id k in d) {
            id v = d[k];
            NSString *p = [NSString stringWithFormat:@"%@.%@", path, k];
            NSString *lk = [k isKindOfClass:[NSString class]] ? [(NSString *)k lowercaseString] : @"";
            BOOL keyHit = NO;
            for (NSString *n in keyNeedles) if ([lk rangeOfString:n].location != NSNotFound) { keyHit = YES; break; }
            NSString *sv = ZZStr(v);
            BOOL valHit = sv.length && sv.length < 24 && (ZZFirstMatch(@"[5-9]\\d\\s*新\\s*[A-Ea-e]?", sv, 0) != nil || ZZFirstMatch(@"^[A-E]级?$", sv, 0) != nil);
            if ((keyHit || valHit) && hits.count < 40 && (sv.length || [v isKindOfClass:[NSNumber class]]))
                [hits addObject:[NSString stringWithFormat:@"%@ = %@%@", p, sv ?: [v description], keyHit ? @"  [键名]" : @"  [值像成色]"]];
            if (![v isKindOfClass:[NSString class]] && ![v isKindOfClass:[NSNumber class]]) ZZGradeScan(v, p, hits, depth + 1);
        }
    } else if ([obj isKindOfClass:[NSArray class]]) {
        NSArray *a = obj;
        for (NSUInteger i = 0; i < a.count && i < 60; i++) ZZGradeScan(a[i], [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i], hits, depth + 1);
    }
}

static NSArray<NSString *> *ZZLabelTexts(NSDictionary *lp, NSString *key) {
    id arr = [lp isKindOfClass:[NSDictionary class]] ? lp[key] : nil;
    if (![arr isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (id x in (NSArray *)arr) {
        if (![x isKindOfClass:[NSDictionary class]]) continue;
        NSString *t = ZZStr(x[@"labelText"]) ?: ZZStr(x[@"text"]) ?: ZZStr(x[@"content"]);
        if (t) [out addObject:[t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]];
    }
    return out;
}

static NSString *ZZPriceFromFen(double fen) {
    double y = fen / 100.0;
    long long whole = (long long)llround(fen);
    if (whole % 100 == 0) return [NSString stringWithFormat:@"¥%lld", whole / 100];
    return [NSString stringWithFormat:@"¥%.2f", y];
}

static NSString *ZZChengseIn(NSString *s) {
    if ([s rangeOfString:@"电池"].location != NSNotFound) return nil;
    NSString *a = ZZFirstMatch(@"(\\d{2,3})%\\s*[-~～至]\\s*\\d{2,3}%\\s*(?:新|成色)?", s, 0);
    if (a && ([s rangeOfString:@"新"].location != NSNotFound || [s rangeOfString:@"成色"].location != NSNotFound)) return [a stringByReplacingOccurrencesOfString:@" " withString:@""];
    NSString *b = ZZFirstMatch(@"(?<!\\d)([5-9]\\d(?:\\.\\d)?)\\s*新", s, 0);
    if (b) return [b stringByReplacingOccurrencesOfString:@" " withString:@""];
    if ([s rangeOfString:@"全新"].location != NSNotFound && [s rangeOfString:@"非全新"].location == NSNotFound) return @"全新";
    if ([s rangeOfString:@"准新"].location != NSNotFound) return @"准新";
    return nil;
}

static ZZItem *ZZParseItem(NSDictionary *d) {
    ZZItem *it = [ZZItem new];
    it.raw = d;
    it.infoId = ZZStr(d[@"infoId"]);
    it.title = ZZStr(d[@"title"]) ?: @"";
    it.jumpUrl = ZZStr(d[@"jumpUrl"]);
    it.metric = ZZStr(d[@"metric"]);
    it.charge = -1; it.batteryLow = -1; it.priceYuan = -1;

    // price: priceInfo.value is fen ("718800" → ¥7188)
    id pi = d[@"priceInfo"];
    NSString *pv = [pi isKindOfClass:[NSDictionary class]] ? ZZStr(pi[@"value"]) : nil;
    NSString *pf = ZZStr(d[@"price_f"]);
    NSCharacterSet *nonNum = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789."] invertedSet];
    if (pv.length && [pv rangeOfCharacterFromSet:nonNum].location == NSNotFound) {
        it.priceYuan = [pv doubleValue] / 100.0; it.price = ZZPriceFromFen([pv doubleValue]);
    } else if (pf.length && [pf rangeOfCharacterFromSet:nonNum].location == NSNotFound) {
        it.priceYuan = [pf doubleValue] / 100.0; it.price = ZZPriceFromFen([pf doubleValue]);
    } else {
        NSString *p = ZZStr(d[@"price"]) ?: ([pi isKindOfClass:[NSDictionary class]] ? (ZZStr(pi[@"priceText"]) ?: ZZStr(pi[@"text"])) : nil);
        if (p) {
            it.priceYuan = [p doubleValue];
            it.price = ([p hasPrefix:@"¥"] || [p hasPrefix:@"￥"]) ? p : [@"¥" stringByAppendingString:p];
        }
    }

    NSMutableString *web = [NSMutableString stringWithFormat:@"https://m.zhuanzhuan.com/u/streamline_detail/new-goods-detail?infoId=%@", it.infoId ?: @""];
    if (it.metric) [web appendFormat:@"&metric=%@", ZZURLEnc(it.metric)];
    it.webLink = [it.jumpUrl hasPrefix:@"http"] ? it.jumpUrl : web;

    // exact label arrays (device-confirmed in 0.0-1 diag)
    NSDictionary *lp = [d[@"labelPosition"] isKindOfClass:[NSDictionary class]] ? d[@"labelPosition"] : nil;
    NSArray *fn = ZZLabelTexts(lp, @"functionLabelsInfo");
    NSArray *sv = ZZLabelTexts(lp, @"serviceLabelsInfo");
    NSArray *ap = ZZLabelTexts(lp, @"appearanceLabelsInfo");
    NSMutableArray *allLabels = [NSMutableArray array];
    if (lp) for (NSString *k in lp) [allLabels addObjectsFromArray:ZZLabelTexts(lp, k)];

    for (NSString *s in fn) {
        NSString *cap = ZZFirstMatch(@"^(\\d{2,4})\\s*(G|GB|T|TB)$", s, 0);
        if (cap && !it.capacity) {
            NSString *n = ZZFirstMatch(@"^(\\d{2,4})", cap, 1);
            BOOL tb = [[cap uppercaseString] rangeOfString:@"T"].location != NSNotFound;
            it.capacity = [n stringByAppendingString:tb ? @"T" : @"G"];
        }
        if (!it.screen && [s rangeOfString:@"英寸"].location != NSNotFound) it.screen = s;
    }
    for (NSString *s in sv) {
        NSString *c = ZZFirstMatch(@"充电\\s*(\\d{1,4})\\s*次", s, 1);
        if (c && it.charge < 0) it.charge = [c integerValue];
        NSString *ay = ZZFirstMatch(@"(\\d{4})\\s*[/\\-.年]\\s*(\\d{1,2})\\s*月?\\s*激活", s, 1);
        NSString *am = ZZFirstMatch(@"(\\d{4})\\s*[/\\-.年]\\s*(\\d{1,2})\\s*月?\\s*激活", s, 2);
        if (ay && am && !it.activation) it.activation = [NSString stringWithFormat:@"%@/%02ld", ay, (long)[am integerValue]];
    }
    NSMutableArray *apDesc = [NSMutableArray array];
    for (NSString *s in ap) {
        BOOL used = NO;
        if ([s rangeOfString:@"电池"].location != NSNotFound) {
            NSString *low = ZZFirstMatch(@"(\\d{2,3})\\s*%", s, 1);
            if (low && it.batteryLow < 0 && [s rangeOfString:@"更换"].location == NSNotFound) { it.batteryLow = [low integerValue]; it.batteryText = s; used = YES; }
            if ([s rangeOfString:@"更换"].location != NSNotFound && !it.batteryReplace) { it.batteryReplace = s; used = YES; }
        }
        if (!used && !ZZChengseIn(s)) [apDesc addObject:s];
    }
    if (apDesc.count) it.appearance = [apDesc componentsJoinedByString:@" "];

    // 成色 / 功能 / region / iOS from any label array
    for (NSString *s in allLabels) {
        if (!it.chengse) it.chengse = ZZChengseIn(s);
        if (!it.grade) {
            NSString *g = ZZFirstMatch(@"功能\\s*[:：]?\\s*([A-ES][+＋]?)(?![a-z])", s, 1);
            if (g) it.grade = [[g uppercaseString] stringByReplacingOccurrencesOfString:@"＋" withString:@"+"];
        }
        if (!it.iosVer) {
            NSString *v = ZZFirstMatch(@"(?:iPadOS|iOS|系统版本)\\s*[:：]?\\s*(\\d{1,2}(?:\\.\\d{1,2}){0,2})", s, 1);
            if (ZZValidIOS(v)) { it.iosVer = v; it.iosSrc = @"列表"; }
        }
    }

    // regex fallback over every string leaf
    NSMutableArray *strs = [NSMutableArray array];
    ZZCollectStrings(d, strs, 0);
    NSString *blob = [strs componentsJoinedByString:@" ｜ "];
    NSString *tb = [NSString stringWithFormat:@"%@ ｜ %@", it.title, blob];
    if (!it.iosVer) {
        NSString *v = ZZFirstMatch(@"(?:iPadOS|iOS|系统版本)\\s*[:：]?\\s*(\\d{1,2}(?:\\.\\d{1,2}){0,2})", tb, 1);
        if (ZZValidIOS(v)) { it.iosVer = v; it.iosSrc = @"列表"; }
    }
    if (!it.chengse) it.chengse = ZZChengseIn(it.title);
    if (!it.grade) {
        NSString *g = ZZFirstMatch(@"功能\\s*[:：]?\\s*([A-ES][+＋]?)(?![a-z])", tb, 1);
        if (g) it.grade = [[g uppercaseString] stringByReplacingOccurrencesOfString:@"＋" withString:@"+"];
    }
    if ([tb rangeOfString:@"非国行"].location != NSNotFound) it.region = @"非国行";
    else if ([tb rangeOfString:@"国行"].location != NSNotFound) it.region = @"国行";
    else {
        for (NSString *r in @[@"港版", @"美版", @"日版", @"韩版", @"欧版", @"澳版", @"海外版", @"其他版本"]) {
            if ([tb rangeOfString:r].location != NSNotFound) { it.region = r; break; }
        }
    }
    if (it.charge < 0) {
        NSString *c = ZZFirstMatch(@"充(?:电)?(?:次数)?\\s*[:：]?\\s*(\\d{1,4})\\s*次", tb, 1);
        if (!c) c = ZZFirstMatch(@"充电次数\\s*[:：]?\\s*(\\d{1,4})", tb, 1);
        if (c) it.charge = [c integerValue];
    }
    if (it.batteryLow < 0) {
        NSString *b = ZZFirstMatch(@"电池(?:健康度?|效率)?\\s*[:：]?\\s*(\\d{2,3})\\s*%[+]?", tb, 0);
        NSString *n = ZZFirstMatch(@"(\\d{2,3})", b, 1);
        if (b && n) { it.batteryLow = [n integerValue]; it.batteryText = [b stringByReplacingOccurrencesOfString:@" " withString:@""]; }
    }
    if (!it.capacity) {
        NSString *capG = ZZFirstMatch(@"(?<![\\d.])(16|32|64|128|256|512)\\s*(?:G|GB)(?![a-z])", it.title, 1)
                      ?: ZZFirstMatch(@"(?<![\\d.])(16|32|64|128|256|512)\\s*(?:G|GB)(?![a-z])", blob, 1);
        if (capG) it.capacity = [capG stringByAppendingString:@"G"];
        else {
            NSString *capT = ZZFirstMatch(@"(?<![\\d.])([12])\\s*(?:T|TB)(?![a-z])", tb, 1);
            if (capT) it.capacity = [capT stringByAppendingString:@"T"];
        }
    }

    static NSArray *colors;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        colors = @[@"沙漠色钛金属", @"原色钛金属", @"白色钛金属", @"黑色钛金属", @"蓝色钛金属", @"宇宙橙色", @"深墨蓝色", @"薰衣草紫色", @"鼠尾草绿色",
                   @"云白色", @"深空黑色", @"深空灰色", @"深空黑", @"深空灰", @"远峰蓝色", @"远峰蓝", @"暗紫色", @"午夜色", @"星光色", @"石墨色",
                   @"海蓝色", @"天蓝色", @"薄荷色", @"群青色", @"深青色", @"银色", @"金色", @"黑色", @"白色", @"蓝色", @"紫色", @"红色",
                   @"绿色", @"粉色", @"黄色", @"灰色", @"橙色"];
    });
    for (NSString *col in colors) {
        if ([it.title rangeOfString:col].location != NSNotFound || [blob rangeOfString:col].location != NSNotFound) { it.color = col; break; }
    }
    it.model = ZZNormModel(it.title);
    it.isTablet = ZZFirstMatch(@"(iPad|平板|MatePad|Pad(?![a-z])|Tab(?![a-z]))", it.title, 1) != nil;
    return it;
}

static void ZZApplyDetail(ZZItem *it, NSDictionary *det) {
    if (!det) return;
    NSString *ios = det[@"ios"];
    if (ios.length && ![it.iosSrc isEqualToString:@"列表"]) { it.iosVer = ios; it.iosSrc = @"详情"; }
    if (!it.activation && [det[@"activation"] length]) it.activation = det[@"activation"];
    if ([det[@"batteryReplace"] length]) it.batteryReplace = det[@"batteryReplace"];
    // 0.0-8: only grades parsed by the surfaceLevelId lookup (gv ≥ 8); 0.0-5…0.0-7 cached "99新" was the platform table head
    if ([det[@"gv"] integerValue] >= 8) {
        if ([det[@"chengse"] length]) it.chengse = det[@"chengse"];
        if ([det[@"grade"] length]) it.grade = det[@"grade"];
    }
    if (it.batteryLow < 0 && [det[@"battery"] integerValue] > 0) {
        it.batteryLow = [det[@"battery"] integerValue];
        it.batteryText = [NSString stringWithFormat:@"电池%@%%", det[@"battery"]];
    }
}

#pragma mark - ZZStore

@implementation ZZStore {
    NSMutableArray<ZZItem *> *_items;
    NSMutableDictionary<NSString *, ZZItem *> *_byId;
    NSMutableDictionary<NSString *, NSDictionary *> *_details;
    NSMutableArray<NSString *> *_diag;
    NSMutableArray<NSString *> *_crawl;
    NSMutableArray<NSString *> *_urls;
    NSMutableDictionary<NSString *, NSString *> *_once;
    NSDateFormatter *_fmt;
    BOOL _diagFlushPending, _cacheSavePending;
    dispatch_queue_t _io;
}

+ (instancetype)shared {
    static ZZStore *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [ZZStore new]; });
    return s;
}

+ (NSString *)dir {
    static NSString *d; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *doc = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
        d = [doc stringByAppendingPathComponent:@"ZZGlow"];
        [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    });
    return d;
}

- (instancetype)init {
    if ((self = [super init])) {
        _items = [NSMutableArray array]; _byId = [NSMutableDictionary dictionary]; _details = [NSMutableDictionary dictionary];
        _diag = [NSMutableArray array]; _crawl = [NSMutableArray array]; _urls = [NSMutableArray array]; _once = [NSMutableDictionary dictionary];
        _hookStatus = [NSMutableDictionary dictionary];
        _fmt = [NSDateFormatter new]; _fmt.dateFormat = @"MM-dd HH:mm:ss.SSS";
        _serverTotal = -1; _lastPagenum = -1;
        _io = dispatch_queue_create("zzglow.io", DISPATCH_QUEUE_SERIAL);
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        _diagOn = [ud boolForKey:@"zzg_diag"];
        NSDictionary *f = [ud dictionaryForKey:@"zzg_filters"];
        _filters = f ? [f mutableCopy] : [NSMutableDictionary dictionary];
        if (_filters[@"grades"]) { [_filters removeObjectForKey:@"grades"]; [ud setObject:[_filters copy] forKey:@"zzg_filters"]; }   // 0.0-3: 功能 filter removed
        if (_filters[@"guohang"]) { [_filters removeObjectForKey:@"guohang"]; [ud setObject:[_filters copy] forKey:@"zzg_filters"]; }  // 0.0-7: 仅国行 chip removed
        if (_filters[@"models"]) { [_filters removeObjectForKey:@"models"]; [ud setObject:[_filters copy] forKey:@"zzg_filters"]; }    // 0.0-8: 机型 chip removed (keyword is the model)
        [self loadDiag];
        // cache.json can hold ~800 raw items: parse after launch, off the constructor path
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self loadCache]; });
    }
    return self;
}

- (NSArray<ZZItem *> *)items { return [_items copy]; }
- (ZZItem *)itemForId:(NSString *)infoId { return infoId ? _byId[infoId] : nil; }
- (void)setDiagOn:(BOOL)on { _diagOn = on; [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"zzg_diag"]; }

#pragma mark persistence

- (NSString *)cachePath { return [[ZZStore dir] stringByAppendingPathComponent:@"cache.json"]; }
- (NSString *)diagPath { return [[ZZStore dir] stringByAppendingPathComponent:@"diag.log"]; }

- (void)loadCache {
    NSData *data = [NSData dataWithContentsOfFile:[self cachePath]];
    if (!data) return;
    NSDictionary *c = nil;
    @try { c = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil]; } @catch (__unused NSException *e) { c = nil; }
    if (![c isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *det = c[@"details"];
    if ([det isKindOfClass:[NSDictionary class]]) for (NSString *k in det) if ([det[k] isKindOfClass:[NSDictionary class]]) _details[k] = det[k];
    NSDictionary *st = c[@"store"];
    if (_keyword.length || _items.count) {   // a live search already arrived: keep it, only merge the iOS cache
        for (ZZItem *it in _items) ZZApplyDetail(it, _details[it.infoId]);
        st = nil;
    }
    if ([st isKindOfClass:[NSDictionary class]]) {
        _keyword = [ZZStr(st[@"keyword"]) copy];
        _pagesSeen = [st[@"pages"] integerValue];
        _lastPagenum = st[@"lastPagenum"] ? [st[@"lastPagenum"] integerValue] : -1;
        NSArray *raws = st[@"items"];
        if ([raws isKindOfClass:[NSArray class]]) {
            for (id d in raws) {
                if (![d isKindOfClass:[NSDictionary class]]) continue;
                ZZItem *it = nil;
                @try { it = ZZParseItem(d); } @catch (__unused NSException *e) { it = nil; }
                if (!it.infoId || _byId[it.infoId]) continue;
                ZZApplyDetail(it, _details[it.infoId]);
                _byId[it.infoId] = it; [_items addObject:it];
            }
        }
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
    [self crawlLog:[NSString stringWithFormat:@"已从缓存恢复 %lu 条（关键词「%@」），详情缓存 %lu 条", (unsigned long)_items.count, _keyword ?: @"-", (unsigned long)_details.count]];
}

- (void)saveCacheSoon {
    if (_cacheSavePending) return;
    _cacheSavePending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_cacheSavePending = NO;
        NSMutableArray *raws = [NSMutableArray arrayWithCapacity:self->_items.count];
        for (ZZItem *it in self->_items) if (it.raw) [raws addObject:it.raw];
        NSDictionary *c = @{@"version": ZZG_VERSION, @"savedAt": @([[NSDate date] timeIntervalSince1970]),
                            @"store": @{@"keyword": self->_keyword ?: @"", @"pages": @(self->_pagesSeen), @"lastPagenum": @(self->_lastPagenum), @"items": raws},
                            @"details": [self->_details copy]};
        NSString *path = [self cachePath];
        dispatch_async(self->_io, ^{
            @try {
                if (![NSJSONSerialization isValidJSONObject:c]) return;
                NSData *d = [NSJSONSerialization dataWithJSONObject:c options:0 error:nil];
                [d writeToFile:path atomically:YES];
            } @catch (__unused NSException *e) {}
        });
    });
}

- (void)loadDiag {
    NSString *s = [NSString stringWithContentsOfFile:[self diagPath] encoding:NSUTF8StringEncoding error:nil];
    if (!s.length) return;
    NSArray *lines = [s componentsSeparatedByString:@"\n"];
    for (NSString *l in lines) if (l.length) [_diag addObject:l];
    if (_diag.count > 600) [_diag removeObjectsInRange:NSMakeRange(0, _diag.count - 600)];
}

- (void)flushDiagSoon {
    if (_diagFlushPending) return;
    _diagFlushPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_diagFlushPending = NO;
        NSString *txt = [[self->_diag componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
        NSString *path = [self diagPath];
        dispatch_async(self->_io, ^{ [txt writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
    });
}

- (void)log:(NSString *)fmt, ... {
    if (!_diagOn) return;
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    [_diag addObject:[NSString stringWithFormat:@"%@ %@", [_fmt stringFromDate:[NSDate date]], s]];
    if (_diag.count > 600) [_diag removeObjectsInRange:NSMakeRange(0, _diag.count - 600)];
    [self flushDiagSoon];
}

- (void)crawlLog:(NSString *)line {
    [_crawl addObject:[NSString stringWithFormat:@"%@ %@", [_fmt stringFromDate:[NSDate date]], line]];
    if (_crawl.count > 150) [_crawl removeObjectsInRange:NSMakeRange(0, _crawl.count - 150)];
    [self log:@"crawl: %@", line];
}

- (void)oneShot:(NSString *)key text:(NSString *)text { if (!_once[key]) _once[key] = text ?: @"(nil)"; }

- (void)noteURL:(NSString *)url {
    if (!url.length) return;
    NSString *u = url;
    NSRange q = [u rangeOfString:@"?"];
    if (q.location != NSNotFound) u = [u substringToIndex:q.location];
    NSRange h = [u rangeOfString:@"://"];
    if (h.location != NSNotFound) {
        NSRange sl = [u rangeOfString:@"/" options:0 range:NSMakeRange(NSMaxRange(h), u.length - NSMaxRange(h))];
        if (sl.location != NSNotFound) u = [u substringFromIndex:sl.location];
    }
    [_urls removeObject:u];
    [_urls addObject:u];
    if (_urls.count > 60) [_urls removeObjectAtIndex:0];
}

- (void)clearAll {
    [_items removeAllObjects]; [_byId removeAllObjects];
    _serverTotal = -1; _pagesSeen = 0; _lastPagenum = -1;
    [[ZZCrawler shared] keywordChanged];   // 0.0-7: data gone → ▶ is a full crawl again, not 检查上新
    [self saveCacheSoon];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
}

- (void)clearCache {
    [_items removeAllObjects]; [_byId removeAllObjects]; [_details removeAllObjects];
    _serverTotal = -1; _pagesSeen = 0; _lastPagenum = -1; _keyword = nil;
    [[ZZCrawler shared] keywordChanged];
    NSString *p = [self cachePath];
    dispatch_async(_io, ^{ [[NSFileManager defaultManager] removeItemAtPath:p error:nil]; });
    [self crawlLog:@"已清除缓存"];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
}

- (void)clearDiag {
    [_diag removeAllObjects]; [_crawl removeAllObjects]; [_urls removeAllObjects];
    NSString *dir = [ZZStore dir];
    dispatch_async(_io, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *f in [fm contentsOfDirectoryAtPath:dir error:nil]) {
            if ([f hasPrefix:@"detail_"] || [f hasPrefix:@"h5_"] || [f hasPrefix:@"moreinfo_resp_"] || [f hasPrefix:@"grade_dump_"] || [f isEqualToString:@"diag.log"] || [f isEqualToString:@"diag_export.txt"])
                [fm removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil];
        }
    });
    [[ZZDetail shared] resetDumps];
}

#pragma mark detail cache

- (NSDictionary *)detailFor:(NSString *)infoId { return infoId ? _details[infoId] : nil; }
- (NSUInteger)detailCount { return _details.count; }

- (void)setDetail:(NSDictionary *)d forInfoId:(NSString *)infoId {
    if (!infoId.length || !d) return;
    NSMutableDictionary *m = [(_details[infoId] ?: @{}) mutableCopy];
    for (NSString *k in d) if (d[k]) m[k] = d[k];
    m[@"ts"] = @((long long)[[NSDate date] timeIntervalSince1970]);
    _details[infoId] = m;
    ZZItem *it = _byId[infoId];
    if (it) ZZApplyDetail(it, m);
    [self saveCacheSoon];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
}

#pragma mark ingest

- (void)ingestArgs:(NSDictionary *)args envelope:(NSDictionary *)env {
    if (![env isKindOfClass:[NSDictionary class]]) { [self log:@"ingest: envelope not dict (%@)", NSStringFromClass([env class])]; return; }
    id code = env[@"respCode"];
    if (code && [code respondsToSelector:@selector(integerValue)] && [code integerValue] != 0) {
        [self crawlLog:[NSString stringWithFormat:@"接口返回 respCode=%@ %@", code, ZZStr(env[@"errMsg"]) ?: @""]];
        if ([ZZCrawler shared].running) [[ZZCrawler shared] pageFailed:[NSString stringWithFormat:@"respCode=%@ %@", code, ZZStr(env[@"errMsg"]) ?: @""]];
        return;
    }
    NSDictionary *rd = env[@"respData"];
    if (![rd isKindOfClass:[NSDictionary class]]) { [self log:@"ingest: respData not dict"]; return; }
    NSArray *infos = rd[@"infos"];
    if (![infos isKindOfClass:[NSArray class]]) infos = @[];

    NSString *kw = [args isKindOfClass:[NSDictionary class]] ? ZZStr(args[@"keyword"]) : nil;
    NSString *pn = [args isKindOfClass:[NSDictionary class]] ? ZZStr(args[@"pagenum"]) : nil;
    if (kw && ![kw isEqualToString:_keyword ?: @""]) {
        BOOL hadOld = _keyword.length > 0;
        [_items removeAllObjects]; [_byId removeAllObjects];
        _serverTotal = -1; _pagesSeen = 0; _lastPagenum = -1;
        _keyword = [kw copy];
        // 0.0-8: filter selections (容量/iOS/电池/充电/成色/颜色/手机平板) belonged to the old keyword → clear them so chips follow the new search
        NSUInteger hadFilters = _filters.count;
        [self resetFilters];
        [self crawlLog:[NSString stringWithFormat:@"新关键词「%@」%@%@", kw, hadOld ? @"，已重置" : @"", hadFilters ? [NSString stringWithFormat:@"，已清除 %lu 项筛选", (unsigned long)hadFilters] : @""]];
        if ([ZZCrawler shared].running) [[ZZCrawler shared] pause:@"关键词已变化"];
        [[ZZCrawler shared] keywordChanged];
        if ([ZZDetail shared].enriching) [[ZZDetail shared] stopEnrich:@"关键词已变化"];
    }
    if (pn) _lastPagenum = [pn integerValue];
    _pagesSeen++;

    for (NSString *k in @[@"total", @"totalCount", @"totalNum", @"totalSize", @"resultCount", @"searchCount", @"count"]) {
        id v = rd[k];
        if (([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]]) && [v integerValue] > 0) { _serverTotal = [v integerValue]; break; }
    }

    NSMutableArray *shape = [NSMutableArray array];
    for (id k in rd) [shape addObject:[NSString stringWithFormat:@"%@:%@", k, NSStringFromClass([rd[k] class])]];
    [self oneShot:@"respData-keys" text:[shape componentsJoinedByString:@", "]];
    if ([args isKindOfClass:[NSDictionary class]]) [self oneShot:@"request-arg-keys" text:[[args allKeys] componentsJoinedByString:@", "]];
    if (infos.count && [infos[0] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d0 = infos[0];
        NSDictionary *lp = [d0[@"labelPosition"] isKindOfClass:[NSDictionary class]] ? d0[@"labelPosition"] : nil;
        NSMutableArray *lines = [NSMutableArray array];
        for (NSString *k in [[lp allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            NSArray *t = ZZLabelTexts(lp, k);
            [lines addObject:[NSString stringWithFormat:@"%@: %@", k, t.count ? [t componentsJoinedByString:@" / "] : @"(空)"]];
        }
        [self oneShot:@"first-item-labels" text:lines.count ? [lines componentsJoinedByString:@"\n"] : @"(无 labelPosition)"];
        [self oneShot:@"first-item-keys" text:[[[d0 allKeys] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "]];
        NSString *jumpUrl = ZZStr(d0[@"jumpUrl"]);
        [self oneShot:@"first-item-jumpUrl" text:jumpUrl.length > 600 ? [jumpUrl substringToIndex:600] : jumpUrl];
        // 0.0-4 (Task 5): dump the whole first item + scan for a 成色/grade field (qualityLevel/levelType/… or a grade badge)
        @try {
            if ([NSJSONSerialization isValidJSONObject:d0]) {
                NSData *jd = [NSJSONSerialization dataWithJSONObject:d0 options:NSJSONWritingPrettyPrinted error:nil];
                NSString *js = jd ? [[NSString alloc] initWithData:jd encoding:NSUTF8StringEncoding] : nil;
                if (js.length > 12000) js = [[js substringToIndex:12000] stringByAppendingString:@"\n…(截断 12KB)"];
                [self oneShot:@"first-item-json" text:js ?: @"(序列化失败)"];
            }
        } @catch (__unused NSException *e) {}
        NSMutableArray *gradeHits = [NSMutableArray array];
        ZZGradeScan(d0, @"$", gradeHits, 0);
        id tli = d0[@"titleLabelsInfo"];
        NSString *tliJson = @"(无 titleLabelsInfo)";
        if (tli) { @try { NSData *td = [NSJSONSerialization isValidJSONObject:tli] ? [NSJSONSerialization dataWithJSONObject:tli options:NSJSONWritingPrettyPrinted error:nil] : nil; if (td) tliJson = [[NSString alloc] initWithData:td encoding:NSUTF8StringEncoding]; } @catch (__unused NSException *e) {} }
        [self oneShot:@"first-item-grade-scan" text:[NSString stringWithFormat:@"候选成色/功能字段命中(%lu):\n%@\n\ntitleLabelsInfo:\n%@",
            (unsigned long)gradeHits.count, gradeHits.count ? [gradeHits componentsJoinedByString:@"\n"] : @"(未找到 qualityLevel/levelType/成色/grade/level 等文本字段)", tliJson]];
    }

    NSInteger added = 0;
    for (id d in infos) {
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        ZZItem *it = nil;
        @try { it = ZZParseItem(d); } @catch (__unused NSException *e) { it = nil; }
        if (!it.infoId || _byId[it.infoId]) continue;
        ZZApplyDetail(it, _details[it.infoId]);
        _byId[it.infoId] = it; [_items addObject:it]; added++;
    }
    [self log:@"page pagenum=%@ raw=%lu new=%ld total=%lu kw=%@", pn ?: @"?", (unsigned long)infos.count, (long)added, (unsigned long)_items.count, kw ?: @"?"];
    [self saveCacheSoon];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
    [[ZZCrawler shared] pageArrived:added rawCount:(NSInteger)infos.count];
}

#pragma mark filters

- (void)saveFilters { [[NSUserDefaults standardUserDefaults] setObject:[_filters copy] forKey:@"zzg_filters"]; }
- (void)resetFilters { [_filters removeAllObjects]; [self saveFilters]; }

- (NSArray<NSString *> *)distinctValues:(NSString *)field {
    NSCountedSet *cs = [NSCountedSet set];
    for (ZZItem *it in _items) {
        id v = nil;
        @try { v = [it valueForKey:field]; } @catch (__unused NSException *e) { v = nil; }
        if ([v isKindOfClass:[NSString class]] && [v length]) [cs addObject:v];
    }
    return [[cs allObjects] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        NSUInteger ca = [cs countForObject:a], cb = [cs countForObject:b];
        if (ca != cb) return ca > cb ? NSOrderedAscending : NSOrderedDescending;
        return [a compare:b];
    }];
}

static BOOL ZZHas(ZZItem *it, NSString *field) {
    if ([field isEqualToString:@"model"]) return it.model.length > 0;
    if ([field isEqualToString:@"capacity"]) return it.capacity.length > 0;
    if ([field isEqualToString:@"grade"]) return it.grade.length > 0;
    if ([field isEqualToString:@"chengse"]) return it.chengse.length > 0;
    if ([field isEqualToString:@"battery"]) return it.batteryLow >= 0;
    if ([field isEqualToString:@"charge"]) return it.charge >= 0;
    if ([field isEqualToString:@"ios"]) return it.iosVer.length > 0;
    if ([field isEqualToString:@"region"]) return it.region.length > 0;
    if ([field isEqualToString:@"batteryReplace"]) return it.batteryReplace.length > 0;
    if ([field isEqualToString:@"activation"]) return it.activation.length > 0;
    if ([field isEqualToString:@"appearance"]) return it.appearance.length > 0;
    if ([field isEqualToString:@"price"]) return it.priceYuan >= 0;
    if ([field isEqualToString:@"screen"]) return it.screen.length > 0;
    if ([field isEqualToString:@"color"]) return it.color.length > 0;
    return NO;
}

- (NSInteger)hits:(NSString *)field {
    NSInteger n = 0;
    for (ZZItem *it in _items) n += ZZHas(it, field);
    return n;
}

static BOOL ZZInNorm(NSArray *sel, NSString *v) {
    NSString *nv = ZZNorm(v);
    for (NSString *s in sel) if ([ZZNorm(s) isEqualToString:nv]) return YES;
    return NO;
}

// Rules: a filter applies only to items that have the field; a field with 0 hits across the store is ignored.
- (NSArray<ZZItem *> *)filteredItems {
    NSDictionary *f = _filters;
    NSInteger kind = [f[@"kind"] integerValue];
    NSArray *caps = f[@"caps"], *cs = f[@"chengse"], *colors = f[@"colors"];
    NSInteger chargeMax = [f[@"chargeMax"] integerValue], batMin = [f[@"batteryMin"] integerValue];
    NSString *iosMin = f[@"iosMin"], *iosMax = f[@"iosMax"];
    BOOL iosKnown = [f[@"iosKnownOnly"] boolValue];
    BOOL uCap = caps.count && [self hits:@"capacity"] > 0, uCs = cs.count && [self hits:@"chengse"] > 0;
    BOOL uColor = colors.count && [self hits:@"color"] > 0;
    BOOL uBat = batMin > 0 && [self hits:@"battery"] > 0, uCh = chargeMax > 0 && [self hits:@"charge"] > 0;
    NSInteger iosHits = [self hits:@"ios"];
    BOOL uIos = (iosMin.length || iosMax.length) && iosHits > 0, uKnown = iosKnown && iosHits > 0;
    NSMutableArray *out = [NSMutableArray array];
    for (ZZItem *it in _items) {
        if (kind == 1 && it.isTablet) continue;
        if (kind == 2 && !it.isTablet) continue;
        if (uCap && it.capacity && !ZZInNorm(caps, it.capacity)) continue;
        if (uColor && it.color && !ZZInNorm(colors, it.color)) continue;
        if (uCs && it.chengse && !ZZInNorm(cs, it.chengse)) continue;
        if (uBat && it.batteryLow >= 0 && it.batteryLow < batMin) continue;
        if (uCh && it.charge >= 0 && it.charge > chargeMax) continue;
        if (uKnown && !it.iosVer) continue;
        if (uIos && it.iosVer) {
            // major-only "26" (from the detail API) stands for 26.x: keep it when [26.0, 26.999] overlaps the range
            BOOL majorOnly = [it.iosVer rangeOfString:@"."].location == NSNotFound;
            NSString *lo = it.iosVer, *hi = majorOnly ? [it.iosVer stringByAppendingString:@".999.999"] : it.iosVer;
            if (iosMin.length && ZZCompareVersion(hi, iosMin) == NSOrderedAscending) continue;
            if (iosMax.length && ZZCompareVersion(lo, iosMax) == NSOrderedDescending) continue;
        }
        [out addObject:it];
    }
    return out;
}

#pragma mark export

- (NSString *)exportDiag {
    NSMutableString *s = [NSMutableString string];
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    [s appendFormat:@"ZZGlow %@\n", ZZG_VERSION];
    [s appendFormat:@"App %@ (%@) %@\n", info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"], [NSBundle mainBundle].bundleIdentifier];
    [s appendFormat:@"iOS %@ %@\n", [UIDevice currentDevice].systemVersion, [UIDevice currentDevice].model];
    [s appendFormat:@"Glass: %@\n", NSClassFromString(@"UIGlassEffect") ? @"UIGlassEffect" : @"UIBlurEffect 回退"];
    [s appendFormat:@"目录: %@\n", [ZZStore dir]];
    [s appendString:@"\n[Hook]\n"];
    for (NSString *k in [[_hookStatus allKeys] sortedArrayUsingSelector:@selector(compare:)]) [s appendFormat:@"%@ = %@\n", k, _hookStatus[k]];
    [s appendFormat:@"\n[数据] 关键词=%@ 已收集=%lu 过滤后=%lu 服务端总数=%ld 页数=%ld lastPagenum=%ld 详情缓存=%lu\n",
        _keyword ?: @"-", (unsigned long)_items.count, (unsigned long)[self filteredItems].count, (long)_serverTotal, (long)_pagesSeen, (long)_lastPagenum, (unsigned long)_details.count];
    [s appendFormat:@"爬取: %@ %@\n", [ZZCrawler shared].running ? @"运行中" : @"停止", [ZZCrawler shared].status ?: @""];
    [s appendString:[[ZZCrawler shared] diagSection]];
    [s appendFormat:@"筛选芯片: %@\n", [ZZPanel shared].chipLayoutNote ?: @"(面板未打开过)"];
    [s appendFormat:@"筛选: %@\n", [[_filters description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
    NSUInteger nIosL = 0, nIosD = 0;
    for (ZZItem *it in _items) { if ([it.iosSrc isEqualToString:@"列表"]) nIosL++; else if (it.iosVer) nIosD++; }
    [s appendFormat:@"字段命中 / %lu: iOS(列表)=%lu iOS(详情)=%lu 成色=%ld 功能=%ld 国行=%lu 版本地区=%ld 充电=%ld 容量=%ld 电池健康=%ld 电池更换=%ld 激活=%ld 外观=%ld 价格=%ld 屏幕=%ld 颜色=%ld\n",
        (unsigned long)_items.count, (unsigned long)nIosL, (unsigned long)nIosD, (long)[self hits:@"chengse"], (long)[self hits:@"grade"],
        (unsigned long)[[_items filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"region == '国行'"]] count], (long)[self hits:@"region"],
        (long)[self hits:@"charge"], (long)[self hits:@"capacity"], (long)[self hits:@"battery"], (long)[self hits:@"batteryReplace"],
        (long)[self hits:@"activation"], (long)[self hits:@"appearance"], (long)[self hits:@"price"], (long)[self hits:@"screen"], (long)[self hits:@"color"]];
    if (_items.count) {
        ZZItem *a = _items[0];
        [s appendFormat:@"首条解析: %@\n", [a textLine]];
    }
    [s appendString:@"\n"];
    [s appendString:[[ZZDetail shared] diagSection]];
    [s appendString:@"\n[一次性]\n"];
    NSArray *order = @[@"respData-keys", @"request-arg-keys", @"listing-vc", @"first-item-keys", @"first-item-labels", @"first-item-grade-scan", @"first-item-jumpUrl", @"first-item-json", @"risk-alert-blocked"];
    for (NSString *k in order) [s appendFormat:@"--- %@ ---\n%@\n", k, _once[k] ?: @"(未捕获)"];
    for (NSString *k in [[_once allKeys] sortedArrayUsingSelector:@selector(compare:)]) if (![order containsObject:k]) [s appendFormat:@"--- %@ ---\n%@\n", k, _once[k]];
    [s appendFormat:@"\n[最近请求路径 %lu]\n%@\n", (unsigned long)_urls.count, [_urls componentsJoinedByString:@"\n"]];
    [s appendString:@"\n[爬取日志]\n"]; [s appendString:[_crawl componentsJoinedByString:@"\n"]];
    [s appendFormat:@"\n\n[诊断日志 %@，持久化 diag.log]\n", _diagOn ? @"开" : @"关"]; [s appendString:[_diag componentsJoinedByString:@"\n"]];
    NSString *out = [s copy];
    NSString *path = [[ZZStore dir] stringByAppendingPathComponent:@"diag_export.txt"];
    dispatch_async(_io, ^{ [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]; });
    return out;
}
@end

#pragma mark - ZZCrawler

// 0.0-7: pipelined sequential crawl. The host increments its own pageIndex, so pages stay strictly one at a time;
// the next request fires as soon as the previous page has landed and the host is idle (poll isLoading every 50 ms),
// after a small 0.12–0.25 s gap instead of 0.8–1.2 s. Failures (failure block / respCode error / 8 s timeout /
// unexpected empty page) retry the SAME page with a growing gap (2 → 4 → 8 s, 风控-worded errors ×2) and stop after 3 in
// a row. Pages are requested by explicit number (_reqPage, re-synced from each landed page's pagenum), dedupe by infoId
// stays in the store. 检查上新: when the keyword was crawled to the end, ▶ re-scans pages 1–3 and merges new infoIds.
static NSString *const kZZEndKW = @"zzg_crawl_end_kw";

@implementation ZZCrawler {
    NSUInteger _token;
    BOOL _waiting;
    NSInteger _emptyStreak, _busyTries, _pages, _reqPage, _fails, _emptyRetry;
    double _gap;
    NSTimeInterval _runStart, _reqAt, _latSum, _pausedFor;
    NSInteger _latN, _retries, _incBefore, _incAdded, _incRuns;
    NSString *_lastRunStats, *_lastIncStats;
    NSMutableArray<NSString *> *_failLog;
}

+ (instancetype)shared {
    static ZZCrawler *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [ZZCrawler new]; });
    return c;
}

- (void)setStatusText:(NSString *)s {
    _status = [s copy];
    [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil];
}

- (BOOL)atEnd {
    NSString *kw = [ZZStore shared].keyword;
    NSString *e = [[NSUserDefaults standardUserDefaults] stringForKey:kZZEndKW];
    return kw.length && [e isEqualToString:kw];
}

- (void)markEnd:(BOOL)end {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *kw = [ZZStore shared].keyword;
    if (end && kw.length) [ud setObject:kw forKey:kZZEndKW]; else [ud removeObjectForKey:kZZEndKW];
}

- (void)keywordChanged { [self markEnd:NO]; }

- (void)start {
    if (_running) return;
    if (!self.listingVC) { [self setStatusText:@"未在搜索结果页"]; return; }
    if ([ZZDetail shared].enriching) [[ZZDetail shared] stopEnrich:@"开始爬取，补全稍后自动继续"];
    UIViewController *vc = self.listingVC;
    SEL sPage = NSSelectorFromString(@"pageIndex");
    long long cur = 0;
    @try { cur = [vc respondsToSelector:sPage] ? ((long long (*)(id, SEL))objc_msgSend)(vc, sPage) : 0; } @catch (__unused NSException *e) { cur = 0; }
    _incremental = [self atEnd];
    _running = YES; _emptyStreak = 0; _pages = 0; _fails = 0; _emptyRetry = 0; _busyTries = 0; _token++;
    _gap = 0.12; _latSum = 0; _latN = 0; _retries = 0; _pausedFor = 0;
    _runStart = [NSDate timeIntervalSinceReferenceDate];
    if (!_failLog) _failLog = [NSMutableArray array];
    if (_incremental) {
        _reqPage = 1; _incBefore = (NSInteger)[ZZStore shared].items.count; _incAdded = 0;
        [[ZZStore shared] crawlLog:@"检查上新：重新扫描第 1–3 页"];
        [self setStatusText:@"检查上新… 第 1 页"];
    } else {
        _reqPage = MAX(cur, (long long)[ZZStore shared].lastPagenum) + 1;
        if (_reqPage < 1) _reqPage = 1;
        [[ZZStore shared] crawlLog:[NSString stringWithFormat:@"开始爬取（从第 %ld 页）", (long)_reqPage]];
        [self setStatusText:@"爬取中…"];
    }
    [self step:_token];
}

- (void)pause:(NSString *)reason {
    if (!_running) { if (reason) [self setStatusText:reason]; return; }
    [self recordRunStats:reason];
    _running = NO; _waiting = NO; _token++;
    BOOL inc = _incremental; _incremental = NO;
    [[ZZStore shared] crawlLog:[NSString stringWithFormat:@"%@停止：%@", inc ? @"检查上新" : @"", reason ?: @"已暂停"]];
    [self setStatusText:reason ?: @"已暂停"];
}

- (void)recordRunStats:(NSString *)reason {
    NSTimeInterval el = [NSDate timeIntervalSinceReferenceDate] - _runStart;
    NSString *line = [NSString stringWithFormat:@"%@ 页数=%ld 用时=%.1fs 平均/页=%.2fs（请求→到达 平均 %.2fs） 重试=%ld 结束原因=%@",
        _incremental ? @"[检查上新]" : @"[爬取]", (long)_pages, el, _pages ? el / _pages : 0.0, _latN ? _latSum / _latN : 0.0, (long)_retries, reason ?: @"-"];
    _lastRunStats = line;
    [[ZZStore shared] crawlLog:line];
}

- (void)autoEnrich:(NSString *)why {
    ZZDetail *dt = [ZZDetail shared];
    if (!dt.enrichOn) dt.enrichOn = YES;   // 0.0-7: 补全 is always on
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self->_running) [[ZZDetail shared] startEnrich:why];
    });
}

- (void)finished:(NSString *)reason {
    [self markEnd:YES];
    [self pause:reason];
    [self autoEnrich:@"爬取结束"];
}

- (void)finishIncremental {
    NSInteger added = _incAdded;
    _incRuns++;
    _lastIncStats = [NSString stringWithFormat:@"第 %ld 次 扫描页=%ld 新增=%ld 之前=%ld 之后=%lu 用时=%.1fs", (long)_incRuns, (long)_pages, (long)added,
        (long)_incBefore, (unsigned long)[ZZStore shared].items.count, [NSDate timeIntervalSinceReferenceDate] - _runStart];
    [[ZZStore shared] crawlLog:[@"检查上新 " stringByAppendingString:_lastIncStats]];
    [self pause:added > 0 ? [NSString stringWithFormat:@"检查上新：新增 %ld 条", (long)added] : @"检查上新：暂无上新"];
    [[ZZPanel shared] toast:added > 0 ? [NSString stringWithFormat:@"新增 %ld 条", (long)added] : @"暂无上新" success:added > 0];
    if (added > 0) [self autoEnrich:@"检查上新"];
}

- (void)schedule:(double)delay tok:(NSUInteger)tok {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self step:tok]; });
}

- (void)step:(NSUInteger)tok {
    if (!_running || tok != _token) return;
    UIViewController *vc = self.listingVC;
    if (!vc || !vc.view.window) { [self pause:@"已离开搜索结果页"]; return; }
    SEL sLoading = NSSelectorFromString(@"isLoading"), sReq = NSSelectorFromString(@"requestDataWithPageIndex:");
    if (![vc respondsToSelector:sReq]) { [self pause:@"找不到翻页方法"]; return; }
    BOOL loading = NO;
    @try { loading = [vc respondsToSelector:sLoading] ? ((BOOL (*)(id, SEL))objc_msgSend)(vc, sLoading) : NO; } @catch (__unused NSException *e) { loading = NO; }
    if (loading) {
        if (++_busyTries > 160) { [self pause:@"页面一直在加载"]; return; }   // 160 × 50 ms = 8 s
        [self schedule:0.05 tok:tok];
        return;
    }
    _busyTries = 0;
    long long next = _reqPage;
    _waiting = YES;
    _reqAt = [NSDate timeIntervalSinceReferenceDate];
    [[ZZStore shared] log:@"crawl request page %lld%@", next, _incremental ? @" (检查上新)" : @""];
    [self setStatusText:[NSString stringWithFormat:@"%@… 第 %lld 页", _incremental ? @"检查上新" : @"爬取中", next]];
    @try {
        ((void (*)(id, SEL, long long))objc_msgSend)(vc, sReq, next);
    } @catch (NSException *e) {
        [self pause:[NSString stringWithFormat:@"翻页异常 %@", e.name]];
        return;
    }
    NSUInteger tk = ++_token;   // a late response from a timed-out request is then ignored by the timeout check
    _token = tk;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_running && tk == self->_token && self->_waiting) [self pageFailed:@"超时 8s 未收到该页"];
    });
}

- (void)pageArrived:(NSInteger)newUnique rawCount:(NSInteger)raw {
    if (!_running || !_waiting) return;
    _waiting = NO;
    NSTimeInterval lat = [NSDate timeIntervalSinceReferenceDate] - _reqAt;
    _latSum += lat; _latN++;
    NSInteger pn = [ZZStore shared].lastPagenum;
    NSUInteger tok = ++_token;
    if (raw == 0) {
        // empty: real end, or a throttled/odd response — confirm once after a pause before calling it the end
        if (_emptyRetry < 1 && !_incremental) {
            _emptyRetry++; _retries++;
            [[ZZStore shared] crawlLog:[NSString stringWithFormat:@"第 %ld 页为空，2s 后重试确认", (long)_reqPage]];
            [self setStatusText:@"空页，确认中…"];
            [self schedule:2.0 tok:tok];
            return;
        }
        _pages++;
        if (_incremental) { [self finishIncremental]; return; }
        [self finished:@"已到底（空页）"]; return;
    }
    _pages++; _emptyRetry = 0; _fails = 0;
    _gap = MAX(0.12, _gap * 0.6);
    _reqPage = (pn > 0 ? pn : _reqPage) + 1;
    if (_incremental) {
        _incAdded += newUnique;
        if (_reqPage > 3) { [self finishIncremental]; return; }
    } else {
        _emptyStreak = newUnique == 0 ? _emptyStreak + 1 : 0;
        if (_emptyStreak >= 2) { [self finished:@"已到底（连续两页没有新数据）"]; return; }
    }
    double delay = _gap + (double)arc4random_uniform(131) / 1000.0;
    [self schedule:delay tok:tok];
}

- (void)pageFailed:(NSString *)reason {
    if (!_running || !_waiting) return;
    _waiting = NO;
    _fails++; _retries++;
    BOOL risky = NO;
    for (NSString *k in @[@"验证", @"频繁", @"风控", @"风险", @"稍后", @"异常", @"登录", @"限制", @"繁忙"]) if ([reason rangeOfString:k].location != NSNotFound) { risky = YES; break; }
    NSString *line = [NSString stringWithFormat:@"第 %ld 页失败(%ld/3)%@：%@", (long)_reqPage, (long)_fails, risky ? @" [疑似风控]" : @"", reason ?: @"-"];
    [_failLog addObject:line]; if (_failLog.count > 12) [_failLog removeObjectAtIndex:0];
    [[ZZStore shared] crawlLog:line];
    if (_fails >= 3) { [self pause:[NSString stringWithFormat:@"连续失败 3 次已停止：%@", reason ?: @""]]; return; }
    _gap = (risky ? 4.0 : 2.0) * pow(2, _fails - 1);   // 2/4 s, 风控 wording 4/8 s
    _pausedFor += _gap;
    NSUInteger tok = ++_token;
    [self setStatusText:[NSString stringWithFormat:@"第 %ld 页失败，%.0fs 后重试", (long)_reqPage, _gap]];
    [self schedule:_gap tok:tok];
}

- (NSString *)diagSection {
    return [NSString stringWithFormat:@"爬取统计(0.0-7): 本次/上次 %@\n检查上新: %@ · 已到底标记=%@\n爬取失败记录: %@\n",
        _lastRunStats ?: @"(无)", _lastIncStats ?: @"(未运行)", [self atEnd] ? @"是" : @"否",
        _failLog.count ? [_failLog componentsJoinedByString:@" | "] : @"(无)"];
}
@end
