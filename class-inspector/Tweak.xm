#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// ClassInspector v2.0 - universal, no app-specific class names.
// v2.0 rebuild: NO separate UIWindow at all.
// v1.0/v1.1 used their own UIWindow (initWithFrame, then
// initWithWindowScene). In Douyin (and Zuiyou) that window renders
// as a blank black/white square and its content never shows, and
// tapping it opens a blank box too. The fix is to stop making
// windows: attach everything as a subview of the app's own key
// window, which is already in the scene and already rendering.
// Launch: index class NAMES only, on a background thread.
// Tap/search: dump methods/ivars/properties only for that one class.

// ---------- forward declarations ----------
static UIWindow *CIKeyWindow(void);
static UIViewController *CITopViewController(void);
static void CIStartIndexing(void);
static NSString *CIDumpClass(Class cls);
static void CIShowInspector(void);
static void CIHideInspector(void);
static void CIEnterPickMode(void);
static void CIExitPickMode(void);
static void CIShowDetailForClassName(NSString *name);
static void CIShowDetailForStack(NSArray<NSString *> *names, NSString *viewInfo);
static NSArray<NSString *> *CIStackAtPoint(CGPoint ptInKey);
static void CISetupFloatButton(void);
static void CIAttachFloatButton(void);

// ---------- state ----------
static NSMutableArray<NSString *> *ciAllClassNames = nil;
static NSMutableDictionary<NSString *, NSString *> *ciDumpCache = nil;
static UIView *ciFloatView = nil;
static UIView *ciInspectorView = nil;
static UIView *ciDetailView = nil;
static UIView *ciPickView = nil;
static UIView *ciPickPointer = nil;
static UILabel *ciPickTooltip = nil;
static UIButton *ciPickInspectBtn = nil;
static NSArray<NSString *> *ciPickStack = nil;
static UIView *ciHighlightView = nil;
static BOOL ciIndexingDone = NO;
static BOOL ciExportingAll = NO;
static id ciHelper = nil;
static int ciFloatRetryCount = 0;

// ---------- helpers ----------
static UIWindow *CIKeyWindow(void) {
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

static UIViewController *CITopViewController(void) {
    UIViewController *vc = CIKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        vc = ((UINavigationController *)vc).visibleViewController;
    }
    return vc;
}

static NSString *CITypeString(const char *enc) {
    if (!enc) return @"?";
    NSString *s = [NSString stringWithUTF8String:enc];
    return s ? s : @"?";
}

// All views stacked at a point in the key window, topmost first:
// the hit-tested view plus every ancestor up to the key window,
// skipping our own overlays. Distinct class names only.
static NSArray<NSString *> *CIStackAtPoint(CGPoint ptInKey) {
    UIWindow *key = CIKeyWindow();
    if (!key) return @[];
    UIView *hit = [key hitTest:ptInKey withEvent:nil];
    if (!hit) return @[];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    UIView *v = hit;
    while (v && v != key) {
        if (v != ciPickView && v != ciFloatView && v != ciHighlightView
            && ![v isDescendantOfView:ciPickView] && ![v isDescendantOfView:ciFloatView]) {
            NSString *n = NSStringFromClass([v class]);
            if (n.length > 0 && ![names containsObject:n]) [names addObject:n];
        }
        v = v.superview;
    }
    return [names copy];
}

// iOS 27 liquid glass card: system material blur (not ultra-thin,
// so text stays readable), white border, soft shadow. The blur
// view goes in first, content is added on top of it.
static UIView *CIGlassCard(CGRect frame) {
    UIView *card = [[UIView alloc] initWithFrame:frame];
    card.backgroundColor = [UIColor clearColor];
    card.layer.cornerRadius = 16;
    card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
    card.layer.borderWidth = 1;
    card.layer.shadowColor = [UIColor blackColor].CGColor;
    card.layer.shadowOpacity = 0.25;
    card.layer.shadowRadius = 12;
    card.layer.shadowOffset = CGSizeMake(0, 4);
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    glass.frame = card.bounds;
    glass.layer.cornerRadius = 16;
    glass.clipsToBounds = YES;
    glass.userInteractionEnabled = NO;
    [card addSubview:glass];
    return card;
}

static void CIStartIndexing(void) {
    if (ciIndexingDone) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        unsigned int count = 0;
        Class *list = objc_copyClassList(&count);
        if (!list) return;
        NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:count];
        for (unsigned int i = 0; i < count; i++) {
            const char *n = class_getName(list[i]);
            if (n) [names addObject:[NSString stringWithUTF8String:n]];
        }
        free(list);
        [names sortUsingSelector:@selector(compare:)];
        dispatch_async(dispatch_get_main_queue(), ^{
            ciAllClassNames = names;
            ciIndexingDone = YES;
            [[NSNotificationCenter defaultCenter] postNotificationName:@"CIClassIndexDone" object:nil];
        });
    });
}

static NSString *CIDumpClass(Class cls) {
    if (!cls) return @"(no class)";
    NSString *name = NSStringFromClass(cls);
    NSString *cached = ciDumpCache[name];
    if (cached) return cached;
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"@interface %@ : %@\n\n", name, NSStringFromClass(class_getSuperclass(cls)) ?: @"NSObject"];
    unsigned int pc = 0;
    Protocol * __unsafe_unretained *protos = class_copyProtocolList(cls, &pc);
    if (pc > 0) {
        [out appendString:@"// Protocols\n"];
        for (unsigned int i = 0; i < pc; i++) [out appendFormat:@"- %@\n", [NSString stringWithUTF8String:protocol_getName(protos[i])]];
        [out appendString:@"\n"];
    }
    if (protos) free(protos);
    unsigned int ivc = 0;
    Ivar *ivars = class_copyIvarList(cls, &ivc);
    if (ivc > 0) {
        [out appendString:@"// Ivars\n"];
        for (unsigned int i = 0; i < ivc; i++) {
            [out appendFormat:@"%@ %@;\n", CITypeString(ivar_getTypeEncoding(ivars[i])), [NSString stringWithUTF8String:ivar_getName(ivars[i])]];
        }
        [out appendString:@"\n"];
    }
    if (ivars) free(ivars);
    unsigned int prc = 0;
    objc_property_t *props = class_copyPropertyList(cls, &prc);
    if (prc > 0) {
        [out appendString:@"// Properties\n"];
        for (unsigned int i = 0; i < prc; i++) {
            [out appendFormat:@"@property %@ %@;\n", CITypeString(property_getAttributes(props[i])), [NSString stringWithUTF8String:property_getName(props[i])]];
        }
        [out appendString:@"\n"];
    }
    if (props) free(props);
    unsigned int mc = 0;
    Method *methods = class_copyMethodList(cls, &mc);
    if (mc > 0) {
        [out appendString:@"// Instance methods\n"];
        for (unsigned int i = 0; i < mc; i++) {
            [out appendFormat:@"- %@  %@\n", [NSString stringWithUTF8String:sel_getName(method_getName(methods[i]))], CITypeString(method_getTypeEncoding(methods[i]))];
        }
        [out appendString:@"\n"];
    }
    if (methods) free(methods);
    unsigned int cmc = 0;
    Method *cmethods = class_copyMethodList(object_getClass(cls), &cmc);
    if (cmc > 0) {
        [out appendString:@"// Class methods\n"];
        for (unsigned int i = 0; i < cmc; i++) {
            [out appendFormat:@"+ %@  %@\n", [NSString stringWithUTF8String:sel_getName(method_getName(cmethods[i]))], CITypeString(method_getTypeEncoding(cmethods[i]))];
        }
        [out appendString:@"\n"];
    }
    if (cmethods) free(cmethods);
    [out appendString:@"@end\n"];
    ciDumpCache[name] = [out copy];
    return ciDumpCache[name];
}

// ---------- detail overlay (a UIView on the key window) ----------
@interface CIDetailView : UIView
@property (nonatomic, copy) NSString *className;
@property (nonatomic, copy) NSArray<NSString *> *classNames;
@property (nonatomic, copy) NSString *viewInfo;
@property (nonatomic, strong) UITextView *textView;
- (instancetype)initWithClassName:(NSString *)name viewInfo:(NSString *)info frame:(CGRect)frame;
- (instancetype)initWithClassNames:(NSArray<NSString *> *)names viewInfo:(NSString *)info frame:(CGRect)frame;
@end

@implementation CIDetailView
- (instancetype)initWithClassName:(NSString *)name viewInfo:(NSString *)info frame:(CGRect)frame {
    return [self initWithClassNames:name.length > 0 ? @[name] : @[] viewInfo:info frame:frame];
}
- (instancetype)initWithClassNames:(NSArray<NSString *> *)names viewInfo:(NSString *)info frame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _classNames = [names copy];
        _className = names.count > 0 ? names[0] : @"";
        _viewInfo = [info copy];
        NSString *titleText = names.count > 1 ? [NSString stringWithFormat:@"%@ 等 %lu 个", names[0], (unsigned long)names.count] : (_className ?: @"");
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
        UIView *card = CIGlassCard(CGRectMake(16, 80, frame.size.width - 32, frame.size.height - 160));
        [self addSubview:card];
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, card.bounds.size.width - 186, 30)];
        title.text = titleText;
        title.font = [UIFont boldSystemFontOfSize:15];
        [card addSubview:title];
        UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
        [close setTitle:@"关闭" forState:UIControlStateNormal];
        close.frame = CGRectMake(card.bounds.size.width - 174, 8, 52, 30);
        [close addTarget:ciHelper action:@selector(detailClose) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:close];
        UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [copyBtn setTitle:@"复制" forState:UIControlStateNormal];
        copyBtn.frame = CGRectMake(card.bounds.size.width - 118, 8, 52, 30);
        [copyBtn addTarget:ciHelper action:@selector(detailCopy) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:copyBtn];
        UIButton *exportBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [exportBtn setTitle:@"导出" forState:UIControlStateNormal];
        exportBtn.frame = CGRectMake(card.bounds.size.width - 62, 8, 52, 30);
        [exportBtn addTarget:ciHelper action:@selector(detailExport) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:exportBtn];
        self.textView = [[UITextView alloc] initWithFrame:CGRectMake(8, 44, card.bounds.size.width - 16, card.bounds.size.height - 52)];
        self.textView.editable = NO;
        self.textView.backgroundColor = [UIColor clearColor];
        self.textView.textColor = [UIColor labelColor];
        self.textView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
        self.textView.text = @"正在加载…";
        [card addSubview:self.textView];
        NSString *infoCopy = [info copy];
        NSArray<NSString *> *namesCopy = [names copy];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSMutableString *all = [NSMutableString string];
            for (NSString *n in namesCopy) {
                if (all.length > 0) [all appendFormat:@"\n// ===== %@ =====\n\n", n];
                [all appendString:CIDumpClass(NSClassFromString(n))];
            }
            NSString *full = infoCopy.length > 0 ? [NSString stringWithFormat:@"%@\n\n%@", infoCopy, all] : [all copy];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.textView.text = full;
            });
        });
    }
    return self;
}
@end

// ---------- inspector overlay (a UIView on the key window) ----------
@interface CIInspectorView : UIView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSString *> *filtered;
@property (nonatomic, strong) UIButton *exportAllBtn;
- (void)ciSearchChanged;
- (void)ciIndexDone;
- (void)ciSetExporting:(BOOL)exporting;
@end

@implementation CIInspectorView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
        UIView *card = CIGlassCard(CGRectMake(16, 80, frame.size.width - 32, frame.size.height - 160));
        [self addSubview:card];
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, 60, 30)];
        title.text = @"类名";
        title.font = [UIFont boldSystemFontOfSize:16];
        [card addSubview:title];
        UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
        [close setTitle:@"关闭" forState:UIControlStateNormal];
        close.frame = CGRectMake(card.bounds.size.width - 62, 8, 52, 30);
        [close addTarget:ciHelper action:@selector(inspectorClose) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:close];
        UIButton *pick = [UIButton buttonWithType:UIButtonTypeSystem];
        [pick setTitle:@"点选" forState:UIControlStateNormal];
        pick.frame = CGRectMake(card.bounds.size.width - 118, 8, 52, 30);
        [pick addTarget:ciHelper action:@selector(inspectorPick) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:pick];
        self.exportAllBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [self.exportAllBtn setTitle:@"导出全部" forState:UIControlStateNormal];
        self.exportAllBtn.frame = CGRectMake(card.bounds.size.width - 204, 8, 80, 30);
        [self.exportAllBtn addTarget:ciHelper action:@selector(inspectorExportAll) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:self.exportAllBtn];
        self.searchField = [[UITextField alloc] initWithFrame:CGRectMake(12, 44, card.bounds.size.width - 24, 36)];
        self.searchField.placeholder = @"搜类名，如 UIView";
        self.searchField.borderStyle = UITextBorderStyleNone;
        self.searchField.backgroundColor = [UIColor systemFillColor];
        self.searchField.layer.cornerRadius = 8;
        self.searchField.clipsToBounds = YES;
        self.searchField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 36)];
        self.searchField.leftViewMode = UITextFieldViewModeAlways;
        [self.searchField addTarget:self action:@selector(ciSearchChanged) forControlEvents:UIControlEventEditingChanged];
        [card addSubview:self.searchField];
        self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 88, card.bounds.size.width, card.bounds.size.height - 88) style:UITableViewStylePlain];
        self.tableView.backgroundColor = [UIColor clearColor];
        self.tableView.dataSource = self;
        self.tableView.delegate = self;
        [card addSubview:self.tableView];
        self.filtered = ciAllClassNames ?: @[];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(ciIndexDone) name:@"CIClassIndexDone" object:nil];
    }
    return self;
}
- (void)ciIndexDone {
    self.filtered = ciAllClassNames ?: @[];
    [self.tableView reloadData];
}
- (void)ciSetExporting:(BOOL)exporting {
    [self.exportAllBtn setTitle:exporting ? @"导出中…" : @"导出全部" forState:UIControlStateNormal];
    self.exportAllBtn.enabled = !exporting;
}
- (void)ciSearchChanged {
    NSString *text = self.searchField.text ?: @"";
    if (text.length == 0) {
        self.filtered = ciAllClassNames ?: @[];
    } else {
        NSPredicate *p = [NSPredicate predicateWithFormat:@"SELF CONTAINS[cd] %@", text];
        NSArray *all = [ciAllClassNames filteredArrayUsingPredicate:p];
        self.filtered = all.count > 500 ? [all subarrayWithRange:NSMakeRange(0, 500)] : all;
    }
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filtered.count > 0 ? self.filtered.count : 1;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *rid = @"ci";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid];
    if (self.filtered.count == 0) {
        cell.textLabel.text = ciIndexingDone ? @"没找到这个类" : @"正在索引类名…";
    } else {
        cell.textLabel.text = self.filtered[indexPath.row];
    }
    cell.backgroundColor = [UIColor clearColor];
    cell.contentView.backgroundColor = [UIColor clearColor];
    cell.textLabel.textColor = [UIColor labelColor];
    cell.textLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.filtered.count == 0) return;
    CIShowDetailForClassName(self.filtered[indexPath.row]);
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end

// ---------- helper: target for gestures / buttons ----------
@interface CIHelper : NSObject
- (void)floatTapped;
- (void)floatDragged:(UIPanGestureRecognizer *)pan;
- (void)pickTapped:(UITapGestureRecognizer *)tap;
- (void)pickPointerDragged:(UIPanGestureRecognizer *)pan;
- (void)pickInspectTapped;
- (void)pickDoneTapped;
- (void)inspectorClose;
- (void)inspectorPick;
- (void)inspectorExportAll;
- (void)pickUpdateAtPoint:(CGPoint)ptInKey;
- (void)detailClose;
- (void)detailCopy;
- (void)detailExport;
- (void)keyWindowChanged:(NSNotification *)note;
@end

@implementation CIHelper
- (void)floatTapped {
    if (ciPickView) { CIExitPickMode(); return; }
    if (ciInspectorView) { CIHideInspector(); return; }
    CIShowInspector();
}
- (void)floatDragged:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    if (!v) return;
    CGPoint t = [pan translationInView:v.superview];
    v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    [pan setTranslation:CGPointZero inView:v.superview];
}
- (void)pickTapped:(UITapGestureRecognizer *)tap {
    CGPoint pt = [tap locationInView:ciPickView];
    UIWindow *key = CIKeyWindow();
    if (!key || !ciPickView) { CIExitPickMode(); return; }
    CGPoint inKey = [key convertPoint:pt fromView:ciPickView];
    UIView *hit = [key hitTest:inKey withEvent:nil];
    if (!hit || hit == ciPickView || [hit isDescendantOfView:ciPickView] || hit == ciFloatView || [hit isDescendantOfView:ciFloatView]) { CIExitPickMode(); return; }
    NSMutableString *info = [NSMutableString string];
    [info appendFormat:@"View: %@\nFrame: %@\n", NSStringFromClass([hit class]), NSStringFromCGRect(hit.frame)];
    Class c = [hit class];
    [info appendString:@"Class chain: "];
    while (c) { [info appendFormat:@"%@ -> ", NSStringFromClass(c)]; c = class_getSuperclass(c); }
    [info appendString:@"nil\n"];
    UIResponder *r = hit;
    while (r && ![r isKindOfClass:[UIViewController class]]) r = r.nextResponder;
    if ([r isKindOfClass:[UIViewController class]]) {
        [info appendFormat:@"ViewController: %@\n", NSStringFromClass([r class])];
    }
    ciHighlightView = [[UIView alloc] initWithFrame:[key convertRect:hit.bounds fromView:hit]];
    ciHighlightView.layer.borderColor = [UIColor systemRedColor].CGColor;
    ciHighlightView.layer.borderWidth = 2;
    ciHighlightView.userInteractionEnabled = NO;
    [key addSubview:ciHighlightView];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [ciHighlightView removeFromSuperview];
        ciHighlightView = nil;
    });
    NSArray<NSString *> *stack = CIStackAtPoint(inKey);
    CIExitPickMode();
    if (stack.count == 0) return;
    CIShowDetailForStack(stack, [info copy]);
}
- (void)pickUpdateAtPoint:(CGPoint)ptInKey {
    NSArray<NSString *> *stack = CIStackAtPoint(ptInKey);
    ciPickStack = stack;
    NSString *top = stack.count > 0 ? stack[0] : @"没有控件";
    ciPickTooltip.text = stack.count > 1 ? [NSString stringWithFormat:@"%@ 等 %lu 个", top, (unsigned long)stack.count] : top;
    [ciPickTooltip sizeToFit];
    CGRect tf = ciPickTooltip.frame;
    tf.size.width += 16;
    tf.size.height = 28;
    tf.origin.x = MIN(MAX(ciPickPointer.center.x - tf.size.width / 2, 8), CIKeyWindow().bounds.size.width - tf.size.width - 8);
    tf.origin.y = MAX(ciPickPointer.center.y - 52, 60);
    ciPickTooltip.frame = tf;
    [ciPickInspectBtn setTitle:stack.count > 0 ? [NSString stringWithFormat:@"查看 (%lu)", (unsigned long)stack.count] : @"查看" forState:UIControlStateNormal];
}
- (void)pickPointerDragged:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    if (!v || !ciPickView) return;
    CGPoint t = [pan translationInView:ciPickView];
    v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    [pan setTranslation:CGPointZero inView:ciPickView];
    UIWindow *key = CIKeyWindow();
    if (!key) return;
    CGPoint inKey = [key convertPoint:v.center fromView:ciPickView];
    [self pickUpdateAtPoint:inKey];
}
- (void)pickInspectTapped {
    if (!ciPickStack || ciPickStack.count == 0) return;
    NSArray<NSString *> *stack = [ciPickStack copy];
    CIExitPickMode();
    CIShowDetailForStack(stack, nil);
}
- (void)pickDoneTapped {
    CIExitPickMode();
}
- (void)inspectorExportAll {
    if (ciExportingAll || !ciIndexingDone || ciAllClassNames.count == 0) return;
    ciExportingAll = YES;
    CIInspectorView *ins = (CIInspectorView *)ciInspectorView;
    if ([ins isKindOfClass:[CIInspectorView class]]) [ins ciSetExporting:YES];
    NSArray<NSString *> *names = [ciAllClassNames copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableString *all = [NSMutableString string];
        NSBundle *bundle = [NSBundle mainBundle];
        NSString *appName = bundle.infoDictionary[@"CFBundleDisplayName"] ?: bundle.infoDictionary[@"CFBundleName"] ?: @"";
        NSString *bundleID = bundle.bundleIdentifier ?: @"";
        NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"yyyy-MM-dd HH:mm";
        [all appendFormat:@"// ClassInspector 全部导出\n// App: %@ (%@)\n// 导出时间: %@\n// 类总数: %lu\n// 文件名: AllClasses.h（按类名排列，每类一段）\n\n", appName, bundleID, [fmt stringFromDate:[NSDate date]], (unsigned long)names.count];
        for (NSString *n in names) {
            [all appendFormat:@"// ===== %@ =====\n\n", n];
            [all appendString:CIDumpClass(NSClassFromString(n))];
            [all appendString:@"\n"];
        }
        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *docs = [[fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask] firstObject];
        NSURL *dir = [docs URLByAppendingPathComponent:@"ClassInspector"];
        [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *file = [dir URLByAppendingPathComponent:@"AllClasses.h"];
        [all writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            ciExportingAll = NO;
            CIInspectorView *ins2 = (CIInspectorView *)ciInspectorView;
            if ([ins2 isKindOfClass:[CIInspectorView class]]) [ins2 ciSetExporting:NO];
            UIViewController *top = CITopViewController();
            if (top) {
                UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
                [top presentViewController:sheet animated:YES completion:nil];
            }
        });
    });
}
- (void)inspectorClose {
    CIHideInspector();
}
- (void)inspectorPick {
    CIHideInspector();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(100 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        CIEnterPickMode();
    });
}
- (void)detailClose {
    [ciDetailView removeFromSuperview];
    ciDetailView = nil;
}
- (void)detailCopy {
    CIDetailView *d = (CIDetailView *)ciDetailView;
    if ([d isKindOfClass:[CIDetailView class]]) {
        [UIPasteboard generalPasteboard].string = d.textView.text;
    }
}
- (void)detailExport {
    CIDetailView *d = (CIDetailView *)ciDetailView;
    if (![d isKindOfClass:[CIDetailView class]]) return;
    NSString *name = d.className ?: @"Unknown";
    NSArray<NSString *> *names = d.classNames.count > 0 ? d.classNames : @[name];
    NSString *body = d.textView.text ?: @"";
    if (body.length == 0 || [body isEqualToString:@"正在加载…"]) return;
    // Header comment: file name is the class name, and the first
    // lines state class / app / time in plain words, so a .h file
    // sent to someone else is self-identifying. Stacked views
    // export under "<top>_stack.h" and list every class inside.
    NSBundle *bundle = [NSBundle mainBundle];
    NSString *appName = bundle.infoDictionary[@"CFBundleDisplayName"] ?: bundle.infoDictionary[@"CFBundleName"] ?: @"";
    NSString *bundleID = bundle.bundleIdentifier ?: @"";
    Class cls = NSClassFromString(name);
    NSString *superName = cls ? (NSStringFromClass(class_getSuperclass(cls)) ?: @"NSObject") : @"?";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd HH:mm";
    NSString *fileName = names.count > 1 ? [NSString stringWithFormat:@"%@_stack.h", name] : [NSString stringWithFormat:@"%@.h", name];
    NSString *classLine = names.count > 1 ? [NSString stringWithFormat:@"// 类名: %@（共 %lu 个，见下）\n// 叠加的类: %@\n", name, (unsigned long)names.count, [names componentsJoinedByString:@", "]] : [NSString stringWithFormat:@"// 类名: %@\n", name];
    NSString *header = [NSString stringWithFormat:@"// ClassInspector 导出\n%@// 父类: %@\n// App: %@ (%@)\n// 导出时间: %@\n// 文件名: %@\n\n", classLine, superName, appName, bundleID, [fmt stringFromDate:[NSDate date]], fileName];
    NSString *content = [header stringByAppendingString:body];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *docs = [[fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask] firstObject];
    NSURL *dir = [docs URLByAppendingPathComponent:@"ClassInspector"];
    [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *file = [dir URLByAppendingPathComponent:fileName];
    [content writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    UIViewController *top = CITopViewController();
    if (top) {
        UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
        [top presentViewController:sheet animated:YES completion:nil];
    } else {
        [UIPasteboard generalPasteboard].string = content;
    }
}
- (void)keyWindowChanged:(NSNotification *)note {
    CIAttachFloatButton();
}
@end

// ---------- show / pick / float (all on the key window) ----------
static void CIShowDetailForClassName(NSString *name) {
    Class cls = NSClassFromString(name);
    if (!cls) return;
    UIWindow *key = CIKeyWindow();
    if (!key) return;
    CIDetailView *v = [[CIDetailView alloc] initWithClassName:name viewInfo:nil frame:key.bounds];
    ciDetailView = v;
    [key addSubview:v];
    [key bringSubviewToFront:v];
    if (ciFloatView) [key bringSubviewToFront:ciFloatView];
}

static void CIShowDetailForStack(NSArray<NSString *> *names, NSString *viewInfo) {
    if (!names || names.count == 0) return;
    UIWindow *key = CIKeyWindow();
    if (!key) return;
    CIDetailView *v = [[CIDetailView alloc] initWithClassNames:names viewInfo:viewInfo frame:key.bounds];
    ciDetailView = v;
    [key addSubview:v];
    [key bringSubviewToFront:v];
    if (ciFloatView) [key bringSubviewToFront:ciFloatView];
}

static void CIShowInspector(void) {
    UIWindow *key = CIKeyWindow();
    if (!key || ciInspectorView) return;
    CIInspectorView *v = [[CIInspectorView alloc] initWithFrame:key.bounds];
    ciInspectorView = v;
    [key addSubview:v];
    [key bringSubviewToFront:v];
    if (ciFloatView) [key bringSubviewToFront:ciFloatView];
}

static void CIHideInspector(void) {
    [ciInspectorView removeFromSuperview];
    ciInspectorView = nil;
}

static void CIEnterPickMode(void) {
    UIWindow *key = CIKeyWindow();
    if (!key || ciPickView) return;
    UIView *overlay = [[UIView alloc] initWithFrame:key.bounds];
    overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.12];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:ciHelper action:@selector(pickTapped:)];
    [overlay addGestureRecognizer:tap];
    // Draggable pointer: drag it over any icon/control and the
    // tooltip above it shows that control's class live.
    UIView *pointer = [[UIView alloc] initWithFrame:CGRectMake(key.bounds.size.width / 2 - 18, key.bounds.size.height / 2 - 18, 36, 36)];
    pointer.backgroundColor = [UIColor clearColor];
    pointer.layer.cornerRadius = 18;
    pointer.layer.borderColor = [UIColor systemRedColor].CGColor;
    pointer.layer.borderWidth = 2;
    pointer.layer.shadowColor = [UIColor blackColor].CGColor;
    pointer.layer.shadowOpacity = 0.4;
    pointer.layer.shadowRadius = 6;
    pointer.layer.shadowOffset = CGSizeMake(0, 2);
    UIVisualEffectView *pointerGlass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
    pointerGlass.frame = pointer.bounds;
    pointerGlass.layer.cornerRadius = 18;
    pointerGlass.clipsToBounds = YES;
    pointerGlass.userInteractionEnabled = NO;
    [pointer insertSubview:pointerGlass atIndex:0];
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(15, 15, 6, 6)];
    dot.backgroundColor = [UIColor systemRedColor];
    dot.layer.cornerRadius = 3;
    dot.userInteractionEnabled = NO;
    [pointer addSubview:dot];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:ciHelper action:@selector(pickPointerDragged:)];
    [pointer addGestureRecognizer:pan];
    [overlay addSubview:pointer];
    ciPickPointer = pointer;
    UILabel *tip = [[UILabel alloc] initWithFrame:CGRectMake(20, key.bounds.size.height / 2 - 52, 200, 28)];
    tip.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    tip.textColor = [UIColor whiteColor];
    tip.font = [UIFont boldSystemFontOfSize:13];
    tip.textAlignment = NSTextAlignmentCenter;
    tip.layer.cornerRadius = 8;
    tip.clipsToBounds = YES;
    tip.text = @"拖动红圈到控件上";
    [overlay addSubview:tip];
    ciPickTooltip = tip;
    // Bottom bar: inspect the stacked classes under the pointer,
    // or exit pick mode.
    UIButton *inspect = [UIButton buttonWithType:UIButtonTypeSystem];
    [inspect setTitle:@"查看" forState:UIControlStateNormal];
    inspect.frame = CGRectMake(20, key.bounds.size.height - 110, key.bounds.size.width / 2 - 28, 44);
    inspect.backgroundColor = [UIColor clearColor];
    inspect.layer.cornerRadius = 8;
    inspect.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
    inspect.layer.borderWidth = 1;
    inspect.clipsToBounds = YES;
    UIVisualEffectView *inspectGlass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    inspectGlass.frame = inspect.bounds;
    inspectGlass.userInteractionEnabled = NO;
    [inspect insertSubview:inspectGlass atIndex:0];
    [inspect addTarget:ciHelper action:@selector(pickInspectTapped) forControlEvents:UIControlEventTouchUpInside];
    [overlay addSubview:inspect];
    ciPickInspectBtn = inspect;
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"退出点选" forState:UIControlStateNormal];
    done.frame = CGRectMake(key.bounds.size.width / 2 + 8, key.bounds.size.height - 110, key.bounds.size.width / 2 - 28, 44);
    done.backgroundColor = [UIColor clearColor];
    done.layer.cornerRadius = 8;
    done.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
    done.layer.borderWidth = 1;
    done.clipsToBounds = YES;
    UIVisualEffectView *doneGlass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    doneGlass.frame = done.bounds;
    doneGlass.userInteractionEnabled = NO;
    [done insertSubview:doneGlass atIndex:0];
    [done addTarget:ciHelper action:@selector(pickDoneTapped) forControlEvents:UIControlEventTouchUpInside];
    [overlay addSubview:done];
    ciPickView = overlay;
    ciPickStack = @[];
    [key addSubview:overlay];
    [key bringSubviewToFront:overlay];
    if (ciFloatView) [key bringSubviewToFront:ciFloatView];
    [ciHelper pickUpdateAtPoint:CGPointMake(key.bounds.size.width / 2, key.bounds.size.height / 2)];
}

static void CIExitPickMode(void) {
    [ciPickView removeFromSuperview];
    ciPickView = nil;
    ciPickPointer = nil;
    ciPickTooltip = nil;
    ciPickInspectBtn = nil;
    ciPickStack = nil;
}

static void CIAttachFloatButton(void) {
    UIWindow *key = CIKeyWindow();
    if (!key) {
        if (ciFloatRetryCount < 10) {
            ciFloatRetryCount++;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                CIAttachFloatButton();
            });
        }
        return;
    }
    if (!ciFloatView) {
        // iOS 27 liquid glass, dark so it reads on any background.
        // The v2.1 version was the odd one: ultra-thin blur plus
        // a white shine strip split the disc into two grey halves
        // and labelColor came out black. No shine strip any more,
        // dark chrome material, white text, stronger white border.
        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(key.bounds.size.width - 68, key.bounds.size.height * 0.4, 56, 56)];
        box.backgroundColor = [UIColor clearColor];
        box.layer.cornerRadius = 28;
        box.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.7].CGColor;
        box.layer.borderWidth = 1;
        box.layer.shadowColor = [UIColor blackColor].CGColor;
        box.layer.shadowOpacity = 0.35;
        box.layer.shadowRadius = 10;
        box.layer.shadowOffset = CGSizeMake(0, 3);
        box.clipsToBounds = NO;
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
        glass.frame = box.bounds;
        glass.layer.cornerRadius = 28;
        glass.clipsToBounds = YES;
        glass.userInteractionEnabled = NO;
        [box addSubview:glass];
        UILabel *label = [[UILabel alloc] initWithFrame:box.bounds];
        label.text = @"类";
        label.textColor = [UIColor whiteColor];
        label.font = [UIFont boldSystemFontOfSize:20];
        label.textAlignment = NSTextAlignmentCenter;
        label.userInteractionEnabled = NO;
        [box addSubview:label];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:ciHelper action:@selector(floatTapped)];
        [box addGestureRecognizer:tap];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:ciHelper action:@selector(floatDragged:)];
        [box addGestureRecognizer:pan];
        ciFloatView = box;
    }
    if (ciFloatView.superview != key) {
        [ciFloatView removeFromSuperview];
        [key addSubview:ciFloatView];
    }
    [key bringSubviewToFront:ciFloatView];
}

static void CISetupFloatButton(void) {
    CIAttachFloatButton();
}

%ctor {
    ciAllClassNames = [NSMutableArray array];
    ciDumpCache = [NSMutableDictionary dictionary];
    ciHelper = [[CIHelper alloc] init];
    [[NSNotificationCenter defaultCenter] addObserver:ciHelper selector:@selector(keyWindowChanged:) name:UIWindowDidBecomeKeyNotification object:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        CISetupFloatButton();
        CIStartIndexing();
    });
}
