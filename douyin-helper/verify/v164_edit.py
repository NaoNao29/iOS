P='/workspace/work/nao-ios/douyin-helper/'
s=open(P+'Tweak.xm').read()
def rep(old,new,cnt=1):
    global s
    n=s.count(old); assert n==cnt,(n,old[:100]); s=s.replace(old,new)

# ===== A. theme helpers =====
rep('''static void DHMatchWindowAppearanceForVC(UIViewController *vc) {
    if (!vc) return;
    if (@available(iOS 13.0, *)) {''','''// v1.64: Douyin's own theme (DYYY DYYYUtils isDarkMode). Douyin's dark
// mode is not always the UIKit trait, so "跟随系统" follows Douyin.
static BOOL DHDouyinIsDark(void) {
    Class cls = NSClassFromString(@"AWEUIThemeManager");
    SEL sel = NSSelectorFromString(@"isLightTheme");
    if (cls && [cls respondsToSelector:sel]) return !((BOOL (*)(id, SEL))objc_msgSend)(cls, sel);
    if (cls) {
        id mgr = nil;
        SEL shared = NSSelectorFromString(@"sharedManager");
        SEL inst = NSSelectorFromString(@"sharedInstance");
        if ([cls respondsToSelector:shared]) mgr = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        else if ([cls respondsToSelector:inst]) mgr = ((id (*)(id, SEL))objc_msgSend)(cls, inst);
        if (mgr && [mgr respondsToSelector:sel]) return !((BOOL (*)(id, SEL))objc_msgSend)(mgr, sel);
    }
    return DHWindowIsDark();
}
static BOOL DHSettingsWantsDark(void) {
    NSString *theme = DHAppearanceTheme();
    if ([theme isEqualToString:@"light"]) return NO;
    if ([theme isEqualToString:@"dark"]) return YES;
    return DHDouyinIsDark();
}
// Page and card colours copied from Douyin's own settings page when it
// is seen (index 0 light, 1 dark); fallbacks match Douyin's palette.
static UIColor *dhNativeSettingsBG[2] = {nil, nil};
static UIColor *dhNativeSettingsCard[2] = {nil, nil};
static UIColor *DHSettingsPageBGColor(void) {
    static UIColor *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
            BOOL dark = t.userInterfaceStyle == UIUserInterfaceStyleDark;
            UIColor *n = dhNativeSettingsBG[dark ? 1 : 0];
            if (n) return n;
            return dark ? [UIColor colorWithRed:22/255.0 green:24/255.0 blue:35/255.0 alpha:1] : [UIColor colorWithWhite:239/255.0 alpha:1];
        }];
    });
    return c;
}
static UIColor *DHSettingsCardColor(void) {
    static UIColor *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
            BOOL dark = t.userInterfaceStyle == UIUserInterfaceStyleDark;
            UIColor *n = dhNativeSettingsCard[dark ? 1 : 0];
            if (n) return n;
            return dark ? [UIColor colorWithRed:37/255.0 green:39/255.0 blue:51/255.0 alpha:1] : [UIColor whiteColor];
        }];
    });
    return c;
}
static NSString *const kDHSettingsThemeNote = @"DouyinHelperSettingsThemeChanged";
static void DHPostSettingsThemeChanged(void) {
    static BOOL pending = NO;
    if (pending) return;
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        pending = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:kDHSettingsThemeNote object:nil];
    });
}

static void DHMatchWindowAppearanceForVC(UIViewController *vc) {
    if (!vc) return;
    if (@available(iOS 13.0, *)) {
        // v1.64: the wanted style is the plugin theme, or Douyin's own
        // theme for "跟随系统"; re-run on every theme change (live).
        UIUserInterfaceStyle want64 = DHSettingsWantsDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        if (vc.overrideUserInterfaceStyle != want64) vc.overrideUserInterfaceStyle = want64;
        UINavigationController *nav = vc.navigationController;
        if (nav && [NSStringFromClass([nav.viewControllers.firstObject class]) hasPrefix:@"DH"] && nav.overrideUserInterfaceStyle != want64) {
            nav.overrideUserInterfaceStyle = want64;   // our own sheet: bar follows too
        }
        return;
    }
    if (@available(iOS 13.0, *)) {''')

# observer holder + attach
rep('''static UIViewController *DHTopViewController(void) {
    UIViewController *vc = DHKeyWindow().rootViewController;''','''@interface DHThemeObserverHolder : NSObject
@property (nonatomic, strong) id token;
@end
@implementation DHThemeObserverHolder
- (void)dealloc { if (self.token) [[NSNotificationCenter defaultCenter] removeObserver:self.token]; }
@end
static const char kDHThemeObserverKey = 0;
// v1.64: every plugin settings page: Douyin page colour, the right
// style now, and a live re-apply whenever the theme changes.
static void DHSettingsThemeAttach(UIViewController *vc) {
    if (!vc) return;
    DHMatchWindowAppearanceForVC(vc);
    if ([vc isKindOfClass:[UITableViewController class]]) ((UITableViewController *)vc).tableView.backgroundColor = DHSettingsPageBGColor();
    else vc.view.backgroundColor = DHSettingsPageBGColor();
    if (objc_getAssociatedObject(vc, &kDHThemeObserverKey)) return;
    DHThemeObserverHolder *h = [[DHThemeObserverHolder alloc] init];
    __weak UIViewController *wvc = vc;
    h.token = [[NSNotificationCenter defaultCenter] addObserverForName:kDHSettingsThemeNote object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
        UIViewController *v = wvc;
        if (!v) return;
        DHMatchWindowAppearanceForVC(v);
        if ([v isKindOfClass:[UITableViewController class]]) [((UITableViewController *)v).tableView reloadData];
    }];
    objc_setAssociatedObject(vc, &kDHThemeObserverKey, h, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIViewController *DHTopViewController(void) {
    UIViewController *vc = DHKeyWindow().rootViewController;''')

# all settings pages use the attach + Douyin colours
n1=s.count('    DHMatchWindowAppearanceForVC(self);\n')
s=s.replace('    DHMatchWindowAppearanceForVC(self);\n','    DHSettingsThemeAttach(self);\n')
s=s.replace('    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];\n','')
print('attach sites',n1)
# theme picker posts live change
rep('''            DHApplyAppearanceTheme();
            [self.tableView reloadData];
        }]];''','''            DHApplyAppearanceTheme();
            DHPostSettingsThemeChanged();
            [self.tableView reloadData];
        }]];''')

# cell factories: card colour
for fn in ['DHSwitchCell','DHModeCell','DHNavCell']:
    pass
rep('''    UISwitch *sw = (UISwitch *)cell.accessoryView;
    sw.on = on;
    sw.tag = tag;
    return cell;
}''','''    UISwitch *sw = (UISwitch *)cell.accessoryView;
    sw.on = on;
    sw.tag = tag;
    cell.backgroundColor = DHSettingsCardColor();
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    return cell;
}''')
rep('''    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", detail, DHDisplayModeName(mode)];
    cell.imageView.image = [UIImage systemImageNamed:icon ?: @"circle"];
    cell.imageView.tintColor = DHIconTintColor();
    return cell;''','''    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", detail, DHDisplayModeName(mode)];
    cell.imageView.image = [UIImage systemImageNamed:icon ?: @"circle"];
    cell.imageView.tintColor = DHIconTintColor();
    cell.backgroundColor = DHSettingsCardColor();
    return cell;''')
rep('''    cell.textLabel.text = title;
    cell.detailTextLabel.text = value;
    cell.imageView.image = [UIImage systemImageNamed:icon ?: @"circle"];
    cell.imageView.tintColor = DHIconTintColor();
    return cell;''','''    cell.textLabel.text = title;
    cell.detailTextLabel.text = value;
    cell.imageView.image = [UIImage systemImageNamed:icon ?: @"circle"];
    cell.imageView.tintColor = DHIconTintColor();
    cell.backgroundColor = DHSettingsCardColor();
    return cell;''')

# ===== B. settings entry as its own card above the list =====
a=s.index('@interface DHSettingsRowCell : UITableViewCell')
b=s.index('static void DHOpenSettingsFrom(id settingsVC) {')
ENTRY=r'''// v1.64: the entry is its own card ABOVE Douyin's list (the table's
// header view), so Douyin's rows, their corner rounding and their
// index paths are untouched (v1.3–v1.63 inserted a row into section 0,
// which broke the native last row's bottom corners). Colours, font,
// icon size/position and chevron are copied live from the native first
// row, so dark/light follow Douyin on every layout.
static void DHOpenSettingsFrom(id settingsVC);

@interface DHSettingsEntryHeader : UIView
@property (nonatomic, weak) UIViewController *dhVC;
@property (nonatomic, weak) UITableView *dhTable;
@property (nonatomic, strong) UIView *dhCard;
@property (nonatomic, strong) UIImageView *dhIcon;
@property (nonatomic, strong) UILabel *dhTitle;
@property (nonatomic, strong) UILabel *dhValue;
@property (nonatomic, strong) UIImageView *dhChevron;
@property (nonatomic, strong) UIView *dhOldHeader;
@property (nonatomic, assign) CGFloat dhCardX;
@property (nonatomic, assign) CGFloat dhCardH;
@property (nonatomic, assign) CGRect dhIconFrame;
@property (nonatomic, assign) CGFloat dhTitleX;
@property (nonatomic, assign) CGRect dhChevronFrame;
@end

static UILabel *DHFirstTextLabel(UIView *v, NSInteger depth) {
    if (!v || depth > 5) return nil;
    if ([v isKindOfClass:[UILabel class]] && ((UILabel *)v).text.length && !v.hidden) return (UILabel *)v;
    for (UIView *sub in v.subviews) {
        UILabel *l = DHFirstTextLabel(sub, depth + 1);
        if (l) return l;
    }
    return nil;
}
static void DHCollectImageViews(UIView *v, NSInteger depth, NSMutableArray<UIImageView *> *out) {
    if (!v || depth > 5) return;
    if ([v isKindOfClass:[UIImageView class]] && !v.hidden && ((UIImageView *)v).image && v.bounds.size.width > 4) [out addObject:(UIImageView *)v];
    for (UIView *sub in v.subviews) DHCollectImageViews(sub, depth + 1, out);
}

@implementation DHSettingsEntryHeader
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        UIView *card = [[UIView alloc] init];
        card.layer.cornerRadius = 12;
        if (@available(iOS 13.0, *)) card.layer.cornerCurve = kCACornerCurveContinuous;
        card.clipsToBounds = YES;
        [self addSubview:card];
        self.dhCard = card;
        UIImage *img = [UIImage systemImageNamed:@"puzzlepiece.extension"] ?: [UIImage systemImageNamed:@"slider.horizontal.3"];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [card addSubview:icon];
        self.dhIcon = icon;
        UILabel *title = [[UILabel alloc] init];
        title.text = @"DouyinHelper";
        title.font = [UIFont systemFontOfSize:16];
        [card addSubview:title];
        self.dhTitle = title;
        UILabel *value = [[UILabel alloc] init];
        value.font = [UIFont systemFontOfSize:14];
        value.textAlignment = NSTextAlignmentRight;
        value.text = [@"v" stringByAppendingString:DH_PLUGIN_VERSION];
        [card addSubview:value];
        self.dhValue = value;
        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        chevron.contentMode = UIViewContentModeScaleAspectFit;
        [card addSubview:chevron];
        self.dhChevron = chevron;
        UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dhPress:)];
        press.minimumPressDuration = 0;
        [card addGestureRecognizer:press];
        [self dhApplyFallback];
    }
    return self;
}
- (void)dhApplyFallback {
    BOOL dark = DHDouyinIsDark();
    self.dhCard.backgroundColor = dark ? [UIColor colorWithRed:37/255.0 green:39/255.0 blue:51/255.0 alpha:1] : [UIColor whiteColor];
    UIColor *text = dark ? [UIColor colorWithWhite:1 alpha:0.9] : [UIColor colorWithWhite:0.08 alpha:1];
    self.dhTitle.textColor = text;
    self.dhIcon.tintColor = text;
    UIColor *dim = dark ? [UIColor colorWithWhite:1 alpha:0.35] : [UIColor colorWithWhite:0 alpha:0.3];
    self.dhValue.textColor = dim;
    self.dhChevron.tintColor = dim;
}
- (void)dhPress:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        self.dhCard.alpha = 0.6;
    } else if (g.state == UIGestureRecognizerStateEnded) {
        self.dhCard.alpha = 1;
        CGPoint p = [g locationInView:self.dhCard];
        if (CGRectContainsPoint(self.dhCard.bounds, p) && self.dhVC) DHOpenSettingsFrom(self.dhVC);
    } else if (g.state == UIGestureRecognizerStateCancelled || g.state == UIGestureRecognizerStateFailed) {
        self.dhCard.alpha = 1;
    }
}
// Read the native first row: card x/height, colours, font, icon, chevron.
- (void)dhAdoptFromTable {
    UITableView *t = self.dhTable;
    if (!t || [t numberOfSections] < 1 || [t numberOfRowsInSection:0] < 1) { [self dhApplyFallback]; return; }
    UITableViewCell *native = [t cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    if (!native) { [self dhApplyFallback]; return; }
    UIView *nc = nil;
    @try { id v = [native valueForKey:@"containerView"]; if ([v isKindOfClass:[UIView class]]) nc = v; } @catch (NSException *e) {}
    if (!nc) for (UIView *sub in native.contentView.subviews) if (!nc || sub.bounds.size.width > nc.bounds.size.width) nc = sub;
    if (!nc || nc.bounds.size.width <= 0) { [self dhApplyFallback]; return; }
    UIColor *bg = DHOpaqueBgOf(nc);
    UILabel *title = DHFirstTextLabel(nc, 0);
    if (!bg || !title) { [self dhApplyFallback]; return; }
    CGRect ncInTable = [nc convertRect:nc.bounds toView:t];
    self.dhCardX = CGRectGetMinX(ncInTable);
    self.dhCardH = CGRectGetHeight(ncInTable);
    self.dhCard.backgroundColor = bg;
    self.dhTitle.textColor = title.textColor;
    self.dhTitle.font = title.font;
    self.dhTitleX = [title convertRect:title.bounds toView:nc].origin.x;
    NSMutableArray<UIImageView *> *imgs = [NSMutableArray array];
    DHCollectImageViews(nc, 0, imgs);
    CGFloat mid = nc.bounds.size.width / 2;
    UIImageView *bestLeft = nil;
    for (UIImageView *iv in imgs) {
        CGRect f = [iv convertRect:iv.bounds toView:nc];
        if (CGRectGetMidX(f) < mid) {
            if (!bestLeft || f.size.width * f.size.height > bestLeft.bounds.size.width * bestLeft.bounds.size.height) bestLeft = iv;
        } else {
            self.dhChevronFrame = f;
            self.dhChevron.image = iv.image;
            self.dhChevron.tintColor = iv.tintColor;
            self.dhValue.textColor = iv.tintColor;
        }
    }
    if (bestLeft) {
        self.dhIconFrame = [bestLeft convertRect:bestLeft.bounds toView:nc];
        self.dhIcon.tintColor = bestLeft.tintColor ?: title.textColor;
        CGFloat side = MIN(self.dhIconFrame.size.width, self.dhIconFrame.size.height);
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.82 weight:UIImageSymbolWeightRegular];
        self.dhIcon.preferredSymbolConfiguration = cfg;
    } else {
        self.dhIcon.tintColor = title.textColor;
    }
    // remember Douyin's palette for the plugin pages
    NSInteger idx = DHDouyinIsDark() ? 1 : 0;
    dhNativeSettingsCard[idx] = bg;
    UIColor *pageBG = DHOpaqueBgOf(t);
    if (pageBG) dhNativeSettingsBG[idx] = pageBG;
    [self setNeedsLayout];
}
- (CGFloat)dhHeightForWidth:(CGFloat)w {
    CGFloat h = (self.dhCardH > 20 ? self.dhCardH : 56) + 14;
    if (self.dhOldHeader) h += self.dhOldHeader.frame.size.height;
    return h;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat x = self.dhCardX > 0 ? self.dhCardX : 16;
    CGFloat h = self.dhCardH > 20 ? self.dhCardH : 56;
    self.dhCard.frame = CGRectMake(x, 10, w - 2 * x, h);
    CGFloat cw = w - 2 * x;
    CGRect icon = self.dhIconFrame;
    if (icon.size.width <= 0) icon = CGRectMake(16, 0, 24, 24);
    icon.origin.y = (h - icon.size.height) / 2;
    self.dhIcon.frame = icon;
    CGRect chev = self.dhChevronFrame;
    if (chev.size.width <= 0) chev = CGRectMake(cw - 16 - 8, 0, 8, 14);
    chev.origin.y = (h - chev.size.height) / 2;
    self.dhChevron.frame = chev;
    CGFloat tx = self.dhTitleX > 0 ? self.dhTitleX : CGRectGetMaxX(icon) + 14;
    CGFloat vw = 64;
    self.dhValue.frame = CGRectMake(CGRectGetMinX(chev) - 6 - vw, 0, vw, h);
    self.dhTitle.frame = CGRectMake(tx, 0, CGRectGetMinX(self.dhValue.frame) - tx - 8, h);
    if (self.dhOldHeader) {
        CGRect f = self.dhOldHeader.frame;
        f.origin = CGPointMake(0, CGRectGetMaxY(self.dhCard.frame) + 4);
        f.size.width = w;
        self.dhOldHeader.frame = f;
    }
}
@end

static const char kDHEntryHeaderKey = 0;
// Install (once) and refresh the header card on the root settings table.
static void DHSettingsEntryRefresh(UIViewController *vc, UITableView *tableView) {
    if (!vc || !tableView || tableView.bounds.size.width <= 0) return;
    DHSettingsEntryHeader *hdr = objc_getAssociatedObject(tableView, &kDHEntryHeaderKey);
    if (!hdr) {
        hdr = [[DHSettingsEntryHeader alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 70)];
        UIView *old = tableView.tableHeaderView;
        if (old && ![old isKindOfClass:[DHSettingsEntryHeader class]] && old.frame.size.height > 1) {
            hdr.dhOldHeader = old;
            [hdr addSubview:old];
        }
        objc_setAssociatedObject(tableView, &kDHEntryHeaderKey, hdr, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    hdr.dhVC = vc;
    hdr.dhTable = tableView;
    [hdr dhAdoptFromTable];
    CGFloat w = tableView.bounds.size.width;
    CGFloat h = [hdr dhHeightForWidth:w];
    if (tableView.tableHeaderView != hdr || fabs(hdr.frame.size.height - h) > 0.5 || fabs(hdr.frame.size.width - w) > 0.5) {
        hdr.frame = CGRectMake(0, 0, w, h);
        tableView.tableHeaderView = hdr;
    }
    hdr.dhValue.text = [@"v" stringByAppendingString:DH_PLUGIN_VERSION];
}

'''
s=s[:a]+ENTRY+s[b:]

a=s.index('''%hook AWESettingBaseViewController
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!DHIsRootSettingsPage(self)) return %orig;''')
b=s.index('%end\n',a)+5
s=s[:a]+'''%hook AWESettingBaseViewController
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0 && DHIsRootSettingsPage(self)) DHRecordSettingsInfo(self);
    return %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!DHIsRootSettingsPage(self)) return;
    UITableView *t = nil;
    @try { id v = [(id)self valueForKey:@"tableView"]; if ([v isKindOfClass:[UITableView class]]) t = v; } @catch (NSException *e) {}
    if (t) DHSettingsEntryRefresh((UIViewController *)self, t);
}
%end
'''+s[b:]

# ===== theme live: window trait change =====
a=s.index('// ---------- v1.63: two-finger long press opens settings (DYYY port) ----------')
s=s[:a]+'''// v1.64: dark/light changes (system or Douyin's own switch) reach
// every window's traitCollectionDidChange: — re-style plugin pages live.
%hook UIWindow
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    %orig;
    if (@available(iOS 13.0, *)) {
        if (previous && previous.userInterfaceStyle != self.traitCollection.userInterfaceStyle) DHPostSettingsThemeChanged();
    }
}
%end

'''+s[a:]

# ===== C. block "版本更新" popup =====
rep('''// v1.63: two-finger long press on the feed opens settings (DYYY port), default on.''','''// v1.64: hide Douyin's "版本更新 / 当前应用版本过低" popup, default on.
static BOOL DHBlockUpgradeAlertEnabled(void) {
    if (DHPrefObject(@"DouyinHelperBlockUpgradeAlert") == nil) return YES;
    return DHPrefBool(@"DouyinHelperBlockUpgradeAlert");
}
// v1.63: two-finger long press on the feed opens settings (DYYY port), default on.''')
rep('''        return DHSettingsSwitchCell(tableView, @"屏蔽聊天已读", @"启用后对方收不到已读回执；本地红点、tab 总数照常清除", @"envelope.badge", DHBlockChatReadReceiptEnabled(), 274);''','''        if (indexPath.row == 2) return DHSettingsSwitchCell(tableView, @"屏蔽版本更新弹窗", @"不再弹出“当前应用版本过低…立即升级”", @"arrow.up.circle", DHBlockUpgradeAlertEnabled(), 282);
        return DHSettingsSwitchCell(tableView, @"屏蔽聊天已读", @"启用后对方收不到已读回执；本地红点、tab 总数照常清除", @"envelope.badge", DHBlockChatReadReceiptEnabled(), 274);''')
rep('''        case 281: key = @"DouyinHelperTwoFingerSettings"; break;
''','''        case 281: key = @"DouyinHelperTwoFingerSettings"; break;
        case 282: key = @"DouyinHelperBlockUpgradeAlert"; break;
''')
a=s.index('// ---------- v1.63: two-finger long press opens settings (DYYY port) ----------')
s=s[:a]+r'''// ---------- v1.64: block the "版本更新" popup ----------
// Douyin shows it as a view on a window, a separate window, or a
// presented controller. Each entry point checks the new view tree for
// the popup's own words (cheap: only views added to a window / shown
// windows / presented controllers are walked, max depth 8).
static NSInteger dhUpgradeBlockedCount = 0;
static BOOL DHTreeHasUpgradeText(UIView *v, NSInteger depth) {
    if (!v || depth > 8) return NO;
    if ([v isKindOfClass:[UILabel class]]) {
        NSString *t = ((UILabel *)v).text;
        if (!t.length) t = ((UILabel *)v).attributedText.string;
        if ([t containsString:@"版本过低"] || [t containsString:@"非官方渠道下载"]) return YES;
    } else if ([v isKindOfClass:[UITextView class]]) {
        NSString *t = ((UITextView *)v).text;
        if ([t containsString:@"版本过低"] || [t containsString:@"非官方渠道下载"]) return YES;
    }
    for (UIView *sub in v.subviews) if (DHTreeHasUpgradeText(sub, depth + 1)) return YES;
    return NO;
}
static void DHUpgradeCheckView(UIView *view) {
    if (!DHBlockUpgradeAlertEnabled() || !view) return;
    __weak UIView *wv = view;
    // the labels get their text right after the view is added
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *v = wv;
        if (!v || !v.superview) return;
        if (!DHTreeHasUpgradeText(v, 0)) return;
        v.hidden = YES;
        [v removeFromSuperview];
        dhUpgradeBlockedCount++;
        DHNoteLastAction(@"屏蔽版本更新弹窗");
    });
}

%hook UIWindow
- (void)addSubview:(UIView *)view {
    %orig;
    if (DHBlockUpgradeAlertEnabled()) DHUpgradeCheckView(view);
}
- (void)makeKeyAndVisible {
    %orig;
    if (!DHBlockUpgradeAlertEnabled()) return;
    __weak UIWindow *ww = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *w = ww;
        if (!w || w.hidden) return;
        UIView *root = w.rootViewController.view ?: w;
        if (w.windowLevel > UIWindowLevelNormal && DHTreeHasUpgradeText(root, 0)) {
            w.hidden = YES;
            dhUpgradeBlockedCount++;
            DHNoteLastAction(@"屏蔽版本更新弹窗（窗口）");
            for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
                if (![scene isKindOfClass:[UIWindowScene class]]) continue;
                for (UIWindow *other in ((UIWindowScene *)scene).windows) {
                    if (other != w && !other.hidden && other.windowLevel == UIWindowLevelNormal) { [other makeKeyWindow]; return; }
                }
            }
        }
    });
}
%end

%hook UIViewController
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    if (DHBlockUpgradeAlertEnabled() && vc && ![vc isKindOfClass:[UIAlertController class]] && ![NSStringFromClass([vc class]) hasPrefix:@"DH"]) {
        NSString *cn = NSStringFromClass([vc class]);
        BOOL suspect = [cn rangeOfString:@"Upgrade" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Update" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Alert" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Popup" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Dialog" options:NSCaseInsensitiveSearch].location != NSNotFound;
        if (suspect && vc.isViewLoaded == NO) [vc loadViewIfNeeded];
        if (suspect && DHTreeHasUpgradeText(vc.view, 0)) {
            dhUpgradeBlockedCount++;
            DHNoteLastAction([@"屏蔽版本更新弹窗 " stringByAppendingString:cn]);
            return;
        }
        if (!suspect) {
            %orig;
            // other popups fill their labels after presenting: check once
            __weak UIViewController *wvc = vc;
            dispatch_async(dispatch_get_main_queue(), ^{
                UIViewController *p = wvc;
                if (p && p.presentingViewController && p.isViewLoaded && DHTreeHasUpgradeText(p.view, 0)) {
                    dhUpgradeBlockedCount++;
                    DHNoteLastAction(@"屏蔽版本更新弹窗（已呈现）");
                    [p dismissViewControllerAnimated:NO completion:nil];
                }
            });
            return;
        }
    }
    %orig;
}
%end

'''+s[a:]

# ===== D/E. layout: merge 信息显示与复制 into 播放与视频; popup switch in 隐私 =====
rep('''        case 0: return @[
            @{@"t": @"进度条", @"f": @"时长显示在进度条旁，播放页立即生效。", @"i": DHRows(7, @[@0, @1, @6])},
            @{@"t": @"播放", @"f": @"视频全屏默认关闭，关掉立即还原。长按倍速只在左右边缘窄条里触发，填 0 关闭。", @"i": @[@[@10, @6], @[@10, @4], @[@7, @2]]},
            @{@"t": @"底部条", @"f": @"打开 = 去掉灰底变全透明，关闭 = 恢复原色。", @"i": DHRows(11, @[@3, @4])},
        ];
        case 1: return @[
            @{@"t": @"发布信息", @"f": @"显示在视频左下角，播放页立即生效。", @"i": DHRows(7, @[@7, @8, @9, @10])},
            @{@"t": @"长按复制", @"f": @"", @"i": DHRows(7, @[@3, @4, @5])},
        ];''','''        case 0: return @[
            @{@"t": @"进度条", @"f": @"时长显示在进度条旁，播放页立即生效。", @"i": DHRows(7, @[@0, @1, @6])},
            @{@"t": @"发布信息", @"f": @"显示在视频左下角，播放页立即生效。", @"i": DHRows(7, @[@7, @8, @9, @10])},
            @{@"t": @"播放", @"f": @"视频全屏默认关闭，关掉立即还原。长按倍速只在左右边缘窄条里触发，填 0 关闭。", @"i": @[@[@10, @6], @[@10, @4], @[@7, @2]]},
            @{@"t": @"长按复制", @"f": @"", @"i": DHRows(7, @[@3, @4, @5])},
            @{@"t": @"底部条", @"f": @"打开 = 去掉灰底变全透明，关闭 = 恢复原色。", @"i": DHRows(11, @[@3, @4])},
        ];''')
rep('''            @{@"t": @"", @"f": @"屏蔽主页访客：进入别人主页时不上传访客记录；屏蔽聊天已读：只拦已读回执的发送，本地红点、tab 总数照常清除。", @"i": DHRowRange(12, 2)},''','''            @{@"t": @"隐私", @"f": @"屏蔽主页访客：进入别人主页时不上传访客记录；屏蔽聊天已读：只拦已读回执的发送，本地红点、tab 总数照常清除。", @"i": DHRowRange(12, 2)},
            @{@"t": @"弹窗", @"f": @"只是不显示弹窗；低版本被服务器拦下的登录、发布等操作仍会失败。", @"i": @[@[@12, @2]]},''')
rep('''        @{@"t": @"播放", @"r": @[@[@"播放与视频", @"play.rectangle", @0], @[@"信息显示与复制", @"text.alignleft", @1], @[@"四区手势", @"hand.tap", @2]]},''','''        @{@"t": @"播放", @"r": @[@[@"播放与视频", @"play.rectangle", @0], @[@"四区手势", @"hand.tap", @2]]},''')
rep('''        @{@"t": @"其他", @"r": @[@[@"隐私", @"eye.slash", @8],''','''        @{@"t": @"其他", @"r": @[@[@"隐私与弹窗", @"eye.slash", @8],''')
rep('''        case 0: return @"进度条 · 全屏 · 倍速 · 底部条";
        case 1: return @"发布时间 · 地区 · 长按复制";''','''        case 0: return @"进度条 · 发布信息 · 全屏 · 倍速 · 复制";''')
rep('''            NSInteger n = (DHBlockProfileVisitEnabled() ? 1 : 0) + (DHBlockChatReadReceiptEnabled() ? 1 : 0);
            return n ? [NSString stringWithFormat:@"已开启 %ld 项", (long)n] : @"访客 · 已读";''','''            NSInteger n = (DHBlockProfileVisitEnabled() ? 1 : 0) + (DHBlockChatReadReceiptEnabled() ? 1 : 0) + (DHBlockUpgradeAlertEnabled() ? 1 : 0);
            return n ? [NSString stringWithFormat:@"已开启 %ld 项", (long)n] : @"访客 · 已读 · 更新弹窗";''')

# ===== F. font-size slider: real content controller, centred, no reload while dragging =====
a=s.index('- (void)dhPublishFontSliderChanged:(UISlider *)slider {')
b=s.index('- (void)dhPickPublishFormat {')
s=s[:a]+'''- (void)dhPublishFontSliderChanged:(UISlider *)slider {
    // v1.64: snap to whole points and only act when the value really
    // changes. v1.28–v1.63 reloaded the settings table under the alert
    // on every pixel of travel, which made the alert flicker.
    CGFloat v = roundf(slider.value);
    if (fabs(slider.value - v) > 0.001) slider.value = (float)v;
    if (fabs(DHPublishFontSize() - v) < 0.01 && [DHPrefObject(@"DouyinHelperPublishTimeFontSize") respondsToSelector:@selector(doubleValue)]) return;
    UILabel *label = objc_getAssociatedObject(slider, &kDHPublishFontLabelKey);
    if (label) label.text = [NSString stringWithFormat:@"%.0f pt", v];
    [DHDefaults() setObject:@(v) forKey:@"DouyinHelperPublishTimeFontSize"];
    DHPrefCacheReset();
    DHRefreshPublishInfo();
}

- (void)dhPickPublishFontSize {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"发布时间字号" message:nil preferredStyle:UIAlertControllerStyleAlert];
    // v1.64: a real content controller with Auto Layout, so the value
    // and the slider are centred in the alert (v1.28 passed a fixed
    // 250pt UIView, which sat off-centre).
    UIViewController *content = [[UIViewController alloc] init];
    content.preferredContentSize = CGSizeMake(270, 72);
    UILabel *valueLabel = [[UILabel alloc] init];
    valueLabel.textAlignment = NSTextAlignmentCenter;
    valueLabel.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightSemibold];
    valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UISlider *slider = [[UISlider alloc] init];
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    slider.minimumValue = 10;
    slider.maximumValue = 20;
    slider.value = (float)roundf(DHPublishFontSize());
    slider.continuous = YES;
    valueLabel.text = [NSString stringWithFormat:@"%.0f pt", slider.value];
    objc_setAssociatedObject(slider, &kDHPublishFontLabelKey, valueLabel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [slider addTarget:self action:@selector(dhPublishFontSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [content.view addSubview:valueLabel];
    [content.view addSubview:slider];
    [NSLayoutConstraint activateConstraints:@[
        [valueLabel.topAnchor constraintEqualToAnchor:content.view.topAnchor constant:4],
        [valueLabel.centerXAnchor constraintEqualToAnchor:content.view.centerXAnchor],
        [slider.topAnchor constraintEqualToAnchor:valueLabel.bottomAnchor constant:8],
        [slider.leadingAnchor constraintEqualToAnchor:content.view.leadingAnchor constant:20],
        [slider.trailingAnchor constraintEqualToAnchor:content.view.trailingAnchor constant:-20],
        [slider.centerXAnchor constraintEqualToAnchor:content.view.centerXAnchor],
    ]];
    [alert setValue:content forKey:@"contentViewController"];
    __weak typeof(self) weakSelf = self;
    UIAlertAction *reset = [UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [DHDefaults() removeObjectForKey:@"DouyinHelperPublishTimeFontSize"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        DHRefreshPublishInfo();
        [weakSelf.tableView reloadData];
    }];
    UIAlertAction *done = [UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [DHDefaults() synchronize];
        [weakSelf.tableView reloadData];   // the "xx pt" value, once
    }];
    [alert addAction:reset];
    [alert addAction:done];
    [self presentViewController:alert animated:YES completion:nil];
}

'''+s[b:]

# ===== G. publish info: DYYY hook point + cheap re-apply =====
rep('''static void DHPublishInfoApplyToElement(id element) {
    if (!element) return;
    UILabel *label = DHValueForKeySafe(element, @"timestampLabel");
    if (![label isKindOfClass:[UILabel class]]) return;''','''static const char kDHPublishSigKey = 0;
static void DHPublishInfoApplyToElement(id element) {
    if (!element) return;
    UILabel *label = DHValueForKeySafe(element, @"timestampLabel");
    if (![label isKindOfClass:[UILabel class]]) return;
    // v1.64: skip the whole pass when nothing changed since the last
    // apply (same video, same settings, our text still on the label).
    id sigModel = DHValueForKeySafe(element, @"model");
    NSString *sig = [NSString stringWithFormat:@"%p|%d%d|%@|%.0f", sigModel, DHShowPublishTimeEnabled(), DHShowPublishRegionEnabled(), DHPublishFormat(), DHPublishFontSize()];
    NSArray *last = objc_getAssociatedObject(element, &kDHPublishSigKey);
    if (last.count == 2 && [last[0] isEqualToString:sig] && [label.text isEqualToString:last[1]]) return;''')
rep('''        if (![label.text isEqualToString:line]) {
            label.text = line;
            dhPublishInfoAppliedCount++;''','''        objc_setAssociatedObject(element, &kDHPublishSigKey, @[sig, line], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (![label.text isEqualToString:line]) {
            label.text = line;
            dhPublishInfoAppliedCount++;''')
rep('''    } else {
        NSString *base = objc_getAssociatedObject(element, &kDHPublishBaseTextKey);''','''    } else {
        objc_setAssociatedObject(element, &kDHPublishSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSString *base = objc_getAssociatedObject(element, &kDHPublishBaseTextKey);''')
rep('''- (void)layoutElementView {
    %orig;
    DHPublishInfoApplyToElement(self);
}
%end''','''- (void)layoutElementView {
    %orig;
    DHPublishInfoApplyToElement(self);
}
// v1.64 (DYYY DYYY.xm AWEPlayInteractionTimestampElement -timestampLabel):
// apply in the label getter too, so the text is ours before Douyin
// draws it (no native-text flash). Re-entry guard: the apply itself
// reads timestampLabel.
- (id)timestampLabel {
    id label = %orig;
    static BOOL inApply = NO;
    if (!inApply && (DHShowPublishTimeEnabled() || DHShowPublishRegionEnabled())) {
        inApply = YES;
        DHPublishInfoApplyToElement(self);
        inApply = NO;
    }
    return label;
}
%end''')

s=s.replace('#define DH_PLUGIN_VERSION @"1.63"','#define DH_PLUGIN_VERSION @"1.64"')
open(P+'Tweak.xm','w').write(s); print('ok')