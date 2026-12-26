// JHTouch.m — 进程内触摸注入（兼容性强化版）
// 与 KIF / FTFakeTouch 同一思路：构造私有 UITouch + UIEvent（尽量附 IOHID 事件），
// 通过 -[UIApplication sendEvent:] 送进 App 事件链。
//
// 关键改动（v1.1 修复）：
//   1) 必需项收缩到最小集：_touchesEvent / _clearTouches / _addTouch:forDelayedDelivery:
//      / setWindow: / setView: / setPhase: / _setLocationInWindow:resetPrevious:
//      其余（_setHidEvent:、_setIsFirstTouchForView:、setGestureView:、setIsTap:…）全部按“有就用”。
//   2) IOKit 多路径 dlopen，finger 事件三种创建函数任一可用即可运行。
//   3) HID 事件构造失败也继续发纯 UITouch 事件（老式路径），不再整体判死。
//   4) 提供 +diagnostics，失败时把“缺了哪一项”原样告诉用户。

#import "JHTouch.h"

#import <CoreFoundation/CoreFoundation.h>
#import <TargetConditionals.h>
#import <mach/mach_time.h>
#import <dlfcn.h>
#import <objc/runtime.h>

typedef struct __IOHIDEvent *JHIOHIDEventRef;
typedef struct { uint32_t hi; uint32_t lo; } JHAbsTime;

// IOHIDEventCreateDigitizerEvent(alloc, ts, type, index, identity, eventMask, buttonMask,
//                                x, y, z, tipPressure, barrelPressure, range, touch, options)
typedef JHIOHIDEventRef (*JHCreateDigitizerEventFn)(CFAllocatorRef, JHAbsTime, uint32_t, uint32_t,
    uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);

// IOHIDEventCreateDigitizerFingerEvent(alloc, ts, index, identity, eventMask,
//                                      x, y, z, tipPressure, twist, range, touch, options)
typedef JHIOHIDEventRef (*JHCreateFingerEventFn)(CFAllocatorRef, JHAbsTime, uint32_t, uint32_t,
    uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);

// IOHIDEventCreateDigitizerFingerEventWithQuality(... + minorRadius, majorRadius, quality,
//                                                 density, irregularity ...)
typedef JHIOHIDEventRef (*JHCreateFingerQualityFn)(CFAllocatorRef, JHAbsTime, uint32_t, uint32_t,
    uint32_t, double, double, double, double, double, double, double, double, double, double,
    Boolean, Boolean, uint32_t);

typedef void (*JHSetIntValueFn)(JHIOHIDEventRef, uint32_t, int);
typedef void (*JHAppendEventFn)(JHIOHIDEventRef, JHIOHIDEventRef);

static JHCreateDigitizerEventFn   sCreateDigitizerEvent;
static JHCreateFingerEventFn      sCreateFingerEvent;
static JHCreateFingerQualityFn    sCreateFingerQuality;
static JHSetIntValueFn            sSetIntValue;
static JHAppendEventFn            sAppendEvent;

#define JH_DIGITIZER_EVENT_TYPE      11u
#define JH_FIELD_DISPLAY_INTEGRATED  ((JH_DIGITIZER_EVENT_TYPE << 16) + 25u)
#define JH_TRANSDUCER_HAND           3u
#define JH_MASK_RANGE                0x1u
#define JH_MASK_TOUCH                0x2u
#define JH_MASK_POSITION             0x4u

#pragma mark - Private UIKit interfaces（每次使用前都再做 respondsToSelector: 判断）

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

#pragma mark - 能力探测

static NSString *sDiag = nil;
static BOOL sLoaded = NO;

static BOOL JHHas(id obj, NSString *sel) {
    return obj && [obj respondsToSelector:NSSelectorFromString(sel)];
}

// 静态 IOKit 符号检测（不构造对象，避免触发 App 的私有 API 检查逻辑）
static void JHLoadIOKitOnce(void) {
    if (sLoaded) return;
    sLoaded = YES;

    static const char *paths[] = {
        "/System/Library/PrivateFrameworks/IOKit.framework/IOKit",
        "/System/Library/Frameworks/IOKit.framework/IOKit",
        "/usr/lib/libIOKit.dylib",
        "/System/Library/PrivateFrameworks/IOKit.framework/Versions/A/IOKit",
        NULL
    };
    void *handle = NULL;
    NSMutableString *loadedFrom = [NSMutableString string];
    for (int i = 0; paths[i]; i++) {
        void *h = dlopen(paths[i], RTLD_LAZY | RTLD_LOCAL);
        if (!h) continue;
        if (dlsym(h, "IOHIDEventCreateDigitizerEvent") ||
            dlsym(h, "IOHIDEventCreateDigitizerFingerEvent") ||
            dlsym(h, "IOHIDEventCreateDigitizerFingerEventWithQuality")) {
            handle = h;
            [loadedFrom appendFormat:@"%s", paths[i]];
            break;
        }
    }
    if (!handle) {
        sDiag = @"IOKit 动态库未找到（四个候选路径都 dlopen 失败或没有 IOHIDEvent* 符号）";
        return;
    }
    sCreateDigitizerEvent = (JHCreateDigitizerEventFn)dlsym(handle, "IOHIDEventCreateDigitizerEvent");
    sCreateFingerEvent = (JHCreateFingerEventFn)dlsym(handle, "IOHIDEventCreateDigitizerFingerEvent");
    sCreateFingerQuality = (JHCreateFingerQualityFn)dlsym(handle, "IOHIDEventCreateDigitizerFingerEventWithQuality");
    sSetIntValue = (JHSetIntValueFn)dlsym(handle, "IOHIDEventSetIntegerValue");
    sAppendEvent = (JHAppendEventFn)dlsym(handle, "IOHIDEventAppendEvent");

    NSMutableString *missing = [NSMutableString string];
    if (!sCreateDigitizerEvent) [missing appendString:@"IOHIDEventCreateDigitizerEvent "];
    if (!sCreateFingerEvent && !sCreateFingerQuality) [missing appendString:@"IOHIDEventCreateDigitizerFingerEvent(两种都缺) "];
    if (!sSetIntValue) [missing appendString:@"IOHIDEventSetIntegerValue "];
    if (!sAppendEvent) [missing appendString:@"IOHIDEventAppendEvent "];
    if (missing.length) {
        sDiag = [NSString stringWithFormat:@"IOKit 来自 %@，但缺少符号：%@", loadedFrom, missing];
    } else {
        sDiag = [NSString stringWithFormat:@"IOKit 来自 %@，符号齐全", loadedFrom];
    }
}

#if !TARGET_OS_SIMULATOR
static JHIOHIDEventRef JHCreateHID(UITouch *touch) {
    if (!sCreateDigitizerEvent || !sSetIntValue || !sAppendEvent) return NULL;
    if (!sCreateFingerEvent && !sCreateFingerQuality) return NULL;
    if (!touch.window) return NULL;

    uint64_t abTime = mach_absolute_time();
    JHAbsTime ts;
    ts.hi = (uint32_t)(abTime >> 32);
    ts.lo = (uint32_t)abTime;

    JHIOHIDEventRef hand = sCreateDigitizerEvent(kCFAllocatorDefault, ts, JH_TRANSDUCER_HAND,
                                                 0, 0, JH_MASK_TOUCH, 0,
                                                 0, 0, 0, 0, 0, 0, true, 0);
    if (!hand) return NULL;
    sSetIntValue(hand, JH_FIELD_DISPLAY_INTEGRATED, 1);

    const uint32_t mask = (touch.phase == UITouchPhaseMoved) ? JH_MASK_POSITION
                                                             : (JH_MASK_RANGE | JH_MASK_TOUCH);
    const uint32_t touching = (touch.phase == UITouchPhaseEnded ||
                               touch.phase == UITouchPhaseCancelled) ? 0 : 1;
    CGPoint loc = [touch locationInView:touch.window];

    JHIOHIDEventRef finger = NULL;
    if (sCreateFingerQuality) {
        finger = sCreateFingerQuality(kCFAllocatorDefault, ts, 1, 2, mask,
                                      (double)loc.x, (double)loc.y, 0.0,
                                      0.0, 0.0,
                                      5.0, 5.0, 1.0, 1.0, 1.0,
                                      touching, touching, 0);
    }
    if (!finger && sCreateFingerEvent) {
        finger = sCreateFingerEvent(kCFAllocatorDefault, ts, 1, 2, mask,
                                    (double)loc.x, (double)loc.y, 0.0,
                                    0.0, 0.0,
                                    touching, touching, 0);
    }
    if (!finger) {
        CFRelease((CFTypeRef)hand);
        return NULL;
    }
    sSetIntValue(finger, JH_FIELD_DISPLAY_INTEGRATED, 1);
    sAppendEvent(hand, finger);
    CFRelease((CFTypeRef)finger);
    return hand;
}
#endif

#pragma mark - JHTouch

@implementation JHTouch

+ (BOOL)isAvailable {
    JHLoadIOKitOnce();

    UIApplication *app = UIApplication.sharedApplication;
    if (!app) { return NO; }
    if (!JHHas(app, @"_touchesEvent")) {
        return NO;
    }
    UIEvent *probe = nil;
    @try {
        probe = [app _touchesEvent];
    } @catch (__unused NSException *e) {
        probe = nil;
    }
    if (!probe) return NO;
    if (!JHHas(probe, @"_clearTouches")) return NO;
    if (!JHHas(probe, @"_addTouch:forDelayedDelivery:")) return NO;

    UITouch *t = [[UITouch alloc] init];
    if (!t) return NO;
    if (!JHHas(t, @"setWindow:")) return NO;
    if (!JHHas(t, @"setView:")) return NO;
    if (!JHHas(t, @"setPhase:")) return NO;
    if (!JHHas(t, @"_setLocationInWindow:resetPrevious:")) return NO;
    return YES;
}

+ (NSString *)diagnostics {
    JHLoadIOKitOnce();
    NSMutableString *m = [NSMutableString string];

    UIApplication *app = UIApplication.sharedApplication;
    [m appendFormat:@"_touchesEvent=%@\n", JHHas(app, @"_touchesEvent") ? @"有" : @"缺"];
    UIEvent *ev = nil;
    @try { ev = [app _touchesEvent]; } @catch (__unused NSException *e) {}
    [m appendFormat:@"_event _clearTouches=%@  _addTouch=%@  _setHIDEvent=%@\n",
        JHHas(ev, @"_clearTouches") ? @"有" : @"缺",
        JHHas(ev, @"_addTouch:forDelayedDelivery:") ? @"有" : @"缺",
        JHHas(ev, @"_setHIDEvent:") ? @"有" : @"缺"];

    UITouch *t = [[UITouch alloc] init];
    [m appendFormat:@"touch setWindow=%@ setView=%@ setPhase=%@ _setLocation=%@\n",
        JHHas(t, @"setWindow:") ? @"有" : @"缺",
        JHHas(t, @"setView:") ? @"有" : @"缺",
        JHHas(t, @"setPhase:") ? @"有" : @"缺",
        JHHas(t, @"_setLocationInWindow:resetPrevious:") ? @"有" : @"缺"];
    [m appendFormat:@"touch 可选 _setHidEvent=%@ _setIsFirstTouch=%@ setGestureView=%@ setTimestamp=%@ setTapCount=%@\n",
        JHHas(t, @"_setHidEvent:") ? @"有" : @"缺",
        JHHas(t, @"_setIsFirstTouchForView:") ? @"有" : @"缺",
        JHHas(t, @"setGestureView:") ? @"有" : @"缺",
        JHHas(t, @"setTimestamp:") ? @"有" : @"缺",
        JHHas(t, @"setTapCount:") ? @"有" : @"缺"];

    [m appendFormat:@"%@\n", sDiag ?: @"IOKit 未检测"];
    [m appendFormat:@"系统 %@", UIDevice.currentDevice.systemVersion];
    return m;
}

// 发一个 phase 事件。useHID 为 NO 时走纯 UITouch 老路径。
static BOOL JHSendPhase(UITouch *touch, UIEvent *event, BOOL useHID) {
    if (!touch || !event) return NO;
    JHIOHIDEventRef hid = NULL;
#if !TARGET_OS_SIMULATOR
    if (useHID) {
        hid = JHCreateHID(touch);
    }
#else
    (void)useHID;
#endif
    if (hid && JHHas(touch, @"_setHidEvent:")) {
        [touch _setHidEvent:hid];
    }
    if (JHHas(event, @"_clearTouches")) [event _clearTouches];
    if (hid && JHHas(event, @"_setHIDEvent:")) {
        [event _setHIDEvent:hid];
    }
    if (JHHas(event, @"_setTimestamp:")) {
        [event _setTimestamp:NSProcessInfo.processInfo.systemUptime];
    }
    [event _addTouch:touch forDelayedDelivery:NO];
    [UIApplication.sharedApplication sendEvent:event];
    if (hid) CFRelease((CFTypeRef)hid);
    return YES;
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
    if (!window) return NO;
    if (![self isAvailable]) return NO;
    if (duration < 0.01) duration = 0.01;

    UIApplication *app = UIApplication.sharedApplication;
    UIEvent *event = [app _touchesEvent];
    if (!event) return NO;

    UITouch *touch = [[UITouch alloc] init];
    if (!touch) return NO;

    [touch setWindow:window];
    if (JHHas(touch, @"setTapCount:")) [touch setTapCount:1];
    [touch _setLocationInWindow:point resetPrevious:YES];

    UIView *hit = [window hitTest:point withEvent:nil];
    if (!hit || hit == window) hit = window.rootViewController.view ?: window;
    [touch setView:hit];
    if (JHHas(touch, @"setGestureView:")) [touch setGestureView:hit];
    if (JHHas(touch, @"setIsTap:")) [touch setIsTap:NO];  // 长按不是 tap
    if (JHHas(touch, @"_setIsFirstTouchForView:")) [touch _setIsFirstTouchForView:YES];
    if (JHHas(touch, @"setTimestamp:")) [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
    [touch setPhase:UITouchPhaseBegan];

    // 首选带 HID 的路径；HID 造不出来就退回纯 UITouch。
    BOOL ok = JHSendPhase(touch, event, YES);
    if (!ok) return NO;

    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:duration];
    NSTimeInterval guard = duration + 3.0;
    NSDate *hardStop = [NSDate dateWithTimeIntervalSinceNow:guard];
    for (;;) {
        NSTimeInterval remain = [deadline timeIntervalSinceNow];
        if (remain <= 0) break;
        if ([hardStop timeIntervalSinceNow] <= 0) break;
        NSTimeInterval slice = remain > 0.012 ? 0.012 : remain;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, slice, false);
        if (JHHas(touch, @"setTimestamp:")) [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
        [touch setPhase:UITouchPhaseStationary];
        JHSendPhase(touch, event, YES);
    }

    if (JHHas(touch, @"setTimestamp:")) [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
    [touch setPhase:UITouchPhaseEnded];
    JHSendPhase(touch, event, YES);
    return YES;
#endif
}

@end
