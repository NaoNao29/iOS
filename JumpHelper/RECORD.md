# RECORD — JumpHelper 1.1.0 交付四件套

## MODIFIED

本轮针对两个真机反馈修复，改动如下（其余文件相对 v1.0.0 未动）。

| 文件 | 改动 | 行数 |
|---|---|---|
| `src/JumpHelper.m` | **重写**：新增 `JHOverlayWindow`（修复全屏触摸被吃）；悬浮条默认移顶部；旧坐标缓存失效（`ver=2`）；兜底整屏抓图前隐藏悬浮窗；拖动/点击冲突处理；「按了没动」检测；弹窗显示触摸诊断；三次尝试挂载 | 706 |
| `src/JHTouch.m` | **重写**：必需项收缩到最小集；可选项全部按「有就用」；IOKit 四路径 dlopen；finger 事件三选一；HID 失败降级纯 UITouch；新增 `+diagnostics` | 337 |
| `src/JHTouch.h` | 新增 `+diagnostics` 声明 | 21 |
| `src/JumpDetect.c` / `.h` / `JumpTemplate.h` | **未改动**（v1.0 版本） | 429 / 47 / 22k |
| `README.md` | 版本号、悬浮条位置说明、边界说明 | — |
| `VERIFICATION.md` | 补充 v1.1 修复点与真机待验项 | — |
| `CHANGELOG.md` | 新增：v1.0.0 → v1.1.0 完整变更说明 | — |
| `tools/hittest_check.cjs` | 新增：悬浮窗命中判定自检（11 例） | — |
| `tools/pack.cjs` | 打包前缀改为 1.1.0 | — |

## DIFF（关键两处）

### 1. 触摸穿透 — `src/JumpHelper.m`

```diff
-// v1.0：只重写 rootView，window 自己仍会吃掉全屏触摸
-@interface JHOverlayRootView : UIView
-@end
-@implementation JHOverlayRootView
-- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
-    UIView *v = [super hitTest:point withEvent:event];
-    return (v == self) ? nil : v;
-}
-@end
+// v1.1：在 window 层拦截，返回 nil 让 UIApplication 继续找低层级窗口
+@interface JHOverlayWindow : UIWindow
+@end
+@implementation JHOverlayWindow
+- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
+    UIView *v = [super hitTest:point withEvent:event];
+    if (!v) return nil;
+    if (v == self) return nil;
+    if (self.rootViewController && v == self.rootViewController.view) return nil;
+    return v;
+}
+@end
+
+@implementation JHOverlayRootView
+- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
+    for (UIView *sub in self.subviews) {
+        if (!sub.userInteractionEnabled || sub.hidden || sub.alpha < 0.01) continue;
+        CGPoint p = [sub convertPoint:point fromView:self];
+        UIView *v = [sub hitTest:p withEvent:event];
+        if (v) return v;
+    }
+    return nil;   // 不再兜底返回 self
+}
+@end
```

同时 `UIWindow` 的创建类从 `UIWindow` 改为 `JHOverlayWindow`。

### 2. 触摸注入能力探测 — `src/JHTouch.m`

```diff
-// v1.0：一堆可选项被当成必需项，任缺其一就判不可用
-ok = [t respondsToSelector:@selector(_setIsFirstTouchForView:)]
-  && [t respondsToSelector:@selector(_setHidEvent:)]
-  && [e respondsToSelector:@selector(_setHIDEvent:)] ... // 共 12 项全必需
+// v1.1：必需 7 项，其余全部“有就用”
++ (BOOL)isAvailable {
+    if (!JHHas(app, @"_touchesEvent")) return NO;
+    if (!JHHas(probe, @"_clearTouches")) return NO;
+    if (!JHHas(probe, @"_addTouch:forDelayedDelivery:")) return NO;
+    if (!JHHas(t, @"setWindow:")) return NO;
+    if (!JHHas(t, @"setView:")) return NO;
+    if (!JHHas(t, @"setPhase:")) return NO;
+    if (!JHHas(t, @"_setLocationInWindow:resetPrevious:")) return NO;
+    return YES;
+}
```

```diff
-void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", ...);
-if (!h) h = dlopen("/System/Library/PrivateFrameworks/IOKit.framework/IOKit", ...);
+static const char *paths[] = {
+    "/System/Library/PrivateFrameworks/IOKit.framework/IOKit",
+    "/System/Library/Frameworks/IOKit.framework/IOKit",
+    "/usr/lib/libIOKit.dylib",
+    "/System/Library/PrivateFrameworks/IOKit.framework/Versions/A/IOKit",
+    NULL
+};
```

```diff
-finger = sCreateFingerEventWithQuality(...);   // 只有一个函数，拿不到就放弃
+if (sCreateFingerQuality) finger = sCreateFingerQuality(...);
+if (!finger && sCreateFingerEvent) finger = sCreateFingerEvent(...);
+// 两者都拿不到 → 返回 NULL → 上层降级为纯 UITouch 事件，仍继续发送
```

## VERIFICATION

见 `VERIFICATION.md`。本轮已跑：

- `node tools/run_tests.cjs` → **5 passed, 0 failed**（识别未回归）
- `node tools/hittest_check.cjs` → **11 passed, 0 failed**（穿透/命中/扫描区不重叠）
- 6 个 JS 工具语法检查全 OK；`sh -n build.sh` OK
- 三个 C/ObjC 源括号配平 0 差
- `node tools/pack.cjs` → 34 文件，991,562 字节

NOT RUN：`sh build.sh` 编译、lcsign 注入、真机验证。

## ROLLBACK

1. **回到 v1.0 行为**：把 `src/JumpHelper.m` 的 `JHOverlayWindow` 改回 `UIWindow`（会重现“全屏点不动”，不建议）；更实用的是只调悬浮条位置，见下。
2. **只恢复位置**：删掉 NSUserDefaults 的 `DSHJumpHelper.centerX/centerY`，或把 `kJHStateVersion` 改回 1 触发清除。
3. **插件层停止**：点「停止」或退出跳一跳；长按电源键结束微信。
4. **完全卸载**：用注入前的原始砸壳 IPA 重新签名安装；或 `rm -rf DSH-Go/JumpHelper-1.1.0`。
5. **持久化键**：`DSHJumpHelper.coeff` / `centerX` / `centerY` / `ver`，删 App 即清。
