#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <objc/runtime.h>
#import <objc/message.h>

// DouyinHelper v1.5 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
// v1.5 changes (see DOWNLOAD_CHECK_v15.md / SHARE_CHECK_v15.md):
// (A) Share: 11 trigger points — factory +shareListViewControllerWithModel:
// (records the VC class actually built), +transferToShareListWithModel:,
// -p_openSharePanelWithTransferModel:config:, half-screen container
// initWithRootViewController: / viewDidAppear: / viewWillLayoutSubviews
// (it has NO viewDidLayoutSubviews — never hook a method that does not
// exist), outer container viewDidLayoutSubviews, panel VC viewDidAppear:,
// plus a 0.5s keyWindow tick (four-level funnel, 3-miss disarm, 60s cap,
// main queue only, no NSTimer). Probe is now written on every scan
// attempt (gate pass/fail, per-attribute gate results, factory VC class,
// titleLabel.text, parent chain, appear/layout counters, startup stamp).
// Widening converts both buttons into bottomButtonView coordinates
// first (they may live in different superviews), then converts back.
// (B) Download: aweme now comes from dhInteractor.model (the long-press
// entries' rootView is a plain container view with no model, so the old
// code silently returned on aweme==nil). Video URL is h264URL.
// originURLList first (DYYY: no playwm->play replacement anywhere —
// h264URL itself is the watermark-free address); HTTP status is
// checked; UISaveVideoAtPathToSavedPhotosAlbum runs on the main queue;
// success/failure always toast + go to the diagnosis probe. Album
// (awemeType==68) saves every image, watermarkFreeUrlList first.
// (C) Four new watermark-free saves, all switches in the settings
// second page: album images (gesture "强行下载视频"档, same slot),
// comment images (SaveImageElement hook, params.selectdComment only —
// context.selectdComment does NOT exist in 41.4.0), comment stickers
// (same element, sticker first), chat stickers (emoticon preview
// button + long-press bubble menu item; only the two overloads WITH
// menuPanelOptions exist — the legacy one does not, and is not hooked).
// (D) Comment-sort perf: default mode skips reorder; re-sort only when
// the mode changed or sections grew; model reads cached per pass;
// sort button positioned once; share scan no longer runs on every VC
// layout (class-name prefilter); diag button installed once; closing
// the comment panel never triggers a full re-sort.
// (E) Gestures: a configured non-default action that actually runs
// fires one medium haptic (switch in settings, default on).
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
static void DHApplyShareButtonsFrom(id vc, NSString *trigger);
static void DHArmShareTick(NSString *trigger);
static void DHPerformGestureAction(NSString *action, CGPoint point, UIView *interactionView);
static void DHDownloadAweme(id aweme, UIViewController *fromVC);
static void DHDownloadURLStringToPhotos(NSString *urlString, BOOL isVideo, NSString *label);
static id DHDownloadHelperShared(void);
static BOOL DHHandleCommentLongPressSave(id element);
static void DHSaveChatStickerFromCell(id cell);
static void DHSaveEmoticonModel(id model);
static BOOL DHGestureHapticsEnabled(void);
static BOOL DHSaveAlbumEnabled(void);
static BOOL DHSaveCommentImageEnabled(void);
static BOOL DHSaveCommentStickerEnabled(void);
static BOOL DHSaveChatStickerEnabled(void);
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
static BOOL dhSortButtonPositioned = NO;
static BOOL dhCommentPanelVisible = NO;
// v1.5: share probe (every scan attempt) + factory/container counters.
static NSInteger dhShareScanAttempts = 0;
static NSInteger dhShareGatePasses = 0;
static NSString *dhShareFactoryVCName = nil;
static NSString *dhShareTitleText = nil;
static NSString *dhShareContentVCName = nil;
static NSString *dhShareParentChain = nil;
static NSString *dhShareLastTrigger = nil;
static NSInteger dhShareContactLayoutCount = 0;
static NSInteger dhShareContainerAppearCount = 0;
static NSInteger dhShareContainerLayoutCount = 0;
static BOOL dhShareTickArmed = NO;
static NSInteger dhShareTickCount = 0;
static NSInteger dhShareTickMisses = 0;
static NSTimeInterval dhStartupTime = 0;
// v1.5: download / save probes.
static NSString *dhDownloadProbe = nil;
static NSString *dhCommentSaveProbe = nil;
static NSString *dhChatSaveProbe = nil;
// v1.5: perf timings (ms).
static double dhSortLastMs = -1;
static double dhPageHookLastMs = -1;
static double dhPageHookMaxMs = 0;
// v1.5: sort cache + last applied output (skip no-op re-sorts).
static NSMutableDictionary *dhModelCache = nil;
static NSString *dhLastSortMode = nil;
static NSArray *dhLastSortOutput = nil;
static const NSInteger kDHEmoticonSaveTag = 987002;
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

// v1.5: new save switches (all default on) + gesture haptics (default on).
static BOOL DHSaveAlbumEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveAlbumEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveAlbumEnabled"];
}

static BOOL DHSaveCommentImageEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveCommentImageEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveCommentImageEnabled"];
}

static BOOL DHSaveCommentStickerEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveCommentStickerEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveCommentStickerEnabled"];
}

static BOOL DHSaveChatStickerEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveChatStickerEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveChatStickerEnabled"];
}

static BOOL DHGestureHapticsEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperGestureHapticsEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperGestureHapticsEnabled"];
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
            @"AWESettingBaseViewController",
            // v1.5 share triggers + save entries.
            @"AWEIMShareServiceUtils",
            @"AWEIMShareModuleService",
            @"AWEIMHalfScreenContainerViewController",
            @"AWESharePanelContainerViewController",
            @"AWESharePanelViewController",
            @"_TtC33AWECommentLongPressPanelSwiftImpl37CommentLongPressPanelSaveImageElement",
            @"AWEIMEmoticonPreviewV2",
            @"AWEIMCustomMenuComponent"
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
    [r appendFormat:@"DouyinHelper 诊断报告\n抖音版本: %@\n插件版本: v1.5\n启动时间: %@\n\n", dv ?: @"?",
        dhStartupTime > 0 ? [[NSDate dateWithTimeIntervalSince1970:dhStartupTime] description] : @"?"];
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
    [r appendFormat:@"开关（隐藏建群）: %@\n扫描尝试: %ld 次\n门通过: %ld 次\n找到的按钮数: %ld\n建群+分别配对: %@\n隐藏/扩宽应用次数: %ld\n最近触发: %@\n工厂建出VC: %@\n面板标题: %@\n容器内容VC: %@\n父链: %@\n联系人VC布局: %ld 次\n容器出现: %ld 次\n容器布局: %ld 次\nkeyWindow tick: 已跑 %ld 次 / 连续miss %ld 次 / 已武装: %@\n",
        DHShareHideEnabled() ? @"开" : @"关",
        (long)dhShareScanAttempts, (long)dhShareGatePasses,
        (long)dhShareCandidatesFound,
        dhSharePairFound ? @"是" : @"否",
        (long)dhShareApplyCount,
        dhShareLastTrigger ?: @"（无）",
        dhShareFactoryVCName ?: @"（未见工厂调用）",
        dhShareTitleText ?: @"（未知）",
        dhShareContentVCName ?: @"（未知）",
        dhShareParentChain ?: @"（未知）",
        (long)dhShareContactLayoutCount,
        (long)dhShareContainerAppearCount,
        (long)dhShareContainerLayoutCount,
        (long)dhShareTickCount, (long)dhShareTickMisses,
        dhShareTickArmed ? @"是" : @"否"];
    [r appendString:@"\n【下载 / 保存】\n"];
    [r appendFormat:@"下载探查: %@\n评论保存探查: %@\n聊天表情探查: %@\n",
        dhDownloadProbe ?: @"（未下载过）",
        dhCommentSaveProbe ?: @"（未保存过）",
        dhChatSaveProbe ?: @"（未保存过）"];
    [r appendString:@"\n【性能】\n"];
    [r appendFormat:@"最近一次排序耗时: %@\n最近一次页面切换hook耗时: %.2f ms（最大 %.2f ms）\n",
        dhSortLastMs < 0 ? @"（未跑过）" : [NSString stringWithFormat:@"%.2f ms", dhSortLastMs],
        dhPageHookLastMs < 0 ? -1 : dhPageHookLastMs, dhPageHookMaxMs];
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
// v1.5 (DOWNLOAD_CHECK_v15.md §3): the old code took aweme from
// interactionView.model — the long-press entries pass the top VC's
// plain container view, which has no model, so aweme was nil and
// DHDownloadAweme returned silently. Callers must now resolve the
// aweme via DHCurrentAweme (interactor.model first). Video URL is
// h264URL.originURLList first (DYYY: h264URL itself is the
// watermark-free address; no playwm->play replacement anywhere in
// DYYY). HTTP status is checked, UISaveVideo runs on the main queue,
// and every outcome toasts + writes dhDownloadProbe.
@interface DHDownloadHelper : NSObject
- (void)downloadAweme:(id)aweme fromViewController:(UIViewController *)fromVC;
- (void)downloadAlbumImages:(id)aweme;
- (void)video:(NSString *)videoPath didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo;
@end

// First usable NSString in an AWEURLModel's originURLList; falls back
// to URLList (same list under another accessor, per §2.5 item 2).
static NSString *DHOriginURLString(id urlModel) {
    if (!urlModel) return nil;
    NSArray *list = DHValueForKeySafe(urlModel, @"originURLList");
    if (![list isKindOfClass:[NSArray class]] || !list.count) {
        @try { list = [urlModel URLList]; } @catch (NSException *e) { list = nil; }
    }
    if (![list isKindOfClass:[NSArray class]]) return nil;
    for (id u in list) {
        if ([u isKindOfClass:[NSString class]] && [(NSString *)u length]) return (NSString *)u;
    }
    return nil;
}

static NSString *DHURLHostHint(NSString *urlString) {
    if (![urlString isKindOfClass:[NSString class]]) return @"(nil)";
    NSString *hint = [urlString substringToIndex:MIN(80, urlString.length)];
    return hint;
}

// Generic download-to-Photos: NSURLSession -> tmp file -> Photos.
// isVideo: UISaveVideoAtPathToSavedPhotosAlbum (main queue).
// image: PHAssetCreationRequest with the file as-is (keeps the
// original bytes; a webp/heic that Photos will not take as a file
// falls back to UIImageWriteToSavedPhotosAlbum of the decoded frame).
static void DHDownloadURLStringToPhotos(NSString *urlString, BOOL isVideo, NSString *label) {
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        DHShowToast(@"拿不到下载地址");
        return;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { DHShowToast(@"下载地址无效"); return; }
    NSString *ext = isVideo ? @"mp4" : (url.pathExtension.length ? url.pathExtension : @"jpg");
    NSString *shortLabel = label ?: (isVideo ? @"视频" : @"图片");
    DHShowToast([NSString stringWithFormat:@"开始下载%@…", shortLabel]);
    NSURLSession *session = [NSURLSession sharedSession];
    NSURLSessionDownloadTask *task = [session downloadTaskWithURL:url completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSInteger status = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) status = [(NSHTTPURLResponse *)response statusCode];
        if (error || !location || (status >= 400)) {
            dhDownloadProbe = [NSString stringWithFormat:@"%@ url=%@ http=%ld error=%@ 结果=下载失败",
                shortLabel, DHURLHostHint(urlString), (long)status, error ? error.localizedDescription : @"(无location)"];
            DHShowToast([NSString stringWithFormat:@"%@下载失败%@", shortLabel, status >= 400 ? [NSString stringWithFormat:@"（HTTP %ld）", (long)status] : @""]);
            return;
        }
        NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"douyinhelper_%@.%@", [[NSProcessInfo processInfo] globallyUniqueString], ext]];
        NSError *moveError = nil;
        [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
        if (![[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:tmpPath] error:&moveError]) {
            dhDownloadProbe = [NSString stringWithFormat:@"%@ url=%@ http=%ld 结果=移临时文件失败 %@",
                shortLabel, DHURLHostHint(urlString), (long)status, moveError.localizedDescription];
            DHShowToast(@"保存失败");
            return;
        }
        if (isVideo) {
            // UISaveVideoAtPathToSavedPhotosAlbum must run on the main
            // queue (v1.4 called it on the download callback thread,
            // where its completion selector may never fire).
            dispatch_async(dispatch_get_main_queue(), ^{
                UISaveVideoAtPathToSavedPhotosAlbum(tmpPath, DHDownloadHelperShared(), @selector(video:didFinishSavingWithError:contextInfo:), NULL);
            });
            dhDownloadProbe = [NSString stringWithFormat:@"%@ url=%@ http=%ld 结果=已下载，正在存相册",
                shortLabel, DHURLHostHint(urlString), (long)status];
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];
            [req addResourceWithType:PHAssetResourceTypePhoto fileURL:[NSURL fileURLWithPath:tmpPath] options:nil];
        } completionHandler:^(BOOL success, NSError *phError) {
            if (success) {
                dhDownloadProbe = [NSString stringWithFormat:@"%@ url=%@ http=%ld 结果=已保存到相册",
                    shortLabel, DHURLHostHint(urlString), (long)status];
                DHShowToast(@"已保存到相册");
                [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
            } else {
                // Fallback: decode one frame and save as a plain image
                // (covers webp/heic the file-resource path rejects).
                NSData *data = [NSData dataWithContentsOfFile:tmpPath];
                UIImage *img = data ? [UIImage imageWithData:data] : nil;
                if (img) {
                    UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil);
                    dhDownloadProbe = [NSString stringWithFormat:@"%@ url=%@ http=%ld 结果=文件入库失败，已按解码图片保存 (%@)",
                        shortLabel, DHURLHostHint(urlString), (long)status, phError.localizedDescription];
                    DHShowToast(@"已保存到相册");
                } else {
                    dhDownloadProbe = [NSString stringWithFormat:@"%@ url=%@ http=%ld 结果=存相册失败 %@",
                        shortLabel, DHURLHostHint(urlString), (long)status, phError.localizedDescription];
                    DHShowToast(@"保存到相册失败");
                }
                [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
            }
        }];
    }];
    [task resume];
}

@implementation DHDownloadHelper

- (void)downloadAweme:(id)aweme fromViewController:(UIViewController *)fromVC {
    id video = DHValueForKeySafe(aweme, @"video");
    if (!video) {
        dhDownloadProbe = @"视频 aweme.video=nil 结果=拿不到视频地址";
        DHShowToast(@"拿不到视频地址");
        return;
    }
    // Album (awemeType==68): the gesture "强行下载视频" slot saves
    // every image instead (same slot, no new action — task §3).
    if (DHSaveAlbumEnabled()) {
        NSNumber *type = DHValueForKeySafe(aweme, @"awemeType");
        NSArray *album = DHValueForKeySafe(aweme, @"albumImages");
        if ([type longLongValue] == 68 && [album isKindOfClass:[NSArray class]] && album.count > 0) {
            [self downloadAlbumImages:aweme];
            return;
        }
    }
    // Video: h264URL.originURLList first (DYYY, watermark-free),
    // then playURL.originURLList, then downloadURL.originURLList.
    // The old highest-bitrate playAddr was a playwm (watermarked)
    // address and is no longer the first choice.
    NSString *urlString = DHOriginURLString(DHValueForKeySafe(video, @"h264URL"));
    NSString *source = @"h264URL.originURLList";
    if (!urlString.length) {
        urlString = DHOriginURLString(DHValueForKeySafe(video, @"playURL"));
        source = @"playURL.originURLList";
    }
    if (!urlString.length) {
        urlString = DHOriginURLString(DHValueForKeySafe(video, @"downloadURL"));
        source = @"downloadURL.originURLList";
    }
    BOOL prevent = [DHValueForKeySafe(aweme, @"preventDownload") boolValue];
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        dhDownloadProbe = [NSString stringWithFormat:@"视频 来源=%@ preventDownload=%@ 结果=拿不到视频地址", source, prevent ? @"YES" : @"NO"];
        DHShowToast(@"拿不到视频地址");
        return;
    }
    dhDownloadProbe = [NSString stringWithFormat:@"视频 来源=%@ preventDownload=%@ url=%@ 结果=开始下载",
        source, prevent ? @"YES" : @"NO", DHURLHostHint(urlString)];
    DHDownloadURLStringToPhotos(urlString, YES, @"视频");
}

- (void)downloadAlbumImages:(id)aweme {
    NSArray *album = DHValueForKeySafe(aweme, @"albumImages");
    if (![album isKindOfClass:[NSArray class]] || !album.count) {
        DHShowToast(@"这条不是图文");
        return;
    }
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    NSInteger livePhotoSkipped = 0;
    for (id img in album) {
        // Watermark-free list first (41.4.0 has it; DYYY never used
        // it), then urlList skipping ".image" placeholder URLs.
        NSArray *freeList = DHValueForKeySafe(img, @"watermarkFreeUrlList");
        NSString *picked = nil;
        NSString *pickedFrom = nil;
        if ([freeList isKindOfClass:[NSArray class]]) {
            for (id u in freeList) {
                if ([u isKindOfClass:[NSString class]] && [(NSString *)u length]) { picked = u; pickedFrom = @"watermarkFreeUrlList"; break; }
            }
        }
        if (!picked) {
            NSArray *urlList = DHValueForKeySafe(img, @"urlList");
            if ([urlList isKindOfClass:[NSArray class]]) {
                for (id u in urlList) {
                    if (![u isKindOfClass:[NSString class]] || ![(NSString *)u length]) continue;
                    if ([[(NSString *)u pathExtension] isEqualToString:@"image"]) continue;
                    picked = u; pickedFrom = @"urlList"; break;
                }
                if (!picked && urlList.count) {
                    id first = urlList[0];
                    if ([first isKindOfClass:[NSString class]]) { picked = first; pickedFrom = @"urlList[0]"; }
                }
            }
        }
        if (DHValueForKeySafe(img, @"clipVideo")) livePhotoSkipped++;
        if (picked) [urls addObject:picked];
        else dhDownloadProbe = [NSString stringWithFormat:@"图文 第%lu张无可用地址（%@）", (unsigned long)urls.count, pickedFrom ?: @"无urlList"];
    }
    if (!urls.count) {
        dhDownloadProbe = @"图文 结果=没有一张图拿到地址";
        DHShowToast(@"拿不到图片地址");
        return;
    }
    dhDownloadProbe = [NSString stringWithFormat:@"图文 共%lu张 拿到地址%lu张 实况图%ld张（只存图片，视频部分暂不合成） 结果=开始下载",
        (unsigned long)album.count, (unsigned long)urls.count, (long)livePhotoSkipped];
    DHShowToast([NSString stringWithFormat:@"开始保存 %lu 张图片…", (unsigned long)urls.count]);
    for (NSUInteger i = 0; i < urls.count; i++) {
        NSString *label = [NSString stringWithFormat:@"图片%lu/%lu", (unsigned long)(i + 1), (unsigned long)urls.count];
        DHDownloadURLStringToPhotos(urls[i], NO, label);
    }
}

- (void)video:(NSString *)videoPath didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    if (error) {
        dhDownloadProbe = [NSString stringWithFormat:@"视频 结果=存相册失败 %@", error.localizedDescription];
        DHShowToast(@"保存到相册失败");
    } else {
        dhDownloadProbe = @"视频 结果=已保存到相册";
        DHShowToast(@"已保存到相册");
        [[NSFileManager defaultManager] removeItemAtPath:videoPath error:nil];
    }
}

@end

static id DHDownloadHelperShared(void) {
    static DHDownloadHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHDownloadHelper alloc] init]; });
    return helper;
}

static void DHDownloadAweme(id aweme, UIViewController *fromVC) {
    if (!aweme) {
        // v1.5: never fail silently — the old code returned here with
        // no toast and no probe, which is why "long-press download
        // does nothing" was undiagnosable.
        dhDownloadProbe = @"视频 aweme=nil 结果=拿不到当前视频";
        DHShowToast(@"拿不到当前视频");
        return;
    }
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

// ---------- comment / chat sticker saves (v1.5) ----------
// Comment images + stickers share the long-press menu's own
// SaveImageElement (DYYY §1.3 entry B). The 41.4.0 context has NO
// selectdComment method — only context.params.selectdComment
// (DOWNLOAD_CHECK_v15 §2.3); calling [context selectdComment] would
// throw unrecognized selector, so it is never called here.
static void DHSaveEmoticonModel(id model) {
    if (!model) { DHShowToast(@"拿不到表情"); return; }
    NSString *urlString = DHValueForKeySafe(model, @"animate_url");
    NSString *source = @"animate_url";
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        urlString = DHValueForKeySafe(model, @"static_url");
        source = @"static_url";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        urlString = DHOriginURLString(DHValueForKeySafe(model, @"animateURLModel"));
        source = @"animateURLModel.originURLList";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        dhChatSaveProbe = @"表情预览 模型无可用地址";
        DHShowToast(@"拿不到表情地址");
        return;
    }
    dhChatSaveProbe = [NSString stringWithFormat:@"表情预览 来源=%@ url=%@", source, DHURLHostHint(urlString)];
    DHDownloadURLStringToPhotos(urlString, NO, @"表情包");
}

static void DHSaveChatStickerFromCell(id cell) {
    if (!DHSaveChatStickerEnabled()) return;
    id ctx = DHValueForKeySafe(cell, @"currentContext");
    id message = DHValueForKeySafe(ctx, @"message");
    Class giphyCls = NSClassFromString(@"AWEIMGiphyMessage");
    if (!giphyCls || ![message isKindOfClass:giphyCls]) {
        dhChatSaveProbe = @"聊天长按 非表情消息，未保存";
        DHShowToast(@"这条不是表情包");
        return;
    }
    NSString *urlString = DHOriginURLString(DHValueForKeySafe(message, @"giphyURL"));
    NSString *source = @"giphyURL.originURLList";
    if (!urlString.length) {
        urlString = DHValueForKeySafe(message, @"animateURL");
        source = @"animateURL";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        urlString = DHValueForKeySafe(message, @"displayIconURL");
        source = @"displayIconURL";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        dhChatSaveProbe = @"聊天长按 表情消息无可用地址";
        DHShowToast(@"拿不到表情地址");
        return;
    }
    dhChatSaveProbe = [NSString stringWithFormat:@"聊天长按 来源=%@ url=%@", source, DHURLHostHint(urlString)];
    DHDownloadURLStringToPhotos(urlString, NO, @"表情包");
}

// v1.5: append a "保存表情" item to a chat bubble menu list, but
// only for sticker (AWEIMGiphyMessage) messages. The menu model is
// built via NSClassFromString + KVC — its superclass is not
// statically resolvable, so it is never declared here. Only the two
// overloads WITH menuPanelOptions exist in 41.4.0 (the legacy one
// without it does not); the hooks below cover exactly those two.
static id DHChatMenuListByAddingSave(id menuItemList, id cell) {
    if (!DHSaveChatStickerEnabled()) return menuItemList;
    if (![menuItemList isKindOfClass:[NSArray class]]) return menuItemList;
    id ctx = DHValueForKeySafe(cell, @"currentContext");
    id message = DHValueForKeySafe(ctx, @"message");
    Class giphyCls = NSClassFromString(@"AWEIMGiphyMessage");
    if (!giphyCls || ![message isKindOfClass:giphyCls]) return menuItemList;
    Class modelCls = NSClassFromString(@"AWEIMCustomMenuModel");
    if (!modelCls) return menuItemList;
    id item = [[modelCls alloc] init];
    if (!item) return menuItemList;
    [item setValue:@"保存表情" forKey:@"title"];
    [item setValue:@"im_emoticon_interactive_tab_new" forKey:@"imageName"];
    [item setValue:@"保存表情" forKey:@"trackerName"];
    __weak id weakCell = cell;
    [item setValue:[^(id _unused) {
        id c = weakCell;
        if (c) DHSaveChatStickerFromCell(c);
    } copy] forKey:@"willPerformMenuActionSelectorBlock"];
    NSMutableArray *list = [(NSArray *)menuItemList mutableCopy];
    [list addObject:item];
    return [list copy];
}

static NSInteger DHIntegerIvarValue(id obj, const char *ivarName) {
    if (!obj || !ivarName) return -1;
    Class cls = object_getClass(obj);
    while (cls) {
        Ivar ivar = class_getInstanceVariable(cls, ivarName);
        if (ivar) {
            ptrdiff_t off = ivar_getOffset(ivar);
            return *(NSInteger *)((char *)(__bridge void *)obj + off);
        }
        cls = class_getSuperclass(cls);
    }
    return -1;
}

static BOOL DHHandleCommentLongPressSave(id element) {
    id context = DHValueForKeySafe(element, @"commentPageContext");
    id params = DHValueForKeySafe(context, @"params");
    id comment = DHValueForKeySafe(params, @"selectdComment");
    if (!comment) comment = DHValueForKeySafe(params, @"mainComment");
    if (!comment) return NO;
    // Sticker first (DYYY priority: sticker -> audio -> image).
    id sticker = DHValueForKeySafe(comment, @"sticker");
    if (sticker && DHSaveCommentStickerEnabled()) {
        NSString *urlString = DHOriginURLString(DHValueForKeySafe(sticker, @"animateURLModel"));
        NSString *source = @"animateURLModel.originURLList";
        if (!urlString.length) {
            urlString = DHOriginURLString(DHValueForKeySafe(sticker, @"staticURLModel"));
            source = @"staticURLModel.originURLList";
        }
        if (urlString.length) {
            dhCommentSaveProbe = [NSString stringWithFormat:@"评论表情 来源=%@ url=%@", source, DHURLHostHint(urlString)];
            DHDownloadURLStringToPhotos(urlString, NO, @"表情包");
            return YES;
        }
    }
    NSArray *imageList = DHValueForKeySafe(comment, @"imageList");
    if ([imageList isKindOfClass:[NSArray class]] && imageList.count && DHSaveCommentImageEnabled()) {
        // Single-image mode when long-pressed from the big-image
        // viewer (params.extraParams["is_pic_inflow"] == 1).
        BOOL inflow = NO;
        id extra = DHValueForKeySafe(params, @"extraParams");
        if ([extra isKindOfClass:[NSDictionary class]]) inflow = [[extra objectForKey:@"is_pic_inflow"] integerValue] == 1;
        NSArray *targets = imageList;
        if (inflow) {
            id feedVC = DHFindViewControllerNamed(@"_TtC28AWECommentMediaFeedSwfitImpl34CommentMediaFeedCellViewController");
            NSInteger idx = feedVC ? DHIntegerIvarValue(feedVC, "currentIndexInMultiImageList") : -1;
            if (idx >= 0 && idx < (NSInteger)imageList.count) targets = @[imageList[(NSUInteger)idx]];
        }
        NSInteger liveSkipped = 0;
        NSInteger got = 0;
        for (id img in targets) {
            if (DHValueForKeySafe(img, @"livePhotoModel")) liveSkipped++;
            NSString *u = DHOriginURLString(DHValueForKeySafe(img, @"originUrl"));
            if (!u.length) u = DHOriginURLString(DHValueForKeySafe(img, @"mediumUrl"));
            if (!u.length) u = DHOriginURLString(DHValueForKeySafe(img, @"downloadUrl"));
            if (u.length) {
                got++;
                DHDownloadURLStringToPhotos(u, NO, @"评论图片");
            }
        }
        dhCommentSaveProbe = [NSString stringWithFormat:@"评论图片 共%lu张 拿到%ld张 实况%ld张（只存图片，视频部分暂不合成）",
            (unsigned long)targets.count, (long)got, (long)liveSkipped];
        return got > 0;
    }
    return NO;
}

// Chat emoticon preview download button target. The model is kept
// as an associated object on the button (the preview object itself
// is an NSObject, not a view — the button lives on its container).
static char kDHEmoticonModelKey;

@interface DHChatSaveHelper : NSObject
- (void)emoticonSaveTapped:(UIButton *)sender;
@end

@implementation DHChatSaveHelper

- (void)emoticonSaveTapped:(UIButton *)sender {
    if (!DHSaveChatStickerEnabled()) return;
    id model = objc_getAssociatedObject(sender, &kDHEmoticonModelKey);
    DHSaveEmoticonModel(model);
}

@end

static DHChatSaveHelper *DHChatSaveHelperShared(void) {
    static DHChatSaveHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHChatSaveHelper alloc] init]; });
    return helper;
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
    // v1.5 perf: model reads are cached for one apply pass (the
    // comparator + probe + rebuild used to walk ivar/KVC 3-4x per
    // section). The cache is rebuilt at the start of every
    // DHApplySortToViewModel call, so it can never go stale.
    if (dhModelCache) {
        id cached = dhModelCache[[NSValue valueWithNonretainedObject:sectionVM]];
        if (cached) return cached == (id)[NSNull null] ? nil : cached;
    }
    id found = nil;
    if ([sectionVM respondsToSelector:@selector(diggCount)]) found = sectionVM;
    else {
        NSArray *models = DHValueForKeySafe(sectionVM, @"modelsArray");
        if (![models isKindOfClass:[NSArray class]]) models = DHIvarValue(sectionVM, "_modelsArray");
        if ([models isKindOfClass:[NSArray class]]) {
            for (id el in models) {
                id model = DHCommentModelFromObject(el);
                if (model) { found = model; break; }
            }
        } else {
            found = DHCommentModelFromObject(sectionVM);
        }
    }
    if (dhModelCache) dhModelCache[[NSValue valueWithNonretainedObject:sectionVM]] = found ?: (id)[NSNull null];
    return found;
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
    // v1.5 close path: when the comment panel is closing / closed,
    // never run a full re-sort or model read — just let it go.
    // (dhCommentPanelVisible is set by the CommentViewController
    // viewDidAppear/viewWillDisappear hooks; the first apply after
    // viewDidLoad runs before appear, so allow it when no original
    // list has been captured yet.)
    if (!dhCommentPanelVisible && dhOriginalVM == vm && dhOriginalSections) return;
    CFAbsoluteTime sortStart = CFAbsoluteTimeGetCurrent();
    dhModelCache = [NSMutableDictionary dictionary];
    // v1.2 (B): remember the VM the first time we see it, so switching
    // the sort mode later does not depend on KVC reaching "viewModel"
    // on the (Swift) list view controller.
    dhCurrentVM = vm;
    dhSeenCommentVM = [NSStringFromClass([vm class]) copy];
    dhSortApplyCount++;
    NSLog(@"[DouyinHelper] apply sort mode=%@ vm=%@", DHSortMode(), NSStringFromClass([vm class]));
    NSArray *current = [vm sectionViewModelsArray];
    if (!current) { dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0; return; }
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
    // v1.5 perf: "抖音默认" skips the reorder logic entirely, and a
    // re-sort is skipped when the mode did not change and the list is
    // already exactly the output of the last apply. Model reads
    // (probe) only happen when we actually have work to do.
    NSString *mode = DHSortMode();
    BOOL sortOff = !DHCommentSortEnabled();
    if ((sortOff || [mode isEqualToString:kDHSortModeDefault]) &&
        [current isEqualToArray:dhOriginalSections]) {
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    if (!sortOff && ![mode isEqualToString:kDHSortModeDefault] &&
        [mode isEqualToString:dhLastSortMode] && dhLastSortOutput &&
        [current isEqualToArray:dhLastSortOutput]) {
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    DHUpdateCommentProbe(dhOriginalSections);
    if (sortOff) {
        if (dhOriginalVM == vm && dhOriginalSections) {
            if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
                dhApplyingSort = YES;
                dhSortWriteCount++; @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
                dhApplyingSort = NO;
            }
        }
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    if ([mode isEqualToString:kDHSortModeDefault]) {
        if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
            dhApplyingSort = YES;
            dhSortWriteCount++; @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
            dhApplyingSort = NO;
        }
        dhLastSortMode = kDHSortModeDefault;
        dhLastSortOutput = dhOriginalSections;
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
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
            dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
            return;
        }
    }
    if (![reordered isEqualToArray:current] && !dhApplyingSort) {
        dhApplyingSort = YES;
        dhSortWriteCount++; @try { [vm replaceBySectionViewModels:reordered]; } @catch (NSException *e) {}
        dhApplyingSort = NO;
    }
    dhLastSortMode = [mode copy];
    dhLastSortOutput = [reordered copy];
    dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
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

// v1.5: one handler for the save/haptics switches (tag 101-105).
- (void)saveSwitchChanged:(UISwitch *)sender {
    NSString *key = nil;
    switch (sender.tag) {
        case 101: key = @"DouyinHelperSaveAlbumEnabled"; break;
        case 102: key = @"DouyinHelperSaveCommentImageEnabled"; break;
        case 103: key = @"DouyinHelperSaveCommentStickerEnabled"; break;
        case 104: key = @"DouyinHelperSaveChatStickerEnabled"; break;
        case 105: key = @"DouyinHelperGestureHapticsEnabled"; break;
        default: return;
    }
    [DHDefaults() setBool:sender.isOn forKey:key];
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
    UIButton *existing = (UIButton *)[rootView viewWithTag:kDHSortButtonTag];
    if (existing) {
        // A button from a previous panel does not count as
        // positioned in this hierarchy.
        if (existing != dhSortButton) dhSortButtonPositioned = NO;
        dhSortButton = existing;
        DHRepositionSortButton();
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
    dhSortButtonPositioned = NO;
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
    // v1.5 perf: position once — the old code re-scanned the whole
    // top row on every layout pass of the comment panel.
    if (dhSortButtonPositioned) return;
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
    dhSortButtonPositioned = YES;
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

// v1.5 (SHARE_CHECK_v15 §5.3): probe is written on EVERY scan
// attempt — gate pass or fail — so a silent gate can no longer hide.
// The full button list (DHRecordShareProbe) is still only built when
// candidates exist.
static void DHRecordShareScan(id vc, UIView *vcView, UIView *bottomButtonView,
                              NSArray *buttons, UIView *sendButton, BOOL gate, NSString *trigger) {
    dhShareScanAttempts++;
    if (gate) dhShareGatePasses++;
    dhShareLastTrigger = [trigger copy];
    id titleLabel = DHValueForKeySafe(vc, @"titleLabel");
    if ([titleLabel isKindOfClass:[UILabel class]] && [(UILabel *)titleLabel text].length) {
        dhShareTitleText = [[(UILabel *)titleLabel text] copy];
    }
    NSMutableArray<NSString *> *chain = [NSMutableArray array];
    id p = vc;
    while (p && [p respondsToSelector:@selector(parentViewController)]) {
        @try { p = [p parentViewController]; } @catch (NSException *e) { p = nil; }
        if (!p) break;
        [chain addObject:NSStringFromClass([p class])];
        if (chain.count >= 8) break;
    }
    dhShareParentChain = chain.count ? [chain componentsJoinedByString:@" > "] : @"(顶层)";
    id content = DHValueForKeySafe(vc, @"contentViewController");
    if ([content isKindOfClass:[UIViewController class]]) {
        dhShareContentVCName = [NSStringFromClass([content class]) copy];
    }
    if (!gate) {
        dhShareProbe = [NSString stringWithFormat:
            @"扫描 %@：门未通过（bottomButtons=%@ sendButton=%@ bottomButtonView=%@）\n触发=%@ 标题=%@ 父链=%@\n",
            NSStringFromClass([vc class]),
            ([buttons isKindOfClass:[NSArray class]] ? [NSString stringWithFormat:@"数组%lu个", (unsigned long)[(NSArray *)buttons count]] : @"nil"),
            [sendButton isKindOfClass:[UIView class]] ? @"有" : @"nil",
            [bottomButtonView isKindOfClass:[UIView class]] ? @"有" : @"nil",
            trigger ?: @"?", dhShareTitleText ?: @"(未知)", dhShareParentChain];
    }
    (void)vcView;
}

static void DHApplyShareButtons(id vc) {
    DHApplyShareButtonsFrom(vc, @"通用");
}

static void DHApplyShareButtonsFrom(id vc, NSString *trigger) {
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
    NSArray *buttons = DHValueForKeySafe(vc, @"bottomButtons");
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
    // v1.5: record the attempt before any early return.
    DHRecordShareScan(vc, vcView, bottomButtonView, buttons, sendButton, isSharePanel, trigger);
    if (!isSharePanel) return;
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    if ([buttons isKindOfClass:[NSArray class]]) {
        for (id b in buttons) {
            if ([b isKindOfClass:[UIView class]] && ![candidates containsObject:b]) [candidates addObject:b];
        }
    }
    if ([container isKindOfClass:[UIView class]]) DHCollectButtonViews(container, candidates);
    if ([vcView isKindOfClass:[UIView class]]) DHCollectButtonViews(vcView, candidates);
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
    // v1.5 (SHARE_CHECK_v15 §5.4): the two buttons need not share a
    // superview (send lives in sendButtonContainerView). Unify both
    // frames into bottomButtonView (or vc.view) coordinates, take
    // MIN/MAX there, then convert the target rect back into the send
    // button's own superview before writing the frame.
    UIView *base = [bottomButtonView isKindOfClass:[UIView class]] ? bottomButtonView : vcView;
    CGFloat targetWidth = 0;
    if (createGroupBtn.superview && sendBtn.superview && [base isKindOfClass:[UIView class]]) {
        CGRect cg = [createGroupBtn.superview convertRect:createGroupBtn.frame toView:base];
        CGRect sg = [sendBtn.superview convertRect:sendBtn.frame toView:base];
        CGFloat left = MIN(CGRectGetMinX(cg), CGRectGetMinX(sg));
        CGFloat right = MAX(CGRectGetMaxX(cg), CGRectGetMaxX(sg));
        targetWidth = right - left;
        if (targetWidth > 0) {
            CGRect targetInBase = CGRectMake(left, CGRectGetMinY(sg), targetWidth, CGRectGetHeight(sg));
            sendBtn.frame = [base convertRect:targetInBase toView:sendBtn.superview];
        }
    } else {
        UIView *parent = sendBtn.superview ?: container;
        CGFloat left = MIN(createGroupBtn.frame.origin.x, sendBtn.frame.origin.x);
        CGFloat right = MAX(CGRectGetMaxX(createGroupBtn.frame), CGRectGetMaxX(sendBtn.frame));
        targetWidth = right - left;
        if (targetWidth > 0) {
            CGRect f = sendBtn.frame;
            f.origin.x = left;
            f.size.width = targetWidth;
            sendBtn.frame = f;
        }
        (void)parent;
    }
    // If the frames are still 0 (layout not done yet), widen to the
    // parent's full width instead of doing nothing — but only once
    // the parent has a real width; otherwise wait for the next
    // layout/tick to re-apply.
    if (targetWidth <= 0) {
        UIView *parent = sendBtn.superview ?: container;
        if (parent && parent.bounds.size.width > 0) {
            CGRect f = sendBtn.frame;
            f.origin.x = 0;
            f.size.width = parent.bounds.size.width;
            sendBtn.frame = f;
            targetWidth = parent.bounds.size.width;
        } else {
            return;
        }
    }
    // If Auto Layout is in play, widen the send button's width constraint
    // and zero the hidden button's width constraint (best effort).
    @try {
        UIView *constraintParent = sendBtn.superview ?: container;
        for (NSLayoutConstraint *c in constraintParent.constraints) {
            if (c.firstItem == sendBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = targetWidth;
            if (c.firstItem == createGroupBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = 0;
        }
        for (NSLayoutConstraint *c in sendBtn.constraints) {
            if (c.firstAttribute == NSLayoutAttributeWidth) c.constant = targetWidth;
        }
    } @catch (NSException *e) {}
    dhShareApplyCount++;
    // v1.5 (§5.3 item 12): re-read the frame 0.3s later — if Auto
    // Layout put it back, the probe says so instead of guessing.
    __weak UIView *weakSend = sendBtn;
    CGFloat wantWidth = targetWidth;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *s = weakSend;
        if (!s) return;
        if (fabs(s.frame.size.width - wantWidth) > 1.0) {
            NSLog(@"[DouyinHelper] share: widen reverted (now %.0f, want %.0f, translatesAutoresizingMask=%d)",
                s.frame.size.width, wantWidth, (int)s.translatesAutoresizingMaskIntoConstraints);
        }
    });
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

// v1.5: resolve the current aweme. The old code read
// interactionView.model only; the long-press entries pass the top
// VC's plain container view (no model), so aweme was nil. The
// interactor's model is the reliable source (captured in init /
// setupContext); the play-interaction VC is the last fallback.
static id DHCurrentAweme(UIView *interactionView) {
    id m = DHValueForKeySafe(interactionView, @"model");
    if (m) return m;
    if (dhInteractor) {
        id im = DHValueForKeySafe(dhInteractor, @"model");
        if (im) return im;
    }
    id vc = DHFindViewControllerNamed(@"AWEPlayInteractionViewController");
    if (vc) {
        id vm = DHValueForKeySafe(vc, @"model");
        if (vm) return vm;
    }
    return nil;
}

static void DHPerformGestureAction(NSString *action, CGPoint point, UIView *interactionView) {
    if ([action isEqualToString:@"default"]) return;
    id aweme = DHCurrentAweme(interactionView);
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
        DHDownloadAweme(DHCurrentAweme(interactionView), DHTopViewController());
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
    // v1.5: one medium haptic when a configured non-default action
    // actually ran. Default actions (passed to native) and blocked
    // gestures never reach this line, so they never vibrate.
    if (DHGestureHapticsEnabled()) {
        static UIImpactFeedbackGenerator *dhHapticGen = nil;
        if (!dhHapticGen) dhHapticGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [dhHapticGen prepare];
        [dhHapticGen impactOccurred];
    }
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
    // v1.5 perf: the generic layout hook fires for every VC. Only
    // share-related VCs get a scan here; everything else returns
    // after a cheap class-name check (the old code walked the whole
    // view tree of every VC on every layout pass).
    NSString *name = NSStringFromClass([vc class]);
    if (![name containsString:@"Share"] && ![name containsString:@"HalfScreen"]) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (vc == dhShareLastVC && now - dhShareLastScan < 0.5) return;
    dhShareLastScan = now;
    dhShareLastVC = vc;
    DHApplyShareButtonsFrom(vc, @"通用布局");
}

// v1.5 (SHARE_CHECK_v15 §5.2): keyWindow 0.5s tick, four-level
// funnel. Level 1 (every tick, VC tree only, no view walk): find the
// contact-list VC and apply directly. Level 2: a container was found
// but not the contact VC — apply to its contentViewController.
// Level 3 (only if 1+2 missed): whole-window text gate, early exit,
// 300 nodes / 12 levels hard cap; only a hit runs a full scan.
// Disarm after 3 consecutive misses, or 120 ticks (60s) total.
// Background: not armed. Uses dispatch_after self-renewal, no NSTimer.
static BOOL DHWindowHasShareText(void) {
    UIWindow *win = DHKeyWindow();
    if (!win) return NO;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:@[win, @0]];
    NSInteger seen = 0;
    while (stack.count) {
        NSArray *pair = stack.lastObject;
        [stack removeLastObject];
        UIView *v = pair[0];
        NSInteger depth = [pair[1] integerValue];
        if (++seen > 300 || depth > 12) return NO;
        NSString *t = nil;
        if ([v isKindOfClass:[UILabel class]]) t = [(UILabel *)v text];
        else if ([v isKindOfClass:[UIButton class]]) t = [(UIButton *)v currentTitle];
        if (t.length && ([t containsString:@"分享给"] || [t containsString:@"分别发送"] || [t containsString:@"建群"])) return YES;
        for (UIView *sub in v.subviews) [stack addObject:@[sub, @(depth + 1)]];
    }
    return NO;
}

static void DHShareTick(void) {
    if (!dhShareTickArmed) return;
    if (!DHShareHideEnabled() ||
        [UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        dhShareTickArmed = NO;
        return;
    }
    dhShareTickCount++;
    if (dhShareTickCount > 120) { dhShareTickArmed = NO; return; }
    UIViewController *root = DHKeyWindow().rootViewController;
    id contactVC = DHFindVC(root, @"AWEIMShareContactListViewController");
    if (contactVC) {
        dhShareTickMisses = 0;
        DHApplyShareButtonsFrom(contactVC, @"keyWindow tick L1");
    } else {
        id container = DHFindVC(root, @"AWEIMHalfScreenContainerViewController");
        if (!container) container = DHFindVC(root, @"AWESharePanelContainerViewController");
        if (container) {
            dhShareTickMisses = 0;
            id content = DHValueForKeySafe(container, @"contentViewController");
            DHApplyShareButtonsFrom(content ?: container, @"keyWindow tick L2");
        } else if (DHWindowHasShareText()) {
            dhShareTickMisses = 0;
            id top = DHTopViewController();
            if (top) DHApplyShareButtonsFrom(top, @"keyWindow tick L3");
        } else {
            dhShareTickMisses++;
            if (dhShareTickMisses >= 3) { dhShareTickArmed = NO; return; }
        }
    }
    if (!dhShareTickArmed) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHShareTick();
    });
}

static void DHArmShareTick(NSString *trigger) {
    if (dhShareTickArmed) return;
    if (!DHShareHideEnabled()) return;
    dhShareTickArmed = YES;
    dhShareTickCount = 0;
    dhShareTickMisses = 0;
    dhShareLastTrigger = [trigger copy];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHShareTick();
    });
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
    ver.text = @"抖音助手 · v1.5";
    ver.font = [UIFont systemFontOfSize:13];
    ver.textColor = [UIColor secondaryLabelColor];
    [card addSubview:ver];
    UILabel *sum = [[UILabel alloc] initWithFrame:CGRectMake(82, 60, w - 32 - 82 - 14, 18)];
    sum.text = @"评论排序 · 分享去建群 · 四区手势 · 无水印保存";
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

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    if (section == 1) return 1;
    if (section == 2) return 8;
    if (section == 3) return 4;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"评论排序";
    if (section == 1) return @"分享";
    if (section == 2) return @"四区手势（双击 / 长按）";
    if (section == 3) return @"保存（无水印）";
    return @"其他";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开启后，评论面板顶部会出现排序图标；选中的排序会一直保持，直到下次手动切换。";
    if (section == 1) return @"多选联系人时，底部只留“分别发送”，并拉宽到整行。";
    if (section == 2) return @"在播放页双击 / 长按屏幕的四个区域，可分别指定操作；选“默认”时保持抖音原生行为。";
    if (section == 3) return @"图文用手势“强行下载视频”保存全部原图；评论图片/表情在长按菜单里保存；聊天表情在预览页按钮或长按菜单里保存。";
    return @"命中已配置的手势动作并执行时震动一次；默认动作不震动。";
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
    } else if (indexPath.section == 3) {
        // v1.5: watermark-free saves, all in this section.
        NSArray *titles = @[@"图文保存全部图片", @"评论图片保存", @"评论表情保存", @"聊天表情保存"];
        NSArray *details = @[@"手势“强行下载视频”时，图文存全部原图",
                             @"评论长按菜单保存原图",
                             @"评论长按菜单保存表情包",
                             @"聊天长按菜单 / 表情预览页保存"];
        NSArray *icons = @[@"photo.stack", @"photo", @"face.smiling", @"arrow.down.circle"];
        NSArray *tags = @[@101, @102, @103, @104];
        cell.textLabel.text = titles[indexPath.row];
        cell.detailTextLabel.text = details[indexPath.row];
        cell.imageView.image = [UIImage systemImageNamed:icons[indexPath.row]];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.tag = [tags[indexPath.row] integerValue];
        if (indexPath.row == 0) sw.on = DHSaveAlbumEnabled();
        else if (indexPath.row == 1) sw.on = DHSaveCommentImageEnabled();
        else if (indexPath.row == 2) sw.on = DHSaveCommentStickerEnabled();
        else sw.on = DHSaveChatStickerEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(saveSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 4) {
        cell.textLabel.text = @"手势震动";
        cell.detailTextLabel.text = @"执行已配置的手势动作时震动一次";
        cell.imageView.image = [UIImage systemImageNamed:@"waveform"];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.tag = 105;
        sw.on = DHGestureHapticsEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(saveSwitchChanged:) forControlEvents:UIControlEventValueChanged];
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
    dhLastSortMode = nil;
    dhLastSortOutput = nil;
    dhSortButtonPositioned = NO;
    dhCurrentTabIndex = -1;
}
// v1.5: panel visibility gates the sort — closing the panel must
// never trigger a full re-sort / model read (see DHApplySortToViewModel).
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhCommentPanelVisible = YES;
}
- (void)viewWillDisappear:(BOOL)arg1 {
    dhCommentPanelVisible = NO;
    %orig;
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
    dhShareContactLayoutCount++;
    DHApplyShareButtonsFrom(self, @"联系人VC布局");
}
- (void)setBottomButtons:(NSArray *)arg1 {
    %orig;
    DHApplyShareButtonsFrom(self, @"setBottomButtons");
}
// v1.2 (D): Douyin re-titles/re-enables the send button here on every
// selection change, which can undo our hide/widen — re-apply after it.
- (void)updateSendButtonWithSelectdCount:(NSUInteger)arg1 {
    %orig;
    DHApplyShareButtonsFrom(self, @"选人改标题");
}
// v1.4 (E): also re-apply after updateSendButtonState (header:
// - updateSendButtonState // v16@0:8), which can re-title the send
// button without going through updateSendButtonWithSelectdCount:.
- (void)updateSendButtonState {
    %orig;
    DHApplyShareButtonsFrom(self, @"updateSendButtonState");
}
%end

// v1.5 (SHARE_CHECK_v15 §5.1): factory + container + outer-panel
// triggers. The factory hook records the VC class actually built
// (three-way choice) — that alone settles whether the contact-list
// VC is ever created on this device.
%hook AWEIMShareServiceUtils
+ (id)shareListViewControllerWithModel:(id)arg1 {
    id vc = %orig;
    dhShareFactoryVCName = vc ? [NSStringFromClass([vc class]) copy] : @"(nil)";
    if (vc) DHApplyShareButtonsFrom(vc, @"工厂");
    DHArmShareTick(@"工厂");
    return vc;
}
+ (void)transferToShareListWithModel:(id)arg1 {
    %orig;
    dhShareLastTrigger = @"transferToShareList";
    DHArmShareTick(@"transferToShareList");
}
%end

%hook AWEIMShareModuleService
- (void)p_openSharePanelWithTransferModel:(id)arg1 config:(id)arg2 {
    %orig;
    dhShareLastTrigger = @"p_openSharePanel";
    DHArmShareTick(@"p_openSharePanel");
}
%end

%hook AWEIMHalfScreenContainerViewController
- (id)initWithRootViewController:(id)arg1 {
    id result = %orig;
    dhShareContentVCName = arg1 ? [NSStringFromClass([arg1 class]) copy] : @"(nil)";
    dhShareLastTrigger = @"容器init";
    DHArmShareTick(@"容器init");
    return result;
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhShareContainerAppearCount++;
    id content = DHValueForKeySafe(self, @"contentViewController");
    if (content) {
        dhShareContentVCName = [NSStringFromClass([content class]) copy];
        DHApplyShareButtonsFrom(content, @"容器出现");
    } else {
        DHApplyShareButtonsFrom(self, @"容器出现");
    }
    DHArmShareTick(@"容器出现");
}
// NOTE: this class has viewWillLayoutSubviews but NO
// viewDidLayoutSubviews — never hook a method that does not exist.
- (void)viewWillLayoutSubviews {
    %orig;
    dhShareContainerLayoutCount++;
    id content = DHValueForKeySafe(self, @"contentViewController");
    if (content) DHApplyShareButtonsFrom(content, @"容器布局");
}
%end

%hook AWESharePanelContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    id vc = DHFindViewControllerNamed(@"AWEIMShareContactListViewController");
    if (vc) DHApplyShareButtonsFrom(vc, @"外层布局");
    DHArmShareTick(@"外层布局");
}
%end

%hook AWESharePanelViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    id vc = DHFindViewControllerNamed(@"AWEIMShareContactListViewController");
    if (vc) DHApplyShareButtonsFrom(vc, @"外层出现");
    DHArmShareTick(@"外层出现");
}
%end

// v1.5: comment long-press menu — our own save runs instead of the
// native one when it handles a sticker/image; otherwise %orig keeps
// the native "保存到相册" behaviour.
%hook _TtC33AWECommentLongPressPanelSwiftImpl37CommentLongPressPanelSaveImageElement
- (void)elementTapped {
    if (DHHandleCommentLongPressSave(self)) return;
    %orig;
}
%end

// v1.5: chat emoticon preview — a download button on the preview
// container (the preview object itself is an NSObject, not a view).
%hook AWEIMEmoticonPreviewV2
- (void)layoutSubviews {
    %orig;
    if (!DHSaveChatStickerEnabled()) return;
    UIView *container = DHValueForKeySafe(self, @"container");
    if (![container isKindOfClass:[UIView class]]) return;
    UIButton *btn = (UIButton *)[container viewWithTag:kDHEmoticonSaveTag];
    if (!btn) {
        btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag = kDHEmoticonSaveTag;
        UIImage *icon = [UIImage systemImageNamed:@"arrow.down.circle"];
        if (icon) [btn setImage:icon forState:UIControlStateNormal];
        else [btn setTitle:@"↓" forState:UIControlStateNormal];
        btn.tintColor = [UIColor labelColor];
        [btn addTarget:DHChatSaveHelperShared() action:@selector(emoticonSaveTapped:) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:btn];
    }
    id model = DHValueForKeySafe(self, @"model");
    if (model) objc_setAssociatedObject(btn, &kDHEmoticonModelKey, model, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat w = container.bounds.size.width;
    if (w > 0) btn.frame = CGRectMake(w - 36, 8, 28, 28);
}
%end

// v1.5: chat bubble long-press menu — append "保存表情" for sticker
// messages only. Both hooked overloads carry menuPanelOptions; the
// legacy overload without it does NOT exist in 41.4.0 and is not hooked.
%hook AWEIMCustomMenuComponent
- (void)msg_showMenuForBubbleFrameInScreen:(CGRect)arg1 tapLocationInScreen:(CGPoint)arg2 menuItemList:(id)arg3 menuPanelOptions:(NSUInteger)arg4 moreEmoticon:(BOOL)arg5 onCell:(id)arg6 extra:(id)arg7 {
    id list = DHChatMenuListByAddingSave(arg3, arg6);
    %orig(arg1, arg2, list, arg4, arg5, arg6, arg7);
}
- (void)msg_showMenuForBubbleFrameInScreen:(CGRect)arg1 highLocationInScreen:(CGPoint)arg2 lowLocationInScreen:(CGPoint)arg3 tryHighLocationFirst:(BOOL)arg4 menuItemList:(id)arg5 menuPanelOptions:(NSUInteger)arg6 onCell:(id)arg7 extra:(id)arg8 {
    id list = DHChatMenuListByAddingSave(arg5, arg7);
    %orig(arg1, arg2, arg3, arg4, list, arg6, arg7, arg8);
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
    // v1.5 perf: keep this hook light — class-name checks first,
    // no view-tree walks. The diag button installs once (the helper
    // itself is idempotent, but do not even call it when installed).
    CFAbsoluteTime hookStart = CFAbsoluteTimeGetCurrent();
    if (!dhDiagButton || !dhDiagButton.superview || dhDiagButton.window != DHKeyWindow()) DHInstallDiagButton();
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
            DHApplyShareButtonsFrom(shareSelf, @"出现回调");
        });
    }
    dhPageHookLastMs = (CFAbsoluteTimeGetCurrent() - hookStart) * 1000.0;
    if (dhPageHookLastMs > dhPageHookMaxMs) dhPageHookMaxMs = dhPageHookLastMs;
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
    dhStartupTime = [[NSDate date] timeIntervalSince1970];
    NSLog(@"[DouyinHelper] loaded v1.5");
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
