#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <objc/runtime.h>
#import <objc/message.h>

// DouyinHelper v1.4 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
// v1.4 changes (see GESTURE_CHECK_v14.md / SHARE_CHECK_v14.md /
// SETTINGS_CELL_CHECK_v14.md):
// (A) Sort button is now a 28x28 SF Symbol icon (arrow.up.arrow.down,
// labelColor), placed left of the SECOND-rightmost top-row button so
// it can no longer cover the expand button (v1.3 placed a 64pt-wide
// text button immediately left of the close button, overlapping it).
// (B) DHSettingsViewController beautified: grouped card header with
// icon + name + version, SF Symbol icons per row, subtitles, section
// footers; no NSUserDefaults keys or logic changed.
// (C) Settings top row is now a real card row: a DHSettingsRowCell
// (plain cell + inset BGCardSolid container, 10pt top-only rounded
// mask, chevron inside the container) and the first native row's
// cornerType is reset to 0 so its top corners are not rounded twice.
// (D) Gestures: AWEDPlayerInteractionView.handleResponse* are empty
// stubs (single-instruction branch to a hasResponded query) and were
// never the entry point. True double-tap entry is
// AWEAwemeBaseViewController._onVideoPlayerViewDoubleClicked: (the
// single-tap recognizer synthesises double-tap in software); true
// long-press entries are AWEPlayInteractionSpeedController.
// handleLongPressFastSpeedStart: and
// AWEPlayInteractionLongPressPanelController.showDislikeOnVideo:.
// v1.4 hooks those three and performs the configured action there
// (v1.3 only swallowed the long-press without acting). Per-entry
// trigger counts go to the diagnosis report.
// (E) Share: exact-title matching is proven impossible — "建群并发送"
// does not exist in the binary (only the confirm dialog
// "确认建群并发送") and the send title is rewritten from a
// customSendButtonMultiTitle template on every selection change.
// v1.4 identifies the pair by identity instead: vc.sendButton +
// the other element of bottomButtons, with normalised/contains
// title matching as a check, and adds a full button-list probe to
// the diagnosis report (see SHARE_CHECK_v14.md §6).
// v1.3 changes (see SETTINGS_ROW_CHECK_v13.md / COMMENT_VM_CHECK_v13.md):
// (A) Settings entry is now a top row, not a footer: %hook
// AWESettingBaseViewController dataSource methods (numberOfRows /
// cellForRow / didSelect / willDisplay / didEndDisplaying), gated by
// isMemberOfClass:[AWESettingsTableViewController class]; section 0
// gains one row "DouyinHelper >" that pushes DHSettingsViewController.
// The footer (DHInstallSettingsFooter etc.) is deleted entirely.
// (B) Comment sort now reads two levels: section VM -> modelsArray ->
// AWECommentModel directly, or AWECommentCellViewModel.commentModel.
// Both shapes are accepted; stats go to the diagnosis report.
// (C) Share buttons are found by a throttled whole-view scan in
// UIViewController viewDidLayoutSubviews/viewDidAppear, no longer
// only by class name (AWEIMShareContactListViewController kept as
// a fallback hook). (D) Gesture diagnosis counts interceptions and
// records the block reason. (E) Diagnosis records the last 30 real
// pages, settings section info, comment probe stats, gesture counts.
// v1.2 fixes: (A) DHApplySortToViewModel merges new sections from
// the current array into dhOriginalSections before reordering, so a
// new page loaded via replace/setter can never be truncated back to
// the old (smaller) original array; (B) DHApplyCurrentSort no longer
// relies on KVC for "viewModel" — the VM seen by DHApplySortToViewModel
// is remembered (dhCurrentVM) and ivar fallbacks are tried, with a
// 0.3s retry when the VM is not reachable yet.
// v1.1 fixes (DIAGNOSIS_v1.md section 5 P0/P1): %ctor with NSLog class checks;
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
// 4. All switches live together in Douyin's own Settings page
//    (top row "DouyinHelper >", pushed from AWESettingBaseViewController
//    — see v1.3 notes above; the footer route is deleted).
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
static void DHDownloadAweme(id aweme, UIViewController *fromVC);
static void DHLogHookClasses(NSString *when);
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

// v1.4 (D): true double-tap entry (GESTURE_CHECK_v14.md §2). The
// single-tap recogniser synthesises double-tap in software:
// tapGesture -> _onVideoPlayerViewClicked: ->
// _onVideoPlayerViewDoubleClicked: -> onPlayer:didDoubleClick:.
@interface AWEAwemeBaseViewController : UIViewController
@property (nonatomic, strong) UITapGestureRecognizer *tapGesture;
- (UIView *)playerGestureRootView;
- (void)_onVideoPlayerViewDoubleClicked:(id)arg1;
- (void)_onVideoPlayerViewClicked:(id)arg1;
@end

// v1.4 (C): native settings cell, only for setCornerType: (see
// SETTINGS_CELL_CHECK_v14.md §2.1 — cornerType is decided in
// cellForRow: 1 = top row, 2 = bottom row, 3 = single row, 0 = middle).
@interface AWESettingsTableViewCell : UITableViewCell
- (void)setCornerType:(NSUInteger)cornerType;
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
// ---------- diagnosis state (v1.3): what actually happened at runtime ----------
static NSString *dhSeenSettingsVC = nil;
static NSString *dhSeenShareVC = nil;
static NSString *dhSeenCommentInnerVC = nil;
static NSString *dhSeenCommentListVC = nil;
static NSString *dhSeenCommentVM = nil;
static NSInteger dhSortApplyCount = 0;
static NSInteger dhSortWriteCount = 0;
static NSInteger dhShareCandidatesFound = -1;
static BOOL dhSharePairFound = NO;
static NSInteger dhSettingsSectionCount = -1;
static NSInteger dhSettingsSection0Rows = -1;
static NSString *dhSettingsSection0FirstTitle = nil;
static NSInteger dhCommentModelsRead = 0;
static BOOL dhCommentDiggAllZero = YES;
static NSString *dhCommentProbe = nil;
static NSInteger dhGestureDoubleCount = 0;
static NSInteger dhGestureLongCount = 0;
static NSString *dhGestureLast = nil;
static NSString *dhGestureLastBlocked = nil;
// v1.4 (D): per-entry trigger counts for the true gesture entries,
// plus a probe string describing the native tap recogniser.
static NSInteger dhDoubleHookCount = 0;
static NSInteger dhSpeedHookCount = 0;
static NSInteger dhPanelHookCount = 0;
static NSInteger dhTapClickHookCount = 0;
static NSString *dhGestureProbe = nil;
static NSTimeInterval dhGestureLastLongHandled = 0;
// v1.4 (E): share probe (full button list) and apply count.
static NSString *dhShareProbe = nil;
static NSInteger dhShareApplyCount = 0;
static NSMutableArray<NSString *> *dhRecentPages = nil;
static __weak id dhShareLastVC = nil;
static NSTimeInterval dhShareLastScan = 0;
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
            @"AWEAwemeBaseViewController",
            @"AWEPlayInteractionSpeedController",
            @"AWEPlayInteractionLongPressPanelController",
            @"AWESettingsTableViewController",
            @"AWESettingBaseViewController"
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
    [r appendFormat:@"DouyinHelper 诊断报告\n抖音版本: %@\n插件版本: v1.4\n\n", dv ?: @"?"];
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
    [r appendFormat:@"读到模型数: %ld\ndiggCount 全 0: %@\n探查: %@\n",
        (long)dhCommentModelsRead, dhCommentDiggAllZero ? @"是" : @"否",
        dhCommentProbe ?: @"（未探查）"];
    [r appendString:@"\n【分享】\n"];
    [r appendFormat:@"开关（隐藏建群）: %@\n找到的按钮数: %ld\n建群+分别配对: %@\n隐藏/扩宽应用次数: %ld\n",
        DHShareHideEnabled() ? @"开" : @"关",
        (long)dhShareCandidatesFound,
        dhSharePairFound ? @"是" : @"否",
        (long)dhShareApplyCount];
    [r appendString:@"\n【分享按钮清单】\n"];
    [r appendFormat:@"%@\n", dhShareProbe ?: @"（未打开过分享面板）"];
    [r appendString:@"\n【设置页】\n"];
    [r appendFormat:@"根页: %@\nsection 数: %ld\n第 0 组行数: %ld\n第 0 组首行 title: %@\n",
        dhSeenSettingsVC ?: @"（未打开过）",
        (long)dhSettingsSectionCount, (long)dhSettingsSection0Rows,
        dhSettingsSection0FirstTitle ?: @"（未知）"];
    [r appendString:@"\n【四区手势（当前配置）】\n"];
    for (NSInteger zone = 1; zone <= 4; zone++) {
        [r appendFormat:@"%ld区 双击: %@ / 长按: %@\n", (long)zone,
            DHActionDisplayName(DHGestureAction(zone, NO)),
            DHActionDisplayName(DHGestureAction(zone, YES))];
    }
    [r appendFormat:@"双击拦截: %ld 次\n长按拦截: %ld 次\n最近一次生效: %@\n最近一次被拦: %@\n",
        (long)dhGestureDoubleCount, (long)dhGestureLongCount,
        dhGestureLast ?: @"（无）", dhGestureLastBlocked ?: @"（无）"];
    [r appendFormat:@"入口触发：双击合成 %ld 次 / 单击 %ld 次 / 倍速长按 %ld 次 / 长按菜单 %ld 次\n探查：%@\n",
        (long)dhDoubleHookCount, (long)dhTapClickHookCount,
        (long)dhSpeedHookCount, (long)dhPanelHookCount,
        dhGestureProbe ?: @"（未探查）"];
    [r appendString:@"\n【最近页面（最近 30 个）】\n"];
    if (dhRecentPages.count) {
        for (NSString *p in dhRecentPages) [r appendFormat:@"%@\n", p];
    } else {
        [r appendString:@"（无记录）\n"];
    }
    return [r copy];
}

// Find views of a class under a root view without relying on KVC:
// Swift stored properties do not always answer valueForKey:.
static void DHFindViewsOfClass(UIView *root, Class cls, NSMutableArray *out) {
    if (!root || !cls) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) DHFindViewsOfClass(sub, cls, out);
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

// ---------- built-in diagnosis floating button (v1.3) ----------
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
// v1.3 (COMMENT_VM_CHECK_v13.md): a section VM has NO commentModel ivar
// (only 2 special sections in all of AwemeCore do). The real read is
// two levels: section VM -> modelsArray -> element, which is either an
// AWECommentModel directly, or an AWECommentCellViewModel whose
// commentModel ivar is the AWECommentModel. Accept both shapes; the
// old direct-ivar read survives only as a fallback for special sections.
static id DHCommentModelFromObject(id obj) {
    if (!obj) return nil;
    if ([obj respondsToSelector:@selector(diggCount)]) return obj;
    id model = DHIvarValue(obj, "commentModel");
    if (!model) model = DHValueForKeySafe(obj, @"commentModel");
    if (model && [model respondsToSelector:@selector(diggCount)]) return model;
    return nil;
}

static id DHCommentModelFromSectionVM(id sectionVM) {
    if (!sectionVM) return nil;
    if ([sectionVM respondsToSelector:@selector(diggCount)]) return sectionVM;
    NSArray *models = DHValueForKeySafe(sectionVM, @"modelsArray");
    if (![models isKindOfClass:[NSArray class]]) models = DHIvarValue(sectionVM, "_modelsArray");
    if ([models isKindOfClass:[NSArray class]]) {
        for (id el in models) {
            id model = DHCommentModelFromObject(el);
            if (model) return model;
        }
        return nil;
    }
    return DHCommentModelFromObject(sectionVM);
}

// v1.3 probe (feeds the diagnosis report): how many section VMs yield
// a comment model, whether diggCount is all zero, and the modelsArray
// shape (direct model vs cell VM, one section = how many models).
static void DHUpdateCommentProbe(NSArray *sections) {
    if (!sections) return;
    NSInteger models = 0;
    NSInteger zeroDigg = 0;
    NSInteger totalModels = 0;
    NSString *firstCls = nil;
    BOOL direct = NO;
    NSMutableString *counts = [NSMutableString string];
    for (id svm in sections) {
        NSArray *arr = DHValueForKeySafe(svm, @"modelsArray");
        if (![arr isKindOfClass:[NSArray class]]) arr = DHIvarValue(svm, "_modelsArray");
        if ([arr isKindOfClass:[NSArray class]]) {
            totalModels += (NSInteger)arr.count;
            if (counts.length) [counts appendString:@","];
            [counts appendFormat:@"%lu", (unsigned long)arr.count];
            if (!firstCls && arr.count) {
                firstCls = NSStringFromClass([arr[0] class]);
                direct = [arr[0] respondsToSelector:@selector(diggCount)];
            }
        } else {
            if (counts.length) [counts appendString:@","];
            [counts appendString:@"?"];
        }
        id m = DHCommentModelFromSectionVM(svm);
        if (m) {
            models++;
            if ([DHValueForKeySafe(m, @"diggCount") longLongValue] == 0) zeroDigg++;
        }
    }
    dhCommentModelsRead = models;
    dhCommentDiggAllZero = (models == 0) ? YES : (zeroDigg == models);
    dhCommentProbe = [NSString stringWithFormat:@"sections=%lu 有模型=%ld modelsArray元素=%ld 首元素=%@ 直接digg=%@ 每section models数=[%@]",
        (unsigned long)sections.count, (long)models, (long)totalModels,
        firstCls ?: @"?", direct ? @"是" : @"否", counts];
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
    DHUpdateCommentProbe(dhOriginalSections);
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

// v1.4 (A): the top row holds (right to left) close X, fullscreen
// expand, and our sort button. v1.3 anchored a 64pt-wide text button
// immediately left of the close button, so it overlapped the expand
// button. Collect the top-row buttons sorted right-to-left; the sort
// button goes left of the SECOND-rightmost one (the expand button),
// never left of the close button alone.
static NSArray<UIButton *> *DHFindTopRowButtons(UIView *rootView) {
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    DHCollectButtons(rootView, buttons);
    NSMutableArray<UIButton *> *top = [NSMutableArray array];
    for (UIButton *b in buttons) {
        if (b.tag == kDHSortButtonTag) continue;
        if (b.frame.size.width <= 0 || b.frame.size.height <= 0) continue;
        if (b.frame.origin.y > 120 || b.frame.size.height > 80) continue;
        [top addObject:b];
    }
    return [top sortedArrayUsingComparator:^NSComparisonResult(UIButton *a, UIButton *b) {
        if (a.frame.origin.x > b.frame.origin.x) return NSOrderedAscending;
        if (a.frame.origin.x < b.frame.origin.x) return NSOrderedDescending;
        return NSOrderedSame;
    }];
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
    // v1.4 (A): icon button, no text. SF Symbol arrow.up.arrow.down
    // (sorting, iOS 13+), 28x28, tint follows the top row's other
    // buttons (labelColor, adapts to light/dark), no coloured block.
    UIImage *icon = [UIImage systemImageNamed:@"arrow.up.arrow.down"];
    if (icon) [sortBtn setImage:icon forState:UIControlStateNormal];
    else [sortBtn setTitle:@"⇅" forState:UIControlStateNormal];
    sortBtn.tintColor = [UIColor labelColor];
    [sortBtn setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
    sortBtn.imageView.contentMode = UIViewContentModeScaleAspectFit;
    [sortBtn addTarget:DHSortHelperShared() action:@selector(sortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    // v1.1: install in a visible fallback spot FIRST (top row, right
    // side), then let DHRepositionSortButton move it next to the
    // expand button once layout has produced real frames.
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    sortBtn.frame = CGRectMake(w - 72, 8, 28, 28);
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
    // other buttons yet — never leave it at a 0 frame or off-screen.
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    NSArray<UIButton *> *topRow = DHFindTopRowButtons(rootView);
    // Anchor = second-rightmost top-row button (the expand button)
    // when there are at least two, else the rightmost one.
    UIButton *anchor = topRow.count >= 2 ? topRow[1] : topRow.firstObject;
    if (anchor && anchor.superview) {
        CGRect f = anchor.frame;
        if (anchor.superview != sortBtn.superview) {
            f = [anchor.superview convertRect:f toView:sortBtn.superview];
        }
        if (f.size.width > 0) {
            CGFloat y = f.origin.y + (f.size.height - 28) / 2;
            sortBtn.frame = CGRectMake(CGRectGetMinX(f) - 12 - 28, y, 28, 28);
        } else {
            sortBtn.frame = CGRectMake(w - 72, 8, 28, 28);
        }
    } else {
        sortBtn.frame = CGRectMake(w - 72, 8, 28, 28);
    }
    sortBtn.hidden = !DHCommentSortEnabled() || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
}

// ---------- share: hide "建群并发送", widen "分别发送" ----------
// v1.4 (E): exact-title matching is proven impossible (SHARE_CHECK_v14
// §3): "建群并发送" does not exist in the binary (only the confirm
// dialog "确认建群并发送") and the send title is rewritten from a
// customSendButtonMultiTitle template on every selection change, so
// it may carry a count suffix. Identify the pair by identity instead:
// vc.sendButton + the other element of bottomButtons. Titles are
// only a check, after normalisation + contains matching.
// Title of a button-like view: UIButton title, or the text of a UILabel
// inside it (the Swift side may build the buttons as plain views).
// AWEButton's superclass cannot be confirmed statically, so a button
// is recognised by UIButton OR by class name "AWEButton".
static BOOL DHIsButtonView(UIView *v) {
    if ([v isKindOfClass:[UIControl class]]) return YES;
    return [NSStringFromClass([v class]) isEqualToString:@"AWEButton"];
}

static NSString *DHButtonTitle(UIView *v) {
    if ([v isKindOfClass:[UIButton class]]) {
        NSString *t = [(UIButton *)v currentTitle];
        if (t.length) return t;
        t = [(UIButton *)v titleForState:UIControlStateNormal];
        if (t.length) return t;
        NSAttributedString *at = [(UIButton *)v attributedTitleForState:UIControlStateNormal];
        if (at.string.length) return at.string;
    }
    id titleLabel = DHValueForKeySafe(v, @"titleLabel");
    if ([titleLabel isKindOfClass:[UILabel class]] && [(UILabel *)titleLabel text].length) {
        return [(UILabel *)titleLabel text];
    }
    NSMutableArray *labels = [NSMutableArray array];
    DHFindViewsOfClass(v, [UILabel class], labels);
    for (UILabel *l in labels) {
        if (l.text.length) return l.text;
    }
    return nil;
}

// Normalise a button title: trim whitespace/newlines, strip a
// trailing count suffix such as "（2）" / "(2)" / "·2" / " 2".
static NSString *DHNormalizedTitle(NSString *title) {
    if (!title.length) return @"";
    NSString *t = [title stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while (t.length) {
        unichar last = [t characterAtIndex:t.length - 1];
        if (last == ')' || last == 0xFF09) { // ')' / '）'
            NSRange open = [t rangeOfString:@"(" options:NSBackwardsSearch];
            NSRange openFull = [t rangeOfString:@"（" options:NSBackwardsSearch];
            NSUInteger idx = NSNotFound;
            if (open.location != NSNotFound) idx = open.location;
            if (openFull.location != NSNotFound && (idx == NSNotFound || openFull.location > idx)) idx = openFull.location;
            if (idx == NSNotFound) break;
            t = [[t substringToIndex:idx] stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        } else if (last >= '0' && last <= '9') {
            // Trailing digits: strip them plus any preceding space/·.
            NSUInteger i = t.length;
            while (i > 0) {
                unichar c = [t characterAtIndex:i - 1];
                if ((c >= '0' && c <= '9') || c == ' ' || c == 0x00B7) i--;
                else break;
            }
            if (i == t.length) break;
            t = [t substringToIndex:i];
        } else break;
    }
    return t;
}

static void DHCollectButtonViews(UIView *root, NSMutableArray<UIView *> *out) {
    if (!root) return;
    if (DHIsButtonView(root)) {
        [out addObject:root];
        return; // do not descend into a button's internals
    }
    NSString *title = DHNormalizedTitle(DHButtonTitle(root));
    if ([title containsString:@"建群"] || [title containsString:@"分别发送"]) {
        [out addObject:root];
        return;
    }
    for (UIView *sub in root.subviews) DHCollectButtonViews(sub, out);
}

// v1.4 (E) share probe (SHARE_CHECK_v14.md §6): list every
// UIButton/AWEButton in the panel view, one line per button, so the
// next diagnosis shows exactly what the two buttons are. Diagnosis
// only — never changes hidden/frame.
static void DHRecordShareProbe(id vc, UIView *vcView, UIView *container,
                               NSArray *bottomButtons, UIView *sendButton) {
    NSMutableString *p = [NSMutableString string];
    [p appendFormat:@"触发VC=%@ bottomButtons=%lu selectList=%lu multiTitle=%@ bottomButtonView=%@\n",
        NSStringFromClass([vc class]),
        (unsigned long)(bottomButtons ? bottomButtons.count : 0),
        (unsigned long)[DHValueForKeySafe(vc, @"selectList") count],
        DHValueForKeySafe(vc, @"customSendButtonMultiTitle") ?: @"(nil)",
        container ? @"有" : @"nil"];
    if ([bottomButtons isKindOfClass:[NSArray class]]) {
        for (NSUInteger i = 0; i < bottomButtons.count; i++) {
            UIView *b = bottomButtons[i];
            if (![b isKindOfClass:[UIView class]]) continue;
            [p appendFormat:@"bottomButtons[%lu] 类=%@ 标题原文=\"%@\" 归一化=\"%@\" UIButton子类=%@ 是sendButton=%@\n",
                (unsigned long)i, NSStringFromClass([b class]),
                DHButtonTitle(b) ?: @"(nil)", DHNormalizedTitle(DHButtonTitle(b)),
                [b isKindOfClass:[UIButton class]] ? @"是" : @"否",
                (b == sendButton) ? @"是" : @"否"];
        }
    }
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    if ([vcView isKindOfClass:[UIView class]]) DHCollectButtonViews(vcView, all);
    for (NSUInteger i = 0; i < all.count && i < 30; i++) {
        UIView *b = all[i];
        NSMutableArray<NSString *> *chain = [NSMutableArray array];
        UIView *v = b;
        while (v && v != vcView) {
            [chain addObject:NSStringFromClass([v class])];
            v = v.superview;
        }
        CGRect inRoot = vcView ? [b convertRect:b.bounds toView:vcView] : b.frame;
        BOOL inContainer = NO;
        UIView *s = b.superview;
        while (s) { if (s == container) { inContainer = YES; break; } s = s.superview; }
        [p appendFormat:@"[%lu] 标题原文=\"%@\" 归一化=\"%@\" 类=%@ UIButton子类=%@ frame=(%.0f,%.0f,%.0f,%.0f)@父视图 frame@根=(%.0f,%.0f,%.0f,%.0f) 链=%@ hidden=%@ 在bottomButtonView=%@ 是sendButton=%@ bottomButtons下标=%@\n",
            (unsigned long)i, DHButtonTitle(b) ?: @"(nil)", DHNormalizedTitle(DHButtonTitle(b)),
            NSStringFromClass([b class]),
            [b isKindOfClass:[UIButton class]] ? @"是" : @"否",
            b.frame.origin.x, b.frame.origin.y, b.frame.size.width, b.frame.size.height,
            inRoot.origin.x, inRoot.origin.y, inRoot.size.width, inRoot.size.height,
            [chain componentsJoinedByString:@" > "],
            b.hidden ? @"是" : @"否", inContainer ? @"是" : @"否",
            (b == sendButton) ? @"是" : @"否",
            (!bottomButtons || [bottomButtons indexOfObject:b] == NSNotFound) ? @"-" :
                [NSString stringWithFormat:@"%lu", (unsigned long)[bottomButtons indexOfObject:b]]];
    }
    if (p.length > 6000) p = [[p substringToIndex:6000] mutableCopy];
    dhShareProbe = [p copy];
}

static void DHApplyShareButtons(id vc) {
    if (!vc) return;
    // v1.2 (D): confirmed by SHARE_CHECK_v12.md — the panel IS
    // AWEIMShareContactListViewController and the buttons are held by
    // its setupSendArea/bottomButtons, so walk the WHOLE panel view
    // (not only bottomButtonView) and find the buttons by title.
    UIView *vcView = nil;
    if ([vc respondsToSelector:@selector(view)]) {
        @try { vcView = [vc view]; } @catch (NSException *e) { vcView = nil; }
    }
    UIView *bottomButtonView = DHValueForKeySafe(vc, @"bottomButtonView");
    if (![bottomButtonView isKindOfClass:[UIView class]]) bottomButtonView = DHIvarValue(vc, "_bottomButtonView");
    UIView *container = [bottomButtonView isKindOfClass:[UIView class]] ? bottomButtonView : vcView;
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    NSArray *buttons = DHValueForKeySafe(vc, @"bottomButtons");
    if ([buttons isKindOfClass:[NSArray class]]) {
        for (id b in buttons) {
            if ([b isKindOfClass:[UIView class]] && ![candidates containsObject:b]) [candidates addObject:b];
        }
    }
    if ([container isKindOfClass:[UIView class]]) DHCollectButtonViews(container, candidates);
    if ([vcView isKindOfClass:[UIView class]]) DHCollectButtonViews(vcView, candidates);
    // v1.4 (E): this runs for EVERY view controller (generic
    // viewDidLayoutSubviews hook). Only a VC that actually has the
    // share panel's bottomButtons / sendButton / bottomButtonView
    // is a share panel — anything else must not overwrite the
    // diagnosis counters (v1.3's "18" came from an unrelated VC).
    UIView *sendButton = DHValueForKeySafe(vc, @"sendButton");
    if (![sendButton isKindOfClass:[UIView class]]) sendButton = DHIvarValue(vc, "_sendButton");
    BOOL isSharePanel = ([buttons isKindOfClass:[NSArray class]] && [(NSArray *)buttons count] > 0) ||
        [sendButton isKindOfClass:[UIView class]] ||
        [bottomButtonView isKindOfClass:[UIView class]];
    if (!isSharePanel) return;
    if (candidates.count == 0) return;
    dhShareCandidatesFound = (NSInteger)candidates.count;
    dhSharePairFound = NO;
    DHRecordShareProbe(vc, vcView, bottomButtonView, buttons, sendButton);
    if (![container isKindOfClass:[UIView class]] && candidates.count) container = candidates[0].superview;
    // v1.4 (E): identify by identity, not exact title.
    // send = vc.sendButton (or the bottomButtons element whose
    // normalised title contains "分别发送"); create-group = the
    // other bottomButtons element (left one), whose normalised
    // title contains "建群" when a title is available.
    UIView *createGroupBtn = nil;
    UIView *sendBtn = sendButton;
    if (![sendBtn isKindOfClass:[UIView class]]) {
        for (UIView *b in candidates) {
            if ([DHNormalizedTitle(DHButtonTitle(b)) containsString:@"分别发送"]) { sendBtn = b; break; }
        }
    }
    if ([buttons isKindOfClass:[NSArray class]]) {
        for (id b in (NSArray *)buttons) {
            if (![b isKindOfClass:[UIView class]]) continue;
            if (b == sendBtn) continue;
            NSString *nt = DHNormalizedTitle(DHButtonTitle((UIView *)b));
            if ([nt containsString:@"建群"] || !createGroupBtn) createGroupBtn = (UIView *)b;
        }
        // If bottomButtons has exactly 2 elements and the other one
        // was not picked above (no title at all), it is the pair by
        // position: left = create-group, right = send.
        if ([(NSArray *)buttons count] == 2 && !createGroupBtn) {
            for (id b in (NSArray *)buttons) {
                if (b != sendBtn && [b isKindOfClass:[UIView class]]) createGroupBtn = (UIView *)b;
            }
        }
        if ([(NSArray *)buttons count] == 2 && !sendBtn) {
            NSArray *sorted = [(NSArray *)buttons sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
                if (a.frame.origin.x < b.frame.origin.x) return NSOrderedAscending;
                if (a.frame.origin.x > b.frame.origin.x) return NSOrderedDescending;
                return NSOrderedSame;
            }];
            sendBtn = sorted.lastObject;
            if (!createGroupBtn) createGroupBtn = sorted.firstObject;
        }
    }
    if (!createGroupBtn) {
        for (UIView *b in candidates) {
            if (b == sendBtn) continue;
            if ([DHNormalizedTitle(DHButtonTitle(b)) containsString:@"建群"]) { createGroupBtn = b; break; }
        }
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
    // v1.4 (E): no position fallback. The old one compared
    // frame.origin.y (parent coordinates) against the panel height
    // and could never match nested buttons (SHARE_CHECK_v14 §4).
    if (!createGroupBtn || !sendBtn) {
        NSLog(@"[DouyinHelper] share: found %lu buttons, could not identify pair", (unsigned long)candidates.count);
        return;
    }
    dhSharePairFound = YES;
    // v1.3: only now is this VC known to be a share panel host.
    dhSeenShareVC = [NSStringFromClass([vc class]) copy];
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
    dhShareApplyCount++;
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
    // v1.3: only a real comment/share panel on top blocks gestures —
    // not any VC whose name merely mentions Comment/Share.
    if ([name containsString:@"CommentContainer"] || [name containsString:@"CommentPanel"] ||
        [name containsString:@"SharePanel"] || [name containsString:@"ShareContact"] ||
        [name containsString:@"AWEIMShare"]) return YES;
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
        if (!playerVC || ![playerVC respondsToSelector:@selector(setMute:)]) {
            playerVC = DHFindViewControllerNamed(@"AWEDPlayerViewController");
        }
        if (!playerVC || ![playerVC respondsToSelector:@selector(setMute:)]) {
            playerVC = DHFindViewControllerNamed(@"AWEDPlayerViewController_Merge");
        }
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
// v1.4 (D): point-based, called from the TRUE entries
// (AWEAwemeBaseViewController._onVideoPlayerViewDoubleClicked: and the
// two long-press controllers). The old recogniser-based DHHandleGesture
// is gone with the AWEDPlayerInteractionView hooks: that class is an
// NSObject, not a UIView, and its handleResponse* methods are empty
// stubs that are never the action entry (GESTURE_CHECK_v14.md §1/§5).
// Long-press dedupe: the speed controller and the long-press menu
// controller can both fire for one long press — act only once per
// second, swallow the second call.
static BOOL DHHandleGestureAtPoint(UIView *rootView, CGPoint point, BOOL isLongPress) {
    if (![rootView isKindOfClass:[UIView class]]) return NO;
    CGSize size = rootView.bounds.size;
    if (size.width <= 0 || size.height <= 0) return NO;
    NSInteger zone = DHZoneForPoint(point, size);
    NSString *action = DHGestureAction(zone, isLongPress);
    NSString *reason = nil;
    if (DHPanelShowing()) reason = @"面板 showing";
    else if (point.y > size.height - 24) reason = @"底部进度条";
    else if (DHPointHitsControl(rootView, point)) reason = @"命中 UIControl";
    else if ([action isEqualToString:@"default"]) reason = @"默认动作";
    if (reason) {
        dhGestureLastBlocked = [NSString stringWithFormat:@"%@ %ld区 %@（%@）",
            isLongPress ? @"长按" : @"双击", (long)zone,
            DHActionDisplayName(action), reason];
        return NO;
    }
    if (isLongPress) {
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        if (now - dhGestureLastLongHandled < 1.0) return YES;
        dhGestureLastLongHandled = now;
        dhGestureLongCount++;
    } else {
        dhGestureDoubleCount++;
    }
    dhGestureLast = [NSString stringWithFormat:@"%@ %ld区 %@",
        isLongPress ? @"长按" : @"双击", (long)zone, DHActionDisplayName(action)];
    DHPerformGestureAction(action, point, rootView);
    return YES;
}

// v1.4 (D): probe the native tap recogniser chain once per tap so the
// diagnosis can prove whether the software double-click synthesis
// runs at all (GESTURE_CHECK_v14.md §7.1).
static void DHRecordGestureProbe(id cellVC) {
    if (!cellVC) return;
    id tap = nil;
    if ([cellVC respondsToSelector:@selector(tapGesture)]) {
        @try { tap = [cellVC tapGesture]; } @catch (NSException *e) { tap = nil; }
    }
    UIView *rootView = nil;
    if ([cellVC respondsToSelector:@selector(playerGestureRootView)]) {
        @try { rootView = [cellVC playerGestureRootView]; } @catch (NSException *e) { rootView = nil; }
    }
    UIView *tapView = nil;
    if ([tap isKindOfClass:[UIGestureRecognizer class]]) tapView = [(UIGestureRecognizer *)tap view];
    dhGestureProbe = [NSString stringWithFormat:
        @"cell=%@ tapGesture=%@ tapView=%@ rootView=%@ rootView==tapView:%@",
        NSStringFromClass([cellVC class]),
        tap ? NSStringFromClass([tap class]) : @"nil",
        tapView ? NSStringFromClass([tapView class]) : @"nil",
        rootView ? NSStringFromClass([rootView class]) : @"nil",
        (rootView && rootView == tapView) ? @"是" : @"否"];
}

// v1.3: recent-pages record (last 30 real viewDidAppear class names;
// plugin classes excluded) and the throttled share scan used by the
// generic UIViewController hooks below.
static void DHRecordRecentPage(NSString *clsName) {
    if (!clsName.length || [clsName hasPrefix:@"DH"]) return;
    if (!dhRecentPages) dhRecentPages = [NSMutableArray array];
    if ([dhRecentPages.lastObject isEqualToString:clsName]) return;
    [dhRecentPages addObject:clsName];
    while (dhRecentPages.count > 30) [dhRecentPages removeObjectAtIndex:0];
}

static void DHScanShareThrottled(id vc) {
    if (!vc) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (vc == dhShareLastVC && now - dhShareLastScan < 0.5) return;
    dhShareLastScan = now;
    dhShareLastVC = vc;
    DHApplyShareButtons(vc);
}

// ---------- our own settings page (pushed from the Settings top row; modal fallback via DHOpenSettingsFrom) ----------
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
    // v1.4 (B): header card — icon + plugin name + version + summary.
    // Grouped table, system colours only, adapts to light/dark.
    CGFloat w = [UIScreen mainScreen].bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 108)];
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16, 12, w - 32, 84)];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.masksToBounds = YES;
    UIImageView *iconView = [[UIImageView alloc] initWithFrame:CGRectMake(14, 14, 56, 56)];
    iconView.backgroundColor = [UIColor systemBlueColor];
    iconView.layer.cornerRadius = 14;
    iconView.clipsToBounds = YES;
    iconView.contentMode = UIViewContentModeCenter;
    UIImage *icon = [UIImage systemImageNamed:@"slider.horizontal.3"];
    if (icon) {
        iconView.image = icon;
        iconView.tintColor = [UIColor whiteColor];
    }
    [card addSubview:iconView];
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(82, 14, w - 32 - 82 - 14, 26)];
    name.text = @"DouyinHelper";
    name.font = [UIFont boldSystemFontOfSize:21];
    name.textColor = [UIColor labelColor];
    [card addSubview:name];
    UILabel *ver = [[UILabel alloc] initWithFrame:CGRectMake(82, 42, w - 32 - 82 - 14, 18)];
    ver.text = @"抖音助手 · v1.4";
    ver.font = [UIFont systemFontOfSize:13];
    ver.textColor = [UIColor secondaryLabelColor];
    [card addSubview:ver];
    UILabel *sum = [[UILabel alloc] initWithFrame:CGRectMake(82, 60, w - 32 - 82 - 14, 18)];
    sum.text = @"评论排序 · 分享去建群 · 四区手势";
    sum.font = [UIFont systemFontOfSize:13];
    sum.textColor = [UIColor secondaryLabelColor];
    [card addSubview:sum];
    [header addSubview:card];
    self.tableView.tableHeaderView = header;
}

- (void)dhDone {
    // v1.3: pushed from the Settings top row -> pop; modal fallback -> dismiss.
    if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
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

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开启后，评论面板顶部会出现排序图标；选中的排序会一直保持，直到下次手动切换。";
    if (section == 1) return @"多选联系人时，底部只留“分别发送”，并拉宽到整行。";
    return @"在播放页双击 / 长按屏幕的四个区域，可分别指定操作；选“默认”时保持抖音原生行为。";
}

- (NSString *)zoneLabel:(NSInteger)row {
    NSInteger zone = row / 2 + 1;
    BOOL isLong = (row % 2) == 1;
    return [NSString stringWithFormat:@"%ld区 %@", (long)zone, isLong ? @"长按" : @"双击"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    // v1.4 (B): Subtitle style everywhere so each row can carry a
    // small explanation; SF Symbol icon per row, system colours only.
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DHCellSub"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"DHCellSub"];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.detailTextLabel.text = nil;
    cell.imageView.image = nil;
    cell.imageView.tintColor = [UIColor systemBlueColor];
    if (indexPath.section == 0 && indexPath.row == 0) {
        cell.textLabel.text = @"评论排序";
        cell.detailTextLabel.text = @"开启后评论顶部出现排序图标";
        cell.imageView.image = [UIImage systemImageNamed:@"arrow.up.arrow.down"];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = DHCommentSortEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(commentSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 0 && indexPath.row == 1) {
        cell.textLabel.text = @"当前排序";
        cell.detailTextLabel.text = DHSortModeDisplayName(DHSortMode());
        cell.imageView.image = [UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 1) {
        cell.textLabel.text = @"隐藏“建群并发送”";
        cell.detailTextLabel.text = @"多选时只留“分别发送”，拉宽到整行";
        cell.imageView.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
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
        cell.imageView.image = [UIImage systemImageNamed:isLong ? @"hand.tap.fill" : @"hand.tap"];
        cell.imageView.tintColor = [UIColor systemOrangeColor];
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

// ---------- diagnosis report page (v1.3) ----------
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

// ---------- settings top row (v1.3, SETTINGS_ROW_CHECK_v13.md) ----------
// Scheme B: hook AWESettingBaseViewController's dataSource methods
// (AWESettingsTableViewController itself declares none). Every hook
// is gated by isMemberOfClass:[AWESettingsTableViewController class]
// so the 30+ sub-settings pages are untouched. Section 0 gains one
// row ("DouyinHelper >"); all other section-0 rows are translated
// row-1 before calling %orig. willDisplayCell is translated too
// (controller binding wins over corner-type risk — verify the top
// corner radius on device). No heightForRow hook exists; do not
// invent one and do not touch tableView.rowHeight.
static BOOL DHIsRootSettingsPage(id vc) {
    Class rootCls = NSClassFromString(@"AWESettingsTableViewController");
    if (!rootCls) return NO;
    return [vc isMemberOfClass:rootCls];
}

// Diagnosis: how many sections, how many rows section 0 has, and its
// first title. The identity of section 0 is not known statically.
static void DHRecordSettingsInfo(id settingsVC) {
    id vm = DHValueForKeySafe(settingsVC, @"viewModel");
    if (!vm) vm = DHIvarValue(settingsVC, "viewModel");
    if (!vm) vm = DHIvarValue(settingsVC, "_viewModel");
    NSArray *sections = DHValueForKeySafe(vm, @"sectionDataArray");
    if (![sections isKindOfClass:[NSArray class]]) {
        dhSettingsSectionCount = -1;
        return;
    }
    dhSettingsSectionCount = (NSInteger)sections.count;
    dhSettingsSection0Rows = -1;
    dhSettingsSection0FirstTitle = nil;
    if (sections.count > 0) {
        NSArray *items = DHValueForKeySafe(sections[0], @"itemArray");
        if ([items isKindOfClass:[NSArray class]]) {
            dhSettingsSection0Rows = (NSInteger)items.count;
            if (items.count > 0) {
                NSString *t = DHValueForKeySafe(items[0], @"title");
                if ([t isKindOfClass:[NSString class]]) dhSettingsSection0FirstTitle = [t copy];
            }
        }
    }
}

// v1.4 (C): the row must be a real card row, not a bare cell.
// Native cards (SETTINGS_CELL_CHECK_v14.md §1) are a _containerView
// inside the cell: BGCardSolid background, 10pt rounded mask, 16pt
// side insets, title + chevron inside the container, cell itself
// transparent with no selection style. Our v1.3 plain cell had none
// of that, so it floated outside the card. This subclass rebuilds
// the container (approach ② in the report — the native-cell route
// needs a cellType enum value that is not statically known).
@interface DHSettingsRowCell : UITableViewCell
@property (nonatomic, strong) UIView *dhContainer;
@property (nonatomic, strong) UILabel *dhTitleLabel;
@property (nonatomic, strong) UIImageView *dhChevron;
@end

@implementation DHSettingsRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        UIView *container = [[UIView alloc] init];
        // BGCardSolid is a dynamic colour (light/dark each have one);
        // take it from AWEUIColor at runtime, never hard-code RGB.
        Class aweColorCls = NSClassFromString(@"AWEUIColor");
        UIColor *cardColor = nil;
        if (aweColorCls && [aweColorCls respondsToSelector:@selector(colorNamed:)]) {
            @try { cardColor = [aweColorCls performSelector:@selector(colorNamed:) withObject:@"BGCardSolid"]; } @catch (NSException *e) { cardColor = nil; }
        }
        container.backgroundColor = [cardColor isKindOfClass:[UIColor class]] ? cardColor : [UIColor secondarySystemGroupedBackgroundColor];
        container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.contentView addSubview:container];
        self.dhContainer = container;
        UILabel *title = [[UILabel alloc] init];
        title.text = @"DouyinHelper";
        title.font = [UIFont systemFontOfSize:17];
        title.textColor = [UIColor labelColor];
        [container addSubview:title];
        self.dhTitleLabel = title;
        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        chevron.tintColor = [UIColor tertiaryLabelColor];
        chevron.contentMode = UIViewContentModeScaleAspectFit;
        [container addSubview:chevron];
        self.dhChevron = chevron;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    if (w <= 0 || h <= 0) return;
    // 16pt side insets (right -16 confirmed in the report, left 16
    // is the symmetric inference); container fills the row height.
    self.dhContainer.frame = CGRectMake(16, 0, w - 32, h);
    // First row of the card: round only the top two corners, 10pt.
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:self.dhContainer.bounds
        byRoundingCorners:(UIRectCornerTopLeft | UIRectCornerTopRight)
        cornerRadii:CGSizeMake(10, 10)];
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = self.dhContainer.bounds;
    mask.path = path.CGPath;
    self.dhContainer.layer.mask = mask;
    self.dhTitleLabel.frame = CGRectMake(16, 0, w - 32 - 16 - 32, h);
    self.dhChevron.frame = CGRectMake(w - 32 - 16 - 12, (h - 18) / 2, 12, 18);
}

@end

static UITableViewCell *DHMakeSettingsRowCell(UITableView *tableView) {
    DHSettingsRowCell *cell = (DHSettingsRowCell *)[tableView dequeueReusableCellWithIdentifier:@"DHSettingsRow"];
    if (!cell) {
        cell = [[DHSettingsRowCell alloc] initWithStyle:UITableViewCellStyleDefault
                                        reuseIdentifier:@"DHSettingsRow"];
    }
    cell.dhTitleLabel.text = @"DouyinHelper";
    return cell;
}

static void DHOpenSettingsFrom(id settingsVC) {
    DHSettingsViewController *vc = [[DHSettingsViewController alloc] init];
    UINavigationController *nav = nil;
    if ([settingsVC respondsToSelector:@selector(navigationController)]) {
        @try { nav = [settingsVC navigationController]; } @catch (NSException *e) { nav = nil; }
    }
    if (nav) {
        [nav pushViewController:vc animated:YES];
        return;
    }
    // Fallback: modal (same as the old footer path).
    UINavigationController *modalNav = [[UINavigationController alloc] initWithRootViewController:vc];
    UIViewController *top = DHTopViewController();
    [top presentViewController:modalNav animated:YES completion:nil];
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
// v1.4 (E): also re-apply after updateSendButtonState (header:
// - updateSendButtonState // v16@0:8), which can re-title the send
// button without going through updateSendButtonWithSelectdCount:.
- (void)updateSendButtonState {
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

// v1.4 (D): true double-tap entry. Feed double-tap is synthesised
// in software from the single-tap recogniser (GESTURE_CHECK_v14 §2):
// tapGesture -> _onVideoPlayerViewClicked: ->
// _onVideoPlayerViewDoubleClicked: -> onPlayer:didDoubleClick:.
// Skipping %orig here stops the native double-tap like. The old
// AWEDPlayerInteractionView.handleResponse* hooks are deleted: those
// methods are single-instruction stubs to a hasResponded query and
// are never called on the feed path, and that class is an NSObject,
// not a UIView, so a point taken from it was meaningless.
%hook AWEAwemeBaseViewController
- (void)_onVideoPlayerViewClicked:(id)arg1 {
    dhTapClickHookCount++;
    DHRecordGestureProbe(self);
    %orig;
}
- (void)_onVideoPlayerViewDoubleClicked:(id)arg1 {
    dhDoubleHookCount++;
    DHRecordGestureProbe(self);
    UIView *rootView = nil;
    if ([self respondsToSelector:@selector(playerGestureRootView)]) {
        @try { rootView = [self playerGestureRootView]; } @catch (NSException *e) { rootView = nil; }
    }
    if (![rootView isKindOfClass:[UIView class]]) rootView = self.view;
    CGPoint point = CGPointZero;
    BOOL havePoint = NO;
    if ([arg1 isKindOfClass:[NSValue class]]) {
        point = [(NSValue *)arg1 CGPointValue];
        havePoint = YES;
    } else if ([arg1 isKindOfClass:[UIGestureRecognizer class]]) {
        point = [(UIGestureRecognizer *)arg1 locationInView:rootView];
        havePoint = YES;
    }
    if (!havePoint) {
        id tap = nil;
        if ([self respondsToSelector:@selector(tapGesture)]) {
            @try { tap = [self tapGesture]; } @catch (NSException *e) { tap = nil; }
        }
        if ([tap isKindOfClass:[UIGestureRecognizer class]]) {
            point = [(UIGestureRecognizer *)tap locationInView:rootView];
            havePoint = YES;
        }
    }
    if (havePoint && rootView) {
        // Convert the point into rootView coordinates if it came
        // from another view (tap recogniser's view is the root view
        // itself, so this is normally a no-op).
        if (DHHandleGestureAtPoint(rootView, point, NO)) return;
    }
    %orig;
}
%end

%hook AWEPlayInteractionSpeedController
- (void)handleLongPressFastSpeedStart:(CGPoint)arg1 {
    dhSpeedHookCount++;
    // v1.4 (D): v1.3 only swallowed the long press here without
    // acting, so a configured long-press action never ran. Perform
    // it (DHHandleGestureAtPoint dedupes against the menu
    // controller firing for the same press) and skip %orig so the
    // native 2x speed does not also start.
    UIView *rootView = DHTopViewController().view;
    if (!rootView) rootView = DHKeyWindow();
    if (rootView && DHHandleGestureAtPoint(rootView, arg1, YES)) return;
    %orig;
}
%end

%hook AWEPlayInteractionLongPressPanelController
- (void)showDislikeOnVideo:(id)arg1 {
    dhPanelHookCount++;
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
        UIView *rootView = DHTopViewController().view;
        if (!rootView) rootView = DHKeyWindow();
        if (rootView && DHHandleGestureAtPoint(rootView, point, YES)) return;
    }
    %orig;
}
%end

// v1.3: the REAL "我 → 设置" entry — top row via the base class
// dataSource hooks (see helpers above). The old footer hooks on
// AWESettingsTableViewController / FlowKit are deleted.
%hook AWESettingBaseViewController
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!DHIsRootSettingsPage(self)) return %orig;
    if (section == 0) DHRecordSettingsInfo(self);
    NSInteger n = %orig;
    return section == 0 ? n + 1 : n;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) return %orig;
    if (indexPath.section == 0 && indexPath.row == 0) return DHMakeSettingsRowCell(tableView);
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        UITableViewCell *cell = %orig(tableView, translated);
        // v1.4 (C): the native first row (translated row 0) gets
        // cornerType 1 (top rounded) from %orig, but our row above
        // it already rounds the card top. Reset it to 0 (middle, no
        // rounding) so the junction has no double-rounded notch.
        if (indexPath.row == 1 && [cell respondsToSelector:@selector(setCornerType:)]) {
            @try { [(AWESettingsTableViewCell *)cell setCornerType:0]; } @catch (NSException *e) {}
        }
        return cell;
    }
    return %orig;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) { %orig; return; }
    if (indexPath.section == 0 && indexPath.row == 0) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        DHOpenSettingsFrom(self);
        return;
    }
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        %orig(tableView, translated);
        return;
    }
    %orig;
}
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) { %orig; return; }
    if (indexPath.section == 0 && indexPath.row == 0) return;
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        %orig(tableView, cell, translated);
        return;
    }
    %orig;
}
- (void)tableView:(UITableView *)tableView didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) { %orig; return; }
    if (indexPath.section == 0 && indexPath.row == 0) return;
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        %orig(tableView, cell, translated);
        return;
    }
    %orig;
}
%end

// v1.3 fallback: if any of the Swift/ObjC %hooks above never registered
// (e.g. their framework was not loaded when the tweak initialised),
// this UIViewController hook still fires for every VC appearance and
// dispatches by runtime class name. It records the last 30 real pages
// and runs the throttled share scan on layout. No footer is installed.
%hook UIViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    DHInstallDiagButton();
    NSString *clsName = NSStringFromClass([self class]);
    DHRecordRecentPage(clsName);
    // Settings page: only the exact root class counts.
    if ([clsName isEqualToString:@"AWESettingsTableViewController"]) dhSeenSettingsVC = [clsName copy];
    if ([clsName isEqualToString:@"_TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController"]) {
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
- (void)viewDidLayoutSubviews {
    %orig;
    DHScanShareThrottled(self);
}
%end

// ================= constructor (must be last: %init references the
// hook symbols generated from the %hook blocks above) =================
%ctor {
    %init;
    NSLog(@"[DouyinHelper] loaded v1.4");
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
