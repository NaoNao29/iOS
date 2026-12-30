// ZVIPShared.h — v26：Tweak.x 与 ZVIPEdit.m 共用的声明
#pragma once
#import <UIKit/UIKit.h>

// 诊断日志回调（Tweak.x 里指向 zvip_dlog；为空时只 NSLog）
extern void (*gZVipDiagFn)(NSString *line);
// 编辑器 / 菜单 正在显示时为 YES（双指手势不再触发）
extern BOOL gZVipOverlayActive;

// 液态玻璃视图：运行时有 UIGlassEffect 用它（不裁剪，走 cornerConfiguration），否则 UIBlurEffect + 圆角裁剪
// cornerRadius < 0 表示胶囊（随高度变化）
UIVisualEffectView *ZVipMakeGlass(CGFloat cornerRadius, BOOL dark);
// 改圆角（frame 变化后胶囊不需要再调；固定半径改值时调用）
void ZVipGlassSetCorner(UIVisualEffectView *v, CGFloat cornerRadius);
// 宿主 Info.plist 的 UIDesignRequiresCompatibility（-1 未设置 / 0 / 1）
NSInteger ZVipHostCompatFlag(void);
// 当前最顶层 VC（主窗口）
UIViewController *ZVipTopVC(void);
// v26 开关（ZVIPEdit.m 定义，Tweak.x 读写偏好）：编辑器双指缩放 / 复制保存触感反馈，默认都关
extern BOOL gZVipEditZoom;
extern BOOL gZVipHaptics;
// 触感：成功 / 失败（UINotificationFeedbackGenerator；开关关时什么都不做）
void ZVipHaptic(BOOL ok);
// 复制 / 保存结果：触感 + 顶部玻璃胶囊（成功 ✓ / 失败 ✕）
void ZVipToastResult(BOOL ok, NSString *text);
// 轻提示（玻璃胶囊，从顶部滑入，1.5s 后收起；symbol 可为 nil）
void ZVipToast(NSString *text);
void ZVipToastIcon(NSString *text, NSString *symbol);

// 双指长按的液态玻璃菜单：image 与 videoURL 至少一个非空；point 为窗口坐标
void ZVipShowMediaMenu(UIImage *image, NSURL *videoURL, CGPoint point);
// 打开图片编辑器
void ZVipOpenEditor(UIImage *image);
