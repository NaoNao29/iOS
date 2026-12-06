import re
P='/workspace/work/nao-ios/douyin-helper/'
s=open(P+'Tweak.xm').read()
def rep(old,new,cnt=1):
    global s
    n=s.count(old); assert n==cnt,(n,old[:80]); s=s.replace(old,new)
def cut(start,end_excl):
    global s
    a=s.index(start); b=s.index(end_excl,a); s=s[:a]+s[b:]

s=s.replace('#import <objc/message.h>\n','#import <objc/message.h>\n#import <UIKit/UIGestureRecognizerSubclass.h>\n',1)

# ---------- 1. preference cache ----------
rep('''static NSUserDefaults *DHDefaults(void) {
    return [NSUserDefaults standardUserDefaults];
}
''','''static NSUserDefaults *DHDefaults(void) {
    return [NSUserDefaults standardUserDefaults];
}

// v1.63 (perf): main-thread cache for preference reads. Hot paths
// (layout hooks, setFrame:, cell layout) read switches many times a
// second; NSUserDefaults takes a lock and a CFPreferences lookup on
// every read. The cache is cleared on every defaults change
// (NSUserDefaultsDidChangeNotification, synchronous) and after every
// write of ours (DHPrefCacheReset after synchronize). Off the main
// thread reads go straight to NSUserDefaults.
static NSMutableDictionary<NSString *, id> *gDHPrefCache = nil;
static void DHPrefCacheReset(void) {
    if ([NSThread isMainThread]) { [gDHPrefCache removeAllObjects]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{ [gDHPrefCache removeAllObjects]; });
}
static id DHPrefObject(NSString *key) {
    if (!key) return nil;
    if (![NSThread isMainThread]) return [DHDefaults() objectForKey:key];
    if (!gDHPrefCache) {
        gDHPrefCache = [NSMutableDictionary dictionary];
        [[NSNotificationCenter defaultCenter] addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            (void)note;
            DHPrefCacheReset();
        }];
    }
    id v = gDHPrefCache[key];
    if (v) return v == (id)[NSNull null] ? nil : v;
    v = [DHDefaults() objectForKey:key];
    gDHPrefCache[key] = v ?: (id)[NSNull null];
    return v;
}
static BOOL DHPrefBool(NSString *key) {
    id v = DHPrefObject(key);
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO;
}
// Shared with DHFullscreen.xm (its switch is read in the global setFrame: hook).
id DHPrefObjectShared(NSString *key) { return DHPrefObject(key); }
''')
# bracket-aware replace of [DHDefaults() boolForKey:EXPR] / objectForKey
def brrepl(text, head, fn):
    out=[];i=0
    while True:
        j=text.find(head,i)
        if j<0: out.append(text[i:]); break
        # skip inside the cache itself
        k=j+len(head); depth=1; m=k
        while depth:
            c=text[m]
            if c=='[': depth+=1
            elif c==']': depth-=1
            m+=1
        expr=text[k:m-1]
        out.append(text[i:j]); out.append(fn+'('+expr+')'); i=m
    return ''.join(out)
cache_start=s.index('static NSMutableDictionary<NSString *, id> *gDHPrefCache')
cache_end=s.index('id DHPrefObjectShared')
pre,mid,post=s[:cache_start],s[cache_start:cache_end],s[cache_end:]
pre=brrepl(pre,'[DHDefaults() boolForKey:','DHPrefBool'); post=brrepl(post,'[DHDefaults() boolForKey:','DHPrefBool')
pre=brrepl(pre,'[DHDefaults() objectForKey:','DHPrefObject'); post=brrepl(post,'[DHDefaults() objectForKey:','DHPrefObject')
s=pre+mid+post
s=s.replace('[DHDefaults() synchronize];','[DHDefaults() synchronize]; DHPrefCacheReset();')

# ---------- 2. sort button follows its neighbours ----------
a=s.index('static void DHApplySortButtonAppearance(UIView *container, UIButton *btn, NSString *source) {')
b=s.index('// ---------- v1.62: related-search / collection bar background transparency ----------')
s=s[:a]+r'''// v1.63: Douyin's dark theme is not the UIKit trait — the comment
// panel's trait can say light while Douyin paints it dark, so the
// v1.40/v1.41 trait-based disc came out light grey next to two dark
// native discs. Now the button copies its neighbours: dark/light is
// read from the first opaque background behind the button, and the
// disc colour is copied from the expand button (the anchor). The
// blur is only used in light mode when the neighbour has no colour.
static __weak UIView *dhSortAnchorButton = nil;
static UIColor *DHOpaqueBgOf(UIView *v) {
    if (!v) return nil;
    UIColor *c = v.backgroundColor;
    if (c && CGColorGetAlpha(c.CGColor) > 0.02) return c;
    if (v.layer.backgroundColor && CGColorGetAlpha(v.layer.backgroundColor) > 0.02) return [UIColor colorWithCGColor:v.layer.backgroundColor];
    return nil;
}
static UIColor *DHButtonDiscColor(UIView *b) {
    if (!b) return nil;
    UIColor *c = DHOpaqueBgOf(b);
    if (c) return c;
    CGSize s = b.bounds.size;
    if (s.width <= 0 || s.height <= 0) return nil;
    for (UIView *sub in b.subviews) {
        if (sub.hidden || sub.bounds.size.width < s.width * 0.7 || sub.bounds.size.height < s.height * 0.7) continue;
        c = DHOpaqueBgOf(sub);
        if (c) return c;
        for (UIView *s2 in sub.subviews) {
            if (s2.hidden || s2.bounds.size.width < s.width * 0.7 || s2.bounds.size.height < s.height * 0.7) continue;
            c = DHOpaqueBgOf(s2);
            if (c) return c;
        }
    }
    UIView *sup = b.superview;
    if (sup && fabs(sup.bounds.size.width - s.width) < 2 && fabs(sup.bounds.size.height - s.height) < 2) return DHOpaqueBgOf(sup);
    return nil;
}
static CGFloat DHColorLuma(UIColor *c) {
    CGFloat r = 0, g = 0, bl = 0, a = 0, w = 0;
    if ([c getRed:&r green:&g blue:&bl alpha:&a]) return 0.299 * r + 0.587 * g + 0.114 * bl;
    if ([c getWhite:&w alpha:&a]) return w;
    return 0.5;
}
static BOOL DHViewSitsOnDark(UIView *v) {
    for (UIView *a = v.superview; a; a = a.superview) {
        UIColor *c = DHOpaqueBgOf(a);
        if (c && CGColorGetAlpha(c.CGColor) > 0.5) return DHColorLuma(c) < 0.5;
    }
    return DHWindowIsDark();
}
static void DHApplySortButtonAppearance(UIView *container, UIButton *btn, NSString *source) {
    if (!container) return;
    BOOL dark = DHViewSitsOnDark(container);
    UIColor *disc = DHButtonDiscColor(dhSortAnchorButton);
    UIVisualEffectView *blur = nil;
    for (UIView *sub in container.subviews) {
        if ([sub isKindOfClass:[UIVisualEffectView class]]) { blur = (UIVisualEffectView *)sub; break; }
    }
    UIColor *base = nil;
    UIVisualEffect *effect = nil;
    if (dark) {
        base = disc ?: [UIColor colorWithWhite:1 alpha:0.12];
    } else if (disc) {
        base = disc;
    } else {
        base = [UIColor clearColor];
        effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialLight];
    }
    UIColor *iconColor = dark ? [UIColor colorWithWhite:1 alpha:0.92] : [UIColor colorWithWhite:0.1 alpha:1];
    if (@available(iOS 13.0, *)) container.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    CGColorRef cur = container.backgroundColor.CGColor;
    BOOL changed = !cur || !CGColorEqualToColor(cur, base.CGColor) || (NSInteger)dark != (NSInteger)dhSortButtonLastStyle;
    container.backgroundColor = base;
    container.layer.borderWidth = effect ? 0.5 : 0;
    container.layer.borderColor = [UIColor colorWithWhite:0 alpha:0.12].CGColor;
    if (blur) blur.effect = effect;
    if (btn) {
        btn.tintColor = iconColor;
        [btn setTitleColor:iconColor forState:UIControlStateNormal];
    }
    if (changed) {
        dhSortButtonLastStyle = dark ? 1 : 0;
        dhSortButtonAppearanceCount++;
        dhSortButtonAppearanceProbe = [NSString stringWithFormat:@"%@ 底色=%@（%@）（落色 %ld 次，最近 %@）",
            dark ? @"深色" : @"浅色", DHGreyColorDesc(base), disc ? @"抄自展开按钮" : (effect ? @"毛玻璃" : @"默认深色"),
            (long)dhSortButtonAppearanceCount, source ?: @"?"];
    }
}

'''+s[b:]
rep('''    UIButton *anchor = topRow.count >= 2 ? topRow[1] : topRow.firstObject;
''','''    UIButton *anchor = topRow.count >= 2 ? topRow[1] : topRow.firstObject;
    dhSortAnchorButton = anchor;
''')
# drop the creation-time NSLogs
rep('''    if ([innerVC respondsToSelector:@selector(currentTab)]) {
        @try {
            NSUInteger tab = (NSUInteger)[innerVC performSelector:@selector(currentTab)];
            NSLog(@"[DouyinHelper] comment currentTab=%lu", (unsigned long)tab);
        } @catch (NSException *e) {}
    }
    NSLog(@"[DouyinHelper] sort button installed in %@", NSStringFromClass([innerVC class]));
''','')
for pat in [r'\n *NSLog\(@"\[DouyinHelper\] apply sort mode[^\n]*',
            r'\n *NSLog\(@"\[DouyinHelper\] reorder count mismatch[^\n]*',
            r'\nNSLog\(@"\[DouyinHelper\] share: found[^\n]*',
            r'\nNSLog\(@"\[DouyinHelper\] share: hiding[^\n]*']:
    s,n=re.subn(pat,'',s); assert n==1,pat
rep('''if (fabs(s.frame.size.width - wantWidth) > 1.0) {
NSLog(@"[DouyinHelper] share: widen reverted (now %.0f, want %.0f, translatesAutoresizingMask=%d)",
s.frame.size.width, wantWidth, (int)s.translatesAutoresizingMaskIntoConstraints);
}
''','')
# startup class log: 40 NSLog lines per launch, the diagnosis already lists the classes
rep('''static void DHLogHookClasses(NSString *when) {
    for (NSString *name in DHHookTargetNames()) {
        Class cls = objc_getClass([name UTF8String]);
        NSLog(@"[DouyinHelper] %@ class %@ = %@", when, name, cls ? @"found" : @"MISSING");
    }
}
''','')
rep('static void DHLogHookClasses(NSString *when);\n','')
rep('    DHLogHookClasses(@"load");\n','')

# ---------- 3. sweep: skip off-screen feed cells ----------
rep('''    if (v.hidden || v.alpha <= 0.01) return;
    static Class anchorCls = nil, rowCls = nil;''','''    if (v.hidden || v.alpha <= 0.01) return;
    if ([v isKindOfClass:[UITableViewCell class]] || [v isKindOfClass:[UICollectionViewCell class]]) {
        // prefetched neighbour cells sit outside the window; nothing to clear there
        if (!CGRectIntersectsRect([v convertRect:v.bounds toView:win], win.bounds)) return;
    }
    static Class anchorCls = nil, rowCls = nil;''')
# AWEBaseElementView hook: skip the KVC classification when both switches are off
rep('''static void DHBarClearRowNow(UIView *row) {
    if (!row || !row.window) return;''','''static void DHBarClearRowNow(UIView *row) {
    if (!row || !row.window) return;
    if (!DHRelatedBarTransparentEnabled() && !DHCollectionBarTransparentEnabled()) { DHBarRestoreIfNeeded(); return; }''')

open(P+'Tweak.xm','w').write(s)
f=open(P+'DHFullscreen.xm').read()
old='''BOOL DHFullscreenOn(void) {
    id v = [[NSUserDefaults standardUserDefaults] objectForKey:kDHFullscreenKey];'''
assert f.count(old)==1
f=f.replace(old,'''// v1.63 (perf): read through Tweak.xm's main-thread preference cache —
// this runs inside the global UIView setFrame: hook.
extern id DHPrefObjectShared(NSString *key);
BOOL DHFullscreenOn(void) {
    id v = DHPrefObjectShared(kDHFullscreenKey);''')
open(P+'DHFullscreen.xm','w').write(f)
print('part1 ok')
