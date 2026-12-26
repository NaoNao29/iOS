// DYGame 0.0-1 — 抖音反应力挑战助手
// 双指双击呼出悬浮玻璃面板（样式抄 DYGlow 双指面板）；抖音设置页顶部也有入口。
// 功能只有一个开关：绿圈自动点击。目标是抖音小程序/兴趣卡里的小游戏画面，
// 开启后逐帧检测整块屏幕，一出现图里那种亮绿色圆圈，立刻在圆圈中心模拟一次点击。
//
// 检测路径：渲染服务器整屏画面直接扫像素（无录屏弹窗），拿不到时降级窗口快照扫描。
// 不用 ReplayKit：会弹录屏授权，点允许闪退（2026-12-25 真机反馈）。
// 触发是边沿触发：绿圈出现点一次，绿圈不消失绝不重复点，
// 绿圈消失 0.4 秒后重新待命，下一轮再来。

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>

#define DG_PLUGIN_VERSION @"0.0-1"
static NSString *const kDGGreenTapKey = @"DYGameGreenTapEnabled";
static NSString *const kDGClearKey = @"DYGameClearOnLaunch";
static NSString *const kDGChangedNote = @"DYGameSettingsChanged";

// 亮绿色判定（按用户截图取样：绿圈约 RGB 56,234,150，角标 58,255,139；
// 内圈青色约 31,203,203，G≈B 被 G>B+35 排除；红色圈 G 低也被排除）
static inline BOOL DGIsVividGreen(uint8_t r, uint8_t g, uint8_t b) {
    return g > 150 && g > r + 60 && g > b + 35;
}
// 绿圈+角标+辉光约占画面 1.2%；只有角标时约 0.16%。阈值取中间。
static const double kDGTriggerRatio = 0.0035;
static const double kDGRearmRatio = 0.0015;

@interface AWESettingBaseViewController : UIViewController
@end

// ---------- prefs ----------
static BOOL DGGreenTapEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kDGGreenTapKey];
}
// 阶段标记：每一步危险调用前先写进偏好，闪退后下次打开面板能看到卡在哪一步
static void DGMarkStage(NSString *stage) {
    static NSString *last = nil;
    if ([last isEqualToString:stage]) return;
    last = [stage copy];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:stage forKey:@"DYGameStage"];
    [d synchronize]; // 只在阶段变化时写，闪退后标记还在
}
static NSString *DGLastStage(void) {
    return [[NSUserDefaults standardUserDefaults] stringForKey:@"DYGameStage"] ?: @"无";
}
// 启动抖音清除此插件配置（默认开）：清掉 DYGame 全部偏好，唯独保留这个开关
// 本身，不然关掉它下次启动又被清回默认开。残留配置（开关开着）曾让旧版
// 启动即卡死/闪退、装回旧版也闪退，清掉后每次启动都是干净状态。
static BOOL DGClearOnLaunchEnabled(void) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:kDGClearKey];
    return v ? [v boolValue] : YES;
}
static void DGSetClearOnLaunchEnabled(BOOL on) {
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kDGClearKey];
}
static void DGClearAllConfig(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    for (NSString *key in [d dictionaryRepresentation].allKeys)
        if ([key hasPrefix:@"DYGame"] && ![key isEqualToString:kDGClearKey]
            && ![key isEqualToString:@"DYGameStage"])
            [d removeObjectForKey:key];
    [d synchronize];
}
static void DGSetGreenTapEnabled(BOOL on) {
    if (on) DGMarkStage(@"开关打开");
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:kDGGreenTapKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:kDGChangedNote object:nil];
}

// ---------- small helpers ----------
static UIWindow *DGKeyWindow(void) {
    UIWindow *fallback = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.hidden || w.windowLevel != UIWindowLevelNormal) continue;
            if (w.isKeyWindow) return w;
            if (!fallback) fallback = w;
        }
    }
    return fallback;
}
static UIViewController *DGTopViewController(void) {
    UIViewController *vc = DGKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) vc = ((UINavigationController *)vc).topViewController;
    if ([vc isKindOfClass:[UITabBarController class]]) vc = ((UITabBarController *)vc).selectedViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}
static BOOL DGDouyinIsDark(void) {
    Class cls = NSClassFromString(@"AWEUIThemeManager");
    SEL sel = NSSelectorFromString(@"isLightTheme");
    if (cls && [cls respondsToSelector:sel]) return !((BOOL (*)(id, SEL))objc_msgSend)(cls, sel);
    UIWindow *w = DGKeyWindow();
    if (@available(iOS 13.0, *)) return w.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    return YES;
}
static id DGIvarValue(id obj, const char *name) {
    if (!obj) return nil;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    if (!iv) return nil;
    return object_getIvar(obj, iv);
}
// DYGlow 同款液态玻璃（UIGlassEffect 运行时查找，老系统退回深色材质）
static UIVisualEffect *DGLiquidGlassEffect(void) {
    Class gc = NSClassFromString(@"UIGlassEffect");
    SEL sel = NSSelectorFromString(@"effectWithStyle:");
    if (gc && [gc respondsToSelector:sel]) {
        @try {
            id eff = ((id (*)(id, SEL, NSInteger))objc_msgSend)(gc, sel, 0);
            if ([eff isKindOfClass:[UIVisualEffect class]]) return eff;
        } @catch (NSException *e) {}
    }
    return nil;
}
static UIView *DGGlassCardView(CGFloat corner) {
    UIVisualEffect *glass = DGLiquidGlassEffect();
    UIVisualEffectView *bv = [[UIVisualEffectView alloc] initWithEffect:glass ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    bv.layer.cornerRadius = corner;
    if (@available(iOS 13.0, *)) bv.layer.cornerCurve = kCACornerCurveContinuous;
    bv.clipsToBounds = YES;
    UIView *tint = [[UIView alloc] initWithFrame:bv.bounds];
    tint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tint.userInteractionEnabled = NO;
    [bv.contentView addSubview:tint];
    return bv;
}

// ---------- simulated tap ----------
// 先走真触摸合成（KIF 同款私有 API，抖音自己的手势/双击判定都会收到），
// 私有 API 不在时退回 DYGlow 的 DHFavFireTap 路子：直接触发命中视图的
// 点按手势 target/action 或 UIControl 动作。
@interface UITouch (DYGamePrivate)
- (void)_setLocationInWindow:(CGPoint)loc resetPrevious:(BOOL)reset;
- (void)_setPhase:(UITouchPhase)phase;
- (void)_setView:(UIView *)view;
- (void)_setWindow:(UIWindow *)window;
- (void)_setTimestamp:(NSTimeInterval)t;
- (void)_setTapCount:(NSUInteger)c;
- (void)_setIsFirstTouchForView:(BOOL)first;
@end
@interface UIEvent (DYGamePrivate)
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_clearTouches;
- (void)_setTimestamp:(NSTimeInterval)t;
@end
@interface UIApplication (DYGamePrivate)
- (UIEvent *)_touchesEvent;
@end

static BOOL DGFireTapRecognizer(UIView *v) {
    for (NSInteger i = 0; i < 6 && v; i++, v = v.superview) {
        if ([v isKindOfClass:[UIControl class]]) {
            [(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
            return YES;
        }
        for (UIGestureRecognizer *g in v.gestureRecognizers) {
            if (![g isKindOfClass:[UITapGestureRecognizer class]]) continue;
            id targets = DGIvarValue(g, "_targets");
            if (![targets isKindOfClass:[NSArray class]]) continue;
            BOOL fired = NO;
            for (id t in (NSArray *)targets) {
                id target = DGIvarValue(t, "_target");
                Ivar ai = class_getInstanceVariable(object_getClass(t), "_action");
                if (!target || !ai) continue;
                SEL sel = *(SEL *)((uint8_t *)(__bridge void *)t + ivar_getOffset(ai));
                if (!sel || ![target respondsToSelector:sel]) continue;
                ((void (*)(id, SEL, id))objc_msgSend)(target, sel, g);
                fired = YES;
            }
            if (fired) return YES;
        }
    }
    return NO;
}


// iOS 27 没了 _setPhase/_setWindow/_setView，直接写 UITouch 的 ivar
static BOOL DGSetTouchIvar(UITouch *touch, const char *name, void *value) {
    Ivar iv = class_getInstanceVariable([UITouch class], name);
    if (!iv) return NO;
    *(void **)((uint8_t *)(__bridge void *)touch + ivar_getOffset(iv)) = value;
    return YES;
}
static void DGSetupTouch(UITouch *touch, UIWindow *window, UIView *hit, CGPoint point, UITouchPhase phase) {
    if ([touch respondsToSelector:@selector(_setLocationInWindow:resetPrevious:)])
        [touch _setLocationInWindow:point resetPrevious:YES];
    DGSetTouchIvar(touch, "_window", (__bridge void *)window);
    DGSetTouchIvar(touch, "_view", (__bridge void *)hit);
    DGSetTouchIvar(touch, "_responder", (__bridge void *)hit);
    DGSetTouchIvar(touch, "_cachedResponderView", (__bridge void *)hit);
    DGSetTouchIvar(touch, "_warpedIntoView", (__bridge void *)hit);
    DGSetTouchIvar(touch, "_phase", (void *)(intptr_t)phase);
    DGSetTouchIvar(touch, "_touchPhase", (void *)(intptr_t)phase);
    DGSetTouchIvar(touch, "_tapCount", (void *)(intptr_t)1);
    Ivar tiv = class_getInstanceVariable([UITouch class], "_timestamp");
    if (tiv) *(double *)((uint8_t *)(__bridge void *)touch + ivar_getOffset(tiv)) =
        [[NSProcessInfo processInfo] systemUptime];
    Ivar liv = class_getInstanceVariable([UITouch class], "_locationInWindow");
    if (liv) *(CGPoint *)((uint8_t *)(__bridge void *)touch + ivar_getOffset(liv)) = point;
}


// 直接从游戏里改：找到小程序的 WKWebView，在页面里派发触摸/点击事件
static UIView *DGFindWebView(UIView *v, NSInteger depth) {
    if (!v || depth > 16) return nil;
    NSString *cls = NSStringFromClass([v class]);
    if ([cls containsString:@"WKWebView"]) return v;
    if ([v respondsToSelector:@selector(evaluateJavaScript:completionHandler:)]) return v;
    // BDPWebViewPage 里藏着 webView 对象，从 ivar/属性里找
    if ([cls containsString:@"BDPWebViewPage"] || [cls containsString:@"WebViewPage"]) {
        for (NSString *key in @[@"webView", @"_webView", @"wkWebView", @"_wkWebView"]) {
            @try {
                id obj = [v valueForKey:key];
                if (obj && [obj respondsToSelector:@selector(evaluateJavaScript:completionHandler:)])
                    return (UIView *)obj;
            } @catch (NSException *e) {}
        }
        for (Class c = [v class]; c && c != [UIView class]; c = class_getSuperclass(c)) {
            unsigned int n = 0;
            Ivar *ivs = class_copyIvarList(c, &n);
            for (unsigned int i = 0; i < n; i++) {
                const char *type = ivar_getTypeEncoding(ivs[i]);
                if (!type || type[0] != '@') continue;
                id obj = object_getIvar(v, ivs[i]);
                if (obj && [obj respondsToSelector:@selector(evaluateJavaScript:completionHandler:)]) {
                    free(ivs);
                    return (UIView *)obj;
                }
            }
            free(ivs);
        }
    }
    for (UIView *sub in v.subviews) {
        UIView *found = DGFindWebView(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}
static NSString *dgLastJSResult = @"还没执行过JS点击";

// 识别游戏特征：注入页面观察 DOM 变化（文字/class/样式），记录游戏状态怎么变
static NSString *dgDOMProbeResult = @"还没探过页面";
static void DGInjectDOMProbe(UIWindow *window) {
    UIView *web = DGFindWebView(window, 0);
    if (!web) { dgDOMProbeResult = @"注入时没找到游戏页面"; return; }
    NSString *js =
        @"(function(){"
         "if(window.__dgObs)return 'already';"
         "window.__dgLog=[];var t0=Date.now();"
         "function log(s){window.__dgLog.push('+'+(Date.now()-t0)+'ms '+s);"
         "if(window.__dgLog.length>300)window.__dgLog.shift();}"
         "window.__dgObs=new MutationObserver(function(ms){"
         "ms.forEach(function(m){"
         "if(m.type==='characterData'){var t=(m.target.textContent||'').trim();"
         "if(t)log('文字变: '+t.slice(0,40));}"
         "else if(m.type==='attributes'){var el=m.target;"
         "log('属性变 '+m.attributeName+': '+(el.tagName||'')+'.'+((el.className||'')+'').slice(0,60)"
         "+' style='+((el.getAttribute&&el.getAttribute('style'))||'').slice(0,80));}"
         "else if(m.addedNodes.length){m.addedNodes.forEach(function(n){"
         "if(n.nodeType===1)log('新增: '+n.tagName+'.'+((n.className||'')+'').slice(0,60)"
         "+' '+(n.textContent||'').trim().slice(0,40));});}"
         "});});"
         "window.__dgObs.observe(document.body,{subtree:true,childList:true,"
         "characterData:true,attributes:true,attributeFilter:['class','style']});"
         "log('观察开始 url='+location.href);"
         "return 'injected';})()";
    void (^done)(id, NSError *) = ^(id result, NSError *error) {
        dgDOMProbeResult = error ? [NSString stringWithFormat:@"注入出错: %@", error.localizedDescription]
                                 : [NSString stringWithFormat:@"注入结果: %@", result];
    };
    ((void (*)(id, SEL, id, id))objc_msgSend)(web,
        @selector(evaluateJavaScript:completionHandler:), js, done);
}
static void DGReadDOMProbe(UIWindow *window) {
    UIView *web = DGFindWebView(window, 0);
    if (!web) return;
    NSString *js =
        @"(function(){var out=[];"
         "out.push('页面文字: '+(document.body.innerText||'').replace(/\\s+/g,' ').slice(0,300));"
         "out.push('DOM变化记录:');"
         "out.push((window.__dgLog||['(无)']).join('\n'));"
         "return out.join('\n');})()";
    void (^done)(id, NSError *) = ^(id result, NSError *error) {
        if (!error && result) dgDOMProbeResult = [NSString stringWithFormat:@"%@", result];
    };
    ((void (*)(id, SEL, id, id))objc_msgSend)(web,
        @selector(evaluateJavaScript:completionHandler:), js, done);
}

static UIView *DGFindContentView(UIView *v, NSInteger depth) {
    if (!v || depth > 16) return nil;
    if ([NSStringFromClass([v class]) isEqualToString:@"WKContentView"]) return v;
    for (UIView *sub in v.subviews) {
        UIView *found = DGFindContentView(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static NSString *dgLastClickHow = nil;
static NSMutableString *dgRealTouchLog = nil;
static void DGLogRealTouch(NSString *cls, NSString *phase, NSSet *touches) {
    if (!dgRealTouchLog) dgRealTouchLog = [NSMutableString string];
    UITouch *t = touches.anyObject;
    CGPoint p = t ? [t locationInView:t.window] : CGPointZero;
    [dgRealTouchLog appendFormat:@"%@ %@ (%.0f,%.0f) type%ld\n",
        cls, phase, p.x, p.y, (long)(t ? t.type : -1)];
    if (dgRealTouchLog.length > 2000)
        [dgRealTouchLog deleteCharactersInRange:NSMakeRange(0, dgRealTouchLog.length - 2000)];
}
// 探针：记录真手指触摸经过哪些视图，定位游戏真实触摸路径
static void DGInstallTouchProbe(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *name in @[@"WKContentView", @"PlatformCanvasView",
                                 @"BDPKryptonCanvasDrawableView", @"BDPWebViewPage"]) {
            Class cls = NSClassFromString(name);
            if (!cls) continue;
            for (NSString *selName in @[@"touchesBegan:withEvent:", @"touchesEnded:withEvent:"]) {
                SEL sel = NSSelectorFromString(selName);
                Method m = class_getInstanceMethod(cls, sel);
                if (!m) continue;
                IMP orig = method_getImplementation(m);
                NSString *phase = [selName hasPrefix:@"touchesBegan"] ? @"began" : @"ended";
                IMP probe = imp_implementationWithBlock(^(id self_, NSSet *touches, UIEvent *event) {
                    DGLogRealTouch(name, phase, touches);
                    ((void (*)(id, SEL, NSSet *, UIEvent *))orig)(self_, sel, touches, event);
                });
                class_addMethod(cls, sel, probe, method_getTypeEncoding(m));
                Method added = class_getInstanceMethod(cls, sel);
                if (added && method_getImplementation(added) != probe)
                    method_setImplementation(m, probe);
            }
        }
    });
}
static CGPoint dgLastClickPoint = {0, 0};
static NSString *dgLastHitClass = nil;

// 系统级触摸注入（IOHID digitizer），和真手指走同一条系统路径
#include <dlfcn.h>
static NSString *dgHIDStatus = @"还没试过HID";
static BOOL DGHIDTap(CGPoint pointInWindow, CGSize windowSize) {
    typedef void *(*CreateClientFn)(void *);
    typedef void *(*CreateTouchFn)(void *, uint64_t, uint32_t, uint32_t, uint32_t,
                                   double, double, double, double, double,
                                   int, int, uint32_t);
    typedef void (*DispatchFn)(void *, void *);
    static CreateClientFn createClient = NULL;
    static CreateTouchFn createTouch = NULL;
    static DispatchFn dispatchEvent = NULL;
    static void *client = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (!io) { dgHIDStatus = @"IOKit打不开"; return; }
        createClient = (CreateClientFn)dlsym(io, "IOHIDEventSystemClientCreate");
        createTouch = (CreateTouchFn)dlsym(io, "IOHIDEventCreateDigitizerTouchEvent");
        dispatchEvent = (DispatchFn)dlsym(io, "IOHIDEventSystemClientDispatchEvent");
        if (createClient) client = createClient(NULL);
        dgHIDStatus = [NSString stringWithFormat:@"client:%p createTouch:%p dispatch:%p",
                       client, (void *)createTouch, (void *)dispatchEvent];
    });
    if (!client || !createTouch || !dispatchEvent) return NO;
    dgHIDStatus = @"HID已派发";
    double x = pointInWindow.x / MAX(windowSize.width, 1);
    double y = pointInWindow.y / MAX(windowSize.height, 1);
    uint64_t ts = (uint64_t)(CACurrentMediaTime() * 1e9);
    // eventMask: 1=range 2=touch 4=position
    void *down = createTouch(NULL, ts, 0, 2, 3, x, y, 0, 0, 0, 1, 1, 0);
    if (!down) return NO;
    dispatchEvent(client, down);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        uint64_t ts2 = (uint64_t)(CACurrentMediaTime() * 1e9);
        void *up = createTouch(NULL, ts2, 0, 2, 3, x, y, 0, 0, 0, 0, 0, 0);
        if (up) dispatchEvent(client, up);
    });
    return YES;
}

static void DGSimulateTap(CGPoint pointInWindow) {
    UIWindow *window = DGKeyWindow();
    if (!window) return;
    UIView *hit = [window hitTest:pointInWindow withEvent:nil];
    UITouch *touch = [[UITouch alloc] init];
    dgLastClickPoint = pointInWindow;
    dgLastHitClass = hit ? NSStringFromClass([hit class]) : @"无";
    if (DGHIDTap(pointInWindow, window.bounds.size)) {
        dgLastClickHow = @"系统级HID触摸";
        dgLastHitClass = @"HID";
        return;
    }
    UIView *content = DGFindContentView(window, 0);
    UIView *target = content ?: hit;
    if (target && [[UIApplication sharedApplication] respondsToSelector:@selector(_touchesEvent)]) {
        DGSetupTouch(touch, window, target, pointInWindow, UITouchPhaseBegan);
        UIEvent *event = [[UIApplication sharedApplication] _touchesEvent];
        if ([event respondsToSelector:@selector(_setTimestamp:)])
            [event _setTimestamp:[[NSProcessInfo processInfo] systemUptime]];
        if ([event respondsToSelector:@selector(_addTouch:forDelayedDelivery:)])
            [event _addTouch:touch forDelayedDelivery:NO];
        [window sendEvent:event];
        dgLastClickHow = content ? @"窗口事件送WKContentView" : @"窗口事件送命中视图";
        dgLastHitClass = NSStringFromClass([target class]);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DGSetupTouch(touch, window, target, pointInWindow, UITouchPhaseEnded);
            if ([event respondsToSelector:@selector(_setTimestamp:)])
                [event _setTimestamp:[[NSProcessInfo processInfo] systemUptime]];
            [window sendEvent:event];
            if ([event respondsToSelector:@selector(_clearTouches)]) [event _clearTouches];
        });
        return;
    }
    BOOL canSynthesize = [[UIApplication sharedApplication] respondsToSelector:@selector(_touchesEvent)];
    if (canSynthesize && hit) {
        DGSetupTouch(touch, window, hit, pointInWindow, UITouchPhaseBegan);
        UIEvent *event = [[UIApplication sharedApplication] _touchesEvent];
        if ([event respondsToSelector:@selector(_setTimestamp:)])
            [event _setTimestamp:[[NSProcessInfo processInfo] systemUptime]];
        if ([event respondsToSelector:@selector(_addTouch:forDelayedDelivery:)])
            [event _addTouch:touch forDelayedDelivery:NO];
        [window sendEvent:event];
        dgLastClickHow = @"模拟触摸";
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DGSetupTouch(touch, window, hit, pointInWindow, UITouchPhaseEnded);
            if ([event respondsToSelector:@selector(_setTimestamp:)])
                [event _setTimestamp:[[NSProcessInfo processInfo] systemUptime]];
            [window sendEvent:event];
            if ([event respondsToSelector:@selector(_clearTouches)]) [event _clearTouches];
        });
        return;
    }
    // 直送 touchesBegan/Ended 到命中视图
    if (hit) {
        DGSetupTouch(touch, window, hit, pointInWindow, UITouchPhaseBegan);
        NSSet *set = [NSSet setWithObject:touch];
        [hit touchesBegan:set withEvent:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DGSetupTouch(touch, window, hit, pointInWindow, UITouchPhaseEnded);
            [hit touchesEnded:set withEvent:nil];
        });
        dgLastClickHow = @"直送触摸";
        return;
    }
    if (DGFireTapRecognizer(hit)) dgLastClickHow = @"触发点按手势";
    else dgLastClickHow = @"没找到可点的";
}

// ---------- green detector ----------
// 目标是抖音小程序/兴趣卡里的小游戏画面，不是视频，所以检测整块屏幕。
// 不用 ReplayKit（会弹录屏授权，点允许还闪退）。
// 优先用渲染服务器把整块屏幕画进一块 IOSurface 直接扫像素
// （CARenderServerRenderDisplay，游戏画布/WebView/Metal 都在里面，无弹窗）；
// 拿不到时降级为窗口快照缩小扫描。
#import <dlfcn.h>

// 全程记录：开开关起记，绿圈/GO 出现消失、真手指每次触摸都记
static NSMutableString *dgRecordLog = nil;
static NSTimeInterval dgRecordStart = 0;
static double dgCurGreenRatio = 0, dgCurGoRatio = 0;
static double dgScanCostMs = 0, dgScanIntervalMs = 0;
static BOOL dgPrevGreenHit = NO, dgPrevGoHit = NO;
static NSTimeInterval dgLastRatioLogAt = 0;
static void DGRecord(NSString *line) {
    if (!dgRecordStart) return;
    if (!dgRecordLog) dgRecordLog = [NSMutableString string];
    [dgRecordLog appendFormat:@"+%.0fms %@\n",
        (CACurrentMediaTime() - dgRecordStart) * 1000, line];
    if (dgRecordLog.length > 30000)
        [dgRecordLog deleteCharactersInRange:NSMakeRange(0, dgRecordLog.length - 30000)];
}
static void DGInstallRecordProbe(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
        IMP orig = method_getImplementation(m);
        IMP probe = imp_implementationWithBlock(^(UIWindow *self_, UIEvent *event) {
            if (dgRecordStart && event.type == UIEventTypeTouches) {
                for (UITouch *t in event.allTouches) {
                    if (t.phase != UITouchPhaseBegan && t.phase != UITouchPhaseEnded) continue;
                    CGPoint p = [t locationInView:self_];
                    NSMutableString *chain = [NSMutableString string];
                    UIView *v = t.view;
                    for (int i = 0; v && i < 8; i++, v = v.superview)
                        [chain appendFormat:@"%@%@", i ? @" < " : @"", NSStringFromClass([v class])];
                    DGRecord([NSString stringWithFormat:
                        @"真手指%@ (%.0f,%.0f) 绿色%.2f%% GO%.2f%% 点中图层: %@",
                        t.phase == UITouchPhaseBegan ? @"按下" : @"抬起",
                        p.x, p.y, dgCurGreenRatio * 100, dgCurGoRatio * 100, chain]);
                }
            }
            ((void (*)(id, SEL, UIEvent *))orig)(self_, @selector(sendEvent:), event);
        });
        method_setImplementation(m, probe);
    });
}


// 可拖动点击按钮 + 吸色目标颜色（用户 2026-12-26 定）
static void DGSimulateTap(CGPoint pointInWindow);
static BOOL DGTargetColorSet(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"DYGameTargetSet"];
}
static void DGTargetColor(int *r, int *g, int *b) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    *r = (int)[d integerForKey:@"DYGameTargetR"];
    *g = (int)[d integerForKey:@"DYGameTargetG"];
    *b = (int)[d integerForKey:@"DYGameTargetB"];
}
static NSInteger DGClickCount(void) {
    NSInteger n = [[NSUserDefaults standardUserDefaults] integerForKey:@"DYGameClickCount"];
    return n > 0 ? n : 1;
}
static double dgTargetRatio = 0;
static UIWindow *dgButtonWindow = nil;
static CGPoint DGButtonCenter(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    double x = [d doubleForKey:@"DYGameButtonX"], y = [d doubleForKey:@"DYGameButtonY"];
    if (x <= 0 || y <= 0) return CGPointMake(220, 478);
    return CGPointMake(x, y);
}
@interface DGButtonView : UIView
@end
@implementation DGButtonView
- (void)dgPan:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.window];
    CGRect f = self.window.frame;
    f.origin.x += t.x; f.origin.y += t.y;
    self.window.frame = f;
    [g setTranslation:CGPointZero inView:self.window];
    if (g.state == UIGestureRecognizerStateEnded) {
        CGPoint wc = CGPointMake(CGRectGetMidX(f), CGRectGetMidY(f));
        [[NSUserDefaults standardUserDefaults] setDouble:wc.x forKey:@"DYGameButtonX"];
        [[NSUserDefaults standardUserDefaults] setDouble:wc.y forKey:@"DYGameButtonY"];
    }
}
- (void)dgTap {
    CGPoint wc = CGPointMake(CGRectGetMidX(self.window.frame), CGRectGetMidY(self.window.frame));
    DGRecord([NSString stringWithFormat:@"手动点按钮 (%.0f,%.0f)", wc.x, wc.y]);
    DGSimulateTap(wc);
}
@end
static void DGShowButton(BOOL show) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!show) { dgButtonWindow.hidden = YES; return; }
        if (!dgButtonWindow) {
            UIWindowScene *scene = nil;
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes)
                if ([sc isKindOfClass:[UIWindowScene class]]) scene = (UIWindowScene *)sc;
            dgButtonWindow = [[UIWindow alloc] initWithWindowScene:scene];
            CGPoint bc = DGButtonCenter();
            dgButtonWindow.frame = CGRectMake(bc.x - 32, bc.y - 32, 64, 64); // 窗口只有按钮大小，不挡其他地方
            dgButtonWindow.windowLevel = UIWindowLevelAlert + 100; // 最高级
            dgButtonWindow.backgroundColor = [UIColor clearColor];
            DGButtonView *btn = [[DGButtonView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
            btn.backgroundColor = [UIColor colorWithRed:0.16 green:0.85 blue:0.45 alpha:0.85];
            btn.layer.cornerRadius = 32;
            btn.layer.borderWidth = 2;
            btn.layer.borderColor = [UIColor whiteColor].CGColor;
            UILabel *lab = [[UILabel alloc] initWithFrame:btn.bounds];
            lab.text = @"点";
            lab.textAlignment = NSTextAlignmentCenter;
            lab.textColor = [UIColor whiteColor];
            lab.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
            [btn addSubview:lab];
            [btn addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:btn action:@selector(dgPan:)]];
            [btn addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:btn action:@selector(dgTap)]];
            UIViewController *vc = [[UIViewController alloc] init];
            vc.view.backgroundColor = [UIColor clearColor];
            [vc.view addSubview:btn];
            btn.frame = CGRectMake(0, 0, 64, 64);
            dgButtonWindow.rootViewController = vc;
        }
        dgButtonWindow.hidden = NO;
    });
}
// 吸色：全屏覆盖层，点哪吸哪的颜色
static UIWindow *dgPickWindow = nil;
@interface DGPickView : UIView
@end
@implementation DGPickView
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [touches.anyObject locationInView:self];
    dgPickWindow.hidden = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIWindow *window = DGKeyWindow();
        CGSize full = window.bounds.size;
        UIGraphicsBeginImageContextWithOptions(full, NO, 0.25);
        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        CGImageRef cg = img.CGImage;
        if (!cg) return;
        CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(cg));
        if (!data) return;
        NSInteger w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
        NSInteger bpr = CGImageGetBytesPerRow(cg);
        BOOL bgra = (CGImageGetBitmapInfo(cg) & kCGBitmapByteOrderMask) == kCGBitmapByteOrder32Little;
        NSInteger x = MIN(MAX((NSInteger)(p.x / full.width * w), 0), w - 1);
        NSInteger y = MIN(MAX((NSInteger)(p.y / full.height * h), 0), h - 1);
        const uint8_t *px = CFDataGetBytePtr(data) + y * bpr + x * 4;
        int a = px[3];
        int r = bgra ? px[2] : px[0], g = px[1], b = bgra ? px[0] : px[2];
        if (a > 0 && a < 255) { r = MIN(255, r * 255 / a); g = MIN(255, g * 255 / a); b = MIN(255, b * 255 / a); }
        CFRelease(data);
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        [d setInteger:r forKey:@"DYGameTargetR"];
        [d setInteger:g forKey:@"DYGameTargetG"];
        [d setInteger:b forKey:@"DYGameTargetB"];
        [d setBool:YES forKey:@"DYGameTargetSet"];
        DGRecord([NSString stringWithFormat:@"吸色 (%d,%d,%d) 于 (%.0f,%.0f)", r, g, b, p.x, p.y]);
    });
}
@end
static void DGStartPickColor(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!dgPickWindow) {
            UIWindowScene *scene = nil;
            for (UIScene *sc in [UIApplication sharedApplication].connectedScenes)
                if ([sc isKindOfClass:[UIWindowScene class]]) scene = (UIWindowScene *)sc;
            dgPickWindow = [[UIWindow alloc] initWithWindowScene:scene];
            dgPickWindow.windowLevel = UIWindowLevelAlert + 101; // 最高级
            dgPickWindow.backgroundColor = [UIColor colorWithWhite:0 alpha:0.15];
            UIViewController *vc = [[UIViewController alloc] init];
            DGPickView *v = [[DGPickView alloc] initWithFrame:dgPickWindow.bounds];
            v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            UILabel *tip = [[UILabel alloc] initWithFrame:CGRectMake(0, 80, dgPickWindow.bounds.size.width, 30)];
            tip.text = @"点一下要识别的颜色";
            tip.textAlignment = NSTextAlignmentCenter;
            tip.textColor = [UIColor whiteColor];
            tip.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
            [v addSubview:tip];
            vc.view = v;
            dgPickWindow.rootViewController = vc;
        }
        dgPickWindow.hidden = NO;
        [dgPickWindow makeKeyAndVisible];
    });
}

@interface DGDetector : NSObject
+ (instancetype)shared;
- (void)syncEnabled;
@property (atomic, assign) BOOL panelVisible;
@property (nonatomic, readonly) NSString *statusText;
- (NSString *)diagnosticText;
- (UIImage *)diagnosticImage;
@end

@implementation DGDetector {
    CADisplayLink *_link;
    NSTimeInterval _nextScanAt;
    NSTimeInterval _startedAt;
    BOOL _armed;
    NSTimeInterval _greenGoneSince;
    NSInteger _frameTick;
    NSInteger _triggerCount;
    double _lastRatio;
    double _lastGoRatio;
    NSString *_source;
}
+ (instancetype)shared {
    static DGDetector *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[DGDetector alloc] init]; });
    return s;
}
- (instancetype)init {
    self = [super init];
    if (self) {
        _armed = YES;
        _source = @"未启动";
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(syncEnabled) name:kDGChangedNote object:nil];
    }
    return self;
}
- (void)syncEnabled {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (DGGreenTapEnabled()) [self start];
        else [self stop];
    });
}
- (void)start {
    if (_link) return;
    dgRecordLog = [NSMutableString string];
    dgRecordStart = CACurrentMediaTime();
    dgPrevGreenHit = NO; dgPrevGoHit = NO;
    DGRecord(@"开关打开，开始记录");
    DGInjectDOMProbe(DGKeyWindow());
    DGShowButton(YES);
    _armed = YES;
    _greenGoneSince = 0;
    _startedAt = 0; // 关掉面板后第一帧才开始分阶段计时
    DGMarkStage(@"启动检测");
    _source = @"快照扫描";
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    if (@available(iOS 15.0, *)) {
        _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    } else {
        _link.preferredFramesPerSecond = 120;
    }
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)stop {
    DGRecord(@"开关关闭，停止记录");
    DGShowButton(NO);
    dgRecordStart = 0;
    [_link invalidate];
    _link = nil;
    _source = @"已关闭";
}

// 扫描像素：亮绿占比/重心 + 「GO！点它！」文字带（x 30-70%、y 48-58%）
// 亮青白像素占比。bgra=内存顺序。alpha 预乘先还原。
- (void)scanPixels:(const uint8_t *)base width:(NSInteger)w height:(NSInteger)h
       bytesPerRow:(NSInteger)bpr bgra:(BOOL)bgra
       greenRatio:(double *)greenRatio centroid:(CGPoint *)centroid
       goRatio:(double *)goRatio goCentroid:(CGPoint *)goCentroid {
    NSInteger step = MAX(1, w / 220);
    long sampled = 0, green = 0, goSampled = 0, goBright = 0, target = 0, targetSampled = 0;
    CGPoint btnC = DGButtonCenter();
    int tr = 0, tg = 0, tb = 0;
    BOOL targetSet = DGTargetColorSet();
    if (targetSet) DGTargetColor(&tr, &tg, &tb);
    double gx = 0, gy = 0;
    NSInteger minX = w, maxX = 0, minY = h, maxY = 0;
    NSInteger topGX = w / 2, topGY = h; // 最靠上的绿色像素（绿环顶部）
    for (NSInteger y = 0; y < h; y += step) {
        const uint8_t *row = base + y * bpr;
        double fy = h > 0 ? (double)y / h : 0;
        for (NSInteger x = 0; x < w; x += step) {
            const uint8_t *p = row + x * 4;
            int a = p[3];
            int r = bgra ? p[2] : p[0], g = p[1], b = bgra ? p[0] : p[2];
            if (a > 0 && a < 255) { r = MIN(255, r * 255 / a); g = MIN(255, g * 255 / a); b = MIN(255, b * 255 / a); }
            sampled++;
            // 只看按钮位置一小块区域（按钮 64pt 范围）有没有目标颜色
            if (targetSet) {
                double px = (double)x / MAX(w, 1) * 440, py = (double)y / MAX(h, 1) * 956;
                if (fabs(px - btnC.x) < 32 && fabs(py - btnC.y) < 32) {
                    targetSampled++;
                    if (abs(r - tr) < 40 && abs(g - tg) < 40 && abs(b - tb) < 40) target++;
                }
            }
            BOOL inGameBand = fy > 0.185 && fy < 0.62;
            if (inGameBand && DGIsVividGreen((uint8_t)r, (uint8_t)g, (uint8_t)b)) { green++;
                if (x < minX) minX = x; if (x > maxX) maxX = x;
                if (y < minY) minY = y; if (y > maxY) maxY = y;
                if (y < topGY || (y == topGY && llabs(x - w / 2) < llabs(topGX - w / 2))) { topGX = x; topGY = y; } }
            double fx = w > 0 ? (double)x / w : 0;
            if (fx > 0.30 && fx < 0.70 && fy > 0.48 && fy < 0.58) {
                goSampled++;
                // 青白文字：G/B 明显高于 R；反预乘顶格成纯白的背景不算
                if (r > 140 && g > 200 && b > 200 && g > r + 25 && b > r + 25) { goBright++; gx += x; gy += y; }
            }
        }
    }
    dgTargetRatio = targetSampled > 0 ? (double)target / targetSampled : 0;
    if (greenRatio) *greenRatio = sampled > 0 ? (double)green / sampled : 0;
    // 点击点就是绿色本身：最靠上的绿色像素（绿环顶部），用户 2026-12-26 定
    if (centroid) *centroid = green > 0 ? CGPointMake((double)topGX / MAX(w, 1), (double)topGY / MAX(h, 1))
                                        : CGPointMake(0.5, 0.5);
    if (goRatio) *goRatio = goSampled > 0 ? (double)goBright / goSampled : 0;
    if (goCentroid) *goCentroid = goBright > 0 ? CGPointMake((gx / goBright) / MAX(w, 1), (gy / goBright) / MAX(h, 1))
                                               : CGPointMake(0.5, 0.53);
}

// 边沿触发：绿圈出现点一次；不消失绝不重复点；消失 0.4 秒后重新待命。
- (void)handleRatio:(double)ratio centroidInWindow:(CGPoint)point
            goRatio:(double)goRatio goPointInWindow:(CGPoint)goPoint
             source:(NSString *)source {
    _lastRatio = ratio;
    _lastGoRatio = goRatio;
    dgCurGreenRatio = ratio;
    dgCurGoRatio = goRatio;
    // 占比时间线：看绿是渐变出现还是一下跳满（误判定位）
    if (dgRecordStart && (ratio > 0.0005 || goRatio > 0.0005) &&
        CACurrentMediaTime() - dgLastRatioLogAt > 0.05) {
        dgLastRatioLogAt = CACurrentMediaTime();
        DGRecord([NSString stringWithFormat:@"占比 绿色%.2f%% GO%.2f%%",
                  ratio * 100, goRatio * 100]);
    }
    _source = source;
    NSTimeInterval now = CACurrentMediaTime();
    BOOL greenHit = DGTargetColorSet() ? (dgTargetRatio >= 0.05)
                                       : (ratio >= kDGTriggerRatio);
    BOOL goHit = DGTargetColorSet() ? NO : (goRatio >= 0.0012);
    if (greenHit != dgPrevGreenHit) {
        dgPrevGreenHit = greenHit;
        DGRecord([NSString stringWithFormat:@"绿圈%@ 绿色%.2f%% GO%.2f%%",
                  greenHit ? @"出现" : @"消失", ratio * 100, goRatio * 100]);
    }
    if (goHit != dgPrevGoHit) {
        dgPrevGoHit = goHit;
        DGRecord([NSString stringWithFormat:@"GO文字%@ 绿色%.2f%% GO%.2f%%",
                  goHit ? @"出现" : @"消失", ratio * 100, goRatio * 100]);
    }
    // 绿圈与 GO 文字双重保障：任意一个识别到就触发（用户 2026-12-26 定）
    if (greenHit || goHit) {
        if (goHit) point = goPoint;
        if (DGTargetColorSet()) point = DGButtonCenter(); // 按钮位置点击
        _greenGoneSince = 0;
        if (_armed && !self.panelVisible) {
            _armed = NO;
            _triggerCount++;
            DGRecord([NSString stringWithFormat:@"插件自动点击 (%.0f,%.0f) 目标色%.2f%% 共%ld次",
                      point.x, point.y, dgTargetRatio * 100, (long)DGClickCount()]);
            dispatch_async(dispatch_get_main_queue(), ^{
                for (NSInteger i = 0; i < DGClickCount(); i++) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.08 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{ DGSimulateTap(point); });
                }
                UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                [h impactOccurred];
            });
        }
    } else if ((DGTargetColorSet() ? dgTargetRatio < 0.02 : ratio < kDGRearmRatio) && goRatio < 0.0005) {
        if (_greenGoneSince == 0) _greenGoneSince = now;
        else if (now - _greenGoneSince > 0.4) _armed = YES;
    }
}


// 三种截图方式：0=drawViewHierarchy 1=snapshotView+renderInContext 2=window.layer renderInContext
- (UIImage *)captureWindow:(UIWindow *)window method:(NSInteger)method scale:(CGFloat)scale {
    CGSize full = window.bounds.size;
    CGSize small = CGSizeMake(full.width * scale, full.height * scale);
    UIGraphicsImageRendererFormat *fmt = [[UIGraphicsImageRendererFormat alloc] init];
    fmt.scale = 1;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:small format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextSetFillColorWithColor(ctx.CGContext, [UIColor blackColor].CGColor);
        CGContextFillRect(ctx.CGContext, CGRectMake(0, 0, small.width, small.height));
        CGContextScaleCTM(ctx.CGContext, scale, scale);
        if (method == 0) {
            [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
        } else if (method == 1) {
            UIView *snap = [window snapshotViewAfterScreenUpdates:NO];
            if (snap) [snap.layer renderInContext:ctx.CGContext];
        } else {
            [window.layer renderInContext:ctx.CGContext];
        }
    }];
}
- (UIImage *)diagnosticImage {
    UIWindow *window = DGKeyWindow();
    return window ? [self captureWindow:window method:0 scale:0.5] : nil;
}
// 诊断：三种截图方式各扫一遍，报非黑占比、亮绿/宽松绿占比、最绿像素位置和 RGB、
// 画面中心与四角采样 RGB。绿圈在画面上但占比 0 时，看快照里到底有没有游戏画面。
- (NSString *)diagnosticText {
    UIWindow *window = DGKeyWindow();
    if (!window) return @"DYGame 诊断：没有窗口";
    NSMutableString *out = [NSMutableString stringWithFormat:
        @"DYGame 诊断 v%@\n窗口 %.0fx%.0f 开关%@ 阶段%@ 已点击%ld\n",
        DG_PLUGIN_VERSION, window.bounds.size.width, window.bounds.size.height,
        DGGreenTapEnabled() ? @"开" : @"关", DGLastStage(), (long)_triggerCount];
    UITouch *probe = [[UITouch alloc] init];
    [out appendFormat:@"触摸API location:%d phase:%d window:%d view:%d touchesEvent:%d\n",
        [probe respondsToSelector:@selector(_setLocationInWindow:resetPrevious:)],
        [probe respondsToSelector:@selector(_setPhase:)],
        [probe respondsToSelector:@selector(_setWindow:)],
        [probe respondsToSelector:@selector(_setView:)],
        [[UIApplication sharedApplication] respondsToSelector:@selector(_touchesEvent)]];
    unsigned int ivCount = 0;
    Ivar *ivs = class_copyIvarList([UITouch class], &ivCount);
    NSMutableString *ivNames = [NSMutableString string];
    for (unsigned int i = 0; i < ivCount; i++)
        [ivNames appendFormat:@"%s ", ivar_getName(ivs[i])];
    free(ivs);
    [out appendFormat:@"UITouch ivars: %@\n", ivNames];
    UIView *foundWeb = DGFindWebView(window, 0);
    [out appendFormat:@"游戏WebView: %@\n", foundWeb ? NSStringFromClass([foundWeb class]) : @"没找到"];
    [out appendString:@"视图树:\n"];
    {
        NSMutableArray *stack = [NSMutableArray arrayWithObject:@[window, @0]];
        NSInteger shown = 0;
        while (stack.count && shown < 60) {
            NSArray *item = stack.lastObject;
            [stack removeLastObject];
            UIView *v = item[0];
            NSInteger depth = [item[1] integerValue];
            CGRect f = [v convertRect:v.bounds toView:window];
            if (f.size.width > 40 && f.size.height > 40) {
                [out appendFormat:@"%@%@ (%.0f,%.0f %.0fx%.0f)\n",
                    [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0],
                    NSStringFromClass([v class]), f.origin.x, f.origin.y, f.size.width, f.size.height];
                shown++;
            }
            for (UIView *sub in v.subviews.reverseObjectEnumerator)
                [stack addObject:@[sub, @(depth + 1)]];
        }
    }
    [out appendFormat:@"扫描耗时 %.1fms 扫描间隔 %.1fms\n", dgScanCostMs, dgScanIntervalMs];
    [out appendFormat:@"HID状态: %@\n", dgHIDStatus];
    DGReadDOMProbe(window);
    [out appendFormat:@"游戏页面特征:\n%@\n", dgDOMProbeResult];
    [out appendFormat:@"%@\n", dgLastJSResult];
    [out appendFormat:@"真手指触摸记录:\n%@", dgRealTouchLog.length ? dgRealTouchLog : @"(无)\n"];
    [out appendFormat:@"全程记录(开开关起):\n%@", dgRecordLog.length ? dgRecordLog : @"(无，先打开开关再玩一局)\n"];
    [out appendFormat:@"上次点击 (%.0f,%.0f) 方式%@ 命中%@\n",
        dgLastClickPoint.x, dgLastClickPoint.y, dgLastClickHow ?: @"无", dgLastHitClass ?: @"无"];
    NSArray *names = @[@"drawHierarchy", @"snapshotView", @"layerRender"];
    for (NSInteger m = 0; m < 3; m++) {
        UIImage *img = [self captureWindow:window method:m scale:0.25];
        CGImageRef cg = img.CGImage;
        if (!cg) { [out appendFormat:@"%@: 无图\n", names[m]]; continue; }
        CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(cg));
        if (!data) { [out appendFormat:@"%@: 无像素\n", names[m]]; continue; }
        const uint8_t *base = CFDataGetBytePtr(data);
        NSInteger w = (NSInteger)CGImageGetWidth(cg);
        NSInteger h = (NSInteger)CGImageGetHeight(cg);
        NSInteger bpr = (NSInteger)CGImageGetBytesPerRow(cg);
        BOOL bgra = (CGImageGetBitmapInfo(cg) & kCGBitmapByteOrderMask) == kCGBitmapByteOrder32Little;
        long sampled = 0, nonblack = 0, vivid = 0, loose = 0;
        int bestDom = -999; NSInteger bestX = 0, bestY = 0;
        uint8_t bestR = 0, bestG = 0, bestB = 0;
        for (NSInteger y = 0; y < h; y += 2) {
            const uint8_t *row = base + y * bpr;
            for (NSInteger x = 0; x < w; x += 2) {
                const uint8_t *p = row + x * 4;
                int a = p[3];
                int ri = bgra ? p[2] : p[0], gi = p[1], bi = bgra ? p[0] : p[2];
                if (a > 0 && a < 255) { ri = MIN(255, ri * 255 / a); gi = MIN(255, gi * 255 / a); bi = MIN(255, bi * 255 / a); }
                uint8_t r = (uint8_t)ri, g = (uint8_t)gi, b = (uint8_t)bi;
                sampled++;
                if ((int)r + g + b > 60) nonblack++;
                if (DGIsVividGreen(r, g, b)) vivid++;
                if (g > 120 && g > r + 30 && g > b + 15) loose++;
                int dom = (int)g - MAX((int)r, (int)b);
                if (dom > bestDom) { bestDom = dom; bestX = x; bestY = y; bestR = r; bestG = g; bestB = b; }
            }
        }
        // 采样点：中心、上中（圆圈顶部附近）、左上、右上
        NSMutableString *samples = [NSMutableString string];
        double pts[4][2] = {{0.5,0.5},{0.5,0.22},{0.15,0.18},{0.85,0.18}};
        for (int i = 0; i < 4; i++) {
            NSInteger x = MIN(w - 1, (NSInteger)(w * pts[i][0]));
            NSInteger y = MIN(h - 1, (NSInteger)(h * pts[i][1]));
            const uint8_t *p = base + y * bpr + x * 4;
            uint8_t r = bgra ? p[2] : p[0], g = p[1], b = bgra ? p[0] : p[2];
            [samples appendFormat:@" (%.2f,%.2f)=%d,%d,%d,a%d", pts[i][0], pts[i][1], r, g, b, p[3]];
        }
        [out appendFormat:@"%@ %ldx%ld %@ 非黑%.1f%% 亮绿%.3f%% 宽松绿%.3f%% 最绿(%ld,%ld)=%d,%d,%d 优势%d\n采样%@\n",
            names[m], (long)w, (long)h, bgra ? @"BGRA" : @"RGBA",
            sampled ? 100.0 * nonblack / sampled : 0,
            sampled ? 100.0 * vivid / sampled : 0,
            sampled ? 100.0 * loose / sampled : 0,
            (long)(bestX * 4), (long)(bestY * 4), bestR, bestG, bestB, bestDom, samples];
        CFRelease(data);
    }
    return out;
}

// 窗口快照缩小到 1/4 扫描。渲染服务器整屏读画面在签名抖音里一开开关就闪退，已删。
- (void)scanSnapshotDrawOnly:(BOOL)drawOnly {
    UIWindow *window = DGKeyWindow();
    if (!window) return;
    CGSize full = window.bounds.size;
    DGMarkStage(@"窗口快照");
    UIImage *img = [self captureWindow:window method:0 scale:0.25];
    if (drawOnly) { DGMarkStage(@"截图"); return; }
    DGMarkStage(@"扫描");
    CGImageRef cg = img.CGImage;
    if (!cg) return;
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(cg));
    if (!data) return;
    const uint8_t *base = CFDataGetBytePtr(data);
    NSInteger w = (NSInteger)CGImageGetWidth(cg);
    NSInteger h = (NSInteger)CGImageGetHeight(cg);
    NSInteger bpr = (NSInteger)CGImageGetBytesPerRow(cg);
    BOOL bgra = (CGImageGetBitmapInfo(cg) & kCGBitmapByteOrderMask) == kCGBitmapByteOrder32Little;
    double ratio = 0, goRatio = 0;
    CGPoint c = CGPointMake(0.5, 0.5), gc = CGPointMake(0.5, 0.53);
    [self scanPixels:base width:w height:h bytesPerRow:bpr bgra:bgra
          greenRatio:&ratio centroid:&c goRatio:&goRatio goCentroid:&gc];
    CFRelease(data);
    [self handleRatio:ratio
     centroidInWindow:CGPointMake(c.x * full.width, c.y * full.height)
              goRatio:goRatio
      goPointInWindow:CGPointMake(gc.x * full.width, gc.y * full.height)
               source:@"快照扫描"];
    DGMarkStage(@"正常");
}

- (void)tick:(CADisplayLink *)link {
    if (self.panelVisible) return; // 面板开着不检测（面板自己的绿色开关会误判）
    _frameTick++;
    NSTimeInterval now = CACurrentMediaTime();
    if (now < _nextScanAt) return;
    NSTimeInterval t0 = now;
    [self scanSnapshotDrawOnly:NO];
    NSTimeInterval cost = CACurrentMediaTime() - t0;
    dgScanCostMs = cost * 1000;
    _nextScanAt = t0 + MAX(1.0 / 60.0, cost * 2);
    dgScanIntervalMs = (_nextScanAt - t0) * 1000;
}

- (NSString *)statusText {
    if (!DGGreenTapEnabled())
        return [NSString stringWithFormat:@"已关闭 · 上次阶段 %@", DGLastStage()];
    return [NSString stringWithFormat:@"%@ · 绿色 %.2f%% · GO %.2f%% · %@ · 已点击 %ld 次%@ · 阶段 %@",
            _source ?: @"检测中", _lastRatio * 100, _lastGoRatio * 100,
            _armed ? @"待命" : @"本轮已点",
            (long)_triggerCount,
            dgLastClickHow ? [NSString stringWithFormat:@" · %@ (%.0f,%.0f) %@",
                              dgLastClickHow, dgLastClickPoint.x, dgLastClickPoint.y,
                              dgLastHitClass ?: @""] : @"",
            DGLastStage()];
}
@end

// ---------- panel (DYGlow 双指面板同款悬浮玻璃卡) ----------
@interface DGPanelViewController : UIViewController
@end
static __weak DGPanelViewController *dgPanel = nil;

@implementation DGPanelViewController {
    UISwitch *_switch;
    UISwitch *_clearSwitch;
    UILabel *_status;
    NSTimer *_timer;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    if (@available(iOS 13.0, *)) self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    UITapGestureRecognizer *dimTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dgClose)];
    dimTap.delegate = (id<UIGestureRecognizerDelegate>)self;
    [self.view addGestureRecognizer:dimTap];

    CGFloat w = MIN(340, self.view.bounds.size.width - 32);
    UIView *card = DGGlassCardView(28);
    card.tag = 1001;
    [self.view addSubview:card];
    UIView *host = [card isKindOfClass:[UIVisualEffectView class]] ? ((UIVisualEffectView *)card).contentView : card;

    UILabel *title = [[UILabel alloc] init];
    title.text = @"DYGame";
    title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    title.textColor = [UIColor whiteColor];
    [host addSubview:title];
    title.tag = 101;

    UILabel *ver = [[UILabel alloc] init];
    ver.text = [@"v" stringByAppendingString:DG_PLUGIN_VERSION];
    ver.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    ver.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [host addSubview:ver];
    ver.tag = 102;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor = [UIColor colorWithWhite:1 alpha:0.55];
    [close addTarget:self action:@selector(dgClose) forControlEvents:UIControlEventTouchUpInside];
    [host addSubview:close];
    close.tag = 103;

    // 开关行：一块白色 10% 的圆角卡，和 DYGlow 面板里的行同款
    UIView *row = [[UIView alloc] init];
    row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    row.layer.cornerRadius = 16;
    if (@available(iOS 13.0, *)) row.layer.cornerCurve = kCACornerCurveContinuous;
    [host addSubview:row];
    row.tag = 104;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[[UIImage systemImageNamed:@"bolt.circle.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    icon.tintColor = [UIColor colorWithRed:0.22 green:0.92 blue:0.55 alpha:1];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [row addSubview:icon];
    icon.tag = 105;

    UILabel *rowTitle = [[UILabel alloc] init];
    rowTitle.text = @"绿圈自动点击";
    rowTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    rowTitle.textColor = [UIColor whiteColor];
    [row addSubview:rowTitle];
    rowTitle.tag = 106;

    UILabel *rowSub = [[UILabel alloc] init];
    rowSub.text = @"绿圈一出现，立刻点击圆圈中心";
    rowSub.font = [UIFont systemFontOfSize:12];
    rowSub.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [row addSubview:rowSub];
    rowSub.tag = 107;

    _switch = [[UISwitch alloc] init];
    _switch.onTintColor = [UIColor colorWithRed:0.16 green:0.85 blue:0.45 alpha:1];
    [_switch addTarget:self action:@selector(dgSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:_switch];
    _switch.tag = 108;

    UIView *row2 = [[UIView alloc] init];
    row2.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    row2.layer.cornerRadius = 16;
    if (@available(iOS 13.0, *)) row2.layer.cornerCurve = kCACornerCurveContinuous;
    [host addSubview:row2];
    row2.tag = 111;
    UIImageView *icon2 = [[UIImageView alloc] initWithImage:[[UIImage systemImageNamed:@"trash.circle.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    icon2.tintColor = [UIColor colorWithRed:0.35 green:0.65 blue:1 alpha:1];
    icon2.contentMode = UIViewContentModeScaleAspectFit;
    [row2 addSubview:icon2];
    icon2.tag = 112;
    UILabel *row2Title = [[UILabel alloc] init];
    row2Title.text = @"启动抖音清除此插件配置";
    row2Title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    row2Title.textColor = [UIColor whiteColor];
    [row2 addSubview:row2Title];
    row2Title.tag = 113;
    UILabel *row2Sub = [[UILabel alloc] init];
    row2Sub.text = @"每次打开抖音恢复默认，防残留配置闪退";
    row2Sub.font = [UIFont systemFontOfSize:12];
    row2Sub.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [row2 addSubview:row2Sub];
    row2Sub.tag = 114;
    _clearSwitch = [[UISwitch alloc] init];
    _clearSwitch.onTintColor = [UIColor colorWithRed:0.16 green:0.85 blue:0.45 alpha:1];
    [_clearSwitch addTarget:self action:@selector(dgClearSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [row2 addSubview:_clearSwitch];
    _clearSwitch.tag = 115;

    UIView *row3 = [[UIView alloc] init];
    row3.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    row3.layer.cornerRadius = 16;
    [host addSubview:row3];
    row3.tag = 116;
    UIButton *pick = [UIButton buttonWithType:UIButtonTypeSystem];
    [pick setTitle:@"吸色" forState:UIControlStateNormal];
    pick.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [pick setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    pick.backgroundColor = [UIColor colorWithWhite:1 alpha:0.15];
    pick.layer.cornerRadius = 12;
    [pick addTarget:self action:@selector(dgPickColor) forControlEvents:UIControlEventTouchUpInside];
    [row3 addSubview:pick];
    pick.tag = 117;
    UIView *swatch = [[UIView alloc] init];
    swatch.layer.cornerRadius = 8;
    swatch.layer.borderWidth = 1;
    swatch.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.5].CGColor;
    [row3 addSubview:swatch];
    swatch.tag = 118;
    UILabel *countLab = [[UILabel alloc] init];
    countLab.textColor = [UIColor whiteColor];
    countLab.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    countLab.textAlignment = NSTextAlignmentCenter;
    [row3 addSubview:countLab];
    countLab.tag = 119;
    UIButton *minus = [UIButton buttonWithType:UIButtonTypeSystem];
    [minus setTitle:@"−" forState:UIControlStateNormal];
    minus.titleLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    [minus setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [minus addTarget:self action:@selector(dgCountMinus) forControlEvents:UIControlEventTouchUpInside];
    [row3 addSubview:minus];
    minus.tag = 120;
    UIButton *plus = [UIButton buttonWithType:UIButtonTypeSystem];
    [plus setTitle:@"+" forState:UIControlStateNormal];
    plus.titleLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    [plus setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [plus addTarget:self action:@selector(dgCountPlus) forControlEvents:UIControlEventTouchUpInside];
    [row3 addSubview:plus];
    plus.tag = 121;

    _status = [[UILabel alloc] init];
    _status.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    _status.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    _status.numberOfLines = 2;
    _status.userInteractionEnabled = YES;
    [_status addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dgCopyDiagnostic)]];
    [_status addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dgCopyDiagnosticImage:)]];
    [host addSubview:_status];
    _status.tag = 109;

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"点状态行复制诊断 · 长按状态行保存诊断 txt";
    hint.font = [UIFont systemFontOfSize:11];
    hint.textColor = [UIColor colorWithWhite:1 alpha:0.4];
    hint.textAlignment = NSTextAlignmentCenter;
    [host addSubview:hint];
    hint.tag = 110;
    (void)w;
}
- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    CGSize s = self.view.bounds.size;
    CGFloat w = MIN(340, s.width - 32);
    CGFloat h = 410;
    UIView *card = [self.view viewWithTag:1001];
    card.frame = CGRectMake((s.width - w) / 2, (s.height - h) / 2, w, h);
    UIView *host = [card isKindOfClass:[UIVisualEffectView class]] ? ((UIVisualEffectView *)card).contentView : card;
    [host viewWithTag:101].frame = CGRectMake(20, 18, 160, 26);
    [host viewWithTag:102].frame = CGRectMake(20, 46, 120, 16);
    [host viewWithTag:103].frame = CGRectMake(w - 48, 14, 32, 32);
    UIView *row = [host viewWithTag:104];
    row.frame = CGRectMake(16, 78, w - 32, 72);
    [row viewWithTag:105].frame = CGRectMake(14, 22, 28, 28);
    [row viewWithTag:106].frame = CGRectMake(54, 14, w - 32 - 54 - 66, 22);
    [row viewWithTag:107].frame = CGRectMake(54, 38, w - 32 - 54 - 66, 18);
    UISwitch *sw = (UISwitch *)[row viewWithTag:108];
    sw.frame = CGRectMake(w - 32 - 14 - 51, (72 - 31) / 2, 51, 31);
    UIView *row2 = [host viewWithTag:111];
    row2.frame = CGRectMake(16, 162, w - 32, 72);
    [row2 viewWithTag:112].frame = CGRectMake(14, 22, 28, 28);
    [row2 viewWithTag:113].frame = CGRectMake(54, 14, w - 32 - 54 - 66, 22);
    [row2 viewWithTag:114].frame = CGRectMake(54, 38, w - 32 - 54 - 66, 18);
    UISwitch *csw = (UISwitch *)[row2 viewWithTag:115];
    csw.frame = CGRectMake(w - 32 - 14 - 51, (72 - 31) / 2, 51, 31);
    UIView *row3 = [host viewWithTag:116];
    row3.frame = CGRectMake(16, 246, w - 32, 72);
    [row3 viewWithTag:117].frame = CGRectMake(14, 16, 72, 40);
    [row3 viewWithTag:118].frame = CGRectMake(98, 20, 32, 32);
    [row3 viewWithTag:120].frame = CGRectMake(w - 32 - 150, 16, 40, 40);
    [row3 viewWithTag:119].frame = CGRectMake(w - 32 - 110, 16, 70, 40);
    [row3 viewWithTag:121].frame = CGRectMake(w - 32 - 54, 16, 40, 40);
    [host viewWithTag:109].frame = CGRectMake(20, 330, w - 40, 32);
    [host viewWithTag:110].frame = CGRectMake(16, h - 34, w - 32, 18);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    return touch.view == self.view;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [DGDetector shared].panelVisible = YES;
    _switch.on = DGGreenTapEnabled();
    _clearSwitch.on = DGClearOnLaunchEnabled();
    [self dgRefreshStatus];
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(dgRefreshStatus) userInfo:nil repeats:YES];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [DGDetector shared].panelVisible = NO;
    [_timer invalidate];
    _timer = nil;
}
- (void)dgRefreshStatus {
    _status.text = [DGDetector shared].statusText;
    UIView *host = [self.view viewWithTag:1001];
    UIView *inner = [host isKindOfClass:[UIVisualEffectView class]] ? ((UIVisualEffectView *)host).contentView : host;
    UIView *row3 = [inner viewWithTag:116];
    if (row3) {
        int r = 0, g = 0, b = 0;
        DGTargetColor(&r, &g, &b);
        [row3 viewWithTag:118].backgroundColor = DGTargetColorSet()
            ? [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1]
            : [UIColor clearColor];
        ((UILabel *)[row3 viewWithTag:119]).text =
            [NSString stringWithFormat:@"点 %ld 次", (long)DGClickCount()];
    }
    if (_switch.on != DGGreenTapEnabled()) _switch.on = DGGreenTapEnabled();
}
- (void)dgSwitchChanged:(UISwitch *)sw {
    DGSetGreenTapEnabled(sw.on);
    [self dgRefreshStatus];
}
- (void)dgCopyDiagnostic {
    [UIPasteboard generalPasteboard].string = [DGDetector shared].diagnosticText;
    _status.text = @"诊断已复制，粘贴发给闹闹";
}
- (void)dgCopyDiagnosticImage:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    DGReadDOMProbe(DGKeyWindow());
    _status.text = @"正在保存诊断…";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"yyyyMMdd-HHmmss";
        NSString *name = [NSString stringWithFormat:@"DYGame诊断-%@.txt",
                          [fmt stringFromDate:[NSDate date]]];
        NSString *dir = NSSearchPathForDirectoriesInDomains(
            NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *txtPath = [dir stringByAppendingPathComponent:name];
        BOOL ok = [[DGDetector shared].diagnosticText writeToFile:txtPath atomically:YES
                                                         encoding:NSUTF8StringEncoding error:nil];
        _status.text = ok ? [NSString stringWithFormat:@"诊断已保存为 %@", name]
                          : @"诊断保存失败";
        UIActivityViewController *share = [[UIActivityViewController alloc]
            initWithActivityItems:@[[NSURL fileURLWithPath:txtPath]] applicationActivities:nil];
        share.popoverPresentationController.sourceView = _status;
        share.popoverPresentationController.sourceRect = _status.bounds;
        [self presentViewController:share animated:YES completion:nil];
    });
}
- (void)dgPickColor {
    [self dgClose];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ DGStartPickColor(); });
}
- (void)dgCountMinus {
    NSInteger n = MAX(1, DGClickCount() - 1);
    [[NSUserDefaults standardUserDefaults] setInteger:n forKey:@"DYGameClickCount"];
    [self dgRefreshStatus];
}
- (void)dgCountPlus {
    NSInteger n = MIN(20, DGClickCount() + 1);
    [[NSUserDefaults standardUserDefaults] setInteger:n forKey:@"DYGameClickCount"];
    [self dgRefreshStatus];
}
- (void)dgClearSwitchChanged:(UISwitch *)sw {
    DGSetClearOnLaunchEnabled(sw.on);
}
- (void)dgClose {
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

static void DGTogglePanel(void) {
    if (dgPanel) {
        [dgPanel dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    UIViewController *top = DGTopViewController();
    if (!top) return;
    DGPanelViewController *panel = [[DGPanelViewController alloc] init];
    panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
    panel.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    dgPanel = panel;
    [top presentViewController:panel animated:YES completion:nil];
}

// ---------- settings page (from 抖音设置 entry, Douyin look) ----------
@interface DGSettingsViewController : UITableViewController
@end
@implementation DGSettingsViewController {
    NSTimer *_timer;
}
- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"DYGame";
    if (@available(iOS 13.0, *))
        self.overrideUserInterfaceStyle = DGDouyinIsDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [DGDetector shared].panelVisible = YES;
    [self.tableView reloadData];
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(dgTick) userInfo:nil repeats:YES];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [DGDetector shared].panelVisible = NO;
    [_timer invalidate];
    _timer = nil;
}
- (void)dgTick {
    NSIndexPath *ip = [NSIndexPath indexPathForRow:0 inSection:1];
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:ip];
    if (cell) cell.detailTextLabel.text = [DGDetector shared].statusText;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return 2;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开启后逐帧检测屏幕画面，绿圈一出现立刻点击圆圈中心；绿圈不消失不会重复点，消失后自动重新待命。双指双击任意画面也能呼出面板。";
    return [NSString stringWithFormat:@"DYGame v%@", DG_PLUGIN_VERSION];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"dg"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"dg"];
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (indexPath.section == 0) {
        BOOL clearRow = indexPath.row == 1;
        cell.textLabel.text = clearRow ? @"启动抖音清除此插件配置" : @"绿圈自动点击";
        cell.detailTextLabel.text = clearRow ? @"每次打开抖音恢复默认，防残留配置闪退" : @"绿圈一出现，立刻点击圆圈中心";
        cell.imageView.image = [[UIImage systemImageNamed:clearRow ? @"trash.circle.fill" : @"bolt.circle.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        cell.imageView.tintColor = clearRow ? [UIColor colorWithRed:0.35 green:0.65 blue:1 alpha:1]
                                            : [UIColor colorWithRed:0.16 green:0.85 blue:0.45 alpha:1];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.tag = clearRow ? 2 : 1;
        sw.on = clearRow ? DGClearOnLaunchEnabled() : DGGreenTapEnabled();
        sw.onTintColor = [UIColor colorWithRed:0.16 green:0.85 blue:0.45 alpha:1];
        [sw addTarget:self action:@selector(dgSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    } else if (indexPath.row == 0) {
        cell.textLabel.text = @"检测状态";
        cell.detailTextLabel.text = [DGDetector shared].statusText;
        cell.detailTextLabel.numberOfLines = 2;
        cell.imageView.image = nil;
    } else {
        cell.textLabel.text = @"呼出面板";
        cell.detailTextLabel.text = @"双指双击";
        cell.imageView.image = nil;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 1 && indexPath.row == 0) {
        [UIPasteboard generalPasteboard].string = [DGDetector shared].diagnosticText;
        UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
        cell.detailTextLabel.text = @"诊断已复制，粘贴发给闹闹";
    }
}
- (void)dgSwitchChanged:(UISwitch *)sw {
    if (sw.tag == 2) DGSetClearOnLaunchEnabled(sw.on);
    else DGSetGreenTapEnabled(sw.on);
    [self.tableView reloadData];
}
@end

// ---------- settings entry card in 抖音设置 (DYGlow 同款顶部卡片) ----------
@interface DGEntryCard : UIView
@property (nonatomic, weak) UIViewController *dgVC;
@property (nonatomic, strong) UIView *dgCard;
@property (nonatomic, strong) UIImageView *dgIcon;
@property (nonatomic, strong) UILabel *dgTitle;
@property (nonatomic, strong) UILabel *dgValue;
@property (nonatomic, strong) UIImageView *dgChevron;
@property (nonatomic, strong) UIView *dgOldHeader;
@property (nonatomic, assign) CGFloat dgCardX;
@property (nonatomic, assign) CGFloat dgCardH;
@end

static UILabel *DGFirstTextLabel(UIView *v, NSInteger depth) {
    if (!v || depth > 5) return nil;
    if ([v isKindOfClass:[UILabel class]] && ((UILabel *)v).text.length && !v.hidden) return (UILabel *)v;
    for (UIView *sub in v.subviews) {
        UILabel *l = DGFirstTextLabel(sub, depth + 1);
        if (l) return l;
    }
    return nil;
}
static UIColor *DGOpaqueBgOf(UIView *v) {
    for (UIView *cur = v; cur; cur = cur.superview) {
        UIColor *c = cur.backgroundColor;
        if (c && CGColorGetAlpha(c.CGColor) > 0.95) return c;
    }
    return nil;
}

@implementation DGEntryCard
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        UIView *card = [[UIView alloc] init];
        card.layer.cornerRadius = 12;
        if (@available(iOS 13.0, *)) card.layer.cornerCurve = kCACornerCurveContinuous;
        card.clipsToBounds = YES;
        [self addSubview:card];
        self.dgCard = card;
        UIImage *img = [UIImage systemImageNamed:@"gamecontroller.fill"] ?: [UIImage systemImageNamed:@"bolt.circle.fill"];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [card addSubview:icon];
        self.dgIcon = icon;
        UILabel *title = [[UILabel alloc] init];
        title.text = @"DYGame";
        title.font = [UIFont systemFontOfSize:16];
        [card addSubview:title];
        self.dgTitle = title;
        UILabel *value = [[UILabel alloc] init];
        value.font = [UIFont systemFontOfSize:14];
        value.textAlignment = NSTextAlignmentRight;
        value.text = [@"v" stringByAppendingString:DG_PLUGIN_VERSION];
        [card addSubview:value];
        self.dgValue = value;
        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        chevron.contentMode = UIViewContentModeScaleAspectFit;
        [card addSubview:chevron];
        self.dgChevron = chevron;
        UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dgPress:)];
        press.minimumPressDuration = 0;
        [card addGestureRecognizer:press];
        [self dgApplyFallback];
    }
    return self;
}
- (void)dgApplyFallback {
    BOOL dark = DGDouyinIsDark();
    self.dgCard.backgroundColor = dark ? [UIColor colorWithRed:37/255.0 green:39/255.0 blue:51/255.0 alpha:1] : [UIColor whiteColor];
    UIColor *text = dark ? [UIColor colorWithWhite:1 alpha:0.9] : [UIColor colorWithWhite:0.08 alpha:1];
    self.dgTitle.textColor = text;
    self.dgIcon.tintColor = text;
    UIColor *dim = dark ? [UIColor colorWithWhite:1 alpha:0.35] : [UIColor colorWithWhite:0 alpha:0.3];
    self.dgValue.textColor = dim;
    self.dgChevron.tintColor = dim;
}
- (void)dgPress:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        self.dgCard.alpha = 0.6;
    } else if (g.state == UIGestureRecognizerStateEnded) {
        self.dgCard.alpha = 1;
        CGPoint p = [g locationInView:self.dgCard];
        if (CGRectContainsPoint(self.dgCard.bounds, p) && self.dgVC) {
            DGSettingsViewController *vc = [[DGSettingsViewController alloc] init];
            UINavigationController *nav = self.dgVC.navigationController;
            if (nav) [nav pushViewController:vc animated:YES];
            else {
                UINavigationController *modal = [[UINavigationController alloc] initWithRootViewController:vc];
                [DGTopViewController() presentViewController:modal animated:YES completion:nil];
            }
        }
    } else if (g.state == UIGestureRecognizerStateCancelled || g.state == UIGestureRecognizerStateFailed) {
        self.dgCard.alpha = 1;
    }
}
- (void)dgAdoptFromTable:(UITableView *)t {
    if (!t || [t numberOfSections] < 1 || [t numberOfRowsInSection:0] < 1) { [self dgApplyFallback]; return; }
    UITableViewCell *native = [t cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    if (!native) { [self dgApplyFallback]; return; }
    UIView *nc = nil;
    @try { id v = [native valueForKey:@"containerView"]; if ([v isKindOfClass:[UIView class]]) nc = v; } @catch (NSException *e) {}
    if (!nc) for (UIView *sub in native.contentView.subviews) if (!nc || sub.bounds.size.width > nc.bounds.size.width) nc = sub;
    if (!nc || nc.bounds.size.width <= 0) { [self dgApplyFallback]; return; }
    UIColor *bg = DGOpaqueBgOf(nc);
    UILabel *title = DGFirstTextLabel(nc, 0);
    if (!bg || !title) { [self dgApplyFallback]; return; }
    CGRect ncInTable = [nc convertRect:nc.bounds toView:t];
    self.dgCardX = CGRectGetMinX(ncInTable);
    self.dgCardH = CGRectGetHeight(ncInTable);
    self.dgCard.backgroundColor = bg;
    self.dgTitle.textColor = title.textColor;
    self.dgTitle.font = title.font;
    self.dgIcon.tintColor = title.textColor;
    self.dgValue.textColor = [title.textColor colorWithAlphaComponent:0.35];
    self.dgChevron.tintColor = [title.textColor colorWithAlphaComponent:0.35];
    [self setNeedsLayout];
}
- (CGFloat)dgHeightForWidth:(CGFloat)w {
    CGFloat h = (self.dgCardH > 20 ? self.dgCardH : 56) + 14;
    if (self.dgOldHeader) h += self.dgOldHeader.frame.size.height + 4;
    return h;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat x = self.dgCardX > 0 ? self.dgCardX : 16;
    CGFloat h = self.dgCardH > 20 ? self.dgCardH : 56;
    self.dgCard.frame = CGRectMake(x, 10, w - 2 * x, h);
    CGFloat cw = w - 2 * x;
    self.dgIcon.frame = CGRectMake(16, (h - 24) / 2, 24, 24);
    self.dgChevron.frame = CGRectMake(cw - 16 - 8, (h - 14) / 2, 8, 14);
    CGFloat vw = 64;
    self.dgValue.frame = CGRectMake(CGRectGetMinX(self.dgChevron.frame) - 6 - vw, 0, vw, h);
    self.dgTitle.frame = CGRectMake(54, 0, CGRectGetMinX(self.dgValue.frame) - 54 - 8, h);
    if (self.dgOldHeader) {
        CGRect f = self.dgOldHeader.frame;
        f.origin = CGPointMake(0, CGRectGetMaxY(self.dgCard.frame) + 4);
        f.size.width = w;
        self.dgOldHeader.frame = f;
    }
}
@end

static const char kDGEntryKey = 0;
static BOOL dgEntryInstalling = NO;
static void DGSettingsEntryRefresh(UIViewController *vc, UITableView *tableView) {
    if (!vc || !tableView || tableView.bounds.size.width <= 0 || dgEntryInstalling) return;
    DGEntryCard *entry = objc_getAssociatedObject(tableView, &kDGEntryKey);
    // DYGlow 也装了顶部卡时不跟它抢 header（会互相覆盖闪烁），改放列表底部
    UIView *header = tableView.tableHeaderView;
    BOOL headerTakenByOther = header && ![header isKindOfClass:[DGEntryCard class]]
        && [NSStringFromClass([header class]) containsString:@"DHSettingsEntry"];
    if (!entry) {
        entry = [[DGEntryCard alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 70)];
        objc_setAssociatedObject(tableView, &kDGEntryKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!headerTakenByOther && header && header.frame.size.height > 1) {
            entry.dgOldHeader = header;
            [entry addSubview:header];
        }
        __weak UIViewController *wvc = vc;
        __weak UITableView *wt = tableView;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (wvc && wt) DGSettingsEntryRefresh(wvc, wt);
        });
    }
    entry.dgVC = vc;
    [entry dgAdoptFromTable:tableView];
    CGFloat w = tableView.bounds.size.width;
    CGFloat h = [entry dgHeightForWidth:w];
    dgEntryInstalling = YES;
    if (headerTakenByOther) {
        if (tableView.tableFooterView != entry || fabs(entry.frame.size.height - h) > 0.5 || fabs(entry.frame.size.width - w) > 0.5) {
            entry.frame = CGRectMake(0, 0, w, h);
            tableView.tableFooterView = entry;
        }
    } else {
        if (tableView.tableHeaderView != entry || fabs(entry.frame.size.height - h) > 0.5 || fabs(entry.frame.size.width - w) > 0.5) {
            entry.frame = CGRectMake(0, 0, w, h);
            tableView.tableHeaderView = entry;
        }
    }
    dgEntryInstalling = NO;
}

%hook AWESettingBaseViewController
- (void)viewDidLayoutSubviews {
    %orig;
    Class rootCls = NSClassFromString(@"AWESettingsTableViewController");
    if (!rootCls || ![self isMemberOfClass:rootCls]) return;
    UITableView *t = nil;
    @try { id v = [(id)self valueForKey:@"tableView"]; if ([v isKindOfClass:[UITableView class]]) t = v; } @catch (NSException *e) {}
    if (t) DGSettingsEntryRefresh((UIViewController *)self, t);
}
%end

// ---------- two-finger double tap ----------
@interface DGGestureHelper : NSObject <UIGestureRecognizerDelegate>
@end
@implementation DGGestureHelper
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
- (void)dgTwoFingerDoubleTap:(UITapGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateRecognized) DGTogglePanel();
}
@end
static DGGestureHelper *dgGestureHelper = nil;
static const char kDGGestureKey = 0;
static void DGInstallGestureOnWindow(UIWindow *window) {
    if (!window || window.windowLevel != UIWindowLevelNormal) return;
    if (objc_getAssociatedObject(window, &kDGGestureKey)) return;
    objc_setAssociatedObject(window, &kDGGestureKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:dgGestureHelper action:@selector(dgTwoFingerDoubleTap:)];
    tap.numberOfTouchesRequired = 2;
    tap.numberOfTapsRequired = 2;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    tap.delegate = dgGestureHelper;
    [window addGestureRecognizer:tap];
}

%ctor {
    DGInstallTouchProbe();
    DGInstallRecordProbe();
    // 启动抖音清除此插件配置（默认开，面板/设置里可关）：清掉残留配置，
    // 避免开关开着的状态让抖音启动即卡死/闪退。
    if (DGClearOnLaunchEnabled()) DGClearAllConfig();
    dgGestureHelper = [[DGGestureHelper alloc] init];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        if ([n.object isKindOfClass:[UIWindow class]]) DGInstallGestureOnWindow((UIWindow *)n.object);
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) DGInstallGestureOnWindow(w);
        }
        [[DGDetector shared] syncEnabled];
    });
}
