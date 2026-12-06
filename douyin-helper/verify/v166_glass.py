P='/workspace/work/nao-ios/douyin-helper/Tweak.xm'
s=open(P).read()
def rep(old,new,cnt=1):
    global s; n=s.count(old); assert n==cnt,(n,old[:100]); s=s.replace(old,new)

# ---- 1. panel style + backgrounds ----
rep('''static UIView *DHGlassBackgroundView(void) {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];''','''// v1.66 (items 6/8): accent colour + panel theme.
// DouyinHelperPanelStyle: 0 毛玻璃 (DYYY dark blur), 1 液态玻璃 (iOS 26+
// UIGlassEffect, looked up at runtime; older iOS gets a thin material).
static UIColor *DHIconTintColor(void);
static NSInteger DHPanelStyle(void) {
    id v = DHPrefObject(@"DouyinHelperPanelStyle");
    return [v respondsToSelector:@selector(integerValue)] && [v integerValue] == 1 ? 1 : 0;
}
static NSString *DHPanelStyleName(NSInteger st) { return st == 1 ? @"液态玻璃" : @"毛玻璃"; }
static UIVisualEffect *DHLiquidGlassEffect(void) {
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
static UIView *DHGlassBackgroundView(void);
static UIView *DHPanelBackgroundView(void) {
    if (DHPanelStyle() != 1) return DHGlassBackgroundView();
    UIVisualEffect *glass = DHLiquidGlassEffect();
    UIVisualEffectView *bv = [[UIVisualEffectView alloc] initWithEffect:glass ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    // light sheen from the top edge + a faint dark tint so white text
    // stays readable over bright video
    UIView *tint = [[UIView alloc] initWithFrame:bv.bounds];
    tint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tint.userInteractionEnabled = NO;
    [bv.contentView addSubview:tint];
    CAGradientLayer *sheen = [CAGradientLayer layer];
    sheen.colors = @[(__bridge id)[UIColor colorWithWhite:1 alpha:0.18].CGColor, (__bridge id)[UIColor colorWithWhite:1 alpha:0].CGColor];
    sheen.startPoint = CGPointMake(0.5, 0);
    sheen.endPoint = CGPointMake(0.5, 0.35);
    sheen.frame = CGRectMake(0, 0, 2000, 2000);
    [tint.layer addSublayer:sheen];
    return bv;
}
// One card's background for the main page's category cards.
static UIView *DHPanelCardBackgroundView(void) {
    UIView *card = nil;
    if (DHPanelStyle() == 1) {
        UIVisualEffect *glass = DHLiquidGlassEffect();
        UIVisualEffectView *ev = [[UIVisualEffectView alloc] initWithEffect:glass ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        card = ev;
        card.layer.borderWidth = 0.5;
        card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
        card.layer.cornerRadius = 22;
    } else {
        card = [[UIView alloc] init];
        card.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
        card.layer.cornerRadius = 14;
    }
    if (@available(iOS 13.0, *)) card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    card.tag = 4343;
    return card;
}
static UIColor *DHPanelCellColor(void) {
    return [UIColor colorWithWhite:1 alpha:DHPanelStyle() == 1 ? 0.14 : 0.1];
}
// accent-filled rounded tile with a white SF Symbol (main-page cards)
static UIImage *DHIconTile(NSString *symbol, UIColor *color) {
    CGFloat side = 34;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
    UIImage *sym = [[UIImage systemImageNamed:symbol ?: @"circle"] imageWithConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]];
    UIImage *img = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:9];
        [color setFill];
        [p fill];
        UIImage *w = [sym imageWithTintColor:[UIColor whiteColor] renderingMode:UIImageRenderingModeAlwaysOriginal];
        CGSize sz = w.size;
        [w drawInRect:CGRectMake((side - sz.width) / 2, (side - sz.height) / 2, sz.width, sz.height)];
    }];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
static UIView *DHGlassBackgroundView(void) {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];''')

# ---- 2. cells restyle per theme ----
rep('''    if (!DHSettingsIsGlass((UIViewController *)self)) return;
    cell.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];''','''    if (!DHSettingsIsGlass((UIViewController *)self)) return;
    if ([cell.backgroundView viewWithTag:4343] || cell.backgroundView.tag == 4343) {
        cell.backgroundColor = [UIColor clearColor];   // main-page card draws itself
    } else {
        cell.backgroundColor = DHPanelCellColor();
    }
    if ([cell.accessoryView isKindOfClass:[UISwitch class]]) ((UISwitch *)cell.accessoryView).onTintColor = DHIconTintColor();''')

# ---- 3. per-VC glass styling: shared background lives on the nav ----
rep('''    if (DHSettingsIsGlass(vc)) {
        UITableView *gt = [vc isKindOfClass:[UITableViewController class]] ? ((UITableViewController *)vc).tableView : nil;
        if (!gt) for (UIView *sub in vc.view.subviews) if ([sub isKindOfClass:[UITableView class]]) { gt = (UITableView *)sub; break; }
        if (gt) {
            gt.backgroundColor = [UIColor clearColor];
            gt.backgroundView = DHGlassBackgroundView();
            gt.separatorColor = [UIColor colorWithWhite:1 alpha:0.12];
        }
        if (!gt || gt.superview == vc.view) {
            vc.view.backgroundColor = [UIColor clearColor];
            if (gt != (id)vc.view) {
                UIView *bg = DHGlassBackgroundView();
                bg.frame = vc.view.bounds;
                bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [vc.view insertSubview:bg atIndex:0];
            }
        }
        BOOL isRoot = vc.navigationController.viewControllers.firstObject == vc;
        vc.navigationItem.largeTitleDisplayMode = isRoot ? UINavigationItemLargeTitleDisplayModeAlways : UINavigationItemLargeTitleDisplayModeNever;
        DHGlassStyleNavBar(vc.navigationController);
        if (isRoot) DHGlassGradientTitle(vc);
        return;   // fixed dark look, no theme observer needed
    }''','''    if (DHSettingsIsGlass(vc)) {
        DHGlassStyleVC(vc);
        return;   // the glass nav restyles its pages itself on theme change
    }''')

rep('''static void DHMatchWindowAppearanceForVC(UIViewController *vc) {
    if (!vc) return;''','''// v1.66: every page in the glass sheet is fully clear; ONE background
// sits on the navigation controller behind all pages, so a push/pop
// never stacks two blurs or exposes a dark gap (item 7).
static void DHGlassStyleVC(UIViewController *vc) {
    if (!vc) return;
    UITableView *gt = [vc isKindOfClass:[UITableViewController class]] ? ((UITableViewController *)vc).tableView : nil;
    if (!gt) for (UIView *sub in vc.view.subviews) if ([sub isKindOfClass:[UITableView class]]) { gt = (UITableView *)sub; break; }
    if (gt) {
        gt.backgroundColor = [UIColor clearColor];
        gt.backgroundView = nil;
        gt.separatorColor = [UIColor colorWithWhite:1 alpha:0.12];
    }
    vc.view.backgroundColor = [UIColor clearColor];
    UINavigationController *nav = vc.navigationController;
    BOOL isRoot = !nav || nav.viewControllers.firstObject == vc;
    vc.navigationItem.largeTitleDisplayMode = isRoot ? UINavigationItemLargeTitleDisplayModeAlways : UINavigationItemLargeTitleDisplayModeNever;
    if (isRoot) {
        DHGlassGradientTitle(vc);
    } else {
        // item 9: the category name always sits in the middle of the bar
        UILabel *tl = [vc.navigationItem.titleView isKindOfClass:[UILabel class]] ? (UILabel *)vc.navigationItem.titleView : [[UILabel alloc] init];
        tl.text = vc.title ?: @"";
        tl.textColor = [UIColor whiteColor];
        tl.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        tl.textAlignment = NSTextAlignmentCenter;
        [tl sizeToFit];
        vc.navigationItem.titleView = tl;
    }
    if (nav) DHGlassStyleNavBar(nav);
}

static void DHMatchWindowAppearanceForVC(UIViewController *vc) {
    if (!vc) return;''')
# DHGlassStyleVC uses DHGlassGradientTitle / DHGlassStyleNavBar - both defined above DHMatchWindowAppearanceForVC already.

# ---- 4. glass navigation controller with fade transition ----
rep('''static void DHPresentSettingsSheet(void) {''','''// v1.66 (item 7): own push/pop animation for the glass sheet - the new
// page slides in 36pt while fading in, the old one fades out and
// drifts 18pt back; pop is the mirror. No parallax dimming view, so
// nothing turns black mid-way. Edge swipe drives the same animation.
@interface DHGlassFadeAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic, assign) BOOL pushing;
@end
@implementation DHGlassFadeAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)ctx { return 0.34; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)ctx {
    UIView *container = [ctx containerView];
    UIViewController *fromVC = [ctx viewControllerForKey:UITransitionContextFromViewControllerKey];
    UIViewController *toVC = [ctx viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *fromV = [ctx viewForKey:UITransitionContextFromViewKey] ?: fromVC.view;
    UIView *toV = [ctx viewForKey:UITransitionContextToViewKey] ?: toVC.view;
    container.backgroundColor = [UIColor clearColor];
    toV.frame = [ctx finalFrameForViewController:toVC];
    BOOL push = self.pushing;
    if (push) [container addSubview:toV];
    else [container insertSubview:toV belowSubview:fromV];
    toV.alpha = 0;
    toV.transform = CGAffineTransformMakeTranslation(push ? 36 : -18, 0);
    BOOL interactive = [ctx isInteractive];
    void (^anim)(void) = ^{
        toV.alpha = 1;
        toV.transform = CGAffineTransformIdentity;
        fromV.alpha = 0;
        fromV.transform = CGAffineTransformMakeTranslation(push ? -18 : 36, 0);
    };
    void (^done)(BOOL) = ^(__unused BOOL finished) {
        BOOL cancelled = [ctx transitionWasCancelled];
        fromV.alpha = 1;
        fromV.transform = CGAffineTransformIdentity;
        toV.alpha = 1;
        toV.transform = CGAffineTransformIdentity;
        if (cancelled) [toV removeFromSuperview];
        [ctx completeTransition:!cancelled];
    };
    if (interactive) {
        [UIView animateWithDuration:[self transitionDuration:ctx] delay:0 options:UIViewAnimationOptionCurveLinear animations:anim completion:done];
    } else {
        [UIView animateWithDuration:[self transitionDuration:ctx] delay:0 usingSpringWithDamping:0.92 initialSpringVelocity:0 options:UIViewAnimationOptionCurveEaseOut animations:anim completion:done];
    }
}
@end

@interface DHGlassNavController : UINavigationController <UINavigationControllerDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *dhBackground;
@property (nonatomic, strong) UIPercentDrivenInteractiveTransition *dhInteraction;
@property (nonatomic, strong) id dhThemeToken;
@end
@implementation DHGlassNavController
- (void)viewDidLoad {
    [super viewDidLoad];
    objc_setAssociatedObject(self, &kDHGlassNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (@available(iOS 13.0, *)) self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [UIColor clearColor];
    self.delegate = self;
    [self dhInstallBackground];
    DHGlassStyleNavBar(self);
    self.interactivePopGestureRecognizer.enabled = NO;
    UIScreenEdgePanGestureRecognizer *edge = [[UIScreenEdgePanGestureRecognizer alloc] initWithTarget:self action:@selector(dhEdgePan:)];
    edge.edges = UIRectEdgeLeft;
    edge.delegate = self;
    [self.view addGestureRecognizer:edge];
    __weak DHGlassNavController *ws = self;
    self.dhThemeToken = [[NSNotificationCenter defaultCenter] addObserverForName:kDHSettingsThemeNote object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
        [ws dhRestyle];
    }];
}
- (void)dealloc {
    if (self.dhThemeToken) [[NSNotificationCenter defaultCenter] removeObserver:self.dhThemeToken];
}
- (void)dhInstallBackground {
    [self.dhBackground removeFromSuperview];
    UIView *bg = DHPanelBackgroundView();
    bg.frame = self.view.bounds;
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bg.userInteractionEnabled = NO;
    [self.view insertSubview:bg atIndex:0];
    self.dhBackground = bg;
}
- (void)dhRestyle {
    [self dhInstallBackground];
    DHGlassStyleNavBar(self);
    for (UIViewController *vc in self.viewControllers) {
        DHGlassStyleVC(vc);
        if ([vc isKindOfClass:[UITableViewController class]] && vc.isViewLoaded) [((UITableViewController *)vc).tableView reloadData];
    }
}
- (void)navigationController:(UINavigationController *)nc willShowViewController:(UIViewController *)vc animated:(BOOL)animated {
    DHGlassStyleVC(vc);
}
- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)nc animationControllerForOperation:(UINavigationControllerOperation)op fromViewController:(UIViewController *)fromVC toViewController:(UIViewController *)toVC {
    if (op == UINavigationControllerOperationNone) return nil;
    DHGlassFadeAnimator *a = [[DHGlassFadeAnimator alloc] init];
    a.pushing = (op == UINavigationControllerOperationPush);
    return a;
}
- (id<UIViewControllerInteractiveTransitioning>)navigationController:(UINavigationController *)nc interactionControllerForAnimationController:(id<UIViewControllerAnimatedTransitioning>)ac {
    return self.dhInteraction;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    return self.viewControllers.count > 1 && !self.dhInteraction;
}
- (void)dhEdgePan:(UIScreenEdgePanGestureRecognizer *)g {
    CGFloat w = MAX(CGRectGetWidth(self.view.bounds), 1);
    CGFloat t = [g translationInView:self.view].x;
    CGFloat progress = MIN(MAX(t / w, 0), 1);
    switch (g.state) {
        case UIGestureRecognizerStateBegan:
            self.dhInteraction = [[UIPercentDrivenInteractiveTransition alloc] init];
            [self popViewControllerAnimated:YES];
            break;
        case UIGestureRecognizerStateChanged:
            [self.dhInteraction updateInteractiveTransition:progress];
            break;
        case UIGestureRecognizerStateEnded: {
            CGFloat v = [g velocityInView:self.view].x;
            if (progress > 0.35 || v > 600) [self.dhInteraction finishInteractiveTransition];
            else [self.dhInteraction cancelInteractiveTransition];
            self.dhInteraction = nil;
            break;
        }
        default:
            [self.dhInteraction cancelInteractiveTransition];
            self.dhInteraction = nil;
            break;
    }
}
@end

static void DHPresentSettingsSheet(void) {''')
rep('''    UINavigationController *nav = [[UINavigationController alloc] init];
    objc_setAssociatedObject(nav, &kDHGlassNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    nav.viewControllers = @[vc];''','''    DHGlassNavController *nav = [[DHGlassNavController alloc] init];
    objc_setAssociatedObject(nav, &kDHGlassNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    nav.viewControllers = @[vc];''')

# ---- 5. accent colour ----
rep('''static UIColor *DHIconTintColor(void) {
    return [UIColor colorWithRed:0x55/255.0 green:0xCD/255.0 blue:0xB9/255.0 alpha:1];
}''','''// v1.66 (item 6): 主题颜色. Icons, switches and the panel's card tiles
// all take this one colour; default stays the original 青绿 #55CDB9.
static NSArray<NSArray *> *DHAccentOptions(void) {
    return @[@[@"青绿", @0x55CDB9], @[@"抖音红", @0xFE2C55], @[@"天蓝", @0x0A84FF], @[@"紫罗兰", @0xAF52DE],
             @[@"橙色", @0xFF9F0A], @[@"樱花粉", @0xFF6B9D], @[@"翠绿", @0x34C759], @[@"香槟金", @0xE5B95C]];
}
static NSInteger DHAccentIndex(void) {
    id v = DHPrefObject(@"DouyinHelperAccentIndex");
    NSInteger i = [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
    return (i >= 0 && i < (NSInteger)DHAccentOptions().count) ? i : 0;
}
static UIColor *DHIconTintColor(void) {
    NSUInteger hex = [DHAccentOptions()[DHAccentIndex()][1] unsignedIntegerValue];
    return [UIColor colorWithRed:((hex >> 16) & 0xFF)/255.0 green:((hex >> 8) & 0xFF)/255.0 blue:(hex & 0xFF)/255.0 alpha:1];
}''')
rep('''    UISwitch *sw = (UISwitch *)cell.accessoryView;
    sw.on = on;
    sw.tag = tag;''','''    UISwitch *sw = (UISwitch *)cell.accessoryView;
    sw.on = on;
    sw.tag = tag;
    sw.onTintColor = DHIconTintColor();''')
# item 5: four-zone icons
rep('''        cell.imageView.tintColor = [UIColor systemOrangeColor];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;''','''        cell.imageView.tintColor = DHIconTintColor();   // v1.66: same colour as every other icon
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;''')
# engine section 6 rows 1 (accent) and 3 (panel style)
rep('''        return DHSettingsNavCell(tableView, @"主题", @"", @"circle.lefthalf.filled");
    } else if (indexPath.section == 7) {''','''        if (indexPath.row == 1) return DHSettingsNavCell(tableView, @"主题颜色", DHAccentOptions()[DHAccentIndex()][0], @"paintpalette");
        if (indexPath.row == 3) return DHSettingsNavCell(tableView, @"双指面板风格", DHPanelStyleName(DHPanelStyle()), @"square.on.square");
        return DHSettingsNavCell(tableView, @"主题", @"", @"circle.lefthalf.filled");
    } else if (indexPath.section == 7) {''')
rep('''        if (indexPath.row == 0) [self dhPickTheme];
        else if (indexPath.row == 2) [self dhPickGlobalScale];''','''        if (indexPath.row == 0) [self dhPickTheme];
        else if (indexPath.row == 1) [self dhPickAccent];
        else if (indexPath.row == 2) [self dhPickGlobalScale];
        else if (indexPath.row == 3) [self dhPickPanelStyle];''')
rep('''- (void)dhPickTheme {''','''- (void)dhPickAccent {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"主题颜色" message:@"图标、开关和面板卡片统一使用这个颜色" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *opts = DHAccentOptions();
    for (NSInteger i = 0; i < (NSInteger)opts.count; i++) {
        NSString *label = opts[i][0];
        if (i == DHAccentIndex()) label = [@"✓ " stringByAppendingString:label];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [DHDefaults() setObject:@(i) forKey:@"DouyinHelperAccentIndex"];
            [DHDefaults() synchronize]; DHPrefCacheReset();
            DHPostSettingsThemeChanged();
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}
- (void)dhPickPanelStyle {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"双指面板风格" message:@"液态玻璃需要 iOS 26 及以上，更低的系统用半透明材质代替" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < 2; i++) {
        NSString *label = DHPanelStyleName(i);
        if (i == DHPanelStyle()) label = [@"✓ " stringByAppendingString:label];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [DHDefaults() setObject:@(i) forKey:@"DouyinHelperPanelStyle"];
            [DHDefaults() synchronize]; DHPrefCacheReset();
            DHPostSettingsThemeChanged();
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dhPickTheme {''')
rep('''@{@"t": @"外观", @"f": @"全局缩放作用于右侧栏与昵称文案。", @"i": DHRows(6, @[@0, @2])},''','''@{@"t": @"外观", @"f": @"主题颜色统一图标、开关和卡片；双指面板可选毛玻璃或液态玻璃。全局缩放作用于右侧栏与昵称文案。", @"i": DHRows(6, @[@0, @1, @3, @2])},''')

# ---- 6. home top-left sidebar button (item 4): engine 11 row 5 ----
rep('''        return DHSettingsNavCell(tableView, @"评论长按菜单", @"逐项开关", @"text.bubble");
    } else if (indexPath.section == 12) {''','''        if (indexPath.row == 5) {
            return DHSettingsModeCell(tableView, @"左上角侧栏按钮", @"首页左上角的三横线按钮", @"line.3.horizontal", DHDisplayModeForKey(@"DouyinHelperHomeLeftSideMode"));
        }
        return DHSettingsNavCell(tableView, @"评论长按菜单", @"逐项开关", @"text.bubble");
    } else if (indexPath.section == 12) {''')
rep('''        } else if (indexPath.row == 2) {
            DHCommentMenuSettingsViewController *sub = [[DHCommentMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        }''','''        } else if (indexPath.row == 2) {
            DHCommentMenuSettingsViewController *sub = [[DHCommentMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        } else if (indexPath.row == 5) {
            [self dhPickDisplayModeWithTitle:@"左上角侧栏按钮" key:@"DouyinHelperHomeLeftSideMode" refresh:^{ DHHomeLeftSideRefresh(); }];
        }''')
rep('''            @{@"t": @"顶部", @"f": @"首次打开首页时自动记录全部频道。", @"i": @[@[@11, @0]]},''','''            @{@"t": @"顶部", @"f": @"首次打开首页时自动记录全部频道。左上角按钮：隐藏只是看不见、位置还在（也点不到）；移除连位置一起去掉。", @"i": @[@[@11, @0], @[@11, @5]]},''')
open(P,'w').write(s); print('ok')
