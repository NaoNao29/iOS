#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// ZuiyouHide v1.1 - 最右 (cn.xiaochuankeji.tieba, 7.5.6) 隐藏控件
// v1.1: 最右用 UIScene (ZYSceneDelegate), v1.0 的悬浮窗是用 initWithFrame
// 建的、没挂到任何 windowScene 上, 在 iOS 13+ 上根本显示不出来.
// v1.1 改成 initWithWindowScene 建窗, 场景还没就绪就每 2 秒重试一次.
//
// 依据: ~/workspace/zuiyou/headers/ 12,329 个头文件.
// 最右的帖子 Cell 如 ZYPostBriefCell 是手写 frame 布局
// (initWithFrame + configureSectionBean:layout:, 里面是 _titleLabel /
// _avatarView / _userNameLabel 等 ivar), 不是 UIStackView / Auto Layout,
// 所以通用做法只能是: 隐藏 = hidden=YES (保留位置, 最安全);
// 移除 = removeFromSuperview + 停掉相关约束, Auto Layout 容器会自动顶上,
// frame 容器则尽力把下面的兄弟 view 上移一格、把父 view 收矮一格.
// 帖子 Cell 本身的行高是由布局对象算好的, 移除 Cell 里的子 view 后
// 那一行仍可能留白, 恢复后即回原样, 这是 v1 的已知限制, 不硬猜.
//
// 不写死任何最右类名, 只用 UIKit 通用接口, 注入到哪个 App 都能跑,
// 但 Filter 只限定最右, 避免在别的 App 里出现悬浮按钮.

// ---------- forward declarations ----------
@class ZYHidePanelViewController;
static UIWindow *ZYKeyWindow(void);
static UIWindowScene *ZYWindowScene(void);
static UIViewController *ZYTopViewController(void);
static NSString *ZYTextForView(UIView *v);
static UIView *ZYMeaningfulView(UIView *hit);
static NSString *ZYPageNameForView(UIView *v);
static NSString *ZYPathForView(UIView *v);
static BOOL ZYHideOrRemove(UIView *target, BOOL isRemove, NSString *remark);
static BOOL ZYRestoreItem(id item);
static void ZYPostItemsChanged(void);
static void ZYSetupFloatButton(void);
static void ZYShowPanel(void);
static void ZYEnterPickMode(void);
static void ZYExitPickMode(void);

// ---------- state ----------
static NSMutableArray *zyHiddenItems = nil;
static BOOL zyPickModeOn = NO;
static UIWindow *zyFloatWindow = nil;
static UIWindow *zyPickWindow = nil;
static UIView *zyHighlightView = nil;
static id zyHelper = nil;
static NSInteger zyFloatSetupRetries = 0;

// ---------- hidden item ----------
@interface ZYHiddenItem : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic, weak) UIView *superview;
@property (nonatomic, weak) UIStackView *stackView;
@property (nonatomic, assign) NSInteger indexInSuperview;
@property (nonatomic, assign) NSInteger arrangedIndex;
@property (nonatomic, strong) NSArray<NSLayoutConstraint *> *savedConstraints;
@property (nonatomic, assign) BOOL isRemoved;
@property (nonatomic, copy) NSString *remark;
@property (nonatomic, copy) NSString *titleText;
@property (nonatomic, copy) NSString *className;
@property (nonatomic, copy) NSString *pageName;
@property (nonatomic, copy) NSString *pathText;
@property (nonatomic, strong) NSArray<UIView *> *shiftedViews;
@property (nonatomic, strong) NSArray<NSValue *> *shiftedFrames;
@property (nonatomic, assign) CGFloat superviewOriginalHeight;
@property (nonatomic, assign) BOOL superviewHeightShrunk;
@property (nonatomic, strong) NSDate *date;
@end
@implementation ZYHiddenItem
@end

// ---------- helpers ----------
static void ZYPostItemsChanged(void) {
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ZYHiddenItemsChanged" object:nil];
}

static UIWindow *ZYKeyWindow(void) {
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

static UIWindowScene *ZYWindowScene(void) {
    UIWindow *key = ZYKeyWindow();
    if (key.windowScene) return key.windowScene;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            scene.activationState == UISceneActivationStateForegroundActive) {
            return (UIWindowScene *)scene;
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)scene;
    }
    return nil;
}

static UIViewController *ZYTopViewController(void) {
    UIViewController *vc = ZYKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        vc = ((UINavigationController *)vc).visibleViewController;
    }
    return vc;
}

static NSString *ZYTextForView(UIView *v) {
    NSString *t = nil;
    if ([v isKindOfClass:[UILabel class]]) t = ((UILabel *)v).text;
    else if ([v isKindOfClass:[UIButton class]]) t = ((UIButton *)v).currentTitle;
    else if ([v isKindOfClass:[UITextField class]]) t = ((UITextField *)v).placeholder ?: ((UITextField *)v).text;
    else if ([v isKindOfClass:[UITextView class]]) t = ((UITextView *)v).text;
    else if ([v isKindOfClass:[UIImageView class]]) t = @"图片";
    else if ([v isKindOfClass:[UISwitch class]]) t = @"开关";
    if (!t || t.length == 0) t = v.accessibilityLabel;
    if (!t) t = @"";
    if (t.length > 30) t = [[t substringToIndex:30] stringByAppendingString:@"…"];
    return t;
}

static UIView *ZYMeaningfulView(UIView *hit) {
    if (!hit) return nil;
    // 第一遍: 往上找可点的控件, 点到的文字/图片往往包在按钮里.
    UIView *cur = hit;
    for (NSInteger i = 0; i < 5 && cur; i++) {
        if ([cur isKindOfClass:[UIButton class]] ||
            [cur isKindOfClass:[UISwitch class]] ||
            [cur isKindOfClass:[UITextField class]]) {
            return cur;
        }
        cur = cur.superview;
    }
    UIView *v = hit;
    // 点到的是纯文字/图片, 往上提一层到它的容器, 别只藏一个字.
    if ([v isKindOfClass:[UILabel class]] || [v isKindOfClass:[UIImageView class]]) {
        UIView *p = v.superview;
        if (p && ![p isKindOfClass:[UIScrollView class]] &&
            ![p isKindOfClass:[UITableViewCell class]] &&
            ![p isKindOfClass:[UICollectionViewCell class]]) {
            v = p;
        }
    }
    if ([v isKindOfClass:[UIWindow class]] ||
        [v isKindOfClass:[UITableView class]] ||
        [v isKindOfClass:[UICollectionView class]] ||
        [v isKindOfClass:[UIScrollView class]]) {
        return nil;
    }
    // 整屏大的根 view 不让藏, 否则一点整个页面都没了.
    CGRect screen = [UIScreen mainScreen].bounds;
    if (v.frame.size.width >= screen.size.width - 1 &&
        v.frame.size.height >= screen.size.height - 1) {
        return nil;
    }
    return v;
}

static NSString *ZYPageNameForView(UIView *v) {
    UIResponder *r = v;
    while (r && ![r isKindOfClass:[UIViewController class]]) r = r.nextResponder;
    if ([r isKindOfClass:[UIViewController class]]) return NSStringFromClass([r class]);
    return @"当前页面";
}

static NSString *ZYPathForView(UIView *v) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    UIView *cur = v;
    for (NSInteger i = 0; i < 4 && cur; i++) {
        [parts addObject:NSStringFromClass([cur class])];
        cur = cur.superview;
    }
    return [parts componentsJoinedByString:@" > "];
}

static BOOL ZYIsInCell(UIView *v) {
    UIView *cur = v;
    for (NSInteger i = 0; i < 3 && cur; i++) {
        if ([cur isKindOfClass:[UITableViewCell class]] ||
            [cur isKindOfClass:[UICollectionViewCell class]]) return YES;
        cur = cur.superview;
    }
    return NO;
}

static BOOL ZYHideOrRemove(UIView *target, BOOL isRemove, NSString *remark) {
    if (!target || !target.superview) return NO;
    for (ZYHiddenItem *it in zyHiddenItems) {
        if (it.view == target) return NO; // 已经在列表里了, 不重复加
    }
    ZYHiddenItem *item = [[ZYHiddenItem alloc] init];
    item.view = target;
    item.superview = target.superview;
    item.indexInSuperview = [target.superview.subviews indexOfObject:target];
    item.isRemoved = isRemove;
    item.remark = remark ?: @"";
    item.titleText = ZYTextForView(target);
    item.className = NSStringFromClass([target class]);
    item.pageName = ZYPageNameForView(target);
    item.pathText = ZYPathForView(target);
    item.date = [NSDate date];
    item.arrangedIndex = -1;
    if (!isRemove) {
        target.hidden = YES;
    } else {
        UIView *parent = target.superview;
        // 1) 存下并停掉所有牵涉到这个 view 的约束, 恢复时再打开.
        NSMutableArray<NSLayoutConstraint *> *cons = [NSMutableArray array];
        for (NSLayoutConstraint *c in parent.constraints) {
            if (c.firstItem == target || c.secondItem == target) [cons addObject:c];
        }
        for (NSLayoutConstraint *c in target.constraints) {
            if (c.firstItem == target || c.secondItem == target) [cons addObject:c];
        }
        item.savedConstraints = [cons copy];
        [NSLayoutConstraint deactivateConstraints:cons];
        // 2) StackView: 从 arranged 里摘掉, 它会自动把剩下的顶上, 保持对称.
        if ([parent isKindOfClass:[UIStackView class]]) {
            UIStackView *stack = (UIStackView *)parent;
            item.stackView = stack;
            item.arrangedIndex = [stack.arrangedSubviews indexOfObject:target];
            [stack removeArrangedSubview:target];
        } else if (cons.count == 0 && !ZYIsInCell(parent)) {
            // 3) frame 布局 (最右大部分 view 都是这种): 把下面的兄弟上移一格,
            //    父 view 能收矮就收矮一格, 尽量不留白. 有约束或在 Cell 里不做这步.
            CGFloat h = target.frame.size.height;
            if (h > 0) {
                NSMutableArray<UIView *> *shifted = [NSMutableArray array];
                NSMutableArray<NSValue *> *frames = [NSMutableArray array];
                for (UIView *sib in [parent.subviews copy]) {
                    if (sib == target) continue;
                    if (sib.frame.origin.y >= target.frame.origin.y + h - 0.5) {
                        [shifted addObject:sib];
                        [frames addObject:[NSValue valueWithCGRect:sib.frame]];
                        CGRect f = sib.frame;
                        f.origin.y -= h;
                        sib.frame = f;
                    }
                }
                item.shiftedViews = [shifted copy];
                item.shiftedFrames = [frames copy];
                if (parent.frame.size.height > h &&
                    parent.frame.size.height < [UIScreen mainScreen].bounds.size.height) {
                    item.superviewOriginalHeight = parent.frame.size.height;
                    item.superviewHeightShrunk = YES;
                    CGRect f = parent.frame;
                    f.size.height -= h;
                    parent.frame = f;
                }
            }
        }
        [target removeFromSuperview];
        [parent setNeedsLayout];
        [parent layoutIfNeeded];
    }
    [zyHiddenItems addObject:item];
    ZYPostItemsChanged();
    return YES;
}

static BOOL ZYRestoreItem(id itemObj) {
    if (![itemObj isKindOfClass:[ZYHiddenItem class]]) return NO;
    ZYHiddenItem *item = (ZYHiddenItem *)itemObj;
    UIView *parent = item.superview;
    if (!parent) return NO; // 所在的页面/Cell 已经不在了, 恢复不了
    UIView *view = item.view;
    if (!view) return NO;
    if (!item.isRemoved) {
        view.hidden = NO;
    } else {
        if (item.stackView) {
            if (item.arrangedIndex >= 0 &&
                item.arrangedIndex <= (NSInteger)item.stackView.arrangedSubviews.count) {
                [item.stackView insertArrangedSubview:view atIndex:(NSUInteger)item.arrangedIndex];
            } else {
                [item.stackView addArrangedSubview:view];
            }
        } else {
            if (item.indexInSuperview >= 0 &&
                item.indexInSuperview <= (NSInteger)parent.subviews.count) {
                [parent insertSubview:view atIndex:(NSUInteger)item.indexInSuperview];
            } else {
                [parent addSubview:view];
            }
        }
        if (item.savedConstraints.count > 0) {
            [NSLayoutConstraint activateConstraints:item.savedConstraints];
        }
        view.hidden = NO;
        // 把第 3 步挪过的兄弟和父 view 高度原样放回去.
        for (NSUInteger i = 0; i < item.shiftedViews.count && i < item.shiftedFrames.count; i++) {
            item.shiftedViews[i].frame = [item.shiftedFrames[i] CGRectValue];
        }
        if (item.superviewHeightShrunk) {
            CGRect f = parent.frame;
            f.size.height = item.superviewOriginalHeight;
            parent.frame = f;
        }
        [parent setNeedsLayout];
        [parent layoutIfNeeded];
    }
    [zyHiddenItems removeObject:item];
    ZYPostItemsChanged();
    return YES;
}

// ---------- panel view controller ----------
@interface ZYHidePanelViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UISwitch *modeSwitch;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UILabel *countLabel;
@end

@implementation ZYHidePanelViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = @"隐藏控件";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain target:self action:@selector(zyClose)];
    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = @"隐藏控件";
    titleLabel.font = [UIFont boldSystemFontOfSize:17];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:titleLabel];
    // 开关行
    UIView *switchRow = [[UIView alloc] init];
    switchRow.backgroundColor = [UIColor secondarySystemBackgroundColor];
    switchRow.layer.cornerRadius = 12;
    switchRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:switchRow];
    UILabel *switchLabel = [[UILabel alloc] init];
    switchLabel.text = @"点选隐藏模式";
    switchLabel.font = [UIFont systemFontOfSize:16];
    switchLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [switchRow addSubview:switchLabel];
    UILabel *switchHint = [[UILabel alloc] init];
    switchHint.text = @"打开后, 点页面上任意控件即可隐藏 / 移除它";
    switchHint.font = [UIFont systemFontOfSize:12];
    switchHint.textColor = [UIColor secondaryLabelColor];
    switchHint.numberOfLines = 0;
    switchHint.translatesAutoresizingMaskIntoConstraints = NO;
    [switchRow addSubview:switchHint];
    self.modeSwitch = [[UISwitch alloc] init];
    self.modeSwitch.on = zyPickModeOn;
    [self.modeSwitch addTarget:self action:@selector(zySwitchChanged:) forControlEvents:UIControlEventValueChanged];
    self.modeSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [switchRow addSubview:self.modeSwitch];
    // 已隐藏标题行: 只有有隐藏项时才有内容, 下面就是列表
    self.countLabel = [[UILabel alloc] init];
    self.countLabel.font = [UIFont boldSystemFontOfSize:15];
    self.countLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.countLabel];
    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.text = @"还没有隐藏的控件。\n打开上面的开关, 点一下页面上的控件就能藏起来。";
    self.emptyLabel.font = [UIFont systemFontOfSize:14];
    self.emptyLabel.textColor = [UIColor secondaryLabelColor];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.emptyLabel];
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [switchRow.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:12],
        [switchRow.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [switchRow.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [switchLabel.topAnchor constraintEqualToAnchor:switchRow.topAnchor constant:12],
        [switchLabel.leadingAnchor constraintEqualToAnchor:switchRow.leadingAnchor constant:16],
        [switchHint.topAnchor constraintEqualToAnchor:switchLabel.bottomAnchor constant:4],
        [switchHint.leadingAnchor constraintEqualToAnchor:switchRow.leadingAnchor constant:16],
        [switchHint.trailingAnchor constraintEqualToAnchor:self.modeSwitch.leadingAnchor constant:-8],
        [switchHint.bottomAnchor constraintEqualToAnchor:switchRow.bottomAnchor constant:-12],
        [self.modeSwitch.centerYAnchor constraintEqualToAnchor:switchRow.centerYAnchor],
        [self.modeSwitch.trailingAnchor constraintEqualToAnchor:switchRow.trailingAnchor constant:-16],
        [self.countLabel.topAnchor constraintEqualToAnchor:switchRow.bottomAnchor constant:20],
        [self.countLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [self.emptyLabel.topAnchor constraintEqualToAnchor:self.countLabel.bottomAnchor constant:24],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:32],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-32],
        [self.tableView.topAnchor constraintEqualToAnchor:self.countLabel.bottomAnchor constant:8],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(zyItemsChanged) name:@"ZYHiddenItemsChanged" object:nil];
    [self zyItemsChanged];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.modeSwitch.on = zyPickModeOn;
    [self zyItemsChanged];
}
- (void)zyItemsChanged {
    NSUInteger n = zyHiddenItems.count;
    self.countLabel.text = n > 0 ? [NSString stringWithFormat:@"已隐藏 / 已移除 (%lu)", (unsigned long)n] : @"已隐藏 / 已移除";
    self.emptyLabel.hidden = n > 0;
    self.tableView.hidden = n == 0;
    [self.tableView reloadData];
}
- (void)zyClose { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)zySwitchChanged:(UISwitch *)sw {
    if (sw.on) {
        [self dismissViewControllerAnimated:YES completion:^{
            ZYEnterPickMode();
        }];
    } else {
        ZYExitPickMode();
    }
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return zyHiddenItems.count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *rid = @"zyhide";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
    ZYHiddenItem *item = zyHiddenItems[indexPath.row];
    NSString *name = item.remark.length > 0 ? item.remark : (item.titleText.length > 0 ? item.titleText : item.className);
    cell.textLabel.text = name;
    cell.textLabel.font = [UIFont systemFontOfSize:15];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", item.isRemoved ? @"已移除" : @"已隐藏", item.className, item.pageName];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.numberOfLines = 0;
    UIButton *restore = [UIButton buttonWithType:UIButtonTypeSystem];
    [restore setTitle:@"恢复" forState:UIControlStateNormal];
    restore.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    restore.tag = indexPath.row;
    [restore addTarget:self action:@selector(zyRestoreTapped:) forControlEvents:UIControlEventTouchUpInside];
    [restore sizeToFit];
    cell.accessoryView = restore;
    return cell;
}
- (void)zyRestoreTapped:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)zyHiddenItems.count) return;
    ZYHiddenItem *item = zyHiddenItems[idx];
    if (!ZYRestoreItem(item)) {
        [zyHiddenItems removeObject:item];
        ZYPostItemsChanged();
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复不了" message:@"这个控件所在的页面已经不在了, 已从列表里移除。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end

// ---------- helper: target for buttons / gestures ----------
@interface ZYHideHelper : NSObject
- (void)floatTapped;
- (void)floatDragged:(UIPanGestureRecognizer *)pan;
- (void)pickTapped:(UITapGestureRecognizer *)tap;
- (void)pickDoneTapped;
@end

@implementation ZYHideHelper
- (void)floatTapped {
    if (zyPickModeOn) { ZYExitPickMode(); return; }
    ZYShowPanel();
}
- (void)floatDragged:(UIPanGestureRecognizer *)pan {
    // 拖的是整个悬浮窗, 不是窗里的按钮 (按钮只在 56x56 的窗里动是拖不走的).
    if (!zyFloatWindow) return;
    CGPoint t = [pan translationInView:pan.view];
    CGRect f = zyFloatWindow.frame;
    CGRect screen = [UIScreen mainScreen].bounds;
    f.origin.x = MAX(0, MIN(screen.size.width - f.size.width, f.origin.x + t.x));
    f.origin.y = MAX(0, MIN(screen.size.height - f.size.height, f.origin.y + t.y));
    zyFloatWindow.frame = f;
    [pan setTranslation:CGPointZero inView:pan.view];
}
- (void)pickTapped:(UITapGestureRecognizer *)tap {
    CGPoint pt = [tap locationInView:zyPickWindow];
    if (pt.y < 160) return; // 顶部提示条 / 退出按钮区域, 不当成点选
    UIWindow *key = ZYKeyWindow();
    if (!key) { ZYExitPickMode(); return; }
    CGPoint inKey = [key convertPoint:pt fromWindow:zyPickWindow];
    UIView *hit = [key hitTest:inKey withEvent:nil];
    UIView *target = ZYMeaningfulView(hit);
    if (!target) return;
    [zyHighlightView removeFromSuperview];
    zyHighlightView = [[UIView alloc] initWithFrame:[key convertRect:target.bounds fromView:target]];
    zyHighlightView.layer.borderColor = [UIColor systemRedColor].CGColor;
    zyHighlightView.layer.borderWidth = 2;
    zyHighlightView.userInteractionEnabled = NO;
    [key addSubview:zyHighlightView];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [zyHighlightView removeFromSuperview];
        zyHighlightView = nil;
    });
    NSString *desc = ZYTextForView(target);
    NSString *title = desc.length > 0
        ? [NSString stringWithFormat:@"%@ (%@)", NSStringFromClass([target class]), desc]
        : NSStringFromClass([target class]);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:[NSString stringWithFormat:@"%@\n隐藏: 位置留空, 随时恢复\n移除: 腾出位置, 其余控件自动顶上", ZYPathForView(target)] preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"备注: 这是什么控件/按钮, 例如: 顶部广告条";
    }];
    UIAlertAction *hideAction = [UIAlertAction actionWithTitle:@"隐藏" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *remark = alert.textFields.firstObject.text ?: @"";
        ZYHideOrRemove(target, NO, remark);
    }];
    UIAlertAction *removeAction = [UIAlertAction actionWithTitle:@"移除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSString *remark = alert.textFields.firstObject.text ?: @"";
        ZYHideOrRemove(target, YES, remark);
    }];
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];
    [alert addAction:hideAction];
    [alert addAction:removeAction];
    [alert addAction:cancelAction];
    UIViewController *pickRoot = zyPickWindow.rootViewController;
    [pickRoot presentViewController:alert animated:YES completion:nil];
}
- (void)pickDoneTapped {
    ZYExitPickMode();
}
@end

// ---------- show / pick / float ----------
static void ZYShowPanel(void) {
    UIViewController *top = ZYTopViewController();
    if (!top) return;
    ZYHidePanelViewController *vc = [[ZYHidePanelViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [top presentViewController:nav animated:YES completion:nil];
}

static void ZYEnterPickMode(void) {
    if (zyPickWindow) return;
    zyPickModeOn = YES;
    UIWindow *key = ZYKeyWindow();
    CGRect frame = key ? key.bounds : [UIScreen mainScreen].bounds;
    UIWindowScene *scene = ZYWindowScene();
    if (scene) {
        zyPickWindow = [[UIWindow alloc] initWithWindowScene:scene];
    } else {
        zyPickWindow = [[UIWindow alloc] initWithFrame:frame];
    }
    zyPickWindow.frame = frame;
    zyPickWindow.windowLevel = UIWindowLevelAlert + 20;
    zyPickWindow.backgroundColor = [UIColor colorWithWhite:0 alpha:0.08];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    zyPickWindow.rootViewController = root;
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(20, 56, frame.size.width - 40, 36)];
    hint.text = @"点选模式: 点任意控件即可隐藏 / 移除";
    hint.textAlignment = NSTextAlignmentCenter;
    hint.font = [UIFont boldSystemFontOfSize:14];
    hint.backgroundColor = [UIColor systemBackgroundColor];
    hint.layer.cornerRadius = 8;
    hint.clipsToBounds = YES;
    [root.view addSubview:hint];
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"退出点选" forState:UIControlStateNormal];
    done.frame = CGRectMake(20, 100, frame.size.width - 40, 44);
    done.backgroundColor = [UIColor systemBackgroundColor];
    done.layer.cornerRadius = 8;
    [done addTarget:zyHelper action:@selector(pickDoneTapped) forControlEvents:UIControlEventTouchUpInside];
    [root.view addSubview:done];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:zyHelper action:@selector(pickTapped:)];
    [root.view addGestureRecognizer:tap];
    zyPickWindow.hidden = NO;
}

static void ZYExitPickMode(void) {
    zyPickModeOn = NO;
    [zyHighlightView removeFromSuperview];
    zyHighlightView = nil;
    zyPickWindow.hidden = YES;
    zyPickWindow = nil;
}

static void ZYSetupFloatButton(void) {
    if (zyFloatWindow) return;
    // 场景还没就绪 (App 刚启动) 就等 2 秒再试, 最多试 5 次.
    UIWindowScene *scene = ZYWindowScene();
    if (!scene) {
        if (zyFloatSetupRetries < 5) {
            zyFloatSetupRetries++;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                ZYSetupFloatButton();
            });
        }
        return;
    }
    CGRect screen = [UIScreen mainScreen].bounds;
    zyFloatWindow = [[UIWindow alloc] initWithWindowScene:scene];
    zyFloatWindow.frame = CGRectMake(screen.size.width - 68, screen.size.height * 0.4, 56, 56);
    zyFloatWindow.windowLevel = UIWindowLevelAlert + 10;
    zyFloatWindow.backgroundColor = [UIColor clearColor];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    zyFloatWindow.rootViewController = root;
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(0, 0, 56, 56);
    btn.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    btn.layer.cornerRadius = 28;
    [btn setTitle:@"隐藏" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [btn addTarget:zyHelper action:@selector(floatTapped) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:zyHelper action:@selector(floatDragged:)];
    [btn addGestureRecognizer:pan];
    [root.view addSubview:btn];
    zyFloatWindow.hidden = NO;
}

%ctor {
    zyHiddenItems = [NSMutableArray array];
    zyHelper = [[ZYHideHelper alloc] init];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        ZYSetupFloatButton();
    });
}
