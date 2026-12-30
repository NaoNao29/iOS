// ZVIPEdit.m — v23
// · 液态玻璃工具（UIGlassEffect 运行时探测，退回 UIBlurEffect）
// · 双指长按媒体菜单（从触点长出的玻璃菜单）
// · 图片编辑器重写：涂鸦 / 形状（矩形 圆形 箭头 直线）/ 打码（马赛克 毛玻璃 模糊，CoreImage + 笔刷蒙版）
//   完整撤销/重做栈；坐标按 aspect-fit 图片区域换算（修复 letterbox 偏移）；复制/保存均为原图分辨率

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
    UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:eff];
    v.layer.cornerRadius = cornerRadius;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.clipsToBounds = YES;
    if (!gcls) {
        v.layer.borderWidth = 0.6;
        v.layer.borderColor = [UIColor colorWithWhite:1 alpha:dark ? 0.18 : 0.4].CGColor;
    }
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

void ZVipToast(NSString *text) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *w = nil;
        for (UIWindow *x in [UIApplication sharedApplication].windows) {
            if (!x.hidden && x.windowLevel >= UIWindowLevelNormal && (!w || x.windowLevel >= w.windowLevel)) w = x;
        }
        if (!w) return;
        UIFont *f = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        CGSize ts = [text boundingRectWithSize:CGSizeMake(w.bounds.size.width - 80, 60)
                                       options:NSStringDrawingUsesLineFragmentOrigin
                                    attributes:@{NSFontAttributeName: f} context:nil].size;
        CGFloat bw = ceil(ts.width) + 36, bh = MAX(40, ceil(ts.height) + 20);
        UIVisualEffectView *g = ZVipMakeGlass(bh / 2, YES);
        g.frame = CGRectMake((w.bounds.size.width - bw) / 2, w.safeAreaInsets.top + 54, bw, bh);
        UILabel *l = [[UILabel alloc] initWithFrame:g.bounds];
        l.text = text; l.font = f; l.numberOfLines = 2;
        l.textAlignment = NSTextAlignmentCenter;
        l.textColor = [UIColor whiteColor];
        [g.contentView addSubview:l];
        g.alpha = 0; g.transform = CGAffineTransformMakeScale(0.85, 0.85);
        [w addSubview:g];
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5 options:0 animations:^{
            g.alpha = 1; g.transform = CGAffineTransformIdentity;
        } completion:^(BOOL fin) {
            [UIView animateWithDuration:0.25 delay:1.4 options:0 animations:^{ g.alpha = 0; }
                             completion:^(BOOL f2) { [g removeFromSuperview]; }];
        }];
    });
}

#pragma mark - 保存回调宿主

@interface ZVipSaver : NSObject
+ (instancetype)shared;
- (void)saveImage:(UIImage *)img tag:(NSString *)tag;
- (void)saveVideoAtURL:(NSURL *)url;
@end

@implementation ZVipSaver
+ (instancetype)shared {
    static ZVipSaver *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [ZVipSaver new]; });
    return s;
}
- (void)saveImage:(UIImage *)img tag:(NSString *)tag {
    if (!img) { ZVipToast(@"没有可保存的图片"); return; }
    objc_setAssociatedObject(img, "zvtag", tag ?: @"img", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIImageWriteToSavedPhotosAlbum(img, self, @selector(image:didFinishSavingWithError:contextInfo:), NULL);
}
- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)ctx {
    NSString *tag = objc_getAssociatedObject(image, "zvtag") ?: @"img";
    ZVDiag([NSString stringWithFormat:@"zy %@ save result=%@ size=%.0fx%.0f err=%@", tag, error ? @"fail" : @"ok",
            image.size.width * image.scale, image.size.height * image.scale, error.localizedDescription ?: @""]);
    ZVipToast(error ? [NSString stringWithFormat:@"保存失败：%@", error.localizedDescription] : @"已保存到相册");
}
- (void)saveVideoAtURL:(NSURL *)url {
    if (!url) return;
    if (url.isFileURL) { [self saveLocalVideo:url.path]; return; }
    ZVipToast(@"正在下载视频…");
    NSURLSessionDownloadTask *t = [[NSURLSession sharedSession] downloadTaskWithURL:url
        completionHandler:^(NSURL *loc, NSURLResponse *resp, NSError *err) {
        if (err || !loc) {
            ZVDiag([NSString stringWithFormat:@"zy video download fail %@", err.localizedDescription ?: @"nil"]);
            ZVipToast(@"视频下载失败");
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
            if (mvErr) { ZVipToast(@"视频保存失败"); return; }
            [self saveLocalVideo:dst];
        });
    }];
    [t resume];
}
- (void)saveLocalVideo:(NSString *)path {
    if (!UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(path)) {
        ZVDiag([NSString stringWithFormat:@"zy video save incompatible %@", path.lastPathComponent]);
        ZVipToast(@"该视频格式无法存入相册");
        return;
    }
    UISaveVideoAtPathToSavedPhotosAlbum(path, self, @selector(video:didFinishSavingWithError:contextInfo:), NULL);
}
- (void)video:(NSString *)path didFinishSavingWithError:(NSError *)error contextInfo:(void *)ctx {
    ZVDiag([NSString stringWithFormat:@"zy video save result=%@ err=%@", error ? @"fail" : @"ok", error.localizedDescription ?: @""]);
    ZVipToast(error ? @"视频保存失败" : @"视频已保存到相册");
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
    ZVOpFrost,
    ZVOpBlur
};

static BOOL ZVIsMask(ZVOpType t) { return t == ZVOpMosaic || t == ZVOpFrost || t == ZVOpBlur; }

@interface ZVOp : NSObject
@property (nonatomic) ZVOpType type;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat width;      // 图片像素
@property (nonatomic) CGFloat strength;   // 0..1（打码）
@property (nonatomic, strong) NSMutableArray<NSValue *> *pts; // 图片像素坐标
@property (nonatomic) CGPoint p1, p2;
@end
@implementation ZVOp
@end

static CGPathRef ZVCreatePolyline(NSArray<NSValue *> *pts) CF_RETURNS_RETAINED;
static CGPathRef ZVCreatePolyline(NSArray<NSValue *> *pts) {
    CGMutablePathRef p = CGPathCreateMutable();
    if (!pts.count) return p;
    CGPoint a = pts[0].CGPointValue;
    CGPathMoveToPoint(p, NULL, a.x, a.y);
    if (pts.count == 1) { CGPathAddLineToPoint(p, NULL, a.x + 0.01, a.y + 0.01); return p; }
    for (NSUInteger i = 1; i < pts.count; i++) {
        CGPoint b = pts[i].CGPointValue;
        if (i + 1 < pts.count) {
            CGPoint mid = CGPointMake((a.x + b.x) / 2, (a.y + b.y) / 2);
            CGPathAddQuadCurveToPoint(p, NULL, a.x, a.y, mid.x, mid.y);
            if (i == 1) CGPathAddLineToPoint(p, NULL, mid.x, mid.y);
        } else {
            CGPathAddLineToPoint(p, NULL, b.x, b.y);
        }
        a = b;
    }
    return p;
}

// 在「图片像素坐标系」里画一个操作；effectFor 提供打码效果图（同尺寸语义，绘制到 0,0,W,H）
static void ZVDrawOp(CGContextRef ctx, ZVOp *op, CGSize imgSize, UIImage *(^effectFor)(ZVOpType t, CGFloat s)) {
    if (!op) return;
    CGContextSaveGState(ctx);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextSetLineWidth(ctx, op.width);
    CGContextSetStrokeColorWithColor(ctx, (op.color ?: [UIColor redColor]).CGColor);
    CGContextSetFillColorWithColor(ctx, (op.color ?: [UIColor redColor]).CGColor);
    CGRect r = CGRectMake(MIN(op.p1.x, op.p2.x), MIN(op.p1.y, op.p2.y), fabs(op.p2.x - op.p1.x), fabs(op.p2.y - op.p1.y));
    switch (op.type) {
        case ZVOpPen: {
            CGPathRef p = ZVCreatePolyline(op.pts);
            CGContextAddPath(ctx, p); CGContextStrokePath(ctx);
            CGPathRelease(p);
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
        case ZVOpMosaic:
        case ZVOpFrost:
        case ZVOpBlur: {
            UIImage *eff = effectFor ? effectFor(op.type, op.strength) : nil;
            if (eff) {
                CGPathRef p = ZVCreatePolyline(op.pts);
                CGContextAddPath(ctx, p);
                CGPathRelease(p);
                CGContextReplacePathWithStrokedPath(ctx);
                CGContextClip(ctx);
                [eff drawInRect:CGRectMake(0, 0, imgSize.width, imgSize.height)];
            }
            break;
        }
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
        } else if (t == ZVOpBlur) {
            CIFilter *f = [CIFilter filterWithName:@"CIGaussianBlur"];
            [f setValue:clamped forKey:kCIInputImageKey];
            [f setValue:@(MAX(2.0, W * (0.004 + 0.03 * s))) forKey:kCIInputRadiusKey];
            out = [f.outputImage imageByCroppingToRect:ext];
        } else if (t == ZVOpFrost) {
            CIFilter *f = [CIFilter filterWithName:@"CIGaussianBlur"];
            [f setValue:clamped forKey:kCIInputImageKey];
            [f setValue:@(MAX(3.0, W * (0.006 + 0.025 * s))) forKey:kCIInputRadiusKey];
            CIImage *blur = [f.outputImage imageByCroppingToRect:ext];
            CIImage *white = [[CIImage imageWithColor:[CIColor colorWithRed:1 green:1 blue:1 alpha:0.18 + 0.22 * s]]
                              imageByCroppingToRect:ext];
            CIImage *cur = [white imageByCompositingOverImage:blur];
            CIFilter *rnd = [CIFilter filterWithName:@"CIRandomGenerator"];
            CIFilter *cm = [CIFilter filterWithName:@"CIColorMatrix"];
            if (rnd.outputImage && cm) {
                [cm setValue:rnd.outputImage forKey:kCIInputImageKey];
                [cm setValue:[CIVector vectorWithX:1 Y:0 Z:0 W:0] forKey:@"inputRVector"];
                [cm setValue:[CIVector vectorWithX:1 Y:0 Z:0 W:0] forKey:@"inputGVector"];
                [cm setValue:[CIVector vectorWithX:1 Y:0 Z:0 W:0] forKey:@"inputBVector"];
                [cm setValue:[CIVector vectorWithX:0 Y:0 Z:0 W:0] forKey:@"inputAVector"];
                [cm setValue:[CIVector vectorWithX:0 Y:0 Z:0 W:0.07] forKey:@"inputBiasVector"];
                CIImage *noise = [cm.outputImage imageByCroppingToRect:ext];
                if (noise) cur = [noise imageByCompositingOverImage:cur];
            }
            out = cur;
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

#pragma mark - 画布

@interface ZVCanvas : UIView
@property (nonatomic, strong) UIImage *base;        // 原图（方向已校正，scale 1）
@property (nonatomic, strong) UIImage *preview;     // 预览图（最长边 ≤ 1600）
@property (nonatomic, strong) NSMutableArray<ZVOp *> *ops;
@property (nonatomic, strong) NSMutableArray<ZVOp *> *redo;
@property (nonatomic, strong) ZVOp *active;
@property (nonatomic, strong) UIImage *committed;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIImage *> *previewFx;
@property (nonatomic, copy) ZVOp *(^makeOp)(void);
@property (nonatomic, copy) void (^changed)(void);
@property (nonatomic) CGSize lastSize;
@end

@implementation ZVCanvas

- (instancetype)initWithImage:(UIImage *)img {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.base = ZVNormalize(img, 0);
        self.preview = ZVNormalize(self.base, 1600);
        self.ops = [NSMutableArray array];
        self.redo = [NSMutableArray array];
        self.previewFx = [NSMutableDictionary dictionary];
        self.backgroundColor = [UIColor clearColor];
        self.multipleTouchEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (CGSize)imgSize { return self.base.size; }

// aspect-fit 区域（视图坐标）
- (CGRect)imageRect {
    CGSize is = self.imgSize, vs = self.bounds.size;
    if (is.width <= 0 || is.height <= 0 || vs.width <= 0 || vs.height <= 0) return CGRectZero;
    CGFloat k = MIN(vs.width / is.width, vs.height / is.height);
    CGSize s = CGSizeMake(is.width * k, is.height * k);
    return CGRectMake((vs.width - s.width) / 2, (vs.height - s.height) / 2, s.width, s.height);
}
- (CGFloat)viewToImage { CGRect r = self.imageRect; return r.size.width > 0 ? self.imgSize.width / r.size.width : 1; }
- (CGPoint)toImage:(CGPoint)p {
    CGRect r = self.imageRect; CGFloat k = self.viewToImage;
    return CGPointMake((p.x - r.origin.x) * k, (p.y - r.origin.y) * k);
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

- (void)drawOps:(NSArray *)ops active:(ZVOp *)act inContext:(CGContextRef)ctx rect:(CGRect)ir {
    CGSize is = self.imgSize;
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, ir);
    CGContextTranslateCTM(ctx, ir.origin.x, ir.origin.y);
    CGContextScaleCTM(ctx, ir.size.width / is.width, ir.size.height / is.height);
    __weak typeof(self) ws = self;
    UIImage *(^fx)(ZVOpType, CGFloat) = ^UIImage *(ZVOpType t, CGFloat s) { return [ws previewEffect:t strength:s]; };
    for (ZVOp *op in ops) ZVDrawOp(ctx, op, is, fx);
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
        [self.preview drawInRect:ir];
        [self drawOps:ops active:nil inContext:c.CGContext rect:ir];
    }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGSizeEqualToSize(self.lastSize, self.bounds.size)) {
        self.lastSize = self.bounds.size;
        [self rebuildCommitted];
        [self setNeedsDisplay];
    }
}

- (void)drawRect:(CGRect)rect {
    if (!self.committed) [self rebuildCommitted];
    [self.committed drawInRect:self.bounds];
    if (self.active) [self drawOps:@[] active:self.active inContext:UIGraphicsGetCurrentContext() rect:self.imageRect];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (event.allTouches.count > 1) return;
    ZVOp *op = self.makeOp ? self.makeOp() : nil;
    if (!op) return;
    CGPoint p = [self toImage:[touches.anyObject locationInView:self]];
    op.p1 = p; op.p2 = p;
    op.pts = [NSMutableArray arrayWithObject:[NSValue valueWithCGPoint:p]];
    self.active = op;
    [self setNeedsDisplay];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    ZVOp *op = self.active;
    if (!op) return;
    if (event.allTouches.count > 1) { self.active = nil; [self setNeedsDisplay]; return; }
    UITouch *t = touches.anyObject;
    NSArray *co = [event coalescedTouchesForTouch:t] ?: @[t];
    for (UITouch *ct in co) {
        CGPoint p = [self toImage:[ct locationInView:self]];
        op.p2 = p;
        if (op.type == ZVOpPen || ZVIsMask(op.type)) {
            CGPoint last = op.pts.lastObject.CGPointValue;
            CGFloat d = hypot(p.x - last.x, p.y - last.y);
            if (d >= MAX(1.0, self.viewToImage * 1.5)) [op.pts addObject:[NSValue valueWithCGPoint:p]];
        }
    }
    [self setNeedsDisplay];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    ZVOp *op = self.active;
    self.active = nil;
    if (!op) return;
    CGFloat minLen = 6 * self.viewToImage;
    BOOL keep = YES;
    if (op.type == ZVOpRect || op.type == ZVOpCircle) {
        keep = fabs(op.p2.x - op.p1.x) >= minLen && fabs(op.p2.y - op.p1.y) >= minLen;
    } else if (op.type == ZVOpLine || op.type == ZVOpArrow) {
        keep = hypot(op.p2.x - op.p1.x, op.p2.y - op.p1.y) >= minLen;
    }
    if (keep) {
        [self.ops addObject:op];
        [self.redo removeAllObjects];
        [self rebuildCommitted];
    }
    [self setNeedsDisplay];
    if (self.changed) self.changed();
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.active = nil;
    [self setNeedsDisplay];
}

- (void)undo {
    if (!self.ops.count) return;
    [self.redo addObject:self.ops.lastObject];
    [self.ops removeLastObject];
    [self rebuildCommitted]; [self setNeedsDisplay];
    if (self.changed) self.changed();
}
- (void)redoOne {
    if (!self.redo.count) return;
    [self.ops addObject:self.redo.lastObject];
    [self.redo removeLastObject];
    [self rebuildCommitted]; [self setNeedsDisplay];
    if (self.changed) self.changed();
}

// 原图分辨率导出（纯函数，可在后台线程调用；ops 需在主线程先拷贝）
+ (UIImage *)renderBase:(UIImage *)base ops:(NSArray<ZVOp *> *)ops {
    if (!base) return nil;
    if (!ops.count) return base;
    CGSize is = base.size;
    NSMutableDictionary *fxCache = [NSMutableDictionary dictionary];
    UIImage *(^fx)(ZVOpType, CGFloat) = ^UIImage *(ZVOpType t, CGFloat s) {
        NSString *k = [NSString stringWithFormat:@"%ld-%.2f", (long)t, s];
        UIImage *e = fxCache[k];
        if (!e) { e = ZVMakeEffect(base, t, s); if (e) fxCache[k] = e; }
        return e;
    };
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 1;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:is format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [base drawInRect:CGRectMake(0, 0, is.width, is.height)];
        for (ZVOp *op in ops) ZVDrawOp(c.CGContext, op, is, fx);
    }];
}
@end

#pragma mark - 编辑器 VC

typedef NS_ENUM(NSInteger, ZVCat) { ZVCatDoodle = 0, ZVCatShape, ZVCatMask };

@interface ZVipEditVC : UIViewController <UIColorPickerViewControllerDelegate>
@property (nonatomic, strong) UIImage *source;
@property (nonatomic, strong) ZVCanvas *canvas;
@property (nonatomic) ZVCat cat;
@property (nonatomic) ZVOpType shapeTool, maskTool;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat penW, shapeW, maskW, strength;   // 笔宽为屏幕 pt
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIVisualEffectView *card;
@property (nonatomic, strong) UIVisualEffectView *bar;
@property (nonatomic, strong) UIButton *undoBtn, *redoBtn;
@property (nonatomic, strong) NSArray<UIButton *> *catBtns;
@property (nonatomic, strong) NSMutableArray<UIButton *> *swatches;
@property (nonatomic) BOOL busy;
@end

static const CGFloat kZVCardH = 132;

@implementation ZVipEditVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.color = [UIColor systemRedColor];
    self.penW = 5; self.shapeW = 4; self.maskW = 26; self.strength = 0.5;
    self.shapeTool = ZVOpRect; self.maskTool = ZVOpMosaic;
    self.swatches = [NSMutableArray array];

    self.canvas = [[ZVCanvas alloc] initWithImage:self.source];
    __weak typeof(self) ws = self;
    self.canvas.makeOp = ^ZVOp *{ return [ws newOp]; };
    self.canvas.changed = ^{ [ws refreshUndo]; };
    [self.view addSubview:self.canvas];

    // 顶栏
    self.topBar = [UIView new];
    [self.view addSubview:self.topBar];
    UIButton *cancel = [self glassButton:@"取消" symbol:@"xmark" accent:NO action:@selector(onCancel)];
    UIButton *copyB = [self glassButton:@"复制" symbol:@"doc.on.doc" accent:NO action:@selector(onCopy)];
    UIButton *saveB = [self glassButton:@"保存" symbol:@"square.and.arrow.down" accent:YES action:@selector(onSave)];
    cancel.tag = 901; copyB.tag = 902; saveB.tag = 903;
    [self.topBar addSubview:cancel]; [self.topBar addSubview:copyB]; [self.topBar addSubview:saveB];

    // 二级卡片
    self.card = ZVipMakeGlass(26, YES);
    [self.view addSubview:self.card];
    // 主工具条
    self.bar = ZVipMakeGlass(30, YES);
    [self.view addSubview:self.bar];
    self.undoBtn = [self iconButton:@"arrow.uturn.backward" action:@selector(onUndo)];
    self.redoBtn = [self iconButton:@"arrow.uturn.forward" action:@selector(onRedo)];
    [self.bar.contentView addSubview:self.undoBtn];
    [self.bar.contentView addSubview:self.redoBtn];
    NSArray *ct = @[@"涂鸦", @"形状", @"打码"];
    NSArray *cs = @[@"scribble", @"square.on.circle", @"eye.slash"];
    NSMutableArray *cb = [NSMutableArray array];
    for (NSInteger i = 0; i < 3; i++) {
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
    [self selectCat:ZVCatDoodle];
    [self refreshUndo];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; gZVipOverlayActive = YES; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; gZVipOverlayActive = NO; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (UIButton *)glassButton:(NSString *)title symbol:(NSString *)sym accent:(BOOL)accent action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    UIVisualEffectView *g = ZVipMakeGlass(19, YES);
    g.userInteractionEnabled = NO;
    g.tag = 1;
    [b addSubview:g];
    if (accent) {
        UIView *tint = [UIView new];
        tint.backgroundColor = [UIColor colorWithRed:0.16 green:0.52 blue:1 alpha:0.85];
        tint.userInteractionEnabled = NO;
        tint.tag = 2;
        tint.layer.cornerRadius = 19; tint.layer.cornerCurve = kCACornerCurveContinuous;
        [b addSubview:tint];
    }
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
    UIView *cancel = [self.topBar viewWithTag:901], *copyB = [self.topBar viewWithTag:902], *saveB = [self.topBar viewWithTag:903];
    cancel.frame = CGRectMake(14, 2, 82, 38);
    saveB.frame = CGRectMake(W - 14 - 82, 2, 82, 38);
    copyB.frame = CGRectMake(CGRectGetMinX(saveB.frame) - 8 - 82, 2, 82, 38);
    for (UIView *b in @[cancel, copyB, saveB]) {
        for (UIView *s in b.subviews) if (s.tag == 1 || s.tag == 2) { s.frame = b.bounds; [b sendSubviewToBack:s]; }
        UIView *g = nil; for (UIView *s in b.subviews) if (s.tag == 1) g = s;
        if (g) [b sendSubviewToBack:g];
    }
    CGFloat bottom = MAX(sa.bottom, 12);
    CGFloat barH = 60;
    self.bar.frame = CGRectMake(14, H - bottom - barH, W - 28, barH);
    CGFloat bw = self.bar.bounds.size.width;
    self.undoBtn.frame = CGRectMake(6, 8, 44, 44);
    self.redoBtn.frame = CGRectMake(bw - 50, 8, 44, 44);
    CGFloat cw = (bw - 112) / 3.0;
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = self.catBtns[i];
        b.frame = CGRectMake(56 + i * cw + 2, 10, cw - 4, 40);
        [self centerVertical:b];
    }
    self.card.frame = CGRectMake(14, CGRectGetMinY(self.bar.frame) - 10 - kZVCardH, W - 28, kZVCardH);
    [self layoutCard];
    CGFloat cTop = CGRectGetMaxY(self.topBar.frame) + 10;
    self.canvas.frame = CGRectMake(0, cTop, W, CGRectGetMinY(self.card.frame) - 10 - cTop);
}

- (void)centerVertical:(UIButton *)b {
    // 图标在上、文字在下
    CGSize is = b.imageView.intrinsicContentSize;
    CGSize ts = b.titleLabel.intrinsicContentSize;
    b.imageEdgeInsets = UIEdgeInsetsMake(-(ts.height + 1), 0, 0, -ts.width);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, -is.width, -(is.height + 1), 0);
}

#pragma mark 分类 / 二级行

- (void)onCat:(UIButton *)b { [self selectCat:(ZVCat)(b.tag - 700)]; }

- (void)selectCat:(ZVCat)c {
    self.cat = c;
    for (UIButton *b in self.catBtns) {
        BOOL on = (b.tag - 700) == c;
        b.backgroundColor = on ? [UIColor colorWithWhite:1 alpha:0.16] : [UIColor clearColor];
        b.tintColor = on ? [UIColor whiteColor] : [UIColor colorWithWhite:1 alpha:0.55];
        [b setTitleColor:b.tintColor forState:UIControlStateNormal];
    }
    [self buildCard];
}

- (void)buildCard {
    for (UIView *v in [self.card.contentView.subviews copy]) [v removeFromSuperview];
    [self.swatches removeAllObjects];
    UIView *cv = self.card.contentView;
    if (self.cat == ZVCatShape) {
        NSArray *syms = @[@"rectangle", @"circle", @"arrow.up.right", @"line.diagonal"];
        NSArray *tools = @[@(ZVOpRect), @(ZVOpCircle), @(ZVOpArrow), @(ZVOpLine)];
        for (NSUInteger i = 0; i < syms.count; i++) {
            UIButton *b = [self toolChip:syms[i] title:nil tag:800 + [tools[i] integerValue]
                                selected:[tools[i] integerValue] == self.shapeTool];
            [cv addSubview:b];
        }
    } else if (self.cat == ZVCatMask) {
        NSArray *syms = @[@"square.grid.3x3.fill", @"snowflake", @"drop.fill"];
        NSArray *titles = @[@"马赛克", @"毛玻璃", @"模糊"];
        NSArray *tools = @[@(ZVOpMosaic), @(ZVOpFrost), @(ZVOpBlur)];
        for (NSUInteger i = 0; i < syms.count; i++) {
            UIButton *b = [self toolChip:syms[i] title:titles[i] tag:800 + [tools[i] integerValue]
                                selected:[tools[i] integerValue] == self.maskTool];
            [cv addSubview:b];
        }
    }
    if (self.cat != ZVCatMask) {
        NSArray *cols = @[[UIColor whiteColor], [UIColor blackColor], [UIColor systemRedColor], [UIColor systemOrangeColor],
                          [UIColor systemYellowColor], [UIColor systemGreenColor], [UIColor systemBlueColor], [UIColor systemPurpleColor]];
        for (UIColor *c in cols) {
            UIButton *s = [UIButton buttonWithType:UIButtonTypeCustom];
            s.backgroundColor = c;
            s.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.9].CGColor;
            [s addTarget:self action:@selector(onSwatch:) forControlEvents:UIControlEventTouchUpInside];
            s.tag = 950;
            [cv addSubview:s];
            [self.swatches addObject:s];
        }
        UIButton *custom = [UIButton buttonWithType:UIButtonTypeSystem];
        [custom setImage:[UIImage systemImageNamed:@"paintpalette.fill"] forState:UIControlStateNormal];
        custom.tintColor = [UIColor whiteColor];
        custom.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
        custom.tag = 951;
        [custom addTarget:self action:@selector(onCustomColor) forControlEvents:UIControlEventTouchUpInside];
        [cv addSubview:custom];
        [self.swatches addObject:custom];
    }
    // 滑块：粗细（全部）+ 强度（打码）
    [cv addSubview:[self sliderRow:@"粗细" tag:960 min:(self.cat == ZVCatMask ? 8 : 1)
                               max:(self.cat == ZVCatMask ? 70 : 24)
                             value:(self.cat == ZVCatDoodle ? self.penW : self.cat == ZVCatShape ? self.shapeW : self.maskW)]];
    if (self.cat == ZVCatMask) [cv addSubview:[self sliderRow:@"强度" tag:961 min:0 max:1 value:self.strength]];
    [self refreshSwatches];
    [self layoutCard];
}

- (UIButton *)toolChip:(NSString *)sym title:(NSString *)title tag:(NSInteger)tag selected:(BOOL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.tag = tag;
    [b setImage:[UIImage systemImageNamed:sym withConfiguration:
                 [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]]
       forState:UIControlStateNormal];
    if (title) {
        [b setTitle:title forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        b.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
        b.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    }
    b.layer.cornerRadius = 16; b.layer.cornerCurve = kCACornerCurveContinuous;
    b.backgroundColor = sel ? [UIColor colorWithWhite:1 alpha:0.9] : [UIColor colorWithWhite:1 alpha:0.1];
    b.tintColor = sel ? [UIColor blackColor] : [UIColor whiteColor];
    [b setTitleColor:b.tintColor forState:UIControlStateNormal];
    [b addTarget:self action:@selector(onTool:) forControlEvents:UIControlEventTouchUpInside];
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
    [row addSubview:s];
    return row;
}

- (void)layoutCard {
    UIView *cv = self.card.contentView;
    CGFloat w = self.card.bounds.size.width;
    if (w <= 0) return;
    CGFloat y = 12;
    NSMutableArray *chips = [NSMutableArray array];
    for (UIView *v in cv.subviews) if (v.tag > 800 && v.tag < 900) [chips addObject:v];
    if (chips.count) {
        CGFloat gap = 8, cw = (w - 24 - gap * (chips.count - 1)) / chips.count;
        for (NSUInteger i = 0; i < chips.count; i++) ((UIView *)chips[i]).frame = CGRectMake(12 + i * (cw + gap), y, cw, 34);
        y += 34 + 10;
    }
    if (self.swatches.count) {
        CGFloat d = 26, n = self.swatches.count;
        CGFloat gap = (w - 24 - d * n) / (n - 1);
        for (NSUInteger i = 0; i < self.swatches.count; i++) {
            UIView *s = self.swatches[i];
            s.frame = CGRectMake(12 + i * (d + gap), y + (chips.count ? 0 : 4), d, d);
            s.layer.cornerRadius = d / 2;
        }
        y += d + (chips.count ? 10 : 18);
    }
    for (UIView *row in cv.subviews) {
        if (row.tag != 960 && row.tag != 961) continue;
        row.frame = CGRectMake(12, y, w - 24, 30);
        [row viewWithTag:1].frame = CGRectMake(2, 0, 36, 30);
        [row viewWithTag:2].frame = CGRectMake(42, 0, w - 24 - 46, 30);
        y += 32;
    }
}

- (void)refreshSwatches {
    for (UIButton *s in self.swatches) {
        BOOL on = s.tag == 950 && [s.backgroundColor isEqual:self.color];
        s.layer.borderWidth = on ? 2.5 : 0;
        s.transform = on ? CGAffineTransformMakeScale(1.15, 1.15) : CGAffineTransformIdentity;
    }
    UIView *custom = nil; for (UIView *s in self.swatches) if (s.tag == 951) custom = s;
    BOOL preset = NO; for (UIView *s in self.swatches) if (s.tag == 950 && [s.backgroundColor isEqual:self.color]) preset = YES;
    if (custom) {
        custom.layer.borderWidth = preset ? 0 : 2.5;
        custom.layer.borderColor = self.color.CGColor;
    }
}

- (void)onTool:(UIButton *)b {
    ZVOpType t = (ZVOpType)(b.tag - 800);
    if (ZVIsMask(t)) self.maskTool = t; else self.shapeTool = t;
    [self buildCard];
}
- (void)onSwatch:(UIButton *)b { self.color = b.backgroundColor; [self refreshSwatches]; }
- (void)onCustomColor {
    UIColorPickerViewController *p = [UIColorPickerViewController new];
    p.selectedColor = self.color;
    p.supportsAlpha = NO;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)vc {
    self.color = vc.selectedColor; [self refreshSwatches];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)vc {
    self.color = vc.selectedColor; [self refreshSwatches];
}
- (void)onSlider:(UISlider *)s {
    NSInteger tag = s.superview.tag;
    if (tag == 961) { self.strength = round(s.value * 20) / 20.0; return; }
    if (self.cat == ZVCatDoodle) self.penW = s.value;
    else if (self.cat == ZVCatShape) self.shapeW = s.value;
    else self.maskW = s.value;
}

- (ZVOp *)newOp {
    if (self.busy) return nil;
    ZVOp *op = [ZVOp new];
    CGFloat k = self.canvas.viewToImage;
    if (self.cat == ZVCatDoodle) { op.type = ZVOpPen; op.width = self.penW * k; op.color = self.color; }
    else if (self.cat == ZVCatShape) { op.type = self.shapeTool; op.width = self.shapeW * k; op.color = self.color; }
    else { op.type = self.maskTool; op.width = self.maskW * k; op.strength = self.strength; }
    return op;
}

#pragma mark 撤销 / 重做 / 动作

- (void)refreshUndo {
    self.undoBtn.enabled = self.canvas.ops.count > 0;
    self.redoBtn.enabled = self.canvas.redo.count > 0;
    self.undoBtn.alpha = self.undoBtn.enabled ? 1 : 0.35;
    self.redoBtn.alpha = self.redoBtn.enabled ? 1 : 0.35;
}
- (void)onUndo { [self.canvas undo]; }
- (void)onRedo { [self.canvas redoOne]; }

- (void)onCancel {
    if (!self.canvas.ops.count) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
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
    ZVipToast(@"处理中…");
    UIImage *base = self.canvas.base;
    NSArray *ops = [self.canvas.ops copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *out = nil;
        @try { out = [ZVCanvas renderBase:base ops:ops]; } @catch (id e) { out = nil; }
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            done(out);
        });
    });
}

- (void)onCopy {
    NSUInteger n = self.canvas.ops.count;
    [self exportThen:^(UIImage *img) {
        if (img) [UIPasteboard generalPasteboard].image = img;
        ZVDiag([NSString stringWithFormat:@"zy editor copy result=%@ size=%.0fx%.0f ops=%lu", img ? @"ok" : @"fail",
                img.size.width * img.scale, img.size.height * img.scale, (unsigned long)n]);
        ZVipToast(img ? @"已复制到剪贴板" : @"复制失败");
    }];
}

- (void)onSave {
    [self exportThen:^(UIImage *img) {
        if (!img) { ZVDiag(@"zy editor save result=fail(render)"); ZVipToast(@"保存失败"); return; }
        [[ZVipSaver shared] saveImage:img tag:@"editor"];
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
                                @"block": ^{ [UIPasteboard generalPasteboard].string = videoURL.absoluteString; ZVipToast(@"链接已复制"); } }];
        }
        [items addObject:@{ @"title": @"分享", @"symbol": @"square.and.arrow.up",
                            @"block": ^{ ZVShare(@[videoURL], ZVipTopVC(), point); } }];
    } else {
        [items addObject:@{ @"title": @"保存到相册", @"symbol": @"square.and.arrow.down",
                            @"block": ^{ [[ZVipSaver shared] saveImage:image tag:@"menu"]; } }];
        [items addObject:@{ @"title": @"复制图片", @"symbol": @"doc.on.doc",
                            @"block": ^{ [UIPasteboard generalPasteboard].image = image; ZVipToast(@"图片已复制"); } }];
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
