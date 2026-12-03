#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// ClassInspector v1.1 - universal, no app-specific class names.
// Launch: index class NAMES only, on a background thread.
// Tap/search: dump methods/ivars/properties only for that one class.
// That lazy loading is what keeps it from lagging.
// v1.1 fix: windows must be created with initWithWindowScene, not
// initWithFrame. Zuiyou uses UIScene (ZYSceneDelegate); a scene-less
// window on iOS 13+ does not render its content, so the float button
// showed as a blank white square. Same bug as ZuiyouHide v1.0.

// ---------- forward declarations ----------
static UIWindow *CIKeyWindow(void);
static UIWindowScene *CIWindowScene(void);
static UIViewController *CITopViewController(void);
static void CIStartIndexing(void);
static NSString *CIDumpClass(Class cls);
static void CIShowInspector(void);
static void CIEnterPickMode(void);
static void CIExitPickMode(void);
static void CIShowDetailForClass(Class cls, NSString *viewInfo);
static void CIShowDetailForClassName(NSString *name);
static void CISetupFloatButton(void);

// ---------- state ----------
static NSMutableArray<NSString *> *ciAllClassNames = nil;
static NSMutableDictionary<NSString *, NSString *> *ciDumpCache = nil;
static UIWindow *ciFloatWindow = nil;
static UIWindow *ciPickWindow = nil;
static UIView *ciHighlightView = nil;
static BOOL ciIndexingDone = NO;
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

static UIWindowScene *CIWindowScene(void) {
    UIWindow *key = CIKeyWindow();
    if (key.windowScene) return key.windowScene;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)scene;
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)scene;
    }
    return nil;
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

// ---------- detail view controller ----------
@interface CIDetailViewController : UIViewController
@property (nonatomic, copy) NSString *className;
@property (nonatomic, copy) NSString *viewInfo;
@property (nonatomic, strong) UITextView *textView;
- (instancetype)initWithClassName:(NSString *)name viewInfo:(NSString *)info;
@end

@implementation CIDetailViewController
- (instancetype)initWithClassName:(NSString *)name viewInfo:(NSString *)info {
    self = [super init];
    if (self) { _className = [name copy]; _viewInfo = [info copy]; }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = self.className;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"导出" style:UIBarButtonItemStylePlain target:self action:@selector(ciExport)];
    self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.editable = NO;
    self.textView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.textView.text = @"正在加载…";
    [self.view addSubview:self.textView];
    NSString *name = self.className;
    NSString *info = self.viewInfo ?: @"";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        Class cls = NSClassFromString(name);
        NSString *dump = CIDumpClass(cls);
        NSString *full = info.length > 0 ? [NSString stringWithFormat:@"%@\n\n%@", info, dump] : dump;
        dispatch_async(dispatch_get_main_queue(), ^{
            self.textView.text = full;
        });
    });
}
- (void)ciExport {
    NSString *dir = [[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject] stringByAppendingPathComponent:@"ClassInspector"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.h", self.className]];
    NSError *err = nil;
    [self.textView.text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
    if (err) {
        [UIPasteboard generalPasteboard].string = self.textView.text;
        return;
    }
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    [self presentViewController:sheet animated:YES completion:nil];
}
@end

// ---------- inspector list view controller ----------
@interface CIInspectorViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSString *> *filtered;
@end

@implementation CIInspectorViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = @"类名";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain target:self action:@selector(ciClose)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"点选" style:UIBarButtonItemStylePlain target:self action:@selector(ciPick)];
    self.searchBar = [[UISearchBar alloc] init];
    self.searchBar.placeholder = @"搜类名，如 UIView";
    self.searchBar.delegate = self;
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.searchBar];
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.searchBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    self.filtered = ciAllClassNames ?: @[];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(ciIndexDone) name:@"CIClassIndexDone" object:nil];
}
- (void)ciIndexDone {
    self.filtered = ciAllClassNames ?: @[];
    [self.tableView reloadData];
}
- (void)ciClose { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)ciPick {
    [self dismissViewControllerAnimated:YES completion:^{
        CIEnterPickMode();
    }];
}
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    if (searchText.length == 0) {
        self.filtered = ciAllClassNames ?: @[];
    } else {
        NSPredicate *p = [NSPredicate predicateWithFormat:@"SELF CONTAINS[cd] %@", searchText];
        NSArray *all = [ciAllClassNames filteredArrayUsingPredicate:p];
        self.filtered = all.count > 500 ? [all subarrayWithRange:NSMakeRange(0, 500)] : all;
    }
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filtered.count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *rid = @"ci";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid];
    cell.textLabel.text = self.filtered[indexPath.row];
    cell.textLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    CIShowDetailForClassName(self.filtered[indexPath.row]);
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end

// ---------- helper: target for buttons / gestures ----------
@interface CIHelper : NSObject
- (void)floatTapped;
- (void)floatDragged:(UIPanGestureRecognizer *)pan;
- (void)pickTapped:(UITapGestureRecognizer *)tap;
- (void)pickDoneTapped;
@end

@implementation CIHelper
- (void)floatTapped {
    if (ciPickWindow) { CIExitPickMode(); return; }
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
    CGPoint pt = [tap locationInView:ciPickWindow];
    UIWindow *key = CIKeyWindow();
    if (!key) { CIExitPickMode(); return; }
    CGPoint inKey = [key convertPoint:pt fromWindow:ciPickWindow];
    UIView *hit = [key hitTest:inKey withEvent:nil];
    if (!hit) { CIExitPickMode(); return; }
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
    Class picked = [hit class];
    CIExitPickMode();
    CIShowDetailForClass(picked, [info copy]);
}
- (void)pickDoneTapped {
    CIExitPickMode();
}
@end

// ---------- show / pick / float ----------
static void CIShowDetailForClass(Class cls, NSString *viewInfo) {
    if (!cls) return;
    UIViewController *top = CITopViewController();
    if (!top) return;
    CIDetailViewController *vc = [[CIDetailViewController alloc] initWithClassName:NSStringFromClass(cls) viewInfo:viewInfo];
    if (top.navigationController) {
        [top.navigationController pushViewController:vc animated:YES];
    } else {
        UINavigationController *wrap = [[UINavigationController alloc] initWithRootViewController:vc];
        [top presentViewController:wrap animated:YES completion:nil];
    }
}

static void CIShowDetailForClassName(NSString *name) {
    Class cls = NSClassFromString(name);
    if (!cls) return;
    UIViewController *top = CITopViewController();
    if (!top) return;
    CIDetailViewController *vc = [[CIDetailViewController alloc] initWithClassName:name viewInfo:nil];
    if (top.navigationController) {
        [top.navigationController pushViewController:vc animated:YES];
    } else {
        UINavigationController *wrap = [[UINavigationController alloc] initWithRootViewController:vc];
        [top presentViewController:wrap animated:YES completion:nil];
    }
}

static void CIShowInspector(void) {
    UIViewController *top = CITopViewController();
    if (!top) return;
    CIInspectorViewController *vc = [[CIInspectorViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [top presentViewController:nav animated:YES completion:nil];
}

static void CIEnterPickMode(void) {
    if (ciPickWindow) return;
    UIWindowScene *scene = CIWindowScene();
    if (!scene) return;
    UIWindow *key = CIKeyWindow();
    CGRect frame = key ? key.bounds : scene.coordinateSpace.bounds;
    ciPickWindow = [[UIWindow alloc] initWithWindowScene:scene];
    ciPickWindow.frame = frame;
    ciPickWindow.windowLevel = UIWindowLevelAlert + 20;
    ciPickWindow.backgroundColor = [UIColor colorWithWhite:0 alpha:0.12];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    ciPickWindow.rootViewController = root;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:ciHelper action:@selector(pickTapped:)];
    [root.view addGestureRecognizer:tap];
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"退出点选" forState:UIControlStateNormal];
    done.frame = CGRectMake(20, 60, frame.size.width - 40, 44);
    done.backgroundColor = [UIColor systemBackgroundColor];
    done.layer.cornerRadius = 8;
    [done addTarget:ciHelper action:@selector(pickDoneTapped) forControlEvents:UIControlEventTouchUpInside];
    [root.view addSubview:done];
    ciPickWindow.hidden = NO;
}

static void CIExitPickMode(void) {
    ciPickWindow.hidden = YES;
    ciPickWindow = nil;
}

static void CISetupFloatButton(void) {
    if (ciFloatWindow) return;
    UIWindowScene *scene = CIWindowScene();
    if (!scene) {
        if (ciFloatRetryCount < 5) {
            ciFloatRetryCount++;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                CISetupFloatButton();
            });
        }
        return;
    }
    CGRect screen = scene.coordinateSpace.bounds;
    ciFloatWindow = [[UIWindow alloc] initWithWindowScene:scene];
    ciFloatWindow.frame = CGRectMake(screen.size.width - 68, screen.size.height * 0.4, 56, 56);
    ciFloatWindow.windowLevel = UIWindowLevelAlert + 10;
    ciFloatWindow.backgroundColor = [UIColor clearColor];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    root.view.frame = ciFloatWindow.bounds;
    ciFloatWindow.rootViewController = root;
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(0, 0, 56, 56);
    btn.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    btn.layer.cornerRadius = 28;
    [btn setTitle:@"类" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    [btn addTarget:ciHelper action:@selector(floatTapped) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:ciHelper action:@selector(floatDragged:)];
    [btn addGestureRecognizer:pan];
    [root.view addSubview:btn];
    ciFloatWindow.hidden = NO;
}

%ctor {
    ciAllClassNames = [NSMutableArray array];
    ciDumpCache = [NSMutableDictionary dictionary];
    ciHelper = [[CIHelper alloc] init];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        CISetupFloatButton();
        CIStartIndexing();
    });
}
