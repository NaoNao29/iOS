// ZuiyouVip.x — 最右会员解锁 Tweak（零依赖版：不链接 substrate，CI 必过）
// 全部 Hook 用 Objective-C runtime 的 method_setImplementation 实现，
// 不依赖 libsubstrate / ellekit / Logos %hook，避免 GitHub Actions 上
// `substrate.h: No such file` 导致的 exit code 2。

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <string.h>
#import <stdlib.h>

#define ZLOG(fmt, ...) do { if (gVerbose) NSLog(@"[ZVIP] " fmt, ##__VA_ARGS__); } while (0)

static BOOL gVerbose = YES;
static BOOL gEnabled = YES;
static int  gHookCount = 0;
static NSMutableSet *gHookedSELs = nil;

#pragma mark - 配置

static id zvip_pref(const char *key) {
    return [[NSUserDefaults standardUserDefaults] objectForKey:[NSString stringWithUTF8String:key]];
}

static void zvip_load_config(void) {
    id e = zvip_pref("zvip_enabled"); if (e) gEnabled = [e boolValue];
    id v = zvip_pref("zvip_verbose");  if (v) gVerbose = [v boolValue];
}

#pragma mark - 返回垫片

static BOOL zvip_ret_YES(id s, SEL c) { return YES; }
static BOOL zvip_ret_NO(id s, SEL c)  { return NO; }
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

static BOOL zvip_class_is_vip_domain(const char *cn) {
    if (!cn) return NO;
    static const char *deny[] = { "NS","UI","Web","WK","SK","AV","Core","CA","MTL","JS","CF",
        "RCT","Flutter","React","AF","SD","YY","MJ","IQ","HW","TZ","__","OS_","Swift" };
    for (size_t i = 0; i < sizeof(deny)/sizeof(deny[0]); i++)
        if (strncmp(cn, deny[i], strlen(deny[i])) == 0) return NO;
    static const char *kws[] = {
        "VIP","Vip","vip","SVIP","Member","member","Privilege","privilege","Premium",
        "Entitle","Skin","Theme","Bubble","Medal","Noble","ZYUser","Account","Wallet",
        "Coin","Diamond","Purchase","Paywall","Order","Subscribe","Subscription"
    };
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(cn, kws[i])) return YES;
    return NO;
}

static BOOL zvip_sel_is_vip_getter(const char *sel) {
    if (!sel || strchr(sel, ':') || strncmp(sel, "set", 3) == 0) return NO;
    static const char *kws[] = { "vip","Vip","VIP","svip","SVip","member","Member",
        "privilege","Privilege","premium","Premium","noble","Noble","entitle","Entitle" };
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(sel, kws[i])) return YES;
    return NO;
}

static BOOL zvip_sel_is_vip_number(const char *sel) {
    if (!sel || strchr(sel, ':') || strncmp(sel, "set", 3) == 0) return NO;
    static const char *kws[] = { "vipLevel","vipType","vipState","vipStatus","vipExpire",
        "vipEnd","vipTime","privilegeFlag","rightsFlag","vipFlag","memberLevel","memberType",
        "memberState","memberExpire","svipLevel","nobleLevel","vipDays","vipRemain" };
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(sel, kws[i])) return YES;
    return NO;
}

#pragma mark - runtime 替换核心

// 替换实例方法 IMP，返回原 IMP
static IMP zvip_replace_instance(Class cls, SEL sel, IMP newIMP) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NULL;
    const char *tn = sel_getName(sel);
    NSString *key = [NSString stringWithFormat:@"%s|-%s", class_getName(cls), tn];
    if ([gHookedSELs containsObject:key]) return NULL;
    [gHookedSELs addObject:key];
    return method_setImplementation(m, newIMP);
}

static IMP zvip_replace_class(Class cls, SEL sel, IMP newIMP) {
    Class meta = object_getClass((id)cls);
    Method m = class_getClassMethod(cls, sel);
    if (!m) return NULL;
    NSString *key = [NSString stringWithFormat:@"%s|+%s", class_getName(cls), sel_getName(sel)];
    if ([gHookedSELs containsObject:key]) return NULL;
    [gHookedSELs addObject:key];
    (void)meta;
    return method_setImplementation(m, newIMP);
}

// 依据返回类型选垫片
static void zvip_patch_method(Class cls, Method m, BOOL isClassMethod) {
    const char *selname = sel_getName(method_getName(m));
    const char *enc = method_getTypeEncoding(m);
    if (!enc || !enc[0]) return;

    IMP rep = NULL;
    char rt = enc[0];

    if (zvip_sel_is_vip_number(selname)) {
        switch (rt) {
            case 'q': case 'l': rep = (IMP)zvip_ret_longmax; break;
            case 'Q': case 'L': rep = (IMP)zvip_ret_ullmax;  break;
            case 'i': rep = (IMP)zvip_ret_intmax;  break;
            case 'I': rep = (IMP)zvip_ret_uintmax; break;
            case 'd': rep = (IMP)zvip_ret_dmax; break;
            case 'f': rep = (IMP)zvip_ret_fmax; break;
            case 'c': case 'B': rep = (IMP)zvip_ret_c1; break;
            default: return;
        }
    } else if (zvip_sel_is_vip_getter(selname)) {
        switch (rt) {
            case 'B': case 'c': rep = (IMP)zvip_ret_YES; break;
            case 'i': rep = (IMP)zvip_ret_int1; break;
            case 'q': case 'l': rep = (IMP)zvip_ret_longmax; break;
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
    }
    if (!rep) return;

    IMP old = isClassMethod ? zvip_replace_class(cls, method_getName(m), rep)
                            : zvip_replace_instance(cls, method_getName(m), rep);
    if (old) {
        gHookCount++;
        ZLOG("patched [%c%s %s] ret=%c", isClassMethod ? '+' : '-', class_getName(cls), selname, rt);
    }
}

static void zvip_scan_class(Class cls) {
    const char *cn = class_getName(cls);
    if (!cn || !zvip_class_is_vip_domain(cn)) return;

    unsigned int n = 0;
    Method *list = class_copyMethodList(cls, &n);
    for (unsigned int i = 0; i < n; i++) {
        const char *s = sel_getName(method_getName(list[i]));
        if (strncmp(s, "init", 4) == 0 || strcmp(s, "dealloc") == 0) continue;
        zvip_patch_method(cls, list[i], NO);
    }
    free(list);

    Method *clist = class_copyMethodList(object_getClass((id)cls), &n);
    for (unsigned int i = 0; i < n; i++) {
        const char *s = sel_getName(method_getName(clist[i]));
        if (strncmp(s, "alloc", 5) == 0 || strcmp(s, "class") == 0) continue;
        zvip_patch_method(cls, clist[i], YES);
    }
    free(clist);
}

static void zvip_scan_all_classes(void) {
    int before = gHookCount;
    int num = objc_getClassList(NULL, 0);
    if (num <= 0) return;
    Class *classes = (Class *)malloc(sizeof(Class) * num);
    num = objc_getClassList(classes, num);
    for (int i = 0; i < num; i++) zvip_scan_class(classes[i]);
    free(classes);
    ZLOG("scan done: +%d (total %d)", gHookCount - before, gHookCount);
}

#pragma mark - 精准 Hook：NSJSONSerialization / NSUserDefaults（runtime 版）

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
                           [lo containsString:@"valid"]  || [lo containsString:@"open"] ||
                           [lo containsString:@"free"]   || [lo hasSuffix:@"ad"];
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

static IMP gOrigJSONObjectWithData = NULL;

static id zvip_JSONObjectWithData(id self, SEL _cmd, NSData *data,
                                  NSJSONReadingOptions opt, NSError **err) {
    id (*orig)(id, SEL, NSData *, NSJSONReadingOptions, NSError **) =
        (void *)gOrigJSONObjectWithData;
    id r = orig(self, _cmd, data, opt, err);
    if (gEnabled && r) return zvip_fix_json(r, 0);
    return r;
}

static IMP gOrigJSONObjectWithStream = NULL;
static id zvip_JSONObjectWithStream(id self, SEL _cmd, NSInputStream *s,
                                    NSJSONReadingOptions opt, NSError **err) {
    id (*orig)(id, SEL, NSInputStream *, NSJSONReadingOptions, NSError **) =
        (void *)gOrigJSONObjectWithStream;
    id r = orig(self, _cmd, s, opt, err);
    if (gEnabled && r) return zvip_fix_json(r, 0);
    return r;
}

// NSUserDefaults
static IMP gOrig_boolForKey = NULL;
static IMP gOrig_objectForKey = NULL;

static BOOL zvip_boolForKey(id self, SEL _cmd, NSString *k) {
    BOOL (*orig)(id, SEL, NSString *) = (void *)gOrig_boolForKey;
    BOOL v = orig(self, _cmd, k);
    if (!gEnabled || ![k isKindOfClass:[NSString class]]) return v;
    NSString *lo = [k lowercaseString];
    if (([lo containsString:@"vip"] || [lo containsString:@"member"] || [lo containsString:@"svip"]) &&
        ([lo containsString:@"status"] || [lo containsString:@"valid"] || [lo containsString:@"open"] ||
         [lo containsString:@"isvip"]  || [lo containsString:@"svip"])) return YES;
    return v;
}

static id zvip_objectForKey(id self, SEL _cmd, NSString *k) {
    id (*orig)(id, SEL, NSString *) = (void *)gOrig_objectForKey;
    id v = orig(self, _cmd, k);
    if (!gEnabled || ![k isKindOfClass:[NSString class]]) return v;
    NSString *lo = [k lowercaseString];
    if (([lo containsString:@"vip"] || [lo containsString:@"member"]) &&
        ([lo containsString:@"expire"] || [lo containsString:@"end"])) return @"2099-12-31 23:59:59";
    return v;
}

// 付费墙拦截
static IMP gOrigPresent = NULL;
static BOOL zvip_is_paywall(Class c) {
    const char *cn = class_getName(c);
    if (!cn) return NO;
    static const char *kws[] = { "PayWall","Paywall","Purchase","VIPIntro","MemberIntro",
                                 "Renew","Payment","Subscribe" };
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(cn, kws[i])) return YES;
    return NO;
}

static void zvip_presentVC(id self, SEL _cmd, UIViewController *vc, BOOL anim, void (^comp)(void)) {
    void (*orig)(id, SEL, UIViewController *, BOOL, void (^)(void)) = (void *)gOrigPresent;
    if (gEnabled && vc && zvip_is_paywall(object_getClass(vc))) {
        ZLOG("block paywall %s", class_getName(object_getClass(vc)));
        if (comp) comp();
        return;
    }
    orig(self, _cmd, vc, anim, comp);
}

#pragma mark - 入口

static void zvip_install_precise_hooks(void) {
    Class c = objc_getClass("NSJSONSerialization");
    if (c) {
        SEL s1 = @selector(JSONObjectWithData:options:error:);
        SEL s2 = @selector(JSONObjectWithStream:options:error:);
        gOrigJSONObjectWithData = zvip_replace_class(c, s1, (IMP)zvip_JSONObjectWithData);
        gOrigJSONObjectWithStream = zvip_replace_class(c, s2, (IMP)zvip_JSONObjectWithStream);
        ZLOG("json hooks: %p %p", gOrigJSONObjectWithData, gOrigJSONObjectWithStream);
    }
    Class ud = objc_getClass("NSUserDefaults");
    if (ud) {
        gOrig_boolForKey = zvip_replace_instance(ud, @selector(boolForKey:), (IMP)zvip_boolForKey);
        gOrig_objectForKey = zvip_replace_instance(ud, @selector(objectForKey:), (IMP)zvip_objectForKey);
    }
    Class vc = objc_getClass("UIViewController");
    if (vc) {
        gOrigPresent = zvip_replace_instance(vc,
            @selector(presentViewController:animated:completion:), (IMP)zvip_presentVC);
    }
}

__attribute__((constructor))
static void zvip_bootstrap(void) {
    @autoreleasepool {
        zvip_load_config();
        gHookedSELs = [NSMutableSet set];
        if (!gEnabled) { NSLog(@"[ZVIP] disabled"); return; }
        zvip_install_precise_hooks();
        zvip_scan_all_classes();
        for (int i = 1; i <= 3; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 2 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                @autoreleasepool { zvip_scan_all_classes(); }
            });
        }
    }
}
