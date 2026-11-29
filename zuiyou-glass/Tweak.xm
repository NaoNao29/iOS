#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// ZuiyouGlassTabBar v1.0.2 - 最右 (cn.xiaochuankeji.tieba, 7.5.6) 液态玻璃 TabBar
//
// 底部 TabBar 变成悬浮的液态玻璃胶囊 (像 iOS 26 的 TabBar):
// 圆角胶囊悬浮在内容上面, 深色磨砂 (超薄深色材质 + 黑色遮罩),
// 边缘一圈淡淡的高光描边, 柔和阴影; 选中的 tab 下面有一圈更暗的
// 高亮胶囊. 开关在最右「设置」页的最顶部 (一张卡片 + UISwitch),
// 开关即时生效, 不用重启, 状态存在独立的偏好设置里.
//
// 实现: 只改主 TabBar (keyWindow 根上的 UITabBarController 的 tabBar),
// 不动它的 frame (内容布局不跟着变), 只把 TabBar 自己的背景清掉,
// 在它里面放一个玻璃胶囊, 再把按钮在胶囊里垂直居中.
// 关掉时把原来存下的背景 (backgroundImage / barTintColor / appearance
// 等) 原样恢复, 再把玻璃和高亮拿掉, 就回原样了.
// v1.0.1 修启动闪退: v1.0 在 layoutSubviews 里直接改 TabBar 的外观
// 和加子 view, 启动时 TabBar 正在布局, 直接改会跟它打架, 卡在启动
// 界面然后闪退. 现在 layoutSubviews 里只排队, 等布局结束后的下一轮
// 主线程再真正上玻璃 (跟之前 ZuiyouHide v1.5 布局中途改 view 会闪退
// 是同一个教训).
// v1.0.2 修 TabBar 不生效: v1.0.1 只靠 keyWindow 去找主 TabBarController,
// 最右的根控制器结构跟我想的不一样 (或者启动时窗口还没变成 keyWindow),
// 找不到就一直不上玻璃, 但设置页的开关是好的 (那是另一个钩子). 现在
// 直接钩 UITabBarController (自己就是控制器, 不用再找), 再加 TabBar
// 沿响应链找控制器当兜底, 两路都排队上玻璃.

// 最右设置页 (头文件里有, ZYViewController 的子类, 自带 tableView).
@interface ZYSettingsViewController : UIViewController
@property (nonatomic, strong) UITableView *tableView;
@end

// 开关存在独立的偏好设置里 (不跟最右自己的设置混在一起).
static NSString *ZYGlassAppID = @"com.naonao.zuiyouglass";
static NSString *ZYGlassEnabledKey = @"glassTabBarEnabled";

// 玻璃胶囊 / 高亮的 tag (在 TabBar 的子 view 里找它们).
static const NSInteger ZYGlassPillTag = 9001;
static const NSInteger ZYGlassHighlightTag = 9002;
static const NSInteger ZYGlassBlurTag = 9003;
static const NSInteger ZYGlassEdgeTag = 9004;
// 设置页表头的 tag.
static const NSInteger ZYGlassHeaderTag = 9101;

// 存在 TabBar 上的关联对象: 原来的背景 (关掉时恢复) 和原来的表头.
static char ZYGlassAppliedKey;
static char ZYGlassApplyPendingKey;
static char ZYGlassSavedBGKey;
static char ZYGlassSavedShadowKey;
static char ZYGlassSavedTintKey;
static char ZYGlassSavedUnselectedKey;
static char ZYGlassSavedAppearanceKey;
static char ZYGlassSavedTranslucentKey;
static char ZYGlassOrigHeaderKey;

static BOOL ZYGlassEnabled(void) {
    NSNumber *v = (__bridge NSNumber *)CFPreferencesCopyAppValue((CFStringRef)ZYGlassEnabledKey, (CFStringRef)ZYGlassAppID);
    if (!v) return YES; // 默认开, 装上就能看到效果
    return [v boolValue];
}

static void ZYSetGlassEnabled(BOOL on) {
    CFPreferencesSetAppValue((CFStringRef)ZYGlassEnabledKey, (CFPropertyListRef)@(on), (CFStringRef)ZYGlassAppID);
    CFPreferencesAppSynchronize((CFStringRef)ZYGlassAppID);
}

// 开关的回调 (helper 对象收).
@interface ZYGlassHelper : NSObject
- (void)glassSwitchChanged:(UISwitch *)sw;
@end

static ZYGlassHelper *zyGlassHelper = nil;
// 记下主 TabBarController (UITabBarController 的钩子看到就记下来,
// 开关切换的时候直接用它, 不用再去找).
static __weak UITabBarController *zyMainTabBarController;
static void ZYGlassTabBarRefresh(void);

@implementation ZYGlassHelper
- (void)glassSwitchChanged:(UISwitch *)sw {
    ZYSetGlassEnabled(sw.isOn);
    ZYGlassTabBarRefresh();
}
@end

// 沿响应链找 TabBar 自己的控制器 (TabBar 是控制器的 view 的子 view,
// 响应链一路上去就是控制器). 比从 keyWindow 根上找更直接, 不怕
// 最右的根控制器结构跟我想的不一样.
static UITabBarController *ZYTabBarControllerForTabBar(UITabBar *tabBar) {
    UIResponder *r = tabBar.nextResponder;
    while (r) {
        if ([r isKindOfClass:[UITabBarController class]]) return (UITabBarController *)r;
        r = r.nextResponder;
    }
    return nil;
}

// 找到主 TabBarController (keyWindow 根上的那个).
static UITabBarController *ZYMainTabBarController(void) {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) { keyWindow = w; break; }
        }
        if (keyWindow) break;
    }
    if (!keyWindow) return nil;
    UIViewController *root = keyWindow.rootViewController;
    if (!root) return nil;
    if ([root isKindOfClass:[UITabBarController class]]) return (UITabBarController *)root;
    // 先找 child (主 TabBar 一般在根下面), 再找 presented 的
    NSMutableArray<UIViewController *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger checked = 0;
    while (queue.count > 0 && checked < 50) {
        UIViewController *vc = queue[0];
        [queue removeObjectAtIndex:0];
        checked++;
        if ([vc isKindOfClass:[UITabBarController class]]) return (UITabBarController *)vc;
        for (UIViewController *child in vc.childViewControllers) [queue addObject:child];
        if (vc.presentedViewController) [queue addObject:vc.presentedViewController];
    }
    return nil;
}

static BOOL ZYIsTabBarButton(UIView *v) {
    if (v.tag == ZYGlassPillTag || v.tag == ZYGlassHighlightTag) return NO;
    NSString *cn = NSStringFromClass([v class]);
    if ([cn containsString:@"TabBarButton"]) return YES;
    if ([v isKindOfClass:[UIControl class]] && [v.superview isKindOfClass:[UITabBar class]]) return YES;
    return NO;
}

// 高亮对准选中的按钮 (不做动画时布局直接到位, 切换 tab 时做动画).
static void ZYGlassUpdateHighlight(UITabBar *tabBar, BOOL animated) {
    UIView *highlight = [tabBar viewWithTag:ZYGlassHighlightTag];
    if (!highlight) return;
    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    for (UIView *sub in tabBar.subviews) {
        if (ZYIsTabBarButton(sub)) [buttons addObject:sub];
    }
    [buttons sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        if (a.frame.origin.x < b.frame.origin.x) return NSOrderedAscending;
        if (a.frame.origin.x > b.frame.origin.x) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSInteger index = [tabBar.items indexOfObject:tabBar.selectedItem];
    if (index == NSNotFound || index < 0 || index >= (NSInteger)buttons.count) {
        highlight.hidden = YES;
        return;
    }
    highlight.hidden = NO;
    UIView *btn = buttons[index];
    CGRect f = btn.frame;
    CGRect target = CGRectMake(f.origin.x - 10, f.origin.y - 2, f.size.width + 20, f.size.height + 4);
    UIView *container = [tabBar viewWithTag:ZYGlassPillTag];
    if (container) {
        // 高亮别超出玻璃胶囊: 高度留 12 的边, 左右留 4 的边
        CGFloat maxH = container.frame.size.height - 12;
        if (target.size.height > maxH) {
            target.size.height = maxH;
            target.origin.y = CGRectGetMidY(container.frame) - maxH / 2;
        }
        if (target.origin.x < container.frame.origin.x + 4) {
            target.origin.x = container.frame.origin.x + 4;
        }
        if (CGRectGetMaxX(target) > CGRectGetMaxX(container.frame) - 4) {
            target.origin.x = CGRectGetMaxX(container.frame) - 4 - target.size.width;
        }
    }
    void (^apply)(void) = ^{
        highlight.frame = target;
        highlight.layer.cornerRadius = target.size.height / 2;
    };
    if (animated) {
        [UIView animateWithDuration:0.25 animations:apply];
    } else {
        apply();
    }
}

// 给主 TabBar 上玻璃: 背景清掉, 放一个玻璃胶囊, 按钮在胶囊里垂直居中.
static void ZYGlassTabBarApply(UITabBar *tabBar) {
    if (!tabBar) return;
    CGRect bounds = tabBar.bounds;
    if (bounds.size.width < 100 || bounds.size.height < 60) return;
    // 第一次: 存下原来的背景, 关掉时恢复
    if (!objc_getAssociatedObject(tabBar, &ZYGlassAppliedKey)) {
        objc_setAssociatedObject(tabBar, &ZYGlassSavedBGKey, tabBar.backgroundImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(tabBar, &ZYGlassSavedShadowKey, tabBar.shadowImage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(tabBar, &ZYGlassSavedTintKey, tabBar.barTintColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(tabBar, &ZYGlassSavedUnselectedKey, tabBar.unselectedItemTintColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (@available(iOS 13.0, *)) {
            objc_setAssociatedObject(tabBar, &ZYGlassSavedAppearanceKey, tabBar.standardAppearance, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(tabBar, &ZYGlassSavedTranslucentKey, @(tabBar.translucent), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // 把 TabBar 自己的背景全清掉, 只留我们的玻璃胶囊; 外面透出下面的内容
    tabBar.backgroundImage = [[UIImage alloc] init];
    tabBar.shadowImage = [[UIImage alloc] init];
    tabBar.barTintColor = [UIColor clearColor];
    tabBar.translucent = YES;
    tabBar.unselectedItemTintColor = [UIColor colorWithWhite:1 alpha:0.85];
    if (@available(iOS 13.0, *)) {
        UITabBarAppearance *app = [[UITabBarAppearance alloc] init];
        [app configureWithTransparentBackground];
        tabBar.standardAppearance = app;
        if (@available(iOS 15.0, *)) {
            tabBar.scrollEdgeAppearance = app;
        }
    }
    // 胶囊尺寸: 左右各留 16, 高 64, 底部留 8 (在 Home Indicator 上面)
    CGFloat safeBottom = tabBar.safeAreaInsets.bottom;
    CGFloat pillH = 64;
    if (pillH > bounds.size.height - safeBottom - 16) pillH = bounds.size.height - safeBottom - 16;
    if (pillH < 52) pillH = 52;
    CGFloat pillY = bounds.size.height - safeBottom - 8 - pillH;
    if (pillY < 4) pillY = 4;
    CGRect pillFrame = CGRectMake(16, pillY, bounds.size.width - 32, pillH);
    // 玻璃胶囊: 外层负责圆角和阴影, 内层是磨砂, 再加一圈高光描边
    UIView *container = [tabBar viewWithTag:ZYGlassPillTag];
    if (!container) {
        container = [[UIView alloc] init];
        container.tag = ZYGlassPillTag;
        container.backgroundColor = [UIColor clearColor];
        container.layer.shadowColor = [UIColor blackColor].CGColor;
        container.layer.shadowOpacity = 0.35;
        container.layer.shadowRadius = 16;
        container.layer.shadowOffset = CGSizeMake(0, 6);
        container.userInteractionEnabled = NO;
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
        blur.backgroundColor = [UIColor colorWithWhite:0 alpha:0.30];
        blur.clipsToBounds = YES;
        blur.frame = container.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.tag = ZYGlassBlurTag;
        [container addSubview:blur];
        UIView *edge = [[UIView alloc] initWithFrame:container.bounds];
        edge.backgroundColor = [UIColor clearColor];
        edge.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
        edge.layer.borderWidth = 1;
        edge.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        edge.tag = ZYGlassEdgeTag;
        [container addSubview:edge];
        [tabBar insertSubview:container atIndex:0];
    }
    container.frame = pillFrame;
    container.layer.cornerRadius = pillH / 2;
    UIVisualEffectView *blur = (UIVisualEffectView *)[container viewWithTag:ZYGlassBlurTag];
    blur.layer.cornerRadius = pillH / 2;
    UIView *edge = [container viewWithTag:ZYGlassEdgeTag];
    edge.layer.cornerRadius = pillH / 2;
    // 选中高亮 (比玻璃再暗一圈的胶囊, 衬在选中的 tab 下面)
    UIView *highlight = [tabBar viewWithTag:ZYGlassHighlightTag];
    if (!highlight) {
        highlight = [[UIView alloc] init];
        highlight.tag = ZYGlassHighlightTag;
        highlight.backgroundColor = [UIColor colorWithWhite:0 alpha:0.30];
        highlight.userInteractionEnabled = NO;
        [tabBar insertSubview:highlight aboveSubview:container];
    }
    // 把按钮在胶囊里垂直居中
    CGFloat pillCenterY = CGRectGetMidY(pillFrame);
    for (UIView *sub in tabBar.subviews) {
        if (ZYIsTabBarButton(sub)) {
            CGPoint c = sub.center;
            c.y = pillCenterY;
            sub.center = c;
        }
    }
    // 高亮对准选中的按钮 (布局时直接到位, 不做动画)
    ZYGlassUpdateHighlight(tabBar, NO);
    objc_setAssociatedObject(tabBar, &ZYGlassAppliedKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 关掉玻璃: 把玻璃和高亮拿掉, 原来的背景原样恢复.
static void ZYGlassTabBarRemove(UITabBar *tabBar) {
    if (!tabBar) return;
    if (!objc_getAssociatedObject(tabBar, &ZYGlassAppliedKey)) return; // 没应用过
    [[tabBar viewWithTag:ZYGlassPillTag] removeFromSuperview];
    [[tabBar viewWithTag:ZYGlassHighlightTag] removeFromSuperview];
    tabBar.backgroundImage = objc_getAssociatedObject(tabBar, &ZYGlassSavedBGKey);
    tabBar.shadowImage = objc_getAssociatedObject(tabBar, &ZYGlassSavedShadowKey);
    tabBar.barTintColor = objc_getAssociatedObject(tabBar, &ZYGlassSavedTintKey);
    tabBar.unselectedItemTintColor = objc_getAssociatedObject(tabBar, &ZYGlassSavedUnselectedKey);
    if (@available(iOS 13.0, *)) {
        UITabBarAppearance *app = objc_getAssociatedObject(tabBar, &ZYGlassSavedAppearanceKey);
        if (app) {
            tabBar.standardAppearance = app;
            if (@available(iOS 15.0, *)) {
                tabBar.scrollEdgeAppearance = app;
            }
        }
    }
    NSNumber *trans = objc_getAssociatedObject(tabBar, &ZYGlassSavedTranslucentKey);
    if (trans) tabBar.translucent = [trans boolValue];
    objc_setAssociatedObject(tabBar, &ZYGlassAppliedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [tabBar setNeedsLayout];
}

// 把上玻璃 / 拿掉玻璃推迟到布局结束后的下一轮主线程做, 别在
// layoutSubviews 里直接改 (启动时 TabBar 正在布局, 直接改外观
// 和加子 view 会跟它打架, 卡在启动界面然后闪退).
static void ZYGlassScheduleApply(UITabBar *tabBar) {
    if (objc_getAssociatedObject(tabBar, &ZYGlassApplyPendingKey)) return; // 已经排队了
    objc_setAssociatedObject(tabBar, &ZYGlassApplyPendingKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{
        objc_setAssociatedObject(tabBar, &ZYGlassApplyPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!tabBar.window) return;
        if (ZYGlassEnabled()) {
            ZYGlassTabBarApply(tabBar);
        } else {
            ZYGlassTabBarRemove(tabBar);
        }
    });
}

// 按开关状态给主 TabBar 上玻璃或拿掉 (开关在设置页里点, 不在布局中途,
// 但也走排队, 稳一点). 优先用钩子记下来的主控制器, 找不到再去找.
static void ZYGlassTabBarRefresh(void) {
    UITabBarController *tbc = zyMainTabBarController;
    if (!tbc) tbc = ZYMainTabBarController();
    if (!tbc || !tbc.tabBar) return;
    ZYGlassScheduleApply(tbc.tabBar);
    [tbc.tabBar setNeedsLayout];
}

// 在设置页顶部放一张开关卡片: 「液态玻璃 TabBar」+ 副标题 + UISwitch.
// 原来要是有表头, 把它接在卡片下面, 别盖掉.
static void ZYGlassInstallSettingsHeader(ZYSettingsViewController *vc) {
    UITableView *tv = vc.tableView;
    if (!tv) {
        for (UIView *sub in vc.view.subviews) {
            if ([sub isKindOfClass:[UITableView class]]) { tv = (UITableView *)sub; break; }
        }
    }
    if (!tv) return;
    CGFloat W = tv.bounds.size.width;
    if (W < 100) W = [UIScreen mainScreen].bounds.size.width;
    UIView *current = tv.tableHeaderView;
    // 已经是我们做的, 且宽度对得上, 不用重做 (转屏宽度变了才重做)
    if (current && current.tag == ZYGlassHeaderTag && fabs(current.frame.size.width - W) < 1) return;
    // 第一次: 记住原来的表头 (如果它不是我们的)
    UIView *orig = objc_getAssociatedObject(tv, &ZYGlassOrigHeaderKey);
    if (!orig && current && current.tag != ZYGlassHeaderTag) {
        orig = current;
        objc_setAssociatedObject(tv, &ZYGlassOrigHeaderKey, orig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat cardH = 64;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, cardH)];
    card.backgroundColor = [UIColor systemBackgroundColor];
    card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, W - 16 - 70, 22)];
    title.text = @"液态玻璃 TabBar";
    title.font = [UIFont systemFontOfSize:17];
    title.textColor = [UIColor labelColor];
    title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [card addSubview:title];
    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(16, 34, W - 16 - 70, 18)];
    sub.text = @"底部 TabBar 变成悬浮液态玻璃";
    sub.font = [UIFont systemFontOfSize:13];
    sub.textColor = [UIColor secondaryLabelColor];
    sub.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [card addSubview:sub];
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = ZYGlassEnabled();
    [sw addTarget:zyGlassHelper action:@selector(glassSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    CGSize swSize = sw.frame.size;
    sw.frame = CGRectMake(W - 16 - swSize.width, (cardH - swSize.height) / 2, swSize.width, swSize.height);
    sw.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [card addSubview:sw];
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, cardH - 0.5, W - 16, 0.5)];
    line.backgroundColor = [UIColor separatorColor];
    line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [card addSubview:line];
    UIView *container;
    if (orig) {
        container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, cardH + orig.frame.size.height)];
        container.tag = ZYGlassHeaderTag;
        container.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [container addSubview:card];
        orig.frame = CGRectMake(0, cardH, W, orig.frame.size.height);
        [container addSubview:orig];
    } else {
        container = card;
        container.tag = ZYGlassHeaderTag;
    }
    tv.tableHeaderView = container;
}

%hook UITabBar

- (void)layoutSubviews {
    %orig;
    // 只改主 TabBar, 别的 TabBar (比如弹窗里的) 不动.
    // v1.0.1: 这里只排队, 不直接改. 布局中途改外观 / 加子 view 会
    // 跟 TabBar 自己的布局打架, 启动时卡在启动界面然后闪退.
    // v1.0.2: 沿响应链找控制器 (不用再靠 keyWindow 去找).
    UITabBarController *tbc = ZYTabBarControllerForTabBar(self);
    if (!tbc) tbc = ZYMainTabBarController();
    if (!tbc || tbc.tabBar != self) return;
    ZYGlassScheduleApply(self);
}

- (void)setSelectedItem:(UITabBarItem *)selectedItem {
    %orig;
    UITabBarController *tbc = ZYMainTabBarController();
    if (!tbc || tbc.tabBar != self) return;
    if (!ZYGlassEnabled()) return;
    // 切换 tab 时高亮滑过去
    ZYGlassUpdateHighlight(self, YES);
}

%end

// 直接钩 TabBarController: 自己就是控制器, 不用再去找主 TabBar.
// 布局完和出现时都排队上玻璃 (只排队, 不直接改, 还是 v1.0.1 的规矩).
%hook UITabBarController

- (void)viewDidLayoutSubviews {
    %orig;
    zyMainTabBarController = self;
    if (self.tabBar) ZYGlassScheduleApply(self.tabBar);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    zyMainTabBarController = self;
    if (self.tabBar) ZYGlassScheduleApply(self.tabBar);
}

%end

%hook ZYSettingsViewController

- (void)viewDidLoad {
    %orig;
    ZYGlassInstallSettingsHeader(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    ZYGlassInstallSettingsHeader(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    ZYGlassInstallSettingsHeader(self);
}

%end

%ctor {
    zyGlassHelper = [[ZYGlassHelper alloc] init];
    // 开关默认开, 装上就能看到玻璃 TabBar; 主 TabBar 一布局就上玻璃
}
