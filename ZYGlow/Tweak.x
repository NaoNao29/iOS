// ZuiyouVip.x v4 — 最右 7.5.11
// 在 v3 精准 hook 基础上：
//   · 新增「悬浮窗设置入口」（拖得动，点开是开关面板）
//   · 新增 -[XCAccountManager vip_prompt] -> nil（隐藏「开通最右会员」横幅）
//   · 新增 -[XCAccountManager checkCanUpdateNickNameWithSuccess:failure:] 直接走 success
//   · 新增 ZYUserVipTableViewModel.isVip / ZYHeadOwnerViewViewModel.hasVipLogo / ZYMessageMemberModel.isVip -> YES
//   · 开关写 NSUserDefaults：zvip_enabled / zvip_hidepromo / zvip_verbose

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>

#define ZLOG(fmt, ...) do { if (gVerbose) NSLog(@"[ZVIP] " fmt, ##__VA_ARGS__); } while (0)

static BOOL gEnabled   = YES;   // 会员状态
static BOOL gHidePromo = YES;   // 隐藏开通会员横幅
static BOOL gVerbose   = YES;
static int  gHookCount = 0;

#pragma mark - 开关存取

static void zvip_load_prefs(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:@"zvip_enabled"])   gEnabled   = [d boolForKey:@"zvip_enabled"];
    if ([d objectForKey:@"zvip_hidepromo"]) gHidePromo = [d boolForKey:@"zvip_hidepromo"];
    if ([d objectForKey:@"zvip_verbose"])   gVerbose   = [d boolForKey:@"zvip_verbose"];
}

static void zvip_save_pref(NSString *key, BOOL v) {
    [[NSUserDefaults standardUserDefaults] setBool:v forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - hook 工具

static IMP zvip_hook(const char *clsname, const char *selname, IMP newimp) {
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

#pragma mark - 固定值垫片

static long long zvip_ll_1(id self, SEL _cmd) { return 1; }
static long long zvip_ll_max(id self, SEL _cmd) { return 0x7fffffffffffffffLL; }
static BOOL zvip_B_yes(id self, SEL _cmd) { return YES; }
static BOOL zvip_B_no(id self, SEL _cmd) { return NO; }
static void zvip_v_noop(id self, SEL _cmd) {}
static id zvip_str_expire(id self, SEL _cmd) { return @"2099-12-31 23:59:59"; }
static id zvip_far_date(id self, SEL _cmd) { return [NSDate dateWithTimeIntervalSince1970:4102444799.0]; }

// isVip：可开关
static IMP gOrigIsVip = NULL;
static long long zvip_isVip(id self, SEL _cmd) {
    if (!gEnabled) {
        long long (*o)(id, SEL) = (void *)gOrigIsVip;
        return o ? o(self, _cmd) : 0;
    }
    return 1;
}

// vip_prompt：可开关（nil = 不显示“开通最右会员”横幅）
static IMP gOrigVipPrompt = NULL;
static id zvip_vip_prompt(id self, SEL _cmd) {
    if (gHidePromo) return nil;
    id (*o)(id, SEL) = (void *)gOrigVipPrompt;
    return o ? o(self, _cmd) : nil;
}

// 修改昵称前的校验：直接放行
static void zvip_checkCanUpdateNickName(id self, SEL _cmd, id success, id failure) {
    ZLOG("checkCanUpdateNickName -> success");
    if (success) ((void (^)(BOOL))success)(YES);
}

#pragma mark - 假 ZYVipModel

static id zvip_fake_vip_model(void) {
    static id fake = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class mc = objc_getClass("ZYVipModel");
        if (!mc) { ZLOG("no ZYVipModel"); return; }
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

static IMP gOrigVipModel = NULL;
static id zvip_vipModel(id self, SEL _cmd) {
    if (gOrigVipModel) {
        id (*o)(id, SEL) = (void *)gOrigVipModel;
        id m = o(self, _cmd);
        if (m) return m;
    }
    return zvip_fake_vip_model();
}

#pragma mark - 悬浮设置窗

@interface ZVIPOverlay : NSObject
@property (nonatomic, strong) UIWindow *win;
@property (nonatomic, strong) UIButton *btn;
@end

static ZVIPOverlay *gOverlay = nil;

@implementation ZVIPOverlay

- (void)showSettings {
    UIWindow *w = self.win;
    UIViewController *vc = w.rootViewController;
    if (!vc) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"ZVIP 设置"
                                                               message:@"最右会员解锁"
                                                        preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *t1 = gEnabled ? @"关闭会员状态" : @"开启会员状态";
    [ac addAction:[UIAlertAction actionWithTitle:t1 style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        gEnabled = !gEnabled;
        zvip_save_pref(@"zvip_enabled", gEnabled);
        NSLog(@"[ZVIP] enabled=%d", gEnabled);
    }]];
    NSString *t2 = gHidePromo ? @"显示「开通会员」横幅" : @"隐藏「开通会员」横幅";
    [ac addAction:[UIAlertAction actionWithTitle:t2 style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        gHidePromo = !gHidePromo;
        zvip_save_pref(@"zvip_hidepromo", gHidePromo);
        NSLog(@"[ZVIP] hidepromo=%d", gHidePromo);
    }]];
    NSString *t3 = gVerbose ? @"关闭日志" : @"开启日志";
    [ac addAction:[UIAlertAction actionWithTitle:t3 style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        gVerbose = !gVerbose;
        zvip_save_pref(@"zvip_verbose", gVerbose);
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.btn.superview];
    CGPoint c = self.btn.center;
    c.x += t.x; c.y += t.y;
    self.btn.center = c;
    [g setTranslation:CGPointZero inView:self.btn.superview];
}

- (void)build {
    UIApplication *app = [UIApplication sharedApplication];
    UIWindowScene *scene = nil;
    for (id s in app.connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]]) { scene = s; break; }
    }
    UIWindow *win = nil;
    if (scene) win = [[UIWindow alloc] initWithWindowScene:scene];
    else       win = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    win.frame = [UIScreen mainScreen].bounds;
    win.windowLevel = UIWindowLevelAlert + 1000;
    win.backgroundColor = [UIColor clearColor];
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = root;

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(16, 160, 44, 44);
    btn.backgroundColor = [UIColor colorWithRed:1.0 green:0.35 blue:0.2 alpha:0.9];
    btn.layer.cornerRadius = 22;
    [btn setTitle:@"VIP" forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [btn addTarget:self action:@selector(showSettings) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [btn addGestureRecognizer:pan];
    [root.view addSubview:btn];

    self.win = win;
    self.btn = btn;
    win.hidden = NO;
}

@end

static void zvip_install_overlay(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gOverlay) return;
        gOverlay = [ZVIPOverlay new];
        [gOverlay build];
        ZLOG("overlay button installed");
    });
}

#pragma mark - 安装

static void zvip_install_hooks(void) {
    // 会员总开关 / 模型
    gOrigIsVip = zvip_hook("XCAccount", "isVip", (IMP)zvip_isVip);
    gOrigVipModel = zvip_hook("XCAccount", "vipModel", (IMP)zvip_vipModel);
    zvip_hook("ZYVipModel", "status", (IMP)zvip_ll_1);
    zvip_hook("ZYVipModel", "due", (IMP)zvip_far_date);
    zvip_hook("ZYVipModel", "expire_str", (IMP)zvip_str_expire);
    zvip_hook("ZYVIPJurisdictionModel", "package", (IMP)zvip_ll_max);

    // 听 VIP 的主题/底栏（保持原样，避免图标丢失）
    zvip_hook("ZYVIPManager", "canPerformVipTheme", (IMP)zvip_B_no);
    zvip_hook("ZYCustomThemeManager", "enableVipStyle", (IMP)zvip_B_no);
    zvip_hook("ZYCustomThemeManager", "setEnableVipStyle:", (IMP)zvip_v_noop);
    zvip_hook("ZYTabBarController", "tabbar_translateToVip", (IMP)zvip_v_noop);
    zvip_hook("ZYTabBarController", "vipThemeDidChange", (IMP)zvip_v_noop);

    // 其他 vip getter
    zvip_hook("ZYUserVipTableViewModel", "isVip", (IMP)zvip_B_yes);
    zvip_hook("ZYHeadOwnerViewViewModel", "hasVipLogo", (IMP)zvip_B_yes);
    zvip_hook("ZYMessageMemberModel", "isVip", (IMP)zvip_B_yes);
    zvip_hook("ZYPostDetailNovelVipCellLayout", "isVIPNovel", (IMP)zvip_B_yes);
    zvip_hook("TBComment", "hasVipEmoji", (IMP)zvip_B_yes);
    zvip_hook("ZYSubReview", "hasVipEmoji", (IMP)zvip_B_yes);

    // 推广横幅 / 昵称校验
    gOrigVipPrompt = zvip_hook("XCAccountManager", "vip_prompt", (IMP)zvip_vip_prompt);
    zvip_hook("XCAccountManager", "checkCanUpdateNickNameWithSuccess:failure:",
              (IMP)zvip_checkCanUpdateNickName);
}

__attribute__((constructor))
static void zvip_bootstrap(void) {
    @autoreleasepool {
        zvip_load_prefs();
        zvip_install_hooks();
        zvip_install_overlay();
        ZLOG("v4 ready, hooks=%d", gHookCount);
    }
}
