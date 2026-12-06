import re
P='/workspace/work/nao-ios/douyin-helper/'
s=open(P+'Tweak.xm').read()
def rep(old,new,cnt=1):
    global s
    n=s.count(old); assert n==cnt,(n,old[:90]); s=s.replace(old,new)
def between(a_text,b_text,new,keep_b=True):
    global s
    a=s.index(a_text); b=s.index(b_text,a)
    s=s[:a]+new+(s[b:] if keep_b else s[b+len(b_text):])

# ---------- interfaces ----------
rep('''// v1.17 (item 3): two-level settings. The 12-section engine stays in
// DHSettingsViewController; DHSettingsGroupViewController hosts a
// subset of its sections under one category title, and
// DHSettingsMainViewController is the category list.
@interface DHSettingsGroupViewController : DHSettingsViewController
@property (nonatomic, copy) NSArray<NSNumber *> *sections;
@property (nonatomic, copy) NSString *groupTitle;
@end
''','''// v1.63: the cell engine stays in DHSettingsViewController (every
// row keeps its tag, key and picker). DHSettingsListViewController
// shows any set of engine rows, regrouped under its own headers;
// DHSettingsMainViewController is the category list.
@interface DHSettingsListViewController : DHSettingsViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *groups;   // @{@"t": header, @"f": footer, @"i": @[@[@section, @row], ...]}
@property (nonatomic, copy) NSString *pageTitle;
@end
''')

# ---------- engine: dhDone handles the modal root ----------
rep('''- (void)dhDone {
    // v1.3: pushed from the Settings top row -> pop; modal fallback -> dismiss.
    if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {''','''- (void)dhDone {
    // v1.3: pushed from the Settings top row -> pop; modal (fallback or
    // the v1.63 two-finger gesture) -> dismiss.
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.firstObject != self) {
        [nav popViewControllerAnimated:YES];
    } else {''')

# engine sizing/header/footer methods: the list page supplies them now
between('- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 13; }','- (NSString *)zoneLabel:(NSInteger)row {','')

# engine: section 8 duplicated the media-save page and was shown nowhere
between('    } else if (indexPath.section == 8) {\n        // v1.15: watermark-free saves, all in this section.','    } else if (indexPath.section == 10) {','')
# engine: accent colour (no consumer since v1.17) removed
between('''        NSString *accentName = @"蓝色";''','''    } else if (indexPath.section == 7) {''','''        return DHSettingsNavCell(tableView, @"主题", @"", @"circle.lefthalf.filled");
''')
between('- (void)dhPickAccent {','- (void)dhPickSortMode {','')
rep('''        if (indexPath.row == 0) [self dhPickTheme];
        else if (indexPath.row == 2) [self dhPickGlobalScale];
        else [self dhPickAccent];''','''        if (indexPath.row == 0) [self dhPickTheme];
        else if (indexPath.row == 2) [self dhPickGlobalScale];''')
# engine: new row (10,7) two-finger settings gesture
rep('''        if (indexPath.row == 6) {
            return DHSettingsSwitchCell(tableView, @"视频全屏",''','''        if (indexPath.row == 7) {
            return DHSettingsSwitchCell(tableView, @"双指长按呼出设置", @"在首页两根手指同时长按，弹出本设置面板", @"hand.raised", DHTwoFingerSettingsEnabled(), 281);
        }
        if (indexPath.row == 6) {
            return DHSettingsSwitchCell(tableView, @"视频全屏",''')
rep('''        case 280: key = @"DouyinHelperCollectionBarTransparent"; break;
''','''        case 280: key = @"DouyinHelperCollectionBarTransparent"; break;
        case 281: key = @"DouyinHelperTwoFingerSettings"; break;
''')

# ---------- list page + main page ----------
a=s.index('// ---------- two-level settings (v1.17, item 3) ----------')
b=s.index('@implementation DHAboutViewController')
LIST=r'''// ---------- settings pages (v1.63) ----------
// A list page shows engine rows regrouped under its own headers. The
// index translation keeps every row's original switch tag, key and
// picker behaviour, so nothing a user set changes.
@implementation DHSettingsListViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.pageTitle ?: @"设置";
    self.navigationItem.rightBarButtonItem = nil;
}
- (NSIndexPath *)dhRealPath:(NSIndexPath *)ip {
    NSArray *pair = self.groups[ip.section][@"i"][ip.row];
    return [NSIndexPath indexPathForRow:[pair[1] integerValue] inSection:[pair[0] integerValue]];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)self.groups.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self.groups[section][@"i"] count];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSString *t = self.groups[section][@"t"];
    return t.length ? t : nil;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    NSString *f = self.groups[section][@"f"];
    return f.length ? f : nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [super tableView:tableView cellForRowAtIndexPath:[self dhRealPath:indexPath]];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [super tableView:tableView didSelectRowAtIndexPath:[self dhRealPath:indexPath]];
}
@end

static NSArray *DHRows(NSInteger section, NSArray<NSNumber *> *rows) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSNumber *r in rows) [out addObject:@[@(section), r]];
    return out;
}
static NSArray *DHRowRange(NSInteger section, NSInteger count) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSInteger r = 0; r < count; r++) [out addObject:@[@(section), @(r)]];
    return out;
}

// Pages, by id. Engine sections: 2 分享, 3 消息, 4 主页, 5 底栏, 6 外观,
// 7 视频增强, 9 四区手势, 10 工具, 11 界面精简, 12 隐私.
static NSArray<NSDictionary *> *DHSettingsPage(NSInteger page) {
    switch (page) {
        case 0: return @[
            @{@"t": @"进度条", @"f": @"时长显示在进度条旁，播放页立即生效。", @"i": DHRows(7, @[@0, @1, @6])},
            @{@"t": @"播放", @"f": @"视频全屏默认关闭，关掉立即还原。长按倍速只在左右边缘窄条里触发，填 0 关闭。", @"i": @[@[@10, @6], @[@10, @4], @[@7, @2]]},
            @{@"t": @"底部条", @"f": @"打开 = 去掉灰底变全透明，关闭 = 恢复原色。", @"i": DHRows(11, @[@3, @4])},
        ];
        case 1: return @[
            @{@"t": @"发布信息", @"f": @"显示在视频左下角，播放页立即生效。", @"i": DHRows(7, @[@7, @8, @9, @10])},
            @{@"t": @"长按复制", @"f": @"", @"i": DHRows(7, @[@3, @4, @5])},
        ];
        case 2: return @[
            @{@"t": @"双击 / 长按", @"f": @"在播放页双击 / 长按屏幕的四个区域，可分别指定操作；选“默认”时保持抖音原生行为。", @"i": DHRowRange(9, 8)},
            @{@"t": @"反馈", @"f": @"执行已配置的手势动作时震动一次；默认动作不震动。", @"i": @[@[@10, @0]]},
        ];
        case 3: return @[
            @{@"t": @"", @"f": @"多选联系人时，底部只留“分别发送”并拉宽到整行；分享面板功能行在子页里逐项开关。", @"i": DHRowRange(2, 2)},
        ];
        case 4: return @[
            @{@"t": @"顶部", @"f": @"首次打开首页时自动记录全部频道。", @"i": @[@[@11, @0]]},
            @{@"t": @"底栏", @"f": @"打开隐藏该项，关闭显示。隐藏后剩余按钮自动均分；“我”隐藏后设置入口也随之隐藏。", @"i": DHRowRange(5, 5)},
            @{@"t": @"侧栏", @"f": @"", @"i": @[@[@10, @1]]},
        ];
        case 5: return @[
            @{@"t": @"", @"f": @"首次打开对应菜单时自动记录全部项目，再逐项开关。", @"i": DHRows(11, @[@1, @2])},
        ];
        case 6: return @[
            @{@"t": @"列表顶部", @"f": @"隐藏保留占位、只看不见；移除连占位一起去掉。", @"i": DHRowRange(3, 3)},
        ];
        case 7: return @[
            @{@"t": @"自己的主页", @"f": @"只对自己的个人主页生效；改动后返回主页即生效。", @"i": DHRowRange(4, 18)},
            @{@"t": @"实验", @"f": @"", @"i": @[@[@10, @5]]},
        ];
        case 8: return @[
            @{@"t": @"", @"f": @"屏蔽主页访客：进入别人主页时不上传访客记录；屏蔽聊天已读：只拦已读回执的发送，本地红点、tab 总数照常清除。", @"i": DHRowRange(12, 2)},
        ];
        case 9: return @[
            @{@"t": @"外观", @"f": @"全局缩放作用于右侧栏与昵称文案。", @"i": DHRows(6, @[@0, @2])},
            @{@"t": @"呼出设置", @"f": @"在首页两根手指同时按住约半秒即可打开；只认两根手指，单指的长按、倍速和四区手势照常。", @"i": @[@[@10, @7]]},
        ];
        default: return @[
            @{@"t": @"", @"f": @"诊断报告记录各功能的运行情况，出问题时复制给开发者。", @"i": DHRows(10, @[@2, @3])},
        ];
    }
}

static NSString *DHGestureConfiguredText(void) {
    NSInteger n = 0;
    for (NSInteger z = 1; z <= 4; z++) {
        if (![DHGestureAction(z, NO) isEqualToString:@"default"]) n++;
        if (![DHGestureAction(z, YES) isEqualToString:@"default"]) n++;
    }
    return n == 0 ? @"未配置" : [NSString stringWithFormat:@"已配置 %ld/8", (long)n];
}

// Main page: categories in four groups. Rows: @[title, icon, page id]
// (page id >= 0 a list page, -1 comment settings, -2 media save, -3 about).
static NSArray<NSDictionary *> *DHSettingsMainLayout(void) {
    return @[
        @{@"t": @"播放", @"r": @[@[@"播放与视频", @"play.rectangle", @0], @[@"信息显示与复制", @"text.alignleft", @1], @[@"四区手势", @"hand.tap", @2]]},
        @{@"t": @"互动", @"r": @[@[@"评论", @"text.bubble", @-1], @[@"分享", @"square.and.arrow.up", @3], @[@"媒体保存", @"arrow.down.circle", @-2]]},
        @{@"t": @"界面精简", @"r": @[@[@"首页与底栏", @"rectangle.3.offgrid", @4], @[@"长按菜单", @"list.bullet.rectangle", @5], @[@"消息页", @"message", @6], @[@"个人主页", @"person.crop.circle", @7]]},
        @{@"t": @"其他", @"r": @[@[@"隐私", @"eye.slash", @8], @[@"外观与呼出", @"paintpalette", @9], @[@"诊断", @"stethoscope", @10], @[@"关于插件", @"info.circle", @-3]]},
    ];
}
static NSString *DHSettingsMainSubtitle(NSInteger page) {
    switch (page) {
        case -1: return DHCommentSettingsStatusText();
        case 0: return @"进度条 · 全屏 · 倍速 · 底部条";
        case 1: return @"发布时间 · 地区 · 长按复制";
        case 2: return DHGestureConfiguredText();
        case 3: return DHShareHideEnabled() ? @"隐藏建群并发送 · 已开启" : @"建群按钮 · 功能行";
        case -2: return @"作品 · 评论 · 聊天表情";
        case 4: {
            NSInteger h = DHChannelHiddenCount();
            return h > 0 ? [NSString stringWithFormat:@"已隐藏 %ld 个频道", (long)h] : @"顶部频道 · 底栏 · 侧栏";
        }
        case 5: return @"作品 · 评论长按菜单";
        case 6: return @"列表顶部精简";
        case 7: return @"顶栏 · 数据行 · 分页";
        case 8: {
            NSInteger n = (DHBlockProfileVisitEnabled() ? 1 : 0) + (DHBlockChatReadReceiptEnabled() ? 1 : 0);
            return n ? [NSString stringWithFormat:@"已开启 %ld 项", (long)n] : @"访客 · 已读";
        }
        case 9: {
            NSString *t = DHAppearanceTheme();
            return [t isEqualToString:@"light"] ? @"浅色" : ([t isEqualToString:@"dark"] ? @"深色" : @"跟随系统");
        }
        case 10: return @"诊断报告 · 悬浮按钮";
        default: return [@"v" stringByAppendingString:DH_PLUGIN_VERSION];
    }
}

@implementation DHSettingsMainViewController
- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"DouyinHelper";
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DHApplyAppearanceTheme();
    DHMatchWindowAppearanceForVC(self);
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];   // subtitles reflect changes made in sub-pages
}
- (void)dhDone {
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.firstObject != self) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}
- (NSArray *)dhRow:(NSIndexPath *)ip { return DHSettingsMainLayout()[ip.section][@"r"][ip.row]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)DHSettingsMainLayout().count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[DHSettingsMainLayout()[section][@"r"] count];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return DHSettingsMainLayout()[section][@"t"];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section != (NSInteger)DHSettingsMainLayout().count - 1) return nil;
    return [NSString stringWithFormat:@"DouyinHelper v%@ · 适用于抖音 41.4.0", DH_PLUGIN_VERSION];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray *row = [self dhRow:indexPath];
    return DHSettingsNavCell(tableView, row[0], DHSettingsMainSubtitle([row[2] integerValue]), row[1]);
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *row = [self dhRow:indexPath];
    NSInteger page = [row[2] integerValue];
    UIViewController *sub = nil;
    if (page == -1) sub = [[DHCommentSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    else if (page == -2) sub = [[DHMediaSaveSettingsViewController alloc] init];
    else if (page == -3) sub = [[DHAboutViewController alloc] init];
    else {
        DHSettingsListViewController *list = [[DHSettingsListViewController alloc] init];
        list.groups = DHSettingsPage(page);
        list.pageTitle = row[0];
        sub = list;
    }
    [self.navigationController pushViewController:sub animated:YES];
}
@end

'''
s=s[:a]+LIST+s[b:]
rep('''    return [NSString stringWithFormat:@"DouyinHelper v%@ · 评论排序、媒体保存、四区手势等功能都在设置页里；诊断在设置页“工具与外观”里点“诊断报告”查看。", DH_PLUGIN_VERSION];''',
    '''    return [NSString stringWithFormat:@"DouyinHelper v%@ · 在首页双指长按也能打开设置；诊断报告在设置页“诊断”里。", DH_PLUGIN_VERSION];''')

# ---------- switch default ----------
rep('''static BOOL DHShowDiagButtonEnabled(void) {''','''// v1.63: two-finger long press on the feed opens settings (DYYY port), default on.
static BOOL DHTwoFingerSettingsEnabled(void) {
    if (DHPrefObject(@"DouyinHelperTwoFingerSettings") == nil) return YES;
    return DHPrefBool(@"DouyinHelperTwoFingerSettings");
}
static BOOL DHShowDiagButtonEnabled(void) {''')

# ---------- Douyin settings entry row: copy the native row's look ----------
a=s.index('@interface DHSettingsRowCell : UITableViewCell')
b=s.index('static void DHOpenSettingsFrom(id settingsVC) {')
ROW=r'''@interface DHSettingsRowCell : UITableViewCell
@property (nonatomic, strong) UIView *dhContainer;
@property (nonatomic, strong) UILabel *dhTitleLabel;
@property (nonatomic, strong) UILabel *dhValueLabel;
@property (nonatomic, strong) UIImageView *dhIcon;
@property (nonatomic, strong) UIImageView *dhChevron;
@property (nonatomic, assign) CGRect dhIconFrame;      // copied from the native row, container coords
@property (nonatomic, assign) CGFloat dhTitleX;
@property (nonatomic, assign) CGRect dhChevronFrame;
@property (nonatomic, assign) BOOL dhAdopted;
@end

// v1.63: the row is now styled from the native row below it
// ("账号与安全"): card colour, title font/colour, icon size/position
// and chevron are read off that cell. Douyin's dark theme is not the
// UIKit trait, so the v1.4 BGCardSolid/labelColor read resolved light
// (black title on a navy card in dark mode). Before a native row has
// been seen the row picks dark/light from the table background.
static __weak UITableViewCell *dhNativeSettingsRow = nil;

@implementation DHSettingsRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        UIView *container = [[UIView alloc] init];
        [self.contentView addSubview:container];
        self.dhContainer = container;
        UIImage *img = [UIImage systemImageNamed:@"puzzlepiece.extension"] ?: [UIImage systemImageNamed:@"slider.horizontal.3"];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [container addSubview:icon];
        self.dhIcon = icon;
        UILabel *title = [[UILabel alloc] init];
        title.text = @"DouyinHelper";
        title.font = [UIFont systemFontOfSize:16];
        [container addSubview:title];
        self.dhTitleLabel = title;
        UILabel *value = [[UILabel alloc] init];
        value.font = [UIFont systemFontOfSize:14];
        value.textAlignment = NSTextAlignmentRight;
        [container addSubview:value];
        self.dhValueLabel = value;
        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        chevron.contentMode = UIViewContentModeScaleAspectFit;
        [container addSubview:chevron];
        self.dhChevron = chevron;
        [self dhApplyFallbackColours];
    }
    return self;
}

- (void)dhApplyFallbackColours {
    if (self.dhAdopted) return;
    BOOL dark = self.superview ? DHViewSitsOnDark(self) : DHWindowIsDark();
    self.dhContainer.backgroundColor = dark ? [UIColor colorWithWhite:0.15 alpha:1] : [UIColor whiteColor];
    UIColor *text = dark ? [UIColor colorWithWhite:1 alpha:0.9] : [UIColor colorWithWhite:0.08 alpha:1];
    self.dhTitleLabel.textColor = text;
    self.dhIcon.tintColor = text;
    UIColor *dim = dark ? [UIColor colorWithWhite:1 alpha:0.35] : [UIColor colorWithWhite:0 alpha:0.3];
    self.dhValueLabel.textColor = dim;
    self.dhChevron.tintColor = dim;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self dhApplyFallbackColours];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    if (w <= 0 || h <= 0) return;
    self.dhContainer.frame = CGRectMake(16, 0, w - 32, h);
    CGFloat cw = w - 32;
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:self.dhContainer.bounds
        byRoundingCorners:(UIRectCornerTopLeft | UIRectCornerTopRight)
        cornerRadii:CGSizeMake(10, 10)];
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = self.dhContainer.bounds;
    mask.path = path.CGPath;
    self.dhContainer.layer.mask = mask;
    CGRect icon = self.dhIconFrame;
    if (icon.size.width <= 0) icon = CGRectMake(16, (h - 22) / 2, 22, 22);
    else icon.origin.y = (h - icon.size.height) / 2;
    self.dhIcon.frame = icon;
    CGRect chev = self.dhChevronFrame;
    if (chev.size.width <= 0) chev = CGRectMake(cw - 16 - 8, (h - 14) / 2, 8, 14);
    else chev.origin.y = (h - chev.size.height) / 2;
    self.dhChevron.frame = chev;
    CGFloat tx = self.dhTitleX > 0 ? self.dhTitleX : CGRectGetMaxX(icon) + 14;
    CGFloat vw = 60;
    self.dhValueLabel.frame = CGRectMake(CGRectGetMinX(chev) - 8 - vw, 0, vw, h);
    self.dhTitleLabel.frame = CGRectMake(tx, 0, CGRectGetMinX(self.dhValueLabel.frame) - tx - 8, h);
}

@end

static UILabel *DHFirstTextLabel(UIView *v, NSInteger depth) {
    if (!v || depth > 4) return nil;
    if ([v isKindOfClass:[UILabel class]] && ((UILabel *)v).text.length && !v.hidden) return (UILabel *)v;
    for (UIView *sub in v.subviews) {
        UILabel *l = DHFirstTextLabel(sub, depth + 1);
        if (l) return l;
    }
    return nil;
}
static void DHCollectImageViews(UIView *v, NSInteger depth, NSMutableArray<UIImageView *> *out) {
    if (!v || depth > 4) return;
    if ([v isKindOfClass:[UIImageView class]] && !v.hidden && ((UIImageView *)v).image && v.bounds.size.width > 4) [out addObject:(UIImageView *)v];
    for (UIView *sub in v.subviews) DHCollectImageViews(sub, depth + 1, out);
}

static void DHSettingsRowAdoptNative(DHSettingsRowCell *cell, UITableViewCell *native) {
    if (!cell || !native) return;
    UIView *nc = DHValueForKeySafe(native, @"containerView");
    if (![nc isKindOfClass:[UIView class]]) {
        nc = nil;
        for (UIView *sub in native.contentView.subviews) if (!nc || sub.bounds.size.width > nc.bounds.size.width) nc = sub;
    }
    if (!nc || nc.bounds.size.width <= 0) return;
    UIColor *bg = DHOpaqueBgOf(nc);
    UILabel *title = DHFirstTextLabel(nc, 0);
    if (!bg || !title) return;
    cell.dhContainer.backgroundColor = bg;
    cell.dhTitleLabel.textColor = title.textColor;
    cell.dhTitleLabel.font = title.font;
    cell.dhIcon.tintColor = title.textColor;
    cell.dhTitleX = [title convertRect:title.bounds toView:nc].origin.x;
    NSMutableArray<UIImageView *> *imgs = [NSMutableArray array];
    DHCollectImageViews(nc, 0, imgs);
    CGFloat mid = nc.bounds.size.width / 2;
    for (UIImageView *iv in imgs) {
        CGRect f = [iv convertRect:iv.bounds toView:nc];
        if (CGRectGetMidX(f) < mid) {
            cell.dhIconFrame = f;
        } else {
            cell.dhChevronFrame = f;
            cell.dhChevron.image = iv.image;
            cell.dhChevron.tintColor = iv.tintColor;
            cell.dhValueLabel.textColor = iv.tintColor;
        }
    }
    cell.dhAdopted = YES;
    [cell setNeedsLayout];
}

static UITableViewCell *DHMakeSettingsRowCell(UITableView *tableView) {
    DHSettingsRowCell *cell = (DHSettingsRowCell *)[tableView dequeueReusableCellWithIdentifier:@"DHSettingsRow"];
    if (!cell) {
        cell = [[DHSettingsRowCell alloc] initWithStyle:UITableViewCellStyleDefault
                                        reuseIdentifier:@"DHSettingsRow"];
    }
    cell.dhTitleLabel.text = @"DouyinHelper";
    cell.dhValueLabel.text = [@"v" stringByAppendingString:DH_PLUGIN_VERSION];
    if (dhNativeSettingsRow) DHSettingsRowAdoptNative(cell, dhNativeSettingsRow);
    return cell;
}

// Called once the native row below ours exists and is laid out.
static void DHSettingsRowRestyleFrom(UITableView *tableView, UITableViewCell *native) {
    if (!native) return;
    dhNativeSettingsRow = native;
    __weak UITableView *wt = tableView;
    __weak UITableViewCell *wn = native;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITableView *t = wt;
        UITableViewCell *n = wn;
        if (!t || !n) return;
        [n layoutIfNeeded];
        UITableViewCell *mine = [t cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        if ([mine isKindOfClass:[DHSettingsRowCell class]]) DHSettingsRowAdoptNative((DHSettingsRowCell *)mine, n);
    });
}

'''
s=s[:a]+ROW+s[b:]
rep('''        if (indexPath.row == 1 && [cell respondsToSelector:@selector(setCornerType:)]) {
            @try { [(AWESettingsTableViewCell *)cell setCornerType:0]; } @catch (NSException *e) {}
        }
        return cell;''','''        if (indexPath.row == 1 && [cell respondsToSelector:@selector(setCornerType:)]) {
            @try { [(AWESettingsTableViewCell *)cell setCornerType:0]; } @catch (NSException *e) {}
        }
        if (indexPath.row == 1) DHSettingsRowRestyleFrom(tableView, cell);
        return cell;''')
# the modal fallback gets a nav whose root dismisses (dhDone handles it now)

# ---------- two-finger long press -> settings (DYYY port) ----------
a=s.index('// ================= hooks =================')
GEST=r'''// ---------- v1.63: two-finger long press opens settings (DYYY port) ----------
// DYYY adds a 2-touch UILongPressGestureRecognizer to every window and
// presents its settings as a page sheet. Here it is installed on the
// key window when the feed appears, and only begins on the feed with
// nothing presented over it. No conflict with the four-zone actions
// or the long-press speed / menu (all single-finger):
// - the recognizer fails 0.15s after a touch-down that is still one
//   finger, so single-finger long presses are never delayed;
// - Douyin's long presses are required to wait for it, so a real
//   two-finger hold opens settings and never also triggers speed or
//   the long-press menu.
@interface DHTwoFingerPress : UILongPressGestureRecognizer
@end
@implementation DHTwoFingerPress
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (self.state != UIGestureRecognizerStatePossible) return;
    if (self.numberOfTouches >= 2) return;
    __weak DHTwoFingerPress *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHTwoFingerPress *g = ws;
        if (g && g.state == UIGestureRecognizerStatePossible && g.numberOfTouches < 2) g.state = UIGestureRecognizerStateFailed;
    });
}
@end

@interface DHTwoFingerHelper : NSObject <UIGestureRecognizerDelegate>
@end
static NSInteger dhTwoFingerOpenCount = 0;
static void DHPresentSettingsSheet(void) {
    UIViewController *top = DHTopViewController();
    if (!top) return;
    DHSettingsMainViewController *vc = [[DHSettingsMainViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    BOOL pad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    nav.modalPresentationStyle = pad ? UIModalPresentationFullScreen : UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        if (sheet) {
            sheet.prefersGrabberVisible = YES;
            sheet.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        }
    }
    dhTwoFingerOpenCount++;
    DHNoteLastAction(@"双指长按呼出设置");
    [top presentViewController:nav animated:YES completion:nil];
}
@implementation DHTwoFingerHelper
- (void)handle:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [fb impactOccurred];
    DHPresentSettingsSheet();
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (!DHTwoFingerSettingsEnabled() || !dhBarFeedVisible) return NO;
    UIWindow *win = (UIWindow *)g.view;
    UIViewController *root = [win isKindOfClass:[UIWindow class]] ? win.rootViewController : nil;
    UIViewController *top = DHTopViewController();
    // a sheet, panel or page presented over the feed keeps its own gestures
    if (!root || (top && top != root && top.presentingViewController)) return NO;
    return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return ![other isKindOfClass:[UILongPressGestureRecognizer class]];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:[UILongPressGestureRecognizer class]] && ![other isKindOfClass:[DHTwoFingerPress class]];
}
@end

static DHTwoFingerHelper *DHTwoFingerHelperShared(void) {
    static DHTwoFingerHelper *h = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ h = [[DHTwoFingerHelper alloc] init]; });
    return h;
}
static void DHTwoFingerInstallIfNeeded(void) {
    if (!DHTwoFingerSettingsEnabled()) return;
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    for (UIGestureRecognizer *g in win.gestureRecognizers) if ([g isKindOfClass:[DHTwoFingerPress class]]) return;
    DHTwoFingerPress *g = [[DHTwoFingerPress alloc] initWithTarget:DHTwoFingerHelperShared() action:@selector(handle:)];
    g.numberOfTouchesRequired = 2;
    g.minimumPressDuration = 0.5;
    g.cancelsTouchesInView = YES;
    g.delegate = DHTwoFingerHelperShared();
    [win addGestureRecognizer:g];
}

'''
s=s[:a]+GEST+s[a:]
rep('''        DHBarFeedVisibilityChanged(YES);
        DHBarSweepIfNeeded();''','''        DHBarFeedVisibilityChanged(YES);
        DHBarSweepIfNeeded();
        DHTwoFingerInstallIfNeeded();''')
rep('static void DHBarFeedVisibilityChanged(BOOL feedVisible);\n','static void DHBarFeedVisibilityChanged(BOOL feedVisible);\nstatic void DHTwoFingerInstallIfNeeded(void);\n')
# install right after the switch is turned on
rep('''    else if (sender.tag == 279 || sender.tag == 280) { DHBarRestoreIfNeeded(); DHBarSweepRun(); }''','''    else if (sender.tag == 279 || sender.tag == 280) { DHBarRestoreIfNeeded(); DHBarSweepRun(); }
    else if (sender.tag == 281 && sender.isOn) DHTwoFingerInstallIfNeeded();''')

s=s.replace('#define DH_PLUGIN_VERSION @"1.62"','#define DH_PLUGIN_VERSION @"1.63"')
open(P+'Tweak.xm','w').write(s); print('part2 ok')
