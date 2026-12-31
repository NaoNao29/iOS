// ZZGlow 0.0-7 — 转转 12.24.5 搜索结果抓取 + 筛选面板
// Hooks (grounded by static analysis of build 1861):
//   -[ZZNormalRequest startRequestWithSuccess:failure:]   (ZZNormalRequest : ZZBaseRequest)
//       success block = void(^)(id respModel), called only after respCode == 0
//   -[ZZListingAprilViewController viewDidAppear:] / viewWillDisappear:
//   diag only: -[ZZListingAprilViewController reloadListingGoodsWithRespModel:] / addListingGoodsWithRespModel:
//   0.0-2 detail: -[ZZBaseRequest setCompletionBlockWithSuccess:failure:] (success = void(^)(ZZBaseRequest *), used by
//       -startWithCompletionBlockWithSuccess:failure: which ZZGoodsDetailProxy calls for /zz/transfer/getgoodsdetaildata),
//       -[WKWebView evaluateJavaScript:completionHandler:] (bridge payloads), viewDidAppear: of ZZInfoDetailViewController /
//       ZZCreamGoodsDetailViewController / ModuleWebView.ZZWebViewController (DOM text scrape for 机况).
// Plain runtime swizzling (no substrate dependency). All reads are read-only.
#import "ZZShared.h"
#import <objc/runtime.h>
#import <objc/message.h>

static BOOL zz_hook(const char *cls, const char *sel, IMP imp, IMP *orig) {
    NSString *key = [NSString stringWithFormat:@"-[%s %s]", cls, sel];
    Class c = objc_getClass(cls);
    if (!c) { [ZZStore shared].hookStatus[key] = @"类不存在"; return NO; }
    SEL s = sel_registerName(sel);
    Method m = class_getInstanceMethod(c, s);
    if (!m) { [ZZStore shared].hookStatus[key] = @"方法不存在"; return NO; }
    if (class_addMethod(c, s, imp, method_getTypeEncoding(m))) *orig = method_getImplementation(m);
    else *orig = method_setImplementation(m, imp);
    [ZZStore shared].hookStatus[key] = @"OK";
    return YES;
}

static id zz_call(id obj, const char *sel) {
    SEL s = sel_registerName(sel);
    if (!obj || ![obj respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, s);
}

#pragma mark - network capture

static BOOL zz_isSearchRequest(id req) {
    Class want = objc_getClass("ZZListingResponseModel");
    SEL sCls = sel_registerName("respModelClass");
    if (!want || ![req respondsToSelector:sCls]) return NO;
    Class have = ((Class (*)(id, SEL))objc_msgSend)(req, sCls);
    if (have != want) return NO;
    id url = zz_call(req, "requestUrl");
    if (![url isKindOfClass:[NSString class]]) return NO;
    NSString *u = url;
    NSRange q = [u rangeOfString:@"?"];
    if (q.location != NSNotFound) u = [u substringToIndex:q.location];
    return [u hasSuffix:@"/zz/transfer/search"];
}

static void zz_capture(id req) {
    if (!req) return;
    @try {
        id env = zz_call(req, "responseJSONObject");
        id args = zz_call(req, "requestArguments");
        [[ZZStore shared] oneShot:@"search-request" text:[NSString stringWithFormat:@"url=%@ envClass=%@ argsClass=%@",
            zz_call(req, "requestUrl"), NSStringFromClass([env class]), NSStringFromClass([args class])]];
        [[ZZStore shared] ingestArgs:([args isKindOfClass:[NSDictionary class]] ? args : nil) envelope:env];
    } @catch (NSException *e) {
        [[ZZStore shared] log:@"capture exception %@ %@", e.name, e.reason];
    }
}

static id (*orig_start)(id, SEL, id, id);
static id zz_start(id self, SEL _cmd, id success, id failure) {
    id s2 = success;
    @try {
        if (success && zz_isSearchRequest(self)) {
            void (^orig)(id) = success;
            __weak id wreq = self;
            s2 = ^(id model) {
                id req = wreq;
                if ([NSThread isMainThread]) zz_capture(req);
                else dispatch_async(dispatch_get_main_queue(), ^{ zz_capture(req); });
                orig(model);
            };
            [[ZZStore shared] log:@"search request started (wrapped)"];
            // 0.0-7: failure block = void(^)(id errMsg) (grounded: -startRequestWithSuccess:failure: 0x101f3c79c/0x101f3cca4
            // call it with one object: respData errMsg NSString or a constant) → crawler retries the same page with backoff
            if (failure) {
                void (^origF)(id) = failure;
                id f2 = ^(id msg) {
                    @try {
                        NSString *m = [msg isKindOfClass:[NSString class]] ? (NSString *)msg : @"请求失败";
                        void (^note)(void) = ^{ @try { [[ZZCrawler shared] pageFailed:[@"failure: " stringByAppendingString:m]]; } @catch (__unused NSException *e) {} };
                        if ([NSThread isMainThread]) note(); else dispatch_async(dispatch_get_main_queue(), note);
                    } @catch (__unused NSException *e) {}
                    origF(msg);
                };
                return orig_start(self, _cmd, s2, f2);
            }
        }
    } @catch (NSException *e) {
        s2 = success;
        [[ZZStore shared] log:@"wrap exception %@", e.name];
    }
    return orig_start(self, _cmd, s2, failure);
}

#pragma mark - results page lifecycle

static void (*orig_appear)(id, SEL, BOOL);
static void zz_appear(id self, SEL _cmd, BOOL animated) {
    orig_appear(self, _cmd, animated);
    @try { [[ZZPanel shared] listingAppeared:self]; } @catch (NSException *e) { [[ZZStore shared] log:@"appear exception %@", e.name]; }
}

static void (*orig_disappear)(id, SEL, BOOL);
static void zz_disappear(id self, SEL _cmd, BOOL animated) {
    orig_disappear(self, _cmd, animated);
    @try { [[ZZPanel shared] listingDisappeared:self]; } @catch (NSException *e) { [[ZZStore shared] log:@"disappear exception %@", e.name]; }
}

// diag only: which typed path receives pages
static void zz_typedLog(const char *what, id resp) {
    @try {
        id infos = zz_call(resp, "infos");
        [[ZZStore shared] log:@"%s infos=%lu", what, [infos isKindOfClass:[NSArray class]] ? (unsigned long)[(NSArray *)infos count] : 0UL];
    } @catch (__unused NSException *e) {}
}
static void (*orig_reload)(id, SEL, id);
static void zz_reload(id self, SEL _cmd, id resp) { orig_reload(self, _cmd, resp); zz_typedLog("reloadListingGoods", resp); }
static void (*orig_add)(id, SEL, id);
static void zz_add(id self, SEL _cmd, id resp) { orig_add(self, _cmd, resp); zz_typedLog("addListingGoods", resp); }


#pragma mark - detail capture (0.0-2)

static void (*orig_setCompletion)(id, SEL, id, id);
static void zz_setCompletion(id self, SEL _cmd, id success, id failure) {
    id s2 = success;
    if (success) {
        void (^orig)(id) = success;
        __weak id wself = self;
        s2 = ^(id req) {
            @try {
                id r = req ?: wself;
                if ([NSThread isMainThread]) [[ZZDetail shared] requestSucceeded:r];
                else dispatch_async(dispatch_get_main_queue(), ^{ @try { [[ZZDetail shared] requestSucceeded:r]; } @catch (__unused NSException *e) {} });
            } @catch (NSException *e) { [[ZZStore shared] log:@"detail capture exception %@ %@", e.name, e.reason]; }
            orig(req);
        };
    }
    orig_setCompletion(self, _cmd, s2, failure);
}

static void (*orig_evalJS)(id, SEL, id, id);
static void zz_evalJS(id self, SEL _cmd, id js, id handler) {
    @try {
        if ([js isKindOfClass:[NSString class]]) {
            id wv = self; NSString *s = js;
            if ([NSThread isMainThread]) [[ZZDetail shared] scriptEvaluated:s webView:wv];
            else dispatch_async(dispatch_get_main_queue(), ^{ [[ZZDetail shared] scriptEvaluated:s webView:wv]; });
        }
    } @catch (__unused NSException *e) {}
    orig_evalJS(self, _cmd, js, handler);
}

#define ZZ_DETAIL_APPEAR(N) \
static void (*orig_dAppear##N)(id, SEL, BOOL); \
static void zz_dAppear##N(id self, SEL _cmd, BOOL a) { \
    orig_dAppear##N(self, _cmd, a); \
    @try { [[ZZDetail shared] detailVCAppeared:self]; } @catch (NSException *e) { [[ZZStore shared] log:@"detail appear exception %@", e.name]; } \
}
ZZ_DETAIL_APPEAR(1)
ZZ_DETAIL_APPEAR(2)
ZZ_DETAIL_APPEAR(3)

// 0.0-4: inject detail-H5 fetch/XHR discovery hooks into every WKWebView's configuration before it loads.
// The injected WKUserScript self-gates on the detail URL, so non-detail web views are untouched at runtime.
static id (*orig_wkInit)(id, SEL, CGRect, id);
static id zz_wkInit(id self, SEL _cmd, CGRect frame, id config) {
    @try { [[ZZDetail shared] installH5HooksIntoWebViewConfig:config]; } @catch (__unused NSException *e) {}
    return orig_wkInit(self, _cmd, frame, config);
}

static BOOL gWebHooked;
static void zz_installLate(void) {
    if (!gWebHooked && objc_getClass("WKWebView")) {
        gWebHooked = YES;
        zz_hook("WKWebView", "evaluateJavaScript:completionHandler:", (IMP)zz_evalJS, (IMP *)&orig_evalJS);
        zz_hook("WKWebView", "initWithFrame:configuration:", (IMP)zz_wkInit, (IMP *)&orig_wkInit);
    }
}

#pragma mark - anti-tamper launch alert (0.0-4)

// The host shows a UIAlertController on every launch: title 温馨提示 / message "检测到当前 app 存在安全风险,建议到
// Appstore 重新安装" / buttons 继续使用 / 立即退出. Those strings are NOT in the binary or bundle (server/config-driven
// copy), so there is no local method to no-op by string xref — the reliable catch-all is to intercept the presentation.
static void (*orig_present)(id, SEL, id, BOOL, id);
static void zz_present(id self, SEL _cmd, id vc, BOOL animated, id completion) {
    @try {
        if ([vc isKindOfClass:[UIAlertController class]]) {
            UIAlertController *a = (UIAlertController *)vc;
            NSString *t = a.title ?: @"", *m = a.message ?: @"";
            BOOL titleHit = [t rangeOfString:@"温馨提示"].location != NSNotFound;
            BOOL msgHit = [m rangeOfString:@"安全风险"].location != NSNotFound || [m rangeOfString:@"重新安装"].location != NSNotFound;
            if (titleHit && msgHit) {
                [[ZZStore shared] oneShot:@"risk-alert-blocked" text:[NSString stringWithFormat:@"title=%@ | msg=%@", t, m]];
                [[ZZStore shared] log:@"拦截安全风险弹窗 title=%@ msg=%@", t, m];
                if (completion) { void (^cb)(void) = completion; cb(); }
                return;   // suppress: do not present
            }
        }
    } @catch (__unused NSException *e) {}
    orig_present(self, _cmd, vc, animated, completion);
}

#pragma mark - install

// UIKit-level hooks that do not depend on any ZZ class: the anti-tamper alert fires at launch, before the
// listing classes are realized, so these must install immediately and independently of zz_install.
static BOOL gUIHooked;
static void zz_installUI(void) {
    if (gUIHooked || !objc_getClass("UIViewController")) return;
    gUIHooked = YES;
    zz_hook("UIViewController", "presentViewController:animated:completion:", (IMP)zz_present, (IMP *)&orig_present);
    zz_installLate();   // WKWebView hooks (eval + init) — available as soon as WebKit is loaded
}

static BOOL gInstalled;
static void zz_install(void) {
    if (gInstalled) return;
    if (!objc_getClass("ZZNormalRequest") || !objc_getClass("ZZListingAprilViewController")) return;
    gInstalled = YES;
    zz_hook("ZZNormalRequest", "startRequestWithSuccess:failure:", (IMP)zz_start, (IMP *)&orig_start);
    zz_hook("ZZListingAprilViewController", "viewDidAppear:", (IMP)zz_appear, (IMP *)&orig_appear);
    zz_hook("ZZListingAprilViewController", "viewWillDisappear:", (IMP)zz_disappear, (IMP *)&orig_disappear);
    zz_hook("ZZListingAprilViewController", "reloadListingGoodsWithRespModel:", (IMP)zz_reload, (IMP *)&orig_reload);
    zz_hook("ZZListingAprilViewController", "addListingGoodsWithRespModel:", (IMP)zz_add, (IMP *)&orig_add);
    zz_hook("ZZBaseRequest", "setCompletionBlockWithSuccess:failure:", (IMP)zz_setCompletion, (IMP *)&orig_setCompletion);
    zz_hook("ZZInfoDetailViewController", "viewDidAppear:", (IMP)zz_dAppear1, (IMP *)&orig_dAppear1);
    zz_hook("ZZCreamGoodsDetailViewController", "viewDidAppear:", (IMP)zz_dAppear2, (IMP *)&orig_dAppear2);
    zz_hook("_TtC13ModuleWebView19ZZWebViewController", "viewDidAppear:", (IMP)zz_dAppear3, (IMP *)&orig_dAppear3);
    zz_installUI();
    [[ZZStore shared] log:@"hooks installed"];
}

%ctor {
    @autoreleasepool {
        zz_installUI();   // install the alert/web hooks first, regardless of ZZ class availability
        zz_install();
        if (!gInstalled || !gWebHooked || !gUIHooked) {
            [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
                zz_installUI();
                zz_install();
                zz_installLate();
                if (!gInstalled) [ZZStore shared].hookStatus[@"install"] = @"启动后仍找不到目标类";
            }];
        }
    }
}
