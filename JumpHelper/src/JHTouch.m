// JHTouch.m — 进程内触摸注入（兼容性 + 精确计时版）
//
// 与 KIF / FTFakeTouch 同一思路：构造私有 UITouch + UIEvent（尽量附 IOHID 事件），
// 通过 -[UIApplication sendEvent:] 送进 App 事件链。
//
// 计时精度是跳一跳准不准的关键：按压时长只要抖 20ms，落点就差一个方块。
// 所以这里用 mach_absolute_time 做绝对截止点，最后 20ms 用 2ms 细粒度切片，
// 并把“真实按下的秒数”回传给上层，让上层做补偿。

#import "JHTouch.h"

#import <CoreFoundation/CoreFoundation.h>
#import <TargetConditionals.h>
#import <mach/mach_time.h>
#import <dlfcn.h>
#import <objc/runtime.h>

typedef struct __IOHIDEvent *JHIOHIDEventRef;
typedef struct { uint32_t hi; uint32_t lo; } JHAbsTime;

typedef JHIOHIDEventRef (*JHCreateDigitizerEventFn)(CFAllocatorRef, JHAbsTime, uint32_t, uint32_t,
    uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
typedef JHIOHIDEventRef (*JHCreateFingerEventFn)(CFAllocatorRef, JHAbsTime, uint32_t, uint32_t,
    uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
typedef JHIOHIDEventRef (*JHCreateFingerQualityFn)(CFAllocatorRef, JHAbsTime, uint32_t, uint32_t,
    uint32_t, double, double, double, double, double, double, double, double, double, double,
    Boolean, Boolean, uint32_t);
typedef void (*JHSetIntValueFn)(JHIOHIDEventRef, uint32_t, int);
typedef void (*JHAppendEventFn)(JHIOHIDEventRef, JHIOHIDEventRef);

static JHCreateDigitizerEventFn sCreateDigitizerEvent;
static JHCreateFingerEventFn    sCreateFingerEvent;
static JHCreateFingerQualityFn  sCreateFingerQuality;
static JHSetIntValueFn          sSetIntValue;
static JHAppendEventFn          sAppendEvent;

#define JH_DIGITIZER_EVENT_TYPE      11u
#define JH_FIELD_DISPLAY_INTEGRATED  ((JH_DIGITIZER_EVENT_TYPE << 16) + 25u)
#define JH_TRANSDUCER_HAND           3u
#define JH_MASK_RANGE                0x1u
#define JH_MASK_TOUCH                0x2u
#define JH_MASK_POSITION             0x4u

#pragma mark - Private UIKit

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
    NSMutableString *from = [NSMutableString string];
    for (int i = 0; paths[i]; i++) {
        void *h = dlopen(paths[i], RTLD_LAZY | RTLD_LOCAL);
        if (!h) continue;
        if (dlsym(h, "IOHIDEventCreateDigitizerEvent") ||
            dlsym(h, "IOHIDEventCreateDigitizerFingerEvent") ||
            dlsym(h, "IOHIDEventCreateDigitizerFingerEventWithQuality")) {
            handle = h;
            [from appendFormat:@"%s", paths[i]];
            break;
        }
    }
    if (!handle) {
        sDiag = @"IOKit 未找到（4 个候选路径都 dlopen 失败或无 IOHIDEvent* 符号）";
        return;
    }
    sCreateDigitizerEvent = (JHCreateDigitizerEventFn)dlsym(handle, "IOHIDEventCreateDigitizerEvent");
    sCreateFingerEvent = (JHCreateFingerEventFn)dlsym(handle, "IOHIDEventCreateDigitizerFingerEvent");
    sCreateFingerQuality = (JHCreateFingerQualityFn)dlsym(handle, "IOHIDEventCreateDigitizerFingerEventWithQuality");
    sSetIntValue = (JHSetIntValueFn)dlsym(handle, "IOHIDEventSetIntegerValue");
    sAppendEvent = (JHAppendEventFn)dlsym(handle, "IOHIDEventAppendEvent");

    NSMutableString *missing = [NSMutableString string];
    if (!sCreateDigitizerEvent) [missing appendString:@"DigitizerEvent "];
    if (!sCreateFingerEvent && !sCreateFingerQuality) [missing appendString:@"FingerEvent(两种都缺) "];
    if (!sSetIntValue) [missing appendString:@"SetIntegerValue "];
    if (!sAppendEvent) [missing appendString:@"AppendEvent "];
    sDiag = missing.length
        ? [NSString stringWithFormat:@"IOKit(%@) 缺符号：%@", from, missing]
        : [NSString stringWithFormat:@"IOKit(%@) 符号齐全", from];
}

static double JHTimebase(void) {
    static double tb = 0;
    if (tb <= 0) {
        mach_timebase_info_data_t info;
        mach_timebase_info(&info);
        tb = (double)info.numer / (double)info.denom / 1e9; // ticks -> 秒
    }
    return tb;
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
                                      0.0, 0.0, 5.0, 5.0, 1.0, 1.0, 1.0,
                                      touching, touching, 0);
    }
    if (!finger && sCreateFingerEvent) {
        finger = sCreateFingerEvent(kCFAllocatorDefault, ts, 1, 2, mask,
                                    (double)loc.x, (double)loc.y, 0.0,
                                    0.0, 0.0, touching, touching, 0);
    }
    if (!finger) { CFRelease((CFTypeRef)hand); return NULL; }
    sSetIntValue(finger, JH_FIELD_DISPLAY_INTEGRATED, 1);
    sAppendEvent(hand, finger);
    CFRelease((CFTypeRef)finger);
    return hand;
}
#endif

#pragma mark - JHTouch

static BOOL JHSendPhase(UITouch *touch, UIEvent *event) {
    if (!touch || !event) return NO;
    JHIOHIDEventRef hid = NULL;
#if !TARGET_OS_SIMULATOR
    hid = JHCreateHID(touch);
#endif
    if (hid && JHHas(touch, @"_setHidEvent:")) [touch _setHidEvent:hid];
    if (JHHas(event, @"_clearTouches")) [event _clearTouches];
    if (hid && JHHas(event, @"_setHIDEvent:")) [event _setHIDEvent:hid];
    if (JHHas(event, @"_setTimestamp:")) [event _setTimestamp:NSProcessInfo.processInfo.systemUptime];
    [event _addTouch:touch forDelayedDelivery:NO];
    [UIApplication.sharedApplication sendEvent:event];
    if (hid) CFRelease((CFTypeRef)hid);
    return YES;
}

@implementation JHTouch

+ (BOOL)isAvailable {
    JHLoadIOKitOnce();
    UIApplication *app = UIApplication.sharedApplication;
    if (!app) return NO;
    if (!JHHas(app, @"_touchesEvent")) return NO;
    UIEvent *probe = nil;
    @try { probe = [app _touchesEvent]; } @catch (__unused NSException *e) { probe = nil; }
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
    UIEvent *ev = nil;
    @try { ev = [app _touchesEvent]; } @catch (__unused NSException *e) {}
    UITouch *t = [[UITouch alloc] init];
    [m appendFormat:@"必需：_touchesEvent=%@ _clearTouches=%@ _addTouch=%@ setWindow=%@ setView=%@ setPhase=%@ _setLocation=%@\n",
        JHHas(app, @"_touchesEvent") ? @"✓" : @"✗",
        JHHas(ev, @"_clearTouches") ? @"✓" : @"✗",
        JHHas(ev, @"_addTouch:forDelayedDelivery:") ? @"✓" : @"✗",
        JHHas(t, @"setWindow:") ? @"✓" : @"✗",
        JHHas(t, @"setView:") ? @"✓" : @"✗",
        JHHas(t, @"setPhase:") ? @"✓" : @"✗",
        JHHas(t, @"_setLocationInWindow:resetPrevious:") ? @"✓" : @"✗"];
    [m appendFormat:@"可选：_setHidEvent=%@ _setIsFirstTouch=%@ setGestureView=%@ setTimestamp=%@ _setHIDEvent=%@\n",
        JHHas(t, @"_setHidEvent:") ? @"✓" : @"✗",
        JHHas(t, @"_setIsFirstTouchForView:") ? @"✓" : @"✗",
        JHHas(t, @"setGestureView:") ? @"✓" : @"✗",
        JHHas(t, @"setTimestamp:") ? @"✓" : @"✗",
        JHHas(ev, @"_setHIDEvent:") ? @"✓" : @"✗"];
    [m appendFormat:@"%@\n", sDiag ?: @"IOKit 未检测"];
    [m appendFormat:@"系统 %@", UIDevice.currentDevice.systemVersion];
    return m;
}

+ (BOOL)longPressAtPoint:(CGPoint)point inWindow:(UIWindow *)window duration:(NSTimeInterval)duration {
    return [self longPressAtPoint:point inWindow:window duration:duration actualDuration:NULL];
}

+ (BOOL)longPressAtPoint:(CGPoint)point
                inWindow:(UIWindow *)window
                duration:(NSTimeInterval)duration
          actualDuration:(NSTimeInterval *)actual {
    if (actual) *actual = 0;
    if (!NSThread.isMainThread) {
        __block BOOL ret = NO;
        __block NSTimeInterval act = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            ret = [self longPressAtPoint:point inWindow:window duration:duration actualDuration:&act];
        });
        if (actual) *actual = act;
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
    if (JHHas(touch, @"setIsTap:")) [touch setIsTap:NO];
    if (JHHas(touch, @"_setIsFirstTouchForView:")) [touch _setIsFirstTouchForView:YES];
    if (JHHas(touch, @"setTimestamp:")) [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
    [touch setPhase:UITouchPhaseBegan];

    const double tb = JHTimebase();
    const uint64_t t0 = mach_absolute_time();
    if (!JHSendPhase(touch, event)) return NO;

    const uint64_t ticks = (uint64_t)(duration / tb);
    const uint64_t deadline = t0 + ticks;
    const uint64_t fineWindow = (uint64_t)(0.020 / tb);   // 最后 20ms 细粒度
    NSTimeInterval lastStationary = 0;

    for (;;) {
        uint64_t now = mach_absolute_time();
        if (now >= deadline) break;
        uint64_t remain = deadline - now;
        double remainSec = (double)remain * tb;
        double slice = remainSec > 0.020 ? 0.010 : (remainSec > 0.004 ? 0.002 : remainSec * 0.4 + 0.0002);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, slice, false);

        now = mach_absolute_time();
        if (now >= deadline) break;
        // 保持按住：每 ~10ms 发一次 Stationary，避免事件太密
        if ((double)(now - t0) * tb - lastStationary >= 0.008) {
            lastStationary = (double)(now - t0) * tb;
            if (JHHas(touch, @"setTimestamp:")) [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
            [touch setPhase:UITouchPhaseStationary];
            JHSendPhase(touch, event);
        }
        (void)fineWindow;
    }

    // 到点立刻松手
    uint64_t tRelease = mach_absolute_time();
    if (JHHas(touch, @"setTimestamp:")) [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
    [touch setPhase:UITouchPhaseEnded];
    JHSendPhase(touch, event);

    if (actual) *actual = (double)(tRelease - t0) * tb;
    return YES;
#endif
}

@end
