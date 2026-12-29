// ZuiyouVip.x v3 — 最右 7.5.11 精准 Hook 版
// 根据解密 IPA 静态分析结果（ObjC 元数据 dump）写的精确入口：
//   XCAccount.isVip (Tq)  —— 真正的会员总开关
//   XCAccount.vipModel -> ZYVipModel { status(q), due(NSDate), expire_str, jurisdictionModel.package(q) }
//   ZYVIPManager.canPerformVipTheme / vipThemeVersion —— VIP 主题
//   ZYTabBarController.tabbar_translateToVip / vipThemeDidChange —— 把底栏换成 VIP 样式（图标缺失的元凶）
//   ZYCustomThemeManager.enableVipStyle —— VIP 皮肤开关
//
// 策略：只改「会员状态」，把「VIP 主题/皮肤」全部关掉，避免底栏图标再次消失。

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <string.h>

#define ZLOG(fmt, ...) do { if (gVerbose) NSLog(@"[ZVIP] " fmt, ##__VA_ARGS__); } while (0)

static BOOL gVerbose = YES;
static int  gHookCount = 0;

#pragma mark - 小工具

static IMP zvip_hook_method(const char *clsname, const char *selname, IMP newimp) {
    Class cls = objc_getClass(clsname);
    if (!cls) { ZLOG("miss class %s", clsname); return NULL; }
    SEL sel = sel_registerName(selname);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { ZLOG("miss -[%s %s]", clsname, selname); return NULL; }
    IMP old = method_setImplementation(m, newimp);
    gHookCount++;
    ZLOG("hooked -[%s %s]", clsname, selname);
    return old;
}

static IMP zvip_hook_class_method(const char *clsname, const char *selname, IMP newimp) {
    Class cls = objc_getClass(clsname);
    if (!cls) return NULL;
    SEL sel = sel_registerName(selname);
    Method m = class_getClassMethod(cls, sel);
    if (!m) { ZLOG("miss +[%s %s]", clsname, selname); return NULL; }
    IMP old = method_setImplementation(m, newimp);
    gHookCount++;
    ZLOG("hooked +[%s %s]", clsname, selname);
    return old;
}

#pragma mark - 固定返回值垫片

static long long zvip_ll_1(id self, SEL _cmd) { return 1; }
static long long zvip_ll_max(id self, SEL _cmd) { return 0x7fffffffffffffffLL; }
static BOOL zvip_B_yes(id self, SEL _cmd) { return YES; }
static BOOL zvip_B_no(id self, SEL _cmd) { return NO; }
static void zvip_v_noop(id self, SEL _cmd) {}
static id zvip_str_expire(id self, SEL _cmd) { return @"2099-12-31 23:59:59"; }
static id zvip_far_date(id self, SEL _cmd) { return [NSDate dateWithTimeIntervalSince1970:4102444799.0]; }

#pragma mark - 构造一个假的 ZYVipModel

static id zvip_fake_vip_model(void) {
    static id fake = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class mc = objc_getClass("ZYVipModel");
        if (!mc) { ZLOG("no ZYVipModel class"); return; }
        id m = [[mc alloc] init];
        if (!m) return;

        if ([m respondsToSelector:sel_registerName("setStatus:")])
            ((void (*)(id, SEL, long long))objc_msgSend)(m, sel_registerName("setStatus:"), 1LL);
        if ([m respondsToSelector:sel_registerName("setDue:")])
            ((void (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("setDue:"),
                [NSDate dateWithTimeIntervalSince1970:4102444799.0]);
        if ([m respondsToSelector:sel_registerName("setExpire_str:")])
            ((void (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("setExpire_str:"), @"2099-12-31 23:59:59");

        Class jc = objc_getClass("ZYVIPJurisdictionModel");
        if (jc) {
            id j = [[jc alloc] init];
            if ([j respondsToSelector:sel_registerName("setPackage:")])
                ((void (*)(id, SEL, long long))objc_msgSend)(j, sel_registerName("setPackage:"), 0x7fffffffLL);
            if ([m respondsToSelector:sel_registerName("setJurisdictionModel:")])
                ((void (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("setJurisdictionModel:"), j);
        }
        fake = m;
    });
    return fake;
}

// vipModel 原始 getter 的 IMP
static IMP gOrigVipModel = NULL;

static id zvip_vipModel(id self, SEL _cmd) {
    if (gOrigVipModel) {
        id (*orig)(id, SEL) = (void *)gOrigVipModel;
        id m = orig(self, _cmd);
        if (m) return m;
    }
    return zvip_fake_vip_model();
}

#pragma mark - 安装

static void zvip_install_hooks(void) {
    // 1) 会员总开关
    zvip_hook_method("XCAccount", "isVip", (IMP)zvip_ll_1);

    // 2) vipModel 兜底：服务端没下发时给个假的（status=1，2099 年到期）
    gOrigVipModel = zvip_hook_method("XCAccount", "vipModel", (IMP)zvip_vipModel);
    zvip_hook_method("ZYVipModel", "status", (IMP)zvip_ll_1);
    zvip_hook_method("ZYVipModel", "due", (IMP)zvip_far_date);
    zvip_hook_method("ZYVipModel", "expire_str", (IMP)zvip_str_expire);
    zvip_hook_method("ZYVIPJurisdictionModel", "package", (IMP)zvip_ll_max);

    // 3) 关掉 VIP 主题 / 皮肤（这两步会调用 tabbar_translateToVip 换底栏图标）
    zvip_hook_method("ZYVIPManager", "canPerformVipTheme", (IMP)zvip_B_no);
    zvip_hook_method("ZYCustomThemeManager", "enableVipStyle", (IMP)zvip_B_no);
    zvip_hook_method("ZYCustomThemeManager", "setEnableVipStyle:", (IMP)zvip_v_noop);
    zvip_hook_method("ZYTabBarController", "tabbar_translateToVip", (IMP)zvip_v_noop);
    zvip_hook_method("ZYTabBarController", "vipThemeDidChange", (IMP)zvip_v_noop);
}

__attribute__((constructor))
static void zvip_bootstrap(void) {
    @autoreleasepool {
        zvip_install_hooks();
        ZLOG("v3 ready, hooks=%d", gHookCount);
    }
}
