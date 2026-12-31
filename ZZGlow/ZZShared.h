// ZZGlow shared declarations
#pragma once
#import <UIKit/UIKit.h>

#define ZZG_VERSION @"0.0-9"

// ---------- one parsed listing ----------
@interface ZZItem : NSObject
@property (nonatomic, copy) NSString *infoId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *price;        // "¥7188" (priceInfo.value is fen)
@property (nonatomic, assign) double priceYuan;     // -1 unknown
@property (nonatomic, copy) NSString *jumpUrl;
@property (nonatomic, copy) NSString *metric;
@property (nonatomic, copy) NSString *webLink;
@property (nonatomic, copy) NSString *iosVer;       // "26.6.1" (list label or detail cache)
@property (nonatomic, copy) NSString *iosSrc;       // "列表" / "详情"
@property (nonatomic, copy) NSString *chengse;      // "99新" / "90%-95%" (rare in list labels)
@property (nonatomic, copy) NSString *grade;        // "A" / "B" ...
@property (nonatomic, copy) NSString *region;       // "国行" / "港版" / ... nil unknown
@property (nonatomic, readonly) BOOL guohang;
@property (nonatomic, assign) NSInteger charge;     // -1 unknown
@property (nonatomic, copy) NSString *capacity;     // "256G" / "1T"
@property (nonatomic, copy) NSString *screen;       // "6.9英寸"
@property (nonatomic, copy) NSString *color;
@property (nonatomic, copy) NSString *model;        // "iPhone 17 Pro Max"
@property (nonatomic, assign) BOOL isTablet;
@property (nonatomic, copy) NSString *batteryText;  // "电池85%+"
@property (nonatomic, assign) NSInteger batteryLow; // 85, -1 unknown
@property (nonatomic, copy) NSString *batteryReplace; // "未更换电池" / detail "未检出更换"
@property (nonatomic, copy) NSString *activation;   // "2025/10"
@property (nonatomic, copy) NSString *appearance;   // "外壳几处使用痕迹"
@property (nonatomic, strong) NSDictionary *raw;    // source dict (persisted in cache.json)
- (NSString *)textLine;
@end

// ---------- store: capture / filters / persistence / diag ----------
@interface ZZStore : NSObject
+ (instancetype)shared;
+ (NSString *)dir;                                   // Documents/ZZGlow

@property (nonatomic, readonly) NSArray<ZZItem *> *items;
@property (nonatomic, copy, readonly) NSString *keyword;
@property (nonatomic, assign, readonly) NSInteger serverTotal;
@property (nonatomic, assign, readonly) NSInteger pagesSeen;
@property (nonatomic, assign, readonly) NSInteger lastPagenum;

- (void)ingestArgs:(NSDictionary *)args envelope:(NSDictionary *)env;
- (void)clearAll;                                    // memory store only
- (void)clearCache;                                  // cache.json + memory store + detail cache
- (void)clearDiag;                                   // diag ring + diag.log + dumps
- (ZZItem *)itemForId:(NSString *)infoId;

// detail cache (keyed by infoId): {ios, activation, batteryReplace, battery, ts, src, tried}
- (NSDictionary *)detailFor:(NSString *)infoId;
- (void)setDetail:(NSDictionary *)d forInfoId:(NSString *)infoId;
- (NSUInteger)detailCount;
- (void)saveCacheSoon;

// filters (NSUserDefaults "zzg_filters")
@property (nonatomic, strong) NSMutableDictionary *filters;
- (void)saveFilters;
- (void)resetFilters;
- (NSArray<ZZItem *> *)filteredItems;
- (NSArray<NSString *> *)distinctValues:(NSString *)field;
- (NSInteger)hits:(NSString *)field;                 // items having the field (model/capacity/grade/chengse/battery/charge/ios/region)

// diag
@property (nonatomic, assign) BOOL diagOn;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *hookStatus;
- (void)log:(NSString *)fmt, ... NS_FORMAT_FUNCTION(1, 2);   // ring persisted to diag.log when diagOn
- (void)crawlLog:(NSString *)line;
- (void)oneShot:(NSString *)key text:(NSString *)text;
- (void)noteURL:(NSString *)url;                     // recent request paths (diag)
- (NSString *)exportDiag;
@end

FOUNDATION_EXPORT NSString *const ZZStoreChangedNote;
NSComparisonResult ZZCompareVersion(NSString *a, NSString *b);
NSString *ZZNorm(NSString *s);                       // lowercase, no spaces, fullwidth→ascii
BOOL ZZModelMatch(ZZItem *it, NSString *model);

// ---------- crawler ----------
@interface ZZCrawler : NSObject
+ (instancetype)shared;
@property (nonatomic, weak) UIViewController *listingVC;
@property (nonatomic, assign, readonly) BOOL running;
@property (nonatomic, copy, readonly) NSString *status;
- (void)start;
- (void)pause:(NSString *)reason;
- (void)pageArrived:(NSInteger)newUnique rawCount:(NSInteger)raw;
// 0.0-7: pipelined crawl + backoff + 检查上新
- (void)pageFailed:(NSString *)reason;               // search request failure block / respCode error
- (void)keywordChanged;                              // new keyword → forget 已到底
@property (nonatomic, readonly) BOOL atEnd;          // current keyword fully crawled → ▶ means 检查上新
@property (nonatomic, readonly) BOOL incremental;    // running a 检查上新 pass
- (NSString *)diagSection;
@end

// ---------- detail capture / iOS enrichment ----------
@interface ZZDetail : NSObject
+ (instancetype)shared;
- (void)requestSucceeded:(id)req;                    // any ZZBaseRequest success (main thread)
- (void)scriptEvaluated:(NSString *)js webView:(id)wv;
- (void)detailVCAppeared:(UIViewController *)vc;
@property (nonatomic, assign) BOOL enrichOn;         // 0.0-7: internal, always ON (no user toggle); auto after crawl / 检查上新
@property (nonatomic, assign, readonly) BOOL enriching;
@property (nonatomic, copy, readonly) NSString *enrichStatus;
- (void)startEnrich:(NSString *)why;
- (void)stopEnrich:(NSString *)reason;
// 0.0-6 concurrent pool controls
- (void)pauseEnrich;                                 // user pause (in-flight requests finish)
- (void)resumeEnrich;                                // user resume (or start when not running)
@property (nonatomic, readonly) BOOL enrichPaused;   // user-paused or 风控 cooldown
@property (nonatomic, readonly) NSInteger enrichConcurrency;
- (void)resetDumps;
- (NSString *)diagSection;
// 0.0-4: detail H5 endpoint discovery — add fetch/XHR hooks + message handler to a detail web view's config
- (void)installH5HooksIntoWebViewConfig:(id)config;
@end

NSDictionary *ZZExtractDetailFromText(NSString *text);  // {ios, activation, batteryReplace, battery}

// ---------- UI ----------
@interface ZZPanel : NSObject
+ (instancetype)shared;
- (void)listingAppeared:(UIViewController *)vc;
- (void)listingDisappeared:(UIViewController *)vc;
- (void)toast:(NSString *)text success:(BOOL)ok;
- (void)reloadIfVisible;
- (void)openItem:(ZZItem *)it fromSheet:(UIViewController *)sheet;
@property (nonatomic, copy) NSString *chipLayoutNote;   // 0.0-7 diag: chip titles + widths + rows of the last rebuild
- (NSArray<NSString *> *)priorityInfoIds;            // 0.0-6: rows on screen first, then the filtered list in view order   // in-app only: host router → ZZWebViewController push → toast
@end

UIView *ZZMakeGlassView(CGFloat corner);
