// JHTouch.h — 进程内触摸注入（不依赖越狱触碰库）
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface JHTouch : NSObject

/// 当前系统上必需的私有 UITouch/UIEvent 接口是否齐全（可选接口缺失不影响）。
+ (BOOL)isAvailable;

/// 能力探测明细，失败时直接展示给用户，便于定位是哪个符号缺失。
+ (NSString *)diagnostics;

/// 长按注入。actual 非空时回填真实按压秒数（用于补偿计时误差）。
+ (BOOL)longPressAtPoint:(CGPoint)point
                inWindow:(UIWindow *)window
                duration:(NSTimeInterval)duration
          actualDuration:(nullable NSTimeInterval *)actual;

/// 只要结果、不关心实测时长的便捷入口。
+ (BOOL)longPressAtPoint:(CGPoint)point inWindow:(UIWindow *)window duration:(NSTimeInterval)duration;

@end

NS_ASSUME_NONNULL_END
