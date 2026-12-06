p='/workspace/work/nao-ios/douyin-helper/Tweak.xm'
s=open(p).read()
def rep(old,new):
    global s
    n=s.count(old); assert n==1,(n,old[:80]); s=s.replace(old,new)

rep('#define DH_PLUGIN_VERSION @"1.59"','#define DH_PLUGIN_VERSION @"1.60"')
rep('''static NSInteger dhRelatedBarBottomStackPasses = 0;
''','''static NSInteger dhRelatedBarBottomStackPasses = 0;
// v1.60: on-screen sweep (anchor = visible bar instance or 相关搜索/合集 text).
static NSInteger dhRelatedBarSweepCount = 0;
static NSInteger dhRelatedBarSweepAnchors = 0;
static NSInteger dhRelatedBarSweepCleared = 0;
static NSString *dhRelatedBarSweepProbe = nil;
''')
rep('''        (long)dhRelatedBarLayerHidden, (long)dhRelatedBarImageHidden, (long)dhRelatedBarLayerBgCleared, (long)dhRelatedBarContentsCleared, (long)dhRelatedBarBottomStackPasses];
''','''        (long)dhRelatedBarLayerHidden, (long)dhRelatedBarImageHidden, (long)dhRelatedBarLayerBgCleared, (long)dhRelatedBarContentsCleared, (long)dhRelatedBarBottomStackPasses];
    [r appendFormat:@"屏上扫描(v1.60): 扫 %ld 次，找到锚点 %ld 次，清掉 %ld 处\\n屏上实况: %@\\n",
        (long)dhRelatedBarSweepCount, (long)dhRelatedBarSweepAnchors, (long)dhRelatedBarSweepCleared, dhRelatedBarSweepProbe ?: @"（没在屏上找到相关搜索/合集条）"];
''')

sweep = r'''// v1.60: on-screen sweep. The v1.59 report showed the class hooks
// only ever saw an off-screen bar (last trigger @8.9s, host tip frame
// {0,0,0,0} not in window, bottom container has 0 subviews, band scan
// pinned to the tab-bar band which fullscreen moves the bar out of).
// So the bar the user actually sees was never reached. This sweep runs
// on the 2s feed tick: it walks the key window for a VISIBLE anchor -
// an instance of the two tip classes, or a label whose text contains
// 相关搜索 / starts with 合集 in the lower half of the screen - then
// clears from that anchor upward through every ancestor that is still
// bar-sized (height <= 72pt; stops at a UIControl or anything taller):
// view bg, layer bg, layer contents, decoration sublayers and large
// background image views, all through the shared recorded clear path
// so the switch-off restore still works. The first anchor's chain is
// written to the report so the next round has real data.
static NSString *DHSweepTextOf(UIView *v) {
    if ([v isKindOfClass:[UILabel class]]) return ((UILabel *)v).text;
    if (![NSStringFromClass([v class]) hasSuffix:@"Label"]) return nil;
    id at = nil;
    if ([v respondsToSelector:@selector(attributedText)]) at = DHValueForKeySafe(v, @"attributedText");
    if ([at isKindOfClass:[NSAttributedString class]]) return [(NSAttributedString *)at string];
    if ([v respondsToSelector:@selector(text)]) { id t = DHValueForKeySafe(v, @"text"); if ([t isKindOfClass:[NSString class]]) return t; }
    return nil;
}

static void DHSweepFindAnchors(UIView *v, UIWindow *win, NSInteger depth, NSInteger *visited, NSMutableArray<UIView *> *out) {
    if (!v || depth > 40 || *visited >= 5000 || out.count >= 4) return;
    (*visited)++;
    if (v.hidden || v.alpha <= 0.01) return;
    static Class adCls = nil, tipCls = nil;
    if (!adCls) adCls = NSClassFromString(@"AWEFeedBottomBarRelatedSearchTipView");
    if (!tipCls) tipCls = NSClassFromString(@"AWEFeedBottomBarTipView");
    if ((adCls && [v isKindOfClass:adCls]) || (tipCls && [v isKindOfClass:tipCls])) {
        CGRect f = [v convertRect:v.bounds toView:win];
        if (f.size.width > 1 && f.size.height > 1 && CGRectIntersectsRect(f, win.bounds)) { [out addObject:v]; return; }
    }
    NSString *t = DHSweepTextOf(v);
    if (t.length) {
        CGRect f = [v convertRect:v.bounds toView:win];
        BOOL lower = CGRectGetMidY(f) > win.bounds.size.height * 0.55 && CGRectGetMaxY(f) <= win.bounds.size.height + 1;
        BOOL match = [t rangeOfString:@"相关搜索"].location != NSNotFound || [t hasPrefix:@"合集"];
        if (lower && match && f.size.height <= 40 && f.size.width > 1) { [out addObject:v]; return; }
    }
    for (UIView *sub in v.subviews) {
        DHSweepFindAnchors(sub, win, depth + 1, visited, out);
        if (out.count >= 4) return;
    }
}

static NSString *DHSweepLine(UIView *v, UIWindow *win) {
    CGRect f = [v convertRect:v.bounds toView:win];
    NSInteger decor = 0, imgs = 0;
    for (CALayer *l in v.layer.sublayers) if (![l.delegate isKindOfClass:[UIView class]] && !l.hidden) decor++;
    for (UIView *s in v.subviews) if ([s isKindOfClass:[UIImageView class]] && ((UIImageView *)s).image && !s.hidden) imgs++;
    CGColorRef lb = v.layer.backgroundColor;
    return [NSString stringWithFormat:@"%@ {{%.0f,%.0f},{%.0f,%.0f}} a=%.2f bg=%@ 层bg=%@ 内容=%@ 装饰层=%ld 图=%ld 圆角=%.0f 边框=%.1f",
        NSStringFromClass([v class]), f.origin.x, f.origin.y, f.size.width, f.size.height, v.alpha,
        DHGreyColorDesc(v.backgroundColor), lb ? DHGreyColorDesc([UIColor colorWithCGColor:lb]) : @"nil",
        v.layer.contents ? @"有" : @"无", (long)decor, (long)imgs, v.layer.cornerRadius, v.layer.borderWidth];
}

static void DHRelatedBarSweepClearFromAnchor(UIView *anchor, UIWindow *win, NSMutableArray<NSString *> *probe) {
    NSInteger before = dhRelatedBarLayerHidden + dhRelatedBarImageHidden + dhRelatedBarLayerBgCleared + dhRelatedBarContentsCleared + (NSInteger)DHRelatedBarLiveClearedCount();
    UIView *top = anchor;
    if (probe) [probe addObject:[@"锚点 " stringByAppendingString:DHSweepLine(anchor, win)]];
    UIView *a = anchor.superview;
    for (NSInteger i = 0; i < 6 && a && a != win; i++, a = a.superview) {
        CGRect f = [a convertRect:a.bounds toView:win];
        BOOL tooBig = f.size.height > 72 || [a isKindOfClass:[UIControl class]];
        if (probe) [probe addObject:[NSString stringWithFormat:@"上%ld%@ %@", (long)(i + 1), tooBig ? @"(不动)" : @"", DHSweepLine(a, win)]];
        if (tooBig) break;
        top = a;
        if (a.backgroundColor && CGColorGetAlpha(a.backgroundColor.CGColor) > 0.01) DYRelatedBarClearBackground(a);
    }
    if (top != anchor || ![anchor isKindOfClass:[UILabel class]]) {
        DHRelatedBarClearSubtree(top, NO, 0);
        DHRelatedBarClearLayerSubtree(top, top, 0);
    }
    // ancestors between anchor and top: their own layer decorations
    for (UIView *b = anchor.superview; b && b != top.superview; b = b.superview) DHRelatedBarClearLayersOf(b, top);
    NSInteger after = dhRelatedBarLayerHidden + dhRelatedBarImageHidden + dhRelatedBarLayerBgCleared + dhRelatedBarContentsCleared + (NSInteger)DHRelatedBarLiveClearedCount();
    if (after > before) dhRelatedBarSweepCleared += (after - before);
}

static void DHRelatedBarSweep(UIWindow *win) {
    if (!win || !DHRelatedBarTransparentEnabled()) return;
    dhRelatedBarSweepCount++;
    NSMutableArray<UIView *> *anchors = [NSMutableArray array];
    NSInteger visited = 0;
    @try { DHSweepFindAnchors(win, win, 0, &visited, anchors); } @catch (NSException *e) { return; }
    if (!anchors.count) return;
    dhRelatedBarSweepAnchors++;
    NSMutableArray<NSString *> *probe = [NSMutableArray array];
    for (NSUInteger i = 0; i < anchors.count; i++) {
        @try { DHRelatedBarSweepClearFromAnchor(anchors[i], win, i == 0 ? probe : nil); } @catch (NSException *e) { }
    }
    NSString *joined = [probe componentsJoinedByString:@"；"];
    if (joined.length > 1500) joined = [[joined substringToIndex:1500] stringByAppendingString:@"…"];
    dhRelatedBarSweepProbe = [NSString stringWithFormat:@"锚点 %lu 个（已扫 %ld 个视图）：%@", (unsigned long)anchors.count, (long)visited, joined];
}

static void DHBarBandScanRun(BOOL fromTick) {
'''
rep('static void DHBarBandScanRun(BOOL fromTick) {\n', sweep)
rep('''    dhBarBandScanCount++;
    if (fromTick) dhBarBandScanTickCount++;
''','''    dhBarBandScanCount++;
    if (fromTick) dhBarBandScanTickCount++;
    // v1.60: on-screen sweep - the real clear for the visible bar.
    @try { DHRelatedBarSweep(win); } @catch (NSException *e) { }
''')
open(p,'w').write(s); print('ok')
