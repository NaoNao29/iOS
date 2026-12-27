// JumpHelper.m — 微信「跳一跳」自动跳跃注入插件  v1.2.0
//
// 编译为 dylib，经 lcsign 等工具注入微信 IPA 后随微信启动。
//
// 核心：按压秒 = 距离 × (K + M × 距离/375) / 375
//   K —— 近距离系数（面板 −/+ 调的就是它）
//   M —— 距离相关修正项（在线学习，解决“远跳偏近、600 分后跳空”）
// 依据：跳一跳的“按住时长 → 跳跃距离”并非严格线性（距离 ≈ a·t + b·t²），
//       单系数模型只在标定点附近准，越远越偏。双参数模型 + 落地误差反馈
//       可以在十几跳内自校准。
//
// 其余：双帧稳定性确认、mach 精确计时 + 漂移补偿、双指双击呼出面板、
//       面板可缩小/关闭、诊断记录与 CSV 导出。不 Hook 微信内部类/方法。

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <TargetConditionals.h>
#import <dlfcn.h>
#import <math.h>
#import <objc/runtime.h>
#import <stdlib.h>
#import <string.h>

#import "JumpDetect.h"
#import "JHTouch.h"

static const CGFloat kJHNormWidth = 375.0;

// 按压模型
static const CGFloat kJHDefaultK = 1.45;    // 近距离系数（用户手动调的就是它）
static const CGFloat kJHDefaultM = 0.0;     // 距离修正项默认 0 = 与 v1.1 完全等价，先不偏
static const CGFloat kJHMinK = 0.90, kJHMaxK = 2.40;
static const CGFloat kJHMinM = 0.0, kJHMaxM = 0.80;
static const double  kJHLearnStepM = 0.80;  // 只学 M 的步长
static const double  kJHLearnClampRel = 0.15;
static const double  kJHLearnMaxDM = 0.10;  // 单跳最多改动 M 的量
static const double  kJHLearnDeadband = 0.02;
static const double  kJHLearnMinU = 0.28;   // 太近的跳测不出 M，不参与学习
static const double  kJHLearnMaxErrPx = 45.0;

// 时序
static const NSTimeInterval kJHSettleBase = 1.10;
static const NSTimeInterval kJHStableGap = 0.13;
static const int kJHStableMaxTries = 6;

static NSString *const kJHKeyK = @"DSHJumpHelper.k";
static NSString *const kJHKeyM = @"DSHJumpHelper.m";
static NSString *const kJHKeyUI = @"DSHJumpHelper.ui";
static NSString *const kJHKeyCenterX = @"DSHJumpHelper.centerX";
static NSString *const kJHKeyCenterY = @"DSHJumpHelper.centerY";
static NSString *const kJHKeyVer = @"DSHJumpHelper.ver";
static NSString *const kJHKeyAdaptOn = @"DSHJumpHelper.adaptOn";
static NSString *const kJHKeyOldCoeff = @"DSHJumpHelper.coeff";
static NSString *const kJHKeyOldAdapt = @"DSHJumpHelper.adapt";
static const int kJHStateVersion = 5;

typedef enum { kJHUIHidden = 0, kJHPill = 1, kJHPanel = 2 } kJHUIState;

#pragma mark - 按压模型

// 参考截图里目标顶面的宽度（375 归一化像素）。方块的世界尺寸是固定的，
// 所以「距离 ÷ 方块屏上宽度」= 缩放无关的世界距离。
static const double kJHBlockRefW = 139.0;
static const double kJHZoomMin = 0.62, kJHZoomMax = 1.85;

// 相机缩放补偿系数：方块被拉远（变窄）时放大距离，拉近时缩小。
static inline double JHZoomScale(double targetW) {
    if (targetW < 55.0 || targetW > 260.0) return 1.0;   // 读数不可信时不补偿
    double s = kJHBlockRefW / targetW;
    if (s < kJHZoomMin) s = kJHZoomMin;
    if (s > kJHZoomMax) s = kJHZoomMax;
    return s;
}

// adapt=NO 时就是 v1.1 的线性公式（乘上缩放补偿）：距离 × K ÷ 375
static inline double JHPressSecondsZ(double distance, double targetW,
                                     double K, BOOL adapt, double M) {
    double z = JHZoomScale(targetW);
    double dEff = distance * z;
    if (!adapt) return dEff * K / (double)kJHNormWidth;
    double u = dEff / (double)kJHNormWidth;
    return dEff * (K + M * u) / (double)kJHNormWidth;
}

static inline double JHPressSeconds(double distance, double K, BOOL adapt, double M) {
    return JHPressSecondsZ(distance, kJHBlockRefW, K, adapt, M);
}

// 只学 M（K 完全由用户 −/+ 控制，避免自动学习把用户的手动标定冲掉）。
// 只在“够远、偏差可信”的跳上学习，返回 YES 表示这次真的更新了参数。
static BOOL JHLearnM(double K, double *M, double base, double errPx) {
    if (base < 100.0) return NO;                       // 近跳测不出距离项
    double u = base / (double)kJHNormWidth;
    if (u < kJHLearnMinU) return NO;
    if (fabs(errPx) > kJHLearnMaxErrPx) return NO;     // 明显是识别/反馈异常，丢弃
    double rel = errPx / base;
    if (fabs(rel) < kJHLearnDeadband) return NO;       // 死区：不因噪声乱动
    if (rel > kJHLearnClampRel) rel = kJHLearnClampRel;
    if (rel < -kJHLearnClampRel) rel = -kJHLearnClampRel;

    double g = K + (*M) * u;
    double dm = (-g * kJHLearnStepM * rel) / u;
    if (dm > kJHLearnMaxDM) dm = kJHLearnMaxDM;
    if (dm < -kJHLearnMaxDM) dm = -kJHLearnMaxDM;
    double nm = *M + dm;
    if (nm < kJHMinM) nm = kJHMinM;
    if (nm > kJHMaxM) nm = kJHMaxM;
    if (fabs(nm - *M) < 0.001) return NO;
    *M = nm;
    return YES;
}

#pragma mark - 诊断记录

typedef struct {
    double dist;        // 识别距离（归一化 px）
    double pressReq;    // 请求按压秒
    double pressAct;    // 实测按压秒
    double driftMs;     // 实测 - 请求
    double errX;        // 落地水平偏差（+ = 越过中心）
    double errY;
    double targetW;     // 目标顶面屏上宽度（缩放代理量）
    double zoom;        // 本次使用的缩放补偿系数
    double K, M;        // 本次使用的参数
    int anchorOk;
    int moved;
} JHDiag;

#define kJHDiagCap 32

#pragma mark - 穿透式悬浮层

@interface JHOverlayWindow : UIWindow
@end
@implementation JHOverlayWindow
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
        UIView *v = [sub hitTest:[sub convertPoint:point fromView:self] withEvent:event];
        if (v) return v;
    }
    return nil;
}
@end

#pragma mark - JHManager

@interface JHManager : NSObject
@property (nonatomic, strong) JHOverlayWindow *overlayWindow;
@property (nonatomic, strong) UIViewController *overlayVC;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIView *pill;
@property (nonatomic, strong) UIButton *toggleButton;
@property (nonatomic, strong) UILabel *coeffLabel;
@property (nonatomic, strong) UILabel *adaptLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *recentLabel;
@property (nonatomic, assign) CGFloat K;
@property (nonatomic, assign) CGFloat M;
@property (nonatomic, assign) BOOL adaptEnabled;   // 自适应校准开关；默认关 = 与 v1.1 线性模型完全一致
@property (atomic, assign) BOOL running;
@property (nonatomic, assign) kJHUIState uiState;
@property (nonatomic, strong) dispatch_queue_t workQueue;
+ (instancetype)shared;
- (void)tryInstall;
- (void)installOpenGesture;
@end

@implementation JHManager {
    JHDiag _diags[kJHDiagCap];
    int _diagCount;
    int _diagHead;
    int _cleanSamples;
}

+ (instancetype)shared {
    static JHManager *m = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [[JHManager alloc] init]; });
    return m;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _workQueue = dispatch_queue_create("com.dsh.jumphelper.work", DISPATCH_QUEUE_SERIAL);
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        if ([d integerForKey:kJHKeyVer] != kJHStateVersion) {
            // v3 -> v5：M 的默认值从 0.22 改回 0（不再预置距离修正，行为回到 v1.1 的线性基线）。
            // 保留用户手动调好的 K，只把 M 归零。
            [d removeObjectForKey:kJHKeyOldCoeff];
            [d removeObjectForKey:kJHKeyOldAdapt];
            [d removeObjectForKey:kJHKeyM];
            [d setInteger:kJHStateVersion forKey:kJHKeyVer];
            [d synchronize];
        }
        _K = [d objectForKey:kJHKeyK] ? (CGFloat)[d doubleForKey:kJHKeyK] : kJHDefaultK;
        _M = [d objectForKey:kJHKeyM] ? (CGFloat)[d doubleForKey:kJHKeyM] : kJHDefaultM;
        _K = MAX(kJHMinK, MIN(kJHMaxK, _K));
        _M = MAX(kJHMinM, MIN(kJHMaxM, _M));
        _adaptEnabled = [d boolForKey:kJHKeyAdaptOn];
        NSInteger st = [d objectForKey:kJHKeyUI] ? [d integerForKey:kJHKeyUI] : kJHPanel;
        if (st < kJHUIHidden || st > kJHPanel) st = kJHPanel;
        _uiState = (kJHUIState)st;
        _diagCount = 0;
        _diagHead = 0;

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(bootstrap)
                                                     name:UIApplicationDidBecomeActiveNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(bootstrap)
                                                     name:UIWindowDidBecomeKeyNotification object:nil];
    }
    return self;
}

- (void)bootstrap {
    if (!self.overlayWindow) [self tryInstall];
    [self installOpenGesture];
}

#pragma mark 窗口

- (UIWindow *)pickHost:(NSArray<UIWindow *> *)list {
    UIWindow *best = nil;
    CGFloat area = 0;
    for (UIWindow *w in list) {
        if (!w || w == self.overlayWindow) continue;
        if (w.hidden || w.alpha <= 0.01) continue;
        if (w.windowLevel >= UIWindowLevelAlert - 1) continue;
        CGFloat a = w.bounds.size.width * w.bounds.size.height;
        if (a > area) { area = a; best = w; }
    }
    return best;
}

- (UIWindow *)activeGameWindow {
    UIWindow *w = [self pickHost:UIApplication.sharedApplication.windows];
    if (w) return w;
    if (@available(iOS 13.0, *)) {
        NSMutableArray<UIWindow *> *all = [NSMutableArray array];
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) [all addObjectsFromArray:((UIWindowScene *)s).windows];
        }
        w = [self pickHost:all];
        if (w) return w;
    }
    UIWindow *kw = UIApplication.sharedApplication.keyWindow;
    if (kw && kw != self.overlayWindow && kw.windowLevel < UIWindowLevelAlert - 1) return kw;
    return nil;
}

static const void *kJHGestureKey = &kJHGestureKey;

- (void)installOpenGesture {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self installOpenGesture]; });
        return;
    }
    NSMutableArray<UIWindow *> *targets = [NSMutableArray array];
    [targets addObjectsFromArray:UIApplication.sharedApplication.windows];
    if (@available(iOS 13.0, *)) {
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) [targets addObjectsFromArray:((UIWindowScene *)s).windows];
        }
    }
    if (self.overlayWindow) [targets addObject:self.overlayWindow];

    for (UIWindow *w in targets) {
        if (!w) continue;
        if (objc_getAssociatedObject(w, kJHGestureKey)) continue;
        UITapGestureRecognizer *g = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(onTwoFingerDoubleTap:)];
        g.numberOfTouchesRequired = 2;
        g.numberOfTapsRequired = 2;
        g.cancelsTouchesInView = NO;
        g.delaysTouchesBegan = NO;
        g.delaysTouchesEnded = NO;
        [w addGestureRecognizer:g];
        objc_setAssociatedObject(w, kJHGestureKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

- (void)onTwoFingerDoubleTap:(UITapGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateEnded) return;
    [self setUIState:(self.uiState == kJHPanel ? kJHPill : kJHPanel)];
}

#pragma mark 安装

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
    [self buildUI];
    [self layoutUI];
    [self installOpenGesture];
}

#pragma mark UI

- (UIButton *)mkButton:(NSString *)t w:(CGFloat)w h:(CGFloat)h fontSize:(CGFloat)fs color:(UIColor *)color {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, 0, w, h);
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:fs weight:UIFontWeightSemibold];
    b.backgroundColor = color;
    b.layer.cornerRadius = MIN(9.0, h / 3.0);
    b.clipsToBounds = YES;
    return b;
}

- (UIButton *)mkSmall:(NSString *)t w:(CGFloat)w {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, 0, w, 26);
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithWhite:0.88 alpha:1] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.13];
    b.layer.cornerRadius = 7;
    b.clipsToBounds = YES;
    return b;
}

- (void)buildUI {
    const CGFloat PW = 300, PH = 206;

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, PW, PH)];
    panel.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.90];
    panel.layer.cornerRadius = 16;
    panel.layer.borderWidth = 0.5;
    panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    panel.clipsToBounds = YES;
    panel.userInteractionEnabled = YES;
    self.panel = panel;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, 130, 26)];
    title.text = @"跳一跳助手 v1.3.3";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    [panel addSubview:title];

    UIButton *minBtn = [self mkSmall:@"缩小" w:44];
    minBtn.frame = CGRectMake(PW - 44 - 58, 9, 44, 26);
    [minBtn addTarget:self action:@selector(onMinimizeTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:minBtn];

    UIButton *closeBtn = [self mkSmall:@"关闭" w:44];
    closeBtn.frame = CGRectMake(PW - 44 - 8, 9, 44, 26);
    [closeBtn addTarget:self action:@selector(onCloseTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    UILabel *kLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 44, 34, 30)];
    kLabel.text = @"系数";
    kLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1];
    kLabel.font = [UIFont systemFontOfSize:12];
    [panel addSubview:kLabel];

    UIButton *minus = [self mkButton:@"−" w:34 h:30 fontSize:19 color:[UIColor colorWithWhite:1 alpha:0.16]];
    minus.frame = CGRectMake(50, 44, 34, 30);
    [minus addTarget:self action:@selector(onMinusTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:minus];

    UILabel *cv = [[UILabel alloc] initWithFrame:CGRectMake(88, 44, 54, 30)];
    cv.textAlignment = NSTextAlignmentCenter;
    cv.textColor = [UIColor whiteColor];
    cv.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
    cv.userInteractionEnabled = YES;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                    action:@selector(onCoeffLongPress:)];
    lp.minimumPressDuration = 0.5;
    [cv addGestureRecognizer:lp];
    self.coeffLabel = cv;
    [panel addSubview:cv];

    UIButton *plus = [self mkButton:@"+" w:34 h:30 fontSize:19 color:[UIColor colorWithWhite:1 alpha:0.16]];
    plus.frame = CGRectMake(146, 44, 34, 30);
    [plus addTarget:self action:@selector(onPlusTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:plus];

    UILabel *av = [[UILabel alloc] initWithFrame:CGRectMake(184, 44, 104, 30)];
    av.textAlignment = NSTextAlignmentRight;
    av.textColor = [UIColor colorWithRed:0.45 green:0.85 blue:0.60 alpha:1];
    av.font = [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    av.numberOfLines = 2;
    self.adaptLabel = av;
    [panel addSubview:av];

    UILabel *st = [[UILabel alloc] initWithFrame:CGRectMake(14, 78, 272, 18)];
    st.textColor = [UIColor colorWithWhite:0.72 alpha:1];
    st.font = [UIFont systemFontOfSize:11];
    self.statusLabel = st;
    [panel addSubview:st];

    UILabel *rc = [[UILabel alloc] initWithFrame:CGRectMake(14, 98, 272, 44)];
    rc.numberOfLines = 2;
    rc.textColor = [UIColor colorWithWhite:0.60 alpha:1];
    rc.font = [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.recentLabel = rc;
    [panel addSubview:rc];

    UIButton *run = [self mkButton:@"自动跳" w:92 h:38 fontSize:14
                             color:[UIColor colorWithRed:0.08 green:0.60 blue:0.30 alpha:0.96]];
    run.frame = CGRectMake(14, 152, 92, 38);
    [run addTarget:self action:@selector(onToggleTapped) forControlEvents:UIControlEventTouchUpInside];
    self.toggleButton = run;
    [panel addSubview:run];

    UIButton *diag = [self mkButton:@"诊断" w:56 h:38 fontSize:12.5 color:[UIColor colorWithWhite:1 alpha:0.16]];
    diag.frame = CGRectMake(110, 152, 56, 38);
    [diag addTarget:self action:@selector(onDiagTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:diag];

    UIButton *exp = [self mkButton:@"导出" w:56 h:38 fontSize:12.5 color:[UIColor colorWithWhite:1 alpha:0.16]];
    exp.frame = CGRectMake(170, 152, 56, 38);
    [exp addTarget:self action:@selector(onExportTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:exp];

    UIButton *reset = [self mkButton:@"重置" w:56 h:38 fontSize:12.5
                               color:[UIColor colorWithRed:0.62 green:0.24 blue:0.20 alpha:0.92]];
    reset.frame = CGRectMake(230, 152, 56, 38);
    [reset addTarget:self action:@selector(onResetTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:reset];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    pan.cancelsTouchesInView = NO;
    [panel addGestureRecognizer:pan];

    // 缩小后的胶囊
    UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 104, 32)];
    pill.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.90];
    pill.layer.cornerRadius = 16;
    pill.layer.borderWidth = 0.5;
    pill.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    pill.clipsToBounds = YES;
    pill.userInteractionEnabled = YES;
    self.pill = pill;

    UILabel *pt = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 104, 32)];
    pt.tag = 1001;
    pt.textAlignment = NSTextAlignmentCenter;
    pt.textColor = [UIColor whiteColor];
    pt.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    [pill addSubview:pt];

    [pill addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onPillTapped)]];
    UIPanGestureRecognizer *pan2 = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    pan2.cancelsTouchesInView = NO;
    [pill addGestureRecognizer:pan2];

    [self.overlayVC.view addSubview:panel];
    [self.overlayVC.view addSubview:pill];
}

- (CGPoint)clampCenter:(CGPoint)c forView:(UIView *)v {
    CGSize s = UIScreen.mainScreen.bounds.size;
    if (!v) return c;
    CGFloat hw = v.bounds.size.width / 2.0, hh = v.bounds.size.height / 2.0;
    CGFloat topSafe = 44.0;
    if (@available(iOS 11.0, *)) {
        CGFloat t = self.overlayWindow.safeAreaInsets.top;
        if (t > 0) topSafe = t;
    }
    CGFloat x = MAX(hw + 6.0, MIN(s.width - hw - 6.0, c.x));
    CGFloat y = MAX(topSafe + hh + 2.0, MIN(s.height - hh - 30.0, c.y));
    return CGPointMake(x, y);
}

- (void)layoutUI {
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGFloat topSafe = 44.0;
    if (@available(iOS 11.0, *)) {
        CGFloat t = self.overlayWindow.safeAreaInsets.top;
        if (t > 0) topSafe = t;
    }
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    CGPoint c = CGPointMake(screen.width / 2.0, topSafe + 116.0);
    if ([d objectForKey:kJHKeyCenterX] && [d objectForKey:kJHKeyCenterY]) {
        c = CGPointMake((CGFloat)[d doubleForKey:kJHKeyCenterX], (CGFloat)[d doubleForKey:kJHKeyCenterY]);
    }
    self.panel.center = [self clampCenter:c forView:self.panel];
    self.pill.center = self.panel.center;
    [self applyUIState];
    [self refreshLabels];
}

- (void)applyUIState {
    self.panel.hidden = (self.uiState != kJHPanel);
    self.pill.hidden = (self.uiState != kJHPill);
}

- (void)setUIState:(kJHUIState)s {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self setUIState:s]; });
        return;
    }
    self.uiState = s;
    [self applyUIState];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setInteger:(NSInteger)s forKey:kJHKeyUI];
    [d synchronize];
    [self installOpenGesture];
}

- (void)onMinimizeTapped { [self setUIState:kJHPill]; }
- (void)onCloseTapped    { [self setUIState:kJHUIHidden]; }
- (void)onPillTapped     { [self setUIState:kJHPanel]; }

- (void)onPan:(UIPanGestureRecognizer *)gr {
    UIView *v = gr.view;
    if ((v == self.panel && self.panel.hidden) || (v == self.pill && self.pill.hidden)) return;
    CGPoint t = [gr translationInView:self.overlayWindow];
    if (fabs(t.x) < 3.0 && fabs(t.y) < 3.0) return;
    v.center = [self clampCenter:CGPointMake(v.center.x + t.x, v.center.y + t.y) forView:v];
    [gr setTranslation:CGPointZero inView:self.overlayWindow];
    if (gr.state == UIGestureRecognizerStateEnded ||
        gr.state == UIGestureRecognizerStateCancelled ||
        gr.state == UIGestureRecognizerStateFailed) {
        CGPoint cc = v.center;
        self.panel.center = cc;
        self.pill.center = cc;
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        [d setDouble:cc.x forKey:kJHKeyCenterX];
        [d setDouble:cc.y forKey:kJHKeyCenterY];
        [d synchronize];
    }
}

#pragma mark 刷新

- (void)refreshLabels {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshLabels]; });
        return;
    }
    self.coeffLabel.text = [NSString stringWithFormat:@"%.2f", self.K];
    if (self.adaptEnabled) {
        self.adaptLabel.text = [NSString stringWithFormat:@"自适应 M%.2f 样本%d\n远跳×%.2f",
                                self.M, _cleanSamples, (self.K + self.M)];
        self.adaptLabel.textColor = [UIColor colorWithRed:0.45 green:0.85 blue:0.60 alpha:1];
    } else {
        self.adaptLabel.text = @"线性模型（同 v1.1）";
        self.adaptLabel.textColor = [UIColor colorWithWhite:0.62 alpha:1];
    }

    UILabel *pt = (UILabel *)[self.pill viewWithTag:1001];
    pt.text = self.adaptEnabled
        ? [NSString stringWithFormat:@"跳 %.2f/%.2f", self.K, self.M]
        : [NSString stringWithFormat:@"跳 %.2f", self.K];

    BOOL run = self.running;
    [self.toggleButton setTitle:(run ? @"停止" : @"自动跳") forState:UIControlStateNormal];
    self.toggleButton.backgroundColor = run
        ? [UIColor colorWithRed:0.85 green:0.20 blue:0.18 alpha:0.96]
        : [UIColor colorWithRed:0.08 green:0.60 blue:0.30 alpha:0.96];

    self.statusLabel.text = run
        ? @"运行中：双帧确认 → 计算 → 精确长按"
        : ([JHTouch isAvailable] ? @"就绪（双指双击可呼出/收起）" : @"触摸注入不可用，点自动跳看原因");

    if (_diagCount == 0) {
        self.recentLabel.text = @"最近一跳：还没跳。\n先停在静止画面，点「自动跳」；跳 5~10 跳会自动校准。";
    } else {
        int idx = (_diagHead - 1 + kJHDiagCap) % kJHDiagCap;
        JHDiag d = _diags[idx];
        self.recentLabel.text = [NSString stringWithFormat:
            @"最近：距 %.0f 缩放×%.2f 按 %.3f/%.3fs\n落地 x%+.1f y%+.1f  %@",
            d.dist, d.zoom, d.pressAct, d.pressReq, d.errX, d.errY,
            d.anchorOk ? @"已校准" : @"未校准"];
    }
}

- (void)recordDiag:(JHDiag)d {
    @synchronized (self) {
        _diags[_diagHead] = d;
        _diagHead = (_diagHead + 1) % kJHDiagCap;
        if (_diagCount < kJHDiagCap) _diagCount++;
    }
    [self refreshLabels];
}

#pragma mark 参数

- (void)persist {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setDouble:self.K forKey:kJHKeyK];
    [d setDouble:self.M forKey:kJHKeyM];
    [d synchronize];
}

- (void)onMinusTapped {
    if (self.running) return;
    self.K = roundf((self.K - 0.05f) * 100.0f) / 100.0f;
    if (self.K < kJHMinK) self.K = kJHMinK;
    [self persist];
    [self refreshLabels];
}

- (void)onPlusTapped {
    if (self.running) return;
    self.K = roundf((self.K + 0.05f) * 100.0f) / 100.0f;
    if (self.K > kJHMaxK) self.K = kJHMaxK;
    [self persist];
    [self refreshLabels];
}

#pragma mark 提示

- (void)alertTitle:(NSString *)t message:(NSString *)msg {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self alertTitle:t message:msg]; });
        return;
    }
    UIViewController *vc = self.overlayVC;
    if (!vc) return;
    if (vc.presentedViewController) {
        [vc.presentedViewController dismissViewControllerAnimated:NO completion:^{
            [self alertTitle:t message:msg];
        }];
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:t message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"重置全部数据" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self onResetTapped];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)stopWithMessage:(NSString *)msg {
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL was = self.running;
        self.running = NO;
        [self refreshLabels];
        if (was && msg.length) [self alertTitle:@"自动跳已停止" message:msg];
    });
}

#pragma mark 截图 / 识别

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
    UIImage *img = nil;
    UIGraphicsBeginImageContextWithOptions(host.bounds.size, NO, UIScreen.mainScreen.scale);
    BOOL ok = [host drawViewHierarchyInRect:host.bounds afterScreenUpdates:YES];
    img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!ok || !img) img = nil;
#if !TARGET_OS_SIMULATOR
    if (!img) {
        UIWindow *ov = self.overlayWindow;
        BOOL wasH = ov.hidden;
        CGFloat wasA = ov.alpha;
        if (ov) { ov.hidden = YES; ov.alpha = 0; [ov layoutIfNeeded]; }
        img = JHLegacyScreenImage();
        if (ov) { ov.hidden = wasH; ov.alpha = wasA; }
    }
#endif
    return img;
}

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
    @synchronized (self) { ok = JHDetectRGBA(bytes, (int)w, (int)h, out); }
    free(bytes);
    return ok == 1;
}

// 双帧确认：连续两帧棋子/目标/锚点都基本不动，才认为画面已静止。
// 这一步专治“上一跳动画/相机跟随没结束就截图 → 距离算错 → 有时远有时近”。
- (BOOL)stableDetect:(JHDetectResult *)out {
    JHDetectResult a, b;
    memset(&a, 0, sizeof(a));
    memset(&b, 0, sizeof(b));
    for (int i = 0; i < kJHStableMaxTries; i++) {
        __block UIImage *s1 = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{ s1 = [self snapshotGameWindow]; });
        BOOL ok1 = [self detectImage:s1 result:&a];
        [NSThread sleepForTimeInterval:kJHStableGap];
        __block UIImage *s2 = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{ s2 = [self snapshotGameWindow]; });
        BOOL ok2 = [self detectImage:s2 result:&b];
        if (!ok1 || !ok2) { [NSThread sleepForTimeInterval:0.12]; continue; }
        BOOL pieceStill = fabs(a.pieceX - b.pieceX) < 1.5 && fabs(a.pieceY - b.pieceY) < 1.5;
        BOOL targetStill = fabs(a.targetX - b.targetX) < 3.0 && fabs(a.targetY - b.targetY) < 3.0;
        BOOL anchorStill = fabs(a.anchorX - b.anchorX) < 3.0;
        if (pieceStill && targetStill && anchorStill) { *out = b; return YES; }
        [NSThread sleepForTimeInterval:0.10];
    }
    *out = b;
    return NO;
}

#pragma mark 调试图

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

- (void)saveDebugImage:(UIImage *)shot result:(const JHDetectResult *)res extra:(NSString *)extra {
    if (!shot) return;
    CGFloat k = shot.size.width / kJHNormWidth;
    UIGraphicsBeginImageContextWithOptions(shot.size, NO, shot.scale);
    [shot drawAtPoint:CGPointZero];

    if (res && res->ok) {
        NSDictionary *attrs = @{ NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium],
                                 NSForegroundColorAttributeName: [UIColor colorWithRed:1 green:0.85 blue:0.1 alpha:1] };
        UIBezierPath *pb = [UIBezierPath bezierPathWithRect:CGRectMake(res->pieceBoxX * k, res->pieceBoxY * k,
                                                                       res->pieceBoxW * k, res->pieceBoxH * k)];
        pb.lineWidth = 2; [[UIColor colorWithRed:1 green:0.25 blue:0.25 alpha:1] setStroke]; [pb stroke];
        JHDrawCross(CGPointMake(res->pieceX * k, res->pieceY * k), 9, [UIColor colorWithRed:1 green:0.1 blue:0.1 alpha:1]);

        UIBezierPath *tb = [UIBezierPath bezierPathWithRect:CGRectMake(res->targetBoxX * k, res->targetBoxY * k,
                                                                       res->targetBoxW * k, res->targetBoxH * k)];
        tb.lineWidth = 2; [[UIColor colorWithRed:0.3 green:0.6 blue:1 alpha:1] setStroke]; [tb stroke];
        JHDrawCross(CGPointMake(res->targetX * k, res->targetY * k), 9, [UIColor colorWithRed:0.1 green:0.9 blue:0.2 alpha:1]);

        if (res->anchorConfident) {
            JHDrawCross(CGPointMake(res->anchorX * k, res->anchorY * k), 7, [UIColor colorWithRed:1 green:0.2 blue:1 alpha:1]);
        }
        UIBezierPath *ln = [UIBezierPath bezierPath];
        [ln moveToPoint:CGPointMake(res->pieceX * k, res->pieceY * k)];
        [ln addLineToPoint:CGPointMake(res->targetX * k, res->targetY * k)];
        ln.lineWidth = 2; [[UIColor colorWithRed:1 green:0.8 blue:0.1 alpha:1] setStroke]; [ln stroke];

        NSString *l1 = [NSString stringWithFormat:@"距离 %.0f  按压 %.3fs  K %.2f M %.2f",
                        res->distance, JHPressSeconds(res->distance, self.K, self.adaptEnabled, self.M), self.K, self.M];
        NSString *l2 = [NSString stringWithFormat:@"锚点%@ 目标%@ 触摸%@",
                        res->anchorConfident ? @"✓" : @"✗",
                        res->targetConfident ? @"✓" : @"✗",
                        [JHTouch isAvailable] ? @"✓" : @"✗"];
        [l1 drawAtPoint:CGPointMake(10, 8) withAttributes:attrs];
        [l2 drawAtPoint:CGPointMake(10, 26) withAttributes:attrs];
    } else {
        NSDictionary *attrs = @{ NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
                                 NSForegroundColorAttributeName: [UIColor colorWithRed:1 green:0.3 blue:0.2 alpha:1] };
        [@"识别失败" drawAtPoint:CGPointMake(10, 8) withAttributes:attrs];
    }
    if (extra.length) {
        NSDictionary *aa = @{ NSFontAttributeName: [UIFont systemFontOfSize:10],
                              NSForegroundColorAttributeName: [UIColor colorWithWhite:0.92 alpha:1] };
        [extra drawAtPoint:CGPointMake(10, shot.size.height - 26) withAttributes:aa];
    }

    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!out) return;

    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (dir.length) {
        [UIImagePNGRepresentation(out) writeToFile:[dir stringByAppendingPathComponent:@"JumpHelper_debug.png"]
                                       atomically:YES];
    }
    NSBundle *b = NSBundle.mainBundle;
    NSString *usage = [b objectForInfoDictionaryKey:@"NSPhotoLibraryAddUsageDescription"];
    if (!usage) usage = [b objectForInfoDictionaryKey:@"NSPhotoLibraryUsageDescription"];
    if (usage.length) UIImageWriteToSavedPhotosAlbum(out, nil, nil, nil);
}

- (void)onCoeffLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    if (![self activeGameWindow]) { [self alertTitle:@"保存失败" message:@"没有可用的微信画面。"]; return; }
    UIImage *shot = [self snapshotGameWindow];
    if (!shot) { [self alertTitle:@"保存失败" message:@"截取微信画面失败。"]; return; }
    JHDetectResult r;
    memset(&r, 0, sizeof(r));
    BOOL ok = [self detectImage:shot result:&r];
    NSString *extra = [NSString stringWithFormat:@"v1.2  K %.2f M %.2f  触摸%@  系统 %@",
                       self.K, self.M, [JHTouch isAvailable] ? @"✓" : @"✗",
                       UIDevice.currentDevice.systemVersion];
    [self saveDebugImage:shot result:(ok ? &r : NULL) extra:extra];

    NSMutableString *m = [NSMutableString string];
    if (ok) {
        [m appendFormat:@"棋子(%.0f,%.0f) 目标(%.0f,%.0f)\n距离 %.1f → 按压 %.3fs\nK %.2f  M %.2f",
                        r.pieceX, r.pieceY, r.targetX, r.targetY, r.distance,
                        JHPressSeconds(r.distance, self.K, self.adaptEnabled, self.M), self.K, self.M];
        [m appendFormat:@"\n锚点%@ 目标%@", r.anchorConfident ? @"✓" : @"✗", r.targetConfident ? @"✓" : @"✗"];
    } else {
        [m appendString:@"没有识别到棋子和目标。\n请停在跳一跳静止画面再试。"];
    }
    [m appendString:@"\n\n截图已存到相册「最近项目」。"];
    [self alertTitle:(ok ? @"识别正常" : @"识别失败") message:m];
}

#pragma mark 诊断 / 导出

- (NSString *)recentSummary {
    NSMutableString *s = [NSMutableString string];
    int n = MIN(_diagCount, 8);
    for (int i = 0; i < n; i++) {
        int idx = (_diagHead - 1 - i + kJHDiagCap * 2) % kJHDiagCap;
        JHDiag d = _diags[idx];
        [s appendFormat:@"#%d 距%.0f 按%.3f/%.3f 漂%+.0fms 落地x%+.1f%@\n",
                       i + 1, d.dist, d.pressAct, d.pressReq, d.driftMs, d.errX,
                       d.anchorOk ? @"" : @"(无反馈)"];
    }
    return s.length ? s : @"还没有记录，先跳几跳。";
}

- (void)onDiagTapped {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self onDiagTapped]; });
        return;
    }
    UIViewController *vc = self.overlayVC;
    if (!vc || vc.presentedViewController) return;

    NSString *msg = [NSString stringWithFormat:
        @"按压模型：按压秒 = 距离 ×(K + M×距离/375)/375\nK = %.2f（近距离系数）\nM = %.2f（距离修正）\n已记录 %d 跳\n\n%@%@",
        self.K, self.M, _diagCount, [self recentSummary],
        [JHTouch isAvailable] ? @"" : [NSString stringWithFormat:@"\n%@", [JHTouch diagnostics]]];

    NSString *modelLine = self.adaptEnabled
        ? [NSString stringWithFormat:@"\n\n当前：自适应（M=%.2f，干净样本 %d 跳）", self.M, _cleanSamples]
        : @"\n\n当前：线性模型（与 v1.1 完全一致）";
    msg = [msg stringByAppendingString:modelLine];

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"诊断" message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    NSString *toggleTitle = self.adaptEnabled ? @"关闭自适应（回到线性）" : @"开启自适应校准";
    [ac addAction:[UIAlertAction actionWithTitle:toggleTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.adaptEnabled = !self.adaptEnabled;
        if (!self.adaptEnabled) { self.M = 0; _cleanSamples = 0; }
        NSUserDefaults *dd = NSUserDefaults.standardUserDefaults;
        [dd setBool:self.adaptEnabled forKey:kJHKeyAdaptOn];
        [self persist];
        [self refreshLabels];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"复位 K/M" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self.K = kJHDefaultK;
        self.M = kJHDefaultM;
        _cleanSamples = 0;
        [self persist];
        [self refreshLabels];
        [self refreshLabels];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)onExportTapped {
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyyMMdd_HHmmss";
    NSString *name = [NSString stringWithFormat:@"JumpHelper_diag_%@.csv", [df stringFromDate:[NSDate date]]];
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!dir.length) { [self alertTitle:@"导出失败" message:@"拿不到 Documents 目录。"]; return; }
    NSString *path = [dir stringByAppendingPathComponent:name];

    NSMutableString *csv = [NSMutableString stringWithString:
        @"idx,dist,target_w,zoom,press_req_s,press_act_s,drift_ms,landing_err_x,landing_err_y,anchor_ok,moved,K,M,system\n"];
    int n = MIN(_diagCount, kJHDiagCap);
    for (int i = 0; i < n; i++) {
        JHDiag d = _diags[i];
        [csv appendFormat:@"%d,%.2f,%.1f,%.3f,%.4f,%.4f,%.1f,%+.2f,%+.2f,%d,%d,%.3f,%.3f,%@\n",
            i, d.dist, d.targetW, d.zoom, d.pressReq, d.pressAct, d.driftMs,
            d.errX, d.errY, d.anchorOk, d.moved, d.K, d.M,
            UIDevice.currentDevice.systemVersion];
    }
    NSError *err = nil;
    [csv writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
    if (err) {
        [self alertTitle:@"导出失败" message:err.localizedDescription];
    } else {
        [self alertTitle:@"已导出" message:[NSString stringWithFormat:
            @"%@\n共 %d 条\n\n位置：微信沙盒 Documents 目录。", name, n]];
    }
}

#pragma mark 数据重置

// 把持久化数据与运行态全部清回出厂：K/M、自适应开关、标定样本、
// 诊断记录、面板位置、面板显示状态。
- (void)onResetTapped {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self onResetTapped]; });
        return;
    }
    if (self.running) {
        [self alertTitle:@"先停止自动跳" message:@"自动跳进行中，停止后再重置数据。"];
        return;
    }
    UIViewController *vc = self.overlayVC;
    if (!vc || vc.presentedViewController) return;

    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"重置全部数据？"
                         message:@"将清空：系数 K、距离修正 M、自适应开关、标定样本、诊断记录、面板位置。\n此操作不可撤销。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"重置" style:UIAlertActionStyleDestructive
                                        handler:^(UIAlertAction *a) {
        [self performReset];
    }]];
    [vc presentViewController:ac animated:YES completion:nil];
}

- (void)performReset {
    self.running = NO;

    // 参数
    self.K = kJHDefaultK;
    self.M = kJHDefaultM;
    self.adaptEnabled = NO;

    // 样本与诊断
    @synchronized (self) {
        _diagCount = 0;
        _diagHead = 0;
        _cleanSamples = 0;
        memset(_diags, 0, sizeof(_diags));
    }

    // 持久化层：整段清掉再写回默认
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d removeObjectForKey:kJHKeyK];
    [d removeObjectForKey:kJHKeyM];
    [d removeObjectForKey:kJHKeyAdaptOn];
    [d removeObjectForKey:kJHKeyCenterX];
    [d removeObjectForKey:kJHKeyCenterY];
    [d removeObjectForKey:kJHKeyUI];
    [d removeObjectForKey:kJHKeyOldCoeff];
    [d removeObjectForKey:kJHKeyOldAdapt];
    [d setInteger:kJHStateVersion forKey:kJHKeyVer];
    [d synchronize];

    // 面板回到默认位置与展开态
    self.uiState = kJHPanel;
    [self layoutUI];

    [self refreshLabels];
    [self alertTitle:@"已重置" message:@"所有数据已恢复默认：\nK = 1.45（线性模型）\nM = 0\n自适应：关闭\n诊断记录：已清空\n面板位置：已复位"];
}

#pragma mark 自动循环

- (void)onToggleTapped {
    if (self.running) {
        self.running = NO;
        [self refreshLabels];
    } else {
        [self startAuto];
    }
}

- (void)startAuto {
    if (self.running) return;
    if (![JHTouch isAvailable]) {
        [self alertTitle:@"触摸注入不可用"
                  message:[NSString stringWithFormat:@"必需接口缺失：\n\n%@\n\n把这段发回给开发者。",
                           [JHTouch diagnostics]]];
        return;
    }
    if (![self activeGameWindow]) {
        [self alertTitle:@"无法开始" message:@"没有找到微信窗口。"];
        return;
    }
    self.running = YES;
    [self refreshLabels];
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.workQueue, ^{ [weakSelf runLoop]; });
}

// 最近若干跳的平均计时漂移，用于下一个按压指令的预补偿
- (double)averageDrift {
    @synchronized (self) {
        int n = MIN(_diagCount, 6);
        if (n <= 0) return 0;
        double sum = 0;
        for (int i = 0; i < n; i++) {
            int idx = (_diagHead - 1 - i + kJHDiagCap * 2) % kJHDiagCap;
            sum += (_diags[idx].pressAct - _diags[idx].pressReq);
        }
        return sum / (double)n;
    }
}

- (void)runLoop {
    int failures = 0;
    int noMoveStreak = 0;
    int frozenStreak = 0;
    JHDetectResult last;
    memset(&last, 0, sizeof(last));
    BOOL haveLast = NO;

    [NSThread sleepForTimeInterval:0.35];
    while (self.running) {
        @autoreleasepool {
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
                [NSThread sleepForTimeInterval:0.4];
                continue;
            }

            // ① 双帧稳定性确认
            JHDetectResult res;
            memset(&res, 0, sizeof(res));
            BOOL stable = [self stableDetect:&res];
            if (!res.ok) {
                failures++;
                if (failures == 2) {
                    __block UIImage *s = nil;
                    dispatch_sync(dispatch_get_main_queue(), ^{ s = [self snapshotGameWindow]; });
                    [self saveDebugImage:s result:NULL extra:@"v1.2.2 识别失败快照"];
                }
                if (failures >= 8) {
                    [self stopWithMessage:@"连续识别失败，已停止。\n可能已经结算或不在跳一跳里。\n停在静止画面后长按系数可保存调试图。"];
                    break;
                }
                [NSThread sleepForTimeInterval:0.3];
                continue;
            }
            if (!stable) {
                [NSThread sleepForTimeInterval:0.18];
                continue;
            }
            failures = 0;

            // ② 结算页闸门：必须是「模板匹配到棋子」或「看得见脚下那块方块」。
            //    正常游戏（含魔方/唱片等特殊方块）模板一定命中 → 放行；
            //    结算页棋子被面板挡住、只剩头像碎片 → 两条都不成立 → 拦住。
            if (res.pieceSource != 0 && !res.anchorConfident) {
                failures++;
                if (failures >= 8) {
                    [self stopWithMessage:@"连续识别失败，已停止。\n可能已经结算，或不在跳一跳画面里。\n点「再玩一局」后重新开始。"];
                    break;
                }
                [NSThread sleepForTimeInterval:0.35];
                continue;
            }

            // ③ 画面连续多轮完全一样 → 游戏已经结束（结算页是静止的）
            if (haveLast) {
                BOOL samePiece = fabs(res.pieceX - last.pieceX) < 1.5 && fabs(res.pieceY - last.pieceY) < 1.5;
                BOOL sameTarget = fabs(res.targetX - last.targetX) < 1.5 && fabs(res.targetY - last.targetY) < 1.5;
                frozenStreak = (samePiece && sameTarget) ? frozenStreak + 1 : 0;
                if (frozenStreak >= 3) {
                    [self stopWithMessage:@"画面连续没有变化，已停止。\n可能已经结算：点「再玩一局」后重新点「自动跳」。"];
                    break;
                }
            }

            // ④ 按了却没动 → 系统不接收合成触摸
            if (haveLast) {
                BOOL moved = fabs(res.pieceX - last.pieceX) > 3.0 || fabs(res.pieceY - last.pieceY) > 3.0;
                noMoveStreak = moved ? 0 : noMoveStreak + 1;
                if (noMoveStreak >= 3) {
                    [self stopWithMessage:@"触摸已发送但棋子没动。\n系统可能不接收合成触摸，请把「诊断」内容发回。"];
                    break;
                }
            }

            // ③ 计算按压时长（含计时漂移补偿）
            const double dist = res.distance;
            const double targetW = res.targetBoxW;
            const double zoomNow = JHZoomScale(targetW);
            double pressReq = JHPressSecondsZ(dist, targetW, self.K, self.adaptEnabled, self.M);
            if (pressReq < 0.05) pressReq = 0.05;
            if (pressReq > 2.60) pressReq = 2.60;

            double drift = [self averageDrift];
            double pressCmd = pressReq - drift;
            if (pressCmd < 0.05) pressCmd = 0.05;
            if (pressCmd > 2.65) pressCmd = 2.65;

            __block BOOL touched = NO;
            __block NSTimeInterval pressAct = 0;
            const CGFloat kCapture = self.K;
            const CGFloat mCapture = self.M;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIWindow *host = [self activeGameWindow];
                if (!host) return;
                CGSize sz = host.bounds.size;
                if (sz.width < 10 || sz.height < 10) return;
                CGFloat k = sz.width / kJHNormWidth;
                CGPoint pt = CGPointMake(host.bounds.origin.x + res.pieceX * k,
                                         host.bounds.origin.y + res.pieceY * k);
                touched = [JHTouch longPressAtPoint:pt inWindow:host duration:pressCmd actualDuration:&pressAct];
            });
            if (!touched) {
                [self stopWithMessage:[NSString stringWithFormat:@"触摸注入失败。\n\n%@", [JHTouch diagnostics]]];
                break;
            }

            const double dxNow = res.dx;
            last = res;
            haveLast = YES;

            // ④ 等落稳，再抓落地反馈
            [NSThread sleepForTimeInterval:kJHSettleBase + pressAct];

            JHDiag d;
            memset(&d, 0, sizeof(d));
            d.dist = dist;
            d.pressReq = pressReq;
            d.pressAct = pressAct;
            d.driftMs = (pressAct - pressReq) * 1000.0;
            d.targetW = targetW;
            d.zoom = zoomNow;
            d.K = kCapture;
            d.M = mCapture;
            d.anchorOk = 0;
            d.moved = 1;

            JHDetectResult after;
            memset(&after, 0, sizeof(after));
            __block UIImage *s2 = nil;
            dispatch_sync(dispatch_get_main_queue(), ^{ s2 = [self snapshotGameWindow]; });
            BOOL afterOk = [self detectImage:s2 result:&after];
            if (afterOk && after.anchorConfident) {
                double sign = (dxNow >= 0) ? 1.0 : -1.0;
                d.errX = (after.pieceX - after.anchorX) * sign;
                d.errY = after.pieceY - after.anchorY;
                if (fabs(after.pieceX - last.pieceX) < 1.0 && fabs(after.pieceY - last.pieceY) < 1.0) d.moved = 0;
                d.anchorOk = 1;   // 这次落地误差可信

                // ⑤ 只学 M（K 保留用户手动标定）。
                //    只接受“干净样本”：模板匹配到棋子 + 目标闭合 + 脚下方块识别成功
                //    + 这一跳足够横向（dx 占主导，x 偏差才有代表性）。
                BOOL clean = (res.pieceSource == 0) && res.targetConfident && res.anchorConfident;
                double base = fabs(dxNow) > 8.0 ? fabs(dxNow) : dist;
                BOOL horizontal = fabs(dxNow) >= 0.6 * dist;
                if (self.adaptEnabled && clean && horizontal) {
                    double nM = self.M;
                    if (JHLearnM(self.K, &nM, base, d.errX)) {
                        self.M = (CGFloat)nM;
                        [self persist];
                    }
                    _cleanSamples++;
                }
            }
            [self recordDiag:d];
        }
    }
    [self refreshLabels];
}

@end

#pragma mark - 入口

__attribute__((constructor))
static void JHJumpHelperInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [JHManager shared];
        [[JHManager shared] tryInstall];
        for (int i = 1; i <= 3; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((double)i * 1.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [[JHManager shared] tryInstall];
                [[JHManager shared] installOpenGesture];
            });
        }
    });
}
