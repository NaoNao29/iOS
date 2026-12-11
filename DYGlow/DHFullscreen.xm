// DHFullscreen.xm — DYGlow v1.29 (item 1: DKProgressUnderline ported): 视频全屏。
//
// DYKiller 0.7.4 (MIT) 的 VideoFullscreen + TabBarBackdrop 移植：
//   ① 视频表撑高 (DKVideoFeedTable.xm)
//   ② 详情页行高 (DKVideoDetailTable.xm)
//   ③ 视频容器拉满 + Merge 补钉 + videoDidShrink 拦截 (DKVideoGeometry.xm、DKVideoPageChrome.xm)
//   ④ HUD 钉回表原高 (DKVideoFeedTable.xm DKFeedHUDAdjustFrame)
//   ⑤ 底栏透明 (DKTabBarBackdrop.xm)
// 开关：一个总开关 DYGlowFullscreenEnabled，默认关。
// 未移植的部分（不在方案第 3 节的 5 环节内）：图文背景延伸/居中/贴底压暗、
// 评论态顶部黑遮罩同步、iPad 推荐页行高 (DKVideoPadFeedTable.xm)、
// FeedCard 相关。见文件末尾注释。
// v1.42 已移植：直播预览 HUD 抬升（AWELivePreStream4LayerContainerView，⑦）。
//
// MIT License
//
// Copyright (c) 2026 Hierarch
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>

// ---------- 最小 Douyin 接口（方法名来自 DYKiller DouyinHeaders.h，41.4.0 已验证） ----------
@interface AWEVideoModel : NSObject
@property (nonatomic, strong) NSNumber *width;
@property (nonatomic, strong) NSNumber *height;
@end

@interface AWEAwemeModel : NSObject
@property (nonatomic, strong) AWEVideoModel *video;
@property (nonatomic, assign) long long awemeType;
@end

@interface AWEDPlayerViewController_Merge : UIViewController
@property (nonatomic, strong) AWEAwemeModel *model;
@property (nonatomic, assign) BOOL hasInlandscape;
@property (nonatomic, strong) UIView *gradientBackgroundView;
- (BOOL)isInLandscapeFeedStatus;
- (void)willDisplay;
- (void)videoDidShrink;
@end

@interface AWEFeedDataSafeTableView : UITableView
@end

@interface AWEFeedTableView : AWEFeedDataSafeTableView
@end

@interface AWEAwemeDetailTableView : AWEFeedDataSafeTableView
@end

@interface AWEFeedTableViewController : UIViewController
@property (nonatomic, strong) AWEFeedTableView *tableView;
@end

@interface AWEAwemeDetailTableViewController : UIViewController
@property (nonatomic, strong) AWEAwemeDetailTableView *tableView;
- (void)setupDetailTableView;
- (id)liveCardLayoutController;
- (double)fixedCellHeight;
- (double)cellHeightAtIndex:(long long)index;
- (double)contentOffsetYForCellAtIndex:(long long)index;
- (void)adjustTableViewHeightForTargetIndex:(long long)index;
@end

@interface AWELivePostWorkLiveCardLayoutController : NSObject
- (id)dataLayer;
@end

@interface AWELivePostWorkLiveCardLayoutDataLayer : NSObject
- (double)normalHeight;
@end

@interface AWEDetailFeedPageInfoData : NSObject
@property (nonatomic, weak) AWEAwemeDetailTableViewController *tmp_containerVC;
@end

@interface AWEDetailFeedListContainer : NSObject
@property (nonatomic, strong) AWEAwemeDetailTableView *tableView;
@property (nonatomic, strong) AWEDetailFeedPageInfoData *pageInfo;
- (double)heightForRowAtIndexPath:(NSIndexPath *)indexPath;
@end

@interface AWEPlayInteractionViewController : UIViewController
@end

@interface AWENormalModeTabBar : UITabBar
@end

@interface AWECommentInputBackgroundView : UIView
@end

@interface AWEAwemeDetailBottomBarCoordinator : NSObject
- (UIView *)bottomBarBackgroundView;
@end

// v1.42 (item 1): 直播预览四层容器（41.4.0 已核实 ivar：
// controlContainer / bottomContainer / bottomDarkWatermark /
// gradientContainerView）。表撑高后这些槽位随容器底边下移。
@interface AWELivePreStream4LayerContainerView : UIView
@property (nonatomic, readonly, strong) UIView *controlContainer;
@property (nonatomic, readonly, strong) UIView *gradientContainerView;
@property (nonatomic, strong) UIView *leftContainer;
@property (nonatomic, strong) UIView *centerContainer;
@property (nonatomic, strong) UIView *bottomContainer;
@property (nonatomic, strong) UIImageView *bottomDarkWatermark;
@end

// v1.29 (item 1): DKProgressUnderline.xm — the native progress
// slider's under-view (progressSliderUnderView) is the black band
// under the progress bar in fullscreen. Methods verified in
// 41.4.0 AwemeCore (binary method-list dump).
@interface AWEDProgressFeedContainer : NSObject
- (UIView *)progressSliderUnderView;
@end

@interface AWEDProgressStateChangeContainer : NSObject
- (void)updateProgressSliderUnderView;
- (UIView *)progressSliderUnderView;
@end

// ---------- 开关（Tweak.xm 共用同一个 key；默认关） ----------
static NSString *const kDHFullscreenKey = @"DYGlowFullscreenEnabled";

// v1.63 (perf): read through Tweak.xm's main-thread preference cache —
// this runs inside the global UIView setFrame: hook.
extern id DHPrefObjectShared(NSString *key);
BOOL DHFullscreenOn(void) {
    id v = DHPrefObjectShared(kDHFullscreenKey);
    if (!v) return NO;
    return [v boolValue];
}

// ---------- 还原注册（关开关时立即跑；DYKiller DKVideoFullscreenRegisterRestore 原样） ----------
static void (*gDHRestoreHooks[4])(void);
static NSUInteger gDHRestoreCount = 0;

static void DHFullscreenRegisterRestore(void (*restore)(void)) {
    if (!restore || gDHRestoreCount >= sizeof(gDHRestoreHooks) / sizeof(gDHRestoreHooks[0])) return;
    gDHRestoreHooks[gDHRestoreCount++] = restore;
}

// ---------- 诊断计数 ----------
static NSUInteger gDHTableSetFrame = 0;
static NSUInteger gDHTableLayout = 0;
static NSUInteger gDHFeedPreRuns = 0, gDHFeedPreAdjustments = 0;
static NSUInteger gDHFeedPostRuns = 0, gDHFeedPostAdjustments = 0;
static NSUInteger gDHDetailPreRuns = 0, gDHDetailPreAdjustments = 0;
static NSUInteger gDHDetailPostRuns = 0, gDHDetailPostAdjustments = 0;
static NSUInteger gDHFeedHUDSetFrame = 0;
static NSUInteger gDHFeedHUDFallback = 0;
static NSUInteger gDHPinWillDisplay = 0;
static NSUInteger gDHPinLayout = 0;
static NSUInteger gDHMoveWrites = 0;
static NSUInteger gDHDetailPrepareRuns = 0, gDHDetailPrepareChanges = 0;
static NSUInteger gDHDetailFixedRuns = 0, gDHDetailFixedChanges = 0;
static NSUInteger gDHDetailIndexRuns = 0, gDHDetailIndexChanges = 0;
static NSUInteger gDHDetailRowRuns = 0, gDHDetailRowChanges = 0;
static NSUInteger gDHDetailListRuns = 0, gDHDetailListChanges = 0;
static NSUInteger gDHBackdropApplies = 0;
static BOOL gDHFeedHooksInstalled = NO;
static BOOL gDHDetailHooksInstalled = NO;
static BOOL gDHDetailListHookInstalled = NO;
static BOOL gDHLiveCardHookInstalled = NO;
static BOOL gDHMergeHooksInstalled = NO;
static BOOL gDHTabBarHookInstalled = NO;
// v1.42 (item 1): 直播预览 HUD 抬升计数。
static NSUInteger gDHLiftLiveRuns = 0;
static NSUInteger gDHLiftLiveTakeovers = 0;
static CGFloat gDHLiftLiveLast = 0;
static NSString *gDHLiftLiveProbe = nil;
static NSHashTable<UIView *> *gDHLiftLiveViews = nil;
static char kDHLiftLiveTransformKey;
static BOOL gDHLiftLiveHookInstalled = NO;
// v1.29 (item 1): progress underline (⑥) counters — declared
// here (before DHFullscreenStats) rather than with the groups,
// which sit below the stats function in this file.
static NSHashTable *gDHUnderlineStates = nil;
static NSHashTable *gDHUnderlineFeeds = nil;
static NSHashTable<UIView *> *gDHUnderlineViews = nil;
static NSUInteger gDHUnderlineFades = 0;
static NSUInteger gDHUnderlineHidden = 0;
static BOOL gDHUnderlineFeedInstalled = NO;
static BOOL gDHUnderlineStateInstalled = NO;
static NSString *gDHUnderlineViewClassName = nil;
static char kDHDetailBarOriginalBGKey;
static char kDHDetailBarOriginalOpaqueKey;
static char kDHDetailBarInputRootKey;
static NSHashTable<UIView *> *gDHDetailBarSeenViews = nil;
static NSUInteger gDHDetailBarCleared = 0;
static BOOL gDHDetailBarHookInstalled = NO;

// ---------- 类缓存（dispatch_once；全局 setFrame: 热路径只做一次 nextResponder + 两次 isKindOfClass） ----------
static Class DHMergeClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEDPlayerViewController_Merge"); });
    return cls;
}

static Class DHPlayInteractionClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEPlayInteractionViewController"); });
    return cls;
}

static Class DHFeedTableClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEFeedDataSafeTableView"); });
    return cls;
}

// ---------- Cell 几何（DYKiller DKUtils DKCellContentView / DKFullCellHeight 原样） ----------
static UIView *DHCellContentView(UIView *view) {
    static Class contentCls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ contentCls = NSClassFromString(@"UITableViewCellContentView"); });
    if (!contentCls) return nil;
    for (NSUInteger i = 0; view && i < 12; i++) {
        if ([view isKindOfClass:contentCls]) return view;
        view = view.superview;
    }
    return nil;
}

static CGFloat DHFullCellHeight(UIView *view) {
    UIView *contentView = DHCellContentView(view.superview);
    return contentView ? CGRectGetHeight(contentView.bounds) : 0.0;
}

static BOOL DHRectsClose(CGRect lhs, CGRect rhs) {
    static const CGFloat tol = 0.5;
    return fabs(CGRectGetMinX(lhs) - CGRectGetMinX(rhs)) <= tol
        && fabs(CGRectGetMinY(lhs) - CGRectGetMinY(rhs)) <= tol
        && fabs(CGRectGetWidth(lhs) - CGRectGetWidth(rhs)) <= tol
        && fabs(CGRectGetHeight(lhs) - CGRectGetHeight(rhs)) <= tol;
}

// ---------- ① 视频表撑高（DKVideoFeedTable.xm 原样；iPad 预留逻辑一并保留） ----------
static const CGFloat kDHFeedTolerance = 0.5;
static const CGFloat kDHFeedMinHeightRatio = 0.5;
static const NSUInteger kDHFeedAncestorLimit = 8;
static char kDHFeedOriginalHeightKey;
static char kDHPadFeedBottomReserveKey;
static NSHashTable<UITableView *> *gDHStretchedTables = nil;

static UIView *DHFeedTableForView(UIView *view) {
    Class tableCls = DHFeedTableClass();
    if (!tableCls) return nil;
    UIView *ancestor = view.superview;
    for (NSUInteger i = 0; ancestor && i < kDHFeedAncestorLimit; i++, ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:tableCls]) return ancestor;
    }
    return nil;
}

static NSNumber *DHVideoFeedTableOriginalHeight(UIView *table) {
    NSNumber *original = objc_getAssociatedObject(table, &kDHFeedOriginalHeightKey);
    if (original && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        NSNumber *reserve = objc_getAssociatedObject(table, &kDHPadFeedBottomReserveKey);
        CGFloat full = CGRectGetHeight(table.superview ? table.superview.bounds : table.bounds);
        CGFloat native = full - reserve.doubleValue;
        if (reserve && isfinite(native) && native > 0.0) return @(native);
    }
    return original;
}

static CGFloat DHFeedOriginalHeight(UIView *view) {
    if (!DHFullscreenOn()) return 0.0;
    return DHVideoFeedTableOriginalHeight(DHFeedTableForView(view)).doubleValue;
}

static CGRect DHFeedTableAdjustFrameToHeight(UITableView *table, CGRect frame, CGFloat target) {
    if (!DHFullscreenOn()) {
        objc_setAssociatedObject(table, &kDHFeedOriginalHeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(table, &kDHPadFeedBottomReserveKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return CGRectNull;
    }
    CGFloat current = CGRectGetHeight(frame);
    if (!isfinite(target) || !isfinite(current)
        || target <= 0.0
        || current >= target - kDHFeedTolerance
        || current < target * kDHFeedMinHeightRatio) {
        return CGRectNull;
    }
    if (!objc_getAssociatedObject(table, &kDHFeedOriginalHeightKey)) {
        objc_setAssociatedObject(table, &kDHFeedOriginalHeightKey, @(current), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [gDHStretchedTables addObject:table];
        if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
            objc_setAssociatedObject(table, &kDHPadFeedBottomReserveKey, @(target - current), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    frame.size.height = target;
    return frame;
}

static CGRect DHVideoFeedTableAdjustFrame(UITableView *table, CGRect frame) {
    return DHFeedTableAdjustFrameToHeight(table, frame, CGRectGetHeight(table.superview.bounds));
}

static BOOL DHVideoFeedTablePrepareForController(UIViewController *controller, UITableView *table) {
    if (!DHFullscreenOn() || !NSThread.isMainThread || !table) return NO;
    Class tableClass = DHFeedTableClass();
    UIView *root = controller.viewIfLoaded;
    if (!tableClass || ![table isKindOfClass:tableClass] || !root) return NO;
    UIWindow *window = table.window ?: root.window;
    if (window && window.windowLevel != UIWindowLevelNormal) return NO;
    if (table.superview && ![table isDescendantOfView:root]) return NO;
    if (!CGAffineTransformIsIdentity(table.transform)) return NO;
    CGFloat target = table.superview ? CGRectGetHeight(table.superview.bounds) : CGRectGetHeight(root.bounds);
    CGRect adjusted = DHFeedTableAdjustFrameToHeight(table, table.frame, target);
    if (CGRectIsNull(adjusted)) return NO;
    table.frame = adjusted;
    return YES;
}

static void DHSyncFeedTableLayout(UITableView *table, NSUInteger *runs, NSUInteger *adjustments) {
    (*runs)++;
    if (!table) return;
    CGRect adjusted = DHVideoFeedTableAdjustFrame(table, table.frame);
    if (CGRectIsNull(adjusted)) return;
    table.frame = adjusted;
    gDHTableLayout++;
    (*adjustments)++;
}

// ---------- ④ HUD 钉位（DKVideoFeedTable.xm DKFeedHUDAdjustFrame 原样；
// DYKiller 的 iPad 双向分支依赖评论冻结开关，DH 没有该开关，故只保留单向钉位） ----------
static CGRect DHFeedHUDAdjustFrame(UIView *view, CGRect frame) {
    if (!DHFullscreenOn()) return CGRectNull;
    UIView *table = DHFeedTableForView(view);
    if (!table) return CGRectNull;
    NSNumber *original = DHVideoFeedTableOriginalHeight(table);
    if (!original) return CGRectNull;
    CGFloat pinned = original.doubleValue;
    if (CGRectGetHeight(frame) <= pinned + kDHFeedTolerance) return CGRectNull;
    gDHFeedHUDSetFrame++;
    frame.size.height = pinned;
    return frame;
}

// ---------- ③ 视频容器目标（DKVideoGeometry.xm 原样，仅去掉评论冻结分支） ----------
static const CGFloat kDHFullscreenMinAspect = 1.70;
static const long long kDHAwemeTypeImage = 68;
static const CGFloat kDHGeometryTolerance = 0.5;

static BOOL DHMergeCanCoverScreen(AWEDPlayerViewController_Merge *merge) {
    if (![merge isKindOfClass:DHMergeClass()]) return NO;
    AWEAwemeModel *model = merge.model;
    if (model.awemeType == kDHAwemeTypeImage) return NO;
    if (merge.hasInlandscape) return NO;
    if ([merge respondsToSelector:@selector(isInLandscapeFeedStatus)] && [merge isInLandscapeFeedStatus]) return NO;
    AWEVideoModel *video = model.video;
    double width = video.width.doubleValue;
    double height = video.height.doubleValue;
    return width <= 0.0 || height <= 0.0 || (height / width) >= kDHFullscreenMinAspect;
}

static CGRect DHVideoContainerTargetFrame(UIView *view) {
    if (!DHFullscreenOn()) return CGRectNull;
    UIWindow *window = view.window;
    if (window && window.windowLevel != UIWindowLevelNormal) return CGRectNull;
    UIView *parent = view.superview;
    CGFloat width = CGRectGetWidth(parent.bounds);
    CGFloat height = CGRectGetHeight(parent.bounds);
    if (width <= 0.0 || height <= 0.0) return CGRectNull;
    if (DHMergeCanCoverScreen((AWEDPlayerViewController_Merge *)view.nextResponder)) {
        CGFloat full = DHFullCellHeight(view);
        if (full > height) height = full;
    }
    return CGRectMake(0.0, 0.0, width, height);
}

// 全局 setFrame: 总入口（DKVideoGeometry.xm DKAdjustFrame 原样）：
// 只做一次 nextResponder 判断和最多两次 isKindOfClass；写入阶段直接修正，不做布局后补正。
static CGRect DHAdjustFrame(UIView *view, CGRect frame) {
    UIResponder *owner = view.nextResponder;
    if (!owner) return CGRectNull;
    if ([owner isKindOfClass:DHMergeClass()]) {
        CGRect target = DHVideoContainerTargetFrame(view);
        if (CGRectIsNull(target) || DHRectsClose(frame, target)) return CGRectNull;
        if (fabs(CGRectGetMinX(frame)) > kDHGeometryTolerance || fabs(CGRectGetMinY(frame)) > kDHGeometryTolerance) {
            gDHMoveWrites++;
        }
        return target;
    }
    if ([owner isKindOfClass:DHPlayInteractionClass()]) {
        return DHFeedHUDAdjustFrame(view, frame);
    }
    return CGRectNull;
}

static BOOL DHPinMergeToTarget(UIViewController *merge) {
    UIView *view = merge.viewIfLoaded;
    if (!view) return NO;
    CGRect target = DHVideoContainerTargetFrame(view);
    if (CGRectIsNull(target) || DHRectsClose(view.frame, target)) return NO;
    view.frame = target;
    return YES;
}

// ---------- ② 详情页行高（DKVideoDetailTable.xm 原样） ----------
static const CGFloat kDHDetailHeightTolerance = 0.5;
static Class gDHLiveCardDataLayerClass = nil;
static char kDHLiveCardTableKey;

@interface DHDetailTableReference : NSObject
@property (nonatomic, weak) UITableView *table;
@end

@implementation DHDetailTableReference
@end

static void DHBindLiveCardTable(AWEAwemeDetailTableViewController *controller, UITableView *table) {
    if (!gDHLiveCardDataLayerClass || !table || !NSThread.isMainThread
        || ![controller respondsToSelector:@selector(liveCardLayoutController)]) return;
    AWELivePostWorkLiveCardLayoutController *layout = [controller liveCardLayoutController];
    if (![layout respondsToSelector:@selector(dataLayer)]) return;
    id dataLayer = [layout dataLayer];
    if (![dataLayer isKindOfClass:gDHLiveCardDataLayerClass]) return;
    DHDetailTableReference *reference = objc_getAssociatedObject(dataLayer, &kDHLiveCardTableKey);
    if (!reference) {
        reference = [DHDetailTableReference new];
        objc_setAssociatedObject(dataLayer, &kDHLiveCardTableKey, reference, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    reference.table = table;
}

static void DHPrepareDetailTable(AWEAwemeDetailTableViewController *controller, UITableView *table) {
    if (!DHFullscreenOn()) return;
    DHBindLiveCardTable(controller, table);
    gDHDetailPrepareRuns++;
    if (DHVideoFeedTablePrepareForController(controller, table)) {
        gDHDetailPrepareChanges++;
    }
}

static double DHDetailFullPageHeight(UITableView *table, double nativeHeight, BOOL alignTarget) {
    NSNumber *original = DHVideoFeedTableOriginalHeight(table);
    CGFloat target = CGRectGetHeight(table.bounds);
    if (!original || !isfinite(nativeHeight) || !isfinite(target)
        || nativeHeight <= 0.0 || target <= original.doubleValue + kDHDetailHeightTolerance) {
        return nativeHeight;
    }
    if (fabs(nativeHeight - original.doubleValue) > kDHDetailHeightTolerance
        && (!alignTarget || fabs(nativeHeight - target) > kDHDetailHeightTolerance)) {
        return nativeHeight;
    }
    return target;
}

static double DHDetailRowHeight(UITableView *table, double nativeHeight, NSUInteger *runs, NSUInteger *changes) {
    if (!DHFullscreenOn() || !NSThread.isMainThread) return nativeHeight;
    (*runs)++;
    double height = DHDetailFullPageHeight(table, nativeHeight, YES);
    if (fabs(nativeHeight - height) > kDHDetailHeightTolerance) (*changes)++;
    return height;
}

// ---------- ⑤ 底栏透明（DKTabBarBackdrop.xm 原样；
// 注意：方案说“alpha 渐隐到 0”，但 DYKiller 源码实际用的是 DKAdjustFade 的
// layer.mask 渐隐（view.alpha 保持 1），这里按源码移植，不改 view.alpha） ----------
static const char *const kDHBackdropIvars[] = {
    "_backgroundView", "_awe_blurView", "_skinContainerView", "_separatorLine",
};
static const NSUInteger kDHBackdropIvarCount = sizeof(kDHBackdropIvars) / sizeof(kDHBackdropIvars[0]);
static char kDHAdjustFadeMaskKey;
static __weak AWENormalModeTabBar *gDHBackdropBar;
static BOOL gDHBackdropScheduled = NO;

static void DHAdjustFade(UIView *view, CGFloat factor, CGSize outset) {
    if (!view) return;
    factor = MIN(1.0, MAX(0.0, factor));
    CALayer *mask = objc_getAssociatedObject(view, &kDHAdjustFadeMaskKey);
    BOOL owned = mask && view.layer.mask == mask;
    if (factor >= 0.9999) {
        if (owned) view.layer.mask = nil;
        objc_setAssociatedObject(view, &kDHAdjustFadeMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (view.layer.mask && !owned) return;
    if (!mask) {
        mask = [CALayer layer];
        objc_setAssociatedObject(view, &kDHAdjustFadeMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = CGRectInset(view.bounds, -outset.width, -outset.height);
    mask.backgroundColor = [UIColor colorWithWhite:1.0 alpha:factor].CGColor;
    if (!owned) view.layer.mask = mask;
    [CATransaction commit];
}

static CGFloat DHAdjustFadeFactor(UIView *view) {
    CALayer *mask = objc_getAssociatedObject(view, &kDHAdjustFadeMaskKey);
    if (!mask || view.layer.mask != mask) return 1.0;
    return CGColorGetAlpha(mask.backgroundColor);
}

static UIView *DHBackdropView(id object, const char *name) {
    Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!type || type[0] != '@') return nil;
    id value = object_getIvar(object, ivar);
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static void DHBackdropApply(AWENormalModeTabBar *bar) {
    if (!bar) return;
    gDHBackdropBar = bar;
    gDHBackdropApplies++;
    CGFloat factor = DHFullscreenOn() ? 0.0 : 1.0;
    for (NSUInteger i = 0; i < kDHBackdropIvarCount; i++) {
        UIView *view = DHBackdropView(bar, kDHBackdropIvars[i]);
        DHAdjustFade(view, factor, view.bounds.size);
    }
}

static void DHFullscreenTabBarRefresh(void) {
    if (gDHBackdropScheduled) return;
    gDHBackdropScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        gDHBackdropScheduled = NO;
        DHBackdropApply(gDHBackdropBar);
    });
}

// ---------- ⑤附：详情页评论底栏背景 ----------
static const CGFloat kDHDetailBarTolerance = 0.5;

static BOOL DHDetailBarColorIsOpaque(UIColor *color) {
    return color && CGColorGetAlpha(color.CGColor) >= 0.98;
}

static BOOL DHDetailBarViewFillsSuperview(UIView *view) {
    UIView *parent = view.superview;
    if (!parent) return NO;
    CGRect frame = view.frame;
    CGRect bounds = parent.bounds;
    return fabs(CGRectGetMinX(frame) - CGRectGetMinX(bounds)) <= kDHDetailBarTolerance
        && fabs(CGRectGetMinY(frame) - CGRectGetMinY(bounds)) <= kDHDetailBarTolerance
        && fabs(CGRectGetWidth(frame) - CGRectGetWidth(bounds)) <= kDHDetailBarTolerance
        && fabs(CGRectGetHeight(frame) - CGRectGetHeight(bounds)) <= kDHDetailBarTolerance;
}

static UIView *DHDetailBarFillView(UIView *root, NSUInteger depth) {
    if (!root) return nil;
    for (UIView *subview in root.subviews) {
        if (objc_getAssociatedObject(subview, &kDHDetailBarOriginalBGKey)) return subview;
        if (!subview.hidden
            && object_getClass(subview) == [UIView class]
            && DHDetailBarViewFillsSuperview(subview)
            && DHDetailBarColorIsOpaque(subview.backgroundColor)) {
            return subview;
        }
        if (depth > 0) {
            UIView *match = DHDetailBarFillView(subview, depth - 1);
            if (match) return match;
        }
    }
    return nil;
}

static void DHDetailBarApplyTarget(UIView *view, BOOL clear) {
    if (!view) return;
    id original = objc_getAssociatedObject(view, &kDHDetailBarOriginalBGKey);
    if (clear) {
        if (!original) {
            objc_setAssociatedObject(view, &kDHDetailBarOriginalBGKey,
                                     view.backgroundColor ?: (id)[NSNull null],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(view, &kDHDetailBarOriginalOpaqueKey,
                                     @(view.opaque),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        BOOL changed = ![view.backgroundColor isEqual:[UIColor clearColor]] || view.opaque;
        if (changed) {
            view.backgroundColor = [UIColor clearColor];
            view.opaque = NO;
            gDHDetailBarCleared++;
        }
        return;
    }
    if (!original) return;
    BOOL stillCleared = [view.backgroundColor isEqual:[UIColor clearColor]] && !view.opaque;
    if (!stillCleared) {
        // The host may have written a fresh native colour while fullscreen
        // was off. Keep that state as the next fullscreen restore baseline.
        objc_setAssociatedObject(view, &kDHDetailBarOriginalBGKey,
                                 view.backgroundColor ?: (id)[NSNull null],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &kDHDetailBarOriginalOpaqueKey,
                                 @(view.opaque),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    view.backgroundColor = original == [NSNull null] ? nil : (UIColor *)original;
    NSNumber *opaque = objc_getAssociatedObject(view, &kDHDetailBarOriginalOpaqueKey);
    if (opaque) view.opaque = opaque.boolValue;
    objc_setAssociatedObject(view, &kDHDetailBarOriginalBGKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kDHDetailBarOriginalOpaqueKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DHDetailBarApplyInputBackground(UIView *background) {
    if (!background) return;
    [gDHDetailBarSeenViews addObject:background];
    objc_setAssociatedObject(background, &kDHDetailBarInputRootKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *fill = DHDetailBarFillView(background, 1);
    if (!fill) return;
    [gDHDetailBarSeenViews addObject:fill];
    DHDetailBarApplyTarget(fill, DHFullscreenOn());
}

static UIView *DHDetailBarCoordinatorBackground(id coordinator) {
    SEL selector = @selector(bottomBarBackgroundView);
    if (!coordinator || ![coordinator respondsToSelector:selector]) return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(coordinator, selector);
    return [value isKindOfClass:[UIView class]] ? value : nil;
}

static void DHDetailBarApplyCoordinator(id coordinator) {
    UIView *background = DHDetailBarCoordinatorBackground(coordinator);
    if (!background) return;
    [gDHDetailBarSeenViews addObject:background];
    DHDetailBarApplyTarget(background, DHFullscreenOn());
}

static void DHDetailBarRefresh(void) {
    if (!gDHDetailBarSeenViews) return;
    BOOL clear = DHFullscreenOn();
    for (UIView *view in [gDHDetailBarSeenViews allObjects]) {
        if ([objc_getAssociatedObject(view, &kDHDetailBarInputRootKey) boolValue]) {
            UIView *fill = DHDetailBarFillView(view, 1);
            if (fill) {
                [gDHDetailBarSeenViews addObject:fill];
                DHDetailBarApplyTarget(fill, clear);
            }
        } else {
            DHDetailBarApplyTarget(view, clear);
        }
    }
}

// v1.29 (item 1): progress underline refresh — defined in the
// ⑥ section below, called by DHFullscreenApplyToggle.
static void DHProgressUnderlineRefresh(void);

// ---------- 对外接口（Tweak.xm 的开关处理与诊断调用） ----------
void DHFullscreenApplyToggle(void) {
    // 关开关时立即把表高还原（DYKiller 关开关跑 restore 回调）；开开关时表在下一次
    // setFrame/layout 时撑高，不在这里强制改 frame。
    void (^run)(void) = ^{
        if (!DHFullscreenOn()) {
            for (NSUInteger i = 0; i < gDHRestoreCount; i++) gDHRestoreHooks[i]();
        }
        DHFullscreenTabBarRefresh();
        DHDetailBarRefresh();
        // v1.29 (item 1): toggling fullscreen immediately fades /
        // restores the progress-bar under-view (the black band).
        DHProgressUnderlineRefresh();
    };
    if ([NSThread isMainThread]) run();
    else dispatch_async(dispatch_get_main_queue(), run);
}

NSString *DHFullscreenStats(void) {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"开关: %@（默认关）\n", DHFullscreenOn() ? @"开" : @"关"];
    [out appendFormat:@"安装: 表=%@ 详情=%@ 列表容器=%@ 直播卡片=%@ Merge=%@ 底栏=%@\n",
        gDHFeedHooksInstalled ? @"是" : @"否",
        gDHDetailHooksInstalled ? @"是" : @"否",
        gDHDetailListHookInstalled ? @"是" : @"否",
        gDHLiveCardHookInstalled ? @"是" : @"否",
        gDHMergeHooksInstalled ? @"是" : @"否",
        gDHTabBarHookInstalled ? @"是" : @"否"];
    [out appendFormat:@"详情底栏透明: 已装 %@，已清 %lu 次\n",
        gDHDetailBarHookInstalled ? @"是" : @"否",
        (unsigned long)gDHDetailBarCleared];
    [out appendFormat:@"表 setFrame补正=%lu 控制器布局补正=%lu（首页原生布局前 跑=%lu 补正=%lu，布局后 跑=%lu 补正=%lu；详情原生布局前 跑=%lu 补正=%lu，布局后 跑=%lu 补正=%lu）\n",
        (unsigned long)gDHTableSetFrame, (unsigned long)gDHTableLayout,
        (unsigned long)gDHFeedPreRuns, (unsigned long)gDHFeedPreAdjustments,
        (unsigned long)gDHFeedPostRuns, (unsigned long)gDHFeedPostAdjustments,
        (unsigned long)gDHDetailPreRuns, (unsigned long)gDHDetailPreAdjustments,
        (unsigned long)gDHDetailPostRuns, (unsigned long)gDHDetailPostAdjustments];
    [out appendFormat:@"HUD setFrame=%lu 布局兜底=%lu\n",
        (unsigned long)gDHFeedHUDSetFrame, (unsigned long)gDHFeedHUDFallback];
    [out appendFormat:@"Merge willDisplay重钉=%lu 布局兜底=%lu 挪动写入被拦=%lu\n",
        (unsigned long)gDHPinWillDisplay, (unsigned long)gDHPinLayout, (unsigned long)gDHMoveWrites];
    [out appendFormat:@"详情行高 建行前准备 跑=%lu 补正=%lu 固定行高 跑=%lu 修正=%lu 索引行高 跑=%lu 修正=%lu 表代理行高 跑=%lu 修正=%lu 列表容器行高 跑=%lu 修正=%lu\n",
        (unsigned long)gDHDetailPrepareRuns, (unsigned long)gDHDetailPrepareChanges,
        (unsigned long)gDHDetailFixedRuns, (unsigned long)gDHDetailFixedChanges,
        (unsigned long)gDHDetailIndexRuns, (unsigned long)gDHDetailIndexChanges,
        (unsigned long)gDHDetailRowRuns, (unsigned long)gDHDetailRowChanges,
        (unsigned long)gDHDetailListRuns, (unsigned long)gDHDetailListChanges];
    if (!gDHBackdropBar) {
        [out appendString:@"底栏: 还没有见到抖音底栏\n"];
    } else {
        [out appendFormat:@"底栏: 应用=%lu 次 ", (unsigned long)gDHBackdropApplies];
        for (NSUInteger i = 0; i < kDHBackdropIvarCount; i++) {
            UIView *view = DHBackdropView(gDHBackdropBar, kDHBackdropIvars[i]);
            if (!view) {
                [out appendFormat:@"%s=nil ", kDHBackdropIvars[i]];
            } else {
                [out appendFormat:@"%s fade=%.2f ", kDHBackdropIvars[i], DHAdjustFadeFactor(view)];
            }
        }
        [out appendString:@"\n"];
    }
    // v1.29 (item 1): progress-bar under-view (the black band).
    [out appendFormat:@"进度条底边: 安装 Feed=%@ State=%@ 底边背景类=%@ 淡出=%lu 次 隐藏=%lu 次\n",
        gDHUnderlineFeedInstalled ? @"是" : @"否",
        gDHUnderlineStateInstalled ? @"是" : @"否",
        gDHUnderlineViewClassName ?: @"未见过",
        (unsigned long)gDHUnderlineFades, (unsigned long)gDHUnderlineHidden];
    // v1.42 (item 1): 直播预览 HUD 抬升。
    [out appendFormat:@"直播抬升: 安装=%@ 容器布局 跑=%lu 接管=%lu 最近位移=%.1fpt\n",
        gDHLiftLiveHookInstalled ? @"是" : @"否",
        (unsigned long)gDHLiftLiveRuns, (unsigned long)gDHLiftLiveTakeovers, gDHLiftLiveLast];
    if (gDHLiftLiveProbe) [out appendFormat:@"直播抬升探查: %@\n", gDHLiftLiveProbe];
    return out;
}

// ---------- ①+④ 表与 HUD ----------
%group DHFSFeedTable

%hook AWEFeedDataSafeTableView
- (void)setFrame:(CGRect)frame {
    CGRect adjusted = DHVideoFeedTableAdjustFrame(self, frame);
    if (CGRectIsNull(adjusted)) {
        %orig;
        return;
    }
    gDHTableSetFrame++;
    %orig(adjusted);
}
%end

%hook AWEFeedTableView
- (void)setFrame:(CGRect)frame {
    CGRect adjusted = DHVideoFeedTableAdjustFrame(self, frame);
    if (CGRectIsNull(adjusted)) {
        %orig;
        return;
    }
    gDHTableSetFrame++;
    %orig(adjusted);
}
%end

%hook AWEFeedTableViewController
- (void)viewDidLayoutSubviews {
    if (DHFullscreenOn()) DHSyncFeedTableLayout(((AWEFeedTableViewController *)self).tableView, &gDHFeedPreRuns, &gDHFeedPreAdjustments);
    %orig;
    if (!DHFullscreenOn()) return;
    DHSyncFeedTableLayout(((AWEFeedTableViewController *)self).tableView, &gDHFeedPostRuns, &gDHFeedPostAdjustments);
}
%end

%hook AWEAwemeDetailTableViewController
- (void)viewDidLayoutSubviews {
    if (DHFullscreenOn()) DHSyncFeedTableLayout(((AWEAwemeDetailTableViewController *)self).tableView, &gDHDetailPreRuns, &gDHDetailPreAdjustments);
    %orig;
    if (!DHFullscreenOn()) return;
    DHSyncFeedTableLayout(((AWEAwemeDetailTableViewController *)self).tableView, &gDHDetailPostRuns, &gDHDetailPostAdjustments);
}
%end

%hook AWEPlayInteractionViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((AWEPlayInteractionViewController *)self).viewIfLoaded;
    if (!view) return;
    CGFloat original = DHFeedOriginalHeight(view);
    if (original <= 0.0) return;
    CGRect frame = view.frame;
    BOOL heightFits = CGRectGetHeight(frame) <= original + kDHFeedTolerance;
    if (fabs(CGRectGetMinY(frame)) <= kDHFeedTolerance && heightFits) return;
    view.frame = CGRectMake(CGRectGetMinX(frame), 0.0, CGRectGetWidth(frame), original);
    gDHFeedHUDFallback++;
}
%end

%end

// ---------- ② 详情页行高 ----------
%group DHFSDetailTable

%hook AWEAwemeDetailTableViewController
- (void)setupDetailTableView {
    %orig;
    if (DHFullscreenOn()) DHPrepareDetailTable(self, ((AWEAwemeDetailTableViewController *)self).tableView);
}

- (void)viewWillLayoutSubviews {
    if (DHFullscreenOn()) DHPrepareDetailTable(self, ((AWEAwemeDetailTableViewController *)self).tableView);
    %orig;
    if (DHFullscreenOn()) DHPrepareDetailTable(self, ((AWEAwemeDetailTableViewController *)self).tableView);
}

- (double)fixedCellHeight {
    if (!DHFullscreenOn()) return %orig;
    UITableView *table = ((AWEAwemeDetailTableViewController *)self).tableView;
    DHPrepareDetailTable(self, table);
    double nativeHeight = %orig;
    return DHDetailRowHeight(table, nativeHeight, &gDHDetailFixedRuns, &gDHDetailFixedChanges);
}

- (double)cellHeightAtIndex:(long long)index {
    if (!DHFullscreenOn()) return %orig;
    UITableView *table = ((AWEAwemeDetailTableViewController *)self).tableView;
    DHPrepareDetailTable(self, table);
    double nativeHeight = %orig;
    return DHDetailRowHeight(table, nativeHeight, &gDHDetailIndexRuns, &gDHDetailIndexChanges);
}

- (double)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHFullscreenOn()) return %orig;
    DHPrepareDetailTable(self, table);
    double nativeHeight = %orig;
    return DHDetailRowHeight(table, nativeHeight, &gDHDetailRowRuns, &gDHDetailRowChanges);
}

- (double)contentOffsetYForCellAtIndex:(long long)index {
    if (DHFullscreenOn()) DHPrepareDetailTable(self, ((AWEAwemeDetailTableViewController *)self).tableView);
    return %orig;
}

- (void)adjustTableViewHeightForTargetIndex:(long long)index {
    if (DHFullscreenOn()) DHPrepareDetailTable(self, ((AWEAwemeDetailTableViewController *)self).tableView);
    %orig;
    if (DHFullscreenOn()) DHPrepareDetailTable(self, ((AWEAwemeDetailTableViewController *)self).tableView);
}
%end

%end

%group DHFSDetailList

%hook AWEDetailFeedListContainer
- (double)heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHFullscreenOn()) return %orig;
    UITableView *table = ((AWEDetailFeedListContainer *)self).tableView;
    DHPrepareDetailTable(((AWEDetailFeedListContainer *)self).pageInfo.tmp_containerVC, table);
    double nativeHeight = %orig;
    return DHDetailRowHeight(table, nativeHeight, &gDHDetailListRuns, &gDHDetailListChanges);
}
%end

%end

%group DHFSLiveCard

%hook AWELivePostWorkLiveCardLayoutDataLayer
- (double)normalHeight {
    double height = %orig;
    if (!DHFullscreenOn() || !NSThread.isMainThread) return height;
    DHDetailTableReference *reference = objc_getAssociatedObject(self, &kDHLiveCardTableKey);
    return DHDetailFullPageHeight(reference.table, height, NO);
}
%end

%end

// ---------- ③ Merge 补钉 + videoDidShrink 拦截 ----------
%group DHFSMerge

%hook AWEDPlayerViewController_Merge
- (void)willDisplay {
    %orig;
    if (DHPinMergeToTarget(self)) gDHPinWillDisplay++;
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (DHPinMergeToTarget(self)) gDHPinLayout++;
}

- (void)videoDidShrink {
    if (!DHFullscreenOn()) {
        %orig;
        return;
    }
    UIView *gradient = ((AWEDPlayerViewController_Merge *)self).gradientBackgroundView;
    if (gradient && gradient.alpha < 1.0) {
        gradient.alpha = 1.0;
    }
}
%end

%end

// ---------- ⑤ 底栏透明 ----------
%group DHFSTabBar

%hook AWENormalModeTabBar
- (void)layoutSubviews {
    %orig;
    DHBackdropApply(self);
}
%end

%end

%group DHFSDetailBarInput

%hook AWECommentInputBackgroundView
- (void)didMoveToWindow {
    %orig;
    DHDetailBarApplyInputBackground((UIView *)self);
}

- (void)layoutSubviews {
    %orig;
    DHDetailBarApplyInputBackground((UIView *)self);
}
%end

%end

%group DHFSDetailBarCoordinator

%hook AWEAwemeDetailBottomBarCoordinator
- (void)updateBottomBarBackgroundViewWithBottomBarView:(UIView *)bottomBarView {
    %orig;
    (void)bottomBarView;
    DHDetailBarApplyCoordinator(self);
}
%end

%end

// ---------- ⑥ 进度条底边背景（DKProgressUnderline.xm 原样） ----------
// 全屏开时遮掉原生进度条底边的背景（progressSliderUnderView，
// 就是全屏下进度条那条横贯全宽的黑带），关时恢复原生绘制与显隐。
// 注意：只遮底边背景，不碰进度条本身。
static void DHProgressUnderlineRefresh(void) {
    for (id feed in gDHUnderlineFeeds.allObjects) {
        [feed progressSliderUnderView];
    }
    for (UIView *view in gDHUnderlineViews.allObjects) {
        CGFloat want = DHFullscreenOn() ? 0.0 : 1.0;
        if (fabs(DHAdjustFadeFactor(view) - want) > 0.01) DHAdjustFade(view, want, CGSizeZero);
    }
    for (id state in gDHUnderlineStates.allObjects) {
        [state updateProgressSliderUnderView];
    }
}

%group DHFSProgressState

%hook AWEDProgressStateChangeContainer
- (void)updateProgressSliderUnderView {
    [gDHUnderlineStates addObject:self];
    %orig;
    if (DHFullscreenOn()) {
        UIView *under = [self progressSliderUnderView];
        if (under && !under.hidden) {
            under.hidden = YES;
            gDHUnderlineHidden++;
        }
    }
}
%end

%end

%group DHFSProgressFeed

%hook AWEDProgressFeedContainer
- (UIView *)progressSliderUnderView {
    UIView *view = %orig;
    [gDHUnderlineFeeds addObject:self];
    if (view) {
        [gDHUnderlineViews addObject:view];
        if (!gDHUnderlineViewClassName) gDHUnderlineViewClassName = NSStringFromClass([view class]);
        // Only fade when the factor actually differs — the getter
        // runs on the progress hot path; re-fading every call
        // would churn the layer mask for nothing.
        CGFloat want = DHFullscreenOn() ? 0.0 : 1.0;
        if (fabs(DHAdjustFadeFactor(view) - want) > 0.01) {
            DHAdjustFade(view, want, CGSizeZero);
            gDHUnderlineFades++;
        }
    }
    return view;
}
%end

%end

// ---------- ⑦ 直播预览 HUD 抬升（DYKiller 0.7.4 DKVideoPageChrome.xm 移植） ----------
// 视频表撑高后，直播 4 层容器的 controlContainer / bottomContainer /
// bottomDarkWatermark 随容器底边下移，落进悬浮底栏区——就是用户图一
// 里直播页底部文案块（@昵称、文案、讲解中商品条）沉到底栏上、跟
// 首页/消息/我叠在一起的原因。
// 修法（用户定）：把文案块往上抬回原位，不排除直播页。只叠 transform
// 抬回，不改根视图 frame（DYKiller 教训：改 frame 会与 IESLive 布局
// 互相写回导致主线程卡死）。抬升量 = Cell 满高 − 表原高（即表被撑高
// 的量，约等于底栏高度，文案回到原生位置、与底栏之间恢复原生间隙）。
// 只在全屏开时抬；表没撑高时抬升量为 0，槽位不接管。
// center/bounds/anchorPoint 不受 transform 影响，可据此还原应用
// transform 前的几何。
static CGRect DHIdentityFrameInSuperview(UIView *view) {
    CGFloat width = CGRectGetWidth(view.bounds);
    CGFloat height = CGRectGetHeight(view.bounds);
    CGFloat minX = view.center.x - width * view.layer.anchorPoint.x;
    CGFloat minY = view.center.y - height * view.layer.anchorPoint.y;
    return CGRectMake(minX, minY, width, height);
}

// 仅接管单位矩阵 transform 的目标，首次接管保存原值以便还原。
static BOOL DHApplyVerticalLift(UIView *view, const void *baselineKey, CGFloat lift) {
    if (!view || lift <= kDHGeometryTolerance) return NO;
    NSValue *baseline = objc_getAssociatedObject(view, baselineKey);
    if (!baseline) {
        if (!CGAffineTransformIsIdentity(view.transform)) return NO;
        baseline = [NSValue valueWithCGAffineTransform:view.transform];
        objc_setAssociatedObject(view, baselineKey, baseline, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGAffineTransform transform = CGAffineTransformMakeTranslation(0.0, -lift);
    if (!CGAffineTransformEqualToTransform(view.transform, transform)) {
        view.transform = transform;
    }
    return YES;
}

static void DHRestoreTransformBaseline(UIView *view, const void *baselineKey) {
    NSValue *baseline = objc_getAssociatedObject(view, baselineKey);
    if (!baseline) return;
    view.transform = baseline.CGAffineTransformValue;
    objc_setAssociatedObject(view, baselineKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 抬升量 = Cell 满高 − 表原高；表未撑高或容器尚未长高至满高时返回 0。
static CGFloat DHLiftLiveAmount(UIView *container) {
    NSNumber *original = DHVideoFeedTableOriginalHeight(DHFeedTableForView(container));
    UIView *contentView = DHCellContentView(container);
    if (!original || !contentView) return 0.0;
    CGFloat full = CGRectGetHeight(contentView.bounds);
    if (CGRectGetHeight(container.bounds) < full - kDHGeometryTolerance) return 0.0;
    return full - original.doubleValue;
}

// 取容器坐标系下的 identity 底边，避免自身 transform 污染判定。
static CGFloat DHLiftLiveSlotBottom(UIView *slot, UIView *container) {
    if (!slot || !slot.superview) return 0.0;
    CGRect frame = DHIdentityFrameInSuperview(slot);
    return [slot.superview convertPoint:CGPointMake(0.0, CGRectGetMaxY(frame)) toView:container].y;
}

static void DHLiftLiveApplySlot(UIView *slot, UIView *container, CGFloat lift, BOOL *tookOver) {
    if (!slot) return;
    if (lift <= kDHGeometryTolerance) {
        DHRestoreTransformBaseline(slot, &kDHLiftLiveTransformKey);
        return;
    }
    BOOL inZone = DHLiftLiveSlotBottom(slot, container)
        > CGRectGetHeight(container.bounds) - lift + kDHGeometryTolerance;
    if (!inZone) {
        DHRestoreTransformBaseline(slot, &kDHLiftLiveTransformKey);
        return;
    }
    BOOL managed = objc_getAssociatedObject(slot, &kDHLiftLiveTransformKey) != nil;
    if (DHApplyVerticalLift(slot, &kDHLiftLiveTransformKey, lift)) {
        [gDHLiftLiveViews addObject:slot];
        if (!managed) {
            gDHLiftLiveTakeovers++;
            if (tookOver) *tookOver = YES;
        }
    }
}

static void DHLiftLiveSync(AWELivePreStream4LayerContainerView *container) {
    gDHLiftLiveRuns++;
    CGFloat lift = DHFullscreenOn() ? DHLiftLiveAmount((UIView *)container) : 0.0;
    BOOL took = NO;
    DHLiftLiveApplySlot(container.controlContainer, (UIView *)container, lift, &took);
    DHLiftLiveApplySlot(container.bottomContainer, (UIView *)container, lift, &took);
    UIImageView *watermark = container.bottomDarkWatermark;
    if (watermark && !watermark.hidden) {
        DHLiftLiveApplySlot(watermark, (UIView *)container, lift, &took);
    }
    if (fabs(lift - gDHLiftLiveLast) > 0.5 || took) {
        gDHLiftLiveLast = lift;
        CGFloat ch = CGRectGetHeight(((UIView *)container).bounds);
        UIView *contentView = DHCellContentView((UIView *)container);
        NSNumber *original = DHVideoFeedTableOriginalHeight(DHFeedTableForView((UIView *)container));
        gDHLiftLiveProbe = [NSString stringWithFormat:@"容器高=%.0f Cell满高=%.0f 表原高=%@ 位移=%.1f 控制层底=%.0f 底部槽底=%.0f 水印底=%.0f",
            ch,
            contentView ? CGRectGetHeight(contentView.bounds) : 0.0,
            original ? [NSString stringWithFormat:@"%.0f", original.doubleValue] : @"(未撑高)",
            lift,
            container.controlContainer ? DHLiftLiveSlotBottom(container.controlContainer, (UIView *)container) : 0.0,
            container.bottomContainer ? DHLiftLiveSlotBottom(container.bottomContainer, (UIView *)container) : 0.0,
            watermark ? DHLiftLiveSlotBottom(watermark, (UIView *)container) : 0.0];
    }
}

%group DHFSLiveChrome

%hook AWELivePreStream4LayerContainerView
- (void)layoutSubviews {
    %orig;
    DHLiftLiveSync(self);
}
%end

%end

static void DHLiftLiveRestore(void) {
    for (UIView *view in gDHLiftLiveViews.allObjects) {
        DHRestoreTransformBaseline(view, &kDHLiftLiveTransformKey);
    }
    [gDHLiftLiveViews removeAllObjects];
}

// ---------- 全局 UIView setFrame:（默认组，始终安装；分派逻辑见 DHAdjustFrame） ----------
%hook UIView
- (void)setFrame:(CGRect)frame {
    CGRect adjusted = DHAdjustFrame(self, frame);
    if (CGRectIsNull(adjusted)) {
        %orig;
        return;
    }
    %orig(adjusted);
}
%end

// ---------- 还原 ----------
static void DHVideoFeedTableRestore(void) {
    for (UITableView *table in gDHStretchedTables.allObjects) {
        NSNumber *original = DHVideoFeedTableOriginalHeight(table);
        if (!original) continue;
        objc_setAssociatedObject(table, &kDHFeedOriginalHeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(table, &kDHPadFeedBottomReserveKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        CGRect frame = table.frame;
        frame.size.height = original.doubleValue;
        table.frame = frame;
    }
    [gDHStretchedTables removeAllObjects];
}

%ctor {
    gDHStretchedTables = [NSHashTable weakObjectsHashTable];
    DHFullscreenRegisterRestore(DHVideoFeedTableRestore);
    %init; // 默认组：全局 UIView setFrame:

    // ①+④：表 setFrame:、控制器布局、HUD 兜底。DYKiller 本是无条件 %hook，
    // 这里按任务要求先验类与方法存在再装，缺失则整组跳过（并记入诊断）。
    @try {
        Class feedSafeCls = NSClassFromString(@"AWEFeedDataSafeTableView");
        Class feedTableCls = NSClassFromString(@"AWEFeedTableView");
        Class feedTVCCls = NSClassFromString(@"AWEFeedTableViewController");
        Class detailTVCCls = NSClassFromString(@"AWEAwemeDetailTableViewController");
        Class picCls = NSClassFromString(@"AWEPlayInteractionViewController");
        if (feedSafeCls && feedTableCls && feedTVCCls && detailTVCCls && picCls
            && class_getInstanceMethod(feedSafeCls, @selector(setFrame:))
            && class_getInstanceMethod(feedTableCls, @selector(setFrame:))
            && class_getInstanceMethod(feedTVCCls, @selector(viewDidLayoutSubviews))
            && class_getInstanceMethod(detailTVCCls, @selector(viewDidLayoutSubviews))
            && class_getInstanceMethod(picCls, @selector(viewDidLayoutSubviews))) {
            %init(DHFSFeedTable,
                AWEFeedDataSafeTableView = feedSafeCls,
                AWEFeedTableView = feedTableCls,
                AWEFeedTableViewController = feedTVCCls,
                AWEAwemeDetailTableViewController = detailTVCCls,
                AWEPlayInteractionViewController = picCls);
            gDHFeedHooksInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ②：详情页行高。DYKiller 做法是 7 个方法缺一则整段 return（连 %ctor 后面的
    // 都不跑）；这里只跳过本组，不影响其他组安装。
    @try {
        Class detailTVCCls = NSClassFromString(@"AWEAwemeDetailTableViewController");
        SEL detailSelectors[] = {
            @selector(setupDetailTableView), @selector(viewWillLayoutSubviews),
            @selector(fixedCellHeight), @selector(cellHeightAtIndex:),
            @selector(tableView:heightForRowAtIndexPath:),
            @selector(contentOffsetYForCellAtIndex:),
            @selector(adjustTableViewHeightForTargetIndex:)
        };
        BOOL detailOK = (detailTVCCls != nil);
        for (NSUInteger i = 0; detailOK && i < sizeof(detailSelectors) / sizeof(detailSelectors[0]); i++) {
            if (!class_getInstanceMethod(detailTVCCls, detailSelectors[i])) detailOK = NO;
        }
        if (detailOK) {
            %init(DHFSDetailTable, AWEAwemeDetailTableViewController = detailTVCCls);
            gDHDetailHooksInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ②附：列表容器行高。
    @try {
        Class listCls = NSClassFromString(@"AWEDetailFeedListContainer");
        Class pageInfoCls = NSClassFromString(@"AWEDetailFeedPageInfoData");
        if (listCls
            && class_getInstanceMethod(listCls, @selector(heightForRowAtIndexPath:))
            && class_getInstanceMethod(listCls, @selector(tableView))
            && class_getInstanceMethod(listCls, @selector(pageInfo))
            && class_getInstanceMethod(pageInfoCls, @selector(tmp_containerVC))) {
            %init(DHFSDetailList, AWEDetailFeedListContainer = listCls);
            gDHDetailListHookInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ②附：直播卡片 normalHeight。
    @try {
        Class dataLayerCls = NSClassFromString(@"AWELivePostWorkLiveCardLayoutDataLayer");
        if (dataLayerCls && class_getInstanceMethod(dataLayerCls, @selector(normalHeight))) {
            gDHLiveCardDataLayerClass = dataLayerCls;
            %init(DHFSLiveCard, AWELivePostWorkLiveCardLayoutDataLayer = dataLayerCls);
            gDHLiveCardHookInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ③：Merge 补钉 + videoDidShrink。
    @try {
        Class mergeCls = NSClassFromString(@"AWEDPlayerViewController_Merge");
        if (mergeCls
            && class_getInstanceMethod(mergeCls, @selector(willDisplay))
            && class_getInstanceMethod(mergeCls, @selector(viewDidLayoutSubviews))
            && class_getInstanceMethod(mergeCls, @selector(videoDidShrink))) {
            %init(DHFSMerge, AWEDPlayerViewController_Merge = mergeCls);
            gDHMergeHooksInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ⑤：底栏透明。
    @try {
        Class tabBarCls = NSClassFromString(@"AWENormalModeTabBar");
        if (tabBarCls && class_getInstanceMethod(tabBarCls, @selector(layoutSubviews))) {
            %init(DHFSTabBar, AWENormalModeTabBar = tabBarCls);
            gDHTabBarHookInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ⑤附：详情页评论底栏背景。输入背景和协调器各自检查、独立安装。
    gDHDetailBarSeenViews = [NSHashTable weakObjectsHashTable];
    @try {
        Class inputCls = NSClassFromString(@"AWECommentInputBackgroundView");
        if (inputCls
            && class_getInstanceMethod(inputCls, @selector(didMoveToWindow))
            && class_getInstanceMethod(inputCls, @selector(layoutSubviews))) {
            %init(DHFSDetailBarInput, AWECommentInputBackgroundView = inputCls);
            gDHDetailBarHookInstalled = YES;
        }
    } @catch (NSException *e) {}
    @try {
        Class coordinatorCls = NSClassFromString(@"AWEAwemeDetailBottomBarCoordinator");
        if (coordinatorCls
            && class_getInstanceMethod(coordinatorCls, @selector(updateBottomBarBackgroundViewWithBottomBarView:))
            && class_getInstanceMethod(coordinatorCls, @selector(bottomBarBackgroundView))) {
            %init(DHFSDetailBarCoordinator, AWEAwemeDetailBottomBarCoordinator = coordinatorCls);
            gDHDetailBarHookInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ⑥：进度条底边背景（DKProgressUnderline.xm 原样）。DYKiller
    // 的 %ctor 只在方法存在时装组；缺方法就整组跳过（并记入诊断）。
    @try {
        Class feedCls = NSClassFromString(@"AWEDProgressFeedContainer");
        if (feedCls && [feedCls instancesRespondToSelector:@selector(progressSliderUnderView)]) {
            gDHUnderlineFeeds = [NSHashTable weakObjectsHashTable];
            gDHUnderlineViews = [NSHashTable weakObjectsHashTable];
            %init(DHFSProgressFeed, AWEDProgressFeedContainer = feedCls);
            gDHUnderlineFeedInstalled = YES;
        }
        Class stateCls = NSClassFromString(@"AWEDProgressStateChangeContainer");
        if (stateCls && [stateCls instancesRespondToSelector:@selector(updateProgressSliderUnderView)]
            && [stateCls instancesRespondToSelector:@selector(progressSliderUnderView)]) {
            gDHUnderlineStates = [NSHashTable weakObjectsHashTable];
            %init(DHFSProgressState, AWEDProgressStateChangeContainer = stateCls);
            gDHUnderlineStateInstalled = YES;
        }
    } @catch (NSException *e) {}

    // ⑦：直播预览 HUD 抬升。
    @try {
        Class liveCls = NSClassFromString(@"AWELivePreStream4LayerContainerView");
        if (liveCls && class_getInstanceMethod(liveCls, @selector(layoutSubviews))
            && class_getInstanceMethod(liveCls, @selector(controlContainer))
            && class_getInstanceMethod(liveCls, @selector(bottomContainer))
            && class_getInstanceMethod(liveCls, @selector(bottomDarkWatermark))) {
            gDHLiftLiveViews = [NSHashTable weakObjectsHashTable];
            DHFullscreenRegisterRestore(DHLiftLiveRestore);
            %init(DHFSLiveChrome, AWELivePreStream4LayerContainerView = liveCls);
            gDHLiftLiveHookInstalled = YES;
        }
    } @catch (NSException *e) {}
}

// 未移植（不在方案 5 环节内，需另立项再搬）：
// - DKVideoPageChrome.xm 的背景延伸（AWEPlayVideoViewController setPlayerBackgroundView /
//   updatePlayerBackgroundViewIfNeededWhenLandscape / viewDidLayoutSubviews）、图文
//   （RichContentContainerViewController、AWEKnowledgeGradientView、AWEStoryContainerCollectionView）、
//   评论态顶部黑遮罩同步
//   （AWEPlayInteractionViewController viewDidLayoutSubviews 里的 DKHUDStatusBarCoverSync）、
//   底部压暗渐变（AWEDPlayerComponentInteraction、AWEGradientView）。
// - DKVideoPadFeedTable.xm（iPad 推荐页行高）与 DKFeedCardHooks/DKNativeFeedCardHooks。
// - DKVideoGeometry.xm 里与评论冻结（DKCommentFreezeOn）相关的分支：DH 没有评论冻结开关，
//   已按“仅全屏”裁剪；DKTabBarBackdrop.xm 的玻璃底栏接管分支（DKGlassTabBarActive）同理略去。
