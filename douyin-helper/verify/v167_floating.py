P='/workspace/work/nao-ios/douyin-helper/Tweak.xm'
s=open(P).read()
def rep(old,new,cnt=1):
    global s; n=s.count(old); assert n==cnt,(n,old[:100]); s=s.replace(old,new)

# floating flag
rep('''static const char kDHGlassNavKey = 0;''','''static const char kDHGlassNavKey = 0;
// v1.67: the two-finger panel is a centred floating card (XUU style),
// not a bottom sheet. Its nav controller carries this flag.
static const char kDHFloatingNavKey = 0;
static BOOL DHSettingsIsFloating(UIViewController *vc) {
    UINavigationController *nav = [vc isKindOfClass:[UINavigationController class]] ? (UINavigationController *)vc : vc.navigationController;
    return nav && [objc_getAssociatedObject(nav, &kDHFloatingNavKey) boolValue];
}''')

# glass nav: no own bg when floating, hide bar on root
rep('''- (void)dhInstallBackground {
    [self.dhBackground removeFromSuperview];''','''- (void)dhInstallBackground {
    [self.dhBackground removeFromSuperview];
    self.dhBackground = nil;
    if (DHSettingsIsFloating(self)) return;   // the floating card draws the glass''')
rep('''- (void)navigationController:(UINavigationController *)nc willShowViewController:(UIViewController *)vc animated:(BOOL)animated {
    DHGlassStyleVC(vc);
}''','''- (void)navigationController:(UINavigationController *)nc willShowViewController:(UIViewController *)vc animated:(BOOL)animated {
    DHGlassStyleVC(vc);
    if (DHSettingsIsFloating(self)) [nc setNavigationBarHidden:(vc == nc.viewControllers.firstObject) animated:animated];
}''')

# search index + open-row helper, before main VC implementation
rep('''@implementation DHSettingsMainViewController''','''// v1.67: search index over every engine row reachable from the
// category pages: title, the row's address, its category, and whether
// it is a switch that is on (for the header's "N 项设置 · M 项已开启").
static NSArray<NSDictionary *> *DHSettingsSearchIndex(void) {
    static DHSettingsViewController *eng = nil;
    if (!eng) eng = [[DHSettingsViewController alloc] init];
    UITableView *tv = eng.tableView;
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *g in DHSettingsMainLayout()) {
        for (NSArray *r in g[@"r"]) {
            NSInteger page = [r[2] integerValue];
            if (page < 0) continue;
            for (NSDictionary *grp in DHSettingsPage(page)) {
                for (NSArray *pair in grp[@"i"]) {
                    NSString *key = [NSString stringWithFormat:@"%@-%@", pair[0], pair[1]];
                    if ([seen containsObject:key]) continue;
                    [seen addObject:key];
                    UITableViewCell *cell = nil;
                    @try { cell = [eng tableView:tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:[pair[1] integerValue] inSection:[pair[0] integerValue]]]; } @catch (NSException *e) { cell = nil; }
                    NSString *title = cell.textLabel.text;
                    if (!title.length) continue;
                    BOOL on = [cell.accessoryView isKindOfClass:[UISwitch class]] && ((UISwitch *)cell.accessoryView).isOn;
                    [out addObject:@{@"t": title, @"d": cell.detailTextLabel.text ?: @"", @"p": pair, @"c": r[0], @"page": @(page), @"on": @(on)}];
                }
            }
        }
    }
    return out;
}

@interface DHSettingsMainViewController (DHFloating) <UITextFieldDelegate>
@end

@implementation DHSettingsMainViewController''')

# viewDidLoad: floating header/footer
rep('''- (void)viewDidLoad {
    [super viewDidLoad];
    DHApplyAppearanceTheme();
    DHSettingsThemeAttach(self);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];   // subtitles reflect changes made in sub-pages
}''','''- (void)viewDidLoad {
    [super viewDidLoad];
    DHApplyAppearanceTheme();
    DHSettingsThemeAttach(self);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
    if (DHSettingsIsFloating(self)) [self dhBuildFloatingChrome];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (DHSettingsIsFloating(self)) [self dhBuildFloatingChrome];   // counts + theme colour
    [self.tableView reloadData];   // subtitles reflect changes made in sub-pages
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *h = self.tableView.tableHeaderView;
    if (h && fabs(CGRectGetWidth(h.frame) - CGRectGetWidth(self.tableView.bounds)) > 0.5) {
        CGRect f = h.frame; f.size.width = CGRectGetWidth(self.tableView.bounds); h.frame = f;
        self.tableView.tableHeaderView = h;
        UIView *ft = self.tableView.tableFooterView;
        if (ft) { CGRect ff = ft.frame; ff.size.width = f.size.width; ft.frame = ff; self.tableView.tableFooterView = ft; }
    }
}
// v1.67 (item 1): XUU-style chrome inside the floating card - a header
// card (badge, name, version, setting counts, close button), a search
// capsule, and a bottom row of quick entries.
- (void)dhBuildFloatingChrome {
    CGFloat W = MAX(CGRectGetWidth(self.tableView.bounds), 300);
    UIColor *accent = DHIconTintColor();
    NSArray *index = DHSettingsSearchIndex();
    NSInteger onCount = 0;
    for (NSDictionary *d in index) if ([d[@"on"] boolValue]) onCount++;

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 204)];
    UIView *card = DHPanelCardBackgroundView();
    card.tag = 0;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:card];

    UIView *badge = [[UIView alloc] init];
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    badge.layer.cornerRadius = 32;
    badge.clipsToBounds = YES;
    CAGradientLayer *bg = [CAGradientLayer layer];
    bg.frame = CGRectMake(0, 0, 64, 64);
    bg.colors = @[(__bridge id)accent.CGColor, (__bridge id)[accent colorWithAlphaComponent:0.55].CGColor];
    bg.startPoint = CGPointMake(0, 0); bg.endPoint = CGPointMake(1, 1);
    [badge.layer addSublayer:bg];
    UILabel *mono = [[UILabel alloc] init];
    mono.translatesAutoresizingMaskIntoConstraints = NO;
    mono.text = @"DH";
    mono.font = [UIFont systemFontOfSize:24 weight:UIFontWeightHeavy];
    mono.textColor = [UIColor whiteColor];
    [badge addSubview:mono];

    UILabel *name = [[UILabel alloc] init];
    name.text = @"DouyinHelper";
    name.font = [UIFont systemFontOfSize:21 weight:UIFontWeightHeavy];
    name.textColor = [UIColor whiteColor];
    UILabel *ver = [[UILabel alloc] init];
    ver.text = [NSString stringWithFormat:@"抖音助手 · v%@", DH_PLUGIN_VERSION];
    ver.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    ver.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    UILabel *stat = [[UILabel alloc] init];
    NSMutableAttributedString *st = [[NSMutableAttributedString alloc] initWithString:@"● " attributes:@{NSForegroundColorAttributeName: [UIColor systemGreenColor], NSFontAttributeName: [UIFont systemFontOfSize:11]}];
    [st appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%lu 项设置 · %ld 项已开启", (unsigned long)index.count, (long)onCount] attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.75], NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightMedium]}]];
    stat.attributedText = st;
    UIView *pill = [[UIView alloc] init];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    pill.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    pill.layer.cornerRadius = 13;
    stat.translatesAutoresizingMaskIntoConstraints = NO;
    [pill addSubview:stat];
    UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[name, ver]];
    texts.axis = UILayoutConstraintAxisVertical;
    texts.spacing = 3;
    texts.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    close.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
    close.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    close.layer.cornerRadius = 18;
    [close addTarget:self action:@selector(dhDone) forControlEvents:UIControlEventTouchUpInside];

    for (UIView *v in @[badge, texts, pill, close]) [card addSubview:v];

    UISearchTextField *search = [[UISearchTextField alloc] init];
    search.translatesAutoresizingMaskIntoConstraints = NO;
    search.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"搜索设置" attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.5]}];
    search.textColor = [UIColor whiteColor];
    search.tintColor = accent;
    search.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    search.borderStyle = UITextBorderStyleNone;
    search.layer.cornerRadius = 23;
    search.layer.borderWidth = 0.5;
    search.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
    search.clipsToBounds = YES;
    search.returnKeyType = UIReturnKeySearch;
    search.leftView.tintColor = [UIColor colorWithWhite:1 alpha:0.6];
    search.delegate = self;
    [header addSubview:search];

    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:header.topAnchor constant:14],
        [card.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [card.heightAnchor constraintEqualToConstant:118],
        [badge.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [badge.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [badge.widthAnchor constraintEqualToConstant:64],
        [badge.heightAnchor constraintEqualToConstant:64],
        [mono.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [mono.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
        [texts.leadingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:14],
        [texts.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [texts.trailingAnchor constraintLessThanOrEqualToAnchor:close.leadingAnchor constant:-8],
        [pill.leadingAnchor constraintEqualToAnchor:texts.leadingAnchor],
        [pill.topAnchor constraintEqualToAnchor:texts.bottomAnchor constant:8],
        [pill.heightAnchor constraintEqualToConstant:26],
        [pill.trailingAnchor constraintLessThanOrEqualToAnchor:card.trailingAnchor constant:-14],
        [stat.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:10],
        [stat.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-10],
        [stat.centerYAnchor constraintEqualToAnchor:pill.centerYAnchor],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [close.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [close.widthAnchor constraintEqualToConstant:36],
        [close.heightAnchor constraintEqualToConstant:36],
        [search.topAnchor constraintEqualToAnchor:card.bottomAnchor constant:14],
        [search.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [search.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [search.heightAnchor constraintEqualToConstant:46],
    ]];
    self.tableView.tableHeaderView = header;

    // bottom quick entries
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 96)];
    UIView *fcard = DHPanelCardBackgroundView();
    fcard.tag = 0;
    fcard.translatesAutoresizingMaskIntoConstraints = NO;
    [footer addSubview:fcard];
    NSArray *entries = @[@[@"关于插件", @"info.circle", @-3], @[@"诊断报告", @"stethoscope", @-10], @[@"外观设置", @"paintpalette", @9]];
    NSMutableArray *btns = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)entries.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = 9100 + i;
        b.tintColor = accent;
        UIImage *img = [UIImage systemImageNamed:entries[i][1] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium]];
        UIImageView *iv = [[UIImageView alloc] initWithImage:img];
        iv.tintColor = accent;
        UILabel *l = [[UILabel alloc] init];
        l.text = entries[i][0];
        l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        l.textColor = [UIColor colorWithWhite:1 alpha:0.7];
        UIStackView *sv = [[UIStackView alloc] initWithArrangedSubviews:@[iv, l]];
        sv.axis = UILayoutConstraintAxisVertical;
        sv.alignment = UIStackViewAlignmentCenter;
        sv.spacing = 5;
        sv.userInteractionEnabled = NO;
        sv.translatesAutoresizingMaskIntoConstraints = NO;
        [b addSubview:sv];
        [NSLayoutConstraint activateConstraints:@[[sv.centerXAnchor constraintEqualToAnchor:b.centerXAnchor], [sv.centerYAnchor constraintEqualToAnchor:b.centerYAnchor]]];
        [b addTarget:self action:@selector(dhQuickEntry:) forControlEvents:UIControlEventTouchUpInside];
        [btns addObject:b];
    }
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:btns];
    row.distribution = UIStackViewDistributionFillEqually;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [fcard addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [fcard.topAnchor constraintEqualToAnchor:footer.topAnchor constant:10],
        [fcard.leadingAnchor constraintEqualToAnchor:footer.leadingAnchor constant:16],
        [fcard.trailingAnchor constraintEqualToAnchor:footer.trailingAnchor constant:-16],
        [fcard.heightAnchor constraintEqualToConstant:70],
        [row.topAnchor constraintEqualToAnchor:fcard.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:fcard.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:fcard.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:fcard.trailingAnchor],
    ]];
    self.tableView.tableFooterView = footer;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}
- (void)dhQuickEntry:(UIButton *)b {
    NSInteger i = b.tag - 9100;
    if (i == 0) [self dhOpenRow:@[@"关于插件", @"info.circle", @-3]];
    else if (i == 1) DHShowDiagnosis();
    else [self dhOpenRow:@[@"外观与呼出", @"paintpalette", @9]];
}
- (BOOL)textFieldShouldReturn:(UITextField *)tf {
    [tf resignFirstResponder];
    NSString *q = [tf.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!q.length) return YES;
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSDictionary *d in DHSettingsSearchIndex()) {
        if ([d[@"t"] localizedCaseInsensitiveContainsString:q] || [d[@"d"] localizedCaseInsensitiveContainsString:q] || [d[@"c"] localizedCaseInsensitiveContainsString:q]) [pairs addObject:d[@"p"]];
    }
    DHSettingsListViewController *list = [[DHSettingsListViewController alloc] init];
    list.pageTitle = [NSString stringWithFormat:@"搜索 “%@”", q];
    list.groups = @[@{@"t": pairs.count ? [NSString stringWithFormat:@"%lu 个结果", (unsigned long)pairs.count] : @"", @"f": pairs.count ? @"" : @"没有找到相关设置，换个词试试。", @"i": pairs}];
    [self.navigationController pushViewController:list animated:YES];
    return YES;
}''')

# card rows: XUU-like (plain accent icon, title, count, chevron), no group headers in floating mode
rep('''- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [self dhCards] ? 70 : UITableViewAutomaticDimension;
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (![self dhCards]) return UITableViewAutomaticDimension;
    NSString *t = [self dhFlat][section][@"t"];
    return t.length ? 40 : 10;
}''','''- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [self dhCards] ? 62 : UITableViewAutomaticDimension;
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (![self dhCards]) return UITableViewAutomaticDimension;
    return section == 0 ? 4 : 10;
}''')
rep('''- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if ([self dhCards]) { NSString *t = [self dhFlat][section][@"t"]; return t.length ? t : nil; }''','''- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if ([self dhCards]) return nil;''')
rep('''- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    NSInteger last = [self numberOfSectionsInTableView:tableView] - 1;''','''- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (DHSettingsIsFloating(self)) return nil;   // version lives in the header card
    NSInteger last = [self numberOfSectionsInTableView:tableView] - 1;''')
rep('''- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    if (![self dhCards]) return UITableViewAutomaticDimension;
    return section == [self numberOfSectionsInTableView:tableView] - 1 ? UITableViewAutomaticDimension : 0.01;
}''','''- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    if (![self dhCards]) return UITableViewAutomaticDimension;
    return 0.01;
}''')
rep('''        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
            UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
            chev.tintColor = [UIColor colorWithWhite:1 alpha:0.45];
            cell.accessoryView = chev;
        }
        cell.backgroundView = DHPanelCardBackgroundView();   // rebuilt so a theme switch takes effect
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.text = row[0];
        cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.detailTextLabel.text = DHSettingsMainSubtitle([row[2] integerValue]);
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.6];
        cell.imageView.image = DHIconTile(row[1], DHIconTintColor());
        return cell;''','''        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
            UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]]];
            chev.tintColor = [UIColor colorWithWhite:1 alpha:0.45];
            cell.accessoryView = chev;
        }
        cell.backgroundView = DHPanelCardBackgroundView();   // rebuilt so a theme switch takes effect
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.text = row[0];
        cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
        cell.textLabel.textColor = [UIColor whiteColor];
        NSInteger page = [row[2] integerValue];
        NSInteger n = 0;
        if (page >= 0) for (NSDictionary *g in DHSettingsPage(page)) n += (NSInteger)[g[@"i"] count];
        cell.detailTextLabel.text = n > 0 ? [NSString stringWithFormat:@"%ld", (long)n] : @"";
        cell.detailTextLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        cell.detailTextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.45];
        cell.imageView.image = [UIImage systemImageNamed:row[1] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium]];
        cell.imageView.tintColor = DHIconTintColor();
        return cell;''')
# didSelect -> dhOpenRow
rep('''    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *row = [self dhRow:indexPath];
    NSInteger page = [row[2] integerValue];
    UIViewController *sub = nil;''','''    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self dhOpenRow:[self dhRow:indexPath]];
}
- (void)dhOpenRow:(NSArray *)row {
    NSInteger page = [row[2] integerValue];
    UIViewController *sub = nil;''')

# floating controller + presenter
rep('''static void DHPresentSettingsSheet(void) {
    UIViewController *top = DHTopViewController();
    if (!top) return;
    DHSettingsMainViewController *vc = [[DHSettingsMainViewController alloc] init];
    DHGlassNavController *nav = [[DHGlassNavController alloc] init];
    objc_setAssociatedObject(nav, &kDHGlassNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    nav.viewControllers = @[vc];
    BOOL pad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    nav.modalPresentationStyle = pad ? UIModalPresentationFullScreen : UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        if (sheet) {
            sheet.prefersGrabberVisible = YES;
            sheet.preferredCornerRadius = 16;
            sheet.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        }
    }
    dhTwoFingerOpenCount++;
    DHNoteLastAction(@"双指长按呼出设置");
    [top presentViewController:nav animated:YES completion:nil];
}''','''// v1.67 (item 1): centred floating card over the video (XUU style).
// The card itself is the glass (毛玻璃 or 液态玻璃); the settings
// navigation lives inside it, so pages push and pop within the card.
// Tap outside or the ✕ closes it. Open: grows from 88% with a soft
// spring; close: shrinks and fades - the liquid-glass pop.
@interface DHFloatingPanelController : UIViewController <UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning>
@property (nonatomic, strong) UIView *dhDim;
@property (nonatomic, strong) UIView *dhCard;
@property (nonatomic, strong) UIView *dhCardBG;
@property (nonatomic, strong) DHGlassNavController *dhNav;
@property (nonatomic, assign) BOOL dhPresenting;
@property (nonatomic, strong) id dhThemeToken;
@end
@implementation DHFloatingPanelController
- (instancetype)init {
    self = [super init];
    if (self) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.transitioningDelegate = self;
        if (@available(iOS 13.0, *)) self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.dhDim = [[UIView alloc] initWithFrame:self.view.bounds];
    self.dhDim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dhDim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
    [self.dhDim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dhClose)]];
    [self.view addSubview:self.dhDim];

    self.dhCard = [[UIView alloc] init];
    self.dhCard.layer.cornerRadius = 34;
    if (@available(iOS 13.0, *)) self.dhCard.layer.cornerCurve = kCACornerCurveContinuous;
    self.dhCard.clipsToBounds = YES;
    [self.view addSubview:self.dhCard];
    [self dhInstallCardBackground];

    DHSettingsMainViewController *root = [[DHSettingsMainViewController alloc] init];
    DHGlassNavController *nav = [[DHGlassNavController alloc] init];
    objc_setAssociatedObject(nav, &kDHGlassNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(nav, &kDHFloatingNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    nav.viewControllers = @[root];
    [nav setNavigationBarHidden:YES animated:NO];
    [self addChildViewController:nav];
    nav.view.frame = self.dhCard.bounds;
    nav.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.dhCard addSubview:nav.view];
    [nav didMoveToParentViewController:self];
    self.dhNav = nav;

    __weak DHFloatingPanelController *ws = self;
    self.dhThemeToken = [[NSNotificationCenter defaultCenter] addObserverForName:kDHSettingsThemeNote object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
        [ws dhInstallCardBackground];
    }];
}
- (void)dealloc {
    if (self.dhThemeToken) [[NSNotificationCenter defaultCenter] removeObserver:self.dhThemeToken];
}
- (void)dhInstallCardBackground {
    [self.dhCardBG removeFromSuperview];
    UIView *bg = DHPanelBackgroundView();
    bg.frame = self.dhCard.bounds;
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bg.userInteractionEnabled = NO;
    [self.dhCard insertSubview:bg atIndex:0];
    self.dhCardBG = bg;
    BOOL liquid = DHPanelStyle() == 1;
    self.dhCard.layer.borderWidth = liquid ? 0.8 : 0.5;
    self.dhCard.layer.borderColor = [UIColor colorWithWhite:1 alpha:liquid ? 0.32 : 0.12].CGColor;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    UIEdgeInsets sa = self.view.safeAreaInsets;
    CGFloat w = MIN(CGRectGetWidth(b) - 44, 400);
    CGFloat h = MIN(CGRectGetHeight(b) - sa.top - sa.bottom - 130, 700);
    self.dhCard.bounds = CGRectMake(0, 0, w, MAX(h, 360));
    self.dhCard.center = CGPointMake(CGRectGetMidX(b), sa.top + (CGRectGetHeight(b) - sa.top - sa.bottom) / 2);
}
- (void)dhClose { [self dismissViewControllerAnimated:YES completion:nil]; }
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)p presentingController:(UIViewController *)pc sourceController:(UIViewController *)s {
    self.dhPresenting = YES; return self;
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)d {
    self.dhPresenting = NO; return self;
}
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)ctx { return self.dhPresenting ? 0.5 : 0.28; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)ctx {
    UIView *container = [ctx containerView];
    if (self.dhPresenting) {
        self.view.frame = container.bounds;
        [container addSubview:self.view];
        [self.view layoutIfNeeded];
        self.dhDim.alpha = 0;
        self.dhCard.alpha = 0;
        self.dhCard.transform = CGAffineTransformMakeScale(0.88, 0.88);
        [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.4 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.dhDim.alpha = 1;
            self.dhCard.alpha = 1;
            self.dhCard.transform = CGAffineTransformIdentity;
        } completion:^(__unused BOOL f) { [ctx completeTransition:![ctx transitionWasCancelled]]; }];
    } else {
        [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            self.dhDim.alpha = 0;
            self.dhCard.alpha = 0;
            self.dhCard.transform = CGAffineTransformMakeScale(0.9, 0.9);
        } completion:^(__unused BOOL f) {
            [self.view removeFromSuperview];
            [ctx completeTransition:![ctx transitionWasCancelled]];
        }];
    }
}
@end

static void DHPresentSettingsSheet(void) {
    UIViewController *top = DHTopViewController();
    if (!top) return;
    DHFloatingPanelController *panel = [[DHFloatingPanelController alloc] init];
    dhTwoFingerOpenCount++;
    DHNoteLastAction(@"双指长按呼出设置");
    [top presentViewController:panel animated:YES completion:nil];
}''')
open(P,'w').write(s); print('ok')
