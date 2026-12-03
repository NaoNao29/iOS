#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <objc/runtime.h>
#import <objc/message.h>

// DouyinHelper v1.2 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
// v1.2 fixes: (A) DHApplySortToViewModel now merges new sections from
// the current array into dhOriginalSections before reordering, so a
// new page loaded via replace/setter can never be truncated back to
// the old (smaller) original array; (B) DHApplyCurrentSort no longer
// relies on KVC for "viewModel" — the VM seen by DHApplySortToViewModel
// is remembered (dhCurrentVM) and ivar fallbacks are tried, with a
// 0.3s retry when the VM is not reachable yet; (C/D) settings footer
// and share buttons: see DHInstallSettingsFooter / DHApplyShareButtons;
// (E) built-in diagnosis: a small draggable floating "诊" button on
// the home page opens a runtime diagnosis report with a Copy button
// (no ClassInspector needed, no diagnostic popups); (C) settings page
// is AWESettingsTableViewController, footer stacked over the native
// version footer instead of replacing it; (D) share buttons found by
// walking the whole panel view + re-applied after
// updateSendButtonWithSelectdCount:.
// v1.1 fixes (DIAGNOSIS_v1.md §5 P0/P1): %ctor with NSLog class checks;
// sort button defaults to visible when the tab is unknown and is
// positioned only after layout; share buttons found by walking
// bottomButtonView subviews, not only bottomButtons; settings footer
// finds the UITableView by walking the view hierarchy and is
// re-installed after viewDidAppear + 0.5s; sort gate relaxed and
// bdv_replaceBySectionViewModels:sync: / setSectionViewModelsArray:
// are hooked too (both confirmed in AWEBaseListViewModel.h).
// 1. Comment sort: sort button on the comment panel top row, 5 modes,
//    persisted, re-applied on new pages.
// 2. Share: hide "建群并发送", widen "分别发送" to full width.
// 3. Four-zone gestures: 4 zones x double-tap/long-press = 8 mappings.
// 4. All switches live together in Douyin's own Settings page (footer
//    section — see note in DHInstallSettingsFooter: the Swift settings
//    VC has no UITableViewDataSource methods in the static headers, so
//    inserting rows into its data source is UNCONFIRMED; the footer view
//    is the confirmed route).
//
// Rules: every Douyin class is reached via NSClassFromString / %hook only.
// Nothing here shows a diagnostic popup. Anything the runtime cannot
// provide is skipped silently (never crash).

// ---------- forward declarations ----------
static NSString *DHSortMode(void);
static void DHSetSortMode(NSString *mode);
static BOOL DHCommentSortEnabled(void);
static BOOL DHShareHideEnabled(void);
static NSString *DHGestureAction(NSInteger zone, BOOL isLongPress);
static void DHSetGestureAction(NSInteger zone, BOOL isLongPress, NSString *action);
static NSString *DHActionDisplayName(NSString *action);
static NSArray<NSString *> *DHAllActions(void);
static UIWindow *DHKeyWindow(void);
static UIViewController *DHTopViewController(void);
static void DHShowToast(NSString *text);
static id DHValueForKeySafe(id obj, NSString *key);
static id DHIvarValue(id obj, const char *ivarName);
static UIViewController *DHFindViewControllerNamed(NSString *className);
static void DHApplySortToViewModel(id vm);
static void DHInstallSortButton(id innerVC);
static void DHRepositionSortButton(void);
static void DHApplyShareButtons(id vc);
static void DHPerformGestureAction(NSString *action, CGPoint point, UIView *interactionView);
static void DHInstallSettingsFooter(id settingsVC);
static void DHDownloadAweme(id aweme, UIViewController *fromVC);
static void DHLogHookClasses(NSString *when);
static UITableView *DHFindTableView(id vc);
static void DHFindViewsOfClass(UIView *root, Class cls, NSMutableArray *out);
static NSString *DHDiagnosisReport(void);
static void DHInstallDiagButton(void);
static void DHShowDiagnosis(void);

// ---------- minimal Douyin interfaces (only signatures confirmed in the
// static headers under ~/workspace/douyin/*_headers/ — grep-verified) ----------
@interface AWECommentModel : NSObject
@property (nonatomic, strong) NSNumber *diggCount;
@property (nonatomic, assign) BOOL isPin;
@property (nonatomic, strong) NSArray *imageList;
@property (nonatomic, strong) id sticker;
@property (nonatomic, strong) NSArray *decoratedEmojiInfo;
@property (nonatomic, strong) id audioModel;
@end

@interface AWEBaseListViewModel : NSObject
@property (nonatomic, copy) NSArray *sectionViewModelsArray;
- (void)replaceBySectionViewModels:(NSArray *)arg1;
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2;
- (void)bdv_replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2;
- (void)setSectionViewModelsArray:(NSArray *)arg1;
- (void)appendSectionViewModels:(NSArray *)arg1;
- (void)updateBySectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2;
@end

@interface AWEBaseListViewController : UIViewController
@property (nonatomic, strong) AWEBaseListViewModel *viewModel;
@end

@interface AWEAwemeModel : NSObject
@property (nonatomic, strong) id video;
@property (nonatomic, copy) NSString *shareURL;
@property (nonatomic, assign) BOOL preventDownload;
@property (nonatomic, assign) BOOL userFavorited;
@end

@interface AWEVideoModel : NSObject
@property (nonatomic, strong) id playURL;
@property (nonatomic, strong) id downloadURL;
@property (nonatomic, strong) NSArray *bitrateModels;
@property (nonatomic, strong) id playBSModel;
@end

@interface AWEURLModel : NSObject
- (NSArray *)URLList;
@end

@interface AWEVideoBSModel : NSObject
@property (nonatomic, strong) NSNumber *bitrate;
@property (nonatomic, strong) id playAddr;
@end

@interface AWEPlayInteractionViewController : UIViewController
@property (nonatomic, strong) AWEAwemeModel *model;
- (void)showCommentPanelWithParams:(id)arg1;
- (void)showSharePanel;
@end

@interface AWEAwemePlayInteractionInteractor : NSObject
@property (nonatomic, strong) AWEAwemeModel *model;
@property (nonatomic, strong) id likeViewModel;
@property (nonatomic, strong) id commentViewModel;
@property (nonatomic, strong) id shareViewModel;
@property (nonatomic, strong) id favoriteViewModel;
@property (nonatomic, strong) id personViewModel;
- (void)onCommentButtonClicked:(id)arg1;
- (void)onShareButtonTapped:(id)arg1;
- (void)onFollowViewClicked:(id)arg1 comletion:(id)arg2;
@end

@interface AWEPlayInteractionLikeElementViewModel : NSObject
- (void)onVideoPlayerViewDoubleClickedAtPoint:(CGPoint)arg1;
@end

@interface AWEPlayInteractionFavoriteElementViewModel : NSObject
- (void)onFavoriteButtonClicked:(id)arg1;
@end

@interface AWEPlayInteractionPersonElementViewModel : NSObject
- (void)enterUserDetailWithEnterMethod:(NSString *)arg1 enterPosition:(NSString *)arg2;
@end

@interface AWEDPlayerViewController : UIViewController
- (void)setMute:(BOOL)arg1;
@end

@interface AWEAwemeDetailTableViewController : UIViewController
- (void)scrollToNextVideo;
- (void)scrollToPriviousVideo:(BOOL)arg1;
@end

@interface AWECommentPanelParams : NSObject
- (id)initWithScene:(NSUInteger)arg1;
@end

@interface AWEAwemeSpeedManager : NSObject
+ (instancetype)shareManager;
@property (nonatomic, assign) double currentSpeedInHomepage;
- (void)adjustCurrentSpeedwithFloatValue:(double)arg1;
@end

// ---------- constants ----------
static NSString *const kDHSortModeDefault = @"default";
static NSString *const kDHSortModeLikes = @"likes";
static NSString *const kDHSortModeImage = @"image";
static NSString *const kDHSortModeEmoji = @"emoji";
static NSString *const kDHSortModeVoice = @"voice";

// ---------- state ----------
static NSArray *dhOriginalSections = nil;
static __weak id dhOriginalVM = nil;
static __weak id dhCurrentVM = nil;
static BOOL dhSortRetryPending = NO;
// ---------- diagnosis state (v1.2 E): what actually happened at runtime ----------
static NSString *dhSeenSettingsVC = nil;
static NSString *dhSeenShareVC = nil;
static NSString *dhSeenCommentInnerVC = nil;
static NSString *dhSeenCommentListVC = nil;
static NSString *dhSeenCommentVM = nil;
static NSInteger dhSortApplyCount = 0;
static NSInteger dhSortWriteCount = 0;
static NSInteger dhShareCandidatesFound = -1;
static BOOL dhSharePairFound = NO;
static NSInteger dhSettingsFooterAttempts = 0;
static BOOL dhSettingsFooterInstalled = NO;
static BOOL dhSettingsTableFound = NO;
static NSString *dhLastSettingsVC = nil;
static __weak UIButton *dhDiagButton = nil;
static __weak id dhCommentListVC = nil;
static __weak id dhInnerVC = nil;
static __weak UIButton *dhSortButton = nil;
// -1 = tab unknown yet: show the button by default (v1.0 hid it when
// currentTab's meaning was unconfirmed). Only hide after a tab switch
// is actually observed.
static NSInteger dhCurrentTabIndex = -1;
static BOOL dhApplyingSort = NO;
static __weak id dhInteractor = nil;
static BOOL dhMuted = NO;
static char kDHShareFramesKey;
static const NSInteger kDHSortButtonTag = 987001;
static const NSInteger kDHFooterTag = 987002;

// ---------- NSUserDefaults ----------
static NSUserDefaults *DHDefaults(void) {
    return [NSUserDefaults standardUserDefaults];
}

static BOOL DHCommentSortEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentSortEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentSortEnabled"];
}

static BOOL DHShareHideEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperHideCreateGroup"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperHideCreateGroup"];
}

static NSString *DHSortMode(void) {
    NSString *m = [DHDefaults() stringForKey:@"DouyinHelperCommentSortMode"];
    return m.length ? m : kDHSortModeDefault;
}

static void DHSetSortMode(NSString *mode) {
    [DHDefaults() setObject:mode forKey:@"DouyinHelperCommentSortMode"];
    [DHDefaults() synchronize];
}

static NSString *DHGestureKey(NSInteger zone, BOOL isLongPress) {
    return [NSString stringWithFormat:@"DouyinHelperGesture_%ld_%@", (long)zone, isLongPress ? @"long" : @"double"];
}

static NSString *DHGestureAction(NSInteger zone, BOOL isLongPress) {
    NSString *a = [DHDefaults() stringForKey:DHGestureKey(zone, isLongPress)];
    return a.length ? a : @"default";
}

static void DHSetGestureAction(NSInteger zone, BOOL isLongPress, NSString *action) {
    [DHDefaults() setObject:action forKey:DHGestureKey(zone, isLongPress)];
    [DHDefaults() synchronize];
}

static NSArray<NSString *> *DHAllActions(void) {
    return @[@"default", @"comment", @"share", @"favorite", @"like", @"follow",
             @"next", @"prev", @"speed", @"mute", @"copylink", @"author", @"download"];
}

static NSString *DHActionDisplayName(NSString *action) {
    static NSDictionary *names = nil;
    if (!names) {
        names = @{
            @"default": @"默认", @"comment": @"打开评论", @"share": @"打开分享",
            @"favorite": @"收藏", @"like": @"点赞", @"follow": @"关注",
            @"next": @"下一条", @"prev": @"上一条", @"speed": @"倍速切换",
            @"mute": @"静音", @"copylink": @"复制链接", @"author": @"打开作者主页",
            @"download": @"强行下载视频"
        };
    }
    NSString *n = names[action];
    return n ? n : @"默认";
}

static NSString *DHSortModeDisplayName(NSString *mode) {
    if ([mode isEqualToString:kDHSortModeLikes]) return @"点赞数高的";
    if ([mode isEqualToString:kDHSortModeImage]) return @"图片";
    if ([mode isEqualToString:kDHSortModeEmoji]) return @"表情";
    if ([mode isEqualToString:kDHSortModeVoice]) return @"语音";
    return @"抖音默认";
}

// ---------- runtime helpers ----------
static id DHValueForKeySafe(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

static id DHIvarValue(id obj, const char *ivarName) {
    if (!obj || !ivarName) return nil;
    Class cls = object_getClass(obj);
    while (cls) {
        Ivar ivar = class_getInstanceVariable(cls, ivarName);
        if (ivar) return object_getIvar(obj, ivar);
        cls = class_getSuperclass(cls);
    }
    return nil;
}

// v1.1 P0: log, for each of the 12 hook targets, whether the class is
// registered in the runtime at all. A nil here means Logos %hook for
// that class silently installed nothing (e.g. its framework had not
// been loaded yet when the tweak was initialised).
static NSArray<NSString *> *DHHookTargetNames(void) {
    static NSArray<NSString *> *names = nil;
    if (!names) {
        names = @[
            @"_TtC28AWECommentPanelListSwiftImpl21CommentViewController",
            @"_TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController",
            @"AWECommentContainerViewController",
            @"AWEBaseListViewModel",
            @"_TtC19AWECommentSwiftImpl27AWECommentBaseListViewModel",
            @"AWEIMShareContactListViewController",
            @"AWEAwemePlayInteractionInteractor",
            @"AWEDPlayerInteractionView",
            @"AWEPlayInteractionSpeedController",
            @"AWEPlayInteractionLongPressPanelController",
            @"AWESettingsTableViewController",
            @"_TtC7FlowKit24AppSettingViewController"
        ];
    }
    return names;
}

static void DHLogHookClasses(NSString *when) {
    for (NSString *name in DHHookTargetNames()) {
        Class cls = objc_getClass([name UTF8String]);
        NSLog(@"[DouyinHelper] %@ class %@ = %@", when, name, cls ? @"found" : @"MISSING");
    }
}

// ---------- built-in diagnosis report (v1.2 E) ----------
// Everything the user used to need ClassInspector for, collected by
// the plugin itself. Shown only when the floating "诊" button is
// tapped; the Copy button puts the whole report on the clipboard.
static NSString *DHDiagnosisReport(void) {
    NSMutableString *r = [NSMutableString string];
    NSString *dv = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    [r appendFormat:@"DouyinHelper 诊断报告\n抖音版本: %@\n插件版本: v1.2\n\n", dv ?: @"?"];
    [r appendString:@"【目标类（运行时）】\n"];
    for (NSString *name in DHHookTargetNames()) {
        Class cls = objc_getClass([name UTF8String]);
        [r appendFormat:@"%@: %@\n", name, cls ? @"found" : @"MISSING"];
    }
    [r appendString:@"\n【实际打开过的页面（真实运行时类名）】\n"];
    [r appendFormat:@"设置页: %@\n", dhSeenSettingsVC ?: @"（未打开过）"];
    [r appendFormat:@"分享面板: %@\n", dhSeenShareVC ?: @"（未打开过）"];
    [r appendFormat:@"评论面板顶部: %@\n", dhSeenCommentInnerVC ?: @"（未打开过）"];
    [r appendFormat:@"评论列表: %@\n", dhSeenCommentListVC ?: @"（未打开过）"];
    [r appendFormat:@"评论列表 VM: %@\n", dhSeenCommentVM ?: @"（未见过）"];
    [r appendString:@"\n【评论排序】\n"];
    NSUInteger curCount = 0;
    if (dhCurrentVM && [dhCurrentVM respondsToSelector:@selector(sectionViewModelsArray)]) {
        curCount = [[dhCurrentVM sectionViewModelsArray] count];
    }
    [r appendFormat:@"开关: %@\n当前档位: %@（%@）\n应用次数: %ld\n写回次数: %ld\n原始列表数: %lu\n当前列表数: %lu\n",
        DHCommentSortEnabled() ? @"开" : @"关",
        DHSortModeDisplayName(DHSortMode()), DHSortMode(),
        (long)dhSortApplyCount, (long)dhSortWriteCount,
        (unsigned long)(dhOriginalSections ? dhOriginalSections.count : 0),
        (unsigned long)curCount];
    [r appendString:@"\n【分享】\n"];
    [r appendFormat:@"开关（隐藏建群）: %@\n找到的按钮数: %ld\n建群+分别配对: %@\n",
        DHShareHideEnabled() ? @"开" : @"关",
        (long)dhShareCandidatesFound,
        dhSharePairFound ? @"是" : @"否"];
    [r appendString:@"\n【设置页 footer】\n"];
    [r appendFormat:@"尝试次数: %ld\n装上: %@\n找到 UITableView: %@\n最后的设置页类: %@\n",
        (long)dhSettingsFooterAttempts,
        dhSettingsFooterInstalled ? @"是" : @"否",
        dhSettingsTableFound ? @"是" : @"否",
        dhLastSettingsVC ?: @"（未打开过）"];
    [r appendString:@"\n【四区手势（当前配置）】\n"];
    for (NSInteger zone = 1; zone <= 4; zone++) {
        [r appendFormat:@"%ld区 双击: %@ / 长按: %@\n", (long)zone,
            DHActionDisplayName(DHGestureAction(zone, NO)),
            DHActionDisplayName(DHGestureAction(zone, YES))];
    }
    return [r copy];
}

// Find a UITableView under a view controller without relying on KVC:
// Swift stored properties do not always answer valueForKey:.
static void DHFindViewsOfClass(UIView *root, Class cls, NSMutableArray *out) {
    if (!root || !cls) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) DHFindViewsOfClass(sub, cls, out);
}

static UITableView *DHFindTableView(id vc) {
    if (!vc) return nil;
    // 1) KVC / ivar, as before — cheap when it works.
    id tv = DHValueForKeySafe(vc, @"tableView");
    if ([tv isKindOfClass:[UITableView class]]) return tv;
    tv = DHIvarValue(vc, "tableView");
    if ([tv isKindOfClass:[UITableView class]]) return tv;
    // 2) Walk the view hierarchy (v1.1: the reliable route for Swift VCs).
    UIView *rootView = nil;
    if ([vc respondsToSelector:@selector(view)]) {
        @try { rootView = [vc view]; } @catch (NSException *e) { rootView = nil; }
    }
    if ([rootView isKindOfClass:[UIView class]]) {
        NSMutableArray *found = [NSMutableArray array];
        DHFindViewsOfClass(rootView, [UITableView class], found);
        if (found.count) return found[0];
    }
    return nil;
}

static UIWindow *DHKeyWindow(void) {
    UIWindow *found = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) return w;
            if (!found) found = w;
        }
    }
    return found;
}

static UIViewController *DHTopViewController(void) {
    UIViewController *vc = DHKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) vc = ((UINavigationController *)vc).visibleViewController;
    if ([vc isKindOfClass:[UITabBarController class]]) vc = ((UITabBarController *)vc).selectedViewController;
    return vc;
}

static UIViewController *DHFindVC(UIViewController *root, NSString *className) {
    if (!root) return nil;
    if ([NSStringFromClass([root class]) isEqualToString:className]) return root;
    for (UIViewController *child in root.childViewControllers) {
        UIViewController *found = DHFindVC(child, className);
        if (found) return found;
    }
    if (root.presentedViewController) {
        UIViewController *found = DHFindVC(root.presentedViewController, className);
        if (found) return found;
    }
    return nil;
}

static UIViewController *DHFindViewControllerNamed(NSString *className) {
    return DHFindVC(DHKeyWindow().rootViewController, className);
}

static void DHShowToast(NSString *text) {
    if (!text.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = DHKeyWindow();
        if (!win) return;
        UILabel *label = [[UILabel alloc] init];
        label.text = text;
        label.textColor = [UIColor whiteColor];
        label.backgroundColor = [UIColor colorWithWhite:0 alpha:0.8];
        label.font = [UIFont systemFontOfSize:14];
        label.textAlignment = NSTextAlignmentCenter;
        label.layer.cornerRadius = 8;
        label.clipsToBounds = YES;
        CGSize size = [text sizeWithAttributes:@{NSFontAttributeName: label.font}];
        CGFloat w = MIN(size.width + 32, win.bounds.size.width - 40);
        label.frame = CGRectMake((win.bounds.size.width - w) / 2, win.bounds.size.height - 160, w, 36);
        label.alpha = 0;
        [win addSubview:label];
        [UIView animateWithDuration:0.25 animations:^{
            label.alpha = 1;
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:0.3 delay:1.6 options:0 animations:^{
                label.alpha = 0;
            } completion:^(BOOL done) { [label removeFromSuperview]; }];
        }];
    });
}

// ---------- built-in diagnosis floating button (v1.2 E) ----------
// Small (44pt) draggable "诊" button on the key window. Tap opens the
// diagnosis report; the report's Copy button puts the whole text on
// the clipboard. Nothing is shown automatically, no diagnostic popup.
@interface DHDiagHelper : NSObject
- (void)diagButtonTapped:(UIButton *)sender;
- (void)diagButtonPanned:(UIPanGestureRecognizer *)pan;
@end

@implementation DHDiagHelper

- (void)diagButtonTapped:(UIButton *)sender {
    DHShowDiagnosis();
}

- (void)diagButtonPanned:(UIPanGestureRecognizer *)pan {
    UIButton *btn = dhDiagButton;
    if (!btn || !btn.superview) return;
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [pan translationInView:btn.superview];
        CGPoint c = btn.center;
        c.x += t.x;
        c.y += t.y;
        CGSize s = btn.superview.bounds.size;
        c.x = MAX(26, MIN(s.width - 26, c.x));
        c.y = MAX(26, MIN(s.height - 26, c.y));
        btn.center = c;
        [pan setTranslation:CGPointZero inView:btn.superview];
    }
}

@end

static DHDiagHelper *DHDiagHelperShared(void) {
    static DHDiagHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHDiagHelper alloc] init]; });
    return helper;
}

static void DHInstallDiagButton(void) {
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    if (dhDiagButton && dhDiagButton.superview) {
        if (dhDiagButton.window != win) {
            [dhDiagButton removeFromSuperview];
            [win addSubview:dhDiagButton];
        }
        [win bringSubviewToFront:dhDiagButton];
        return;
    }
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(win.bounds.size.width - 60, 200, 44, 44);
    btn.layer.cornerRadius = 22;
    btn.clipsToBounds = YES;
    btn.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.65];
    [btn setTitle:@"诊" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [btn addTarget:DHDiagHelperShared() action:@selector(diagButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:DHDiagHelperShared() action:@selector(diagButtonPanned:)];
    [btn addGestureRecognizer:pan];
    [win addSubview:btn];
    dhDiagButton = btn;
}

// ---------- download helper (strong download) ----------
@interface DHDownloadHelper : NSObject
- (void)downloadAweme:(id)aweme fromViewController:(UIViewController *)fromVC;
- (void)video:(NSString *)videoPath didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo;
@end

@implementation DHDownloadHelper

- (void)downloadAweme:(id)aweme fromViewController:(UIViewController *)fromVC {
    id video = DHValueForKeySafe(aweme, @"video");
    if (!video) { DHShowToast(@"拿不到视频地址"); return; }
    // Best quality first: highest-bitrate playAddr, then official
    // downloadURL, then the playURL the player is using.
    NSString *urlString = nil;
    NSArray *bitrateModels = DHValueForKeySafe(video, @"bitrateModels");
    NSNumber *bestBitrate = nil;
    id bestModel = nil;
    for (id bm in bitrateModels) {
        NSNumber *br = DHValueForKeySafe(bm, @"bitrate");
        if ([br isKindOfClass:[NSNumber class]] && (!bestBitrate || [br longLongValue] > [bestBitrate longLongValue])) {
            bestBitrate = br;
            bestModel = bm;
        }
    }
    if (bestModel) {
        id playAddr = DHValueForKeySafe(bestModel, @"playAddr");
        urlString = [[playAddr valueForKey:@"URLList"] firstObject];
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        id downloadURL = DHValueForKeySafe(video, @"downloadURL");
        urlString = [[downloadURL valueForKey:@"URLList"] firstObject];
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        id playURL = DHValueForKeySafe(video, @"playURL");
        urlString = [[playURL valueForKey:@"URLList"] firstObject];
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        DHShowToast(@"拿不到视频地址");
        return;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { DHShowToast(@"视频地址无效"); return; }
    DHShowToast(@"开始下载视频…");
    NSURLSession *session = [NSURLSession sharedSession];
    NSURLSessionDownloadTask *task = [session downloadTaskWithURL:url completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        if (error || !location) {
            DHShowToast(@"下载失败");
            return;
        }
        NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"douyinhelper_%lld.mp4", (long long)[[NSDate date] timeIntervalSince1970]]];
        NSError *moveError = nil;
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
        if (![[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:tmpPath] error:&moveError]) {
            DHShowToast(@"保存失败");
            return;
        }
        UISaveVideoAtPathToSavedPhotosAlbum(tmpPath, self, @selector(video:didFinishSavingWithError:contextInfo:), NULL);
    }];
    [task resume];
}

- (void)video:(NSString *)videoPath didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    if (error) {
        DHShowToast(@"保存到相册失败");
    } else {
        DHShowToast(@"已保存到相册");
        [[NSFileManager defaultManager] removeItemAtPath:videoPath error:nil];
    }
}

@end

static DHDownloadHelper *DHDownloadHelperShared(void) {
    static DHDownloadHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHDownloadHelper alloc] init]; });
    return helper;
}

static void DHDownloadAweme(id aweme, UIViewController *fromVC) {
    if (!aweme) return;
    BOOL prevent = [DHValueForKeySafe(aweme, @"preventDownload") boolValue];
    if (!prevent) {
        [DHDownloadHelperShared() downloadAweme:aweme fromViewController:fromVC];
        return;
    }
    // Author set preventDownload: confirm once before forcing the download.
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"强行下载"
        message:@"该视频作者设置了禁止下载，仍要下载到相册吗？"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"仍要下载" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [DHDownloadHelperShared() downloadAweme:aweme fromViewController:fromVC];
    }]];
    UIViewController *vc = fromVC ?: DHTopViewController();
    [vc presentViewController:alert animated:YES completion:nil];
}

// ---------- comment sort ----------
// Section view model -> AWECommentModel. The ivar exists but has no
// getter in the headers, so read the ivar (walk superclasses), KVC fallback.
static id DHCommentModelFromSectionVM(id sectionVM) {
    if (!sectionVM) return nil;
    id model = DHIvarValue(sectionVM, "commentModel");
    if (!model) model = DHValueForKeySafe(sectionVM, @"commentModel");
    if (!model) return nil;
    // Must look like a comment model: it answers diggCount.
    if (![model respondsToSelector:@selector(diggCount)]) return nil;
    return model;
}

static BOOL DHCommentMatchesMode(id model, NSString *mode) {
    if ([mode isEqualToString:kDHSortModeImage]) {
        return [DHValueForKeySafe(model, @"imageList") count] > 0;
    }
    if ([mode isEqualToString:kDHSortModeEmoji]) {
        return DHValueForKeySafe(model, @"sticker") != nil ||
               [DHValueForKeySafe(model, @"decoratedEmojiInfo") count] > 0;
    }
    if ([mode isEqualToString:kDHSortModeVoice]) {
        return DHValueForKeySafe(model, @"audioModel") != nil;
    }
    return YES;
}

// Rebuild the section array: non-comment sections stay in place; comment
// sections are replaced, in order, by the sorted/filtered comment sections.
static NSArray *DHReorderedSections(NSArray *original, NSString *mode) {
    NSMutableArray *commentVMs = [NSMutableArray array];
    for (id vm in original) {
        if (DHCommentModelFromSectionVM(vm)) [commentVMs addObject:vm];
    }
    NSArray *ordered = commentVMs;
    if ([mode isEqualToString:kDHSortModeLikes]) {
        ordered = [commentVMs sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            id ma = DHCommentModelFromSectionVM(a);
            id mb = DHCommentModelFromSectionVM(b);
            BOOL pa = [DHValueForKeySafe(ma, @"isPin") boolValue];
            BOOL pb = [DHValueForKeySafe(mb, @"isPin") boolValue];
            if (pa != pb) return pa ? NSOrderedAscending : NSOrderedDescending;
            long long da = [DHValueForKeySafe(ma, @"diggCount") longLongValue];
            long long db = [DHValueForKeySafe(mb, @"diggCount") longLongValue];
            if (da != db) return da > db ? NSOrderedAscending : NSOrderedDescending;
            return NSOrderedSame;
        }];
    } else if (![mode isEqualToString:kDHSortModeDefault]) {
        NSMutableArray *filtered = [NSMutableArray array];
        for (id vm in commentVMs) {
            if (DHCommentMatchesMode(DHCommentModelFromSectionVM(vm), mode)) [filtered addObject:vm];
        }
        ordered = filtered;
    }
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger idx = 0;
    for (id vm in original) {
        if (DHCommentModelFromSectionVM(vm)) {
            if (idx < ordered.count) [result addObject:ordered[idx++]];
            // else: filtered out, drop this slot
        } else {
            [result addObject:vm];
        }
    }
    return [result copy];
}

static BOOL DHIsCommentViewModel(id vm) {
    if (!vm) return NO;
    Class baseCls = NSClassFromString(@"AWEBaseListViewModel");
    if (baseCls && ![vm isKindOfClass:baseCls]) return NO;
    // v1.1: do NOT require the exact Swift class name. Accept the
    // comment list's own view model, a previously-seen one, or any
    // AWEBaseListViewModel subclass whose class name mentions Comment.
    id listVM = dhCommentListVC ? DHValueForKeySafe(dhCommentListVC, @"viewModel") : nil;
    if (!listVM && dhCommentListVC) listVM = DHIvarValue(dhCommentListVC, "viewModel");
    if (!listVM && dhCommentListVC) listVM = DHIvarValue(dhCommentListVC, "_viewModel");
    if (listVM == vm || dhOriginalVM == vm || dhCurrentVM == vm) return YES;
    NSString *name = NSStringFromClass([vm class]);
    if ([name containsString:@"Comment"]) return YES;
    return NO;
}

static void DHApplySortToViewModel(id vm) {
    if (!vm || ![vm respondsToSelector:@selector(sectionViewModelsArray)]) return;
    // AWEBaseListViewModel is shared by many lists — only ever touch the
    // comment panel's view model (see DHIsCommentViewModel).
    if (!DHIsCommentViewModel(vm)) return;
    // v1.2 (B): remember the VM the first time we see it, so switching
    // the sort mode later does not depend on KVC reaching "viewModel"
    // on the (Swift) list view controller.
    dhCurrentVM = vm;
    dhSeenCommentVM = [NSStringFromClass([vm class]) copy];
    dhSortApplyCount++;
    NSLog(@"[DouyinHelper] apply sort mode=%@ vm=%@", DHSortMode(), NSStringFromClass([vm class]));
    NSArray *current = [vm sectionViewModelsArray];
    if (!current) return;
    if (dhOriginalVM != vm) {
        dhOriginalVM = vm;
        dhOriginalSections = [current copy];
    } else if (dhOriginalSections) {
        // v1.2 (A): a new page may arrive via replaceBySectionViewModels: /
        // setSectionViewModelsArray: with a LARGER current array. The old
        // code kept the first-seen (smaller) dhOriginalSections and
        // wrote it back, truncating the list and dropping the new
        // comments. Merge any sections in current that are not in the
        // original yet, in current order, before reordering. Never
        // shrink dhOriginalSections here: current may itself be our
        // own filtered/reordered output, which is legitimately shorter.
        BOOL grew = NO;
        NSMutableArray *merged = [dhOriginalSections mutableCopy];
        for (id item in current) {
            if (![merged containsObject:item]) {
                [merged addObject:item];
                grew = YES;
            }
        }
        if (grew) dhOriginalSections = [merged copy];
    }
    if (!DHCommentSortEnabled()) {
        if (dhOriginalVM == vm && dhOriginalSections) {
            if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
                dhApplyingSort = YES;
                dhSortWriteCount++; @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
                dhApplyingSort = NO;
            }
        }
        return;
    }
    NSString *mode = DHSortMode();
    if ([mode isEqualToString:kDHSortModeDefault]) {
        if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
            dhApplyingSort = YES;
            dhSortWriteCount++; @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
            dhApplyingSort = NO;
        }
        return;
    }
    NSArray *reordered = DHReorderedSections(dhOriginalSections, mode);
    // v1.2 (A) safety: in likes mode nothing is filtered, so the
    // written-back array must contain exactly as many comment sections
    // as dhOriginalSections does. If it does not, do not write it back.
    if ([mode isEqualToString:kDHSortModeLikes]) {
        NSUInteger want = 0, got = 0;
        for (id item in dhOriginalSections) if (DHCommentModelFromSectionVM(item)) want++;
        for (id item in reordered) if (DHCommentModelFromSectionVM(item)) got++;
        if (got != want) {
            NSLog(@"[DouyinHelper] likes reorder count mismatch want=%lu got=%lu, skipping write-back", (unsigned long)want, (unsigned long)got);
            return;
        }
    }
    if (![reordered isEqualToArray:current] && !dhApplyingSort) {
        dhApplyingSort = YES;
        dhSortWriteCount++; @try { [vm replaceBySectionViewModels:reordered]; } @catch (NSException *e) {}
        dhApplyingSort = NO;
    }
}

static void DHApplyCurrentSort(void) {
    // v1.2 (B): KVC for "viewModel" on the Swift list VC may not work,
    // so try in order: KVC, ivars, the VM remembered by
    // DHApplySortToViewModel, then the original VM. If nothing is
    // reachable yet, retry once after 0.3s.
    id vm = nil;
    id listVC = dhCommentListVC;
    if (listVC) {
        vm = DHValueForKeySafe(listVC, @"viewModel");
        if (!vm) vm = DHIvarValue(listVC, "viewModel");
        if (!vm) vm = DHIvarValue(listVC, "_viewModel");
    }
    if (!vm) vm = dhCurrentVM;
    if (!vm) vm = dhOriginalVM;
    if (vm) {
        DHApplySortToViewModel(vm);
        return;
    }
    if (!dhSortRetryPending) {
        dhSortRetryPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            dhSortRetryPending = NO;
            DHApplyCurrentSort();
        });
    }
}

// ---------- sort button on the comment panel top row ----------
@interface DHSortHelper : NSObject
- (void)sortButtonTapped:(UIButton *)sender;
- (void)commentSwitchChanged:(UISwitch *)sender;
- (void)shareSwitchChanged:(UISwitch *)sender;
@end

@implementation DHSortHelper

- (void)sortButtonTapped:(UIButton *)sender {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"评论排序"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *modes = @[kDHSortModeLikes, kDHSortModeImage, kDHSortModeEmoji, kDHSortModeVoice, kDHSortModeDefault];
    NSString *current = DHSortMode();
    for (NSString *mode in modes) {
        NSString *title = DHSortModeDisplayName(mode);
        if ([mode isEqualToString:current]) title = [@"✓ " stringByAppendingString:title];
        UIAlertAction *action = [UIAlertAction actionWithTitle:title
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                DHSetSortMode(mode);
                DHApplyCurrentSort();
                // v1.2 (B): re-apply 0.3s later in case the first
                // application was swallowed by an in-flight list update.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    DHApplyCurrentSort();
                });
            }];
        [sheet addAction:action];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sender) {
        sheet.popoverPresentationController.sourceView = sender;
        sheet.popoverPresentationController.sourceRect = sender.bounds;
    }
    UIViewController *vc = DHTopViewController();
    [vc presentViewController:sheet animated:YES completion:nil];
}

- (void)commentSwitchChanged:(UISwitch *)sender {
    [DHDefaults() setBool:sender.isOn forKey:@"DouyinHelperCommentSortEnabled"];
    [DHDefaults() synchronize];
    if (!sender.isOn) {
        DHSetSortMode(kDHSortModeDefault);
    }
    DHApplyCurrentSort();
    if (dhSortButton) dhSortButton.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
}

- (void)shareSwitchChanged:(UISwitch *)sender {
    [DHDefaults() setBool:sender.isOn forKey:@"DouyinHelperHideCreateGroup"];
    [DHDefaults() synchronize];
}

@end

static DHSortHelper *DHSortHelperShared(void) {
    static DHSortHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHSortHelper alloc] init]; });
    return helper;
}

static void DHCollectButtons(UIView *view, NSMutableArray<UIButton *> *out) {
    if (!view) return;
    if ([view isKindOfClass:[UIButton class]]) [out addObject:(UIButton *)view];
    for (UIView *sub in view.subviews) DHCollectButtons(sub, out);
}

// Find the top-row close (X) button, but only trust it once it has a
// real (non-zero) laid-out frame. v1.0 read frames in viewDidLoad,
// when they are still 0, and could place the button off-screen.
static UIButton *DHFindCloseButton(UIView *rootView) {
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    DHCollectButtons(rootView, buttons);
    UIButton *closeBtn = nil;
    for (UIButton *b in buttons) {
        if (b.tag == kDHSortButtonTag) continue;
        if (b.frame.size.width <= 0 || b.frame.size.height <= 0) continue;
        if (b.frame.origin.y > 120 || b.frame.size.height > 80) continue;
        if (!closeBtn || b.frame.origin.x > closeBtn.frame.origin.x) closeBtn = b;
    }
    return closeBtn;
}

static void DHInstallSortButton(id innerVC) {
    if (!innerVC) return;
    dhInnerVC = innerVC;
    UIView *rootView = nil;
    if ([innerVC respondsToSelector:@selector(view)]) {
        @try { rootView = [innerVC view]; } @catch (NSException *e) { rootView = nil; }
    }
    if (![rootView isKindOfClass:[UIView class]]) {
        rootView = DHValueForKeySafe(innerVC, @"view");
    }
    if (![rootView isKindOfClass:[UIView class]]) return;
    // Already installed in this hierarchy?
    if ([rootView viewWithTag:kDHSortButtonTag]) {
        dhSortButton = (UIButton *)[rootView viewWithTag:kDHSortButtonTag];
        return;
    }
    UIButton *sortBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    sortBtn.tag = kDHSortButtonTag;
    [sortBtn setTitle:@"排序" forState:UIControlStateNormal];
    sortBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [sortBtn setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
    [sortBtn addTarget:DHSortHelperShared() action:@selector(sortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    // v1.1: install in a visible fallback spot FIRST (top row, right
    // side), then let DHRepositionSortButton move it next to the close
    // button once layout has produced real frames.
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    sortBtn.frame = CGRectMake(w - 128, 8, 64, 32);
    [rootView addSubview:sortBtn];
    dhSortButton = sortBtn;
    // Unknown tab = show the button (v1.0 hid it when currentTab's
    // meaning was unconfirmed). Log currentTab for diagnosis only.
    sortBtn.hidden = !DHCommentSortEnabled();
    if ([innerVC respondsToSelector:@selector(currentTab)]) {
        @try {
            NSUInteger tab = (NSUInteger)[innerVC performSelector:@selector(currentTab)];
            NSLog(@"[DouyinHelper] comment currentTab=%lu", (unsigned long)tab);
        } @catch (NSException *e) {}
    }
    NSLog(@"[DouyinHelper] sort button installed in %@", NSStringFromClass([innerVC class]));
    DHRepositionSortButton();
}

static void DHRepositionSortButton(void) {
    UIButton *sortBtn = dhSortButton;
    id innerVC = dhInnerVC;
    if (!sortBtn || !innerVC) return;
    UIView *rootView = nil;
    if ([innerVC respondsToSelector:@selector(view)]) {
        @try { rootView = [innerVC view]; } @catch (NSException *e) { rootView = nil; }
    }
    if (![rootView isKindOfClass:[UIView class]]) return;
    if (![sortBtn isDescendantOfView:rootView]) return;
    // Always keep it visible in the top row if we cannot find the
    // close button yet — never leave it at a 0 frame or off-screen.
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    UIButton *closeBtn = DHFindCloseButton(rootView);
    if (closeBtn && closeBtn.superview == sortBtn.superview &&
        closeBtn.frame.size.width > 0) {
        CGRect f = closeBtn.frame;
        sortBtn.frame = CGRectMake(CGRectGetMinX(f) - 8 - 64, f.origin.y, 64, f.size.height);
    } else if (closeBtn && closeBtn.superview) {
        // Close button lives in another container: place ours just left
        // of it in that container's coordinates if we share a parent,
        // otherwise fall back to the top-right of our own superview.
        CGRect f = [closeBtn.superview convertRect:closeBtn.frame toView:sortBtn.superview];
        if (f.size.width > 0) {
            sortBtn.frame = CGRectMake(CGRectGetMinX(f) - 8 - 64, f.origin.y, 64, f.size.height);
        } else {
            sortBtn.frame = CGRectMake(w - 128, 8, 64, 32);
        }
    } else {
        sortBtn.frame = CGRectMake(w - 128, 8, 64, 32);
    }
    sortBtn.hidden = !DHCommentSortEnabled() || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
}

// ---------- share: hide "建群并发送", widen "分别发送" ----------
// Title of a button-like view: UIButton title, or the text of a UILabel
// inside it (the Swift side may build the buttons as plain views).
static NSString *DHButtonTitle(UIView *v) {
    if ([v isKindOfClass:[UIButton class]]) {
        NSString *t = [(UIButton *)v currentTitle];
        if (t.length) return t;
        t = [(UIButton *)v titleForState:UIControlStateNormal];
        if (t.length) return t;
    }
    NSMutableArray *labels = [NSMutableArray array];
    DHFindViewsOfClass(v, [UILabel class], labels);
    for (UILabel *l in labels) {
        if (l.text.length) return l.text;
    }
    return nil;
}

static void DHCollectButtonViews(UIView *root, NSMutableArray<UIView *> *out) {
    if (!root) return;
    if ([root isKindOfClass:[UIButton class]]) {
        [out addObject:root];
        return; // do not descend into a button's internals
    }
    NSString *title = DHButtonTitle(root);
    if ([title isEqualToString:@"建群并发送"] || [title isEqualToString:@"分别发送"]) {
        [out addObject:root];
        return;
    }
    for (UIView *sub in root.subviews) DHCollectButtonViews(sub, out);
}

static void DHApplyShareButtons(id vc) {
    if (!vc) return;
    dhSeenShareVC = [NSStringFromClass([vc class]) copy];
    // v1.2 (D): confirmed by SHARE_CHECK_v12.md — the panel IS
    // AWEIMShareContactListViewController and the buttons are held by
    // its setupSendArea/bottomButtons, so walk the WHOLE panel view
    // (not only bottomButtonView) and find the buttons by title.
    UIView *vcView = nil;
    if ([vc respondsToSelector:@selector(view)]) {
        @try { vcView = [vc view]; } @catch (NSException *e) { vcView = nil; }
    }
    UIView *container = DHValueForKeySafe(vc, @"bottomButtonView");
    if (![container isKindOfClass:[UIView class]]) container = DHIvarValue(vc, "_bottomButtonView");
    if (![container isKindOfClass:[UIView class]]) container = vcView;
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    NSArray *buttons = DHValueForKeySafe(vc, @"bottomButtons");
    if ([buttons isKindOfClass:[NSArray class]]) {
        for (id b in buttons) {
            if ([b isKindOfClass:[UIView class]] && ![candidates containsObject:b]) [candidates addObject:b];
        }
    }
    if ([container isKindOfClass:[UIView class]]) DHCollectButtonViews(container, candidates);
    if ([vcView isKindOfClass:[UIView class]]) DHCollectButtonViews(vcView, candidates);
    dhShareCandidatesFound = (NSInteger)candidates.count;
    dhSharePairFound = NO;
    if (candidates.count == 0) {
        NSLog(@"[DouyinHelper] share: no bottom buttons found");
        return;
    }
    if (![container isKindOfClass:[UIView class]]) container = candidates[0].superview;
    UIView *createGroupBtn = nil;
    UIView *sendBtn = nil;
    for (UIView *b in candidates) {
        NSString *title = DHButtonTitle(b);
        if ([title isEqualToString:@"建群并发送"]) createGroupBtn = b;
        else if ([title isEqualToString:@"分别发送"]) sendBtn = b;
    }
    // Remember original frames once, so turning the switch off restores
    // them — only for the identified pair, never for unrelated buttons
    // (contact avatars etc. also live in this view and scroll around).
    NSMutableDictionary *saved = objc_getAssociatedObject(vc, &kDHShareFramesKey);
    if (!saved) {
        saved = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(vc, &kDHShareFramesKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (createGroupBtn) saved[[NSValue valueWithNonretainedObject:createGroupBtn]] = [NSValue valueWithCGRect:createGroupBtn.frame];
    if (sendBtn) saved[[NSValue valueWithNonretainedObject:sendBtn]] = [NSValue valueWithCGRect:sendBtn.frame];
    if (!DHShareHideEnabled()) {
        NSMutableArray<UIView *> *pair = [NSMutableArray array];
        if ([createGroupBtn isKindOfClass:[UIView class]]) [pair addObject:createGroupBtn];
        if ([sendBtn isKindOfClass:[UIView class]]) [pair addObject:sendBtn];
        for (UIView *b in pair) {
            NSValue *f = saved[[NSValue valueWithNonretainedObject:b]];
            if (f) b.frame = [f CGRectValue];
            b.hidden = NO;
        }
        return;
    }
    if (!createGroupBtn || !sendBtn) {
        // Fallback: only consider buttons in the bottom strip of the
        // panel (the two send buttons live there); the whole-view walk
        // also collects contact/close buttons, which must never be
        // picked as the pair.
        CGFloat panelH = vcView ? vcView.bounds.size.height : 0;
        NSMutableArray<UIView *> *bottom = [NSMutableArray array];
        for (UIView *b in candidates) {
            if (panelH > 0 && b.frame.origin.y > panelH - 140) [bottom addObject:b];
        }
        NSArray *sorted = [bottom sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            if (a.frame.origin.x < b.frame.origin.x) return NSOrderedAscending;
            if (a.frame.origin.x > b.frame.origin.x) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        if (sorted.count == 2) {
            if (!createGroupBtn) createGroupBtn = sorted[0];
            if (!sendBtn) sendBtn = sorted[sorted.count - 1];
            if (createGroupBtn == sendBtn) { createGroupBtn = nil; sendBtn = nil; }
        }
    }
    if (!createGroupBtn || !sendBtn) {
        NSLog(@"[DouyinHelper] share: found %lu buttons, could not identify pair", (unsigned long)candidates.count);
        return;
    }
    dhSharePairFound = YES;
    NSLog(@"[DouyinHelper] share: hiding '%@', widening '%@'", DHButtonTitle(createGroupBtn), DHButtonTitle(sendBtn));
    createGroupBtn.hidden = YES;
    UIView *parent = sendBtn.superview ?: container;
    CGFloat left = MIN(createGroupBtn.frame.origin.x, sendBtn.frame.origin.x);
    CGFloat right = MAX(CGRectGetMaxX(createGroupBtn.frame), CGRectGetMaxX(sendBtn.frame));
    // If the frames are still 0 (layout not done yet), widen to the
    // parent's full width instead of doing nothing.
    if (right - left <= 0 && parent) {
        left = 0;
        right = parent.bounds.size.width;
    }
    CGRect f = sendBtn.frame;
    f.origin.x = left;
    f.size.width = right - left;
    sendBtn.frame = f;
    // If Auto Layout is in play, widen the send button's width constraint
    // and zero the hidden button's width constraint (best effort).
    @try {
        for (NSLayoutConstraint *c in parent.constraints) {
            if (c.firstItem == sendBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = right - left;
            if (c.firstItem == createGroupBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = 0;
        }
        for (NSLayoutConstraint *c in sendBtn.constraints) {
            if (c.firstAttribute == NSLayoutAttributeWidth) c.constant = right - left;
        }
    } @catch (NSException *e) {}
}

// ---------- four-zone gestures ----------
static NSInteger DHZoneForPoint(CGPoint point, CGSize size) {
    CGFloat midX = size.width / 2;
    CGFloat midY = size.height / 2;
    if (point.x < midX && point.y < midY) return 1;
    if (point.x >= midX && point.y < midY) return 2;
    if (point.x < midX && point.y >= midY) return 3;
    return 4;
}

static BOOL DHPointHitsControl(UIView *view, CGPoint point) {
    UIView *hit = [view hitTest:point withEvent:nil];
    UIView *v = hit;
    while (v && v != view) {
        if ([v isKindOfClass:[UIControl class]]) return YES;
        v = v.superview;
    }
    return [hit isKindOfClass:[UIControl class]];
}

static BOOL DHPanelShowing(void) {
    UIViewController *top = DHTopViewController();
    NSString *name = NSStringFromClass([top class]);
    if ([name containsString:@"Comment"] || [name containsString:@"Share"]) return YES;
    id feedVC = DHFindViewControllerNamed(@"AWEFeedTableViewController");
    if (feedVC && [feedVC respondsToSelector:@selector(isCommentPanelShowing)]) {
        @try {
            BOOL (*msgSendBOOL)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
            if (msgSendBOOL(feedVC, @selector(isCommentPanelShowing))) return YES;
        } @catch (NSException *e) {}
    }
    return NO;
}

static void DHPerformGestureAction(NSString *action, CGPoint point, UIView *interactionView) {
    if ([action isEqualToString:@"default"]) return;
    id aweme = DHValueForKeySafe(interactionView, @"model");
    id interactor = dhInteractor;
    if (interactor) {
        id interactorModel = DHValueForKeySafe(interactor, @"model");
        if (interactorModel && aweme && interactorModel != aweme) interactor = nil;
    }
    if ([action isEqualToString:@"comment"]) {
        if (interactor && [interactor respondsToSelector:@selector(onCommentButtonClicked:)]) {
            @try { [interactor onCommentButtonClicked:nil]; } @catch (NSException *e) {}
            return;
        }
        AWEPlayInteractionViewController *vc = (AWEPlayInteractionViewController *)DHFindViewControllerNamed(@"AWEPlayInteractionViewController");
        if (vc && [vc respondsToSelector:@selector(showCommentPanelWithParams:)]) {
            @try {
                Class paramsCls = NSClassFromString(@"AWECommentPanelParams");
                id params = paramsCls ? [[paramsCls alloc] initWithScene:0] : nil;
                [vc showCommentPanelWithParams:params];
            } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"share"]) {
        if (interactor && [interactor respondsToSelector:@selector(onShareButtonTapped:)]) {
            @try { [interactor onShareButtonTapped:nil]; } @catch (NSException *e) {}
            return;
        }
        AWEPlayInteractionViewController *vc = (AWEPlayInteractionViewController *)DHFindViewControllerNamed(@"AWEPlayInteractionViewController");
        if (vc && [vc respondsToSelector:@selector(showSharePanel)]) {
            @try { [vc showSharePanel]; } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"favorite"]) {
        id favVM = interactor ? DHValueForKeySafe(interactor, @"favoriteViewModel") : nil;
        if (favVM && [favVM respondsToSelector:@selector(onFavoriteButtonClicked:)]) {
            @try { [favVM onFavoriteButtonClicked:nil]; } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"like"]) {
        id likeVM = interactor ? DHValueForKeySafe(interactor, @"likeViewModel") : nil;
        if (likeVM && [likeVM respondsToSelector:@selector(onVideoPlayerViewDoubleClickedAtPoint:)]) {
            @try { [likeVM onVideoPlayerViewDoubleClickedAtPoint:point]; } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"follow"]) {
        if (interactor && [interactor respondsToSelector:@selector(onFollowViewClicked:comletion:)]) {
            @try { [interactor onFollowViewClicked:nil comletion:nil]; } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"next"]) {
        AWEAwemeDetailTableViewController *vc = (AWEAwemeDetailTableViewController *)DHFindViewControllerNamed(@"AWEAwemeDetailTableViewController");
        if (vc && [vc respondsToSelector:@selector(scrollToNextVideo)]) {
            @try { [vc scrollToNextVideo]; } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"prev"]) {
        AWEAwemeDetailTableViewController *vc = (AWEAwemeDetailTableViewController *)DHFindViewControllerNamed(@"AWEAwemeDetailTableViewController");
        if (vc && [vc respondsToSelector:@selector(scrollToPriviousVideo:)]) {
            @try { [vc scrollToPriviousVideo:NO]; } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"speed"]) {
        Class mgrCls = NSClassFromString(@"AWEAwemeSpeedManager");
        if (mgrCls && [mgrCls respondsToSelector:@selector(shareManager)]) {
            @try {
                AWEAwemeSpeedManager *mgr = [mgrCls performSelector:@selector(shareManager)];
                double cur = mgr.currentSpeedInHomepage;
                [mgr adjustCurrentSpeedwithFloatValue:(cur > 1.5 ? 1.0 : 2.0)];
                DHShowToast(cur > 1.5 ? @"倍速：1x" : @"倍速：2x");
            } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"mute"]) {
        id playerVC = DHValueForKeySafe(interactionView, @"viewController");
        if (playerVC && [playerVC respondsToSelector:@selector(setMute:)]) {
            dhMuted = !dhMuted;
            @try { [playerVC setMute:dhMuted]; } @catch (NSException *e) {}
            DHShowToast(dhMuted ? @"已静音" : @"已取消静音");
        }
        return;
    }
    if ([action isEqualToString:@"copylink"]) {
        NSString *url = DHValueForKeySafe(aweme, @"shareURL");
        if ([url isKindOfClass:[NSString class]] && url.length) {
            [UIPasteboard generalPasteboard].string = url;
            DHShowToast(@"链接已复制");
        }
        return;
    }
    if ([action isEqualToString:@"author"]) {
        id personVM = interactor ? DHValueForKeySafe(interactor, @"personViewModel") : nil;
        if (personVM && [personVM respondsToSelector:@selector(enterUserDetailWithEnterMethod:enterPosition:)]) {
            @try { [personVM enterUserDetailWithEnterMethod:@"click" enterPosition:@"author"]; } @catch (NSException *e) {}
        }
        return;
    }
    if ([action isEqualToString:@"download"]) {
        DHDownloadAweme(aweme, DHTopViewController());
        return;
    }
}

// Returns YES if the plugin consumed the gesture (native must not run).
static BOOL DHHandleGesture(UIView *interactionView, UIGestureRecognizer *gesture, BOOL isLongPress) {
    if (!gesture || ![gesture isKindOfClass:[UIGestureRecognizer class]]) return NO;
    if (DHPanelShowing()) return NO;
    CGPoint point = [gesture locationInView:interactionView];
    CGSize size = interactionView.bounds.size;
    if (size.width <= 0 || size.height <= 0) return NO;
    // Bottom strip: progress bar area.
    if (point.y > size.height - 24) return NO;
    // Right-side button column / any real control: never steal its touches.
    if (DHPointHitsControl(interactionView, point)) return NO;
    NSInteger zone = DHZoneForPoint(point, size);
    NSString *action = DHGestureAction(zone, isLongPress);
    if ([action isEqualToString:@"default"]) return NO;
    if (isLongPress && gesture.state != UIGestureRecognizerStateBegan) return YES; // swallow, act once
    DHPerformGestureAction(action, point, interactionView);
    return YES;
}

// ---------- our own settings page (presented from the Settings footer) ----------
@interface DHSettingsViewController : UITableViewController
@end

@implementation DHSettingsViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) self.title = @"DouyinHelper";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
}

- (void)dhDone {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    if (section == 1) return 1;
    return 8;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"评论排序";
    if (section == 1) return @"分享";
    return @"四区手势（双击 / 长按）";
}

- (NSString *)zoneLabel:(NSInteger)row {
    NSInteger zone = row / 2 + 1;
    BOOL isLong = (row % 2) == 1;
    return [NSString stringWithFormat:@"%ld区 %@", (long)zone, isLong ? @"长按" : @"双击"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DHCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"DHCell"];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.detailTextLabel.text = nil;
    if (indexPath.section == 0 && indexPath.row == 0) {
        cell.textLabel.text = @"评论排序";
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = DHCommentSortEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(commentSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 0 && indexPath.row == 1) {
        cell.textLabel.text = @"当前排序";
        cell.detailTextLabel.text = DHSortModeDisplayName(DHSortMode());
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 1) {
        cell.textLabel.text = @"隐藏“建群并发送”";
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = DHShareHideEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(shareSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSInteger zone = indexPath.row / 2 + 1;
        BOOL isLong = (indexPath.row % 2) == 1;
        cell.textLabel.text = [self zoneLabel:indexPath.row];
        cell.detailTextLabel.text = DHActionDisplayName(DHGestureAction(zone, isLong));
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)dhPickSortMode {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"评论排序"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *modes = @[kDHSortModeLikes, kDHSortModeImage, kDHSortModeEmoji, kDHSortModeVoice, kDHSortModeDefault];
    for (NSString *mode in modes) {
        NSString *title = DHSortModeDisplayName(mode);
        if ([mode isEqualToString:DHSortMode()]) title = [@"✓ " stringByAppendingString:title];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            DHSetSortMode(mode);
            DHApplyCurrentSort();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DHApplyCurrentSort();
            });
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, 100, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)dhPickGestureForZone:(NSInteger)zone isLongPress:(BOOL)isLongPress {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:
        [NSString stringWithFormat:@"%ld区 %@", (long)zone, isLongPress ? @"长按" : @"双击"]
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *current = DHGestureAction(zone, isLongPress);
    for (NSString *action in DHAllActions()) {
        NSString *title = DHActionDisplayName(action);
        if ([action isEqualToString:current]) title = [@"✓ " stringByAppendingString:title];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            DHSetGestureAction(zone, isLongPress, action);
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, 100, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 1) {
        [self dhPickSortMode];
    } else if (indexPath.section == 2) {
        [self dhPickGestureForZone:(indexPath.row / 2 + 1) isLongPress:(indexPath.row % 2) == 1];
    }
}

@end

// ---------- diagnosis report page (v1.2 E) ----------
@interface DHDiagnosisViewController : UIViewController
@end

@implementation DHDiagnosisViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"DouyinHelper 诊断";
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"复制" style:UIBarButtonItemStylePlain
        target:self action:@selector(dhCopy)];
    UITextView *tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.editable = NO;
    tv.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    tv.text = DHDiagnosisReport();
    [self.view addSubview:tv];
}

- (void)dhDone {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)dhCopy {
    [UIPasteboard generalPasteboard].string = DHDiagnosisReport();
    DHShowToast(@"诊断报告已复制");
}

@end

static void DHShowDiagnosis(void) {
    DHDiagnosisViewController *vc = [[DHDiagnosisViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    UIViewController *top = DHTopViewController();
    [top presentViewController:nav animated:YES completion:nil];
}

@interface DHSortHelper (Settings)
- (void)openSettings:(id)sender;
@end

@implementation DHSortHelper (Settings)

- (void)openSettings:(id)sender {
    DHSettingsViewController *vc = [[DHSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    UIViewController *top = DHTopViewController();
    [top presentViewController:nav animated:YES completion:nil];
}

@end

// ---------- settings footer in Douyin's own Settings page ----------
// v1.2 (C): SETTINGS_CHECK_v12.md proved v1.1 hooked the WRONG class:
// _TtC7FlowKit24AppSettingViewController is the Flow AI assistant's
// settings page (_botAdapter / conversation). The real "我 → 设置"
// page is AWESettingsTableViewController (UITableView, typed
// _tableView, parent AWESettingBaseViewController). Its native footer
// (AWESettingsFooterView, the "抖音 version 41.4.0" line) must be
// KEPT: stack it with ours in a container instead of replacing
// tableFooterView, or the version line disappears.
static UIView *DHBuildSettingsFooterContent(CGFloat width) {
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 190)];
    footer.backgroundColor = [UIColor systemBackgroundColor];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 12, width - 32, 22)];
    title.text = @"DouyinHelper";
    title.font = [UIFont boldSystemFontOfSize:16];
    title.textColor = [UIColor labelColor];
    [footer addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(16, 36, width - 32, 18)];
    sub.text = @"评论排序 · 分享去建群 · 四区手势";
    sub.font = [UIFont systemFontOfSize:13];
    sub.textColor = [UIColor secondaryLabelColor];
    [footer addSubview:sub];

    UILabel *row1 = [[UILabel alloc] initWithFrame:CGRectMake(16, 64, width - 100, 30)];
    row1.text = @"评论排序";
    row1.font = [UIFont systemFontOfSize:15];
    row1.textColor = [UIColor labelColor];
    [footer addSubview:row1];
    UISwitch *sw1 = [[UISwitch alloc] initWithFrame:CGRectMake(width - 67, 64, 51, 31)];
    sw1.on = DHCommentSortEnabled();
    [sw1 addTarget:DHSortHelperShared() action:@selector(commentSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [footer addSubview:sw1];

    UILabel *row2 = [[UILabel alloc] initWithFrame:CGRectMake(16, 104, width - 100, 30)];
    row2.text = @"隐藏“建群并发送”";
    row2.font = [UIFont systemFontOfSize:15];
    row2.textColor = [UIColor labelColor];
    [footer addSubview:row2];
    UISwitch *sw2 = [[UISwitch alloc] initWithFrame:CGRectMake(width - 67, 104, 51, 31)];
    sw2.on = DHShareHideEnabled();
    [sw2 addTarget:DHSortHelperShared() action:@selector(shareSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [footer addSubview:sw2];

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(16, 144, width - 32, 36);
    [btn setTitle:@"四区手势设置 ›" forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:15];
    btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [btn addTarget:DHSortHelperShared() action:@selector(openSettings:) forControlEvents:UIControlEventTouchUpInside];
    [footer addSubview:btn];

    return footer;
}

static void DHInstallSettingsFooter(id settingsVC) {
    if (!settingsVC) return;
    dhSettingsFooterAttempts++;
    dhLastSettingsVC = [NSStringFromClass([settingsVC class]) copy];
    dhSeenSettingsVC = dhLastSettingsVC;
    UITableView *tableView = DHFindTableView(settingsVC);
    dhSettingsTableFound = [tableView isKindOfClass:[UITableView class]];
    if (!dhSettingsTableFound) {
        NSLog(@"[DouyinHelper] settings: UITableView not found in %@", NSStringFromClass([settingsVC class]));
        return;
    }
    UIView *existing = tableView.tableFooterView;
    if (existing && existing.tag == kDHFooterTag) {
        dhSettingsFooterInstalled = YES;
        NSLog(@"[DouyinHelper] settings: footer already installed");
        return;
    }
    CGFloat width = tableView.bounds.size.width > 0 ? tableView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    UIView *content = DHBuildSettingsFooterContent(width);
    UIView *toInstall = nil;
    if (existing) {
        // Stack, do not replace: native version footer on top, ours below.
        CGFloat nativeH = existing.bounds.size.height;
        if (nativeH <= 0 && [existing respondsToSelector:@selector(sizeThatFits:)]) {
            CGSize fs = [existing sizeThatFits:CGSizeMake(width, 1000)];
            if (fs.height > 0) nativeH = fs.height;
        }
        if (nativeH <= 0) nativeH = 60;
        UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, nativeH + 190)];
        container.tag = kDHFooterTag;
        container.backgroundColor = [UIColor systemBackgroundColor];
        existing.frame = CGRectMake(0, 0, width, nativeH);
        [container addSubview:existing];
        content.frame = CGRectMake(0, nativeH, width, 190);
        [container addSubview:content];
        toInstall = container;
    } else {
        content.tag = kDHFooterTag;
        toInstall = content;
    }
    tableView.tableFooterView = toInstall;
    // Confirm it actually stuck (the native version footer is set
    // asynchronously and can overwrite ours — the delayed re-install
    // in viewDidAppear re-applies it if that happens).
    if (tableView.tableFooterView == toInstall) {
        dhSettingsFooterInstalled = YES;
        NSLog(@"[DouyinHelper] settings: footer installed (width=%.0f, stacked=%@)", width, existing ? @"YES" : @"NO");
    } else {
        dhSettingsFooterInstalled = NO;
        NSLog(@"[DouyinHelper] settings: footer NOT installed, tableFooterView=%@", NSStringFromClass([tableView.tableFooterView class]));
    }
}
// Re-install helper used from viewDidAppear and from the fallback hook.
static void DHInstallSettingsFooterDelayed(id settingsVC) {
    if (!settingsVC) return;
    id vc = settingsVC;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSettingsFooter(vc);
    });
}

// ================= hooks =================
// NOTE: %ctor must come AFTER all %hook blocks (at the end of the
// file): %init expands inline and references the hook symbols
// generated from the %hook blocks above it. Putting %ctor before
// them fails to compile with undeclared _logos_method identifiers.
%hook _TtC28AWECommentPanelListSwiftImpl21CommentViewController
- (void)viewDidLoad {
    %orig;
    dhCommentListVC = self;
    dhSeenCommentListVC = [NSStringFromClass(object_getClass(self)) copy];
    dhOriginalSections = nil;
    dhOriginalVM = nil;
    dhCurrentTabIndex = -1;
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHRepositionSortButton();
}
%end

%hook _TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController
- (void)viewDidLoad {
    %orig;
    dhInnerVC = self;
    dhSeenCommentInnerVC = [NSStringFromClass(object_getClass(self)) copy];
    id innerSelf = self;
    // Install twice (0.4s and 1.0s): the top row may not be laid out
    // at 0.4s yet. DHInstallSortButton is idempotent (tag check).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSortButton(innerSelf);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSortButton(innerSelf);
        DHRepositionSortButton();
    });
}
- (void)tabContainerSectionController:(id)arg1 didSelectItemAtIndex:(NSInteger)arg2 itemViewController:(id)arg3 isByTap:(BOOL)arg4 {
    %orig;
    dhCurrentTabIndex = arg2;
    if (dhSortButton) dhSortButton.hidden = !DHCommentSortEnabled() || (arg2 != 0);
}
%end

%hook AWECommentContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    if (dhInnerVC) DHInstallSortButton(dhInnerVC);
    DHRepositionSortButton();
}
%end

%hook AWEBaseListViewModel
- (void)replaceBySectionViewModels:(NSArray *)arg1 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
// v1.1: the real data flow may go through the sync variants or the
// plain setter instead of replaceBySectionViewModels: (see
// DIAGNOSIS_v1.md §2 root cause 4). All three are confirmed in
// AWEBaseListViewModel.h. dhApplyingSort guards re-entry.
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)bdv_replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)setSectionViewModelsArray:(NSArray *)arg1 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)appendSectionViewModels:(NSArray *)arg1 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections) {
        // Dedupe: base-class and Swift-subclass hooks can both fire for one
        // append if the override calls super.
        NSMutableArray *grown = [dhOriginalSections mutableCopy];
        for (id item in arg1) {
            if (![grown containsObject:item]) [grown addObject:item];
        }
        dhOriginalSections = [grown copy];
    }
    DHApplySortToViewModel(self);
}
- (void)updateBySectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections &&
        [[self sectionViewModelsArray] count] == [dhOriginalSections count]) {
        DHApplySortToViewModel(self);
    }
}
%end

%hook _TtC19AWECommentSwiftImpl27AWECommentBaseListViewModel
- (void)replaceBySectionViewModels:(NSArray *)arg1 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)appendSectionViewModels:(NSArray *)arg1 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections) {
        // Dedupe: base-class and Swift-subclass hooks can both fire for one
        // append if the override calls super.
        NSMutableArray *grown = [dhOriginalSections mutableCopy];
        for (id item in arg1) {
            if (![grown containsObject:item]) [grown addObject:item];
        }
        dhOriginalSections = [grown copy];
    }
    DHApplySortToViewModel(self);
}
- (void)updateBySectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections &&
        [[(id)self sectionViewModelsArray] count] == [dhOriginalSections count]) {
        DHApplySortToViewModel(self);
    }
}
%end

%hook AWEIMShareContactListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    dhSeenShareVC = [NSStringFromClass(object_getClass(self)) copy];
    DHApplyShareButtons(self);
}
- (void)setBottomButtons:(NSArray *)arg1 {
    %orig;
    DHApplyShareButtons(self);
}
// v1.2 (D): Douyin re-titles/re-enables the send button here on every
// selection change, which can undo our hide/widen — re-apply after it.
- (void)updateSendButtonWithSelectdCount:(NSUInteger)arg1 {
    %orig;
    DHApplyShareButtons(self);
}
%end

%hook AWEAwemePlayInteractionInteractor
- (id)init {
    id result = %orig;
    dhInteractor = result;
    return result;
}
- (void)setupContext {
    %orig;
    dhInteractor = self;
}
%end

%hook AWEDPlayerInteractionView
- (void)handleResponseDoubleTapAction:(UIGestureRecognizer *)arg1 {
    if (DHHandleGesture((UIView *)self, arg1, NO)) return;
    %orig;
}
- (void)handleResponseLongPressAction:(UIGestureRecognizer *)arg1 {
    if (DHHandleGesture((UIView *)self, arg1, YES)) return;
    %orig;
}
%end

%hook AWEPlayInteractionSpeedController
- (void)handleLongPressFastSpeedStart:(CGPoint)arg1 {
    CGSize screen = [UIScreen mainScreen].bounds.size;
    NSInteger zone = DHZoneForPoint(arg1, screen);
    if (![DHGestureAction(zone, YES) isEqualToString:@"default"]) return;
    %orig;
}
%end

%hook AWEPlayInteractionLongPressPanelController
- (void)showDislikeOnVideo:(id)arg1 {
    CGPoint point = CGPointZero;
    BOOL havePoint = NO;
    if ([arg1 isKindOfClass:[UIGestureRecognizer class]]) {
        point = [(UIGestureRecognizer *)arg1 locationInView:nil];
        havePoint = YES;
    } else if ([arg1 isKindOfClass:[NSValue class]]) {
        point = [(NSValue *)arg1 CGPointValue];
        havePoint = YES;
    }
    if (havePoint) {
        CGSize screen = [UIScreen mainScreen].bounds.size;
        NSInteger zone = DHZoneForPoint(point, screen);
        if (![DHGestureAction(zone, YES) isEqualToString:@"default"]) return;
    }
    %orig;
}
%end

// v1.2 (C): the REAL "我 → 设置" page. The FlowKit hook below is
// kept only as a backup (it is the AI assistant's settings page).
%hook AWESettingsTableViewController
- (void)viewDidLoad {
    %orig;
    dhSeenSettingsVC = [NSStringFromClass(object_getClass(self)) copy];
    NSLog(@"[DouyinHelper] settings viewDidLoad (AWESettingsTableViewController)");
    id settingsSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSettingsFooter(settingsSelf);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSettingsFooter(settingsSelf);
    });
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhSeenSettingsVC = [NSStringFromClass(object_getClass(self)) copy];
    NSLog(@"[DouyinHelper] settings viewDidAppear (AWESettingsTableViewController)");
    DHInstallSettingsFooter(self);
    DHInstallSettingsFooterDelayed(self);
}
%end

%hook _TtC7FlowKit24AppSettingViewController
- (void)viewDidLoad {
    %orig;
    dhSeenSettingsVC = [NSStringFromClass(object_getClass(self)) copy];
    NSLog(@"[DouyinHelper] settings viewDidLoad");
    id settingsSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSettingsFooter(settingsSelf);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSettingsFooter(settingsSelf);
    });
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhSeenSettingsVC = [NSStringFromClass(object_getClass(self)) copy];
    NSLog(@"[DouyinHelper] settings viewDidAppear");
    DHInstallSettingsFooter(self);
    // The native version footer is set asynchronously and can
    // overwrite ours — re-install 0.5s later (v1.1).
    DHInstallSettingsFooterDelayed(self);
}
%end

// v1.1 fallback: if any of the Swift/ObjC %hooks above never registered
// (e.g. their framework was not loaded when the tweak initialised),
// this UIViewController hook still fires for every VC appearance and
// dispatches by runtime class name. It is idempotent: the sort button
// is guarded by its tag, the settings footer by its tag, and share
// application by its saved-frame state.
%hook UIViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    DHInstallDiagButton();
    NSString *clsName = NSStringFromClass([self class]);
    // v1.2 (E): record the real runtime class of every page we care
    // about, even if the dedicated Swift %hook never registered.
    if ([clsName containsString:@"Setting"]) dhSeenSettingsVC = [clsName copy];
    if ([clsName containsString:@"ShareContactList"]) dhSeenShareVC = [clsName copy];
    if ([clsName containsString:@"CommentContainerInner"]) dhSeenCommentInnerVC = [clsName copy];
    if ([clsName containsString:@"CommentViewController"]) dhSeenCommentListVC = [clsName copy];
    if ([clsName isEqualToString:@"AWESettingsTableViewController"] ||
        [clsName isEqualToString:@"_TtC7FlowKit24AppSettingViewController"]) {
        DHInstallSettingsFooter(self);
        DHInstallSettingsFooterDelayed(self);
    } else if ([clsName isEqualToString:@"_TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController"]) {
        dhInnerVC = self;
        id innerSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DHInstallSortButton(innerSelf);
        });
    } else if ([clsName isEqualToString:@"_TtC28AWECommentPanelListSwiftImpl21CommentViewController"]) {
        dhCommentListVC = self;
        dhOriginalSections = nil;
        dhOriginalVM = nil;
        dhCurrentTabIndex = -1;
    } else if ([clsName isEqualToString:@"AWEIMShareContactListViewController"]) {
        id shareSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DHApplyShareButtons(shareSelf);
        });
    }
}
%end

// ================= constructor (must be last: %init references the
// hook symbols generated from the %hook blocks above) =================
%ctor {
    %init;
    NSLog(@"[DouyinHelper] loaded v1.2");
    DHLogHookClasses(@"load");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallDiagButton();
    });
    // NOTE: Logos forbids a second %init of the same group (compile
    // error "re-%init"), so there is no late re-%init here. Classes
    // whose framework loads after the tweak are covered instead by
    // the UIViewController viewDidAppear fallback hook above, which
    // dispatches by runtime class name.
}
