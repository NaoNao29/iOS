#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// ZuiyouGlassTabBar v1.4 - 最右 (cn.xiaochuankeji.tieba, 7.5.6) 液态玻璃 TabBar
//
// 底部 TabBar 变成悬浮的液态玻璃胶囊 (像 iOS 26 的 TabBar):
// 圆角胶囊悬浮在内容上面, 深色磨砂 (超薄深色材质 + 黑色遮罩),
// 边缘一圈淡淡的高光描边, 柔和阴影; 选中的 tab 下面有一圈更暗的
// 高亮胶囊. 开关在最右「设置」页的最顶部 (一张卡片 + UISwitch),
// 开关即时生效, 不用重启, 状态存在独立的偏好设置里.
//
// v1.1 彻底重写 TabBar 部分: 之前三个版本全都没打中. 最右的底部栏
// 根本不是系统的 UITabBar / UITabBarController, 是一个 NSObject
// (ZYTabBarController) 管着一个自定义的 footerView (里面是 5 个
// UIButton + UILabel), 所以钩 UITabBar / UITabBarController 一个
// 都没跑起来, TabBar 一点没变 (设置页开关是另一个钩子, 所以是好的).
// 现在直接钩 ZYTabBarController: 在它建 footer 和布局的时候上玻璃,
// 选中的 tab 变了就移动高亮.
// (依据: 最右头文件 ZYTabBarController.h, : NSObject, ivar 有
// _footerView / _footerBgView / _homeButton / _discoveryButton /
// _publisherButton / _messageButton / _profileButton 等.)
// v1.0.1 修启动闪退: 布局中途不要直接改 view, 要排队到布局结束后的
// 下一轮主线程再做 (跟之前 ZuiyouHide v1.5 布局中途改 view 会闪退
// 是同一个教训).
// v1.2 调质感 (用户发了两个视频对比): v1.1 的胶囊是不透的黑色,
// 选中的高亮是一团黑斑, 跟 App Store 的 iOS 27 液态玻璃差太多.
// 参考是透的灰玻璃 (能看到后面内容糊着透出来), 高亮只是比胶囊
// 稍微暗一点的软椭圆. 改法: 磨砂上的黑色遮罩去掉, 改成淡白提亮
// (白 0.12), 描边白 0.4 -> 0.25, 阴影 0.35 -> 0.25, 高亮黑 0.30
// -> 0.20, 胶囊上下收紧一点.
// v1.3 换真液态玻璃: v1.2 只是把磨砂调透了, 还是没有液态玻璃的
// 折射和玻璃光泽 (普通磨砂只能糊, 不能像水一样折). iOS 26+ 有
// 真的液态玻璃 API (UIGlassEffect, UIVisualEffect 的子类), 用户
// 是 iOS 27, 直接用它. 胶囊改成 UIGlassEffect, 老系统回退到磨砂.
// 注意: 真玻璃不能用 layer.cornerRadius 裁形状 (iOS 26 上不生效),
// 得套一层裁剪 view (clipsToBounds) 把它裁成胶囊; 外层要留阴影
// 所以不能裁, 只能再套一层.
// v1.4 修用户截图反馈的三点: ① 胶囊是对的, 但底下还有背景挡着,
// 看着不透明 (除了 _footerBgView, footer 里可能还有别的背景图,
// 这回把 footer 里的背景图全藏掉); ② 胶囊位置偏低, 整体往上 8pt
// (按钮和文字跟着一起上移, 用记下的原始位置算, 不会越移越歪);
// ③ 高亮那块黑的也要做液态玻璃, 而且之前点的 tab 和高亮对不上
// (setSelectedIndex 不一定在点的时候调, 这回直接钩点按钮的方法
// clickHomeButton / clickDiscoveryButton / clickMessageButton /
// clickProfileButton, 点哪个高亮就滑到哪个, 动画也回来了; 发布
// 那个 + 号不是 tab, 高亮不动).

// 最右设置页 (头文件里有, ZYViewController 的子类, 自带 tableView).
@interface ZYSettingsViewController : UIViewController
@property (nonatomic, strong) UITableView *tableView;
@end

// 最右真正的 TabBar 管理者 (头文件 ZYTabBarController.h).
@interface ZYTabBarController : NSObject
- (void)buildFooterView;
- (void)viewDidLayoutSubviews;
- (void)refreshAllPointFrame;
- (void)setSelectedIndex:(NSUInteger)index;
- (void)__setSelectedIndexStyleWithIndex:(NSInteger)index;
- (void)clickHomeButton:(id)sender;
- (void)clickDiscoveryButton:(id)sender;
- (void)clickMessageButton:(id)sender;
- (void)clickProfileButton:(id)sender;
@end

// 开关存在独立的偏好设置里 (不跟最右自己的设置混在一起).
static NSString *ZYGlassAppID = @"com.naonao.zuiyouglass";
static NSString *ZYGlassEnabledKey = @"glassTabBarEnabled";

// 玻璃胶囊 / 高亮的 tag (在 footerView 的子 view 里找它们).
static const NSInteger ZYGlassPillTag = 9001;
static const NSInteger ZYGlassHighlightTag = 9002;
static const NSInteger ZYGlassBlurTag = 9003;
static const NSInteger ZYGlassEdgeTag = 9004;
// 设置页表头的 tag.
static const NSInteger ZYGlassHeaderTag = 9101;

// 存在 footerView 上的关联对象: 原来的背景 (关掉时恢复) 和排队标记.
static char ZYGlassAppliedKey;
static char ZYGlassApplyPendingKey;
static char ZYGlassSavedBGHiddenKey;
static char ZYGlassSavedBGColorKey;
static char ZYGlassOrigHeaderKey;
// 存在按钮 / 文字上的关联对象: 最右排好的原始中心 y (我们把按钮往上
// 移的时候用它算, 每次都从原始位置算, 不会越移越歪).
static char ZYGlassOrigCenterYKey;
// 胶囊和按钮整体往上移多少 (用户说胶囊位置偏低, 应该再往上一点).
static const CGFloat ZYGlassLiftUp = 8;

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
// 记下最右的 TabBar 管理者 (钩子看到就记下来, 开关切换的时候直接用).
static __weak ZYTabBarController *zyTabBarController;
// 当前选中的 tab (0 首页 / 1 发现 / 2 发布 / 3 消息 / 4 我的), 默认 0.
static NSInteger zySelectedTabIndex = 0;
static void ZYGlassTabBarRefresh(void);

@implementation ZYGlassHelper
- (void)glassSwitchChanged:(UISwitch *)sw {
    ZYSetGlassEnabled(sw.isOn);
    ZYGlassTabBarRefresh();
}
@end

// 读一个 ivar (不存在就返回 nil).
static id ZYGlassIvar(id obj, const char *name) {
    if (!obj || !name) return nil;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    if (!iv) return nil;
    return object_getIvar(obj, iv);
}

// 底部栏的容器 view.
static UIView *ZYGlassFooterView(ZYTabBarController *tbc) {
    if (!tbc) return nil;
    return ZYGlassIvar(tbc, "_footerView");
}

// 一个 view 最右排好的原始中心 y (第一次见它的时候记下来).
// 我们把按钮往上移, 每次都从这个原始位置算, 不会越移越歪.
static CGFloat ZYGlassOrigCenterY(UIView *v) {
    NSNumber *orig = objc_getAssociatedObject(v, &ZYGlassOrigCenterYKey);
    if (orig) return [orig doubleValue];
    CGFloat cy = v.center.y;
    objc_setAssociatedObject(v, &ZYGlassOrigCenterYKey, @(cy), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return cy;
}

// 一个 view 的原始 frame (只把 y 换回原始中心 y, x / 宽 / 高不动).
static CGRect ZYGlassOrigFrame(UIView *v) {
    CGRect f = v.frame;
    f.origin.y = ZYGlassOrigCenterY(v) - f.size.height / 2;
    return f;
}

// 第 index 个 tab 的范围 (按钮 + 文字并在一起, 换算到 footerView 的坐标里).
// 顺序: 0 首页 / 1 发现 / 2 发布 (中间 + 号, 没有文字) / 3 消息 / 4 我的.
// useOrig: 用原始位置算 (算胶囊的时候用, 不然胶囊越移越高); 不用原始
// 位置 (高亮对准按钮现在实际的位置用).
static CGRect ZYGlassTabFrameInFooterEx(ZYTabBarController *tbc, UIView *footer, NSInteger index, BOOL useOrig) {
    NSArray *btnNames = @[@"_homeButton", @"_discoveryButton", @"_publisherButton", @"_messageButton", @"_profileButton"];
    NSArray *lblNames = @[@"_homeLabel", @"_discoveryLabel", [NSNull null], @"_messageLabel", @"_profileLabel"];
    if (index < 0 || index >= 5) return CGRectZero;
    UIButton *b = ZYGlassIvar(tbc, [btnNames[index] UTF8String]);
    if (!b || !b.superview) return CGRectZero;
    CGRect bf = useOrig ? ZYGlassOrigFrame(b) : b.frame;
    CGRect f = [footer convertRect:bf fromView:b.superview];
    id lblName = lblNames[index];
    if ([lblName isKindOfClass:[NSString class]]) {
        UILabel *l = ZYGlassIvar(tbc, [lblName UTF8String]);
        if (l && l.superview) {
            CGRect lf = useOrig ? ZYGlassOrigFrame(l) : l.frame;
            f = CGRectUnion(f, [footer convertRect:lf fromView:l.superview]);
        }
    }
    return f;
}

// 现在实际的位置 (高亮对准按钮用).
static CGRect ZYGlassTabFrameInFooter(ZYTabBarController *tbc, UIView *footer, NSInteger index) {
    return ZYGlassTabFrameInFooterEx(tbc, footer, index, NO);
}

// 原始位置 (算胶囊用).
static CGRect ZYGlassTabOrigFrameInFooter(ZYTabBarController *tbc, UIView *footer, NSInteger index) {
    return ZYGlassTabFrameInFooterEx(tbc, footer, index, YES);
}

// 高亮对准选中的 tab (不做动画时直接到位, 切换 tab 时做动画).
static void ZYGlassUpdateFooterHighlight(ZYTabBarController *tbc, BOOL animated) {
    UIView *footer = ZYGlassFooterView(tbc);
    if (!footer) return;
    UIView *highlight = [footer viewWithTag:ZYGlassHighlightTag];
    if (!highlight) return;
    CGRect f = ZYGlassTabFrameInFooter(tbc, footer, zySelectedTabIndex);
    if (CGRectIsEmpty(f)) { highlight.hidden = YES; return; }
    highlight.hidden = NO;
    UIView *container = [footer viewWithTag:ZYGlassPillTag];
    CGRect target = CGRectMake(f.origin.x - 10, f.origin.y - 4, f.size.width + 20, f.size.height + 8);
    if (container) {
        // 高亮别超出玻璃胶囊: 高度留 12 的边, 左右留 4 的边
        CGFloat maxH = container.frame.size.height - 12;
        if (target.size.height > maxH) {
            target.size.height = maxH;
            target.origin.y = CGRectGetMidY(container.frame) - maxH / 2;
        }
        if (target.origin.x < container.frame.origin.x + 4) target.origin.x = container.frame.origin.x + 4;
        if (CGRectGetMaxX(target) > CGRectGetMaxX(container.frame) - 4) target.origin.x = CGRectGetMaxX(container.frame) - 4 - target.size.width;
    }
    void (^apply)(void) = ^{
        highlight.frame = target;
        highlight.layer.cornerRadius = target.size.height / 2;
        // 高亮里的玻璃跟着填满 (刚建的时候是 0 尺寸, 靠这个撑开)
        for (UIView *sub in highlight.subviews) {
            if ([sub isKindOfClass:[UIVisualEffectView class]]) sub.frame = highlight.bounds;
        }
    };
    if (animated) {
        [UIView animateWithDuration:0.25 animations:apply];
    } else {
        apply();
    }
}

// 给 footerView 上玻璃: 背景清掉, 放一个玻璃胶囊包住 5 个 tab.
// 按钮和文字不动 (最右自己排位置, 我们不动它, 只把胶囊包在外面),
// 这样不会跟最右的布局打架, 文字也不会错位.
static void ZYGlassApplyToFooter(ZYTabBarController *tbc) {
    UIView *footer = ZYGlassFooterView(tbc);
    if (!footer) return;
    CGRect bounds = footer.bounds;
    if (bounds.size.width < 100 || bounds.size.height < 40) return;
    // 第一次: 存下原来的背景, 关掉时恢复
    if (!objc_getAssociatedObject(footer, &ZYGlassAppliedKey)) {
        UIImageView *bg = ZYGlassIvar(tbc, "_footerBgView");
        objc_setAssociatedObject(footer, &ZYGlassSavedBGHiddenKey, @(bg ? bg.hidden : NO), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(footer, &ZYGlassSavedBGColorKey, footer.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // 把 footer 自己的背景清掉 (背景图藏起来, 底色清掉), 只留玻璃胶囊.
    // 除了 _footerBgView 那一张, footer 里可能还有别的背景图挡着
    // (用户截图里胶囊看着不透明, 就是底下还有一层白的), 所以把
    // footer 直接子 view 里的图片全藏掉 (按钮自己的图标是按钮的子
    // view, 不在这一层, 不会被藏掉).
    UIImageView *bg = ZYGlassIvar(tbc, "_footerBgView");
    if (bg) bg.hidden = YES;
    for (UIView *sub in footer.subviews) {
        if ([sub isKindOfClass:[UIImageView class]] && sub.tag != ZYGlassPillTag && sub.tag != ZYGlassHighlightTag) {
            sub.hidden = YES;
        }
    }
    footer.backgroundColor = [UIColor clearColor];
    // 胶囊: 左右各留 16, 高度包住 5 个 tab (上下各留 6), 底部留 8.
    // 用按钮的原始位置算胶囊, 再整体往上移 (用户说胶囊位置偏低),
    // 按钮和文字也跟着一起上移, 这样按钮还正好在胶囊正中间.
    CGFloat minY = CGFLOAT_MAX, maxY = 0;
    for (NSInteger i = 0; i < 5; i++) {
        CGRect f = ZYGlassTabOrigFrameInFooter(tbc, footer, i);
        if (CGRectIsEmpty(f)) continue;
        minY = MIN(minY, CGRectGetMinY(f));
        maxY = MAX(maxY, CGRectGetMaxY(f));
    }
    CGFloat pillY, pillH;
    if (minY == CGFLOAT_MAX) {
        // 没找到按钮, 用固定尺寸
        pillY = 8;
        pillH = 64;
    } else {
        pillY = minY - 6 - ZYGlassLiftUp;
        pillH = (maxY - minY) + 12;
    }
    // 按钮和文字整体往上移 (从记下的原始位置算, 不会越移越歪)
    {
        NSArray *btnNames = @[@"_homeButton", @"_discoveryButton", @"_publisherButton", @"_messageButton", @"_profileButton"];
        NSArray *lblNames = @[@"_homeLabel", @"_discoveryLabel", [NSNull null], @"_messageLabel", @"_profileLabel"];
        for (NSInteger i = 0; i < 5; i++) {
            UIButton *b = ZYGlassIvar(tbc, [btnNames[i] UTF8String]);
            if (b) {
                CGPoint c = b.center;
                c.y = ZYGlassOrigCenterY(b) - ZYGlassLiftUp;
                b.center = c;
            }
            id lblName = lblNames[i];
            if ([lblName isKindOfClass:[NSString class]]) {
                UILabel *l = ZYGlassIvar(tbc, [lblName UTF8String]);
                if (l) {
                    CGPoint c = l.center;
                    c.y = ZYGlassOrigCenterY(l) - ZYGlassLiftUp;
                    l.center = c;
                }
            }
        }
    }
    if (pillH < 52) pillH = 52;
    if (pillY < 4) pillY = 4;
    if (pillY + pillH > bounds.size.height - 8) {
        pillH = bounds.size.height - 8 - pillY;
        if (pillH < 48) {
            pillH = 48;
            pillY = bounds.size.height - 8 - pillH;
            if (pillY < 4) pillY = 4;
        }
    }
    CGRect pillFrame = CGRectMake(16, pillY, bounds.size.width - 32, pillH);
    // 玻璃胶囊: 外层负责阴影, 中间裁剪层把玻璃裁成胶囊, 内层是玻璃.
    UIView *container = [footer viewWithTag:ZYGlassPillTag];
    if (!container) {
        container = [[UIView alloc] init];
        container.tag = ZYGlassPillTag;
        container.backgroundColor = [UIColor clearColor];
        container.layer.shadowColor = [UIColor blackColor].CGColor;
        container.layer.shadowOpacity = 0.25;
        container.layer.shadowRadius = 12;
        container.layer.shadowOffset = CGSizeMake(0, 4);
        container.userInteractionEnabled = NO;
        // 中间裁剪层: 把玻璃裁成胶囊 (真玻璃不能用 layer.cornerRadius
        // 裁, iOS 26 上不生效, 得靠父 view 的 clipsToBounds 来裁;
        // 外层要留阴影所以不能裁, 只能再套一层).
        UIView *clipView = [[UIView alloc] initWithFrame:container.bounds];
        clipView.backgroundColor = [UIColor clearColor];
        clipView.clipsToBounds = YES;
        clipView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [container addSubview:clipView];
        UIVisualEffectView *glassView = nil;
        BOOL useRealGlass = NO;
        if (@available(iOS 26.0, *)) {
            // iOS 26+ 真液态玻璃 (UIGlassEffect): 带折射和玻璃光泽,
            // 不是普通磨砂. 用户是 iOS 27, 走这条.
            UIGlassEffect *effect = [[UIGlassEffect alloc] init];
            glassView = [[UIVisualEffectView alloc] initWithEffect:effect];
            useRealGlass = YES;
        } else {
            // 老系统回退到普通磨砂
            glassView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
            glassView.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
        }
        glassView.frame = clipView.bounds;
        glassView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        glassView.tag = ZYGlassBlurTag;
        [clipView addSubview:glassView];
        if (!useRealGlass) {
            // 老系统回退: 手动加一圈淡淡描边 (真玻璃自带边缘高光, 不用加)
            UIView *edge = [[UIView alloc] initWithFrame:clipView.bounds];
            edge.backgroundColor = [UIColor clearColor];
            edge.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
            edge.layer.borderWidth = 1;
            edge.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            edge.tag = ZYGlassEdgeTag;
            [clipView addSubview:edge];
        }
        // 放到最下面一层 (按钮上面, 背景下面), 别挡住按钮
        [footer insertSubview:container atIndex:0];
    }
    container.frame = pillFrame;
    container.layer.cornerRadius = pillH / 2;
    UIVisualEffectView *glassView = (UIVisualEffectView *)[container viewWithTag:ZYGlassBlurTag];
    if (glassView) {
        UIView *clipView = glassView.superview;
        clipView.layer.cornerRadius = pillH / 2;
        glassView.layer.cornerRadius = pillH / 2;
    }
    UIView *edge = [container viewWithTag:ZYGlassEdgeTag];
    if (edge) edge.layer.cornerRadius = pillH / 2;
    // 选中高亮: 也做液态玻璃, 只是比主胶囊稍微暗一点的软椭圆,
    // 衬在选中的 tab 下面 (之前是一块黑 0.20 的色块, 看着像黑斑,
    // 而且跟玻璃不是一个质感). 外层负责圆角和裁剪, 内层是玻璃.
    UIView *highlight = [footer viewWithTag:ZYGlassHighlightTag];
    if (!highlight) {
        highlight = [[UIView alloc] init];
        highlight.tag = ZYGlassHighlightTag;
        highlight.backgroundColor = [UIColor clearColor];
        highlight.userInteractionEnabled = NO;
        highlight.clipsToBounds = YES;
        if (@available(iOS 26.0, *)) {
            UIGlassEffect *effect = [[UIGlassEffect alloc] init];
            // 带一点深色, 比主胶囊暗一点
            effect.tintColor = [UIColor colorWithWhite:0 alpha:0.30];
            UIVisualEffectView *hg = [[UIVisualEffectView alloc] initWithEffect:effect];
            hg.frame = highlight.bounds;
            hg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            hg.clipsToBounds = YES;
            [highlight addSubview:hg];
        } else {
            highlight.backgroundColor = [UIColor colorWithWhite:0 alpha:0.20];
        }
        [footer insertSubview:highlight aboveSubview:container];
    }
    // 高亮对准选中的 tab (布局时直接到位, 不做动画)
    ZYGlassUpdateFooterHighlight(tbc, NO);
    objc_setAssociatedObject(footer, &ZYGlassAppliedKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 关掉玻璃: 把玻璃和高亮拿掉, 原来的背景原样恢复.
static void ZYGlassRemoveFromFooter(ZYTabBarController *tbc) {
    UIView *footer = ZYGlassFooterView(tbc);
    if (!footer) return;
    if (!objc_getAssociatedObject(footer, &ZYGlassAppliedKey)) return; // 没应用过
    [[footer viewWithTag:ZYGlassPillTag] removeFromSuperview];
    [[footer viewWithTag:ZYGlassHighlightTag] removeFromSuperview];
    UIImageView *bg = ZYGlassIvar(tbc, "_footerBgView");
    if (bg) {
        NSNumber *hidden = objc_getAssociatedObject(footer, &ZYGlassSavedBGHiddenKey);
        bg.hidden = hidden ? [hidden boolValue] : NO;
    }
    footer.backgroundColor = objc_getAssociatedObject(footer, &ZYGlassSavedBGColorKey);
    objc_setAssociatedObject(footer, &ZYGlassAppliedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 把上玻璃 / 拿掉玻璃推迟到布局结束后的下一轮主线程做, 别在布局中途
// 直接改 (启动时正在布局, 直接改会跟它打架, 卡在启动界面然后闪退).
static void ZYGlassScheduleFooterApply(ZYTabBarController *tbc) {
    if (!tbc) return;
    if (objc_getAssociatedObject(tbc, &ZYGlassApplyPendingKey)) return; // 已经排队了
    objc_setAssociatedObject(tbc, &ZYGlassApplyPendingKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak ZYTabBarController *weakTbc = tbc;
    dispatch_async(dispatch_get_main_queue(), ^{
        ZYTabBarController *strongTbc = weakTbc;
        if (!strongTbc) return;
        objc_setAssociatedObject(strongTbc, &ZYGlassApplyPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *footer = ZYGlassFooterView(strongTbc);
        if (!footer || !footer.window) return;
        if (ZYGlassEnabled()) {
            ZYGlassApplyToFooter(strongTbc);
        } else {
            ZYGlassRemoveFromFooter(strongTbc);
        }
    });
}

// 按开关状态给 footer 上玻璃或拿掉.
static void ZYGlassTabBarRefresh(void) {
    ZYTabBarController *tbc = zyTabBarController;
    if (!tbc) return;
    ZYGlassScheduleFooterApply(tbc);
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

// 直接钩最右真正的 TabBar 管理者. 建 footer / 布局 / 重新排位置的时候
// 都排队上玻璃 (只排队, 不直接改); 选中的 tab 变了就移动高亮.
%hook ZYTabBarController

- (void)buildFooterView {
    %orig;
    zyTabBarController = self;
    ZYGlassScheduleFooterApply(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    zyTabBarController = self;
    ZYGlassScheduleFooterApply(self);
}

- (void)refreshAllPointFrame {
    %orig;
    zyTabBarController = self;
    ZYGlassScheduleFooterApply(self);
}

- (void)setSelectedIndex:(NSUInteger)index {
    %orig;
    if (index == 2) return; // 发布那个 + 号不是 tab, 高亮不动
    zySelectedTabIndex = (NSInteger)index;
    zyTabBarController = self;
    if (!ZYGlassEnabled()) return;
    ZYGlassUpdateFooterHighlight(self, YES);
}

- (void)__setSelectedIndexStyleWithIndex:(NSInteger)index {
    %orig;
    if (index == 2) return; // 发布那个 + 号不是 tab, 高亮不动
    zySelectedTabIndex = index;
    if (!ZYGlassEnabled()) return;
    ZYGlassUpdateFooterHighlight(self, YES);
}

// 直接钩点按钮的方法: setSelectedIndex 不一定在点的时候调
// (之前点的 tab 和高亮对不上, 动画也没有, 就是这个原因).
// 点哪个按钮, 高亮就滑到哪个.
- (void)clickHomeButton:(id)sender {
    %orig;
    zySelectedTabIndex = 0;
    zyTabBarController = self;
    if (!ZYGlassEnabled()) return;
    ZYGlassUpdateFooterHighlight(self, YES);
}

- (void)clickDiscoveryButton:(id)sender {
    %orig;
    zySelectedTabIndex = 1;
    zyTabBarController = self;
    if (!ZYGlassEnabled()) return;
    ZYGlassUpdateFooterHighlight(self, YES);
}

- (void)clickMessageButton:(id)sender {
    %orig;
    zySelectedTabIndex = 3;
    zyTabBarController = self;
    if (!ZYGlassEnabled()) return;
    ZYGlassUpdateFooterHighlight(self, YES);
}

- (void)clickProfileButton:(id)sender {
    %orig;
    zySelectedTabIndex = 4;
    zyTabBarController = self;
    if (!ZYGlassEnabled()) return;
    ZYGlassUpdateFooterHighlight(self, YES);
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
    // 开关默认开, 装上就能看到玻璃 TabBar; footer 一建好 / 一布局就上玻璃
}
