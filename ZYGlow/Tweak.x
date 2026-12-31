// ZuiyouVip.x v27 — 最右 7.5.11
// v27：「首页顶栏玻璃」重做：宿主分段栏整条藏起（对象保留），换系统 UISegmentedControl（标题运行时读 segmentDataList）+ 玻璃搜索键；
//      选中走 -[ZYHomePageSegmentView setSelectedIndex:animate:]（=真点击路径），滑动换页 hook changeTopSelectedIndex: 同步；
//      顶栏背景全透明，子页滚动视图上移到顶 + contentInset.top 补齐（只加一次，记账恢复），刷新头开 automaticallyChangeAlpha；restore 带原因日志
// v26：原生底栏下内容铺到屏幕底（宿主各页按 +[UIDevice zy_tabBarFullHeight] 自己扣掉底栏高度 → 运行时把这些视图拉到底，
//      滚动视图补 bottom inset = 原生栏高度）；新开关「首页顶栏玻璃」（XCNavigationBar 背景清掉 + 分段栏外包玻璃胶囊）；
//      一次性诊断行改为独立保存（不受 500 行环形缓冲挤掉 / 诊断后开 / 清空影响）并在导出里单列；
//      编辑器：矢量实时笔迹（CAShapeLayer）+ 向心 Catmull-Rom + 预测触摸，导出按屏幕密度放大渲染；双指缩放（开关）；
//      复制/保存成功失败 → 触感反馈（开关）+ 顶部滑入玻璃胶囊提示
// v25：自绘悬浮玻璃底栏删除 → 开关「原生玻璃底栏」（默认关）：藏起 _footerView/_footerBgView/ZYTabBar，放系统 UITabBar
//      （iOS 26 自己画液态玻璃），点选调宿主 click*Button:；⊕ 独立圆形玻璃按钮触发原 _publisherButton 动作；
//      面板去掉「系统液态玻璃」(zvip_forceglass) 及运行时改 Info 字典代码，改为只读「兼容模式」状态行；涂鸦每笔一条 UIBezierPath
// v24：真液态玻璃（不裁剪 + cornerConfiguration，面板行改半透明）；悬浮底栏去掉白条（ZYTabBar 透明 + 内容铺到底）；
//      双指长按视频改为从帖子模型取真实视频地址（ZYPostListMediaWallView.layout.videoInfos[imageId]），绝不再把封面当视频存；
//      编辑器：色环正圆、笔迹平滑、裁剪、文本、打码去毛玻璃、复制/保存移到底栏；tab 标题乱码修复（%s → NSString）
// v23：双指长按统一入口（图片/视频 → 液态玻璃菜单；其它位置 → 设置面板），移除三指；
//      设置面板重做（分组 + 每项开关，启动时全部读取）；图片编辑器重写（见 ZVIPEdit.m）；
//      悬浮底栏 / 隐藏发布 旧实现删除，重做为：悬浮玻璃胶囊底栏 + 五个 tab 各自可隐藏（基于 ZYTabBarController 真实 ivar）
// 历史：v5 悬浮窗 hitTest 透传、诊断模式（页面 / 网络 / hook 明细，导出 txt）

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import "ZVIPShared.h"

#define ZVIP_VERSION @"v31"
#define ZLOG(fmt, ...) do { if (gVerbose) NSLog(@"[ZVIP] " fmt, ##__VA_ARGS__); } while (0)

static BOOL gEnabled   = YES;
static BOOL gHidePromo = YES;
static BOOL gVerbose   = YES;
static BOOL gDiag      = NO;
static BOOL gMediaMenu = YES;   // 双指长按图片/视频菜单（v22 已有功能，保持默认开）
static BOOL gNativeBar = NO;    // v25 原生玻璃底栏（系统 UITabBar），默认关
static BOOL gNativeFill = YES;  // v26 原生底栏模式下：内容铺到底栏下（只在原生底栏开时生效；可单独关掉）
static BOOL gHomeGlass = NO;    // v26 首页顶栏玻璃，默认关
static BOOL gTabHide[5] = { NO, NO, NO, NO, NO };   // 最右 / 右友 / ⊕发布 / 消息 / 我的，默认都不隐藏（仅原生底栏下生效）
// v28 首页顶栏隐藏项（仅首页顶栏玻璃开时生效）：关注 / 发现 / 推荐 / 视频 / 图文 按标题匹配宿主分段；gTopHideSearch = 搜索键
static BOOL gTopHide[5] = { NO, NO, NO, NO, NO };
static BOOL gTopHideSearch = NO;
static NSString *zvip_top_name(int i) {
    switch (i) {
        case 0: return @"关注";
        case 1: return @"发现";
        case 2: return @"推荐";
        case 3: return @"视频";
        default: return @"图文";
    }
}
static NSString *zvip_tophide_key(int i) { return i < 5 ? [NSString stringWithFormat:@"zvip_tophide_%d", i] : @"zvip_tophide_search"; }
static NSInteger gCompatOrig = -2;          // 启动时读宿主 Info.plist 的 UIDesignRequiresCompatibility（-1 未设置）
static int  gHookCount = 0;

static NSMutableArray<NSString *> *gDiagLines = nil;
static NSMutableArray<NSString *> *gHookedList = nil;

#pragma mark - 配置

static NSString *zvip_tabhide_key(int i) { return [NSString stringWithFormat:@"zvip_tabhide_%d", i]; }

static void zvip_load_prefs(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:@"zvip_enabled"])   gEnabled   = [d boolForKey:@"zvip_enabled"];
    if ([d objectForKey:@"zvip_hidepromo"]) gHidePromo = [d boolForKey:@"zvip_hidepromo"];
    if ([d objectForKey:@"zvip_verbose"])   gVerbose   = [d boolForKey:@"zvip_verbose"];
    if ([d objectForKey:@"zvip_diag"])      gDiag      = [d boolForKey:@"zvip_diag"];
    if ([d objectForKey:@"zvip_mediamenu"]) gMediaMenu = [d boolForKey:@"zvip_mediamenu"];
    if ([d objectForKey:@"zvip_nativebar"]) gNativeBar = [d boolForKey:@"zvip_nativebar"];
    if ([d objectForKey:@"zvip_nativefill"]) gNativeFill = [d boolForKey:@"zvip_nativefill"];
    if ([d objectForKey:@"zvip_homeglass"]) gHomeGlass = [d boolForKey:@"zvip_homeglass"];
    if ([d objectForKey:@"zvip_editzoom"])  gZVipEditZoom = [d boolForKey:@"zvip_editzoom"];
    if ([d objectForKey:@"zvip_haptics"])   gZVipHaptics = [d boolForKey:@"zvip_haptics"];
    for (int i = 0; i < 5; i++) {
        if ([d objectForKey:zvip_tabhide_key(i)]) gTabHide[i] = [d boolForKey:zvip_tabhide_key(i)];
    }
    for (int i = 0; i < 5; i++) {
        if ([d objectForKey:zvip_tophide_key(i)]) gTopHide[i] = [d boolForKey:zvip_tophide_key(i)];
    }
    if ([d objectForKey:zvip_tophide_key(5)]) gTopHideSearch = [d boolForKey:zvip_tophide_key(5)];
    // 顶栏至少留一个分段
    if (gTopHide[0] && gTopHide[1] && gTopHide[2] && gTopHide[3] && gTopHide[4]) gTopHide[2] = NO;
    // 至少保留一个可切换的 tab（⊕ 不是页面）
    if (gTabHide[0] && gTabHide[1] && gTabHide[3] && gTabHide[4]) gTabHide[0] = NO;
}

static void zvip_fill_schedule(void);

static void zvip_save_pref(NSString *key, BOOL v) {
    [[NSUserDefaults standardUserDefaults] setBool:v forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - 昵称本地修改 / 去广告

static void zvip_updateNickName(id self, SEL _cmd, NSString *name, id success, id failure) {
    @try {
        Class mgrCls = objc_getClass("XCAccountManager");
        id mgr = ((id (*)(id, SEL))objc_msgSend)((id)mgrCls, sel_registerName("sharedManager"));
        id acc = [mgr valueForKey:@"account"];
        if (acc && [name isKindOfClass:[NSString class]] && name.length) {
            @try { [acc setValue:name forKey:@"nickName"]; } @catch (id e1) {}
            if ([mgr respondsToSelector:sel_registerName("syncAccountToPreferences")]) {
                ((void (*)(id, SEL))objc_msgSend)(mgr, sel_registerName("syncAccountToPreferences"));
            }
            ZLOG("nickname -> %@", name);
        }
    } @catch (id e) {}
    if (success) ((void (^)(void))success)();
}

static IMP gOrigAdEnable = NULL;
static BOOL zvip_adEnable(id self, SEL _cmd, unsigned long long adType) {
    if (gEnabled) return NO;
    BOOL (*o)(id, SEL, unsigned long long) = (void *)gOrigAdEnable;
    return o ? o(self, _cmd, adType) : YES;
}

#pragma mark - ZYGlow 目录（日志 / 缓存）

static NSString *zvip_glow_dir(void) {
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    if (!docs) return nil;
    NSString *dir = [docs stringByAppendingPathComponent:@"ZYGlow"];
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:dir isDirectory:&isDir] || !isDir) {
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    return dir;
}

static void zvip_glow_append(NSString *line) {
    @try {
        NSString *dir = zvip_glow_dir();
        if (!dir) return;
        NSString *path = [dir stringByAppendingPathComponent:@"ZVip_log.txt"];
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:path]) [fm createFileAtPath:path contents:nil attributes:nil];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!fh) return;
        [fh seekToEndOfFile];
        NSData *d = [[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
        if (d) [fh writeData:d];
        [fh closeFile];
    } @catch (id e) {}
}

static void zvip_glow_clear(void) {
    [gDiagLines removeAllObjects];
    @try {
        NSString *dir = zvip_glow_dir();
        if (!dir) return;
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray *files = [fm contentsOfDirectoryAtPath:dir error:NULL];
        for (NSString *f in files) {
            [fm removeItemAtPath:[dir stringByAppendingPathComponent:f] error:NULL];
        }
    } @catch (id e) {}
}

#pragma mark - 诊断日志

static void zvip_dlog(NSString *s) {
    if (!gDiag) return;
    if (!gDiagLines) gDiagLines = [NSMutableArray array];
    NSString *line = [NSString stringWithFormat:@"%.3f %@", [[NSDate date] timeIntervalSince1970], s];
    [gDiagLines addObject:line];
    if (gDiagLines.count > 2000) [gDiagLines removeObjectAtIndex:0];
    zvip_glow_append(line);
    NSLog(@"[ZVIP][D] %@", s);
}

// v26 一次性状态行：v25 的 `zy nativebar install` / `plus created` / `zy compat` 只在进程里打一次，
// 但 (1) 诊断模式下网络 REQ/RESP、PAGE 很快把 500 行环形缓冲挤满，启动时的行被挤掉；
// (2) 诊断开关是启动后在面板里打开的、或点过「清空诊断日志」，这些行根本不在缓冲里；
// (3) static logged 标志在诊断关时也会被置位，之后再开诊断也不会补打。
// → 一次性行无论诊断开关都存进独立数组（不被环形缓冲挤掉、不被清空），导出时单独列出；诊断开着时同时进日志。
static NSMutableArray<NSString *> *gOnceLines = nil;
static NSMutableSet<NSString *> *gOnceKeys = nil;
static void zvip_once(NSString *key, NSString *s) {
    if (!key.length || !s) return;
    if (!gOnceKeys) { gOnceKeys = [NSMutableSet set]; gOnceLines = [NSMutableArray array]; }
    if ([gOnceKeys containsObject:key]) return;
    [gOnceKeys addObject:key];
    [gOnceLines addObject:[NSString stringWithFormat:@"%.3f %@", [[NSDate date] timeIntervalSince1970], s]];
    if (gOnceLines.count > 200) [gOnceLines removeObjectAtIndex:0];
    if (gDiag) zvip_dlog(s);
    else NSLog(@"[ZVIP][once] %@", s);
}

#pragma mark - hook 工具

static IMP zvip_hook(const char *clsname, const char *selname, IMP newimp) {
    Class cls = objc_getClass(clsname);
    if (!cls) { ZLOG("miss class %s", clsname); return NULL; }
    SEL sel = sel_registerName(selname);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) { ZLOG("miss -[%s %s]", clsname, selname); return NULL; }
    IMP old = method_setImplementation(m, newimp);
    gHookCount++;
    if (!gHookedList) gHookedList = [NSMutableArray array];
    [gHookedList addObject:[NSString stringWithFormat:@"-[%s %s]", clsname, selname]];
    ZLOG("hooked -[%s %s]", clsname, selname);
    return old;
}

#pragma mark - 固定值垫片

static long long zvip_ll_1(id self, SEL _cmd) { return 1; }
static long long zvip_ll_max(id self, SEL _cmd) { return 0x7fffffffffffffffLL; }
static BOOL zvip_B_yes(id self, SEL _cmd) { return YES; }
static BOOL zvip_B_no(id self, SEL _cmd) { return NO; }
static void zvip_v_noop(id self, SEL _cmd) {}
static id zvip_str_expire(id self, SEL _cmd) { return @"2099-12-31 23:59:59"; }
static id zvip_far_date(id self, SEL _cmd) { return [NSDate dateWithTimeIntervalSince1970:4102444799.0]; }

static IMP gOrigIsVip = NULL;
static long long zvip_isVip(id self, SEL _cmd) {
    if (gDiag) zvip_dlog(@"CALL -[XCAccount isVip]");
    if (!gEnabled) {
        long long (*o)(id, SEL) = (void *)gOrigIsVip;
        return o ? o(self, _cmd) : 0;
    }
    return 1;
}

static IMP gOrigVipPrompt = NULL;
static id zvip_vip_prompt(id self, SEL _cmd) {
    if (gHidePromo) return nil;
    id (*o)(id, SEL) = (void *)gOrigVipPrompt;
    return o ? o(self, _cmd) : nil;
}

static void zvip_checkCanUpdateNickName(id self, SEL _cmd, id success, id failure) {
    ZLOG("checkCanUpdateNickName -> success");
    if (success) ((void (^)(BOOL))success)(YES);
}


#pragma mark - 假装趣味头像（服务端不落库，本地硬顶）

static NSString *zvip_p(NSString *k) {
    return [[NSUserDefaults standardUserDefaults] stringForKey:k];
}

static IMP gOrigFunnyStatic = NULL;
static IMP gOrigFunnyAnim   = NULL;
static IMP gOrigFunnyEid    = NULL;
static IMP gOrigAvatarImageUrl = NULL;

static BOOL zvip_is_self_vipmodel(id m) {
    if (!m) return NO;
    @try {
        Class mgrCls = objc_getClass("XCAccountManager");
        if (!mgrCls) return NO;
        id mgr = ((id (*)(id, SEL))objc_msgSend)((id)mgrCls, sel_registerName("sharedManager"));
        id acc = [mgr valueForKey:@"account"];
        id vm = [acc valueForKey:@"vipModel"];
        return vm == m;
    } @catch (id e) { return NO; }
}

static BOOL zvip_is_self_account(id a) {
    if (!a) return NO;
    @try {
        Class mgrCls = objc_getClass("XCAccountManager");
        if (!mgrCls) return NO;
        id mgr = ((id (*)(id, SEL))objc_msgSend)((id)mgrCls, sel_registerName("sharedManager"));
        return [mgr valueForKey:@"account"] == a;
    } @catch (id e) { return NO; }
}

static id zvip_funny_static(id self, SEL _cmd) {
    NSString *v = zvip_p(@"zvip_funny_img");
    if (gEnabled && v.length && zvip_is_self_vipmodel(self)) return v;
    id (*o)(id, SEL) = (void *)gOrigFunnyStatic;
    return o ? o(self, _cmd) : nil;
}
static id zvip_funny_anim(id self, SEL _cmd) {
    NSString *v = zvip_p(@"zvip_funny_anim");
    if (gEnabled && v.length && zvip_is_self_vipmodel(self)) return v;
    id (*o)(id, SEL) = (void *)gOrigFunnyAnim;
    return o ? o(self, _cmd) : nil;
}
static id zvip_funny_eid(id self, SEL _cmd) {
    NSString *v = zvip_p(@"zvip_funny_eid");
    if (gEnabled && v.length && zvip_is_self_vipmodel(self)) return v;
    id (*o)(id, SEL) = (void *)gOrigFunnyEid;
    return o ? o(self, _cmd) : nil;
}
static id zvip_avatarImageUrl(id self, SEL _cmd) {
    NSString *img = zvip_p(@"zvip_funny_img");
    if (gEnabled && img.length && zvip_is_self_account(self)) {
        Class c = objc_getClass("ZYImageUrlModel");
        if (c) {
            static id cached = nil;
            static NSString *cachedUrl = nil;
            if (!cached || ![cachedUrl isEqualToString:img]) {
                id m = [[c alloc] init];
                ((void (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("setImageUrls:"), @[img]);
                cached = m; cachedUrl = img;
            }
            return cached;
        }
    }
    id (*o)(id, SEL) = (void *)gOrigAvatarImageUrl;
    return o ? o(self, _cmd) : nil;
}

#pragma mark - 假 ZYVipModel

static id zvip_fake_vip_model(void) {
    static id fake = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class mc = objc_getClass("ZYVipModel");
        if (!mc) { ZLOG("no ZYVipModel"); return; }
        id m = [[mc alloc] init];
        if (!m) return;
        if ([m respondsToSelector:sel_registerName("setStatus:")])
            ((void (*)(id, SEL, long long))objc_msgSend)(m, sel_registerName("setStatus:"), 1LL);
        if ([m respondsToSelector:sel_registerName("setDue:")])
            ((void (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("setDue:"),
                [NSDate dateWithTimeIntervalSince1970:4102444799.0]);
        if ([m respondsToSelector:sel_registerName("setExpire_str:")])
            ((void (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("setExpire_str:"), @"2099-12-31 23:59:59");
        Class jc = objc_getClass("ZYVIPJurisdictionModel");
        if (jc) {
            id j = [[jc alloc] init];
            if ([j respondsToSelector:sel_registerName("setPackage:")])
                ((void (*)(id, SEL, long long))objc_msgSend)(j, sel_registerName("setPackage:"), 0x7fffffffLL);
            if ([m respondsToSelector:sel_registerName("setJurisdictionModel:")])
                ((void (*)(id, SEL, id))objc_msgSend)(m, sel_registerName("setJurisdictionModel:"), j);
        }
        fake = m;
    });
    return fake;
}

static IMP gOrigVipModel = NULL;
static id zvip_vipModel(id self, SEL _cmd) {
    if (gDiag) zvip_dlog(@"CALL -[XCAccount vipModel]");
    if (gOrigVipModel) {
        id (*o)(id, SEL) = (void *)gOrigVipModel;
        id m = o(self, _cmd);
        if (m) return m;
    }
    return zvip_fake_vip_model();
}

#pragma mark - 诊断：网络 / 页面

static void zvip_log_response(NSData *data, NSURLResponse *resp, NSError *err);

static IMP gOrigDataTaskReq = NULL;
static id zvip_dataTaskWithRequest(id self, SEL _cmd, NSURLRequest *req, id completion) {
    if (gDiag) {
        NSString *body = @"";
        NSData *bd = [req HTTPBody];
        if (bd.length) {
            NSString *s = [[NSString alloc] initWithData:bd encoding:NSUTF8StringEncoding];
            body = s ? (s.length > 200 ? [s substringToIndex:200] : s)
                     : [NSString stringWithFormat:@"<bin %lu>", (unsigned long)bd.length];
        }
        zvip_dlog([NSString stringWithFormat:@"REQ %@ %@ body=%@", [req HTTPMethod],
                   [[req URL] absoluteString], body]);
    }
    id (*orig)(id, SEL, id, id) = (void *)gOrigDataTaskReq;
    if (gDiag && completion) {
        void (^origComp)(NSData *, NSURLResponse *, NSError *) = completion;
        void (^newComp)(NSData *, NSURLResponse *, NSError *) =
        ^(NSData *data, NSURLResponse *resp, NSError *err) {
            @try { zvip_log_response(data, resp, err); } @catch (NSException *e) {}
            origComp(data, resp, err);
        };
        return orig(self, _cmd, req, [newComp copy]);
    }
    return orig(self, _cmd, req, completion);
}

static void zvip_log_response(NSData *data, NSURLResponse *resp, NSError *err) {
    NSInteger code = -1;
    if ([resp isKindOfClass:[NSHTTPURLResponse class]]) code = [(NSHTTPURLResponse *)resp statusCode];
    NSString *body = @"";
    if (data.length) {
        NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        body = s ? (s.length > 400 ? [s substringToIndex:400] : s)
                 : [NSString stringWithFormat:@"<bin %lu>", (unsigned long)data.length];
    }
    zvip_dlog([NSString stringWithFormat:@"RESP %ld %@ err=%@ body=%@", (long)code,
               [[resp URL] absoluteString], err ? err.localizedDescription : @"", body]);
}

static void zvip_dlog_stack(NSString *tag) {
    if (!gDiag) return;
    NSArray *st = [NSThread callStackSymbols];
    NSMutableArray *keep = [NSMutableArray array];
    NSUInteger n = st.count < 25 ? st.count : 25;
    for (NSUInteger i = 0; i < n; i++) [keep addObject:st[i]];
    zvip_dlog([NSString stringWithFormat:@"STACK %@\n  %@", tag, [keep componentsJoinedByString:@"\n  "]]);
}

static BOOL zvip_name_is_interesting(NSString *nm) {
    return [nm containsString:@"Pay"] || [nm containsString:@"Vip"] || [nm containsString:@"VIP"] ||
           [nm containsString:@"Member"] || [nm containsString:@"VipCenter"] || [nm containsString:@"Privilege"];
}

static NSString *zvip_weblog_js(void);

static IMP gOrigViewDidAppear = NULL;
static void zvip_viewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (gDiag) {
        NSString *nm = [NSString stringWithUTF8String:class_getName(object_getClass(self))];
        zvip_dlog([NSString stringWithFormat:@"PAGE %@", nm]);
        if (zvip_name_is_interesting(nm)) zvip_dlog_stack([NSString stringWithFormat:@"PAGE %@", nm]);
        if ([nm rangeOfString:@"Web"].location != NSNotFound) {
            @try {
                id u = [self valueForKey:@"url"];
                if (u) zvip_dlog([NSString stringWithFormat:@"WEBVIEW URL %@", u]);
            } @catch (id e) {}
        }
        if ([nm isEqualToString:@"ZYWebViewController"]) {
            @try {
                id bv = [self valueForKey:@"bridgeWebView"];
                id wk = [bv valueForKey:@"wkWebView"];
                if (wk) {
                    for (int i = 0; i < 3; i++) {
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((i * 4 + 3) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            @try {
                                void (*ev)(id, SEL, NSString *, void (^)(id, NSError *)) = (void *)objc_msgSend;
                                ev(wk, sel_registerName("evaluateJavaScript:completionHandler:"), zvip_weblog_js(), ^(id r, NSError *e) {
                                    if (gDiag) zvip_dlog([NSString stringWithFormat:@"WEBLOG %@ | %@", r, e ? e.localizedDescription : @"ok"]);
                                    if ([r isKindOfClass:[NSString class]]) {
                                        NSData *rd = [(NSString *)r dataUsingEncoding:NSUTF8StringEncoding];
                                        id obj = rd ? [NSJSONSerialization JSONObjectWithData:rd options:0 error:NULL] : nil;
                                        if ([obj isKindOfClass:[NSDictionary class]]) {
                                            id dyn = ((NSDictionary *)obj)[@"dyn"];
                                            if ([dyn isKindOfClass:[NSDictionary class]] && [dyn[@"img"] length]) {
                                                NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
                                                NSString *eid = [NSString stringWithFormat:@"%@", dyn[@"eid"] ?: @""];
                                                NSString *img = [NSString stringWithFormat:@"%@", dyn[@"img"] ?: @""];
                                                NSString *anim = [NSString stringWithFormat:@"%@", dyn[@"anim"] ?: @""];
                                                if (![ud stringForKey:@"zvip_funny_eid"] || ![[ud stringForKey:@"zvip_funny_eid"] isEqualToString:eid]) {
                                                    [ud setObject:eid forKey:@"zvip_funny_eid"];
                                                    [ud setObject:img forKey:@"zvip_funny_img"];
                                                    [ud setObject:anim forKey:@"zvip_funny_anim"];
                                                    [ud synchronize];
                                                    zvip_dlog([NSString stringWithFormat:@"DYN saved eid=%@ img=%@", eid, img]);
                                                }
                                            }
                                        }
                                    }
                                });
                            } @catch (id e2) {}
                        });
                    }
                }
            } @catch (id e) {}
        }
    }
    void (*o)(id, SEL, BOOL) = (void *)gOrigViewDidAppear;
    if (o) o(self, _cmd, animated);
    if (gNativeBar && gNativeFill) zvip_fill_schedule();
}

static IMP gOrigPresent = NULL;
static void zvip_presentVC(id self, SEL _cmd, UIViewController *vc, BOOL anim, id comp) {
    if (gDiag && vc) {
        NSString *nm = [NSString stringWithUTF8String:class_getName(object_getClass(vc))];
        zvip_dlog([NSString stringWithFormat:@"PRESENT %@", nm]);
        if (zvip_name_is_interesting(nm)) zvip_dlog_stack([NSString stringWithFormat:@"PRESENT %@", nm]);
    }
    void (*o)(id, SEL, UIViewController *, BOOL, id) = (void *)gOrigPresent;
    if (o) o(self, _cmd, vc, anim, comp);
}


static IMP gOrigPush = NULL;
static void zvip_pushVC(id self, SEL _cmd, UIViewController *vc, BOOL anim) {
    if (gDiag && vc) {
        NSString *nm = [NSString stringWithUTF8String:class_getName(object_getClass(vc))];
        zvip_dlog([NSString stringWithFormat:@"PUSH %@", nm]);
        if (zvip_name_is_interesting(nm)) zvip_dlog_stack([NSString stringWithFormat:@"PUSH %@", nm]);
    }
    void (*o)(id, SEL, UIViewController *, BOOL) = (void *)gOrigPush;
    if (o) o(self, _cmd, vc, anim);
}

static IMP gOrigTranslateToVip = NULL;
static void zvip_translateToVip(id self, SEL _cmd) {
    if (gDiag) { zvip_dlog(@"CALL translateToVip"); zvip_dlog_stack(@"translateToVip"); }
    void (*o)(id, SEL) = (void *)gOrigTranslateToVip;
    if (o) o(self, _cmd);
}


#pragma mark - H5 页解锁（个性图标等 WKWebView 页）

static NSString *zvip_web_js(void) {
    return
           @"(function(){\n"
           @"if (window.__zvipPatched) return; window.__zvipPatched = 1;\n"
           @"var TS = 4102444800;\n"
           @"var LG = []; window.__zvipLog = LG;\n"
           @"function zlog(x){ try { if (LG.length < 400) { LG.push(String(x).slice(0, 400)); } } catch(e){} }\n"
           @"var pk = ['package','avatar_deco','review_bubble_eid','dynamic_avatar','skin','background','danmaku','floating_deco'];\n"
           @"var vk = ['is_vip','isVip','is_member','isMember','has_membership','hasMembership','vip_status','member_status'];\n"
           @"function pp(p){ if (!p || typeof p !== 'object') return; for (var i=0;i<pk.length;i++){ try{ p[pk[i]] = TS; }catch(e){} } try{ p.avatarDeco = TS; p.dynamicAvatar = TS; p.background = TS; p.danmaku = TS; p.floatingDeco = TS; p.skin = TS; p.reviewBubbleEid = TS; p.package = TS; }catch(e){} }\n"
           @"function fix(o, d){\n"
           @"  if (!o || typeof o !== 'object' || d > 6) return o;\n"
           @"  try {\n"
           @"    if (o.priv_info && typeof o.priv_info === 'object') pp(o.priv_info);\n"
           @"    if (o.privInfo && typeof o.privInfo === 'object') pp(o.privInfo);\n"
           @"    if (o.memberinfo && o.memberinfo.privInfo) pp(o.memberinfo.privInfo);\n"
           @"    if (o.memberinfo && o.memberinfo.priv_info) pp(o.memberinfo.priv_info);\n"
           @"    if (o.roles && typeof o.roles === 'object') { try { o.roles.diyAvatar = 1; o.roles.diy_avatar = 1; } catch(e){} }\n"
           @"    for (var i=0;i<vk.length;i++){ var k=vk[i]; if (o[k]===0||o[k]===false||o[k]==='0'||o[k]==='false'){ o[k] = (typeof o[k]==='number')?1:((typeof o[k]==='boolean')?true:'1'); } }\n"
           @"    for (var x in o){ if (Object.prototype.hasOwnProperty.call(o,x)) fix(o[x], d+1); }\n"
           @"  } catch(e){}\n"
           @"  return o;\n"
           @"}\n"
           @"var jp = JSON.parse;\n"
           @"JSON.parse = function(){ var o = jp.apply(JSON, arguments); return fix(o, 0); };\n"
           @"var X = XMLHttpRequest.prototype;\n"
           @"var oo = X.open; X.open = function(m, u){ try{ this.__zu = String(u); zlog('XHR ' + m + ' ' + u); }catch(e){} return oo.apply(this, arguments); };\n"
           @"var os = X.send; X.send = function(b){\n"
           @"  try {\n"
           @"    if (this.__zu && this.__zu.indexOf('set_dy_avatar') >= 0) {\n"
           @"      var bs = typeof b === 'string' ? b : '';\n"
           @"      var em = /(?:^|&)eid=([^&]*)/.exec(bs);\n"
           @"      if (!em && bs) { try { var oj = jp.call(JSON, bs); if (oj && oj.eid) { window.__zvipDynEid = String(oj.eid); } } catch(e){} }\n"
           @"      if (em) { window.__zvipDynEid = decodeURIComponent(em[1]); }\n"
           @"      zlog('SET_DY b=' + bs.slice(0, 200) + ' eid=' + (window.__zvipDynEid || ''));\n"
           @"    }\n"
           @"  } catch(e){}\n"
           @"  return os.apply(this, arguments);\n"
           @"};\n"
           @"var dt = Object.getOwnPropertyDescriptor(X, 'responseText');\n"
           @"if (dt && dt.get) Object.defineProperty(X, 'responseText', { get: function(){\n"
           @"  var t = dt.get.call(this); window.__zvipLastRaw = t;\n"
           @"  if (typeof t === 'string' && t.length > 2 && (t.charAt(0) === '{' || t.charAt(0) === '[')) {\n"
           @"    try { var o2 = fix(jp.call(JSON, t), 0); zlog('XR RSP ' + String(t).slice(0, 260)); return JSON.stringify(o2); } catch(e){}\n"
           @"  }\n"
           @"  return t;\n"
           @"}});\n"
           @"var dr = Object.getOwnPropertyDescriptor(X, 'response');\n"
           @"if (dr && dr.get) Object.defineProperty(X, 'response', { get: function(){ var r = dr.get.call(this); if (r && typeof r === 'object') { try { fix(r, 0); } catch(e){} } return r; }});\n"
           @"if (window.fetch) { var of = window.fetch; window.fetch = function(u){\n"
           @"  try{ zlog('FETCH ' + (typeof u === 'string' ? u : (u && u.url) || '')); }catch(e){}\n"
           @"  return of.apply(window, arguments).then(function(res){\n"
           @"    try { var oj = res.json; if (oj) res.json = function(){ return oj.call(res).then(function(j){ return fix(j, 0); }); }; var otx = res.text; if (otx) res.text = function(){ return otx.call(res).then(function(t){ window.__zvipLastRaw = t; try { return JSON.stringify(fix(jp.call(JSON, t), 0)); } catch(e){ return t; } }); }; } catch(e){}\n"
           @"    return res; });\n"
           @"};}\n"
           @"try { if (window.APP_INITIAL_STATE) window.APP_INITIAL_STATE = fix(window.APP_INITIAL_STATE, 0); } catch(e){}\n"
           @"try {\n"
           @"  var _v = window.APP_INITIAL_STATE;\n"
           @"  var _d = Object.getOwnPropertyDescriptor(window, 'APP_INITIAL_STATE');\n"
           @"  if (!_d || _d.configurable) Object.defineProperty(window, 'APP_INITIAL_STATE', { configurable: true, get: function(){ return _v; }, set: function(v){ _v = fix(v, 0); } });\n"
           @"} catch(e){}\n"
           @"function pickDyn(){ try { var st = window.store; if (!st || !st.getState) return; var s = st.getState(); var vv = (s && s.vip) || {}; var l = (vv.funnyAvatars && vv.funnyAvatars.list) || (s && s.funnyAvatars && s.funnyAvatars.list); if (!l || !window.__zvipDynEid) return; for (var i=0;i<l.length;i++){ var it=l[i]; if (it && it.eid === window.__zvipDynEid) { window.__zvipDynInfo = { eid: String(it.eid), img: (it.preview && it.preview[0]) || it.cover || it.url || '', anim: it.resourceUrl || it.url || '' }; zlog('DYNINFO ' + JSON.stringify(window.__zvipDynInfo)); return; } } } catch(e){} }\n"
           @"function pjz(t, tag){ try { var j = JSON.parse(t); var d = (j && j.data) || j || {}; if (tag === 'gif') { var vi = (d.vipinfos || [])[0] || {}; zlog('PROBE gif dynamic_avatar=[' + (vi.dynamic_avatar || '') + '] avatar_deco=[' + (vi.avatar_deco || '') + ']'); } var dc = (d.debris_cnt !== undefined) ? d.debris_cnt : d.debrisCnt; if (tag === 'market') { zlog('PROBE market debris_cnt=' + dc + ' keys=' + Object.keys(d).join(',') + ' products=' + (d.products || []).map(function(p){ return p.id + ':' + p.name + ':' + p.cost; }).join(',')); } else if (tag === 'task') { zlog('PROBE task debris_cnt=' + dc + ' products=' + (d.products || []).map(function(p){ return p.id + ':' + p.name + ':' + p.cost; }).join(',')); } else if (tag === 'byzyid') { zlog('PROBE byzyid vip_avatar=' + JSON.stringify(d.vip_avatar) + ' dynamicAvatar=[' + JSON.stringify(d.dynamicAvatar) + '] avatar_urls=' + JSON.stringify(d.avatar_urls).slice(0,160)); } else if (tag === 'taskinfo') { zlog('PROBE taskinfo keys=' + Object.keys(d).join(',') + ' | ' + String(t).slice(0, 400)); } else { zlog('PROBE ' + tag + ' ' + String(t).slice(0, 300)); } } catch(e){ zlog('PROBE ' + tag + ' ' + String(t).slice(0, 300)); } }\n"
           @"function zprobe(){ try { if (window.__zvipProbed) return; window.__zvipProbed = 1; var st = window.store && window.store.getState && window.store.getState(); var dev = (st && st.deviceinfo) || {}; var mid = dev.h_m; if (!mid) { zlog('PROBE no mid'); return; } var zyid = ''; try { zyid = st.vip.profile.memberinfo.zyid || ''; } catch(e){} var base = 'https://h5.izuiyou.com/planck/vip'; function post(pth, data, tag){ try { fetch(base + pth, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) }).then(function(r){ return r.text(); }).then(function(t){ pjz(t, tag); }).catch(function(e){ zlog('PROBE ' + tag + ' ERR ' + e); }); } catch(e){} } post('/vas/httpapi/get_user_vas_gif', Object.assign({}, dev, { mids: [mid] }), 'gif'); post('/vas/httpapi/get_market_list', Object.assign({}, dev), 'market'); post('/vas/httpapi/get_user_info_by_zyid', { zyid: zyid }, 'byzyid'); post('/vas/task/get_products_list', Object.assign({}, dev), 'task'); post('/vas/task/get_tasks_list', Object.assign({}, dev), 'tasks'); post('/vas/task/get_user_task_info', Object.assign({}, dev), 'taskinfo'); post('/vas/task/get_common_award', Object.assign({}, dev), 'award'); post('/vas/task/get_user_turntable_cnt', Object.assign({}, dev), 'drawcnt'); post('/vas/task/get_turntable_danmaku', Object.assign({}, dev), 'drawlist'); post('/vas/httpapi/exchange_vip_days', Object.assign({}, dev, { productId: 4001, days: 3650, duration: 3650 }), 'xvip'); setTimeout(function(){ try { fetch(base + '/vas/httpapi/get_user_info', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(Object.assign({}, dev, { mids: [mid] })) }).then(function(r){ return r.text(); }).then(function(t){ var raw = window.__zvipLastRaw || t; var q = String.fromCharCode(34); var key = q + 'package' + q + ':'; var idx = raw.indexOf(key); var val = idx >= 0 ? parseInt(raw.slice(idx + key.length), 10) : -1; zlog('PROBE vipcheck package=' + val + ' rawlen=' + raw.length); }).catch(function(e){ zlog('PROBE vipcheck ERR ' + e); }); } catch(e){} }, 1500); } catch(e){} }\n"
           @"var probeIv = setInterval(function(){ try { if (window.__zvipDynEid && !window.__zvipProbed) zprobe(); } catch(e){} }, 1000);\n"
           @"var pickIv = setInterval(function(){ try { if (window.__zvipDynEid && !window.__zvipDynInfo) pickDyn(); else if (window.__zvipDynInfo) clearInterval(pickIv); } catch(e){} }, 400);\n"
           @"var tries = 0;\n"
           @"var iv = setInterval(function(){\n"
           @"  tries++;\n"
           @"  try {\n"
           @"    var st = window.store;\n"
           @"    if (st && st.getState && !st.__zvipHooked) {\n"
           @"      st.__zvipHooked = 1;\n"
           @"      var gs = st.getState;\n"
           @"      try { var s0 = gs.call(st); zlog('STORE init ok'); } catch(e){}\n"
           @"      st.getState = function(){\n"
           @"        var s = gs.apply(st, arguments);\n"
           @"        try {\n"
           @"          fix(s, 0);\n"
           @"          var vip = (s && s.vip) || {}; var prof = vip.profile || {};\n"
           @"          var np = Object.assign({}, prof, { privInfo: Object.assign({}, prof.privInfo || {}) });\n"
           @"          if (window.__zvipDynEid) { np.dynamicAvatar = window.__zvipDynEid; }\n"
           @"          return Object.assign({}, s, { vip: Object.assign({}, vip, { profile: np }) });\n"
           @"        } catch(e){}\n"
           @"        return s;\n"
           @"      };\n"
           @"      zlog('STORE hooked');\n"
           @"      setTimeout(function(){ try { st.dispatch({ type: '@@ZVIP_SYNC' }); zlog('STORE dispatched'); } catch(e){} }, 300);\n"
           @"      setInterval(function(){ try { if (window.__zvipDynEid && !window.__zvipDynInfo) pickDyn(); st.dispatch({ type: '@@ZVIP_SYNC' }); } catch(e){} }, 1500);\n"
           @"    }\n"
           @"    if (tries > 100) clearInterval(iv);\n"
           @"  } catch(e){}\n"
           @"}, 300);\n"
           @"})();\n"
    ;
}


static NSString *zvip_weblog_js(void) {
    return @"JSON.stringify({hooked:(window.store&&window.store.__zvipHooked)||0,dyn:(window.__zvipDynInfo||null),log:(window.__zvipLog||null)})";
}

static IMP gOrigAddUserScript = NULL;
static IMP gOrigWKLoad = NULL;

static void zvip_ucc_add_script(id ucc) {
    if (!ucc) return;
    static char key;
    if (objc_getAssociatedObject(ucc, &key)) return;
    objc_setAssociatedObject(ucc, &key, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id cls = NSClassFromString(@"WKUserScript");
    if (!cls) return;
    id (*initFn)(id, SEL, NSString *, NSInteger, BOOL) = (void *)objc_msgSend;
    id s = initFn([cls alloc],
                  sel_registerName("initWithSource:injectionTime:forMainFrameOnly:"),
                  zvip_web_js(), 0, NO);
    if (!s) return;
    void (*addFn)(id, SEL, id) = (void *)objc_msgSend;
    addFn(ucc, sel_registerName("addUserScript:"), s);
    zvip_dlog(@"WKWEB script added");
}

static void zvip_addUserScript(id self, SEL _cmd, id script) {
    void (*o)(id, SEL, id) = (void *)gOrigAddUserScript;
    if (o) o(self, _cmd, script);
    if (gEnabled) zvip_ucc_add_script(self);
}

static void zvip_wkLoadRequest(id self, SEL _cmd, id req) {
    void (*o)(id, SEL, id) = (void *)gOrigWKLoad;
    if (gEnabled) {
        @try {
            id cfg = [self valueForKey:@"configuration"];
            id ucc = [cfg valueForKey:@"userContentController"];
            zvip_ucc_add_script(ucc);
        } @catch (id e) {}
    }
    if (o) o(self, _cmd, req);
}

#pragma mark - Flutter 会员页解锁：改 ZYOFMCHttp 的返回 JSON（priv_info.package）

static NSDictionary *zvip_priv_info_dict(void) {
    static NSDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        long long ts = 4102444800LL;   // 2100-01-01
        d = @{ @"avatar_deco": @(ts), @"review_bubble_eid": @(ts), @"dynamic_avatar": @(ts),
               @"skin": @(ts), @"package": @(ts), @"background": @(ts),
               @"danmaku": @(ts), @"floating_deco": @(ts) };
    });
    return d;
}

static void zvip_walk_json(id obj, int depth) {
    if (depth > 8 || !obj) return;
    if ([obj isKindOfClass:[NSMutableDictionary class]]) {
        NSMutableDictionary *d = (NSMutableDictionary *)obj;
        id priv = d[@"priv_info"];
        if ([priv isKindOfClass:[NSMutableDictionary class]]) {
            [(NSMutableDictionary *)priv addEntriesFromDictionary:zvip_priv_info_dict()];
            zvip_dlog(@"FLUTTER priv_info injected (merge)");
        } else if (d[@"memberinfo"] || d[@"sign_status"]) {
            d[@"priv_info"] = [zvip_priv_info_dict() mutableCopy];
            zvip_dlog(@"FLUTTER priv_info injected (new)");
        }
        for (id k in [[d allKeys] copy]) zvip_walk_json(d[k], depth + 1);
    } else if ([obj isKindOfClass:[NSMutableArray class]]) {
        for (id v in (NSArray *)obj) zvip_walk_json(v, depth + 1);
    }
}

static id zvip_fix_flutter_result(id r) {
    if (!gEnabled || !r) return r;
    if ([r isKindOfClass:[NSString class]]) {
        NSData *data = [(NSString *)r dataUsingEncoding:NSUTF8StringEncoding];
        if (!data) return r;
        id obj = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
        if (!obj) return r;
        zvip_walk_json(obj, 0);
        NSData *out = [NSJSONSerialization dataWithJSONObject:obj options:0 error:NULL];
        if (!out) return r;
        NSString *s = [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding];
        return s ?: r;
    }
    if ([r isKindOfClass:[NSMutableDictionary class]] || [r isKindOfClass:[NSMutableArray class]]) {
        zvip_walk_json(r, 0);
    }
    return r;
}

static IMP gOrigHttpPost = NULL, gOrigHttpGet = NULL, gOrigHttpPostPath = NULL, gOrigHttpGetPath = NULL;

static void zvip_http_common(id self, SEL _cmd, id args, id completion, IMP orig) {
    void (*o)(id, SEL, id, id) = (void *)orig;
    if (!o) return;
    if (!completion) { o(self, _cmd, args, completion); return; }
    void (^cb)(id) = completion;
    void (^wrap)(id) = ^(id r) { cb(zvip_fix_flutter_result(r)); };
    o(self, _cmd, args, [wrap copy]);
}

static void zvip_http_post(id s, SEL c, id a, id r)     { zvip_http_common(s, c, a, r, gOrigHttpPost); }
static void zvip_http_get(id s, SEL c, id a, id r)      { zvip_http_common(s, c, a, r, gOrigHttpGet); }
static void zvip_http_postPath(id s, SEL c, id a, id r) { zvip_http_common(s, c, a, r, gOrigHttpPostPath); }
static void zvip_http_getPath(id s, SEL c, id a, id r)  { zvip_http_common(s, c, a, r, gOrigHttpGetPath); }

#pragma mark - 设置面板（双指长按空白处呼出）

static UIWindow *gPanelWin = nil;
static void zvip_tab_refresh(void);

static void zvip_do_export(UIViewController *presenter) {
    NSMutableString *s = [NSMutableString string];
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    UIDevice *dev = [UIDevice currentDevice];
    [s appendFormat:@"==== ZVIP %@ 诊断报告 ====\n", ZVIP_VERSION];
    [s appendFormat:@"时间: %@\n", [NSDate date]];
    [s appendFormat:@"设备: %@ %@\n", dev.name, dev.model];
    [s appendFormat:@"系统: %@ %@\n", dev.systemName, dev.systemVersion];
    [s appendFormat:@"App: %@ %@ (%@)\n",
        info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"],
        info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"]];
    [s appendFormat:@"bundle: %@\n", [[NSBundle mainBundle] bundleIdentifier]];
    [s appendFormat:@"开关: enabled=%d hidepromo=%d verbose=%d diag=%d mediamenu=%d nativebar=%d tabhide=%d%d%d%d%d\n",
        gEnabled, gHidePromo, gVerbose, gDiag, gMediaMenu, gNativeBar,
        gTabHide[0], gTabHide[1], gTabHide[2], gTabHide[3], gTabHide[4]];
    [s appendFormat:@"glass: UIGlassEffect=%@ UIDesignRequiresCompatibility=%ld(-1未设置)\n",
        NSClassFromString(@"UIGlassEffect") ? @"yes" : @"no(blur)", (long)gCompatOrig];
    [s appendFormat:@"v26: nativefill=%d homeglass=%d editzoom=%d haptics=%d\n", gNativeFill, gHomeGlass, gZVipEditZoom, gZVipHaptics];
    [s appendFormat:@"v28: tophide=%d%d%d%d%d search=%d\n", gTopHide[0], gTopHide[1], gTopHide[2], gTopHide[3], gTopHide[4], gTopHideSearch];
    [s appendFormat:@"\n---- 一次性状态 (%lu) ----\n", (unsigned long)gOnceLines.count];
    for (NSString *l in gOnceLines) [s appendFormat:@"%@\n", l];
    [s appendFormat:@"\n---- Hooks (%lu) ----\n", (unsigned long)gHookedList.count];
    for (NSString *h in gHookedList) [s appendFormat:@"%@\n", h];
    [s appendFormat:@"\n---- 诊断日志 (%lu) ----\n", (unsigned long)gDiagLines.count];
    for (NSString *l in gDiagLines) [s appendFormat:@"%@\n", l];
    [s appendString:@"==== END ====\n"];

    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"yyyyMMdd_HHmmss";
    NSString *name = [NSString stringWithFormat:@"ZVIP_diag_%@.txt", [f stringFromDate:[NSDate date]]];
    NSURL *dir = [[NSURL fileURLWithPath:zvip_glow_dir()] URLByAppendingPathComponent:name];
    [s writeToURL:dir atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [UIPasteboard generalPasteboard].string = s;

    UIAlertController *al = [UIAlertController alertControllerWithTitle:@"诊断报告已导出"
        message:[NSString stringWithFormat:@"已复制到剪贴板。\n%@\n%lu 字符", dir.path, (unsigned long)s.length]
        preferredStyle:UIAlertControllerStyleAlert];
    [al addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [presenter presentViewController:al animated:YES completion:nil];
}

// v24：NSString 字面量（v23 用 %s 拼 UTF-8 C 字符串，被按 MacRoman 解码成「ÈúÄÄè≥」）
static NSString *zvip_tab_title(int i) {
    switch (i) {
        case 0: return @"最右";
        case 1: return @"右友";
        case 2: return @"发布";
        case 3: return @"消息";
        default: return @"我的";
    }
}

// 行：@{ t:标题, s:SF 符号, c:图标底色, k:偏好键, p:NSValue(BOOL*), a:动作块, d:说明 }
@interface ZVIPPanelVC : UIViewController
@property (nonatomic, strong) UIView *dim;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) NSArray<NSDictionary *> *sections;
@end

@implementation ZVIPPanelVC

- (NSArray *)makeSections {
    __weak typeof(self) ws = self;
    NSMutableArray *ui = [NSMutableArray array];
    [ui addObject:@{ @"t": @"原生玻璃底栏", @"s": @"capsule.fill", @"c": [UIColor systemIndigoColor], @"k": @"zvip_nativebar",
                     @"p": [NSValue valueWithPointer:&gNativeBar], @"d": @"系统 UITabBar（iOS 26 液态玻璃）+ 独立 ⊕；下面的隐藏项只在此模式生效" }];
    [ui addObject:@{ @"t": @"底栏下铺满内容", @"s": @"rectangle.bottomthird.inset.filled", @"c": [UIColor systemIndigoColor], @"k": @"zvip_nativefill",
                     @"p": [NSValue valueWithPointer:&gNativeFill], @"d": @"原生底栏模式下页面延伸到屏幕底，列表底部留出栏高" }];
    [ui addObject:@{ @"t": @"首页顶栏玻璃", @"s": @"capsule.portrait", @"c": [UIColor systemBlueColor], @"k": @"zvip_homeglass",
                     @"p": [NSValue valueWithPointer:&gHomeGlass], @"d": @"系统 UIToolbar 承载分段 + 搜索（iOS 26 液态玻璃），内容铺到顶；下面的隐藏项只在此开关开时生效" }];
    for (int i = 0; i < 6; i++) {
        BOOL *tp = i < 5 ? &gTopHide[i] : &gTopHideSearch;
        [ui addObject:@{ @"t": [NSString stringWithFormat:@"顶栏隐藏「%@」", i < 5 ? zvip_top_name(i) : @"搜索"],
                         @"s": i < 5 ? @"rectangle.split.3x1" : @"magnifyingglass", @"c": [UIColor systemTealColor],
                         @"k": zvip_tophide_key(i), @"p": [NSValue valueWithPointer:tp], @"top": @(i) }];
    }
    NSArray *tabSyms = @[@"house.fill", @"person.2.fill", @"plus.circle.fill", @"bubble.left.fill", @"person.crop.circle.fill"];
    for (int i = 0; i < 5; i++) {
        [ui addObject:@{ @"t": [NSString stringWithFormat:@"隐藏「%@」", zvip_tab_title(i)], @"s": tabSyms[i],
                         @"c": [UIColor systemTealColor], @"k": zvip_tabhide_key(i),
                         @"p": [NSValue valueWithPointer:&gTabHide[i]], @"tab": @(i) }];
    }
    NSInteger cf = gCompatOrig == -2 ? ZVipHostCompatFlag() : gCompatOrig;
    [ui addObject:@{ @"t": cf == 1 ? @"兼容模式：开（玻璃会变成模糊，需删 Info.plist 键）"
                                   : (cf == 0 ? @"兼容模式：关" : @"兼容模式：关（Info.plist 未设置）"),
                     @"s": @"sparkles", @"c": cf == 1 ? [UIColor systemOrangeColor] : [UIColor systemPurpleColor], @"info": @YES }];
    return @[
        @{ @"h": @"会员", @"rows": @[
            @{ @"t": @"会员状态", @"s": @"crown.fill", @"c": [UIColor systemOrangeColor], @"k": @"zvip_enabled",
               @"p": [NSValue valueWithPointer:&gEnabled] },
            @{ @"t": @"隐藏开通横幅", @"s": @"eye.slash.fill", @"c": [UIColor systemPinkColor], @"k": @"zvip_hidepromo",
               @"p": [NSValue valueWithPointer:&gHidePromo] },
            @{ @"t": @"清除假头像（恢复原头像）", @"s": @"person.crop.circle.badge.xmark", @"c": [UIColor systemGrayColor],
               @"a": ^{
                   NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
                   [ud removeObjectForKey:@"zvip_funny_eid"];
                   [ud removeObjectForKey:@"zvip_funny_img"];
                   [ud removeObjectForKey:@"zvip_funny_anim"];
                   [ud synchronize];
                   ZVipToast(@"已清除");
               } } ] },
        @{ @"h": @"界面", @"rows": ui },
        @{ @"h": @"手势与编辑", @"rows": @[
            @{ @"t": @"双指长按图片/视频菜单", @"s": @"hand.tap.fill", @"c": [UIColor systemBlueColor], @"k": @"zvip_mediamenu",
               @"p": [NSValue valueWithPointer:&gMediaMenu], @"d": @"关闭后双指长按任何位置都打开本面板" },
            @{ @"t": @"编辑器双指缩放", @"s": @"plus.magnifyingglass", @"c": [UIColor systemTealColor], @"k": @"zvip_editzoom",
               @"p": [NSValue valueWithPointer:&gZVipEditZoom], @"d": @"双指捏合 1–5 倍、双指平移、双击复原" },
            @{ @"t": @"复制/保存震动反馈", @"s": @"iphone.radiowaves.left.and.right", @"c": [UIColor systemPinkColor], @"k": @"zvip_haptics",
               @"p": [NSValue valueWithPointer:&gZVipHaptics] } ] },
        @{ @"h": @"诊断", @"rows": @[
            @{ @"t": @"诊断模式", @"s": @"waveform.path.ecg", @"c": [UIColor systemGreenColor], @"k": @"zvip_diag",
               @"p": [NSValue valueWithPointer:&gDiag] },
            @{ @"t": @"NSLog 输出", @"s": @"terminal.fill", @"c": [UIColor darkGrayColor], @"k": @"zvip_verbose",
               @"p": [NSValue valueWithPointer:&gVerbose] },
            @{ @"t": @"导出诊断报告", @"s": @"doc.text.fill", @"c": [UIColor systemBlueColor],
               @"a": ^{ zvip_do_export(ws); } },
            @{ @"t": @"清空诊断日志", @"s": @"trash.fill", @"c": [UIColor systemRedColor],
               @"a": ^{ zvip_glow_clear(); ZVipToast(@"已清空"); } } ] },
    ];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.dim = [[UIView alloc] initWithFrame:self.view.bounds];
    self.dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.32];
    self.dim.alpha = 0;
    [self.dim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
    [self.view addSubview:self.dim];
    self.sections = [self makeSections];
    [self build];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0.4 options:0 animations:^{
        self.dim.alpha = 1;
        self.card.alpha = 1;
        self.card.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)close {
    [UIView animateWithDuration:0.2 animations:^{
        self.dim.alpha = 0;
        self.card.alpha = 0;
        self.card.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL f) {
        gPanelWin.hidden = YES;
        gPanelWin = nil;
    }];
}

- (void)build {
    CGSize S = [UIScreen mainScreen].bounds.size;
    CGFloat cw = MIN(S.width - 32, 420);
    CGFloat rowH = 50;
    CGFloat contentH = 0;
    for (NSDictionary *sec in self.sections) contentH += 34 + [sec[@"rows"] count] * rowH + 6;
    contentH += 12;
    CGFloat headH = 76;
    CGFloat ch = MIN(headH + contentH, S.height * 0.82);
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((S.width - cw) / 2, (S.height - ch) / 2, cw, ch)];
    card.layer.shadowColor = [UIColor blackColor].CGColor;
    card.layer.shadowOpacity = 0.25;
    card.layer.shadowRadius = 30;
    card.layer.shadowOffset = CGSizeMake(0, 12);
    UIVisualEffectView *g = ZVipMakeGlass(34, NO);
    g.frame = card.bounds;
    [card addSubview:g];
    UIView *cv = g.contentView;

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(24, 20, cw - 100, 28)];
    t.text = @"ZYGlow";
    t.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    t.textColor = [UIColor labelColor];
    [cv addSubview:t];
    UILabel *st = [[UILabel alloc] initWithFrame:CGRectMake(24, 48, cw - 100, 16)];
    st.text = [NSString stringWithFormat:@"最右会员 · 本地版 · %@", ZVIP_VERSION];
    st.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    st.textColor = [UIColor secondaryLabelColor];
    [cv addSubview:st];
    UIButton *x = [UIButton buttonWithType:UIButtonTypeSystem];
    x.frame = CGRectMake(cw - 54, 18, 36, 36);
    x.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.18];
    x.layer.cornerRadius = 18;
    [x setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:
                 [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]]
       forState:UIControlStateNormal];
    x.tintColor = [UIColor labelColor];
    [x addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [cv addSubview:x];

    UIScrollView *sc = [[UIScrollView alloc] initWithFrame:CGRectMake(0, headH, cw, ch - headH)];
    sc.showsVerticalScrollIndicator = NO;
    sc.alwaysBounceVertical = YES;
    // 玻璃不再裁剪子视图 → 滚动区自己按卡片底部圆角裁
    sc.layer.cornerRadius = 34;
    sc.layer.cornerCurve = kCACornerCurveContinuous;
    sc.layer.maskedCorners = kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    [cv addSubview:sc];
    self.scroll = sc;
    CGFloat y = 0;
    for (NSUInteger si = 0; si < self.sections.count; si++) {
        NSDictionary *sec = self.sections[si];
        UILabel *h = [[UILabel alloc] initWithFrame:CGRectMake(30, y + 10, cw - 60, 18)];
        h.text = sec[@"h"];
        h.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        h.textColor = [UIColor secondaryLabelColor];
        [sc addSubview:h];
        y += 34;
        NSArray *rows = sec[@"rows"];
        UIView *grp = [[UIView alloc] initWithFrame:CGRectMake(14, y, cw - 28, rows.count * rowH)];
        grp.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1 alpha:0.06]
                                                                      : [UIColor colorWithWhite:1 alpha:0.16];
        }];
        grp.layer.cornerRadius = 20;
        grp.layer.cornerCurve = kCACornerCurveContinuous;
        grp.clipsToBounds = YES;
        [sc addSubview:grp];
        for (NSUInteger ri = 0; ri < rows.count; ri++) {
            [grp addSubview:[self rowView:rows[ri] frame:CGRectMake(0, ri * rowH, grp.bounds.size.width, rowH)
                                      tag:(NSInteger)(1000 + si * 100 + ri) last:ri + 1 == rows.count]];
        }
        y += rows.count * rowH + 6;
    }
    sc.contentSize = CGSizeMake(cw, y + 12);
    [self.view addSubview:card];
    self.card = card;
    card.alpha = 0;
    card.transform = CGAffineTransformMakeScale(0.9, 0.9);
}

- (UIView *)rowView:(NSDictionary *)r frame:(CGRect)f tag:(NSInteger)tag last:(BOOL)last {
    UIView *row = [[UIView alloc] initWithFrame:f];
    row.tag = tag;
    UIView *ic = [[UIView alloc] initWithFrame:CGRectMake(14, (f.size.height - 30) / 2, 30, 30)];
    ic.backgroundColor = r[@"c"] ?: [UIColor systemGrayColor];
    ic.layer.cornerRadius = 8; ic.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectInset(ic.bounds, 6, 6)];
    iv.image = [UIImage systemImageNamed:r[@"s"]];
    iv.tintColor = [UIColor whiteColor];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    [ic addSubview:iv];
    [row addSubview:ic];
    BOOL isSwitch = r[@"p"] != nil;
    BOOL isInfo = r[@"info"] != nil;   // v25：只读状态行（无开关、无箭头）
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(56, 0, f.size.width - 56 - (isSwitch ? 72 : (isInfo ? 14 : 36)), f.size.height)];
    l.text = r[@"t"];
    l.font = [UIFont systemFontOfSize:isInfo ? 14 : 16];
    if (isInfo) { l.numberOfLines = 2; l.textColor = [UIColor secondaryLabelColor]; }
    if (!isInfo) l.textColor = [UIColor labelColor];
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.8;
    [row addSubview:l];
    if (isSwitch) {
        UISwitch *sw = [UISwitch new];
        BOOL *p = (BOOL *)[r[@"p"] pointerValue];
        sw.on = *p;
        sw.onTintColor = [UIColor systemGreenColor];
        CGSize ss = sw.intrinsicContentSize;
        sw.frame = CGRectMake(f.size.width - 14 - ss.width, (f.size.height - ss.height) / 2, ss.width, ss.height);
        sw.tag = tag;
        [sw addTarget:self action:@selector(onSwitch:) forControlEvents:UIControlEventValueChanged];
        [row addSubview:sw];
    } else if (!isInfo) {
        UIImageView *ch = [[UIImageView alloc] initWithFrame:CGRectMake(f.size.width - 28, (f.size.height - 14) / 2, 10, 14)];
        ch.image = [UIImage systemImageNamed:@"chevron.right"];
        ch.tintColor = [UIColor tertiaryLabelColor];
        ch.contentMode = UIViewContentModeScaleAspectFit;
        [row addSubview:ch];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = row.bounds;
        b.tag = tag;
        [b addTarget:self action:@selector(onAction:) forControlEvents:UIControlEventTouchUpInside];
        [row addSubview:b];
    }
    if (!last) {
        UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(56, f.size.height - 0.5, f.size.width - 56, 0.5)];
        sep.backgroundColor = [UIColor separatorColor];
        [row addSubview:sep];
    }
    return row;
}

- (NSDictionary *)rowForTag:(NSInteger)tag {
    NSInteger si = (tag - 1000) / 100, ri = (tag - 1000) % 100;
    if (si < 0 || si >= (NSInteger)self.sections.count) return nil;
    NSArray *rows = self.sections[si][@"rows"];
    if (ri < 0 || ri >= (NSInteger)rows.count) return nil;
    return rows[ri];
}

- (void)onSwitch:(UISwitch *)sw {
    NSDictionary *r = [self rowForTag:sw.tag];
    if (!r) return;
    BOOL *p = (BOOL *)[r[@"p"] pointerValue];
    NSNumber *tab = r[@"tab"];
    if (tab && sw.on) {
        int ti = tab.intValue;
        int navLeft = 0;
        for (int i = 0; i < 5; i++) if (i != 2 && i != ti && !gTabHide[i]) navLeft++;
        if (ti != 2 && navLeft == 0) {
            [sw setOn:NO animated:YES];
            ZVipToast(@"至少保留一个页面 tab");
            return;
        }
    }
    NSNumber *top = r[@"top"];
    if (top && sw.on && top.intValue < 5) {
        int left = 0;
        for (int i = 0; i < 5; i++) if (i != top.intValue && !gTopHide[i]) left++;
        if (left == 0) {
            [sw setOn:NO animated:YES];
            ZVipToast(@"顶栏至少保留一个分段");
            return;
        }
    }
    *p = sw.on;
    zvip_save_pref(r[@"k"], sw.on);
    if (tab || top || p == &gNativeBar || p == &gEnabled || p == &gNativeFill || p == &gHomeGlass) zvip_tab_refresh();
}

- (void)onAction:(UIButton *)b {
    NSDictionary *r = [self rowForTag:b.tag];
    void (^a)(void) = r[@"a"];
    if (a) a();
}
@end

static void zvip_show_panel(void) {
    if (gPanelWin) return;
    UIWindowScene *scene = nil;
    for (id sc in [UIApplication sharedApplication].connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) { scene = sc; break; }
    }
    UIWindow *win = nil;
    if (scene) win = [[UIWindow alloc] initWithWindowScene:scene];
    else win = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    win.frame = [UIScreen mainScreen].bounds;
    win.windowLevel = UIWindowLevelAlert + 1000;
    win.backgroundColor = [UIColor clearColor];
    win.rootViewController = [ZVIPPanelVC new];
    win.hidden = NO;
    gPanelWin = win;
}

#pragma mark - 双指长按：命中图片/视频 → 玻璃菜单；否则 → 设置面板

static BOOL zvip_is(id obj, const char *cls) {
    Class c = objc_getClass(cls);
    return c && [obj isKindOfClass:c];
}

// 只调用「返回对象、无参数」的 getter；返回标量 / 结构体的同名方法直接跳过（防止把整数当指针用）
static id zvip_get(id obj, const char *sel) {
    if (!obj) return nil;
    SEL s = sel_registerName(sel);
    if (![obj respondsToSelector:s]) return nil;
    Method m = class_getInstanceMethod(object_getClass(obj), s);
    if (!m || method_getNumberOfArguments(m) != 2) return nil;
    char *rt = method_copyReturnType(m);
    BOOL isObj = rt && rt[0] == '@';
    if (rt) free(rt);
    if (!isObj) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(obj, s); } @catch (id e) { return nil; }
}

static NSURL *zvip_as_url(id v) {
    if ([v isKindOfClass:[NSURL class]]) return v;
    if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) return [NSURL URLWithString:v];
    return nil;
}

static BOOL zvip_url_ok(NSURL *u) {
    if (!u) return NO;
    NSString *s = u.scheme.lowercaseString;
    return u.isFileURL || [s isEqualToString:@"http"] || [s isEqualToString:@"https"];
}

// AVPlayerLayer → player.currentItem.asset.URL（全部 KVC / respondsToSelector，未链接 AVFoundation）
static NSURL *zvip_url_from_player_layer(CALayer *pl) {
    id player = zvip_get(pl, "player");
    id item = zvip_get(player, "currentItem");
    id asset = zvip_get(item, "asset");
    return zvip_as_url(zvip_get(asset, "URL"));
}

static CALayer *zvip_find_player_layer(CALayer *root, CGPoint pWin, CALayer *winLayer, int depth) {
    if (!root || depth > 10 || root.hidden || root.opacity < 0.05) return nil;
    Class plc = NSClassFromString(@"AVPlayerLayer");
    if (plc && [root isKindOfClass:plc]) {
        CGRect r = [root convertRect:root.bounds toLayer:winLayer];
        if (CGRectContainsPoint(r, pWin) && zvip_get(root, "player")) return root;
    }
    for (CALayer *s in [root.sublayers reverseObjectEnumerator]) {
        CALayer *f = zvip_find_player_layer(s, pWin, winLayer, depth + 1);
        if (f) return f;
    }
    return nil;
}

static NSURL *zvip_url_from_gallery_item(id item) {
    NSURL *u = zvip_as_url(zvip_get(item, "videoURL"));
    if (zvip_url_ok(u)) return u;
    id media = zvip_get(item, "media");
    const char *sels[] = { "videoDownloadUrl", "mp4DownloadUrl", "defaultDownloadUrl", "urlsrc" };
    for (int i = 0; i < 4; i++) {
        NSURL *m = zvip_as_url(zvip_get(media, sels[i]));
        if (zvip_url_ok(m)) return m;
    }
    return u;
}

static BOOL zvip_view_visible_at(UIView *v, CGPoint pWin) {
    if (!v || v.hidden || v.alpha < 0.05 || !v.window) return NO;
    CGRect r = [v convertRect:v.bounds toView:nil];
    return CGRectContainsPoint(r, pWin);
}

static BOOL zvip_image_ok(UIImageView *iv, CGPoint pWin) {
    if (![iv isKindOfClass:[UIImageView class]]) return NO;
    UIImage *img = iv.image;
    if (!img || !zvip_view_visible_at(iv, pWin)) return NO;
    CGSize px = CGSizeMake(img.size.width * img.scale, img.size.height * img.scale);
    CGRect r = [iv convertRect:iv.bounds toView:nil];
    return MIN(px.width, px.height) >= 120 && r.size.width >= 90 && r.size.height >= 90;
}

static UIImageView *zvip_find_image_view(UIView *root, CGPoint pWin, int depth) {
    if (!root || depth > 9 || root.hidden || root.alpha < 0.05) return nil;
    for (UIView *s in [root.subviews reverseObjectEnumerator]) {
        UIImageView *f = zvip_find_image_view(s, pWin, depth + 1);
        if (f) return f;
    }
    if (zvip_image_ok((UIImageView *)root, pWin)) return (UIImageView *)root;
    return nil;
}

static BOOL zvip_bool(id obj, const char *sel) {
    if (!obj) return NO;
    SEL s = sel_registerName(sel);
    if (![obj respondsToSelector:s]) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), s);
    if (!m) return NO;
    char *rt = method_copyReturnType(m);
    char c = rt ? rt[0] : 0;
    if (rt) free(rt);
    @try {
        if (c == 'B' || c == 'c' || c == 'C') return ((BOOL (*)(id, SEL))objc_msgSend)(obj, s);
        if (c == 'q' || c == 'Q' || c == 'i' || c == 'I' || c == 'l' || c == 'L') return ((long long (*)(id, SEL))objc_msgSend)(obj, s) != 0;
    } @catch (id e) {}
    return NO;
}

// 同一条取址路径只记一次
static void zvip_video_via_once(NSString *via, NSURL *u) {
    static NSMutableSet *seen;
    if (!seen) seen = [NSMutableSet set];
    if ([seen containsObject:via]) return;
    [seen addObject:via];
    zvip_dlog([NSString stringWithFormat:@"zy 2f video url via=%@ scheme=%@ ext=%@ host=%@", via, u.scheme ?: @"nil",
               u.pathExtension.length ? u.pathExtension : @"-", u.host ?: @"-"]);
}

static BOOL zvip_video_url_ok(NSURL *u) {
    if (!zvip_url_ok(u)) return NO;
    NSString *ext = u.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"m3u8"] || [ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"] ||
        [ext isEqualToString:@"png"] || [ext isEqualToString:@"webp"] || [ext isEqualToString:@"gif"] || [ext isEqualToString:@"heic"]) return NO;
    return YES;
}

// 帖子 videos 字典里的一条：{ url, urlwm(水印), urlsrc, urlext, qualities, h265 … }（tieba 7.5.11 -[ZYMedia initWithMediaImageModel:andVideosDic:post:] 读取的键）
static NSURL *zvip_url_from_video_info(NSDictionary *info, NSString **key) {
    if (![info isKindOfClass:[NSDictionary class]]) return nil;
    const char *keys[] = { "urlext", "url", "urlsrc", "url_high", "urlwm" };   // 原画优先，带水印的最后
    for (int i = 0; i < 5; i++) {
        NSURL *u = zvip_as_url(info[@(keys[i])]);
        if (zvip_video_url_ok(u)) { if (key) *key = @(keys[i]); return u; }
    }
    return nil;
}

static NSDictionary *zvip_info_for_model(NSDictionary *videos, id imageModel) {
    if (![videos isKindOfClass:[NSDictionary class]] || !videos.count) return nil;
    id iid = zvip_get(imageModel, "imageId");
    NSDictionary *info = nil;
    if (iid) {
        NSString *k = [iid respondsToSelector:@selector(stringValue)] ? [iid stringValue] : [iid description];
        info = videos[k] ?: videos[iid];
    }
    if (!info && videos.count == 1) info = videos.allValues.firstObject;
    return [info isKindOfClass:[NSDictionary class]] ? info : nil;
}

static UIView *zvip_super_of(UIView *v, const char *cls, int maxDepth) {
    Class c = objc_getClass(cls);
    if (!c) return nil;
    for (int d = 0; v && d < maxDepth; d++, v = v.superview) if ([v isKindOfClass:c]) return v;
    return nil;
}

static NSDictionary *zvip_videos_of_post(id post) {
    id d = zvip_get(post, "videos");
    if (![d isKindOfClass:[NSDictionary class]]) d = zvip_get(post, "videoDic");
    return [d isKindOfClass:[NSDictionary class]] ? d : nil;
}

// 帖子流里的视频格子（ZYPostlistMediaItemView.imageModel.isVideo）→ 真实视频地址
static NSURL *zvip_feed_video_url(UIView *item, id imageModel, NSString **via) {
    // 1) 媒体墙 layout.videoInfos[imageId.stringValue]（-[ZYPostListMediaWallView configureLayout:] 就是这样取的）
    UIView *wall = zvip_super_of(item, "ZYPostListMediaWallView", 6);
    NSDictionary *videos = [zvip_get(zvip_get(wall, "layout"), "videoInfos") isKindOfClass:[NSDictionary class]]
                           ? zvip_get(zvip_get(wall, "layout"), "videoInfos") : nil;
    NSString *key = nil;
    NSURL *u = zvip_url_from_video_info(zvip_info_for_model(videos, imageModel), &key);
    if (u) { *via = [NSString stringWithFormat:@"wall.layout.videoInfos.%@", key]; return u; }
    // 2) cell.sectionBean.beanObject（ZYPostItem.videos / TBPost.videoDic）
    UIView *cell = zvip_super_of(item, "ZYPostKernelBaseCell", 12);
    id bean = zvip_get(zvip_get(cell, "sectionBean"), "beanObject");
    NSDictionary *pv = zvip_videos_of_post(bean) ?: zvip_videos_of_post(zvip_get(bean, "post"));
    u = zvip_url_from_video_info(zvip_info_for_model(pv, imageModel), &key);
    if (u) { *via = [NSString stringWithFormat:@"cell.bean.videos.%@", key]; return u; }
    // 3) 交给 App 自己的 ZYMedia 解析（post 传 nil，避免把 ZYPostItem 当 TBPost 发 -topic）
    NSDictionary *vd = videos ?: pv;
    Class mc = objc_getClass("ZYMedia");
    SEL is = sel_registerName("initWithMediaImageModel:andVideosDic:post:");
    if (mc && vd && imageModel && [mc instancesRespondToSelector:is]) {
        id media = nil;
        @try { media = ((id (*)(id, SEL, id, id, id))objc_msgSend)([mc alloc], is, imageModel, vd, nil); } @catch (id e) { media = nil; }
        const char *ms[] = { "videoTypeDownloadUrl", "videoDownloadUrl", "mp4DownloadUrl", "urlsrc" };
        for (int i = 0; i < 4 && media; i++) {
            u = zvip_as_url(zvip_get(media, ms[i]));
            if (zvip_video_url_ok(u)) { *via = [NSString stringWithFormat:@"ZYMedia.%s", ms[i]]; return u; }
        }
    }
    return nil;
}

// ZYMedia（详情页 / 大图浏览等）→ 视频地址
static NSURL *zvip_media_video_url(id media, NSString **via) {
    if (!zvip_is(media, "ZYMedia")) return nil;
    const char *ms[] = { "videoTypeDownloadUrl", "videoDownloadUrl", "mp4DownloadUrl", "videoLocalUrl", "urlsrc" };
    for (int i = 0; i < 5; i++) {
        NSURL *u = zvip_as_url(zvip_get(media, ms[i]));
        if (zvip_video_url_ok(u) || (u.isFileURL && i == 3)) { *via = [NSString stringWithFormat:@"media.%s", ms[i]]; return u; }
    }
    return nil;
}

static NSString *zvip_chain(UIView *v) {
    NSMutableArray *a = [NSMutableArray array];
    for (int d = 0; v && d < 9; d++, v = v.superview) [a addObject:NSStringFromClass([v class])];
    return [a componentsJoinedByString:@">"];
}

// 返回 0 未命中 / 1 图片 / 2 视频（有地址）/ 3 视频（无地址：不给存图）
static int zvip_media_hit(UIWindow *w, CGPoint p, UIImage **outImg, NSURL **outURL, NSString **outCls) {
    UIView *hit = [w hitTest:p withEvent:nil];
    if (!hit) return 0;
    *outCls = NSStringFromClass([hit class]);
    BOOL isVideoTarget = NO;
    NSString *via = nil;
    // 1) 已知类：沿父链
    UIView *v = hit;
    for (int d = 0; v && d < 16; d++, v = v.superview) {
        // 帖子流视频格子（封面图就是这个 UIImageView 子类，v23 正是在这里误存了封面）
        id im = zvip_get(v, "imageModel");
        if (im && zvip_is(im, "ZYPostImageModel") && zvip_bool(im, "isVideo")) {
            isVideoTarget = YES;
            NSURL *u = zvip_feed_video_url(v, im, &via);
            if (u) { *outURL = u; *outCls = NSStringFromClass([v class]); zvip_video_via_once(via, u); return 2; }
        }
        if (zvip_is(v, "ZYPostListVideoCell") || zvip_is(v, "ZYPostAutoPlayVideoMaskView") || zvip_is(v, "ZYMediaPlayerView"))
            isVideoTarget = YES;
        if (zvip_is(v, "ZYPostListVideoCell")) {
            // 点到格子外的视频 cell 区域：取第一个视频格子
            UIView *wall = zvip_get(v, "mediaWall");
            NSArray *ivs = zvip_get(wall, "imageViews");
            for (UIView *it in ([ivs isKindOfClass:[NSArray class]] ? ivs : @[])) {
                id m2 = zvip_get(it, "imageModel");
                if (m2 && zvip_bool(m2, "isVideo")) {
                    NSURL *u = zvip_feed_video_url(it, m2, &via);
                    if (u) { *outURL = u; *outCls = @"ZYPostListVideoCell"; zvip_video_via_once(via, u); return 2; }
                    break;
                }
            }
        }
        id md = zvip_get(v, "media");
        if (zvip_is(md, "ZYMedia") && zvip_bool(md, "isVideo")) {
            isVideoTarget = YES;
            NSURL *u = zvip_media_video_url(md, &via);
            if (u) { *outURL = u; *outCls = NSStringFromClass([v class]); zvip_video_via_once(via, u); return 2; }
        }
        if (zvip_is(v, "ZYVideoPlayerView")) {
            isVideoTarget = YES;
            NSURL *u = zvip_as_url(zvip_get(zvip_get(v, "asset"), "URL"));
            if (!zvip_video_url_ok(u)) u = zvip_as_url(zvip_get(zvip_get(zvip_get(v, "playerItem"), "asset"), "URL"));
            if (zvip_video_url_ok(u) || u.isFileURL) { *outURL = u; *outCls = @"ZYVideoPlayerView"; zvip_video_via_once(@"ZYVideoPlayerView.asset", u); return 2; }
        }
        if (zvip_is(v, "ZYMediaGalleryContentView")) {
            UIView *vv = zvip_get(v, "videoView");
            if ([vv isKindOfClass:[UIView class]] && zvip_view_visible_at(vv, p)) {
                isVideoTarget = YES;
                NSURL *u = zvip_url_from_gallery_item(zvip_get(vv, "mediaGalleryItem") ?: zvip_get(v, "mediaGalleryItem"));
                if (zvip_video_url_ok(u) || u.isFileURL) { *outURL = u; *outCls = @"ZYMediaGalleryContentVideoView"; zvip_video_via_once(@"gallery.item", u); return 2; }
            }
        }
        if (zvip_is(v, "ZYMediaGalleryContentVideoView")) {
            isVideoTarget = YES;
            NSURL *u = zvip_url_from_gallery_item(zvip_get(v, "mediaGalleryItem"));
            if (zvip_video_url_ok(u) || u.isFileURL) { *outURL = u; *outCls = @"ZYMediaGalleryContentVideoView"; zvip_video_via_once(@"gallery.item", u); return 2; }
        }
        if (!isVideoTarget && (zvip_is(v, "ZYMediaGalleryContentImageView") || zvip_is(v, "ZYMediaGalleryImageView"))) {
            id img = zvip_get(v, "image");
            if (![img isKindOfClass:[UIImage class]]) img = [(UIImageView *)zvip_get(v, "imageView") image];
            if ([img isKindOfClass:[UIImage class]]) { *outImg = img; *outCls = NSStringFromClass([v class]); return 1; }
        }
    }
    // 2) 任意 AVPlayerLayer（帖子流里自动播放的视频）
    v = hit;
    for (int d = 0; v && d < 6; d++, v = v.superview) {
        CALayer *pl = zvip_find_player_layer(v.layer, p, w.layer, 0);
        if (pl) {
            isVideoTarget = YES;
            NSURL *u = zvip_url_from_player_layer(pl);
            if (zvip_video_url_ok(u) || u.isFileURL) {
                *outURL = u; *outCls = [NSString stringWithFormat:@"AVPlayerLayer@%@", NSStringFromClass([v class])];
                zvip_video_via_once(@"AVPlayerLayer.asset", u);
                return 2;
            }
            if (u) zvip_video_via_once([NSString stringWithFormat:@"AVPlayerLayer.reject(%@)", u.scheme ?: @"nil"], u);
        }
    }
    if (isVideoTarget) { *outCls = zvip_chain(hit); return 3; }
    // 3) 大图 UIImageView（含 ZYLongPressImageView / SDAnimatedImageView 等子类）
    v = hit;
    for (int d = 0; v && d < 5; d++, v = v.superview) {
        UIImageView *iv = zvip_find_image_view(v, p, 0);
        if (iv) {
            // 子树里的视频封面（imageModel 可能在封面视图自身或其父视图 ZYPostlistMediaItemView 上）
            UIView *x = iv;
            for (int k = 0; x && k < 3; k++, x = x.superview) {
                id im = zvip_get(x, "imageModel");
                if (im && zvip_is(im, "ZYPostImageModel") && zvip_bool(im, "isVideo")) {
                    NSString *via2 = nil;
                    NSURL *u = zvip_feed_video_url(x, im, &via2);
                    if (u) { *outURL = u; *outCls = NSStringFromClass([x class]); zvip_video_via_once(via2, u); return 2; }
                    *outCls = zvip_chain(iv); return 3;
                }
            }
            *outImg = iv.image; *outCls = NSStringFromClass([iv class]); return 1;
        }
    }
    return 0;
}

static BOOL g2fFired = NO;
static NSTimer *g2fTimer = nil;
static __weak UIWindow *g2fWin = nil;
static NSMutableDictionary<NSValue *, NSValue *> *g2fStart = nil;   // touch 指针 → 起点
static NSArray<UITouch *> *g2fTouches = nil;

@interface ZVIPHost : NSObject
@end
static void zvip_2f_fire(void);
@implementation ZVIPHost
+ (instancetype)shared {
    static ZVIPHost *h; static dispatch_once_t once;
    dispatch_once(&once, ^{ h = [ZVIPHost new]; });
    return h;
}
- (void)on2f:(NSTimer *)t { g2fTimer = nil; zvip_2f_fire(); }
@end

static void zvip_2f_cancel(void) {
    [g2fTimer invalidate];
    g2fTimer = nil;
    g2fTouches = nil;
    [g2fStart removeAllObjects];
}

static void zvip_2f_fire(void) {
    g2fFired = YES;
    UIWindow *w = g2fWin;
    NSArray *ts = g2fTouches;
    zvip_2f_cancel();
    if (!w || ts.count != 2) return;
    CGPoint a = [ts[0] locationInView:w], b = [ts[1] locationInView:w];
    CGPoint mid = CGPointMake((a.x + b.x) / 2, (a.y + b.y) / 2);
    if (gMediaMenu && !gZVipOverlayActive) {
        CGPoint pts[3] = { a, b, mid };
        for (int i = 0; i < 3; i++) {
            UIImage *img = nil; NSURL *url = nil; NSString *cls = nil;
            int k = 0;
            @try { k = zvip_media_hit(w, pts[i], &img, &url, &cls); } @catch (id e) { k = 0; }
            if (k == 2) {
                zvip_dlog([NSString stringWithFormat:@"zy 2f hit=video cls=%@ url=%@", cls, url.absoluteString]);
                ZVipShowMediaMenu(nil, url, mid);
                return;
            }
            if (k == 3) {
                zvip_dlog([NSString stringWithFormat:@"zy 2f video nourl cls=%@", cls]);
                ZVipToastIcon(@"没取到这个视频的地址", @"video.slash");
                return;
            }
            if (k == 1) {
                zvip_dlog([NSString stringWithFormat:@"zy 2f hit=image cls=%@ size=%.0fx%.0f", cls,
                           img.size.width * img.scale, img.size.height * img.scale]);
                ZVipShowMediaMenu(img, nil, mid);
                return;
            }
            if (i == 0) zvip_dlog([NSString stringWithFormat:@"zy 2f probe miss cls=%@", cls ?: @"nil"]);
        }
    }
    zvip_dlog([NSString stringWithFormat:@"zy 2f hit=panel cls=%@", NSStringFromClass([[w hitTest:mid withEvent:nil] class])]);
    zvip_show_panel();
}

static IMP gOrigSendEvent = NULL;
static void zvip_sendEvent(id self, SEL _cmd, UIEvent *event) {
    @try {
        UIWindow *win = (UIWindow *)self;
        if ([event isKindOfClass:[UIEvent class]] && event.type == UIEventTypeTouches &&
            win.windowLevel == UIWindowLevelNormal && win != gPanelWin) {
            NSMutableArray<UITouch *> *act = [NSMutableArray array];
            for (UITouch *t in [event allTouches]) {
                if (t.window != win) continue;
                UITouchPhase p = t.phase;
                if (p == UITouchPhaseBegan || p == UITouchPhaseMoved || p == UITouchPhaseStationary) [act addObject:t];
            }
            if (act.count == 0) {
                zvip_2f_cancel();
                g2fFired = NO;
            } else if (act.count == 2 && !g2fFired && !gZVipOverlayActive && !gPanelWin) {
                if (!g2fStart) g2fStart = [NSMutableDictionary dictionary];
                if (!g2fTimer) {
                    [g2fStart removeAllObjects];
                    for (UITouch *t in act)
                        g2fStart[[NSValue valueWithNonretainedObject:t]] = [NSValue valueWithCGPoint:[t locationInView:win]];
                    g2fTouches = [act copy];
                    g2fWin = win;
                    // CommonModes：双指按在滚动视图（看图缩放）上时 runloop 处于 tracking 模式，默认模式的定时器不会触发
                    g2fTimer = [NSTimer timerWithTimeInterval:0.55 target:[ZVIPHost shared]
                                                     selector:@selector(on2f:) userInfo:nil repeats:NO];
                    [[NSRunLoop mainRunLoop] addTimer:g2fTimer forMode:NSRunLoopCommonModes];
                } else {
                    for (UITouch *t in act) {
                        NSValue *sv = g2fStart[[NSValue valueWithNonretainedObject:t]];
                        if (!sv) { zvip_2f_cancel(); g2fFired = YES; break; }   // 换了手指
                        CGPoint s0 = sv.CGPointValue, c = [t locationInView:win];
                        if (hypot(c.x - s0.x, c.y - s0.y) > 12) { zvip_2f_cancel(); g2fFired = YES; break; }  // 捏合/滑动
                    }
                }
            } else if (g2fTimer) {
                zvip_2f_cancel();
                if (act.count > 2) g2fFired = YES;
            }
        }
    } @catch (id e) {}
    void (*o)(id, SEL, id) = (void *)gOrigSendEvent;
    if (o) o(self, _cmd, event);
}

#pragma mark - 底栏（v25）：原生系统 UITabBar（iOS 26 自己画液态玻璃）+ 独立玻璃 ⊕
// 真实结构（tieba 7.5.11 反汇编）：-[ZYTabBarController viewDidLoad] 建 ZYTabBar（UITabBar 子类，只重写 layoutSubviews）
// 用 setValue:forKey:@"tabBar" 换进去，setViewControllers: 4 个（0 最右 ZYHomePageViewController / 1 右友 ZYSecondTabMomentController /
// 2 消息 ZYNotificationCenterViewController / 3 我的 ZYTabMyProfileViewController），再 buildFooterView：可见底栏是
// _footerView（+ _footerBgView），里面 _homeButton/_discoveryButton/_publisherButton/_messageButton/_profileButton。
// 自绘按钮切页走 clickHomeButton: / clickDiscoveryButton: / clickMessageButton: / clickProfileButton:（内部调 delegate 的
// shouldSelect/didSelect + __setSelectedIndexStyleWithIndex: → setSelectedIndex:，消息页还有登录拦截），⊕ 是 _publisherButton。
//
// 由 UITabBarController 管理的 tabBar 不能直接 setItems:（UIKit 抛 NSInternalInconsistencyException），而且没有公开的
// 「隐藏某一项」—— 所以开关打开时：ZYTabBar 与 _footerView/_footerBgView 一起藏起来，在同一位置放一条系统 UITabBar
// （公开 API，iOS 26 未开兼容模式时系统自己画液态玻璃），items 只放可见 tab（系统自动均分），点选时调宿主真实的 click*Button:，
// 选中态跟随 selectedIndex 同步。开关关闭：什么都不碰（钩子只透传原实现）；从开切到关时，只恢复我们改过的东西。

static __weak UIViewController *gTabCtrl = nil;
static char kZVHid;
static const NSInteger kZVNativeBarTag = 0x5A6711, kZVPlusTag = 0x5A6712;
static const char *kZVBtnIvars[5] = { "_homeButton", "_discoveryButton", "_publisherButton", "_messageButton", "_profileButton" };
static const char *kZVClickSels[5] = { "clickHomeButton:", "clickDiscoveryButton:", NULL, "clickMessageButton:", "clickProfileButton:" };

static id zvip_ivar(id obj, const char *name) {
    if (!obj) return nil;
    Ivar iv = class_getInstanceVariable(object_getClass(obj), name);
    if (!iv) return nil;
    const char *enc = ivar_getTypeEncoding(iv);
    if (!enc || enc[0] != '@') return nil;
    return object_getIvar(obj, iv);
}

// 只记我们自己藏起来的视图，恢复时只放出这些
static void zvip_tab_hide(UIView *v, BOOL hide) {
    if (![v isKindOfClass:[UIView class]]) return;
    BOOL weHid = [objc_getAssociatedObject(v, &kZVHid) boolValue];
    if (hide) {
        if (!v.hidden) { v.hidden = YES; objc_setAssociatedObject(v, &kZVHid, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    } else if (weHid) {
        v.hidden = NO;
        objc_setAssociatedObject(v, &kZVHid, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL zvip_native_active(void) { return gEnabled && gNativeBar; }

// selectedIndex 0 1 2 3 ↔ 槽位 0 1 3 4（槽位 2 = ⊕，不是页面）
static NSInteger zvip_tab_selected_slot(UIViewController *ctrl) {
    if (![ctrl respondsToSelector:@selector(selectedIndex)]) return -1;
    NSInteger sel = (NSInteger)((UITabBarController *)ctrl).selectedIndex;
    if (sel < 0 || sel > 3) return -1;
    return sel >= 2 ? sel + 1 : sel;
}

static void zvip_tab_click_slot(UIViewController *ctrl, NSInteger slot) {
    if (slot < 0 || slot > 4 || slot == 2 || !ctrl) return;
    SEL s = sel_registerName(kZVClickSels[slot]);
    if (![ctrl respondsToSelector:s]) { zvip_dlog([NSString stringWithFormat:@"zy nativebar miss %s", kZVClickSels[slot]]); return; }
    id btn = zvip_ivar(ctrl, kZVBtnIvars[slot]);
    @try { ((void (*)(id, SEL, id))objc_msgSend)(ctrl, s, btn); } @catch (id e) {}
}

static void zvip_tab_ensure_visible_selection(UIViewController *ctrl) {
    static BOOL switching = NO;
    NSInteger cur = zvip_tab_selected_slot(ctrl);
    if (cur < 0 || !gTabHide[cur] || switching) return;
    for (int i = 0; i < 5; i++) {
        if (i == 2 || gTabHide[i]) continue;
        switching = YES;
        __weak UIViewController *wc = ctrl;
        dispatch_async(dispatch_get_main_queue(), ^{
            zvip_tab_click_slot(wc, i);
            zvip_dlog([NSString stringWithFormat:@"zy nativebar selected tab hidden → slot %d", i]);
            switching = NO;
        });
        return;
    }
}

// 原生 UITabBar 的 delegate / ⊕ 的 target（独立 UITabBar，不归 UITabBarController 管）
@interface ZVIPBarTarget : NSObject <UITabBarDelegate>
+ (instancetype)shared;
@end

static void zvip_native_sync_selection(UIViewController *ctrl);

@implementation ZVIPBarTarget
+ (instancetype)shared { static ZVIPBarTarget *t; if (!t) t = [ZVIPBarTarget new]; return t; }
- (void)tabBar:(UITabBar *)tabBar didSelectItem:(UITabBarItem *)item {
    UIViewController *c = gTabCtrl;
    NSInteger slot = item.tag;
    zvip_tab_click_slot(c, slot);
    // 宿主可能拦截（消息页未登录会弹登录、不切页）→ 下一轮按真实 selectedIndex 回正选中态
    __weak UIViewController *wc = c;
    dispatch_async(dispatch_get_main_queue(), ^{ zvip_native_sync_selection(wc); });
}
- (void)onPlus:(UIButton *)b {
    UIViewController *c = gTabCtrl;
    UIButton *pub = zvip_ivar(c, "_publisherButton");
    @try {
        if ([pub isKindOfClass:[UIControl class]] && pub.allTargets.count) {
            [pub sendActionsForControlEvents:UIControlEventTouchUpInside];   // 原 ⊕ 的 target-action 原样触发
        } else if ([c respondsToSelector:sel_registerName("clickPublisherButton:")]) {
            ((void (*)(id, SEL, id))objc_msgSend)(c, sel_registerName("clickPublisherButton:"), pub);
        }
    } @catch (id e) {}
}
@end

static void zvip_native_sync_selection(UIViewController *ctrl) {
    if (!ctrl) return;
    UITabBar *bar = (UITabBar *)[ctrl.view viewWithTag:kZVNativeBarTag];
    if (![bar isKindOfClass:[UITabBar class]]) return;
    NSInteger ss = zvip_tab_selected_slot(ctrl);
    UITabBarItem *want = nil;
    for (UITabBarItem *it in bar.items) if (it.tag == ss) want = it;
    if (bar.selectedItem != want) bar.selectedItem = want;
}

static NSArray<UITabBarItem *> *zvip_native_items(void) {
    NSArray *syms = @[@"house", @"person.2", @"", @"bubble.left", @"person.crop.circle"];
    NSMutableArray *items = [NSMutableArray array];
    for (int i = 0; i < 5; i++) {
        if (i == 2 || gTabHide[i]) continue;
        UITabBarItem *it = [[UITabBarItem alloc] initWithTitle:zvip_tab_title(i)
                                                         image:[UIImage systemImageNamed:syms[i]]
                                                 selectedImage:[UIImage systemImageNamed:[syms[i] stringByAppendingString:@".fill"]]];
        it.tag = i;
        [items addObject:it];
    }
    return items;
}

static NSString *zvip_items_sig(void) {
    return [NSString stringWithFormat:@"%d%d%d%d", gTabHide[0], gTabHide[1], gTabHide[3], gTabHide[4]];
}

// ⊕：iOS 26 有 +[UIButtonConfiguration glassButtonConfiguration] 就用系统玻璃按钮，否则 UIButton + 玻璃视图背景
static UIButton *zvip_make_plus(CGFloat size) {
    UIButton *b = nil;
    NSString *mode = @"effect";
    UIImage *plus = [UIImage systemImageNamed:@"plus" withConfiguration:
                     [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold]];
    // iOS 26 公开 API +[UIButtonConfiguration glassButtonConfiguration]；SDK 16.5 无声明、部署目标 14 → 全走运行时探测
    Class cfgCls = NSClassFromString(@"UIButtonConfiguration");
    SEL glassSel = sel_registerName("glassButtonConfiguration");
    SEL mkSel = sel_registerName("buttonWithConfiguration:primaryAction:");
    if (cfgCls && [cfgCls respondsToSelector:glassSel] && [UIButton respondsToSelector:mkSel]) {
        id cfg = ((id (*)(id, SEL))objc_msgSend)(cfgCls, glassSel);
        if ([cfg isKindOfClass:cfgCls]) {
            if ([cfg respondsToSelector:sel_registerName("setImage:")])
                ((void (*)(id, SEL, id))objc_msgSend)(cfg, sel_registerName("setImage:"), plus);
            if ([cfg respondsToSelector:sel_registerName("setCornerStyle:")])
                ((void (*)(id, SEL, NSInteger))objc_msgSend)(cfg, sel_registerName("setCornerStyle:"), 4);   // UIButtonConfigurationCornerStyleCapsule
            b = ((id (*)(id, SEL, id, id))objc_msgSend)([UIButton class], mkSel, cfg, nil);
            if (b) mode = @"config";
        }
    }
    if (!b) {
        b = [UIButton buttonWithType:UIButtonTypeSystem];
        UIVisualEffectView *g = ZVipMakeGlass(-1, NO);
        g.frame = CGRectMake(0, 0, size, size);
        g.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        g.userInteractionEnabled = NO;
        [b insertSubview:g atIndex:0];
        [b setImage:plus forState:UIControlStateNormal];
        b.tintColor = [UIColor labelColor];
        if (b.imageView) [b bringSubviewToFront:b.imageView];
    }
    b.tag = kZVPlusTag;
    b.frame = CGRectMake(0, 0, size, size);
    [b addTarget:[ZVIPBarTarget shared] action:@selector(onPlus:) forControlEvents:UIControlEventTouchUpInside];
    zvip_once(@"plus", [NSString stringWithFormat:@"zy nativebar plus created mode=%@ UIGlassEffect=%@ size=%.0f",
                        mode, NSClassFromString(@"UIGlassEffect") ? @"yes" : @"no", size]);
    return b;
}

#pragma mark - v26 原生底栏：内容铺到底栏下
// 依据（tieba 7.5.11 反汇编）：底部留白不是 UITabBarController 留的，而是各页自己按 +[UIDevice zy_tabBarFullHeight]
// （= zy_tabBarHeight 54 + zy_safeDistanceBottom）扣掉底栏：如 -[ZYHomePageViewController mainScrollView] 的高度
// = 屏高 − zy_tabBarFullHeight，-[ZYTabMyProfileViewController __setupStackScroll]、-[ZYNotificationCenterViewController initView]、
// -[ZYSecondTabMomentController __setupViewControllers] 同样调用它。所以：在当前选中页的视图树里，把「全宽、底边正好停在
// 屏高 − zy_tabBarFullHeight」的视图拉到屏幕底，并给其中拉长过的滚动视图 contentInset.bottom 加一次原生栏高度。
// 只加一次（关联对象记账），栏高变化时按差值调整，关掉时按记账原样减回去 —— 不会因宿主改 inset 而累加。

static char kZVFillDH, kZVFillInset, kZVFillBg;
static NSHashTable *gFillViews = nil;
static BOOL gFillBusy = NO;

static BOOL zvip_fill_active(void) { return zvip_native_active() && gNativeFill; }

static CGFloat zvip_host_tabfull(UIView *root) {
    SEL s = sel_registerName("zy_tabBarFullHeight");
    Class dev = [UIDevice class];
    if ([dev respondsToSelector:s]) {
        CGFloat v = ((CGFloat (*)(id, SEL))objc_msgSend)(dev, s);
        if (v > 20 && v < 200) return v;
    }
    return 54 + root.safeAreaInsets.bottom;
}

static void zvip_fill_track(UIView *v) {
    if (!gFillViews) gFillViews = [NSHashTable weakObjectsHashTable];
    [gFillViews addObject:v];
}

static void zvip_fill_inset(UIScrollView *sc, CGFloat barH) {
    NSNumber *added = objc_getAssociatedObject(sc, &kZVFillInset);
    CGFloat delta = barH - added.doubleValue;
    if (fabs(delta) < 0.5) return;
    UIEdgeInsets in = sc.contentInset;
    in.bottom += delta;
    sc.contentInset = in;
    UIEdgeInsets si = sc.scrollIndicatorInsets;
    si.bottom += delta;
    sc.scrollIndicatorInsets = si;
    objc_setAssociatedObject(sc, &kZVFillInset, @(barH), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    zvip_fill_track(sc);
}

static BOOL zvip_color_opaque(UIColor *c) {
    if (!c) return NO;
    CGFloat a = CGColorGetAlpha(c.CGColor);
    return a > 0.5;
}

// under：祖先已被拉长；log 收集本次改动
static void zvip_fill_walk(UIView *v, UIView *root, CGFloat target, CGFloat H, CGFloat full, CGFloat barH,
                           BOOL under, int depth, NSMutableArray *log) {
    if (depth > 7 || !v) return;
    CGFloat W = root.bounds.size.width;
    for (UIView *sv in [v.subviews copy]) {
        if (sv.hidden || sv.alpha < 0.01) continue;
        if (sv.tag == kZVNativeBarTag || sv.tag == kZVPlusTag) continue;
        CGRect r = [v convertRect:sv.frame toView:root];
        BOOL wide = r.size.width >= W * 0.9;
        BOOL grew = NO;
        if (wide && r.size.height > 80 && fabs(CGRectGetMaxY(r) - target) < 2.0 &&
            CGAffineTransformIsIdentity(sv.transform)) {
            CGFloat dh = H - CGRectGetMaxY(r);
            CGRect f = sv.frame;
            f.size.height += dh;
            sv.frame = f;
            // 底边又回到 target = 宿主重设过 frame，之前的记账作废 → 只记这一次的 dh（恢复时不会多减）
            objc_setAssociatedObject(sv, &kZVFillDH, @(dh), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            zvip_fill_track(sv);
            grew = YES;
            if (log.count < 12) [log addObject:[NSString stringWithFormat:@"%@ %@ +%.0f", NSStringFromClass([sv class]),
                                                NSStringFromCGRect(r), dh]];
        } else if (wide && r.size.height <= full + 1 && CGRectGetMinY(r) >= target - 1 && sv.subviews.count == 0 &&
                   ![sv isKindOfClass:[UIControl class]] && ![sv isKindOfClass:[UIImageView class]] &&
                   ![sv isKindOfClass:[UILabel class]] && zvip_color_opaque(sv.backgroundColor) &&
                   !objc_getAssociatedObject(sv, &kZVFillBg)) {
            // 底栏位置的纯色占位条 → 透明（记原色，关时恢复）
            objc_setAssociatedObject(sv, &kZVFillBg, sv.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            sv.backgroundColor = [UIColor clearColor];
            zvip_fill_track(sv);
            if (log.count < 12) [log addObject:[NSString stringWithFormat:@"clearbg %@ %@", NSStringFromClass([sv class]),
                                                NSStringFromCGRect(r)]];
        }
        else if (objc_getAssociatedObject(sv, &kZVFillBg) && zvip_color_opaque(sv.backgroundColor)) {
            // v30：之前清过的纯色占位条被宿主（换肤 / 回前台 / 重新布局）设回不透明 → 再清一次（原色记账不变）
            sv.backgroundColor = [UIColor clearColor];
            if (log.count < 12) [log addObject:[NSString stringWithFormat:@"reclear %@ %@", NSStringFromClass([sv class]),
                                                NSStringFromCGRect(r)]];
        }
        BOOL sub = under || grew || objc_getAssociatedObject(sv, &kZVFillDH) != nil;
        if ([sv isKindOfClass:[UIScrollView class]]) {
            UIScrollView *sc = (UIScrollView *)sv;
            CGRect r2 = [v convertRect:sv.frame toView:root];
            if (sub && wide && fabs(CGRectGetMaxY(r2) - H) < 2.0 && !sc.pagingEnabled) {
                zvip_fill_inset(sc, barH);
            }
            if ([sv isKindOfClass:[UITableView class]] || [sv isKindOfClass:[UICollectionView class]]) continue;
            if (sc.contentSize.height > sc.bounds.size.height + 1) continue;   // 竖向滚动内容不往里钻
        }
        zvip_fill_walk(sv, root, target, H, full, barH, sub, depth + 1, log);
    }
}

static void zvip_fill_restore(void) {
    for (UIView *v in [gFillViews allObjects]) {
        NSNumber *dh = objc_getAssociatedObject(v, &kZVFillDH);
        if (dh) {
            CGRect f = v.frame;
            f.size.height = MAX(0, f.size.height - dh.doubleValue);
            v.frame = f;
            objc_setAssociatedObject(v, &kZVFillDH, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSNumber *ins = objc_getAssociatedObject(v, &kZVFillInset);
        if (ins && [v isKindOfClass:[UIScrollView class]]) {
            UIScrollView *sc = (UIScrollView *)v;
            UIEdgeInsets in = sc.contentInset; in.bottom -= ins.doubleValue; sc.contentInset = in;
            UIEdgeInsets si = sc.scrollIndicatorInsets; si.bottom -= ins.doubleValue; sc.scrollIndicatorInsets = si;
            objc_setAssociatedObject(v, &kZVFillInset, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIColor *bg = objc_getAssociatedObject(v, &kZVFillBg);
        if (bg) {
            v.backgroundColor = bg;
            objc_setAssociatedObject(v, &kZVFillBg, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    [gFillViews removeAllObjects];
}

// 返回本轮改动的视图数（-1 = 没跑：开关关 / 正在跑 / 选中页还没上窗口）
static NSInteger zvip_fill_apply(UIViewController *ctrl, CGFloat barH) {
    if (!zvip_fill_active()) { if (gFillViews.count) zvip_fill_restore(); return -1; }
    if (gFillBusy || ![ctrl isKindOfClass:[UITabBarController class]]) return -1;
    UIViewController *sel = ((UITabBarController *)ctrl).selectedViewController;
    if (!sel.isViewLoaded || !sel.view.window) return -1;
    NSInteger changed = 0;
    gFillBusy = YES;
    @try {
        UIView *root = ctrl.view;
        CGFloat H = root.bounds.size.height;
        CGFloat full = zvip_host_tabfull(root);
        CGFloat target = H - full;
        UIView *cv = sel.view;
        CGRect cr = [cv.superview convertRect:cv.frame toView:root];
        CGRect cr0 = cr;
        NSMutableArray *log = [NSMutableArray array];
        // 选中页本身被缩短（UITabBarController / 宿主）→ 拉到底
        if (CGRectGetMaxY(cr) < H - 1 && CGRectGetMaxY(cr) > H - full - 2 && CGAffineTransformIsIdentity(cv.transform)) {
            CGRect f = cv.frame;
            CGFloat dh = H - CGRectGetMaxY(cr);
            f.size.height += dh;
            cv.frame = f;
            objc_setAssociatedObject(cv, &kZVFillDH, @(dh), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            zvip_fill_track(cv);
            [log addObject:[NSString stringWithFormat:@"vcview +%.0f", dh]];
        }
        zvip_fill_walk(cv, root, target, H, full, barH, NO, 0, log);
        NSString *key = [NSString stringWithFormat:@"fill:%@", NSStringFromClass([sel class])];
        UITabBar *zyBar = ((UITabBarController *)ctrl).tabBar;
        zvip_once(key, [NSString stringWithFormat:@"zy fill %@ view=%@ safe=%@ addSafe=%@ zyTabBar=%@ hidden=%d full=%.0f bar=%.0f H=%.0f changed=[%@]",
                        NSStringFromClass([sel class]), NSStringFromCGRect(cr0), NSStringFromUIEdgeInsets(cv.safeAreaInsets),
                        NSStringFromUIEdgeInsets(sel.additionalSafeAreaInsets), NSStringFromCGRect(zyBar.frame), zyBar.hidden,
                        full, barH, H, [log componentsJoinedByString:@"; "]]);
        if (log.count && gDiag) zvip_dlog([NSString stringWithFormat:@"zy fill pass %@ [%@]", NSStringFromClass([sel class]),
                                           [log componentsJoinedByString:@"; "]]);
        changed = (NSInteger)log.count;
    } @catch (id e) {}
    gFillBusy = NO;
    return changed;
}

// 页面出现 / 切 tab 后补一轮（宿主懒加载的子页、分段页）
static void zvip_fill_kick(NSString *trigger);
static void zvip_fill_schedule(void) {
    static BOOL pending = NO;
    if (pending || !zvip_fill_active()) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        pending = NO;
        UIViewController *c = gTabCtrl;
        if (!zvip_fill_active()) return;
        if (!c) { zvip_fill_kick(@"pageAppearNoTabCtrl"); return; }
        UIView *bar = [c.view viewWithTag:kZVNativeBarTag];
        if (!bar) { zvip_fill_kick(@"pageAppearNoBar"); return; }   // v30：栏还没装 → 走独立重试而不是静默丢掉
        @try { zvip_fill_apply(c, bar.frame.size.height); } @catch (id e) {}
    });
}

// v30：独立重试（不受上面 pending 合并影响）—— 启动 / 回前台 / 原生栏刚装好或换了帧 / ZYTabBarController viewDidAppear
// 各排 0.1s、0.5s、1.2s 三次；栏还没装时先试着装（zvip_native_apply 自己判断 footer 是否已建好），再铺。
// 每个触发名一次性日志 + 诊断模式下每次都记：触发名、栏在不在、改动视图数。
static void zvip_native_apply(UIViewController *ctrl);
static UIViewController *zvip_find_tabctrl(void) {
    UIViewController *c = gTabCtrl;
    if (c) return c;
    Class tc = objc_getClass("ZYTabBarController");
    if (!tc) return nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        UIViewController *r = w.rootViewController;
        for (int i = 0; r && i < 4; i++) {
            if ([r isKindOfClass:tc]) { gTabCtrl = r; return r; }
            if ([r isKindOfClass:[UINavigationController class]]) r = ((UINavigationController *)r).viewControllers.firstObject;
            else break;
        }
    }
    return nil;
}

static void zvip_fill_kick(NSString *trigger) {
    if (!zvip_fill_active()) return;
    const double delays[3] = { 0.1, 0.5, 1.2 };
    for (int k = 0; k < 3; k++) {
        NSString *trig = [trigger copy];
        int attempt = k;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[k] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!zvip_fill_active()) return;
            UIViewController *c = zvip_find_tabctrl();
            UIView *bar = c.isViewLoaded ? [c.view viewWithTag:kZVNativeBarTag] : nil;
            BOOL had = bar != nil;
            if (c && !bar) {
                @try { zvip_native_apply(c); } @catch (id e) {}   // 内部已对 fill 跑过一轮
                bar = c.isViewLoaded ? [c.view viewWithTag:kZVNativeBarTag] : nil;
            }
            NSInteger n = -1;
            if (c && bar) { @try { n = zvip_fill_apply(c, bar.frame.size.height); } @catch (id e) {} }
            NSString *line = [NSString stringWithFormat:@"zy fill trigger=%@ try=%d tabCtrl=%d bar=%d%@ changed=%ld sel=%@",
                              trig, attempt, c != nil, bar != nil, (had || !bar) ? @"" : @"(installed now)", (long)n,
                              [c isKindOfClass:[UITabBarController class]] ? NSStringFromClass([((UITabBarController *)c).selectedViewController class]) : @"-"];
            if (gDiag) zvip_dlog(line);
            if (attempt == 0 || n > 0) zvip_once([NSString stringWithFormat:@"filltrig:%@:%d", trig, n > 0], line);
        });
    }
}

static void zvip_native_restore(UIViewController *ctrl) {
    UIView *root = ctrl.isViewLoaded ? ctrl.view : nil;
    UIView *bar = [root viewWithTag:kZVNativeBarTag];
    UIView *plus = [root viewWithTag:kZVPlusTag];
    zvip_fill_restore();
    if (!bar && !plus) return;   // 从没装过 → 什么都不碰
    [bar removeFromSuperview];
    [plus removeFromSuperview];
    zvip_tab_hide(zvip_ivar(ctrl, "_footerView"), NO);
    zvip_tab_hide(zvip_ivar(ctrl, "_footerBgView"), NO);
    if ([ctrl isKindOfClass:[UITabBarController class]]) zvip_tab_hide(((UITabBarController *)ctrl).tabBar, NO);
    zvip_dlog(@"zy nativebar restored stock");
}

static void zvip_native_apply(UIViewController *ctrl) {
    if (![ctrl isKindOfClass:[UITabBarController class]] || !ctrl.isViewLoaded) return;
    if (!zvip_native_active()) { zvip_native_restore(ctrl); return; }
    UIView *root = ctrl.view;
    UIView *footer = zvip_ivar(ctrl, "_footerView");
    if (![footer isKindOfClass:[UIView class]] || !footer.superview) return;   // buildFooterView 还没跑
    UITabBar *zyBar = ((UITabBarController *)ctrl).tabBar;

    zvip_tab_hide(footer, YES);
    zvip_tab_hide(zvip_ivar(ctrl, "_footerBgView"), YES);
    zvip_tab_hide(zyBar, YES);

    UITabBar *bar = (UITabBar *)[root viewWithTag:kZVNativeBarTag];
    BOOL fresh = NO;
    if (![bar isKindOfClass:[UITabBar class]]) {
        bar = [[UITabBar alloc] initWithFrame:CGRectZero];
        bar.tag = kZVNativeBarTag;
        bar.delegate = [ZVIPBarTarget shared];
        [root addSubview:bar];
        fresh = YES;
    }
    static char kZVSig;
    NSString *sig = zvip_items_sig();
    if (fresh || ![objc_getAssociatedObject(bar, &kZVSig) isEqualToString:sig]) {
        [bar setItems:zvip_native_items() animated:!fresh];
        objc_setAssociatedObject(bar, &kZVSig, sig, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }

    BOOL showPlus = !gTabHide[2];
    UIButton *plus = (UIButton *)[root viewWithTag:kZVPlusTag];
    CGFloat W = root.bounds.size.width, H = root.bounds.size.height;
    CGFloat sb = root.safeAreaInsets.bottom;
    CGFloat plusSize = 56, gap = 12, side = 16;
    CGFloat barW = showPlus ? W - (plusSize + gap + side) + gap : W;   // ⊕ 在右侧，栏让出它的位置
    CGFloat barH = MAX([bar sizeThatFits:CGSizeMake(barW, CGFLOAT_MAX)].height, 49 + sb);
    CGRect bf = CGRectMake(0, H - barH, barW, barH);
    BOOL relaid = !CGRectEqualToRect(bar.frame, bf);
    if (relaid) bar.frame = bf;

    if (showPlus) {
        if (![plus isKindOfClass:[UIButton class]]) { plus = zvip_make_plus(plusSize); [root addSubview:plus]; }
        CGFloat contentH = barH - sb;            // 系统栏的可点区域高度（不含底部安全区）
        CGRect pf = CGRectMake(W - side - plusSize, H - barH + (contentH - plusSize) / 2, plusSize, plusSize);
        if (!CGRectEqualToRect(plus.frame, pf)) plus.frame = pf;
    } else {
        [plus removeFromSuperview];
        plus = nil;
    }
    // 保持在最上层（只在顺序不对时调整，避免每次布局都动视图树）
    NSArray *subs = root.subviews;
    NSUInteger n = subs.count;
    BOOL ordered = plus ? (n >= 2 && subs[n - 1] == plus && subs[n - 2] == bar) : (n >= 1 && subs[n - 1] == bar);
    if (!ordered) {
        [root bringSubviewToFront:bar];
        if (plus) [root bringSubviewToFront:plus];
    }
    zvip_native_sync_selection(ctrl);

    {
        zvip_once(@"install", [NSString stringWithFormat:@"zy nativebar install items=%lu frame=%@ sb=%.0f plus=%d zyTabBar=%@ %@ vcs=%lu sel=%ld compat=%ld",
                   (unsigned long)bar.items.count, NSStringFromCGRect(bf), sb, showPlus,
                   NSStringFromClass([zyBar class]), NSStringFromCGRect(zyBar.frame),
                   (unsigned long)((UITabBarController *)ctrl).viewControllers.count,
                   (long)((UITabBarController *)ctrl).selectedIndex, (long)gCompatOrig]);
    }
    zvip_fill_apply(ctrl, barH);
    if (fresh) zvip_fill_kick(@"barInstall");
    else if (relaid) zvip_fill_kick(@"barRelayout");
    zvip_tab_ensure_visible_selection(ctrl);
}


#pragma mark - v27 首页顶栏玻璃（原生分段控件 + 内容铺到顶）
// 依据（tieba 7.5.11 反汇编，v27 复核）：
// · -[ZYHomePageViewController initView]：[self.view addSubview:self.mainScrollView]、[self.navigationBar addSubview:self.segmentedView]；
//   navigationBar = XCNavigationBar（ivar _backgroundImageView/_effectView/_bottomLine），segmentedView = ivar _segmentedView
//   （ZYHomeStretchSegmentView，ivar _segmentTabView = ZYHomePageSegmentView，ivar _rightView = getRightView 返回的 navRightSearchButton）。
// · 点分段：-[ZYHomePageSegmentView didClickItemView:] 只做 [self setSelectedIndex:itemView.tag animate:YES]；
//   setSelectedIndex:animate: → delegate(ZYHomeStretchSegmentView) segmentTabViewDidSelectedIndexWithSegmentTabView:index:preIndex:
//   → delegate(ZYHomePageViewController) selectedSegmentIndex: → selectedSegmentTableViewIndex:（切页、挂子页、setContentOffset）。
//   → 原生分段 valueChanged 直接走 [tabView setSelectedIndex:i animate:YES]，与真点击同一路径。
// · 标题：tabView.segmentDataList 里是 ZYHomePageSegmentItem（-name / -ename）；兜底 subV 里 ZYHomePageSegmentItemView.titleLabel。
// · 滑动换页：scrollViewDidEndDecelerating: → tabView setSelectedIndex:animate: + selectedSegmentTableViewIndex:，
//   后者最后调用 -[ZYHomePageViewController changeTopSelectedIndex:]（宿主里是空实现 ret）→ hook 它同步选中态。
// · 搜索：getRightView 里 navRightSearchButton addTarget:action:forControlEvents:（→ tapToSearch: → searchAction）。
// · 内容：mainScrollView 帧 = (0,0,屏宽,屏高−zy_tabBarFullHeight)，子页 view 帧 = (W*i,0,W,mainScrollView.h)，
//   -[ZYPostFeedViewController __setupUI] 把 collectionView 放在 y = zy_statusBarHeight_real + zy_navigationBarHeight（=顶栏底边），
//   navigationLine 也在这条线上；下拉刷新 = ZYADRefreshGifHeader : MJRefreshGifHeader（MJRefreshHeader placeSubviews：
//   mj_y = −mj_h − ignoredScrollViewContentInsetTop；scrollViewContentOffsetDidChange 非刷新态时把 scrollViewOriginalInset 取当前 inset）。
//   → 子页里「顶边正好在顶栏底边、全宽」的滚动视图：frame 上移 d 并加高 d（底边不动），contentInset.top/指示器 += d（只加一次，记账），
//   contentInsetAdjustmentBehavior 暂设 Never（防系统再叠安全区）。刷新头 ignoredScrollViewContentInsetTop 保持 0（头正好贴在内容上沿 =
//   胶囊下方），并开 automaticallyChangeAlpha（静止时 alpha=0，不会在透明顶栏里露出来）。关掉开关：全部按记账恢复。

// v28：分段 + 搜索改放进系统 UIToolbar（透明外观）：[分段 customView 项] [flexibleSpace] [搜索图片项]；iOS 26 系统按组画液态玻璃。
//   分段轨道清空只留选中胶囊；v29 去掉回退胶囊，只用系统玻璃，并按实测底板校正边距/间距/高度。顶栏隐藏项（关注/发现/推荐/视频/图文/搜索）
//   按标题匹配宿主下标，分段位置 ↔ 宿主下标存在 kZVHGMap。频道浮层 ZYPostFeedChannelHeadCell（「⌄」）alpha=0 藏起。
static const NSInteger kZVHomeCapTag = 0x5A6713, kZVHomeSegTag = 0x5A6714, kZVHomeSearchTag = 0x5A6715, kZVHomeBarTag = 0x5A6716;
static char kZVHGLayerBg, kZVHGContents, kZVHGBg, kZVHGSig, kZVHGMove, kZVHGInset, kZVHGAdj, kZVHGHdrAlpha;
static char kZVHGMap, kZVHGStyle, kZVHGFix, kZVHGWC, kZVHGHC, kZVHGTried, kZVHGFloatAlpha;
static NSHashTable *gHGViews = nil, *gHGMoved = nil, *gHGHidden = nil, *gHGFloat = nil;
static __weak UIViewController *gHGHome = nil;
static BOOL gHGActive = NO;
static NSString *gHGRestoreWhy = nil;

// 视图所在的 VC：沿父视图最多上找 3 层，取第一个 nextResponder 是 VC 的
static UIViewController *zvip_vc_of(UIView *v) {
    for (int i = 0; v && i < 4; i++, v = v.superview) {
        UIResponder *r = v.nextResponder;
        if ([r isKindOfClass:[UIViewController class]]) return (UIViewController *)r;
    }
    return nil;
}

static void zvip_hg_clearbg(UIView *v) {
    if (!v || objc_getAssociatedObject(v, &kZVHGBg) || !zvip_color_opaque(v.backgroundColor)) return;
    objc_setAssociatedObject(v, &kZVHGBg, v.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    v.backgroundColor = [UIColor clearColor];
    if (!gHGViews) gHGViews = [NSHashTable weakObjectsHashTable];
    [gHGViews addObject:v];
}

static void zvip_hg_hide(UIView *v) {
    if (![v isKindOfClass:[UIView class]] || v.hidden) return;
    zvip_tab_hide(v, YES);
    if (!gHGHidden) gHGHidden = [NSHashTable weakObjectsHashTable];
    [gHGHidden addObject:v];
}

static NSString *zvip_subs_desc(UIView *v) {
    NSMutableArray *a = [NSMutableArray array];
    for (UIView *s in v.subviews) {
        [a addObject:[NSString stringWithFormat:@"%@%@%@", NSStringFromClass([s class]), NSStringFromCGRect(s.frame), s.hidden ? @"(h)" : @""]];
        if (a.count >= 14) break;
    }
    return [a componentsJoinedByString:@" "];
}

static id zvip_msg0(id o, const char *sel) {
    SEL s = sel_registerName(sel);
    if (!o || ![o respondsToSelector:s]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(o, s);
}

static long long zvip_msg_ll(id o, const char *sel, long long dflt) {
    SEL s = sel_registerName(sel);
    if (!o || ![o respondsToSelector:s]) return dflt;
    return ((long long (*)(id, SEL))objc_msgSend)(o, s);
}

#pragma mark 标题 / 选中

static NSArray<NSString *> *zvip_hg_titles(UIView *tab, NSString **src) {
    NSMutableArray *t = [NSMutableArray array];
    NSArray *list = zvip_msg0(tab, "segmentDataList");
    NSArray *subV = zvip_msg0(tab, "subV");
    if ([list isKindOfClass:[NSArray class]]) {
        for (NSUInteger i = 0; i < list.count; i++) {
            NSString *n = zvip_msg0(list[i], "name");
            if (![n isKindOfClass:[NSString class]] || !n.length) {
                id iv = ([subV isKindOfClass:[NSArray class]] && i < subV.count) ? subV[i] : nil;
                UILabel *l = zvip_msg0(iv, "titleLabel");
                n = [l isKindOfClass:[UILabel class]] ? l.text : nil;
            }
            [t addObject:n.length ? n : @"·"];
        }
        if (src) *src = @"segmentDataList.name";
    }
    if (!t.count && [subV isKindOfClass:[NSArray class]]) {
        for (id iv in subV) {
            UILabel *l = zvip_msg0(iv, "titleLabel");
            NSString *n = [l isKindOfClass:[UILabel class]] ? l.text : nil;
            [t addObject:n.length ? n : @"·"];
        }
        if (src) *src = @"subV.titleLabel";
    }
    if (!t.count) {
        [t addObjectsFromArray:@[ @"关注", @"发现", @"推荐", @"视频", @"图文" ]];
        if (src) *src = @"fallback";
    }
    return t;
}

static UIView *zvip_hg_tab(UIViewController *vc) {
    UIView *seg = zvip_ivar(vc, "_segmentedView");
    UIView *tab = zvip_ivar(seg, "_segmentTabView");
    return [tab isKindOfClass:[UIView class]] ? tab : nil;
}

static NSInteger zvip_hg_host_index(UIViewController *vc) {
    long long i = zvip_msg_ll(zvip_hg_tab(vc), "selectIndex", -1);
    if (i < 0) i = zvip_msg_ll(vc, "currentIndex", -1);
    return (NSInteger)i;
}

static void zvip_hg_ind_to(UISegmentedControl *sc, NSInteger pos, BOOL animated);

static void zvip_hg_sync(UIViewController *vc, NSInteger idx) {
    SEL ns = sel_registerName("navigationBar");
    if (![vc respondsToSelector:ns]) return;
    UIView *nav = ((id (*)(id, SEL))objc_msgSend)(vc, ns);
    UISegmentedControl *sc = (UISegmentedControl *)[nav viewWithTag:kZVHomeSegTag];
    if (![sc isKindOfClass:[UISegmentedControl class]]) return;
    if (idx < 0) idx = zvip_hg_host_index(vc);
    if (idx < 0) return;
    // v28：分段位置 ↔ 宿主下标（隐藏项不在 map 里）
    NSArray<NSNumber *> *map = objc_getAssociatedObject(sc, &kZVHGMap);
    NSUInteger pos = map ? [map indexOfObject:@(idx)] : (NSUInteger)idx;
    NSInteger want = (pos == NSNotFound || pos >= (NSUInteger)sc.numberOfSegments) ? UISegmentedControlNoSegment : (NSInteger)pos;
    if (sc.selectedSegmentIndex != want) sc.selectedSegmentIndex = want;
    zvip_hg_ind_to(sc, want, YES);   // v30：自绘指示器跟到选中位置（拖动中不动）
}

// 宿主下标 → 选中（与真点击同一路径）
static NSString *zvip_hg_select_host(UIViewController *vc, NSInteger hi, BOOL animate) {
    UIView *tab = zvip_hg_tab(vc);
    SEL s1 = sel_registerName("setSelectedIndex:animate:");
    SEL s2 = sel_registerName("selectedSegmentIndex:");
    @try {
        if (tab && [tab respondsToSelector:s1]) {
            ((void (*)(id, SEL, long long, BOOL))objc_msgSend)(tab, s1, (long long)hi, animate);
            return @"-[ZYHomePageSegmentView setSelectedIndex:animate:]";
        } else if ([vc respondsToSelector:s2]) {
            ((void (*)(id, SEL, long long))objc_msgSend)(vc, s2, (long long)hi);
            return @"-[ZYHomePageViewController selectedSegmentIndex:]";
        }
    } @catch (id e) { return @"exception"; }
    return @"none";
}

@interface ZVIPHomeTarget : NSObject
+ (instancetype)shared;
@end
@implementation ZVIPHomeTarget
+ (instancetype)shared { static ZVIPHomeTarget *t; if (!t) t = [ZVIPHomeTarget new]; return t; }
- (void)onSeg:(UISegmentedControl *)sc {
    UIViewController *vc = gHGHome;
    NSInteger pos = sc.selectedSegmentIndex;
    if (!vc || pos < 0) return;
    NSArray<NSNumber *> *map = objc_getAssociatedObject(sc, &kZVHGMap);
    NSInteger i = (map && pos < (NSInteger)map.count) ? map[pos].integerValue : pos;
    zvip_hg_ind_to(sc, pos, YES);
    NSString *how = zvip_hg_select_host(vc, i, YES);
    zvip_once(@"homeglass-select", [NSString stringWithFormat:@"zy homeglass select pos=%ld → hostIdx=%ld via %@ tab=%@ nowHost=%ld",
                                    (long)pos, (long)i, how, NSStringFromClass([zvip_hg_tab(vc) class]), (long)zvip_hg_host_index(vc)]);
    // 宿主可能拦截（例如同页） → 下一轮按宿主真实选中回正
    __weak UIViewController *wv = vc;
    dispatch_async(dispatch_get_main_queue(), ^{ zvip_hg_sync(wv, -1); });
}
- (void)onSearch:(id)b {
    UIViewController *vc = gHGHome;
    if (!vc) return;
    id host = zvip_msg0(vc, "navRightSearchButton");
    if (![host isKindOfClass:[UIControl class]]) host = zvip_ivar(zvip_ivar(vc, "_segmentedView"), "_rightView");
    NSString *how = @"none";
    if ([host isKindOfClass:[UIControl class]] && [(UIControl *)host allTargets].count) {
        [(UIControl *)host sendActionsForControlEvents:UIControlEventTouchUpInside];
        how = [NSString stringWithFormat:@"sendActions %@", NSStringFromClass([host class])];
    } else if ([vc respondsToSelector:sel_registerName("searchAction")]) {
        ((void (*)(id, SEL))objc_msgSend)(vc, sel_registerName("searchAction"));
        how = @"searchAction";
    }
    zvip_once(@"homeglass-search", [NSString stringWithFormat:@"zy homeglass search via %@", how]);
}
@end

// v29：分段 + 搜索放进系统 UIToolbar（透明底），只靠系统给 bar item 画的液态玻璃底板（v28 设备图证实会画）：
// 分段 = customView 项（一组，宽高用约束定死），flexibleSpace 分隔，搜索 = 系统图片项（另一组、圆形）。
// v28 的「类名探测 + ZVipMakeGlass 回退胶囊」已删（探测漏掉系统底板 → 双层胶囊）。
// 布局校正：装好后只读量一遍 toolbar 视图树里两个底板的真实 frame（几何法：包住该项中心、不包住另一项、尺寸贴近该项的最大视图），
// 再改 toolbar 的 x/宽（抵掉系统内容边距 → 两侧到屏幕边 16）、分段宽（两底板间距 8）、分段高（底板高 = 搜索圆高），最多校正 3 轮。

#pragma mark v30 自绘选中指示器（可拖动 + 跟随翻页）
// v29 的选中态背景图被 UISegmentedControl 拉伸成白色方块（圆角丢了）→ v30：分段所有状态的背景图都清空，
// 由 ZVIPSegBox（toolbar 项的 customView）装 [指示器胶囊 (index 0)] + [分段控件]，层级可控：指示器在文字下面。
// 位置以「可见分段坐标」pos（浮点）表示：pos = k → 第 k 段（等宽）。点选 / 宿主同步 → 弹簧动画；
// 拖动 → 跟手（夹在 0..n-1），松手吸附最近段 + 轻震动 + 走宿主真实选中路径；首页横向翻页 → 按 contentOffset 比例跟随。
static const NSInteger kZVHomeBoxTag = 0x5A6717, kZVHomeIndTag = 0x5A6718;
static const CGFloat kZVIndInset = 3;

// v31：指示器 = 与底部原生 UITabBar 选中项一致的半透明灰玻璃（UIGlassEffect 运行时类，非交互）；
// 没有玻璃类 → 纯色回退（浅色 white 0.5 α0.18 / 深色 white 1 α0.18）。无阴影、无白底、无描边。
static BOOL gZVIndGlass = NO;
static UIView *zvip_hg_make_ind(void) {
    Class gcls = NSClassFromString(@"UIGlassEffect");
    UIVisualEffect *eff = nil;
    if (gcls) {
        @try {
            if ([(id)gcls respondsToSelector:sel_registerName("effectWithStyle:")])
                eff = ((id (*)(id, SEL, NSInteger))objc_msgSend)((id)gcls, sel_registerName("effectWithStyle:"), 0);
            if (!eff) eff = [[gcls alloc] init];
            if (eff && [eff respondsToSelector:sel_registerName("setInteractive:")])
                ((void (*)(id, SEL, BOOL))objc_msgSend)(eff, sel_registerName("setInteractive:"), NO);
        } @catch (id e) { eff = nil; }
        if (eff && ![eff isKindOfClass:[UIVisualEffect class]]) eff = nil;
    }
    if (eff) {
        gZVIndGlass = YES;
        UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:eff];
        v.backgroundColor = [UIColor clearColor];
        return v;
    }
    gZVIndGlass = NO;
    UIView *v = [[UIView alloc] initWithFrame:CGRectZero];
    v.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1 alpha:0.18]
                                                                 : [UIColor colorWithWhite:0.5 alpha:0.18];
    }];
    return v;
}

@interface ZVIPSegBox : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *ind;
@property (nonatomic, weak) UISegmentedControl *seg;
@property (nonatomic) CGFloat pos;
@property (nonatomic) BOOL dragging;
@property (nonatomic) CGFloat dragStart;
@property (nonatomic) CFTimeInterval snapUntil;
@property (nonatomic) BOOL hasPos;
@property (nonatomic) BOOL indLogged;
@end

@implementation ZVIPSegBox
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.tag = kZVHomeBoxTag;
        self.backgroundColor = [UIColor clearColor];
        _ind = zvip_hg_make_ind();
        _ind.tag = kZVHomeIndTag;
        _ind.userInteractionEnabled = NO;
        _ind.layer.cornerCurve = kCACornerCurveContinuous;
        _ind.clipsToBounds = YES;
        _ind.hidden = YES;
        [self insertSubview:_ind atIndex:0];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
        pan.delegate = self;
        pan.maximumNumberOfTouches = 1;
        [self addGestureRecognizer:pan];
        [self restyle];
    }
    return self;
}
- (NSInteger)count { return self.seg ? (NSInteger)self.seg.numberOfSegments : 0; }
// v31：按分段控件布局后的真实 frame（box 坐标）算：segW = 分段宽 / 可见段数，x = 分段 x + p*segW
- (CGRect)segRect {
    UISegmentedControl *sc = self.seg;
    if (!sc || sc.superview != self) return CGRectZero;
    return sc.frame;
}
- (CGFloat)segW {
    NSInteger n = [self count];
    CGRect r = [self segRect];
    return (n > 0 && r.size.width >= 1) ? r.size.width / n : 0;
}
- (CGRect)frameForPos:(CGFloat)p {
    NSInteger n = [self count];
    CGRect r = [self segRect];
    if (n <= 0 || r.size.width < 1 || r.size.height < 1) return CGRectZero;
    CGFloat w = r.size.width / n;
    CGRect f = CGRectMake(r.origin.x + w * p + kZVIndInset, r.origin.y + kZVIndInset,
                          w - 2 * kZVIndInset, r.size.height - 2 * kZVIndInset);
    return (f.size.width < 1 || f.size.height < 1) ? CGRectZero : f;
}
- (void)placeInd {
    CGRect f = [self frameForPos:self.pos];
    BOOL show = self.hasPos && !CGRectIsEmpty(f);
    self.ind.hidden = !show;
    if (!show) return;
    if (!CGRectEqualToRect(self.ind.frame, f)) self.ind.frame = f;
    CGFloat r = f.size.height / 2;
    if (self.ind.layer.cornerRadius != r) self.ind.layer.cornerRadius = r;
}
- (void)restyle {
    // v31：无阴影 / 无描边；颜色由玻璃或动态色自己跟随深浅色
    self.ind.layer.shadowOpacity = 0;
    self.ind.layer.shadowPath = nil;
    self.ind.layer.borderWidth = 0;
    self.ind.layer.cornerCurve = kCACornerCurveContinuous;
    self.ind.clipsToBounds = YES;
}
- (void)traitCollectionDidChange:(UITraitCollection *)prev {
    [super traitCollectionDidChange:prev];
    [self restyle];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    UISegmentedControl *sc = self.seg;
    if (sc && sc.superview == self && !CGRectEqualToRect(sc.frame, self.bounds)) sc.frame = self.bounds;
    // v31 层级：容器子视图 = [指示器, 分段]；指示器绝不进分段自己的子视图
    if (self.ind.superview != self) { [self.ind removeFromSuperview]; [self insertSubview:self.ind atIndex:0]; }
    if (self.ind != self.subviews.firstObject) [self sendSubviewToBack:self.ind];
    if (sc && sc.superview == self) {
        [self bringSubviewToFront:sc];
        if (sc.backgroundColor != [UIColor clearColor]) sc.backgroundColor = [UIColor clearColor];
        [sc layoutIfNeeded];   // 让分段先按当前 bounds 排好，再按其真实 bounds 算指示器
    }
    self.ind.userInteractionEnabled = NO;
    [self placeInd];
    NSInteger n = [self count];
    CGRect sr = [self segRect];
    if (!self.indLogged && n > 0 && self.bounds.size.width >= 1 && sr.size.width >= 1 && self.hasPos && !self.ind.hidden) {
        self.indLogged = YES;
        NSMutableString *tree = [NSMutableString string];
        for (UIView *v in sc.subviews)
            [tree appendFormat:@"%@%@(%.0f,%.0f %.0fx%.0f a=%.2f h=%d bg=%@)", tree.length ? @"," : @"", NSStringFromClass([v class]),
                               v.frame.origin.x, v.frame.origin.y, v.frame.size.width, v.frame.size.height, v.alpha, v.hidden,
                               v.backgroundColor ? @"y" : @"n"];
        NSUInteger ii = [self.subviews indexOfObject:self.ind], si = sc ? [self.subviews indexOfObject:sc] : NSNotFound;
        zvip_once(@"homeglass-ind-frame", [NSString stringWithFormat:
            @"zy homeglass ind box=%@ seg=%@ segFrame=%@ count=%ld segW=%.1f ind=%@ pos=%.2f glass=%d order=ind@%ld seg@%ld inSeg=%d segSubs=[%@]",
            NSStringFromCGRect(self.bounds), NSStringFromCGRect(sc.bounds), NSStringFromCGRect(sr), (long)n, [self segW],
            NSStringFromCGRect(self.ind.frame), self.pos, gZVIndGlass, (long)(ii == NSNotFound ? -1 : (NSInteger)ii),
            (long)(si == NSNotFound ? -1 : (NSInteger)si), sc && [self.ind isDescendantOfView:sc], tree]);
    }
}
- (void)moveTo:(CGFloat)p animated:(BOOL)animated {
    if (self.dragging) return;
    NSInteger n = [self count];
    if (n <= 0) return;
    p = MAX(0, MIN(n - 1, p));
    BOOL wasHidden = !self.hasPos;
    if (self.hasPos && fabs(self.pos - p) < 0.001 && !self.ind.hidden) return;
    self.pos = p;
    self.hasPos = YES;
    if (!animated || wasHidden || !self.window) { [self.ind.layer removeAllAnimations]; [self placeInd]; return; }
    self.snapUntil = CACurrentMediaTime() + 0.45;
    [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.4
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ [self placeInd]; } completion:nil];
}
- (void)follow:(CGFloat)p {
    if (self.dragging || !self.hasPos) return;
    NSInteger n = [self count];
    if (n <= 0) return;
    p = MAX(0, MIN(n - 1, p));
    if (fabs(self.pos - p) < 0.002) return;
    [self.ind.layer removeAllAnimations];
    self.pos = p;
    [self placeInd];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (![g isKindOfClass:[UIPanGestureRecognizer class]] || [self count] < 2) return NO;
    CGPoint v = [(UIPanGestureRecognizer *)g velocityInView:self];
    return fabs(v.x) > fabs(v.y);   // 只接横向拖；轻点仍交给分段控件
}
- (void)onPan:(UIPanGestureRecognizer *)g {
    NSInteger n = [self count];
    CGFloat w = [self segW];
    CGFloat x0 = [self segRect].origin.x;
    if (n < 2 || w < 1) return;
    switch (g.state) {
        case UIGestureRecognizerStateBegan: {
            [self.ind.layer removeAllAnimations];
            NSInteger cur = self.seg.selectedSegmentIndex;
            if (!self.hasPos) { self.pos = cur >= 0 ? cur : 0; self.hasPos = YES; }
            // 从指示器上开始 → 从当前位置拖；从别处开始 → 先跳到手指下那段再跟手
            CGFloat touch = ([g locationInView:self].x - x0) / w - 0.5;
            if (fabs(touch - self.pos) > 0.6) self.pos = MAX(0, MIN(n - 1, round(touch)));
            self.dragStart = self.pos;
            self.dragging = YES;
            [self placeInd];
            zvip_once(@"homeglass-pan", [NSString stringWithFormat:@"zy homeglass indicator pan used n=%ld start=%.2f sel=%ld",
                                         (long)n, self.dragStart, (long)cur]);
            break;
        }
        case UIGestureRecognizerStateChanged: {
            self.pos = MAX(0, MIN(n - 1, self.dragStart + [g translationInView:self].x / w));
            [self placeInd];
            break;
        }
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed: {
            CGFloat proj = self.pos + (g.state == UIGestureRecognizerStateEnded ? [g velocityInView:self].x / w * 0.12 : 0);
            NSInteger target = (NSInteger)MAX(0, MIN(n - 1, round(proj)));
            if (g.state != UIGestureRecognizerStateEnded) target = self.seg.selectedSegmentIndex >= 0 ? self.seg.selectedSegmentIndex : target;
            self.dragging = NO;
            UISegmentedControl *sc = self.seg;
            BOOL change = sc && target != sc.selectedSegmentIndex;
            [self moveTo:target animated:YES];
            if (change) {
                UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                [fb impactOccurred];
                sc.selectedSegmentIndex = target;
                [[ZVIPHomeTarget shared] onSeg:sc];   // 与点选同一路径：map → 宿主 setSelectedIndex:animate:
            }
            break;
        }
        default: break;
    }
}
@end

static ZVIPSegBox *zvip_hg_box(UIView *sc) {
    UIView *b = sc.superview;
    return [b isKindOfClass:[ZVIPSegBox class]] ? (ZVIPSegBox *)b : nil;
}

static void zvip_hg_ind_to(UISegmentedControl *sc, NSInteger pos, BOOL animated) {
    ZVIPSegBox *b = zvip_hg_box(sc);
    if (!b) return;
    if (pos < 0) { b.hasPos = NO; [b placeInd]; return; }
    [b moveTo:pos animated:animated];
}

// 宿主页浮点下标 → 可见分段浮点位置（map 升序：宿主下标列表；隐藏页落在相邻可见段之间插值 / 两端夹住）
static CGFloat zvip_hg_host_to_pos(NSArray<NSNumber *> *map, CGFloat hf) {
    NSUInteger n = map.count;
    if (!n) return hf;
    if (hf <= map[0].doubleValue) return 0;
    if (hf >= map[n - 1].doubleValue) return n - 1;
    for (NSUInteger j = 0; j + 1 < n; j++) {
        CGFloat a = map[j].doubleValue, b = map[j + 1].doubleValue;
        if (hf >= a && hf <= b) return j + (b > a ? (hf - a) / (b - a) : 0);
    }
    return n - 1;
}

static const CGFloat kZVHGMargin = 16, kZVHGGap = 8;

static UIImage *zvip_hg_capimg(CGFloat h, UIColor *fill, UIColor *stroke, CGFloat inset, BOOL shadow) {
    CGFloat w = h + 2;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h) format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        if (!fill) return;
        CGRect r = CGRectInset(CGRectMake(0, 0, w, h), inset, inset);
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:r.size.height / 2];
        CGContextRef cg = c.CGContext;
        CGContextSaveGState(cg);
        if (shadow) CGContextSetShadowWithColor(cg, CGSizeMake(0, 1), 3, [UIColor colorWithWhite:0 alpha:0.14].CGColor);
        [fill setFill];
        [p fill];
        CGContextRestoreGState(cg);
        if (stroke) {
            UIBezierPath *sp = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 0.25, 0.25) cornerRadius:r.size.height / 2 - 0.25];
            sp.lineWidth = 0.5;
            [stroke setStroke];
            [sp stroke];
        }
    }];
    return [img resizableImageWithCapInsets:UIEdgeInsetsMake(h / 2, h / 2, h / 2, h / 2) resizingMode:UIImageResizingModeStretch];
}

// 深浅色 / 高度变化时重做图片（图片里的颜色不会自己跟随外观）。正常态 = 透明（无灰轨道），选中 = 实心胶囊（内缩 3，圆角 = 高/2）
static void zvip_hg_style_seg(UISegmentedControl *sc) {
    NSInteger st = sc.traitCollection.userInterfaceStyle;
    CGFloat h = sc.bounds.size.height > 10 ? round(sc.bounds.size.height) : 36;
    NSString *key = [NSString stringWithFormat:@"%ld#%.0f", (long)st, h];
    if ([objc_getAssociatedObject(sc, &kZVHGStyle) isEqualToString:key]) return;
    objc_setAssociatedObject(sc, &kZVHGStyle, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL dark = st == UIUserInterfaceStyleDark;
    (void)dark;
    // v30：所有状态背景图都透明（选中胶囊改由 ZVIPSegBox 的指示器视图画，不再被拉伸成方块）
    UIImage *clear = zvip_hg_capimg(h, nil, nil, 0, NO);
    UIControlState bgs[4] = { UIControlStateNormal, UIControlStateHighlighted, UIControlStateSelected,
                              UIControlStateSelected | UIControlStateHighlighted };
    for (int k = 0; k < 4; k++) [sc setBackgroundImage:clear forState:bgs[k] barMetrics:UIBarMetricsDefault];
    UIImage *div = zvip_hg_capimg(1, nil, nil, 0, NO);
    UIControlState sts[3] = { UIControlStateNormal, UIControlStateSelected, UIControlStateHighlighted };
    for (int a = 0; a < 3; a++)
        for (int b = 0; b < 3; b++)
            [sc setDividerImage:div forLeftSegmentState:sts[a] rightSegmentState:sts[b] barMetrics:UIBarMetricsDefault];
    sc.backgroundColor = [UIColor clearColor];
    // v31：系统自带选中块（selectedSegmentTintColor，浅色默认白色不透明）也清掉 —— 只留 ZVIPSegBox 的指示器
    sc.selectedSegmentTintColor = [UIColor clearColor];
}

static UISegmentedControl *zvip_hg_make_seg(NSArray<NSString *> *titles) {
    UISegmentedControl *sc = [[UISegmentedControl alloc] initWithItems:titles];
    sc.tag = kZVHomeSegTag;
    sc.frame = CGRectMake(0, 0, 240, 36);
    [sc setTitleTextAttributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightMedium],
                                  NSForegroundColorAttributeName: [UIColor secondaryLabelColor] } forState:UIControlStateNormal];
    [sc setTitleTextAttributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
                                  NSForegroundColorAttributeName: [UIColor labelColor] } forState:UIControlStateSelected];
    [sc addTarget:[ZVIPHomeTarget shared] action:@selector(onSeg:) forControlEvents:UIControlEventValueChanged];
    return sc;
}

static UIToolbar *zvip_hg_make_bar(void) {
    UIToolbar *tb = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    tb.tag = kZVHomeBarTag;
    tb.translucent = YES;
    tb.backgroundColor = [UIColor clearColor];
    [tb setBackgroundImage:[UIImage new] forToolbarPosition:UIBarPositionAny barMetrics:UIBarMetricsDefault];
    [tb setShadowImage:[UIImage new] forToolbarPosition:UIBarPositionAny];
    UIToolbarAppearance *ap = [UIToolbarAppearance new];
    [ap configureWithTransparentBackground];
    tb.standardAppearance = ap;
    tb.compactAppearance = ap;
    // iOS 15+ scrollEdge（不用 @available：本工具链没有 __isPlatformVersionAtLeast）
    SEL se1 = sel_registerName("setScrollEdgeAppearance:"), se2 = sel_registerName("setCompactScrollEdgeAppearance:");
    if ([tb respondsToSelector:se1]) ((void (*)(id, SEL, id))objc_msgSend)(tb, se1, ap);
    if ([tb respondsToSelector:se2]) ((void (*)(id, SEL, id))objc_msgSend)(tb, se2, ap);
    tb.tintColor = [UIColor labelColor];
    return tb;
}

static void zvip_bbi_setbool(UIBarButtonItem *it, const char *sel, BOOL v) {
    SEL s = sel_registerName(sel);
    if ([it respondsToSelector:s]) ((void (*)(id, SEL, BOOL))objc_msgSend)(it, s, v);
}

static NSString *zvip_bbi_desc(UIBarButtonItem *it) {
    SEL sb = sel_registerName("sharesBackground");
    NSString *kind = it.customView ? [NSString stringWithFormat:@"custom:%@", NSStringFromClass([it.customView class])]
                                   : (it.image ? @"image" : (it.title ? @"title" : @"space"));
    NSString *shares = [it respondsToSelector:sb] ? [NSString stringWithFormat:@"%d", ((BOOL (*)(id, SEL))objc_msgSend)(it, sb)] : @"n/a";
    return [NSString stringWithFormat:@"{%@ w=%.0f shares=%@}", kind, it.width, shares];
}

// 分段尺寸：customView 的宽高用约束定死（toolbar 按约束量 customView），frame / item.width 同步
// v30：约束加在容器 ZVIPSegBox（toolbar 项的 customView）上，分段铺满容器
static void zvip_hg_seg_size(UISegmentedControl *sc, CGFloat w, CGFloat h) {
    UIView *box = zvip_hg_box(sc);
    if (box) {
        CGRect sf = CGRectMake(0, 0, w, h);
        if (!CGRectEqualToRect(sc.frame, sf)) sc.frame = sf;
        sc = (UISegmentedControl *)box;   // 下面的约束 / frame 作用在容器上
    }
    NSLayoutConstraint *wc = objc_getAssociatedObject(sc, &kZVHGWC), *hc = objc_getAssociatedObject(sc, &kZVHGHC);
    if (!wc) {
        wc = [sc.widthAnchor constraintEqualToConstant:w];
        hc = [sc.heightAnchor constraintEqualToConstant:h];
        wc.priority = UILayoutPriorityRequired - 1;
        hc.priority = UILayoutPriorityRequired - 1;
        wc.active = YES;
        hc.active = YES;
        objc_setAssociatedObject(sc, &kZVHGWC, wc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(sc, &kZVHGHC, hc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (wc.constant != w) wc.constant = w;
    if (hc.constant != h) hc.constant = h;
    CGRect f = sc.frame;
    if (f.size.width != w || f.size.height != h) { f.size = CGSizeMake(w, h); sc.frame = f; }
}

// 装 toolbar 的项：[分段 customView][flexible][搜索]；两组各自 sharesBackground=NO → 两块系统玻璃底板
static void zvip_hg_items(UIToolbar *tb, UISegmentedControl *sc, CGFloat segW, CGFloat segH, BOOL search) {
    ZVIPSegBox *box = zvip_hg_box(sc);
    if (!box) {
        [sc removeFromSuperview];
        box = [[ZVIPSegBox alloc] initWithFrame:CGRectMake(0, 0, segW, segH)];
        box.seg = sc;
        sc.autoresizingMask = UIViewAutoresizingNone;
        [box addSubview:sc];   // 指示器已在 index 0 → 分段在其上
        zvip_once(@"homeglass-indicator", [NSString stringWithFormat:@"zy homeglass indicator installed box=%@ segs=%ld segW=%.0f segH=%.0f",
                                           NSStringFromClass([box class]), (long)sc.numberOfSegments, segW, segH]);
    } else {
        [box removeFromSuperview];
    }
    box.hasPos = NO;
    zvip_hg_seg_size(sc, segW, segH);
    UIBarButtonItem *segItem = [[UIBarButtonItem alloc] initWithCustomView:box];
    segItem.width = segW;
    zvip_bbi_setbool(segItem, "setSharesBackground:", NO);
    NSMutableArray *items = [NSMutableArray arrayWithObject:segItem];
    if (search) {
        UIImage *img = [UIImage systemImageNamed:@"magnifyingglass" withConfiguration:
                        [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]];
        UIBarButtonItem *si = [[UIBarButtonItem alloc] initWithImage:img style:UIBarButtonItemStylePlain
                                                              target:[ZVIPHomeTarget shared] action:@selector(onSearch:)];
        si.tag = kZVHomeSearchTag;
        zvip_bbi_setbool(si, "setSharesBackground:", NO);
        [items addObject:[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil]];
        [items addObject:si];
    }
    [tb setItems:items animated:NO];
}

#pragma mark 布局测量 / 校正（只读扫视图树）

// 搜索项的视图：先 KVC 取 item.view（只读，取不到就算），否则取分段右侧最靠右的小控件
static UIView *zvip_hg_item_view(UIToolbar *tb, UIBarButtonItem *it, UIView *sc) {
    UIView *v = nil;
    @try { id x = [it valueForKey:@"view"]; if ([x isKindOfClass:[UIView class]] && [x isDescendantOfView:tb]) v = x; } @catch (id e) {}
    if (v) return v;
    UIView *best = nil;
    CGFloat bx = -1;
    NSMutableArray *q = [NSMutableArray arrayWithObject:tb];
    for (int n = 0; q.count && n < 600; n++) {
        UIView *c = q[0]; [q removeObjectAtIndex:0];
        if (c == sc) continue;
        if (c != tb && [c isKindOfClass:[UIControl class]] && !c.hidden && c.bounds.size.width < 90 && ![sc isDescendantOfView:c]) {
            CGFloat mx = CGRectGetMaxX([c convertRect:c.bounds toView:tb]);
            if (mx > bx) { bx = mx; best = c; }
        }
        [q addObjectsFromArray:c.subviews];
    }
    return best;
}

// 该项的玻璃底板 frame（nav 坐标）：包住 item 中心、不包住 avoid 点、尺寸贴近 item（宽 ≤ +40、高 ≤ +30）的最大视图；找不到 = item 自己
static CGRect zvip_hg_platter(UIToolbar *tb, UIView *nav, UIView *item, UIView *other, CGPoint avoid, BOOL hasAvoid, NSMutableArray *log) {
    CGRect R = [item convertRect:item.bounds toView:nav];
    CGPoint c = CGPointMake(CGRectGetMidX(R), CGRectGetMidY(R));
    CGRect best = R;
    CGFloat ba = R.size.width * R.size.height;
    NSMutableArray *q = [NSMutableArray arrayWithArray:tb.subviews];
    for (int n = 0; q.count && n < 600; n++) {
        UIView *v = q[0]; [q removeObjectAtIndex:0];
        if (v.hidden || v.alpha < 0.01) continue;
        if (other && (v == other || [v isDescendantOfView:other])) continue;
        CGRect r = [v convertRect:v.bounds toView:nav];
        if (v != item && CGRectContainsPoint(r, c) && !(hasAvoid && CGRectContainsPoint(r, avoid))
            && r.size.width <= R.size.width + 40 && r.size.height <= R.size.height + 30
            && r.size.width >= R.size.width - 1 && r.size.height >= R.size.height - 1) {
            CGFloat a = r.size.width * r.size.height;
            if (log && log.count < 8) [log addObject:[NSString stringWithFormat:@"%@%@", NSStringFromClass([v class]), NSStringFromCGRect(r)]];
            if (a > ba + 0.5) { ba = a; best = r; }
        }
        if (v == item) continue;   // 不往项内部钻
        [q addObjectsFromArray:v.subviews];
    }
    return best;
}

static void zvip_hg_measure(UIToolbar *tb, int pass);

static void zvip_hg_measure_later(UIToolbar *tb, int pass, double delay) {
    __weak UIToolbar *wtb = tb;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIToolbar *t = wtb;
        if (t && gHGActive) @try { zvip_hg_measure(t, pass); } @catch (id e) {}
    });
}

// 量底板 → 校正 kZVHGFix = @[tbX, tbExtraW, segW, segH, done]（toolbar 下次布局按它摆），最多 3 轮校正；最后一轮写一次性日志
static void zvip_hg_measure(UIToolbar *tb, int pass) {
    UIView *nav = tb.superview;
    UISegmentedControl *sc = (UISegmentedControl *)[tb viewWithTag:kZVHomeSegTag];
    if (!nav || !tb.window || ![sc isKindOfClass:[UISegmentedControl class]]) return;
    NSArray *fix = objc_getAssociatedObject(tb, &kZVHGFix);
    if (fix.count != 5 || [fix[4] boolValue]) return;
    [tb layoutIfNeeded];
    UIBarButtonItem *si = nil;
    for (UIBarButtonItem *it in tb.items) if (it.tag == kZVHomeSearchTag) si = it;
    UIView *sv = si ? zvip_hg_item_view(tb, si, sc) : nil;
    CGFloat W = nav.bounds.size.width;
    UIView *segItemV = zvip_hg_box(sc) ?: sc;   // v30：toolbar 项的 customView 是容器
    CGRect segF = [segItemV convertRect:segItemV.bounds toView:nav];
    CGRect srchF = sv ? [sv convertRect:sv.bounds toView:nav] : CGRectNull;
    NSMutableArray *pl = [NSMutableArray array], *ql = [NSMutableArray array];
    CGRect P = zvip_hg_platter(tb, nav, segItemV, sv, CGPointMake(CGRectGetMidX(srchF), CGRectGetMidY(srchF)), sv != nil, pl);
    CGRect S = sv ? zvip_hg_platter(tb, nav, sv, segItemV, CGPointMake(CGRectGetMidX(segF), CGRectGetMidY(segF)), YES, ql) : CGRectNull;
    CGFloat tbX = [fix[0] doubleValue], tbXW = [fix[1] doubleValue], segW = [fix[2] doubleValue], segH = [fix[3] doubleValue];
    CGFloat errL = CGRectGetMinX(P) - kZVHGMargin;
    CGFloat errR = sv ? (W - kZVHGMargin) - CGRectGetMaxX(S) : 0;
    CGFloat dSegW = sv ? (W - 2 * kZVHGMargin - S.size.width - kZVHGGap) - P.size.width : (W - 2 * kZVHGMargin) - P.size.width;
    CGFloat dSegH = sv ? S.size.height - P.size.height : 0;
    CGFloat gap = sv ? CGRectGetMinX(S) - CGRectGetMaxX(P) : -1;
    CGFloat dy = sv ? CGRectGetMidY(P) - CGRectGetMidY(S) : 0;
    BOOL ok = fabs(errL) < 0.75 && fabs(errR) < 0.75 && fabs(dSegW) < 0.75 && fabs(dSegH) < 0.75;
    NSString *line = [NSString stringWithFormat:@"zy homeglass layout pass=%d ok=%d tbW=%.1f tb=%@ navW=%.1f segPlatter=%@ searchPlatter=%@ seg=%@ search=%@(%@) gap=%.1f dy=%.1f errL=%.1f errR=%.1f dSegW=%.1f dSegH=%.1f fix=[x%.1f +w%.1f segW%.1f segH%.1f] segCands=[%@] searchCands=[%@]",
                      pass, ok, tb.bounds.size.width, NSStringFromCGRect(tb.frame), W, NSStringFromCGRect(P), sv ? NSStringFromCGRect(S) : @"-",
                      NSStringFromCGRect(segF), sv ? NSStringFromCGRect(srchF) : @"-", NSStringFromClass([sv class]), gap, dy,
                      errL, errR, dSegW, dSegH, tbX, tbXW, segW, segH, [pl componentsJoinedByString:@" "], [ql componentsJoinedByString:@" "]];
    zvip_dlog(line);
    if (ok || pass >= 3) {
        objc_setAssociatedObject(tb, &kZVHGFix, @[ fix[0], fix[1], fix[2], fix[3], @YES ], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        zvip_once(@"homeglass-layout", line);
        return;
    }
    // 左移抵掉左边距误差；右边沿随 x 平移，再加宽补右误差。无搜索时右侧按左侧对称加宽
    tbX -= errL;
    tbXW += sv ? (errR + errL) : 2 * errL;
    segW = MAX(80, round(segW + dSegW));
    segH = MIN(60, MAX(24, round(segH + dSegH)));
    objc_setAssociatedObject(tb, &kZVHGFix, @[ @(tbX), @(tbXW), @(segW), @(segH), @NO ], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    zvip_hg_seg_size(sc, segW, segH);
    for (UIBarButtonItem *it in tb.items) if (it.customView == segItemV) it.width = segW;
    [nav setNeedsLayout];
    [tb setNeedsLayout];
    zvip_hg_measure_later(tb, pass + 1, 0.25);
}

// 可见分段：宿主下标 → 是否被隐藏（按标题匹配 关注/发现/推荐/视频/图文）
static NSArray<NSNumber *> *zvip_hg_visible(NSArray<NSString *> *titles, NSMutableArray<NSString *> *outTitles, BOOL *allHidden) {
    NSMutableArray<NSNumber *> *map = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        BOOL hide = NO;
        for (int k = 0; k < 5; k++) if (gTopHide[k] && [titles[i] containsString:zvip_top_name(k)]) { hide = YES; break; }
        if (!hide) { [map addObject:@(i)]; [outTitles addObject:titles[i]]; }
    }
    if (allHidden) *allHidden = NO;
    if (!map.count) {   // 宿主现有分段全被隐藏 → 全显示（保底）
        for (NSUInteger i = 0; i < titles.count; i++) { [map addObject:@(i)]; [outTitles addObject:titles[i]]; }
        if (allHidden) *allHidden = YES;
    }
    return map;
}

// v28：频道浮层（-[ZYPostFeedViewController __setupUI] 建 ZYPostFeedChannelHeadCell，isFloat/isFold，y = 顶栏底边，
// 折叠时就是那个「⌄」小圆角标签；refreshChannel 里宿主会 setHidden: 它）→ 顶栏玻璃开时用 alpha=0 + 不接触摸藏起（不跟宿主抢 hidden）
static void zvip_hg_hide_float(UIViewController *pvc, NSString *owner) {
    UIView *fv = zvip_ivar(pvc, "_channelFloatView");
    if (![fv isKindOfClass:[UIView class]]) return;
    if (!objc_getAssociatedObject(fv, &kZVHGFloatAlpha)) {
        objc_setAssociatedObject(fv, &kZVHGFloatAlpha, @[ @(fv.alpha), @(fv.userInteractionEnabled) ], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!gHGFloat) gHGFloat = [NSHashTable weakObjectsHashTable];
        [gHGFloat addObject:fv];
        SEL fs = sel_registerName("isFold");
        BOOL fold = [fv respondsToSelector:fs] ? ((BOOL (*)(id, SEL))objc_msgSend)(fv, fs) : NO;
        zvip_once([NSString stringWithFormat:@"homeglass-float-%@", owner],
                  [NSString stringWithFormat:@"zy homeglass ⌄ hidden %@ view=%@ frame=%@ hidden=%d isFold=%d alpha=%.2f",
                   owner, NSStringFromClass([fv class]), NSStringFromCGRect(fv.frame), fv.hidden, fold, fv.alpha]);
    }
    if (fv.alpha != 0) fv.alpha = 0;
    if (fv.userInteractionEnabled) fv.userInteractionEnabled = NO;
}

static void zvip_hg_float_restore(void) {
    for (UIView *fv in [gHGFloat allObjects]) {
        NSArray *o = objc_getAssociatedObject(fv, &kZVHGFloatAlpha);
        if (o.count == 2) { fv.alpha = [o[0] doubleValue]; fv.userInteractionEnabled = [o[1] boolValue]; }
        objc_setAssociatedObject(fv, &kZVHGFloatAlpha, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [gHGFloat removeAllObjects];
}

#pragma mark 内容铺到顶

static void zvip_hg_header(UIScrollView *sc, BOOL on, NSMutableString *log) {
    id hdr = zvip_msg0(sc, "mj_header");
    if (!hdr) return;
    SEL gA = sel_registerName("isAutomaticallyChangeAlpha"), sA = sel_registerName("setAutomaticallyChangeAlpha:");
    SEL gI = sel_registerName("ignoredScrollViewContentInsetTop");
    if (![hdr respondsToSelector:gA] || ![hdr respondsToSelector:sA]) {
        if (log) [log appendFormat:@" header=%@(no autoAlpha)", NSStringFromClass([hdr class])];
        return;
    }
    if (on) {
        if (objc_getAssociatedObject(sc, &kZVHGHdrAlpha)) return;
        BOOL orig = ((BOOL (*)(id, SEL))objc_msgSend)(hdr, gA);
        objc_setAssociatedObject(sc, &kZVHGHdrAlpha, @(orig), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!orig) ((void (*)(id, SEL, BOOL))objc_msgSend)(hdr, sA, YES);
        if (log) {
            double ig = [hdr respondsToSelector:gI] ? ((double (*)(id, SEL))objc_msgSend)(hdr, gI) : -1;
            [log appendFormat:@" header=%@ ignoredTop=%.0f(kept) autoAlpha=%d→1", NSStringFromClass([hdr class]), ig, orig];
        }
    } else {
        NSNumber *orig = objc_getAssociatedObject(sc, &kZVHGHdrAlpha);
        if (!orig) return;
        ((void (*)(id, SEL, BOOL))objc_msgSend)(hdr, sA, orig.boolValue);
        objc_setAssociatedObject(sc, &kZVHGHdrAlpha, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void zvip_hg_move(UIScrollView *sc, CGFloat d, NSString *owner) {
    CGRect of = sc.frame;
    UIEdgeInsets oi = sc.contentInset;
    NSNumber *moved = objc_getAssociatedObject(sc, &kZVHGMove);
    CGRect f = of;
    f.origin.y -= d;
    f.size.height += d;
    sc.frame = f;
    // 宿主重设过 frame = 之前的上移已被抹掉 → 只记这一次的 d（恢复时不会多加）
    objc_setAssociatedObject(sc, &kZVHGMove, @(d), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!gHGMoved) gHGMoved = [NSHashTable weakObjectsHashTable];
    [gHGMoved addObject:sc];
    if (moved) {   // 宿主把 frame 重设回了顶栏底边：只补 frame，inset 已加过不再加
        zvip_once([NSString stringWithFormat:@"homeglass-reframe-%@", owner],
                  [NSString stringWithFormat:@"zy homeglass content reframe %@ sv=%@ %@→%@ (inset untouched)", owner,
                   NSStringFromClass([sc class]), NSStringFromCGRect(of), NSStringFromCGRect(f)]);
        return;
    }
    UIEdgeInsets in = oi; in.top += d; sc.contentInset = in;
    UIEdgeInsets si = sc.scrollIndicatorInsets; si.top += d; sc.scrollIndicatorInsets = si;
    objc_setAssociatedObject(sc, &kZVHGInset, @(d), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (@available(iOS 11.0, *)) {
        objc_setAssociatedObject(sc, &kZVHGAdj, @(sc.contentInsetAdjustmentBehavior), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        sc.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    }
    // 原本停在顶部 → 保持「第一条在胶囊下」
    if (sc.contentOffset.y <= -oi.top + 1) sc.contentOffset = CGPointMake(sc.contentOffset.x, -in.top);
    NSMutableString *log = [NSMutableString string];
    zvip_hg_header(sc, YES, log);
    zvip_once([NSString stringWithFormat:@"homeglass-content-%@", owner],
              [NSString stringWithFormat:@"zy homeglass content moved %@ sv=%@ %@→%@ insetTop %.0f→%.0f adj→never%@", owner,
               NSStringFromClass([sc class]), NSStringFromCGRect(of), NSStringFromCGRect(f), oi.top, in.top, log]);
}

static void zvip_hg_content(UIViewController *vc, UIView *nav) {
    UIView *root = vc.view;
    UIScrollView *main = zvip_ivar(vc, "_mainScrollView");
    if (!root || ![main isKindOfClass:[UIScrollView class]]) {
        zvip_once(@"homeglass-content-miss", [NSString stringWithFormat:@"zy homeglass content miss main=%@", NSStringFromClass([main class])]);
        return;
    }
    CGFloat top = CGRectGetMaxY([nav.superview convertRect:nav.frame toView:root]);
    CGFloat W = root.bounds.size.width;
    if (top < 20 || top > 200) return;
    for (UIView *page in [main.subviews copy]) {
        if ([page isKindOfClass:[UIImageView class]] || page.bounds.size.width < W * 0.9) continue;   // 滚动条等
        UIViewController *pvc = [page.nextResponder isKindOfClass:[UIViewController class]] ? (UIViewController *)page.nextResponder : nil;
        NSString *owner = NSStringFromClass([(pvc ?: (id)page) class]);
        if (pvc) zvip_hg_hide_float(pvc, owner);
        CGFloat pageTop = CGRectGetMinY([main convertRect:page.frame toView:root]);
        BOOL hit = NO;
        NSMutableArray *q = [NSMutableArray arrayWithObject:page];
        NSMutableArray *dq = [NSMutableArray arrayWithObject:@0];
        while (q.count) {
            UIView *v = q[0]; int dep = [dq[0] intValue];
            [q removeObjectAtIndex:0]; [dq removeObjectAtIndex:0];
            for (UIView *s in v.subviews) {
                if (s.hidden) continue;
                CGRect r = [v convertRect:s.frame toView:root];
                BOOL wide = r.size.width >= W * 0.9;
                if ([s isKindOfClass:[UIScrollView class]]) {
                    UIScrollView *sc = (UIScrollView *)s;
                    if (wide && !sc.pagingEnabled && r.size.height > 200 && fabs(CGRectGetMinY(r) - top) < 1.5) {
                        zvip_hg_move(sc, CGRectGetMinY(r) - pageTop, owner);
                        hit = YES;
                    } else if (objc_getAssociatedObject(sc, &kZVHGMove)) hit = YES;
                    continue;   // 不往滚动视图里钻
                }
                if (wide && r.size.height <= 1.5 && fabs(CGRectGetMinY(r) - top) < 2.0 && s.subviews.count == 0) {
                    zvip_hg_hide(s);   // 顶栏底线（如 ZYPostFeedViewController.navigationLine）
                    continue;
                }
                if (dep < 2) { [q addObject:s]; [dq addObject:@(dep + 1)]; }
            }
        }
        if (!hit) zvip_once([NSString stringWithFormat:@"homeglass-content-skip-%@", owner],
                            [NSString stringWithFormat:@"zy homeglass content skip %@ top=%.0f subs=[%@]", owner, top, zvip_subs_desc(page)]);
    }
}

static void zvip_hg_content_restore(void) {
    for (UIScrollView *sc in [gHGMoved allObjects]) {
        NSNumber *d = objc_getAssociatedObject(sc, &kZVHGMove);
        if (d) {
            CGRect f = sc.frame;
            f.origin.y += d.doubleValue;
            f.size.height = MAX(0, f.size.height - d.doubleValue);
            sc.frame = f;
        }
        NSNumber *ins = objc_getAssociatedObject(sc, &kZVHGInset);
        if (ins) {
            BOOL atTop = sc.contentOffset.y <= -sc.contentInset.top + 1;
            UIEdgeInsets in = sc.contentInset; in.top -= ins.doubleValue; sc.contentInset = in;
            UIEdgeInsets si = sc.scrollIndicatorInsets; si.top -= ins.doubleValue; sc.scrollIndicatorInsets = si;
            if (atTop) sc.contentOffset = CGPointMake(sc.contentOffset.x, -in.top);
        }
        NSNumber *adj = objc_getAssociatedObject(sc, &kZVHGAdj);
        if (adj) { if (@available(iOS 11.0, *)) sc.contentInsetAdjustmentBehavior = (UIScrollViewContentInsetAdjustmentBehavior)adj.integerValue; }
        zvip_hg_header(sc, NO, nil);
        objc_setAssociatedObject(sc, &kZVHGMove, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(sc, &kZVHGInset, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(sc, &kZVHGAdj, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [gHGMoved removeAllObjects];
}

#pragma mark 装 / 拆

static void zvip_hg_restore(UIView *nav, NSString *why) {
    UIView *seg = [nav viewWithTag:kZVHomeSegTag], *srch = [nav viewWithTag:kZVHomeSearchTag], *cap = [nav viewWithTag:kZVHomeCapTag];
    UIView *bar = [nav viewWithTag:kZVHomeBarTag];
    BOOL any = seg || srch || cap || bar || objc_getAssociatedObject(nav, &kZVHGLayerBg) || gHGMoved.count || gHGHidden.count || gHGViews.count || gHGFloat.count;
    if (!any) return;
    [bar removeFromSuperview];
    [seg removeFromSuperview]; [srch removeFromSuperview]; [cap removeFromSuperview];
    zvip_hg_float_restore();
    zvip_tab_hide(zvip_ivar(nav, "_backgroundImageView"), NO);
    zvip_tab_hide(zvip_ivar(nav, "_effectView"), NO);
    zvip_tab_hide(zvip_ivar(nav, "_bottomLine"), NO);
    for (UIView *v in [gHGHidden allObjects]) zvip_tab_hide(v, NO);
    [gHGHidden removeAllObjects];
    id lb = objc_getAssociatedObject(nav, &kZVHGLayerBg);
    if (lb) nav.layer.backgroundColor = [lb isKindOfClass:[UIColor class]] ? ((UIColor *)lb).CGColor : NULL;
    id ct = objc_getAssociatedObject(nav, &kZVHGContents);
    if (ct) nav.layer.contents = [ct isKindOfClass:[NSNull class]] ? nil : ct;
    objc_setAssociatedObject(nav, &kZVHGLayerBg, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(nav, &kZVHGContents, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *v in [gHGViews allObjects]) {
        UIColor *c = objc_getAssociatedObject(v, &kZVHGBg);
        if (c) v.backgroundColor = c;
        objc_setAssociatedObject(v, &kZVHGBg, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [gHGViews removeAllObjects];
    zvip_hg_content_restore();
    gHGActive = NO;
    // v27：每次恢复都带原因（v26 设备日志里开关开着却出现两次 restored，原因不明 → 记下触发方与开关值）
    zvip_dlog([NSString stringWithFormat:@"zy homeglass restored why=%@ enabled=%d homeglass=%d nav=%p",
               why ?: gHGRestoreWhy ?: @"?", gEnabled, gHomeGlass, nav]);
}

// 当前宿主页被隐藏（例如左右滑到了隐藏页）→ 切到第一个可见；每个「宿主页→目标」只试一次防循环，落到可见页时清掉记录
static void zvip_hg_ensure_visible(UIViewController *vc, NSArray<NSNumber *> *map) {
    NSInteger hi = zvip_hg_host_index(vc);
    if (hi < 0 || !map.count) return;
    if ([map containsObject:@(hi)]) { objc_setAssociatedObject(vc, &kZVHGTried, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); return; }
    NSString *tk = [NSString stringWithFormat:@"%ld>%@", (long)hi, map[0]];
    if ([objc_getAssociatedObject(vc, &kZVHGTried) isEqualToString:tk]) return;
    objc_setAssociatedObject(vc, &kZVHGTried, tk, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSInteger target = map[0].integerValue;
    __weak UIViewController *wv = vc;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *v = wv;
        if (!v || !gHGActive) return;
        NSString *how = zvip_hg_select_host(v, target, NO);
        zvip_dlog([NSString stringWithFormat:@"zy homeglass host idx %ld hidden → switch to %ld via %@ now=%ld",
                   (long)hi, (long)target, how, (long)zvip_hg_host_index(v)]);
        zvip_hg_sync(v, -1);
    });
}

static void zvip_hg_apply(UIView *nav, NSString *caller) {
    Class hc = objc_getClass("ZYHomePageViewController");
    UIViewController *vc = zvip_vc_of(nav.superview);
    if (!hc || ![vc isKindOfClass:hc]) return;
    if (!(gEnabled && gHomeGlass)) {
        zvip_hg_restore(nav, [NSString stringWithFormat:@"%@ switch off (enabled=%d homeglass=%d)", caller, gEnabled, gHomeGlass]);
        return;
    }
    UIView *seg = zvip_ivar(vc, "_segmentedView");
    if (![seg isKindOfClass:[UIView class]] || seg.superview != nav) {
        zvip_once(@"homeglass-miss", [NSString stringWithFormat:@"zy homeglass miss seg=%@ super=%@ caller=%@",
                                      NSStringFromClass([seg class]), NSStringFromClass([seg.superview class]), caller]);
        return;   // 不拆已装的（避免布局中途的瞬态把整套拆掉再装）
    }
    gHGHome = vc;
    BOOL first = !gHGActive;
    gHGActive = YES;
    // v26 的玻璃胶囊不要了
    [[nav viewWithTag:kZVHomeCapTag] removeFromSuperview];
    zvip_tab_hide(zvip_ivar(nav, "_backgroundImageView"), YES);
    zvip_tab_hide(zvip_ivar(nav, "_effectView"), YES);
    zvip_tab_hide(zvip_ivar(nav, "_bottomLine"), YES);
    if (!objc_getAssociatedObject(nav, &kZVHGLayerBg)) {
        CGColorRef lb = nav.layer.backgroundColor;
        objc_setAssociatedObject(nav, &kZVHGLayerBg, lb ? (id)[UIColor colorWithCGColor:lb] : (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(nav, &kZVHGContents, nav.layer.contents ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (nav.layer.backgroundColor) nav.layer.backgroundColor = NULL;   // 不走 XCNavigationBar 的 setBackgroundColor:
    if (nav.layer.contents) nav.layer.contents = nil;                  // 会员主题顶图（设在 layer 上）
    // 顶栏里其它全宽的纯色底（非控件）→ 透明
    CGFloat W = nav.bounds.size.width;
    for (UIView *s in nav.subviews) {
        if (s == seg || s.tag == kZVHomeSegTag || s.tag == kZVHomeSearchTag || s.tag == kZVHomeBarTag || [s isKindOfClass:[UIControl class]]) continue;
        if (s.bounds.size.width >= W * 0.8) zvip_hg_clearbg(s);
    }
    // 宿主分段栏整条藏起（视图与对象都留着，选中/搜索仍走它们）
    zvip_hg_hide(seg);

    UIView *tab = zvip_hg_tab(vc);
    NSString *tsrc = nil;
    NSArray<NSString *> *titles = zvip_hg_titles(tab, &tsrc);
    NSMutableArray<NSString *> *vis = [NSMutableArray array];
    BOOL allHidden = NO;
    NSArray<NSNumber *> *map = zvip_hg_visible(titles, vis, &allHidden);
    BOOL search = !gTopHideSearch;
    // 旧版（v27）的独立分段 / 搜索键：不在 toolbar 里的都拆掉
    UIView *oldSeg = [nav viewWithTag:kZVHomeSegTag];
    UIToolbar *tb = (UIToolbar *)[nav viewWithTag:kZVHomeBarTag];
    if (oldSeg && (!tb || ![oldSeg isDescendantOfView:tb])) [oldSeg removeFromSuperview];
    UIView *oldSearch = [nav viewWithTag:kZVHomeSearchTag];
    if ([oldSearch isKindOfClass:[UIButton class]]) [oldSearch removeFromSuperview];
    BOOL fresh = NO;
    if (![tb isKindOfClass:[UIToolbar class]]) {
        tb = zvip_hg_make_bar();
        [nav addSubview:tb];
        fresh = YES;
    }
    // v29 布局：分段栏那一行（seg.frame，已在状态栏/安全区下方）垂直居中；高 = max(44, toolbar 自己要的高)。
    // 水平：kZVHGFix = @[tbX, tbExtraW, segW, segH, done]，初值按「无系统边距、搜索圆 44」估，装好后实测底板再校正
    CGRect row = seg.frame;
    CGFloat bh = MIN(60, MAX(44, ceil([tb sizeThatFits:CGSizeMake(W, 44)].height)));
    NSString *sig = [NSString stringWithFormat:@"%@#%@#%d#%.0f", [vis componentsJoinedByString:@"|"],
                     [map componentsJoinedByString:@","], search, W];
    UISegmentedControl *sc = (UISegmentedControl *)[tb viewWithTag:kZVHomeSegTag];
    BOOL reinstall = ![objc_getAssociatedObject(tb, &kZVHGSig) isEqualToString:sig] || ![sc isKindOfClass:[UISegmentedControl class]];
    NSArray *fix = objc_getAssociatedObject(tb, &kZVHGFix);
    if (reinstall || fix.count != 5) {
        CGFloat w0 = floor(MAX(120, W - 2 * kZVHGMargin - (search ? 44 + kZVHGGap : 0)));
        fix = @[ @0, @0, @(w0), @36, @NO ];
        objc_setAssociatedObject(tb, &kZVHGFix, fix, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat segW = [fix[2] doubleValue], segH = [fix[3] doubleValue];
    CGRect tf = CGRectMake(round([fix[0] doubleValue]), round(CGRectGetMidY(row) - bh / 2), round(W + [fix[1] doubleValue]), bh);
    if (!CGRectEqualToRect(tb.frame, tf)) tb.frame = tf;
    if (reinstall) {
        if (![sc isKindOfClass:[UISegmentedControl class]]) sc = zvip_hg_make_seg(vis);
        else {
            [sc removeAllSegments];
            for (NSUInteger i = 0; i < vis.count; i++) [sc insertSegmentWithTitle:vis[i] atIndex:i animated:NO];
        }
        objc_setAssociatedObject(sc, &kZVHGMap, map, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(sc, &kZVHGStyle, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        zvip_hg_items(tb, sc, segW, segH, search);
        objc_setAssociatedObject(tb, &kZVHGSig, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(vc, &kZVHGTried, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSMutableArray *mp = [NSMutableArray array];
        for (NSUInteger j = 0; j < map.count; j++) [mp addObject:[NSString stringWithFormat:@"%lu→%@(%@)", (unsigned long)j, map[j], vis[j]]];
        NSMutableArray *itd = [NSMutableArray array];
        for (UIBarButtonItem *it in tb.items) [itd addObject:zvip_bbi_desc(it)];
        zvip_dlog([NSString stringWithFormat:@"zy homeglass segment map [%@] hostTitles=[%@] src=%@ allHiddenFallback=%d search=%d items=[%@]",
                   [mp componentsJoinedByString:@" "], [titles componentsJoinedByString:@"|"], tsrc, allHidden, search,
                   [itd componentsJoinedByString:@" "]]);
        zvip_once(@"homeglass-map", [NSString stringWithFormat:@"zy homeglass segment map [%@] hostTitles=[%@] src=%@ tophide=%d%d%d%d%d search=%d",
                                     [mp componentsJoinedByString:@" "], [titles componentsJoinedByString:@"|"], tsrc,
                                     gTopHide[0], gTopHide[1], gTopHide[2], gTopHide[3], gTopHide[4], search]);
        zvip_hg_measure_later(tb, 0, 0.35);
    }
    zvip_hg_style_seg(sc);
    if (nav.subviews.lastObject != tb) [nav bringSubviewToFront:tb];
    zvip_hg_sync(vc, -1);
    zvip_hg_ensure_visible(vc, map);
    if (fresh) {
        zvip_once(@"homeglass-seg", [NSString stringWithFormat:@"zy homeglass toolbar installed titles=[%@] src=%@ tb=%@ segW=%.0f sel=%ld nav=%@ %@ row=%@ tab=%@ right=%@ navsubs=[%@]",
                                     [vis componentsJoinedByString:@"|"], tsrc, NSStringFromCGRect(tf), segW, (long)sc.selectedSegmentIndex,
                                     NSStringFromClass([nav class]), NSStringFromCGRect(nav.frame), NSStringFromCGRect(row),
                                     NSStringFromClass([tab class]), NSStringFromClass([zvip_ivar(seg, "_rightView") class]), zvip_subs_desc(nav)]);
    }
    if (first) zvip_dlog([NSString stringWithFormat:@"zy homeglass applied caller=%@", caller]);
    zvip_hg_content(vc, nav);
}

static IMP gOrigNavLayout = NULL;
static void zvip_navLayout(id self, SEL _cmd) {
    void (*o)(id, SEL) = (void *)gOrigNavLayout;
    if (o) o(self, _cmd);
    UIView *nav = self;
    if (!gHomeGlass && !gHGActive && ![nav viewWithTag:kZVHomeCapTag]) return;   // 开关关、也没装过 → 零开销
    @try { zvip_hg_apply(nav, @"navLayout"); } @catch (id e) {}
}

// 宿主切页（点分段 / 滑动换页 / switchSegmentWithEname: 都经 selectedSegmentTableViewIndex: → changeTopSelectedIndex:）
static IMP gOrigHomeChangeTop = NULL;
static void zvip_homeChangeTop(id self, SEL _cmd, long long idx) {
    void (*o)(id, SEL, long long) = (void *)gOrigHomeChangeTop;
    if (o) o(self, _cmd, idx);
    if (!gHGActive) return;
    @try {
        zvip_hg_sync(self, (NSInteger)idx);
        SEL ns0 = sel_registerName("navigationBar");
        UIView *nb = [self respondsToSelector:ns0] ? ((id (*)(id, SEL))objc_msgSend)(self, ns0) : nil;
        UISegmentedControl *hsc = [nb isKindOfClass:[UIView class]] ? (UISegmentedControl *)[nb viewWithTag:kZVHomeSegTag] : nil;
        NSArray *hmap = [hsc isKindOfClass:[UISegmentedControl class]] ? objc_getAssociatedObject(hsc, &kZVHGMap) : nil;
        if (hmap) zvip_hg_ensure_visible(self, hmap);
    } @catch (id e) {}
    __weak UIViewController *wv = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *vc = wv;
        SEL ns = sel_registerName("navigationBar");
        if (!vc || !gHGActive || ![vc respondsToSelector:ns]) return;
        UIView *nav = ((id (*)(id, SEL))objc_msgSend)(vc, ns);
        @try { if ([nav isKindOfClass:[UIView class]]) zvip_hg_content(vc, nav); } @catch (id e) {}
    });
}

// v30：首页横向翻页（-[ZYHomePageViewController mainScrollView] = ZYHomePageScrollView，pagingEnabled，delegate = 首页 VC，
// 子页帧 (W*i,0,W,h)；VC 自己实现 scrollViewDidScroll:）→ 只在用户拖 / 减速时按 offset.x/W 比例移动指示器；
// 程序滚动（点选后宿主 setContentOffset）不跟，避免和吸附动画打架；自己的拖动进行中也不跟。
static IMP gOrigHomeDidScroll = NULL;
static void zvip_homeDidScroll(id self, SEL _cmd, UIScrollView *sv) {
    void (*o)(id, SEL, id) = (void *)gOrigHomeDidScroll;
    if (o) o(self, _cmd, sv);
    if (!gHGActive || ![sv isKindOfClass:[UIScrollView class]]) return;
    @try {
        if (sv != zvip_ivar(self, "_mainScrollView")) return;
        CGFloat W = sv.bounds.size.width;
        if (W < 1) return;
        SEL ns = sel_registerName("navigationBar");
        UIView *nav = [self respondsToSelector:ns] ? ((id (*)(id, SEL))objc_msgSend)(self, ns) : nil;
        UISegmentedControl *sc = [nav isKindOfClass:[UIView class]] ? (UISegmentedControl *)[nav viewWithTag:kZVHomeSegTag] : nil;
        ZVIPSegBox *box = [sc isKindOfClass:[UISegmentedControl class]] ? zvip_hg_box(sc) : nil;
        if (!box) return;
        NSArray<NSNumber *> *map = objc_getAssociatedObject(sc, &kZVHGMap);
        zvip_once(@"homeglass-paging", [NSString stringWithFormat:@"zy homeglass paging sv=%@ pages=%.1f paging=%d visibleSegs=%lu map=[%@]",
                                        NSStringFromClass([sv class]), sv.contentSize.width / W, sv.pagingEnabled,
                                        (unsigned long)sc.numberOfSegments, [map componentsJoinedByString:@","]]);
        BOOL user = sv.isTracking || sv.isDragging || sv.isDecelerating;
        if (!user || box.dragging) return;
        if (!sv.isTracking && CACurrentMediaTime() < box.snapUntil) return;
        CGFloat hf = sv.contentOffset.x / W;
        [box follow:map ? zvip_hg_host_to_pos(map, hf) : hf];
    } @catch (id e) {}
}

static void zvip_hg_refresh(void) {
    UITabBarController *c = (UITabBarController *)gTabCtrl;
    if (![c isKindOfClass:[UITabBarController class]]) return;
    Class hc = objc_getClass("ZYHomePageViewController");
    for (UIViewController *vc in c.viewControllers) {
        if (!hc || ![vc isKindOfClass:hc] || !vc.isViewLoaded) continue;
        SEL ns = sel_registerName("navigationBar");
        if (![vc respondsToSelector:ns]) continue;
        UIView *nav = ((id (*)(id, SEL))objc_msgSend)(vc, ns);
        if ([nav isKindOfClass:[UIView class]]) {
            @try { zvip_hg_apply(nav, @"panelSwitch"); } @catch (id e) {}
            [nav setNeedsLayout];
        }
    }
}

static void zvip_tab_refresh(void) {
    UIViewController *c = gTabCtrl;
    if (!c) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { zvip_native_apply(c); } @catch (id e) {}
        zvip_hg_refresh();
        [c.view setNeedsLayout];
    });
}

static IMP gOrigTabLayout = NULL;
static void zvip_tabLayout(id self, SEL _cmd) {
    void (*o)(id, SEL) = (void *)gOrigTabLayout;
    if (o) o(self, _cmd);
    gTabCtrl = self;
    @try { zvip_native_apply(self); } @catch (id e) {}
}

static IMP gOrigTabSetSel = NULL;
static void zvip_tabSetSel(id self, SEL _cmd, unsigned long long idx) {
    void (*o)(id, SEL, unsigned long long) = (void *)gOrigTabSetSel;
    if (o) o(self, _cmd, idx);
    gTabCtrl = self;
    if (zvip_native_active()) {
        __weak id ws = self;
        dispatch_async(dispatch_get_main_queue(), ^{ @try { zvip_native_sync_selection(ws); } @catch (id e) {} });
        zvip_fill_schedule();
    }
}

// v30：ZYTabBarController 自己实现了 viewDidAppear:（7.5.11 classlist 已核对）→ 出现后排重试铺满
static IMP gOrigTabDidAppear = NULL;
static void zvip_tabDidAppear(id self, SEL _cmd, BOOL animated) {
    void (*o)(id, SEL, BOOL) = (void *)gOrigTabDidAppear;
    if (o) o(self, _cmd, animated);
    gTabCtrl = self;
    if (zvip_fill_active()) zvip_fill_kick(@"tabDidAppear");
}

static void zvip_diag_bridge(NSString *s) {
    if (gDiag) zvip_dlog(s);
    else ZLOG("%@", s);
}

#pragma mark - 安装

static void zvip_install_hooks(void) {
    gOrigIsVip    = zvip_hook("XCAccount", "isVip", (IMP)zvip_isVip);
    gOrigVipModel = zvip_hook("XCAccount", "vipModel", (IMP)zvip_vipModel);
    zvip_hook("ZYVipModel", "status", (IMP)zvip_ll_1);
    zvip_hook("ZYVipModel", "due", (IMP)zvip_far_date);
    zvip_hook("ZYVipModel", "expire_str", (IMP)zvip_str_expire);
    gOrigFunnyStatic = zvip_hook("ZYVipModel", "funny_avatar_static", (IMP)zvip_funny_static);
    gOrigFunnyAnim   = zvip_hook("ZYVipModel", "funny_avatar_animation", (IMP)zvip_funny_anim);
    gOrigFunnyEid    = zvip_hook("ZYVipModel", "funny_avatar_eid", (IMP)zvip_funny_eid);
    gOrigAvatarImageUrl = zvip_hook("XCAccount", "avatarImageUrl", (IMP)zvip_avatarImageUrl);
    zvip_hook("ZYVIPJurisdictionModel", "package", (IMP)zvip_ll_max);

    zvip_hook("ZYVIPManager", "canPerformVipTheme", (IMP)zvip_B_no);
    zvip_hook("ZYCustomThemeManager", "enableVipStyle", (IMP)zvip_B_no);
    zvip_hook("ZYCustomThemeManager", "setEnableVipStyle:", (IMP)zvip_v_noop);
    zvip_hook("ZYTabBarController", "tabbar_translateToVip", (IMP)zvip_v_noop);
    zvip_hook("ZYTabBarController", "vipThemeDidChange", (IMP)zvip_v_noop);

    zvip_hook("ZYUserVipTableViewModel", "isVip", (IMP)zvip_B_yes);
    zvip_hook("ZYHeadOwnerViewViewModel", "hasVipLogo", (IMP)zvip_B_yes);
    zvip_hook("ZYMessageMemberModel", "isVip", (IMP)zvip_B_yes);
    zvip_hook("ZYPostDetailNovelVipCellLayout", "isVIPNovel", (IMP)zvip_B_yes);
    zvip_hook("TBComment", "hasVipEmoji", (IMP)zvip_B_yes);
    zvip_hook("ZYSubReview", "hasVipEmoji", (IMP)zvip_B_yes);

    gOrigVipPrompt = zvip_hook("XCAccountManager", "vip_prompt", (IMP)zvip_vip_prompt);
    zvip_hook("XCAccountManager", "updateNickName:success:failure:", (IMP)zvip_updateNickName);
    gOrigAdEnable = zvip_hook("XCAdContext", "isEnableWithADType:", (IMP)zvip_adEnable);
    zvip_hook("XCAccountManager", "checkCanUpdateNickNameWithSuccess:failure:",
              (IMP)zvip_checkCanUpdateNickName);

    // 诊断用（诊断模式下才真正打日志）
    gOrigDataTaskReq = zvip_hook("NSURLSession", "dataTaskWithRequest:completionHandler:",
                                 (IMP)zvip_dataTaskWithRequest);
    gOrigPush = zvip_hook("UINavigationController", "pushViewController:animated:", (IMP)zvip_pushVC);
    gOrigTranslateToVip = zvip_hook("ZYVIPManager", "translateToVip", (IMP)zvip_translateToVip);
    gOrigViewDidAppear = zvip_hook("UIViewController", "viewDidAppear:", (IMP)zvip_viewDidAppear);
    gOrigSendEvent = zvip_hook("UIWindow", "sendEvent:", (IMP)zvip_sendEvent);
    // v23 底栏：真实选择器（tieba 7.5.11 classlist 已核对）
    // v25 原生底栏：viewDidLayoutSubviews（装/拆）+ setSelectedIndex:（同步选中态）；开关关时只透传
    gOrigTabLayout = zvip_hook("ZYTabBarController", "viewDidLayoutSubviews", (IMP)zvip_tabLayout);
    gOrigTabSetSel = zvip_hook("ZYTabBarController", "setSelectedIndex:", (IMP)zvip_tabSetSel);
    gOrigTabDidAppear = zvip_hook("ZYTabBarController", "viewDidAppear:", (IMP)zvip_tabDidAppear);
    // v26 首页顶栏玻璃：XCNavigationBar 自己实现了 layoutSubviews（7.5.11 classlist 已核对），开关关时只透传
    gOrigNavLayout = zvip_hook("XCNavigationBar", "layoutSubviews", (IMP)zvip_navLayout);
    // v27：宿主切页收尾（selectedSegmentTableViewIndex: 末尾调用，宿主里是空实现）→ 同步原生分段选中态 + 新挂子页铺到顶
    gOrigHomeChangeTop = zvip_hook("ZYHomePageViewController", "changeTopSelectedIndex:", (IMP)zvip_homeChangeTop);
    // v30：首页翻页时指示器跟随（ZYHomePageViewController 自己实现 scrollViewDidScroll:，7.5.11 classlist 已核对）
    gOrigHomeDidScroll = zvip_hook("ZYHomePageViewController", "scrollViewDidScroll:", (IMP)zvip_homeDidScroll);
    gOrigPresent = zvip_hook("UIViewController", "presentViewController:animated:completion:",
                             (IMP)zvip_presentVC);

    // Flutter 会员页：改 ZYOFMCHttp 返回的 JSON，让 priv_info.package 变成 2100 年
    gOrigHttpPost     = zvip_hook("ZYOFMCHttp", "post:result:", (IMP)zvip_http_post);
    gOrigHttpGet      = zvip_hook("ZYOFMCHttp", "get:result:", (IMP)zvip_http_get);
    gOrigHttpPostPath = zvip_hook("ZYOFMCHttp", "postPath:result:", (IMP)zvip_http_postPath);
    gOrigHttpGetPath  = zvip_hook("ZYOFMCHttp", "getPath:result:", (IMP)zvip_http_getPath);

    // H5（个性图标等）：webview 里 isVip 一律 YES + 注入 JS 改写返回 JSON 的 vip 字段
    zvip_hook("ZYWebViewController", "isVip", (IMP)zvip_B_yes);
    gOrigAddUserScript = zvip_hook("WKUserContentController", "addUserScript:", (IMP)zvip_addUserScript);
    gOrigWKLoad = zvip_hook("WKWebView", "loadRequest:", (IMP)zvip_wkLoadRequest);
}

__attribute__((constructor))
static void zvip_bootstrap(void) {
    @autoreleasepool {
        zvip_load_prefs();
        gCompatOrig = ZVipHostCompatFlag();
        gZVipDiagFn = zvip_diag_bridge;
        (void)zvip_glow_dir();
        zvip_install_hooks();
        // v30：启动 / 回前台 → 底栏下铺满重试（以前只在页面出现 / 切 tab 时铺，启动和回前台后白底一直在，直到开设置面板）
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *n) { zvip_fill_kick(@"didBecomeActive"); }];
        [nc addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *n) { zvip_fill_kick(@"willEnterForeground"); }];
        ZLOG("%@ ready, hooks=%d", ZVIP_VERSION, gHookCount);
        zvip_once(@"boot", [NSString stringWithFormat:@"zy %@ boot hooks=%d nativebar=%d tabhide=%d%d%d%d%d mediamenu=%d fill=%d homeglass=%d zoom=%d haptics=%d glass=%@",
                   ZVIP_VERSION, gHookCount, gNativeBar, gTabHide[0], gTabHide[1], gTabHide[2], gTabHide[3], gTabHide[4],
                   gMediaMenu, gNativeFill, gHomeGlass, gZVipEditZoom, gZVipHaptics, NSClassFromString(@"UIGlassEffect") ? @"native" : @"blur"]);
        // v25 一次性：兼容模式状态（1 = 系统按旧设计跑，UIGlassEffect/原生 tab 栏会退化成模糊）
        zvip_once(@"compat", [NSString stringWithFormat:@"zy compat UIDesignRequiresCompatibility=%ld (-1 未设置) → %@",
                   (long)gCompatOrig, gCompatOrig == 1 ? @"legacy design (glass→blur)" : @"new design"]);
    }
}
