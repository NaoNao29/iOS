import re,sys
p='/workspace/work/nao-ios/douyin-helper/Tweak.xm'
s=open(p).read()
def rep(old,new):
    global s
    n=s.count(old)
    assert n==1,(n,old[:80])
    s=s.replace(old,new)

rep('#define DH_PLUGIN_VERSION @"1.58"','#define DH_PLUGIN_VERSION @"1.59"')

# counters
rep('''static NSInteger dhSpeedEdgeIgnoredCount = 0;
''','''static NSInteger dhSpeedEdgeIgnoredCount = 0;
// v1.59: 41.x DPlayer speed path (AWEDSpeedCoreContainer handleFastSpeed:).
static NSInteger dhDSpeedBeganCount = 0;
static NSInteger dhDSpeedAllowedCount = 0;
static NSInteger dhDSpeedBlockedCount = 0;
static NSString *dhDSpeedProbe = nil;
static NSString *dhDSpeedInstallProbe = nil;
''')
rep('''static NSInteger dhRelatedBarRestoredCount = 0;
''','''static NSInteger dhRelatedBarRestoredCount = 0;
// v1.59: layer-level clear counters.
static NSInteger dhRelatedBarLayerHidden = 0;
static NSInteger dhRelatedBarImageHidden = 0;
static NSInteger dhRelatedBarLayerBgCleared = 0;
static NSInteger dhRelatedBarContentsCleared = 0;
static NSInteger dhRelatedBarBottomStackPasses = 0;
''')

# diag lines
rep('''    [r appendFormat:@"长按倍速边缘条: 宽度=%.0fpt 边缘触发 %ld 次 边缘外 %ld 次\\n探查: %@\\n", DHSpeedEdgeWidth(), (long)dhSpeedEdgeTriggeredCount, (long)dhSpeedEdgeIgnoredCount, dhSpeedRectProbe ?: @"（未长按过）"];
''','''    [r appendFormat:@"长按倍速边缘条: 宽度=%.0fpt 边缘触发 %ld 次 边缘外 %ld 次\\n探查: %@\\n", DHSpeedEdgeWidth(), (long)dhSpeedEdgeTriggeredCount, (long)dhSpeedEdgeIgnoredCount, dhSpeedRectProbe ?: @"（未长按过）"];
    [r appendFormat:@"新版倍速(AWEDSpeedCoreContainer): %@ 开始 %ld 次 / 放行 %ld 次 / 拦下 %ld 次\\n最近: %@\\n", dhDSpeedInstallProbe ?: @"（未安装）", (long)dhDSpeedBeganCount, (long)dhDSpeedAllowedCount, (long)dhDSpeedBlockedCount, dhDSpeedProbe ?: @"（未长按过）"];
''')
rep('''        (long)dhRelatedBarGreyRewriteBlocked];
''','''        (long)dhRelatedBarGreyRewriteBlocked];
    [r appendFormat:@"图层级清除(v1.59): 藏装饰子层 %ld 个 / 藏背景图 %ld 个 / 清层底色 %ld 个 / 清层内容 %ld 个；底部容器清除 %ld 次\\n",
        (long)dhRelatedBarLayerHidden, (long)dhRelatedBarImageHidden, (long)dhRelatedBarLayerBgCleared, (long)dhRelatedBarContentsCleared, (long)dhRelatedBarBottomStackPasses];
''')

# layer clear helpers + restore extension
rep('''static NSInteger DYRelatedBarRestoreAll(void) {
    NSInteger n = 0;
''','''// v1.59: layer-level clear. The v1.48 report showed every view in
// the bar already at bg 0.00 while the 205x40 pill stayed grey, so
// the pill is drawn below the view level: a layer-only backgroundColor,
// layer.contents, a decoration sublayer that backs no subview, or a
// stretched background UIImageView. Content (labels, YYLabel, the
// small icons) is never touched. Everything is recorded and restored
// by DYRelatedBarRestoreAll when the switch goes off.
static char kDHRelatedBarOrigLayerBgKey;
static char kDHRelatedBarOrigContentsKey;
static NSHashTable *gDHRelatedBarHiddenLayers = nil;
static NSHashTable *gDHRelatedBarHiddenImageViews = nil;
static NSHashTable *gDHRelatedBarLayerClearedViews = nil;

static BOOL DHRelatedBarIsContentView(UIView *v) {
    if ([v isKindOfClass:[UILabel class]] || [v isKindOfClass:[UIImageView class]]) return YES;
    return [NSStringFromClass([v class]) rangeOfString:@"Label"].location != NSNotFound;
}

static void DHRelatedBarClearLayersOf(UIView *v, UIView *bar) {
    CALayer *L = v.layer;
    if (!L) return;
    if ([v isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)v;
        CGSize bs = bar.bounds.size;
        if (v != bar && iv.image && !iv.hidden && bs.width > 0 && bs.height > 0
            && v.bounds.size.width >= bs.width * 0.6 && v.bounds.size.height >= bs.height * 0.6) {
            iv.hidden = YES;
            if (!gDHRelatedBarHiddenImageViews) gDHRelatedBarHiddenImageViews = [NSHashTable weakObjectsHashTable];
            [gDHRelatedBarHiddenImageViews addObject:iv];
            dhRelatedBarImageHidden++;
            gDYRelatedBarEverApplied = YES;
        }
        return;
    }
    if (DHRelatedBarIsContentView(v)) return;
    BOOL viewBgVisible = v.backgroundColor && CGColorGetAlpha(v.backgroundColor.CGColor) > 0.01;
    if (!viewBgVisible && L.backgroundColor && CGColorGetAlpha(L.backgroundColor) > 0.01) {
        if (!objc_getAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey)) {
            objc_setAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey, [UIColor colorWithCGColor:L.backgroundColor], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        L.backgroundColor = NULL;
        if (!gDHRelatedBarLayerClearedViews) gDHRelatedBarLayerClearedViews = [NSHashTable weakObjectsHashTable];
        [gDHRelatedBarLayerClearedViews addObject:v];
        dhRelatedBarLayerBgCleared++;
        gDYRelatedBarEverApplied = YES;
    }
    if (L.contents) {
        if (!objc_getAssociatedObject(v, &kDHRelatedBarOrigContentsKey)) {
            objc_setAssociatedObject(v, &kDHRelatedBarOrigContentsKey, L.contents, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        L.contents = nil;
        if (!gDHRelatedBarLayerClearedViews) gDHRelatedBarLayerClearedViews = [NSHashTable weakObjectsHashTable];
        [gDHRelatedBarLayerClearedViews addObject:v];
        dhRelatedBarContentsCleared++;
        gDYRelatedBarEverApplied = YES;
    }
    for (CALayer *sub in [L.sublayers copy]) {
        if ([sub.delegate isKindOfClass:[UIView class]]) continue;   // backs a subview
        if (sub.hidden) continue;
        sub.hidden = YES;
        if (!gDHRelatedBarHiddenLayers) gDHRelatedBarHiddenLayers = [NSHashTable weakObjectsHashTable];
        [gDHRelatedBarHiddenLayers addObject:sub];
        dhRelatedBarLayerHidden++;
        gDYRelatedBarEverApplied = YES;
    }
}

static void DHRelatedBarClearLayerSubtree(UIView *v, UIView *bar, NSInteger depth) {
    if (!v || depth > 4) return;
    if ([v isKindOfClass:[UIControl class]]) return;
    DHRelatedBarClearLayersOf(v, bar);
    for (UIView *sub in [v.subviews copy]) DHRelatedBarClearLayerSubtree(sub, bar, depth + 1);
}

static void DHRelatedBarRestoreLayers(void) {
    for (CALayer *l in [gDHRelatedBarHiddenLayers allObjects]) l.hidden = NO;
    [gDHRelatedBarHiddenLayers removeAllObjects];
    for (UIImageView *iv in [gDHRelatedBarHiddenImageViews allObjects]) iv.hidden = NO;
    [gDHRelatedBarHiddenImageViews removeAllObjects];
    for (UIView *v in [gDHRelatedBarLayerClearedViews allObjects]) {
        UIColor *bg = objc_getAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey);
        if ([bg isKindOfClass:[UIColor class]] && !v.layer.backgroundColor) v.layer.backgroundColor = bg.CGColor;
        id contents = objc_getAssociatedObject(v, &kDHRelatedBarOrigContentsKey);
        if (contents && !v.layer.contents) v.layer.contents = contents;
        objc_setAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(v, &kDHRelatedBarOrigContentsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [gDHRelatedBarLayerClearedViews removeAllObjects];
}

static NSInteger DYRelatedBarRestoreAll(void) {
    NSInteger n = 0;
    DHRelatedBarRestoreLayers();
''')

rep('''    dhRelatedBarSkippedControlsLastPass = 0;
    DHRelatedBarClearSubtree(bar, isCollection, 0);
}
''','''    dhRelatedBarSkippedControlsLastPass = 0;
    DHRelatedBarClearSubtree(bar, isCollection, 0);
    // v1.59: the colour pass alone cannot reach a pill drawn at layer
    // level — clear that too.
    DHRelatedBarClearLayerSubtree(bar, bar, 0);
}

// v1.59: doc section 3 + 4 together — the clear also runs on the
// bottom container (AWEPlayInteractionViewController.bottomContainerView,
// identified by DYRelatedBarIsBottomStack), so a backdrop that sits in
// the container beside the bar, outside the bar's own subtree, is
// cleared too. Only when the container actually holds a tip bar.
static BOOL DYRelatedBarIsBottomStack(UIView *stack);
static BOOL DHViewTreeHasTipBar(UIView *v, NSInteger depth) {
    if (!v || depth > 3) return NO;
    static Class adCls = nil, tipCls = nil;
    if (!adCls) adCls = NSClassFromString(@"AWEFeedBottomBarRelatedSearchTipView");
    if (!tipCls) tipCls = NSClassFromString(@"AWEFeedBottomBarTipView");
    if ((adCls && [v isKindOfClass:adCls]) || (tipCls && [v isKindOfClass:tipCls])) return YES;
    for (UIView *sub in v.subviews) if (DHViewTreeHasTipBar(sub, depth + 1)) return YES;
    return NO;
}
static void DHRelatedBarBottomStackClearIfNeeded(UIView *stack) {
    if (!stack || !stack.window || !DHRelatedBarTransparentEnabled()) return;
    if (!DYRelatedBarIsBottomStack(stack)) return;
    if (!DHViewTreeHasTipBar(stack, 0)) return;
    dhRelatedBarBottomStackPasses++;
    dhRelatedBarSkippedControlsLastPass = 0;
    DHRelatedBarClearSubtree(stack, NO, 0);
}
''')

rep('''%hook AWEElementStackView
- (void)layoutSubviews {
    %orig;
    DHInfoLongPressCopyApplyStack(self);
    DHGlobalScaleApplyStack(self);
}''','''%hook AWEElementStackView
- (void)layoutSubviews {
    %orig;
    DHInfoLongPressCopyApplyStack(self);
    DHGlobalScaleApplyStack(self);
    @try { DHRelatedBarBottomStackClearIfNeeded((UIView *)(id)self); } @catch (NSException *e) { }
}''')

# DPlayer speed group, after the old speed controller hook
rep('''- (void)handleLongPressFastSpeedEnd:(CGPoint)arg1 {
    // Native stop always runs, so speed started inside the rect is
    // reliably stopped on finger lift (a no-op when never started).
    @try {
        DHRecordGestureEvent(@"长按结束（倍速停止）");
        %orig;
    } @catch (NSException *e) { }
}
%end
''','''- (void)handleLongPressFastSpeedEnd:(CGPoint)arg1 {
    // Native stop always runs, so speed started inside the rect is
    // reliably stopped on finger lift (a no-op when never started).
    @try {
        DHRecordGestureEvent(@"长按结束（倍速停止）");
        %orig;
    } @catch (NSException *e) { }
}
%end

// v1.59: the real 41.x speed path. The feed now plays through the
// DPlayer stack (AWEDPlayerViewController_Merge in the page list), and
// long-press speed is driven by AWEDSpeedCoreContainer
// handleFastSpeed:(gesture) — DYYY hooks this same method for 41.x.
// The old AWEPlayInteractionSpeedController hooks never fire on this
// path (report: 倍速长按 0 次), which is why the edge width had no
// effect. Here the press point is read from the gesture in WINDOW
// coordinates and the strip measured from the screen edges. Outside
// the strips the whole gesture (began..ended) is swallowed so native
// speed never starts; inside, everything goes to %orig unchanged.
// Four-zone long-press actions are not touched (they live in
// showDislikeOnVideo:).
static __weak UIGestureRecognizer *dhDSpeedBlockedGesture = nil;
%group DHDSpeed
%hook AWEDSpeedCoreContainer
- (void)handleFastSpeed:(id)gesture {
    @try {
        if ([gesture isKindOfClass:[UIGestureRecognizer class]]) {
            UIGestureRecognizer *g = (UIGestureRecognizer *)gesture;
            UIGestureRecognizerState st = g.state;
            if (st == UIGestureRecognizerStateBegan) {
                dhDSpeedBeganCount++;
                UIWindow *w = g.view.window;
                CGPoint p = w ? [g locationInView:nil] : [g locationInView:g.view];
                CGSize sz = w ? w.bounds.size : g.view.bounds.size;
                BOOL inStrip = DHPointInSpeedEdgeStrip(p, sz);
                dhDSpeedProbe = [NSString stringWithFormat:@"(%.0f,%.0f) 屏宽%.0f 边缘%.0fpt → %@", p.x, p.y, sz.width, DHSpeedEdgeWidth(), inStrip ? @"边缘内·原生倍速" : @"边缘外·不倍速"];
                if (!inStrip) {
                    dhDSpeedBlockedCount++;
                    dhDSpeedBlockedGesture = g;
                    return;
                }
                dhDSpeedAllowedCount++;
                dhDSpeedBlockedGesture = nil;
            } else if (dhDSpeedBlockedGesture && g == dhDSpeedBlockedGesture) {
                if (st == UIGestureRecognizerStateEnded || st == UIGestureRecognizerStateCancelled || st == UIGestureRecognizerStateFailed) {
                    dhDSpeedBlockedGesture = nil;
                }
                return;
            }
        }
    } @catch (NSException *e) { }
    %orig;
}
%end
%end
''')

rep('''    %init(DHG20);
    %init(DHG21);
    %init(DHG22);
''','''    %init(DHG20);
    %init(DHG21);
    %init(DHG22);
    // v1.59: DPlayer speed path, only when the class + method exist.
    @try {
        Class dsCls = NSClassFromString(@"AWEDSpeedCoreContainer");
        if (dsCls && class_getInstanceMethod(dsCls, @selector(handleFastSpeed:))) {
            %init(DHDSpeed);
            dhDSpeedInstallProbe = @"已安装";
        } else {
            dhDSpeedInstallProbe = dsCls ? @"类在·方法未找到" : @"类未找到";
        }
    } @catch (NSException *e) { dhDSpeedInstallProbe = @"安装异常"; }
''')
open(p,'w').write(s)
print("ok", s.count('\n'))
