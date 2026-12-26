// JHTouch.m — 进程内触摸注入
// 思路与 KIF / FTFakeTouch 相同：构造私有 UITouch + UIEvent（附带 IOHID 事件），
// 通过 -[UIApplication sendEvent:] 直接送进当前 App 的事件链。
// IOKit 的 IOHIDEvent* 函数用 dlopen/dlsym 取，不需要链接私有 framework。

#import "JHTouch.h"

#import <CoreFoundation/CoreFoundation.h>
#import <TargetConditionals.h>
#import <mach/mach_time.h>
#import <dlfcn.h>
#import <objc/runtime.h>

typedef struct __IOHIDEvent *JHIOHIDEventRef;

// 与 mach 的 AbsoluteTime 二进制布局一致（两个 32 位字段），避免依赖 IOKit 头文件。
typedef struct { uint32_t hi; uint32_t lo; } JHAbsoluteTime;

typedef JHIOHIDEventRef (*JHCreateDigitizerEventFn)(CFAllocatorRef, JHAbsoluteTime, uint32_t, uint32_t,
    uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
typedef JHIOHIDEventRef (*JHCreateFingerEventFn)(CFAllocatorRef, JHAbsoluteTime, uint32_t, uint32_t,
    uint32_t, double, double, double, double, double, double, double, double, double, double,
    Boolean, Boolean, uint32_t);
typedef void (*JHSetIntValueFn)(JHIOHIDEventRef, uint32_t, int);
typedef void (*JHAppendEventFn)(JHIOHIDEventRef, JHIOHIDEventRef);

static JHCreateDigitizerEventFn sCreateDigitizerEvent;
static JHCreateFingerEventFn sCreateFingerEvent;
static JHSetIntValueFn sSetIntValue;
static JHAppendEventFn sAppendEvent;

#define JH_DIGITIZER_EVENT_TYPE      11u
#define JH_FIELD_DISPLAY_INTEGRATED  ((JH_DIGITIZER_EVENT_TYPE << 16) + 25u)
#define JH_TRANSDUCER_HAND           3u
#define JH_MASK_RANGE                0x1u
#define JH_MASK_TOUCH                0x2u
#define JH_MASK_POSITION             0x4u

#pragma mark - Private UIKit interfaces (runtime-checked before use)

@interface UITouch (JHPrivate)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setGestureView:(UIView *)view;
- (void)setTapCount:(NSUInteger)tapCount;
- (void)setIsTap:(BOOL)isTap;
- (void)setTimestamp:(NSTimeInterval)timestamp;
- (void)setPhase:(UITouchPhase)touchPhase;
- (void)_setLocationInWindow:(CGPoint)location resetPrevious:(BOOL)resetPrevious;
- (void)_setIsFirstTouchForView:(BOOL)firstTouchForView;
- (void)_setHidEvent:(JHIOHIDEventRef)event;
@end

@interface UIEvent (JHPrivate)
- (void)_clearTouches;
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_setHIDEvent:(JHIOHIDEventRef)event;
- (void)_setTimestamp:(NSTimeInterval)timestamp;
@end

@interface UIApplication (JHPrivate)
- (UIEvent *)_touchesEvent;
@end

#pragma mark - IOKit symbols

static BOOL JHLoadIOKit(void) {
    static dispatch_once_t onceToken;
    static BOOL ok = NO;
    dispatch_once(&onceToken, ^{
        void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY | RTLD_LOCAL);
        if (!h) h = dlopen("/System/Library/PrivateFrameworks/IOKit.framework/IOKit", RTLD_LAZY | RTLD_LOCAL);
        if (!h) return;
        sCreateDigitizerEvent = (JHCreateDigitizerEventFn)dlsym(h, "IOHIDEventCreateDigitizerEvent");
        sCreateFingerEvent = (JHCreateFingerEventFn)dlsym(h, "IOHIDEventCreateDigitizerFingerEventWithQuality");
        sSetIntValue = (JHSetIntValueFn)dlsym(h, "IOHIDEventSetIntegerValue");
        sAppendEvent = (JHAppendEventFn)dlsym(h, "IOHIDEventAppendEvent");
        ok = (sCreateDigitizerEvent && sCreateFingerEvent && sSetIntValue && sAppendEvent);
    });
    return ok;
}

static JHIOHIDEventRef JHCreateHIDEventWithTouch(UITouch *touch) {
    if (!JHLoadIOKit() || !touch.window) return NULL;
    uint64_t abTime = mach_absolute_time();
    JHAbsoluteTime ts;
    ts.hi = (uint32_t)(abTime >> 32);
    ts.lo = (uint32_t)abTime;

    JHIOHIDEventRef hand = sCreateDigitizerEvent(kCFAllocatorDefault, ts, JH_TRANSDUCER_HAND,
                                                 0, 0, JH_MASK_TOUCH, 0,
                                                 0, 0, 0, 0, 0, 0, true, 0);
    if (!hand) return NULL;
    sSetIntValue(hand, JH_FIELD_DISPLAY_INTEGRATED, 1);

    uint32_t mask = (touch.phase == UITouchPhaseMoved)
        ? JH_MASK_POSITION
        : (JH_MASK_RANGE | JH_MASK_TOUCH);
    uint32_t touching = (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled) ? 0 : 1;
    CGPoint loc = [touch locationInView:touch.window];
    JHIOHIDEventRef finger = sCreateFingerEvent(kCFAllocatorDefault, ts, 1, 2, mask,
                                                (double)loc.x, (double)loc.y, 0.0,
                                                0.0, 0.0, 5.0, 5.0, 1.0, 1.0, 1.0,
                                                touching, touching, 0);
    if (!finger) { CFRelease((CFTypeRef)hand); return NULL; }
    sSetIntValue(finger, JH_FIELD_DISPLAY_INTEGRATED, 1);
    sAppendEvent(hand, finger);
    CFRelease((CFTypeRef)finger);
    return hand;
}

static BOOL JHSendTouchPhase(UITouch *touch, UIEvent *event) {
    JHIOHIDEventRef hid = JHCreateHIDEventWithTouch(touch);
    if (!hid) return NO;
    if ([touch respondsToSelector:NSSelectorFromString(@"_setHidEvent:")]) {
        [touch _setHidEvent:hid];
    }
    [event _clearTouches];
    [event _setHIDEvent:hid];
    [event _addTouch:touch forDelayedDelivery:NO];
    [UIApplication.sharedApplication sendEvent:event];
    CFRelease((CFTypeRef)hid);
    return YES;
}

#pragma mark - JHTouch

@implementation JHTouch

+ (BOOL)isAvailable {
    static int cached = -1;
    if (cached >= 0) return cached == 1;
    BOOL ok = NO;
    @try {
        if (JHLoadIOKit() && UIApplication.sharedApplication) {
            UITouch *t = [[UITouch alloc] init];
            UIEvent *e = [[UIEvent alloc] init];
            ok = [UIApplication.sharedApplication respondsToSelector:NSSelectorFromString(@"_touchesEvent")]
              && [t respondsToSelector:NSSelectorFromString(@"setWindow:")]
              && [t respondsToSelector:NSSelectorFromString(@"setView:")]
              && [t respondsToSelector:NSSelectorFromString(@"setTapCount:")]
              && [t respondsToSelector:NSSelectorFromString(@"setPhase:")]
              && [t respondsToSelector:NSSelectorFromString(@"setTimestamp:")]
              && [t respondsToSelector:NSSelectorFromString(@"_setLocationInWindow:resetPrevious:")]
              && [t respondsToSelector:NSSelectorFromString(@"_setIsFirstTouchForView:")]
              && [t respondsToSelector:NSSelectorFromString(@"_setHidEvent:")]
              && [e respondsToSelector:NSSelectorFromString(@"_clearTouches")]
              && [e respondsToSelector:NSSelectorFromString(@"_addTouch:forDelayedDelivery:")]
              && [e respondsToSelector:NSSelectorFromString(@"_setHIDEvent:")];
        }
    } @catch (__unused NSException *exception) {
        ok = NO;
    }
    cached = ok ? 1 : 0;
    return ok;
}

+ (BOOL)longPressAtPoint:(CGPoint)point inWindow:(UIWindow *)window duration:(NSTimeInterval)duration {
    if (!NSThread.isMainThread) {
        __block BOOL ret = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            ret = [self longPressAtPoint:point inWindow:window duration:duration];
        });
        return ret;
    }
#if TARGET_OS_SIMULATOR
    (void)point; (void)window; (void)duration;
    return NO;
#else
    if (!window || ![self isAvailable]) return NO;
    if (duration < 0.01) duration = 0.01;

    UIApplication *app = UIApplication.sharedApplication;
    UIEvent *event = [app _touchesEvent];
    if (!event) return NO;

    UITouch *touch = [[UITouch alloc] init];
    if (!touch) return NO;
    [touch setWindow:window];
    [touch setTapCount:1];
    [touch _setLocationInWindow:point resetPrevious:YES];
    UIView *hit = [window hitTest:point withEvent:nil];
    if (!hit) hit = window;
    [touch setView:hit];
    if ([touch respondsToSelector:NSSelectorFromString(@"setGestureView:")]) {
        [touch setGestureView:hit];
    }
    if ([touch respondsToSelector:NSSelectorFromString(@"setIsTap:")]) {
        [touch setIsTap:YES];
    }
    [touch setPhase:UITouchPhaseBegan];
    if ([touch respondsToSelector:NSSelectorFromString(@"_setIsFirstTouchForView:")]) {
        [touch _setIsFirstTouchForView:YES];
    }
    [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
    if (!JHSendTouchPhase(touch, event)) return NO;

    // 按住期间持续发送 Stationary 事件并泵主循环，让游戏继续渲染、计时。
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:duration];
    for (;;) {
        NSTimeInterval remain = [deadline timeIntervalSinceNow];
        if (remain <= 0) break;
        NSTimeInterval slice = remain > 0.012 ? 0.012 : remain;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, slice, false);
        [touch setPhase:UITouchPhaseStationary];
        [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
        JHSendTouchPhase(touch, event);
    }

    [touch setPhase:UITouchPhaseEnded];
    [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
    JHSendTouchPhase(touch, event);
    return YES;
#endif
}

@end
