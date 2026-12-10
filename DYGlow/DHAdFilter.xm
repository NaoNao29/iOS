// DHAdFilter.xm — DYGlow v1.9-9: 广告（首页推荐特殊卡片 + 抖音过滤广告）。
//
// DYKiller 0.7.7 (MIT) ContentFilter 的移植，只取用户要的两部分：
//   ① 特殊卡片：总开关 + 热点 / 创作引导 / 电商 / 游戏 / 社交推荐 / 兴趣推荐 / 小程序
//      （DKContentFilterCards / DKSpecialCardInsertGate / DKRecommendationFilter /
//       DKRecommendationSourceHooks / DKContentFilterSource）
//   ② 抖音过滤广告（DKContentFilterAds / DKAdModelFilter / DKAdListFilter / DKSplashAdFilter）
// 未移植：低赞过滤、推荐页移除直播、音乐 / 文章 / 商家笔记过滤。
// 每个 hook 先校验方法签名，宿主没有该方法就不装。
//
// MIT License
//
// Copyright (c) 2026 Hierarch
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <os/lock.h>
#import <stdlib.h>
#import <string.h>

extern id DHPrefObjectShared(NSString *key);

// ---------- card kinds ----------
typedef NS_ENUM(NSUInteger, DHAFCardKind) {
    DHAFCardHotspot,
    DHAFCardCreation,
    DHAFCardEcommerce,
    DHAFCardGame,
    DHAFCardSocial,
    DHAFCardInterest,
    DHAFCardMicroApp,
    DHAFCardOther,
    DHAFCardKindCount
};
#define DHAFCardBit(kind) ((NSUInteger)1 << (kind))
#define DHAFCardAll (DHAFCardBit(DHAFCardKindCount) - 1)

static NSString *const kDHAFKeyAll = @"DYGlowFilterSpecialCard";
static NSString *const kDHAFKeyAds = @"DYGlowFilterAds";

static NSArray<NSDictionary *> *DHAFCards(void) {
    static NSArray *defs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        defs = @[
            @{@"name": @"热点", @"key": @"DYGlowFilterCardHotspot", @"families": @[@"hotspot"], @"exact": @[]},
            @{@"name": @"创作引导", @"key": @"DYGlowFilterCardCreation", @"families": @[@"creation"], @"exact": @[]},
            @{@"name": @"电商", @"key": @"DYGlowFilterCardEcommerce", @"families": @[], @"exact": @[@"shop_moment", @"video_query"]},
            @{@"name": @"游戏", @"key": @"DYGlowFilterCardGame", @"families": @[@"minigame", @"cloud_game"], @"exact": @[]},
            @{@"name": @"社交推荐", @"key": @"DYGlowFilterCardSocial", @"families": @[@"recommend_mate", @"recommend_im_group"], @"exact": @[]},
            @{@"name": @"兴趣推荐", @"key": @"DYGlowFilterCardInterest", @"families": @[], @"exact": @[@"interest_recommend"]},
            @{@"name": @"小程序", @"key": @"DYGlowFilterCardMicroApp", @"families": @[@"microapp"], @"exact": @[@"interest_card"]},
            @{@"name": @"其他", @"key": @"", @"families": @[], @"exact": @[]},
        ];
    });
    return defs;
}

static DHAFCardKind DHAFKindForBusiness(id businessID) {
    if (![businessID isKindOfClass:[NSString class]]) return DHAFCardOther;
    NSArray *defs = DHAFCards();
    for (NSUInteger kind = 0; kind < DHAFCardOther; kind++) {
        NSDictionary *d = defs[kind];
        if ([d[@"exact"] containsObject:businessID]) return (DHAFCardKind)kind;
        for (NSString *family in d[@"families"]) {
            if (((kind == DHAFCardHotspot || kind == DHAFCardCreation) && [businessID hasPrefix:family]) ||
                [businessID isEqualToString:family] || [businessID hasPrefix:[family stringByAppendingString:@"_"]])
                return (DHAFCardKind)kind;
        }
    }
    return DHAFCardOther;
}

// ---------- config (re-read when any preference changes) ----------
static os_unfair_lock gDHAFLock = OS_UNFAIR_LOCK_INIT;
static BOOL gDHAFValid = NO;
static BOOL gDHAFAds = NO;
static NSUInteger gDHAFCardsMask = 0;

static BOOL DHAFPref(NSString *key) {
    id v = DHPrefObjectShared(key);
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO;
}

void DHAdFilterPrefsChanged(void) {
    os_unfair_lock_lock(&gDHAFLock);
    gDHAFValid = NO;
    os_unfair_lock_unlock(&gDHAFLock);
}

static void DHAFConfig(BOOL *ads, NSUInteger *cards) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            (void)note;
            DHAdFilterPrefsChanged();
        }];
    });
    os_unfair_lock_lock(&gDHAFLock);
    BOOL valid = gDHAFValid;
    BOOL a = gDHAFAds;
    NSUInteger c = gDHAFCardsMask;
    os_unfair_lock_unlock(&gDHAFLock);
    if (!valid) {
        a = DHAFPref(kDHAFKeyAds);
        if (DHAFPref(kDHAFKeyAll)) c = DHAFCardAll;
        else {
            c = 0;
            NSArray *defs = DHAFCards();
            for (NSUInteger kind = 0; kind < DHAFCardOther; kind++) {
                if (DHAFPref(defs[kind][@"key"])) c |= DHAFCardBit(kind);
            }
        }
        os_unfair_lock_lock(&gDHAFLock);
        gDHAFAds = a;
        gDHAFCardsMask = c;
        gDHAFValid = YES;
        os_unfair_lock_unlock(&gDHAFLock);
    }
    if (ads) *ads = a;
    if (cards) *cards = c;
}

// ---------- runtime guards ----------
static const char *DHAFUnqualified(const char *type) {
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}
static BOOL DHAFTypeMatches(const char *actual, const char *expected) {
    actual = DHAFUnqualified(actual);
    return !strcmp(expected, "@") ? *actual == '@' : !strcmp(actual, expected);
}
static BOOL DHAFMethod(Class cls, SEL sel, const char *ret, NSArray<NSString *> *args) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return NO;
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (sig.numberOfArguments != args.count + 2 || !DHAFTypeMatches(sig.methodReturnType, ret)) return NO;
    for (NSUInteger i = 0; i < args.count; i++) {
        if (!DHAFTypeMatches([sig getArgumentTypeAtIndex:i + 2], args[i].UTF8String)) return NO;
    }
    return YES;
}
static BOOL DHAFOwnMethod(Class cls, SEL sel) {
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count; i++) if (method_getName(list[i]) == sel) { found = YES; break; }
    free(list);
    return found;
}
static id DHAFObject(id obj, SEL sel) {
    if (!obj || !DHAFMethod(object_getClass(obj), sel, "@", @[])) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(obj, sel); } @catch (NSException *e) { return nil; }
}
static BOOL DHAFBool(id obj, SEL sel) {
    Class cls = obj ? object_getClass(obj) : Nil;
    if (!DHAFMethod(cls, sel, "B", @[]) && !DHAFMethod(cls, sel, "c", @[])) return NO;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel); } @catch (NSException *e) { return NO; }
}
static BOOL DHAFIsClass(id obj, NSString *name) {
    Class cls = NSClassFromString(name);
    return obj && cls && [obj isKindOfClass:cls];
}

// ---------- stats (diag) ----------
static os_unfair_lock gDHAFStatLock = OS_UNFAIR_LOCK_INIT;
static NSInteger gDHAFAdsRemoved = 0, gDHAFModelsRejected = 0, gDHAFSplashBlocked = 0;
static NSInteger gDHAFCardsRemoved[DHAFCardKindCount];
static NSInteger gDHAFInsertCancelled = 0, gDHAFUnknownSource = 0, gDHAFBatches = 0;
static NSMutableArray<NSString *> *gDHAFHooks = nil;

static void DHAFRegister(NSString *name, BOOL installed) {
    if (!gDHAFHooks) gDHAFHooks = [NSMutableArray array];
    [gDHAFHooks addObject:[NSString stringWithFormat:@"%@%@", name, installed ? @"✓" : @"✗"]];
}

NSString *DHAdFilterStats(void) {
    BOOL ads = NO; NSUInteger cards = 0;
    DHAFConfig(&ads, &cards);
    NSMutableArray *on = [NSMutableArray array];
    NSMutableArray *removed = [NSMutableArray array];
    os_unfair_lock_lock(&gDHAFStatLock);
    for (NSUInteger k = 0; k < DHAFCardKindCount; k++) {
        if (cards & DHAFCardBit(k)) [on addObject:DHAFCards()[k][@"name"]];
        if (gDHAFCardsRemoved[k]) [removed addObject:[NSString stringWithFormat:@"%@ %ld", DHAFCards()[k][@"name"], (long)gDHAFCardsRemoved[k]]];
    }
    NSString *s = [NSString stringWithFormat:@"特殊卡片: %@（批次 %ld，去掉 %@；插卡拦截 %ld；来源不明 %ld）\n抖音过滤广告: %@（列表去掉 %ld，构建拦截 %ld，开屏拦截 %ld）\nhook: %@",
        on.count ? [on componentsJoinedByString:@"/"] : @"关", (long)gDHAFBatches,
        removed.count ? [removed componentsJoinedByString:@" · "] : @"0", (long)gDHAFInsertCancelled, (long)gDHAFUnknownSource,
        ads ? @"开" : @"关", (long)gDHAFAdsRemoved, (long)gDHAFModelsRejected, (long)gDHAFSplashBlocked,
        gDHAFHooks.count ? [gDHAFHooks componentsJoinedByString:@" "] : @"（无）"];
    os_unfair_lock_unlock(&gDHAFStatLock);
    return s;
}

// ---------- ad rules (explicit flags and named payloads only) ----------
static BOOL DHAFFlag(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value doubleValue] == 1.0;
    if (![value isKindOfClass:[NSString class]]) return NO;
    NSString *t = [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    return [t isEqualToString:@"1"] || [t isEqualToString:@"true"] || [t isEqualToString:@"yes"];
}
static BOOL DHAFPayload(id value) {
    if ([value isKindOfClass:[NSString class]]) {
        NSString *t = [[value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
        return t.length && ![@[@"{}", @"[]", @"null"] containsObject:t];
    }
    if ([value isKindOfClass:[NSDictionary class]] || [value isKindOfClass:[NSArray class]]) return [value count] > 0;
    if ([value isKindOfClass:[NSData class]]) return [value length] > 0;
    return DHAFFlag(value);
}
static BOOL DHAFAdRaw(id raw, NSUInteger depth) {
    if (depth > 8 || ![raw isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *d = raw;
    for (NSString *k in @[@"is_ads", @"is_ad"]) if (DHAFFlag(d[k])) return YES;
    for (NSString *k in @[@"aweme_raw_ad", @"raw_ad_data"]) if (DHAFPayload(d[k])) return YES;
    for (NSString *k in @[@"aweme", @"aweme_info", @"item", @"common_dynamic_patch_model"]) if (DHAFAdRaw(d[k], depth + 1)) return YES;
    return NO;
}
static BOOL DHAFAwemeAd(id model) {
    if (!DHAFIsClass(model, @"AWEAwemeModel")) return NO;
    for (NSString *n in @[@"checkIsAd", @"isHardAdModel", @"isHardAd", @"isAds"]) {
        if (DHAFBool(model, NSSelectorFromString(n))) return YES;
    }
    return NO;
}
static BOOL DHAFAdModel(id model) {
    if (DHAFAwemeAd(model)) return YES;
    if (!DHAFIsClass(model, @"AWEGeneralSearchModel")) return NO;
    id patch = DHAFObject(model, NSSelectorFromString(@"commonDynamicPatchModel"));
    if (DHAFBool(patch, NSSelectorFromString(@"is_ad"))) return YES;
    for (NSString *n in @[@"aweme", @"awemeInVideoFeed"]) {
        if (DHAFAwemeAd(DHAFObject(model, NSSelectorFromString(n)))) return YES;
    }
    return NO;
}

// ---------- special-card rules ----------
static BOOL DHAFSpecialCard(id model, DHAFCardKind *kind) {
    if (!DHAFIsClass(model, @"AWEAwemeModel")) return NO;
    id card = DHAFObject(model, NSSelectorFromString(@"hotSpotLynxCardModel"));
    if (card) {
        if (kind) *kind = DHAFKindForBusiness(DHAFObject(card, NSSelectorFromString(@"businessID")));
        return YES;
    }
    // POI 动态卡片（团购 / 门店卡）没有 hotSpotLynxCardModel，按 dCardModel 归电商
    if (DHAFObject(model, NSSelectorFromString(@"dCardModel"))) {
        if (kind) *kind = DHAFCardEcommerce;
        return YES;
    }
    return NO;
}

// ---------- page source: only 首页推荐 (homepage_hot) ----------
typedef NS_ENUM(NSUInteger, DHAFSource) { DHAFSourceUnknown, DHAFSourceRecommended, DHAFSourceOther, DHAFSourceConflict };

@interface DHAFBinding : NSObject
@property (nonatomic, weak) id owner;
@property (nonatomic, weak) id controller;
@property (nonatomic, copy) NSString *source;
@end
@implementation DHAFBinding
@end

static char kDHAFBindingsKey, kDHAFOwnerKey;
static os_unfair_lock gDHAFSourceLock = OS_UNFAIR_LOCK_INIT;

static void DHAFBindSource(id owner, id controller, id source) {
    if (!owner) return;
    NSString *name = [source isKindOfClass:[NSString class]] ? [source copy] : nil;
    os_unfair_lock_lock(&gDHAFSourceLock);
    DHAFBinding *b = objc_getAssociatedObject(owner, &kDHAFOwnerKey);
    id previous = b.controller;
    if (previous && previous != controller) {
        NSMutableArray *records = objc_getAssociatedObject(previous, &kDHAFBindingsKey);
        [records removeObjectIdenticalTo:b];
    }
    if (!b) {
        b = [DHAFBinding new];
        b.owner = owner;
        objc_setAssociatedObject(owner, &kDHAFOwnerKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    b.controller = controller;
    b.source = name;
    if (controller) {
        NSMutableArray *records = objc_getAssociatedObject(controller, &kDHAFBindingsKey);
        if (!records) {
            records = [NSMutableArray array];
            objc_setAssociatedObject(controller, &kDHAFBindingsKey, records, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSIndexSet *gone = [records indexesOfObjectsPassingTest:^BOOL(DHAFBinding *r, NSUInteger idx, BOOL *stop) { (void)idx; (void)stop; return !r.owner; }];
        [records removeObjectsAtIndexes:gone];
        if (![records containsObject:b]) [records addObject:b];
    }
    os_unfair_lock_unlock(&gDHAFSourceLock);
}
static DHAFSource DHAFControllerSource(id controller) {
    os_unfair_lock_lock(&gDHAFSourceLock);
    NSArray<DHAFBinding *> *records = controller ? [objc_getAssociatedObject(controller, &kDHAFBindingsKey) copy] : nil;
    os_unfair_lock_unlock(&gDHAFSourceLock);
    BOOL rec = NO, other = NO, unknown = NO;
    for (DHAFBinding *r in records) {
        if (!r.owner || r.controller != controller) continue;
        if (!r.source.length) unknown = YES;
        else if ([r.source isEqualToString:@"homepage_hot"]) rec = YES;
        else other = YES;
    }
    if ((rec && other) || (unknown && (rec || other))) return DHAFSourceConflict;
    if (other) return DHAFSourceOther;
    if (rec) return DHAFSourceRecommended;
    return DHAFSourceUnknown;
}
static BOOL DHAFIsRecommended(id model, DHAFSource source, NSInteger *unknown) {
    if (source == DHAFSourceOther || source == DHAFSourceConflict) return NO;
    id refer = DHAFObject(model, NSSelectorFromString(@"referString"));
    if ([refer isKindOfClass:[NSString class]] && [refer length]) return [refer isEqualToString:@"homepage_hot"];
    if (source == DHAFSourceRecommended) return YES;
    (*unknown)++;
    return NO;
}

// stage: 1 = ads, 2 = cards
static id DHAFApply(id array, id controller, NSUInteger stage) {
    if (![array isKindOfClass:[NSArray class]]) return array;
    BOOL adsOn = NO; NSUInteger cardsOn = 0;
    DHAFConfig(&adsOn, &cardsOn);
    BOOL ads = adsOn && (stage & 1);
    NSUInteger cards = (stage & 2) ? cardsOn : 0;
    if (!ads && !cards) return array;
    NSArray *original = array;
    DHAFSource source = cards ? DHAFControllerSource(controller) : DHAFSourceUnknown;
    NSMutableIndexSet *removed = [NSMutableIndexSet indexSet];
    NSInteger adsN = 0, unknown = 0;
    NSInteger cardN[DHAFCardKindCount] = {0};
    NSUInteger i = 0;
    for (id model in original) {
        DHAFCardKind kind = DHAFCardOther;
        if (ads && DHAFAdModel(model)) { [removed addIndex:i]; adsN++; }
        else if (cards && DHAFSpecialCard(model, &kind) && (cards & DHAFCardBit(kind)) && DHAFIsRecommended(model, source, &unknown)) {
            [removed addIndex:i]; cardN[kind]++;
        }
        i++;
    }
    os_unfair_lock_lock(&gDHAFStatLock);
    if (cards) gDHAFBatches++;
    gDHAFAdsRemoved += adsN;
    gDHAFUnknownSource += unknown;
    for (NSUInteger k = 0; k < DHAFCardKindCount; k++) gDHAFCardsRemoved[k] += cardN[k];
    os_unfair_lock_unlock(&gDHAFStatLock);
    if (!removed.count) return array;
    NSMutableArray *filtered = [original mutableCopy];
    [filtered removeObjectsAtIndexes:removed];
    return [array isKindOfClass:[NSMutableArray class]] ? filtered : [filtered copy];
}

static void DHAFSyncFeedSource(id owner) {
    if (!owner) return;
    if (![NSThread isMainThread]) {
        __weak id w = owner;
        dispatch_async(dispatch_get_main_queue(), ^{ id o = w; if (o) DHAFSyncFeedSource(o); });
        return;
    }
    id data = DHAFObject(owner, NSSelectorFromString(@"dataController"));
    id source = DHAFObject(owner, NSSelectorFromString(@"referString"));
    if (![source isKindOfClass:[NSString class]] || ![source length]) source = DHAFObject(owner, NSSelectorFromString(@"currentReferString"));
    DHAFBindSource(owner, data, source);
}

// ---------- hooks: feed source ----------
%group DHAFFeedInit
%hook AWEFeedTableViewController
- (id)initWithType:(long long)type dataController:(id)data {
    id r = %orig;
    if (r) DHAFSyncFeedSource(r);
    return r;
}
%end
%end
%group DHAFFeedData
%hook AWEFeedTableViewController
- (void)setDataController:(id)data { %orig; DHAFSyncFeedSource(self); }
%end
%end
%group DHAFFeedRefer
%hook AWEFeedTableViewController
- (void)setReferString:(id)source { %orig; DHAFSyncFeedSource(self); }
%end
%end
%group DHAFFeedSetup
%hook AWEFeedTableViewController
- (void)setupFeedContainerWithType:(long long)type dataController:(id)data { %orig; DHAFSyncFeedSource(self); }
%end
%end

// ---------- hooks: recommend batches (cards after the native transfer) ----------
%group DHAFHotTransfer
%hook AWEHotListDataController
- (id)transferAwemeListIfNeededWithArray:(id)array isInitFetch:(BOOL)initial {
    return DHAFApply(%orig, self, 3);
}
%end
%end
%group DHAFHotCache
%hook AWEHotListDataController
- (void)p_handleFeedCacheList:(id)array completion:(id)completion {
    %orig(DHAFApply(array, self, 3), completion);
}
%end
%end
%group DHAFMultiTransfer
%hook AWEFeedMultiQueueDataController
- (id)transferAwemeListIfNeededWithArray:(id)array isInitFetch:(BOOL)initial {
    return DHAFApply(%orig, self, 3);
}
%end
%end
%group DHAFDefaultTransfer
%hook AWEDCFeedDefaultDataController
- (id)transferAwemeListIfNeededWithArray:(id)array isInitFetch:(BOOL)initial {
    return DHAFApply(%orig, self, 3);
}
%end
%end

// ---------- hooks: client-inserted special cards ----------
%group DHAFInsertGate
%hook AWESpecialCardDispatchController
- (BOOL)callShouldCancelInsertCardForBusinessID:(id)businessID withAweme:(id)aweme isFromFeed:(BOOL)fromFeed willInsertForRowAtIndexPath:(id)indexPath {
    NSUInteger cards = 0;
    DHAFConfig(NULL, &cards);
    if (!cards || ![businessID isKindOfClass:[NSString class]]) return %orig;
    if (!(cards & DHAFCardBit(DHAFKindForBusiness(businessID)))) return %orig;
    id refer = DHAFObject(aweme, NSSelectorFromString(@"referString"));
    if (![refer isKindOfClass:[NSString class]] || ![refer length]) {
        os_unfair_lock_lock(&gDHAFStatLock); gDHAFUnknownSource++; os_unfair_lock_unlock(&gDHAFStatLock);
        return %orig;
    }
    if (![refer isEqualToString:@"homepage_hot"]) return %orig;
    os_unfair_lock_lock(&gDHAFStatLock); gDHAFInsertCancelled++; os_unfair_lock_unlock(&gDHAFStatLock);
    return YES;
}
%end
%end

// ---------- hooks: ads ----------
static BOOL DHAFRejectModel(id result, id raw, BOOL dedicated) {
    if (!result) return NO;
    BOOL ads = NO;
    DHAFConfig(&ads, NULL);
    if (!ads) return NO;
    BOOL hit = DHAFAdModel(result) || DHAFAdRaw(raw, 0) || (dedicated && [raw isKindOfClass:[NSDictionary class]] && [raw count]);
    if (hit) { os_unfair_lock_lock(&gDHAFStatLock); gDHAFModelsRejected++; os_unfair_lock_unlock(&gDHAFStatLock); }
    return hit;
}
static BOOL DHAFSplashBlocked(void) {
    BOOL ads = NO;
    DHAFConfig(&ads, NULL);
    if (ads) { os_unfair_lock_lock(&gDHAFStatLock); gDHAFSplashBlocked++; os_unfair_lock_unlock(&gDHAFStatLock); }
    return ads;
}
static id DHAFAdList(id controller, id array) {
    if (DHAFIsClass(controller, @"AWEUserPostsDataManager")) return array;
    return DHAFApply(array, controller, 1);
}

%group DHAFAwemeModel
%hook AWEAwemeModel
- (id)initWithDictionary:(id)raw error:(NSError **)error {
    id r = %orig;
    return DHAFRejectModel(r, raw, NO) ? nil : r;
}
%end
%end
%group DHAFSearchModel
%hook AWEGeneralSearchModel
- (id)initWithDictionary:(id)raw error:(NSError **)error {
    id r = %orig;
    return DHAFRejectModel(r, raw, NO) ? nil : r;
}
%end
%end
%group DHAFOriginalAd
%hook AWEOriginalAdModel
- (id)initWithDictionary:(id)raw error:(NSError **)error {
    id r = %orig;
    return DHAFRejectModel(r, raw, YES) ? nil : r;
}
%end
%end
%group DHAFListSource
%hook AWEListDataController
- (void)setDataSource:(id)array { %orig(DHAFAdList(self, array)); }
%end
%end
%group DHAFListFiltered
%hook AWEListDataController
- (void)setFilteredDataSource:(id)array { %orig(DHAFAdList(self, array)); }
%end
%end
%group DHAFMixList
%hook AWEMixVideoListDataController
- (void)setDataSource:(id)array { %orig(DHAFAdList(self, array)); }
%end
%end
%group DHAFMixDetail
%hook AWEMixVideoDetailPlayListDataController
- (void)setDataSource:(id)array { %orig(DHAFAdList(self, array)); }
%end
%end
%group DHAFMixRelated
%hook AWEMixVideoRelatedListDataController
- (void)setDataSource:(id)array { %orig(DHAFAdList(self, array)); }
%end
%end
%group DHAFSplashDict
%hook TTAdSplashModel
- (id)initWithDictionary:(id)raw {
    id r = %orig;
    return (r && DHAFSplashBlocked()) ? nil : r;
}
%end
%end
%group DHAFSplashCoder
%hook TTAdSplashModel
- (id)initWithCoder:(id)coder {
    id r = %orig;
    return (r && DHAFSplashBlocked()) ? nil : r;
}
%end
%end
%group DHAFSplashShow
%hook AWEAwesomeSplashManager
- (BOOL)shouldShowAwesomeSplash {
    if (DHAFSplashBlocked()) return NO;
    return %orig;
}
%end
%end
%group DHAFSplashCanShow
%hook AWEAwesomeSplashManager
- (BOOL)canShowSplashWithID:(id)identifier ttModel:(id)model {
    if (DHAFSplashBlocked()) return NO;
    return %orig;
}
%end
%end
%group DHAFSplashOldAccessory
%hook AWEAwesomeSplashFeedCellOldAccessoryView
- (id)ddExtraView {
    if (DHAFSplashBlocked()) return nil;
    return %orig;
}
%end
%end

%ctor {
    @autoreleasepool {
        BOOL ok;
        // feed source
        Class feed = NSClassFromString(@"AWEFeedTableViewController");
        BOOL isVC = [feed isSubclassOfClass:[UIViewController class]];
        ok = isVC && DHAFMethod(feed, @selector(initWithType:dataController:), "@", @[@"q", @"@"]);
        if (ok) { %init(DHAFFeedInit); } DHAFRegister(@"来源初始化", ok);
        ok = isVC && DHAFMethod(feed, @selector(setDataController:), "v", @[@"@"]);
        if (ok) { %init(DHAFFeedData); } DHAFRegister(@"来源数据", ok);
        ok = isVC && DHAFMethod(feed, @selector(setReferString:), "v", @[@"@"]);
        if (ok) { %init(DHAFFeedRefer); } DHAFRegister(@"来源refer", ok);
        ok = isVC && DHAFMethod(feed, @selector(setupFeedContainerWithType:dataController:), "v", @[@"q", @"@"]);
        if (ok) { %init(DHAFFeedSetup); } DHAFRegister(@"来源容器", ok);

        // recommend batches
        Class base = NSClassFromString(@"AWEListDataController");
        SEL transfer = @selector(transferAwemeListIfNeededWithArray:isInitFetch:);
        Class hot = NSClassFromString(@"AWEHotListDataController");
        ok = base && [hot isSubclassOfClass:base] && DHAFOwnMethod(hot, transfer) && DHAFMethod(hot, transfer, "@", @[@"@", @"B"]);
        if (ok) { %init(DHAFHotTransfer); } DHAFRegister(@"推荐转换", ok);
        ok = base && [hot isSubclassOfClass:base] && DHAFMethod(hot, @selector(p_handleFeedCacheList:completion:), "v", @[@"@", @"@?"]);
        if (ok) { %init(DHAFHotCache); } DHAFRegister(@"推荐缓存", ok);
        Class multi = NSClassFromString(@"AWEFeedMultiQueueDataController");
        ok = base && [multi isSubclassOfClass:base] && DHAFOwnMethod(multi, transfer) && DHAFMethod(multi, transfer, "@", @[@"@", @"B"]);
        if (ok) { %init(DHAFMultiTransfer); } DHAFRegister(@"多队列", ok);
        Class defaults = NSClassFromString(@"AWEDCFeedDefaultDataController");
        ok = base && [defaults isSubclassOfClass:base] && DHAFOwnMethod(defaults, transfer) && DHAFMethod(defaults, transfer, "@", @[@"@", @"B"]);
        if (ok) { %init(DHAFDefaultTransfer); } DHAFRegister(@"默认队列", ok);

        Class dispatcher = NSClassFromString(@"AWESpecialCardDispatchController");
        ok = DHAFMethod(dispatcher, @selector(callShouldCancelInsertCardForBusinessID:withAweme:isFromFeed:willInsertForRowAtIndexPath:), "B", @[@"@", @"@", @"B", @"@"]);
        if (ok) { %init(DHAFInsertGate); } DHAFRegister(@"插卡闸门", ok);

        // ads
        SEL initDict = @selector(initWithDictionary:error:);
        ok = DHAFMethod(NSClassFromString(@"AWEAwemeModel"), initDict, "@", @[@"@", @"^@"]);
        if (ok) { %init(DHAFAwemeModel); } DHAFRegister(@"作品构建", ok);
        ok = DHAFMethod(NSClassFromString(@"AWEGeneralSearchModel"), initDict, "@", @[@"@", @"^@"]);
        if (ok) { %init(DHAFSearchModel); } DHAFRegister(@"搜索卡构建", ok);
        ok = DHAFMethod(NSClassFromString(@"AWEOriginalAdModel"), initDict, "@", @[@"@", @"^@"]);
        if (ok) { %init(DHAFOriginalAd); } DHAFRegister(@"广告载荷", ok);
        SEL setDS = @selector(setDataSource:);
        ok = DHAFMethod(base, setDS, "v", @[@"@"]);
        if (ok) { %init(DHAFListSource); } DHAFRegister(@"列表写入", ok);
        ok = DHAFMethod(base, @selector(setFilteredDataSource:), "v", @[@"@"]);
        if (ok) { %init(DHAFListFiltered); } DHAFRegister(@"已筛列表", ok);
        Class cls = NSClassFromString(@"AWEMixVideoListDataController");
        ok = base && [cls isSubclassOfClass:base] && DHAFOwnMethod(cls, setDS) && DHAFMethod(cls, setDS, "v", @[@"@"]);
        if (ok) { %init(DHAFMixList); } DHAFRegister(@"合集列表", ok);
        cls = NSClassFromString(@"AWEMixVideoDetailPlayListDataController");
        ok = base && [cls isSubclassOfClass:base] && DHAFOwnMethod(cls, setDS) && DHAFMethod(cls, setDS, "v", @[@"@"]);
        if (ok) { %init(DHAFMixDetail); } DHAFRegister(@"合集详情", ok);
        cls = NSClassFromString(@"AWEMixVideoRelatedListDataController");
        ok = base && [cls isSubclassOfClass:base] && DHAFOwnMethod(cls, setDS) && DHAFMethod(cls, setDS, "v", @[@"@"]);
        if (ok) { %init(DHAFMixRelated); } DHAFRegister(@"关联合集", ok);
        cls = NSClassFromString(@"TTAdSplashModel");
        ok = DHAFMethod(cls, @selector(initWithDictionary:), "@", @[@"@"]);
        if (ok) { %init(DHAFSplashDict); } DHAFRegister(@"开屏字典", ok);
        ok = DHAFMethod(cls, @selector(initWithCoder:), "@", @[@"@"]);
        if (ok) { %init(DHAFSplashCoder); } DHAFRegister(@"开屏缓存", ok);
        cls = NSClassFromString(@"AWEAwesomeSplashManager");
        ok = DHAFMethod(cls, @selector(shouldShowAwesomeSplash), "B", @[]);
        if (ok) { %init(DHAFSplashShow); } DHAFRegister(@"启动广告", ok);
        ok = DHAFMethod(cls, @selector(canShowSplashWithID:ttModel:), "B", @[@"@", @"@"]);
        if (ok) { %init(DHAFSplashCanShow); } DHAFRegister(@"启动广告条件", ok);
        cls = NSClassFromString(@"AWEAwesomeSplashFeedCellOldAccessoryView");
        ok = DHAFMethod(cls, @selector(ddExtraView), "@", @[]);
        if (ok) { %init(DHAFSplashOldAccessory); } DHAFRegister(@"旧启动附件", ok);
    }
}
