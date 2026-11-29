#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// ZuiyouHide v1.9 - 最右 (cn.xiaochuankeji.tieba, 7.5.6) 隐藏控件
// v1.1: 最右用 UIScene (ZYSceneDelegate), v1.0 的悬浮窗是用 initWithFrame
// 建的、没挂到任何 windowScene 上, 在 iOS 13+ 上根本显示不出来.
// v1.1 改成 initWithWindowScene 建窗, 场景还没就绪就每 2 秒重试一次.
// v1.2: 弹窗不再用 presentViewController 从 App 的 VC 里弹 (容易被 App 的
// 层级挡住、看着像贴在悬浮窗上), 改成自己的独立弹窗 window (Alert+30),
// 全屏半透明遮罩 + 屏幕正中间一张圆角卡片, 点遮罩或关闭都能收起.
// v1.3: 点选模式按越狱插件 Flex3 的做法重做. v1.2 的点选有个取窗 bug:
// 取 keyWindow 时可能取到 56x56 的悬浮窗自己, 提示条和退出按钮被压成
// 左上角两个小药丸, 点按坐标换算也跟着错, 所以点页面没反应.
// v1.3 修了取窗 (自家窗口一律排除), 点选窗直接用屏幕尺寸建,
// 顶部是一条深色宽工具条, 点中立刻红框标出、底部弹出操作卡片
// (类名 + 备注输入 + 隐藏 / 移除 / 取消), 点到空白会给一句提示,
// 不再悄悄没反应.
// v1.4: ① 点选支持选底层: 点一个位置会把这个点上所有图层按前后
// 排好, 第一次点中最上面那层, 同一个点再点就往下一层钻, 卡片里
// 还有「上层 / 下层」按钮和「第 x / y 层」显示; ② 顶部工具条
// 长按可拖动 (长按 0.35 秒后拖着走, 松手停住), 不会再挡住想选的.
// v1.5: ① 每次隐藏 / 移除都存成一条规则 (CFPreferences, 独立的
// com.naonao.zuiyouhide), App 重启、页面刷新后, 规则还在, 新出现
// 的同款控件 (同一页面 + 同一类名 + 同一文字 + 同一层级路径) 会
// 自动再藏一次; ② 底部卡片改成磨砂半透明, 长按可上下拖动;
// ③ 恢复列表按操作时间倒序, 最新的一次排最上面.
// 注意: 规则是按「同款控件」认的, 比如每篇帖子里的「关注」按钮
// 类名文字路径都一样, 藏一个会把同页的同款一起藏掉; 帖子 Cell 的
// 行高由布局对象算好, 移除 Cell 里的子 view 后那行仍可能留白,
// 这是 v1 起的已知限制, 恢复后即回原样.
// v1.6: 修 v1.5 的闪退: 自动重藏只藏不移 (不动层级、不动约束、
// 不触发布局), 0.3 秒延迟 + 待处理去重 + 全局限流. 底部卡片按
// Figma 玻璃样式重做 (深色磨砂 + 高光描边 + 柔和阴影). 工具条
// 加「列表」按钮, 不用退出点选就能打开恢复列表.
// v1.7: 修规则串位: v1.6 的规则只认 (页面 + 类名 + 文字 + 层级路径),
// 每篇帖子里的同款控件 (比如每个「关注」按钮) 长得一模一样, 规则
// 会串到别的帖子去 (移了 A, 刷新后 B 没了). 现在规则多记一条
// 上下文: 所在帖子 Cell 里最长的那段文字 (一般是帖子标题/正文),
// 自动重藏时必须上下文也对得上才认. 之前存的旧规则没有上下文,
// 还是按老办法认, 如果发现旧规则串了, 点「恢复」删掉再重新藏一次.
// 底部卡片再透一点 (黑色遮罩 0.45 -> 0.30); 顶部工具条改成跟
// 卡片一样的玻璃背景.
// v1.8 (重构规则身份): v1.7 的上下文还是不够, 同一篇帖子里的两个
// 一模一样的控件 (比如同一个 Cell 里的两个相同按钮) 依然分不出来,
// 上下文也可能在刷新时变掉 (帖子内容展开、标签还没加载完).
// 现在规则改成「结构指纹」: 从控件自己一路向上到窗口, 每层记
// 「类名[同类兄弟里的序号]」, Cell 那层不记行号 (行会变, 用上下
// 文认那篇帖子). 指纹认的是控件在页面结构里的位置, 跟文字内容
// 无关, 所以同一篇帖子里的两个相同控件也能分开.
// 藏的时候多一个范围选择: 「只藏这一个」 (指纹 + 上下文都要对上,
// 只认这一个控件) 或 「同款都藏」 (只认指纹, 同一页里长得一样的
// 都藏掉, 比如所有广告位、所有「关注」按钮). 旧规则没有指纹,
// 还是按老办法认, 串了的请恢复后重新藏一次.
// v1.9: ① 切换页面闪一下: v1.6 的 0.3 秒延迟让控件先露出来闪一下
// 才藏. 现在 view 一进窗口就立刻试一次 (只改 hidden, 安全), 已经
// 配好的直接藏, 不闪; 没对上的可能是内容还没配好, 再等 0.3 秒复查
// 一次兜底. ② TabBar 占位 (比如底部的「右友」): TabBar 是按
// items / viewControllers 排布的, 只移掉按钮 view 槽位还在. 移除
// TabBar 里的控件时, 把对应的那一页从 TabBarController 的
// viewControllers 里拿掉, 槽位才真的收掉, 恢复时再插回去. 自动重藏
// 时这一步只在 0.3 秒后的复查里做 (布局中途改 viewControllers 有
// 闪退风险). ③ 点选卡片不再从底部滑上来, 点中直接出现.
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
@class ZYHidePopupViewController;
@class ZYHiddenItem;
static UIWindow *ZYKeyWindow(void);
static UIWindowScene *ZYWindowScene(void);
// 注意: v1.2 起弹窗走自己的 window, 不再需要 TopViewController, 已删掉.
static NSString *ZYTextForView(UIView *v);
static UIView *ZYMeaningfulView(UIView *hit);
static NSString *ZYPageNameForView(UIView *v);
static NSString *ZYPathForView(UIView *v);
static BOOL ZYHideOrRemove(UIView *target, BOOL isRemove, NSString *remark);
static BOOL ZYRestoreItem(id item);
static BOOL ZYApplyItemToView(ZYHiddenItem *item, UIView *target);
static BOOL ZYApplyItemToViewAuto(ZYHiddenItem *item, UIView *target);
static BOOL ZYTryApplyRulesNow(UIView *v, BOOL allowTabBar);
static BOOL ZYIsInTabBar(UIView *v);
static BOOL ZYRemoveTabBarItemForView(ZYHiddenItem *item, UIView *target);
static BOOL ZYAutoApplyAllowed(void);
static void ZYApplyRulesToView(UIView *v);
static BOOL ZYViewMatchesRule(UIView *v, ZYHiddenItem *item);
static NSString *ZYContextTextForView(UIView *v);
static NSString *ZYFingerprintForView(UIView *v);
static ZYHiddenItem *ZYItemWithRuleID(NSString *ruleID);
static void ZYSaveRules(void);
static void ZYLoadRules(void);
static void ZYSortHiddenItems(void);
static void ZYPostItemsChanged(void);
static void ZYSetupFloatButton(void);
static void ZYShowPopup(void);
static void ZYHidePopup(void);
static void ZYEnterPickMode(void);
static void ZYExitPickMode(void);
static void ZYShowPickSheet(void);
static void ZYHidePickSheet(void);
static void ZYShowPickToast(NSString *text);
static void ZYRefreshPickSelection(void);
static void ZYCollectViewsAtPoint(UIView *view, CGPoint pt, UIWindow *key, NSMutableArray<UIView *> *out);

// ---------- state ----------
static NSMutableArray *zyHiddenItems = nil;
// 规则存到独立的偏好设置里 (不跟最右自己的设置混在一起).
static NSString *ZYRulesAppID = @"com.naonao.zuiyouhide";
static char ZYRuleAppliedKey;
// 自动重藏的待处理集合 (防重复排队) 和全局限流.
static NSMutableSet<NSValue *> *zyRuleApplyPending = nil;
static NSInteger zyAutoApplyCount = 0;
static NSTimeInterval zyAutoApplyWindowStart = 0;
static NSTimeInterval zyAutoApplyPausedUntil = 0;
static UILongPressGestureRecognizer *zyPickSheetLongPress = nil;
static UILongPressGestureRecognizer *zyPickToolbarLongPress = nil;
static BOOL zyPickModeOn = NO;
static UIWindow *zyFloatWindow = nil;
static UIWindow *zyPickWindow = nil;
static UIWindow *zyPopupWindow = nil;
static UIView *zyHighlightView = nil;
static UIView *zyPickToolbar = nil;
static NSArray<NSLayoutConstraint *> *zyPickToolbarConstraints = nil;
static CGPoint zyPickDragStartCenter = {0, 0};
static CGPoint zyPickDragStartPoint = {0, 0};
static UIView *zyPickSheet = nil;
static UIView *zyPickSheetTarget = nil;
static UITextField *zyPickRemarkField = nil;
static UILabel *zyPickSheetTitleLabel = nil;
static UISegmentedControl *zyPickScopeSegmented = nil;
static UILabel *zyPickSheetSubLabel = nil;
static UILabel *zyPickSheetLayerLabel = nil;
static UIButton *zyPickLayerUpButton = nil;
static UIButton *zyPickLayerDownButton = nil;
static UILabel *zyPickToast = nil;
static CGFloat zyPickSheetBaseY = 0;
// 同一个点上的所有可选图层 (从前到后), 点同一个点会一层层往下钻.
static NSArray<UIView *> *zyPickCandidates = nil;
static NSInteger zyPickCandidateIndex = 0;
static CGPoint zyPickLastPoint = {0, 0};
static id zyHelper = nil;
static NSInteger zyFloatSetupRetries = 0;

// ---------- hidden item ----------
@interface ZYHiddenItem : NSObject
@property (nonatomic, copy) NSString *ruleID;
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
@property (nonatomic, copy) NSString *contextText;
@property (nonatomic, copy) NSString *fingerprint;
@property (nonatomic, assign) BOOL isGlobal;
// TabBar 专用 (只在内存里, 不存盘): 被拿掉的那一页和它在
// viewControllers 里的位置, 恢复时插回去.
@property (nonatomic, strong) UIViewController *tabBarVC;
@property (nonatomic, assign) NSInteger tabBarIndex;
@property (nonatomic, weak) UITabBarController *tabBarController;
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

// 恢复列表按操作时间倒序, 最新的一次排最上面.
static void ZYSortHiddenItems(void) {
    [zyHiddenItems sortUsingComparator:^NSComparisonResult(ZYHiddenItem *a, ZYHiddenItem *b) {
        return [b.date compare:a.date];
    }];
}

// 每次操作都立刻存盘: 一条规则 = 一次隐藏 / 移除 (按 ruleID 去重).
static void ZYSaveRules(void) {
    NSMutableArray *arr = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (ZYHiddenItem *item in zyHiddenItems) {
        if (!item.ruleID || [seen containsObject:item.ruleID]) continue;
        [seen addObject:item.ruleID];
        [arr addObject:@{
            @"ruleID": item.ruleID,
            @"pageName": item.pageName ?: @"",
            @"className": item.className ?: @"",
            @"titleText": item.titleText ?: @"",
            @"pathText": item.pathText ?: @"",
            @"contextText": item.contextText ?: @"",
            @"fingerprint": item.fingerprint ?: @"",
            @"isGlobal": @(item.isGlobal),
            @"remark": item.remark ?: @"",
            @"isRemoved": @(item.isRemoved),
            @"date": @([item.date timeIntervalSince1970]),
        }];
    }
    CFPreferencesSetAppValue((CFStringRef)@"rules", (CFPropertyListRef)arr, (CFStringRef)ZYRulesAppID);
    CFPreferencesAppSynchronize((CFStringRef)ZYRulesAppID);
}

static void ZYLoadRules(void) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((CFStringRef)@"rules", (CFStringRef)ZYRulesAppID);
    NSArray *arr = (__bridge_transfer NSArray *)v;
    if (![arr isKindOfClass:[NSArray class]]) return;
    for (NSDictionary *d in arr) {
        if (![d isKindOfClass:[NSDictionary class]]) continue;
        ZYHiddenItem *item = [[ZYHiddenItem alloc] init];
        item.ruleID = d[@"ruleID"];
        item.pageName = d[@"pageName"];
        item.className = d[@"className"];
        item.titleText = d[@"titleText"];
        item.pathText = d[@"pathText"];
        item.contextText = d[@"contextText"];
        item.fingerprint = d[@"fingerprint"];
        item.isGlobal = [d[@"isGlobal"] boolValue];
        item.remark = d[@"remark"];
        item.isRemoved = [d[@"isRemoved"] boolValue];
        item.date = [NSDate dateWithTimeIntervalSince1970:[d[@"date"] doubleValue]];
        if (!item.ruleID) continue;
        [zyHiddenItems addObject:item];
    }
    ZYSortHiddenItems();
}

static ZYHiddenItem *ZYItemWithRuleID(NSString *ruleID) {
    if (!ruleID) return nil;
    for (ZYHiddenItem *item in zyHiddenItems) {
        if ([item.ruleID isEqualToString:ruleID]) return item;
    }
    return nil;
}

// 结构指纹: 从这个 view 自己一路向上到窗口, 每层记
// 「类名[同类兄弟里的序号]」. 同一个 Cell 里的两个一模一样的控件
// (比如两个相同的按钮) 靠序号分开; Cell 那层不记行号 (刷新后行
// 会变, 记 [*], 用上下文认那篇帖子). 指纹认的是控件在页面结构里
// 的位置, 跟文字内容无关, 刷新后结构不变就一直对得上.
static NSString *ZYFingerprintForView(UIView *v) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    UIView *cur = v;
    for (NSInteger i = 0; i < 12 && cur; i++) {
        NSString *cls = NSStringFromClass([cur class]);
        NSString *part;
        if ([cur isKindOfClass:[UITableViewCell class]] ||
            [cur isKindOfClass:[UICollectionViewCell class]]) {
            part = [NSString stringWithFormat:@"%@[*]", cls];
        } else {
            NSInteger idx = 0;
            if (cur.superview) {
                NSInteger n = 0;
                for (UIView *sib in cur.superview.subviews) {
                    if (sib == cur) { idx = n; break; }
                    if ([sib class] == [cur class]) n++;
                }
            }
            part = [NSString stringWithFormat:@"%@[%ld]", cls, (long)idx];
        }
        [parts addObject:part];
        cur = cur.superview;
    }
    return [parts componentsJoinedByString:@" > "];
}

// 上下文: 这个 view 所在的帖子 Cell 里最长的那段文字 (一般是帖子
// 标题/正文). 同一页里长得一样的控件 (比如每篇帖子都有一个「关注」
// 按钮) 靠这个区分, 规则就不会串到别的帖子去. 不在 Cell 里的 view
// 没有上下文, 返回空.
static NSString *ZYContextTextForView(UIView *v) {
    UIView *cell = nil;
    UIView *cur = v;
    for (NSInteger i = 0; i < 12 && cur; i++) {
        if ([cur isKindOfClass:[UITableViewCell class]] ||
            [cur isKindOfClass:[UICollectionViewCell class]]) { cell = cur; break; }
        cur = cur.superview;
    }
    if (!cell) return @"";
    NSString *best = @"";
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:cell];
    NSInteger checked = 0;
    while (stack.count > 0 && checked < 400) {
        UIView *node = stack.lastObject;
        [stack removeLastObject];
        checked++;
        if ([node isKindOfClass:[UILabel class]]) {
            NSString *t = ((UILabel *)node).text ?: @"";
            if (t.length > best.length) best = t;
        }
        for (UIView *sub in node.subviews) [stack addObject:sub];
    }
    if (best.length > 200) best = [best substringToIndex:200];
    return best;
}

// 规则的认法 (v1.8): 同一页面 + 同一类名 + 同一文字, 再加上
// 结构指纹 (有指纹时必须对得上; v1.7 及之前存的旧规则没有指纹,
// 退回老办法: 层级路径). 「只藏这一个」还要上下文也对得上;
// 「同款都藏」不看上下文, 同一页里指纹一样的都算.
static BOOL ZYViewMatchesRule(UIView *v, ZYHiddenItem *item) {
    if (![NSStringFromClass([v class]) isEqualToString:item.className]) return NO;
    if (![ZYPageNameForView(v) isEqualToString:item.pageName]) return NO;
    NSString *text = ZYTextForView(v) ?: @"";
    NSString *itemText = item.titleText ?: @"";
    if (![text isEqualToString:itemText]) return NO;
    if (item.fingerprint.length > 0) {
        if (![ZYFingerprintForView(v) isEqualToString:item.fingerprint]) return NO;
    } else {
        if (![ZYPathForView(v) isEqualToString:item.pathText]) return NO;
    }
    if (!item.isGlobal && item.contextText.length > 0) {
        if (![ZYContextTextForView(v) isEqualToString:item.contextText]) return NO;
    }
    return YES;
}

// 立刻试一次 (同步): 有规则对上就藏, 返回 YES. 只藏不移, 安全,
// view 一进窗口就能藏, 切换页面不闪. TabBar 的移除要改
// viewControllers, 不能在布局中途做, 立刻那次先跳过 (allowTabBar=NO),
// 等 0.3 秒后的复查再做.
static BOOL ZYTryApplyRulesNow(UIView *v, BOOL allowTabBar) {
    ZYHiddenItem *matched = nil;
    for (ZYHiddenItem *item in [zyHiddenItems copy]) {
        if (ZYViewMatchesRule(v, item)) { matched = item; break; }
    }
    if (!matched) return NO;
    if (![zyHiddenItems containsObject:matched]) return NO; // 规则已经被恢复删掉了
    if (!allowTabBar && matched.isRemoved && ZYIsInTabBar(v)) return NO;
    // 这条规则已经在管别的同款 view 了, 就克隆一条 item 来管这个.
    ZYHiddenItem *target = matched;
    if (matched.view && matched.view != v) {
        target = [[ZYHiddenItem alloc] init];
        target.ruleID = matched.ruleID;
        target.isRemoved = matched.isRemoved;
        target.remark = matched.remark;
        target.titleText = matched.titleText;
        target.className = matched.className;
        target.pageName = matched.pageName;
        target.pathText = matched.pathText;
        target.contextText = matched.contextText;
        target.fingerprint = matched.fingerprint;
        target.isGlobal = matched.isGlobal;
        target.date = matched.date;
        [zyHiddenItems addObject:target];
    }
    if (ZYApplyItemToViewAuto(target, v)) {
        ZYSortHiddenItems();
        ZYPostItemsChanged();
        return YES;
    }
    return NO;
}

// 一个 view 刚进窗口就检查: 有规则对上就自动再藏一次 (刷新 / 重启后靠这个).
// 已经打过标记的 view 不重复处理; 复用后内容变了 (Cell 被复用到另一篇帖子),
// 规则对不上了就把它放出来.
// v1.6 修闪退: v1.5 的自动重藏会真的把 view 从层级里移掉 (改约束、挪兄弟、
// 触发布局), 跟最右自己的布局打架, 页面一加载就卡住闪退. 现在自动重藏
// 只藏不移 (hidden=YES, 不动层级、不动约束、不触发布局), 不会跟 App 打架.
// v1.9 修闪一下: v1.6 的 0.3 秒延迟让控件先露出来闪一下才藏. 现在
// view 一进窗口就立刻试一次, 已经配好的直接藏, 切换页面不闪; 没对上
// 的可能是内容还没配好 (Cell 刚进窗口标签还没填), 再等 0.3 秒复查
// 一次兜底. 当时手动点的「移除」还是真的移除, 不受影响.
static void ZYApplyRulesToView(UIView *v) {
    if (!v.window) return;
    if (v.window == zyFloatWindow || v.window == zyPopupWindow || v.window == zyPickWindow) return;
    if (zyPickModeOn) return;
    NSString *appliedRuleID = objc_getAssociatedObject(v, &ZYRuleAppliedKey);
    if (appliedRuleID) {
        ZYHiddenItem *applied = ZYItemWithRuleID(appliedRuleID);
        if (applied && !ZYViewMatchesRule(v, applied)) {
            v.hidden = NO;
            objc_setAssociatedObject(v, &ZYRuleAppliedKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            if (applied.view == v) applied.view = nil;
            ZYPostItemsChanged();
        } else if (applied && v.hidden == NO) {
            // 规则还对得上, 但 App 自己又把它放出来了 (比如 Cell 复用时重置),
            // 再藏一次 (只改 hidden, 安全).
            v.hidden = YES;
        }
        return;
    }
    if (zyHiddenItems.count == 0) return;
    // 立刻试一次: 已经配好的直接藏, 切换页面不闪.
    if (ZYTryApplyRulesNow(v, NO)) return;
    // 没对上: 可能是内容还没配好. 只有类名 + 页面对得上的候选才排队
    // 0.3 秒后复查一次, 避免给每个 view 都排队.
    BOOL candidate = NO;
    for (ZYHiddenItem *item in zyHiddenItems) {
        if ([NSStringFromClass([v class]) isEqualToString:item.className] &&
            [ZYPageNameForView(v) isEqualToString:item.pageName]) { candidate = YES; break; }
    }
    if (!candidate) return;
    NSValue *pendingKey = [NSValue valueWithNonretainedObject:v];
    if ([zyRuleApplyPending containsObject:pendingKey]) return; // 已经在排队了
    [zyRuleApplyPending addObject:pendingKey];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(300 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        [zyRuleApplyPending removeObject:pendingKey];
        if (!v.window) return;
        if (objc_getAssociatedObject(v, &ZYRuleAppliedKey)) return;
        if (!ZYAutoApplyAllowed()) return; // 全局限流: 失控时先停 2 秒
        ZYTryApplyRulesNow(v, YES);
    });
}

// 全局限流: 5 秒内自动重藏超过 500 次就先停 2 秒, 防止失控循环把主线程拖死.
// 正常滑动一页也就几十次, 不会误伤.
static BOOL ZYAutoApplyAllowed(void) {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now < zyAutoApplyPausedUntil) return NO;
    if (now - zyAutoApplyWindowStart > 5) {
        zyAutoApplyWindowStart = now;
        zyAutoApplyCount = 0;
    }
    zyAutoApplyCount++;
    if (zyAutoApplyCount > 500) {
        zyAutoApplyPausedUntil = now + 2;
        zyAutoApplyCount = 0;
        return NO;
    }
    return YES;
}

static UIWindow *ZYKeyWindow(void) {
    // 只认 App 自己的窗. 我们自己的悬浮窗 (56x56) / 弹窗 / 点选窗
    // 绝不能当成 keyWindow: 一旦取到它们, 尺寸和点按坐标全错,
    // 点选窗顶部的提示条会被压成左上角的小药丸, 点页面也没反应.
    UIWindow *largest = nil;
    CGFloat largestArea = 0;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w == zyFloatWindow || w == zyPopupWindow || w == zyPickWindow) continue;
            if (w.isKeyWindow) return w;
            CGFloat area = w.bounds.size.width * w.bounds.size.height;
            if (area > largestArea) { largestArea = area; largest = w; }
        }
    }
    return largest;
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

// 把这个点上所有可见的 view 按前后排好 (最前面在先): 先钻子 view,
// 再把自己加进来, 这样底层图层也能一个个被选到.
static void ZYCollectViewsAtPoint(UIView *view, CGPoint pt, UIWindow *key, NSMutableArray<UIView *> *out) {
    for (UIView *sub in [view.subviews reverseObjectEnumerator]) {
        if (sub.hidden || sub.alpha < 0.01) continue;
        CGRect f = [key convertRect:sub.bounds fromView:sub];
        if (!CGRectContainsPoint(f, pt)) continue;
        ZYCollectViewsAtPoint(sub, pt, key, out);
        [out addObject:sub];
    }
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

static BOOL ZYIsInTabBar(UIView *v) {
    UIView *cur = v;
    while (cur) {
        if ([cur isKindOfClass:[UITabBar class]]) return YES;
        cur = cur.superview;
    }
    return NO;
}

// 如果目标在 TabBar 里 (比如底部的「右友」), 只移掉按钮 view 没用:
// TabBar 是按 items / viewControllers 排布的, 按钮没了槽位还在.
// 要把对应的那一页从 TabBarController 的 viewControllers 里拿掉,
// 槽位才会真的收掉; 恢复时再把那一页插回去. 成功返回 YES.
static BOOL ZYRemoveTabBarItemForView(ZYHiddenItem *item, UIView *target) {
    UITabBar *tabBar = nil;
    UIView *button = nil; // TabBar 的直接子 view (那个 tab 按钮)
    UIView *cur = target;
    while (cur) {
        if ([cur isKindOfClass:[UITabBar class]]) { tabBar = (UITabBar *)cur; break; }
        button = cur;
        cur = cur.superview;
    }
    if (!tabBar || !button) return NO;
    // 按 x 排一下 TabBar 里的按钮, 得到这个按钮是第几个 tab
    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    for (UIView *sub in tabBar.subviews) {
        NSString *cn = NSStringFromClass([sub class]);
        if ([cn containsString:@"TabBarButton"] || [sub isKindOfClass:[UIControl class]]) {
            [buttons addObject:sub];
        }
    }
    [buttons sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        if (a.frame.origin.x < b.frame.origin.x) return NSOrderedAscending;
        if (a.frame.origin.x > b.frame.origin.x) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSInteger index = [buttons indexOfObject:button];
    if (index == NSNotFound) return NO;
    // 找到 TabBarController (沿响应链找, 找不到再试 delegate)
    UITabBarController *tbc = nil;
    UIResponder *r = tabBar.nextResponder;
    while (r) {
        if ([r isKindOfClass:[UITabBarController class]]) { tbc = (UITabBarController *)r; break; }
        r = r.nextResponder;
    }
    if (!tbc && [tabBar.delegate isKindOfClass:[UITabBarController class]]) {
        tbc = (UITabBarController *)tabBar.delegate;
    }
    if (!tbc) return NO;
    if (index < 0 || index >= (NSInteger)tbc.viewControllers.count) return NO;
    // 记住被拿掉的那一页和位置, 恢复时插回去
    item.tabBarVC = tbc.viewControllers[index];
    item.tabBarIndex = index;
    item.tabBarController = tbc;
    NSMutableArray *vcs = [tbc.viewControllers mutableCopy];
    [vcs removeObjectAtIndex:(NSUInteger)index];
    [tbc setViewControllers:vcs animated:NO];
    return YES;
}

// 把一条规则真正落到一个 view 上 (隐藏或移除), 顺便给 view 打上标记,
// 免得 didMoveToWindow 又来重复处理它.
static BOOL ZYApplyItemToView(ZYHiddenItem *item, UIView *target) {
    if (!target || !target.superview) return NO;
    item.view = target;
    item.superview = target.superview;
    item.indexInSuperview = [target.superview.subviews indexOfObject:target];
    item.arrangedIndex = -1;
    if (!item.isRemoved) {
        target.hidden = YES;
    } else {
        UIView *parent = target.superview;
        // 在 TabBar 里: 按 TabBar 的办法整页拿掉, 槽位才会收掉.
        if (ZYRemoveTabBarItemForView(item, target)) {
            objc_setAssociatedObject(target, &ZYRuleAppliedKey, item.ruleID, OBJC_ASSOCIATION_COPY_NONATOMIC);
            return YES;
        }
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
    objc_setAssociatedObject(target, &ZYRuleAppliedKey, item.ruleID, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return YES;
}

// 自动重藏专用: 只藏不移. 刷新 / 重启后新出现的同款控件靠这个藏起来,
// 不动层级、不动约束、不触发布局, 就不会跟 App 自己的布局打架闪退.
// 注意: 就算是「移除」规则, 自动重藏也只藏, 那一块会留空但看不见;
// 当时手动点的「移除」还是真的移除. 恢复时照常放回来.
static BOOL ZYApplyItemToViewAuto(ZYHiddenItem *item, UIView *target) {
    if (!target || !target.superview) return NO;
    // 「移除」规则 + 目标在 TabBar 里: 把那一页从 viewControllers 拿掉,
    // 槽位才会收掉. 只在 0.3 秒后的复查里走这条路 (调用方保证).
    if (item.isRemoved && ZYRemoveTabBarItemForView(item, target)) {
        objc_setAssociatedObject(target, &ZYRuleAppliedKey, item.ruleID, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return YES;
    }
    item.view = target;
    item.superview = target.superview;
    item.indexInSuperview = [target.superview.subviews indexOfObject:target];
    item.arrangedIndex = -1;
    target.hidden = YES;
    objc_setAssociatedObject(target, &ZYRuleAppliedKey, item.ruleID, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return YES;
}

// 用户在点选卡片里点「隐藏 / 移除」: 建一条新规则, 立刻落到这个 view 上并存盘.
static BOOL ZYHideOrRemove(UIView *target, BOOL isRemove, NSString *remark) {
    if (!target || !target.superview) return NO;
    for (ZYHiddenItem *it in zyHiddenItems) {
        if (it.view == target) return NO; // 已经在列表里了, 不重复加
    }
    ZYHiddenItem *item = [[ZYHiddenItem alloc] init];
    item.ruleID = [[NSUUID UUID] UUIDString];
    item.isRemoved = isRemove;
    item.remark = remark ?: @"";
    item.titleText = ZYTextForView(target);
    item.className = NSStringFromClass([target class]);
    item.pageName = ZYPageNameForView(target);
    item.pathText = ZYPathForView(target);
    item.fingerprint = ZYFingerprintForView(target);
    // 范围选择: 卡片里「同款都藏」就只认指纹, 不看上下文;
    // 「只藏这一个」还要上下文也对得上.
    item.isGlobal = (zyPickScopeSegmented && zyPickScopeSegmented.selectedSegmentIndex == 1);
    item.contextText = item.isGlobal ? @"" : ZYContextTextForView(target);
    item.date = [NSDate date];
    if (!ZYApplyItemToView(item, target)) return NO;
    [zyHiddenItems addObject:item];
    ZYSortHiddenItems();
    ZYSaveRules();
    ZYPostItemsChanged();
    return YES;
}

// 把一条 item 管的那个 view 原样放回去 (能放多少放多少).
static void ZYRestoreOneItem(ZYHiddenItem *item) {
    // TabBar 的页: 把那一页插回 viewControllers, tab 就回来了.
    if (item.tabBarVC && item.tabBarController) {
        UITabBarController *tbc = item.tabBarController;
        NSMutableArray *vcs = [tbc.viewControllers mutableCopy] ?: [NSMutableArray array];
        NSInteger idx = item.tabBarIndex;
        if (idx < 0) idx = 0;
        if (idx > (NSInteger)vcs.count) idx = (NSInteger)vcs.count;
        [vcs insertObject:item.tabBarVC atIndex:(NSUInteger)idx];
        [tbc setViewControllers:vcs animated:NO];
        item.tabBarVC = nil;
        item.tabBarController = nil;
        return;
    }
    UIView *view = item.view;
    if (!view) return;
    objc_setAssociatedObject(view, &ZYRuleAppliedKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    UIView *parent = item.superview;
    if (!item.isRemoved) {
        view.hidden = NO;
        return;
    }
    if (!parent) { view.hidden = NO; return; } // 所在的页面已经不在了, 只把 view 本身放出来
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

// 恢复是按规则来的: 同一条规则藏掉的所有同款 view 一起放回来, 规则删掉并存盘.
// view 还没出现 (规则占位) 也能恢复, 就是删规则, 下次出现就不再藏了.
static BOOL ZYRestoreItem(id itemObj) {
    if (![itemObj isKindOfClass:[ZYHiddenItem class]]) return NO;
    ZYHiddenItem *item = (ZYHiddenItem *)itemObj;
    if (!item.ruleID) return NO;
    NSArray *same = [zyHiddenItems filteredArrayUsingPredicate:
        [NSPredicate predicateWithFormat:@"ruleID == %@", item.ruleID]];
    for (ZYHiddenItem *it in same) ZYRestoreOneItem(it);
    [zyHiddenItems removeObjectsInArray:same];
    ZYSaveRules();
    ZYPostItemsChanged();
    return YES;
}

// ---------- popup view controller ----------
// 弹窗是独立的居中卡片: 自己占一个全屏 window (遮罩 + 正中间的卡片),
// 不从 App 的 ViewController 里 present, 也不贴在 56x56 的悬浮窗上.
@interface ZYHidePopupViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UISwitch *modeSwitch;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UILabel *countLabel;
@end

@implementation ZYHidePopupViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    // 全屏半透明遮罩, 点遮罩空白处收起.
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    UITapGestureRecognizer *dimTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(zyDimTapped:)];
    [self.view addGestureRecognizer:dimTap];
    // 正中间的卡片.
    self.cardView = [[UIView alloc] init];
    self.cardView.backgroundColor = [UIColor systemBackgroundColor];
    self.cardView.layer.cornerRadius = 16;
    self.cardView.clipsToBounds = YES;
    self.cardView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.cardView];
    CGFloat cardH = MIN(520, [UIScreen mainScreen].bounds.size.height * 0.72);
    [NSLayoutConstraint activateConstraints:@[
        [self.cardView.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.cardView.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.cardView.widthAnchor constraintEqualToAnchor:self.view.widthAnchor constant:-48],
        [self.cardView.heightAnchor constraintEqualToConstant:cardH],
    ]];
    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = @"隐藏控件";
    titleLabel.font = [UIFont boldSystemFontOfSize:17];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:titleLabel];
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [closeBtn setTitle:@"关闭" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:15];
    [closeBtn addTarget:self action:@selector(zyClose) forControlEvents:UIControlEventTouchUpInside];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:closeBtn];
    // 开关行
    UIView *switchRow = [[UIView alloc] init];
    switchRow.backgroundColor = [UIColor secondarySystemBackgroundColor];
    switchRow.layer.cornerRadius = 12;
    switchRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:switchRow];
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
    [self.cardView addSubview:self.countLabel];
    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.text = @"还没有隐藏的控件。\n打开上面的开关, 点一下页面上的控件就能藏起来。";
    self.emptyLabel.font = [UIFont systemFontOfSize:14];
    self.emptyLabel.textColor = [UIColor secondaryLabelColor];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:self.emptyLabel];
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.topAnchor constraintEqualToAnchor:self.cardView.topAnchor constant:16],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:20],
        [closeBtn.centerYAnchor constraintEqualToAnchor:titleLabel.centerYAnchor],
        [closeBtn.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-16],
        [switchRow.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:12],
        [switchRow.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:16],
        [switchRow.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-16],
        [switchLabel.topAnchor constraintEqualToAnchor:switchRow.topAnchor constant:12],
        [switchLabel.leadingAnchor constraintEqualToAnchor:switchRow.leadingAnchor constant:16],
        [switchHint.topAnchor constraintEqualToAnchor:switchLabel.bottomAnchor constant:4],
        [switchHint.leadingAnchor constraintEqualToAnchor:switchRow.leadingAnchor constant:16],
        [switchHint.trailingAnchor constraintEqualToAnchor:self.modeSwitch.leadingAnchor constant:-8],
        [switchHint.bottomAnchor constraintEqualToAnchor:switchRow.bottomAnchor constant:-12],
        [self.modeSwitch.centerYAnchor constraintEqualToAnchor:switchRow.centerYAnchor],
        [self.modeSwitch.trailingAnchor constraintEqualToAnchor:switchRow.trailingAnchor constant:-16],
        [self.countLabel.topAnchor constraintEqualToAnchor:switchRow.bottomAnchor constant:20],
        [self.countLabel.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:20],
        [self.emptyLabel.topAnchor constraintEqualToAnchor:self.countLabel.bottomAnchor constant:24],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:32],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-32],
        [self.tableView.topAnchor constraintEqualToAnchor:self.countLabel.bottomAnchor constant:8],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:8],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-8],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.cardView.bottomAnchor constant:-16],
    ]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(zyItemsChanged) name:@"ZYHiddenItemsChanged" object:nil];
    [self zyItemsChanged];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.modeSwitch.on = zyPickModeOn;
    [self zyItemsChanged];
}
- (void)zyDimTapped:(UITapGestureRecognizer *)tap {
    CGPoint pt = [tap locationInView:self.view];
    if (CGRectContainsPoint(self.cardView.frame, pt)) return; // 点在卡片里, 不收起
    ZYHidePopup();
}
- (void)zyItemsChanged {
    NSUInteger n = zyHiddenItems.count;
    self.countLabel.text = n > 0 ? [NSString stringWithFormat:@"已隐藏 / 已移除 (%lu)", (unsigned long)n] : @"已隐藏 / 已移除";
    self.emptyLabel.hidden = n > 0;
    self.tableView.hidden = n == 0;
    [self.tableView reloadData];
}
- (void)zyClose { ZYHidePopup(); }
- (void)zySwitchChanged:(UISwitch *)sw {
    if (sw.on) {
        ZYHidePopup();
        ZYEnterPickMode();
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
    // view 还没出现 (重启后规则占位): 只显示规则已保存, 恢复就是删规则.
    NSString *state = item.view ? (item.isRemoved ? @"已移除" : @"已隐藏") : @"规则已保存";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@%@", state, item.className, item.pageName, item.isGlobal ? @" · 同款都藏" : @""];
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
    ZYRestoreItem(item); // 按规则恢复: 同款全部放回来, 规则删掉并存盘
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end

// ---------- helper: target for buttons / gestures ----------
@interface ZYHideHelper : NSObject <UIGestureRecognizerDelegate>
- (void)floatTapped;
- (void)floatDragged:(UIPanGestureRecognizer *)pan;
- (void)pickTapped:(UITapGestureRecognizer *)tap;
- (void)pickDoneTapped;
- (void)pickListTapped;
- (void)pickHideTapped;
- (void)pickRemoveTapped;
- (void)pickCancelTapped;
- (void)pickLayerUpTapped;
- (void)pickLayerDownTapped;
- (void)pickToolbarLongPressed:(UILongPressGestureRecognizer *)g;
- (void)pickSheetLongPressed:(UILongPressGestureRecognizer *)g;
- (void)pickKeyboardWillShow:(NSNotification *)n;
- (void)pickKeyboardWillHide:(NSNotification *)n;
@end

@implementation ZYHideHelper
- (void)floatTapped {
    if (zyPickModeOn) { ZYExitPickMode(); return; }
    ZYShowPopup();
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
// Flex3 式点选: 点中立刻红框标出, 底部弹出操作卡片; 点到空白给一句提示.
// 同一个点再点, 就往下一层钻 (底层的图层这样才能选到).
- (void)pickTapped:(UITapGestureRecognizer *)tap {
    CGPoint pt = [tap locationInView:zyPickWindow];
    // 点在顶部工具条 / 底部操作卡片里, 不是点选页面.
    if (zyPickToolbar && CGRectContainsPoint(zyPickToolbar.frame, pt)) return;
    if (zyPickSheet && CGRectContainsPoint(zyPickSheet.frame, pt)) return;
    UIWindow *key = ZYKeyWindow();
    if (!key) { ZYExitPickMode(); return; }
    CGPoint inKey = [key convertPoint:pt fromWindow:zyPickWindow];
    BOOL sameSpot = zyPickCandidates != nil &&
        hypot(inKey.x - zyPickLastPoint.x, inKey.y - zyPickLastPoint.y) < 24;
    if (!sameSpot) {
        NSMutableArray<UIView *> *raw = [NSMutableArray array];
        ZYCollectViewsAtPoint(key, inKey, key, raw);
        NSMutableArray<UIView *> *cands = [NSMutableArray array];
        for (UIView *v in raw) {
            UIView *m = ZYMeaningfulView(v);
            if (m && ![cands containsObject:m]) [cands addObject:m];
        }
        zyPickCandidates = cands;
        zyPickCandidateIndex = 0;
        zyPickLastPoint = inKey;
    } else {
        zyPickCandidateIndex = (zyPickCandidateIndex + 1) % zyPickCandidates.count;
    }
    if (zyPickCandidates.count == 0) {
        ZYShowPickToast(@"这里没有可隐藏的控件，试试里面的按钮或文字");
        return;
    }
    ZYShowPickSheet();
}
- (void)pickDoneTapped {
    ZYExitPickMode();
}
// 不退出点选, 直接打开恢复列表 (弹窗盖在点选上面, 关掉弹窗后点选还在).
- (void)pickListTapped {
    ZYShowPopup();
}
- (void)pickHideTapped {
    if (!zyPickSheetTarget) { ZYHidePickSheet(); return; }
    NSString *remark = zyPickRemarkField.text ?: @"";
    UIView *t = zyPickSheetTarget;
    NSString *name = remark.length > 0 ? remark : ZYTextForView(t);
    if (ZYHideOrRemove(t, NO, remark)) ZYShowPickToast([NSString stringWithFormat:@"已隐藏：%@", name]);
    [zyHighlightView removeFromSuperview];
    zyHighlightView = nil;
    ZYHidePickSheet();
}
- (void)pickRemoveTapped {
    if (!zyPickSheetTarget) { ZYHidePickSheet(); return; }
    NSString *remark = zyPickRemarkField.text ?: @"";
    UIView *t = zyPickSheetTarget;
    NSString *name = remark.length > 0 ? remark : ZYTextForView(t);
    if (ZYHideOrRemove(t, YES, remark)) ZYShowPickToast([NSString stringWithFormat:@"已移除：%@", name]);
    [zyHighlightView removeFromSuperview];
    zyHighlightView = nil;
    ZYHidePickSheet();
}
- (void)pickCancelTapped {
    [zyHighlightView removeFromSuperview];
    zyHighlightView = nil;
    ZYHidePickSheet();
}
// 上层 = 往前 (更上面那层), 下层 = 往后 (更底层那层).
- (void)pickLayerUpTapped {
    if (!zyPickCandidates || zyPickCandidates.count == 0) return;
    if (zyPickCandidateIndex > 0) {
        zyPickCandidateIndex -= 1;
        ZYRefreshPickSelection();
    }
}
- (void)pickLayerDownTapped {
    if (!zyPickCandidates || zyPickCandidates.count == 0) return;
    if (zyPickCandidateIndex < (NSInteger)zyPickCandidates.count - 1) {
        zyPickCandidateIndex += 1;
        ZYRefreshPickSelection();
    }
}
// 顶部工具条长按可拖动: 长按住 0.35 秒后拖着走, 松手停住.
- (void)pickToolbarLongPressed:(UILongPressGestureRecognizer *)g {
    if (!zyPickToolbar || !zyPickWindow) return;
    UIView *rootView = zyPickWindow.rootViewController.view;
    if (g.state == UIGestureRecognizerStateBegan) {
        // 从 Auto Layout 切换到 frame, 才能拖着走.
        [NSLayoutConstraint deactivateConstraints:zyPickToolbarConstraints];
        zyPickToolbarConstraints = nil;
        zyPickToolbar.translatesAutoresizingMaskIntoConstraints = YES;
        zyPickDragStartCenter = zyPickToolbar.center;
        zyPickDragStartPoint = [g locationInView:rootView];
        zyPickToolbar.alpha = 0.85;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGPoint p = [g locationInView:rootView];
        CGPoint c = zyPickDragStartCenter;
        c.x += p.x - zyPickDragStartPoint.x;
        c.y += p.y - zyPickDragStartPoint.y;
        CGRect screen = [UIScreen mainScreen].bounds;
        CGFloat hw = zyPickToolbar.frame.size.width / 2;
        CGFloat hh = zyPickToolbar.frame.size.height / 2;
        c.x = MAX(hw, MIN(screen.size.width - hw, c.x));
        c.y = MAX(hh, MIN(screen.size.height - hh, c.y));
        zyPickToolbar.center = c;
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        zyPickToolbar.alpha = 1.0;
    }
}
// 底部卡片长按可上下拖动: 长按住 0.35 秒后拖着走, 松手停住.
- (void)pickSheetLongPressed:(UILongPressGestureRecognizer *)g {
    if (!zyPickSheet || !zyPickWindow) return;
    UIView *rootView = zyPickWindow.rootViewController.view;
    if (g.state == UIGestureRecognizerStateBegan) {
        zyPickDragStartCenter = zyPickSheet.center;
        zyPickDragStartPoint = [g locationInView:rootView];
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGPoint p = [g locationInView:rootView];
        CGFloat dy = p.y - zyPickDragStartPoint.y;
        CGRect screen = [UIScreen mainScreen].bounds;
        CGFloat h = zyPickSheet.frame.size.height;
        CGFloat y = zyPickDragStartCenter.y + dy - h / 2; // 换算成 origin.y
        y = MAX(40, MIN(screen.size.height - 140, y)); // 上下都至少留一点能拖回去
        CGRect f = zyPickSheet.frame;
        f.origin.y = y;
        zyPickSheet.frame = f;
        zyPickSheetBaseY = y; // 键盘收起时回到拖完的位置
    }
}
// 长按拖动只认空白处 / 文字处, 不抢按钮和输入框的手势.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    if (gr == zyPickSheetLongPress || gr == zyPickToolbarLongPress) {
        if ([touch.view isKindOfClass:[UIControl class]]) return NO;
    }
    return YES;
}
- (void)pickKeyboardWillShow:(NSNotification *)n {
    if (!zyPickSheet) return;
    CGRect kb = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat h = kb.size.height;
    if (h <= 0) return;
    CGRect f = zyPickSheet.frame;
    f.origin.y = zyPickSheetBaseY - h;
    [UIView animateWithDuration:0.25 animations:^{
        zyPickSheet.frame = f;
    }];
}
- (void)pickKeyboardWillHide:(NSNotification *)n {
    if (!zyPickSheet) return;
    CGRect f = zyPickSheet.frame;
    f.origin.y = zyPickSheetBaseY;
    [UIView animateWithDuration:0.25 animations:^{
        zyPickSheet.frame = f;
    }];
}
@end

// ---------- show / pick / float ----------
// 弹窗是自己的独立 window, 层级比悬浮窗还高 (Alert+30), 全屏遮罩,
// 卡片居中, 跟 56x56 的悬浮窗没有任何从属关系.
static void ZYShowPopup(void) {
    if (zyPopupWindow) return;
    UIWindowScene *scene = ZYWindowScene();
    if (!scene) return;
    CGRect frame = [UIScreen mainScreen].bounds;
    zyPopupWindow = [[UIWindow alloc] initWithWindowScene:scene];
    zyPopupWindow.frame = frame;
    zyPopupWindow.windowLevel = UIWindowLevelAlert + 30;
    zyPopupWindow.backgroundColor = [UIColor clearColor];
    ZYHidePopupViewController *vc = [[ZYHidePopupViewController alloc] init];
    zyPopupWindow.rootViewController = vc;
    zyPopupWindow.hidden = NO;
}

static void ZYHidePopup(void) {
    zyPopupWindow.hidden = YES;
    zyPopupWindow = nil;
}

// 底部操作卡片 (Flex3 式): 点中的控件信息 + 备注输入 + 隐藏 / 移除 / 取消,
// 下面还有一层级行: 第 x / y 层 + 上层 / 下层按钮.
// v1.6: 卡片按 Figma 玻璃样式 (图一那张卡片: Refraction 31 / Depth 20 /
// Frost 100 / Light 45): 深色磨砂 (超薄深色材质 + 黑色遮罩), 后面的
// 页面透出来但被磨砂糊住, 边缘一圈淡淡的高光描边, 再加柔和阴影.
// 卡片本身是深色的, 所以里面的文字和按钮都用浅色. 长按可上下拖动.
static void ZYShowPickSheet(void) {
    ZYHidePickSheet();
    if (!zyPickWindow) return;
    UIView *rootView = zyPickWindow.rootViewController.view;
    CGRect screen = [UIScreen mainScreen].bounds;
    CGFloat W = screen.size.width;
    CGFloat sheetH = 268;
    zyPickSheetBaseY = screen.size.height - sheetH;
    // v1.9: 卡片点中直接出现在最终位置, 不再从底部滑上来.
    UIView *sheet = [[UIView alloc] initWithFrame:CGRectMake(0, zyPickSheetBaseY, W, sheetH + 40)];
    sheet.backgroundColor = [UIColor clearColor];
    sheet.layer.cornerRadius = 16;
    sheet.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
    sheet.layer.borderWidth = 1;
    sheet.layer.shadowColor = [UIColor blackColor].CGColor;
    sheet.layer.shadowOpacity = 0.4;
    sheet.layer.shadowRadius = 18;
    sheet.layer.shadowOffset = CGSizeMake(0, 8);
    sheet.clipsToBounds = NO; // 阴影要露出来, 圆角靠里面的磨砂层
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    blur.frame = sheet.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    blur.backgroundColor = [UIColor colorWithWhite:0 alpha:0.30]; // 再压暗一层, 像 Figma 卡片那样深; v1.7 再透一点
    blur.layer.cornerRadius = 16;
    blur.clipsToBounds = YES;
    [sheet addSubview:blur];
    UIView *content = blur.contentView;
    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 14, W - 32, 22)];
    titleLabel.font = [UIFont boldSystemFontOfSize:16];
    titleLabel.textColor = [UIColor whiteColor];
    [content addSubview:titleLabel];
    zyPickSheetTitleLabel = titleLabel;
    UILabel *subLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, W - 32, 16)];
    subLabel.font = [UIFont systemFontOfSize:12];
    subLabel.textColor = [UIColor colorWithWhite:1 alpha:0.65];
    [content addSubview:subLabel];
    zyPickSheetSubLabel = subLabel;
    UITextField *remark = [[UITextField alloc] initWithFrame:CGRectMake(16, 64, W - 32, 38)];
    remark.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"备注：这是什么控件/按钮，例如：顶部广告条" attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.5]}];
    remark.borderStyle = UITextBorderStyleNone;
    remark.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    remark.textColor = [UIColor whiteColor];
    remark.font = [UIFont systemFontOfSize:14];
    remark.layer.cornerRadius = 8;
    remark.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    remark.layer.borderWidth = 0.5;
    remark.clipsToBounds = YES;
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 38)];
    remark.leftView = pad;
    remark.leftViewMode = UITextFieldViewModeAlways;
    [content addSubview:remark];
    zyPickRemarkField = remark;
    // 范围选择: 「只藏这一个」只认这一个控件 (指纹 + 所在帖子的上下文
    // 都要对上); 「同款都藏」只认指纹, 同一页里长得一样的都藏掉
    // (比如所有广告位、所有「关注」按钮). 默认只藏这一个.
    UISegmentedControl *scope = [[UISegmentedControl alloc] initWithItems:@[@"只藏这一个", @"同款都藏"]];
    scope.frame = CGRectMake(16, 110, W - 32, 30);
    scope.selectedSegmentIndex = 0;
    scope.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    scope.selectedSegmentTintColor = [UIColor colorWithWhite:1 alpha:0.25];
    [scope setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor]} forState:UIControlStateNormal];
    [scope setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor]} forState:UIControlStateSelected];
    [content addSubview:scope];
    zyPickScopeSegmented = scope;
    CGFloat bw = (W - 32 - 16) / 3;
    NSArray<NSString *> *titles = @[@"隐藏", @"移除", @"取消"];
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(16 + i * (bw + 8), 148, bw, 44);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:16];
        b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
        b.layer.cornerRadius = 10;
        if (i == 0) [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        if (i == 1) [b setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
        if (i == 2) [b setTitleColor:[UIColor colorWithWhite:1 alpha:0.75] forState:UIControlStateNormal];
        SEL sel = i == 0 ? @selector(pickHideTapped) : (i == 1 ? @selector(pickRemoveTapped) : @selector(pickCancelTapped));
        [b addTarget:zyHelper action:sel forControlEvents:UIControlEventTouchUpInside];
        [content addSubview:b];
    }
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(16, 200, W - 32, 16)];
    hint.text = @"隐藏：位置留空，随时恢复　·　移除：腾出位置　·　长按卡片可拖动";
    hint.font = [UIFont systemFontOfSize:11];
    hint.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    [content addSubview:hint];
    UILabel *layerLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 224, 170, 28)];
    layerLabel.font = [UIFont systemFontOfSize:13];
    layerLabel.textColor = [UIColor colorWithWhite:1 alpha:0.65];
    [content addSubview:layerLabel];
    zyPickSheetLayerLabel = layerLabel;
    UIButton *up = [UIButton buttonWithType:UIButtonTypeSystem];
    up.frame = CGRectMake(W - 16 - 56 * 2 - 8, 224, 56, 28);
    [up setTitle:@"上层" forState:UIControlStateNormal];
    up.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [up setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    up.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    up.layer.cornerRadius = 8;
    [up addTarget:zyHelper action:@selector(pickLayerUpTapped) forControlEvents:UIControlEventTouchUpInside];
    [content addSubview:up];
    zyPickLayerUpButton = up;
    UIButton *down = [UIButton buttonWithType:UIButtonTypeSystem];
    down.frame = CGRectMake(W - 16 - 56, 224, 56, 28);
    [down setTitle:@"下层" forState:UIControlStateNormal];
    down.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [down setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    down.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    down.layer.cornerRadius = 8;
    [down addTarget:zyHelper action:@selector(pickLayerDownTapped) forControlEvents:UIControlEventTouchUpInside];
    [content addSubview:down];
    zyPickLayerDownButton = down;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:zyHelper action:@selector(pickSheetLongPressed:)];
    lp.minimumPressDuration = 0.35;
    lp.delegate = (id<UIGestureRecognizerDelegate>)zyHelper;
    [sheet addGestureRecognizer:lp];
    zyPickSheetLongPress = lp;
    zyPickSheet = sheet;
    [rootView addSubview:sheet];
    [[NSNotificationCenter defaultCenter] addObserver:zyHelper selector:@selector(pickKeyboardWillShow:) name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:zyHelper selector:@selector(pickKeyboardWillHide:) name:UIKeyboardWillHideNotification object:nil];
    ZYRefreshPickSelection();
}

// 按当前选中的层级刷新红框和卡片内容.
static void ZYRefreshPickSelection(void) {
    if (!zyPickCandidates || zyPickCandidates.count == 0) return;
    if (zyPickCandidateIndex < 0) zyPickCandidateIndex = 0;
    if (zyPickCandidateIndex >= (NSInteger)zyPickCandidates.count) zyPickCandidateIndex = (NSInteger)zyPickCandidates.count - 1;
    UIView *target = zyPickCandidates[zyPickCandidateIndex];
    UIWindow *key = ZYKeyWindow();
    [zyHighlightView removeFromSuperview];
    zyHighlightView = nil;
    if (key) {
        zyHighlightView = [[UIView alloc] initWithFrame:[key convertRect:target.bounds fromView:target]];
        zyHighlightView.layer.borderColor = [UIColor systemRedColor].CGColor;
        zyHighlightView.layer.borderWidth = 2;
        zyHighlightView.userInteractionEnabled = NO;
        [key addSubview:zyHighlightView];
    }
    zyPickSheetTarget = target;
    if (zyPickSheetTitleLabel) {
        NSString *desc = ZYTextForView(target);
        zyPickSheetTitleLabel.text = desc.length > 0
            ? [NSString stringWithFormat:@"%@ (%@)", NSStringFromClass([target class]), desc]
            : NSStringFromClass([target class]);
    }
    if (zyPickSheetSubLabel) zyPickSheetSubLabel.text = ZYPathForView(target);
    if (zyPickSheetLayerLabel) {
        zyPickSheetLayerLabel.text = [NSString stringWithFormat:@"层级：第 %ld / %ld 层", (long)zyPickCandidateIndex + 1, (long)zyPickCandidates.count];
    }
    if (zyPickLayerUpButton) zyPickLayerUpButton.enabled = zyPickCandidateIndex > 0;
    if (zyPickLayerDownButton) zyPickLayerDownButton.enabled = zyPickCandidateIndex < (NSInteger)zyPickCandidates.count - 1;
}

static void ZYHidePickSheet(void) {
    [[NSNotificationCenter defaultCenter] removeObserver:zyHelper name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:zyHelper name:UIKeyboardWillHideNotification object:nil];
    [zyPickRemarkField resignFirstResponder];
    [zyPickSheet removeFromSuperview];
    zyPickSheetLongPress = nil;
    zyPickSheet = nil;
    zyPickSheetTarget = nil;
    zyPickRemarkField = nil;
    zyPickScopeSegmented = nil;
    zyPickSheetTitleLabel = nil;
    zyPickSheetSubLabel = nil;
    zyPickSheetLayerLabel = nil;
    zyPickLayerUpButton = nil;
    zyPickLayerDownButton = nil;
}

static void ZYShowPickToast(NSString *text) {
    if (!zyPickWindow) return;
    [zyPickToast removeFromSuperview];
    zyPickToast = nil;
    UIView *rootView = zyPickWindow.rootViewController.view;
    UILabel *toast = [[UILabel alloc] init];
    toast.text = text;
    toast.font = [UIFont boldSystemFontOfSize:14];
    toast.textColor = [UIColor whiteColor];
    toast.backgroundColor = [UIColor colorWithWhite:0 alpha:0.8];
    toast.textAlignment = NSTextAlignmentCenter;
    toast.layer.cornerRadius = 8;
    toast.clipsToBounds = YES;
    [toast sizeToFit];
    CGRect screen = [UIScreen mainScreen].bounds;
    CGFloat w = MIN(screen.size.width - 48, toast.frame.size.width + 32);
    toast.frame = CGRectMake((screen.size.width - w) / 2, 120, w, 36);
    [rootView addSubview:toast];
    zyPickToast = toast;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.3 animations:^{
            toast.alpha = 0;
        } completion:^(BOOL finished) {
            [toast removeFromSuperview];
            if (zyPickToast == toast) zyPickToast = nil;
        }];
    });
}

static void ZYEnterPickMode(void) {
    if (zyPickWindow) return;
    zyPickModeOn = YES;
    // 点选窗直接用屏幕尺寸建, 不再拿 keyWindow 的 bounds (之前拿错成
    // 56x56 的悬浮窗, 顶条被压成左上角的小药丸, 点按也跟着错位).
    CGRect screen = [UIScreen mainScreen].bounds;
    UIWindowScene *scene = ZYWindowScene();
    if (scene) {
        zyPickWindow = [[UIWindow alloc] initWithWindowScene:scene];
    } else {
        zyPickWindow = [[UIWindow alloc] initWithFrame:screen];
    }
    zyPickWindow.frame = screen;
    zyPickWindow.windowLevel = UIWindowLevelAlert + 20;
    zyPickWindow.backgroundColor = [UIColor clearColor];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    zyPickWindow.rootViewController = root;
    // Flex3 式顶部工具条: 深色宽条, 贴在屏幕顶部, 一眼能看到;
    // 长按可拖动, 挡住想选的就把它挪开; 背景跟底部卡片同一套玻璃
    // (超薄深色磨砂 + 黑色遮罩 + 高光描边).
    UIView *bar = [[UIView alloc] init];
    bar.backgroundColor = [UIColor clearColor];
    bar.layer.cornerRadius = 12;
    bar.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.4].CGColor;
    bar.layer.borderWidth = 1;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [root.view addSubview:bar];
    zyPickToolbar = bar;
    UIVisualEffectView *barBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    barBlur.backgroundColor = [UIColor colorWithWhite:0 alpha:0.30];
    barBlur.layer.cornerRadius = 12;
    barBlur.clipsToBounds = YES;
    barBlur.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:barBlur];
    [NSLayoutConstraint activateConstraints:@[
        [barBlur.topAnchor constraintEqualToAnchor:bar.topAnchor],
        [barBlur.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [barBlur.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [barBlur.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor],
    ]];
    UILabel *label = [[UILabel alloc] init];
    label.text = @"点选模式 · 长按可拖";
    label.textColor = [UIColor whiteColor];
    label.font = [UIFont boldSystemFontOfSize:14];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:label];
    // 「列表」: 不用退出点选就能直接打开恢复列表, 关掉弹窗后点选还在.
    UIButton *list = [UIButton buttonWithType:UIButtonTypeSystem];
    [list setTitle:@"列表" forState:UIControlStateNormal];
    [list setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    list.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [list addTarget:zyHelper action:@selector(pickListTapped) forControlEvents:UIControlEventTouchUpInside];
    list.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:list];
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"退出" forState:UIControlStateNormal];
    [done setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    done.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [done addTarget:zyHelper action:@selector(pickDoneTapped) forControlEvents:UIControlEventTouchUpInside];
    done.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:done];
    zyPickToolbarConstraints = @[
        [bar.topAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.topAnchor constant:8],
        [bar.leadingAnchor constraintEqualToAnchor:root.view.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:root.view.trailingAnchor constant:-16],
        [bar.heightAnchor constraintEqualToConstant:48],
    ];
    [NSLayoutConstraint activateConstraints:zyPickToolbarConstraints];
    [NSLayoutConstraint activateConstraints:@[
        [label.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [label.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:16],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:list.leadingAnchor constant:-8],
        [list.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [list.trailingAnchor constraintEqualToAnchor:done.leadingAnchor constant:-8],
        [done.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [done.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-16],
    ]];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:zyHelper action:@selector(pickToolbarLongPressed:)];
    lp.minimumPressDuration = 0.35;
    lp.delegate = (id<UIGestureRecognizerDelegate>)zyHelper;
    [bar addGestureRecognizer:lp];
    zyPickToolbarLongPress = lp;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:zyHelper action:@selector(pickTapped:)];
    [root.view addGestureRecognizer:tap];
    zyPickWindow.hidden = NO;
}

static void ZYExitPickMode(void) {
    zyPickModeOn = NO;
    ZYHidePickSheet();
    [zyPickToast removeFromSuperview];
    zyPickToast = nil;
    zyPickToolbar = nil;
    zyPickToolbarConstraints = nil;
    zyPickToolbarLongPress = nil;
    zyPickCandidates = nil;
    zyPickCandidateIndex = 0;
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
    btn.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.92];
    btn.layer.cornerRadius = 28;
    btn.layer.borderColor = [UIColor whiteColor].CGColor;
    btn.layer.borderWidth = 1.5;
    btn.clipsToBounds = YES;
    [btn setTitle:@"隐藏" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    btn.titleLabel.adjustsFontSizeToFitWidth = YES;
    [btn addTarget:zyHelper action:@selector(floatTapped) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:zyHelper action:@selector(floatDragged:)];
    [btn addGestureRecognizer:pan];
    [root.view addSubview:btn];
    zyFloatWindow.hidden = NO;
}

%ctor {
    zyHiddenItems = [NSMutableArray array];
    zyRuleApplyPending = [NSMutableSet set];
    zyHelper = [[ZYHideHelper alloc] init];
    ZYLoadRules(); // 上次的操作 (规则) 读回来, 恢复列表里还能看到
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1500 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        ZYSetupFloatButton();
    });
}

// 规则重藏的入口: 任何 view 刚进窗口就检查一次, 刷新 / 重启后新出现的
// 同款控件靠这个自动再藏一次.
%hook UIView
- (void)didMoveToWindow {
    %orig;
    ZYApplyRulesToView(self);
}
%end
