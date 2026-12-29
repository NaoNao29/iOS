// ZuiyouVip.x v2 — 最右会员解锁 Tweak（零依赖 runtime 版）
// v2 改动：
//  1) 把三个"全局侵入"钩子改成开关，默认全部关闭（v1 里它们很可能搞坏了 UI / 底栏）
//       zvip_json      -> 改 NSJSONSerialization 返回值（默认 NO）
//       zvip_defaults  -> 改 NSUserDefaults           （默认 NO）
//       zvip_paywall   -> 拦截会员购买页              （默认 NO）
//  2) 收窄模糊扫描：去掉 Skin/Theme/Bubble/Medal/Order/Purchase/... 这些和 UI 撞车的词，
//     并加 deny 词（Tab/Nav/Controller/Config/Icon/...）
//  3) 新增 dump：zvip_dump=YES 时把 vip 相关的类名+方法名打到 NSLog 与 tmp 文件，便于定位真名

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <string.h>
#import <stdlib.h>

// 编译期开关（改完 push 即由 GitHub Actions 重新出 dylib）
// 运行时可用 NSUserDefaults 同名 key 覆盖：zvip_dump / zvip_json / zvip_defaults / zvip_paywall / zvip_scan
#ifndef ZVIP_DUMP
#define ZVIP_DUMP 0      // 1 = 打印 vip 相关类名+方法名到 NSLog / tmp/zvip_dump.txt
#endif
#ifndef ZVIP_JSON
#define ZVIP_JSON 0      // 1 = 改写 NSJSONSerialization 里的会员字段（v1 默认开，疑似搞坏 UI）
#endif
#ifndef ZVIP_DEFAULTS
#define ZVIP_DEFAULTS 0  // 1 = 改写 NSUserDefaults 里的会员字段
#endif
#ifndef ZVIP_PAYWALL
#define ZVIP_PAYWALL 0   // 1 = 拦截会员购买页
#endif
#ifndef ZVIP_SCAN
#define ZVIP_SCAN 1      // 1 = 模糊扫描 vip 域类
#endif

#define ZLOG(fmt, ...) do { if (gVerbose) NSLog(@"[ZVIP] " fmt, ##__VA_ARGS__); } while (0)

static BOOL gEnabled   = YES;   // 总开关
static BOOL gVerbose   = YES;
static BOOL gScanOn    = ZVIP_SCAN;
static BOOL gJsonOn    = ZVIP_JSON;
static BOOL gDefaultsOn= ZVIP_DEFAULTS;
static BOOL gPaywallOn = ZVIP_PAYWALL;
static BOOL gDumpOn    = ZVIP_DUMP;
static int  gHookCount = 0;
static NSMutableSet *gHookedSELs = nil;

#pragma mark - 配置

static id zvip_pref(const char *key) {
    return [[NSUserDefaults standardUserDefaults] objectForKey:[NSString stringWithUTF8String:key]];
}

static void zvip_load_config(void) {
    id v;
    if ((v = zvip_pref("zvip_enabled")))   gEnabled    = [v boolValue];
    if ((v = zvip_pref("zvip_verbose")))   gVerbose    = [v boolValue];
    if ((v = zvip_pref("zvip_scan")))      gScanOn     = [v boolValue];
    if ((v = zvip_pref("zvip_json")))      gJsonOn     = [v boolValue];
    if ((v = zvip_pref("zvip_defaults")))  gDefaultsOn = [v boolValue];
    if ((v = zvip_pref("zvip_paywall")))   gPaywallOn  = [v boolValue];
    if ((v = zvip_pref("zvip_dump")))      gDumpOn     = [v boolValue];
}

#pragma mark - 返回垫片

static BOOL zvip_ret_YES(id s, SEL c) { return YES; }
static char zvip_ret_c1(id s, SEL c)  { return 1; }
static int  zvip_ret_int1(id s, SEL c){ return 1; }
static int  zvip_ret_intmax(id s, SEL c) { return 0x7fffffff; }
static long zvip_ret_longmax(id s, SEL c) { return 0x7fffffffffffffffL; }
static unsigned int zvip_ret_uintmax(id s, SEL c) { return 0xffffffffU; }
static unsigned long long zvip_ret_ullmax(id s, SEL c) { return 0xffffffffffffffffULL; }
static float  zvip_ret_fmax(id s, SEL c) { return 4102444799.0f; }
static double zvip_ret_dmax(id s, SEL c) { return 4102444799.0; }
static id zvip_ret_fardate(id s, SEL c) { return [NSDate dateWithTimeIntervalSince1970:4102444799.0]; }
static id zvip_ret_str(id s, SEL c) { return @"2099-12-31 23:59:59"; }

#pragma mark - 名称特征

static BOOL zvip_has(const char *s, const char *kw) { return s && kw && strstr(s, kw) != NULL; }

// 前缀黑名单（系统框架/第三方 SDK）
static const char *zvip_deny_prefix[] = {
    "NS","UI","UI","Web","WK","SK","AV","Core","CA","MTL","JS","CF","RCT","Flutter","React",
    "AF","SD","YY","MJ","IQ","HW","TZ","__","OS_","Swift","_","objc","OS_","Dispatch",
    "CN","PH","YYKit","FMDB","Realm","WCDB"
};

// 名字里带这些词直接不碰（会和 UI/布局/配置撞车）
static const char *zvip_deny_word[] = {
    "TabBar","TabItem","Tab","Navigation","NavBar","BarItem","Controller","Config","Setting",
    "Guide","Banner","Popup","Toast","Dialog","Sheet","Share","Chat","Feed","Player","Audio",
    "Video","Image","Icon","Cache","Request","Network","Socket","Router","Launch","Splash",
    "Font","Color","Layout","ViewController","Window","Scene","StatusBar","Keyboard"
};

static const char *zvip_class_kw[] = {
    "Vip","VIP","vip","SVIP","Member","Privilege","Premium","Entitle","Noble",
    "ZYUser","UserInfo","UserModel","Account"
};

static BOOL zvip_class_is_vip_domain(const char *cn) {
    if (!cn) return NO;
    for (size_t i = 0; i < sizeof(zvip_deny_prefix)/sizeof(*zvip_deny_prefix); i++)
        if (strncmp(cn, zvip_deny_prefix[i], strlen(zvip_deny_prefix[i])) == 0) return NO;
    for (size_t i = 0; i < sizeof(zvip_deny_word)/sizeof(*zvip_deny_word); i++)
        if (strstr(cn, zvip_deny_word[i])) return NO;
    for (size_t i = 0; i < sizeof(zvip_class_kw)/sizeof(*zvip_class_kw); i++)
        if (strstr(cn, zvip_class_kw[i])) return YES;
    return NO;
}

static const char *zvip_sel_kw[] = {
    "vip","Vip","VIP","svip","SVip","member","Member","privilege","Privilege",
    "premium","Premium","noble","Noble","entitle","Entitle"
};

static BOOL zvip_sel_is_vip_getter(const char *sel) {
    if (!sel || !*sel) return NO;
    if (strchr(sel, ':')) return NO;                 // 只要无参 getter
    if (strncmp(sel, "set", 3) == 0) return NO;
    for (size_t i = 0; i < sizeof(zvip_sel_kw)/sizeof(*zvip_sel_kw); i++)
        if (strstr(sel, zvip_sel_kw[i])) return YES;
    return NO;
}

#pragma mark - runtime 替换

static IMP zvip_replace_instance(Class cls, SEL sel, IMP newIMP) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NULL;
    NSString *key = [NSString stringWithFormat:@"%s|-%s", class_getName(cls), sel_getName(sel)];
    if ([gHookedSELs containsObject:key]) return NULL;
    [gHookedSELs addObject:key];
    return method_setImplementation(m, newIMP);
}

static IMP zvip_replace_class(Class cls, SEL sel, IMP newIMP) {
    Method m = class_getClassMethod(cls, sel);
    if (!m) return NULL;
    NSString *key = [NSString stringWithFormat:@"%s|+%s", class_getName(cls), sel_getName(sel)];
    if ([gHookedSELs containsObject:key]) return NULL;
    [gHookedSELs addObject:key];
    return method_setImplementation(m, newIMP);
}

static void zvip_patch_method(Class cls, Method m, BOOL isClassMethod) {
    const char *selname = sel_getName(method_getName(m));
    const char *enc = method_getTypeEncoding(m);
    if (!enc || !enc[0]) return;
    if (!zvip_sel_is_vip_getter(selname)) return;
    if (strncmp(selname, "init", 4) == 0) return;

    IMP rep = NULL;
    char rt = enc[0];
    switch (rt) {
        case 'B': case 'c': rep = (IMP)zvip_ret_YES; break;
        case 'i':           rep = (IMP)zvip_ret_intmax; break;
        case 'I':           rep = (IMP)zvip_ret_uintmax; break;
        case 'q': case 'l': rep = (IMP)zvip_ret_longmax; break;
        case 'd':           rep = (IMP)zvip_ret_dmax; break;
        case 'f':           rep = (IMP)zvip_ret_fmax; break;
        case '@': {
            BOOL timeSem = zvip_has(selname,"Expire") || zvip_has(selname,"expire") ||
                           zvip_has(selname,"End")    || zvip_has(selname,"end")    ||
                           zvip_has(selname,"Time")   || zvip_has(selname,"time");
            if (timeSem) {
                if (strstr(enc, "@\"NSDate\"")) rep = (IMP)zvip_ret_fardate;
                else                            rep = (IMP)zvip_ret_str;
            }
            break;
        }
        default: break;
    }
    if (!rep) return;

    IMP old = isClassMethod ? zvip_replace_class(cls, method_getName(m), rep)
                            : zvip_replace_instance(cls, method_getName(m), rep);
    if (old) {
        gHookCount++;
        ZLOG("hit [%c%s %s] ret=%c", isClassMethod ? '+' : '-', class_getName(cls), selname, rt);
    }
}

static void zvip_scan_class(Class cls) {
    const char *cn = class_getName(cls);
    if (!cn || !zvip_class_is_vip_domain(cn)) return;

    unsigned int n = 0;
    Method *list = class_copyMethodList(cls, &n);
    if (list) {
        for (unsigned int i = 0; i < n; i++) {
            const char *s = sel_getName(method_getName(list[i]));
            if (strcmp(s, "dealloc") == 0) continue;
            zvip_patch_method(cls, list[i], NO);
        }
        free(list);
    }
    Method *clist = class_copyMethodList(object_getClass((id)cls), &n);
    if (clist) {
        for (unsigned int i = 0; i < n; i++) zvip_patch_method(cls, clist[i], YES);
        free(clist);
    }
}

static void zvip_scan_all_classes(void) {
    int before = gHookCount;
    int num = objc_getClassList(NULL, 0);
    if (num <= 0) return;
    Class *classes = (Class *)malloc(sizeof(Class) * num);
    num = objc_getClassList(classes, num);
    for (int i = 0; i < num; i++) zvip_scan_class(classes[i]);
    free(classes);
    ZLOG("scan +%d (total %d)", gHookCount - before, gHookCount);
}

#pragma mark - dump：把 vip 相关类名/方法名打出来

static void zvip_dump_vip_classes(void) {
    NSMutableString *out = [NSMutableString string];
    int num = objc_getClassList(NULL, 0);
    if (num <= 0) return;
    Class *classes = (Class *)malloc(sizeof(Class) * num);
    num = objc_getClassList(classes, num);
    for (int i = 0; i < num; i++) {
        const char *cn = class_getName(classes[i]);
        if (!cn) continue;
        // dump 范围放宽：类名里只要有 vip / member / privilege / noble / svip 就打印
        BOOL rel = zvip_has(cn,"vip") || zvip_has(cn,"Vip") || zvip_has(cn,"VIP") ||
                   zvip_has(cn,"svip") || zvip_has(cn,"SVip") || zvip_has(cn,"ember") ||
                   zvip_has(cn,"rivilege") || zvip_has(cn,"oble");
        if (!rel) continue;
        NSMutableArray *sels = [NSMutableArray array];
        unsigned int n = 0;
        Method *list = class_copyMethodList(classes[i], &n);
        if (list) {
            for (unsigned int j = 0; j < n; j++) [sels addObject:[NSString stringWithUTF8String:sel_getName(method_getName(list[j]))]];
            free(list);
        }
        Method *clist = class_copyMethodList(object_getClass((id)classes[i]), &n);
        if (clist) {
            for (unsigned int j = 0; j < n; j++) [sels addObject:[NSString stringWithFormat:@"+%@", [NSString stringWithUTF8String:sel_getName(method_getName(clist[j]))]]];
            free(clist);
        }
        NSString *line = [NSString stringWithFormat:@"[ZVIP] D %s :: %@", cn, [sels componentsJoinedByString:@" "]];
        NSLog(@"%@", line);
        [out appendFormat:@"%@\n", line];
    }
    free(classes);

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"zvip_dump.txt"];
    [out writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSLog(@"[ZVIP] dump written to %@", path);
}

#pragma mark - 精确钩子（开关默认关）

static IMP gOrigJSONObjectWithData = NULL;
static IMP gOrigJSONObjectWithStream = NULL;
static IMP gOrig_boolForKey = NULL;
static IMP gOrig_objectForKey = NULL;
static IMP gOrigPresent = NULL;

static NSArray *zvip_vip_keys(void) {
    static NSArray *a; static dispatch_once_t once;
    dispatch_once(&once, ^{
        a = @[ @"isVip",@"is_vip",@"vip",@"isVIP",@"vipLevel",@"vip_level",@"vipStatus",
               @"vip_status",@"vipType",@"vip_type",@"vipExpire",@"vip_expire",
               @"vipExpireTime",@"vip_expire_time",@"vipEndTime",@"vip_end_time",
               @"vipDeadline",@"isSvip",@"is_svip",@"svip",@"svipLevel",@"isMember",
               @"is_member",@"memberLevel",@"member_level",@"memberStatus",@"memberExpire",
               @"member_expire",@"vipFlag",@"vip_flag",@"privilegeFlag",@"privilege_flag",
               @"rights",@"rightsFlag",@"isNoble",@"nobleLevel",@"adFree",@"ad_free",
               @"noAd",@"no_ad",@"isAdFree" ];
    });
    return a;
}

static id zvip_fix_json(id obj, int depth) {
    if (!obj || depth > 12) return obj;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *d = [obj isKindOfClass:[NSMutableDictionary class]]
            ? (NSMutableDictionary *)obj : [obj mutableCopy];
        for (id k in [[d allKeys] copy]) {
            if (![k isKindOfClass:[NSString class]]) { d[k] = zvip_fix_json(d[k], depth+1); continue; }
            NSString *ks = k, *lo = [ks lowercaseString];
            BOOL hit = NO;
            for (NSString *kk in zvip_vip_keys())
                if ([ks caseInsensitiveCompare:kk] == NSOrderedSame) { hit = YES; break; }
            if (!hit) {
                BOOL dom = [lo containsString:@"vip"] || [lo containsString:@"svip"] ||
                           [lo containsString:@"member"] || [lo containsString:@"noble"];
                BOOL st  = [lo containsString:@"status"] || [lo containsString:@"state"] ||
                           [lo containsString:@"level"]  || [lo containsString:@"type"] ||
                           [lo containsString:@"expire"] || [lo containsString:@"end"] ||
                           [lo containsString:@"flag"]   || [lo containsString:@"right"] ||
                           [lo containsString:@"valid"]  || [lo containsString:@"open"];
                if (dom && st) hit = YES;
            }
            id v = d[k];
            if (!hit) { d[k] = zvip_fix_json(v, depth+1); continue; }
            BOOL timeKey = [lo containsString:@"expire"] || [lo containsString:@"time"] ||
                           [lo containsString:@"end"]    || [lo containsString:@"dead"];
            if ([v isKindOfClass:[NSNumber class]]) {
                const char *t = [v objCType];
                BOOL isBool = (CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID()) ||
                              (t && (t[0]=='c' || t[0]=='B'));
                if (isBool)                        d[k] = @YES;
                else if (timeKey)                  d[k] = @4102444799;
                else if ([lo containsString:@"level"] || [lo containsString:@"type"]) d[k] = @9;
                else if ([v longLongValue] == 0)   d[k] = @1;
                ZLOG("json %@ -> %@", ks, d[k]);
            } else if ([v isKindOfClass:[NSString class]]) {
                if (timeKey)                                      d[k] = @"2099-12-31 23:59:59";
                else if ([v isEqualToString:@"0"] || [(NSString *)v length] == 0) d[k] = @"1";
                ZLOG("json %@ -> %@", ks, d[k]);
            }
        }
        return d;
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [obj isKindOfClass:[NSMutableArray class]]
            ? (NSMutableArray *)obj : [obj mutableCopy];
        for (NSUInteger i = 0; i < a.count; i++) a[i] = zvip_fix_json(a[i], depth+1);
        return a;
    }
    return obj;
}

static id zvip_JSONObjectWithData(id self, SEL _cmd, NSData *data,
                                  NSJSONReadingOptions opt, NSError **err) {
    id (*orig)(id, SEL, NSData *, NSJSONReadingOptions, NSError **) =
        (void *)gOrigJSONObjectWithData;
    id r = orig(self, _cmd, data, opt, err);
    if (gJsonOn && r) return zvip_fix_json(r, 0);
    return r;
}

static id zvip_JSONObjectWithStream(id self, SEL _cmd, NSInputStream *s,
                                    NSJSONReadingOptions opt, NSError **err) {
    id (*orig)(id, SEL, NSInputStream *, NSJSONReadingOptions, NSError **) =
        (void *)gOrigJSONObjectWithStream;
    id r = orig(self, _cmd, s, opt, err);
    if (gJsonOn && r) return zvip_fix_json(r, 0);
    return r;
}

static BOOL zvip_boolForKey(id self, SEL _cmd, NSString *k) {
    BOOL (*orig)(id, SEL, NSString *) = (void *)gOrig_boolForKey;
    BOOL v = orig(self, _cmd, k);
    if (!gDefaultsOn || ![k isKindOfClass:[NSString class]]) return v;
    NSString *lo = [k lowercaseString];
    if (([lo containsString:@"vip"] || [lo containsString:@"member"] || [lo containsString:@"svip"]) &&
        ([lo containsString:@"status"] || [lo containsString:@"valid"] || [lo containsString:@"open"] ||
         [lo containsString:@"isvip"]  || [lo containsString:@"svip"])) return YES;
    return v;
}

static id zvip_objectForKey(id self, SEL _cmd, NSString *k) {
    id (*orig)(id, SEL, NSString *) = (void *)gOrig_objectForKey;
    id v = orig(self, _cmd, k);
    if (!gDefaultsOn || ![k isKindOfClass:[NSString class]]) return v;
    NSString *lo = [k lowercaseString];
    if (([lo containsString:@"vip"] || [lo containsString:@"member"]) &&
        ([lo containsString:@"expire"] || [lo containsString:@"end"])) return @"2099-12-31 23:59:59";
    return v;
}

static BOOL zvip_is_paywall(Class c) {
    const char *cn = class_getName(c);
    if (!cn) return NO;
    static const char *kws[] = { "PayWall","Paywall","VIPIntro","MemberIntro","Renew","Subscribe" };
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(cn, kws[i])) return YES;
    return NO;
}

static void zvip_presentVC(id self, SEL _cmd, UIViewController *vc, BOOL anim, void (^comp)(void)) {
    void (*orig)(id, SEL, UIViewController *, BOOL, void (^)(void)) = (void *)gOrigPresent;
    if (gPaywallOn && vc && zvip_is_paywall(object_getClass(vc))) {
        ZLOG("block paywall %s", class_getName(object_getClass(vc)));
        if (comp) comp();
        return;
    }
    orig(self, _cmd, vc, anim, comp);
}

static void zvip_install_precise_hooks(void) {
    // 三个钩子始终安装（保留原 IMP），是否生效看开关，避免反复改二进制
    Class c = objc_getClass("NSJSONSerialization");
    if (c) {
        gOrigJSONObjectWithData = zvip_replace_class(c, @selector(JSONObjectWithData:options:error:),
                                                     (IMP)zvip_JSONObjectWithData);
        gOrigJSONObjectWithStream = zvip_replace_class(c, @selector(JSONObjectWithStream:options:error:),
                                                       (IMP)zvip_JSONObjectWithStream);
    }
    Class ud = objc_getClass("NSUserDefaults");
    if (ud) {
        gOrig_boolForKey   = zvip_replace_instance(ud, @selector(boolForKey:), (IMP)zvip_boolForKey);
        gOrig_objectForKey = zvip_replace_instance(ud, @selector(objectForKey:), (IMP)zvip_objectForKey);
    }
    Class vc = objc_getClass("UIViewController");
    if (vc) {
        gOrigPresent = zvip_replace_instance(vc,
            @selector(presentViewController:animated:completion:), (IMP)zvip_presentVC);
    }
}

#pragma mark - 入口

__attribute__((constructor))
static void zvip_bootstrap(void) {
    @autoreleasepool {
        zvip_load_config();
        gHookedSELs = [NSMutableSet set];
        if (!gEnabled) { NSLog(@"[ZVIP] disabled"); return; }

        if (gDumpOn) zvip_dump_vip_classes();
        zvip_install_precise_hooks();
        if (gScanOn) {
            zvip_scan_all_classes();
            for (int i = 1; i <= 3; i++) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 2 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    @autoreleasepool { zvip_scan_all_classes(); }
                });
            }
        }
    }
}
