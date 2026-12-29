// ZuiyouVip.x  —  最右 App 会员解锁 Tweak
// 目标：iOS 27.x / arm64e / 免越狱（lcsign 注入签名）
// 策略：运行时模糊 Hook（类名+方法名特征扫描）+ 精准 Hook 兜底 + 网络层 JSON 字段改写
// 编译：Theos + 最新 iPhoneOS SDK

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#import <string.h>
#import <stdlib.h>

#define ZLOG(fmt, ...) do { if (gVerbose) NSLog(@"[ZVIP] " fmt, ##__VA_ARGS__); } while (0)

static BOOL gVerbose = YES;
static BOOL gEnabled = YES;

#pragma mark - 配置读取

static BOOL zvip_cfg(const char *key, BOOL def) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:[NSString stringWithUTF8String:key]];
    return v ? [v boolValue] : def;
}

static long long zvip_cfg_int(const char *key, long long def) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:[NSString stringWithUTF8String:key]];
    return v ? [v longLongValue] : def;
}

static void zvip_load_config(void) {
    gEnabled  = zvip_cfg("zvip_enabled", YES);
    gVerbose  = zvip_cfg("zvip_verbose", YES);
}

#pragma mark - 通用返回垫片

// 依据方法返回类型构造「胜利值」，避免类型不匹配导致栈错乱
static BOOL  zvip_ret_YES(id self, SEL _cmd) { return YES; }
static BOOL  zvip_ret_NO(id self, SEL _cmd)  { return NO; }
static char  zvip_ret_c1(id self, SEL _cmd)  { return 1; }
static char  zvip_ret_0x7f(id self, SEL _cmd) { return 0x7f; }
static int   zvip_ret_int1(id self, SEL _cmd) { return 1; }
static int   zvip_ret_intmax(id self, SEL _cmd) { return 0x7fffffff; }
static long  zvip_ret_longmax(id self, SEL _cmd) { return 0x7fffffffffffffffLL; }
static unsigned int  zvip_ret_uintmax(id self, SEL _cmd) { return 0xffffffffU; }
static unsigned long long zvip_ret_ullmax(id self, SEL _cmd) { return 0xffffffffffffffffULL; }
static float zvip_ret_fmax(id self, SEL _cmd) { return 4102444799.0f; }   // 2100-01-01
static double zvip_ret_dmax(id self, SEL _cmd) { return 4102444799.0; }
static id    zvip_ret_fardate(id self, SEL _cmd) {
    return [NSDate dateWithTimeIntervalSince1970:4102444799.0];
}
static NSString *zvip_ret_str(id self, SEL _cmd) {
    return @"2099-12-31 23:59:59";
}

#pragma mark - 名称特征

static BOOL zvip_str_has(const char *s, const char *kw) {
    return s && kw && strstr(s, kw) != NULL;
}

// 类名命中：会员域
static BOOL zvip_class_is_vip_domain(const char *cls) {
    if (!cls) return NO;
    static const char *kws[] = {
        "VIP", "Vip", "vip", "SVIP", "Member", "member", "Privilege", "privilege",
        "Premium", "Right", "right", "Paywall", "Purchase", "Order", "Subscribe",
        "Subscription", "Entitle", "Skin", "Theme", "Bubble", "Medal", "Noble",
        "ZYUser", "Account", "Wallet", "Coin", "Diamond"
    };
    // 排除会造成崩溃/功能异常的类
    static const char *deny[] = {
        "NS", "UI", "Web", "WK", "SK", "AV", "Core", "CA", "MTL", "JS", "CF",
        "RCT", "Flutter", "React", "AF", "SD", "YY", "MJ", "IQ", "HW", "TZ"
    };
    for (size_t i = 0; i < sizeof(deny)/sizeof(deny[0]); i++)
        if (strncmp(cls, deny[i], strlen(deny[i])) == 0) return NO;
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(cls, kws[i])) return YES;
    return NO;
}

// 方法名命中：状态查询类 getter
static BOOL zvip_sel_is_vip_getter(const char *sel) {
    if (!sel) return NO;
    static const char *kws[] = {
        "vip", "Vip", "VIP", "svip", "SVip", "member", "Member", "privilege",
        "Privilege", "premium", "Premium", "noble", "Noble", "entitle", "Entitle"
    };
    static const char *prefixes[] = { "is", "has", "can", "should", "get", "enable", "allow", "need" };
    BOOL hit = NO;
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(sel, kws[i])) { hit = YES; break; }
    if (!hit) return NO;
    // 只处理无参 getter，带参的一律跳过（防止破坏业务逻辑）
    if (strchr(sel, ':')) return NO;
    // 不处理 setter / 释放 / 生命周期
    if (strncmp(sel, "set", 3) == 0) return NO;
    (void)prefixes;
    return YES;
}

// 方法名命中：数值型（等级 / 过期时间 / 权限位）
static BOOL zvip_sel_is_vip_number(const char *sel) {
    if (!sel || strchr(sel, ':')) return NO;
    if (strncmp(sel, "set", 3) == 0) return NO;
    static const char *kws[] = {
        "vipLevel", "vipType", "vipState", "vipStatus", "vipExpire", "vipEnd",
        "vipTime", "privilegeFlag", "rightsFlag", "vipFlag", "memberLevel",
        "memberType", "memberState", "memberExpire", "svipLevel", "nobleLevel",
        "vipDays", "vipRemain"
    };
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(sel, kws[i])) return YES;
    return NO;
}

#pragma mark - 模糊 Hook 引擎

static int gHookCount = 0;

static const char *zvip_ret_type(Method m) {
    const char *enc = method_getTypeEncoding(m);
    return enc ? enc : "";
}

// 针对单个方法选择垫片并替换
static void zvip_patch_method(Class cls, Method m, BOOL isClassMethod) {
    const char *selname = sel_getName(method_getName(m));
    const char *enc = zvip_ret_type(m);
    if (!enc || enc[0] != '@' && enc[0] == '\0') return;

    IMP replacement = NULL;
    char rt = enc[0];

    if (zvip_sel_is_vip_number(selname)) {
        switch (rt) {
            case 'q': case 'l': replacement = (IMP)zvip_ret_longmax; break;   // long long / long
            case 'Q': case 'L': replacement = (IMP)zvip_ret_ullmax; break;
            case 'i': replacement = (IMP)zvip_ret_intmax; break;
            case 'I': replacement = (IMP)zvip_ret_uintmax; break;
            case 'd': replacement = (IMP)zvip_ret_dmax; break;
            case 'f': replacement = (IMP)zvip_ret_fmax; break;
            case 'c': case 'B': replacement = (IMP)zvip_ret_c1; break;
            default: return;
        }
    } else if (zvip_sel_is_vip_getter(selname)) {
        switch (rt) {
            case 'B': case 'c': replacement = (IMP)zvip_ret_YES; break;
            case 'i': replacement = (IMP)zvip_ret_int1; break;
            case 'q': case 'l': replacement = (IMP)zvip_ret_longmax; break;
            case '@': {
                // 返回 NSDate / NSString 的过期时间语义
                if (zvip_str_has(selname, "Expire") || zvip_str_has(selname, "expire") ||
                    zvip_str_has(selname, "End")    || zvip_str_has(selname, "end")    ||
                    zvip_str_has(selname, "Time")   || zvip_str_has(selname, "time")) {
                    char *q = (char *)method_getTypeEncoding(m);
                    if (q && strstr(q, "@\"NSDate\"")) replacement = (IMP)zvip_ret_fardate;
                    else                               replacement = (IMP)zvip_ret_str;
                }
                break;
            }
            default: break;
        }
    }

    if (!replacement) {
        // 兜底：整数型 privilege 位
        return;
    }

    // 去重：同一 (类, SEL) 只替换一次，避免延迟多次扫描重复 Hook
    NSString *key = [NSString stringWithFormat:@"%s|%c%s", class_getName(cls),
                     isClassMethod ? '+' : '-', selname];
    if ([gHookedSELs containsObject:key]) return;
    [gHookedSELs addObject:key];

    if (!isClassMethod) {
        IMP orig = NULL;
        MSHookMessageEx(cls, method_getName(m), replacement, &orig);
    } else {
        Class meta = object_getClass((id)cls);
        MSHookMessageEx(meta, method_getName(m), replacement, NULL);
    }
    gHookCount++;
    ZLOG("patched [%c%s %s] ret=%c", isClassMethod ? '+' : '-', class_getName(cls), selname, rt);
}

static void zvip_scan_class(Class cls) {
    const char *cn = class_getName(cls);
    if (!cn) return;
    if (!zvip_class_is_vip_domain(cn)) return;

    unsigned int n = 0;
    Method *list = class_copyMethodList(cls, &n);
    for (unsigned int i = 0; i < n; i++) {
        Method m = list[i];
        // 跳过 init / dealloc / 带参方法
        const char *s = sel_getName(method_getName(m));
        if (strncmp(s, "init", 4) == 0 || strcmp(s, "dealloc") == 0) continue;
        zvip_patch_method(cls, m, NO);
    }
    free(list);

    Method *clist = class_copyMethodList(object_getClass((id)cls), &n);
    for (unsigned int i = 0; i < n; i++) {
        Method m = clist[i];
        const char *s = sel_getName(method_getName(m));
        if (strncmp(s, "alloc", 5) == 0 || strcmp(s, "class") == 0) continue;
        zvip_patch_method(cls, m, YES);
    }
    free(clist);
}

// 对全 App 已加载类做一次全量扫描（含延迟再扫，覆盖懒加载类）
static void zvip_scan_all_classes(void) {
    int before = gHookCount;
    int num = objc_getClassList(NULL, 0);
    if (num <= 0) return;
    Class *classes = (Class *)malloc(sizeof(Class) * num);
    num = objc_getClassList(classes, num);
    for (int i = 0; i < num; i++) zvip_scan_class(classes[i]);
    free(classes);
    ZLOG("scan done: +%d hooks (total %d)", gHookCount - before, gHookCount);
}

#pragma mark - 网络层：把会员字段改成已开通

static NSArray *zvip_vip_keys(void) {
    static NSArray *a;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        a = @[ @"isVip", @"is_vip", @"vip", @"isVIP", @"vipLevel", @"vip_level",
               @"vipStatus", @"vip_status", @"vipType", @"vip_type",
               @"vipExpire", @"vip_expire", @"vipExpireTime", @"vip_expire_time",
               @"vipEndTime", @"vip_end_time", @"vipDeadline",
               @"isSvip", @"is_svip", @"svip", @"svipLevel",
               @"isMember", @"is_member", @"memberLevel", @"member_level",
               @"memberStatus", @"member_expire", @"memberExpire",
               @"vipFlag", @"vip_flag", @"privilegeFlag", @"privilege_flag",
               @"rights", @"rightsFlag", @"isNoble", @"nobleLevel",
               @"adFree", @"ad_free", @"noAd", @"no_ad", @"isAdFree" ];
    });
    return a;
}

static id zvip_rewrite_json(id obj, int depth) {
    if (depth > 12 || !obj) return obj;
    if ([obj isKindOfClass:[NSDictionary class]] || [obj isKindOfClass:[NSMutableDictionary class]]) {
        NSMutableDictionary *d = [obj isKindOfClass:[NSMutableDictionary class]]
            ? obj : [obj mutableCopy];
        NSArray *keys = zvip_vip_keys();
        NSArray *all = [d allKeys];
        for (id k in all) {
            if (![k isKindOfClass:[NSString class]]) continue;
            id v = d[k];
            NSString *ks = (NSString *)k;
            BOOL keyHit = NO;
            for (NSString *kk in keys) if ([ks caseInsensitiveCompare:kk] == NSOrderedSame) { keyHit = YES; break; }
            // 额外模糊命中：键名里同时出现 vip/svip/member/noble 与 状态词
            NSString *lower = [ks lowercaseString];
            if (!keyHit) {
                BOOL domain = ([lower containsString:@"vip"] || [lower containsString:@"member"] ||
                               [lower containsString:@"noble"] || [lower containsString:@"svip"]);
                BOOL state  = ([lower containsString:@"status"] || [lower containsString:@"state"] ||
                               [lower containsString:@"level"]  || [lower containsString:@"type"]  ||
                               [lower containsString:@"expire"] || [lower containsString:@"end"]   ||
                               [lower containsString:@"flag"]   || [lower containsString:@"right"] ||
                               [lower containsString:@"valid"]  || [lower containsString:@"open"]  ||
                               [lower containsString:@"free"]   || [lower containsString:@"ad"]);
                if (domain && state) keyHit = YES;
            }
            if (keyHit) {
                if ([v isKindOfClass:[NSNumber class]]) {
                    BOOL isBool = CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID();
                    const char *t = [v objCType];
                    if (isBool || (t && (t[0] == 'c' || t[0] == 'B'))) {
                        d[k] = @YES;
                    } else if (lower && ([lower containsString:@"expire"] || [lower containsString:@"time"] ||
                                         [lower containsString:@"end"] || [lower containsString:@"dead"])) {
                        d[k] = @4102444799;      // 2100-01-01
                    } else if ([lower containsString:@"level"] || [lower containsString:@"type"]) {
                        d[k] = @9;
                    } else {
                        d[k] = v;                // 不明语义的数值保持原样，只翻倍开关位
                        if ([v longLongValue] == 0) d[k] = @1;
                    }
                    ZLOG("json fix %@ -> %@", ks, d[k]);
                } else if ([v isKindOfClass:[NSString class]]) {
                    if ([lower containsString:@"time"] || [lower containsString:@"end"] ||
                        [lower containsString:@"expire"]) {
                        d[k] = @"2099-12-31 23:59:59";
                    } else if ([v isEqualToString:@"0"] || [v isEqualToString:@""]) {
                        d[k] = @"1";
                    }
                    ZLOG("json fix %@ -> %@", ks, d[k]);
                }
            } else {
                d[k] = zvip_rewrite_json(v, depth + 1);
            }
        }
        return d;
    }
    if ([obj isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [obj isKindOfClass:[NSMutableArray class]] ? obj : [obj mutableCopy];
        for (NSUInteger i = 0; i < a.count; i++) a[i] = zvip_rewrite_json(a[i], depth + 1);
        return a;
    }
    return obj;
}

#pragma mark - 广告拦截

static BOOL zvip_is_ad_class(const char *cn) {
    if (!cn) return NO;
    if (strstr(cn, "GDT") || strstr(cn, "CSJ") || strstr(cn, "BUAd") ||
        strstr(cn, "KSAd") || strstr(cn, "Pangle") || strstr(cn, "Mintegral") ||
        strstr(cn, "MTG") || strstr(cn, "Sigmob") || strstr(cn, "SwiftAd") ||
        strstr(cn, "AdLoader") || strstr(cn, "AdManager") || strstr(cn, "AdHelper") ||
        strstr(cn, "AdProvider")) return YES;
    return NO;
}

#pragma mark - 精准 Hook（已知入口，类存在才生效）

%hook NSJSONSerialization
+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)opt error:(NSError **)error {
    id r = %orig;
    if (gEnabled && r) return zvip_rewrite_json(r, 0);
    return r;
}
@end

%hook NSUserDefaults
- (id)objectForKey:(NSString *)k {
    id v = %orig;
    // 本地缓存的会员状态
    if (gEnabled && [k isKindOfClass:[NSString class]]) {
        NSString *lower = [k lowercaseString];
        if (([lower containsString:@"vip"] || [lower containsString:@"member"])
            && ([lower containsString:@"expire"] || [lower containsString:@"end"])) {
            return @"2099-12-31 23:59:59";
        }
    }
    return v;
}
- (BOOL)boolForKey:(NSString *)k {
    BOOL v = %orig;
    if (gEnabled && [k isKindOfClass:[NSString class]]) {
        NSString *lower = [k lowercaseString];
        if (([lower containsString:@"vip"] || [lower containsString:@"member"]) &&
            ([lower containsString:@"status"] || [lower containsString:@"valid"] ||
             [lower containsString:@"open"]   || [lower containsString:@"isvip"] ||
             [lower containsString:@"svip"])) return YES;
    }
    return v;
}
@end

// 阻止会员购买页弹出（点了会员入口直接返回）
static BOOL zvip_is_paywall_class(Class c) {
    const char *cn = class_getName(c);
    if (!cn) return NO;
    static const char *kws[] = { "PayWall", "Paywall", "Purchase", "VIPIntro",
                                 "MemberIntro", "Renew", "Payment", "Subscribe" };
    for (size_t i = 0; i < sizeof(kws)/sizeof(kws[0]); i++)
        if (strstr(cn, kws[i])) return YES;
    return NO;
}

%hook UIViewController
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)a completion:(void (^)(void))c {
    if (gEnabled && vc && zvip_is_paywall_class(object_getClass(vc))) {
        ZLOG("block paywall %s", class_getName(object_getClass(vc)));
        if (c) c();
        return;
    }
    %orig;
}
@end

#pragma mark - 入口

static void zvip_bootstrap(void) {
    @autoreleasepool {
        zvip_load_config();
        gHookedSELs = [NSMutableSet set];
        if (!gEnabled) { ZLOG("disabled by prefs"); return; }
        zvip_scan_all_classes();
        // 懒加载类补救：启动后 1s / 3s / 8s 再各扫一次
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @autoreleasepool { zvip_scan_all_classes(); }
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @autoreleasepool { zvip_scan_all_classes(); }
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @autoreleasepool { zvip_scan_all_classes(); zvip_scan_all_classes(); }
        });
    }
}

%ctor {
    zvip_bootstrap();
}
