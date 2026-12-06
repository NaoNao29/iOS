import re
p='/workspace/work/nao-ios/douyin-helper/Tweak.xm'
L=open(p).read().split('\n')
def idx(pred_text, start=0):
    for i in range(start,len(L)):
        if L[i]==pred_text: return i
    raise Exception('nf '+pred_text)

# ---- region B (hooks/probes near ctor) ----
b0=idx('// v1.52: related-search / collection bar background transparency.')
b1=idx('// v1.55: 2s repeating band-scan timer (record-only probe). The')
B_NEW=r'''// ---------- v1.62: bar hooks + 2s backup sweep ----------
// Immediate clear: the related-search anchor view itself, and every
// AWEBaseElementView row whose element is a related-search or
// collection bar (classified by DHBarKindOfRow). Each runs at layout,
// at window entry, and once more on the next runloop turn.
// Backup: the 2s feed tick sweeps the key window for a visible bar
// (anchor view, classified row, or 相关搜索 / 合集 text) in case a
// colour lands after every layout pass.
static void DHBarClearRowNow(UIView *row) {
    if (!row || !row.window) return;
    NSInteger kind = DHBarKindOfRow(row);
    if (kind == DHBarKindNone) return;
    if (!DHBarKindEnabled(kind)) { DHBarRestoreIfNeeded(); return; }
    if (kind == DHBarKindCollection) dhBarRowCollectionRuns++; else dhBarRowRelatedRuns++;
    DHBarClearFromAnchor(row, kind);
}

static void DHBarClearSearchAnchorNow(UIView *v) {
    if (!v || !v.window) return;
    if (!DHRelatedBarTransparentEnabled()) { DHBarRestoreIfNeeded(); return; }
    dhBarAnchorHookRuns++;
    DHBarClearFromAnchor(v, DHBarKindRelated);
}

%hook AWEPlayInteractionSearchAnchorView
- (void)layoutSubviews {
    %orig;
    @try { DHBarClearSearchAnchorNow((UIView *)(id)self); } @catch (NSException *e) { }
}
- (void)didMoveToWindow {
    %orig;
    UIView *v = (UIView *)(id)self;
    if (!v.window) return;
    @try { DHBarClearSearchAnchorNow(v); } @catch (NSException *e) { }
    __weak UIView *wv = v;
    dispatch_async(dispatch_get_main_queue(), ^{ @try { DHBarClearSearchAnchorNow(wv); } @catch (NSException *e) { } });
}
%end

%hook AWEBaseElementView
- (void)layoutSubviews {
    %orig;
    @try { DHBarClearRowNow((UIView *)(id)self); } @catch (NSException *e) { }
}
- (void)didMoveToWindow {
    %orig;
    UIView *v = (UIView *)(id)self;
    if (!v.window) return;
    @try { DHBarClearRowNow(v); } @catch (NSException *e) { }
    __weak UIView *wv = v;
    dispatch_async(dispatch_get_main_queue(), ^{ @try { DHBarClearRowNow(wv); } @catch (NSException *e) { } });
}
%end

static NSString *DHBarTextOf(UIView *v) {
    if ([v isKindOfClass:[UILabel class]]) return ((UILabel *)v).text;
    if (![NSStringFromClass([v class]) hasSuffix:@"Label"]) return nil;
    id at = nil;
    if ([v respondsToSelector:@selector(attributedText)]) at = DHValueForKeySafe(v, @"attributedText");
    if ([at isKindOfClass:[NSAttributedString class]]) return [(NSAttributedString *)at string];
    if ([v respondsToSelector:@selector(text)]) { id t = DHValueForKeySafe(v, @"text"); if ([t isKindOfClass:[NSString class]]) return t; }
    return nil;
}

static void DHBarSweepFind(UIView *v, UIWindow *win, NSInteger depth, NSInteger *visited, NSMutableArray<UIView *> *views, NSMutableArray<NSNumber *> *kinds) {
    if (!v || depth > 40 || *visited >= 5000 || views.count >= 4) return;
    (*visited)++;
    if (v.hidden || v.alpha <= 0.01) return;
    static Class anchorCls = nil, rowCls = nil;
    if (!anchorCls) anchorCls = NSClassFromString(@"AWEPlayInteractionSearchAnchorView");
    if (!rowCls) rowCls = NSClassFromString(@"AWEBaseElementView");
    NSInteger kind = DHBarKindNone;
    if (anchorCls && [v isKindOfClass:anchorCls]) kind = DHBarKindRelated;
    else if (rowCls && [v isKindOfClass:rowCls]) kind = DHBarKindOfRow(v);
    else {
        NSString *t = DHBarTextOf(v);
        if (t.length) {
            CGRect f = [v convertRect:v.bounds toView:win];
            BOOL lower = CGRectGetMidY(f) > win.bounds.size.height * 0.55 && CGRectGetMaxY(f) <= win.bounds.size.height + 1 && f.size.height <= 40;
            if (lower && [t rangeOfString:@"相关搜索"].location != NSNotFound) kind = DHBarKindRelated;
            else if (lower && [t hasPrefix:@"合集"]) kind = DHBarKindCollection;
        }
    }
    if (kind != DHBarKindNone) {
        CGRect f = [v convertRect:v.bounds toView:win];
        if (f.size.width > 1 && f.size.height > 1 && CGRectIntersectsRect(f, win.bounds)) {
            [views addObject:v];
            [kinds addObject:@(kind)];
            return;
        }
    }
    for (UIView *sub in v.subviews) {
        DHBarSweepFind(sub, win, depth + 1, visited, views, kinds);
        if (views.count >= 4) return;
    }
}

static NSTimeInterval dhBarSweepLastAt = 0;
static void DHBarSweepRun(void) {
    dhBarSweepLastAt = CFAbsoluteTimeGetCurrent();
    DHBarRestoreIfNeeded();
    if (!DHRelatedBarTransparentEnabled() && !DHCollectionBarTransparentEnabled()) return;
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    dhBarSweepCount++;
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    NSMutableArray<NSNumber *> *kinds = [NSMutableArray array];
    NSInteger visited = 0;
    @try { DHBarSweepFind(win, win, 0, &visited, views, kinds); } @catch (NSException *e) { return; }
    if (views.count) dhBarSweepFound++;
    for (NSUInteger i = 0; i < views.count; i++) {
        NSInteger kind = kinds[i].integerValue;
        if (!DHBarKindEnabled(kind)) continue;
        @try { DHBarClearFromAnchor(views[i], kind); } @catch (NSException *e) { }
    }
}

static void DHBarSweepIfNeeded(void) {
    if (CFAbsoluteTimeGetCurrent() - dhBarSweepLastAt < 2.0) return;
    DHBarSweepRun();
}

// v1.62: 2s backup-sweep timer, running only while the feed is in the
// foreground (flag set/cleared from viewDidAppear). Main thread only,
// common run-loop modes so scrolling does not stall it.
'''.split('\n')
L[b0:b1+1]=B_NEW   # replaces up to and including the old timer comment's first line
# drop remaining lines of the old timer comment (they start with '// ' until DHBarTickTimerStop)
i=b0+len(B_NEW)
while not L[i].startswith('static void DHBarTickTimerStop'):
    assert L[i].startswith('//'), L[i]; del L[i]
s='\n'.join(L)
s=s.replace('        DHBarBandScanTick();\n','        DHBarSweepRun();\n')

# ---- region A ----
L=s.split('\n')
a0=idx('// ---------- v1.52: related-search / collection bar background ----------')
a1=idx('// v1.18 (item 9): the sort button container re-tints itself', a0)
A_NEW=r'''// ---------- v1.62: related-search / collection bar background transparency ----------
// Two switches, both default on: 相关搜索 (DouyinHelperRelatedBarTransparent,
// tag 279) and 合集 (DouyinHelperCollectionBarTransparent, tag 280).
// Found on device (v1.60/v1.61 reports): the visible related-search bar
// is AWEPlayInteractionSearchAnchorView 440x40 inside an AWEBaseElementView
// row of the bottom element stack. A collection bar is the same kind of
// row; its element is AWETemplateNewBottomElement (identifier playlet_bar)
// or AWEPlayInteractionNewMixVideoInfoElement (DYKiller's classification).
// Clear: from an anchor up through bar-sized ancestors (height <= 72pt,
// stop at a UIControl), then the top view's subtree: backdrop colours
// (doc section 4 rule), layer-only bg, layer contents, decoration
// sublayers, large background image views. UIControl subtrees (the
// "下一集" DUXButton) and content (labels, small icons) are never touched.
// Every change is recorded; turning a switch off restores everything,
// and the bar whose switch is still on is re-cleared on its next layout.
enum { DHBarKindNone = 0, DHBarKindRelated = 1, DHBarKindCollection = 2 };
static char kDHRelatedBarOrigColorKey;
static char kDHRelatedBarOrigLayerBgKey;
static char kDHRelatedBarOrigContentsKey;
static NSHashTable<UIView *> *gDYRelatedBarClearedViews = nil;
static NSHashTable *gDHRelatedBarHiddenLayers = nil;
static NSHashTable *gDHRelatedBarHiddenImageViews = nil;
static NSHashTable *gDHRelatedBarLayerClearedViews = nil;
static NSInteger gDHBarAppliedKindMask = 0;
static NSInteger gDHBarClearingKind = 0;

static BOOL DHCollectionBarTransparentEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCollectionBarTransparent"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperCollectionBarTransparent"];
}

static BOOL DHBarKindEnabled(NSInteger kind) {
    if (kind == DHBarKindRelated) return DHRelatedBarTransparentEnabled();
    if (kind == DHBarKindCollection) return DHCollectionBarTransparentEnabled();
    return NO;
}

static void DHBarMarkApplied(void) {
    gDHBarAppliedKindMask |= gDHBarClearingKind ? gDHBarClearingKind : (DHBarKindRelated | DHBarKindCollection);
    dhBarClearedTotal++;
}

static NSHashTable *DHBarWeakTable(NSHashTable * __strong *slot) {
    if (!*slot) *slot = [NSHashTable weakObjectsHashTable];
    return *slot;
}

static BOOL DYRelatedBarViewIsBackdrop(UIView *v) {
    if (!v) return NO;
    UIColor *c = v.backgroundColor;
    if (!c || CGColorGetAlpha(c.CGColor) <= 0.01) return NO;
    if (v.subviews.count > 0) return YES;
    id at = DHValueForKeySafe(v, @"attributedText");
    if ([at isKindOfClass:[NSAttributedString class]] && [(NSAttributedString *)at length] > 0) return YES;
    UIView *sup = v.superview;
    if (!sup || !v.window) return NO;
    CGRect vf = [v convertRect:v.bounds toView:nil];
    for (UIView *sib in sup.subviews) {
        if (sib == v || sib.hidden || sib.alpha <= 0.01) continue;
        CGPoint centre = [sib convertPoint:CGPointMake(CGRectGetMidX(sib.bounds), CGRectGetMidY(sib.bounds)) toView:nil];
        if (CGRectContainsPoint(vf, centre)) return YES;
    }
    return NO;
}

static void DYRelatedBarClearBackground(UIView *v) {
    if (!v) return;
    if (!objc_getAssociatedObject(v, &kDHRelatedBarOrigColorKey)) {
        UIColor *orig = v.backgroundColor;
        objc_setAssociatedObject(v, &kDHRelatedBarOrigColorKey, orig ?: (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    v.backgroundColor = [UIColor clearColor];
    [DHBarWeakTable(&gDYRelatedBarClearedViews) addObject:v];
    DHBarMarkApplied();
}

static BOOL DHRelatedBarIsContentView(UIView *v) {
    if ([v isKindOfClass:[UILabel class]] || [v isKindOfClass:[UIImageView class]]) return YES;
    return [NSStringFromClass([v class]) rangeOfString:@"Label"].location != NSNotFound;
}

static void DHRelatedBarClearLayersOf(UIView *v, UIView *bar) {
    CALayer *L = v.layer;
    if (!L) return;
    if ([v isKindOfClass:[UIImageView class]]) {
        UIImageView *iv = (UIImageView *)v;
        CGSize bs = bar.bounds.size;
        if (v != bar && iv.image && !iv.hidden && bs.width > 0 && bs.height > 0
            && v.bounds.size.width >= bs.width * 0.6 && v.bounds.size.height >= bs.height * 0.6) {
            iv.hidden = YES;
            [DHBarWeakTable(&gDHRelatedBarHiddenImageViews) addObject:iv];
            DHBarMarkApplied();
        }
        return;
    }
    if (DHRelatedBarIsContentView(v)) return;
    BOOL viewBgVisible = v.backgroundColor && CGColorGetAlpha(v.backgroundColor.CGColor) > 0.01;
    if (!viewBgVisible && L.backgroundColor && CGColorGetAlpha(L.backgroundColor) > 0.01) {
        if (!objc_getAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey)) {
            objc_setAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey, [UIColor colorWithCGColor:L.backgroundColor], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        L.backgroundColor = NULL;
        [DHBarWeakTable(&gDHRelatedBarLayerClearedViews) addObject:v];
        DHBarMarkApplied();
    }
    if (L.contents) {
        if (!objc_getAssociatedObject(v, &kDHRelatedBarOrigContentsKey)) {
            objc_setAssociatedObject(v, &kDHRelatedBarOrigContentsKey, L.contents, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        L.contents = nil;
        [DHBarWeakTable(&gDHRelatedBarLayerClearedViews) addObject:v];
        DHBarMarkApplied();
    }
    for (CALayer *sub in [L.sublayers copy]) {
        if ([sub.delegate isKindOfClass:[UIView class]]) continue;   // backs a subview
        if (sub.hidden) continue;
        sub.hidden = YES;
        [DHBarWeakTable(&gDHRelatedBarHiddenLayers) addObject:sub];
        DHBarMarkApplied();
    }
}

static void DHBarClearSubtree(UIView *v, UIView *top, NSInteger depth) {
    if (!v || depth > 8) return;
    if ([v isKindOfClass:[UIControl class]]) return;
    if (DYRelatedBarViewIsBackdrop(v)) DYRelatedBarClearBackground(v);
    DHRelatedBarClearLayersOf(v, top);
    for (UIView *sub in [v.subviews copy]) DHBarClearSubtree(sub, top, depth + 1);
}

static NSInteger DYRelatedBarRestoreAll(void) {
    NSInteger n = 0;
    for (CALayer *l in [gDHRelatedBarHiddenLayers allObjects]) { l.hidden = NO; n++; }
    [gDHRelatedBarHiddenLayers removeAllObjects];
    for (UIImageView *iv in [gDHRelatedBarHiddenImageViews allObjects]) { iv.hidden = NO; n++; }
    [gDHRelatedBarHiddenImageViews removeAllObjects];
    for (UIView *v in [gDHRelatedBarLayerClearedViews allObjects]) {
        UIColor *bg = objc_getAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey);
        if ([bg isKindOfClass:[UIColor class]] && !v.layer.backgroundColor) v.layer.backgroundColor = bg.CGColor;
        id contents = objc_getAssociatedObject(v, &kDHRelatedBarOrigContentsKey);
        if (contents && !v.layer.contents) v.layer.contents = contents;
        objc_setAssociatedObject(v, &kDHRelatedBarOrigLayerBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(v, &kDHRelatedBarOrigContentsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        n++;
    }
    [gDHRelatedBarLayerClearedViews removeAllObjects];
    for (UIView *v in [gDYRelatedBarClearedViews allObjects]) {
        UIColor *cur = v.backgroundColor;
        // only restore when it is still our clear colour, so a colour
        // Douyin painted later is never overwritten
        if (cur && CGColorEqualToColor(cur.CGColor, [UIColor clearColor].CGColor)) {
            id saved = objc_getAssociatedObject(v, &kDHRelatedBarOrigColorKey);
            v.backgroundColor = ([saved isKindOfClass:[NSNull class]] || !saved) ? nil : (UIColor *)saved;
            n++;
        }
        objc_setAssociatedObject(v, &kDHRelatedBarOrigColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [gDYRelatedBarClearedViews removeAllObjects];
    gDHBarAppliedKindMask = 0;
    return n;
}

// Restore everything when a bar kind we cleared has its switch off.
static void DHBarRestoreIfNeeded(void) {
    if (!gDHBarAppliedKindMask) return;
    NSInteger off = (DHRelatedBarTransparentEnabled() ? 0 : DHBarKindRelated) | (DHCollectionBarTransparentEnabled() ? 0 : DHBarKindCollection);
    if (gDHBarAppliedKindMask & off) dhRelatedBarRestoredCount += DYRelatedBarRestoreAll();
}

static NSInteger DHRelatedBarLiveClearedCount(void) {
    return (NSInteger)([gDYRelatedBarClearedViews count] + [gDHRelatedBarHiddenLayers count] + [gDHRelatedBarHiddenImageViews count] + [gDHRelatedBarLayerClearedViews count]);
}

static NSInteger DHBarKindOfRow(UIView *row) {
    id el = DHValueForKeySafe(row, @"element");
    if (!el) return DHBarKindNone;
    NSString *cn = NSStringFromClass([el class]);
    if ([cn isEqualToString:@"AWEPlayInteractionNewMixVideoInfoElement"]) return DHBarKindCollection;
    if ([cn isEqualToString:@"AWEPlayInteractionNewRelatedSearchElement"]) return DHBarKindRelated;
    if ([cn isEqualToString:@"AWETemplateNewBottomElement"]) {
        id ident = DHValueForKeySafe(el, @"identifier");
        if (![ident isKindOfClass:[NSString class]]) return DHBarKindNone;
        NSString *s = (NSString *)ident;
        if ([s isEqualToString:@"related_search_anchor"]) return DHBarKindRelated;
        if ([s isEqualToString:@"playlet_bar"] || [s hasPrefix:@"compilation"] || [s rangeOfString:@"mix"].location != NSNotFound) return DHBarKindCollection;
    }
    return DHBarKindNone;
}

static void DHBarClearFromAnchor(UIView *anchor, NSInteger kind) {
    UIWindow *win = anchor.window;
    if (!win || !DHBarKindEnabled(kind)) return;
    UIView *top = anchor;
    UIView *a = anchor.superview;
    for (NSInteger i = 0; i < 6 && a && a != win; i++, a = a.superview) {
        if ([a isKindOfClass:[UIControl class]]) break;
        CGRect f = [a convertRect:a.bounds toView:win];
        if (f.size.height > 72) break;
        top = a;
    }
    gDHBarClearingKind = kind;
    DHBarClearSubtree(top, top, 0);
    gDHBarClearingKind = DHBarKindNone;
}

'''.split('\n')
L[a0:a1]=A_NEW
s='\n'.join(L)

# AWEElementStackView call
s=s.replace('    @try { DHRelatedBarBottomStackClearIfNeeded((UIView *)(id)self); } @catch (NSException *e) { }\n','')

# forward decls
old_fd='''// v1.52: related-search/collection bar background transparency.
static NSInteger DHRelatedBarLiveClearedCount(void);
// v1.53: bar-band position scan (record-only probe), defined near
// the v1.52 bar hooks; triggered from feed VC appearances.
// v1.55: feed-visibility switch for the 2s band-scan tick timer
// (record-only probe), defined near the bar probes.
static void DHBarBandScanIfNeeded(void);
static void DHBarFeedVisibilityChanged(BOOL feedVisible);
'''
assert s.count(old_fd)==1
s=s.replace(old_fd,'''// v1.62: related-search / collection bar transparency (defined near
// the sort-button code; hooks + sweep before %ctor).
static NSInteger DHRelatedBarLiveClearedCount(void);
static BOOL DHCollectionBarTransparentEnabled(void);
static void DHBarRestoreIfNeeded(void);
static void DHBarSweepIfNeeded(void);
static void DHBarSweepRun(void);
static void DHBarFeedVisibilityChanged(BOOL feedVisible);
''')
old_vda='''    // v1.53: bar-band position scan (record-only probe) — only on
    // feed VC appearances, throttled to 2s inside
    // DHBarBandScanIfNeeded. Never modifies any view.
    // v1.55: the same appearance starts the 2s tick timer so the
    // scan also catches bars created later, when their data
    // arrives; leaving the feed stops it.
'''
assert s.count(old_vda)==1
s=s.replace(old_vda,'''    // v1.62: feed appearances run the bar backup sweep (2s throttle)
    // and start its 2s tick timer; leaving the feed stops it.
''')
s=s.replace('        DHBarBandScanIfNeeded();\n','        DHBarSweepIfNeeded();\n')

# globals: replace the whole bar counter block
g0=s.index('// v1.52: related-search/collection bar background transparency\n// (user doc')
g1=s.index('static BOOL dhBarFeedVisible = NO;')
s=s[:g0]+'''// v1.62: related-search / collection bar transparency counters.
static NSInteger dhRelatedBarRestoredCount = 0;
static NSInteger dhBarClearedTotal = 0;
static NSInteger dhBarAnchorHookRuns = 0;
static NSInteger dhBarRowRelatedRuns = 0;
static NSInteger dhBarRowCollectionRuns = 0;
static NSInteger dhBarSweepCount = 0;
static NSInteger dhBarSweepFound = 0;
'''+s[g1:]

# diag block
d0=s.index('    [r appendString:@"\\n【相关搜索/合集背景透明】\\n"];')
d1=s.index('    [r appendString:@"\\n【v1.15 新功能】\\n"];')
s=s[:d0]+'''    [r appendString:@"\\n【相关搜索/合集背景透明】\\n"];
    [r appendFormat:@"开关: 相关搜索=%@ 合集=%@\\n即时清除: 搜索锚点条 %ld 次，元素行 相关搜索 %ld 次 / 合集 %ld 次\\n兜底扫描: %ld 次，找到条 %ld 次\\n累计清除 %ld 处，当前仍清着 %ld 处，已恢复 %ld 处\\n",
        DHRelatedBarTransparentEnabled() ? @"开" : @"关",
        DHCollectionBarTransparentEnabled() ? @"开" : @"关",
        (long)dhBarAnchorHookRuns, (long)dhBarRowRelatedRuns, (long)dhBarRowCollectionRuns,
        (long)dhBarSweepCount, (long)dhBarSweepFound,
        (long)dhBarClearedTotal, (long)DHRelatedBarLiveClearedCount(), (long)dhRelatedBarRestoredCount];
'''+s[d1:]

# settings
s=s.replace('''        case 279: key = @"DouyinHelperRelatedBarTransparent"; break;
''','''        case 279: key = @"DouyinHelperRelatedBarTransparent"; break;
        case 280: key = @"DouyinHelperCollectionBarTransparent"; break;
''')
s=s.replace('''    else if (sender.tag == 278) DHFullscreenApplyToggle();
}''','''    else if (sender.tag == 278) DHFullscreenApplyToggle();
    else if (sender.tag == 279 || sender.tag == 280) { DHBarRestoreIfNeeded(); DHBarSweepRun(); }
}''')
assert s.count('    if (section == 11) return 4;')==1
s=s.replace('    if (section == 11) return 4;','    if (section == 11) return 5;')
old_row='''        if (indexPath.row == 3) {
            return DHSettingsSwitchCell(tableView, @"相关搜索/合集背景透明", @"底部相关搜索、合集条去掉灰底、变全透明；默认开，关掉恢复原色", @"rectangle", DHRelatedBarTransparentEnabled(), 279);
        }'''
assert s.count(old_row)==1
s=s.replace(old_row,'''        if (indexPath.row == 3) {
            return DHSettingsSwitchCell(tableView, @"相关搜索背景透明", @"底部「相关搜索」条去掉灰底、变全透明；打开=隐藏灰底，关闭=恢复原色", @"magnifyingglass", DHRelatedBarTransparentEnabled(), 279);
        }
        if (indexPath.row == 4) {
            return DHSettingsSwitchCell(tableView, @"合集背景透明", @"底部「合集」条去掉灰底、变全透明；打开=隐藏灰底，关闭=恢复原色", @"square.stack", DHCollectionBarTransparentEnabled(), 280);
        }''')
s=s.replace('#define DH_PLUGIN_VERSION @"1.61"','#define DH_PLUGIN_VERSION @"1.62"')
open(p,'w').write(s); print('ok')
