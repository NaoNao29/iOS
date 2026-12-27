// JumpHelper.m — 微信「跳一跳」自动跳跃注入插件
// 【底座 = v1.1.0 原样】：单帧识别、线性按压（距离 × 系数 ÷ 375）、固定 2.05s 落稳等待。
// 【唯一新增】：三指长按微信任意位置呼出设置/调试面板，面板可拖动、可缩小、可关闭。
//
// 不 Hook 微信内部类/方法，不依赖微信版本号。

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <TargetConditionals.h>
#import <dlfcn.h>
#import <math.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>
#import <string.h>

#import "JumpDetect.h"
#import "JHTouch.h"

static const CGFloat kJHNormWidth = 375.0;
static const CGFloat kJHDefaultCoeff = 1.45;   // 按压秒 = 距离 × 系数 ÷ 375
static const CGFloat kJHMinCoeff = 0.60;
static const CGFloat kJHMaxCoeff = 3.00;
static const NSTimeInterval kJHSettleAfterPress = 2.05;   // 留足落稳+计分：特殊方块停留≥2s 才有加分

static NSString *const kJHKeyCoeff   = @"DSHJumpHelper.coeff";
static NSString *const kJHKeyUI      = @"DSHJumpHelper.ui";
static NSString *const kJHKeyCenterX = @"DSHJumpHelper.centerX";
static NSString *const kJHKeyCenterY = @"DSHJumpHelper.centerY";

typedef enum { kJHUIHidden = 0, kJHPill = 1, kJHPanel = 2 } kJHUIState;

// 每跳一条记录：只读数据，不改任何行为
typedef struct {
    int    idx;
    double t;                  // 距开始运行的秒数
    float  pieceX, pieceY;     // 识别到的棋子
    float  targetX, targetY;   // 识别到的目标
    float  targetW, targetH;   // 目标框尺寸
    int    targetConfident;    // 1 = 顶面泛洪成功, 0 = 上沿+26 兜底
    int    pieceSource;        // 0 = 模板, 1 = 深蓝紫兜底
    float  distance;
    double press;              // 实际按压秒
    int    nextOk;             // 跳完后下一帧是否还识别得到
    float  nextPieceX, nextPieceY;
    int    moved;              // 棋子是否移动（1=动了）
} JHJumpLog;

#define kJHLogCap 32

#pragma mark - 文字颜色（跟随深/浅色模式）

static UIColor *JHPrimaryTextColor(void) {
    if (@available(iOS 13.0, *)) {
        return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return (tc.userInterfaceStyle == UIUserInterfaceStyleDark)
                ? [UIColor colorWithWhite:0.97 alpha:1]
                : [UIColor colorWithWhite:0.05 alpha:1];
        }];
    }
    return [UIColor colorWithWhite:0.05 alpha:1];
}

static UIColor *JHSecondaryTextColor(void) {
    if (@available(iOS 13.0, *)) {
        return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return (tc.userInterfaceStyle == UIUserInterfaceStyleDark)
                ? [UIColor colorWithWhite:0.82 alpha:1]
                : [UIColor colorWithWhite:0.15 alpha:1];
        }];
    }
    return [UIColor colorWithWhite:0.15 alpha:1];
}

#pragma mark - Liquid Glass 外观

// iOS 26/27 的 UIGlassEffect（Liquid Glass）。运行时探测，老系统退回毛玻璃。
static UIVisualEffect *JHLiquidGlassEffect(void) {
    static UIVisualEffect *effect = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class glass = NSClassFromString(@"UIGlassEffect");
        if (glass) {
            // UIGlassEffect：iOS 26 起提供（有 UIGlassEffectStyleRegular / Clear）
            id obj = [[glass alloc] init];
            if ([glass respondsToSelector:NSSelectorFromString(@"effectWithStyle:")]) {
                id (*call)(id, SEL, NSInteger) = (id (*)(id, SEL, NSInteger))objc_msgSend;
                obj = call(glass, NSSelectorFromString(@"effectWithStyle:"), 0); // 0 = regular
            }
            if ([obj isKindOfClass:[UIVisualEffect class]]) effect = (UIVisualEffect *)obj;
        }
        if (!effect) {
            effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        }
    });
    return effect;
}

#pragma mark - 穿透式悬浮层

// 空白处触摸必须穿透到下面的微信窗口：
// UIWindow 的 hitTest 在子视图没命中时会返回 window 自己，必须在 window 层
// 把「命中自身/根视图」返回 nil，UIApplication 才会继续往低层级窗口找。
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
@property (nonatomic, strong) UIButton *logButton;
@property (nonatomic, strong) UIButton *orderButton;
@property (nonatomic, strong) UIButton *clearButton;
@property (nonatomic, strong) UIView *optionsView;
@property (nonatomic, strong) UIButton *minButton;
@property (nonatomic, strong) UIButton *minusButton;
@property (nonatomic, strong) UIButton *plusButton;
@property (nonatomic, strong) UILabel *coeffLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *recentLabel;
@property (nonatomic, copy) NSString *lastInfo;
@property (nonatomic, assign) int jumpCount;
@property (nonatomic, assign) BOOL showStatusLine;   // 运行中：识别 → 按压
@property (nonatomic, assign) BOOL showJumpIndex;    // 第 N 跳
@property (nonatomic, assign) BOOL showDistance;     // 距离 XX
@property (nonatomic, assign) BOOL showPressTime;    // 按压 XX 秒
@property (nonatomic, assign) BOOL showCoeffInfo;    // 系数 XX
@property (nonatomic, assign) double lastDist;
@property (nonatomic, assign) double lastPress;
@property (nonatomic, assign) int pillContent;   // 0=系数 1=第N跳 2=距离 3=按压 4=状态
@property (nonatomic, assign) int detectOrder;    // 0=标准 1=白点优先 2=不用白点
@property (nonatomic, assign) CGFloat coeff;
@property (atomic, assign) BOOL running;
@property (nonatomic, assign) kJHUIState uiState;
@property (nonatomic, strong) dispatch_queue_t workQueue;
@property (nonatomic, copy) NSString *logPath;        // 本次会话日志文件
@property (nonatomic, copy) NSString *lastFailReason; // 最近一次失败原因
@property (nonatomic, copy) NSString *lastFailShot;   // 最近一次失败快照文件名
@property (nonatomic, strong) NSMutableArray *burstFrames; // 上一跳松手后的连续抓帧
@property (nonatomic, strong) UIImage *lastPreShot;        // 上一跳按下前的原始帧
+ (instancetype)shared;
- (void)tryInstall;
- (void)installOpenGesture;
@end

@implementation JHManager {
    JHJumpLog _log[kJHLogCap];
    int       _logCount;
    int       _logHead;
}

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
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        // 清理后续版本遗留的参数键（v1.1 不存在自适应/缩放）
        [d removeObjectForKey:@"DSHJumpHelper.k"];
        [d removeObjectForKey:@"DSHJumpHelper.m"];
        [d removeObjectForKey:@"DSHJumpHelper.adaptOn"];
        [d removeObjectForKey:@"DSHJumpHelper.adapt"];
        [d synchronize];

        _coeff = [d objectForKey:kJHKeyCoeff] ? (CGFloat)[d doubleForKey:kJHKeyCoeff] : kJHDefaultCoeff;
        _coeff = MAX(kJHMinCoeff, MIN(kJHMaxCoeff, _coeff));
        NSInteger st = [d objectForKey:kJHKeyUI] ? [d integerForKey:kJHKeyUI] : kJHPanel;
        if (st < kJHUIHidden || st > kJHPanel) st = kJHPanel;
        _uiState = (kJHUIState)st;
        _lastInfo = @"第 0 跳：还没跳。";
        _showStatusLine = ([d objectForKey:@"DSHJumpHelper.showStatus"] == nil) ? YES : [d boolForKey:@"DSHJumpHelper.showStatus"];
        _showJumpIndex  = ([d objectForKey:@"DSHJumpHelper.showIdx"] == nil) ? YES : [d boolForKey:@"DSHJumpHelper.showIdx"];
        _showDistance   = ([d objectForKey:@"DSHJumpHelper.showDist"] == nil) ? YES : [d boolForKey:@"DSHJumpHelper.showDist"];
        _showPressTime  = ([d objectForKey:@"DSHJumpHelper.showPress"] == nil) ? YES : [d boolForKey:@"DSHJumpHelper.showPress"];
        _showCoeffInfo  = ([d objectForKey:@"DSHJumpHelper.showCoeff"] == nil) ? YES : [d boolForKey:@"DSHJumpHelper.showCoeff"];
        _pillContent    = ([d objectForKey:@"DSHJumpHelper.pillContent"] == nil) ? 0 : (int)[d integerForKey:@"DSHJumpHelper.pillContent"];
        _detectOrder    = ([d objectForKey:@"DSHJumpHelper.detectOrder"] == nil) ? 0 : (int)[d integerForKey:@"DSHJumpHelper.detectOrder"];
        JHDetectSetOrder(_detectOrder);

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(bootstrap)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(bootstrap)
                                                     name:UIWindowDidBecomeKeyNotification
                                                   object:nil];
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

#pragma mark 三指长按呼出面板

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
        UILongPressGestureRecognizer *g =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                          action:@selector(onThreeFingerLongPress:)];
        g.numberOfTouchesRequired = 3;
        g.minimumPressDuration = 0.5;
        g.cancelsTouchesInView = NO;   // 不影响微信自己的手势
        g.delaysTouchesBegan = NO;
        g.delaysTouchesEnded = NO;
        [w addGestureRecognizer:g];
        objc_setAssociatedObject(w, kJHGestureKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

- (void)onThreeFingerLongPress:(UILongPressGestureRecognizer *)g {
    // 三指按住达到 0.5 秒（Began）就立刻呼出面板，不需要等手松开
    if (g.state != UIGestureRecognizerStateBegan) return;
    // 震动反馈：呼出面板时给一次中等力度回弹，确认手势被识别到
    if (@available(iOS 10.0, *)) {
        UIImpactFeedbackGenerator *gen =
            [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [gen prepare];
        [gen impactOccurred];
    }
    [self setUIState:kJHPanel];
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
    [b setTitleColor:JHPrimaryTextColor() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    b.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.14];
    b.layer.cornerRadius = 7;
    b.clipsToBounds = YES;
    return b;
}

- (void)buildUI {
    const CGFloat PW = 300, PH = 192;

    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, PW, PH)];
    panel.backgroundColor = [UIColor clearColor];   // 液态玻璃自带半透明
    panel.layer.cornerRadius = 22;
    panel.layer.cornerCurve = kCACornerCurveContinuous;
    panel.layer.borderWidth = 0.8;
    panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
    panel.clipsToBounds = YES;
    panel.userInteractionEnabled = YES;
    self.panel = panel;

    // iOS 26/27 液态玻璃背景（老系统退回毛玻璃）
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:JHLiquidGlassEffect()];
    glass.frame = panel.bounds;
    glass.userInteractionEnabled = NO;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    glass.layer.cornerRadius = 22;
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    glass.clipsToBounds = YES;
    [panel addSubview:glass];
    [panel sendSubviewToBack:glass];

    // 液态玻璃：不压暗，改成极浅的一层提亮，让文字用深色显示
    UIView *tint = [[UIView alloc] initWithFrame:panel.bounds];
    tint.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    tint.userInteractionEnabled = NO;
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [panel addSubview:tint];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 8, 150, 26)];
    title.text = @"跳跳侠 v1.1.0+L18";
    title.textColor = JHPrimaryTextColor();
    title.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    title.userInteractionEnabled = YES;
    UILongPressGestureRecognizer *titleLP =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onPillLongPress:)];
    titleLP.minimumPressDuration = 0.45;
    [title addGestureRecognizer:titleLP];
    [panel addSubview:title];

    UIButton *minBtn = [self mkSmall:@"缩小" w:44];
    minBtn.frame = CGRectMake(PW - 44 - 58, 9, 44, 26);
    [minBtn addTarget:self action:@selector(onMinimizeTapped) forControlEvents:UIControlEventTouchUpInside];
    self.minButton = minBtn;
    [panel addSubview:minBtn];

    UIButton *closeBtn = [self mkSmall:@"关闭" w:44];
    closeBtn.frame = CGRectMake(PW - 44 - 8, 9, 44, 26);
    [closeBtn addTarget:self action:@selector(onCloseTapped) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:closeBtn];

    UILabel *kLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 44, 34, 30)];
    kLabel.text = @"系数";
    kLabel.textColor = JHSecondaryTextColor();
    kLabel.font = [UIFont systemFontOfSize:12];
    [panel addSubview:kLabel];

    UIButton *minus = [self mkButton:@"−" w:34 h:30 fontSize:19 color:[UIColor colorWithWhite:0.05 alpha:0.14]];
    [minus setTitleColor:JHPrimaryTextColor() forState:UIControlStateNormal];
    minus.frame = CGRectMake(50, 44, 34, 30);
    [minus addTarget:self action:@selector(onMinusTapped) forControlEvents:UIControlEventTouchUpInside];
    self.minusButton = minus;
    [panel addSubview:minus];

    UILabel *cv = [[UILabel alloc] initWithFrame:CGRectMake(88, 44, 54, 30)];
    cv.textAlignment = NSTextAlignmentCenter;
    cv.textColor = JHPrimaryTextColor();
    cv.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
    cv.userInteractionEnabled = YES;
    UILongPressGestureRecognizer *lp =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onCoeffLongPress:)];
    lp.minimumPressDuration = 0.5;
    [cv addGestureRecognizer:lp];
    self.coeffLabel = cv;
    [panel addSubview:cv];

    UIButton *plus = [self mkButton:@"+" w:34 h:30 fontSize:19 color:[UIColor colorWithWhite:0.05 alpha:0.14]];
    [plus setTitleColor:JHPrimaryTextColor() forState:UIControlStateNormal];
    plus.frame = CGRectMake(146, 44, 34, 30);
    [plus addTarget:self action:@selector(onPlusTapped) forControlEvents:UIControlEventTouchUpInside];
    self.plusButton = plus;
    [panel addSubview:plus];

    UILabel *st = [[UILabel alloc] initWithFrame:CGRectMake(14, 78, 272, 18)];
    st.textColor = JHSecondaryTextColor();
    st.font = [UIFont systemFontOfSize:11];
    self.statusLabel = st;
    [panel addSubview:st];

    UILabel *rc = [[UILabel alloc] initWithFrame:CGRectMake(14, 98, 272, 36)];
    rc.numberOfLines = 2;
    rc.textColor = JHSecondaryTextColor();
    rc.font = [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.recentLabel = rc;
    [panel addSubview:rc];

    UIButton *order = [self mkButton:@"标准" w:104 h:30 fontSize:11.5
                               color:[UIColor colorWithWhite:0.05 alpha:0.14]];
    order.frame = CGRectMake(182, 44, 104, 30);
    [order setTitleColor:JHPrimaryTextColor() forState:UIControlStateNormal];
    [order addTarget:self action:@selector(onDetectOrderTapped) forControlEvents:UIControlEventTouchUpInside];
    self.orderButton = order;
    [panel addSubview:order];

    UIButton *run = [self mkButton:@"自动跳" w:136 h:38 fontSize:14
                             color:[UIColor colorWithRed:0.08 green:0.60 blue:0.30 alpha:0.96]];
    run.frame = CGRectMake(14, 142, 136, 38);
    [run addTarget:self action:@selector(onToggleTapped) forControlEvents:UIControlEventTouchUpInside];
    self.toggleButton = run;
    [panel addSubview:run];

    UIButton *logBtn = [self mkButton:@"日志" w:60 h:38 fontSize:13 color:[UIColor colorWithWhite:0.05 alpha:0.14]];
    [logBtn setTitleColor:JHPrimaryTextColor() forState:UIControlStateNormal];
    logBtn.frame = CGRectMake(156, 142, 60, 38);
    [logBtn addTarget:self action:@selector(onExportLogTapped) forControlEvents:UIControlEventTouchUpInside];
    self.logButton = logBtn;
    [panel addSubview:logBtn];

    // 一键清空：插件文件夹里的日志和图片
    UIButton *clearBtn = [self mkButton:@"清空" w:64 h:38 fontSize:13
                                  color:[UIColor colorWithRed:0.75 green:0.18 blue:0.16 alpha:0.92]];
    clearBtn.frame = CGRectMake(222, 142, 64, 38);
    [clearBtn addTarget:self action:@selector(onClearFilesTapped) forControlEvents:UIControlEventTouchUpInside];
    self.clearButton = clearBtn;
    [panel addSubview:clearBtn];

    UIPanGestureRecognizer *pan =
        [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    pan.cancelsTouchesInView = NO;
    [panel addGestureRecognizer:pan];

    // 缩小后：胶囊（104×32），和之前一样
    UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 104, 32)];
    pill.backgroundColor = [UIColor clearColor];
    pill.layer.cornerRadius = 16;
    pill.layer.cornerCurve = kCACornerCurveContinuous;
    pill.layer.borderWidth = 0.8;
    pill.layer.borderColor = [UIColor colorWithWhite:0 alpha:0.22].CGColor;
    pill.clipsToBounds = YES;
    pill.userInteractionEnabled = YES;
    self.pill = pill;

    UIVisualEffectView *pillGlass = [[UIVisualEffectView alloc] initWithEffect:JHLiquidGlassEffect()];
    pillGlass.frame = pill.bounds;
    pillGlass.userInteractionEnabled = NO;
    pillGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    pillGlass.layer.cornerRadius = 16;
    pillGlass.layer.cornerCurve = kCACornerCurveContinuous;
    pillGlass.clipsToBounds = YES;
    [pill addSubview:pillGlass];
    [pill sendSubviewToBack:pillGlass];

    UIView *pillTint = [[UIView alloc] initWithFrame:pill.bounds];
    pillTint.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    pillTint.userInteractionEnabled = NO;
    pillTint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [pill addSubview:pillTint];

    UILabel *pt = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 104, 32)];
    pt.tag = 1001;
    pt.textAlignment = NSTextAlignmentCenter;
    pt.textColor = JHPrimaryTextColor();
    pt.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    [pill addSubview:pt];

    [pill addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onPillTapped)]];
    UIPanGestureRecognizer *pan2 =
        [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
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
    CGPoint c = CGPointMake(screen.width / 2.0, topSafe + self.panel.bounds.size.height / 2.0 + 8.0);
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

- (void)onMinimizeTapped {
    // 胶囊出现在「缩小」按钮原来的位置（而不是固定到面板中心）
    if (self.minButton) {
        CGPoint c = [self.minButton convertPoint:CGPointMake(self.minButton.bounds.size.width / 2.0,
                                                             self.minButton.bounds.size.height / 2.0)
                                         toView:self.overlayWindow];
        self.pill.center = [self clampCenter:c forView:self.pill];
    }
    [self setUIState:kJHPill];
}
- (void)onCloseTapped    { [self setUIState:kJHUIHidden]; }
- (void)onPillTapped     { [self setUIState:kJHPanel]; }

- (void)onPillLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    if (@available(iOS 10.0, *)) {
        UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [gen prepare];
        [gen impactOccurred];
    }
    [self showInfoOptions];
}

// 长按「跳跳侠」弹出：5 个信息项各自 隐藏/显示
- (void)showInfoOptions {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self showInfoOptions]; }); return; }
    if (!self.optionsView) [self buildOptionsView];
    CGSize scr = UIScreen.mainScreen.bounds.size;
    if (self.optionsView.center.x == 0 && self.optionsView.center.y == 0) {
        self.optionsView.center = CGPointMake(scr.width / 2.0, scr.height / 2.0);
    } else if (self.optionsView.frame.origin.x == 0 && self.optionsView.frame.origin.y == 0) {
        self.optionsView.center = CGPointMake(scr.width / 2.0, scr.height / 2.0);
    }
    self.optionsView.hidden = NO;
    [self syncOptionsSwitches];
    [self.overlayVC.view bringSubviewToFront:self.optionsView];
}

- (void)buildOptionsView {
    const CGFloat OW = 268, RH = 34, HH = 34, BH = 42;
    const CGFloat OH = HH + RH * 5 + RH + BH + 12;

    UIView *ov = [[UIView alloc] initWithFrame:CGRectMake(0, 0, OW, OH)];
    ov.backgroundColor = [UIColor clearColor];
    ov.layer.cornerRadius = 20;
    ov.layer.cornerCurve = kCACornerCurveContinuous;
    ov.layer.borderWidth = 0.8;
    ov.layer.borderColor = [UIColor colorWithWhite:0 alpha:0.25].CGColor;
    ov.clipsToBounds = YES;
    ov.userInteractionEnabled = YES;
    self.optionsView = ov;

    UIVisualEffectView *g = [[UIVisualEffectView alloc] initWithEffect:JHLiquidGlassEffect()];
    g.frame = ov.bounds;
    g.userInteractionEnabled = NO;
    g.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    g.layer.cornerRadius = 20;
    g.clipsToBounds = YES;
    [ov addSubview:g];
    [ov sendSubviewToBack:g];

    UIView *tt = [[UIView alloc] initWithFrame:ov.bounds];
    tt.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    tt.userInteractionEnabled = NO;
    tt.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [ov addSubview:tt];

    UILabel *head = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, OW - 32, 20)];
    head.text = @"显示 / 隐藏";
    head.textColor = JHPrimaryTextColor();
    head.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [ov addSubview:head];

    NSArray<NSString *> *names = @[@"运行中：识别 → 按压", @"第 N 跳", @"距离 XX", @"按压 XX 秒", @"系数 XX"];
    for (int i = 0; i < 5; i++) {
        CGFloat y = HH + RH * i;
        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(16, y, OW - 76, RH)];
        lb.text = names[i];
        lb.textColor = JHPrimaryTextColor();
        lb.font = [UIFont systemFontOfSize:12];
        [ov addSubview:lb];

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(OW - 66, y + 3, 51, 31)];
        sw.tag = 3000 + i;
        sw.onTintColor = [UIColor colorWithRed:0.13 green:0.62 blue:0.32 alpha:1];
        [sw addTarget:self action:@selector(onOptionSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        [ov addSubview:sw];
    }

    CGFloat cy = HH + RH * 5;
    UILabel *pickLb = [[UILabel alloc] initWithFrame:CGRectMake(16, cy, 120, RH)];
    pickLb.text = @"缩小后显示";
    pickLb.textColor = JHPrimaryTextColor();
    pickLb.font = [UIFont systemFontOfSize:12];
    [ov addSubview:pickLb];

    UIButton *pick = [self mkButton:@"" w:120 h:28 fontSize:12
                              color:[UIColor colorWithWhite:0.05 alpha:0.14]];
    pick.frame = CGRectMake(OW - 136, cy + 3, 120, 28);
    [pick setTitleColor:JHPrimaryTextColor() forState:UIControlStateNormal];
    pick.tag = 4000;
    [pick addTarget:self action:@selector(onPillContentTapped) forControlEvents:UIControlEventTouchUpInside];
    [ov addSubview:pick];

    UIButton *done = [self mkButton:@"完成" w:OW - 32 h:BH - 10 fontSize:13
                             color:[UIColor colorWithWhite:0.05 alpha:0.14]];
    done.frame = CGRectMake(16, HH + RH * 6 + 6, OW - 32, BH - 10);
    [done setTitleColor:JHPrimaryTextColor() forState:UIControlStateNormal];
    [done addTarget:self action:@selector(onOptionsDone) forControlEvents:UIControlEventTouchUpInside];
    [ov addSubview:done];

    [self.overlayVC.view addSubview:ov];
    ov.hidden = YES;
}

- (void)syncOptionsSwitches {
    NSArray<NSNumber *> *vals = @[@(self.showStatusLine), @(self.showJumpIndex), @(self.showDistance),
                                  @(self.showPressTime), @(self.showCoeffInfo)];
    for (int i = 0; i < 5; i++) {
        UISwitch *sw = (UISwitch *)[self.optionsView viewWithTag:3000 + i];
        if (sw) sw.on = vals[i].boolValue;
    }
    UIButton *pick = (UIButton *)[self.optionsView viewWithTag:4000];
    if (pick) [pick setTitle:[self pillContentNames][self.pillContent] forState:UIControlStateNormal];
}

- (void)onOptionSwitchChanged:(UISwitch *)sw {
    [self toggleInfoItem:sw.tag - 3000];
}

- (NSArray<NSString *> *)pillContentNames {
    return @[@"系数", @"第 N 跳", @"距离", @"按压", @"状态"];
}

- (void)onPillContentTapped {
    self.pillContent = (self.pillContent + 1) % 5;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setInteger:self.pillContent forKey:@"DSHJumpHelper.pillContent"];
    [d synchronize];
    UIButton *pick = (UIButton *)[self.optionsView viewWithTag:4000];
    [pick setTitle:[self pillContentNames][self.pillContent] forState:UIControlStateNormal];
    [self refreshLabels];
}

- (NSArray<NSString *> *)detectOrderNames {
    return @[@"标准", @"小白", @"不用白点"];
}

- (void)onDetectOrderTapped {
    self.detectOrder = (self.detectOrder + 1) % 3;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setInteger:self.detectOrder forKey:@"DSHJumpHelper.detectOrder"];
    [d synchronize];
    JHDetectSetOrder(self.detectOrder);
    [self refreshLabels];
}

- (void)onOptionsDone {
    self.optionsView.hidden = YES;
}

- (void)toggleInfoItem:(int)i {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    switch (i) {
        case 0: self.showStatusLine = !self.showStatusLine; [d setBool:self.showStatusLine forKey:@"DSHJumpHelper.showStatus"]; break;
        case 1: self.showJumpIndex = !self.showJumpIndex;  [d setBool:self.showJumpIndex forKey:@"DSHJumpHelper.showIdx"]; break;
        case 2: self.showDistance = !self.showDistance;    [d setBool:self.showDistance forKey:@"DSHJumpHelper.showDist"]; break;
        case 3: self.showPressTime = !self.showPressTime;  [d setBool:self.showPressTime forKey:@"DSHJumpHelper.showPress"]; break;
        case 4: self.showCoeffInfo = !self.showCoeffInfo;  [d setBool:self.showCoeffInfo forKey:@"DSHJumpHelper.showCoeff"]; break;
        default: break;
    }
    [d synchronize];
    [self refreshLabels];
}

- (void)setAllInfoVisible:(BOOL)on {
    self.showStatusLine = on; self.showJumpIndex = on; self.showDistance = on;
    self.showPressTime = on; self.showCoeffInfo = on;
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:on forKey:@"DSHJumpHelper.showStatus"];
    [d setBool:on forKey:@"DSHJumpHelper.showIdx"];
    [d setBool:on forKey:@"DSHJumpHelper.showDist"];
    [d setBool:on forKey:@"DSHJumpHelper.showPress"];
    [d setBool:on forKey:@"DSHJumpHelper.showCoeff"];
    [d synchronize];
    [self refreshLabels];
}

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
    self.coeffLabel.text = [NSString stringWithFormat:@"%.2f", self.coeff];
    UILabel *pt = (UILabel *)[self.pill viewWithTag:1001];
    switch (self.pillContent) {
        case 1: pt.text = [NSString stringWithFormat:@"第 %d 跳", _jumpCount]; break;
        case 2: pt.text = [NSString stringWithFormat:@"距 %.0f", self.lastDist]; break;
        case 3: pt.text = [NSString stringWithFormat:@"按 %.2f", self.lastPress]; break;
        case 4: pt.text = self.running ? @"运行中" : @"就绪"; break;
        default: pt.text = [NSString stringWithFormat:@"跳 %.2f", self.coeff]; break;
    }
    [self.orderButton setTitle:[self detectOrderNames][self.detectOrder] forState:UIControlStateNormal];
    BOOL run = self.running;
    [self.toggleButton setTitle:(run ? @"停止" : @"自动跳") forState:UIControlStateNormal];
    self.toggleButton.backgroundColor = run
        ? [UIColor colorWithRed:0.85 green:0.20 blue:0.18 alpha:0.96]
        : [UIColor colorWithRed:0.08 green:0.60 blue:0.30 alpha:0.96];

    self.statusLabel.hidden = !self.showStatusLine;
    self.statusLabel.text = run
        ? @"运行中：识别 → 按压"
        : ([JHTouch isAvailable] ? @"就绪（三指长按屏幕呼出面板）" : @"触摸注入不可用，点自动跳看原因");

    // 第 N 跳 / 距离 / 按压 / 系数：各自独立显示开关
    NSMutableArray *parts = [NSMutableArray array];
    if (self.showJumpIndex) [parts addObject:[NSString stringWithFormat:@"第 %d 跳", _jumpCount]];
    if (self.showDistance)  [parts addObject:[NSString stringWithFormat:@"距离 %.0f", self.lastDist]];
    if (self.showPressTime) [parts addObject:[NSString stringWithFormat:@"按压 %.3f 秒", self.lastPress]];
    if (self.showCoeffInfo) [parts addObject:[NSString stringWithFormat:@"系数 %.2f", self.coeff]];
    self.recentLabel.text = parts.count ? [parts componentsJoinedByString:@"   "] : @"";
    self.recentLabel.hidden = (parts.count == 0);
    [self layoutPanelRows];
}

// 按可见行重排面板：隐藏了就收掉那一块高度，按钮行跟着上移
- (void)layoutPanelRows {
    CGFloat y = 78;
    if (self.showStatusLine) {
        self.statusLabel.frame = CGRectMake(14, y, 272, 18);
        y += 20;
    }
    BOOL hasRecent = !self.recentLabel.hidden && self.recentLabel.text.length > 0;
    if (hasRecent) {
        self.recentLabel.frame = CGRectMake(14, y, 272, 36);
        y += 38;
    }
    CGFloat btnY = y + 4;
    self.toggleButton.frame = CGRectMake(14, btnY, 136, 38);
    self.logButton.frame = CGRectMake(156, btnY, 60, 38);
    self.clearButton.frame = CGRectMake(222, btnY, 64, 38);

    CGFloat newH = btnY + 38 + 12;
    if (fabs(newH - self.panel.bounds.size.height) > 0.5) {
        CGRect f = self.panel.frame;
        CGFloat top = f.origin.y;
        f.size.height = newH;
        f.origin.y = top;
        self.panel.frame = f;
    }
}

- (void)setRecentInfo:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.lastInfo = text;
        [self refreshLabels];
    });
}

- (void)resetJumpCount {
    dispatch_async(dispatch_get_main_queue(), ^{
        _jumpCount = 0;
        self.lastInfo = @"第 0 跳：还没跳。";
        [self refreshLabels];
    });
}

#pragma mark 参数

- (void)persistCoeff {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setDouble:self.coeff forKey:kJHKeyCoeff];
    [d synchronize];
}

- (void)onMinusTapped {
    if (self.running) return;
    self.coeff = roundf((self.coeff - 0.05f) * 100.0f) / 100.0f;
    if (self.coeff < kJHMinCoeff) self.coeff = kJHMinCoeff;
    [self persistCoeff];
    [self refreshLabels];
}

- (void)onPlusTapped {
    if (self.running) return;
    self.coeff = roundf((self.coeff + 0.05f) * 100.0f) / 100.0f;
    if (self.coeff > kJHMaxCoeff) self.coeff = kJHMaxCoeff;
    [self persistCoeff];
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

// 低开销截图：afterScreenUpdates:NO（用于连拍，避免每跳 4 次重渲染导致卡顿）
- (UIImage *)cheapSnapshot {
    UIWindow *host = [self activeGameWindow];
    if (!host) return nil;
    UIGraphicsBeginImageContextWithOptions(host.bounds.size, NO, 1.0);
    [host drawViewHierarchyInRect:host.bounds afterScreenUpdates:NO];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

static double JHMedian3(double a, double b, double c) {
    if (a > b) { double t = a; a = b; b = t; }
    if (b > c) { double t = b; b = c; c = t; }
    if (a > b) { double t = a; a = b; b = t; }
    return b;
}

// 三帧投票：连拍 3 帧（间隔 60ms）分别识别，坐标取中位数。
// 单帧抖一下不会带偏结果；两帧成功就继续，三帧都在但散得太开就再取一轮。
- (BOOL)detectStable:(JHDetectResult *)out shotOut:(UIImage **)shotOut {
    for (int round = 0; round < 2; round++) {
        JHDetectResult r[3];
        BOOL ok[3] = {NO, NO, NO};
        UIImage *imgs[3] = {nil, nil, nil};

        for (int i = 0; i < 3; i++) {
            if (i > 0) [NSThread sleepForTimeInterval:0.06];
            __block UIImage *im = nil;
            if (i == 0) {
                dispatch_sync(dispatch_get_main_queue(), ^{ im = [self snapshotGameWindow]; });
            } else {
                dispatch_sync(dispatch_get_main_queue(), ^{ im = [self cheapSnapshot]; });
            }
            imgs[i] = im;
            memset(&r[i], 0, sizeof(JHDetectResult));
            if (im) ok[i] = [self detectImage:im result:&r[i]];
        }

        NSMutableArray<NSNumber *> *hit = [NSMutableArray array];
        for (int i = 0; i < 3; i++) if (ok[i]) [hit addObject:@(i)];
        if (shotOut) *shotOut = imgs[0] ?: (imgs[1] ?: imgs[2]);

        if (hit.count == 0) continue;

        int i0 = hit[0].intValue;
        if (hit.count == 1) { *out = r[i0]; return YES; }   // 只有一帧成功也先用

        int i1 = hit[1].intValue;
        JHDetectResult m = r[i0];
        if (hit.count == 2) {
            m.pieceX = (float)((r[i0].pieceX + r[i1].pieceX) / 2.0);
            m.pieceY = (float)((r[i0].pieceY + r[i1].pieceY) / 2.0);
            m.targetX = (float)((r[i0].targetX + r[i1].targetX) / 2.0);
            m.targetY = (float)((r[i0].targetY + r[i1].targetY) / 2.0);
            m.targetBoxW = (float)((r[i0].targetBoxW + r[i1].targetBoxW) / 2.0);
            m.targetBoxH = (float)((r[i0].targetBoxH + r[i1].targetBoxH) / 2.0);
            m.targetConfident = (r[i0].targetConfident && r[i1].targetConfident) ? 1 : 0;
        } else {
            int i2 = hit[2].intValue;
            m.pieceX = (float)JHMedian3(r[i0].pieceX, r[i1].pieceX, r[i2].pieceX);
            m.pieceY = (float)JHMedian3(r[i0].pieceY, r[i1].pieceY, r[i2].pieceY);
            m.targetX = (float)JHMedian3(r[i0].targetX, r[i1].targetX, r[i2].targetX);
            m.targetY = (float)JHMedian3(r[i0].targetY, r[i1].targetY, r[i2].targetY);
            m.targetBoxW = (float)JHMedian3(r[i0].targetBoxW, r[i1].targetBoxW, r[i2].targetBoxW);
            m.targetBoxH = (float)JHMedian3(r[i0].targetBoxH, r[i1].targetBoxH, r[i2].targetBoxH);
            int conf = r[i0].targetConfident + r[i1].targetConfident + r[i2].targetConfident;
            m.targetConfident = (conf >= 2) ? 1 : 0;

            // 三帧散得离谱 = 这一帧画面还在动，重取一轮
            double dpx = fabs(r[i0].pieceX - r[i2].pieceX);
            double dpy = fabs(r[i0].pieceY - r[i2].pieceY);
            if (round == 0 && (dpx > 12.0 || dpy > 12.0)) continue;
        }

        m.distance = (float)hypot((double)m.targetX - (double)m.pieceX,
                                  (double)m.targetY - (double)m.pieceY);
        *out = m;
        return YES;
    }
    return NO;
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

#pragma mark 调试图（v1.1 的长按系数存图）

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

    if (res && res->ok) {
        NSDictionary *attrs = @{ NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium],
                                 NSForegroundColorAttributeName: [UIColor colorWithRed:1 green:0.85 blue:0.1 alpha:1] };
        NSString *info = [NSString stringWithFormat:@"棋子(%.0f,%.0f) 目标(%.0f,%.0f) 距离%.1f 按压%.3fs 系数%.2f",
                          res->pieceX, res->pieceY, res->targetX, res->targetY,
                          res->distance, res->distance * self.coeff / kJHNormWidth, self.coeff];
        UIBezierPath *pb = [UIBezierPath bezierPathWithRect:CGRectMake(res->pieceBoxX * k, res->pieceBoxY * k,
                                                                       res->pieceBoxW * k, res->pieceBoxH * k)];
        pb.lineWidth = 2.0; [[UIColor colorWithRed:1 green:0.25 blue:0.25 alpha:1] setStroke]; [pb stroke];
        JHDrawCross(CGPointMake(res->pieceX * k, res->pieceY * k), 9.0, [UIColor colorWithRed:1 green:0.1 blue:0.1 alpha:1]);

        UIBezierPath *tb = [UIBezierPath bezierPathWithRect:CGRectMake(res->targetBoxX * k, res->targetBoxY * k,
                                                                       res->targetBoxW * k, res->targetBoxH * k)];
        tb.lineWidth = 2.0; [[UIColor colorWithRed:0.3 green:0.6 blue:1 alpha:1] setStroke]; [tb stroke];
        JHDrawCross(CGPointMake(res->targetX * k, res->targetY * k), 9.0, [UIColor colorWithRed:0.1 green:0.9 blue:0.2 alpha:1]);

        UIBezierPath *ln = [UIBezierPath bezierPath];
        [ln moveToPoint:CGPointMake(res->pieceX * k, res->pieceY * k)];
        [ln addLineToPoint:CGPointMake(res->targetX * k, res->targetY * k)];
        ln.lineWidth = 2.0; [[UIColor colorWithRed:1 green:0.8 blue:0.1 alpha:1] setStroke]; [ln stroke];

        [info drawAtPoint:CGPointMake(10, 10) withAttributes:attrs];
    } else {
        NSDictionary *attrs = @{ NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
                                 NSForegroundColorAttributeName: [UIColor colorWithRed:1 green:0.3 blue:0.2 alpha:1] };
        [@"识别失败" drawAtPoint:CGPointMake(10, 10) withAttributes:attrs];
    }

    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!out) return;

    NSString *dir = [self documentsDir];
    if (dir.length) {
        [UIImagePNGRepresentation(out) writeToFile:[dir stringByAppendingPathComponent:@"JumpHelper_debug.png"]
                                       atomically:YES];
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
    if (![self activeGameWindow]) { [self alertTitle:@"保存失败" message:@"没有可用的微信画面。"]; return; }
    UIImage *shot = [self snapshotGameWindow];
    if (!shot) { [self alertTitle:@"保存失败" message:@"截取微信画面失败。"]; return; }
    JHDetectResult r;
    memset(&r, 0, sizeof(r));
    BOOL ok = [self detectImage:shot result:&r];
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *usage = [bundle objectForInfoDictionaryKey:@"NSPhotoLibraryAddUsageDescription"];
    if (!usage) usage = [bundle objectForInfoDictionaryKey:@"NSPhotoLibraryUsageDescription"];
    BOOL toAlbum = usage.length > 0;
    [self saveDebugImageFromShot:shot result:(ok ? &r : NULL) toAlbum:toAlbum];

    NSString *msg;
    if (ok) {
        msg = [NSString stringWithFormat:@"棋子(%.1f,%.1f) 目标(%.1f,%.1f)\n距离 %.1f，按压 %.3f 秒\n系数 %.2f%@",
                                         r.pieceX, r.pieceY, r.targetX, r.targetY, r.distance,
                                         r.distance * self.coeff / kJHNormWidth, self.coeff,
                                         toAlbum ? @"\n截图已存到相册「最近项目」" : @"\n截图已存到 Documents/JumpHelper_debug.png"];
    } else {
        msg = [NSString stringWithFormat:@"没有识别到棋子和目标。\n请停在跳一跳静止画面再试。\n%@",
                                         toAlbum ? @"截图已存到相册「最近项目」" : @"截图已存到 Documents/JumpHelper_debug.png"];
    }
    [self alertTitle:(ok ? @"识别正常" : @"识别失败") message:msg];
}

#pragma mark 诊断日志（完整记录 + 失败快照 + 原因分析）

// 所有日志与图片都放在 Documents/JumpHelper/ 下，不再散落到 Documents 根目录
- (NSString *)documentsDir {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!docs.length) return nil;
    NSString *dir = [docs stringByAppendingPathComponent:@"JumpHelper"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dir]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }
    return dir;
}

- (NSString *)stamp {
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyyMMdd_HHmmss";
    return [df stringFromDate:[NSDate date]];
}

// 每次点「自动跳」开一个新会话文件，从第一跳记到结束
- (void)beginSession {
    NSString *dir = [self documentsDir];
    if (!dir.length) return;
    NSString *name = [NSString stringWithFormat:@"JumpHelper_log_%@.csv", [self stamp]];
    self.logPath = [dir stringByAppendingPathComponent:name];
    @synchronized (self) { _logCount = 0; _logHead = 0; }
    self.lastFailReason = nil;
    self.lastFailShot = nil;
    NSString *header = @"idx,t_s,piece_x,piece_y,target_x,target_y,target_w,target_h,target_confident,piece_source,distance,press_s,next_ok,next_piece_x,next_piece_y,moved,note\n";
    [header writeToFile:self.logPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (void)appendLogLine:(NSString *)line {
    if (!self.logPath.length) return;
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:self.logPath];
    if (!fh) return;
    @try {
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    } @catch (__unused NSException *ex) {}
    [fh closeFile];
}

// 一行记录（note 用于标注失败原因）
- (void)appendLog:(JHJumpLog)e note:(NSString *)note {
    @synchronized (self) {
        _log[_logHead] = e;
        _logHead = (_logHead + 1) % kJHLogCap;
        if (_logCount < kJHLogCap) _logCount++;
    }
    NSString *line = [NSString stringWithFormat:
        @"%d,%.2f,%.1f,%.1f,%.1f,%.1f,%.0f,%.0f,%d,%d,%.1f,%.4f,%d,%.1f,%.1f,%d,%@\n",
        e.idx, e.t, e.pieceX, e.pieceY, e.targetX, e.targetY, e.targetW, e.targetH,
        e.targetConfident, e.pieceSource, e.distance, e.press,
        e.nextOk, e.nextPieceX, e.nextPieceY, e.moved, note ?: @""];
    [self appendLogLine:line];
}

- (void)appendLog:(JHJumpLog)e { [self appendLog:e note:@""]; }

// 从这一跳的数据推断失败原因
- (NSString *)analyzeFailure:(JHJumpLog)d {
    NSMutableArray *r = [NSMutableArray array];
    if (d.pieceSource == 1) [r addObject:@"棋子用色块兜底定位，坐标偏差大"];
    if (d.targetConfident == 0) [r addObject:@"目标中心是“上沿+26”估算（泛洪失败），中心可能偏"];
    if (d.targetW > 0 && d.targetW < 70) [r addObject:@"目标框过窄，可能误检或特殊方块"];
    if (d.targetW > 200) [r addObject:@"目标框过宽，泛洪可能漏到侧面"];
    if (d.press <= 0.0505) [r addObject:@"按压触到下界 0.05s"];
    if (d.press >= 2.599) [r addObject:@"按压触到上界 2.60s"];
    if (d.distance < 30) [r addObject:@"距离过近，可能把当前方块当成目标"];
    if (r.count == 0) [r addObject:@"识别与按压数值都在正常范围，可能是落点恰在边缘"];
    return [r componentsJoinedByString:@"；"];
}

// 失败时：立即存快照 + 写一行 FAIL 记录
- (void)onJumpFailure:(JHJumpLog)last shot:(UIImage *)shot burst:(NSArray *)burst preShot:(UIImage *)preShot {
    self.running = NO;   // 同步置位，避免主线程弹窗抢在前面造成「停不下来/再点无反应」
    NSString *reason = [self analyzeFailure:last];
    self.lastFailReason = reason;

    // 快照：失败瞬间的帧 + 按下前的帧 + 松手后的连拍帧，全部落盘
    NSString *dir = [self documentsDir];
    NSMutableArray *saved = [NSMutableArray array];
    if (dir.length) {
        NSString *st = [self stamp];
        if (preShot) {
            NSString *n = [NSString stringWithFormat:@"JumpHelper_fail_%@_0_press.png", st];
            [UIImagePNGRepresentation(preShot) writeToFile:[dir stringByAppendingPathComponent:n] atomically:YES];
            [saved addObject:n];
        }
        for (int i = 0; i < (int)burst.count; i++) {
            UIImage *img = burst[i];
            NSString *n = [NSString stringWithFormat:@"JumpHelper_fail_%@_%d_after.png", st, i];
            [UIImagePNGRepresentation(img) writeToFile:[dir stringByAppendingPathComponent:n] atomically:YES];
            [saved addObject:n];
        }
        if (shot) {
            NSString *n = [NSString stringWithFormat:@"JumpHelper_fail_%@_9_now.png", st];
            [UIImagePNGRepresentation(shot) writeToFile:[dir stringByAppendingPathComponent:n] atomically:YES];
            [saved addObject:n];
        }
        if (self.logPath.length) [saved insertObject:self.logPath.lastPathComponent atIndex:0];
    }
    self.lastFailShot = saved.count ? [saved componentsJoinedByString:@"\n"] : @"-";

    // 记一行带原因的记录
    JHJumpLog e = last;
    e.nextOk = 0;
    e.moved = 0;
    [self appendLog:e note:[NSString stringWithFormat:@"FAIL:%@", reason]];

    // 停
    [self stopWithMessage:[NSString stringWithFormat:
        @"这一跳跳空了。\n\n原因分析：\n%@\n\n已保存：\n日志 %@\n快照 %@\n（都在微信 Documents 目录）",
        reason,
        self.logPath.lastPathComponent ?: @"-",
        self.lastFailShot ?: @"-"]];
}

- (NSString *)logCSV {
    NSMutableString *csv = [NSMutableString stringWithString:
        @"idx,t_s,piece_x,piece_y,target_x,target_y,target_w,target_h,target_confident,piece_source,distance,press_s,next_ok,next_piece_x,next_piece_y,moved\n"];
    @synchronized (self) {
        int n = _logCount;
        for (int i = 0; i < n; i++) {
            int idx = (_logHead - n + i + kJHLogCap * 2) % kJHLogCap;
            JHJumpLog d = _log[idx];
            [csv appendFormat:@"%d,%.2f,%.1f,%.1f,%.1f,%.1f,%.0f,%.0f,%d,%d,%.1f,%.4f,%d,%.1f,%.1f,%d\n",
                d.idx, d.t, d.pieceX, d.pieceY, d.targetX, d.targetY, d.targetW, d.targetH,
                d.targetConfident, d.pieceSource, d.distance, d.press,
                d.nextOk, d.nextPieceX, d.nextPieceY, d.moved];
        }
    }
    return csv;
}

- (void)onClearFilesTapped {
    NSString *dir = [self documentsDir];
    if (!dir.length) { [self alertTitle:@"清空失败" message:@"拿不到目录。"]; return; }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:dir error:nil];
    int n = 0;
    for (NSString *name in items) {
        NSString *p = [dir stringByAppendingPathComponent:name];
        if ([fm removeItemAtPath:p error:nil]) n++;
    }
    @synchronized (self) { _logCount = 0; _logHead = 0; }
    self.logPath = nil;
    self.lastFailShot = nil;
    self.lastFailReason = nil;
    [self alertTitle:[NSString stringWithFormat:@"已清空 %d 个文件", n]
             message:@"日志和截图都已删除。\n下次开始自动跳会重新建日志。"];
}

- (void)onExportLogTapped {
    NSString *dir = [self documentsDir];
    if (!dir.length) { [self alertTitle:@"导出失败" message:@"拿不到 Documents 目录。"]; return; }
    NSString *name = [NSString stringWithFormat:@"JumpHelper_export_%@.csv", [self stamp]];
    NSString *path = [dir stringByAppendingPathComponent:name];

    // 本轮会话文件是「每一跳都实时追加」的，直接整份拷出来（不限条数）
    NSString *content = nil;
    if (self.logPath.length) {
        content = [NSString stringWithContentsOfFile:self.logPath encoding:NSUTF8StringEncoding error:nil];
    }
    int rows = 0;
    if (content.length) {
        for (NSString *line in [content componentsSeparatedByString:@"\n"]) {
            if (line.length) rows++;
        }
        if (rows > 0) rows--;   // 去掉表头
    } else {
        content = [self logCSV];   // 没有会话文件时退回内存缓冲
        rows = _logCount;
    }

    NSError *err = nil;
    [content writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
    if (err) {
        [self alertTitle:@"导出失败" message:err.localizedDescription];
    } else {
        [self alertTitle:@"已导出日志" message:[NSString stringWithFormat:@"%@\n共 %d 条\n\n位置：Documents/JumpHelper/", name, rows]];
    }
}

#pragma mark 自动循环（v1.1.0 逻辑：单帧识别 + 线性按压）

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
    [self beginSession];
    _jumpCount = 0;
    self.lastInfo = @"第 0 跳：刚开始";
    self.running = YES;
    [self refreshLabels];
    __weak typeof(self) weakSelf = self;
    dispatch_async(self.workQueue, ^{ [weakSelf runLoop]; });
}

- (void)runLoop {
    int failures = 0;
    int noMoveStreak = 0;
    JHDetectResult lastRes;
    memset(&lastRes, 0, sizeof(lastRes));
    BOOL haveLast = NO;

    // 诊断日志：上一跳的记录先挂起，等下一帧识别结果回来再补齐
    JHJumpLog pending;
    memset(&pending, 0, sizeof(pending));
    BOOL havePending = NO;
    int jumpIdx = 0;
    CFTimeInterval t0 = CACurrentMediaTime();

    [NSThread sleepForTimeInterval:0.35];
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
            UIImage *votedShot = nil;
            BOOL ok = [self detectStable:&res shotOut:&votedShot];
            if (votedShot) shot = votedShot;
            if (!ok) {
                if (havePending) {
                    // 上一跳之后这一帧识别不到了 → 大概率跳空
                    havePending = NO;
                    [self onJumpFailure:pending shot:shot
                                   burst:self.burstFrames
                                 preShot:self.lastPreShot];
                    return;
                }
                failures++;
                if (failures == 2) {
                    [self saveDebugImageFromShot:shot result:NULL toAlbum:NO];
                }
                if (failures >= 6) {
                    [self stopWithMessage:@"连续识别失败，已停止。\n停在跳一跳静止画面后，长按系数（如 1.45）可保存调试图到相册检查。"];
                    break;
                }
                [NSThread sleepForTimeInterval:0.30 + 0.15 * failures];
                continue;
            }
            failures = 0;

            if (havePending) {
                pending.nextOk = 1;
                pending.nextPieceX = res.pieceX;
                pending.nextPieceY = res.pieceY;
                pending.moved = (fabs(res.pieceX - pending.pieceX) > 3.0 ||
                                 fabs(res.pieceY - pending.pieceY) > 3.0) ? 1 : 0;
                [self appendLog:pending];
                havePending = NO;
            }

            if (haveLast) {
                BOOL moved = fabs(res.pieceX - lastRes.pieceX) > 3.0 || fabs(res.pieceY - lastRes.pieceY) > 3.0;
                if (!moved) noMoveStreak++; else noMoveStreak = 0;
                if (noMoveStreak >= 3) {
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
                [self stopWithMessage:[NSString stringWithFormat:@"触摸注入失败，已停止。\n\n%@", [JHTouch diagnostics]]];
                break;
            }
            _jumpCount++;
            self.lastDist = res.distance;
            self.lastPress = press;
            [self setRecentInfo:nil];
            pending.idx = jumpIdx++;
            pending.t = CACurrentMediaTime() - t0;
            pending.pieceX = res.pieceX;
            pending.pieceY = res.pieceY;
            pending.targetX = res.targetX;
            pending.targetY = res.targetY;
            pending.targetW = res.targetBoxW;
            pending.targetH = res.targetBoxH;
            pending.targetConfident = res.targetConfident;
            pending.pieceSource = res.pieceSource;
            pending.distance = res.distance;
            pending.press = press;
            havePending = YES;

            lastRes = res;
            haveLast = YES;

            // 松手后按时间点连拍，抓「跳空」瞬间（不增加总耗时：仍然在 press+2.05 的等待里完成）
            {
                // 只拍 2 帧，且用 afterScreenUpdates:NO 的低开销截图（防止游戏卡顿）
                NSMutableArray *burst = [NSMutableArray array];
                const NSTimeInterval marks[2] = {0.45, 1.00};
                CFTimeInterval tRelease = CACurrentMediaTime();
                for (int bi = 0; bi < 2; bi++) {
                    NSTimeInterval wait = marks[bi] - (CACurrentMediaTime() - tRelease);
                    if (wait > 0) [NSThread sleepForTimeInterval:wait];
                    __block UIImage *bs = nil;
                    dispatch_sync(dispatch_get_main_queue(), ^{ bs = [self cheapSnapshot]; });
                    if (bs) [burst addObject:bs];
                }
                self.burstFrames = burst;
                self.lastPreShot = shot;
            }

            // v1.1.0：松手后固定等待
            [NSThread sleepForTimeInterval:press + kJHSettleAfterPress];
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
        [[JHManager shared] installOpenGesture];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[JHManager shared] tryInstall];
            [[JHManager shared] installOpenGesture];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[JHManager shared] tryInstall];
            [[JHManager shared] installOpenGesture];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[JHManager shared] tryInstall];
            [[JHManager shared] installOpenGesture];
        });
    });
}
