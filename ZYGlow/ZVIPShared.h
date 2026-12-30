// ZVIPShared.h — v23：Tweak.x 与 ZVIPEdit.m 共用的声明
#pragma once
#import <UIKit/UIKit.h>

// 诊断日志回调（Tweak.x 里指向 zvip_dlog；为空时只 NSLog）
extern void (*gZVipDiagFn)(NSString *line);
// 编辑器 / 菜单 正在显示时为 YES（双指手势不再触发）
extern BOOL gZVipOverlayActive;

// 液态玻璃视图：运行时有 UIGlassEffect 用它，否则 UIBlurEffect systemUltraThinMaterial
UIVisualEffectView *ZVipMakeGlass(CGFloat cornerRadius, BOOL dark);
// 当前最顶层 VC（主窗口）
UIViewController *ZVipTopVC(void);
// 轻提示
void ZVipToast(NSString *text);

// 双指长按的液态玻璃菜单：image 与 videoURL 至少一个非空；point 为窗口坐标
void ZVipShowMediaMenu(UIImage *image, NSURL *videoURL, CGPoint point);
// 打开图片编辑器
void ZVipOpenEditor(UIImage *image);
