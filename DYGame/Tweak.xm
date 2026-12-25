// DYGame 0.0-1 — 抖音反应力挑战助手
// 双指双击呼出悬浮玻璃面板（样式抄 DYGlow 双指面板）；抖音设置页顶部也有入口。
// 功能只有一个开关：绿圈自动点击。开启后逐帧检测当前视频画面，
// 一出现图里那种亮绿色圆圈，立刻在圆圈中心模拟一次点击。
//
// 检测路径（按优先级，零截图优先）：
//  1. 找到画面里的 AVPlayerLayer，给当前 AVPlayerItem 挂 AVPlayerItemVideoOutput，
//     CADisplayLink 每帧直接读视频帧像素扫描绿色——不截图、不等下一帧。
//  2. 拿不到视频帧（播放器不是 AVPlayerLayer / 帧一直不来）时，降级为
//     每秒约 30 次把窗口画面缩小渲染扫描（仅当画面里有大面积视频层时才触发）。
// 触发是边沿触发：绿圈出现点一次，绿圈不消失绝不重复点（重复点会把暂停的视频又播起来），
// 绿圈消失 0.4 秒后重新待命，下一轮/下一个视频再来。

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>

#define DG_PLUGIN_VERSION @"0.0-1"
static NSString *const kDGGreenTapKey = @"DYGameGreenTapEnabled";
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
static void DGSetGreenTapEnabled(BOOL on) {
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

static NSString *dgLastClickHow = nil;
static void DGSimulateTap(CGPoint pointInWindow) {
    UIWindow *window = DGKeyWindow();
    if (!window) return;
    UIView *hit = [window hitTest:pointInWindow withEvent:nil];
    UITouch *touch = [[UITouch alloc] init];
    BOOL canSynthesize = [touch respondsToSelector:@selector(_setLocationInWindow:resetPrevious:)]
        && [touch respondsToSelector:@selector(_setPhase:)]
        && [[UIApplication sharedApplication] respondsToSelector:@selector(_touchesEvent)];
    if (canSynthesize && hit) {
        NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
        if ([touch respondsToSelector:@selector(_setWindow:)]) [touch _setWindow:window];
        if ([touch respondsToSelector:@selector(_setView:)]) [touch _setView:hit];
        [touch _setLocationInWindow:pointInWindow resetPrevious:YES];
        if ([touch respondsToSelector:@selector(_setTapCount:)]) [touch _setTapCount:1];
        if ([touch respondsToSelector:@selector(_setIsFirstTouchForView:)]) [touch _setIsFirstTouchForView:YES];
        if ([touch respondsToSelector:@selector(_setTimestamp:)]) [touch _setTimestamp:now];
        [touch _setPhase:UITouchPhaseBegan];
        UIEvent *event = [[UIApplication sharedApplication] _touchesEvent];
        if ([event respondsToSelector:@selector(_setTimestamp:)]) [event _setTimestamp:now];
        if ([event respondsToSelector:@selector(_addTouch:forDelayedDelivery:)])
            [event _addTouch:touch forDelayedDelivery:NO];
        [window sendEvent:event];
        dgLastClickHow = @"模拟触摸";
        // 20ms 后抬起：足够被认成一次点按，又不拖慢暂停
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.02 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSTimeInterval t2 = [[NSProcessInfo processInfo] systemUptime];
            if ([touch respondsToSelector:@selector(_setTimestamp:)]) [touch _setTimestamp:t2];
            [touch _setPhase:UITouchPhaseEnded];
            if ([event respondsToSelector:@selector(_setTimestamp:)]) [event _setTimestamp:t2];
            [window sendEvent:event];
            if ([event respondsToSelector:@selector(_clearTouches)]) [event _clearTouches];
        });
        return;
    }
    if (DGFireTapRecognizer(hit)) dgLastClickHow = @"触发点按手势";
    else dgLastClickHow = @"没找到可点的";
}

// ---------- green detector ----------
@interface DGDetector : NSObject
+ (instancetype)shared;
- (void)syncEnabled;
@property (nonatomic, assign) BOOL panelVisible;
@property (nonatomic, readonly) NSString *statusText;
@end

@implementation DGDetector {
    CADisplayLink *_link;
    __weak AVPlayerLayer *_playerLayer;
    __weak AVPlayerItem *_outputItem;
    AVPlayerItemVideoOutput *_output;
    BOOL _armed;
    NSTimeInterval _greenGoneSince;
    NSTimeInterval _lastFrameAt;
    NSTimeInterval _lastSearchAt;
    NSInteger _frameTick;
    NSInteger _triggerCount;
    double _lastRatio;
    NSString *_source;
    BOOL _hasBigVideoLayer;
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
    _armed = YES;
    _greenGoneSince = 0;
    _lastFrameAt = 0;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    if (@available(iOS 15.0, *)) {
        _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    } else {
        _link.preferredFramesPerSecond = 120;
    }
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)stop {
    [_link invalidate];
    _link = nil;
    _source = @"已关闭";
    [self detachOutput];
}
- (void)detachOutput {
    if (_output && _outputItem) [_outputItem removeOutput:_output];
    _output = nil;
    _outputItem = nil;
}

// 在所有正常窗口的图层树里找最大的 AVPlayerLayer（当前视频），
// 顺带记下有没有大面积视频层（Metal/样本缓冲）给截图降级路径当门。
- (void)searchPlayerLayer {
    _lastSearchAt = CACurrentMediaTime();
    AVPlayerLayer *best = nil;
    CGFloat bestArea = 0;
    BOOL bigVideo = NO;
    CGSize screen = [UIScreen mainScreen].bounds.size;
    CGFloat screenArea = screen.width * screen.height;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.hidden || w.windowLevel != UIWindowLevelNormal) continue;
            NSMutableArray<CALayer *> *stack = [NSMutableArray arrayWithObject:w.layer];
            NSInteger guard = 0;
            while (stack.count && guard++ < 4000) {
                CALayer *layer = stack.lastObject;
                [stack removeLastObject];
                if (layer.hidden || layer.opacity < 0.05) continue;
                CGFloat area = layer.bounds.size.width * layer.bounds.size.height;
                if ([layer isKindOfClass:[AVPlayerLayer class]]) {
                    AVPlayerLayer *pl = (AVPlayerLayer *)layer;
                    if (pl.player.currentItem && area > bestArea) { best = pl; bestArea = area; }
                    if (area > screenArea * 0.4) bigVideo = YES;
                } else if (area > screenArea * 0.4 &&
                           ([layer isKindOfClass:[AVSampleBufferDisplayLayer class]] ||
                            [NSStringFromClass([layer class]) containsString:@"Metal"])) {
                    bigVideo = YES;
                }
                for (CALayer *sub in layer.sublayers) [stack addObject:sub];
            }
        }
    }
    _hasBigVideoLayer = bigVideo;
    if (best != _playerLayer) {
        _playerLayer = best;
        [self detachOutput];
    }
}

- (BOOL)ensureOutput {
    AVPlayerItem *item = _playerLayer.player.currentItem;
    if (!item) return NO;
    if (_output && _outputItem == item) return YES;
    [self detachOutput];
    NSDictionary *attrs = @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)};
    _output = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:attrs];
    _output.suppressesPlayerRendering = NO;
    [item addOutput:_output];
    _outputItem = item;
    return YES;
}

// 扫描一块 BGRA 像素，返回绿色占比，centroid 输出绿色重心（0~1 归一化）
- (double)scanBGRA:(const uint8_t *)base width:(NSInteger)w height:(NSInteger)h bytesPerRow:(NSInteger)bpr centroid:(CGPoint *)centroid {
    NSInteger step = MAX(2, w / 360);
    long sampled = 0, green = 0;
    double sx = 0, sy = 0;
    for (NSInteger y = 0; y < h; y += step) {
        const uint8_t *row = base + y * bpr;
        for (NSInteger x = 0; x < w; x += step) {
            const uint8_t *p = row + x * 4; // BGRA
            sampled++;
            if (DGIsVividGreen(p[2], p[1], p[0])) {
                green++;
                sx += x;
                sy += y;
            }
        }
    }
    if (centroid) {
        *centroid = green > 0 ? CGPointMake((sx / green) / MAX(w, 1), (sy / green) / MAX(h, 1))
                              : CGPointMake(0.5, 0.5);
    }
    return sampled > 0 ? (double)green / (double)sampled : 0;
}

- (void)handleRatio:(double)ratio centroidInWindow:(CGPoint)point source:(NSString *)source {
    _lastRatio = ratio;
    _source = source;
    NSTimeInterval now = CACurrentMediaTime();
    if (ratio >= kDGTriggerRatio) {
        _greenGoneSince = 0;
        if (_armed && !self.panelVisible) {
            _armed = NO;
            _triggerCount++;
            DGSimulateTap(point);
            UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [h impactOccurred];
        }
    } else if (ratio < kDGRearmRatio) {
        if (_greenGoneSince == 0) _greenGoneSince = now;
        else if (now - _greenGoneSince > 0.4) _armed = YES;
    }
}

- (void)tick:(CADisplayLink *)link {
    _frameTick++;
    NSTimeInterval now = CACurrentMediaTime();
    // 播放器层失效/换视频时重新找；平时 2 秒校验一次就够
    if (!_playerLayer || !_playerLayer.superlayer || now - _lastSearchAt > 2.0) {
        [self searchPlayerLayer];
    }
    AVPlayer *player = _playerLayer.player;
    BOOL playing = player && player.rate > 0.01;
    BOOL gotFrame = NO;
    if (player && [self ensureOutput]) {
        CMTime t = [_output itemTimeForHostTime:now];
        if (CMTIME_IS_VALID(t) && [_output hasNewPixelBufferForItemTime:t]) {
            CVPixelBufferRef buf = [_output copyPixelBufferForItemTime:t itemTimeForDisplay:NULL];
            if (buf) {
                gotFrame = YES;
                _lastFrameAt = now;
                if (playing || self.panelVisible) {
                    CVPixelBufferLockBaseAddress(buf, kCVPixelBufferLock_ReadOnly);
                    NSInteger w = (NSInteger)CVPixelBufferGetWidth(buf);
                    NSInteger h = (NSInteger)CVPixelBufferGetHeight(buf);
                    NSInteger bpr = (NSInteger)CVPixelBufferGetBytesPerRow(buf);
                    const uint8_t *base = (const uint8_t *)CVPixelBufferGetBaseAddress(buf);
                    CGPoint c = CGPointMake(0.5, 0.5);
                    double ratio = base ? [self scanBGRA:base width:w height:h bytesPerRow:bpr centroid:&c] : 0;
                    CVPixelBufferUnlockBaseAddress(buf, kCVPixelBufferLock_ReadOnly);
                    // 视频帧重心 -> 窗口坐标（videoRect 已含填充方式；横竖方向不一致时转置）
                    CGRect vr = _playerLayer.videoRect;
                    CGFloat nx = c.x, ny = c.y;
                    if ((w > h) != (vr.size.width > vr.size.height)) { nx = c.y; ny = c.x; }
                    CGPoint inLayer = CGPointMake(CGRectGetMinX(vr) + nx * vr.size.width,
                                                  CGRectGetMinY(vr) + ny * vr.size.height);
                    UIWindow *window = DGKeyWindow();
                    CGPoint inWindow = window ? [_playerLayer convertPoint:inLayer toLayer:window.layer]
                                              : CGPointMake([UIScreen mainScreen].bounds.size.width / 2,
                                                            [UIScreen mainScreen].bounds.size.height / 2);
                    if (playing) [self handleRatio:ratio centroidInWindow:inWindow source:@"视频帧"];
                    else { _lastRatio = ratio; _source = @"视频帧（已暂停）"; }
                }
                CVPixelBufferRelease(buf);
            }
        }
    }
    if (gotFrame) return;
    // 降级：没有视频帧可读时截图扫描。面板开着时不截（面板自己的绿色开关会误判），
    // 没有大面积视频层时不截（不在视频页，别乱点）。
    if (self.panelVisible) { _source = player ? @"视频帧" : @"未找到播放器"; return; }
    if (_lastFrameAt > 0 && now - _lastFrameAt < 1.5) return; // 帧只是还没来
    if (!_hasBigVideoLayer) { _source = @"未找到视频画面"; return; }
    if (_frameTick % 4 != 0) return; // 约 30 次/秒
    UIWindow *window = DGKeyWindow();
    if (!window) return;
    CGSize full = window.bounds.size;
    CGSize small = CGSizeMake(full.width / 4, full.height / 4);
    UIGraphicsImageRendererFormat *fmt = [[UIGraphicsImageRendererFormat alloc] init];
    fmt.scale = 1;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:small format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [window drawViewHierarchyInRect:CGRectMake(0, 0, small.width, small.height) afterScreenUpdates:NO];
    }];
    CGImageRef cg = img.CGImage;
    if (!cg) return;
    CGDataProviderRef provider = CGImageGetDataProvider(cg);
    CFDataRef data = CGDataProviderCopyData(provider);
    if (!data) return;
    const uint8_t *base = CFDataGetBytePtr(data);
    NSInteger w = (NSInteger)CGImageGetWidth(cg);
    NSInteger h = (NSInteger)CGImageGetHeight(cg);
    NSInteger bpr = (NSInteger)CGImageGetBytesPerRow(cg);
    // UIGraphics 渲染出来是 RGBA/BGRA 取决于格式，按 bitmapInfo 判断红蓝顺序
    CGBitmapInfo info = CGImageGetBitmapInfo(cg);
    BOOL bgra = (info & kCGBitmapByteOrderMask) == kCGBitmapByteOrder32Little;
    CGPoint c = CGPointMake(0.5, 0.5);
    double ratio;
    if (bgra) {
        ratio = [self scanBGRA:base width:w height:h bytesPerRow:bpr centroid:&c];
    } else {
        // RGBA：交换 R/B 后复用同一扫描（逐像素处理，图已缩小，开销可忽略）
        NSInteger step = MAX(1, w / 360);
        long sampled = 0, green = 0;
        double sx = 0, sy = 0;
        for (NSInteger y = 0; y < h; y += step) {
            const uint8_t *row = base + y * bpr;
            for (NSInteger x = 0; x < w; x += step) {
                const uint8_t *p = row + x * 4;
                sampled++;
                if (DGIsVividGreen(p[0], p[1], p[2])) { green++; sx += x; sy += y; }
            }
        }
        if (green > 0) c = CGPointMake((sx / green) / MAX(w, 1), (sy / green) / MAX(h, 1));
        ratio = sampled > 0 ? (double)green / (double)sampled : 0;
    }
    CFRelease(data);
    CGPoint inWindow = CGPointMake(c.x * full.width, c.y * full.height);
    [self handleRatio:ratio centroidInWindow:inWindow source:@"画面扫描"];
}

- (NSString *)statusText {
    if (!DGGreenTapEnabled()) return @"已关闭";
    return [NSString stringWithFormat:@"%@ · 绿色 %.2f%% · %@ · 已点击 %ld 次%@",
            _source ?: @"检测中", _lastRatio * 100,
            _armed ? @"待命" : @"本轮已点",
            (long)_triggerCount,
            dgLastClickHow ? [@" · " stringByAppendingString:dgLastClickHow] : @""];
}
@end

// ---------- panel (DYGlow 双指面板同款悬浮玻璃卡) ----------
@interface DGPanelViewController : UIViewController
@end
static __weak DGPanelViewController *dgPanel = nil;

@implementation DGPanelViewController {
    UISwitch *_switch;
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

    _status = [[UILabel alloc] init];
    _status.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    _status.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    _status.numberOfLines = 2;
    [host addSubview:_status];
    _status.tag = 109;

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"双指双击呼出面板 · 抖音设置里也有入口";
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
    CGFloat h = 238;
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
    [host viewWithTag:109].frame = CGRectMake(20, 160, w - 40, 32);
    [host viewWithTag:110].frame = CGRectMake(16, h - 34, w - 32, 18);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    return touch.view == self.view;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [DGDetector shared].panelVisible = YES;
    _switch.on = DGGreenTapEnabled();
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
    if (_switch.on != DGGreenTapEnabled()) _switch.on = DGGreenTapEnabled();
}
- (void)dgSwitchChanged:(UISwitch *)sw {
    DGSetGreenTapEnabled(sw.on);
    [self dgRefreshStatus];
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
    return section == 0 ? 1 : 2;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开启后逐帧检测当前视频，绿圈一出现立刻点击圆圈中心；绿圈不消失不会重复点，消失后自动重新待命。双指双击任意画面也能呼出面板。";
    return [NSString stringWithFormat:@"DYGame v%@", DG_PLUGIN_VERSION];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"dg"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"dg"];
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (indexPath.section == 0) {
        cell.textLabel.text = @"绿圈自动点击";
        cell.detailTextLabel.text = @"绿圈一出现，立刻点击圆圈中心";
        cell.imageView.image = [[UIImage systemImageNamed:@"bolt.circle.fill"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        cell.imageView.tintColor = [UIColor colorWithRed:0.16 green:0.85 blue:0.45 alpha:1];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = DGGreenTapEnabled();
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
- (void)dgSwitchChanged:(UISwitch *)sw {
    DGSetGreenTapEnabled(sw.on);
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
