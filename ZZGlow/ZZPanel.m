// ZZGlow UI 0.0-3: floating glass button, glass sheet (custom ~0.66 detent, dimmed → tap outside closes), liquid-glass chips + segment, stacked row capsules, in-app open, toast, long-press menu
#import "ZZShared.h"
#import <objc/runtime.h>
#import <objc/message.h>

#pragma mark - glass helpers

UIView *ZZMakeGlassView(CGFloat corner) {
    id eff = nil;
    Class g = NSClassFromString(@"UIGlassEffect");
    if (g) {
        @try {
            if ([(id)g respondsToSelector:sel_registerName("effectWithStyle:")])
                eff = ((id (*)(id, SEL, long long))objc_msgSend)((id)g, sel_registerName("effectWithStyle:"), 0);
            if (!eff) eff = [[g alloc] init];
            if ([eff respondsToSelector:sel_registerName("setInteractive:")])
                ((void (*)(id, SEL, BOOL))objc_msgSend)(eff, sel_registerName("setInteractive:"), YES);
        } @catch (__unused NSException *e) { eff = nil; }
    }
    if (!eff) eff = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:eff];
    v.layer.cornerRadius = corner;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.clipsToBounds = YES;
    v.userInteractionEnabled = NO;
    return v;
}

// UIGlassEffect (iOS 26) via runtime, optional tint (tintColor on the effect when supported); blur (+ tint overlay) fallback
static UIVisualEffectView *ZZGlassEffectView(CGFloat corner, UIColor *tint, BOOL interactive) {
    id eff = nil;
    BOOL tinted = NO;
    Class g = NSClassFromString(@"UIGlassEffect");
    if (g) {
        @try {
            if ([(id)g respondsToSelector:sel_registerName("effectWithStyle:")])
                eff = ((id (*)(id, SEL, long long))objc_msgSend)((id)g, sel_registerName("effectWithStyle:"), 0);
            if (!eff) eff = [[g alloc] init];
            if (tint && [eff respondsToSelector:sel_registerName("setTintColor:")]) {
                ((void (*)(id, SEL, id))objc_msgSend)(eff, sel_registerName("setTintColor:"), tint); tinted = YES;
            }
            if (interactive && [eff respondsToSelector:sel_registerName("setInteractive:")])
                ((void (*)(id, SEL, BOOL))objc_msgSend)(eff, sel_registerName("setInteractive:"), YES);
        } @catch (__unused NSException *e) { eff = nil; tinted = NO; }
    }
    if (!eff) eff = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:eff];
    v.layer.cornerRadius = corner;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.clipsToBounds = YES;
    v.userInteractionEnabled = NO;
    if (tint && !tinted) {
        UIView *ov = [[UIView alloc] initWithFrame:v.bounds];
        ov.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        ov.backgroundColor = tint;
        [v.contentView addSubview:ov];
    }
    return v;
}

static UIColor *ZZAccentTint(void) { return [[UIColor systemPinkColor] colorWithAlphaComponent:0.72]; }

static UIButtonConfiguration *ZZButtonConfig(BOOL prominent) {
    Class c = [UIButtonConfiguration class];
    SEL s = sel_registerName(prominent ? "prominentGlassButtonConfiguration" : "glassButtonConfiguration");
    UIButtonConfiguration *cfg = nil;
    if ([(id)c respondsToSelector:s]) {
        @try { cfg = ((id (*)(id, SEL))objc_msgSend)((id)c, s); } @catch (__unused NSException *e) { cfg = nil; }
    }
    if (!cfg) cfg = prominent ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(7, 12, 7, 12);
    cfg.imagePadding = 4;
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold];
    return cfg;
}

static void ZZHaptic(BOOL ok) {
    UINotificationFeedbackGenerator *g = [UINotificationFeedbackGenerator new];
    [g notificationOccurred:ok ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeWarning];
}

static UIColor *ZZGradeColor(NSString *g) {
    unichar c = g.length ? [g characterAtIndex:0] : 'Z';
    if (c == 'A' || c == 'S') return [UIColor systemGreenColor];
    if (c == 'B') return [UIColor systemBlueColor];
    if (c == 'C') return [UIColor systemOrangeColor];
    return [UIColor systemRedColor];
}

static void ZZCopy(NSString *text, NSString *msg) {
    if (!text.length) { [[ZZPanel shared] toast:@"没有可复制的内容" success:NO]; return; }
    [UIPasteboard generalPasteboard].string = text;
    [[ZZPanel shared] toast:msg success:YES];
}

#pragma mark - small views

static UIButton *ZZRoundIcon(NSString *symbol, CGFloat size, BOOL prominent) {
    UIButtonConfiguration *cfg = ZZButtonConfig(prominent);
    cfg.image = [UIImage systemImageNamed:symbol];
    cfg.contentInsets = NSDirectionalEdgeInsetsZero;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:size * 0.40 weight:UIImageSymbolWeightSemibold];
    UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[[b.widthAnchor constraintEqualToConstant:size], [b.heightAnchor constraintEqualToConstant:size]]];
    [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [b setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return b;
}

// single-line label that scrolls (loop, pausing at both ends) when the text does not fit
@interface ZZMarquee : UIView
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, copy) NSString *text;
@end

@implementation ZZMarquee {
    CGFloat _lastW;
    NSString *_lastText;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.clipsToBounds = YES;
        _label = [UILabel new];
        _label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        _label.numberOfLines = 1;
        [self addSubview:_label];
    }
    return self;
}
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, ceil(_label.font.lineHeight) + 1); }
- (void)setText:(NSString *)text {
    _text = [text copy];
    _label.text = text;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat tw = ceil([_label sizeThatFits:CGSizeMake(CGFLOAT_MAX, H)].width);
    if (W == _lastW && [_text isEqualToString:_lastText ?: @""] && _label.layer.animationKeys.count) return;
    _lastW = W; _lastText = _text;
    [_label.layer removeAllAnimations];
    _label.frame = CGRectMake(0, 0, MAX(tw, W), H);
    if (tw <= W + 1 || W < 10) return;
    CGFloat dist = tw - W;
    double move = MAX(1.0, dist / 28.0), hold = 1.4;
    double total = hold + move + hold + move;
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"position.x"];
    CGFloat x0 = _label.layer.position.x;
    a.values = @[@(x0), @(x0), @(x0 - dist), @(x0 - dist), @(x0)];
    a.keyTimes = @[@0, @(hold / total), @((hold + move) / total), @((hold + move + hold) / total), @1];
    a.timingFunctions = @[[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
                          [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut],
                          [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
                          [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut]];
    a.duration = total; a.repeatCount = HUGE_VALF; a.removedOnCompletion = NO;
    [_label.layer addAnimation:a forKey:@"zzmarquee"];
}
- (void)didMoveToWindow { [super didMoveToWindow]; _lastW = -1; [self setNeedsLayout]; }
@end

// wrapping flow of subviews (each keeps its own frame size); height follows the content
@interface ZZFlowView : UIView
@property (nonatomic, assign) CGFloat spacing, lineSpacing;
@end

@implementation ZZFlowView {
    CGFloat _h;
}
- (CGFloat)layoutForWidth:(CGFloat)W apply:(BOOL)apply {
    CGFloat x = 0, y = 0, lineH = 0;
    for (UIView *v in self.subviews) {
        CGSize s = v.bounds.size;
        if (x > 0 && x + s.width > W) { x = 0; y += lineH + _lineSpacing; lineH = 0; }
        if (apply) v.frame = CGRectMake(x, y, MIN(s.width, W), s.height);
        x += s.width + _spacing; lineH = MAX(lineH, s.height);
    }
    return self.subviews.count ? y + lineH : 0;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = [self layoutForWidth:self.bounds.size.width apply:YES];
    if (fabs(h - _h) > 0.5) { _h = h; [self invalidateIntrinsicContentSize]; }
}
- (CGSize)intrinsicContentSize {
    CGFloat W = self.bounds.size.width;
    if (W < 1) return CGSizeMake(UIViewNoIntrinsicMetric, 30);
    return CGSizeMake(UIViewNoIntrinsicMetric, [self layoutForWidth:W apply:NO]);
}
@end

// small capsule for the row's right column: SF Symbol + text, ~28pt, 12 semibold
static UIButton *ZZRowButton(NSString *title, NSString *symbol, UIColor *tint) {
    Class c = [UIButtonConfiguration class];
    SEL sG = sel_registerName(tint ? "prominentGlassButtonConfiguration" : "glassButtonConfiguration");
    UIButtonConfiguration *cfg = nil;
    BOOL glass = NO;
    if ([(id)c respondsToSelector:sG]) {
        @try { cfg = ((id (*)(id, SEL))objc_msgSend)((id)c, sG); glass = cfg != nil; } @catch (__unused NSException *e) { cfg = nil; }
    }
    if (!cfg) {
        cfg = tint ? [UIButtonConfiguration tintedButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
        if (tint) cfg.baseBackgroundColor = tint;
    }
    UIColor *fg = tint ? (glass ? [UIColor whiteColor] : tint) : [UIColor labelColor];
    cfg.baseForegroundColor = fg;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 9, 0, 10);
    cfg.imagePadding = 3;
    cfg.image = [UIImage systemImageNamed:symbol];
    cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold];
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: fg}];
    cfg.titleLineBreakMode = NSLineBreakByClipping;
    UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    if (tint) b.tintColor = tint;
    b.accessibilityLabel = title;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b.heightAnchor constraintEqualToConstant:28].active = YES;
    [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [b setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return b;
}

// 全部/手机/平板: glass capsule track + tinted glass pill that slides to the selected segment
@interface ZZGlassSegment : UIControl
@property (nonatomic, assign) NSInteger selectedIndex;
- (instancetype)initWithItems:(NSArray<NSString *> *)items;
@end

@implementation ZZGlassSegment {
    UIVisualEffectView *_track, *_pill;
    NSArray<UILabel *> *_labels;
}
- (instancetype)initWithItems:(NSArray<NSString *> *)items {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 300, 34)])) {
        _track = ZZGlassEffectView(17, nil, NO);
        [self addSubview:_track];
        _pill = ZZGlassEffectView(14, ZZAccentTint(), NO);
        [self addSubview:_pill];
        NSMutableArray *ls = [NSMutableArray array];
        for (NSString *t in items) {
            UILabel *l = [UILabel new];
            l.text = t; l.textAlignment = NSTextAlignmentCenter;
            l.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
            l.userInteractionEnabled = NO;
            [self addSubview:l]; [ls addObject:l];
        }
        _labels = ls;
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap:)]];
        self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    }
    return self;
}
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, 34); }
- (CGRect)pillFrame {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, n = MAX((CGFloat)_labels.count, 1);
    CGFloat w = W / n;
    return CGRectMake(w * _selectedIndex + 3, 3, w - 6, H - 6);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, n = MAX((CGFloat)_labels.count, 1);
    _track.frame = self.bounds; _track.layer.cornerRadius = H / 2;
    _pill.frame = [self pillFrame]; _pill.layer.cornerRadius = (H - 6) / 2;
    for (NSUInteger i = 0; i < _labels.count; i++) _labels[i].frame = CGRectMake(W / n * i, 0, W / n, H);
    [self refreshColors];
}
- (void)refreshColors {
    for (NSUInteger i = 0; i < _labels.count; i++)
        _labels[i].textColor = (NSInteger)i == _selectedIndex ? [UIColor whiteColor] : [UIColor labelColor];
}
- (void)setSelectedIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)_labels.count) idx = 0;
    if (idx == _selectedIndex && _pill.frame.size.width > 0) return;
    _selectedIndex = idx;
    if (self.window) {
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0.3 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self->_pill.frame = [self pillFrame];
        } completion:nil];
    } else [self setNeedsLayout];
    [self refreshColors];
}
- (void)onTap:(UITapGestureRecognizer *)t {
    CGFloat W = self.bounds.size.width;
    if (W < 1 || !_labels.count) return;
    NSInteger idx = (NSInteger)floor([t locationInView:self].x / (W / _labels.count));
    idx = MAX(0, MIN((NSInteger)_labels.count - 1, idx));
    if (idx == _selectedIndex) return;
    self.selectedIndex = idx;
    [[UISelectionFeedbackGenerator new] selectionChanged];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
@end

#pragma mark - cell

@interface ZZCell : UITableViewCell
@property (nonatomic, strong) ZZMarquee *titleV;
@property (nonatomic, strong) UILabel *priceL;
@property (nonatomic, strong) UIStackView *chips;
@property (nonatomic, strong) UIButton *cpB, *openB;
@property (nonatomic, strong) ZZItem *item;
@end

@implementation ZZCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        UIView *card = [UIView new];
        card.backgroundColor = [[UIColor secondarySystemBackgroundColor] colorWithAlphaComponent:0.55];
        card.layer.cornerRadius = 14; card.layer.cornerCurve = kCACornerCurveContinuous;
        card.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:card];

        _titleV = [ZZMarquee new];
        _priceL = [UILabel new]; _priceL.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold]; _priceL.textColor = [UIColor systemRedColor];
        _chips = [UIStackView new]; _chips.axis = UILayoutConstraintAxisHorizontal; _chips.spacing = 4; _chips.alignment = UIStackViewAlignmentCenter;
        UIScrollView *chipScroll = [UIScrollView new]; chipScroll.showsHorizontalScrollIndicator = NO;
        chipScroll.translatesAutoresizingMaskIntoConstraints = NO; _chips.translatesAutoresizingMaskIntoConstraints = NO;
        [chipScroll addSubview:_chips];

        _cpB = ZZRowButton(@"复制链接", @"link", nil);
        _openB = ZZRowButton(@"打开", @"arrow.up.right", [UIColor systemBlueColor]);
        [_cpB addTarget:self action:@selector(onCopy) forControlEvents:UIControlEventTouchUpInside];
        [_openB addTarget:self action:@selector(onOpen) forControlEvents:UIControlEventTouchUpInside];
        UIStackView *btns = [[UIStackView alloc] initWithArrangedSubviews:@[_cpB, _openB]];
        btns.axis = UILayoutConstraintAxisVertical; btns.spacing = 6; btns.alignment = UIStackViewAlignmentFill;
        [btns setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [btns setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UIStackView *left = [[UIStackView alloc] initWithArrangedSubviews:@[_titleV, _priceL, chipScroll]];
        left.axis = UILayoutConstraintAxisVertical; left.spacing = 3;
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[left, btns]];
        row.axis = UILayoutConstraintAxisHorizontal; row.spacing = 10; row.alignment = UIStackViewAlignmentCenter;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
            [card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
            [card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:3],
            [card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-3],
            [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
            [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
            [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:8],
            [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8],
            [chipScroll.heightAnchor constraintEqualToConstant:20],
            [_chips.leadingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.leadingAnchor],
            [_chips.trailingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.trailingAnchor],
            [_chips.topAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.topAnchor],
            [_chips.bottomAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.bottomAnchor],
            [_chips.heightAnchor constraintEqualToAnchor:chipScroll.frameLayoutGuide.heightAnchor],
        ]];
    }
    return self;
}

- (void)addChip:(NSString *)text color:(UIColor *)color {
    UILabel *l = [UILabel new];
    l.text = [NSString stringWithFormat:@" %@ ", text];
    l.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    l.textColor = color;
    l.backgroundColor = [color colorWithAlphaComponent:0.14];
    l.layer.cornerRadius = 6; l.layer.masksToBounds = YES;
    [l.heightAnchor constraintEqualToConstant:18].active = YES;
    [_chips addArrangedSubview:l];
}

- (void)configure:(ZZItem *)it {
    _item = it;
    _titleV.text = it.title.length ? it.title : @"(无标题)";
    _priceL.text = it.price ?: @"—";
    for (UIView *v in _chips.arrangedSubviews) { [_chips removeArrangedSubview:v]; [v removeFromSuperview]; }
    if (it.iosVer) [self addChip:[@"iOS " stringByAppendingString:it.iosVer] color:[UIColor systemBlueColor]];
    else [self addChip:@"iOS ?" color:[UIColor systemGrayColor]];
    if (it.batteryText) [self addChip:it.batteryText color:(it.batteryLow >= 90 ? [UIColor systemGreenColor] : (it.batteryLow >= 85 ? [UIColor systemTealColor] : [UIColor systemOrangeColor]))];
    if (it.charge >= 0) [self addChip:[NSString stringWithFormat:@"充%ld次", (long)it.charge] color:[UIColor systemPurpleColor]];
    if (it.capacity) [self addChip:it.capacity color:[UIColor systemIndigoColor]];
    if (it.color) [self addChip:it.color color:[UIColor systemGrayColor]];
    if (it.region) [self addChip:it.region color:it.guohang ? [UIColor systemRedColor] : [UIColor systemBrownColor]];
    // 0.0-8: real per-item 成色 (surfaceLevelId) + letter grade when the report carries one → "99新 A"
    if (it.chengse && it.grade) [self addChip:[NSString stringWithFormat:@"%@ %@", it.chengse, it.grade] color:[UIColor systemTealColor]];
    else if (it.chengse) [self addChip:it.chengse color:[UIColor systemTealColor]];
    else if (it.grade) [self addChip:[@"等级" stringByAppendingString:it.grade] color:ZZGradeColor(it.grade)];
}

- (void)onCopy { ZZCopy(_item.webLink, @"已复制链接"); }
- (void)onOpen {
    UIViewController *vc = (UIViewController *)self.window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    [[ZZPanel shared] openItem:_item fromSheet:vc];
}
@end

#pragma mark - sort (0.0-8)

// 排序 options; index persisted in NSUserDefaults zzg_sort (kept across keywords, ↺ resets it). Items lacking the field go last.
typedef NS_ENUM(NSInteger, ZZSortKind) { ZZSortDefault = 0, ZZSortPriceAsc, ZZSortPriceDesc, ZZSortIOSAsc, ZZSortIOSDesc, ZZSortBatteryDesc, ZZSortChargeAsc, ZZSortChargeDesc, ZZSortActivationDesc, ZZSortCount };
static NSString *ZZSortMenuTitle(NSInteger k) {
    switch (k) {
        case ZZSortPriceAsc: return @"价格 低→高"; case ZZSortPriceDesc: return @"价格 高→低";
        case ZZSortIOSAsc: return @"系统版本 低→高"; case ZZSortIOSDesc: return @"系统版本 高→低";
        case ZZSortBatteryDesc: return @"电池健康 高→低";
        case ZZSortChargeAsc: return @"充电次数 少→多"; case ZZSortChargeDesc: return @"充电次数 多→少";
        case ZZSortActivationDesc: return @"激活时间 新→旧";
        default: return @"综合（默认顺序）";
    }
}
static NSString *ZZSortChipValue(NSInteger k) {
    switch (k) {
        case ZZSortPriceAsc: return @"价格↑"; case ZZSortPriceDesc: return @"价格↓";
        case ZZSortIOSAsc: return @"iOS↑"; case ZZSortIOSDesc: return @"iOS↓";
        case ZZSortBatteryDesc: return @"电池↓";
        case ZZSortChargeAsc: return @"充电↑"; case ZZSortChargeDesc: return @"充电↓";
        case ZZSortActivationDesc: return @"激活新→旧";
        default: return nil;
    }
}
static NSInteger ZZSortCurrent(void) {
    NSInteger k = [[NSUserDefaults standardUserDefaults] integerForKey:@"zzg_sort"];
    return (k > 0 && k < ZZSortCount) ? k : ZZSortDefault;
}
// "2025/10" / "2025-10" / "2025年10月" → 202510, -1 unknown
static NSInteger ZZActivationKey(NSString *a) {
    if (!a.length) return -1;
    static NSRegularExpression *re; static dispatch_once_t once;
    dispatch_once(&once, ^{ re = [NSRegularExpression regularExpressionWithPattern:@"(20\\d{2})\\D{0,2}(\\d{1,2})?" options:0 error:nil]; });
    NSTextCheckingResult *m = [re firstMatchInString:a options:0 range:NSMakeRange(0, a.length)];
    if (!m) return -1;
    NSInteger y = [[a substringWithRange:[m rangeAtIndex:1]] integerValue], mo = 0;
    if ([m rangeAtIndex:2].location != NSNotFound) mo = [[a substringWithRange:[m rangeAtIndex:2]] integerValue];
    return y * 100 + MAX(0, MIN(12, mo));
}
static NSArray<ZZItem *> *ZZSortItems(NSArray<ZZItem *> *items, NSInteger kind) {
    if (kind == ZZSortDefault || items.count < 2) return items;
    NSMutableArray *idx = [NSMutableArray arrayWithCapacity:items.count];
    for (NSUInteger i = 0; i < items.count; i++) [idx addObject:@(i)];
    @try {
        [idx sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSNumber *na, NSNumber *nb) {
            ZZItem *a = items[na.unsignedIntegerValue], *b = items[nb.unsignedIntegerValue];
            BOOL ha = NO, hb = NO; NSComparisonResult r = NSOrderedSame;
            switch (kind) {
                case ZZSortPriceAsc: case ZZSortPriceDesc:
                    ha = a.priceYuan >= 0; hb = b.priceYuan >= 0;
                    if (ha && hb && a.priceYuan != b.priceYuan) r = a.priceYuan < b.priceYuan ? NSOrderedAscending : NSOrderedDescending;
                    if (kind == ZZSortPriceDesc) r = (NSComparisonResult)(-r);
                    break;
                case ZZSortIOSAsc: case ZZSortIOSDesc:
                    ha = a.iosVer.length > 0; hb = b.iosVer.length > 0;
                    if (ha && hb) r = ZZCompareVersion(a.iosVer, b.iosVer);
                    if (kind == ZZSortIOSDesc) r = (NSComparisonResult)(-r);
                    break;
                case ZZSortBatteryDesc:
                    ha = a.batteryLow >= 0; hb = b.batteryLow >= 0;
                    if (ha && hb && a.batteryLow != b.batteryLow) r = a.batteryLow > b.batteryLow ? NSOrderedAscending : NSOrderedDescending;
                    break;
                case ZZSortChargeAsc: case ZZSortChargeDesc:
                    ha = a.charge >= 0; hb = b.charge >= 0;
                    if (ha && hb && a.charge != b.charge) r = a.charge < b.charge ? NSOrderedAscending : NSOrderedDescending;
                    if (kind == ZZSortChargeDesc) r = (NSComparisonResult)(-r);
                    break;
                case ZZSortActivationDesc: {
                    NSInteger ka = ZZActivationKey(a.activation), kb = ZZActivationKey(b.activation);
                    ha = ka >= 0; hb = kb >= 0;
                    if (ha && hb && ka != kb) r = ka > kb ? NSOrderedAscending : NSOrderedDescending;
                    break;
                }
                default: break;
            }
            if (ha != hb) return ha ? NSOrderedAscending : NSOrderedDescending;   // missing field → end
            if (r != NSOrderedSame) return r;
            return [na compare:nb];   // keep original order on ties
        }];
    } @catch (__unused NSException *e) { return items; }
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:items.count];
    for (NSNumber *n in idx) [out addObject:items[n.unsignedIntegerValue]];
    return out;
}

#pragma mark - sheet

@interface ZZSheetVC : UIViewController <UITableViewDataSource, UITableViewDelegate>
- (NSArray<NSString *> *)priorityIds;
@end

static __weak ZZSheetVC *gZZSheet;

// 0.0-9: 成色 chip only — a UIButton that reports when its own menu opens/closes, so the sheet can keep the chip row
// (and this button) alive while the multi-select menu stays presented (UIMenuElementAttributesKeepsMenuPresented).
@interface ZZMenuChipButton : UIButton
@property (nonatomic, copy) void (^zzMenuWillOpen)(void);
@property (nonatomic, copy) void (^zzMenuWillClose)(id<UIContextMenuInteractionAnimating> animator);
@end
@implementation ZZMenuChipButton
- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willDisplayMenuForConfiguration:(UIContextMenuConfiguration *)configuration animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willDisplayMenuForConfiguration:configuration animator:animator];
    if (self.zzMenuWillOpen) self.zzMenuWillOpen();
}
- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willEndForConfiguration:(UIContextMenuConfiguration *)configuration animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willEndForConfiguration:configuration animator:animator];
    if (self.zzMenuWillClose) self.zzMenuWillClose(animator);
}
@end

// UIMenuElementAttributesKeepsMenuPresented (iOS 16+, raw 1<<3). Runtime-gated: OS version via NSProcessInfo + UIAction responds to -setAttributes:.
static BOOL ZZKeepsMenuPresentedSupported(void) {
    static BOOL ok; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSOperatingSystemVersion v = {16, 0, 0};
        ok = [[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:v] && [UIAction instancesRespondToSelector:@selector(setAttributes:)];
    });
    return ok;
}
static void ZZKeepMenuOpen(UIAction *a) {
    if (!ZZKeepsMenuPresentedSupported()) return;
    a.attributes = a.attributes | (UIMenuElementAttributes)(1 << 3);
}

@implementation ZZSheetVC {
    UILabel *_titleL, *_countL, *_statusL;
    UIButton *_crawlB;
    NSTimeInterval _filtersBuiltAt;
    ZZFlowView *_flow;
    ZZGlassSegment *_seg;
    UIView *_tapCatcher;
    UITableView *_table;
    NSArray<ZZItem *> *_rows;
    BOOL _reloadPending;
    // 0.0-9: 成色 menu stays open while selecting
    __weak UIButton *_csBtn;
    BOOL _csMenuOpen, _filtersDirty;
    NSTimeInterval _csMenuOpenAt;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    if (!NSClassFromString(@"UIGlassEffect")) {
        UIView *bg = ZZMakeGlassView(0);
        bg.frame = self.view.bounds; bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view addSubview:bg];
    }

    // 0.0-8 header: Row1 = search keyword (model) as a red title + buttons; Row2 = 显示 N / 共 M 条 + small grey progress
    _titleL = [UILabel new]; _titleL.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold]; _titleL.textColor = [UIColor systemRedColor];
    _titleL.adjustsFontSizeToFitWidth = YES; _titleL.minimumScaleFactor = 0.7; _titleL.lineBreakMode = NSLineBreakByTruncatingTail;
    [_titleL setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _countL = [UILabel new]; _countL.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]; _countL.textColor = [UIColor labelColor];
    [_countL setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_countL setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _statusL = [UILabel new]; _statusL.font = [UIFont systemFontOfSize:11]; _statusL.textColor = [UIColor secondaryLabelColor];
    _statusL.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_statusL setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *r2 = [[UIStackView alloc] initWithArrangedSubviews:@[_countL, _statusL]];
    r2.axis = UILayoutConstraintAxisHorizontal; r2.spacing = 8; r2.alignment = UIStackViewAlignmentFirstBaseline;

    gZZSheet = self;
    // 0.0-7: ⚡ removed — 补全 runs automatically after a crawl / 检查上新. Header = ▶(爬取/检查上新) ↺(重置筛选) 🗑 ✕
    _crawlB = ZZRoundIcon(@"play.fill", 34, YES);
    [_crawlB addTarget:self action:@selector(onCrawl) forControlEvents:UIControlEventTouchUpInside];
    UIButton *reset = ZZRoundIcon(@"arrow.counterclockwise", 34, NO);
    [reset addTarget:self action:@selector(onReset) forControlEvents:UIControlEventTouchUpInside];
    UIButton *clear = ZZRoundIcon(@"trash", 34, NO);
    [clear addTarget:self action:@selector(onClear) forControlEvents:UIControlEventTouchUpInside];
    UIButton *close = ZZRoundIcon(@"xmark", 34, NO);
    [close addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
    _crawlB.accessibilityLabel = @"开始/暂停"; reset.accessibilityLabel = @"重置筛选"; clear.accessibilityLabel = @"清除数据"; close.accessibilityLabel = @"关闭";
    UIStackView *icons = [[UIStackView alloc] initWithArrangedSubviews:@[_crawlB, reset, clear, close]];
    icons.spacing = 8; icons.alignment = UIStackViewAlignmentCenter;
    [icons setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *r1 = [[UIStackView alloc] initWithArrangedSubviews:@[_titleL, icons]];
    r1.alignment = UIStackViewAlignmentCenter; r1.spacing = 10;

    _flow = [ZZFlowView new]; _flow.spacing = 6; _flow.lineSpacing = 6;

    _seg = [[ZZGlassSegment alloc] initWithItems:@[@"全部", @"手机", @"平板"]];
    _seg.selectedIndex = [[ZZStore shared].filters[@"kind"] integerValue];
    [_seg addTarget:self action:@selector(onSeg) forControlEvents:UIControlEventValueChanged];

    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[r1, r2, _flow, _seg]];
    head.axis = UILayoutConstraintAxisVertical; head.spacing = 8;
    [head setCustomSpacing:4 afterView:r1];
    head.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:head];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = [UIColor clearColor];
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.dataSource = self; _table.delegate = self;
    _table.rowHeight = UITableViewAutomaticDimension; _table.estimatedRowHeight = 78;
    [_table registerClass:[ZZCell class] forCellReuseIdentifier:@"c"];
    _table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_table];

    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [head.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:18],
        [head.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],
        [head.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],
        [_table.topAnchor constraintEqualToAnchor:head.bottomAnchor constant:6],
        [_table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_seg.heightAnchor constraintEqualToConstant:34],
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(storeChanged) name:ZZStoreChangedNote object:nil];
    [self reloadAll];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // The sheet is dimmed at every detent, so a tap on the dimming view dismisses it (UIKit default for page sheets).
    // Backup: a transparent tap-catcher at the bottom of the container view, in case the host presentation has no dimming view.
    UIView *cv = self.presentationController.containerView;
    if (!cv || _tapCatcher.superview == cv) return;
    UIView *tc = [[UIView alloc] initWithFrame:cv.bounds];
    tc.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tc.backgroundColor = [UIColor clearColor];
    [tc addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onClose)]];
    [cv insertSubview:tc atIndex:0];
    _tapCatcher = tc;
    BOOL dim = NO;
    for (UIView *v in cv.subviews) if ([NSStringFromClass([v class]) rangeOfString:@"Dimming"].location != NSNotFound) dim = YES;
    [[ZZStore shared] oneShot:@"sheet-container" text:[NSString stringWithFormat:@"%@ 子视图=%lu 有 DimmingView=%d", NSStringFromClass([cv class]), (unsigned long)cv.subviews.count, dim]];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)storeChanged {
    if (_reloadPending) return;
    _reloadPending = YES;
    // 0.0-6: the 补全 pool can land ~20 results/s → coalesce harder while it runs
    double d = [ZZDetail shared].enriching ? 0.6 : 0.2;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_reloadPending = NO; [self reloadAllLight:YES];
    });
}

- (void)reloadAll { [self reloadAllLight:NO]; }

// visible rows first (top → bottom), then the rest of the filtered list in view order
- (NSArray<NSString *> *)priorityIds {
    NSMutableOrderedSet *o = [NSMutableOrderedSet orderedSet];
    NSArray *rows = _rows;
    if (self.viewIfLoaded.window) {
        NSArray *vis = [[_table indexPathsForVisibleRows] sortedArrayUsingSelector:@selector(compare:)];
        for (NSIndexPath *ip in vis) if (ip.row < (NSInteger)rows.count) { NSString *i = [rows[(NSUInteger)ip.row] infoId]; if (i.length) [o addObject:i]; }
    }
    for (ZZItem *it in rows) if (it.infoId.length) [o addObject:it.infoId];
    return [o array];
}

- (void)reloadAllLight:(BOOL)light {
    ZZStore *st = [ZZStore shared];
    _rows = ZZSortItems([st filteredItems], ZZSortCurrent());
    _titleL.text = st.keyword.length ? st.keyword : @"ZZGlow";
    _countL.text = [NSString stringWithFormat:@"显示 %lu / 共 %lu 条", (unsigned long)_rows.count, (unsigned long)st.items.count];
    NSMutableArray *sub = [NSMutableArray array];
    if (st.serverTotal > 0) [sub addObject:[NSString stringWithFormat:@"服务端约 %ld 条", (long)st.serverTotal]];
    if (st.pagesSeen) [sub addObject:[NSString stringWithFormat:@"%ld 页", (long)st.pagesSeen]];
    if ([ZZCrawler shared].status) [sub addObject:[ZZCrawler shared].status];
    if ([ZZDetail shared].enrichStatus && ([ZZDetail shared].enriching || [ZZDetail shared].enrichOn)) [sub addObject:[ZZDetail shared].enrichStatus];
    _statusL.text = sub.count ? [sub componentsJoinedByString:@" · "] : @"在转转里搜索后，结果会自动收集";
    ZZCrawler *cr = [ZZCrawler shared];
    BOOL run = cr.running;
    BOOL checkNew = !run && cr.atEnd;   // 0.0-7: crawled to the end → ▶ becomes 检查上新 (re-scan pages 1–3)
    if (checkNew && !cr.status.length) [sub addObject:@"已到底 · ▶ 检查上新"];
    else if (checkNew && [cr.status rangeOfString:@"检查上新"].location == NSNotFound) [sub addObject:@"▶ 检查上新"];
    if (sub.count) _statusL.text = [sub componentsJoinedByString:@" · "];
    UIButtonConfiguration *cfg = _crawlB.configuration;
    cfg.image = [UIImage systemImageNamed:run ? @"pause.fill" : (checkNew ? @"sparkles" : @"play.fill")];
    _crawlB.configuration = cfg;
    _crawlB.accessibilityLabel = run ? @"暂停" : (checkNew ? @"检查上新" : @"爬取");
    ZZDetail *dt = [ZZDetail shared];
    _seg.selectedIndex = [st.filters[@"kind"] integerValue];
    // chips are rebuilt at most every 3 s from pool-driven updates (an open chip menu would otherwise be torn down)
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    // 0.0-9: while the 成色 menu is presented, don't tear down the chip row (it would dismiss the menu); rebuild when it closes.
    // Safety: ignored if the button left the window or the flag is older than 5 min (missed close callback).
    BOOL csOpen = _csMenuOpen && _csBtn.window != nil && now - _csMenuOpenAt < 300;
    if (csOpen) _filtersDirty = YES;
    else if (!light || !dt.enriching || now - _filtersBuiltAt > 3.0) { [self rebuildFilters]; _filtersBuiltAt = now; }
    [_table reloadData];
}

#pragma mark filters UI

// compact liquid-glass chip: font 13 semibold, height 30; 0.0-7: width follows the content (no 140pt cap / middle truncation),
// selected shows only the value ("iPhone 17 Pro Max", "512G", "26.0–27.2.1"), unselected shows the category name;
// the flow view moves a chip that does not fit to its own row and only clamps (tail-truncates) one wider than the whole row.
// selected = tinted glass (accent) with white text; no data = grey "无数据"
- (UIView *)chip:(NSString *)name value:(NSString *)value active:(BOOL)on noData:(BOOL)noData menu:(UIMenu *)menu action:(SEL)action {
    return [self chip:name value:value active:on noData:noData menu:menu action:action buttonClass:[UIButton class]];
}

- (UIView *)chip:(NSString *)name value:(NSString *)value active:(BOOL)on noData:(BOOL)noData menu:(UIMenu *)menu action:(SEL)action buttonClass:(Class)cls {
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 11, 0, 11);
    cfg.titleLineBreakMode = NSLineBreakByTruncatingTail;
    cfg.background.backgroundColor = [UIColor clearColor];
    NSString *t = (value.length && on) ? value : name;
    if (noData) t = [NSString stringWithFormat:@"%@ 无数据", name];
    UIColor *fg = noData ? [UIColor tertiaryLabelColor] : (on ? [UIColor whiteColor] : [UIColor labelColor]);
    cfg.baseForegroundColor = fg;
    UIFont *font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:t attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: fg}];
    UIButton *b = [cls buttonWithConfiguration:cfg primaryAction:nil];
    if (![b isKindOfClass:[UIButton class]]) b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    if (menu) { b.menu = menu; b.showsMenuAsPrimaryAction = YES; }
    if (action) [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    CGFloat w = ceil([t sizeWithAttributes:@{NSFontAttributeName: font}].width) + 24;
    CGRect r = CGRectMake(0, 0, MAX(44, w), 30);
    UIView *box = [[UIView alloc] initWithFrame:r];
    UIVisualEffectView *glass = ZZGlassEffectView(15, (on && !noData) ? ZZAccentTint() : nil, NO);
    glass.frame = box.bounds; glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [box addSubview:glass];
    b.frame = box.bounds; b.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [box addSubview:b];
    return box;
}

- (void)setFilter:(NSString *)key value:(id)v {
    ZZStore *st = [ZZStore shared];
    if (v) st.filters[key] = v; else [st.filters removeObjectForKey:key];
    [st saveFilters]; [self reloadAll];
}

// 0.0-9: after a 成色 toggle, rebuild the 成色 menu from the saved filter and swap it into the still-presented menu
// (UIContextMenuInteraction -updateVisibleMenuWithBlock:, iOS 14+) so the checkmarks refresh in place; also set it as the
// button's menu so the next open matches. The chip's own label/tint refresh when the menu closes (deferred rebuild).
- (void)refreshChengseMenu {
    UIButton *b = _csBtn;
    if (!b) return;
    UIMenu *m = [self multiMenu:@"成色" field:@"chengse" key:@"chengse"];
    UIContextMenuInteraction *cmi = nil;
    if ([b respondsToSelector:@selector(contextMenuInteraction)]) cmi = b.contextMenuInteraction;
    if (_csMenuOpen && cmi && [cmi respondsToSelector:@selector(updateVisibleMenuWithBlock:)]) {
        [cmi updateVisibleMenuWithBlock:^UIMenu *(__unused UIMenu *visible) { return m; }];
    }
    b.menu = m;
}

- (UIMenu *)multiMenu:(NSString *)title field:(NSString *)field key:(NSString *)key {
    ZZStore *st = [ZZStore shared];
    NSArray *sel = st.filters[key] ?: @[];
    NSMutableArray *acts = [NSMutableArray array];
    NSMutableArray *all = [[st distinctValues:field] mutableCopy];
    for (NSString *v in sel) {
        BOOL have = NO;
        for (NSString *a in all) if ([ZZNorm(a) isEqualToString:ZZNorm(v)]) { have = YES; break; }
        if (!have) [all addObject:v];
    }
    __weak typeof(self) ws = self;
    BOOL keepOpen = [key isEqualToString:@"chengse"];   // 0.0-9: only the 成色 chip keeps its menu open (容量/颜色 unchanged)
    for (NSString *v in all) {
        BOOL on = NO;
        for (NSString *s in sel) if ([ZZNorm(s) isEqualToString:ZZNorm(v)]) { on = YES; break; }
        UIAction *a = [UIAction actionWithTitle:v image:nil identifier:nil handler:^(UIAction *x) {
            NSMutableArray *cur = [([ZZStore shared].filters[key] ?: @[]) mutableCopy];
            NSString *hit = nil;
            for (NSString *s in cur) if ([ZZNorm(s) isEqualToString:ZZNorm(v)]) { hit = s; break; }
            if (hit) [cur removeObject:hit]; else [cur addObject:v];
            [ws setFilter:key value:cur.count ? cur : nil];
            if (keepOpen) { x.state = hit ? UIMenuElementStateOff : UIMenuElementStateOn; [ws refreshChengseMenu]; }
        }];
        a.state = on ? UIMenuElementStateOn : UIMenuElementStateOff;
        if (keepOpen) ZZKeepMenuOpen(a);
        [acts addObject:a];
    }
    if (!all.count) [acts addObject:[UIAction actionWithTitle:@"暂无数据（先搜索/爬取）" image:nil identifier:nil handler:^(__unused UIAction *x) {}]];
    UIAction *clr = [UIAction actionWithTitle:@"不限" image:[UIImage systemImageNamed:@"xmark.circle"] identifier:nil handler:^(__unused UIAction *x) {
        [ws setFilter:key value:nil];
        if (keepOpen) [ws refreshChengseMenu];
    }];
    if (keepOpen) ZZKeepMenuOpen(clr);
    UIMenu *vm = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:acts];
    return [UIMenu menuWithTitle:title children:@[[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[clr]], vm]];
}

- (UIMenu *)numberMenu:(NSString *)title key:(NSString *)key values:(NSArray<NSNumber *> *)vals format:(NSString *)fmt askTitle:(NSString *)askTitle {
    __weak typeof(self) ws = self;
    NSInteger cur = [[ZZStore shared].filters[key] integerValue];
    NSMutableArray *acts = [NSMutableArray array];
    [acts addObject:[UIAction actionWithTitle:@"不限" image:[UIImage systemImageNamed:@"xmark.circle"] identifier:nil handler:^(__unused UIAction *x) { [ws setFilter:key value:nil]; }]];
    for (NSNumber *n in vals) {
        UIAction *a = [UIAction actionWithTitle:[NSString stringWithFormat:fmt, (long)n.integerValue] image:nil identifier:nil handler:^(__unused UIAction *x) { [ws setFilter:key value:n]; }];
        a.state = cur == n.integerValue ? UIMenuElementStateOn : UIMenuElementStateOff;
        [acts addObject:a];
    }
    [acts addObject:[UIAction actionWithTitle:@"自定义…" image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(__unused UIAction *x) { [ws askNumber:askTitle key:key]; }]];
    return [UIMenu menuWithTitle:title children:acts];
}

- (void)askNumber:(NSString *)title key:(NSString *)key {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.keyboardType = UIKeyboardTypeNumberPad; }];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        NSInteger v = [ac.textFields.firstObject.text integerValue];
        [ws setFilter:key value:v > 0 ? @(v) : nil];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (UIMenu *)iosMenu {
    __weak typeof(self) ws = self;
    ZZStore *st = [ZZStore shared];
    NSMutableArray *acts = [NSMutableArray array];
    [acts addObject:[UIAction actionWithTitle:@"不限" image:[UIImage systemImageNamed:@"xmark.circle"] identifier:nil handler:^(__unused UIAction *x) {
        [[ZZStore shared].filters removeObjectForKey:@"iosMin"]; [ws setFilter:@"iosMax" value:nil];
    }]];
    [acts addObject:[UIAction actionWithTitle:@"设置范围…" image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil handler:^(__unused UIAction *x) { [ws askIOS]; }]];
    NSMutableOrderedSet *majors = [NSMutableOrderedSet orderedSet];
    for (NSString *v in [st distinctValues:@"iosVer"]) [majors addObject:@([v integerValue])];
    for (NSNumber *m in [[majors array] sortedArrayUsingSelector:@selector(compare:)]) {
        [acts addObject:[UIAction actionWithTitle:[NSString stringWithFormat:@"仅 iOS %@.x", m] image:nil identifier:nil handler:^(__unused UIAction *x) {
            [ZZStore shared].filters[@"iosMin"] = [NSString stringWithFormat:@"%@.0", m];
            [ws setFilter:@"iosMax" value:[NSString stringWithFormat:@"%@.99.99", m]];
        }]];
    }
    UIAction *known = [UIAction actionWithTitle:@"只看已知iOS" image:nil identifier:nil handler:^(__unused UIAction *x) {
        [ws setFilter:@"iosKnownOnly" value:[[ZZStore shared].filters[@"iosKnownOnly"] boolValue] ? nil : @YES];
    }];
    known.state = [st.filters[@"iosKnownOnly"] boolValue] ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIMenu *opts = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[known]];
    NSInteger h = [st hits:@"ios"];
    NSString *t = [NSString stringWithFormat:@"iOS 版本（已知 %ld / %lu 条；范围只作用于已知 iOS 的商品）", (long)h, (unsigned long)st.items.count];
    return [UIMenu menuWithTitle:t children:@[[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:acts], opts]];
}

- (void)askIOS {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"iOS 版本范围" message:@"留空表示不限，例如 26.0 – 27.0.1" preferredStyle:UIAlertControllerStyleAlert];
    NSDictionary *f = [ZZStore shared].filters;
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.keyboardType = UIKeyboardTypeDecimalPad; tf.placeholder = @"最低 如 26.0"; tf.text = f[@"iosMin"]; }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.keyboardType = UIKeyboardTypeDecimalPad; tf.placeholder = @"最高 如 27.0.1"; tf.text = f[@"iosMax"]; }];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        NSCharacterSet *w = [NSCharacterSet whitespaceCharacterSet];
        NSString *mn = [ac.textFields[0].text stringByTrimmingCharactersInSet:w], *mx = [ac.textFields[1].text stringByTrimmingCharactersInSet:w];
        if (mn.length) [ZZStore shared].filters[@"iosMin"] = mn; else [[ZZStore shared].filters removeObjectForKey:@"iosMin"];
        [ws setFilter:@"iosMax" value:mx.length ? mx : nil];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (UIMenu *)sortMenu {
    __weak typeof(self) ws = self;
    NSInteger cur = ZZSortCurrent();
    BOOL hasAct = [[ZZStore shared] hits:@"activation"] > 0;
    NSMutableArray *acts = [NSMutableArray array];
    for (NSInteger k = 0; k < ZZSortCount; k++) {
        if (k == ZZSortActivationDesc && !hasAct) continue;
        UIAction *a = [UIAction actionWithTitle:ZZSortMenuTitle(k) image:nil identifier:nil handler:^(__unused UIAction *x) { [ws setSort:k]; }];
        a.state = cur == k ? UIMenuElementStateOn : UIMenuElementStateOff;
        [acts addObject:a];
    }
    return [UIMenu menuWithTitle:@"排序（缺少该信息的商品排在最后）" children:acts];
}

- (void)setSort:(NSInteger)k {
    if (k <= 0 || k >= ZZSortCount) [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"zzg_sort"];
    else [[NSUserDefaults standardUserDefaults] setInteger:k forKey:@"zzg_sort"];
    [self reloadAll];
    if (_rows.count) [_table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0] atScrollPosition:UITableViewScrollPositionTop animated:NO];
}

static NSString *ZZSelText(NSArray *sel) {
    if (!sel.count) return nil;
    if (sel.count == 1) return sel[0];
    return [NSString stringWithFormat:@"%@ 等%lu项", sel[0], (unsigned long)sel.count];
}

- (void)rebuildFilters {
    _filtersDirty = NO;
    for (UIView *v in [_flow.subviews copy]) [v removeFromSuperview];
    ZZStore *st = [ZZStore shared];
    NSDictionary *f = st.filters;
    BOOL hasItems = st.items.count > 0;

    // 0.0-8: no 机型 chip — the search keyword (red title) is the model
    NSArray *caps = f[@"caps"];
    BOOL capND = hasItems && [st hits:@"capacity"] == 0;
    [_flow addSubview:[self chip:@"容量" value:ZZSelText(caps) active:caps.count > 0 && !capND noData:capND menu:[self multiMenu:@"容量" field:@"capacity" key:@"caps"] action:NULL]];


    NSString *mn = f[@"iosMin"], *mx = f[@"iosMax"];
    BOOL iosND = hasItems && [st hits:@"ios"] == 0;
    NSString *iv = nil;
    if (mn.length || mx.length) iv = [NSString stringWithFormat:@"%@–%@", mn.length ? mn : @"", mx.length ? mx : @""];
    if ([f[@"iosKnownOnly"] boolValue]) iv = iv ? [iv stringByAppendingString:@" 已知"] : @"已知";
    UIView *iosB = [self chip:@"iOS" value:iv active:iv != nil && !iosND noData:iosND menu:[self iosMenu] action:NULL];
    [_flow addSubview:iosB];

    NSInteger bm = [f[@"batteryMin"] integerValue];
    BOOL batND = hasItems && [st hits:@"battery"] == 0;
    [_flow addSubview:[self chip:@"电池健康" value:bm ? [NSString stringWithFormat:@"电池≥%ld%%", (long)bm] : nil active:bm > 0 && !batND noData:batND
                            menu:[self numberMenu:@"电池健康下限（无此信息的商品不受影响）" key:@"batteryMin" values:@[@80, @85, @90, @95] format:@"≥ %ld%%" askTitle:@"电池健康下限 %"] action:NULL]];

    NSInteger cm = [f[@"chargeMax"] integerValue];
    BOOL chND = hasItems && [st hits:@"charge"] == 0;
    [_flow addSubview:[self chip:@"充电" value:cm ? [NSString stringWithFormat:@"充电≤%ld次", (long)cm] : nil active:cm > 0 && !chND noData:chND
                            menu:[self numberMenu:@"充电次数上限（无此信息的商品不受影响）" key:@"chargeMax" values:@[@100, @200, @300, @400, @500, @800] format:@"≤ %ld 次" askTitle:@"充电次数上限"] action:NULL]];

    // 成色: real multi-select once any item has 成色 (0.0-5: filled from waresshow/moreInfo when it carries a grade); else grey 无数据. 功能 chip removed in 0.0-3.
    NSArray *cs = f[@"chengse"];
    BOOL csND = hasItems && [st hits:@"chengse"] == 0;
    UIView *csBox = [self chip:@"成色" value:ZZSelText(cs) active:cs.count > 0 && !csND noData:csND menu:[self multiMenu:@"成色" field:@"chengse" key:@"chengse"] action:NULL buttonClass:[ZZMenuChipButton class]];
    [_flow addSubview:csBox];
    // 0.0-9: track the 成色 button's menu open/close; on close, apply the chip refresh deferred while it was open
    _csBtn = nil; _csMenuOpen = NO;
    for (UIView *v in csBox.subviews) if ([v isKindOfClass:[ZZMenuChipButton class]]) {
        ZZMenuChipButton *mb = (ZZMenuChipButton *)v;
        _csBtn = mb;
        __weak typeof(self) ws = self;
        mb.zzMenuWillOpen = ^{
            __strong typeof(ws) ss = ws; if (!ss) return;
            ss->_csMenuOpen = YES; ss->_csMenuOpenAt = [NSDate timeIntervalSinceReferenceDate];
        };
        mb.zzMenuWillClose = ^(id<UIContextMenuInteractionAnimating> animator) {
            __strong typeof(ws) ss = ws; if (!ss) return;
            ss->_csMenuOpen = NO;
            if (!ss->_filtersDirty) return;
            void (^apply)(void) = ^{
                __strong typeof(ws) s2 = ws; if (!s2 || s2->_csMenuOpen || !s2->_filtersDirty) return;
                s2->_filtersDirty = NO; [s2 rebuildFilters]; s2->_filtersBuiltAt = [NSDate timeIntervalSinceReferenceDate];
            };
            if (animator) [animator addCompletion:apply]; else dispatch_async(dispatch_get_main_queue(), apply);
        };
    }

    // 0.0-7: 仅国行 chip removed (stored key dropped at launch). 颜色 stays last.
    NSArray *colors = f[@"colors"];
    BOOL colorND = hasItems && [st hits:@"color"] == 0;
    [_flow addSubview:[self chip:@"颜色" value:ZZSelText(colors) active:colors.count > 0 && !colorND noData:colorND menu:[self multiMenu:@"颜色" field:@"color" key:@"colors"] action:NULL]];
    // 0.0-8: 排序 last — re-sorts the displayed (filtered) list; value shows the current sort, 综合 = default order
    NSInteger sk = ZZSortCurrent();
    [_flow addSubview:[self chip:@"排序" value:ZZSortChipValue(sk) active:sk != ZZSortDefault noData:NO menu:[self sortMenu] action:NULL]];
    [_flow setNeedsLayout];
    [_flow invalidateIntrinsicContentSize];
    // 0.0-7 diag: what each chip shows and how wide it is (flow width decides the rows)
    @try {
        CGFloat W = _flow.bounds.size.width, x = 0; NSInteger rows = _flow.subviews.count ? 1 : 0;
        NSMutableArray *parts = [NSMutableArray array];
        for (UIView *box in _flow.subviews) {
            CGFloat w = box.bounds.size.width;
            if (W > 1 && x > 0 && x + w > W) { rows++; x = 0; }
            x += w + _flow.spacing;
            UIButton *b = nil; for (UIView *v in box.subviews) if ([v isKindOfClass:[UIButton class]]) b = (UIButton *)v;
            NSString *t = b.configuration.attributedTitle.string ?: @"?";
            [parts addObject:[NSString stringWithFormat:@"「%@」%.0fpt%@", t, w, (W > 1 && w > W) ? @"(超宽截断)" : @""]];
        }
        [ZZPanel shared].chipLayoutNote = [NSString stringWithFormat:@"流宽=%.0fpt 行数≈%ld 选中只显示值/未选显示类别/宽度随内容(无140pt上限): %@", W, (long)rows, [parts componentsJoinedByString:@" "]];
    } @catch (__unused NSException *e) {}
}

#pragma mark actions

- (void)onSeg { [self setFilter:@"kind" value:_seg.selectedIndex > 0 ? @(_seg.selectedIndex) : nil]; }
- (void)onClose { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)onCrawl {
    ZZCrawler *c = [ZZCrawler shared];
    if (c.running) [c pause:@"已暂停"];
    else { BOOL inc = c.atEnd; [c start]; if (c.running && inc) [[ZZPanel shared] toast:@"检查上新…" success:YES]; }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [self reloadAll];
}
// 0.0-7: ↺ = 重置 only (clears filters, keeps collected data); no 刷新 behaviour, no long-press
- (void)onReset { [[ZZStore shared] resetFilters]; [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"zzg_sort"]; _seg.selectedIndex = 0; [self reloadAll]; [[ZZPanel shared] toast:@"筛选与排序已重置" success:YES]; }
- (void)onClear {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"清除已收集的数据？" message:@"筛选条件和 iOS 详情缓存会保留" preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) {
        [[ZZCrawler shared] pause:@"已清除"]; [[ZZDetail shared] stopEnrich:nil]; [[ZZStore shared] clearAll];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}
#pragma mark table

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_rows.count; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    ZZCell *c = [tv dequeueReusableCellWithIdentifier:@"c" forIndexPath:ip];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    if (ip.row < (NSInteger)_rows.count) [c configure:_rows[(NSUInteger)ip.row]];
    return c;
}
@end

#pragma mark - floating button

@interface ZZFloatButton : UIView
@property (nonatomic, strong) UILabel *badge;
@end
@implementation ZZFloatButton
@end

@interface ZZPanel () <UIGestureRecognizerDelegate>
@end

@implementation ZZPanel {
    ZZFloatButton *_btn;
    __weak UIViewController *_current;
    __weak UIWindow *_gestureWindow;
}

+ (instancetype)shared {
    static ZZPanel *p; static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [ZZPanel new]; });
    return p;
}

- (instancetype)init {
    if ((self = [super init])) {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateBadge) name:ZZStoreChangedNote object:nil];
    }
    return self;
}

- (BOOL)isSearchListing:(UIViewController *)vc {
    NSString *kw = nil;
    @try {
        SEL sReq = sel_registerName("requestModel"), sKw = sel_registerName("keyword");
        if ([vc respondsToSelector:sReq]) {
            id rm = ((id (*)(id, SEL))objc_msgSend)(vc, sReq);
            if ([rm respondsToSelector:sKw]) kw = ((id (*)(id, SEL))objc_msgSend)(rm, sKw);
        }
    } @catch (__unused NSException *e) { kw = nil; }
    BOOL viaSearch = NO;
    Class sv = NSClassFromString(@"ZZSearchViewController");
    for (UIViewController *c in vc.navigationController.viewControllers) if (sv && [c isKindOfClass:sv]) { viaSearch = YES; break; }
    BOOL ok = ([kw isKindOfClass:[NSString class]] && kw.length) || viaSearch;
    [[ZZStore shared] oneShot:@"listing-vc" text:[NSString stringWithFormat:@"%@ parent=%@ keyword=%@ viaSearch=%d nav=%lu → %@",
        NSStringFromClass([vc class]), NSStringFromClass([vc.parentViewController class]), kw, viaSearch, (unsigned long)vc.navigationController.viewControllers.count, ok ? @"显示" : @"不显示"]];
    return ok;
}

- (void)listingAppeared:(UIViewController *)vc {
    if (![self isSearchListing:vc]) return;
    _current = vc;
    [ZZCrawler shared].listingVC = vc;
    UIWindow *w = vc.view.window;
    if (!w) return;
    [self ensureGesture:w];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"zzg_btn_hidden"]) return;
    [self showButtonIn:w];
}

- (void)listingDisappeared:(UIViewController *)vc {
    if (vc != _current) return;
    __weak UIViewController *wv = vc;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *v = wv;
        if (v && v == self->_current && v.view.window && v.presentedViewController == nil && !v.isMovingFromParentViewController && v.viewIfLoaded.window) {
            // still on screen (e.g. tab bounce) – keep
            return;
        }
        if (!v || v == self->_current) [self hideButton];
    });
}

- (void)ensureGesture:(UIWindow *)w {
    if (_gestureWindow == w) return;
    UITapGestureRecognizer *t = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onThreeFinger:)];
    t.numberOfTouchesRequired = 3; t.numberOfTapsRequired = 2;
    t.cancelsTouchesInView = NO; t.delaysTouchesEnded = NO; t.delegate = self;
    [w addGestureRecognizer:t];
    _gestureWindow = w;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o { return YES; }

- (void)onThreeFinger:(UITapGestureRecognizer *)t {
    if (t.state != UIGestureRecognizerStateRecognized) return;
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"zzg_btn_hidden"]) return;
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"zzg_btn_hidden"];
    UIViewController *v = _current;
    if (v.view.window) [self showButtonIn:v.view.window];
    [self toast:@"悬浮按钮已恢复" success:YES];
}

- (void)showButtonIn:(UIWindow *)w {
    if (!_btn) {
        _btn = [[ZZFloatButton alloc] initWithFrame:CGRectMake(0, 0, 54, 54)];
        UIView *glass = ZZMakeGlassView(27);
        glass.frame = _btn.bounds;
        [_btn addSubview:glass];
        _btn.layer.shadowColor = [UIColor blackColor].CGColor; _btn.layer.shadowOpacity = 0.18; _btn.layer.shadowRadius = 10; _btn.layer.shadowOffset = CGSizeMake(0, 4);
        UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"line.3.horizontal.decrease.circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold]]];
        iv.tintColor = [UIColor systemRedColor];
        iv.center = CGPointMake(27, 27);
        [_btn addSubview:iv];
        UILabel *b = [UILabel new];
        b.font = [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightBold];
        b.textColor = [UIColor whiteColor]; b.backgroundColor = [UIColor systemRedColor];
        b.textAlignment = NSTextAlignmentCenter; b.layer.cornerRadius = 8; b.layer.masksToBounds = YES; b.hidden = YES;
        [_btn addSubview:b]; _btn.badge = b;
        [_btn addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)]];
        [_btn addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)]];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLong:)];
        lp.minimumPressDuration = 0.45;
        [_btn addGestureRecognizer:lp];
    }
    if (_btn.superview != w) [w addSubview:_btn];
    [w bringSubviewToFront:_btn];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    CGFloat y = [ud objectForKey:@"zzg_btn_y"] ? [ud doubleForKey:@"zzg_btn_y"] : w.bounds.size.height * 0.62;
    BOOL left = [ud boolForKey:@"zzg_btn_left"];
    _btn.center = CGPointMake(left ? 0 : w.bounds.size.width, y);
    [self snap:NO];
    _btn.hidden = NO; _btn.alpha = 0;
    [UIView animateWithDuration:0.25 animations:^{ self->_btn.alpha = 1; }];
    [self updateBadge];
}

- (void)hideButton {
    if (!_btn.superview) return;
    [UIView animateWithDuration:0.2 animations:^{ self->_btn.alpha = 0; } completion:^(BOOL f) {
        if (self->_btn.alpha == 0) [self->_btn removeFromSuperview];
    }];
}

- (void)updateBadge {
    if (!_btn) return;
    NSUInteger n = [ZZStore shared].items.count;
    _btn.badge.hidden = n == 0;
    _btn.badge.text = n > 999 ? @"999+" : [NSString stringWithFormat:@"%lu", (unsigned long)n];
    CGFloat w = MAX(16, [_btn.badge.text sizeWithAttributes:@{NSFontAttributeName: _btn.badge.font}].width + 8);
    _btn.badge.frame = CGRectMake(54 - w + 4, -4, w, 16);
}

- (void)snap:(BOOL)animated {
    UIView *sv = _btn.superview;
    if (!sv) return;
    UIEdgeInsets sa = sv.safeAreaInsets;
    CGFloat W = sv.bounds.size.width, H = sv.bounds.size.height, r = 27, m = 10;
    BOOL left = _btn.center.x < W / 2;
    CGFloat y = MIN(MAX(_btn.center.y, sa.top + r + m), H - sa.bottom - r - m - 50);
    CGPoint p = CGPointMake(left ? sa.left + r + m : W - sa.right - r - m, y);
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:left forKey:@"zzg_btn_left"]; [ud setDouble:y forKey:@"zzg_btn_y"];
    if (animated) [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0.4 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_btn.center = p; } completion:nil];
    else _btn.center = p;
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIView *sv = _btn.superview;
    CGPoint t = [g translationInView:sv];
    _btn.center = CGPointMake(_btn.center.x + t.x, _btn.center.y + t.y);
    [g setTranslation:CGPointZero inView:sv];
    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) [self snap:YES];
}

- (UIViewController *)topVC {
    UIViewController *vc = _btn.window.rootViewController ?: _current.view.window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)onTap {
    UIViewController *top = [self topVC];
    if (!top || [top isKindOfClass:[ZZSheetVC class]]) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    ZZSheetVC *s = [ZZSheetVC new];
    s.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sp = s.sheetPresentationController;
    if (sp) {
        // custom detent (iOS 16+, resolved at runtime): sheet ≈ 0.66 of the screen tall, so its top sits ~1/3 down,
        // just below the host's 综合/价格/型号/筛选 bar. Fallback: medium.
        id custom = nil;
        Class D = [UISheetPresentationControllerDetent class];
        SEL sCustom = sel_registerName("customDetentWithIdentifier:resolver:");
        if ([(id)D respondsToSelector:sCustom]) {
            CGFloat screenH = (top.view.window ?: _btn.window).bounds.size.height;
            if (screenH < 100) screenH = [UIScreen mainScreen].bounds.size.height;
            CGFloat (^resolver)(id) = ^CGFloat(id ctx) {
                CGFloat maxV = screenH;
                SEL sMax = sel_registerName("maximumDetentValue");
                if ([ctx respondsToSelector:sMax]) maxV = ((CGFloat (*)(id, SEL))objc_msgSend)(ctx, sMax);
                return MIN(maxV, round(screenH * 0.66));
            };
            @try { custom = ((id (*)(id, SEL, id, id))objc_msgSend)((id)D, sCustom, @"zzg.third", resolver); } @catch (__unused NSException *e) { custom = nil; }
        }
        if (custom) {
            sp.detents = @[custom, [UISheetPresentationControllerDetent largeDetent]];
            sp.largestUndimmedDetentIdentifier = nil;   // 0.0-3: dimmed → tap outside dismisses
            sp.selectedDetentIdentifier = @"zzg.third";
        } else {
            sp.detents = @[[UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent]];
            sp.largestUndimmedDetentIdentifier = nil;
        }
        sp.prefersGrabberVisible = YES;
        sp.prefersScrollingExpandsWhenScrolledToEdge = NO;
    }
    [top presentViewController:s animated:YES completion:nil];
}

- (void)onLong:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    ZZStore *st = [ZZStore shared];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"ZZGlow %@", ZZG_VERSION] message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"诊断模式：%@", st.diagOn ? @"开（点按关闭）" : @"关（点按开启）"] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        st.diagOn = !st.diagOn;
        [self toast:st.diagOn ? @"诊断模式已开启" : @"诊断模式已关闭" success:YES];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"导出诊断（复制 + diag_export.txt）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        ZZCopy([st exportDiag], @"诊断已复制，并写入 ZZGlow/diag_export.txt");
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"清除诊断（日志 + 详情转储）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        [st clearDiag];
        [self toast:@"诊断已清除" success:YES];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"清除缓存（cache.json + 已收集数据）" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) {
        [[ZZCrawler shared] pause:@"已清除缓存"]; [[ZZDetail shared] stopEnrich:nil];
        [st clearCache];
        [self toast:@"缓存已清除" success:YES];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"隐藏悬浮按钮" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) {
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"zzg_btn_hidden"];
        [self hideButton];
        [self toast:@"已隐藏 · 三指双击任意处恢复" success:YES];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = _btn;
    ac.popoverPresentationController.sourceRect = _btn.bounds;
    [[self topVC] presentViewController:ac animated:YES completion:nil];
}


#pragma mark open item (in-app only, never Safari)

// Grounded (build 1861): the listing cell tap -[ZZListingAprilViewController p_listingCellDidSelectedGoodsWithData:indexPath:countsForGoodsMatchReveal:]
// does [[ZZRouterMan sharedInstance] openURL:[model.jumpUrl toURL] fromSource:1] (0x100d32360–0x100d323a8). openURL:fromSource: is
// B32@0:8@16q24 and its body calls -absoluteString on arg 1, i.e. it takes an NSURL — 0.0-2 passed an NSString (→ NSInvalidArgumentException).
// Fallback grounded at -[ZZListingHostAprilViewController p_showPriceMarketWithItem:] (0x10034d05c): [[ModuleWebView.ZZWebViewController alloc] initWithUrl:<NSString>].
- (UINavigationController *)hostNav {
    UINavigationController *nav = _current.navigationController;
    if (nav.view.window) return nav;
    UIViewController *vc = _current.view.window.rootViewController ?: _btn.window.rootViewController;
    while (vc) {
        if (vc.presentedViewController && ![vc.presentedViewController isKindOfClass:[UIAlertController class]] && ![NSStringFromClass([vc.presentedViewController class]) hasPrefix:@"ZZSheet"]) { vc = vc.presentedViewController; continue; }
        if ([vc isKindOfClass:[UITabBarController class]]) { vc = ((UITabBarController *)vc).selectedViewController; continue; }
        if ([vc isKindOfClass:[UINavigationController class]]) return (UINavigationController *)vc;
        return vc.navigationController;
    }
    return nav;
}

- (void)noteOpen:(NSString *)line {
    static NSInteger n = 0;
    n++;
    [[ZZStore shared] log:@"open: %@", line];
    if (n <= 6) [[ZZStore shared] oneShot:[NSString stringWithFormat:@"open-path-%ld", (long)n] text:line];
}

- (void)openItem:(ZZItem *)it fromSheet:(UIViewController *)sheet {
    if (!it) return;
    NSString *jump = it.jumpUrl.length ? it.jumpUrl : nil;
    if (!jump && it.infoId.length) {
        jump = [NSString stringWithFormat:@"zhuanzhuan://jump/core/infoDetail/jump?infoId=%@", it.infoId];
        if (it.metric.length) {
            NSString *m = [it.metric stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet alphanumericCharacterSet]];
            if (m) jump = [jump stringByAppendingFormat:@"&metric=%@", m];
        }
    }
    NSURL *url = nil;
    if (jump) {
        @try {
            SEL sTo = sel_registerName("toURL");                 // host NSString category used by the cell tap
            if ([jump respondsToSelector:sTo]) { id u = ((id (*)(id, SEL))objc_msgSend)(jump, sTo); if ([u isKindOfClass:[NSURL class]]) url = u; }
        } @catch (__unused NSException *e) { url = nil; }
        if (!url) url = [NSURL URLWithString:jump];
        if (!url) url = [NSURL URLWithString:[jump stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]]];
    }
    Class R = NSClassFromString(@"ZZRouterMan");
    SEL sShared = sel_registerName("sharedInstance"), sOpen = sel_registerName("openURL:fromSource:");
    id man = nil;
    @try { if (R && [(id)R respondsToSelector:sShared]) man = ((id (*)(id, SEL))objc_msgSend)((id)R, sShared); } @catch (__unused NSException *e) { man = nil; }
    BOOL routerOK = url && man && [man respondsToSelector:sOpen];
    Class W = NSClassFromString(@"_TtC13ModuleWebView19ZZWebViewController");
    SEL sInit = sel_registerName("initWithUrl:");
    NSString *web = it.webLink;
    UINavigationController *nav = [self hostNav];
    BOOL webOK = W && [W instancesRespondToSelector:sInit] && web.length && nav;
    if (!routerOK && !webOK) {
        [self noteOpen:[NSString stringWithFormat:@"infoId=%@ 无可用路径 router=%d web=%d nav=%@ → 打开失败（面板保持）", it.infoId, routerOK, webOK, NSStringFromClass([nav class])]];
        [self toast:@"打开失败" success:NO];
        return;
    }
    void (^go)(void) = ^{
        BOOL ok = NO;
        NSString *path = nil;
        if (routerOK) {
            @try {
                ok = ((BOOL (*)(id, SEL, id, long long))objc_msgSend)(man, sOpen, url, 1);
                path = [NSString stringWithFormat:@"router openURL:%@ fromSource:1 → %d", url.absoluteString.length > 200 ? [url.absoluteString substringToIndex:200] : url.absoluteString, ok];
            } @catch (NSException *e) { ok = NO; path = [NSString stringWithFormat:@"router 异常 %@ %@", e.name, e.reason.length > 120 ? [e.reason substringToIndex:120] : (e.reason ?: @"")]; }
        }
        if (!ok && webOK) {
            UINavigationController *n2 = [self hostNav] ?: nav;
            @try {
                id vc = ((id (*)(id, SEL, id))objc_msgSend)([W alloc], sInit, web);
                if ([vc isKindOfClass:[UIViewController class]] && n2) { [n2 pushViewController:vc animated:YES]; ok = YES; }
                path = [NSString stringWithFormat:@"%@%@ZZWebViewController initWithUrl: push → %d (nav=%@)", path ?: @"", path ? @" ; " : @"", ok, NSStringFromClass([n2 class])];
            } @catch (NSException *e) { ok = NO; path = [NSString stringWithFormat:@"%@ ; web 异常 %@", path ?: @"", e.name]; }
        }
        [self noteOpen:[NSString stringWithFormat:@"infoId=%@ %@", it.infoId, path ?: @"-"]];
        if (!ok) [self toast:@"打开失败" success:NO];
    };
    if (sheet && sheet.presentingViewController) [sheet dismissViewControllerAnimated:YES completion:go];
    else go();
}

- (NSArray<NSString *> *)priorityInfoIds {
    ZZSheetVC *s = gZZSheet;
    if (s && s.isViewLoaded) return [s priorityIds];
    NSMutableArray *a = [NSMutableArray array];
    for (ZZItem *it in [[ZZStore shared] filteredItems]) if (it.infoId.length) [a addObject:it.infoId];
    return a;
}

- (void)reloadIfVisible { [[NSNotificationCenter defaultCenter] postNotificationName:ZZStoreChangedNote object:nil]; }

#pragma mark toast

- (void)toast:(NSString *)text success:(BOOL)ok {
    UIWindow *w = _btn.window ?: _current.view.window;
    if (!w) {
        for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *x in ((UIWindowScene *)sc).windows) if (x.isKeyWindow) { w = x; break; }
        }
    }
    if (!w) return;
    ZZHaptic(ok);
    UIView *cap = [UIView new];
    UIView *glass = ZZMakeGlassView(20);
    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:ok ? @"checkmark.circle.fill" : @"exclamationmark.circle.fill"]];
    iv.tintColor = ok ? [UIColor systemGreenColor] : [UIColor systemOrangeColor];
    UILabel *l = [UILabel new]; l.text = text; l.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    CGFloat tw = MIN([text sizeWithAttributes:@{NSFontAttributeName: l.font}].width, w.bounds.size.width - 100);
    CGFloat W = tw + 58, H = 40;
    cap.frame = CGRectMake((w.bounds.size.width - W) / 2, w.safeAreaInsets.top + 8, W, H);
    glass.frame = cap.bounds;
    iv.frame = CGRectMake(14, 10, 20, 20);
    l.frame = CGRectMake(42, 0, tw, H);
    [cap addSubview:glass]; [cap addSubview:iv]; [cap addSubview:l];
    cap.layer.shadowColor = [UIColor blackColor].CGColor; cap.layer.shadowOpacity = 0.15; cap.layer.shadowRadius = 12;
    cap.userInteractionEnabled = NO;
    [w addSubview:cap];
    cap.transform = CGAffineTransformMakeTranslation(0, -70); cap.alpha = 0;
    [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:0 animations:^{
        cap.transform = CGAffineTransformIdentity; cap.alpha = 1;
    } completion:^(BOOL f) {
        [UIView animateWithDuration:0.3 delay:1.4 options:0 animations:^{ cap.alpha = 0; cap.transform = CGAffineTransformMakeTranslation(0, -30); } completion:^(BOOL f2) { [cap removeFromSuperview]; }];
    }];
}
@end
