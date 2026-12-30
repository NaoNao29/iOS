// ZVIPEdit.m — v25
// · v25：涂鸦每笔一条 UIBezierPath（二次中点平滑、圆头圆角），合并触摸密集采样；预览与原图导出同一份路径代码
// · 液态玻璃：UIGlassEffect 不再 clipsToBounds（裁剪会让玻璃退化成普通模糊），圆角走 iOS 26 cornerConfiguration（运行时探测），
//   退回 layer.cornerRadius（不裁剪）；仅 UIBlurEffect 回退时才裁剪。一次性诊断 zy glass …
// · 提示：玻璃胶囊 + SF 符号 + 主色文字（按窗口明暗配色，不再白字白底）
// · 双指长按媒体菜单（从触点长出的玻璃菜单）
// · 图片编辑器：涂鸦（Catmull-Rom 平滑 + 抽稀）/ 形状 / 打码（马赛克、模糊）/ 文本（点按添加、拖动、编辑、颜色大小）/
//   裁剪（自由 原始 1:1 4:3 16:9，拖角/边/整体，进撤销栈）；快照式撤销重做；复制/保存在底栏，完成后提示并自动关闭

#import <UIKit/UIKit.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "ZVIPShared.h"

void (*gZVipDiagFn)(NSString *line) = NULL;
BOOL gZVipOverlayActive = NO;

static void ZVDiag(NSString *s) {
    if (gZVipDiagFn) gZVipDiagFn(s);
    else NSLog(@"[ZVIP] %@", s);
}

#pragma mark - 玻璃 / 工具

NSInteger ZVipHostCompatFlag(void) {
    // v25：直接读 .app 里的 Info.plist 文件（读不到再退回 infoDictionary）
    NSURL *u = [[[NSBundle mainBundle] bundleURL] URLByAppendingPathComponent:@"Info.plist"];
    NSDictionary *plist = u ? [NSDictionary dictionaryWithContentsOfURL:u] : nil;
    id v = plist ? plist[@"UIDesignRequiresCompatibility"]
                 : [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UIDesignRequiresCompatibility"];
    if (!v) return -1;
    return [v respondsToSelector:@selector(boolValue)] && [v boolValue] ? 1 : 0;
}

// 方法参数类型（index 2 = 第一个实参）
static char ZVArgType(Method m, unsigned idx) {
    if (!m) return 0;
    char *t = method_copyArgumentType(m, idx);
    char c = t ? t[0] : 0;
    if (t) free(t);
    return c;
}
static char ZVRetType(Method m) {
    if (!m) return 0;
    char *t = method_copyReturnType(m);
    char c = t ? t[0] : 0;
    if (t) free(t);
    return c;
}

// iOS 26 UICornerConfiguration（全部运行时探测；选择器签名不符就跳过）
static id ZVCornerConfig(CGFloat r, NSString **via) {
    Class cc = NSClassFromString(@"UICornerConfiguration");
    if (!cc) return nil;
    if (r < 0) {
        const char *caps[] = { "capsuleConfiguration", "capsule" };
        for (int i = 0; i < 2; i++) {
            SEL s = sel_registerName(caps[i]);
            Method m = class_getClassMethod(cc, s);
            if (m && method_getNumberOfArguments(m) == 2 && ZVRetType(m) == '@') {
                id c = nil;
                @try { c = ((id (*)(id, SEL))objc_msgSend)((id)cc, s); } @catch (id e) { c = nil; }
                if (c) { if (via) *via = [NSString stringWithFormat:@"cfg.%s", caps[i]]; return c; }
            }
        }
        r = 999;   // 退回大半径（系统会夹到半高）
    }
    id radObj = nil;
    Class crc = NSClassFromString(@"UICornerRadius");
    if (crc) {
        const char *rs[] = { "fixedRadius:", "radiusWithValue:", "fixed:" };
        for (int i = 0; i < 3 && !radObj; i++) {
            SEL s = sel_registerName(rs[i]);
            Method m = class_getClassMethod(crc, s);
            if (m && method_getNumberOfArguments(m) == 3 && ZVArgType(m, 2) == 'd' && ZVRetType(m) == '@') {
                @try { radObj = ((id (*)(id, SEL, double))objc_msgSend)((id)crc, s, (double)r); } @catch (id e) { radObj = nil; }
            }
        }
    }
    const char *us[] = { "configurationWithUniformRadius:", "configurationWithRadius:", "uniformCorners:", "corners:" };
    for (int i = 0; i < 4; i++) {
        SEL s = sel_registerName(us[i]);
        Method m = class_getClassMethod(cc, s);
        if (!m || method_getNumberOfArguments(m) != 3 || ZVRetType(m) != '@') continue;
        char at = ZVArgType(m, 2);
        id c = nil;
        @try {
            if (at == '@' && radObj) c = ((id (*)(id, SEL, id))objc_msgSend)((id)cc, s, radObj);
            else if (at == 'd') c = ((id (*)(id, SEL, double))objc_msgSend)((id)cc, s, (double)r);
        } @catch (id e) { c = nil; }
        if (c) { if (via) *via = [NSString stringWithFormat:@"cfg.%s", us[i]]; return c; }
    }
    return nil;
}

static BOOL ZVIsGlassView(UIVisualEffectView *v) {
    Class g = NSClassFromString(@"UIGlassEffect");
    return g && [v.effect isKindOfClass:g];
}

static NSString *gZVCornerVia = nil;

void ZVipGlassSetCorner(UIVisualEffectView *v, CGFloat cornerRadius) {
    if (!v) return;
    if (!ZVIsGlassView(v)) {
        CGFloat r = cornerRadius < 0 ? v.bounds.size.height / 2 : cornerRadius;
        v.layer.cornerRadius = r;
        v.layer.cornerCurve = kCACornerCurveContinuous;
        v.clipsToBounds = YES;
        if (!gZVCornerVia) gZVCornerVia = @"blur.clip";
        return;
    }
    // 玻璃：绝不 clipsToBounds
    v.clipsToBounds = NO;
    NSString *via = nil;
    SEL setCfg = sel_registerName("setCornerConfiguration:");
    if ([v respondsToSelector:setCfg]) {
        id cfg = ZVCornerConfig(cornerRadius, &via);
        if (cfg) {
            @try { ((void (*)(id, SEL, id))objc_msgSend)(v, setCfg, cfg); } @catch (id e) { via = nil; }
        } else via = nil;
    }
    if (!via) {
        CGFloat r = cornerRadius < 0 ? MAX(v.bounds.size.height / 2, 1) : cornerRadius;
        SEL cs = sel_registerName("_setContinuousCornerRadius:");
        SEL ps = sel_registerName("_setCornerRadius:");
        if ([v respondsToSelector:cs]) {
            ((void (*)(id, SEL, double))objc_msgSend)(v, cs, (double)r); via = @"_setContinuousCornerRadius";
        } else if ([v respondsToSelector:ps]) {
            ((void (*)(id, SEL, double))objc_msgSend)(v, ps, (double)r); via = @"_setCornerRadius";
        } else via = @"layer.noclip";
        v.layer.cornerRadius = r;
        v.layer.cornerCurve = kCACornerCurveContinuous;
    }
    if (!gZVCornerVia) gZVCornerVia = via;
}

// 胶囊玻璃（无 cornerConfiguration 时）跟随高度
@interface ZVGlassView : UIVisualEffectView
@property (nonatomic) BOOL zvCapsule;
@property (nonatomic) CGFloat zvLastH;
@end
@implementation ZVGlassView
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.zvCapsule && fabs(self.bounds.size.height - self.zvLastH) > 0.5) {
        self.zvLastH = self.bounds.size.height;
        if (!ZVIsGlassView(self) || ![gZVCornerVia hasPrefix:@"cfg."]) ZVipGlassSetCorner(self, -1);
    }
}
@end

static void ZVGlassDiagOnce(UIVisualEffectView *v) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    __weak UIVisualEffectView *wv = v;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIVisualEffectView *x = wv;
        NSMutableString *tree = [NSMutableString string];
        for (UIView *s in x.subviews) [tree appendFormat:@"%@%@,", NSStringFromClass([s class]), s.subviews.count ? [NSString stringWithFormat:@"(%lu)", (unsigned long)s.subviews.count] : @""];
        NSMutableString *ccsel = [NSMutableString string];
        Class cc = NSClassFromString(@"UICornerConfiguration");
        if (cc) {
            unsigned n = 0; Method *ms = class_copyMethodList(object_getClass(cc), &n);
            for (unsigned i = 0; i < n && i < 24; i++) [ccsel appendFormat:@"%s|", sel_getName(method_getName(ms[i]))];
            if (ms) free(ms);
        }
        NSInteger cf = ZVipHostCompatFlag();
        ZVDiag([NSString stringWithFormat:@"zy glass cls=%@ view=%@ corner=%@ compat=%@ ios=%@ tree=%@ ccsel=%@",
                x ? NSStringFromClass([x.effect class]) : @"nil", x ? NSStringFromClass([x class]) : @"nil",
                gZVCornerVia ?: @"none", cf < 0 ? @"unset" : (cf ? @"YES" : @"NO"),
                [UIDevice currentDevice].systemVersion, tree, ccsel.length ? ccsel : @"-"]);
    });
}

UIVisualEffectView *ZVipMakeGlass(CGFloat cornerRadius, BOOL dark) {
    UIVisualEffect *eff = nil;
    Class gcls = NSClassFromString(@"UIGlassEffect");
    if (gcls) {
        @try {
            if ([(id)gcls respondsToSelector:sel_registerName("effectWithStyle:")]) {
                eff = ((id (*)(id, SEL, NSInteger))objc_msgSend)((id)gcls, sel_registerName("effectWithStyle:"), 0);
            }
            if (!eff) eff = [[gcls alloc] init];
            if (eff && [eff respondsToSelector:sel_registerName("setInteractive:")]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(eff, sel_registerName("setInteractive:"), YES);
            }
        } @catch (id e) { eff = nil; }
        if (eff && ![eff isKindOfClass:[UIVisualEffect class]]) eff = nil;
    }
    if (!eff) {
        eff = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemUltraThinMaterialDark
                                                 : UIBlurEffectStyleSystemUltraThinMaterial];
    }
    ZVGlassView *v = [[ZVGlassView alloc] initWithEffect:eff];
    if (dark) v.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    v.zvCapsule = cornerRadius < 0;
    ZVipGlassSetCorner(v, cornerRadius);
    if (!ZVIsGlassView(v)) {
        v.layer.borderWidth = 0.6;
        v.layer.borderColor = [UIColor colorWithWhite:1 alpha:dark ? 0.18 : 0.4].CGColor;
    }
    ZVGlassDiagOnce(v);
    return v;
}

static UIWindow *ZVMainWindow(void) {
    UIWindow *best = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.windowLevel == UIWindowLevelNormal && w.rootViewController && !w.hidden) {
            if (w.isKeyWindow) return w;
            if (!best) best = w;
        }
    }
    return best;
}

UIViewController *ZVipTopVC(void) {
    UIViewController *vc = ZVMainWindow().rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
    return vc;
}

static UIView *gZVToast = nil;

void ZVipToastIcon(NSString *text, NSString *symbol) {
    if (!text.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *w = nil;
        for (UIWindow *x in [UIApplication sharedApplication].windows) {
            if (!x.hidden && x.windowLevel >= UIWindowLevelNormal && (!w || x.windowLevel >= w.windowLevel)) w = x;
        }
        if (!w) return;
        [gZVToast removeFromSuperview];
        UIFont *f = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        CGFloat maxW = w.bounds.size.width - 80;
        CGFloat iconW = symbol.length ? 22 : 0;
        CGSize ts = [text boundingRectWithSize:CGSizeMake(maxW - iconW - 40, 80)
                                       options:NSStringDrawingUsesLineFragmentOrigin
                                    attributes:@{NSFontAttributeName: f} context:nil].size;
        CGFloat tw = ceil(ts.width), th = ceil(ts.height);
        CGFloat bh = MAX(44, th + 22);
        CGFloat bw = tw + iconW + (symbol.length ? 8 : 0) + 40;
        UIView *holder = [[UIView alloc] initWithFrame:CGRectMake((w.bounds.size.width - bw) / 2, w.safeAreaInsets.top + 54, bw, bh)];
        holder.userInteractionEnabled = NO;
        holder.layer.shadowColor = [UIColor blackColor].CGColor;
        holder.layer.shadowOpacity = 0.18;
        holder.layer.shadowRadius = 16;
        holder.layer.shadowOffset = CGSizeMake(0, 6);
        UIVisualEffectView *g = ZVipMakeGlass(-1, NO);
        g.frame = holder.bounds;
        g.userInteractionEnabled = NO;
        ZVipGlassSetCorner(g, bh / 2);
        [holder addSubview:g];
        // 可读性底色：亮色白 / 暗色黑，半透明，叠在玻璃上（不影响玻璃本身）
        UIView *tint = [[UIView alloc] initWithFrame:holder.bounds];
        tint.userInteractionEnabled = NO;
        tint.layer.cornerRadius = bh / 2;
        tint.layer.cornerCurve = kCACornerCurveContinuous;
        tint.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0.08 alpha:0.55]
                                                                      : [UIColor colorWithWhite:1 alpha:0.62];
        }];
        [holder addSubview:tint];
        CGFloat x = 20;
        if (symbol.length) {
            UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(x, (bh - 20) / 2, 20, 20)];
            iv.image = [UIImage systemImageNamed:symbol withConfiguration:
                        [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.tintColor = [UIColor labelColor];
            [holder addSubview:iv];
            x += iconW + 8;
        }
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(x, (bh - th) / 2, tw + 2, th)];
        l.text = text; l.font = f; l.numberOfLines = 2;
        l.textColor = [UIColor labelColor];
        [holder addSubview:l];
        holder.alpha = 0; holder.transform = CGAffineTransformMakeScale(0.85, 0.85);
        [w addSubview:holder];
        gZVToast = holder;
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:0 animations:^{
            holder.alpha = 1; holder.transform = CGAffineTransformIdentity;
        } completion:^(BOOL fin) {
            [UIView animateWithDuration:0.25 delay:1.5 options:0 animations:^{ holder.alpha = 0; }
                             completion:^(BOOL f2) { [holder removeFromSuperview]; if (gZVToast == holder) gZVToast = nil; }];
        }];
    });
}

void ZVipToast(NSString *text) { ZVipToastIcon(text, nil); }

#pragma mark - 保存回调宿主

@interface ZVipSaver : NSObject
+ (instancetype)shared;
- (void)saveImage:(UIImage *)img tag:(NSString *)tag;
- (void)saveImage:(UIImage *)img tag:(NSString *)tag done:(void (^)(BOOL ok))done;
- (void)saveVideoAtURL:(NSURL *)url;
@end

@implementation ZVipSaver
+ (instancetype)shared {
    static ZVipSaver *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [ZVipSaver new]; });
    return s;
}
- (void)saveImage:(UIImage *)img tag:(NSString *)tag { [self saveImage:img tag:tag done:nil]; }
- (void)saveImage:(UIImage *)img tag:(NSString *)tag done:(void (^)(BOOL ok))done {
    if (!img) { ZVipToastIcon(@"没有可保存的图片", @"exclamationmark.triangle.fill"); if (done) done(NO); return; }
    objc_setAssociatedObject(img, "zvtag", tag ?: @"img", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (done) objc_setAssociatedObject(img, "zvdone", done, OBJC_ASSOCIATION_COPY_NONATOMIC);
    UIImageWriteToSavedPhotosAlbum(img, self, @selector(image:didFinishSavingWithError:contextInfo:), NULL);
}
- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)ctx {
    NSString *tag = objc_getAssociatedObject(image, "zvtag") ?: @"img";
    ZVDiag([NSString stringWithFormat:@"zy %@ save result=%@ size=%.0fx%.0f err=%@", tag, error ? @"fail" : @"ok",
            image.size.width * image.scale, image.size.height * image.scale, error.localizedDescription ?: @""]);
    if (error) ZVipToastIcon([NSString stringWithFormat:@"保存失败：%@", error.localizedDescription], @"exclamationmark.triangle.fill");
    else ZVipToastIcon(@"已保存到相册", @"checkmark.circle.fill");
    void (^done)(BOOL) = objc_getAssociatedObject(image, "zvdone");
    if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(error == nil); });
}
- (void)saveVideoAtURL:(NSURL *)url {
    if (!url) return;
    if (url.isFileURL) { [self saveLocalVideo:url.path]; return; }
    ZVipToastIcon(@"正在下载视频…", @"arrow.down.circle");
    NSURLSessionDownloadTask *t = [[NSURLSession sharedSession] downloadTaskWithURL:url
        completionHandler:^(NSURL *loc, NSURLResponse *resp, NSError *err) {
        if (err || !loc) {
            ZVDiag([NSString stringWithFormat:@"zy video download fail %@", err.localizedDescription ?: @"nil"]);
            ZVipToastIcon(@"视频下载失败", @"exclamationmark.triangle.fill");
            return;
        }
        NSString *mime = resp.MIMEType.lowercaseString ?: @"";
        if ([mime hasPrefix:@"image/"] || [mime hasPrefix:@"text/"]) {   // 绝不把封面图当视频存
            ZVDiag([NSString stringWithFormat:@"zy video download notvideo mime=%@", mime]);
            ZVipToastIcon(@"该地址不是视频文件", @"exclamationmark.triangle.fill");
            return;
        }
        NSString *ext = url.pathExtension.length ? url.pathExtension : @"mp4";
        if ([ext caseInsensitiveCompare:@"mp4"] != NSOrderedSame && [ext caseInsensitiveCompare:@"mov"] != NSOrderedSame) ext = @"mp4";
        NSString *dst = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"zyglow_%.0f.%@", [[NSDate date] timeIntervalSince1970] * 1000, ext]];
        [[NSFileManager defaultManager] removeItemAtPath:dst error:NULL];
        NSError *mvErr = nil;
        [[NSFileManager defaultManager] moveItemAtURL:loc toURL:[NSURL fileURLWithPath:dst] error:&mvErr];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (mvErr) { ZVipToastIcon(@"视频保存失败", @"exclamationmark.triangle.fill"); return; }
            [self saveLocalVideo:dst];
        });
    }];
    [t resume];
}
- (void)saveLocalVideo:(NSString *)path {
    if (!UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(path)) {
        ZVDiag([NSString stringWithFormat:@"zy video save incompatible %@", path.lastPathComponent]);
        ZVipToastIcon(@"该视频格式无法存入相册", @"exclamationmark.triangle.fill");
        return;
    }
    UISaveVideoAtPathToSavedPhotosAlbum(path, self, @selector(video:didFinishSavingWithError:contextInfo:), NULL);
}
- (void)video:(NSString *)path didFinishSavingWithError:(NSError *)error contextInfo:(void *)ctx {
    ZVDiag([NSString stringWithFormat:@"zy video save result=%@ err=%@", error ? @"fail" : @"ok", error.localizedDescription ?: @""]);
    ZVipToastIcon(error ? @"视频保存失败" : @"视频已保存到相册", error ? @"exclamationmark.triangle.fill" : @"checkmark.circle.fill");
    if ([path hasPrefix:NSTemporaryDirectory()]) [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}
@end

static void ZVShare(NSArray *items, UIViewController *host, CGPoint at) {
    if (!host || !items.count) return;
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
    if (av.popoverPresentationController) {
        av.popoverPresentationController.sourceView = host.view;
        av.popoverPresentationController.sourceRect = CGRectMake(at.x, at.y, 1, 1);
    }
    [host presentViewController:av animated:YES completion:nil];
}

#pragma mark - 编辑器模型

typedef NS_ENUM(NSInteger, ZVOpType) {
    ZVOpPen = 1,
    ZVOpRect,
    ZVOpCircle,
    ZVOpArrow,
    ZVOpLine,
    ZVOpMosaic,
    ZVOpFrost,      // v24 起界面不再提供（保留枚举值以免老代码路径越界）
    ZVOpBlur,
    ZVOpText,
    ZVOpCrop
};

static BOOL ZVIsMask(ZVOpType t) { return t == ZVOpMosaic || t == ZVOpFrost || t == ZVOpBlur; }

// 提交后视为不可变；修改时 copy 一份替换（快照式撤销）
@interface ZVOp : NSObject <NSCopying>
@property (nonatomic) ZVOpType type;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat width;      // 线宽 / 打码笔宽 / 文本字号（图片像素）
@property (nonatomic) CGFloat strength;   // 0..1（打码）
@property (nonatomic, strong) NSMutableArray<NSValue *> *pts; // 图片像素坐标
@property (nonatomic) CGPoint p1, p2;     // 形状端点；文本中心 = p1
@property (nonatomic) CGRect rect;        // 裁剪区域（原图像素坐标）
@property (nonatomic, copy) NSString *text;
@end
@implementation ZVOp
- (id)copyWithZone:(NSZone *)z {
    ZVOp *o = [ZVOp new];
    o.type = self.type; o.color = self.color; o.width = self.width; o.strength = self.strength;
    o.pts = [self.pts mutableCopy]; o.p1 = self.p1; o.p2 = self.p2; o.rect = self.rect; o.text = self.text;
    return o;
}
@end

// v25：每一笔 = 一条 UIBezierPath（二次贝塞尔中点平滑：控制点取采样点，终点取相邻两点中点），
// 圆头圆角；实时预览与原图导出都走 ZVDrawOp → 这里，同一份路径代码，不再逐段绘制。
static UIBezierPath *ZVPenPath(NSArray<NSValue *> *pts, CGFloat width) {
    UIBezierPath *bp = [UIBezierPath bezierPath];
    bp.lineWidth = width;
    bp.lineCapStyle = kCGLineCapRound;
    bp.lineJoinStyle = kCGLineJoinRound;
    NSUInteger n = pts.count;
    if (!n) return bp;
    CGPoint a = pts[0].CGPointValue;
    [bp moveToPoint:a];
    if (n == 1) { [bp addLineToPoint:CGPointMake(a.x + 0.01, a.y + 0.01)]; return bp; }   // 单点 → 圆点
    if (n == 2) { [bp addLineToPoint:pts[1].CGPointValue]; return bp; }
    CGPoint b = pts[1].CGPointValue;
    [bp addLineToPoint:CGPointMake((a.x + b.x) / 2, (a.y + b.y) / 2)];
    for (NSUInteger i = 1; i + 1 < n; i++) {
        CGPoint c = pts[i].CGPointValue, d = pts[i + 1].CGPointValue;
        [bp addQuadCurveToPoint:CGPointMake((c.x + d.x) / 2, (c.y + d.y) / 2) controlPoint:c];
    }
    [bp addLineToPoint:pts[n - 1].CGPointValue];
    return bp;
}

static UIFont *ZVTextFont(CGFloat px) { return [UIFont systemFontOfSize:MAX(px, 4) weight:UIFontWeightBold]; }

static CGRect ZVTextRect(ZVOp *op) {
    NSString *t = op.text.length ? op.text : @" ";
    CGSize s = [t boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                            attributes:@{ NSFontAttributeName: ZVTextFont(op.width) } context:nil].size;
    s.width = ceil(s.width); s.height = ceil(s.height);
    return CGRectMake(op.p1.x - s.width / 2, op.p1.y - s.height / 2, s.width, s.height);
}

// 在「原图像素坐标系」里画一个操作；effectFor 提供打码效果图（绘制到 0,0,W,H）
static void ZVDrawOp(CGContextRef ctx, ZVOp *op, CGSize imgSize, UIImage *(^effectFor)(ZVOpType t, CGFloat s)) {
    if (!op || op.type == ZVOpCrop) return;
    CGContextSaveGState(ctx);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextSetLineWidth(ctx, op.width);
    CGContextSetStrokeColorWithColor(ctx, (op.color ?: [UIColor redColor]).CGColor);
    CGContextSetFillColorWithColor(ctx, (op.color ?: [UIColor redColor]).CGColor);
    CGRect r = CGRectMake(MIN(op.p1.x, op.p2.x), MIN(op.p1.y, op.p2.y), fabs(op.p2.x - op.p1.x), fabs(op.p2.y - op.p1.y));
    switch (op.type) {
        case ZVOpPen: {
            UIBezierPath *bp = ZVPenPath(op.pts, op.width);
            UIGraphicsPushContext(ctx);
            [(op.color ?: [UIColor redColor]) setStroke];
            [bp stroke];
            UIGraphicsPopContext();
            break;
        }
        case ZVOpRect: {
            CGFloat rad = MIN(op.width * 1.5, MIN(r.size.width, r.size.height) / 2);
            CGContextAddPath(ctx, [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:rad].CGPath);
            CGContextStrokePath(ctx);
            break;
        }
        case ZVOpCircle: {
            CGContextAddEllipseInRect(ctx, r);
            CGContextStrokePath(ctx);
            break;
        }
        case ZVOpLine: {
            CGContextMoveToPoint(ctx, op.p1.x, op.p1.y);
            CGContextAddLineToPoint(ctx, op.p2.x, op.p2.y);
            CGContextStrokePath(ctx);
            break;
        }
        case ZVOpArrow: {
            CGFloat dx = op.p2.x - op.p1.x, dy = op.p2.y - op.p1.y;
            CGFloat len = sqrt(dx * dx + dy * dy);
            CGFloat ang = atan2(dy, dx);
            CGFloat head = MIN(MAX(op.width * 4.0, 12.0), len * 0.6);
            CGPoint base = CGPointMake(op.p2.x - head * 0.8 * cos(ang), op.p2.y - head * 0.8 * sin(ang));
            CGContextMoveToPoint(ctx, op.p1.x, op.p1.y);
            CGContextAddLineToPoint(ctx, base.x, base.y);
            CGContextStrokePath(ctx);
            CGPoint a = CGPointMake(op.p2.x - head * cos(ang - M_PI / 7), op.p2.y - head * sin(ang - M_PI / 7));
            CGPoint b = CGPointMake(op.p2.x - head * cos(ang + M_PI / 7), op.p2.y - head * sin(ang + M_PI / 7));
            CGContextMoveToPoint(ctx, op.p2.x, op.p2.y);
            CGContextAddLineToPoint(ctx, a.x, a.y);
            CGContextAddLineToPoint(ctx, b.x, b.y);
            CGContextClosePath(ctx);
            CGContextDrawPath(ctx, kCGPathFillStroke);
            break;
        }
        case ZVOpText: {
            if (!op.text.length) break;
            UIGraphicsPushContext(ctx);
            CGContextSetShadowWithColor(ctx, CGSizeMake(0, op.width * 0.04), op.width * 0.12,
                                        [UIColor colorWithWhite:0 alpha:0.45].CGColor);
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
            ps.alignment = NSTextAlignmentCenter;
            [op.text drawWithRect:ZVTextRect(op) options:NSStringDrawingUsesLineFragmentOrigin
                       attributes:@{ NSFontAttributeName: ZVTextFont(op.width),
                                     NSForegroundColorAttributeName: op.color ?: [UIColor whiteColor],
                                     NSParagraphStyleAttributeName: ps } context:nil];
            UIGraphicsPopContext();
            break;
        }
        case ZVOpMosaic:
        case ZVOpFrost:
        case ZVOpBlur: {
            UIImage *eff = effectFor ? effectFor(op.type, op.strength) : nil;
            if (eff) {
                CGContextAddPath(ctx, ZVPenPath(op.pts, op.width).CGPath);
                CGContextReplacePathWithStrokedPath(ctx);
                CGContextClip(ctx);
                [eff drawInRect:CGRectMake(0, 0, imgSize.width, imgSize.height)];
            }
            break;
        }
        default: break;
    }
    CGContextRestoreGState(ctx);
}

#pragma mark - CoreImage 打码效果

static CIContext *ZVCIContext(void) {
    static CIContext *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [CIContext contextWithOptions:nil]; });
    return c;
}

static UIImage *ZVMakeEffect(UIImage *src, ZVOpType t, CGFloat s) {
    if (!src.CGImage) return nil;
    CIImage *in = [CIImage imageWithCGImage:src.CGImage];
    CGRect ext = in.extent;
    CGFloat W = MAX(ext.size.width, ext.size.height);
    CIImage *clamped = [in imageByClampingToExtent];
    CIImage *out = nil;
    @try {
        if (t == ZVOpMosaic) {
            CIFilter *f = [CIFilter filterWithName:@"CIPixellate"];
            [f setValue:clamped forKey:kCIInputImageKey];
            [f setValue:@(MAX(3.0, W * (0.008 + 0.045 * s))) forKey:kCIInputScaleKey];
            [f setValue:[CIVector vectorWithX:0 Y:0] forKey:kCIInputCenterKey];
            out = [f.outputImage imageByCroppingToRect:ext];
        } else {   // 模糊（旧毛玻璃数据也按模糊画）
            CIFilter *f = [CIFilter filterWithName:@"CIGaussianBlur"];
            [f setValue:clamped forKey:kCIInputImageKey];
            [f setValue:@(MAX(2.0, W * (0.004 + 0.03 * s))) forKey:kCIInputRadiusKey];
            out = [f.outputImage imageByCroppingToRect:ext];
        }
    } @catch (id e) { out = nil; }
    if (!out) return nil;
    CGImageRef cg = [ZVCIContext() createCGImage:out fromRect:ext];
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return img;
}

static UIImage *ZVNormalize(UIImage *img, CGFloat maxDim) {
    if (!img) return nil;
    CGSize px = CGSizeMake(img.size.width * img.scale, img.size.height * img.scale);
    CGFloat k = 1;
    if (maxDim > 0 && MAX(px.width, px.height) > maxDim) k = maxDim / MAX(px.width, px.height);
    CGSize sz = CGSizeMake(floor(px.width * k), floor(px.height * k));
    if (sz.width < 1 || sz.height < 1) return img;
    if (k == 1 && img.imageOrientation == UIImageOrientationUp && img.scale == 1 && img.CGImage) return img;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 1;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [img drawInRect:CGRectMake(0, 0, sz.width, sz.height)];
    }];
}

static CGRect ZVCurrentCrop(NSArray<ZVOp *> *ops, CGSize is) {
    CGRect full = CGRectMake(0, 0, is.width, is.height);
    for (ZVOp *o in [ops reverseObjectEnumerator]) {
        if (o.type == ZVOpCrop) {
            CGRect r = CGRectIntersection(CGRectIntegral(o.rect), full);
            if (r.size.width >= 2 && r.size.height >= 2) return r;
        }
    }
    return full;
}

#pragma mark - 画布

typedef NS_ENUM(NSInteger, ZVCanvasMode) { ZVModeDraw = 0, ZVModeText, ZVModeCrop };

@interface ZVCanvas : UIView
@property (nonatomic, strong) UIImage *base;        // 原图（方向已校正，scale 1）
@property (nonatomic, strong) UIImage *preview;     // 预览图（最长边 ≤ 1600）
@property (nonatomic, copy) NSArray<ZVOp *> *ops;   // 当前状态（不可变快照）
@property (nonatomic, strong) NSMutableArray<NSArray<ZVOp *> *> *undoStack, *redoStack;
@property (nonatomic, strong) ZVOp *active;
@property (nonatomic) NSInteger hiddenIndex;        // 拖动中的文本，committed 里先不画
@property (nonatomic, strong) UIImage *committed;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIImage *> *previewFx;
@property (nonatomic, copy) ZVOp *(^makeOp)(void);
@property (nonatomic, copy) void (^changed)(void);
@property (nonatomic, copy) void (^textTap)(NSInteger index, CGPoint imgPoint);   // index = -1 新建
@property (nonatomic) CGSize lastSize;
@property (nonatomic) ZVCanvasMode mode;
@property (nonatomic) NSInteger selIndex;           // 文本模式下选中的文本

// 文本拖动
@property (nonatomic) NSInteger dragIndex;
@property (nonatomic) CGPoint dragStart, dragOrigin;
@property (nonatomic) BOOL dragMoved;
// 裁剪
@property (nonatomic) CGRect pendingCrop;   // 原图像素
@property (nonatomic) CGFloat cropAspect;    // 0 = 自由（宽/高）
@property (nonatomic) NSInteger cropHandle;  // 0 无 1 左上 2 右上 3 左下 4 右下 5 左 6 右 7 上 8 下 9 移动
@property (nonatomic) CGRect cropStartRect;
@property (nonatomic) CGPoint cropStartPt;
@end

@implementation ZVCanvas

- (instancetype)initWithImage:(UIImage *)img {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.base = ZVNormalize(img, 0);
        self.preview = ZVNormalize(self.base, 1600);
        self.ops = @[];
        self.undoStack = [NSMutableArray array];
        self.redoStack = [NSMutableArray array];
        self.previewFx = [NSMutableDictionary dictionary];
        self.hiddenIndex = -1;
        self.dragIndex = -1;
        self.selIndex = -1;
        self.backgroundColor = [UIColor clearColor];
        self.multipleTouchEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
        self.pendingCrop = CGRectMake(0, 0, self.base.size.width, self.base.size.height);
    }
    return self;
}

- (CGSize)imgSize { return self.base.size; }
- (CGRect)fullRect { return CGRectMake(0, 0, self.imgSize.width, self.imgSize.height); }
- (CGRect)cropRect { return ZVCurrentCrop(self.ops, self.imgSize); }
// 当前在视图里显示原图的哪一块
- (CGRect)displayRect { return self.mode == ZVModeCrop ? self.fullRect : self.cropRect; }

// aspect-fit 区域（视图坐标）
- (CGRect)imageRect {
    CGSize is = self.displayRect.size, vs = self.bounds.size;
    CGFloat pad = self.mode == ZVModeCrop ? 22 : 0;
    vs.width -= pad * 2; vs.height -= pad * 2;
    if (is.width <= 0 || is.height <= 0 || vs.width <= 0 || vs.height <= 0) return CGRectZero;
    CGFloat k = MIN(vs.width / is.width, vs.height / is.height);
    CGSize s = CGSizeMake(is.width * k, is.height * k);
    return CGRectMake(pad + (vs.width - s.width) / 2, pad + (vs.height - s.height) / 2, s.width, s.height);
}
- (CGFloat)viewToImage { CGRect r = self.imageRect; return r.size.width > 0 ? self.displayRect.size.width / r.size.width : 1; }
- (CGPoint)toImage:(CGPoint)p {
    CGRect r = self.imageRect, d = self.displayRect; CGFloat k = self.viewToImage;
    return CGPointMake(d.origin.x + (p.x - r.origin.x) * k, d.origin.y + (p.y - r.origin.y) * k);
}
- (CGRect)toView:(CGRect)ri {
    CGRect r = self.imageRect, d = self.displayRect; CGFloat k = self.viewToImage;
    if (k <= 0) return CGRectZero;
    return CGRectMake(r.origin.x + (ri.origin.x - d.origin.x) / k, r.origin.y + (ri.origin.y - d.origin.y) / k,
                      ri.size.width / k, ri.size.height / k);
}

- (UIImage *)previewEffect:(ZVOpType)t strength:(CGFloat)s {
    NSString *key = [NSString stringWithFormat:@"%ld-%.2f", (long)t, s];
    UIImage *e = self.previewFx[key];
    if (!e) {
        e = ZVMakeEffect(self.preview, t, s);
        if (e) {
            if (self.previewFx.count > 12) [self.previewFx removeAllObjects];
            self.previewFx[key] = e;
        }
    }
    return e;
}

- (void)applyTransform:(CGContextRef)ctx rect:(CGRect)ir {
    CGRect d = self.displayRect;
    CGContextClipToRect(ctx, ir);
    CGContextTranslateCTM(ctx, ir.origin.x, ir.origin.y);
    CGContextScaleCTM(ctx, ir.size.width / d.size.width, ir.size.height / d.size.height);
    CGContextTranslateCTM(ctx, -d.origin.x, -d.origin.y);
}

- (void)drawOps:(NSArray *)ops active:(ZVOp *)act inContext:(CGContextRef)ctx rect:(CGRect)ir withBase:(BOOL)withBase {
    CGSize is = self.imgSize;
    CGContextSaveGState(ctx);
    [self applyTransform:ctx rect:ir];
    if (withBase) [self.preview drawInRect:CGRectMake(0, 0, is.width, is.height)];
    __weak typeof(self) ws = self;
    UIImage *(^fx)(ZVOpType, CGFloat) = ^UIImage *(ZVOpType t, CGFloat s) { return [ws previewEffect:t strength:s]; };
    for (NSUInteger i = 0; i < ops.count; i++) {
        if ((NSInteger)i == self.hiddenIndex) continue;
        ZVDrawOp(ctx, ops[i], is, fx);
    }
    if (act) ZVDrawOp(ctx, act, is, fx);
    CGContextRestoreGState(ctx);
}

- (void)rebuildCommitted {
    CGSize vs = self.bounds.size;
    if (vs.width < 1 || vs.height < 1 || !self.preview) { self.committed = nil; return; }
    CGRect ir = self.imageRect;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:vs format:fmt];
    NSArray *ops = [self.ops copy];
    self.committed = [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [self drawOps:ops active:nil inContext:c.CGContext rect:ir withBase:YES];
    }];
}

- (void)refresh { [self rebuildCommitted]; [self setNeedsDisplay]; }

- (void)setMode:(ZVCanvasMode)mode {
    if (_mode == mode) return;
    _mode = mode;
    self.active = nil;
    self.hiddenIndex = -1;
    self.dragIndex = -1;
    if (mode == ZVModeCrop) self.pendingCrop = self.cropRect;
    [self refresh];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGSizeEqualToSize(self.lastSize, self.bounds.size)) {
        self.lastSize = self.bounds.size;
        [self refresh];
    }
}

- (void)drawRect:(CGRect)rect {
    if (!self.committed) [self rebuildCommitted];
    [self.committed drawInRect:self.bounds];
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (self.active) [self drawOps:@[] active:self.active inContext:ctx rect:self.imageRect withBase:NO];
    if (self.mode == ZVModeCrop) [self drawCropOverlay:ctx];
    if (self.mode == ZVModeText) {
        ZVOp *sel = self.active;
        if (!sel && self.selIndex >= 0 && self.selIndex < (NSInteger)self.ops.count && self.ops[self.selIndex].type == ZVOpText)
            sel = self.ops[self.selIndex];
        if (sel.type == ZVOpText) {
            CGRect vr = CGRectInset([self toView:ZVTextRect(sel)], -6, -4);
            CGContextSaveGState(ctx);
            CGFloat dash[2] = { 5, 4 };
            CGContextSetLineDash(ctx, 0, dash, 2);
            CGContextSetLineWidth(ctx, 1.2);
            CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1 alpha:0.9].CGColor);
            CGContextAddPath(ctx, [UIBezierPath bezierPathWithRoundedRect:vr cornerRadius:6].CGPath);
            CGContextStrokePath(ctx);
            CGContextRestoreGState(ctx);
        }
    }
}

- (void)drawCropOverlay:(CGContextRef)ctx {
    CGRect ir = self.imageRect;
    CGRect cr = [self toView:self.pendingCrop];
    CGContextSaveGState(ctx);
    // 暗化裁剪框外
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0 alpha:0.55].CGColor);
    CGContextAddRect(ctx, ir);
    CGContextAddRect(ctx, cr);
    CGContextEOFillPath(ctx);
    // 三分线
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1 alpha:0.35].CGColor);
    CGContextSetLineWidth(ctx, 0.6);
    for (int i = 1; i < 3; i++) {
        CGFloat x = cr.origin.x + cr.size.width * i / 3.0, y = cr.origin.y + cr.size.height * i / 3.0;
        CGContextMoveToPoint(ctx, x, CGRectGetMinY(cr)); CGContextAddLineToPoint(ctx, x, CGRectGetMaxY(cr));
        CGContextMoveToPoint(ctx, CGRectGetMinX(cr), y); CGContextAddLineToPoint(ctx, CGRectGetMaxX(cr), y);
    }
    CGContextStrokePath(ctx);
    // 边框
    CGContextSetStrokeColorWithColor(ctx, [UIColor whiteColor].CGColor);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextStrokeRect(ctx, cr);
    // 角柄
    CGContextSetLineWidth(ctx, 3.5);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGFloat L = MIN(20, MIN(cr.size.width, cr.size.height) / 3);
    CGPoint cs[4] = { {CGRectGetMinX(cr), CGRectGetMinY(cr)}, {CGRectGetMaxX(cr), CGRectGetMinY(cr)},
                      {CGRectGetMinX(cr), CGRectGetMaxY(cr)}, {CGRectGetMaxX(cr), CGRectGetMaxY(cr)} };
    int sx[4] = { 1, -1, 1, -1 }, sy[4] = { 1, 1, -1, -1 };
    for (int i = 0; i < 4; i++) {
        CGContextMoveToPoint(ctx, cs[i].x + sx[i] * L, cs[i].y);
        CGContextAddLineToPoint(ctx, cs[i].x, cs[i].y);
        CGContextAddLineToPoint(ctx, cs[i].x, cs[i].y + sy[i] * L);
    }
    if (self.cropAspect <= 0) {   // 自由比例时边中柄
        CGFloat mx = CGRectGetMidX(cr), my = CGRectGetMidY(cr), h = MIN(10, L / 2);
        CGContextMoveToPoint(ctx, mx - h, CGRectGetMinY(cr)); CGContextAddLineToPoint(ctx, mx + h, CGRectGetMinY(cr));
        CGContextMoveToPoint(ctx, mx - h, CGRectGetMaxY(cr)); CGContextAddLineToPoint(ctx, mx + h, CGRectGetMaxY(cr));
        CGContextMoveToPoint(ctx, CGRectGetMinX(cr), my - h); CGContextAddLineToPoint(ctx, CGRectGetMinX(cr), my + h);
        CGContextMoveToPoint(ctx, CGRectGetMaxX(cr), my - h); CGContextAddLineToPoint(ctx, CGRectGetMaxX(cr), my + h);
    }
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
}

#pragma mark 状态 / 撤销

- (void)commitOps:(NSArray<ZVOp *> *)newOps {
    [self.undoStack addObject:self.ops ?: @[]];
    if (self.undoStack.count > 60) [self.undoStack removeObjectAtIndex:0];
    [self.redoStack removeAllObjects];
    self.ops = newOps;
    self.hiddenIndex = -1;
    if (self.mode == ZVModeCrop) self.pendingCrop = self.cropRect;
    [self refresh];
    if (self.changed) self.changed();
}
- (void)appendOp:(ZVOp *)op { [self commitOps:[self.ops arrayByAddingObject:op]]; }
- (void)replaceOpAt:(NSInteger)idx with:(ZVOp *)op {
    if (idx < 0 || idx >= (NSInteger)self.ops.count) return;
    NSMutableArray *m = [self.ops mutableCopy];
    m[idx] = op;
    [self commitOps:m];
}
// 不进撤销栈的就地替换（滑块拖动中）
- (void)liveReplaceOpAt:(NSInteger)idx with:(ZVOp *)op {
    if (idx < 0 || idx >= (NSInteger)self.ops.count) return;
    NSMutableArray *m = [self.ops mutableCopy];
    m[idx] = op;
    self.ops = m;
    [self refresh];
}
- (void)pushUndoSnapshot {
    [self.undoStack addObject:self.ops ?: @[]];
    [self.redoStack removeAllObjects];
    if (self.changed) self.changed();
}
- (BOOL)hasEdits { return self.ops.count > 0; }
- (BOOL)canUndo { return self.undoStack.count > 0; }
- (BOOL)canRedo { return self.redoStack.count > 0; }

- (void)undo {
    if (!self.undoStack.count) return;
    [self.redoStack addObject:self.ops ?: @[]];
    self.ops = self.undoStack.lastObject;
    [self.undoStack removeLastObject];
    self.hiddenIndex = -1;
    if (self.mode == ZVModeCrop) self.pendingCrop = self.cropRect;
    [self refresh];
    if (self.changed) self.changed();
}
- (void)redoOne {
    if (!self.redoStack.count) return;
    [self.undoStack addObject:self.ops ?: @[]];
    self.ops = self.redoStack.lastObject;
    [self.redoStack removeLastObject];
    self.hiddenIndex = -1;
    if (self.mode == ZVModeCrop) self.pendingCrop = self.cropRect;
    [self refresh];
    if (self.changed) self.changed();
}

- (NSInteger)textOpAtImagePoint:(CGPoint)p {
    CGFloat slop = 10 * self.viewToImage;
    for (NSInteger i = (NSInteger)self.ops.count - 1; i >= 0; i--) {
        ZVOp *o = self.ops[i];
        if (o.type != ZVOpText) continue;
        if (CGRectContainsPoint(CGRectInset(ZVTextRect(o), -slop, -slop), p)) return i;
    }
    return -1;
}

#pragma mark 裁剪

- (CGRect)clampCrop:(CGRect)r {
    CGRect full = self.fullRect;
    CGFloat minS = MAX(16, 44 * self.viewToImage);
    r.size.width = MIN(MAX(r.size.width, minS), full.size.width);
    r.size.height = MIN(MAX(r.size.height, minS), full.size.height);
    r.origin.x = MIN(MAX(r.origin.x, 0), full.size.width - r.size.width);
    r.origin.y = MIN(MAX(r.origin.y, 0), full.size.height - r.size.height);
    return r;
}

// 在原图内以 center 为中心放最大的 aspect 矩形
- (CGRect)fitAspect:(CGFloat)a around:(CGPoint)c {
    CGSize is = self.imgSize;
    CGFloat w = is.width, h = w / a;
    if (h > is.height) { h = is.height; w = h * a; }
    return [self clampCrop:CGRectMake(c.x - w / 2, c.y - h / 2, w, h)];
}

- (void)setCropAspectValue:(CGFloat)a {
    self.cropAspect = a;
    CGRect pc = self.pendingCrop;
    if (a > 0) self.pendingCrop = [self fitAspect:a around:CGPointMake(CGRectGetMidX(pc), CGRectGetMidY(pc))];
    [self setNeedsDisplay];
}
- (void)resetCrop {
    self.cropAspect = 0;
    self.pendingCrop = self.fullRect;
    [self setNeedsDisplay];
}
- (BOOL)applyCrop {
    CGRect pc = CGRectIntegral(self.pendingCrop), cur = self.cropRect;
    if (fabs(pc.origin.x - cur.origin.x) < 1 && fabs(pc.origin.y - cur.origin.y) < 1 &&
        fabs(pc.size.width - cur.size.width) < 1 && fabs(pc.size.height - cur.size.height) < 1) return NO;
    ZVOp *op = [ZVOp new];
    op.type = ZVOpCrop;
    op.rect = pc;
    [self appendOp:op];
    return YES;
}

- (NSInteger)cropHandleAt:(CGPoint)pv {
    CGRect cr = [self toView:self.pendingCrop];
    CGFloat t = 26;
    CGPoint cs[4] = { {CGRectGetMinX(cr), CGRectGetMinY(cr)}, {CGRectGetMaxX(cr), CGRectGetMinY(cr)},
                      {CGRectGetMinX(cr), CGRectGetMaxY(cr)}, {CGRectGetMaxX(cr), CGRectGetMaxY(cr)} };
    for (int i = 0; i < 4; i++) if (hypot(pv.x - cs[i].x, pv.y - cs[i].y) <= t) return i + 1;
    if (self.cropAspect <= 0) {
        BOOL inY = pv.y > CGRectGetMinY(cr) && pv.y < CGRectGetMaxY(cr);
        BOOL inX = pv.x > CGRectGetMinX(cr) && pv.x < CGRectGetMaxX(cr);
        if (inY && fabs(pv.x - CGRectGetMinX(cr)) <= t * 0.7) return 5;
        if (inY && fabs(pv.x - CGRectGetMaxX(cr)) <= t * 0.7) return 6;
        if (inX && fabs(pv.y - CGRectGetMinY(cr)) <= t * 0.7) return 7;
        if (inX && fabs(pv.y - CGRectGetMaxY(cr)) <= t * 0.7) return 8;
    }
    if (CGRectContainsPoint(cr, pv)) return 9;
    return 0;
}

- (void)dragCropTo:(CGPoint)pv {
    CGPoint p = [self toImage:pv], s = [self toImage:self.cropStartPt];
    CGFloat dx = p.x - s.x, dy = p.y - s.y;
    CGRect r = self.cropStartRect;
    CGRect full = self.fullRect;
    CGFloat minS = MAX(16, 44 * self.viewToImage);
    NSInteger h = self.cropHandle;
    if (h == 9) {
        r.origin.x += dx; r.origin.y += dy;
        self.pendingCrop = [self clampCrop:r];
        return;
    }
    CGFloat L = CGRectGetMinX(r), T = CGRectGetMinY(r), R = CGRectGetMaxX(r), B = CGRectGetMaxY(r);
    if (h >= 1 && h <= 4) {
        BOOL left = (h == 1 || h == 3), top = (h == 1 || h == 2);
        CGFloat ax = left ? R : L, ay = top ? B : T;            // 固定对角
        CGFloat x = (left ? L : R) + dx, y = (top ? T : B) + dy;
        x = MIN(MAX(x, 0), full.size.width); y = MIN(MAX(y, 0), full.size.height);
        CGFloat w = MAX(fabs(x - ax), minS), hh = MAX(fabs(y - ay), minS);
        if (self.cropAspect > 0) {
            CGFloat a = self.cropAspect;
            if (w / hh > a) w = hh * a; else hh = w / a;
            CGFloat maxW = left ? ax : full.size.width - ax, maxH = top ? ay : full.size.height - ay;
            if (w > maxW) { w = maxW; hh = w / a; }
            if (hh > maxH) { hh = maxH; w = hh * a; }
        }
        r = CGRectMake(left ? ax - w : ax, top ? ay - hh : ay, w, hh);
    } else {
        if (h == 5) L = MIN(MAX(L + dx, 0), R - minS);
        if (h == 6) R = MAX(MIN(R + dx, full.size.width), L + minS);
        if (h == 7) T = MIN(MAX(T + dy, 0), B - minS);
        if (h == 8) B = MAX(MIN(B + dy, full.size.height), T + minS);
        r = CGRectMake(L, T, R - L, B - T);
    }
    self.pendingCrop = CGRectIntersection(r, full);
}

#pragma mark 触摸

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (event.allTouches.count > 1) return;
    CGPoint pv = [touches.anyObject locationInView:self];
    if (self.mode == ZVModeCrop) {
        self.cropHandle = [self cropHandleAt:pv];
        self.cropStartRect = self.pendingCrop;
        self.cropStartPt = pv;
        return;
    }
    CGPoint p = [self toImage:pv];
    if (self.mode == ZVModeText) {
        self.dragIndex = [self textOpAtImagePoint:p];
        self.dragStart = p;
        self.dragMoved = NO;
        if (self.dragIndex >= 0) self.dragOrigin = self.ops[self.dragIndex].p1;
        return;
    }
    if (!CGRectContainsPoint(CGRectInset(self.imageRect, -20, -20), pv)) return;
    ZVOp *op = self.makeOp ? self.makeOp() : nil;
    if (!op) return;
    op.p1 = p; op.p2 = p;
    op.pts = [NSMutableArray arrayWithObject:[NSValue valueWithCGPoint:p]];
    self.active = op;
    [self setNeedsDisplay];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *t = touches.anyObject;
    if (self.mode == ZVModeCrop) {
        if (self.cropHandle) { [self dragCropTo:[t locationInView:self]]; [self setNeedsDisplay]; }
        return;
    }
    if (self.mode == ZVModeText) {
        if (self.dragIndex < 0) return;
        CGPoint p = [self toImage:[t locationInView:self]];
        if (!self.dragMoved && hypot(p.x - self.dragStart.x, p.y - self.dragStart.y) < 4 * self.viewToImage) return;
        if (!self.dragMoved) {
            self.dragMoved = YES;
            self.hiddenIndex = self.dragIndex;
            self.active = [self.ops[self.dragIndex] copy];
            [self rebuildCommitted];
        }
        CGRect cr = self.cropRect;
        CGPoint np = CGPointMake(self.dragOrigin.x + p.x - self.dragStart.x, self.dragOrigin.y + p.y - self.dragStart.y);
        np.x = MIN(MAX(np.x, CGRectGetMinX(cr)), CGRectGetMaxX(cr));
        np.y = MIN(MAX(np.y, CGRectGetMinY(cr)), CGRectGetMaxY(cr));
        self.active.p1 = np;
        [self setNeedsDisplay];
        return;
    }
    ZVOp *op = self.active;
    if (!op) return;
    if (event.allTouches.count > 1) { self.active = nil; [self setNeedsDisplay]; return; }
    // v25：密集采样 —— 取全部合并触摸（120Hz 下一帧多个点），只丢掉不足约 0.5 屏幕点的重复点
    NSArray *co = nil;
    if ([event respondsToSelector:@selector(coalescedTouchesForTouch:)]) co = [event coalescedTouchesForTouch:t];
    if (!co.count) co = @[t];
    CGFloat minD = MAX(0.25, self.viewToImage * 0.5);
    for (UITouch *ct in co) {
        CGPoint p = [self toImage:[ct locationInView:self]];
        op.p2 = p;
        if (op.type == ZVOpPen || ZVIsMask(op.type)) {
            CGPoint last = op.pts.lastObject.CGPointValue;
            if (hypot(p.x - last.x, p.y - last.y) >= minD) [op.pts addObject:[NSValue valueWithCGPoint:p]];
        }
    }
    [self setNeedsDisplay];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.mode == ZVModeCrop) { self.cropHandle = 0; [self setNeedsDisplay]; return; }
    if (self.mode == ZVModeText) {
        NSInteger idx = self.dragIndex;
        self.dragIndex = -1;
        if (idx >= 0 && self.dragMoved) {
            ZVOp *moved = self.active;
            self.active = nil;
            [self replaceOpAt:idx with:moved];
            if (self.textTap) self.textTap(-2 - idx, moved.p1);   // ≤ -2：拖动结束，选中该文本
            return;
        }
        CGPoint p = [self toImage:[touches.anyObject locationInView:self]];
        if (!CGRectContainsPoint(self.cropRect, p) && idx < 0) return;
        if (self.textTap) self.textTap(idx, p);
        return;
    }
    ZVOp *op = self.active;
    self.active = nil;
    if (!op) return;
    // 终点补齐
    if ((op.type == ZVOpPen || ZVIsMask(op.type)) && op.pts.count) {
        CGPoint last = op.pts.lastObject.CGPointValue;
        if (!CGPointEqualToPoint(last, op.p2)) [op.pts addObject:[NSValue valueWithCGPoint:op.p2]];
    }
    CGFloat minLen = 6 * self.viewToImage;
    BOOL keep = YES;
    if (op.type == ZVOpRect || op.type == ZVOpCircle) {
        keep = fabs(op.p2.x - op.p1.x) >= minLen && fabs(op.p2.y - op.p1.y) >= minLen;
    } else if (op.type == ZVOpLine || op.type == ZVOpArrow) {
        keep = hypot(op.p2.x - op.p1.x, op.p2.y - op.p1.y) >= minLen;
    }
    if (keep) [self appendOp:op];
    else [self setNeedsDisplay];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.active = nil;
    self.dragIndex = -1;
    self.cropHandle = 0;
    if (self.hiddenIndex >= 0) { self.hiddenIndex = -1; [self rebuildCommitted]; }
    [self setNeedsDisplay];
}

// 原图分辨率导出（纯函数，可在后台线程调用）
+ (UIImage *)renderBase:(UIImage *)base ops:(NSArray<ZVOp *> *)ops {
    if (!base) return nil;
    if (!ops.count) return base;
    CGSize is = base.size;
    CGRect crop = ZVCurrentCrop(ops, is);
    NSMutableDictionary *fxCache = [NSMutableDictionary dictionary];
    UIImage *(^fx)(ZVOpType, CGFloat) = ^UIImage *(ZVOpType t, CGFloat s) {
        NSString *k = [NSString stringWithFormat:@"%ld-%.2f", (long)t, s];
        UIImage *e = fxCache[k];
        if (!e) { e = ZVMakeEffect(base, t, s); if (e) fxCache[k] = e; }
        return e;
    };
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 1;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:crop.size format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGContextTranslateCTM(c.CGContext, -crop.origin.x, -crop.origin.y);
        [base drawInRect:CGRectMake(0, 0, is.width, is.height)];
        for (ZVOp *op in ops) ZVDrawOp(c.CGContext, op, is, fx);
    }];
}
@end

#pragma mark - 编辑器 VC

typedef NS_ENUM(NSInteger, ZVCat) { ZVCatDoodle = 0, ZVCatShape, ZVCatMask, ZVCatText, ZVCatCrop };

static const NSInteger kZVTagChip = 800;      // 800 + ZVOpType
static const NSInteger kZVTagRatio = 870;     // 870..874
static const NSInteger kZVTagCropBtn = 880;   // 880 还原 / 881 应用
static const NSInteger kZVTagSwatch = 950, kZVTagCustom = 951, kZVTagHint = 955;
static const NSInteger kZVTagSlider1 = 960, kZVTagSlider2 = 961;

@interface ZVipEditVC : UIViewController <UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UIImage *source;
@property (nonatomic, strong) ZVCanvas *canvas;
@property (nonatomic) ZVCat cat;
@property (nonatomic) ZVOpType shapeTool, maskTool;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat penW, shapeW, maskW, strength, textSize;   // 屏幕 pt
@property (nonatomic) NSInteger ratioSel;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIVisualEffectView *card, *bar, *actBar;
@property (nonatomic, strong) UIButton *undoBtn, *redoBtn, *cpButton, *saveBtn;
@property (nonatomic, strong) NSArray<UIButton *> *catBtns;
@property (nonatomic, strong) NSMutableArray<UIButton *> *swatches;
@property (nonatomic, strong) UIView *ring;
@property (nonatomic) BOOL busy;
@end

@implementation ZVipEditVC {
    CGFloat _rv[5];
}

- (CGFloat)cardHeight {
    switch (self.cat) {
        case ZVCatDoodle: return 96;
        case ZVCatShape:  return 136;
        case ZVCatMask:   return 128;
        case ZVCatText:   return 120;
        case ZVCatCrop:   return 104;
    }
    return 120;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.color = [UIColor systemRedColor];
    // 默认值（按 v23 截图实测：涂鸦粗细≈17% → 5pt；打码粗细≈30% → 26pt，强度≈5%）
    self.penW = 5; self.shapeW = 4; self.maskW = 26; self.strength = 0.05; self.textSize = 28;
    self.shapeTool = ZVOpRect; self.maskTool = ZVOpMosaic;
    self.swatches = [NSMutableArray array];
    CGSize is = self.source.size;
    BOOL portrait = is.height > is.width;
    _rv[0] = 0; _rv[1] = is.height > 0 ? is.width / is.height : 1; _rv[2] = 1;
    _rv[3] = portrait ? 3.0 / 4.0 : 4.0 / 3.0; _rv[4] = portrait ? 9.0 / 16.0 : 16.0 / 9.0;
    self.ratioSel = 0;

    self.canvas = [[ZVCanvas alloc] initWithImage:self.source];
    __weak typeof(self) ws = self;
    self.canvas.makeOp = ^ZVOp *{ return [ws newOp]; };
    self.canvas.changed = ^{ [ws refreshUndo]; };
    self.canvas.textTap = ^(NSInteger idx, CGPoint p) { [ws onTextTap:idx at:p]; };
    [self.view addSubview:self.canvas];

    // 顶栏：只有取消
    self.topBar = [UIView new];
    [self.view addSubview:self.topBar];
    UIButton *cancel = [self glassButton:@"取消" symbol:@"xmark" accent:NO action:@selector(onCancel)];
    cancel.tag = 901;
    [self.topBar addSubview:cancel];

    self.card = ZVipMakeGlass(26, YES);
    [self.view addSubview:self.card];
    self.ring = [UIView new];
    self.ring.userInteractionEnabled = NO;
    self.ring.backgroundColor = [UIColor clearColor];
    self.ring.layer.borderWidth = 2.5;
    self.ring.layer.borderColor = [UIColor whiteColor].CGColor;

    // 工具条：五个分类
    self.bar = ZVipMakeGlass(30, YES);
    [self.view addSubview:self.bar];
    NSArray *ct = @[@"涂鸦", @"形状", @"打码", @"文本", @"裁剪"];
    NSArray *cs = @[@"scribble", @"square.on.circle", @"eye.slash", @"textformat", @"crop"];
    NSMutableArray *cb = [NSMutableArray array];
    for (NSInteger i = 0; i < 5; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = 700 + i;
        [b setImage:[UIImage systemImageNamed:cs[i] withConfiguration:
                     [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]]
           forState:UIControlStateNormal];
        [b setTitle:ct[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        b.layer.cornerRadius = 20; b.layer.cornerCurve = kCACornerCurveContinuous;
        [b addTarget:self action:@selector(onCat:) forControlEvents:UIControlEventTouchUpInside];
        [self.bar.contentView addSubview:b];
        [cb addObject:b];
    }
    self.catBtns = cb;

    // 动作条：撤销 重做 | 复制 保存
    self.actBar = ZVipMakeGlass(-1, YES);
    [self.view addSubview:self.actBar];
    self.undoBtn = [self iconButton:@"arrow.uturn.backward" action:@selector(onUndo)];
    self.redoBtn = [self iconButton:@"arrow.uturn.forward" action:@selector(onRedo)];
    self.cpButton = [self pillButton:@"复制" symbol:@"doc.on.doc" accent:NO action:@selector(onCopy)];
    self.saveBtn = [self pillButton:@"保存" symbol:@"square.and.arrow.down" accent:YES action:@selector(onSave)];
    for (UIView *v in @[self.undoBtn, self.redoBtn, self.cpButton, self.saveBtn]) [self.actBar.contentView addSubview:v];

    [self selectCat:ZVCatDoodle];
    [self refreshUndo];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; gZVipOverlayActive = YES; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; gZVipOverlayActive = NO; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (UIButton *)glassButton:(NSString *)title symbol:(NSString *)sym accent:(BOOL)accent action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    UIVisualEffectView *g = ZVipMakeGlass(-1, YES);
    g.userInteractionEnabled = NO;
    g.tag = 1;
    [b addSubview:g];
    [b setImage:[UIImage systemImageNamed:sym withConfiguration:
                 [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]]
       forState:UIControlStateNormal];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    b.tintColor = [UIColor whiteColor];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

// 动作条里的胶囊按钮（不再套玻璃，避免玻璃叠玻璃）
- (UIButton *)pillButton:(NSString *)title symbol:(NSString *)sym accent:(BOOL)accent action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = accent ? [UIColor colorWithRed:0.16 green:0.52 blue:1 alpha:0.92] : [UIColor colorWithWhite:1 alpha:0.14];
    b.layer.cornerCurve = kCACornerCurveContinuous;
    [b setImage:[UIImage systemImageNamed:sym withConfiguration:
                 [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]]
       forState:UIControlStateNormal];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    b.tintColor = [UIColor whiteColor];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIButton *)iconButton:(NSString *)sym action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:sym withConfiguration:
                 [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]]
       forState:UIControlStateNormal];
    b.tintColor = [UIColor whiteColor];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets sa = self.view.safeAreaInsets;
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    CGFloat top = MAX(sa.top, 20);
    self.topBar.frame = CGRectMake(0, top + 4, W, 40);
    UIView *cancel = [self.topBar viewWithTag:901];
    cancel.frame = CGRectMake(14, 2, 82, 38);
    for (UIView *s in cancel.subviews) if (s.tag == 1) { s.frame = cancel.bounds; [cancel sendSubviewToBack:s]; }

    CGFloat bottom = MAX(sa.bottom, 12);
    CGFloat actH = 50, barH = 60;
    self.actBar.frame = CGRectMake(14, H - bottom - actH, W - 28, actH);
    CGFloat aw = self.actBar.bounds.size.width;
    self.undoBtn.frame = CGRectMake(6, 3, 44, 44);
    self.redoBtn.frame = CGRectMake(52, 3, 44, 44);
    self.saveBtn.frame = CGRectMake(aw - 7 - 88, 7, 88, 36);
    self.cpButton.frame = CGRectMake(CGRectGetMinX(self.saveBtn.frame) - 8 - 84, 7, 84, 36);
    self.saveBtn.layer.cornerRadius = 18; self.cpButton.layer.cornerRadius = 18;

    self.bar.frame = CGRectMake(14, CGRectGetMinY(self.actBar.frame) - 8 - barH, W - 28, barH);
    CGFloat bw = self.bar.bounds.size.width;
    CGFloat cw = (bw - 12) / 5.0;
    for (NSInteger i = 0; i < 5; i++) {
        UIButton *b = self.catBtns[i];
        b.frame = CGRectMake(6 + i * cw + 2, 10, cw - 4, 40);
        [self centerVertical:b];
    }
    CGFloat ch = [self cardHeight];
    self.card.frame = CGRectMake(14, CGRectGetMinY(self.bar.frame) - 8 - ch, W - 28, ch);
    [self layoutCard];
    CGFloat cTop = CGRectGetMaxY(self.topBar.frame) + 8;
    self.canvas.frame = CGRectMake(0, cTop, W, CGRectGetMinY(self.card.frame) - 8 - cTop);
}

- (void)centerVertical:(UIButton *)b {
    CGSize is = b.imageView.intrinsicContentSize;
    CGSize ts = b.titleLabel.intrinsicContentSize;
    b.imageEdgeInsets = UIEdgeInsetsMake(-(ts.height + 1), 0, 0, -ts.width);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, -is.width, -(is.height + 1), 0);
}

#pragma mark 分类 / 二级卡片

- (void)onCat:(UIButton *)b { [self selectCat:(ZVCat)(b.tag - 700)]; }

- (void)selectCat:(ZVCat)c {
    self.cat = c;
    for (UIButton *b in self.catBtns) {
        BOOL on = (b.tag - 700) == c;
        b.backgroundColor = on ? [UIColor colorWithWhite:1 alpha:0.16] : [UIColor clearColor];
        b.tintColor = on ? [UIColor whiteColor] : [UIColor colorWithWhite:1 alpha:0.55];
        [b setTitleColor:b.tintColor forState:UIControlStateNormal];
    }
    self.canvas.mode = c == ZVCatCrop ? ZVModeCrop : c == ZVCatText ? ZVModeText : ZVModeDraw;
    if (c == ZVCatCrop) { self.ratioSel = 0; self.canvas.cropAspect = 0; }
    if (c != ZVCatText) self.canvas.selIndex = -1;
    [self buildCard];
    [self.view setNeedsLayout];
}

- (void)buildCard {
    for (UIView *v in [self.card.contentView.subviews copy]) [v removeFromSuperview];
    [self.swatches removeAllObjects];
    UIView *cv = self.card.contentView;
    if (self.cat == ZVCatShape) {
        NSArray *syms = @[@"rectangle", @"circle", @"arrow.up.right", @"line.diagonal"];
        NSArray *tools = @[@(ZVOpRect), @(ZVOpCircle), @(ZVOpArrow), @(ZVOpLine)];
        for (NSUInteger i = 0; i < syms.count; i++) {
            [cv addSubview:[self toolChip:syms[i] title:nil tag:kZVTagChip + [tools[i] integerValue]
                                 selected:[tools[i] integerValue] == self.shapeTool action:@selector(onTool:)]];
        }
    } else if (self.cat == ZVCatMask) {
        NSArray *syms = @[@"square.grid.3x3.fill", @"drop.fill"];
        NSArray *titles = @[@"马赛克", @"模糊"];
        NSArray *tools = @[@(ZVOpMosaic), @(ZVOpBlur)];
        if (self.maskTool != ZVOpMosaic && self.maskTool != ZVOpBlur) self.maskTool = ZVOpMosaic;
        for (NSUInteger i = 0; i < syms.count; i++) {
            [cv addSubview:[self toolChip:syms[i] title:titles[i] tag:kZVTagChip + [tools[i] integerValue]
                                 selected:[tools[i] integerValue] == self.maskTool action:@selector(onTool:)]];
        }
    } else if (self.cat == ZVCatCrop) {
        for (NSInteger i = 0; i < 5; i++) {
            [cv addSubview:[self toolChip:nil title:[self ratioTitle:i] tag:kZVTagRatio + i
                                 selected:i == self.ratioSel action:@selector(onRatio:)]];
        }
        UIButton *reset = [self toolChip:@"arrow.counterclockwise" title:@"还原" tag:kZVTagCropBtn selected:NO action:@selector(onCropReset)];
        UIButton *apply = [self toolChip:@"checkmark" title:@"应用裁剪" tag:kZVTagCropBtn + 1 selected:YES action:@selector(onCropApply)];
        [cv addSubview:reset]; [cv addSubview:apply];
    }
    if (self.cat == ZVCatDoodle || self.cat == ZVCatShape || self.cat == ZVCatText) {
        NSArray *cols = @[[UIColor whiteColor], [UIColor blackColor], [UIColor systemRedColor], [UIColor systemOrangeColor],
                          [UIColor systemYellowColor], [UIColor systemGreenColor], [UIColor systemBlueColor], [UIColor systemPurpleColor]];
        for (UIColor *c in cols) {
            UIButton *s = [UIButton buttonWithType:UIButtonTypeCustom];
            s.backgroundColor = c;
            s.layer.borderWidth = 1;
            s.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
            [s addTarget:self action:@selector(onSwatch:) forControlEvents:UIControlEventTouchUpInside];
            s.tag = kZVTagSwatch;
            [cv addSubview:s];
            [self.swatches addObject:s];
        }
        UIButton *custom = [UIButton buttonWithType:UIButtonTypeSystem];
        [custom setImage:[UIImage systemImageNamed:@"paintpalette.fill"] forState:UIControlStateNormal];
        custom.tintColor = [UIColor whiteColor];
        custom.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
        custom.tag = kZVTagCustom;
        [custom addTarget:self action:@selector(onCustomColor) forControlEvents:UIControlEventTouchUpInside];
        [cv addSubview:custom];
        [self.swatches addObject:custom];
        [cv addSubview:self.ring];
    }
    if (self.cat == ZVCatText) {
        [cv addSubview:[self sliderRow:@"大小" tag:kZVTagSlider1 min:12 max:96 value:self.textSize]];
        UILabel *hint = [UILabel new];
        hint.tag = kZVTagHint;
        hint.text = @"点按图片添加文字 · 点按文字编辑 · 拖动移动";
        hint.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        hint.textColor = [UIColor colorWithWhite:1 alpha:0.55];
        hint.textAlignment = NSTextAlignmentCenter;
        [cv addSubview:hint];
    } else if (self.cat != ZVCatCrop) {
        [cv addSubview:[self sliderRow:@"粗细" tag:kZVTagSlider1 min:(self.cat == ZVCatMask ? 8 : 1)
                                   max:(self.cat == ZVCatMask ? 70 : 24)
                                 value:(self.cat == ZVCatDoodle ? self.penW : self.cat == ZVCatShape ? self.shapeW : self.maskW)]];
        if (self.cat == ZVCatMask) [cv addSubview:[self sliderRow:@"强度" tag:kZVTagSlider2 min:0 max:1 value:self.strength]];
    }
    [self layoutCard];
    [self refreshSwatches];
}

- (NSString *)ratioTitle:(NSInteger)i {
    if (i == 0) return @"自由";
    if (i == 1) return @"原始";
    if (i == 2) return @"1:1";
    CGFloat a = _rv[i];
    if (i == 3) return a >= 1 ? @"4:3" : @"3:4";
    return a >= 1 ? @"16:9" : @"9:16";
}

- (UIButton *)toolChip:(NSString *)sym title:(NSString *)title tag:(NSInteger)tag selected:(BOOL)sel action:(SEL)act {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.tag = tag;
    if (sym) {
        [b setImage:[UIImage systemImageNamed:sym withConfiguration:
                     [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]]
           forState:UIControlStateNormal];
    }
    if (title) {
        [b setTitle:title forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        if (sym) {
            b.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
            b.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
        }
    }
    b.layer.cornerRadius = 16; b.layer.cornerCurve = kCACornerCurveContinuous;
    b.backgroundColor = sel ? [UIColor colorWithWhite:1 alpha:0.9] : [UIColor colorWithWhite:1 alpha:0.1];
    b.tintColor = sel ? [UIColor blackColor] : [UIColor whiteColor];
    [b setTitleColor:b.tintColor forState:UIControlStateNormal];
    [b addTarget:self action:act forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIView *)sliderRow:(NSString *)title tag:(NSInteger)tag min:(float)mn max:(float)mx value:(float)v {
    UIView *row = [UIView new];
    row.tag = tag;
    UILabel *l = [UILabel new];
    l.text = title; l.tag = 1;
    l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    l.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    [row addSubview:l];
    UISlider *s = [UISlider new];
    s.tag = 2;
    s.minimumValue = mn; s.maximumValue = mx; s.value = v;
    s.minimumTrackTintColor = [UIColor whiteColor];
    s.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.2];
    [s addTarget:self action:@selector(onSlider:) forControlEvents:UIControlEventValueChanged];
    [s addTarget:self action:@selector(onSliderDown:) forControlEvents:UIControlEventTouchDown];
    [row addSubview:s];
    return row;
}

- (void)layoutCard {
    UIView *cv = self.card.contentView;
    CGFloat w = self.card.bounds.size.width;
    if (w <= 0) return;
    CGFloat y = 12;
    NSMutableArray *chips = [NSMutableArray array], *ratios = [NSMutableArray array], *cbtn = [NSMutableArray array];
    for (UIView *v in cv.subviews) {
        if (v.tag > kZVTagChip && v.tag < kZVTagRatio) [chips addObject:v];
        else if (v.tag >= kZVTagRatio && v.tag < kZVTagRatio + 5) [ratios addObject:v];
        else if (v.tag == kZVTagCropBtn || v.tag == kZVTagCropBtn + 1) [cbtn addObject:v];
    }
    [ratios sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { return a.tag < b.tag ? NSOrderedAscending : NSOrderedDescending; }];
    [cbtn sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { return a.tag < b.tag ? NSOrderedAscending : NSOrderedDescending; }];
    for (NSArray *rowItems in @[chips, ratios, cbtn]) {
        if (!rowItems.count) continue;
        CGFloat gap = 8, cw = (w - 24 - gap * (rowItems.count - 1)) / rowItems.count;
        for (NSUInteger i = 0; i < rowItems.count; i++) ((UIView *)rowItems[i]).frame = CGRectMake(12 + i * (cw + gap), y, cw, 34);
        y += 34 + 10;
    }
    if (self.swatches.count) {
        // 正方形帧 + 半径 = 边长/2 → 必为正圆；不再用 transform 放大（transform 下设 frame 会变形）
        CGFloat d = 28, n = self.swatches.count;
        CGFloat gap = (w - 24 - d * n) / (n - 1);
        for (NSUInteger i = 0; i < self.swatches.count; i++) {
            UIView *s = self.swatches[i];
            s.transform = CGAffineTransformIdentity;
            s.bounds = CGRectMake(0, 0, d, d);
            s.center = CGPointMake(12 + i * (d + gap) + d / 2, y + 4 + d / 2);
            s.layer.cornerRadius = d / 2;
            s.layer.cornerCurve = kCACornerCurveCircular;
        }
        y += d + 18;
    }
    for (UIView *row in cv.subviews) {
        if (row.tag != kZVTagSlider1 && row.tag != kZVTagSlider2) continue;
        row.frame = CGRectMake(12, y, w - 24, 30);
        [row viewWithTag:1].frame = CGRectMake(2, 0, 36, 30);
        [row viewWithTag:2].frame = CGRectMake(42, 0, w - 24 - 46, 30);
        y += 32;
    }
    UIView *hint = [cv viewWithTag:kZVTagHint];
    if (hint) hint.frame = CGRectMake(12, y - 2, w - 24, 16);
    [self refreshSwatches];
}

- (UIColor *)activeColor {
    if (self.cat == ZVCatText) {
        ZVOp *sel = [self selectedText];
        if (sel) return sel.color;
    }
    return self.color;
}

- (void)refreshSwatches {
    UIColor *cur = [self activeColor];
    UIView *target = nil;
    for (UIButton *s in self.swatches) if (s.tag == kZVTagSwatch && [s.backgroundColor isEqual:cur]) target = s;
    UIView *custom = nil; for (UIView *s in self.swatches) if (s.tag == kZVTagCustom) custom = s;
    if (!target) target = custom;
    if (!target || !self.ring.superview) { self.ring.hidden = YES; return; }
    self.ring.hidden = NO;
    CGFloat d = target.bounds.size.width + 10;
    self.ring.bounds = CGRectMake(0, 0, d, d);
    self.ring.center = target.center;
    self.ring.layer.cornerRadius = d / 2;
    self.ring.layer.cornerCurve = kCACornerCurveCircular;
    self.ring.layer.borderColor = (target == custom ? cur : [UIColor whiteColor]).CGColor;
}

- (void)onTool:(UIButton *)b {
    ZVOpType t = (ZVOpType)(b.tag - kZVTagChip);
    if (ZVIsMask(t)) self.maskTool = t; else self.shapeTool = t;
    [self buildCard];
}

- (ZVOp *)selectedText {
    NSInteger i = self.canvas.selIndex;
    if (i < 0 || i >= (NSInteger)self.canvas.ops.count) return nil;
    ZVOp *o = self.canvas.ops[i];
    return o.type == ZVOpText ? o : nil;
}

- (void)applyColor:(UIColor *)c {
    self.color = c;
    ZVOp *sel = self.cat == ZVCatText ? [self selectedText] : nil;
    if (sel && ![sel.color isEqual:c]) {
        ZVOp *n = [sel copy]; n.color = c;
        [self.canvas replaceOpAt:self.canvas.selIndex with:n];
    }
    [self refreshSwatches];
}
- (void)onSwatch:(UIButton *)b { [self applyColor:b.backgroundColor]; }
- (void)onCustomColor {
    UIColorPickerViewController *p = [UIColorPickerViewController new];
    p.selectedColor = [self activeColor];
    p.supportsAlpha = NO;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)vc { self.color = vc.selectedColor; [self refreshSwatches]; }
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)vc { [self applyColor:vc.selectedColor]; }

- (void)onSliderDown:(UISlider *)s {
    if (self.cat == ZVCatText && [self selectedText]) [self.canvas pushUndoSnapshot];
}
- (void)onSlider:(UISlider *)s {
    NSInteger tag = s.superview.tag;
    if (tag == kZVTagSlider2) { self.strength = round(s.value * 20) / 20.0; return; }
    if (self.cat == ZVCatDoodle) self.penW = s.value;
    else if (self.cat == ZVCatShape) self.shapeW = s.value;
    else if (self.cat == ZVCatMask) self.maskW = s.value;
    else if (self.cat == ZVCatText) {
        self.textSize = s.value;
        ZVOp *sel = [self selectedText];
        if (sel) {
            ZVOp *n = [sel copy]; n.width = self.textSize * self.canvas.viewToImage;
            [self.canvas liveReplaceOpAt:self.canvas.selIndex with:n];
        }
    }
}

- (ZVOp *)newOp {
    if (self.busy) return nil;
    ZVOp *op = [ZVOp new];
    CGFloat k = self.canvas.viewToImage;
    if (self.cat == ZVCatDoodle) { op.type = ZVOpPen; op.width = self.penW * k; op.color = self.color; }
    else if (self.cat == ZVCatShape) { op.type = self.shapeTool; op.width = self.shapeW * k; op.color = self.color; }
    else if (self.cat == ZVCatMask) { op.type = self.maskTool; op.width = self.maskW * k; op.strength = self.strength; }
    else return nil;
    return op;
}

#pragma mark 文本

- (void)onTextTap:(NSInteger)idx at:(CGPoint)p {
    if (idx <= -2) {   // 拖动结束
        self.canvas.selIndex = -2 - idx;
        [self.canvas setNeedsDisplay];
        [self refreshSwatches];
        return;
    }
    if (idx >= 0) {
        self.canvas.selIndex = idx;
        [self.canvas setNeedsDisplay];
        [self refreshSwatches];
        [self promptText:self.canvas.ops[idx].text index:idx at:p];
        return;
    }
    self.canvas.selIndex = -1;
    [self.canvas setNeedsDisplay];
    [self promptText:nil index:-1 at:p];
}

- (void)promptText:(NSString *)cur index:(NSInteger)idx at:(CGPoint)p {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:idx >= 0 ? @"编辑文字" : @"添加文字" message:nil
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = cur; tf.placeholder = @"输入文字"; tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) ws = self;
    __weak UIAlertController *wac = ac;
    if (idx >= 0) {
        [ac addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            NSMutableArray *m = [ws.canvas.ops mutableCopy];
            if (idx < (NSInteger)m.count) { [m removeObjectAtIndex:idx]; ws.canvas.selIndex = -1; [ws.canvas commitOps:m]; }
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *t = [wac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        ZVipEditVC *s = ws;
        if (!s) return;
        if (idx >= 0) {
            if (idx >= (NSInteger)s.canvas.ops.count) return;
            if (!t.length) {
                NSMutableArray *m = [s.canvas.ops mutableCopy]; [m removeObjectAtIndex:idx];
                s.canvas.selIndex = -1; [s.canvas commitOps:m]; return;
            }
            ZVOp *n = [s.canvas.ops[idx] copy]; n.text = t;
            [s.canvas replaceOpAt:idx with:n];
        } else if (t.length) {
            ZVOp *op = [ZVOp new];
            op.type = ZVOpText; op.text = t; op.color = s.color;
            op.width = s.textSize * s.canvas.viewToImage;
            op.p1 = p; op.p2 = p;
            [s.canvas appendOp:op];
            s.canvas.selIndex = (NSInteger)s.canvas.ops.count - 1;
            [s.canvas setNeedsDisplay];
        }
        [s refreshSwatches];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark 裁剪

- (void)onRatio:(UIButton *)b {
    NSInteger i = b.tag - kZVTagRatio;
    if (i == self.ratioSel && (i == 3 || i == 4)) _rv[i] = 1.0 / _rv[i];   // 再点一次翻转横竖
    self.ratioSel = i;
    [self.canvas setCropAspectValue:_rv[i]];
    [self buildCard];
}
- (void)onCropReset { self.ratioSel = 0; [self.canvas resetCrop]; [self buildCard]; }
- (void)onCropApply {
    BOOL did = [self.canvas applyCrop];
    CGRect r = self.canvas.cropRect;
    ZVDiag([NSString stringWithFormat:@"zy editor crop applied=%d rect=%.0f,%.0f,%.0fx%.0f", did, r.origin.x, r.origin.y, r.size.width, r.size.height]);
    if (did) ZVipToastIcon(@"已裁剪", @"crop");
    [self selectCat:ZVCatDoodle];
}

#pragma mark 撤销 / 重做 / 动作

- (void)refreshUndo {
    self.undoBtn.enabled = self.canvas.canUndo;
    self.redoBtn.enabled = self.canvas.canRedo;
    self.undoBtn.alpha = self.undoBtn.enabled ? 1 : 0.35;
    self.redoBtn.alpha = self.redoBtn.enabled ? 1 : 0.35;
    if (self.canvas.selIndex >= (NSInteger)self.canvas.ops.count) self.canvas.selIndex = -1;
    [self refreshSwatches];
}
- (void)onUndo { [self.canvas undo]; }
- (void)onRedo { [self.canvas redoOne]; }

- (void)onCancel {
    if (!self.canvas.hasEdits) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"放弃编辑？" message:@"未保存的修改将丢失"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"继续编辑" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"放弃" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)exportThen:(void (^)(UIImage *img))done {
    if (self.busy) return;
    self.busy = YES;
    self.cpButton.enabled = NO; self.saveBtn.enabled = NO;
    UIImage *base = self.canvas.base;
    NSArray *ops = [self.canvas.ops copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *out = nil;
        @try { out = [ZVCanvas renderBase:base ops:ops]; } @catch (id e) { out = nil; }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            self.cpButton.enabled = YES; self.saveBtn.enabled = YES;
            done(out);
        });
    });
}

- (void)closeSoon {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.presentingViewController) [self dismissViewControllerAnimated:YES completion:nil];
    });
}

- (void)onCopy {
    NSUInteger n = self.canvas.ops.count;
    [self exportThen:^(UIImage *img) {
        if (img) [UIPasteboard generalPasteboard].image = img;
        ZVDiag([NSString stringWithFormat:@"zy editor copy result=%@ size=%.0fx%.0f ops=%lu", img ? @"ok" : @"fail",
                img.size.width * img.scale, img.size.height * img.scale, (unsigned long)n]);
        if (img) { ZVipToastIcon(@"已复制到剪贴板", @"doc.on.doc.fill"); [self closeSoon]; }
        else ZVipToastIcon(@"复制失败", @"exclamationmark.triangle.fill");
    }];
}

- (void)onSave {
    [self exportThen:^(UIImage *img) {
        if (!img) { ZVDiag(@"zy editor save result=fail(render)"); ZVipToastIcon(@"保存失败", @"exclamationmark.triangle.fill"); return; }
        self.busy = YES;
        [[ZVipSaver shared] saveImage:img tag:@"editor" done:^(BOOL ok) {
            self.busy = NO;
            if (ok) [self closeSoon];
        }];
    }];
}
@end

void ZVipOpenEditor(UIImage *image) {
    if (!image) return;
    UIViewController *host = ZVipTopVC();
    if (!host) return;
    ZVipEditVC *e = [ZVipEditVC new];
    e.source = image;
    e.modalPresentationStyle = UIModalPresentationFullScreen;
    [host presentViewController:e animated:YES completion:nil];
}

#pragma mark - 双指长按菜单

@interface ZVipMenuVC : UIViewController
@property (nonatomic, strong) NSArray<NSDictionary *> *items;   // title, symbol, block
@property (nonatomic) CGPoint anchor;
@property (nonatomic, strong) UIView *menu;
@property (nonatomic, copy) void (^onClose)(void);
@end

static UIWindow *gZVMenuWin = nil;

@implementation ZVipMenuVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    UIButton *bg = [UIButton buttonWithType:UIButtonTypeCustom];
    bg.frame = self.view.bounds;
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [bg addTarget:self action:@selector(dismissMenu) forControlEvents:UIControlEventTouchDown];
    [self.view addSubview:bg];

    CGFloat mw = 224, rh = 50;
    CGFloat mh = rh * self.items.count;
    CGSize S = [UIScreen mainScreen].bounds.size;
    UIEdgeInsets sa = UIEdgeInsetsMake(50, 0, 34, 0);
    UIWindow *mw0 = ZVMainWindow();
    if (mw0) sa = mw0.safeAreaInsets;
    CGFloat x = MIN(MAX(12, self.anchor.x - mw / 2), S.width - 12 - mw);
    CGFloat y = self.anchor.y + 14;
    if (y + mh > S.height - sa.bottom - 12) y = self.anchor.y - 14 - mh;
    y = MAX(sa.top + 8, y);
    CGRect f = CGRectMake(x, y, mw, mh);

    UIView *shadow = [[UIView alloc] initWithFrame:f];
    shadow.layer.shadowColor = [UIColor blackColor].CGColor;
    shadow.layer.shadowOpacity = 0.22;
    shadow.layer.shadowRadius = 24;
    shadow.layer.shadowOffset = CGSizeMake(0, 10);
    UIVisualEffectView *g = ZVipMakeGlass(24, NO);
    g.frame = shadow.bounds;
    [shadow addSubview:g];
    for (NSUInteger i = 0; i < self.items.count; i++) {
        NSDictionary *it = self.items[i];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(0, i * rh, mw, rh);
        b.tag = 100 + i;
        b.tintColor = [UIColor labelColor];
        [b setImage:[UIImage systemImageNamed:it[@"symbol"] withConfiguration:
                     [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium]]
           forState:UIControlStateNormal];
        [b setTitle:it[@"title"] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 18, 0, 0);
        b.titleEdgeInsets = UIEdgeInsetsMake(0, 12, 0, -12);
        [b addTarget:self action:@selector(onItem:) forControlEvents:UIControlEventTouchUpInside];
        [g.contentView addSubview:b];
        if (i + 1 < self.items.count) {
            UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(52, (i + 1) * rh - 0.33, mw - 52, 0.33)];
            sep.backgroundColor = [UIColor separatorColor];
            [g.contentView addSubview:sep];
        }
    }
    [self.view addSubview:shadow];
    self.menu = shadow;
    // 从触点长出
    CGFloat ax = MIN(MAX((self.anchor.x - f.origin.x) / f.size.width, 0), 1);
    CGFloat ay = MIN(MAX((self.anchor.y - f.origin.y) / f.size.height, 0), 1);
    shadow.layer.anchorPoint = CGPointMake(ax, ay);
    shadow.frame = f;
    shadow.transform = CGAffineTransformMakeScale(0.2, 0.2);
    shadow.alpha = 0;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0.6 options:0 animations:^{
        self.menu.transform = CGAffineTransformIdentity;
        self.menu.alpha = 1;
    } completion:nil];
}
- (void)dismissMenuThen:(void (^)(void))then {
    [UIView animateWithDuration:0.18 animations:^{
        self.menu.transform = CGAffineTransformMakeScale(0.6, 0.6);
        self.menu.alpha = 0;
    } completion:^(BOOL f) {
        if (self.onClose) self.onClose();
        if (then) then();
    }];
}
- (void)dismissMenu { [self dismissMenuThen:nil]; }
- (void)onItem:(UIButton *)b {
    NSDictionary *it = self.items[b.tag - 100];
    void (^blk)(void) = it[@"block"];
    [self dismissMenuThen:blk];
}
@end

static BOOL ZVIsPlayableVideoURL(NSURL *u) {
    if (!u) return NO;
    NSString *s = u.scheme.lowercaseString;
    return u.isFileURL || [s isEqualToString:@"http"] || [s isEqualToString:@"https"];
}

void ZVipShowMediaMenu(UIImage *image, NSURL *videoURL, CGPoint point) {
    if (gZVMenuWin) return;
    if (!image && !videoURL) return;
    NSMutableArray *items = [NSMutableArray array];
    if (videoURL) {
        BOOL hls = [videoURL.pathExtension.lowercaseString isEqualToString:@"m3u8"];
        if (ZVIsPlayableVideoURL(videoURL) && !hls) {
            [items addObject:@{ @"title": @"保存视频", @"symbol": @"square.and.arrow.down",
                                @"block": ^{ [[ZVipSaver shared] saveVideoAtURL:videoURL]; } }];
        }
        if (!videoURL.isFileURL) {
            [items addObject:@{ @"title": @"复制链接", @"symbol": @"link",
                                @"block": ^{ [UIPasteboard generalPasteboard].string = videoURL.absoluteString; ZVipToastIcon(@"链接已复制", @"link"); } }];
        }
        [items addObject:@{ @"title": @"分享", @"symbol": @"square.and.arrow.up",
                            @"block": ^{ ZVShare(@[videoURL], ZVipTopVC(), point); } }];
    } else {
        [items addObject:@{ @"title": @"保存到相册", @"symbol": @"square.and.arrow.down",
                            @"block": ^{ [[ZVipSaver shared] saveImage:image tag:@"menu"]; } }];
        [items addObject:@{ @"title": @"复制图片", @"symbol": @"doc.on.doc",
                            @"block": ^{ [UIPasteboard generalPasteboard].image = image; ZVipToastIcon(@"图片已复制", @"doc.on.doc.fill"); } }];
        [items addObject:@{ @"title": @"编辑图片", @"symbol": @"pencil.tip.crop.circle",
                            @"block": ^{ ZVipOpenEditor(image); } }];
        [items addObject:@{ @"title": @"分享", @"symbol": @"square.and.arrow.up",
                            @"block": ^{ ZVShare(@[image], ZVipTopVC(), point); } }];
    }
    UIWindowScene *scene = nil;
    for (id sc in [UIApplication sharedApplication].connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) { scene = sc; break; }
    }
    UIWindow *w = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    w.frame = [UIScreen mainScreen].bounds;
    w.windowLevel = UIWindowLevelAlert + 900;
    w.backgroundColor = [UIColor clearColor];
    ZVipMenuVC *vc = [ZVipMenuVC new];
    vc.items = items;
    vc.anchor = point;
    vc.onClose = ^{ gZVMenuWin.hidden = YES; gZVMenuWin = nil; gZVipOverlayActive = NO; };
    w.rootViewController = vc;
    w.hidden = NO;
    gZVMenuWin = w;
    gZVipOverlayActive = YES;
}
