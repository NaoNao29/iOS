// JumpHelper.m — 微信「跳一跳」自动跳跃注入插件
// 编译为 dylib，经 lcsign 等签名工具注入微信 IPA 后随微信启动。
// 组成：悬浮控制条 + 截图 + 图像识别 + 进程内长按注入。
// 不 Hook 微信内部类/方法，不依赖微信版本号。

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <TargetConditionals.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

#import "JumpDetect.h"
#import "JHTouch.h"

static const CGFloat kJHNormWidth = 375.0;
static const CGFloat kJHDefaultCoeff = 1.45;   // 按压秒 = 距离(375宽归一化) * 系数 / 375
static const CGFloat kJHMinCoeff = 0.60;
static const CGFloat kJHMaxCoeff = 3.00;
static const NSTimeInterval kJHSettleAfterPress = 2.05; // 松手后等落稳+计分（≥2s 吃特殊方块加分）

static NSString *const kJHKeyCoeff   = @"DSHJumpHelper.coeff";
static NSString *const kJHKeyCenterX = @"DSHJumpHelper.centerX";
static NSString *const kJHKeyCenterY = @"DSHJumpHelper.centerY";
static NSString *const kJHKeyVer     = @"DSHJumpHelper.ver";

// v1.1: 位置的语义变了（默认位置改为避开底部 tab bar），旧坐标一律作废。
static const int kJHStateVersion = 2;

#pragma mark - Pass-through overlay

// 关键修复：空白处的触摸要穿过整个 overlay window，落到下面的微信 window。
// 只重写 rootView 的 hitTest 不够 —— UIWindow 自己会兜住全屏触摸，
// 必须在 window 层把“命中自身/根视图”的触摸返回 nil，让 UIApplication
// 继续向低层级 window 找命中目标。
@interface JHOverlayWindow : UIWindow
@end

@implementation JHOverlayWindow

// 命中悬浮条/弹窗就返回它，命中窗口自身或根视图就返回 nil。
// 返回 nil 后 UIApplication 会继续向低层级的微信窗口找命中目标 —— 触摸就穿透了。
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    if (!v) return nil;
    if (v == self) return nil;
    if (self.rootViewController && v == self.rootViewController.view) return nil;
    return v;
}

@end

@interface JHOverlayRootView : UIView
@end

@implementation JHOverlayRootView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    for (UIView *sub in self.subviews) {
        if (!sub.userInteractionEnabled || sub.hidden || sub.alpha < 0.01) continue;
        CGPoint p = [sub convertPoint:point fromView:self];
        UIView *v = [sub hitTest:p withEvent:event];
        if (v) return v;
    }
    return nil;
}
@end

#pragma mark - JHManager

@interface JHManager : NSObject
@property (nonatomic, strong) JHOverlayWindow *overlayWindow;
@property (nonatomic, strong) UIViewController *overlayVC;
@property (nonatomic, strong) UIView *bar;
@property (nonatomic, strong) UIButton *toggleButton;
@property (nonatomic, strong) UIButton *minusButton;
@property (nonatomic, strong) UIButton *plusButton;
@property (nonatomic, strong) UILabel *coeffLabel;
@property (nonatomic, assign) CGFloat coeff;
@property (atomic, assign) BOOL running;
@property (atomic, assign) BOOL touchWarned;
@property (nonatomic, strong) dispatch_queue_t workQueue;
+ (instancetype)shared;
- (void)tryInstall;
@end

@implementation JHManager

+ (instancetype)shared {
    static JHManager *manager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[JHManager alloc] init];
    });
    return manager;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _workQueue = dispatch_queue_create("com.dsh.jumphelper.work", DISPATCH_QUEUE_SERIAL);
        NSUserDefaults *defs = NSUserDefaults.standardUserDefaults;
        if ([defs integerForKey:kJHKeyVer] != kJHStateVersion) {
            [defs removeObjectForKey:kJHKeyCenterX];
            [defs removeObjectForKey:kJHKeyCenterY];
            [defs setInteger:kJHStateVersion forKey:kJHKeyVer];
            [defs synchronize];
        }
        if ([defs objectForKey:kJHKeyCoeff]) {
            _coeff = (CGFloat)[defs doubleForKey:kJHKeyCoeff];
        } else {
            _coeff = kJHDefaultCoeff;
        }
        _coeff = MAX(kJHMinCoeff, MIN(kJHMaxCoeff, _coeff));
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onAppNotification)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onAppNotification)
                                                     name:UIWindowDidBecomeKeyNotification
                                                   object:nil];
    }
    return self;
}

- (void)onAppNotification {
    if (!self.overlayWindow) [self tryInstall];
}

#pragma mark Window / HUD

// 在一组窗口里挑面积最大的普通层级窗口（排除自己的悬浮窗和弹窗层级）。
- (UIWindow *)pickBestWindowFrom:(NSArray<UIWindow *> *)list {
    UIWindow *best = nil;
    CGFloat bestArea = 0;
    for (UIWindow *w in list) {
        if (w == self.overlayWindow) continue;
        if (w.hidden || w.alpha <= 0.01) continue;
        if (w.windowLevel >= UIWindowLevelAlert - 1) continue;
        CGSize s = w.bounds.size;
        CGFloat area = s.width * s.height;
        if (area > bestArea) { bestArea = area; best = w; }
    }
    return best;
}

// 取当前微信主窗口：先看 UIApplication.windows，再按 scene 遍历，最后看 keyWindow。
- (UIWindow *)activeGameWindow {
    UIWindow *best = [self pickBestWindowFrom:UIApplication.sharedApplication.windows];
    if (best) return best;
    if (@available(iOS 13.0, *)) {
        NSMutableArray<UIWindow *> *all = [NSMutableArray array];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            [all addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
        best = [self pickBestWindowFrom:all];
        if (best) return best;
    }
    UIWindow *kw = UIApplication.sharedApplication.keyWindow;
    if (kw && kw != self.overlayWindow && kw.windowLevel < UIWindowLevelAlert - 1) best = kw;
    return best;
}

- (void)tryInstall {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self tryInstall]; });
        return;
    }
    if (self.overlayWindow) return;
    UIWindow *host = [self activeGameWindow];
    if (!host) return;

    JHOverlayWindow *win = nil;
    if (@available(iOS 13.0, *)) {
        if (host.windowScene) win = [[JHOverlayWindow alloc] initWithWindowScene:host.windowScene];
    }
    if (!win) win = [[JHOverlayWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    win.frame = UIScreen.mainScreen.bounds;
    win.windowLevel = UIWindowLevelAlert + 100;
    win.backgroundColor = [UIColor clearColor];
    win.opaque = NO;
    win.rootViewController = nil;

    UIViewController *vc = [[UIViewController alloc] init];
    JHOverlayRootView *root = [[JHOverlayRootView alloc] initWithFrame:win.bounds];
    root.backgroundColor = [UIColor clearColor];
    root.opaque = NO;
    root.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    vc.view = root;
    win.rootViewController = vc;

    self.overlayWindow = win;
    self.overlayVC = vc;
    [win setHidden:NO];
    [self buildHUD];
    [self layoutHUD];
}

- (UIButton *)makeButtonWithTitle:(NSString *)title width:(CGFloat)w fontSize:(CGFloat)fs {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, 0, w, 32);
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:fs weight:UIFontWeightSemibold];
    b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
    b.layer.cornerRadius = 9;
    b.clipsToBounds = YES;
    return b;
}

- (void)buildHUD {
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 208, 40)];
    bar.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.82];
    bar.layer.cornerRadius = 20;
    bar.clipsToBounds = YES;
    bar.userInteractionEnabled = YES;
    self.bar = bar;

    self.toggleButton = [self makeButtonWithTitle:@"自动跳" width:78 fontSize:13];
    [self.toggleButton addTarget:self action:@selector(onToggleTapped) forControlEvents:UIControlEventTouchUpInside];

    self.minusButton = [self makeButtonWithTitle:@"−" width:32 fontSize:20];
    [self.minusButton addTarget:self action:@selector(onMinusTapped) forControlEvents:UIControlEventTouchUpInside];

    self.plusButton = [self makeButtonWithTitle:@"+" width:32 fontSize:20];
    [self.plusButton addTarget:self action:@selector(onPlusTapped) forControlEvents:UIControlEventTouchUpInside];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 42, 32)];
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor whiteColor];
    label.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
    label.userInteractionEnabled = YES;
    label.text = [NSString stringWithFormat:@"%.2f", self.coeff];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                    action:@selector(onCoeffLongPress:)];
    lp.minimumPressDuration = 0.5;
    [label addGestureRecognizer:lp];
    self.coeffLabel = label;

    [bar addSubview:self.toggleButton];
    [bar addSubview:self.minusButton];
    [bar addSubview:self.coeffLabel];
    [bar addSubview:self.plusButton];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    pan.minimumNumberOfTouches = 1;
    pan.maximumNumberOfTouches = 1;
    pan.cancelsTouchesInView = NO;   // 不要让拖动吞掉按钮点击
    [bar addGestureRecognizer:pan];

    [self.overlayVC.view addSubview:bar];
}

- (CGPoint)clampBarCenter:(CGPoint)c {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGFloat hw = self.bar.bounds.size.width / 2.0;
    CGFloat hh = self.bar.bounds.size.height / 2.0;
    CGFloat x = MAX(hw + 6.0, MIN(screen.width - hw - 6.0, c.x));
    CGFloat y = MAX(hh + 24.0, MIN(screen.height - hh - 24.0, c.y));
    return CGPointMake(x, y);
}

- (void)layoutHUD {
    CGFloat x = 6.0, y = 4.0;
    self.toggleButton.frame = CGRectMake(x, y, 78, 32); x += 78 + 4;
    self.minusButton.frame  = CGRectMake(x, y, 32, 32); x += 32 + 4;
    self.coeffLabel.frame   = CGRectMake(x, y, 42, 32); x += 42 + 4;
    self.plusButton.frame   = CGRectMake(x, y, 32, 32); x += 32 + 6;
    self.bar.bounds = CGRectMake(0, 0, x, 40);

    NSUserDefaults *defs = NSUserDefaults.standardUserDefaults;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    // 默认贴顶：识别扫描区是 0.22H~0.62H，条放顶部既不影响识别也不挡底部 tab。
    CGFloat topInset = 44.0;
    if (@available(iOS 11.0, *)) {
        topInset = self.overlayWindow.safeAreaInsets.top;
        if (topInset <= 0) topInset = 44.0;
    }
    CGPoint c = CGPointMake(screen.width / 2.0, topInset + 26.0);
    if ([defs objectForKey:kJHKeyCenterX] && [defs objectForKey:kJHKeyCenterY]) {
        c = CGPointMake((CGFloat)[defs doubleForKey:kJHKeyCenterX],
                        (CGFloat)[defs doubleForKey:kJHKeyCenterY]);
    }
    self.bar.center = [self clampBarCenter:c];
    [self updateHUD];
}

- (void)updateHUD {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self updateHUD]; });
        return;
    }
    if (!self.bar) return;
    self.coeffLabel.text = [NSString stringWithFormat:@"%.2f", self.coeff];
    BOOL run = self.running;
    [self.toggleButton setTitle:(run ? @"停止" : @"自动跳") forState:UIControlStateNormal];
    self.toggleButton.backgroundColor = run
        ? [UIColor colorWithRed:0.85 green:0.20 blue:0.18 alpha:0.96]
        : [UIColor colorWithRed:0.08 green:0.60 blue:0.30 alpha:0.96];
}

#pragma mark HUD actions

- (void)onPan:(UIPanGestureRecognizer *)gr {
    CGPoint t = [gr translationInView:self.overlayWindow];
    if (fabs(t.x) < 3.0 && fabs(t.y) < 3.0) return;   // 小位移视为点击，不拖动
    CGPoint c = CGPointMake(self.bar.center.x + t.x, self.bar.center.y + t.y);
    self.bar.center = [self clampBarCenter:c];
    [gr setTranslation:CGPointZero inView:self.overlayWindow];
    if (gr.state == UIGestureRecognizerStateEnded ||
        gr.state == UIGestureRecognizerStateCancelled ||
        gr.state == UIGestureRecognizerStateFailed) {
        NSUserDefaults *defs = NSUserDefaults.standardUserDefaults;
        [defs setDouble:self.bar.center.x forKey:kJHKeyCenterX];
        [defs setDouble:self.bar.center.y forKey:kJHKeyCenterY];
        [defs synchronize];
    }
}

- (void)persistCoeff {
    NSUserDefaults *defs = NSUserDefaults.standardUserDefaults;
    [defs setDouble:self.coeff forKey:kJHKeyCoeff];
    [defs synchronize];
}

- (void)onMinusTapped {
    if (self.running) return;
    self.coeff = roundf((self.coeff - 0.05f) * 100.0f) / 100.0f;
    if (self.coeff < kJHMinCoeff) self.coeff = kJHMinCoeff;
    [self persistCoeff];
    [self updateHUD];
}

- (void)onPlusTapped {
    if (self.running) return;
    self.coeff = roundf((self.coeff + 0.05f) * 100.0f) / 100.0f;
    if (self.coeff > kJHMaxCoeff) self.coeff = kJHMaxCoeff;
    [self persistCoeff];
    [self updateHUD];
}

- (void)onToggleTapped {
    if (self.running) {
        [self stopAuto];
    } else {
        [self startAuto];
    }
}

#pragma mark Alerts

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self showAlertTitle:title message:message]; });
        return;
    }
    UIViewController *vc = self.overlayVC;
    if (!vc) return;
    if (vc.presentedViewController) {
        [vc.presentedViewController dismissViewControllerAnimated:NO completion:^{
            [self showAlertTitle:title message:message];
        }];
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)stopWithMessage:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL was = self.running;
        self.running = NO;
        [self updateHUD];
        if (was && message.length) [self showAlertTitle:@"自动跳已停止" message:message];
    });
}

#pragma mark Capture & detect

#if !TARGET_OS_SIMULATOR
typedef CGImageRef (*JHGetScreenImageFn)(void);
static UIImage *JHLegacyScreenImage(void) {
    static JHGetScreenImageFn fn = NULL;
    static BOOL tried = NO;
    if (!tried) {
        tried = YES;
        void *h = dlopen("/System/Library/Frameworks/UIKit.framework/UIKit", RTLD_LAZY | RTLD_LOCAL);
        if (h) fn = (JHGetScreenImageFn)dlsym(h, "UIGetScreenImage");
    }
    if (!fn) return nil;
    CGImageRef cg = fn();
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return img;
}
#endif

- (UIImage *)snapshotGameWindow {
    UIWindow *host = [self activeGameWindow];
    if (!host) return nil;

    // 只渲染微信自己的窗口树：悬浮条在另一个 UIWindow 上，不会进画面。
    UIImage *img = nil;
    UIGraphicsBeginImageContextWithOptions(host.bounds.size, NO, UIScreen.mainScreen.scale);
    BOOL ok = [host drawViewHierarchyInRect:host.bounds afterScreenUpdates:YES];
    img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!ok || !img) img = nil;

#if !TARGET_OS_SIMULATOR
    // 兜底走整屏抓图时，抓图前把悬浮窗藏起来，否则悬浮条会被当成棋子/方块。
    if (!img) {
        UIWindow *overlay = self.overlayWindow;
        BOOL wasHidden = overlay.hidden;
        BOOL wasAlpha = overlay.alpha;
        if (overlay) {
            overlay.hidden = YES;
            overlay.alpha = 0.0;
            [overlay layoutIfNeeded];
        }
        img = JHLegacyScreenImage();
        if (overlay) {
            overlay.hidden = wasHidden;
            overlay.alpha = wasAlpha;
        }
    }
#endif
    return img;
}

// 把 UIImage 转成 RGBA8888 后调用 JHDetectRGBA。
- (BOOL)detectImage:(UIImage *)image result:(JHDetectResult *)out {
    if (!image || !out) return NO;
    memset(out, 0, sizeof(*out));
    CGImageRef cg = image.CGImage;
    if (!cg) return NO;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (w < 16 || h < 16) return NO;
    uint8_t *bytes = (uint8_t *)calloc(h, w * 4);
    if (!bytes) return NO;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(bytes, w, h, 8, w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) { free(bytes); return NO; }
    CGContextSetBlendMode(ctx, kCGBlendModeCopy);
    CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), cg);
    CGContextRelease(ctx);
    int ok = 0;
    @synchronized (self) {
        ok = JHDetectRGBA(bytes, (int)w, (int)h, out);
    }
    free(bytes);
    return ok == 1;
}

#pragma mark Debug snapshot

static void JHDrawCross(CGPoint c, CGFloat half, UIColor *color) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(c.x - half, c.y)];
    [p addLineToPoint:CGPointMake(c.x + half, c.y)];
    [p moveToPoint:CGPointMake(c.x, c.y - half)];
    [p addLineToPoint:CGPointMake(c.x, c.y + half)];
    p.lineWidth = 2.0;
    [color setStroke];
    [p stroke];
}

- (void)saveDebugImageFromShot:(UIImage *)shot result:(const JHDetectResult *)res toAlbum:(BOOL)album {
    if (!shot) return;
    CGFloat k = shot.size.width / kJHNormWidth;
    UIGraphicsBeginImageContextWithOptions(shot.size, NO, shot.scale);
    [shot drawAtPoint:CGPointZero];

    NSString *info = @"识别失败";
    if (res && res->ok) {
        NSDictionary *attrs = @{ NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium],
                                 NSForegroundColorAttributeName: [UIColor colorWithRed:1.0 green:0.85 blue:0.1 alpha:1.0] };
        info = [NSString stringWithFormat:@"棋子(%.0f,%.0f) 目标(%.0f,%.0f) 距离%.1f 按压%.3fs 系数%.2f",
                                          res->pieceX, res->pieceY, res->targetX, res->targetY,
                                          res->distance, res->distance * self.coeff / kJHNormWidth, self.coeff];

        UIBezierPath *pb = [UIBezierPath bezierPathWithRect:CGRectMake(res->pieceBoxX * k, res->pieceBoxY * k,
                                                                       res->pieceBoxW * k, res->pieceBoxH * k)];
        pb.lineWidth = 2.0; [[UIColor colorWithRed:1.0 green:0.25 blue:0.25 alpha:1.0] setStroke]; [pb stroke];
        JHDrawCross(CGPointMake(res->pieceX * k, res->pieceY * k), 9.0, [UIColor colorWithRed:1.0 green:0.1 blue:0.1 alpha:1.0]);

        UIBezierPath *tb = [UIBezierPath bezierPathWithRect:CGRectMake(res->targetBoxX * k, res->targetBoxY * k,
                                                                       res->targetBoxW * k, res->targetBoxH * k)];
        tb.lineWidth = 2.0; [[UIColor colorWithRed:0.3 green:0.6 blue:1.0 alpha:1.0] setStroke]; [tb stroke];
        JHDrawCross(CGPointMake(res->targetX * k, res->targetY * k), 9.0, [UIColor colorWithRed:0.1 green:0.9 blue:0.2 alpha:1.0]);

        UIBezierPath *ln = [UIBezierPath bezierPath];
        [ln moveToPoint:CGPointMake(res->pieceX * k, res->pieceY * k)];
        [ln addLineToPoint:CGPointMake(res->targetX * k, res->targetY * k)];
        ln.lineWidth = 2.0; [[UIColor colorWithRed:1.0 green:0.8 blue:0.1 alpha:1.0] setStroke]; [ln stroke];

        [info drawAtPoint:CGPointMake(10, 10) withAttributes:attrs];
    } else {
        NSDictionary *attrs = @{ NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
                                 NSForegroundColorAttributeName: [UIColor colorWithRed:1.0 green:0.3 blue:0.2 alpha:1.0] };
        [info drawAtPoint:CGPointMake(10, 10) withAttributes:attrs];
    }

    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!out) return;

    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (dir.length) {
        NSString *path = [dir stringByAppendingPathComponent:@"JumpHelper_debug.png"];
        [UIImagePNGRepresentation(out) writeToFile:path atomically:YES];
    }

    if (album) {
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *usage = [bundle objectForInfoDictionaryKey:@"NSPhotoLibraryAddUsageDescription"];
        if (!usage) usage = [bundle objectForInfoDictionaryKey:@"NSPhotoLibraryUsageDescription"];
        if (usage.length) UIImageWriteToSavedPhotosAlbum(out, nil, nil, nil);
    }
}

- (void)onCoeffLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    if (self.running) {
        [self showAlertTitle:@"先停止自动跳" message:@"自动跳进行中，停止后再保存调试截图。"];
        return;
    }
    UIWindow *host = [self activeGameWindow];
    if (!host) {
        [self showAlertTitle:@"保存失败" message:@"当前没有可用的微信画面。"];
        return;
    }
    UIImage *shot = [self snapshotGameWindow];
    if (!shot) {
        [self showAlertTitle:@"保存失败" message:@"截取微信画面失败。"];
        return;
    }
    JHDetectResult res;
    memset(&res, 0, sizeof(res));
    BOOL ok = [self detectImage:shot result:&res];
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *usage = [bundle objectForInfoDictionaryKey:@"NSPhotoLibraryAddUsageDescription"];
    if (!usage) usage = [bundle objectForInfoDictionaryKey:@"NSPhotoLibraryUsageDescription"];
    BOOL toAlbum = usage.length > 0;
    [self saveDebugImageFromShot:shot result:(ok ? &res : NULL) toAlbum:toAlbum];

    NSMutableString *msg = [NSMutableString string];
    if (ok) {
        [msg appendFormat:@"棋子(%.1f,%.1f) 目标(%.1f,%.1f)\n距离 %.1f，按压 %.3f 秒\n系数 %.2f",
                          res.pieceX, res.pieceY, res.targetX, res.targetY, res.distance,
                          res.distance * self.coeff / kJHNormWidth, self.coeff];
    } else {
        [msg appendString:@"没有识别到棋子和目标。\n请停在跳一跳静止画面再试。"];
    }
    [msg appendFormat:@"\n%@", toAlbum ? @"截图已存到相册「最近项目」" : @"截图已存到 Documents/JumpHelper_debug.png"];
    [msg appendFormat:@"\n\n触摸注入：%@", [JHTouch isAvailable] ? @"可用" : @"不可用"];
    [self showAlertTitle:(ok ? @"调试截图已保存" : @"识别失败") message:msg];
}

#pragma mark Auto jump

- (void)startAuto {
    if (self.running) return;
    if (![JHTouch isAvailable]) {
        [self showAlertTitle:@"触摸注入不可用"
                      message:[NSString stringWithFormat:
                               @"系统里缺少必需的私有接口：\n\n%@\n\n请把这段内容发回给开发者。",
                               [JHTouch diagnostics]]];
        return;
    }
    if (![self activeGameWindow]) {
        [self showAlertTitle:@"无法开始" message:@"没有找到微信窗口。"];
        return;
    }
    self.running = YES;
    [self updateHUD];
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.workQueue, ^{
        [weakSelf runLoop];
    });
}

- (void)stopAuto {
    self.running = NO;
    [self updateHUD];
}

- (void)runLoop {
    int failures = 0;
    int noMoveStreak = 0;
    JHDetectResult lastRes;
    memset(&lastRes, 0, sizeof(lastRes));
    BOOL haveLast = NO;
    [NSThread sleepForTimeInterval:0.35]; // 让用户把手指从悬浮条上移开
    while (self.running) {
        @autoreleasepool {
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
                [NSThread sleepForTimeInterval:0.4];
                continue;
            }

            __block UIImage *shot = nil;
            dispatch_sync(dispatch_get_main_queue(), ^{
                shot = [self snapshotGameWindow];
            });
            if (!shot) {
                failures++;
                if (failures >= 4) {
                    [self stopWithMessage:@"截不到微信画面，已停止。"];
                    break;
                }
                [NSThread sleepForTimeInterval:0.25];
                continue;
            }

            JHDetectResult res;
            memset(&res, 0, sizeof(res));
            BOOL ok = [self detectImage:shot result:&res];
            if (!ok) {
                failures++;
                if (failures == 2) {
                    [self saveDebugImageFromShot:shot result:NULL toAlbum:NO];
                }
                if (failures >= 4) {
                    [self stopWithMessage:@"连续识别失败，已停止。\n停在跳一跳静止画面后，长按系数（如 1.45）可保存调试图到相册检查。"];
                    break;
                }
                [NSThread sleepForTimeInterval:0.35];
                continue;
            }
            failures = 0;

            // 上一跳如果按了却没动，说明合成事件没被接收；连续两次就停下来报错，
            // 免得用户以为在跑其实白发。
            if (haveLast) {
                BOOL moved = fabs(res.pieceX - lastRes.pieceX) > 3.0 ||
                             fabs(res.pieceY - lastRes.pieceY) > 3.0;
                if (!moved) {
                    noMoveStreak++;
                } else {
                    noMoveStreak = 0;
                }
                if (noMoveStreak >= 2) {
                    [self stopWithMessage:@"触摸事件已发送，但棋子没有移动 —— 系统没有接收合成触摸。\n\n请把下面这段发给开发者：\n长按系数可看识别图。"];
                    break;
                }
            }

            __block BOOL touched = NO;
            __block NSTimeInterval press = 0;
            const CGFloat coeffNow = self.coeff;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIWindow *host = [self activeGameWindow];
                if (!host) return;
                CGSize sz = host.bounds.size;
                if (sz.width < 10 || sz.height < 10) return;
                CGFloat k = sz.width / kJHNormWidth;
                press = (NSTimeInterval)(res.distance * coeffNow / kJHNormWidth);
                if (press < 0.05) press = 0.05;
                if (press > 2.60) press = 2.60;
                CGPoint pt = CGPointMake(host.bounds.origin.x + res.pieceX * k,
                                         host.bounds.origin.y + res.pieceY * k);
                touched = [JHTouch longPressAtPoint:pt inWindow:host duration:press];
            });
            if (!touched) {
                [self stopWithMessage:[NSString stringWithFormat:
                                       @"触摸注入失败，已停止。\n\n%@", [JHTouch diagnostics]]];
                break;
            }
            lastRes = res;
            haveLast = YES;
            // 等跳跃动画 + 落稳计分，再抓下一帧
            [NSThread sleepForTimeInterval:press + kJHSettleAfterPress];
        }
    }
}

@end

#pragma mark - Entry point

__attribute__((constructor))
static void JHJumpHelperInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [JHManager shared];
        [[JHManager shared] tryInstall];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[JHManager shared] tryInstall];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[JHManager shared] tryInstall];
        });
    });
}
