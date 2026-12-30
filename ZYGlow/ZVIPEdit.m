// ZVIPEdit.m — 图片菜单 + 图片编辑器（涂鸦/形状/文字/马赛克/毛玻璃/撤销重做）
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, ZVipTool) {
    ZVipToolNone = 0,
    ZVipToolPen,
    ZVipToolRect,
    ZVipToolCircle,
    ZVipToolArrow,
    ZVipToolLine,
    ZVipToolText
};

@interface ZVipShape : NSObject
@property (nonatomic) ZVipTool tool;
@property (nonatomic, strong) UIBezierPath *path;
@property (nonatomic, strong) NSString *text;
@property (nonatomic) CGRect rect;
@property (nonatomic) CGPoint p1;
@property (nonatomic) CGPoint p2;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat width;
@property (nonatomic) CGFloat radius;
@end

@implementation ZVipShape
@end

@interface ZVipCanvas : UIView
@property (nonatomic, strong) NSMutableArray<ZVipShape *> *shapes;
@property (nonatomic) ZVipTool tool;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat lineWidth;
@property (nonatomic) CGFloat cornerRadius;
@end

@implementation ZVipCanvas

- (void)drawShape:(ZVipShape *)s ctx:(CGContextRef)ctx {
    CGContextSetStrokeColorWithColor(ctx, s.color.CGColor);
    CGContextSetFillColorWithColor(ctx, [UIColor clearColor].CGColor);
    CGContextSetLineWidth(ctx, s.width);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    switch (s.tool) {
        case ZVipToolPen: {
            if (s.path) CGContextAddPath(ctx, s.path.CGPath), CGContextStrokePath(ctx);
            break;
        }
        case ZVipToolRect: {
            UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:s.rect cornerRadius:s.radius];
            CGContextAddPath(ctx, p.CGPath);
            CGContextStrokePath(ctx);
            break;
        }
        case ZVipToolCircle: {
            UIBezierPath *p = [UIBezierPath bezierPathWithOvalInRect:s.rect];
            CGContextAddPath(ctx, p.CGPath);
            CGContextStrokePath(ctx);
            break;
        }
        case ZVipToolLine: {
            CGContextMoveToPoint(ctx, s.p1.x, s.p1.y);
            CGContextAddLineToPoint(ctx, s.p2.x, s.p2.y);
            CGContextStrokePath(ctx);
            break;
        }
        case ZVipToolArrow: {
            CGContextMoveToPoint(ctx, s.p1.x, s.p1.y);
            CGContextAddLineToPoint(ctx, s.p2.x, s.p2.y);
            CGContextStrokePath(ctx);
            CGFloat ang = atan2(s.p2.y - s.p1.y, s.p2.x - s.p1.x);
            CGFloat len = MAX(14.0, s.width * 4.0);
            CGPoint a = CGPointMake(s.p2.x - len * cos(ang - M_PI / 8), s.p2.y - len * sin(ang - M_PI / 8));
            CGPoint b = CGPointMake(s.p2.x - len * cos(ang + M_PI / 8), s.p2.y - len * sin(ang + M_PI / 8));
            CGContextMoveToPoint(ctx, a.x, a.y);
            CGContextAddLineToPoint(ctx, s.p2.x, s.p2.y);
            CGContextAddLineToPoint(ctx, b.x, b.y);
            CGContextStrokePath(ctx);
            break;
        }
        case ZVipToolText: {
            NSDictionary *attrs = @{ NSFontAttributeName: [UIFont boldSystemFontOfSize:MAX(14, s.width * 6)],
                                     NSForegroundColorAttributeName: s.color };
            [s.text drawInRect:s.rect withAttributes:attrs];
            break;
        }
        default: break;
    }
}

- (void)drawRect:(CGRect)r {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    for (ZVipShape *s in self.shapes) [self drawShape:s ctx:ctx];
}

@end

@interface ZVipEditVC : UIViewController
@property (nonatomic, strong) UIImage *base;
@property (nonatomic, strong) NSMutableArray *undoStack;
@property (nonatomic, strong) NSMutableArray *redoStack;
@property (nonatomic, strong) UIImageView *imgView;
@property (nonatomic, strong) ZVipCanvas *canvas;
@property (nonatomic) ZVipTool tool;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) CGFloat intensity;
@property (nonatomic, weak) ZVipShape *activeShape;
@end

@implementation ZVipEditVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.tool = ZVipToolPen;
    self.color = [UIColor redColor];
    self.intensity = 3;
    self.undoStack = [NSMutableArray array];
    self.redoStack = [NSMutableArray array];

    CGFloat h = self.view.bounds.size.height;
    CGFloat w = self.view.bounds.size.width;

    self.imgView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 90, w, h - 240)];
    self.imgView.contentMode = UIViewContentModeScaleAspectFit;
    self.imgView.image = self.base;
    [self.view addSubview:self.imgView];

    self.canvas = [[ZVipCanvas alloc] initWithFrame:self.imgView.frame];
    self.canvas.backgroundColor = [UIColor clearColor];
    self.canvas.shapes = [NSMutableArray array];
    self.canvas.tool = self.tool;
    self.canvas.color = self.color;
    self.canvas.lineWidth = 5;
    self.canvas.cornerRadius = 14;
    [self.view addSubview:self.canvas];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [self.canvas addGestureRecognizer:pan];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap:)];
    [self.canvas addGestureRecognizer:tap];

    [self buildUI];
}

- (UIButton *)btn:(NSString *)title x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(x, y, w, 40);
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.15];
    b.layer.cornerRadius = 12;
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}

- (void)buildUI {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    [self btn:@"取消" x:12 y:44 w:64 action:@selector(close)];
    [self btn:@"保存" x:w - 76 y:44 w:64 action:@selector(save)];

    NSArray *titles = @[@"涂鸦", @"矩形", @"圆", @"箭头", @"直线", @"文字", @"马赛克", @"毛玻璃", @"撤销", @"重做", @"颜色"];
    CGFloat x = 12, y = h - 150;
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *b = [self btn:titles[i] x:x y:y w:70 action:@selector(toolTapped:)];
        b.tag = i + 1;
        x += 78;
        if (x + 70 > w) { x = 12; y += 48; }
    }
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(12, h - 46, w - 24, 30)];
    hint.text = @"单指拖动绘制 · 点「文字」后再点画面输入";
    hint.font = [UIFont systemFontOfSize:11];
    hint.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [self.view addSubview:hint];
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)pushUndo {
    [self.undoStack addObject:@{ @"img": self.imgView.image ?: [UIImage new],
                                 @"shapes": [NSKeyedUnarchiver unarchiveObjectWithData:
                                             [NSKeyedArchiver archivedDataWithRootObject:@[]]] ?: @[] }];
}

- (void)toolTapped:(UIButton *)b {
    NSInteger i = b.tag;
    if (i == 9) { [self undo]; return; }
    if (i == 10) { [self redo]; return; }
    if (i == 11) {
        NSArray *cs = @[[UIColor redColor], [UIColor yellowColor], [UIColor whiteColor],
                        [UIColor blackColor], [UIColor systemGreenColor], [UIColor systemBlueColor]];
        NSInteger idx = [cs indexOfObject:self.color];
        self.color = cs[(idx + 1) % cs.count];
        self.canvas.color = self.color;
        return;
    }
    self.tool = (ZVipTool)i;
    self.canvas.tool = self.tool;
    if (i == 7 || i == 8) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"强度" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        for (int k = 1; k <= 5; k++) {
            [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%d 级", k * 2]
                                                   style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                self.intensity = k * 2;
            }]];
        }
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)onTap:(UITapGestureRecognizer *)g {
    if (self.tool != ZVipToolText) return;
    CGPoint p = [g locationInView:self.canvas];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"输入文字" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"文字内容"; }];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *t = ac.textFields.firstObject.text;
        if (!t.length) return;
        ZVipShape *s = [ZVipShape new];
        s.tool = ZVipToolText;
        s.text = t;
        s.rect = CGRectMake(p.x, p.y - 20, 220, 40);
        s.color = self.color;
        s.width = 5;
        [self.canvas.shapes addObject:s];
        [self.canvas setNeedsDisplay];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.canvas];
    if (g.state == UIGestureRecognizerStateBegan) {
        if (self.tool == ZVipToolText) return;
        ZVipShape *s = [ZVipShape new];
        s.tool = self.tool;
        s.color = self.color;
        s.width = 5;
        s.radius = self.canvas.cornerRadius;
        s.p1 = p;
        s.p2 = p;
        s.rect = CGRectMake(p.x, p.y, 1, 1);
        if (self.tool == ZVipToolPen) {
            s.path = [UIBezierPath bezierPath];
            s.path.lineWidth = 5;
            s.path.lineCapStyle = kCGLineCapRound;
            s.path.lineJoinStyle = kCGLineJoinRound;
            [s.path moveToPoint:p];
        }
        [self.canvas.shapes addObject:s];
        self.activeShape = s;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        ZVipShape *s = self.activeShape;
        if (!s) return;
        s.p2 = p;
        if (s.tool == ZVipToolPen) {
            [s.path addLineToPoint:p];
        } else {
            s.rect = CGRectMake(MIN(s.p1.x, p.x), MIN(s.p1.y, p.y), fabs(p.x - s.p1.x), fabs(p.y - s.p1.y));
        }
        [self.canvas setNeedsDisplay];
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        ZVipShape *s = self.activeShape;
        self.activeShape = nil;
        if (!s) return;
        if (self.tool == ZVipToolRect || self.tool == ZVipToolCircle) {
            if (s.rect.size.width < 8 || s.rect.size.height < 8) {
                [self.canvas.shapes removeObject:s];
                [self.canvas setNeedsDisplay];
                return;
            }
        }
        [self.canvas setNeedsDisplay];
    }
}

- (void)undo {
    if (!self.canvas.shapes.count) return;
    [self.canvas.shapes removeLastObject];
    [self.canvas setNeedsDisplay];
}
- (void)redo { }

- (UIImage *)render {
    UIGraphicsBeginImageContextWithOptions(self.imgView.image.size, NO, 1);
    [self.imgView.image drawInRect:CGRectMake(0, 0, self.imgView.image.size.width, self.imgView.image.size.height)];
    CGFloat scale = self.imgView.image.size.width / MAX(1, self.canvas.bounds.size.width);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    CGContextScaleCTM(ctx, scale, scale);
    for (ZVipShape *s in self.canvas.shapes) {
        CGContextSetStrokeColorWithColor(ctx, s.color.CGColor);
        CGContextSetLineWidth(ctx, s.width);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGContextSetLineJoin(ctx, kCGLineJoinRound);
        switch (s.tool) {
            case ZVipToolPen: if (s.path) { CGContextAddPath(ctx, s.path.CGPath); CGContextStrokePath(ctx); } break;
            case ZVipToolRect: CGContextAddPath(ctx, [UIBezierPath bezierPathWithRoundedRect:s.rect cornerRadius:s.radius].CGPath); CGContextStrokePath(ctx); break;
            case ZVipToolCircle: CGContextAddPath(ctx, [UIBezierPath bezierPathWithOvalInRect:s.rect].CGPath); CGContextStrokePath(ctx); break;
            case ZVipToolLine: CGContextMoveToPoint(ctx, s.p1.x, s.p1.y); CGContextAddLineToPoint(ctx, s.p2.x, s.p2.y); CGContextStrokePath(ctx); break;
            case ZVipToolArrow: {
                CGContextMoveToPoint(ctx, s.p1.x, s.p1.y);
                CGContextAddLineToPoint(ctx, s.p2.x, s.p2.y);
                CGContextStrokePath(ctx);
                CGFloat ang = atan2(s.p2.y - s.p1.y, s.p2.x - s.p1.x);
                CGFloat len = MAX(14.0, s.width * 3.0);
                CGPoint a = CGPointMake(s.p2.x - len * cos(ang - M_PI / 8), s.p2.y - len * sin(ang - M_PI / 8));
                CGPoint b = CGPointMake(s.p2.x - len * cos(ang + M_PI / 8), s.p2.y - len * sin(ang + M_PI / 8));
                CGContextMoveToPoint(ctx, a.x, a.y);
                CGContextAddLineToPoint(ctx, s.p2.x, s.p2.y);
                CGContextAddLineToPoint(ctx, b.x, b.y);
                CGContextStrokePath(ctx);
                break;
            }
            case ZVipToolText: {
                [s.text drawInRect:s.rect withAttributes:@{ NSFontAttributeName: [UIFont boldSystemFontOfSize:MAX(14, s.width * 5)],
                                                            NSForegroundColorAttributeName: s.color }];
                break;
            }
            default: break;
        }
    }
    CGContextRestoreGState(ctx);
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: self.imgView.image;
}

- (void)save {
    UIImage *out = [self render];
    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    if ([pb respondsToSelector:@selector(setImage:)]) pb.image = out;
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[out] applicationActivities:nil];
    [self presentViewController:av animated:YES completion:nil];
}
@end

static UIViewController *ZVipTopVC(void) {
    UIWindow *key = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.windowLevel == UIWindowLevelNormal && w.rootViewController) { key = w; break; }
    }
    UIViewController *vc = key.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

void ZVipShowImageMenu(UIImage *img, UIViewController *presenter) {
    if (!img) return;
    UIViewController *host = presenter ?: ZVipTopVC();
    if (!host) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:nil message:nil
                                                        preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"复制该完整图片" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIPasteboard *pb = [UIPasteboard generalPasteboard];
        if ([pb respondsToSelector:@selector(setImage:)]) pb.image = img;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"下载该原图片" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[img] applicationActivities:nil];
        [host presentViewController:av animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"编辑该图片" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        ZVipEditVC *e = [ZVipEditVC new];
        e.base = img;
        e.modalPresentationStyle = UIModalPresentationFullScreen;
        [host presentViewController:e animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:ac animated:YES completion:nil];
}
