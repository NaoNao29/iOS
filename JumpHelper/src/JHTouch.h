// JHTouch.h — 进程内触摸注入（不依赖越狱触碰库）
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface JHTouch : NSObject

/// 当前系统上私有 UITouch/UIEvent 接口是否齐全。
+ (BOOL)isAvailable;

/// 在主线程对 window 的 point 发起一次“按下—保持 duration 秒—抬起”的长按。
/// 内部用 CFRunLoop 泵主循环，保持游戏继续渲染。非主线程调用会自动切到主线程。
+ (BOOL)longPressAtPoint:(CGPoint)point inWindow:(UIWindow *)window duration:(NSTimeInterval)duration;

@end

NS_ASSUME_NONNULL_END
