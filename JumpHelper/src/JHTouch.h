// JHTouch.h — 进程内触摸注入（v1.1.0 接口）
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface JHTouch : NSObject

/// 必需私有 UITouch/UIEvent 接口是否齐全。
+ (BOOL)isAvailable;

/// 能力探测明细。
+ (NSString *)diagnostics;

/// 在主线程对 window 的 point 发起一次按下—保持 duration 秒—抬起的长按。
+ (BOOL)longPressAtPoint:(CGPoint)point inWindow:(UIWindow *)window duration:(NSTimeInterval)duration;

@end

NS_ASSUME_NONNULL_END
