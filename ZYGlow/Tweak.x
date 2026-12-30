// ZuiyouVip.x v5 — 最右 7.5.11
// 修复：悬浮窗全屏拦截点击 —— 用 ZVIPWindow 子类重写 hitTest:，只有按钮区域才吃触摸，其它点透传
// 新增：诊断模式（gDiag）—— 记录页面跳转 / 网络请求与响应 / hook 明细，可一键导出 txt 并复制到剪贴板
// 新增：设置面板加入「开启/关闭诊断」「导出诊断报告」「清空诊断日志」

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>

extern void ZVipShowImageMenu(UIImage *img, UIViewController *presenter);

#define ZLOG(fmt, ...) do { if (gVerbose) NSLog(@"[ZVIP] " fmt, ##__VA_ARGS__); } while (0)

static BOOL gEnabled   = YES;
static BOOL gHidePromo = YES;
static BOOL gVerbose   = YES;
static BOOL gDiag      = NO;
static BOOL gFloatTab  = YES;
static BOOL gHidePub   = NO;
static int  gHookCount = 0;

static NSMutableArray<NSString *> *gDiagLines = nil;
static NSMutableArray<NSString *> *gHookedList = nil;

#pragma mark - 配置

static void zvip_load_prefs(void) {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:@"zvip_enabled"])   gEnabled   = [d boolForKey:@"zvip_enabled"];
    if ([d objectForKey:@"zvip_hidepromo"]) gHidePromo = [d boolForKey:@"zvip_hidepromo"];
    if ([d objectForKey:@"zvip_verbose"])   gVerbose   = [d boolForKey:@"zvip_verbose"];
    if ([d objectForKey:@"zvip_diag"])      gDiag      = [d boolForKey:@"zvip_diag"];
}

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
    if (gDiagLines.count > 500) [gDiagLines removeObjectAtIndex:0];
    zvip_glow_append(line);
    NSLog(@"[ZVIP][D] %@", s);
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

#pragma mark - 设置面板（三指长按呼出）

static UIWindow *gPanelWin = nil;

static void zvip_do_export(UIViewController *presenter) {
    NSMutableString *s = [NSMutableString string];
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    UIDevice *dev = [UIDevice currentDevice];
    [s appendString:@"==== ZVIP 诊断报告 ====\n"];
    [s appendFormat:@"时间: %@\n", [NSDate date]];
    [s appendFormat:@"设备: %@ %@\n", dev.name, dev.model];
    [s appendFormat:@"系统: %@ %@\n", dev.systemName, dev.systemVersion];
    [s appendFormat:@"App: %@ %@ (%@)\n",
        info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"],
        info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"]];
    [s appendFormat:@"bundle: %@\n", [[NSBundle mainBundle] bundleIdentifier]];
    [s appendFormat:@"开关: enabled=%d hidepromo=%d verbose=%d diag=%d\n",
        gEnabled, gHidePromo, gVerbose, gDiag];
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

@interface ZVIPPanelVC : UIViewController
@property (nonatomic, strong) UIView *card;
@end

@implementation ZVIPPanelVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
    UITapGestureRecognizer *bg = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)];
    [self.view addGestureRecognizer:bg];
    [self rebuild];
}

- (void)close {
    gPanelWin.hidden = YES;
    gPanelWin = nil;
}

- (void)rebuild {
    [self.card removeFromSuperview];
    CGFloat W = [UIScreen mainScreen].bounds.size.width;
    CGFloat cw = W - 48;
    NSArray *titles = @[
        [NSString stringWithFormat:@"会员状态 · %@", gEnabled ? @"开" : @"关"],
        [NSString stringWithFormat:@"隐藏开通横幅 · %@", gHidePromo ? @"开" : @"关"],
        [NSString stringWithFormat:@"诊断模式 · %@", gDiag ? @"开" : @"关"],
        @"导出诊断报告",
        @"清空诊断日志（ZYGlow）",
        @"清除假头像（恢复原头像）",
        [NSString stringWithFormat:@"NSLog · %@", gVerbose ? @"开" : @"关"],
        [NSString stringWithFormat:@"悬浮底栏 · %@", gFloatTab ? @"开" : @"关"],
        [NSString stringWithFormat:@"隐藏＋按钮 · %@", gHidePub ? @"开" : @"关"]
    ];
    NSArray *symbols = @[@"crown.fill", @"eye.slash.fill", @"waveform.path.ecg", @"doc.text.fill",
                         @"trash.fill", @"person.crop.circle.badge.xmark", @"terminal.fill",
                         @"rectangle.bottomthird.inset.filled", @"plus.circle"];
    CGFloat rowH = 52, gap = 8, top = 74, bottom = 18;
    CGFloat ch = top + titles.count * (rowH + gap) - gap + bottom;
    CGRect cf = CGRectMake((W - cw) / 2.0, ([UIScreen mainScreen].bounds.size.height - ch) / 2.0, cw, ch);
    UIView *card = [[UIView alloc] initWithFrame:cf];
    card.layer.cornerRadius = 32;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    card.backgroundColor = [UIColor clearColor];
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;

    UIVisualEffectView *glass = nil;
    Class gcls = NSClassFromString(@"UIGlassEffect");
    id eff = nil;
    if (gcls) {
        if ([(id)gcls respondsToSelector:sel_registerName("effectWithStyle:")]) {
            eff = ((id (*)(id, SEL, long long))objc_msgSend)((id)gcls, sel_registerName("effectWithStyle:"), 0);
        }
        if (!eff) {
            @try { eff = [[gcls alloc] init]; } @catch (id e) {}
        }
        if (eff && [(id)eff respondsToSelector:sel_registerName("setInteractive:")]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(eff, sel_registerName("setInteractive:"), YES);
        }
    }
    if (eff) {
        glass = [[UIVisualEffectView alloc] initWithEffect:eff];
        glass.frame = card.bounds;
        glass.layer.cornerRadius = 32;
        glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.clipsToBounds = YES;
        [card addSubview:glass];
    }
    if (!glass) {
        UIVisualEffectView *bl = [[UIVisualEffectView alloc] initWithEffect:
            [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        bl.frame = card.bounds;
        bl.layer.cornerRadius = 32;
        bl.layer.cornerCurve = kCACornerCurveContinuous;
        bl.clipsToBounds = YES;
        [card addSubview:bl];
    }

    // header
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(24, 20, cw - 100, 28)];
    t.text = @"ZYGlow";
    t.font = [UIFont systemFontOfSize:21 weight:UIFontWeightBold];
    t.textColor = [UIColor labelColor];
    [card addSubview:t];
    UILabel *st = [[UILabel alloc] initWithFrame:CGRectMake(24, 47, 200, 16)];
    st.text = @"最右会员 · 本地版";
    st.font = [UIFont systemFontOfSize:12];
    st.textColor = [UIColor secondaryLabelColor];
    [card addSubview:st];
    UIButton *x = [UIButton buttonWithType:UIButtonTypeCustom];
    x.frame = CGRectMake(cw - 52, 14, 38, 38);
    x.backgroundColor = [UIColor colorWithWhite:1 alpha:0.55];
    x.layer.cornerRadius = 19;
    [x setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    x.tintColor = [UIColor labelColor];
    [x addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:x];

    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(14, top + i * (rowH + gap), cw - 28, rowH);
        b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.45];
        b.layer.cornerRadius = 18;
        b.layer.cornerCurve = kCACornerCurveContinuous;
        b.tag = i + 1;
        [b addTarget:self action:@selector(onRow:) forControlEvents:UIControlEventTouchUpInside];
        UIImage *img = [UIImage systemImageNamed:symbols[i]];
        [b setImage:img forState:UIControlStateNormal];
        b.tintColor = [UIColor colorWithRed:1 green:0.35 blue:0.2 alpha:1];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 0);
        b.titleEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 0);
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        [card addSubview:b];
    }
    [self.view addSubview:card];
    self.card = card;
}

- (void)onRow:(UIButton *)b {
    NSInteger i = b.tag;
    if (i == 1) { gEnabled = !gEnabled; }
    else if (i == 2) { gHidePromo = !gHidePromo; }
    else if (i == 3) { gDiag = !gDiag; }
    else if (i == 4) { zvip_do_export(self); return; }
    else if (i == 5) { zvip_glow_clear(); }
    else if (i == 6) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        [ud removeObjectForKey:@"zvip_funny_eid"];
        [ud removeObjectForKey:@"zvip_funny_img"];
        [ud removeObjectForKey:@"zvip_funny_anim"];
        [ud synchronize];
    }
    else if (i == 7) { gVerbose = !gVerbose; }
    else if (i == 8) { gFloatTab = !gFloatTab; zvip_save_pref(@"zvip_floattab", gFloatTab); }
    else if (i == 9) { gHidePub = !gHidePub; zvip_save_pref(@"zvip_hidepub", gHidePub); }
    [self rebuild];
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

@interface ZVIPHost : NSObject
@end
static void zvip_tri_fire(NSTimer *tm);
static void zvip_img_fire(NSTimer *tm);

@implementation ZVIPHost
- (void)onTimer:(NSTimer *)t { zvip_tri_fire(t); }
- (void)onImgTimer:(NSTimer *)t { zvip_img_fire(t); }
+ (instancetype)shared {
    static ZVIPHost *h; static dispatch_once_t once;
    dispatch_once(&once, ^{ h = [ZVIPHost new]; });
    return h;
}
- (void)onTriple:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) zvip_show_panel();
}
@end

static NSTimer *gTriTimer = nil;

static void zvip_tri_fire(NSTimer *tm) {
    gTriTimer = nil;
    zvip_show_panel();
}

static IMP gOrigSendEvent = NULL;
static void zvip_sendEvent(id self, SEL _cmd, UIEvent *event) {
    @try {
        if (gEnabled && [event isKindOfClass:[UIEvent class]]) {
            NSUInteger n = 0;
            for (UITouch *t in [event allTouches]) {
                UITouchPhase p = t.phase;
                if (p == UITouchPhaseBegan || p == UITouchPhaseMoved || p == UITouchPhaseStationary) n++;
            }
            NSUInteger n2 = 0;
            CGPoint pt = CGPointZero;
            for (UITouch *t in [event allTouches]) {
                UITouchPhase p = t.phase;
                if (p == UITouchPhaseBegan || p == UITouchPhaseMoved || p == UITouchPhaseStationary) {
                    n2++;
                    if (n2 == 1) pt = [t locationInView:nil];
                }
            }
            if (n2 >= 2 && n2 < 3) {
                gImgPoint = pt;
                if (!gImgTimer) {
                    gImgTimer = [NSTimer scheduledTimerWithTimeInterval:0.6 target:[ZVIPHost shared]
                                                              selector:@selector(onImgTimer:) userInfo:nil repeats:NO];
                }
            } else if (gImgTimer) {
                [gImgTimer invalidate];
                gImgTimer = nil;
            }
            if (n >= 3) {
                if (!gTriTimer) {
                    gTriTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:[ZVIPHost shared]
                                                              selector:@selector(onTimer:) userInfo:nil repeats:NO];
                }
            } else if (gTriTimer) {
                [gTriTimer invalidate];
                gTriTimer = nil;
            }
        }
    } @catch (id e) {}
    void (*o)(id, SEL, id) = (void *)gOrigSendEvent;
    if (o) o(self, _cmd, event);
}

#pragma mark - 双指长按图片 / 悬浮底栏

static NSTimer *gImgTimer = nil;
static CGPoint gImgPoint = CGPointZero;

static UIImage *zvip_image_in_view(UIView *v) {
    UIView *cur = v;
    for (int i = 0; i < 8 && cur; i++) {
        if ([cur isKindOfClass:[UIImageView class]]) {
            UIImage *img = ((UIImageView *)cur).image;
            if (img) return img;
        }
        if ([cur respondsToSelector:sel_registerName("image")]) {
            @try {
                id img = [cur valueForKey:@"image"];
                if ([img isKindOfClass:[UIImage class]]) return img;
            } @catch (id e) {}
        }
        if ([cur respondsToSelector:sel_registerName("currentImage")]) {
            @try {
                id img = [cur valueForKey:@"currentImage"];
                if ([img isKindOfClass:[UIImage class]]) return img;
            } @catch (id e) {}
        }
        cur = cur.superview;
    }
    return nil;
}

static void zvip_img_fire(NSTimer *tm) {
    gImgTimer = nil;
    @try {
        UIWindow *w = nil;
        for (UIWindow *win in [UIApplication sharedApplication].windows) {
            if (win.windowLevel == UIWindowLevelNormal && win.rootViewController) { w = win; break; }
        }
        if (!w) return;
        UIView *hit = [w hitTest:gImgPoint withEvent:nil];
        UIImage *img = zvip_image_in_view(hit);
        if (img) ZVipShowImageMenu(img, nil);
    } @catch (id e) {}
}

static IMP gOrigTabLayout = NULL;
static void zvip_tabLayout(id self, SEL _cmd) {
    void (*o)(id, SEL) = (void *)gOrigTabLayout;
    if (o) o(self, _cmd);
    if (!gEnabled) return;
    @try {
        if (gHidePub) {
            id pb = [self valueForKey:@"publisherButton"];
            if ([pb isKindOfClass:[UIView class]]) ((UIView *)pb).hidden = YES;
        }
    } @catch (id e) {}
    if (!gFloatTab) return;
    @try {
        UITabBar *tb = nil;
        for (UIView *v in [self view].subviews) {
            if ([v isKindOfClass:[UITabBar class]]) { tb = (UITabBar *)v; break; }
        }
        if (!tb) {
            for (UIView *v in [self view].subviews) {
                for (UIView *s2 in v.subviews) {
                    if ([s2 isKindOfClass:[UITabBar class]]) { tb = (UITabBar *)s2; break; }
                }
                if (tb) break;
            }
        }
        if (!tb) return;
        CGRect sb = [UIScreen mainScreen].bounds;
        CGFloat h = 58, inset = 14, bottom = 22;
        tb.frame = CGRectMake(inset, sb.size.height - h - bottom, sb.size.width - inset * 2, h);
        tb.layer.cornerRadius = h / 2.0;
        tb.layer.cornerCurve = kCACornerCurveContinuous;
        tb.clipsToBounds = YES;
        UITabBarAppearance *ap = [[UITabBarAppearance alloc] init];
        [ap configureWithDefaultBackground];
        ap.backgroundEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        ap.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
        ap.shadowColor = [UIColor clearColor];
        tb.standardAppearance = ap;
        if ([tb respondsToSelector:sel_registerName("setScrollEdgeAppearance:")])
            ((void (*)(id, SEL, id))objc_msgSend)(tb, sel_registerName("setScrollEdgeAppearance:"), ap);
    } @catch (id e) {}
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
    gOrigTabLayout = zvip_hook("ZYTabBarController", "viewDidLayoutSubviews", (IMP)zvip_tabLayout);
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
        (void)zvip_glow_dir();
        zvip_install_hooks();
            ZLOG("v5 ready, hooks=%d", gHookCount);
    }
}
