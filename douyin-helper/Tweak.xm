#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <objc/runtime.h>
#import <objc/message.h>

// DouyinHelper v1.0 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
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
static __weak id dhCommentListVC = nil;
static __weak id dhInnerVC = nil;
static __weak UIButton *dhSortButton = nil;
static NSInteger dhCurrentTabIndex = 0;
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

static void DHApplySortToViewModel(id vm) {
    if (!vm || ![vm respondsToSelector:@selector(sectionViewModelsArray)]) return;
    // AWEBaseListViewModel is shared by many lists — only ever touch the
    // comment panel's view model.
    id listVM = dhCommentListVC ? DHValueForKeySafe(dhCommentListVC, @"viewModel") : nil;
    BOOL isCommentVM = [NSStringFromClass([vm class]) isEqualToString:@"_TtC19AWECommentSwiftImpl27AWECommentBaseListViewModel"];
    if (listVM != vm && dhOriginalVM != vm && !isCommentVM) return;
    if (!DHCommentSortEnabled()) {
        if (dhOriginalVM == vm && dhOriginalSections) {
            NSArray *current = [vm sectionViewModelsArray];
            if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
                dhApplyingSort = YES;
                @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
                dhApplyingSort = NO;
            }
        }
        return;
    }
    NSString *mode = DHSortMode();
    NSArray *current = [vm sectionViewModelsArray];
    if (!current) return;
    if (dhOriginalVM != vm) {
        dhOriginalVM = vm;
        dhOriginalSections = [current copy];
    }
    if ([mode isEqualToString:kDHSortModeDefault]) {
        if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
            dhApplyingSort = YES;
            @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
            dhApplyingSort = NO;
        }
        return;
    }
    NSArray *reordered = DHReorderedSections(dhOriginalSections, mode);
    if (![reordered isEqualToArray:current] && !dhApplyingSort) {
        dhApplyingSort = YES;
        @try { [vm replaceBySectionViewModels:reordered]; } @catch (NSException *e) {}
        dhApplyingSort = NO;
    }
}

static void DHApplyCurrentSort(void) {
    id listVC = dhCommentListVC;
    if (!listVC) return;
    id vm = DHValueForKeySafe(listVC, @"viewModel");
    if (vm) DHApplySortToViewModel(vm);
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
    if (dhSortButton) dhSortButton.hidden = !sender.isOn || dhCurrentTabIndex != 0;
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

static void DHInstallSortButton(id innerVC) {
    if (!innerVC) return;
    dhInnerVC = innerVC;
    UIView *rootView = DHValueForKeySafe(innerVC, @"view");
    if (![rootView isKindOfClass:[UIView class]]) return;
    // Already installed in this hierarchy?
    if ([rootView viewWithTag:kDHSortButtonTag]) return;
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    DHCollectButtons(rootView, buttons);
    // Close (X) button: topmost row, rightmost button.
    UIButton *closeBtn = nil;
    for (UIButton *b in buttons) {
        if (b.frame.origin.y > 120 || b.frame.size.height > 80) continue;
        if (!closeBtn || b.frame.origin.x > closeBtn.frame.origin.x) closeBtn = b;
    }
    UIButton *sortBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    sortBtn.tag = kDHSortButtonTag;
    [sortBtn setTitle:@"排序" forState:UIControlStateNormal];
    sortBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [sortBtn setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
    [sortBtn addTarget:DHSortHelperShared() action:@selector(sortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    if (closeBtn && closeBtn.superview) {
        CGRect f = closeBtn.frame;
        sortBtn.frame = CGRectMake(CGRectGetMinX(f) - 8 - 64, f.origin.y, 64, f.size.height);
        [closeBtn.superview addSubview:sortBtn];
    } else {
        sortBtn.frame = CGRectMake(rootView.bounds.size.width - 128, 8, 64, 32);
        [rootView addSubview:sortBtn];
    }
    dhSortButton = sortBtn;
    sortBtn.hidden = !DHCommentSortEnabled() || dhCurrentTabIndex != 0;
    if ([innerVC respondsToSelector:@selector(currentTab)]) {
        @try {
            NSUInteger tab = (NSUInteger)[innerVC performSelector:@selector(currentTab)];
            dhCurrentTabIndex = (NSInteger)tab;
            sortBtn.hidden = !DHCommentSortEnabled() || dhCurrentTabIndex != 0;
        } @catch (NSException *e) {}
    }
}

static void DHRepositionSortButton(void) {
    UIButton *sortBtn = dhSortButton;
    id innerVC = dhInnerVC;
    if (!sortBtn || !innerVC) return;
    UIView *rootView = DHValueForKeySafe(innerVC, @"view");
    if (![rootView isKindOfClass:[UIView class]]) return;
    if (sortBtn.superview != rootView && ![sortBtn isDescendantOfView:rootView]) return;
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    DHCollectButtons(rootView, buttons);
    UIButton *closeBtn = nil;
    for (UIButton *b in buttons) {
        if (b == sortBtn) continue;
        if (b.frame.origin.y > 120 || b.frame.size.height > 80) continue;
        if (!closeBtn || b.frame.origin.x > closeBtn.frame.origin.x) closeBtn = b;
    }
    if (closeBtn && closeBtn.superview == sortBtn.superview) {
        CGRect f = closeBtn.frame;
        sortBtn.frame = CGRectMake(CGRectGetMinX(f) - 8 - 64, f.origin.y, 64, f.size.height);
    }
}

// ---------- share: hide "建群并发送", widen "分别发送" ----------
static void DHApplyShareButtons(id vc) {
    if (!vc) return;
    NSArray *buttons = DHValueForKeySafe(vc, @"bottomButtons");
    UIView *container = DHValueForKeySafe(vc, @"bottomButtonView");
    if (![buttons isKindOfClass:[NSArray class]] || ![container isKindOfClass:[UIView class]]) return;
    // Remember original frames once, so turning the switch off restores them.
    NSMutableDictionary *saved = objc_getAssociatedObject(vc, &kDHShareFramesKey);
    if (!saved) {
        saved = [NSMutableDictionary dictionary];
        for (id b in buttons) {
            if ([b isKindOfClass:[UIView class]]) {
                saved[[NSValue valueWithNonretainedObject:b]] = [NSValue valueWithCGRect:((UIView *)b).frame];
            }
        }
        objc_setAssociatedObject(vc, &kDHShareFramesKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!DHShareHideEnabled()) {
        for (id b in buttons) {
            if (![b isKindOfClass:[UIView class]]) continue;
            NSValue *f = saved[[NSValue valueWithNonretainedObject:b]];
            if (f) ((UIView *)b).frame = [f CGRectValue];
            ((UIView *)b).hidden = NO;
        }
        return;
    }
    if (buttons.count != 2) return;
    UIButton *createGroupBtn = nil;
    UIButton *sendBtn = nil;
    for (id b in buttons) {
        if (![b isKindOfClass:[UIButton class]]) continue;
        NSString *title = [(UIButton *)b currentTitle];
        if ([title isEqualToString:@"建群并发送"]) createGroupBtn = (UIButton *)b;
        else if ([title isEqualToString:@"分别发送"]) sendBtn = (UIButton *)b;
    }
    if (!createGroupBtn || !sendBtn) {
        // Fallback: left button is create-group, right button is send.
        NSArray *sorted = [buttons sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            if (a.frame.origin.x < b.frame.origin.x) return NSOrderedAscending;
            if (a.frame.origin.x > b.frame.origin.x) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        if (sorted.count == 2 && [sorted[0] isKindOfClass:[UIButton class]] && [sorted[1] isKindOfClass:[UIButton class]]) {
            createGroupBtn = sorted[0];
            sendBtn = sorted[1];
        }
    }
    if (!createGroupBtn || !sendBtn) return;
    createGroupBtn.hidden = YES;
    CGFloat left = MIN(createGroupBtn.frame.origin.x, sendBtn.frame.origin.x);
    CGFloat right = MAX(CGRectGetMaxX(createGroupBtn.frame), CGRectGetMaxX(sendBtn.frame));
    CGRect f = sendBtn.frame;
    f.origin.x = left;
    f.size.width = right - left;
    sendBtn.frame = f;
    // If Auto Layout is in play, widen the send button's width constraint
    // and zero the hidden button's width constraint (best effort).
    @try {
        for (NSLayoutConstraint *c in container.constraints) {
            if (c.firstItem == sendBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = right - left;
            if (c.firstItem == createGroupBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = 0;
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
// NOTE: the Swift settings VC (_TtC7FlowKit24AppSettingViewController)
// exposes viewDidLoad / viewDidAppear in the headers, but NO
// UITableViewDataSource methods — inserting a section into its data
// source is unconfirmed statically. The footer view below is the
// confirmed route: same page, same group of switches, no extra entry.
static void DHInstallSettingsFooter(id settingsVC) {
    if (!settingsVC) return;
    UITableView *tableView = DHValueForKeySafe(settingsVC, @"tableView");
    if (![tableView isKindOfClass:[UITableView class]]) return;
    if (tableView.tableFooterView && tableView.tableFooterView.tag == kDHFooterTag) return;
    CGFloat width = tableView.bounds.size.width > 0 ? tableView.bounds.size.width : 375;
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 190)];
    footer.tag = kDHFooterTag;
    footer.backgroundColor = [UIColor clearColor];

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

    tableView.tableFooterView = footer;
}

// ================= hooks =================
%hook _TtC28AWECommentPanelListSwiftImpl21CommentViewController
- (void)viewDidLoad {
    %orig;
    dhCommentListVC = self;
    dhOriginalSections = nil;
    dhOriginalVM = nil;
    dhCurrentTabIndex = 0;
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
    id innerSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSortButton(innerSelf);
    });
}
- (void)tabContainerSectionController:(id)arg1 didSelectItemAtIndex:(NSInteger)arg2 itemViewController:(id)arg3 isByTap:(BOOL)arg4 {
    %orig;
    dhCurrentTabIndex = arg2;
    if (dhSortButton) dhSortButton.hidden = !DHCommentSortEnabled() || arg2 != 0;
}
%end

%hook AWECommentContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    DHRepositionSortButton();
}
%end

%hook AWEBaseListViewModel
- (void)replaceBySectionViewModels:(NSArray *)arg1 {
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

%hook _TtC7FlowKit24AppSettingViewController
- (void)viewDidLoad {
    %orig;
    id settingsSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSettingsFooter(settingsSelf);
    });
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    DHInstallSettingsFooter(self);
}
%end
