p='/workspace/work/nao-ios/douyin-helper/Tweak.xm'
s=open(p).read()
def rep(old,new):
    global s
    n=s.count(old); assert n==1,(n,old[:80]); s=s.replace(old,new)
rep('#define DH_PLUGIN_VERSION @"1.60"','#define DH_PLUGIN_VERSION @"1.61"')
rep('''static NSString *dhRelatedBarSweepProbe = nil;
''','''static NSString *dhRelatedBarSweepProbe = nil;
// v1.61: AWEPlayInteractionSearchAnchorView immediate clear.
static NSInteger dhSearchAnchorHookRuns = 0;
''')
rep('''    [r appendFormat:@"屏上扫描(v1.60): 扫 %ld 次，找到锚点 %ld 次，清掉 %ld 处\\n屏上实况: %@\\n",
        (long)dhRelatedBarSweepCount,''','''    [r appendFormat:@"搜索锚点条即时清除(v1.61): 触发 %ld 次\\n", (long)dhSearchAnchorHookRuns];
    [r appendFormat:@"屏上扫描(v1.60): 扫 %ld 次，找到锚点 %ld 次，清掉 %ld 处\\n屏上实况: %@\\n",
        (long)dhRelatedBarSweepCount,''')
# anchor class in sweep finder
rep('''    if ((adCls && [v isKindOfClass:adCls]) || (tipCls && [v isKindOfClass:tipCls])) {
        CGRect f = [v convertRect:v.bounds toView:win];
        if (f.size.width > 1 && f.size.height > 1 && CGRectIntersectsRect(f, win.bounds)) { [out addObject:v]; return; }
    }
    NSString *t = DHSweepTextOf(v);''','''    static Class anchorCls = nil;
    if (!anchorCls) anchorCls = NSClassFromString(@"AWEPlayInteractionSearchAnchorView");
    if ((adCls && [v isKindOfClass:adCls]) || (tipCls && [v isKindOfClass:tipCls]) || (anchorCls && [v isKindOfClass:anchorCls])) {
        CGRect f = [v convertRect:v.bounds toView:win];
        if (f.size.width > 1 && f.size.height > 1 && CGRectIntersectsRect(f, win.bounds)) { [out addObject:v]; return; }
    }
    NSString *t = DHSweepTextOf(v);''')
rep('''static void DHBarBandScanRun(BOOL fromTick) {
''','''// v1.61: the v1.60 report found the visible bar: YYLabel inside
// AWEPlayInteractionSearchAnchorView {{0,834},{440,40}} (2 image
// views), under AWEBaseElementView / AWEElementStackView 440x40.
// The sweep cleared it, but only on the 2s tick, so the grey showed
// for 1-2s first. Hook the anchor view itself and run the same
// anchor clear the sweep uses, at layout, at window entry, and once
// more on the next runloop turn (catches a colour written right after
// layout). Same recorded clear path, so switch-off restore still works.
static void DHSearchAnchorClearNow(UIView *v) {
    if (!v || !v.window || !DHRelatedBarTransparentEnabled()) return;
    dhSearchAnchorHookRuns++;
    @try { DHRelatedBarSweepClearFromAnchor(v, v.window, nil); } @catch (NSException *e) { }
}

%hook AWEPlayInteractionSearchAnchorView
- (void)layoutSubviews {
    %orig;
    UIView *v = (UIView *)(id)self;
    if (!DHRelatedBarTransparentEnabled()) {
        if (gDYRelatedBarEverApplied) dhRelatedBarRestoredCount += DYRelatedBarRestoreAll();
        return;
    }
    DHSearchAnchorClearNow(v);
}
- (void)didMoveToWindow {
    %orig;
    UIView *v = (UIView *)(id)self;
    if (!v.window || !DHRelatedBarTransparentEnabled()) return;
    DHSearchAnchorClearNow(v);
    __weak UIView *wv = v;
    dispatch_async(dispatch_get_main_queue(), ^{ DHSearchAnchorClearNow(wv); });
}
%end

static void DHBarBandScanRun(BOOL fromTick) {
''')
open(p,'w').write(s); print('ok')
