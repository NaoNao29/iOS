#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreMedia/CoreMedia.h>
#import <objc/runtime.h>
#import <string.h>
#import <stdlib.h>
#import <objc/message.h>
#import <UIKit/UIGestureRecognizerSubclass.h>

// DouyinHelper v1.37 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
// v1.37 changes (baseline v1.36): COMMENT STICKER GIF SAVE,
//     per the user's own fix document (upload-a87cc067.txt),
//     in impact order ①→③→④→②→⑤. ① the saved sticker was
//     the previous comment's (stale dhLastStickerComment global
//     wins over the view); ③ the candidate chain ended on a
//     static image and reported success; ④ the HEIC/ImageIO/YY
//     rebuilds declared frameCount up front and skipped nil
//     frames, so Finalize failed; ② the source order was
//     model-first instead of view-first; ⑤ WebP delays read the
//     wrong dictionary key and always fell back to 0.1s.
//     Read-receipt block (v1.36 TIMX runTaskWithTaskId:)
//     untouched.
//     v1.35 probe named the sender: entering an unread chat
//     fires TIMX.runTaskWithTaskId: + TIMX.addTask:withId:
//     exactly once (v1.35 diagnostic, ~40s), while
//     p_publishLoadedMessageReadIndex stays 0 and both pigeon
//     send methods stay 0. The send chain ends at
//     TIMXMarkReadSendToServerManager — addTask:withId:
//     enqueues, runTaskWithTaskId: executes the send. Binary
//     method list (41.4.0 AwemeCore, tools/dh_method_enc.py):
//     runTaskWithTaskId: is v24@0:8@16 (one object arg),
//     addTask:withId: is v32@0:8@16@24 (two object args) —
//     both match the v1.35 hooks. The class has 14 instance
//     methods and exactly ONE execution entry
//     (runTaskWithTaskId:); the rest are enqueue
//     (addTask:withId:), cache bookkeeping (addResult:/
//     addResultMap:/removeTaskWithId:/removeResultWithId:/
//     taskCache/resultCache) and the queue property
//     (reportMarkReadQueue). No flush/timer/retry executor
//     exists, so blocking runTaskWithTaskId: alone stops the
//     send — tasks enqueue but never execute. Only runTask is
//     blocked; addTask is left alone (blocking the enqueue
//     could break the manager's result bookkeeping, and the
//     probe shows tasks arriving is harmless). Upstream
//     mark* / p_recordReadIndex / sendUserAction /
//     IESIM.markMessageRead keep running normally (local
//     clearing must not be touched — v1.32 lesson), and
//     p_publishLoadedMessageReadIndex is still NOT blocked
//     (probe proved the chain does not go through it).
// v1.35 changes (baseline v1.34): FIX THE v1.34 CRASH. Tapping a
//     conversation row crashed immediately. Cause (binary
//     type-encoding audit of all 12 DHG32 hooks against
//     41.4.0 AwemeCore): AWEIMNewMessageDataController
//     sendUserAction:extra:completion: is really
//     v40@0:8q16@24@?32 — its first argument is an NSInteger
//     (an action code), but the v1.34 hook declared it as
//     (id). The build uses -fobjc-arc, so the hook prologue
//     retains the "object" parameter — objc_retain on a small
//     integer (0x1/0x2) = EXC_BAD_ACCESS the moment the chat
//     page calls it. Fixed to (NSInteger)action. Second
//     defect found by the same audit: the real method is
//     p_publishLoadedMessageReadIndex: (one NSInteger arg,
//     v24@0:8q16), but v1.34 hooked the no-arg selector
//     p_publishLoadedMessageReadIndex, which does not exist —
//     dead probe, never fires. Fixed to
//     p_publishLoadedMessageReadIndex:(NSInteger)readIndex.
//     Also fixed for exactness: markAllMessagesAsRead...
//     mode is Q (NSUInteger, not NSInteger) on both pigeon
//     hooks, and sendConversationAllReadMesssage... pigeonBiz-
//     Type is really an object (@32), not NSInteger. The
//     other 9 probe hooks matched the binary exactly.
//     Probe group DHG32 stays (record-only) — its goal is
//     unchanged: name the method that actually sends the
//     read receipt when entering an unread chat.
// v1.34 changes (baseline v1.33):
// (B) Read-receipt PROBE — v1.33 blocked the two pigeon send
//     methods and they never fired (0 interceptions in the
//     v1.33 diagnostic; the other side still shows 已读), so
//     the receipt goes another way. This version adds
//     RECORD-ONLY hooks on every candidate send path (each
//     call notes name + count + last time, %orig always runs)
//     and a diagnostic section listing them, so the next
//     on-device report names the method that actually runs
//     when entering an unread chat; the block lands in v1.36
//     on the method the probe names (TIMX runTaskWithTaskId:). Candidates (all
//     binary-verified in 41.4.0 AwemeCore):
//     TIMXMarkReadSendToServerManager runTaskWithTaskId: /
//       addTask:withId: (the "send to server" task queue),
//     AWEIMNewMessageDataController markConversationRead /
//       msg_markMessageRead: / p_recordReadIndex:ofConvID: /
//       p_publishLoadedMessageReadIndex: / sendUserAction:
//       extra:completion:, IESIMMessageDataManager
//       markMessageRead / markAllMessagesReadBeforeMessage:,
//     BDECPigeonConversationManager
//       markAllMessagesAsReadInConversation:mode:completion:,
//     BDECPigeonClient sendReadMesssageInConversation:
//       markedMessage: / markAllMessagesAsReadInConversation:
//       mode:completion:, plus any AWENetworkService URL whose
//     path contains "read". Nothing new is blocked; the two
//     pigeon send blocks from v1.33 stay as they are.
// v1.33 changes (baseline v1.32):
// (B) Badge direction change — ONLY the receipt SEND is
//     blocked now. Blocking markConversationRead /
//     markMessageRead / markAllMessagesAsRead also blocked
//     local unread clearing, which is why every badge
//     problem needed getter adjustments, render backstops
//     and a read-point dictionary (and still never worked:
//     v1.32 real/thread getters 0 calls, enter/leave 10
//     attempts with 0 ids, DHG30 hid by "in read set" so
//     new messages never showed a dot, tab probe read 0
//     while the tab showed 11). The mark* methods now run
//     normally (%orig); blocked instead are the two pigeon
//     send methods that actually put the receipt on the
//     wire (binary-verified in 41.4.0):
//     BDECPigeonConversationManager
//       sendReadMesssageInConversation:markedMessage:
//       sendConversationAllReadMesssageWithBizConversationID:
//         conGroupId:pigeonBizType:. Deleted: read-point
//     dictionary + baseline, id walk, trace rings, DHG26,
//     DHG29, DHG30, DHG31. Kept as diagnostic read only:
//     DHMessageTabBadgeText + dhBadgeTabProbe (tab number
//     when the message list appears). Switch stays: ON =
//     block receipt send only, everything else normal.
// v1.31 changes (baseline v1.30):
// (B) Comment-panel HUD top black cover, continuous: v1.30 hid it
//     once 0.5s after open — on some videos it appears later, or
//     is re-created after hiding, so it stayed visible; on others
//     it was caught in time and only flashed. Now the 0.5s probe
//     still runs, plus a 0.5s re-check loop while the panel is
//     open (stops on close). The hider picks the topmost
//     actually-visible cover (hit-test at the top-center point)
//     instead of the first match, and counts re-appearances
//     (a new cover instance after one was hidden). Restore on
//     close is unchanged, separate key from fullscreen's.
// v1.27 changes (baseline v1.26):
// (V) Diagnosis header no longer hardcodes v1.24 — one version
//     constant (DH_PLUGIN_VERSION) drives the diagnosis, the loaded
//     log line and the settings footer.
// (S) The whole v1.24 bisection "safe mode" system deleted: master
//     switch + 7 group switches, all safe-mode gating checks,
//     conditional %group %init, the diagnosis safe-mode line. The
//     features those switches gated are back to always-on (NOT
//     deleted): profile slimming, long-press speed edge strips,
//     gesture open-comment, sort panel, sticker save, badge hide,
//     tab-bar hide.
// (1) Gesture open-comment: every attempt now records dispatched-
//     or-why-not (button search branch, element, block nil, target
//     count, viewModel); the viewModel and tap handlers are taken
//     from the owning AWEPlayInteractionCommentElement (dump-verified
//     in 41.4.0), not the button. Failure toast shortened to
//     "打开评论失败，原因见诊断".
// (2) Comment long-press share panel: tick no longer disarms after
//     miss-3 (panel opens after the tick armed); tick scans ALL hosts
//     (panel + contact + any Share VC + containers); text gate also
//     matches "分享评论给"; full view-tree + VC-tree census in the
//     diagnosis; viewDidAppear hook on the contact-list VC.
// v1.26 changes (baseline v1.24, commit e819dc8; v1.25 changes NOT carried over):
// (1) Baseline back to v1.24; bisection master + 7 group switches kept
//     (fullscreen group deleted with item 3), all default OFF.
// (2) Comment long-press share panel ("分享评论给") gets the same
//     hide-"建群并发送" + widen-"分别发送" treatment: any Share-class
//     VC now arms the share tick + delayed apply; the tick also walks
//     the VC tree for any Share-class host; a UILabel fallback finds
//     the pair when the buttons are not UIControls. Diagnosis records
//     the host class, buttons found and apply count.
// (3) The four fullscreen switches + all fullscreen code deleted:
//     switches, master/slave linkage, sub keys/functions, table-stretch
//     + tab-bar-clear experiment switches, appearance/glassEffect
//     clear, table stretch, HUD pin, backdrop, card fit, immersion,
//     pure pages, Merge setFrame pin, the fullscreen bisection group.
// (4) Gesture open-comment chain deleted; new "simulate tap on the
//     comment button above 收藏": AWEFeedVideoButton's real trigger is
//     its touchUpInsideBlock (41.4.0 dump-verified); attempts in order
//     touchUpInsideBlock -> sendActions -> viewModel
//     onCommentButtonClicked: -> interactor onCommentButtonClicked:,
//     each verified 0.5s later by panel visibility; probe records the
//     button inspection, the attempt that opened the panel, and panel
//     aweme id vs current video id.
// (5) Badge again: id lookup now tries sessionId (lowercase d — the old
//     sessionID never matched), groupID/peerID/secPeerID/secUserID, and
//     descends into cellViewModel.chat; render suppression hook on
//     AWEIMChatListHintProviderUnreadCountComponent
//     (reloadHintWithCellContext: / updateCellComponentWhenChatUpdate:,
//     both dump-verified on the class) suppresses the badge render for
//     locally-read conversations. Diagnosis records the id source key
//     + hide/suppress counts.
// v1.24 changes (v1.23 still crashes ON LAUNCH): bisection safe mode.
// v1.18 is the last version that launched cleanly. Every hook/helper
// added in v1.19+ is now gated by a master switch (default OFF) plus
// one switch per group (fullscreen / profile / speed / comment-open /
// sort-panel / sticker-save / badge / tab-bar, all default OFF).
// Master OFF = only v1.18-verified code paths run. Switches take
// effect only after fully quitting and reopening Douyin.
// v1.23 changes (v1.22 crashes ON LAUNCH, not on settings-return):
// - Prime suspect: the v1.22 tab-bar extras clear (UITabBarAppearance
//   + glassEffect KVC + filler + parent background) runs inside the
//   tab bar's FIRST layoutSubviews at launch, with fullscreen+
//   transparent ON. It is now gated behind "底栏背景清除（实验）"
//   (default OFF); OFF restores the v1.19-level clear, which shipped
//   in v1.19-v1.21 without a launch crash.
// - The v1.22 message-list viewDidLayoutSubviews badge sweep is
//   removed (the list may be preloaded at launch); viewDidAppear +
//   0.8s delayed sweep keep the badge hide working.
// - %ctor startup sync is @try-wrapped; sort actionSheet is never
//   presented from a VC whose view is not in a window; the comment
//   force-reload asserts the main thread.
// - Diagnosis gains 【闪跳前最后操作】: last settings change, last
//   opened page and startup markers, persisted to NSUserDefaults so
//   they survive a crash and show in the NEXT launch's report.
// - No single root cause is proven without a crash log; the gates
//   above are the bisection — turn them on one at a time.
// v1.22 changes (user feedback on v1.21, 7 items):
// (1) Fullscreen master/slave linkage: master ON turns all three subs ON,
//     master OFF turns them OFF; a sub turned OFF turns the master OFF;
//     sub details say they only take effect with the master on; startup
//     syncs a contradictory stored state (master ON + sub OFF -> subs ON).
// (2) Comment open follows the current video (DYKiller DKDoubleTapComment):
//     the chain re-resolves the aweme from the current play VC before
//     dispatching, and after the panel opens the panel aweme id is
//     verified against the current video id — on mismatch the panel is
//     dismissed and re-opened once with the fresh video (max 1 reload
//     per 5s). Native-tap path hardened: sort apply is main-thread only
//     and the container layout hook is window-guarded + @try-wrapped.
// (3) Sort panel back to the v1.5 ORIGINAL: UIAlertController actionSheet
//     (title 评论排序, 5 modes + 取消, popover anchored on the sort
//     button), exactly as v1.5 shipped it (commit f63314b35191). The
//     v1.8/v1.21 custom 210pt light panel is deleted, not tweaked.
// (4) All hide/remove switches unified: ON = hide/remove, OFF = show,
//     default OFF. The four inverted sub-pages (share menu, top channel,
//     work menu, comment menu) are flipped to ON = hide; keys already
//     mean "hide" so nobody's display state changes. Bottom bar already
//     matched since v1.19; profile/message mode pickers already offer
//     显示/隐藏/移除 with 显示 as default. The share "建群并发送" switch
//     is untouched (default ON, user-confirmed working — regression only).
// (5) Home tab bar still black: the clear now covers the real background
//     — UITabBarAppearance (standard/scrollEdge), the floating platter's
//     glassEffect, every Background/Platter/Blur subview and the filler
//     below the bar — with a runtime probe recording the actual background
//     view class + before/after colors. Only while fullscreen is on.
// (6) Comment sticker GIF: DYYY's saveAnimatedSticker saves via fileURL
//     with options:nil (NO UTI) and saveHeifSticker the same — DYYY does
//     NOT guarantee a GIF, so its shape is NOT copied. Stickers now go
//     decode-frames -> rebuild a true GIF with per-frame delays -> save
//     with explicit com.compuserve.gif UTI -> verify the created PHAsset's
//     uniformTypeIdentifier is com.compuserve.gif; only then "已保存 GIF".
// (7) Unread badge still shows: DUXBadge is proven (DYKiller UnreadBadge
//     + DYYY) only for tab bar / top bar / side bar — never the message
//     list. The list badge is AWEIMChatPanelCellBadgeView (in the 41.4.0
//     binary class list); the list sweep now scans visible cells at
//     runtime, records the real badge class + conversation-id source in
//     the diagnosis, hides by that class + red-dot shape, and re-applies
//     on every list layout (cell reuse used to resurrect the badge).
// v1.21 changes (v1.19/v1.20 crash AFTER changing settings, on return home):
// - The tabArray getter no longer writes _tabArray/_numOfTab ivars
//   (DHProfileTabStore deleted): the getter filter alone enforces
//   tab removal, and writing an ivar inside a getter Douyin calls
//   during layout is a heap-corruption risk on Swift ivars.
// - Forced profile-tab refresh (updateUser: + p_updateTabView while
//   the profile page is off-screen) is gated behind
//   "主页分页强制刷新（实验）", default OFF — tab removal already
//   takes effect on next profile open (see the subpage footer).
// - All settings-change refresh entry points assert the main thread
//   (off-thread calls are re-dispatched) and are logged; the
//   diagnosis records the last changed setting + recent refreshes.
// - Tab-bar layoutSubviews has a reentrancy guard + frame-change
//   guard; top-channel reload never passes an empty channel list.
// - The v1.19 DYKiller table-stretch + detail row-height port is gated
//   behind "全屏表格拉伸（实验）" (default OFF, 设置 → 工具与外观):
//   the table keeps its native height and detail rows keep native
//   heights until launch is confirmed clean.
// - Every v1.19-new helper on the launch path is @try-wrapped so one
//   exception cannot kill the app; the %ctor conditional %init is too.
// - handleLongPressFastSpeed: now takes the gesture (DYYY proves it);
//   the old CGPoint declaration read garbage coordinates.
// - DHProfileTabStore no longer writes _numOfTab by raw pointer.
// DouyinHelper v1.19 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
// v1.19 changes (user feedback on v1.18, 10 items):
// (1) Block-read badge: entering a chat locally clears that conversation's unread badge
// (display only, no read receipt sent); badge stays cleared when returning to the list.
// (2+7) Fullscreen per DYKiller 0.7.4, whole module ported: video-table stretch (the real
// fix for the black home tab bar), HUD pin, detail-table prepare + row heights, tab-bar
// own-background clear, pure-page sync, mall/profile immersion, detail bottom-bar
// transparency, feed-card fit, rich gradient stretch; the v1.17/v1.18 window-walk
// "renail" is deleted (diagnosis showed 0 adjustments — it never ran).
// (3) Comment refresh: opening comments verifies panel aweme id vs current video id;
// on mismatch the sort cache + session are cleared and the list is re-applied; the
// 0.5s post-open probe records panel aweme id vs current video id.
// (4) Sort menu back to the v1.8 look: light liquid-glass panel, 24pt corners, grey
// capsule rows, centred text, top triangle, expands below the button; button untouched.
// (5) Diagnosis floating button is off by default; settings adds a "诊断报告" row +
// a "显示诊断悬浮按钮" switch (default off); both open the same report.
// (6) Comment sticker save redone per DYYY: long-press sticker -> save menu, animated
// via saveAnimatedSticker, HEIF via saveHeifSticker; comment audio saves + shares
// (DYYY downloadAndShareCommentAudio); images/live photos keep save-all.
// (8) Long-press speed narrowed to left/right edge strips (default 40pt, adjustable);
// middle long-press no longer speeds (goes to four-zone gesture / long-press menu).
// The v1.10 central 30%x20% rect is deleted.
// (9) Profile slimming verified item by item on 41.4.0: tabs use DYKiller's tabArray
// filter (the v1.18 "no tabArray" claim was wrong); section filter uses exact classes;
// own-profile gate (isCurrentUser) added everywhere; refresh really reloads
// (reloadData/reloadSections/updateUser+p_updateTabView) instead of setNeedsLayout.
// (10) Bottom-bar switches inverted: ON = hide, OFF = show, default OFF. Stored keys
// already mean "hide", so no stored values change and everyone's tab bar stays as-is.
// v1.18 changes (from the user's 2026-12-04 22:50 request + 2 follow-ups — 11 items):
// (1) PRIORITY: open-comment latency + black block on top of the panel. Chain reordered:
// performCommentAction first (the path the v1.17 report proves works), then interactor
// commentViewModel / interactor / simulated tap; verification polls every 0.1s (max 0.4s
// per step) instead of a fixed 0.5s wait; button search deferred to the tap step; haptic
// feedback fires at trigger time. Black block: 0.5s after open, probe the panel-top strip
// + HUD status-bar cover; hide DYKiller's opaque-black cover when the panel is open;
// Merge videoDidShrink is suppressed while fullscreen is on; results go in the diagnosis.
// (2) HEIF animated stickers: probe ImageIO/YY/Heic frame counts first; >=2 frames rebuild
// GIF; a static 1-frame file advances to the next candidate instead of being stored.
// (3) Fullscreen per DYKiller 0.7.4: Merge willDisplay pin + videoDidShrink suppression +
// backdrop extension to the tab bar + tab-bar / clear-screen / speed-hint transparency,
// behind three sub-switches (fill / backdrop / transparent).
// (4) Duration: DYKiller 6 styles (off / inline / trailing-above / trailing-below /
// split-above / split-below), time view mounted on the progress container by the slider
// (the v1.16 mount on the CoreContainer never produced a visible label), above styles
// lift the nickname/description stack 12pt.
// (5) Options completed for every copied feature: duration 6 styles, fullscreen sub-options,
// publish-time format picker; sort 5 modes, publish style, blue symbols, top channels,
// bottom bar, long-press menus and media-save switches already had theirs.
// (6) Sort menu keeps the Fig-4 liquid-glass capsule panel + triangle (v1.17 look).
// (7) Save dedup: same URL (or same Live Photo pair) within 2s saves once.
// (8) Static stickers/images are stored as the original file (PNG->PNG, HEIF->HEIF,
// webp->webp); only animated webp/heif become GIF; JPEG is only a fallback.
// (9) Sort button follows its own traitCollection live (traitCollectionDidChange) so
// light/dark switches re-tint it immediately, matching the neighbour buttons.
// (10) Share-menu slimming: data-source filter counters + a view-level fallback that hides
// function rows by title on the main AWESharePanelViewController too.
// (11) Sort modes back to the original 5 (likes / image / emoji / voice / default);
// session is now really established per aweme id (gesture open captures the id).
// v1.16 changes (from the user's 2026-12-04 20:12 request + 3 follow-ups — 6 items):
// (1) DY778 "评论设置" copied from the user's real-device screenshots
// (Fig 1 main page, Fig 2 comment-settings sub-page): the old 5 modes
// (点赞数高的/图片/表情/语音/抖音默认) are replaced by DY778's 5 modes
// (点赞最多/回复最多/时间最近/图片实况/恢复默认); sort icon stays left
// of the expand button; choice remembered per work; only loaded
// comments are reordered, re-sorted after loading more; 图片实况 is a
// stable partition (image/live first, rest kept); pins keep their
// positions, replies move with the main comment. New sub-page
// DHCommentSettingsViewController mirrors Fig 2: 启用评论排序, 评论正文
// 默认展开.
// DY778's repo was re-cloned in full and searched end-to-end AGAIN for
// this version (keywords + hit counts in V116_CHECK.md): the released
// TG build has the feature, the GitHub repo does not — implemented from
// the screenshot text, not from copied code.
// (2) Settings page restyled per DY778 Fig 1: InsetGrouped cards, teal
// (#55CDB9) icons, title + status subtitle + chevron rows, nav rows
// showing "已开启/未开启·功能摘要". All 11 sections' content kept,
// plus a new section 11 界面精简. Header card removed (title stays in
// the nav bar), dark/light adaptive kept.
// (3) DYKiller copied (full clone, see V116_CHECK.md for the per-item
// 41.4.0 evidence): 移除顶部频道, 作品长按菜单, 评论长按菜单,
// 全屏显示 (v1.15-deferred 6.1, now done), 发布时间与地区,
// 显示视频时长. New switches in the settings page.
// (4) Four-zone gesture open-comment fixed: primary path is now the
// validated interactor's commentViewModel onCommentButtonClicked:
// (no fragile view search); simulated tap kept + extended (viewModel
// class containing "Comment"); performCommentAction kept as fallback.
// Any failure toasts the reason and records button/method/videoId in
// the diagnosis probe. Also: a stale dhCommentPanelVisible (panel
// closed but flag stuck) no longer blocks all gestures, and a failed
// non-default gesture action toasts instead of failing silently.
// (5) Media saving fully per DYKiller: candidate selection replaced
// with DKSelect equivalents (image rank jpeg>heic/png>webp, exclude
// .image/dy-water/-download-webp; video gears sorted area->bitrate,
// isH265 0/1 only, bytevc2 excluded by URLKey, dedupe, h264URL then
// playURL; album current index 1-based confirmed; clipType==4 ->
// video; animated aweme -> LivePhoto; comment images origin->medium;
// sticker deep key collection; network GIF first + strict block-walk
// validation, then local transcode). The downloader now tries each
// candidate URL in order (single pipeline, no parallel old path).
// Diagnosis records the candidate tag + tried count per save.
// (6) All new v1.16 features are gesture-triggerable: the action
// picker gains 全屏显示/显示视频时长/发布时间与地区/切换评论排序/
// 评论排序开关/正文展开开关/顶部频道开关/底栏开关;
// toggles flip the switch and toast the result.
// Share-hide code untouched (user confirmed working in v1.9).
// v1.15 changes (from the user's 2026-12-04 19:12 request — 4 items):
// (1) Comment sort rebuilt as a clean implementation: the session
// is keyed by the panel's aweme id (DHSortEnsureSessionForVM), so
// switching videos resets the cache and the persisted mode keeps
// applying until the user picks another. DY778 was cloned in full
// and searched end-to-end — it has NO sort code at all (see
// V115_CHECK.md), so there was nothing to copy; the engine is
// DouyinHelper's own DHReorderedSections etc., de-patched.
// (2) Settings page rebuilt DY778-style: 11 grouped sections +
// nav sub-pages (share-menu slimming), switch/choice/mode rows,
// theme + accent, all switches in NSUserDefaults.
// (3) DY778 appearance (theme + accent structure) copied.
// (4) DYKiller copied: share-panel slimming, message list-top,
// profile slimming, sidebar-swipe block, bottom-bar removal,
// feature enhancements (progress / Dynamic Island / long-press
// copy), media saving (video candidate priority, codec precheck,
// audio mix-in, HEIF decoder first, strict GIF validation,
// native watermark removal). Deferred: duration display,
// publish time/region; not copied: fullscreen intercept,
// double-tap-to-comment. Share-hide code untouched (user
// confirmed working in v1.9).
// v1.14 changes (on v1.13, from the user's 2026-12-04 18:28
// feedback — three items, the third added 18:37):
// (1) Sort menu back to the v1.8 menu: the v1.7/v1.8
// UIAlertController actionSheet (title "评论排序", 5 grey capsule
// rows, centred text) is the look the user liked — on this device
// the sheet rendered as a floating block, not a bottom sheet
// (v1.9 commit message), so v1.14 rebuilds that LOOK as a custom
// panel instead of re-using UIAlertController: 210pt wide, 24pt
// corners, true liquid glass (material from the key window's
// trait, dark/light adaptive, never an opaque light card),
// title 15pt bold, 5 rows as visibly GREY rounded-rect capsules
// (systemGray5, 42pt high, 8pt gaps, 15pt centred text, current
// row marked by "✓ " + bold only — no blue tint, no full-pill
// stadium shape; that was the v1.13 rebuild, now removed).
// Only two things change vs the v1.8 look: the panel is anchored
// BELOW the sort button (right edge aligned, by converting the
// button's own rect — v1.13's fix for the floating-mid-screen
// bug), and it carries a small glass triangle on its top edge
// with the tip pointing UP at the button (flipped from the
// previous version, whose tip direction was wrong); when the
// panel flips above the button the triangle moves to the bottom
// edge pointing down. Sort button dark/light adaptation and the
// settings/diagnosis appearance matching are untouched.
// (2) Save functions per DY778 (https://github.com/jijiang2333/
// DY778): this time the repo was cloned in full and searched
// end-to-end (see V114_CHECK.md for the evidence table). DY778
// has NO watermark-free video/image save-to-album code at all —
// no downloadURL/playURL/h264 handling, no PHPhotoLibrary /
// UIImageWriteToSavedPhotosAlbum / 相册, no 去水印/无水印, no
// sticker-to-GIF transcode (its GIF code only reads frame delays
// for display). The only download machinery is DY778ArchiveDownload
// (DY778Recall.m, NSURLSessionDownloadDelegate) which downloads
// recalled CHAT message attachments into a local archive for the
// anti-recall viewer — and it explicitly does NOT download videos
// (DY778RadarSettings.m: "仅保存文字和作品链接，不下载视频").
// What IS adopted from DY778 for the save pipeline: (a) its
// download-completion pattern — the temp file gets
// NSFileProtectionCompleteUntilFirstUserAuthentication after the
// move, and the temp extension is sanitised the DY778 way
// (alphanumeric, <= 8 chars); (b) its image-URL key priority
// (DY778Avatar.m / DY778FansModel.m: originURLList, URLList,
// urlList, url_list, URLListArray, url, URL, downloadURLList) —
// url_list / URLListArray / downloadURLList are added as extra
// fallbacks in DHAlbumImageURLString. DY778's session config
// (ephemeral, 30s/90s timeouts, 32 MB cap) is NOT adopted: it is
// for <=32 MB chat previews and would break large video downloads.
// The save pipeline itself (video-first resolve, AVIF vvic,
// screen-image fallback, sticker decode-frames -> rebuild GIF)
// stays on the v1.13 route, which is the only tested one.
// (3) Comments stop following the video ("切视频还是同一个评论"):
// root cause — the comment list VC / VM is REUSED across videos,
// so viewDidLoad (which reset the sort cache) does not fire on
// the next open, only viewDidAppear does, and dhOriginalSections
// kept the previous video's comments for the write-back path.
// Fix on both paths: (a) entry — opening comments now SIMULATES
// A TAP on the current playing page's right-rail comment button
// (DHOpenCommentBySimulatedTap, same idea as v1.8's share opener:
// class name with "Comment" in the right column, then a control
// whose action mentions "comment", then the second action button
// down the rail skipping the avatar; tap via the button's
// viewModel onCommentButtonClicked: or sendActions), with
// performCommentAction only as the fallback when no button is
// found — showCommentPanelWithParams: and the interactor path are
// gone; (b) write-back — DHResetCommentSortCache runs on EVERY
// viewDidAppear (and viewDidLoad), and DHApplySortToViewModel
// treats a current list sharing NO section object with the cached
// original as a different video's list and re-captures instead of
// merging. The "打开评论探查" probe records the method, the video
// id at tap time, and the count + panel aweme id when the panel
// opens / the first page loads.
// Share hide/widen untouched (user-confirmed working) —
// regression only.
// v1.13 changes (on v1.12, from the user's 09:58:16 UTC report —
// still headed v1.9 but with v1.12 hex/ct probe fields — plus the
// download-toast video and the sort-panel/button/settings dark-mode
// follow-ups; DY778 https://github.com/jijiang2333/DY778 was
// reviewed first as a reference: it covers message recall / live
// helpers / playback only (tested on Douyin 39.9.0), with NO comment
// sorting, NO share-panel work, NO watermark-free save, NO AVIF and
// NO sticker-to-GIF code — its GIF code only reads frame delays for
// display, and its toast is a dark capsule with no red progress bar,
// so none of its code is adopted for the v1.13 focus items; the
// user's video is the authority for the toast):
// (A) AVIF still failing (73563 bytes, ct=image/vvic, hex ftyp
// vvic, ImageIO 0 frames, YYImageDecoder 0 frames, PH 3302): the
// sniff table only knew ftypavif/avis, not vvic — now recognised as
// AVIF; the failure probe records the ImageIO verdict and the first
// 64 bytes, and the recovery chain gains a last resort: the image
// already displayed on screen (the album page's UIImageView holds a
// decoded image even when the downloaded bytes decode to nothing).
// (B) Stickers still not GIF: the original file is HEIF this time
// (121665 bytes, ct=image/heif) — the v1.12 webp/avif-only
// pre-transcode gate missed it. The gate now covers heic too, so
// webp/avif/heic all go decode-frames -> rebuild-GIF first; a batch
// that lands as GIF reports "已保存 GIF", and a 1-frame original
// says so in the probe instead of pretending it is a GIF.
// (C) Download capsule restyled to the user's video: top-centre
// white translucent capsule, spinner + "正在保存 x/y  NN%", red
// progress bar at the capsule bottom, batch counts by total;
// finish is a green check + "已保存" (GIF batches: "已保存 GIF"),
// failure "✕ 保存失败" + short reason, still auto-dismissing.
// (D) Sort panel rebuilt: true liquid glass (material style picked
// from the key window's trait, so it stays dark glass in dark mode
// even inside Douyin's light-forced hierarchies), anchored below
// the button by converting the button's own rect, capsule rows
// (210pt, 40pt rows, 14pt, current row ✓ + bold + blue tint),
// small title, and a small glass triangle pointing at the button
// (flips down when the panel flips above). The sort button itself
// follows the window trait too (dark glass + white icon in dark
// mode, light glass + black icon in light mode). Settings page,
// gesture picker and diagnosis page force their appearance to the
// window trait as well. Share hide/widen untouched (user-confirmed
// working) — regression only.
// v1.12 changes (on v1.11, from the user's v1.9 diagnosis report —
// the report itself is v1.9, so v1.10/v1.11 fixes are NOT yet
// confirmed by the user; nothing from v1.10/v1.11 is reverted):
// (A) Stickers still not GIF: v1.9 report shows a sticker saved as
// the ORIGINAL animated webp (287868 bytes, format=webp, 已保存到
// 相册) — the download pipeline saves the file directly first,
// and Photos accepts a .webp file, so the v1.11 transcode fallback
// never runs. Now, for label 表情包 + webp/avif, the pipeline
// transcodes to a real GIF BEFORE the direct save (ImageIO first,
// then Douyin's bundled YYImageDecoder frame data — DYYY's
// convertWebpToGifSafely route — because ImageIO may expose only
// the first frame of an animated webp). Only when nothing can
// decode the bytes at all does it fall through to the direct save,
// and the probe records why the GIF route died. The "表情格式探查"
// line now records original format, frame count, per-frame delays,
// transcoded GIF bytes and the Photos result.
// (B) Image save still failing (v1.9 report: 48539 bytes,
// format=?, PHPhotosError 3302): the sniff table did not know AVIF
// (ftypavif — now added), and the probe only said "格式=?". The
// failure probe now records the first 16 bytes as hex and the HTTP
// Content-Type, plus the FULL PH error description; the recovery
// chain is ImageIO decode -> YYImageDecoder frames -> Content-Type
// extension retry (a file with no/wrong extension is what 3302
// often means) -> single decoded frame -> one precise reason with
// hex head. Nothing in the share hide/widen code is touched.
// v1.11 changes:
// (A) Image save failure: the download pipeline saved a downloaded
// image with PHAssetCreationRequest fileURL and, on rejection, fell
// back to UIImage imageWithData: — which cannot decode webp (Douyin's
// usual image/sticker format), so webp images always ended in
// "存相册失败". Now the failure path records the FULL chain in the
// diagnosis (URL head, HTTP status, bytes, sniffed format, PH error
// code + description) and recovers in order: GIF retry (v1.8) ->
// ImageIO transcode (animated -> rebuilt GIF with per-frame delays,
// single frame -> JPEG) -> UIImage single-frame fallback -> one
// precise failure reason. DHSaveImageDataToPhotos transcodes webp
// the same way instead of refusing it outright.
// (B) Failure capsule auto-dismisses (2.5s) like success — it used
// to stay until tapped.
// (C) Animated stickers STILL single-frame in v1.10: the view's image
// object often has no animatedImageData/bd_webURL (the original file
// lives only in the comment model). DHSaveStickerView now tries the
// comment model's sticker URL fields FIRST (sticker.animateURLModel /
// staticURLModel / thumbnailURLModel / animate_url / static_url,
// decoratedEmojiInfo), resolved from the long-pressed comment captured
// in elementShouldShow / DHHandleCommentLongPressSave and from the
// sticker view's superview chain; animatedImageData, bd_webURL and
// frame rebuild follow. The entry probe records view/image class,
// animatedImageData bytes, bd_webURL, frame count and model URLs.
// If every original-file route is empty, the probe says so plainly
// ("原文件无处可取") and a single-frame save toasts
// "已存为静态图（原动图取不到）" instead of pretending it is the GIF.
// v1.10 changes:
// (A) Album/download resolution REBUILD (v1.9 still misjudged:
// "保存当前图片" on an album post downloaded the NEXT video, or
// said "这条不是图文" on a normal video). Root cause: v1.9's
// DHCurrentPlayInteractionVC matched the class name EXACTLY, but
// the live controller is a subclass, so the match missed and the
// DHFindViewControllerNamed fallback returned the FIRST interaction
// VC in the window tree — a preloaded neighbour cell. The hook's
// own self is now source 0 (double-tap self IS the current base
// VC; speed/panel self IS the firing cell's controller), the
// gesture view's responder chain is source 1, and the window-wide
// finder is never an aweme source any more. Decision order in
// downloadAweme: is now STRICT album first (only _albumImages /
// albumImages — the widened `images` list can be non-empty on a
// plain video), then video URL, then the widened album list.
// (B) Long-press speed is confined to a small central rectangle
// (middle 30% wide, middle 20% high). Douyin's own speed hot area
// is a big U-shape around the edges, so configured long-presses
// almost always lost to native speed. Only a press inside the
// central rect starts native speed; outside it the press follows
// the four-zone config (custom action runs, default falls through
// to the long-press menu — speed is never started there).
// (C) GIF stickers: the old rebuild read `image.images`, which is
// nil for YYImage/BDImage (frames live in `animatedImageData`),
// so every GIF fell through to the single-frame PNG branch.
// DHSaveStickerView now saves the ORIGINAL bytes first
// (`animatedImageData`, else `bd_webURL` download — DYYY's
// saveAnimatedSticker / saveHeifSticker read the same selectors),
// stored with an explicit GIF UTI (DYYY saveGifToPhotoLibrary);
// frame rebuild is only the last fallback, now with per-frame
// delays via animatedImageDurationAtIndex:.
// v1.9 changes:
// (A) Gesture action picker: centered liquid-glass dialog (not a
// bottom sheet, not an actionSheet) — screen-centered, side margins,
// systemMaterial blur, 24pt corners, scrollable rows, ✓ on current.
// (B) Sticker save: the UIMenu "保存到相册" item no longer requires
// a captured sticker view to be added, and a "保存表情包" capsule
// button is placed next to the "添加到表情" bubble when it appears.
// (C) Download progress capsule + all toasts move to the TOP
// (below the status bar), still 30pt liquid-glass capsules.
// (D) Download REBUILD (user screenshot: one normal video was told
// "这条不是图文" AND "没有可下载的视频" — contradictory, so the
// resolved aweme was not the current video). DHCurrentAweme now
// resolves via the CURRENT AWEPlayInteractionViewController's
// awemeModel first (DYYY: [vc awemeModel]), then interactionView,
// then the interactor, and VALIDATES each candidate (has a video
// URL or an album); a candidate that has neither is rejected and
// the next source is tried. Decision order in downloadAweme: is now
// video-URL first, album second — never "not an album" before
// checking video. Every failure names its own cause
// (没取到当前视频 / 取到的不是当前视频 / 视频地址为空).
// Every trigger records a resolve probe (awemeId, author,
// awemeType, video nil?, URL-list counts, album counts,
// currentImageIndex) in dhDownloadResolveProbe.
// (E) Sort panel: back to a custom panel, but anchored BELOW the
// sort button (right-aligned to it), smaller (210pt wide, 40pt
// rows, 15pt text), liquid glass, centered text, ✓ on current.
// The sort button itself is one size smaller (anchor*0.85,
// clamped 24-28pt).
// v1.8 changes (see DYYY_CHECK_v18.md / TWEAK_CHECK_v18.md):
// (A) Gesture action picker: dhPickGestureForZone no longer uses a
// 15-row UIAlertController actionSheet (too tall, top cut off).
// It now opens a custom bottom sheet: max 60% of screen height,
// scrollable UITableView, current action marked ✓, tap to pick
// and dismiss.
// (B) Open comment: DHPerformGestureAction "comment" no longer
// trusts the global dhInteractor (last-wins, can be a stale
// video's interactor). It finds the CURRENT
// AWEPlayInteractionViewController via the responder chain from
// the gesture root view and calls DYYY's performCommentAction
// (no params — the receiver IS the current video's controller);
// interactor onCommentButtonClicked: is only a fallback when its
// model is the current aweme. Every open records awemeId +
// method in dhCommentOpenProbe.
// (C) Open share: "share" now simulates tapping the share button
// below the favorite button in the right column: the share
// element view is found in the current interaction VC's right
// container (class name contains "Share") and its viewModel's
// onShareButtonTapped: is invoked with the button view itself;
// a UIControl whose action contains "Share" is the second try.
// showSharePanel (DYYY) / transferToShareList /
// onShareButtonTapped: are fallbacks only. Method used + avatar
// bar probe are recorded.
// (D) Download / save-current-image per DYYY: the album branch in
// downloadAweme: is NO LONGER gated by the "图文保存全部图片"
// switch (that switch only controls save-all); a gesture download
// on an album always saves the current image. DHAlbumImagesOfAweme
// also tries the "_albumImages" ivar (DYYY's prefer-ivar read).
// Video address stays h264URL.originURLList first (DYYY).
// (E) GIF stickers: downloaded files are magic-byte sniffed
// (GIF8 / RIFF-WEBP / PNG / JPEG / ftyp-heic) so a GIF URL with
// no .gif suffix is no longer saved as a .jpg static image; the
// PHAssetCreationRequest failure fallback retries a GIF file
// once before degrading to a single decoded frame. Sticker
// format + size are recorded in dhStickerProbe.
// v1.7 changes:
// (A) Share scan: DHCollectButtonViews only collects real buttons
// (UIControl / AWEButton) — a container whose first UILabel reads
// "建群"/"分别发送" no longer swallows the scan; the bottomButtons
// pairing loop only accepts a title containing "建群" as the
// create-group button. Apply still runs on every layout.
// (B) Gestures: "打开分享" now opens the contact panel directly via
// AWEIMShareServiceUtils +transferToShareListWithModel: (aweme),
// falling back to onShareButtonTapped:; the avatar bar is probed
// 0.8s after opening.
// (C) Live Photo counts as 1: finish capsule says "✓ 已保存 1 张实况
// 照片", update capsule never shows "第 x/2 张" for a pair.
// (D) Comment sticker save: elementShouldShow now reads
// commentPageContext.params.selectdComment (fallbacks:
// param.selectdComment, params.mainComment) and also shows for
// decoratedEmojiInfo; the UIMenu fallback no longer requires
// DHPanelShowing().
// (E) Albums: video==nil + any non-empty image list (albumImages /
// images / album / imageList) counts as an album; a gesture
// download on an album saves the CURRENT image (currentImageIndex
// 1-based, first image as fallback), never "没有可下载的视频".
// (F) Comment counts: no reorder until the first page has loaded
// (0.5s after viewDidAppear, or the section count unchanged
// across two applies, with a deferred re-apply); default/likes
// write-backs must match the original comment count, filter
// write-backs must be a subset of the loaded original list; every
// write-back records 原始/当前/写回 counts; a filter matching
// fewer than 3 loaded comments toasts once.
// (G) Sort: button icon shrunk to 0.45x; the panel is back to a
// UIAlertController actionSheet with iOS 27 liquid glass
// (systemMaterial, 24pt corners, labelColor actions, centered,
// iPad popover anchored to the button). The v1.6 custom small
// panel (DHSortPanelHelper / DHDismissSortPanel) is deleted.
// (H) Download prompts are one 30pt liquid-glass capsule
// (systemMaterial, cornerRadius = height/2, width fits the text,
// 200-280pt): one line of small text + a thin progress bar tucked
// at the capsule bottom. No cancel/retry/close buttons — tap the
// capsule to dismiss, success auto-dismisses. This supersedes
// the v1.6 104pt card and the "≤300 wide, ~76 high" draft size.
// v1.6 changes (see SHARE_CHECK_v16.md / SAVE_CHECK_v16.md /
// GESTURE_UI_CHECK_v16.md; DYYY re-cloned to ~/workspace/douyin/dyyy-ref/
// and re-verified before writing):
// (A) Share: the v1.5 gate (bottomButtons/sendButton/bottomButtonView
// non-nil) is deleted — AWESharePanelViewController has none of the
// three, so the gate could never pass on the real outer panel.
// DHApplyShareButtonsFrom now scans the whole panel view tree by
// title on every scan and records a button census (titles, classes,
// frames, hidden, superview chains, avatar-bar presence) on every
// scan. Triggers are the panel VC's viewDidAppear/viewDidLayoutSubviews
// (inherited from AWEIMComponentViewController) and the outer
// container's viewDidLayoutSubviews via presentedController. The tick
// L1 finds the panel VC first; L2 reads presentedController for the
// outer container (contentViewController only for the half-screen
// container). setBottomButtons: keeps a filter-out-"建群" backup for
// the half-screen flow only (mutableCopy, then %orig with the new
// array). Disarm reason + arming source are recorded.
// (B) Gestures: long-press dedupe is per zone+action, 0.4s window,
// DHPerformGestureAction returns BOOL and a failed action does not
// occupy the window; deduped presses are counted. DHPanelShowing
// uses dhCommentPanelVisible + isCommentPanelShowing on both feed
// VCs + exact panel class names, with a 0.35s close-animation grace.
// Double-tap records a fresh tap point at click time (0.5s valid),
// counts no-point / bad-rootView cases, and all three entries convert
// their points into rootView coordinates. DHPointHitsControl only
// blocks on the hit view itself or its direct UIControl parent.
// Every gesture is logged in a last-10 event ring.
// (C) Saves: downloadAweme: checks album (awemeType==68) BEFORE the
// video==nil short-circuit (v1.5 never reached the album branch for
// pure albums). DHCurrentAweme cross-checks the interactor model
// against the play-interaction VC model and records which source won.
// Failures toast a specific reason (aweme nil / no video: live or ad /
// addresses empty / expired / HTTP / photo permission denied) and
// photo permission is checked with requestAuthorization first.
// Comment long-press: SaveImageElement.elementShouldShow is widened
// (image/sticker/live-photo => YES); sub-comment fallback no longer
// silently saves the main comment; address chains add aiUrl and
// thumbnailURLModel; the preview-page index comes from the cached
// preview container/cell instead of DHFindVC (which could never find
// the NSObject cell VC). Comment preview page
// (AWECommentMediaFeedViewController) gets a save button for the
// current image; home albums get a "保存当前图片" gesture action
// using currentImageIndex (1-based, DYYY-verified). Live Photos are
// synthesised for real: photo re-encoded to JPEG with the MakerApple
// "17" content identifier, video transcoded to .mov with the same
// identifier + still-image-time metadata, then Photo + PairedVideo in
// one PHAssetCreationRequest (DYYY useAssetWriter, re-verified).
// Sticker long-press in comments is captured via
// CommentCellStickerComponent.handleLongPressWithGes: and a global
// UIMenu hook appends "保存到相册" when the menu has "添加到表情".
// (D) Sort button: frosted rounded container (UIVisualEffectView,
// systemMaterial) sized to the anchor button; sort panel is a custom
// small panel under the button (right-aligned, ~176-192pt wide,
// 37pt rows, 15pt font, flips above when space is short) instead of
// a UIAlertController actionSheet (whose popover anchor is dead code
// on iPhone).
// (E) Downloads run on a dedicated NSURLSession with
// NSURLSessionDownloadDelegate (progress callbacks), shown in one
// draggable progress card per batch (UIProgressView + percent +
// NSByteCountFormatter size/speed/ETA + cancel), two phases
// (downloading / saving to Photos), max 3 concurrent per batch;
// success auto-dismisses in 1.5-2s, failure stays with retry/close.

// (A) Share: 11 trigger points — factory +shareListViewControllerWithModel:
// (records the VC class actually built), +transferToShareListWithModel:,
// -p_openSharePanelWithTransferModel:config:, half-screen container
// initWithRootViewController: / viewDidAppear: / viewWillLayoutSubviews
// (it has NO viewDidLayoutSubviews — never hook a method that does not
// exist), outer container viewDidLayoutSubviews, panel VC viewDidAppear:,
// plus a 0.5s keyWindow tick (four-level funnel, 3-miss disarm, 60s cap,
// main queue only, no NSTimer). Probe is now written on every scan
// attempt (gate pass/fail, per-attribute gate results, factory VC class,
// titleLabel.text, parent chain, appear/layout counters, startup stamp).
// Widening converts both buttons into bottomButtonView coordinates
// first (they may live in different superviews), then converts back.
// (B) Download: aweme now comes from dhInteractor.model (the long-press
// entries' rootView is a plain container view with no model, so the old
// code silently returned on aweme==nil). Video URL is h264URL.
// originURLList first (DYYY: no playwm->play replacement anywhere —
// h264URL itself is the watermark-free address); HTTP status is
// checked; UISaveVideoAtPathToSavedPhotosAlbum runs on the main queue;
// success/failure always toast + go to the diagnosis probe. Album
// (awemeType==68) saves every image, watermarkFreeUrlList first.
// (C) Four new watermark-free saves, all switches in the settings
// second page: album images (gesture "强行下载视频"档, same slot),
// comment images (SaveImageElement hook, params.selectdComment only —
// context.selectdComment does NOT exist in 41.4.0), comment stickers
// (same element, sticker first), chat stickers (emoticon preview
// button + long-press bubble menu item; only the two overloads WITH
// menuPanelOptions exist — the legacy one does not, and is not hooked).
// (D) Comment-sort perf: default mode skips reorder; re-sort only when
// the mode changed or sections grew; model reads cached per pass;
// sort button positioned once; share scan no longer runs on every VC
// layout (class-name prefilter); diag button installed once; closing
// the comment panel never triggers a full re-sort.
// (E) Gestures: a configured non-default action that actually runs
// fires one medium haptic (switch in settings, default on).
// v1.4 changes (see GESTURE_CHECK_v14.md / SHARE_CHECK_v14.md /
// SETTINGS_CELL_CHECK_v14.md):
// (A) Sort button is now a 28x28 SF Symbol icon (arrow.up.arrow.down,
// labelColor), placed left of the SECOND-rightmost top-row button so
// it can no longer cover the expand button (v1.3 placed a 64pt-wide
// text button immediately left of the close button, overlapping it).
// (B) DHSettingsViewController beautified: grouped card header with
// icon + name + version, SF Symbol icons per row, subtitles, section
// footers; no NSUserDefaults keys or logic changed.
// (C) Settings top row is now a real card row: a DHSettingsRowCell
// (plain cell + inset BGCardSolid container, 10pt top-only rounded
// mask, chevron inside the container) and the first native row's
// cornerType is reset to 0 so its top corners are not rounded twice.
// (D) Gestures: AWEDPlayerInteractionView.handleResponse* are empty
// stubs (single-instruction branch to a hasResponded query) and were
// never the entry point. True double-tap entry is
// AWEAwemeBaseViewController._onVideoPlayerViewDoubleClicked: (the
// single-tap recognizer synthesises double-tap in software); true
// long-press entries are AWEPlayInteractionSpeedController.
// handleLongPressFastSpeedStart: and
// AWEPlayInteractionLongPressPanelController.showDislikeOnVideo:.
// v1.4 hooks those three and performs the configured action there
// (v1.3 only swallowed the long-press without acting). Per-entry
// trigger counts go to the diagnosis report.
// (E) Share: exact-title matching is proven impossible — "建群并发送"
// does not exist in the binary (only the confirm dialog
// "确认建群并发送") and the send title is rewritten from a
// customSendButtonMultiTitle template on every selection change.
// v1.4 identifies the pair by identity instead: vc.sendButton +
// the other element of bottomButtons, with normalised/contains
// title matching as a check, and adds a full button-list probe to
// the diagnosis report (see SHARE_CHECK_v14.md §6).
// v1.3 changes (see SETTINGS_ROW_CHECK_v13.md / COMMENT_VM_CHECK_v13.md):
// (A) Settings entry is now a top row, not a footer: %hook
// AWESettingBaseViewController dataSource methods (numberOfRows /
// cellForRow / didSelect / willDisplay / didEndDisplaying), gated by
// isMemberOfClass:[AWESettingsTableViewController class]; section 0
// gains one row "DouyinHelper >" that pushes DHSettingsViewController.
// The footer (DHInstallSettingsFooter etc.) is deleted entirely.
// (B) Comment sort now reads two levels: section VM -> modelsArray ->
// AWECommentModel directly, or AWECommentCellViewModel.commentModel.
// Both shapes are accepted; stats go to the diagnosis report.
// (C) Share buttons are found by a throttled whole-view scan in
// UIViewController viewDidLayoutSubviews/viewDidAppear, no longer
// only by class name (AWEIMShareContactListViewController kept as
// a fallback hook). (D) Gesture diagnosis counts interceptions and
// records the block reason. (E) Diagnosis records the last 30 real
// pages, settings section info, comment probe stats, gesture counts.
// v1.2 fixes: (A) DHApplySortToViewModel merges new sections from
// the current array into dhOriginalSections before reordering, so a
// new page loaded via replace/setter can never be truncated back to
// the old (smaller) original array; (B) DHApplyCurrentSort no longer
// relies on KVC for "viewModel" — the VM seen by DHApplySortToViewModel
// is remembered (dhCurrentVM) and ivar fallbacks are tried, with a
// 0.3s retry when the VM is not reachable yet.
// v1.1 fixes (DIAGNOSIS_v1.md section 5 P0/P1): %ctor with NSLog class checks;
// sort button defaults to visible when the tab is unknown and is
// positioned only after layout; share buttons found by walking
// bottomButtonView subviews, not only bottomButtons; settings footer
// finds the UITableView by walking the view hierarchy and is
// re-installed after viewDidAppear + 0.5s; sort gate relaxed and
// bdv_replaceBySectionViewModels:sync: / setSectionViewModelsArray:
// are hooked too (both confirmed in AWEBaseListViewModel.h).
// 1. Comment sort: sort button on the comment panel top row, 5 modes,
//    persisted, re-applied on new pages.
// 2. Share: hide "建群并发送", widen "分别发送" to full width.
// 3. Four-zone gestures: 4 zones x double-tap/long-press = 8 mappings.
// 4. All switches live together in Douyin's own Settings page
//    (top row "DouyinHelper >", pushed from AWESettingBaseViewController
//    — see v1.3 notes above; the footer route is deleted).
//
// Rules: every Douyin class is reached via NSClassFromString / %hook only.
// Nothing here shows a diagnostic popup. Anything the runtime cannot
// provide is skipped silently (never crash).

// ---------- forward declarations ----------
static NSString *DHSortMode(void);
static void DHSetSortMode(NSString *mode);
static BOOL DHCommentSortEnabled(void);
static BOOL DHShareHideEnabled(void);
static NSString *DHGestureAction(NSInteger zone, BOOL isLongPress);
static void DHSetGestureAction(NSInteger zone, BOOL isLongPress, NSString *action);
static NSString *DHActionDisplayName(NSString *action);
static NSArray<NSString *> *DHAllActions(void);
static UIWindow *DHKeyWindow(void);
static UIViewController *DHTopViewController(void);
static void DHShowToast(NSString *text);
static id DHValueForKeySafe(id obj, NSString *key);
static char kDHBarGapTyKey;   // v1.7-8: extra ty the publish-gap fix adds on top of the global scale
static id DHIvarValue(id obj, const char *ivarName);
static UIViewController *DHFindViewControllerNamed(NSString *className);
static void DHApplySortToViewModel(id vm);
static void DHInstallSortButton(id innerVC);
static void DHRepositionSortButton(void);
static void DHApplyShareButtonsFrom(id vc, NSString *trigger);
static void DHArmShareTick(NSString *trigger);
static BOOL DHPerformGestureAction(NSString *action, CGPoint point, UIView *interactionView, id sourceObj);
static BOOL DHDownloadAweme(id aweme, UIViewController *fromVC);
static void DHDownloadURLStringToPhotos(NSString *urlString, BOOL isVideo, NSString *label);
static id DHDownloadHelperShared(void);
static BOOL DHHandleCommentLongPressSave(id element);
static void DHSaveChatStickerFromCell(id cell);
static void DHSaveEmoticonModel(id model);
static BOOL DHGestureHapticsEnabled(void);
static BOOL DHSaveCommentImageEnabled(void);
static BOOL DHSaveCommentStickerEnabled(void);
static BOOL DHSaveChatStickerEnabled(void);
static void DHFindViewsOfClass(UIView *root, Class cls, NSMutableArray *out);
static NSString *DHDiagnosisReport(void);
static void DHInstallDiagButton(void);
static void DHShowDiagnosis(void);
// v1.62: related-search / collection bar transparency (defined near
// the sort-button code; hooks + sweep before %ctor).
static NSInteger DHRelatedBarLiveClearedCount(void);
static BOOL DHCollectionBarTransparentEnabled(void);
static void DHBarRestoreIfNeeded(void);
static void DHBarSweepIfNeeded(void);
static void DHBarSweepRun(void);
static void DHBarFeedVisibilityChanged(BOOL feedVisible);
static void DHTwoFingerInstallIfNeeded(void);
// v1.19 forward declarations (defined later, called from earlier code).
static void DHDiagButtonRefresh(void);
static NSUInteger DHAnimatedImageFrameCount(UIImage *image);
static void DHSaveStickerFromModel(UIImage *image, id modelComment, NSString *modelURL, NSString *modelSource);
static void DHDownloadCandidatesToPhotosWithCompletion(NSArray<NSDictionary *> *candidates, BOOL isVideo, NSString *label, NSString *musicURL, void (^completion)(BOOL success, NSString *reason));
static void DHDownloadAndShareCommentAudio(NSString *audioContent, NSString *userName, NSNumber *createTime);
static void DHProfileTopBarRefresh(void);
static void DHProfileHeaderRefresh(void);
static void DHProfileNameAreaRefresh(void);
static void DHProfileTabsRefresh(void);
static BOOL DHProfileTabsForceRefreshEnabled(void);
static NSString *DHProfileCleanStatusReport(void);
// v1.33: forward declaration (defined after the viewDidAppear
// fallback hook that calls it; diagnostic read only).
static NSString *DHMessageTabBadgeText(void);
static void DHProbeCommentTopBlackBlock(void);
static void DHCommentBlackCoverRestore(void);
static void DHBlackCoverSweepLoop(void);
static UIView *DHFindTopmostHUDStatusBarCover(UIWindow *win, UIView *hudView);
static BOOL DHBlackCoverHideFound(UIView *cover, BOOL countAsFlash);
static void DHProfileCapsuleApplyAll(void);
static void DHProfileHeaderApplyCell(UIView *cell);
static void DHProfilePlusApply(id controller, UIView *anchor);
static NSHashTable *DHProfileCapsuleComponents(void);
// v1.6 forward declarations.
static void DHDownloadLivePhoto(NSString *imageURLString, NSString *videoURLString, NSString *label);
static NSString *DHCommentImageURLString(id img);
static NSString *DHLivePhotoVideoURLString(id livePhotoModel);
static NSString *DHOriginURLString(id urlModel);
static NSString *DHURLStringFromURLValue(id value);
static NSString *DHURLHostHint(NSString *urlString);
static id DHCurrentAwemeFromSource(id sourceObj, UIView *interactionView);
static id DHInteractionVCFromObject(id obj);
static NSArray *DHStrictAlbumImagesOfAweme(id aweme);
// v1.19 (item 8): native long-press speed lives only in the
// left/right edge strips (each DHSpeedEdgeWidth() wide, default
// 40pt). The v1.10 central 30%x20% rect is deleted.
static BOOL DHPointInSpeedEdgeStrip(CGPoint point, CGSize size);
static CGFloat DHSpeedEdgeWidth(void);
static NSString *DHSpeedEdgeWidthDisplayText(void);
static void DHSaveCurrentAlbumImage(id aweme);
static void DHSaveCurrentPreviewImage(void);
static void DHInstallPreviewSaveButton(id feedVC);
static void DHSaveStickerView(UIView *view);
static void DHSaveStickerFramesExpectAnimated(UIImage *image, BOOL expectAnimated, BOOL animatedOnly);
static BOOL DHStickerModelHasAnimatedURL(id model);
static void DHSaveImageDataToPhotos(NSData *data, NSString *format, NSString *sourceLabel, BOOL expectAnimated, void (^completion)(BOOL success));
static NSString *DHFileFormatForData(NSData *data);
static BOOL DHPanelShowing(void);
static void DHRecordGestureEvent(NSString *event);
static void DHShowSortPanelFromButton(UIButton *sender);
static void DHSchedulePublishBarGap(UIView *label);   // v1.68
static void DHGapRefreshForController(UIViewController *vc);   // v1.7-11
static BOOL DHPhotoPermissionDenied(void);
static void DHEnsurePhotoPermission(void (^completion)(BOOL granted));
static void DHRecordShareProbeFull(id vc, UIView *vcView, NSArray *bottomButtons, UIView *sendButton, NSString *stage);
// v1.9 forward declarations.
static void DHInstallStickerSaveBubbleButton(void);
static void DHDismissSortPanel(void);
static NSString *DHDownloadResolveProbe(id aweme, NSString *source);
static BOOL DHValidateAweme(id aweme);
// v1.8 forward declarations.
static id DHCurrentPlayInteractionVC(UIView *fromView);
static NSString *DHAwemeID(id aweme);
static BOOL DHOpenShareBySimulatedTap(UIView *interactionView, id aweme);
static NSString *DHFileFormatAtPath(NSString *path);
static void DHSaveRawDataToPhotosQuiet(NSData *data, NSString *uti, void (^completion)(BOOL success, NSError *error));
static BOOL DHTrySaveImageDataTranscoded(NSData *data, NSString *format, BOOL expectAnimated, NSString **decodeNoteOut, void (^completion)(BOOL success, NSString *reason));
static NSString *DHStickerModelURLString(id comment, NSString **sourceOut);
// v1.12 forward declarations.
static NSString *DHHexHeadString(NSData *data);
// v1.15 forward declarations.
static void DHSortEnsureSessionForVM(id vm);
static NSString *DHCommentPanelAwemeID(void);
static void DHReloadVisibleSettingsTable(void);
static void DHSaveGIFDataToPhotosVerified(NSData *gifData, NSString *detailPrefix, void (^completion)(BOOL success, BOOL verifiedGIF, NSString *detail));
static void DHAdjustFade(UIView *view, CGFloat factor, CGSize outset);
static void DHApplyAppearanceTheme(void);
static NSString *DHDisplayModeName(NSInteger mode);
static void DHShowModePicker(UIViewController *vc, NSString *title, NSInteger current, void (^setter)(NSInteger mode), void (^onChange)(void));
// v1.18 (item 4/5): Fig-4 style glass option panel (title on top,
// grey capsule rows, centred text, small triangle on top).
@interface DHGlassOptionPanelViewController : UIViewController <UIGestureRecognizerDelegate>
+ (void)showFrom:(UIViewController *)vc title:(NSString *)title options:(NSArray<NSString *> *)options current:(NSInteger)current onSelect:(void (^)(NSInteger index))onSelect;
@end
static NSArray *DHShareMenuCatalog(void);
static NSString *DHShareMenuHideKey(NSString *itemID);
static void DHProfileCleanRefreshAll(void);
static void DHMessageCleanRefreshAll(void);
static void DHTabBarRemovalRefresh(void);
static void DHProgressRefreshAll(void);
static void DHDurationRefreshAll(void);
// v1.18 (item 3): fullscreen backdrop / transparency helpers.
static NSUserDefaults *DHDefaults(void);
static void DHPrefCacheReset(void);
static id DHPrefObject(NSString *key);
static BOOL DHPrefBool(NSString *key);
// v1.28 (item 8): 视频全屏（DYKiller 0.7.4 移植，见 DHFullscreen.xm）。
// 开关 key 两边一致：DouyinHelperFullscreenEnabled，默认关。
extern BOOL DHFullscreenOn(void);
extern NSString *DHFullscreenStats(void);
extern void DHFullscreenApplyToggle(void);
static void DHNoteLastAction(NSString *desc);
static void DHShareMenuHideRowsInView(UIView *root);
// v1.18 (item 12): privacy.
static BOOL DHPrivacyShouldBlockProfileRecordURLString(NSString *urlString);
static void DHPrivacyNoteVisitBlocked(NSString *source);
static void DHPrivacyNoteReadBlocked(NSString *source);
static BOOL DHPrivacyIsBlockObject(id object);
// v1.34 (badge): read-receipt probe report (defined in the privacy section).
static NSString *DHReadReceiptProbeReport(void);
// v1.18 (item 13): global scale.
static void DHGlobalScaleRefreshAll(void);
static void DHGlobalScaleApplyStack(UIView *stack);
static CGFloat DHGlobalScaleValue(void);
static NSString *DHGlobalScaleDisplayText(void);
static BOOL DHDedupCheckSaveKey(NSString *key, NSString *label);
static NSString *DHNormalizeImageFormat(NSString *format);
static NSString *DHUTIForImageFormat(NSString *format);
static void DHAnimatedFrameCountsForData(NSData *data, NSUInteger *imageIOCountOut, NSUInteger *yyCountOut, NSUInteger *heicCountOut);
static void DHClearNowPlayingIfBlocked(void);
static NSHashTable *DHNowPlayingManagers(void);
static NSString *DHMusicURLForAweme(id aweme);
static BOOL DHVideoFileHasAudio(NSString *path);
static NSString *DHVideoFileCodecName(NSString *path);
static BOOL DHGIFDataIsValid(NSData *data);
static BOOL DHTrySaveAnimatedDataViaHeicDecoder(NSData *data, NSString *format, NSString **noteOut, void (^completion)(BOOL success, NSString *reason));
// v1.13 forward declarations.
static NSString *DHHexHeadStringN(NSData *data, NSUInteger n);
static NSString *DHImageIODiagString(NSData *data);
static UIImage *DHLargestDisplayedImage(NSString **infoOut);
static NSString *DHExtensionForMIMEType(NSString *mime);
static NSString *DHDelayListSummary(NSArray *delays);
static BOOL DHTrySaveAnimatedDataViaYYDecoder(NSData *data, NSString *format, NSString **noteOut, void (^completion)(BOOL success, NSString *reason));
static NSUInteger DHAnimatedFramesFromImage(UIImage *image, NSArray **framesOut, NSArray **delaysOut, NSString **sourceOut);
static id DHCommentForStickerView(UIView *view);
// v1.16 forward declarations (DYKiller candidate selection + item-3 catalogs).
static NSArray<NSDictionary *> *DHSelectVideoCandidates(id video);
static NSArray<NSDictionary *> *DHSelectImageCandidates(NSArray *urls, NSArray *free);
static NSDictionary *DHSelectAlbumEntry(id img);
static NSArray<NSString *> *DHAlbumImageCandidateURLs(id img);
static NSArray<NSString *> *DHCommentImageCandidateURLs(id img);
static NSArray<NSString *> *DHStickerCandidateURLs(id model);
static void DHDownloadCandidatesToPhotos(NSArray<NSDictionary *> *candidates, BOOL isVideo, NSString *label, NSString *musicURL);
static void DHDownloadLivePhotoCandidates(NSArray<NSDictionary *> *imageCandidates, NSArray<NSDictionary *> *videoCandidates, NSString *label);
// v1.17 (item 7): DYKiller 0.7.4 media-save entries.
static void DHMediaSaveRecord(NSString *entry, NSString *source, NSString *result);
static void DHMediaSaveHaptic(void);
static void DHFeedSaveRun(id aweme, NSInteger kind, NSString *source, id panel);
static NSArray *DHFeedPanelMergeSaveItems(NSArray *groups, id panel);
static void DHSaveAllAlbumImages(id aweme, NSString *source);
static void DHSaveCoverImage(id aweme, NSString *source);
static void DHSaveMusic(id aweme, NSString *source);
static NSArray *DHChannelCatalog(void);
static void DHChannelRecord(NSArray *models, NSArray *channelIDs);
static NSInteger DHChannelHiddenCount(void);
static void DHSetAllTopChannelsHidden(BOOL hidden);
static NSArray *DHWorkMenuCatalog(void);
static void DHWorkMenuRecord(NSArray *groups);
static NSArray *DHCommentMenuCatalog(void);
static void DHCommentMenuRecord(NSArray *entries);
static NSArray *DHWorkMenuFilter(NSArray *groups);
static NSArray *DHCommentFilterSections(NSArray *sections);
static NSArray *DHCommentFilterModels(NSArray *models);
static void DHPublishInfoApplyToElement(id element);
static CGFloat DHPublishFontSize(void);
static void DHRefreshPublishInfo(void);
static void DHUpdateDurationLabel(id container, double time, double duration);
static BOOL DHShowDurationEnabled(void);
static BOOL DHShowPublishTimeEnabled(void);
static BOOL DHShowPublishRegionEnabled(void);
static BOOL DHCommentExpandEnabled(void);
static NSString *DHCommentSettingsStatusText(void);
static void DHCommentModelDidSetExpanded(id model, BOOL expanded);
// v1.14 forward declarations.
static void DHResetCommentSortCache(void);
static void DHRecordCommentPanelOpenedProbe(void);
static id DHValueForAwemeModel(id obj);

// ---------- minimal Douyin interfaces (only signatures confirmed in the
// static headers under ~/workspace/douyin/*_headers/ — grep-verified) ----------
@interface AWECommentModel : NSObject
@property (nonatomic, strong) NSNumber *diggCount;
@property (nonatomic, assign) BOOL isPin;
@property (nonatomic, strong) NSArray *imageList;
@property (nonatomic, strong) id sticker;
@property (nonatomic, strong) NSArray *decoratedEmojiInfo;
@property (nonatomic, strong) id audioModel;
@end

@interface AWEBaseListViewModel : NSObject
@property (nonatomic, copy) NSArray *sectionViewModelsArray;
- (void)replaceBySectionViewModels:(NSArray *)arg1;
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2;
- (void)bdv_replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2;
- (void)setSectionViewModelsArray:(NSArray *)arg1;
- (void)appendSectionViewModels:(NSArray *)arg1;
- (void)updateBySectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2;
@end

// v1.16 (item 3): DYKiller LongPressMenu / Progress / PublishInfo /
// TopChannel / VideoFullscreen hook targets. Method names come
// from the DYKiller clone (/tmp/dykiller-ref); 41.4.0 class
// existence was verified by strings on AwemeCore (see V116_CHECK.md).
@interface AWEBaseListSectionViewModel : NSObject
- (void)replaceByModels:(NSArray *)arg1 animated:(BOOL)arg2 sync:(BOOL)arg3;
@end

@interface AWEFeedChannelManager : NSObject
- (void)reloadChannelWithChannelModels:(NSArray *)arg1 currentChannelIDList:(NSArray *)arg2 reloadType:(NSInteger)arg3 selectedChannelID:(NSString *)arg4;
@end

@interface AWELongPressPanelTableViewController : UITableViewController
- (void)setDataArray:(NSArray *)arg1;
@end

// v1.17 (item 7): feed long-press save items (DYKiller 0.7.4
// DKFeedLongPressSave.xm). The base VM carries the tap callback in
// `action`; the group model carries the section's items in groupArr.
@interface AWELongPressPanelBaseViewModel : NSObject
@property (nonatomic, strong) id awemeModel;
@property (nonatomic, assign) unsigned long long actionType;
@property (nonatomic, copy) NSString *duxIconName;
@property (nonatomic, copy) NSString *describeString;
@property (nonatomic, copy) void (^action)(void);
@end
@interface AWELongPressPanelViewGroupModel : NSObject
@property (nonatomic, strong) NSArray *groupArr;
@property (nonatomic, assign) NSInteger groupType;
@property (nonatomic, assign) NSInteger numberOfRowsInSection;
@property (nonatomic, assign) CGFloat cellHeight;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL isModern;
@end
@interface AWELongPressPanelManager : NSObject
+ (instancetype)shareInstance;
- (void)dismissWithAnimation:(BOOL)animated completion:(void (^)(void))completion;
@end
@interface AWEModernLongPressPanelTableViewController : UITableViewController
@end

@interface AWEDProgressCoreContainer : UIView
- (void)updateProgressSliderWithTime:(double)arg1 totalDuration:(double)arg2;
@end

@interface AWEPlayInteractionTimestampElement : NSObject
+ (BOOL)shouldActiveWithData:(id)arg1 context:(id)arg2;
- (void)layoutElementView;
@end

@interface AWEBaseListViewController : UIViewController
@property (nonatomic, strong) AWEBaseListViewModel *viewModel;
@end

@interface AWEAwemeModel : NSObject
@property (nonatomic, strong) id video;
@property (nonatomic, copy) NSString *shareURL;
@property (nonatomic, assign) BOOL preventDownload;
@property (nonatomic, assign) BOOL userFavorited;
@end

@interface AWEVideoModel : NSObject
@property (nonatomic, strong) id playURL;
@property (nonatomic, strong) id downloadURL;
@property (nonatomic, strong) NSArray *bitrateModels;
@property (nonatomic, strong) id playBSModel;
@end

@interface AWEURLModel : NSObject
- (NSArray *)URLList;
@end

@interface AWEVideoBSModel : NSObject
@property (nonatomic, strong) NSNumber *bitrate;
@property (nonatomic, strong) id playAddr;
@end

@interface AWEPlayInteractionViewController : UIViewController
@property (nonatomic, strong) AWEAwemeModel *model;
- (void)showCommentPanelWithParams:(id)arg1;
- (void)showSharePanel;
- (void)performCommentAction;
@end

// v1.8: the right-column share element's view model. Its
// onShareButtonTapped: is the handler a tap on the share button
// (below the favorite button) invokes — confirmed in
// gesture_headers/AWEPlayInteractionShareElementViewModel.h.
@interface AWEPlayInteractionShareElementViewModel : NSObject
- (void)onShareButtonTapped:(id)arg1;
- (void)p_showSharePanelWithEnterMethod:(NSString *)arg1 shareButton:(id)arg2;
@end

@interface AWEAwemePlayInteractionInteractor : NSObject
@property (nonatomic, strong) AWEAwemeModel *model;
@property (nonatomic, strong) id likeViewModel;
@property (nonatomic, strong) id commentViewModel;
@property (nonatomic, strong) id shareViewModel;
@property (nonatomic, strong) id favoriteViewModel;
@property (nonatomic, strong) id personViewModel;
- (void)onCommentButtonClicked:(id)arg1;
- (void)onShareButtonTapped:(id)arg1;
- (void)onFollowViewClicked:(id)arg1 comletion:(id)arg2;
@end

@interface AWEPlayInteractionLikeElementViewModel : NSObject
- (void)onVideoPlayerViewDoubleClickedAtPoint:(CGPoint)arg1;
@end

@interface AWEPlayInteractionFavoriteElementViewModel : NSObject
- (void)onFavoriteButtonClicked:(id)arg1;
@end

@interface AWEPlayInteractionPersonElementViewModel : NSObject
- (void)enterUserDetailWithEnterMethod:(NSString *)arg1 enterPosition:(NSString *)arg2;
@end

@interface AWEDPlayerViewController : UIViewController
- (void)setMute:(BOOL)arg1;
@end

// v1.4 (D): true double-tap entry (GESTURE_CHECK_v14.md §2). The
// single-tap recogniser synthesises double-tap in software:
// tapGesture -> _onVideoPlayerViewClicked: ->
// _onVideoPlayerViewDoubleClicked: -> onPlayer:didDoubleClick:.
@interface AWEAwemeBaseViewController : UIViewController
@property (nonatomic, strong) UITapGestureRecognizer *tapGesture;
- (UIView *)playerGestureRootView;
- (void)_onVideoPlayerViewDoubleClicked:(id)arg1;
- (void)_onVideoPlayerViewClicked:(id)arg1;
@end

// v1.4 (C): native settings cell, only for setCornerType: (see
// SETTINGS_CELL_CHECK_v14.md §2.1 — cornerType is decided in
// cellForRow: 1 = top row, 2 = bottom row, 3 = single row, 0 = middle).
@interface AWESettingsTableViewCell : UITableViewCell
- (void)setCornerType:(NSUInteger)cornerType;
@end

@interface AWEAwemeDetailTableViewController : UIViewController
- (void)scrollToNextVideo;
- (void)scrollToPriviousVideo:(BOOL)arg1;
@end

@interface AWECommentPanelParams : NSObject
- (id)initWithScene:(NSUInteger)arg1;
@end

@interface AWEAwemeSpeedManager : NSObject
+ (instancetype)shareManager;
@property (nonatomic, assign) double currentSpeedInHomepage;
- (void)adjustCurrentSpeedwithFloatValue:(double)arg1;
@end

// v1.6 fix: %hook AWECommentMediaFeedViewController uses self.view,
// but the class was only forward-declared by Logos, so the compiler
// could not see the view property. Declare it as a UIViewController.
@interface AWECommentMediaFeedViewController : UIViewController
@end

// v1.6 fix: UIMenu's designated initializer is not visible to the
// compiler here (Logos only forward-declares the hooked class),
// so declare it; the real implementation is UIKit's.
@interface UIMenu (DHInitDecl)
- (instancetype)initWithTitle:(NSString *)title image:(UIImage *)image identifier:(UIMenuIdentifier)identifier options:(UIMenuOptions)options children:(NSArray<UIMenuElement *> *)children;
@end

// ---------- constants ----------
static NSString *const kDHSortModeDefault = @"default";
// v1.27: single version source — the diagnosis header used to
// hardcode an old version, so a newer build still printed it.
// v1.67 (user): shown as vX.Y-Z (1.67 -> v1.6-7); control keeps 1.67.0.
#define DH_PLUGIN_VERSION @"1.7-15"
static NSString *const kDHSortModeLikes = @"likes";
static NSString *const kDHSortModeImage = @"image";
static NSString *const kDHSortModeEmoji = @"emoji";
static NSString *const kDHSortModeVoice = @"voice";
static NSString *const kDHSortModeTime = @"time";   // v1.68: newest first

// ---------- state ----------
static NSArray *dhOriginalSections = nil;
static __weak id dhOriginalVM = nil;
static __weak id dhCurrentVM = nil;
static BOOL dhSortRetryPending = NO;
// v1.7 (F): first-page gate — do not reorder until the first page
// has loaded (0.5s after the panel appeared, or the section count
// is unchanged across two applies). Plus a per-write-back probe.
static NSTimeInterval dhCommentPanelAppearedAt = 0;
static BOOL dhSortFirstPageReady = NO;
static NSUInteger dhSortLastSectionCount = 0;
static NSInteger dhSortStableApplyCount = 0;
static BOOL dhSortDeferredPending = NO;
static NSString *dhSortWriteProbe = nil;
// ---------- diagnosis state (v1.3): what actually happened at runtime ----------
static NSString *dhSeenSettingsVC = nil;
static NSString *dhSeenShareVC = nil;
static NSString *dhSeenCommentInnerVC = nil;
static NSString *dhSeenCommentListVC = nil;
static NSString *dhSeenCommentVM = nil;
static NSInteger dhSortApplyCount = 0;
static NSInteger dhSortWriteCount = 0;
static NSInteger dhShareCandidatesFound = -1;
static BOOL dhSharePairFound = NO;
static NSInteger dhSettingsSectionCount = -1;
static NSInteger dhSettingsSection0Rows = -1;
static NSString *dhSettingsSection0FirstTitle = nil;
static NSInteger dhCommentModelsRead = 0;
static BOOL dhCommentDiggAllZero = YES;
static NSString *dhCommentProbe = nil;
static NSInteger dhGestureDoubleCount = 0;
static NSInteger dhGestureLongCount = 0;
static NSString *dhGestureLast = nil;
static NSString *dhGestureLastBlocked = nil;
// v1.4 (D): per-entry trigger counts for the true gesture entries,
// plus a probe string describing the native tap recogniser.
static NSInteger dhDoubleHookCount = 0;
static NSInteger dhSpeedHookCount = 0;
static NSInteger dhPanelHookCount = 0;
static NSInteger dhTapClickHookCount = 0;
static NSString *dhGestureProbe = nil;
static NSTimeInterval dhGestureLastLongHandled = 0;
// v1.4 (E): share probe (full button list) and apply count.
static NSString *dhShareProbe = nil;
static NSInteger dhShareApplyCount = 0;
static NSMutableArray<NSString *> *dhRecentPages = nil;
static __weak id dhShareLastVC = nil;
static NSTimeInterval dhShareLastScan = 0;
static __weak UIButton *dhDiagButton = nil;
static __weak id dhCommentListVC = nil;
static __weak id dhInnerVC = nil;
static __weak UIButton *dhSortButton = nil;
static BOOL dhSortButtonPositioned = NO;
// v1.41 (item 2): sort-button appearance probe — which path applied
// the disc colour last (creation / panel open / window / layout /
// trait), and the trait + colour it applied.
static NSInteger dhSortButtonAppearanceCount = 0;
static NSString *dhSortButtonAppearanceProbe = nil;
static NSInteger dhSortButtonLastStyle = -1;
static BOOL dhCommentPanelVisible = NO;
// v1.5: share probe (every scan attempt) + factory/container counters.
static NSInteger dhShareScanAttempts = 0;
static NSInteger dhShareFactoryCount = 0;
static NSString *dhShareFactoryVCName = nil;
static NSString *dhShareContentVCName = nil;
static NSString *dhShareParentChain = nil;
static NSString *dhShareLastTrigger = nil;
static NSInteger dhShareContactLayoutCount = 0;
static NSInteger dhShareContactAppearCount = 0;
static NSMutableArray<NSString *> *dhShareArmEvents = nil;
static NSInteger dhShareContainerAppearCount = 0;
static NSInteger dhShareContainerLayoutCount = 0;
static BOOL dhShareTickArmed = NO;
static NSInteger dhShareTickCount = 0;
static NSInteger dhShareTickMisses = 0;
// v1.28 (item 7): comment long-press share panel — input overlay
// (AWEIMShareImpl.ShareAdditionTextView) layout hook + section
// state-change hook (user plan §2, DYKiller DKShareSelectionHooks).
static NSInteger dhShareAddTextLayoutCount = 0;
static NSInteger dhShareAddTextFoundCount = 0;
static NSInteger dhShareAddTextHideCount = 0;
static NSInteger dhShareAddTextWidenCount = 0;
static NSInteger dhShareAddTextSectionCount = 0;
static NSInteger dhShareAddTextSectionOverlayCount = 0;
static NSInteger dhShareAddTextVideoSkippedCount = 0;
static NSString *dhShareAddTextOverlayClassName = nil;
static NSString *dhShareAddTextButtonClassName = nil;
static NSString *dhShareAddTextLastHost = nil;
static NSString *dhShareAddTextLastPair = nil;
// v1.30 (item b): install proof + extra triggers for the comment
// share input area — the v1.28 report showed the layout hook
// never fired (0) while the section callback fired 3 times and
// never found the overlay. dhShareAddTextInstallProbe records
// whether the classes were found and %init ran at startup;
// didMoveToWindow/didMoveToSuperview fire when the overlay is
// added (the class implements both — 41.4.0 method list), which
// is earlier and more reliable than layoutSubviews for a lazily
// created view.
static NSString *dhShareAddTextInstallProbe = nil;
static NSInteger dhShareAddTextWindowCount = 0;
static NSInteger dhShareAddTextSuperviewCount = 0;
static NSInteger dhShareAddTextRetryCount = 0;
static NSString *dhShareAddTextSearchProbe = nil;
static NSTimeInterval dhStartupTime = 0;
// v1.21: crash-on-return-home tracing — last changed setting +
// which settings-change refreshes ran (last 10). Shown in the
// diagnosis report under 【设置变更与刷新】.
static NSString *dhLastChangedSetting = nil;
static NSMutableArray<NSString *> *dhRefreshRunLog = nil;
static void DHNoteRefreshRun(NSString *name) {
    if (!name.length) return;
    if (!dhRefreshRunLog) dhRefreshRunLog = [NSMutableArray array];
    NSString *ts = [NSString stringWithFormat:@"%.1fs", [[NSDate date] timeIntervalSince1970] - dhStartupTime];
    [dhRefreshRunLog addObject:[NSString stringWithFormat:@"%@ @%@", name, ts]];
    while (dhRefreshRunLog.count > 10) [dhRefreshRunLog removeObjectAtIndex:0];
}
// v1.23: last action before a crash, persisted to NSUserDefaults so
// it survives the crash and shows in the NEXT launch's diagnosis
// (【闪跳前最后操作】). Written at human pace only (settings change,
// page open, startup markers) — never on a hot path.
static NSString *dhLastActionProbe = nil;
static void DHNoteLastAction(NSString *desc) {
    if (!desc.length) return;
    NSString *ts = [NSString stringWithFormat:@"%.1fs", [[NSDate date] timeIntervalSince1970] - dhStartupTime];
    dhLastActionProbe = [NSString stringWithFormat:@"%@ @%@", desc, ts];
    @try {
        [DHDefaults() setObject:dhLastActionProbe forKey:@"DouyinHelperLastActionBeforeCrash"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
    } @catch (NSException *e) {}
}
// v1.5: download / save probes.
static NSString *dhDownloadProbe = nil;
static NSString *dhCommentSaveProbe = nil;
static NSString *dhChatSaveProbe = nil;
// v1.6: share (gate deleted; per-scan census, new counters).
static NSInteger dhSharePanelAppearCount = 0;
static NSInteger dhSharePanelLayoutCount = 0;
static NSInteger dhShareOuterLayoutCount = 0;
static NSInteger dhShareSetBottomButtonsCount = 0;
static NSInteger dhShareTransferCount = 0;
static NSInteger dhSharePOpenCount = 0;
static NSInteger dhShareContainerInitCount = 0;
static NSString *dhShareTickDisarmReason = nil;
static NSString *dhShareTickArmedBy = nil;
static NSString *dhShareApplyProbe = nil;
static NSString *dhShareOpenProbe = nil;
// v1.6: gestures (last-10 event ring, dedupe, panel close time).
static NSMutableArray<NSString *> *dhGestureEvents = nil;
static NSInteger dhGestureLongDedupedCount = 0;
static NSInteger dhDoubleNoPointCount = 0;
static NSInteger dhGestureLastLongZone = -1;
static NSString *dhGestureLastLongAction = nil;
static NSTimeInterval dhCommentPanelClosedAt = 0;
static CGPoint dhLastTapPoint = CGPointZero;
static NSTimeInterval dhLastTapTime = 0;
static NSString *dhGestureLastHitControl = nil;
// v1.6: saves (split probes, preview cache, sticker capture).
static NSString *dhHomeSaveProbe = nil;
static NSString *dhAlbumSaveProbe = nil;
// v1.8 probes: open-comment identity, sticker format, last download aweme.
static NSString *dhCommentOpenProbe = nil;
static NSString *dhCommentButtonFindProbe = nil;
static NSString *dhCommentOpenPollProbe = nil;
// v1.30 (item a): the v1.28 premise "the element is in the view
// tree" is false — 13 rows and 6 right-rail rows scanned, zero
// matches. New routes: (1) capture the element instance by
// hooking its lifecycle (viewController_willDisplay /
// activateInfoWithData:), (2) find the button by identity
// (AWEFeedVideoButton + accessibility label containing 评论),
// (3) the old element-first search as a fallback, (4) the
// interactor.commentViewModel path with no button at all.
static __weak id dhCapturedCommentElement = nil;
static NSString *dhCapturedCommentElementProbe = nil;
static NSInteger dhCapturedCommentElementCount = 0;
// v1.14 (3): whether the "面板打开时读到N条" tail of
// dhCommentOpenProbe has been refreshed with the loaded list for
// the current panel open (reset by DHResetCommentSortCache).
static BOOL dhCommentOpenProbeCounted = NO;
static NSString *dhStickerProbe = nil;
// v1.28 (item 6): GIF save counters — facts only, never a claim
// that the save is fixed.
static NSInteger dhGIFPreferGIFRequests = 0;
static NSInteger dhGIFDirectCount = 0;
static NSInteger dhGIFRetryCount = 0;
static NSInteger dhGIFRebuiltCount = 0;
static NSInteger dhGIFMisjudgedFrames = 0;
static NSInteger dhGIFStickerStaticDropped = 0;
static NSString *dhImageSaveProbe = nil;
static NSString *dhLastDownloadAwemeID = nil;
static NSString *dhPreviewSaveProbe = nil;
static NSString *dhLivePhotoProbe = nil;
static NSString *dhCommentShowProbe = nil;
// v1.6 fix: these two probes were defined after DHDiagnosisReport
// (which uses them), so the compiler saw them as undeclared.
// They live here now, with their only definition.
static NSString *dhSortPanelProbe = nil;
static NSString *dhBarGapProbe = nil;   // v1.68 publish line / related bar gap
static NSString *dhBarGapProbeRelated = nil;   // v1.7-10: last 相关搜索 result
static NSString *dhBarGapProbeCollection = nil;   // v1.7-10: last 合集 result
static NSString *dhShareLiveWMProbe = nil;
static NSString *dhShareLiveWMProbe2 = nil;   // v1.69 last 实况照片 tap
static NSInteger dhShareLiveHits = 0;
static NSMutableDictionary<NSString *, NSNumber *> *dhShareLiveHitMap = nil;   // v1.7-0 per-hook hits
static NSString *dhShareLiveMethodDump = nil;
static NSString *dhSortTapProbe = nil;
static NSMutableArray<NSString *> *dhShareLiveURLLog = nil;   // v1.7-1 URLs requested while armed
static BOOL DHShareLiveArmed(void);
static void DHShareLiveHit(NSString *k) {
    dhShareLiveHits++;
    if (!dhShareLiveHitMap) dhShareLiveHitMap = [NSMutableDictionary dictionary];
    dhShareLiveHitMap[k] = @([dhShareLiveHitMap[k] integerValue] + 1);
}   // v1.68 share 实况照片 watermark patch
static NSString *dhAwemeSourceProbe = nil;
// v1.9: download resolve probe (awemeId/author/type/URL counts) and
// the sticker-bubble companion-button probe.
static NSString *dhDownloadResolveProbe = nil;
static NSString *dhStickerBubbleProbe = nil;
// v1.16: comment text features (DY778 正文展开).
static NSMutableSet<NSString *> *dhManualCollapsedCommentIDs = nil;
static NSMutableSet<NSString *> *dhExpandedCommentIDs = nil;
static BOOL dhSettingExpandFromPlugin = NO;
// v1.17: item-3 probes + fullscreen cache.
static NSString *dhTopChannelProbe = nil;
static NSString *dhPublishInfoProbe = nil;
static NSInteger dhPublishInfoAppliedCount = 0;
// v1.29 (item 3): last applied timestamp row height (for the
// diagnostic — proves the line height follows the font size).
// Declared here (before the diagnostic builder) rather than with
// DHPublishFontSize, which sits below the builder in this file.
static CGFloat dhPublishRowHeight = 0;
static NSInteger dhDurationAppliedCount = 0;
// v1.17 (item 1): per-hook call counters, so the diagnosis can tell
// "hook never fired" apart from "hook fired but the gate blocked it".
static NSInteger dhWorkMenuSetDataCalls = 0;
static NSInteger dhWorkMenuDataArrayCalls = 0;
static NSInteger dhWorkMenuGroupsSeen = 0;
static NSInteger dhWorkMenuItemsSeen = 0;
static NSString *dhWorkMenuProbe = nil;
static NSInteger dhCommentMenuSectionCalls = 0;
static NSInteger dhCommentMenuModelCalls = 0;
static NSInteger dhCommentMenuModelsSeen = 0;
static NSString *dhCommentMenuProbe = nil;
static NSInteger dhDurationHookCalls = 0;
static NSInteger dhDurationContainerSeen = 0;
static NSString *dhSortSessionProbe = nil;
static NSInteger dhSortWriteSkippedNoOp = 0;
static NSString *dhCommentPanelOpenedAwemeId = nil;
// v1.17 (item 2): open-comment verification chain state.
// v1.18: item-1 black-block probe + open latency; item-3 fullscreen
// sub-option counters; item-4 duration style probe; item-7 dedup;
// item-10 share-menu rows.
static NSInteger dhDurationInlineFallbackCount = 0;
static NSInteger dhDurationLiftCount = 0;
static NSInteger dhShareMenuGenerateCalls = 0;
static NSInteger dhShareMenuFilteredOut = 0;
static NSInteger dhShareMenuSetDataSourceCalls = 0;
static NSInteger dhShareMenuSetDataSourceLastFiltered = 0;
static NSInteger dhShareMenuViewSeen = 0;
static NSInteger dhShareMenuViewHidden = 0;
static NSString *dhShareMenuProbe = nil;
static NSString *dhSharePanelOpenProbe = nil;
static NSTimeInterval dhShareMenuLastViewScan = 0;
static NSInteger dhSaveDedupedCount = 0;
static NSString *dhSaveDedupProbe = nil;
static NSMutableDictionary *dhRecentSaveKeys = nil;
static NSHashTable *dhDurationContainers = nil;
// v1.18 (item 12): privacy interception counters.
static NSInteger dhPrivacyVisitBlockedCount = 0;
static NSString *dhPrivacyVisitBlockedProbe = nil;
static NSInteger dhPrivacyReadBlockedCount = 0;
static NSString *dhPrivacyReadBlockedProbe = nil;
// v1.18 (item 13): global scale.
static NSInteger dhGlobalScaleAppliedCount = 0;
static NSString *dhGlobalScaleProbe = nil;
// v1.33: tab badge probe only — the DUXBadge text read when the
// message list appears (evidence that local clearing works).
static NSString *dhBadgeTabProbe = nil;
// v1.34 (badge): read-receipt probe storage (helpers defined in
// the privacy section, below the diagnostic builder).
static NSMutableDictionary *dhReadProbeCounts = nil;
static NSMutableDictionary *dhReadProbeTimes = nil;
static NSMutableArray *dhReadProbeNetURLs = nil;
static NSObject *dhReadProbeLock = nil;
static NSString *dhReadProbeInstall = nil;
// v1.30 (black cover): comment-panel HUD top black cover, re-added
// from v1.25 — lost in the v1.26 revert to the v1.24 baseline
// (which never had it). Hide when the panel opens, restore when
// it closes; the comment key is separate from fullscreen's key
// so the two hiders never fight. Counts hide + restore events.
static NSString *dhCommentBlackBlockProbe = nil;
static NSInteger dhBlackBlockHiddenCount = 0;
static NSInteger dhBlackBlockRestoredCount = 0;
// v1.31 (black cover, continuous): re-appearance count, description
// of the last hidden cover, per-open candidate count, and a weak
// ref to the last hidden cover (to tell a new cover instance from
// the same one being un-hidden).
static NSInteger dhBlackBlockReappearedCount = 0;
static NSString *dhBlackBlockHiddenCoverDesc = nil;
static NSInteger dhBlackBlockLastOpenCandidates = 0;
static __weak UIView *dhBlackBlockLastHiddenCover = nil;
// v1.39 (item 1): first-hide latency + flash count. The v1.31
// 0.5s sweep leaves a window where the cover is visible on open;
// a hide found by the periodic sweep (or the +0.5s probe) counts
// as a flash — it was on screen until a delayed check. Hides from
// the immediate open sweeps / didMoveToWindow happen before the
// next draw and are not flashes.
static NSTimeInterval dhBlackBlockOpenStartedAt = 0;
static NSString *dhBlackBlockFirstHideDesc = nil;
static BOOL dhBlackBlockFirstHideRecordedThisOpen = NO;
static NSInteger dhBlackBlockFlashCount = 0;
// v1.62: related-search / collection bar transparency counters.
static NSInteger dhRelatedBarRestoredCount = 0;
static NSInteger dhBarClearedTotal = 0;
static NSInteger dhBarAnchorHookRuns = 0;
static NSInteger dhBarRowRelatedRuns = 0;
static NSInteger dhBarRowCollectionRuns = 0;
static NSInteger dhBarSweepCount = 0;
static NSInteger dhBarSweepFound = 0;
static BOOL dhBarFeedVisible = NO;
static NSTimer *dhBarTickTimer = nil;
// v1.28 (item 5): 功能增强 per-item counters (diagnostic block).
static NSInteger dhProgressAlwaysCalls = 0;
static NSInteger dhProgressAlwaysEffective = 0;
static NSInteger dhProgressPlayedCalls = 0;
static NSInteger dhProgressPlayedFaded = 0;
static NSInteger dhNowPlayingBlockedCount = 0;
static NSInteger dhNowPlayingClearedCount = 0;
static NSInteger dhInfoCopyInstalledNickname = 0;
static NSInteger dhInfoCopyInstalledDescription = 0;
static NSInteger dhInfoCopyNicknameCount = 0;
static NSInteger dhInfoCopyDescriptionCount = 0;
// v1.29 (item 2): caption fold-state probe — the description
// label's numberOfLines is the fold signal (limited = folded,
// 0/unlimited = expanded). Recorded before the copy and 0.6s
// after, so the diagnostic shows whether our long-press expanded it.
static NSString *dhInfoCopyExpandProbe = nil;
static NSInteger dhCommentCopyTappedCount = 0;
static NSInteger dhCommentCopyStrippedCount = 0;
// v1.19 (item 3): comment-panel aweme verification.
// v1.19 (item 6): DYYY-style sticker save + comment audio save.
static NSString *dhStickerSaveEntryProbe = nil;
// v1.19 (item 7): DYKiller fullscreen port counters (the v1.17/v1.18
// window-walk "renail" is deleted — diagnosis showed 0 adjustments).
// v1.19 (item 8): long-press speed edge strips.
static NSInteger dhSpeedEdgeTriggeredCount = 0;
static NSInteger dhSpeedEdgeIgnoredCount = 0;
// v1.59: 41.x DPlayer speed path (AWEDSpeedCoreContainer handleFastSpeed:).
static NSInteger dhDSpeedBeganCount = 0;
static NSInteger dhDSpeedAllowedCount = 0;
static NSInteger dhDSpeedBlockedCount = 0;
static NSString *dhDSpeedProbe = nil;
static NSString *dhDSpeedInstallProbe = nil;
// v1.19 (item 9): profile slimming diagnostics, per row.
static NSInteger dhProfileNavSeen[4];
static NSInteger dhProfileNavApplied[4];
static NSInteger dhProfilePlusSeen = 0;
static NSInteger dhProfilePlusApplied = 0;
static NSInteger dhProfileArrowSeen = 0;
static NSInteger dhProfileArrowApplied = 0;
static NSInteger dhProfileCapsuleSeen = 0;
static NSInteger dhProfileCapsuleApplied = 0;
static NSInteger dhProfileCapsuleBuildNil = 0;
static NSInteger dhProfileSectionFilterRuns = 0;
static NSString *dhProfileSectionProbe = nil;
static NSInteger dhProfileCellSeen = 0;
static NSInteger dhProfileCellApplied = 0;
static NSInteger dhProfileEmptyGuideHiddenCount = 0;
static NSInteger dhProfileTabFilterRuns = 0;
static NSInteger dhProfileTabRemovedCount = 0;
static NSString *dhProfileTabProbe = nil;
static NSInteger dhProfileTabComponentsSeen = 0;
static NSInteger dhProfileRefreshCount = 0;
// v1.17 (item 7): media-save entries (entry / source / result), newest last.
static NSMutableArray<NSString *> *dhMediaSaveEntries = nil;
// v1.16 (item 4/6): last gesture-action failure reason (toasted, not silent).
static NSString *dhLastActionFailure = nil;
// v1.10: long-press speed central-rect probe + download branch probe.
static NSString *dhSpeedRectProbe = nil;
static NSString *dhDownloadBranchProbe = nil;
// v1.9: the anchored sort panel + its outside-tap mask (both live
// inside the comment panel root view, so they vanish with it).
static UIView *dhSortPanelView = nil;
static UIView *dhSortPanelMask = nil;
static UIView *dhSortPanelTriangle = nil;
static __weak UIViewController *dhSortSheetVC = nil;
static NSMutableArray<NSString *> *dhDownloadProbeLines = nil;
static __weak id dhMediaFeedVC = nil;
static __weak id dhMediaFeedCellVC = nil;
static __weak UIView *dhTargetStickerView = nil;
static id dhLastStickerComment = nil;
static NSInteger dhCurrentImageIndexSeen = -1;
// v1.6: sort panel.
static __weak UIView *dhSortButtonContainer = nil;
static CGRect dhSortAnchorFrame = CGRectZero;
// v1.5: perf timings (ms).
static double dhSortLastMs = -1;
static double dhPageHookLastMs = -1;
static double dhPageHookMaxMs = 0;
// v1.5: sort cache + last applied output (skip no-op re-sorts).
static NSMutableDictionary *dhModelCache = nil;
static NSString *dhLastSortMode = nil;
static NSArray *dhLastSortOutput = nil;
static const NSInteger kDHEmoticonSaveTag = 987002;
// -1 = tab unknown yet: show the button by default (v1.0 hid it when
// currentTab's meaning was unconfirmed). Only hide after a tab switch
// is actually observed.
static NSInteger dhCurrentTabIndex = -1;
static BOOL dhApplyingSort;
// v1.15: sort session keyed by the panel's aweme id (clean refactor —
// see DHSortEnsureSessionForVM). The old cache was keyed by VM object
// identity and needed the v1.14 disjoint-list guard as a patch; the
// aweme id is now the primary key and the guard stays only as a net.
static NSString *dhSortSessionAwemeId;
static __weak id dhInteractor = nil;
static BOOL dhMuted = NO;
static char kDHShareFramesKey;
static const NSInteger kDHSortButtonTag = 987001;

// ---------- NSUserDefaults ----------
static NSUserDefaults *DHDefaults(void) {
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

static BOOL DHCommentSortEnabled(void) {
    if (DHPrefObject(@"DouyinHelperCommentSortEnabled") == nil) return YES;
    return DHPrefBool(@"DouyinHelperCommentSortEnabled");
}

static BOOL DHShareHideEnabled(void) {
    if (DHPrefObject(@"DouyinHelperHideCreateGroup") == nil) return YES;
    return DHPrefBool(@"DouyinHelperHideCreateGroup");
}

// v1.52: related-search/collection bar background transparency,
// default ON (trial build — the user wants to see the effect
// immediately; turning it off restores the original colours
// through the layoutSubviews restore path).
static BOOL DHRelatedBarTransparentEnabled(void) {
    if (DHPrefObject(@"DouyinHelperRelatedBarTransparent") == nil) return YES;
    return DHPrefBool(@"DouyinHelperRelatedBarTransparent");
}

// v1.5: new save switches (all default on) + gesture haptics (default on).

static BOOL DHSaveCommentImageEnabled(void) {
    if (DHPrefObject(@"DouyinHelperSaveCommentImageEnabled") == nil) return YES;
    return DHPrefBool(@"DouyinHelperSaveCommentImageEnabled");
}

static BOOL DHSaveCommentStickerEnabled(void) {
    if (DHPrefObject(@"DouyinHelperSaveCommentStickerEnabled") == nil) return YES;
    return DHPrefBool(@"DouyinHelperSaveCommentStickerEnabled");
}

static BOOL DHSaveChatStickerEnabled(void) {
    if (DHPrefObject(@"DouyinHelperSaveChatStickerEnabled") == nil) return YES;
    return DHPrefBool(@"DouyinHelperSaveChatStickerEnabled");
}

static BOOL DHGestureHapticsEnabled(void) {
    if (DHPrefObject(@"DouyinHelperGestureHapticsEnabled") == nil) return YES;
    return DHPrefBool(@"DouyinHelperGestureHapticsEnabled");
}

// ---------- v1.15 defaults ----------
// DY778 appearance (D1/D2): theme system/light/dark + accent colour.
// Defaults stay DouyinHelper blue — DY778's #55CDB9 is its own brand.
static NSString *DHAppearanceTheme(void) {
    NSString *t = [DHDefaults() stringForKey:@"DouyinHelperAppearanceTheme"];
    return t.length ? t : @"system";
}
// DYKiller feature switches (all default OFF except the two native
// watermark removals, which only remove a watermark the user already
// asked to remove everywhere else in this plugin).
static BOOL DHBlockSideBarSwipeEnabled(void) {
    if (DHPrefObject(@"DouyinHelperBlockSideBarSwipe") == nil) return NO;
    return DHPrefBool(@"DouyinHelperBlockSideBarSwipe");
}
static BOOL DHProgressAlwaysVisibleEnabled(void) {
    if (DHPrefObject(@"DouyinHelperProgressAlwaysVisible") == nil) return NO;
    return DHPrefBool(@"DouyinHelperProgressAlwaysVisible");
}
static BOOL DHProgressPlayedOnlyEnabled(void) {
    if (DHPrefObject(@"DouyinHelperProgressPlayedOnly") == nil) return NO;
    return DHPrefBool(@"DouyinHelperProgressPlayedOnly");
}
static BOOL DHBlockNowPlayingEnabled(void) {
    if (DHPrefObject(@"DouyinHelperBlockNowPlaying") == nil) return NO;
    return DHPrefBool(@"DouyinHelperBlockNowPlaying");
}
static BOOL DHLongPressCopyNicknameEnabled(void) {
    if (DHPrefObject(@"DouyinHelperLongPressCopyNickname") == nil) return NO;
    return DHPrefBool(@"DouyinHelperLongPressCopyNickname");
}
static BOOL DHLongPressCopyDescriptionEnabled(void) {
    if (DHPrefObject(@"DouyinHelperLongPressCopyDescription") == nil) return NO;
    return DHPrefBool(@"DouyinHelperLongPressCopyDescription");
}
static BOOL DHCommentCopyWithoutNameEnabled(void) {
    if (DHPrefObject(@"DouyinHelperCommentCopyWithoutName") == nil) return NO;
    return DHPrefBool(@"DouyinHelperCommentCopyWithoutName");
}
static BOOL DHVideoAudioMixEnabled(void) {
    if (DHPrefObject(@"DouyinHelperVideoAudioMix") == nil) return YES;
    return DHPrefBool(@"DouyinHelperVideoAudioMix");
}
static BOOL DHCommentImageNoWatermarkEnabled(void) {
    if (DHPrefObject(@"DouyinHelperCommentImageNoWatermark") == nil) return YES;
    return DHPrefBool(@"DouyinHelperCommentImageNoWatermark");
}
static BOOL DHCommentLiveNoWatermarkEnabled(void) {
    if (DHPrefObject(@"DouyinHelperCommentLiveNoWatermark") == nil) return YES;
    return DHPrefBool(@"DouyinHelperCommentLiveNoWatermark");
}
// ---------- v1.16 defaults (DY778 comment settings + DYKiller item 3) ----------
// DY778's own defaults: sort OFF, expand OFF. DYKiller item-3
// switches: all default OFF.
static BOOL DHCommentExpandEnabled(void) {
    if (DHPrefObject(@"DouyinHelperCommentExpandEnabled") == nil) return NO;
    return DHPrefBool(@"DouyinHelperCommentExpandEnabled");
}
// ---------- v1.18 defaults (options for copied features) ----------
// Duration style (DYKiller DKProgressTimeStyle): 0 off, 1 inline
// (both ends), 2 trailing-above, 3 trailing-below, 4 split-above,
// 5 split-below. Migration: a v1.16/v1.17 ON switch becomes style 1.
static NSInteger DHDurationStyle(void) {
    if (DHPrefObject(@"DouyinHelperShowVideoDurationStyle") == nil) {
        if (DHPrefObject(@"DouyinHelperShowVideoDuration") != nil &&
            DHPrefBool(@"DouyinHelperShowVideoDuration")) return 1;
        return 0;
    }
    NSInteger v = [DHDefaults() integerForKey:@"DouyinHelperShowVideoDurationStyle"];
    if (v < 0) return 0;
    if (v > 5) return 5;
    return v;
}
static NSString *DHDurationStyleName(NSInteger style) {
    switch (style) {
        case 1: return @"两端";
        case 2: return @"右端 · 上方";
        case 3: return @"右端 · 下方";
        case 4: return @"两端 · 上方";
        case 5: return @"两端 · 下方";
        default: return @"关闭";
    }
}
static BOOL DHShowDurationEnabled(void) {
    return DHDurationStyle() != 0;
}
// Fullscreen sub-options (DYKiller 0.7.4 behaviours, each gated on
// the master fullscreen switch too). Defaults ON: a user who had
// fullscreen on keeps the full behaviour.
// v1.20 (crash fix): kill-switch for the v1.19 DYKiller
// table-stretch + detail row-height + card-fit cluster.
// DEFAULT OFF. v1.19 crashed Douyin on launch and this cluster
// is the prime suspect: it runs during the very first feed
// layout (table setFrame:, VC viewDidLayoutSubviews, detail row
// heights, card renderInContext sampling). While off, the table
// keeps its native height and detail rows keep native heights
// (fullscreen may show the black bar again — expected).
// Re-enable from 设置 → 工具与外观 → 全屏表格拉伸（实验）.
// v1.23 (launch-crash fix): kill-switch for the v1.22 tab-bar
// extras clear (appearance + glassEffect + filler + parent).
// Default OFF — OFF restores the v1.19-level clear, which shipped
// in v1.19-v1.21 without a launch crash. Turn it on only to
// re-test whether the extras clear is the launch-crash cause.
// v1.22 (item 1): master/slave linkage for the four fullscreen switches.
// Master ON -> all three subs ON; master OFF -> all three OFF; a sub
// turned OFF -> master OFF too (a lone sub ON while the master is OFF
// is inert — every apply function gates on the master — and the sub
// detail text says so). Stored keys are written directly; no migration
// of old values is needed beyond the startup sync below.
// v1.22 (item 1): startup sync for a contradictory stored state
// (master ON + a sub OFF — the state in the user's screenshot).
// Master ON implies all three subs ON.
// v1.18 (item 12): privacy. Both default OFF - the user must opt in.
// Verified on 41.4.0: /aweme/v1/profile/record exists in AwemeCore,
// as do AWEProfileUserDetailComponent reportUserDetailVisitIfNeeded:
// and AWEProfileRecordHelper postProfileRecordWithParams:/WithKey:.
// Read receipts (v1.33): only the actual SEND is blocked. The
// app/SDK entries (AWEIMNewMessageDataController
// markConversationRead, IESIMMessageDataManager markMessageRead,
// BDECPigeonConversationManager
// markAllMessagesAsReadInConversation:mode:completion:) run
// normally so local read-index recording and unread clearing
// work the way Douyin does them. Blocked instead are the two
// pigeon send methods (binary-verified in 41.4.0):
// sendReadMesssageInConversation:markedMessage: and
// sendConversationAllReadMesssageWithBizConversationID:
// conGroupId:pigeonBizType:. /aweme/v1/im/read_once/* is
// view-once, NOT normal chat - excluded.
static BOOL DHBlockProfileVisitEnabled(void) {
    return DHPrefBool(@"DouyinHelperBlockProfileVisit");
}
static BOOL DHBlockChatReadReceiptEnabled(void) {
    return DHPrefBool(@"DouyinHelperBlockChatReadReceipt");
}
// v1.19 (item 5): diagnosis floating button, default OFF — the
// report itself is always reachable from the settings page.
// v1.64: hide Douyin's "版本更新 / 当前应用版本过低" popup, default on.
static BOOL DHBlockUpgradeAlertEnabled(void) {
    if (DHPrefObject(@"DouyinHelperBlockUpgradeAlert") == nil) return YES;
    return DHPrefBool(@"DouyinHelperBlockUpgradeAlert");
}
// v1.63: two-finger long press on the feed opens settings (DYYY port), default on.
static BOOL DHTwoFingerSettingsEnabled(void) {
    if (DHPrefObject(@"DouyinHelperTwoFingerSettings") == nil) return YES;
    return DHPrefBool(@"DouyinHelperTwoFingerSettings");
}
static BOOL DHShowDiagButtonEnabled(void) {
    return DHPrefBool(@"DouyinHelperShowDiagButton");
}
// v1.19 (item 8): long-press speed edge-strip width in points
// (each side). Default 40pt; 0 disables edge speed entirely.
// Stored as a number; clamped to [0, 150].
static CGFloat DHSpeedEdgeWidth(void) {
    id v = DHPrefObject(@"DouyinHelperSpeedEdgeWidth");
    if (!v) return 40;
    CGFloat w = [v doubleValue];
    if (w < 0) return 0;
    if (w > 150) return 150;
    return w;
}
static NSString *DHSpeedEdgeWidthDisplayText(void) {
    CGFloat w = DHSpeedEdgeWidth();
    if (w <= 0) return @"关闭（不触发倍速）";
    return [NSString stringWithFormat:@"%.0fpt（左右各）", w];
}
// v1.18 (item 13): global scale. DYYY (huami1314 latest, commit
// 9f35660) has NO true app-wide scale: its "缩放与大小" section
// has two text-field rows - "右侧栏缩放度" (DYYYElementScale) and
// "昵称文案缩放" (DYYYNicknameScale), placeholder "不填默认" -
// applied as CGAffineTransform on the right / left
// AWEElementStackView in layoutSubviews (+ left also in
// arrangedSubviews). One DouyinHelper row drives BOTH stacks with
// the same value, stored as a string (empty = default 1.0).
// Values are read live from NSUserDefaults on every layout, so
// they apply immediately and survive a restart.
static CGFloat DHGlobalScaleValue(void) {
    NSString *s = [DHDefaults() stringForKey:@"DouyinHelperGlobalScale"];
    if (!s.length) return 0;
    CGFloat v = [s floatValue];
    if (v <= 0) return 0;
    if (v < 0.01) v = 0.01;
    if (v > 3.0) v = 3.0;
    return v;
}
static NSString *DHGlobalScaleDisplayText(void) {
    CGFloat v = DHGlobalScaleValue();
    if (v <= 0) return @"未设置（默认）";
    return [NSString stringWithFormat:@"×%@（右侧栏 + 昵称文案）", [DHDefaults() stringForKey:@"DouyinHelperGlobalScale"] ?: @""];
}
// Publish time/region display format: full "yyyy-MM-dd HH:mm",
// short "MM-dd HH:mm", relative ("刚刚/x分钟前/x小时前/x天前").
static NSString *DHPublishFormat(void) {
    NSString *f = [DHDefaults() stringForKey:@"DouyinHelperPublishTimeFormat"];
    if ([f isEqualToString:@"short"] || [f isEqualToString:@"relative"]) return f;
    return @"full";
}
static NSString *DHPublishFormatName(NSString *fmt) {
    if ([fmt isEqualToString:@"short"]) return @"短日期";
    if ([fmt isEqualToString:@"relative"]) return @"相对时间";
    return @"完整日期";
}
static BOOL DHShowPublishTimeEnabled(void) {
    if (DHPrefObject(@"DouyinHelperShowPublishTime") == nil) return NO;
    return DHPrefBool(@"DouyinHelperShowPublishTime");
}
static BOOL DHShowPublishRegionEnabled(void) {
    if (DHPrefObject(@"DouyinHelperShowPublishRegion") == nil) return NO;
    return DHPrefBool(@"DouyinHelperShowPublishRegion");
}
static BOOL DHChannelHidden(NSString *channelID) {
    if (!channelID.length) return NO;
    return DHPrefBool([@"DouyinHelperHideTopChannel." stringByAppendingString:channelID]);
}
static BOOL DHWorkMenuHidden(NSString *itemID) {
    if (!itemID.length) return NO;
    return DHPrefBool([@"DouyinHelperHideWorkMenu." stringByAppendingString:itemID]);
}
static BOOL DHCommentMenuHidden(NSString *itemID) {
    if (!itemID.length) return NO;
    return DHPrefBool([@"DouyinHelperHideCommentMenu." stringByAppendingString:itemID]);
}
// v1.22 (item 4): hidden counts for the unified hide-switch diagnosis.
static NSInteger DHShareMenuHiddenCount(void) {
    NSInteger n = 0;
    for (NSDictionary *item in DHShareMenuCatalog()) {
        if (DHPrefBool(DHShareMenuHideKey(item[@"id"]))) n++;
    }
    return n;
}
static NSInteger DHWorkMenuHiddenCount(void) {
    NSInteger n = 0;
    for (NSDictionary *item in DHWorkMenuCatalog()) {
        if (DHWorkMenuHidden(item[@"id"])) n++;
    }
    return n;
}
static NSInteger DHCommentMenuHiddenCount(void) {
    NSInteger n = 0;
    for (NSDictionary *item in DHCommentMenuCatalog()) {
        if (DHCommentMenuHidden(item[@"id"])) n++;
    }
    return n;
}
// ---------- v1.17 defaults (DYKiller 0.7.4 媒体保存子页) ----------
// 作品长按面板 5 项：视频/当前图/全部图默认开，封面/音乐默认关；
// 保存完成震动默认开。
static BOOL DHMediaSaveFeedVideoEnabled(void) {
    if (DHPrefObject(@"DouyinHelperMediaSaveFeedVideo") == nil) return YES;
    return DHPrefBool(@"DouyinHelperMediaSaveFeedVideo");
}
static BOOL DHMediaSaveFeedCurrentImageEnabled(void) {
    if (DHPrefObject(@"DouyinHelperMediaSaveFeedCurrentImage") == nil) return YES;
    return DHPrefBool(@"DouyinHelperMediaSaveFeedCurrentImage");
}
static BOOL DHMediaSaveFeedAllImagesEnabled(void) {
    if (DHPrefObject(@"DouyinHelperMediaSaveFeedAllImages") == nil) return YES;
    return DHPrefBool(@"DouyinHelperMediaSaveFeedAllImages");
}
static BOOL DHMediaSaveFeedCoverEnabled(void) {
    if (DHPrefObject(@"DouyinHelperMediaSaveFeedCover") == nil) return NO;
    return DHPrefBool(@"DouyinHelperMediaSaveFeedCover");
}
static BOOL DHMediaSaveFeedMusicEnabled(void) {
    if (DHPrefObject(@"DouyinHelperMediaSaveFeedMusic") == nil) return NO;
    return DHPrefBool(@"DouyinHelperMediaSaveFeedMusic");
}
// v1.67 (item 7): share panel 实况照片 saves the NO-watermark video as a
// Live Photo. Default ON.
static BOOL DHShareLivePhotoNoWatermarkEnabled(void) {
    if (DHPrefObject(@"DouyinHelperShareLivePhotoNoWatermark") == nil) return YES;
    return DHPrefBool(@"DouyinHelperShareLivePhotoNoWatermark");
}
static BOOL DHMediaSaveHapticEnabled(void) {
    if (DHPrefObject(@"DouyinHelperMediaSaveHaptic") == nil) return YES;
    return DHPrefBool(@"DouyinHelperMediaSaveHaptic");
}
// v1.16 (DY778 Fig 2 status line): "已开启·评论排序、正文展开" etc.
static NSString *DHCommentSettingsStatusText(void) {
    BOOL sortOn = DHCommentSortEnabled();
    BOOL expandOn = DHCommentExpandEnabled();
    if (!sortOn && !expandOn) return @"未开启";
    NSMutableArray *parts = [NSMutableArray array];
    if (sortOn) [parts addObject:@"评论排序"];
    if (expandOn) [parts addObject:@"正文展开"];
    return [@"已开启·" stringByAppendingString:[parts componentsJoinedByString:@"、"]];
}
// 3-mode display values (DYKiller DKDisplayMode): 0 show / 1 hide / 2 remove.
static NSInteger DHDisplayModeForKey(NSString *key) {
    return [DHPrefObject(key) integerValue];
}
static NSInteger DHMessageDailyMode(void) { return DHDisplayModeForKey(@"DouyinHelperMessageDailyMode"); }
static NSInteger DHMessageFriendAvatarMode(void) { return DHDisplayModeForKey(@"DouyinHelperMessageFriendAvatarMode"); }
static NSInteger DHMessageInteractionMode(void) { return DHDisplayModeForKey(@"DouyinHelperMessageInteractionMode"); }
static NSInteger DHProfileModeForKey(NSString *key) {

    return DHDisplayModeForKey(key);
}
static BOOL DHBottomBarHidden(NSString *tabID) {

    return DHPrefBool([@"DouyinHelperHideBottomBar." stringByAppendingString:tabID]);
}

static NSString *DHSortMode(void) {
    NSString *m = [DHDefaults() stringForKey:@"DouyinHelperCommentSortMode"];
    if (!m.length) return kDHSortModeDefault;
    // v1.18: back to the original 5 modes (likes/image/emoji/voice/
    // default). v1.16-v1.17 DY778 modes (replies/time/imagelive) map
    // to default; the stored value is left alone until the user
    // picks again.
    // v1.7-5: "time" is a real mode again (v1.68 menu item); it was still
    // mapped to default here, so picking it did nothing.
    if ([m isEqualToString:@"replies"] || [m isEqualToString:@"imagelive"]) return kDHSortModeDefault;
    return m;
}

static void DHSetSortMode(NSString *mode) {
    [DHDefaults() setObject:mode forKey:@"DouyinHelperCommentSortMode"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
}

static NSString *DHGestureKey(NSInteger zone, BOOL isLongPress) {
    return [NSString stringWithFormat:@"DouyinHelperGesture_%ld_%@", (long)zone, isLongPress ? @"long" : @"double"];
}

static NSString *DHGestureAction(NSInteger zone, BOOL isLongPress) {
    NSString *a = [DHDefaults() stringForKey:DHGestureKey(zone, isLongPress)];
    return a.length ? a : @"default";
}

static void DHSetGestureAction(NSInteger zone, BOOL isLongPress, NSString *action) {
    [DHDefaults() setObject:action forKey:DHGestureKey(zone, isLongPress)];
    [DHDefaults() synchronize]; DHPrefCacheReset();
}

static NSArray<NSString *> *DHAllActions(void) {
    return @[@"default", @"comment", @"share", @"favorite", @"like", @"follow",
             @"next", @"prev", @"speed", @"mute", @"copylink", @"author", @"download", @"saveimage",
             // v1.16 (item 6): every new v1.16 feature is gesture-triggerable.
             @"duration", @"publishinfo", @"sortcycle",
             @"sorttoggle", @"expandtoggle", @"topchannel", @"bottombar"];
}

static NSString *DHActionDisplayName(NSString *action) {
    static NSDictionary *names = nil;
    if (!names) {
        names = @{
            @"default": @"默认", @"comment": @"打开评论", @"share": @"打开分享",
            @"favorite": @"收藏", @"like": @"点赞", @"follow": @"关注",
            @"next": @"下一条", @"prev": @"上一条", @"speed": @"倍速切换",
            @"mute": @"静音", @"copylink": @"复制链接", @"author": @"打开作者主页",
            @"download": @"强行下载视频", @"saveimage": @"保存当前图片",
            // v1.16 (item 6): new gesture actions for the copied features.
            @"duration": @"显示视频时长（开关）",
            @"publishinfo": @"发布时间与地区（开关）", @"sortcycle": @"切换评论排序",
            @"sorttoggle": @"评论排序（开关）", @"expandtoggle": @"正文展开（开关）",
            @"topchannel": @"顶部频道（开关）",
            @"bottombar": @"底栏项目（开关）"
        };
    }
    NSString *n = names[action];
    return n ? n : @"默认";
}

static NSString *DHSortModeDisplayName(NSString *mode) {
    if ([mode isEqualToString:kDHSortModeLikes]) return @"热度分类";
    if ([mode isEqualToString:kDHSortModeTime]) return @"时间分类";
    if ([mode isEqualToString:kDHSortModeImage]) return @"图片分类";
    if ([mode isEqualToString:kDHSortModeEmoji]) return @"表情分类";
    if ([mode isEqualToString:kDHSortModeVoice]) return @"语音分类";
    return @"默认分类";
}
static NSString *DHSortModeIcon(NSString *mode) {
    if ([mode isEqualToString:kDHSortModeLikes]) return @"flame";
    if ([mode isEqualToString:kDHSortModeTime]) return @"clock";
    if ([mode isEqualToString:kDHSortModeImage]) return @"photo";
    if ([mode isEqualToString:kDHSortModeEmoji]) return @"face.smiling";
    if ([mode isEqualToString:kDHSortModeVoice]) return @"waveform";
    return @"list.bullet";
}
// v1.68: 6 modes in panel order (时间分类 added).
static NSArray<NSString *> *DHAllSortModes(void) {
    return @[kDHSortModeLikes, kDHSortModeTime, kDHSortModeImage, kDHSortModeEmoji, kDHSortModeVoice, kDHSortModeDefault];
}

// ---------- runtime helpers ----------
static id DHValueForKeySafe(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

static id DHIvarValue(id obj, const char *ivarName) {
    if (!obj || !ivarName) return nil;
    Class cls = object_getClass(obj);
    while (cls) {
        Ivar ivar = class_getInstanceVariable(cls, ivarName);
        if (ivar) return object_getIvar(obj, ivar);
        cls = class_getSuperclass(cls);
    }
    return nil;
}

// v1.1 P0: log, for each of the 12 hook targets, whether the class is
// registered in the runtime at all. A nil here means Logos %hook for
// that class silently installed nothing (e.g. its framework had not
// been loaded yet when the tweak was initialised).
static NSArray<NSString *> *DHHookTargetNames(void) {
    static NSArray<NSString *> *names = nil;
    if (!names) {
        names = @[
            @"_TtC28AWECommentPanelListSwiftImpl21CommentViewController",
            @"_TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController",
            @"AWECommentContainerViewController",
            @"AWEBaseListViewModel",
            @"_TtC19AWECommentSwiftImpl27AWECommentBaseListViewModel",
            @"AWEIMShareContactListViewController",
            @"AWEAwemePlayInteractionInteractor",
            @"AWEDPlayerInteractionView",
            @"AWEAwemeBaseViewController",
            @"AWEPlayInteractionSpeedController",
            @"AWEPlayInteractionViewController",
            @"AWEPlayInteractionLongPressPanelController",
            @"AWESettingsTableViewController",
            @"AWESettingBaseViewController",
            // v1.5 share triggers + save entries.
            @"AWEIMShareServiceUtils",
            @"AWEIMShareModuleService",
            @"AWEIMHalfScreenContainerViewController",
            @"AWESharePanelContainerViewController",
            @"AWESharePanelViewController",
            @"_TtC33AWECommentLongPressPanelSwiftImpl37CommentLongPressPanelSaveImageElement",
            @"AWEIMEmoticonPreviewV2",
            // v1.6 save/gesture entry points.
            @"AWECommentMediaFeedViewController",
            @"CommentMediaFeedCellViewController",
            @"CommentCellStickerComponent",
            @"AWECommentMediaFeedNewLongPressComponent",
            @"AWEIMCustomMenuComponent",
            // v1.16 (item 3) hook targets.
            @"AWEFeedChannelManager",
            @"AWELongPressPanelTableViewController",
            @"AWEBaseListSectionViewModel",
            @"AWEDProgressCoreContainer",
            @"AWEPlayInteractionTimestampElement",
            @"AWECommentModel",
            // v1.18 (item 12) privacy hook targets.
            @"AWEProfileUserDetailComponent",
            @"AWEProfileRecordHelper",
            @"AWENetworkService",
            @"AWEIMNewMessageDataController",
            @"IESIMMessageDataManager",
            @"BDECPigeonConversationManager",
            // v1.18 (item 13) global-scale hook target.
            @"AWEElementStackView",
            // v1.18 (item 3) fullscreen hook targets.
            @"AWEPlayVideoViewController",
            @"AFDFastSpeedView",
            @"AFDRoundRectangleBoxView",
            @"AWEDProgressFeedContainer",
            @"AWEDProgressStateChangeContainer",
            // v1.19 (item 7) DYKiller fullscreen port targets.
            @"AWEFeedDataSafeTableView",
            @"AWEFeedTableView",
            @"AWEFeedTableViewController",
            @"AWEAwemeDetailTableViewController",
            @"AWEDetailFeedListContainer",
            @"AWELivePostWorkLiveCardLayoutDataLayer",
            @"AFDPureModePageContainerViewController",
            @"RichContentContainerViewController",
            @"AWEKnowledgeGradientView",
            @"AWEGradientView",
            @"AWEDPlayerComponentInteraction",
            @"AWELivePreStream4LayerContainerView",
            @"AWEStoryContainerCollectionView",
            @"AWESpecialCardTemplateLynxViewController",
            @"AWESpecialCardTemplatePureCell",
            @"AWEMusicStreamingSwiftImpl.MusicCardViewController",
            @"AWEFeedPOIDynamicCardCellViewController",
            @"AWESpecialCardTemplateNativeViewController",
            @"AWEECNewBottomMallViewController",
            @"AWEECNewMallViewController",
            @"AWEProfileBaseContainerViewController",
            @"AWECommentInputBackgroundView",
            @"AWEIMFeedVideoQuickReplayInputViewController",
            @"AWEAwemeDetailBottomBarCoordinator",
            @"BDMultiContentContainer.ImageContentView",
            @"BDMultiContentContainer.LivePhotoContentView",
            @"BDMultiContentContainer.VideoContentView",
            // v1.19 (item 1) badge targets.
            @"AWEIMConversationViewController",
            @"AWEIMChatListViewController",
            @"DUXBadge",
            // v1.19 (item 9) profile targets.
            @"AWEProfileHeaderViewModel",
            @"AWEUserProfileTabHelper",
            @"AWEProfileAvatarSectionControllerV2"
        ];
    }
    return names;
}


// ---------- built-in diagnosis report (v1.2 E) ----------
// Everything the user used to need ClassInspector for, collected by
// the plugin itself. Shown only when the floating "诊" button is
// tapped; the Copy button puts the whole report on the clipboard.
static NSString *DHDiagnosisReport(void) {
    NSMutableString *r = [NSMutableString string];
    NSString *dv = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    [r appendFormat:@"DouyinHelper 诊断报告\n抖音版本: %@\n插件版本: v%@\n启动时间: %@\n\n", dv ?: @"?", DH_PLUGIN_VERSION,
        dhStartupTime > 0 ? [[NSDate dateWithTimeIntervalSince1970:dhStartupTime] description] : @"?"];
    [r appendString:@"【目标类（运行时）】\n"];
    for (NSString *name in DHHookTargetNames()) {
        Class cls = objc_getClass([name UTF8String]);
        [r appendFormat:@"%@: %@\n", name, cls ? @"found" : @"MISSING"];
    }
    [r appendString:@"\n【实际打开过的页面（真实运行时类名）】\n"];
    [r appendFormat:@"设置页: %@\n", dhSeenSettingsVC ?: @"（未打开过）"];
    [r appendFormat:@"分享面板: %@\n", dhSeenShareVC ?: @"（未打开过）"];
    [r appendFormat:@"评论面板顶部: %@\n", dhSeenCommentInnerVC ?: @"（未打开过）"];
    [r appendFormat:@"评论列表: %@\n", dhSeenCommentListVC ?: @"（未打开过）"];
    [r appendFormat:@"评论列表 VM: %@\n", dhSeenCommentVM ?: @"（未见过）"];
    [r appendString:@"\n【评论排序】\n"];
    NSUInteger curCount = 0;
    if (dhCurrentVM && [dhCurrentVM respondsToSelector:@selector(sectionViewModelsArray)]) {
        curCount = [[dhCurrentVM sectionViewModelsArray] count];
    }
    [r appendFormat:@"开关: %@\n当前档位: %@（%@）\n应用次数: %ld\n写回次数: %ld\n原始列表数: %lu\n当前列表数: %lu\n",
        DHCommentSortEnabled() ? @"开" : @"关",
        DHSortModeDisplayName(DHSortMode()), DHSortMode(),
        (long)dhSortApplyCount, (long)dhSortWriteCount,
        (unsigned long)(dhOriginalSections ? dhOriginalSections.count : 0),
        (unsigned long)curCount];
    [r appendFormat:@"读到模型数: %ld\ndiggCount 全 0: %@\n探查: %@\n",
        (long)dhCommentModelsRead, dhCommentDiggAllZero ? @"是" : @"否",
        dhCommentProbe ?: @"（未探查）"];
    [r appendFormat:@"写回: %@\n", dhSortWriteProbe ?: @"（未写回过）"];
    [r appendFormat:@"正文展开: %@（已展开 %ld 条，手动收起 %ld 条）\n",
        DHCommentExpandEnabled() ? @"开" : @"关",
        (long)dhExpandedCommentIDs.count, (long)dhManualCollapsedCommentIDs.count];
    [r appendString:@"\n【分享】\n"];
    [r appendFormat:@"开关（隐藏建群）: %@\n扫描尝试: %ld 次\n找到目标对: %@\n找到的按钮数: %ld\n隐藏/扩宽应用次数: %ld\n最近触发: %@\n工厂建出VC: %@\n工厂调用: %ld 次\nsetBottomButtons: %ld 次\ntransferToShareList: %ld 次\np_openSharePanel: %ld 次\n半屏容器init: %ld 次\n容器内容VC: %@\n父链: %@\n联系人VC布局: %ld 次\n联系人VC出现: %ld 次\n容器出现: %ld 次\n容器布局: %ld 次\n面板出现: %ld 次\n面板布局: %ld 次\n外层布局: %ld 次\nkeyWindow tick: 已跑 %ld 次 / 连续miss %ld 次 / 已武装: %@ / 武装来源: %@ / 停用原因: %@\n应用前后对照: %@\n手势打开分享: %@\n",
        DHShareHideEnabled() ? @"开" : @"关",
        (long)dhShareScanAttempts,
        dhSharePairFound ? @"是" : @"否",
        (long)dhShareCandidatesFound,
        (long)dhShareApplyCount,
        dhShareLastTrigger ?: @"（无）",
        dhShareFactoryVCName ?: @"（未见工厂调用）",
        (long)dhShareFactoryCount,
        (long)dhShareSetBottomButtonsCount,
        (long)dhShareTransferCount,
        (long)dhSharePOpenCount,
        (long)dhShareContainerInitCount,
        dhShareContentVCName ?: @"（未知）",
        dhShareParentChain ?: @"（未知）",
        (long)dhShareContactLayoutCount,
        (long)dhShareContactAppearCount,
        (long)dhShareContainerAppearCount,
        (long)dhShareContainerLayoutCount,
        (long)dhSharePanelAppearCount,
        (long)dhSharePanelLayoutCount,
        (long)dhShareOuterLayoutCount,
        (long)dhShareTickCount, (long)dhShareTickMisses,
        dhShareTickArmed ? @"是" : @"否",
        dhShareTickArmedBy ?: @"（无）",
        dhShareTickDisarmReason ?: @"（未停用）",
        dhShareApplyProbe ?: @"（未应用过）",
        dhShareOpenProbe ?: @"（未用手势打开过分享）"];
    [r appendFormat:@"评论分享输入区: 安装=%@ 输入区类=%@ 按钮类=%@\n布局触发 %ld 次 / 入窗 %ld 次 / 入父视图 %ld 次 / 找到按钮对 %ld 次 / 隐藏 %ld 次 / 扩宽 %ld 次\n选人回调 %ld 次（其中找到输入区 %ld 次，延迟重试 %ld 次）/ 视频面板跳过 %ld 次\n搜索: %@\n最近宿主: %@\n最近一次按钮对: %@\n武装/停用记录: %@\n",
        dhShareAddTextInstallProbe ?: @"（未记录）",
        dhShareAddTextOverlayClassName ?: @"未找到",
        dhShareAddTextButtonClassName ?: @"未找到",
        (long)dhShareAddTextLayoutCount, (long)dhShareAddTextWindowCount, (long)dhShareAddTextSuperviewCount, (long)dhShareAddTextFoundCount,
        (long)dhShareAddTextHideCount, (long)dhShareAddTextWidenCount,
        (long)dhShareAddTextSectionCount, (long)dhShareAddTextSectionOverlayCount, (long)dhShareAddTextRetryCount,
        (long)dhShareAddTextVideoSkippedCount,
        dhShareAddTextSearchProbe ?: @"（未搜索过）",
        dhShareAddTextLastHost ?: @"（未见过）",
        dhShareAddTextLastPair ?: @"（未找到过按钮对）",
        dhShareArmEvents.count ? [dhShareArmEvents componentsJoinedByString:@"；"] : @"（无）"];
    [r appendString:@"\n【下载 / 保存】\n"];
    [r appendFormat:@"下载探查: %@\n首页保存: %@\n图文保存: %@\n评论保存探查: %@\n菜单显隐探查: %@\n预览页保存: %@\n实况探查: %@\n聊天表情探查: %@\n打开评论探查: %@\n评论顶部黑块: %@（已隐藏黑盖 %ld 次，恢复 %ld 次，藏完又出现 %ld 次，本次候选 %ld 个，藏的是 %@，首次隐藏 %@，闪现 %ld 次）\n表情格式探查: %@\n图片保存探查: %@\naweme来源: %@\ncurrentImageIndex: %ld\n",
        dhDownloadProbe ?: @"（未下载过）",
        dhHomeSaveProbe ?: @"（未保存过）",
        dhAlbumSaveProbe ?: @"（未保存过）",
        dhCommentSaveProbe ?: @"（未保存过）",
        dhCommentShowProbe ?: @"（未探查）",
        dhPreviewSaveProbe ?: @"（未打开过预览页）",
        dhLivePhotoProbe ?: @"（无实况）",
        dhChatSaveProbe ?: @"（未保存过）",
        dhCommentOpenProbe ?: @"（未用手势打开过评论）",
        dhCommentBlackBlockProbe ?: @"（未探查）",
        (long)dhBlackBlockHiddenCount, (long)dhBlackBlockRestoredCount,
        (long)dhBlackBlockReappearedCount, (long)dhBlackBlockLastOpenCandidates,
        dhBlackBlockHiddenCoverDesc ?: @"（未藏过）",
        dhBlackBlockFirstHideDesc ?: @"（未隐藏）", (long)dhBlackBlockFlashCount,
        dhStickerProbe ?: @"（未保存过表情包）",
        dhImageSaveProbe ?: @"（未保存过图片）",
        dhAwemeSourceProbe ?: @"（未取过）",
        (long)dhCurrentImageIndexSeen];
    [r appendFormat:@"GIF保存: preferGIF请求 %ld 次，原样入库 %ld 次，不带GIF重下 %ld 次，重建GIF %ld 次，帧数误判(ImageIO报1帧但YY/HEIF报多帧) %ld 次，表情包静态候选已丢 %ld 个\n",
        (long)dhGIFPreferGIFRequests, (long)dhGIFDirectCount, (long)dhGIFRetryCount, (long)dhGIFRebuiltCount, (long)dhGIFMisjudgedFrames, (long)dhGIFStickerStaticDropped];
    [r appendFormat:@"排序按钮外观: %@\n",
        dhSortButtonAppearanceProbe ?: @"（未应用过）"];
    [r appendFormat:@"下载解析: %@\n下载分支: %@\n气泡按钮: %@\n",
        dhDownloadResolveProbe ?: @"（未解析过）",
        dhDownloadBranchProbe ?: @"（未下载过）",
        dhStickerBubbleProbe ?: @"（未探查）"];
    if (dhDownloadProbeLines.count) {
        [r appendString:@"最近下载记录:\n"];
        for (NSString *line in dhDownloadProbeLines) [r appendFormat:@"%@\n", line];
    }
    [r appendFormat:@"排序面板: %@\n", dhSortPanelProbe ?: @"（未打开过）"];
    [r appendString:@"\n【相关搜索/合集背景透明】\n"];
    [r appendFormat:@"开关: 相关搜索=%@ 合集=%@\n即时清除: 搜索锚点条 %ld 次，元素行 相关搜索 %ld 次 / 合集 %ld 次\n兜底扫描: %ld 次，找到条 %ld 次\n累计清除 %ld 处，当前仍清着 %ld 处，已恢复 %ld 处\n",
        DHRelatedBarTransparentEnabled() ? @"开" : @"关",
        DHCollectionBarTransparentEnabled() ? @"开" : @"关",
        (long)dhBarAnchorHookRuns, (long)dhBarRowRelatedRuns, (long)dhBarRowCollectionRuns,
        (long)dhBarSweepCount, (long)dhBarSweepFound,
        (long)dhBarClearedTotal, (long)DHRelatedBarLiveClearedCount(), (long)dhRelatedBarRestoredCount];
    [r appendString:@"\n【v1.15 新功能】\n"];
    [r appendFormat:@"相关搜索间隙: %@\n", dhBarGapProbe ?: @"（未调整过）"];
    [r appendFormat:@"  相关搜索最近: %@\n  合集最近: %@\n", dhBarGapProbeRelated ?: @"（未对上过）", dhBarGapProbeCollection ?: @"（未对上过）"];
    [r appendFormat:@"实况照片去水印: %@（%@）；最近一次：%@，命中 %ld 次\n", DHShareLivePhotoNoWatermarkEnabled() ? @"开" : @"关", dhShareLiveWMProbe ?: @"分享面板还没打开过", dhShareLiveWMProbe2 ?: @"还没点过", (long)dhShareLiveHits];
    {
        NSMutableArray *hm = [NSMutableArray array];
        for (NSString *k in dhShareLiveHitMap) [hm addObject:[NSString stringWithFormat:@"%@=%@", k, dhShareLiveHitMap[k]]];
        [r appendFormat:@"实况拦截明细: %@\n", hm.count ? [hm componentsJoinedByString:@"，"] : @"（无）"];
        [r appendFormat:@"实况配置类方法: %@\n", dhShareLiveMethodDump ?: @"（未扫描）"];
        [r appendFormat:@"实况期间请求: %@\n", dhShareLiveURLLog.count ? [dhShareLiveURLLog componentsJoinedByString:@"；"] : @"（无 NSURLSession 请求）"];
    }
    [r appendFormat:@"排序按钮点击: %@\n", dhSortTapProbe ?: @"（未点过）"];
    [r appendFormat:@"分享精简目录: %lu 项（generate调用 %ld 次，setDataSource过滤调用 %ld 次、本次过滤掉 %ld 项、累计过滤 %ld 项，视图层见过标题 %ld 个、隐藏 %ld 行）\n探查: %@\n分享面板打开: %@\n", (unsigned long)DHShareMenuCatalog().count, (long)dhShareMenuGenerateCalls, (long)dhShareMenuSetDataSourceCalls, (long)dhShareMenuSetDataSourceLastFiltered, (long)dhShareMenuFilteredOut, (long)dhShareMenuViewSeen, (long)dhShareMenuViewHidden, dhShareMenuProbe ?: @"（未扫描过）", dhSharePanelOpenProbe ?: @"（未打开过）"];
    [r appendFormat:@"底栏隐藏: 朋友=%@ 商城=%@ 消息=%@ 我=%@ 拍摄=%@\n",
        DHBottomBarHidden(@"homepage_familiar") ? @"是" : @"否",
        DHBottomBarHidden(@"homepage_mall") ? @"是" : @"否",
        DHBottomBarHidden(@"homepage_notification") ? @"是" : @"否",
        DHBottomBarHidden(@"homepage_profile") ? @"是" : @"否",
        DHBottomBarHidden(@"homepage_publish") ? @"是" : @"否"];
    [r appendFormat:@"隐藏类开关（v1.22统一：开=隐藏，关=显示，默认关）: 分享精简已隐藏=%ld 顶部频道=%ld 作品长按=%ld 评论长按=%ld 建群隐藏=%@（默认开，保持已确认行为）\n",
        (long)DHShareMenuHiddenCount(), (long)DHChannelHiddenCount(),
        (long)DHWorkMenuHiddenCount(), (long)DHCommentMenuHiddenCount(),
        DHShareHideEnabled() ? @"开" : @"关"];
    [r appendFormat:@"排序会话视频: %@\n会话来源: %@\n写回跳过无变化: %ld 次\n", dhSortSessionAwemeId ?: @"（未建立）",
        dhSortSessionProbe ?: @"（未取到过 aweme id）", (long)dhSortWriteSkippedNoOp];
    [r appendFormat:@"\n【视频全屏】\n%@\n", DHFullscreenStats()];
    [r appendString:@"\n【闪退前最后操作】\n"];
    [r appendFormat:@"最后操作: %@\n", dhLastActionProbe ?: (DHPrefObject(@"DouyinHelperLastActionBeforeCrash") ?: @"（本次启动未记录）")];
    [r appendString:@"\n【v1.16 新功能】\n"];
    [r appendFormat:@"顶部频道: 目录=%lu项 已隐藏=%ld（%@）\n显示视频时长: %@（样式=%@，hook 调用 %ld 次，已见进度容器 %ld 次，已应用 %ld 次，同行回退下方 %ld 次，文案上移 %ld 次）\n发布时间与地区: %@（格式=%@，字号=%.0f pt 行高=%.0f pt）\n作品长按菜单: 目录=%lu 项（setDataArray 调用 %ld 次，dataArray 取值 %ld 次，见过 %ld 组 %ld 项）%@\n评论长按菜单: 目录=%lu 项（分区调用 %ld 次，模型调用 %ld 次，见过模型 %ld 项）%@\n",
        (unsigned long)DHChannelCatalog().count, (long)DHChannelHiddenCount(),
        dhTopChannelProbe ?: @"未打开过首页频道",
        DHShowDurationEnabled() ? @"开" : @"关", DHDurationStyleName(DHDurationStyle()), (long)dhDurationHookCalls,
        (long)dhDurationContainerSeen, (long)dhDurationAppliedCount, (long)dhDurationInlineFallbackCount, (long)dhDurationLiftCount,
        dhPublishInfoProbe ?: @"（未应用过）", DHPublishFormatName(DHPublishFormat()), (double)DHPublishFontSize(), (double)dhPublishRowHeight,
        (unsigned long)DHWorkMenuCatalog().count,
        (long)dhWorkMenuSetDataCalls, (long)dhWorkMenuDataArrayCalls,
        (long)dhWorkMenuGroupsSeen, (long)dhWorkMenuItemsSeen,
        dhWorkMenuProbe ? [@"\n  " stringByAppendingString:dhWorkMenuProbe] : @"",
        (unsigned long)DHCommentMenuCatalog().count,
        (long)dhCommentMenuSectionCalls, (long)dhCommentMenuModelCalls,
        (long)dhCommentMenuModelsSeen,
        dhCommentMenuProbe ? [@"\n  " stringByAppendingString:dhCommentMenuProbe] : @""];
    [r appendFormat:@"全局缩放: %@（已应用 %ld 次）\n探查: %@\n", DHGlobalScaleDisplayText(), (long)dhGlobalScaleAppliedCount, dhGlobalScaleProbe ?: @"（未应用过）"];
 [r appendString:@"\n\n"];
[r appendFormat:@"进度条常显: %@（hook 调用 %ld 次，生效 %ld 次）\n进度条只显示已播: %@（布局 %ld 次，已淡出右侧 %ld 次）\n屏蔽灵动岛: %@（已拦截写入 %ld 次，已清空 %ld 次）\n长按复制用户名: %@（已安装 %ld 个，复制 %ld 次）\n长按复制文案: %@（已安装 %ld 个，复制 %ld 次）\n复制评论去用户名: %@（点复制 %ld 次，已去名 %ld 次）\n显示视频时长: %@（已应用 %ld 次）\n显示发布时间: %@ 显示地区: %@（已应用 %ld 次，字号 %.0f pt）\n",
DHProgressAlwaysVisibleEnabled()? @"开": @"关", (long)dhProgressAlwaysCalls, (long)dhProgressAlwaysEffective,
DHProgressPlayedOnlyEnabled()? @"开": @"关", (long)dhProgressPlayedCalls, (long)dhProgressPlayedFaded,
DHBlockNowPlayingEnabled()? @"开": @"关", (long)dhNowPlayingBlockedCount, (long)dhNowPlayingClearedCount,
DHLongPressCopyNicknameEnabled()? @"开": @"关", (long)dhInfoCopyInstalledNickname, (long)dhInfoCopyNicknameCount,
DHLongPressCopyDescriptionEnabled()? @"开": @"关", (long)dhInfoCopyInstalledDescription, (long)dhInfoCopyDescriptionCount,
DHCommentCopyWithoutNameEnabled()? @"开": @"关", (long)dhCommentCopyTappedCount, (long)dhCommentCopyStrippedCount,
DHShowDurationEnabled()? @"开": @"关", (long)dhDurationAppliedCount,
DHShowPublishTimeEnabled()? @"开": @"关", DHShowPublishRegionEnabled()? @"开": @"关", (long)dhPublishInfoAppliedCount, (double)DHPublishFontSize()];
    if (dhInfoCopyExpandProbe) [r appendFormat:@"文案展开探查: %@\n", dhInfoCopyExpandProbe];
    [r appendString:@"\n【隐私】\n"];
    [r appendFormat:@"屏蔽主页访客: %@（已拦截上传 %ld 次）\n探查: %@\n屏蔽聊天已读: %@（已拦截已读上报 %ld 次）\n探查: %@\n",
        DHBlockProfileVisitEnabled() ? @"开" : @"关", (long)dhPrivacyVisitBlockedCount,
        dhPrivacyVisitBlockedProbe ?: @"（未拦截过访客上传）",
        DHBlockChatReadReceiptEnabled() ? @"开" : @"关", (long)dhPrivacyReadBlockedCount,
        dhPrivacyReadBlockedProbe ?: @"（未拦截过已读上报）"];
    [r appendFormat:@"回消息列表 tab角标: %@\n", dhBadgeTabProbe ?: @"（未回过消息列表）"];
    [r appendFormat:@"已读回执探查: %@\n  %@\n", dhReadProbeInstall ?: @"（未安装）", DHReadReceiptProbeReport()];
    [r appendFormat:@"保存去重: 2秒内重复已拦截 %ld 次\n探查: %@\n", (long)dhSaveDedupedCount, dhSaveDedupProbe ?: @"（未拦截过重复保存）"];
    [r appendString:@"\n【个人主页精简】\n"];
    [r appendFormat:@"%@\n", DHProfileCleanStatusReport()];
    if (dhMediaSaveEntries.count) {
        [r appendString:@"\n【媒体保存】\n"];
        for (NSString *line in dhMediaSaveEntries) [r appendFormat:@"%@\n", line];
    }
    [r appendString:@"\n【性能】\n"];
    [r appendFormat:@"最近一次排序耗时: %@\n最近一次页面切换hook耗时: %.2f ms（最大 %.2f ms）\n",
        dhSortLastMs < 0 ? @"（未跑过）" : [NSString stringWithFormat:@"%.2f ms", dhSortLastMs],
        dhPageHookLastMs < 0 ? -1 : dhPageHookLastMs, dhPageHookMaxMs];
    [r appendString:@"\n【分享按钮清单】\n"];
    [r appendFormat:@"%@\n", dhShareProbe ?: @"（未打开过分享面板）"];
    [r appendString:@"\n【设置页】\n"];
    [r appendFormat:@"根页: %@\nsection 数: %ld\n第 0 组行数: %ld\n第 0 组首行 title: %@\n",
        dhSeenSettingsVC ?: @"（未打开过）",
        (long)dhSettingsSectionCount, (long)dhSettingsSection0Rows,
        dhSettingsSection0FirstTitle ?: @"（未知）"];
    [r appendFormat:@"诊断悬浮按钮: %@（默认关）\n", DHShowDiagButtonEnabled() ? @"开" : @"关"];
    [r appendString:@"\n【设置变更与刷新】\n"];
    [r appendFormat:@"最后改的设置: %@\n", dhLastChangedSetting ?: @"（本次启动未改过）"];
    if (dhRefreshRunLog.count) {
        [r appendString:@"最近运行的刷新（最近 10 条）:\n"];
        for (NSString *e in dhRefreshRunLog) [r appendFormat:@"%@\n", e];
    } else {
        [r appendString:@"最近运行的刷新: （未运行过）\n"];
    }
    [r appendFormat:@"主页分页强制刷新: %@（默认关）\n", DHProfileTabsForceRefreshEnabled() ? @"开" : @"关"];
    [r appendString:@"\n【四区手势（当前配置）】\n"];
    for (NSInteger zone = 1; zone <= 4; zone++) {
        [r appendFormat:@"%ld区 双击: %@ / 长按: %@\n", (long)zone,
            DHActionDisplayName(DHGestureAction(zone, NO)),
            DHActionDisplayName(DHGestureAction(zone, YES))];
    }
    [r appendFormat:@"双击拦截: %ld 次\n长按拦截: %ld 次\n长按被去重吞: %ld 次\n双击无落点: %ld 次\n最近一次生效: %@\n最近一次被拦: %@\n",
        (long)dhGestureDoubleCount, (long)dhGestureLongCount,
        (long)dhGestureLongDedupedCount, (long)dhDoubleNoPointCount,
        dhGestureLast ?: @"（无）", dhGestureLastBlocked ?: @"（无）"];
    [r appendFormat:@"入口触发：双击合成 %ld 次 / 单击 %ld 次 / 倍速长按 %ld 次 / 长按菜单 %ld 次\n探查：%@\n",
        (long)dhDoubleHookCount, (long)dhTapClickHookCount,
        (long)dhSpeedHookCount, (long)dhPanelHookCount,
        dhGestureProbe ?: @"（未探查）"];
    [r appendFormat:@"长按倍速边缘条: 宽度=%.0fpt 边缘触发 %ld 次 边缘外 %ld 次\n探查: %@\n", DHSpeedEdgeWidth(), (long)dhSpeedEdgeTriggeredCount, (long)dhSpeedEdgeIgnoredCount, dhSpeedRectProbe ?: @"（未长按过）"];
    [r appendFormat:@"新版倍速(AWEDSpeedCoreContainer): %@ 开始 %ld 次 / 放行 %ld 次 / 拦下 %ld 次\n最近: %@\n", dhDSpeedInstallProbe ?: @"（未安装）", (long)dhDSpeedBeganCount, (long)dhDSpeedAllowedCount, (long)dhDSpeedBlockedCount, dhDSpeedProbe ?: @"（未长按过）"];
    if (dhGestureEvents.count) {
        [r appendString:@"最近手势事件（最近 10 条）:\n"];
        for (NSString *e in dhGestureEvents) [r appendFormat:@"%@\n", e];
    }
    [r appendString:@"\n【最近页面（最近 30 个）】\n"];
    if (dhRecentPages.count) {
        for (NSString *p in dhRecentPages) [r appendFormat:@"%@\n", p];
    } else {
        [r appendString:@"（无记录）\n"];
    }
    return [r copy];
}

// Find views of a class under a root view without relying on KVC:
// Swift stored properties do not always answer valueForKey:.
static void DHFindViewsOfClass(UIView *root, Class cls, NSMutableArray *out) {
    if (!root || !cls) return;
    if ([root isKindOfClass:cls]) [out addObject:root];
    for (UIView *sub in root.subviews) DHFindViewsOfClass(sub, cls, out);
}

static UIWindow *DHKeyWindow(void) {
    UIWindow *found = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) return w;
            if (!found) found = w;
        }
    }
    return found;
}

// v1.13: Douyin forces some of its own view hierarchies (comment
// panel, settings pages) to light appearance, so a systemMaterial
// blur / labelColor inside them renders light even when the system
// is in dark mode. The key window's trait is the ground truth: pick
// the material style and the icon tint from it, and force the
// affected views to match it.
static BOOL DHWindowIsDark(void) {
    UIWindow *win = DHKeyWindow();
    if (!win) return NO;
    return win.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}
static UIBlurEffect *DHEffectForWindowMode(void) {
    if (@available(iOS 13.0, *)) {
        return [UIBlurEffect effectWithStyle:DHWindowIsDark() ? UIBlurEffectStyleSystemMaterialDark : UIBlurEffectStyleSystemMaterialLight];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
}
// v1.19 (item 4): the sort MENU is always the v1.8 light liquid
// glass (the v1.8 UIAlertController actionSheet rendered light on
// this device), whatever the system theme is. The sort BUTTON is
// untouched — it still follows its own trait (v1.18 item 9).
// v1.22 (item 3): DHEffectForSortPanel deleted with the custom panel.
// v1.64: Douyin's own theme (DYYY DYYYUtils isDarkMode). Douyin's dark
// mode is not always the UIKit trait, so "跟随系统" follows Douyin.
static BOOL DHDouyinIsDark(void) {
    Class cls = NSClassFromString(@"AWEUIThemeManager");
    SEL sel = NSSelectorFromString(@"isLightTheme");
    if (cls && [cls respondsToSelector:sel]) return !((BOOL (*)(id, SEL))objc_msgSend)(cls, sel);
    if (cls) {
        id mgr = nil;
        SEL shared = NSSelectorFromString(@"sharedManager");
        SEL inst = NSSelectorFromString(@"sharedInstance");
        if ([cls respondsToSelector:shared]) mgr = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        else if ([cls respondsToSelector:inst]) mgr = ((id (*)(id, SEL))objc_msgSend)(cls, inst);
        if (mgr && [mgr respondsToSelector:sel]) return !((BOOL (*)(id, SEL))objc_msgSend)(mgr, sel);
    }
    return DHWindowIsDark();
}
static BOOL DHSettingsWantsDark(void) {
    NSString *theme = DHAppearanceTheme();
    if ([theme isEqualToString:@"light"]) return NO;
    if ([theme isEqualToString:@"dark"]) return YES;
    return DHDouyinIsDark();
}
// Page and card colours copied from Douyin's own settings page when it
// is seen (index 0 light, 1 dark); fallbacks match Douyin's palette.
static UIColor *dhNativeSettingsBG[2] = {nil, nil};
static UIColor *dhNativeSettingsCard[2] = {nil, nil};
static UIColor *DHSettingsPageBGColor(void) {
    static UIColor *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
            BOOL dark = t.userInterfaceStyle == UIUserInterfaceStyleDark;
            UIColor *n = dhNativeSettingsBG[dark ? 1 : 0];
            if (n) return n;
            return dark ? [UIColor colorWithRed:22/255.0 green:24/255.0 blue:35/255.0 alpha:1] : [UIColor colorWithWhite:239/255.0 alpha:1];
        }];
    });
    return c;
}
static UIColor *DHSettingsCardColor(void) {
    static UIColor *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
            BOOL dark = t.userInterfaceStyle == UIUserInterfaceStyleDark;
            UIColor *n = dhNativeSettingsCard[dark ? 1 : 0];
            if (n) return n;
            return dark ? [UIColor colorWithRed:37/255.0 green:39/255.0 blue:51/255.0 alpha:1] : [UIColor whiteColor];
        }];
    });
    return c;
}
static NSString *const kDHSettingsThemeNote = @"DouyinHelperSettingsThemeChanged";
static void DHPostSettingsThemeChanged(void) {
    static BOOL pending = NO;
    if (pending) return;
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        pending = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:kDHSettingsThemeNote object:nil];
    });
}

// v1.65: the two-finger sheet uses DYYY's dark frosted-glass list
// (DYYYSettingViewController): dark blur + 30% black, clear table,
// white text, cells white 10%. Every page pushed inside that sheet
// gets the same look; pages opened from 抖音 设置 keep the Douyin look.
static const char kDHGlassNavKey = 0;
// v1.67: the two-finger panel is a centred floating card (XUU style),
// not a bottom sheet. Its nav controller carries this flag.
static const char kDHFloatingNavKey = 0;
static BOOL DHSettingsIsFloating(UIViewController *vc) {
    UINavigationController *nav = [vc isKindOfClass:[UINavigationController class]] ? (UINavigationController *)vc : vc.navigationController;
    return nav && [objc_getAssociatedObject(nav, &kDHFloatingNavKey) boolValue];
}
static BOOL DHSettingsIsGlass(UIViewController *vc) {
    UINavigationController *nav = [vc isKindOfClass:[UINavigationController class]] ? (UINavigationController *)vc : vc.navigationController;
    return nav && [objc_getAssociatedObject(nav, &kDHGlassNavKey) boolValue];
}
// v1.66 (items 6/8): accent colour + panel theme.
// DouyinHelperPanelStyle: 0 毛玻璃 (DYYY dark blur), 1 液态玻璃 (iOS 26+
// UIGlassEffect, looked up at runtime; older iOS gets a thin material).
static UIColor *DHIconTintColor(void);
static NSInteger DHPanelStyle(void) {
    id v = DHPrefObject(@"DouyinHelperPanelStyle");
    return [v respondsToSelector:@selector(integerValue)] && [v integerValue] == 1 ? 1 : 0;
}
static NSString *DHPanelStyleName(NSInteger st) { return st == 1 ? @"液态玻璃" : @"毛玻璃"; }
static UIVisualEffect *DHLiquidGlassEffect(void) {
    Class gc = NSClassFromString(@"UIGlassEffect");
    SEL sel = NSSelectorFromString(@"effectWithStyle:");
    if (gc && [gc respondsToSelector:sel]) {
        @try {
            id eff = ((id (*)(id, SEL, NSInteger))objc_msgSend)(gc, sel, 0);
            if ([eff isKindOfClass:[UIVisualEffect class]]) return eff;
        } @catch (NSException *e) {}
    }
    return nil;
}
// v1.7-11 (item 2): the top tip capsules (toast + save progress) use the
// system liquid glass (UIGlassEffect, iOS 26+) with a soft shadow and a
// springy drop-in. Older iOS keeps the material + hairline border.
static BOOL DHApplyCapsuleGlass(UIView *capsule, UIVisualEffectView *blur) {
    UIVisualEffect *glass = DHLiquidGlassEffect();
    if (!glass || !capsule || !blur) return NO;
    blur.effect = glass;
    CGFloat r = capsule.bounds.size.height / 2;
    blur.layer.cornerRadius = r;
    if (@available(iOS 13.0, *)) blur.layer.cornerCurve = kCACornerCurveContinuous;
    blur.clipsToBounds = YES;
    capsule.layer.borderWidth = 0;
    capsule.clipsToBounds = NO;
    capsule.backgroundColor = [UIColor clearColor];
    capsule.layer.shadowColor = [UIColor blackColor].CGColor;
    capsule.layer.shadowOpacity = 0.18;
    capsule.layer.shadowRadius = 10;
    capsule.layer.shadowOffset = CGSizeMake(0, 4);
    capsule.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:capsule.bounds cornerRadius:r].CGPath;
    return YES;
}
static void DHCapsuleDropIn(UIView *capsule, BOOL glass) {
    if (!glass) { [UIView animateWithDuration:0.25 animations:^{ capsule.alpha = 1; }]; return; }
    capsule.transform = CGAffineTransformConcat(CGAffineTransformMakeScale(0.7, 0.7), CGAffineTransformMakeTranslation(0, -14));
    [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0.4 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        capsule.alpha = 1;
        capsule.transform = CGAffineTransformIdentity;
    } completion:nil];
}
static UIView *DHGlassBackgroundView(void);
static UIView *DHPanelBackgroundView(void) {
    if (DHPanelStyle() != 1) return DHGlassBackgroundView();
    UIVisualEffect *glass = DHLiquidGlassEffect();
    UIVisualEffectView *bv = [[UIVisualEffectView alloc] initWithEffect:glass ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    // light sheen from the top edge + a faint dark tint so white text
    // stays readable over bright video
    UIView *tint = [[UIView alloc] initWithFrame:bv.bounds];
    tint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tint.userInteractionEnabled = NO;
    [bv.contentView addSubview:tint];
    CAGradientLayer *sheen = [CAGradientLayer layer];
    sheen.colors = @[(__bridge id)[UIColor colorWithWhite:1 alpha:0.18].CGColor, (__bridge id)[UIColor colorWithWhite:1 alpha:0].CGColor];
    sheen.startPoint = CGPointMake(0.5, 0);
    sheen.endPoint = CGPointMake(0.5, 0.35);
    sheen.frame = CGRectMake(0, 0, 2000, 2000);
    [tint.layer addSublayer:sheen];
    return bv;
}
// v1.68 (crash fix): with 液态玻璃 the card is a UIVisualEffectView,
// and UIKit throws when subviews are added to the effect view itself.
// Anything placed on a card goes into this host (its contentView).
// v1.68: SF symbols differ in width, so titles next to them started at
// different x. Draw each symbol centred in a fixed square instead.
static UIImage *DHFixedBoxSymbol(NSString *name, CGFloat pt, CGFloat box) {
    UIImage *sym = [[UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightMedium]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (!sym) return nil;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(box, box)];
    UIImage *out = [r imageWithActions:^(__unused UIGraphicsImageRendererContext *c) {
        CGSize sz = sym.size;
        CGFloat k = MIN(1, MIN(box / MAX(sz.width, 1), box / MAX(sz.height, 1)));
        CGSize d = CGSizeMake(sz.width * k, sz.height * k);
        [sym drawInRect:CGRectMake((box - d.width) / 2, (box - d.height) / 2, d.width, d.height)];
    }];
    return [out imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}
static UIView *DHCardHost(UIView *card) {
    return [card isKindOfClass:[UIVisualEffectView class]] ? ((UIVisualEffectView *)card).contentView : card;
}
// One card's background for the main page's category cards.
static UIView *DHPanelCardBackgroundViewR(CGFloat radius);
// v1.7-0: on iOS 26 a glass effect view draws its own capsule shape and
// ignores layer.cornerRadius; its shape comes from cornerConfiguration.
// Looked up at runtime so older SDKs / iOS versions skip it.
static void DHSetFixedCorners(UIView *v, CGFloat radius) {
    if (!v) return;
    v.layer.cornerRadius = radius;
    Class cfgCls = NSClassFromString(@"UICornerConfiguration");
    Class radCls = NSClassFromString(@"UICornerRadius");
    SEL setSel = NSSelectorFromString(@"setCornerConfiguration:");
    SEL fixedSel = NSSelectorFromString(@"fixedRadius:");
    SEL uniSel = NSSelectorFromString(@"configurationWithUniformRadius:");
    if (!cfgCls || !radCls || ![v respondsToSelector:setSel] || ![radCls respondsToSelector:fixedSel] || ![cfgCls respondsToSelector:uniSel]) return;
    @try {
        id r = ((id (*)(id, SEL, CGFloat))objc_msgSend)(radCls, fixedSel, radius);
        id cfg = r ? ((id (*)(id, SEL, id))objc_msgSend)(cfgCls, uniSel, r) : nil;
        if (cfg) ((void (*)(id, SEL, id))objc_msgSend)(v, setSel, cfg);
    } @catch (NSException *e) {}
}
// v1.7-3: iOS 26 glass draws itself as a capsule whatever the layer
// radius says. A plain clip view with a fixed radius holds the glass,
// and the glass is made much taller than the row (its capsule ends sit
// far outside the clip), so only its straight middle shows: a rounded
// rectangle. The radius is re-applied on every layout in case the cell
// resets it.
// v1.7-4: the capsule came from the table cell itself (iOS 26 rounds each
// inset row by its height), not the card. The card cell keeps 14pt.
@interface DHFixedCornerCell : UITableViewCell
@end
@interface DHFixedCornerClipView : UIView
@property (nonatomic, assign) CGFloat dhRadius;
@property (nonatomic, weak) UIView *dhGlass;
@end
@implementation DHFixedCornerClipView
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize sz = self.bounds.size;
    CGFloat extra = sz.width + 40;
    self.dhGlass.frame = CGRectMake(-1, -extra, sz.width + 2, sz.height + extra * 2);
    DHSetFixedCorners(self, MIN(self.dhRadius, sz.height / 2));
}
@end
@implementation DHFixedCornerCell
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat r = MIN(14, self.bounds.size.height / 2);
    DHSetFixedCorners(self, r);
    if (@available(iOS 13.0, *)) self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    self.clipsToBounds = YES;
    for (UIView *v in @[self.contentView, self.backgroundView ?: self.contentView]) DHSetFixedCorners(v, r);
}
@end
// v1.69: radius < 0 = style default; list rows pass 14 so they are not capsules.
static UIView *DHPanelCardBackgroundViewR(CGFloat radius) {
    UIView *card = nil;
    if (DHPanelStyle() == 1 && radius >= 0) {
        UIVisualEffect *glass = DHLiquidGlassEffect();
        UIVisualEffectView *ev = [[UIVisualEffectView alloc] initWithEffect:glass ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        ev.userInteractionEnabled = NO;
        DHFixedCornerClipView *clip = [[DHFixedCornerClipView alloc] init];
        clip.dhRadius = radius;
        clip.dhGlass = ev;
        [clip addSubview:ev];
        clip.layer.borderWidth = 0.5;
        clip.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
        card = clip;
    } else if (DHPanelStyle() == 1) {
        UIVisualEffect *glass = DHLiquidGlassEffect();
        UIVisualEffectView *ev = [[UIVisualEffectView alloc] initWithEffect:glass ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        card = ev;
        card.layer.borderWidth = 0.5;
        card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
        card.layer.cornerRadius = 22;
    } else {
        card = [[UIView alloc] init];
        card.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
        card.layer.cornerRadius = 14;
    }
    if (radius >= 0) DHSetFixedCorners(card, radius);
    if (@available(iOS 13.0, *)) card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    card.tag = 4343;
    return card;
}
static UIColor *DHPanelCellColor(void) {
    return [UIColor colorWithWhite:1 alpha:DHPanelStyle() == 1 ? 0.14 : 0.1];
}
// (v1.67 build fix: DHIconTile lived here but was never called; the build
// machine runs with -Werror, so the unused static function failed the
// build. Deleted the dead function rather than adding a fake call site.)
static UIView *DHGlassBackgroundView(void) {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    UIVisualEffectView *bv = [[UIVisualEffectView alloc] initWithEffect:blur];
    UIView *overlay = [[UIView alloc] initWithFrame:bv.bounds];
    overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.3];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [bv.contentView addSubview:overlay];
    return bv;
}
static void DHGlassStyleNavBar(UINavigationController *nav) {
    if (!nav) return;
    if (@available(iOS 13.0, *)) {
        UINavigationBarAppearance *ap = [[UINavigationBarAppearance alloc] init];
        [ap configureWithTransparentBackground];
        ap.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
        ap.largeTitleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
        UINavigationBarAppearance *scrolled = [[UINavigationBarAppearance alloc] init];
        [scrolled configureWithDefaultBackground];
        scrolled.backgroundEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
        scrolled.backgroundColor = [UIColor colorWithWhite:0 alpha:0.2];
        scrolled.titleTextAttributes = ap.titleTextAttributes;
        scrolled.largeTitleTextAttributes = ap.largeTitleTextAttributes;
        // v1.69: in the floating card the bar never paints a block; a
        // gradient-masked blur behind it (DHGlassNavController) fades the
        // content out instead.
        BOOL fl = DHSettingsIsFloating(nav);
        nav.navigationBar.standardAppearance = fl ? ap : scrolled;
        nav.navigationBar.compactAppearance = fl ? ap : scrolled;
        nav.navigationBar.scrollEdgeAppearance = ap;
    }
    nav.navigationBar.tintColor = [UIColor whiteColor];
    nav.navigationBar.prefersLargeTitles = !DHSettingsIsFloating(nav);   // v1.68: inline titles in the card, no collapse jump
}
// DYYY addTitleGradientAnimation: red→blue title, animating to yellow→green.
static void DHGlassGradientTitle(UIViewController *vc) {
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.colors = @[(__bridge id)[UIColor systemRedColor].CGColor, (__bridge id)[UIColor systemBlueColor].CGColor];
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 0);
    gradient.frame = CGRectMake(0, 0, 160, 30);
    UIView *titleView = [[UIView alloc] initWithFrame:gradient.frame];
    [titleView.layer addSublayer:gradient];
    UILabel *label = [[UILabel alloc] initWithFrame:titleView.bounds];
    label.text = vc.title;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont boldSystemFontOfSize:20];
    gradient.mask = label.layer;
    vc.navigationItem.titleView = titleView;
    CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"colors"];
    anim.toValue = @[(__bridge id)[UIColor systemYellowColor].CGColor, (__bridge id)[UIColor systemGreenColor].CGColor];
    anim.duration = 2.0;
    anim.autoreverses = YES;
    anim.repeatCount = HUGE_VALF;
    [gradient addAnimation:anim forKey:@"dhTitleColors"];
}
// Added at runtime to every plugin settings page (see %ctor): restyles
// cells and section headers only inside the glass sheet.
static void DHGlassWillDisplayCell(id self, SEL _cmd, UITableView *tv, UITableViewCell *cell, NSIndexPath *ip) {
    if (!DHSettingsIsGlass((UIViewController *)self)) return;
    if ([cell.backgroundView viewWithTag:4343] || cell.backgroundView.tag == 4343) {
        cell.backgroundColor = [UIColor clearColor];   // main-page card draws itself
    } else {
        cell.backgroundColor = DHPanelCellColor();
    }
    if ([cell.accessoryView isKindOfClass:[UISwitch class]]) ((UISwitch *)cell.accessoryView).onTintColor = DHIconTintColor();
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    cell.tintColor = [UIColor whiteColor];
    if (!cell.selectedBackgroundView || cell.selectedBackgroundView.tag != 4242) {
        UIView *sel = [[UIView alloc] init];
        sel.tag = 4242;
        sel.backgroundColor = [UIColor colorWithRed:84/255.0 green:84/255.0 blue:84/255.0 alpha:1];
        cell.selectedBackgroundView = sel;
    }
}
static void DHGlassWillDisplayHeader(id self, SEL _cmd, UITableView *tv, UIView *view, NSInteger section) {
    if (!DHSettingsIsGlass((UIViewController *)self)) return;
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *h = (UITableViewHeaderFooterView *)view;
        h.textLabel.textColor = [UIColor whiteColor];
        h.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    }
}
static void DHGlassWillDisplayFooter(id self, SEL _cmd, UITableView *tv, UIView *view, NSInteger section) {
    if (!DHSettingsIsGlass((UIViewController *)self)) return;
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        ((UITableViewHeaderFooterView *)view).textLabel.textColor = [UIColor colorWithWhite:1 alpha:0.5];
    }
}

// v1.66: every page in the glass sheet is fully clear; ONE background
// sits on the navigation controller behind all pages, so a push/pop
// never stacks two blurs or exposes a dark gap (item 7).
static void DHGlassStyleVC(UIViewController *vc) {
    if (!vc) return;
    UITableView *gt = [vc isKindOfClass:[UITableViewController class]] ? ((UITableViewController *)vc).tableView : nil;
    if (!gt) for (UIView *sub in vc.view.subviews) if ([sub isKindOfClass:[UITableView class]]) { gt = (UITableView *)sub; break; }
    if (gt) {
        gt.backgroundColor = [UIColor clearColor];
        gt.backgroundView = nil;
        gt.separatorColor = [UIColor colorWithWhite:1 alpha:0.12];
    }
    vc.view.backgroundColor = [UIColor clearColor];
    UINavigationController *nav = vc.navigationController;
    BOOL isRoot = !nav || nav.viewControllers.firstObject == vc;
    vc.navigationItem.largeTitleDisplayMode = isRoot ? UINavigationItemLargeTitleDisplayModeAlways : UINavigationItemLargeTitleDisplayModeNever;
    if (isRoot) {
        DHGlassGradientTitle(vc);
    } else {
        // item 9: the category name always sits in the middle of the bar
        UILabel *tl = [vc.navigationItem.titleView isKindOfClass:[UILabel class]] ? (UILabel *)vc.navigationItem.titleView : [[UILabel alloc] init];
        tl.text = vc.title ?: @"";
        tl.textColor = [UIColor whiteColor];
        tl.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        tl.textAlignment = NSTextAlignmentCenter;
        [tl sizeToFit];
        vc.navigationItem.titleView = tl;
    }
    if (nav) DHGlassStyleNavBar(nav);
}

static void DHMatchWindowAppearanceForVC(UIViewController *vc) {
    if (!vc) return;
    if (@available(iOS 13.0, *)) {
        if (DHSettingsIsGlass(vc)) {
            vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            vc.navigationController.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            return;
        }
        // v1.64: the wanted style is the plugin theme, or Douyin's own
        // theme for "跟随系统"; re-run on every theme change (live).
        UIUserInterfaceStyle want64 = DHSettingsWantsDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        if (vc.overrideUserInterfaceStyle != want64) vc.overrideUserInterfaceStyle = want64;
        UINavigationController *nav = vc.navigationController;
        if (nav && [NSStringFromClass([nav.viewControllers.firstObject class]) hasPrefix:@"DH"] && nav.overrideUserInterfaceStyle != want64) {
            nav.overrideUserInterfaceStyle = want64;   // our own sheet: bar follows too
        }
    }
}

@interface DHThemeObserverHolder : NSObject
@property (nonatomic, strong) id token;
@end
@implementation DHThemeObserverHolder
- (void)dealloc { if (self.token) [[NSNotificationCenter defaultCenter] removeObserver:self.token]; }
@end
static const char kDHThemeObserverKey = 0;
// v1.64: every plugin settings page: Douyin page colour, the right
// style now, and a live re-apply whenever the theme changes.
static void DHSettingsThemeAttach(UIViewController *vc) {
    if (!vc) return;
    DHMatchWindowAppearanceForVC(vc);
    if (DHSettingsIsGlass(vc)) {
        DHGlassStyleVC(vc);
        return;   // the glass nav restyles its pages itself on theme change
    }
    if ([vc isKindOfClass:[UITableViewController class]]) ((UITableViewController *)vc).tableView.backgroundColor = DHSettingsPageBGColor();
    else vc.view.backgroundColor = DHSettingsPageBGColor();
    if (objc_getAssociatedObject(vc, &kDHThemeObserverKey)) return;
    DHThemeObserverHolder *h = [[DHThemeObserverHolder alloc] init];
    __weak UIViewController *wvc = vc;
    h.token = [[NSNotificationCenter defaultCenter] addObserverForName:kDHSettingsThemeNote object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
        UIViewController *v = wvc;
        if (!v) return;
        DHMatchWindowAppearanceForVC(v);
        if ([v isKindOfClass:[UITableViewController class]]) [((UITableViewController *)v).tableView reloadData];
    }];
    objc_setAssociatedObject(vc, &kDHThemeObserverKey, h, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIViewController *DHTopViewController(void) {
    UIViewController *vc = DHKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) vc = ((UINavigationController *)vc).visibleViewController;
    if ([vc isKindOfClass:[UITabBarController class]]) vc = ((UITabBarController *)vc).selectedViewController;
    return vc;
}

// v1.22 (item 1): after a master/slave linkage change, the settings table
// itself must re-read the keys so the three sub-switches visually follow
// the master (and vice versa) without leaving the page.
static void DHReloadVisibleSettingsTable(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHReloadVisibleSettingsTable(); }); return; }
    UIViewController *top = DHTopViewController();
    Class settingsCls = NSClassFromString(@"DHSettingsViewController");
    if (!settingsCls || ![top isKindOfClass:settingsCls]) return;
    @try { [((UITableViewController *)top).tableView reloadData]; } @catch (NSException *e) {}
}

static UIViewController *DHFindVC(UIViewController *root, NSString *className) {
    if (!root) return nil;
    if ([NSStringFromClass([root class]) isEqualToString:className]) return root;
    for (UIViewController *child in root.childViewControllers) {
        UIViewController *found = DHFindVC(child, className);
        if (found) return found;
    }
    if (root.presentedViewController) {
        UIViewController *found = DHFindVC(root.presentedViewController, className);
        if (found) return found;
    }
    return nil;
}

static UIViewController *DHFindViewControllerNamed(NSString *className) {
    return DHFindVC(DHKeyWindow().rootViewController, className);
}

static void DHShowToast(NSString *text) {
    if (!text.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = DHKeyWindow();
        if (!win) return;
        // v1.7: a 30pt liquid-glass capsule — width fits the text
        // (200-280pt), cornerRadius = height/2, systemMaterial,
        // 0.5pt separator border, labelColor text, adaptive
        // light/dark. One line, 13pt, centered.
        UIFont *font = [UIFont systemFontOfSize:13];
        CGFloat textW = [text sizeWithAttributes:@{NSFontAttributeName: font}].width;
        CGFloat w = MIN(MAX(textW + 32, 200), 280);
        if (w > win.bounds.size.width - 40) w = win.bounds.size.width - 40;
        CGFloat h = 30;
        // v1.9: capsule at the TOP (below the status bar).
        CGFloat safeTop = 0;
        if (@available(iOS 11.0, *)) safeTop = win.safeAreaInsets.top;
        UIView *capsule = [[UIView alloc] initWithFrame:CGRectMake((win.bounds.size.width - w) / 2, safeTop + 12, w, h)];
        capsule.layer.cornerRadius = h / 2;
        capsule.clipsToBounds = YES;
        capsule.layer.borderWidth = 0.5;
        capsule.layer.borderColor = [UIColor separatorColor].CGColor;
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:DHEffectForWindowMode()];
        blur.frame = capsule.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.layer.cornerRadius = h / 2;
        blur.clipsToBounds = YES;
        [capsule addSubview:blur];
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, w - 32, h)];
        label.text = text;
        label.textColor = [UIColor labelColor];
        label.font = font;
        label.textAlignment = NSTextAlignmentCenter;
        [blur.contentView addSubview:label];
        BOOL glass = DHApplyCapsuleGlass(capsule, blur);
        capsule.alpha = 0;
        [win addSubview:capsule];
        DHCapsuleDropIn(capsule, glass);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.85 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.3 animations:^{
                capsule.alpha = 0;
                if (glass) capsule.transform = CGAffineTransformMakeScale(0.85, 0.85);
            } completion:^(BOOL done) { [capsule removeFromSuperview]; }];
        });
    });
}

// ---------- built-in diagnosis floating button (v1.3) ----------
// Small (44pt) draggable "诊" button on the key window. Tap opens the
// diagnosis report; the report's Copy button puts the whole text on
// the clipboard. Nothing is shown automatically, no diagnostic popup.
@interface DHDiagHelper : NSObject
- (void)diagButtonTapped:(UIButton *)sender;
- (void)diagButtonPanned:(UIPanGestureRecognizer *)pan;
@end

@implementation DHDiagHelper

- (void)diagButtonTapped:(UIButton *)sender {
    DHShowDiagnosis();
}

- (void)diagButtonPanned:(UIPanGestureRecognizer *)pan {
    UIButton *btn = dhDiagButton;
    if (!btn || !btn.superview) return;
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [pan translationInView:btn.superview];
        CGPoint c = btn.center;
        c.x += t.x;
        c.y += t.y;
        CGSize s = btn.superview.bounds.size;
        c.x = MAX(26, MIN(s.width - 26, c.x));
        c.y = MAX(26, MIN(s.height - 26, c.y));
        btn.center = c;
        [pan setTranslation:CGPointZero inView:btn.superview];
    }
}

@end

static DHDiagHelper *DHDiagHelperShared(void) {
    static DHDiagHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHDiagHelper alloc] init]; });
    return helper;
}

// v1.19 (item 5): the floating "诊" button is OFF by default —
// it only appears when the settings switch is on. The report
// itself is always reachable from the settings page ("诊断报告").
// This gate covers every installer: the %ctor 2s dispatch, the
// UIViewController viewDidAppear fallback, and the refresh call.
static void DHInstallDiagButton(void) {
    if (!DHShowDiagButtonEnabled()) return;
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    if (dhDiagButton && dhDiagButton.superview) {
        if (dhDiagButton.window != win) {
            [dhDiagButton removeFromSuperview];
            [win addSubview:dhDiagButton];
        }
        [win bringSubviewToFront:dhDiagButton];
        return;
    }
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(win.bounds.size.width - 60, 200, 44, 44);
    btn.layer.cornerRadius = 22;
    btn.clipsToBounds = YES;
    btn.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.65];
    [btn setTitle:@"诊" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [btn addTarget:DHDiagHelperShared() action:@selector(diagButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:DHDiagHelperShared() action:@selector(diagButtonPanned:)];
    [btn addGestureRecognizer:pan];
    [win addSubview:btn];
    dhDiagButton = btn;
}
static void DHRemoveDiagButton(void) {
    if (dhDiagButton) { [dhDiagButton removeFromSuperview]; dhDiagButton = nil; }
}
static void DHDiagButtonRefresh(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHDiagButtonRefresh(); }); return; }
    DHNoteRefreshRun(@"诊断按钮刷新");
    if (DHShowDiagButtonEnabled()) DHInstallDiagButton();
    else DHRemoveDiagButton();
}

// ---------- v1.7 download progress pipeline (capsule) ----------
// Dedicated NSURLSession with NSURLSessionDownloadDelegate (the old
// sharedSession + completionHandler route can never report progress),
// one 30pt liquid-glass capsule per batch (v1.7: one line of small
// text + a thin progress bar at the capsule bottom), two phases
// (downloading / saving to Photos), max 3 concurrent downloads
// per batch. No cancel/retry/close buttons in the capsule.
static char kDHDownloadBatchKey;
static NSURLSession *dhDownloadSession = nil;
static NSMutableSet *dhDownloadBatches = nil;

@interface DHDownloadTaskState : NSObject
@property (nonatomic, strong) NSURLSessionDownloadTask *task;
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic, assign) BOOL isVideo;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *tmpPath;
@property (nonatomic, assign) long long bytesWritten;
@property (nonatomic, assign) long long bytesExpected;
@property (nonatomic, assign) NSInteger httpStatus;
@property (nonatomic, assign) BOOL finishedDownload;
@property (nonatomic, assign) BOOL saving;
@property (nonatomic, assign) BOOL permissionRequested;
@property (nonatomic, assign) BOOL done;
@property (nonatomic, assign) BOOL failed;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, copy) NSString *failReason;
// v1.15: music URL for the no-audio-track mix-in (DYKiller 7b).
@property (nonatomic, copy) NSString *musicURL;
// v1.8: magic-byte sniffed format (gif/webp/png/jpg/heic) of the
// downloaded file, and whether the GIF retry already ran.
@property (nonatomic, copy) NSString *fileFormat;
@property (nonatomic, assign) BOOL gifRetried;
// v1.12: HTTP Content-Type of the response (e.g. image/avif — the
// sniff table may not know the bytes, but the server says what
// they are), whether the sticker webp->GIF pre-transcode already
// ran, and whether the Content-Type extension retry already ran.
@property (nonatomic, copy) NSString *contentType;
@property (nonatomic, assign) BOOL stickerWebpPreTried;
@property (nonatomic, assign) BOOL contentTypeRetried;
// v1.16 (item 5): DYKiller-style candidate fallback chain — the
// ordered candidate URLs for this item, their source tags
// (e.g. "bitrate-1080p"/"watermarkFree"/"h264URL"), the index of
// the URL currently being tried, and the tag of that URL.
@property (nonatomic, copy) NSArray<NSString *> *urls;
@property (nonatomic, copy) NSArray<NSString *> *urlTags;
@property (nonatomic, assign) NSInteger urlIndex;
@property (nonatomic, copy) NSString *tag;
// v1.13: set when this task's bytes actually landed as a GIF (so
// the finish capsule can say "✓ 已保存 GIF" instead of a generic
// "已保存到相册" for sticker batches).
@property (nonatomic, assign) BOOL savedAsGIF;
// v1.37 (item ③): this item's chain promised animation —
// a 1-frame decode must not be stored as a static image.
@property (nonatomic, assign) BOOL stickerAnimatedExpected;
// v1.28 (item 6): preferGIF — this image download asks the CDN
// for image/gif first (DYKiller downloadPhoto:preferGIF:);
// gifRetryAttempted marks the one preferGIF=NO re-download
// already used for the current candidate URL.
@property (nonatomic, assign) BOOL preferGIF;
@property (nonatomic, assign) BOOL gifRetryAttempted;
@property (nonatomic, weak) id batch;
@end
@implementation DHDownloadTaskState
- (instancetype)init {
    self = [super init];
    if (self) _bytesExpected = -1;
    return self;
}
@end

@interface DHDownloadBatch : NSObject
@property (nonatomic, copy) NSString *label;
@property (nonatomic, assign) NSInteger totalCount;
@property (nonatomic, assign) NSInteger completedCount;
@property (nonatomic, assign) NSInteger succeededCount;
@property (nonatomic, assign) NSInteger failedCount;
@property (nonatomic, assign) NSInteger cancelledCount;
@property (nonatomic, strong) NSMutableArray<DHDownloadTaskState *> *tasks;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *pending;
@property (nonatomic, assign) BOOL isLivePhotoPair;
@property (nonatomic, assign) BOOL livePhotoSynthesizing;
@property (nonatomic, assign) NSTimeInterval startTime;
@property (nonatomic, assign) NSTimeInterval lastSpeedTime;
@property (nonatomic, assign) long long lastSpeedBytes;
@property (nonatomic, assign) double lastSpeed;
@property (nonatomic, assign) NSTimeInterval lastUIUpdate;
@property (nonatomic, assign) CGFloat lastFraction;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *cardTitleLabel;
@property (nonatomic, strong) UIProgressView *cardProgressView;
// v1.13: spinner (downloading) and green check circle (finished)
// inside the capsule, per the user's video.
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UIView *checkView;
@property (nonatomic, assign) BOOL cardFinished;
// v1.37 (item ③): this batch's chain promised animation (do not
// store a 1-frame decode as a static image), and the one-shot
// completion fired when the batch finishes.
@property (nonatomic, assign) BOOL stickerAnimatedExpected;
@property (nonatomic, copy) void (^completion)(BOOL success, NSString *reason);
@end

@implementation DHDownloadBatch
- (instancetype)init {
    self = [super init];
    if (self) {
        _tasks = [NSMutableArray array];
        _pending = [NSMutableArray array];
        _startTime = [[NSDate date] timeIntervalSince1970];
        _lastSpeedTime = _startTime;
    }
    return self;
}
@end

static NSMutableSet *DHDownloadBatchesSet(void) {
    if (!dhDownloadBatches) dhDownloadBatches = [NSMutableSet set];
    return dhDownloadBatches;
}

static void DHAppendDownloadProbeLine(NSString *line) {
    if (!line.length) return;
    if (!dhDownloadProbeLines) dhDownloadProbeLines = [NSMutableArray array];
    [dhDownloadProbeLines addObject:line];
    while (dhDownloadProbeLines.count > 5) [dhDownloadProbeLines removeObjectAtIndex:0];
}


static void DHDownloadBatchShowCard(DHDownloadBatch *batch) {
    if (!batch || batch.card) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = DHKeyWindow();
        if (!win) {
            DHShowToast([NSString stringWithFormat:@"开始下载%@…", batch.label ?: @""]);
            DHAppendDownloadProbeLine(@"进度胶囊：无 keyWindow，已回退 toast");
            return;
        }
        // v1.7: one 30pt liquid-glass capsule — width fits the text
        // (200-280pt), cornerRadius = height/2, systemMaterial,
        // 0.5pt separator border, adaptive light/dark. One line of
        // small text + a thin progress bar tucked at the capsule
        // bottom. No cancel/retry/close buttons: tap the capsule to
        // dismiss it, success auto-dismisses. (Supersedes the v1.6
        // 104pt card and the "≤300 wide, ~76 high" draft size.)
        CGFloat h = 30;
        // v1.13: the capsule now looks like the user's video — a
        // top-centre white translucent capsule with a spinner and
        // "正在保存 x/y  NN%", a red progress bar at its bottom.
        NSString *initial = batch.isLivePhotoPair
            ? @"正在保存 1/1  0%"
            : [NSString stringWithFormat:@"正在保存 1/%ld  0%%", (long)MAX(batch.totalCount, 1)];
        UIFont *capsuleFont = [UIFont systemFontOfSize:13];
        CGFloat textW = [initial sizeWithAttributes:@{NSFontAttributeName: capsuleFont}].width;
        CGFloat w = MIN(MAX(textW + 32 + 20, 200), 280);
        if (w > win.bounds.size.width - 40) w = win.bounds.size.width - 40;
        // v1.9: capsule at the TOP (below the status bar).
        CGFloat safeTop = 0;
        if (@available(iOS 11.0, *)) safeTop = win.safeAreaInsets.top;
        UIView *capsule = [[UIView alloc] initWithFrame:CGRectMake((win.bounds.size.width - w) / 2, safeTop + 12, w, h)];
        capsule.layer.cornerRadius = h / 2;
        capsule.clipsToBounds = YES;
        capsule.layer.borderWidth = 0.5;
        capsule.layer.borderColor = [UIColor separatorColor].CGColor;
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:DHEffectForWindowMode()];
        blur.frame = capsule.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.layer.cornerRadius = h / 2;
        blur.clipsToBounds = YES;
        [capsule addSubview:blur];
        UIView *content = blur.contentView;
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        spinner.frame = CGRectMake(12, 7, 16, 16);
        spinner.color = [UIColor grayColor];
        [spinner startAnimating];
        [content addSubview:spinner];
        batch.spinner = spinner;
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(32, 0, w - 46, 22)];
        title.font = capsuleFont;
        title.textColor = [UIColor labelColor];
        title.textAlignment = NSTextAlignmentCenter;
        title.text = initial;
        [content addSubview:title];
        batch.cardTitleLabel = title;
        // Green check circle, shown on success (video: green check
        // + "已保存"); hidden while downloading.
        UIView *check = [[UIView alloc] initWithFrame:CGRectMake(12, 6, 18, 18)];
        check.backgroundColor = [UIColor systemGreenColor];
        check.layer.cornerRadius = 9;
        check.clipsToBounds = YES;
        check.hidden = YES;
        UILabel *checkMark = [[UILabel alloc] initWithFrame:check.bounds];
        checkMark.text = @"✓";
        checkMark.textColor = [UIColor whiteColor];
        checkMark.font = [UIFont boldSystemFontOfSize:12];
        checkMark.textAlignment = NSTextAlignmentCenter;
        [check addSubview:checkMark];
        [content addSubview:check];
        batch.checkView = check;
        UIProgressView *pv = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        pv.frame = CGRectMake(14, 25, w - 28, 2);
        pv.progressTintColor = [UIColor systemRedColor];
        pv.trackTintColor = [UIColor systemFillColor];
        pv.layer.cornerRadius = 1;
        pv.clipsToBounds = YES;
        [content addSubview:pv];
        batch.cardProgressView = pv;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:DHDownloadHelperShared() action:@selector(progressCardTapped:)];
        [capsule addGestureRecognizer:tap];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:DHDownloadHelperShared() action:@selector(progressCardPanned:)];
        [capsule addGestureRecognizer:pan];
        objc_setAssociatedObject(capsule, &kDHDownloadBatchKey, batch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        BOOL glass = DHApplyCapsuleGlass(capsule, blur);   // v1.7-11 liquid glass
        [win addSubview:capsule];
        batch.card = capsule;
        capsule.alpha = 0;
        DHCapsuleDropIn(capsule, glass);
    });
}

static DHDownloadBatch *DHDownloadBatchCreate(NSString *label, NSInteger totalCount) {
    DHDownloadBatch *batch = [[DHDownloadBatch alloc] init];
    batch.label = label;
    batch.totalCount = totalCount;
    [DHDownloadBatchesSet() addObject:batch];
    DHDownloadBatchShowCard(batch);
    return batch;
}

// Overall fraction: sum(written)/sum(expected) when every total is
// known, else (completed + avg running fraction) / totalCount.
static CGFloat DHDownloadBatchFraction(DHDownloadBatch *batch, long long *outWritten, long long *outExpected, BOOL *outAllKnown) {
    long long written = 0, expected = 0;
    BOOL allKnown = YES;
    CGFloat runningSum = 0;
    NSInteger running = 0;
    for (DHDownloadTaskState *s in batch.tasks) {
        written += s.bytesWritten;
        if (s.bytesExpected > 0) expected += s.bytesExpected;
        else if (!s.done) allKnown = NO;
        if (!s.done && s.bytesExpected > 0) {
            runningSum += (CGFloat)s.bytesWritten / (CGFloat)s.bytesExpected;
            running++;
        }
    }
    if (outWritten) *outWritten = written;
    if (outExpected) *outExpected = expected;
    if (outAllKnown) *outAllKnown = allKnown;
    if (batch.totalCount <= 0) return 0;
    if (allKnown && expected > 0) return (CGFloat)written / (CGFloat)expected;
    CGFloat cur = running > 0 ? runningSum / running : 0;
    return ((CGFloat)batch.completedCount + cur) / (CGFloat)batch.totalCount;
}

static void DHDownloadBatchUpdateCard(DHDownloadBatch *batch) {
    if (!batch || batch.cardFinished) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    CGFloat fraction = DHDownloadBatchFraction(batch, NULL, NULL, NULL);
    if (fabs(fraction - batch.lastFraction) < 0.01 && now - batch.lastUIUpdate < 0.1) return;
    batch.lastFraction = fraction;
    batch.lastUIUpdate = now;
    // v1.13 capsule (user's video): one line — "正在保存 x/y  NN%".
    // x is the item currently being saved (completed + 1, capped at
    // the total), y the batch total. A Live Photo pair counts as 1,
    // so it never shows "第 x/2 张" here.
    NSString *title = nil;
    if (batch.isLivePhotoPair) {
        title = [NSString stringWithFormat:@"正在保存 1/1  %.0f%%", fraction * 100];
    } else {
        NSInteger cur = batch.completedCount + 1;
        if (cur < 1) cur = 1;
        if (cur > batch.totalCount) cur = batch.totalCount;
        title = [NSString stringWithFormat:@"正在保存 %ld/%ld  %.0f%%", (long)cur, (long)batch.totalCount, fraction * 100];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!batch.card) return;
        [batch.cardProgressView setProgress:fraction animated:YES];
        batch.cardTitleLabel.text = title;
    });
}

static void DHDownloadBatchRemoveCard(DHDownloadBatch *batch) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *card = batch.card;
        if (!card) { [DHDownloadBatchesSet() removeObject:batch]; return; }
        batch.card = nil;
        [UIView animateWithDuration:0.25 animations:^{ card.alpha = 0; } completion:^(BOOL done) {
            [card removeFromSuperview];
            [DHDownloadBatchesSet() removeObject:batch];
        }];
    });
}

// Final capsule state. Success/cancel auto-dismiss in 1.8s/1.5s;
// v1.11: failure auto-dismisses too (2.5s, a beat longer than
// success so it can be read) — it used to stay until tapped.
// Called once per batch.
static void DHDownloadBatchFinishCard(DHDownloadBatch *batch) {
    if (!batch || batch.cardFinished) return;
    batch.cardFinished = YES;
    BOOL allCancelled = batch.cancelledCount > 0 && batch.succeededCount == 0 && batch.failedCount == 0;
    BOOL success = batch.failedCount == 0 && batch.cancelledCount == 0 && batch.succeededCount > 0;
    NSString *summary = [NSString stringWithFormat:@"%@ 成功%ld 失败%ld 取消%ld 耗时%.1fs",
        batch.label ?: @"下载", (long)batch.succeededCount, (long)batch.failedCount, (long)batch.cancelledCount,
        [[NSDate date] timeIntervalSince1970] - batch.startTime];
    dhDownloadProbe = summary;
    DHAppendDownloadProbeLine(summary);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!batch.card) return;
        [batch.spinner stopAnimating];
        batch.spinner.hidden = YES;
        [batch.cardProgressView setProgress:(success ? 1.0f : batch.lastFraction) animated:YES];
        if (success) {
            // v1.17 (item 7): save-finished haptic (DYKiller 0.7.4
            // "保存完成震动"), gated by its switch.
            DHMediaSaveHaptic();
            // v1.13 (video): green check + "已保存"; the red bar
            // goes away at completion. A Live Photo pair counts as
            // 1 (v1.7); a batch that landed as GIF says so.
            batch.checkView.hidden = NO;
            batch.cardProgressView.hidden = YES;
            BOOL allStickersGIF = batch.succeededCount > 0;
            for (DHDownloadTaskState *s in batch.tasks) {
                if (![s.label isEqualToString:@"表情包"] || !s.savedAsGIF) { allStickersGIF = NO; break; }
            }
            if (allStickersGIF) batch.cardTitleLabel.text = @"已保存 GIF";
            else if (batch.isLivePhotoPair) batch.cardTitleLabel.text = @"已保存 1 张实况照片";
            else batch.cardTitleLabel.text = @"已保存";
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DHDownloadBatchRemoveCard(batch);
            });
        } else if (allCancelled) {
            batch.cardTitleLabel.text = @"已取消";
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DHDownloadBatchRemoveCard(batch);
            });
        } else {
            // v1.13: "✕ 保存失败" + the first failure reason when
            // it fits the capsule; the full reason stays in the
            // diagnosis probe ("图片保存探查" / "最近下载记录").
            NSString *failReason = nil;
            for (DHDownloadTaskState *s in batch.tasks) {
                if (s.failed && s.failReason.length) { failReason = s.failReason; break; }
            }
            NSString *title = @"✕ 保存失败";
            if (failReason.length) {
                UIFont *f = [UIFont systemFontOfSize:13];
                CGFloat maxW = batch.card.bounds.size.width - 32;
                NSString *shortReason = failReason;
                while (shortReason.length > 1) {
                    NSString *cand = [NSString stringWithFormat:@"✕ 保存失败：%@", shortReason];
                    if ([cand sizeWithAttributes:@{NSFontAttributeName: f}].width <= maxW) { title = cand; break; }
                    shortReason = [shortReason substringToIndex:shortReason.length - 1];
                }
                if ([title isEqualToString:@"✕ 保存失败"] && shortReason.length) title = [NSString stringWithFormat:@"✕ 保存失败：%@", shortReason];
            }
            batch.cardTitleLabel.text = title;
            // v1.11: auto-dismiss after 2.5s.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DHDownloadBatchRemoveCard(batch);
            });
        }
    });
}

static void DHDownloadBatchSetSavingPhase(DHDownloadBatch *batch) {
    if (!batch || batch.cardFinished) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!batch.card) return;
        // v1.13: same "正在保存 x/y  NN%" line, at 100%.
        if (batch.isLivePhotoPair) batch.cardTitleLabel.text = @"正在保存 1/1  100%";
        else batch.cardTitleLabel.text = [NSString stringWithFormat:@"正在保存 %ld/%ld  100%%", (long)batch.totalCount, (long)batch.totalCount];
        [batch.cardProgressView setProgress:1.0f animated:YES];
    });
}

// ---------- v1.6 Live Photo synthesis (DYYY useAssetWriter, re-verified) ----------
// DYYY's downloadLivePhoto downloads image as livephoto.heic and
// video as livephoto.mp4 in parallel, then useAssetWriter writes the
// SAME content identifier into both: the photo is re-encoded to JPEG
// with MakerApple dict key "17" = identifier, the video is
// transcoded to .mov with a QuickTime content-identifier metadata
// item + a still-image-time metadata track. The .mp4 is NEVER used
// directly as the PairedVideo resource — that is the untested point
// in SAVE_CHECK_v16 §3.4, and DYYY's own code answers it.
static BOOL DHWritePhotoWithIdentifier(NSURL *photoURL, NSString *identifier, NSString *outPath) {
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)photoURL, NULL);
    if (!src) return NO;
    if (CGImageSourceGetCount(src) == 0) { CFRelease(src); return NO; }
    CGImageRef img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    if (!img) { CFRelease(src); return NO; }
    NSMutableDictionary *meta = [(__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, 0, NULL) mutableCopy];
    if (!meta) meta = [NSMutableDictionary dictionary];
    NSString *makerKey = (__bridge NSString *)kCGImagePropertyMakerAppleDictionary;
    NSMutableDictionary *maker = [meta[makerKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    maker[@"17"] = identifier;
    meta[makerKey] = maker;
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:outPath], (CFStringRef)@"public.jpeg", 1, NULL);
    BOOL ok = NO;
    if (dest) {
        CGImageDestinationAddImage(dest, img, (__bridge CFDictionaryRef)meta);
        ok = CGImageDestinationFinalize(dest);
        CFRelease(dest);
    }
    CGImageRelease(img);
    CFRelease(src);
    return ok;
}

static void DHTranscodeVideoToLivePhotoMOV(NSURL *videoURL, NSString *identifier, NSString *outPath, void (^completion)(BOOL success, NSError *error)) {
    NSError *error = nil;
    AVAsset *asset = [AVAsset assetWithURL:videoURL];
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:&error];
    AVAssetWriter *writer = reader ? [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:outPath] fileType:AVFileTypeQuickTimeMovie error:&error] : nil;
    if (!reader || !writer) {
        completion(NO, error ?: [NSError errorWithDomain:@"DouyinHelper" code:1 userInfo:@{NSLocalizedDescriptionKey:@"无法创建实况视频读写器"}]);
        return;
    }
    NSMutableArray *meta = [asset.metadata mutableCopy] ?: [NSMutableArray array];
    AVMutableMetadataItem *idItem = [AVMutableMetadataItem metadataItem];
    idItem.keySpace = AVMetadataKeySpaceQuickTimeMetadata;
    idItem.key = AVMetadataQuickTimeMetadataKeyContentIdentifier;
    idItem.value = identifier;
    [meta addObject:idItem];
    writer.metadata = meta;
    NSMutableArray *outputs = [NSMutableArray array];
    NSMutableArray *inputs = [NSMutableArray array];
    BOOL hasVideo = NO;
    for (AVAssetTrack *track in asset.tracks) {
        BOOL audio = [track.mediaType isEqualToString:AVMediaTypeAudio];
        if (!audio && ![track.mediaType isEqualToString:AVMediaTypeVideo]) continue;
        NSDictionary *readSettings = audio ? @{AVFormatIDKey:@(kAudioFormatLinearPCM)} : nil;
        NSDictionary *writeSettings = audio ? @{AVFormatIDKey:@(kAudioFormatMPEG4AAC), AVSampleRateKey:@44100, AVNumberOfChannelsKey:@2, AVEncoderBitRateKey:@128000} : nil;
        AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:readSettings];
        CMFormatDescriptionRef hint = audio ? NULL : (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject;
        AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:track.mediaType outputSettings:writeSettings sourceFormatHint:hint];
        if (![reader canAddOutput:output] || ![writer canAddInput:input]) continue;
        output.alwaysCopiesSampleData = NO;
        if (!audio) { input.transform = track.preferredTransform; hasVideo = YES; }
        [reader addOutput:output];
        [writer addInput:input];
        [outputs addObject:output];
        [inputs addObject:input];
    }
    NSArray *spec = @[@{(__bridge NSString *)kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: @"mdta/com.apple.quicktime.still-image-time",
                        (__bridge NSString *)kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: (NSString *)kCMMetadataBaseDataType_SInt8}];
    CMFormatDescriptionRef desc = NULL;
    CMMetadataFormatDescriptionCreateWithMetadataSpecifications(kCFAllocatorDefault, kCMMetadataFormatType_Boxed, (__bridge CFArrayRef)spec, &desc);
    AVAssetWriterInput *metaInput = nil;
    if (desc) {
        metaInput = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeMetadata outputSettings:nil sourceFormatHint:desc];
        CFRelease(desc);
    }
    if (!hasVideo || !metaInput || ![writer canAddInput:metaInput]) {
        completion(NO, [NSError errorWithDomain:@"DouyinHelper" code:2 userInfo:@{NSLocalizedDescriptionKey:@"实况视频轨道不可用"}]);
        return;
    }
    [writer addInput:metaInput];
    AVAssetWriterInputMetadataAdaptor *adaptor = [AVAssetWriterInputMetadataAdaptor assetWriterInputMetadataAdaptorWithAssetWriterInput:metaInput];
    if (![writer startWriting]) { completion(NO, writer.error); return; }
    [writer startSessionAtSourceTime:kCMTimeZero];
    AVMutableMetadataItem *timeItem = [AVMutableMetadataItem metadataItem];
    timeItem.keySpace = AVMetadataKeySpaceQuickTimeMetadata;
    timeItem.key = @"com.apple.quicktime.still-image-time";
    timeItem.value = @(-1);
    timeItem.dataType = (NSString *)kCMMetadataBaseDataType_SInt8;
    if (![reader startReading] || ![adaptor appendTimedMetadataGroup:[[AVTimedMetadataGroup alloc] initWithItems:@[timeItem] timeRange:CMTimeRangeMake(kCMTimeZero, CMTimeMake(1, 100))]]) {
        [reader cancelReading];
        [writer cancelWriting];
        completion(NO, reader.error ?: writer.error);
        return;
    }
    [metaInput markAsFinished];
    dispatch_queue_t trackQueue = dispatch_queue_create("com.douyinhelper.livephoto.tracks", DISPATCH_QUEUE_SERIAL);
    __block BOOL finishing = NO;
    __block NSUInteger finishedTracks = 0;
    void (^finish)(BOOL, NSError *) = ^(BOOL success, NSError *failure) {
        if (finishing) return;
        finishing = YES;
        if (reader.status == AVAssetReaderStatusReading) [reader cancelReading];
        if (success && writer.status == AVAssetWriterStatusWriting) {
            [writer finishWritingWithCompletionHandler:^{
                completion(writer.status == AVAssetWriterStatusCompleted, writer.error);
            }];
        } else {
            if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
            completion(NO, failure ?: writer.error ?: reader.error);
        }
    };
    for (NSUInteger i = 0; i < inputs.count; i++) {
        AVAssetReaderTrackOutput *output = outputs[i];
        AVAssetWriterInput *input = inputs[i];
        __block BOOL trackFinished = NO;
        [input requestMediaDataWhenReadyOnQueue:trackQueue usingBlock:^{
            if (finishing || trackFinished) return;
            while (input.readyForMoreMediaData && !finishing) {
                CMSampleBufferRef sample = [output copyNextSampleBuffer];
                if (!sample) {
                    trackFinished = YES;
                    [input markAsFinished];
                    finishedTracks++;
                    if (reader.status == AVAssetReaderStatusFailed) finish(NO, reader.error);
                    else if (finishedTracks == inputs.count) finish(YES, nil);
                    return;
                }
                BOOL appended = [input appendSampleBuffer:sample];
                CFRelease(sample);
                if (!appended) { finish(NO, writer.error); return; }
            }
        }];
    }
}

// One PHAssetCreationRequest, Photo + PairedVideo together. The
// decoded-image fallback is NOT used here: a decoded static frame
// can never pair into a Live Photo.
static void DHSaveLivePhotoPair(NSString *imagePath, NSString *videoPath, void (^completion)(BOOL success, NSString *reason)) {
    NSString *identifier = [[NSUUID UUID] UUIDString];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *photoOut = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"dh_live_%@.jpg", [[NSProcessInfo processInfo] globallyUniqueString]]];
        NSString *videoOut = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"dh_live_%@.mov", [[NSProcessInfo processInfo] globallyUniqueString]]];
        BOOL photoOK = DHWritePhotoWithIdentifier([NSURL fileURLWithPath:imagePath], identifier, photoOut);
        __block BOOL videoOK = NO;
        __block NSError *videoErr = nil;
        if (photoOK) {
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            DHTranscodeVideoToLivePhotoMOV([NSURL fileURLWithPath:videoPath], identifier, videoOut, ^(BOOL ok, NSError *err) {
                videoOK = ok;
                videoErr = err;
                dispatch_semaphore_signal(sem);
            });
            dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
        }
        if (!photoOK || !videoOK) {
            [[NSFileManager defaultManager] removeItemAtPath:photoOut error:nil];
            [[NSFileManager defaultManager] removeItemAtPath:videoOut error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, !photoOK ? @"图片元数据写入失败" : (videoErr ? videoErr.localizedDescription : @"视频转码失败"));
            });
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];
            [req addResourceWithType:PHAssetResourceTypePhoto fileURL:[NSURL fileURLWithPath:photoOut] options:nil];
            [req addResourceWithType:PHAssetResourceTypePairedVideo fileURL:[NSURL fileURLWithPath:videoOut] options:nil];
        } completionHandler:^(BOOL success, NSError *phError) {
            [[NSFileManager defaultManager] removeItemAtPath:photoOut error:nil];
            [[NSFileManager defaultManager] removeItemAtPath:videoOut error:nil];
            [[NSFileManager defaultManager] removeItemAtPath:imagePath error:nil];
            [[NSFileManager defaultManager] removeItemAtPath:videoPath error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(success, success ? nil : (phError ? phError.localizedDescription : @"存相册失败"));
            });
        }];
    });
}

// AWECommentLivePhotoModel.videoUrl is an untyped NSArray; DYYY
// treats firstObject as an NSString (saveCommentImages). Accept
// NSString / NSURL / AWEURLModel, and let the caller record the
// runtime class for diagnosis.
static NSString *DHLivePhotoVideoURLString(id livePhotoModel) {
    if (!livePhotoModel) return nil;
    NSArray *arr = DHValueForKeySafe(livePhotoModel, @"videoUrl");
    if (![arr isKindOfClass:[NSArray class]] || !arr.count) return nil;
    id first = arr[0];
    if ([first isKindOfClass:[NSString class]]) return first;
    if ([first isKindOfClass:[NSURL class]]) return [(NSURL *)first absoluteString];
    return DHOriginURLString(first);
}

// Comment image address chain: AI images try aiUrl first, then
// origin -> medium -> download -> aiUrl fallback.
static NSString *DHCommentImageURLString(id img) {
    if (!img) return nil;
    BOOL isAI = [DHValueForKeySafe(img, @"isAICreateImage") boolValue];
    if (isAI) {
        NSString *u = DHOriginURLString(DHValueForKeySafe(img, @"aiUrl"));
        if (u.length) return u;
    }
    NSString *u = DHOriginURLString(DHValueForKeySafe(img, @"originUrl"));
    if (!u.length) u = DHOriginURLString(DHValueForKeySafe(img, @"mediumUrl"));
    if (!u.length) u = DHOriginURLString(DHValueForKeySafe(img, @"downloadUrl"));
    if (!u.length) u = DHOriginURLString(DHValueForKeySafe(img, @"aiUrl"));
    return u;
}

static BOOL DHPhotoPermissionDenied(void) {
    PHAuthorizationStatus st = [PHPhotoLibrary authorizationStatus];
    return st == PHAuthorizationStatusDenied || st == PHAuthorizationStatusRestricted;
}

static void DHEnsurePhotoPermission(void (^completion)(BOOL granted)) {
    PHAuthorizationStatus st = [PHPhotoLibrary authorizationStatus];
    if (st == PHAuthorizationStatusAuthorized || st == PHAuthorizationStatusLimited) { completion(YES); return; }
    if (st == PHAuthorizationStatusDenied || st == PHAuthorizationStatusRestricted) { completion(NO); return; }
    [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus s) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(s == PHAuthorizationStatusAuthorized || s == PHAuthorizationStatusLimited);
        });
    }];
}

// (DHDownloadHelper's @interface was moved above, before
// DHDownloadLivePhoto, so dhEnqueueDownloadForBatch: is visible.)


// ---------- download helper (strong download) ----------
// v1.5 (DOWNLOAD_CHECK_v15.md §3): the old code took aweme from
// interactionView.model — the long-press entries pass the top VC's
// plain container view, which has no model, so aweme was nil and
// DHDownloadAweme returned silently. Callers must now resolve the
// aweme via DHCurrentAweme (interactor.model first). Video URL is
// h264URL.originURLList first (DYYY: h264URL itself is the
// watermark-free address; no playwm->play replacement anywhere in
// DYYY). HTTP status is checked, UISaveVideo runs on the main queue,
// and every outcome toasts + writes dhDownloadProbe.
// v1.6: NSURLSessionDownloadDelegate conformance is required — the
// delegate session is created with self, and -Werror turns a missing
// protocol into a build failure.
@interface DHDownloadHelper : NSObject <NSURLSessionDownloadDelegate>
- (void)downloadAweme:(id)aweme fromViewController:(UIViewController *)fromVC;
- (void)downloadAlbumImages:(id)aweme;
- (void)downloadAlbumImageAtIndex:(id)aweme index:(NSInteger)idx;
- (void)video:(NSString *)videoPath didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo;
- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo;
- (void)dhEnqueueDownloadForBatch:(DHDownloadBatch *)batch urlString:(NSString *)urlString isVideo:(BOOL)isVideo label:(NSString *)label;
- (void)dhEnqueueDownloadForBatch:(DHDownloadBatch *)batch urlString:(NSString *)urlString isVideo:(BOOL)isVideo label:(NSString *)label musicURL:(NSString *)musicURL;
// v1.16 (item 5): enqueue with an ordered candidate-URL chain; the
// engine tries urls[0], then urls[1], … until one saves.
- (void)dhEnqueueDownloadForBatch:(DHDownloadBatch *)batch urls:(NSArray<NSString *> *)urls tags:(NSArray<NSString *> *)tags isVideo:(BOOL)isVideo label:(NSString *)label tag:(NSString *)tag musicURL:(NSString *)musicURL;
- (void)dhTryNextURLForState:(DHDownloadTaskState *)state reason:(NSString *)reason;
- (void)dhMergeAudioForState:(DHDownloadTaskState *)state;
- (void)progressCardPanned:(UIPanGestureRecognizer *)pan;
- (void)progressCardTapped:(UITapGestureRecognizer *)tap;
- (void)dhTrySaveDisplayedImageForState:(DHDownloadTaskState *)state data:(NSData *)data fmt:(NSString *)fmt phError:(NSError *)phError transcodeReason:(NSString *)transcodeReason decodeNote:(NSString *)decodeNote;
@end

// Live Photo pair download: two tasks in one batch/card; synthesis
// runs only when both files are downloaded (see
// dhMaybeSynthesizeLivePhotoForBatch in DHDownloadHelper).
// v1.18 (item 7): dedup at the save entry — the same URL (or
// the same Live Photo image+video pair) saved twice within 2
// seconds (a gesture firing twice, or the image part and the
// video part of one Live Photo each triggering a save) stores
// only once. Returns YES when this save is a duplicate.
static BOOL DHDedupCheckSaveKey(NSString *key, NSString *label) {
    if (!key.length) return NO;
    if (!dhRecentSaveKeys) dhRecentSaveKeys = [NSMutableDictionary dictionary];
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSMutableArray *stale = [NSMutableArray array];
    for (NSString *k in dhRecentSaveKeys) {
        if (now - [dhRecentSaveKeys[k] doubleValue] > 2.0) [stale addObject:k];
    }
    [dhRecentSaveKeys removeObjectsForKeys:stale];
    NSNumber *last = dhRecentSaveKeys[key];
    if (last && now - last.doubleValue <= 2.0) {
        dhSaveDedupedCount++;
        dhSaveDedupProbe = [NSString stringWithFormat:@"去重 %@ 已拦截 %ld 次（2秒内重复）", label ?: @"保存", (long)dhSaveDedupedCount];
        DHMediaSaveRecord(@"保存去重", label ?: @"保存", @"2秒内重复，已拦截");
        return YES;
    }
    dhRecentSaveKeys[key] = @(now);
    return NO;
}

static void DHDownloadLivePhoto(NSString *imageURLString, NSString *videoURLString, NSString *label) {
    if (!imageURLString.length || !videoURLString.length) {
        dhLivePhotoProbe = [NSString stringWithFormat:@"实况 图片地址=%@ 视频地址=%@ 结果=地址缺失",
            imageURLString.length ? @"有" : @"无", videoURLString.length ? @"有" : @"无"];
        DHShowToast(@"拿不到实况地址");
        return;
    }
    if (DHDedupCheckSaveKey([imageURLString stringByAppendingFormat:@"|%@", videoURLString], label ?: @"实况照片")) return;
    DHDownloadBatch *batch = DHDownloadBatchCreate(label ?: @"实况照片", 2);
    batch.isLivePhotoPair = YES;
    id helper = DHDownloadHelperShared();
    [helper dhEnqueueDownloadForBatch:batch urlString:imageURLString isVideo:NO label:@"实况图片"];
    [helper dhEnqueueDownloadForBatch:batch urlString:videoURLString isVideo:YES label:@"实况视频"];
}


// First usable NSString in an AWEURLModel's originURLList; falls back
// to URLList (same list under another accessor, per §2.5 item 2).
static NSString *DHOriginURLString(id urlModel) {
    if (!urlModel) return nil;
    NSArray *list = DHValueForKeySafe(urlModel, @"originURLList");
    if (![list isKindOfClass:[NSArray class]] || !list.count) {
        @try { list = [urlModel URLList]; } @catch (NSException *e) { list = nil; }
    }
    if (![list isKindOfClass:[NSArray class]]) return nil;
    for (id u in list) {
        if ([u isKindOfClass:[NSString class]] && [(NSString *)u length]) return (NSString *)u;
    }
    return nil;
}

static NSString *DHURLHostHint(NSString *urlString) {
    if (![urlString isKindOfClass:[NSString class]]) return @"(nil)";
    NSString *hint = [urlString substringToIndex:MIN(80, urlString.length)];
    return hint;
}

// One URL value -> NSString: plain string, NSURL, or an AWEURLModel
// (originURLList). v1.9: urlList / watermarkFreeUrlList elements are
// not always NSStrings in 41.4.0 — the old code skipped non-string
// elements, so a valid address could be missed entirely.
static NSString *DHURLStringFromURLValue(id value) {
    if ([value isKindOfClass:[NSString class]] && [(NSString *)value length]) return (NSString *)value;
    if ([value isKindOfClass:[NSURL class]]) return [(NSURL *)value absoluteString];
    return DHOriginURLString(value);
}

// Generic download-to-Photos, now via the v1.6 delegate pipeline:
// one batch (totalCount=1) with its own progress card. The old
// sharedSession + completionHandler implementation is deleted — it
// could never report progress.
static void DHDownloadURLStringToPhotos(NSString *urlString, BOOL isVideo, NSString *label) {
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        DHShowToast(@"拿不到下载地址");
        return;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { DHShowToast(@"下载地址无效"); return; }
    if (DHDedupCheckSaveKey(urlString, label ?: (isVideo ? @"视频" : @"图片"))) return;
    NSString *shortLabel = label ?: (isVideo ? @"视频" : @"图片");
    DHDownloadBatch *batch = DHDownloadBatchCreate(shortLabel, 1);
    [DHDownloadHelperShared() dhEnqueueDownloadForBatch:batch urlString:urlString isVideo:isVideo label:shortLabel];
}

// Album image address: watermarkFreeUrlList first, then urlList
// skipping ".image" placeholder URLs (DYYY rule), first entry last.
static NSString *DHAlbumImageURLString(id img) {
    if (!img) return nil;
    NSArray *freeList = DHValueForKeySafe(img, @"watermarkFreeUrlList");
    if ([freeList isKindOfClass:[NSArray class]]) {
        for (id u in freeList) {
            NSString *str = DHURLStringFromURLValue(u);
            if (str.length) return str;
        }
    }
    NSArray *urlList = DHValueForKeySafe(img, @"urlList");
    if ([urlList isKindOfClass:[NSArray class]]) {
        for (id u in urlList) {
            NSString *str = DHURLStringFromURLValue(u);
            if (!str.length) continue;
            if ([[str pathExtension] isEqualToString:@"image"]) continue;
            return str;
        }
        if (urlList.count) {
            NSString *str = DHURLStringFromURLValue(urlList[0]);
            if (str.length) return str;
        }
    }
    // v1.14 (DY778): DY778Avatar.m / DY778FansModel.m resolve image
    // URLs by trying a key priority list — originURLList, URLList,
    // urlList, url_list, URLListArray, url, URL, downloadURLList.
    // AWE image models use the first three already (plus the
    // watermark-free list above); the remaining list keys are extra
    // fallbacks here, tried after urlList and before the direct
    // value / single-URL keys below.
    for (NSString *key in @[@"url_list", @"URLListArray", @"downloadURLList"]) {
        NSArray *altList = DHValueForKeySafe(img, key);
        if ([altList isKindOfClass:[NSArray class]]) {
            for (id u in altList) {
                NSString *str = DHURLStringFromURLValue(u);
                if (str.length) return str;
            }
        }
    }
    // v1.10: the element itself may be a URL value, or carry its
    // address under originURLList / downloadUrl / originUrl /
    // mediumUrl / aiUrl instead of urlList.
    NSString *direct = DHURLStringFromURLValue(img);
    if (direct.length) return direct;
    for (NSString *key in @[@"downloadUrl", @"originUrl", @"mediumUrl", @"aiUrl"]) {
        NSString *u = DHOriginURLString(DHValueForKeySafe(img, key));
        if (u.length) return u;
    }
    return nil;
}

// v1.10: the STRICT album list — _albumImages ivar / albumImages
// property only (DYYY reads the ivar first). The widened list
// below also accepts `images` / `album` / `imageList`, which can
// be non-empty on a plain video aweme, so the strict list is the
// only one allowed to decide "is album" in downloadAweme:.
static NSArray *DHStrictAlbumImagesOfAweme(id aweme) {
    // v1.8: try the "_albumImages" ivar first (DYYY reads the
    // ivar before the property — DYYYValuePreferringIvar).
    NSArray *ivarList = DHIvarValue(aweme, "_albumImages");
    if ([ivarList isKindOfClass:[NSArray class]] && ivarList.count) return ivarList;
    NSArray *list = DHValueForKeySafe(aweme, @"albumImages");
    if ([list isKindOfClass:[NSArray class]] && list.count) return list;
    return nil;
}

// v1.7 (E): the first non-empty image list on an aweme, trying
// albumImages / images / album / imageList. A video==nil aweme
// with any of these non-empty is an album, even when awemeType
// is not 68 or albumImages itself is empty.
static NSArray *DHAlbumImagesOfAweme(id aweme) {
    NSArray *strict = DHStrictAlbumImagesOfAweme(aweme);
    if (strict) return strict;
    for (NSString *key in @[@"images", @"album", @"imageList"]) {
        NSArray *list = DHValueForKeySafe(aweme, key);
        if ([list isKindOfClass:[NSArray class]] && list.count) return list;
    }
    return nil;
}

static NSInteger DHArrayCount(id v) {
    return [v isKindOfClass:[NSArray class]] ? (NSInteger)[(NSArray *)v count] : 0;
}
// v1.28 (item 6): which image downloads ask the CDN for GIF
// first (DYKiller downloadPhoto:preferGIF:). Stickers and comment
// images only — video, live-photo sides, previews and covers are
// not animated-image saves and keep the plain request.
static BOOL DHLabelWantsPreferGIF(NSString *label, BOOL isVideo) {
    if (isVideo) return NO;
    return [label isEqualToString:@"表情包"] || [label hasPrefix:@"评论图片"];
}

// v1.28 (item 6): download requests carry an Accept header.
// Douyin's CDN negotiates the image format on Accept: with no
// header it usually returns animated HEIF (BDImage private
// packing) or animated WebP, which ImageIO only ever reads as
// 1 frame. Ask for GIF first when the item may be animated;
// otherwise ask for the CDN's native animated formats.
static NSURLRequest *DHDownloadRequestForURL(NSURL *url, BOOL preferGIF) {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    if (preferGIF) [req setValue:@"image/gif" forHTTPHeaderField:@"Accept"];
    else [req setValue:@"image/heic,image/webp,image/*;q=0.8" forHTTPHeaderField:@"Accept"];
    return [req copy];
}

@implementation DHDownloadHelper

- (NSURLSession *)dhSession {
    if (!dhDownloadSession) {
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.timeoutIntervalForRequest = 60;
        config.timeoutIntervalForResource = 300;
        NSOperationQueue *queue = [[NSOperationQueue alloc] init];
        queue.maxConcurrentOperationCount = 1;
        queue.name = @"com.douyinhelper.download";
        dhDownloadSession = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:queue];
    }
    return dhDownloadSession;
}

// v1.28 (item 6): start the download task for a state, with the
// Accept header its preferGIF flag asks for.
- (void)dhStartDownloadTaskForState:(DHDownloadTaskState *)state {
    NSURL *url = [NSURL URLWithString:state.urlString];
    if (!url) {
        [self dhFinishTaskState:state success:NO reason:@"下载地址无效"];
        return;
    }
    state.task = [[self dhSession] downloadTaskWithRequest:DHDownloadRequestForURL(url, state.preferGIF)];
    [state.task resume];
}

// v1.28 (item 6): one re-download of the SAME url without the GIF
// preference (DYKiller downloadPhoto:preferGIF:NO retry). Used
// when the preferGIF response was not a complete GIF, or the
// preferGIF request itself failed (HTTP >= 400 / network error).
// Same-url retry only — the candidate chain (next URL) is a
// separate mechanism in dhTryNextURLForState / dhFinishTaskState.
- (void)dhRetrySameURLWithoutGIFForState:(DHDownloadTaskState *)state reason:(NSString *)reason {
    if (!state || state.done) return;
    state.preferGIF = NO;
    state.gifRetryAttempted = YES;
    state.bytesWritten = 0;
    state.bytesExpected = -1;
    state.httpStatus = 0;
    state.finishedDownload = NO;
    state.saving = NO;
    state.fileFormat = nil;
    state.contentType = nil;
    state.gifRetried = NO;
    state.stickerWebpPreTried = NO;
    state.contentTypeRetried = NO;
    state.savedAsGIF = NO;
    state.failReason = nil;
    if (state.tmpPath.length) [[NSFileManager defaultManager] removeItemAtPath:state.tmpPath error:nil];
    state.tmpPath = nil;
    DHAppendDownloadProbeLine([NSString stringWithFormat:@"%@ 不带GIF请求重下（%@）", state.label ?: @"", reason ?: @"preferGIF未取到GIF"]);
    [self dhStartDownloadTaskForState:state];
    DHDownloadBatchUpdateCard((DHDownloadBatch *)state.batch);
}

- (void)dhEnqueueDownloadForBatch:(DHDownloadBatch *)batch urlString:(NSString *)urlString isVideo:(BOOL)isVideo label:(NSString *)label {
    [self dhEnqueueDownloadForBatch:batch urlString:urlString isVideo:isVideo label:label musicURL:nil];
}

// v1.15: video downloads may carry a music URL for the audio mix-in.
- (void)dhEnqueueDownloadForBatch:(DHDownloadBatch *)batch urlString:(NSString *)urlString isVideo:(BOOL)isVideo label:(NSString *)label musicURL:(NSString *)musicURL {
    if (!batch || !urlString.length) return;
    @synchronized (batch) {
        NSMutableDictionary *item = [@{@"url": urlString, @"isVideo": @(isVideo), @"label": label ?: (isVideo ? @"视频" : @"图片")} mutableCopy];
        if (musicURL.length) item[@"music"] = musicURL;
        [batch.pending addObject:item];
    }
    [self dhStartNextPendingForBatch:batch];
}

// v1.16 (item 5): enqueue with an ordered candidate-URL chain.
- (void)dhEnqueueDownloadForBatch:(DHDownloadBatch *)batch urls:(NSArray<NSString *> *)urls tags:(NSArray<NSString *> *)tags isVideo:(BOOL)isVideo label:(NSString *)label tag:(NSString *)tag musicURL:(NSString *)musicURL {
    if (!batch || !urls.count) return;
    @synchronized (batch) {
        NSMutableDictionary *item = [@{@"urls": [urls copy], @"tags": tags ?: @[], @"isVideo": @(isVideo), @"label": label ?: (isVideo ? @"视频" : @"图片"), @"tag": tag ?: @""} mutableCopy];
        if (musicURL.length) item[@"music"] = musicURL;
        [batch.pending addObject:item];
    }
    [self dhStartNextPendingForBatch:batch];
}

// v1.16 (item 5): try the next URL of this item's candidate chain;
// reset the per-attempt fields and resume a new task. Bounded by
// urls.count — when the chain is exhausted the caller finishes the
// state as failed.
- (void)dhTryNextURLForState:(DHDownloadTaskState *)state reason:(NSString *)reason {
    state.urlIndex++;
    state.urlString = state.urls[state.urlIndex];
    state.tag = state.urlTags.count > state.urlIndex ? state.urlTags[state.urlIndex] : nil;
    // v1.28 (item 6): each candidate URL gets its own preferGIF
    // attempt — the one-retry budget is per URL, not per item.
    state.preferGIF = DHLabelWantsPreferGIF(state.label, state.isVideo);
    state.gifRetryAttempted = NO;
    state.bytesWritten = 0;
    state.bytesExpected = -1;
    state.httpStatus = 0;
    state.finishedDownload = NO;
    state.saving = NO;
    state.fileFormat = nil;
    state.contentType = nil;
    state.gifRetried = NO;
    state.stickerWebpPreTried = NO;
    state.contentTypeRetried = NO;
    state.savedAsGIF = NO;
    state.failReason = nil;
    if (state.tmpPath.length) [[NSFileManager defaultManager] removeItemAtPath:state.tmpPath error:nil];
    state.tmpPath = nil;
    NSURL *url = [NSURL URLWithString:state.urlString];
    if (!url) {
        [self dhFinishTaskState:state success:NO reason:@"下载地址无效"];
        return;
    }
    DHAppendDownloadProbeLine([NSString stringWithFormat:@"%@ 换候选地址 %ld/%lu（%@），上一个失败：%@",
        state.label ?: @"", (long)state.urlIndex + 1, (unsigned long)state.urls.count, state.tag ?: @"?", reason ?: @"失败"]);
    [self dhStartDownloadTaskForState:state];
    DHDownloadBatchUpdateCard((DHDownloadBatch *)state.batch);
}

- (void)dhStartNextPendingForBatch:(DHDownloadBatch *)batch {
    if (!batch) return;
    @synchronized (batch) {
        NSInteger running = 0;
        for (DHDownloadTaskState *s in batch.tasks) if (s.task && !s.done) running++;
        while (running < 3 && batch.pending.count > 0) {
            NSDictionary *item = batch.pending[0];
            [batch.pending removeObjectAtIndex:0];
            NSString *urlString = item[@"url"];
            NSArray *urls = item[@"urls"];
            if (!urlString && urls.count) urlString = urls[0];
            NSURL *url = [NSURL URLWithString:urlString];
            DHDownloadTaskState *state = [[DHDownloadTaskState alloc] init];
            state.urlString = urlString;
            state.urls = urls ?: (urlString ? @[urlString] : @[]);
            state.urlTags = item[@"tags"] ?: @[];
            state.urlIndex = 0;
            state.tag = item[@"tag"];
            state.isVideo = [item[@"isVideo"] boolValue];
            state.label = item[@"label"];
            // v1.28 (item 6): 表情包和评论图片先向 CDN 要 GIF。
            state.preferGIF = DHLabelWantsPreferGIF(state.label, state.isVideo);
            if (state.preferGIF) dhGIFPreferGIFRequests++;
            state.stickerAnimatedExpected = batch.stickerAnimatedExpected;
            state.musicURL = item[@"music"];
            state.batch = batch;
            [batch.tasks addObject:state];
            if (!url) {
                [self dhFinishTaskState:state success:NO reason:@"下载地址无效"];
                continue;
            }
            [self dhStartDownloadTaskForState:state];
            running++;
        }
    }
    DHDownloadBatchUpdateCard(batch);
}

- (DHDownloadTaskState *)dhStateForTask:(NSURLSessionTask *)task {
    for (DHDownloadBatch *batch in [DHDownloadBatchesSet() copy]) {
        for (DHDownloadTaskState *s in batch.tasks) if (s.task == task) return s;
    }
    return nil;
}


// v1.15 (DYKiller 7b): the downloaded video has no audio track
// and a music URL is known - download the music and mix it in
// (AVMutableComposition + passthrough export), then save the
// merged file. Any failure falls back to saving the video as-is.
- (void)dhMergeAudioForState:(DHDownloadTaskState *)state {
 if (!state.musicURL.length) return;
 NSURL *musicURL = [NSURL URLWithString:state.musicURL];
 if (!musicURL) { [self dhFinishTaskState:state success:NO reason:@"原声地址无效"]; return;}
 NSString *tmpMusic = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID].UUIDString stringByAppendingPathExtension:@"m4a"]];
 NSURLSession *session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]];
 NSURLSessionDownloadTask *task = [session downloadTaskWithURL:musicURL completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
 void (^saveOriginal)(void) = ^{
 dispatch_async(dispatch_get_main_queue(), ^{
 UISaveVideoAtPathToSavedPhotosAlbum(state.tmpPath, self, @selector(video:didFinishSavingWithError:contextInfo:), (void *)CFBridgingRetain(state));
});
};
 if (error ||!location) { saveOriginal(); return;}
 NSError *moveErr = nil;
 [[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:tmpMusic] error:&moveErr];
 if (moveErr) { saveOriginal(); return;}
 AVURLAsset *videoAsset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:state.tmpPath] options:nil];
 AVURLAsset *audioAsset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:tmpMusic] options:nil];
 AVAssetTrack *vTrack = [[videoAsset tracksWithMediaType:AVMediaTypeVideo] firstObject];
 AVAssetTrack *aTrack = [[audioAsset tracksWithMediaType:AVMediaTypeAudio] firstObject];
 if (!vTrack ||!aTrack) { saveOriginal(); return;}
 AVMutableComposition *comp = [AVMutableComposition composition];
 NSError *err = nil;
 AVMutableCompositionTrack *compV = [comp addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
 [compV insertTimeRange:CMTimeRangeMake(kCMTimeZero, videoAsset.duration) ofTrack:vTrack atTime:kCMTimeZero error:&err];
 AVMutableCompositionTrack *compA = [comp addMutableTrackWithMediaType:AVMediaTypeAudio preferredTrackID:kCMPersistentTrackID_Invalid];
 CMTime audioLen = CMTimeMinimum(videoAsset.duration, audioAsset.duration);
 [compA insertTimeRange:CMTimeRangeMake(kCMTimeZero, audioLen) ofTrack:aTrack atTime:kCMTimeZero error:&err];
 NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID].UUIDString stringByAppendingPathExtension:@"mov"]];
 AVAssetExportSession *exporter = [AVAssetExportSession exportSessionWithAsset:comp presetName:AVAssetExportPresetPassthrough];
 exporter.outputURL = [NSURL fileURLWithPath:outPath];
 exporter.outputFileType = AVFileTypeQuickTimeMovie;
 [exporter exportAsynchronouslyWithCompletionHandler:^{
 if (exporter.status == AVAssetExportSessionStatusCompleted && [[NSFileManager defaultManager] fileExistsAtPath:outPath]) {
 dispatch_async(dispatch_get_main_queue(), ^{
 UISaveVideoAtPathToSavedPhotosAlbum(outPath, self, @selector(video:didFinishSavingWithError:contextInfo:), (void *)CFBridgingRetain(state));
});
} else {
 saveOriginal();
}
}];
}];
 [task resume];
}

- (void)dhFinishTaskState:(DHDownloadTaskState *)state success:(BOOL)success reason:(NSString *)reason {
    DHDownloadBatch *batch = (DHDownloadBatch *)state.batch;
    if (!batch) return;
    // v1.16 (item 5): candidate fallback chain — on failure, try the
    // next URL before counting this item as failed. Not for cancelled
    // items, not for Live Photo pairs (their retry lives in
    // task:didCompleteWithError:), not for permission denials.
    if (!success && !state.cancelled && !batch.isLivePhotoPair && state.urlIndex + 1 < (NSInteger)state.urls.count
        && !(reason && [reason containsString:@"相册权限"])) {
        [self dhTryNextURLForState:state reason:reason];
        return;
    }
    @synchronized (batch) {
        if (state.done) return;
        state.done = YES;
        state.failReason = reason;
        batch.completedCount++;
        if (state.cancelled) {
            batch.cancelledCount++;
        } else if (success) {
            batch.succeededCount++;
        } else {
            state.failed = YES;
            batch.failedCount++;
        }
        if (!success && state.tmpPath.length) [[NSFileManager defaultManager] removeItemAtPath:state.tmpPath error:nil];
    }
    NSString *line = [NSString stringWithFormat:@"%@ awemeId=%@ 来源=%@ 地址来源=%@ 尝试=%ld/%lu url=%@ http=%ld 字节=%lld 格式=%@ ct=%@ 结果=%@",
        state.label ?: @"", dhLastDownloadAwemeID ?: @"?", dhAwemeSourceProbe ?: @"?", state.tag ?: @"?",
        (long)state.urlIndex + 1, (unsigned long)MAX(state.urls.count, 1),
        DHURLHostHint(state.urlString), (long)state.httpStatus, (long long)state.bytesWritten, state.fileFormat ?: @"?", state.contentType ?: @"?",
        state.cancelled ? @"已取消" : (success ? @"已保存到相册" : (reason ?: @"失败"))];
    DHAppendDownloadProbeLine(line);
    if (!success && reason && [reason containsString:@"相册权限"]) DHShowToast(@"请在系统设置里允许抖音访问相册后重试");
    [self dhStartNextPendingForBatch:batch];
    DHDownloadBatchUpdateCard(batch);
    if (batch.completedCount >= batch.totalCount) DHDownloadBatchFinishCard(batch);
    // v1.37 (item ③): one-shot batch completion (sticker chain
    // fallback to the in-memory frame rebuild). Fires only when
    // the batch is done — failures with more candidates left
    // return early above via dhTryNextURLForState.
    if (batch.completedCount >= batch.totalCount && batch.completion) {
        void (^cb)(BOOL, NSString *) = batch.completion;
        batch.completion = nil;
        BOOL ok = batch.failedCount == 0 && batch.cancelledCount == 0 && batch.succeededCount > 0;
        NSString *rsn = nil;
        for (DHDownloadTaskState *s in batch.tasks) if (s.failed && s.failReason.length) { rsn = s.failReason; break; }
        dispatch_async(dispatch_get_main_queue(), ^{ cb(ok, rsn); });
    }
}

- (void)dhSaveFileForState:(DHDownloadTaskState *)state {
    if (!state || state.done) return;
    DHDownloadBatch *batch = (DHDownloadBatch *)state.batch;
    if (DHPhotoPermissionDenied()) {
        [self dhFinishTaskState:state success:NO reason:@"相册权限被拒"];
        return;
    }
    if ([PHPhotoLibrary authorizationStatus] == PHAuthorizationStatusNotDetermined && !state.permissionRequested) {
        state.permissionRequested = YES;
        DHEnsurePhotoPermission(^(BOOL granted) {
            if (granted) [self dhSaveFileForState:state];
            else [self dhFinishTaskState:state success:NO reason:@"相册权限被拒"];
        });
        return;
    }
    state.saving = YES;
    if (batch) {
        BOOL allDownloaded = YES;
        for (DHDownloadTaskState *s in batch.tasks) if (!s.finishedDownload && !s.done) allDownloaded = NO;
        if (allDownloaded) DHDownloadBatchSetSavingPhase(batch);
    }
    if (state.isVideo) {
        // v1.15 (DYKiller 7b): codec precheck — Photos cannot decode
        // bytevc2 etc.; fail with a readable reason instead of a
        // bare PH error after the fact.
        NSString *codec = DHVideoFileCodecName(state.tmpPath);
        if (codec.length && ![codec isEqualToString:@"avc1"] && ![codec isEqualToString:@"hvc1"] && ![codec isEqualToString:@"hev1"]) {
            [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"视频编码 %@ 相册不支持", codec]];
            return;
        }
        // v1.15 (DYKiller 7b): no audio track + music URL -> mix the
        // music in before saving, so the saved video has sound.
        if (state.musicURL.length && DHVideoAudioMixEnabled() && !DHVideoFileHasAudio(state.tmpPath)) {
            [self dhMergeAudioForState:state];
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            UISaveVideoAtPathToSavedPhotosAlbum(state.tmpPath, self, @selector(video:didFinishSavingWithError:contextInfo:), (void *)CFBridgingRetain(state));
        });
        return;
    }
    // v1.28 (item 6): GIF-first save. The old gate was
    // label == @"表情包", so comment images went straight to the
    // file-URL save without ever looking at the frame count, and
    // an animated HEIF/WebP landed as a single first frame. Both
    // gates below are frame-count based, for every image label:
    // (1) preferGIF validation — only a real, complete GIF
    // (DHGIFDataIsValid, DYKiller DKMediaGIFValid) counts as the
    // preferGIF answer; animated-but-not-GIF gets ONE same-URL
    // re-download with preferGIF=NO, then local conversion.
    // (2) pre-transcode — any image with > 1 frame in ANY decoder
    // (ImageIO / YY / BDImageDecoderHeic) is rebuilt into a GIF
    // before the direct save. HEIF frames are judged by the HEIC
    // decoder too — ImageIO reports 1 for animated HEIF and
    // would misjudge it static; the decode itself goes through
    // BDImageDecoderHeic first (see DHTrySaveImageDataTranscoded).
    if (!state.isVideo && !state.stickerWebpPreTried) {
        NSData *preData = [NSData dataWithContentsOfFile:state.tmpPath];
        NSString *preFmt = preData ? DHNormalizeImageFormat(DHFileFormatAtPath(state.tmpPath)) : nil;
        // v1.38: the sniff can still return nil (an ftyp brand
        // outside the table, or a truncated head). Fill preFmt
        // from the HTTP Content-Type first (image/heif -> heic),
        // then from the download's own extension fallback, so
        // the whole GIF pipeline below is not skipped on a nil
        // sniff — that skip is what stored animated HEIF as a
        // static image with "已保存到相册".
        NSString *preFmtSource = nil;
        if (!preFmt.length && preData.length) {
            NSString *ctExt = DHExtensionForMIMEType(state.contentType);
            if (ctExt.length) { preFmt = DHNormalizeImageFormat(ctExt); preFmtSource = @"ct"; }
            else if (state.fileFormat.length) { preFmt = DHNormalizeImageFormat(state.fileFormat); preFmtSource = @"ext"; }
        }
        if (preData.length && preFmt.length) {
            NSUInteger ioFrames = 0, yyFrames = 0, heicFrames = 0;
            DHAnimatedFrameCountsForData(preData, &ioFrames, &yyFrames, &heicFrames);
            NSUInteger bestFrames = MAX(MAX(ioFrames, yyFrames), heicFrames);
            // Frame-count misjudgment: ImageIO says 1 while
            // another decoder sees the animation.
            if (ioFrames <= 1 && (yyFrames > 1 || heicFrames > 1)) dhGIFMisjudgedFrames++;
            NSString *frameProbe = [NSString stringWithFormat:@"%@ %@ %lld字节 帧数 ImageIO=%lu YY=%lu HEIF=%lu hex32=%@%@", state.label ?: @"图片", preFmt, (long long)preData.length, (unsigned long)ioFrames, (unsigned long)yyFrames, (unsigned long)heicFrames, DHHexHeadStringN(preData, 32), preFmtSource ? [NSString stringWithFormat:@"（preFmt由%@补）", preFmtSource] : @""];
            if ([state.label isEqualToString:@"表情包"]) dhStickerProbe = frameProbe;
            else dhImageSaveProbe = frameProbe;
            // (1) preferGIF validation.
            if (state.preferGIF && !state.gifRetryAttempted) {
                if (DHGIFDataIsValid(preData)) {
                    // Real GIF from the CDN: store the bytes
                    // verbatim through the verified GIF path
                    // (com.compuserve.gif + album UTI check).
                    state.saving = NO;
                    __weak typeof(self) weakSelf = self;
                    DHSaveGIFDataToPhotosVerified(preData, [NSString stringWithFormat:@"%@ 网络GIF原样入库", state.label ?: @"图片"], ^(BOOL vSuccess, BOOL verifiedGIF, NSString *detail) {
                        typeof(self) strongSelf = weakSelf;
                        if (!strongSelf) return;
                        if (vSuccess) {
                            dhGIFDirectCount++;
                            state.savedAsGIF = verifiedGIF;
                            [strongSelf dhFinishTaskState:state success:YES reason:detail];
                        } else {
                            // Verified save failed: fall back to
                            // the direct file save below. Mark the
                            // retry as used so this branch cannot
                            // run again on the re-entry.
                            state.gifRetryAttempted = YES;
                            state.saving = NO;
                            [strongSelf dhSaveFileForState:state];
                        }
                    });
                    return;
                }
                // v1.30 (item c): preferGIF got non-GIF bytes —
                // retry WITHOUT the GIF preference. A non-GIF
                // preferGIF answer must never be stored as-is; the
                // retry re-enters with preferGIF=NO and the
                // pre-transcode gate below decides static vs
                // animated.
                // v1.38 (item ④): this CDN ignores
                // Accept: image/gif, so the retry would return the
                // same HEIF. When the answer is already HEIF (ct
                // or sniff), skip the wasted re-download and fall
                // through to the pre-transcode gate in this pass.
                BOOL heifAlready = [preFmt isEqualToString:@"heic"] ||
                    [[state.contentType lowercaseString] isEqualToString:@"image/heif"] ||
                    [[state.contentType lowercaseString] isEqualToString:@"image/heic"];
                if (heifAlready) {
                    state.gifRetryAttempted = YES;
                    DHAppendDownloadProbeLine([NSString stringWithFormat:@"%@ preferGIF已是HEIF（格式=%@ ct=%@），跳过重下直接走预转码", state.label ?: @"", preFmt, state.contentType ?: @"?"]);
                } else {
                    dhGIFRetryCount++;
                    state.saving = NO;
                    [self dhRetrySameURLWithoutGIFForState:state reason:[NSString stringWithFormat:@"preferGIF返回的不是完整GIF（格式=%@ 帧数 ImageIO=%lu YY=%lu HEIF=%lu），改不带GIF请求重下", preFmt, (unsigned long)ioFrames, (unsigned long)yyFrames, (unsigned long)heicFrames]];
                    return;
                }
            }
            // Sticker chain only: a 1-frame first candidate must
            // not be stored while an animated one may still be in
            // the chain (v1.18). Comment images are one image per
            // item, so this never advances them.
            if ([state.label isEqualToString:@"表情包"] && bestFrames <= 1 && state.urlIndex + 1 < (NSInteger)state.urls.count) {
                dhStickerProbe = [frameProbe stringByAppendingFormat:@" 原文件只有 1 帧，换下一个候选 %ld/%lu", (long)state.urlIndex + 2, (unsigned long)state.urls.count];
                state.saving = NO;
                [self dhTryNextURLForState:state reason:@"原文件只有 1 帧"];
                return;
            }
            // v1.37 (item ③): animated sticker chain — every
            // animated candidate decoded to ≤1 frame. Do not store
            // the last one as a static image; fail so the caller
            // falls back to the in-memory frame rebuild, and the
            // user sees "没拿到动图" instead of a false success.
            if ([state.label isEqualToString:@"表情包"] && state.stickerAnimatedExpected && bestFrames <= 1 && state.urlIndex + 1 >= (NSInteger)state.urls.count) {
                dhStickerProbe = [frameProbe stringByAppendingString:@" 动画候选全部只有 1 帧，没拿到动图"];
                state.saving = NO;
                [self dhFinishTaskState:state success:NO reason:@"没拿到动图"];
                return;
            }
            // (2) pre-transcode for any animated image. A valid
            // GIF skips the rebuild (it is already a GIF).
            if (bestFrames > 1 && !([preFmt isEqualToString:@"gif"] && DHGIFDataIsValid(preData))) {
                state.stickerWebpPreTried = YES;
                __block NSString *preNote = nil;
                __weak typeof(self) weakSelf = self;
                BOOL tookOver = DHTrySaveImageDataTranscoded(preData, preFmt, state.stickerAnimatedExpected, &preNote, ^(BOOL ok, NSString *reason) {
                    typeof(self) strongSelf = weakSelf;
                    if (!strongSelf) return;
                    if (ok) {
                        // v1.13: only a real GIF rebuild counts
                        // as GIF — a 1-frame original lands as
                        // JPEG and must not be reported as "→GIF".
                        BOOL isGIF = [reason containsString:@"动图"];
                        BOOL isRaw = [reason containsString:@"原格式"];
                        state.savedAsGIF = isGIF;
                        if (isGIF) dhGIFRebuiltCount++;
                        NSString *p = [NSString stringWithFormat:@"%@ %@→%@ %@", state.label ?: @"图片", preFmt, isGIF ? @"GIF" : (isRaw ? @"原格式" : @"静态图（仅1帧，转不成GIF）"), reason ?: @"已保存"];
                        if ([state.label isEqualToString:@"表情包"]) dhStickerProbe = p;
                        else dhImageSaveProbe = p;
                        [strongSelf dhFinishTaskState:state success:YES reason:reason];
                    } else {
                        // Nothing decoded it: fall through to the
                        // direct save (may still store the
                        // original, or fail with the full probe
                        // in the fallback below).
                        NSString *p = [NSString stringWithFormat:@"%@ %@预转码失败 %@，改直存原文件", state.label ?: @"图片", preFmt, reason ?: (preNote ?: @"?")];
                        if ([state.label isEqualToString:@"表情包"]) dhStickerProbe = p;
                        else dhImageSaveProbe = p;
                        state.saving = NO;
                        [strongSelf dhSaveFileForState:state];
                    }
                });
                if (tookOver) return;
                // Not taken over (undecodable): fall through to
                // the direct save below; the fallback records
                // the chain.
                NSString *p = [NSString stringWithFormat:@"%@ %@预转码未接管 %@，改直存原文件", state.label ?: @"图片", preFmt, preNote ?: @"?"];
                if ([state.label isEqualToString:@"表情包"]) dhStickerProbe = p;
                else dhImageSaveProbe = p;
            }
        }
    }
    // The old range also held the direct-save performChanges open
    // (its close lives far below); it is restored here so the
    // replacement keeps the file brace-balanced.
    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
        PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];

        [req addResourceWithType:PHAssetResourceTypePhoto fileURL:[NSURL fileURLWithPath:state.tmpPath] options:nil];
    } completionHandler:^(BOOL success, NSError *phError) {
        if (success) {
            [[NSFileManager defaultManager] removeItemAtPath:state.tmpPath error:nil];
            [self dhFinishTaskState:state success:YES reason:nil];
        } else {
            // v1.11: PhotoKit rejected the file-resource save.
            // Record the FULL chain (URL head, HTTP status, bytes,
            // sniffed format, PH error code + description) so the
            // next "保存失败" can be told apart: download failure
            // vs. unsupported format vs. Photos rejection. Then
            // recover in order: GIF retry (v1.8) -> ImageIO
            // transcode (animated -> rebuilt GIF, single frame ->
            // JPEG) -> UIImage single-frame fallback -> one precise
            // failure reason. A GIF retry re-runs dhSaveFileForState.
            NSData *data = [NSData dataWithContentsOfFile:state.tmpPath];
            NSString *fmt = data ? DHFileFormatAtPath(state.tmpPath) : nil;
            long long fileBytes = 0;
            if (state.tmpPath.length) {
                NSNumber *sz = [[NSFileManager defaultManager] attributesOfItemAtPath:state.tmpPath error:nil][NSFileSize];
                fileBytes = [sz longLongValue];
            }
            NSString *urlHead = state.urlString.length > 40 ? [state.urlString substringToIndex:40] : (state.urlString ?: @"?");
            NSString *imageIODiag = DHImageIODiagString(data);
            // v1.12: a bare "格式=?" tells the next failure nothing.
            // Record the first 16 bytes as hex and the HTTP
            // Content-Type (v1.9 case: 48539 bytes, format=?, code
            // 3302 — hex + Content-Type is what identifies whether
            // the bytes are AVIF, an error page, or truncated), and
            // the FULL PH error description (localizedDescription
            // for 3302 is just "未能完成操作").
            NSString *fullErr = phError.description ?: phError.localizedDescription ?: @"?";
            if (fullErr.length > 300) fullErr = [[fullErr substringToIndex:300] stringByAppendingString:@"…"];
            // v1.13: 64-byte hex (a truncated file shows in the
            // head), the ImageIO verdict, and the expected byte
            // count (state.bytesExpected, -1 when unknown) so a
            // truncated download can be told from a complete file
            // ImageIO refuses.
            dhImageSaveProbe = [NSString stringWithFormat:@"图片保存 url=%@ http=%ld 字节=%lld 期望=%lld 格式=%@ ct=%@ hex64=%@ 直存失败 code=%ld %@ %@",
                urlHead, (long)state.httpStatus, fileBytes, (long long)state.bytesExpected, fmt ?: @"?", state.contentType ?: @"?", DHHexHeadStringN(data, 64),
                (long)phError.code, fullErr, imageIODiag];
            if ([fmt isEqualToString:@"gif"] && !state.gifRetried) {
                state.gifRetried = YES;
                state.saving = NO;
                NSString *gifPath = [[state.tmpPath stringByDeletingPathExtension] stringByAppendingPathExtension:@"gif"];
                NSError *copyErr = nil;
                [[NSFileManager defaultManager] removeItemAtPath:gifPath error:nil];
                if ([[NSFileManager defaultManager] copyItemAtPath:state.tmpPath toPath:gifPath error:&copyErr]) {
                    dhStickerProbe = [NSString stringWithFormat:@"表情包 格式=gif 大小=%lld字节 相册拒收原文件，已按.gif重试", (long long)data.length];
                    state.tmpPath = gifPath;
                    [self dhSaveFileForState:state];
                    return;
                }
            }
            if (data.length) {
                __weak typeof(self) weakSelf = self;
                __block NSString *decodeNote = nil;
                BOOL tookOver = DHTrySaveImageDataTranscoded(data, fmt, state.stickerAnimatedExpected, &decodeNote, ^(BOOL ok, NSString *reason) {
                    typeof(self) strongSelf = weakSelf;
                    if (!strongSelf) return;
                    if (ok) {
                        [strongSelf dhFinishTaskState:state success:YES reason:reason];
                    } else {
                        // Transcode took over but the save failed:
                        // Content-Type extension retry, then the
                        // single decoded frame, then one precise
                        // reason (see dhImageSaveFallbackAfterTranscode).
                        [strongSelf dhImageSaveFallbackAfterTranscode:state data:data fmt:fmt phError:phError transcodeReason:reason decodeNote:[NSString stringWithFormat:@"%@；%@", decodeNote ?: @"无解码记录", imageIODiag]];
                    }
                });
                if (tookOver) return;
                // Transcode did not take over (nothing decoded the
                // bytes): same chain, synchronously.
                [self dhImageSaveFallbackAfterTranscode:state data:data fmt:fmt phError:phError transcodeReason:nil decodeNote:[NSString stringWithFormat:@"%@；%@", decodeNote ?: @"无解码记录", imageIODiag]];
                return;
            }
            [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"存相册失败（格式=%@ ct=%@ hex=%@ code=%ld %@；下载到 0 字节）", fmt ?: @"?", state.contentType ?: @"?", DHHexHeadString(data), (long)phError.code, phError.localizedDescription ?: @"?"]];
        }
    }];
}

// v1.12: what runs after the transcode could not save the image —
// either it took over and the save failed (transcodeReason set) or
// nothing decoded the bytes at all (transcodeReason nil,
// decodeNote names the cause). Order: (1) Content-Type extension
// retry — a file with no (or a wrong) extension is what
// PHPhotosError 3302 often means, because Photos cannot tell what
// the bytes are; when the HTTP Content-Type names an image type,
// rename to that extension and retry the direct save once;
// (2) single decoded frame; (3) one precise failure reason with
// hex head and Content-Type, so the next report can be told apart
// without guessing.
- (void)dhImageSaveFallbackAfterTranscode:(DHDownloadTaskState *)state data:(NSData *)data fmt:(NSString *)fmt phError:(NSError *)phError transcodeReason:(NSString *)transcodeReason decodeNote:(NSString *)decodeNote {
    if (!state) return;
    NSString *ctExt = DHExtensionForMIMEType(state.contentType);
    if (ctExt.length && !state.contentTypeRetried) {
        NSString *curExt = state.tmpPath.pathExtension.lowercaseString;
        if (![curExt isEqualToString:ctExt]) {
            state.contentTypeRetried = YES;
            NSString *retryPath = [[state.tmpPath stringByDeletingPathExtension] stringByAppendingPathExtension:ctExt];
            NSError *copyErr = nil;
            [[NSFileManager defaultManager] removeItemAtPath:retryPath error:nil];
            if ([[NSFileManager defaultManager] copyItemAtPath:state.tmpPath toPath:retryPath error:&copyErr]) {
                dhImageSaveProbe = [dhImageSaveProbe stringByAppendingFormat:@" 按Content-Type %@改扩展名.%@重试", state.contentType, ctExt];
                state.tmpPath = retryPath;
                state.saving = NO;
                [self dhSaveFileForState:state];
                return;
            }
        }
    }
    // v1.37 (item ③): an animated sticker chain that got here
    // has already failed every decode — do not store a single
    // frame as a static image; fail so the caller falls back to
    // the in-memory frame rebuild ("没拿到动图").
    if ([state.label isEqualToString:@"表情包"] && state.stickerAnimatedExpected) {
        [self dhFinishTaskState:state success:NO reason:@"没拿到动图"];
        return;
    }
    UIImage *img = data ? [UIImage imageWithData:data] : nil;
    if (img) {
        UIImageWriteToSavedPhotosAlbum(img, self, @selector(image:didFinishSavingWithError:contextInfo:), (void *)CFBridgingRetain(state));
    } else {
        // v1.13: last resort — the image already on screen. The
        // downloaded bytes decode to nothing (the 09:58:16 UTC
        // AVIF: ImageIO 0 frames, YYImageDecoder 0 frames), but the
        // album page's UIImageView already holds a decoded image.
        [self dhTrySaveDisplayedImageForState:state data:data fmt:fmt phError:phError transcodeReason:transcodeReason decodeNote:decodeNote];
    }
}

// v1.13: last resort for an image whose downloaded bytes decode to
// nothing — save the image already displayed on screen as JPEG.
// Runs on the main queue (it walks the view hierarchy). Either
// finishes the task with success, or with one precise reason that
// includes the decode chain, so the next report can tell a
// truncated download from an undecodable-but-complete file.
- (void)dhTrySaveDisplayedImageForState:(DHDownloadTaskState *)state data:(NSData *)data fmt:(NSString *)fmt phError:(NSError *)phError transcodeReason:(NSString *)transcodeReason decodeNote:(NSString *)decodeNote {
    if (!state) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *info = nil;
        UIImage *displayed = DHLargestDisplayedImage(&info);
        if (!displayed) {
            dhImageSaveProbe = [dhImageSaveProbe stringByAppendingFormat:@" 屏幕取图兜底=%@", info ?: @"?"];
            [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"存相册失败（格式=%@ ct=%@ hex=%@ code=%ld %@；解码：%@；%@；屏幕取图：%@）", fmt ?: @"?", state.contentType ?: @"?", DHHexHeadString(data), (long)phError.code, phError.localizedDescription ?: @"?", decodeNote ?: @"无解码记录", transcodeReason ?: @"转码未接管", info ?: @"?"]];
            return;
        }
        NSData *jpgData = UIImageJPEGRepresentation(displayed, 0.92);
        if (!jpgData.length) {
            [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"存相册失败（格式=%@；解码：%@；屏幕取图：%@ 但转JPEG失败）", fmt ?: @"?", decodeNote ?: @"无解码记录", info ?: @"?"]];
            return;
        }
        __weak typeof(self) weakSelf = self;
        DHSaveRawDataToPhotosQuiet(jpgData, @"public.jpeg", ^(BOOL success, NSError *error) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (success) {
                dhImageSaveProbe = [dhImageSaveProbe stringByAppendingFormat:@" 屏幕取图兜底=已保存（%@，JPEG %lld字节）", info ?: @"?", (long long)jpgData.length];
                [strongSelf dhFinishTaskState:state success:YES reason:@"已按JPEG保存（原文件解不出，用屏幕上已显示的图）"];
            } else {
                [strongSelf dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"存相册失败（格式=%@；解码：%@；屏幕取图：%@，入库失败 code=%ld）", fmt ?: @"?", decodeNote ?: @"无解码记录", info ?: @"?", (long)error.code]];
            }
        });
    });
}

- (void)dhMaybeSynthesizeLivePhotoForBatch:(DHDownloadBatch *)batch {
    if (!batch || batch.livePhotoSynthesizing) return;
    @synchronized (batch) {
        for (DHDownloadTaskState *s in batch.tasks) {
            if (s.failed || s.cancelled) {
                for (DHDownloadTaskState *t in batch.tasks) {
                    if (!t.done) [self dhFinishTaskState:t success:NO reason:@"实况下载失败"];
                }
                return;
            }
            if (!s.finishedDownload) return;
        }
        if (batch.tasks.count < 2) return;
        batch.livePhotoSynthesizing = YES;
    }
    DHDownloadBatchSetSavingPhase(batch);
    DHDownloadTaskState *imgState = nil;
    DHDownloadTaskState *vidState = nil;
    for (DHDownloadTaskState *s in batch.tasks) {
        if (s.isVideo && !vidState) vidState = s;
        else if (!s.isVideo && !imgState) imgState = s;
    }
    if (!imgState || !vidState) {
        for (DHDownloadTaskState *t in batch.tasks) {
            if (!t.done) [self dhFinishTaskState:t success:NO reason:@"实况配对缺失"];
        }
        return;
    }
    DHSaveLivePhotoPair(imgState.tmpPath, vidState.tmpPath, ^(BOOL ok, NSString *reason) {
        dhLivePhotoProbe = [NSString stringWithFormat:@"实况合成 结果=%@ %@", ok ? @"成功" : @"失败", reason ?: @""];
        [self dhFinishTaskState:imgState success:ok reason:reason];
        [self dhFinishTaskState:vidState success:ok reason:reason];
    });
}

// ---------- NSURLSessionDownloadDelegate ----------
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)totalBytesWritten totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    DHDownloadTaskState *state = [self dhStateForTask:downloadTask];
    if (!state) return;
    state.bytesWritten = totalBytesWritten;
    state.bytesExpected = totalBytesExpectedToWrite;
    DHDownloadBatch *batch = (DHDownloadBatch *)state.batch;
    if (batch) DHDownloadBatchUpdateCard(batch);
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)downloadTask didFinishDownloadingToURL:(NSURL *)location {
    DHDownloadTaskState *state = [self dhStateForTask:downloadTask];
    if (!state || state.done) return;
    DHDownloadBatch *batch = (DHDownloadBatch *)state.batch;
    NSInteger status = 0;
    if ([downloadTask.response isKindOfClass:[NSHTTPURLResponse class]]) status = [(NSHTTPURLResponse *)downloadTask.response statusCode];
    state.httpStatus = status;
    if (status >= 400) {
        // v1.28 (item 6): a preferGIF request the CDN rejects
        // (e.g. 406) is not a failed save — re-download once
        // without the GIF preference.
        if (!state.isVideo && state.preferGIF && !state.gifRetryAttempted) {
            dhGIFRetryCount++;
            [self dhRetrySameURLWithoutGIFForState:state reason:[NSString stringWithFormat:@"preferGIF请求 HTTP %ld，改不带GIF请求重下", (long)status]];
            return;
        }
        [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"HTTP %ld", (long)status]];
        return;
    }
    NSString *ext = state.isVideo ? @"mp4" : (downloadTask.originalRequest.URL.pathExtension.length ? downloadTask.originalRequest.URL.pathExtension : @"jpg");
    // v1.14 (DY778 DY778ArchiveDownload): sanitise the temp-file
    // extension the DY778 way — alphanumeric, at most 8 chars,
    // otherwise the default. (A URL pathExtension of "image" or a
    // junk suffix used to survive into the temp name; the sniff
    // rename below still corrects the real format afterwards.)
    if (ext.length > 8 || [ext rangeOfCharacterFromSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]].location != NSNotFound) {
        ext = state.isVideo ? @"mp4" : @"jpg";
    }
    NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"douyinhelper_%@.%@", [[NSProcessInfo processInfo] globallyUniqueString], ext]];
    NSError *moveError = nil;
    [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
    if (![[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:tmpPath] error:&moveError]) {
        [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"移临时文件失败 %@", moveError.localizedDescription]];
        return;
    }
    // v1.14 (DY778 DY778ArchiveDownload): protect the temp file the
    // same way (NSFileProtectionCompleteUntilFirstUserAuthentication)
    // so it stays readable while the app is backgrounded during
    // the Photos save. Best-effort — a failure here must not fail
    // the save.
    [[NSFileManager defaultManager] setAttributes:@{NSFileProtectionKey: NSFileProtectionCompleteUntilFirstUserAuthentication} ofItemAtPath:tmpPath error:nil];
    // v1.12: keep the HTTP Content-Type — when the magic-byte sniff
    // says "?" the server's own answer is the next best evidence
    // (and the extension to retry the save with).
    if ([downloadTask.response isKindOfClass:[NSHTTPURLResponse class]]) {
        state.contentType = [(NSHTTPURLResponse *)downloadTask.response MIMEType];
    }
    // v1.8: sniff the real format from magic bytes and rename the
    // temp file to match. Sticker/image URLs often carry no usable
    // extension, and a GIF named ".jpg" is stored as a static image.
    if (!state.isVideo) {
        NSString *sniffed = DHFileFormatAtPath(tmpPath);
        state.fileFormat = sniffed ?: ext;
        if (sniffed.length && ![sniffed isEqualToString:ext]) {
            NSString *fixed = [[tmpPath stringByDeletingPathExtension] stringByAppendingPathExtension:sniffed];
            if ([[NSFileManager defaultManager] moveItemAtPath:tmpPath toPath:fixed error:nil]) tmpPath = fixed;
        }
    } else {
        state.fileFormat = @"mp4";
    }
    state.tmpPath = tmpPath;
    state.finishedDownload = YES;
    if (batch && batch.isLivePhotoPair) {
        [self dhMaybeSynthesizeLivePhotoForBatch:batch];
        return;
    }
    [self dhSaveFileForState:state];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    DHDownloadTaskState *state = [self dhStateForTask:task];
    if (!state || state.done) return;
    DHDownloadBatch *batch = (DHDownloadBatch *)state.batch;
    if (!error) {
        // Download finished; didFinishDownloadingToURL already ran
        // and the save phase owns completion from here.
        if (state.finishedDownload) return;
        [self dhFinishTaskState:state success:NO reason:@"下载未完成"];
        return;
    }
    if (error.code == NSURLErrorCancelled) {
        state.cancelled = YES;
        [self dhFinishTaskState:state success:NO reason:nil];
        return;
    }
    if (batch && batch.isLivePhotoPair) {
        // v1.16 (item 5): try the failed side's next candidate URL
        // first; only when the chain is exhausted does the pair fail.
        if (!state.cancelled && state.urlIndex + 1 < (NSInteger)state.urls.count) {
            [self dhTryNextURLForState:state reason:error.localizedDescription];
            return;
        }
        // One side of a pair failed: the whole pair fails.
        for (DHDownloadTaskState *t in batch.tasks) {
            if (!t.done) {
                if (t == state) [self dhFinishTaskState:t success:NO reason:error.localizedDescription];
                else [self dhFinishTaskState:t success:NO reason:@"实况下载失败"];
            }
        }
        return;
    }
    // v1.28 (item 6): a preferGIF request that fails on the
    // network is not a failed save either — one re-download
    // without it.
    if (!state.isVideo && state.preferGIF && !state.gifRetryAttempted) {
        dhGIFRetryCount++;
        [self dhRetrySameURLWithoutGIFForState:state reason:[NSString stringWithFormat:@"preferGIF请求失败 %@，改不带GIF请求重下", error.localizedDescription ?: @"?"]];
        return;
    }
    [self dhFinishTaskState:state success:NO reason:error.localizedDescription];
}

// ---------- progress card actions ----------
- (void)progressCardPanned:(UIPanGestureRecognizer *)pan {
    UIView *card = pan.view;
    if (!card || !card.superview) return;
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [pan translationInView:card.superview];
        CGPoint c = card.center;
        c.x += t.x;
        c.y += t.y;
        CGSize s = card.superview.bounds.size;
        c.x = MAX(card.bounds.size.width / 2, MIN(s.width - card.bounds.size.width / 2, c.x));
        c.y = MAX(card.bounds.size.height / 2, MIN(s.height - card.bounds.size.height / 2, c.y));
        card.center = c;
        [pan setTranslation:CGPointZero inView:card.superview];
    }
}

// v1.7: tap the capsule to dismiss it (no buttons in the capsule).
// The download keeps running in the background; the finish state
// is recorded in the diagnosis probe.
- (void)progressCardTapped:(UITapGestureRecognizer *)tap {
    UIView *card = tap.view;
    DHDownloadBatch *batch = card ? objc_getAssociatedObject(card, &kDHDownloadBatchKey) : nil;
    if (batch) DHDownloadBatchRemoveCard(batch);
}

// ---------- save callbacks (contextInfo carries the retained task state) ----------
- (void)video:(NSString *)videoPath didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    DHDownloadTaskState *state = (__bridge_transfer DHDownloadTaskState *)contextInfo;
    if (!state) {
        if (error) DHShowToast(@"保存到相册失败");
        else DHShowToast(@"已保存到相册");
        return;
    }
    if (error) {
        [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"存相册失败 %@", error.localizedDescription]];
    } else {
        [[NSFileManager defaultManager] removeItemAtPath:videoPath error:nil];
        [self dhFinishTaskState:state success:YES reason:nil];
    }
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    DHDownloadTaskState *state = (__bridge_transfer DHDownloadTaskState *)contextInfo;
    if (!state) return;
    if (error) {
        [self dhFinishTaskState:state success:NO reason:[NSString stringWithFormat:@"存相册失败 %@", error.localizedDescription]];
    } else {
        [[NSFileManager defaultManager] removeItemAtPath:state.tmpPath error:nil];
        [self dhFinishTaskState:state success:YES reason:@"已按解码图片保存（原格式相册不接受）"];
    }
}

- (void)downloadAweme:(id)aweme fromViewController:(UIViewController *)fromVC {
    // v1.9: VIDEO FIRST, album second — both read from THIS one
    // aweme (the one DHCurrentAweme validated). The old album-first
    // test (type==68 or video==nil + album) misjudged in both
    // directions: a normal video resolved to a stale aweme fell
    // through to "没有可下载的视频", and a video could be called
    // "不是图文" by the other branch in the same gesture. Now:
    // video has any URL -> download the video; else album
    // non-empty -> save the current image; else ONE precise
    // reason, never two contradictory toasts.
    if (!aweme) {
        dhHomeSaveProbe = @"视频 aweme=nil 结果=拿不到当前视频";
        dhDownloadBranchProbe = @"分支=失败（aweme=nil）";
        DHShowToast(@"拿不到当前视频，请重试一次");
        return;
    }
    DHDownloadResolveProbe(aweme, dhAwemeSourceProbe ?: @"downloadAweme:");
    id video = DHValueForKeySafe(aweme, @"video");
    // v1.10: ALBUM FIRST — strict list only. A video aweme's loose
    // `images` list can be non-empty, so "有图就是图文" is only
    // decided on _albumImages / albumImages (DYYY gates image
    // content on awemeType==68 + albumImages the same way).
    NSArray *strictAlbum = DHStrictAlbumImagesOfAweme(aweme);
    if (strictAlbum.count) {
        dhDownloadBranchProbe = [NSString stringWithFormat:@"分支=图文（严格图文 %ld张，awemeType=%@）→ 保存当前图片",
            (long)strictAlbum.count, DHValueForKeySafe(aweme, @"awemeType") ?: @"?"];
        dhHomeSaveProbe = [NSString stringWithFormat:@"图文 awemeType=%@ 严格图文=%ld张 video=%@ 结果=保存当前图片",
            DHValueForKeySafe(aweme, @"awemeType") ?: @"?",
            (long)strictAlbum.count, video ? @"有" : @"nil"];
        DHSaveCurrentAlbumImage(aweme);
        return;
    }
    // 判据 2 — 视频：video 有地址就下视频。v1.16 (item 5): DYKiller
    // candidate chain — bitrateModels gears (bytevc2 excluded),
    // then h264URL, then playURL; downloadURL is never used. The
    // engine tries each candidate URL in order (DHSelectVideoCandidates
    // + DHDownloadCandidatesToPhotos); a failure falls through to
    // the next candidate instead of failing the item. Animated
    // awemes (animatedImageVideoInfo != nil) are Live Photos, not
    // videos: cover + video go through the pair batch.
    if (video) {
        id animInfo = DHValueForKeySafe(aweme, @"animatedImageVideoInfo");
        if (animInfo) {
            NSMutableArray *coverURLs = [NSMutableArray array];
            for (id src in @[video, aweme]) {
                NSString *c = DHOriginURLString(DHValueForKeySafe(src, @"coverURL"));
                if (c.length && ![coverURLs containsObject:c]) [coverURLs addObject:c];
            }
            NSArray *imgCands = DHSelectImageCandidates(coverURLs, nil);
            NSArray *vidCands = DHSelectVideoCandidates(video);
            dhDownloadBranchProbe = [NSString stringWithFormat:@"分支=动图实况 封面候选=%lu 视频候选=%lu",
                (unsigned long)imgCands.count, (unsigned long)vidCands.count];
            dhHomeSaveProbe = [NSString stringWithFormat:@"动图实况 封面候选=%lu 视频候选=%lu 结果=开始保存",
                (unsigned long)imgCands.count, (unsigned long)vidCands.count];
            DHDownloadLivePhotoCandidates(imgCands, vidCands, @"动图实况");
            return;
        }
        NSArray *vidCands = DHSelectVideoCandidates(video);
        if (vidCands.count) {
            BOOL prevent = [DHValueForKeySafe(aweme, @"preventDownload") boolValue];
            NSString *firstURL = ((NSDictionary *)vidCands[0])[@"urls"][0];
            dhDownloadBranchProbe = [NSString stringWithFormat:@"分支=视频 来源=%@（候选%lu组） preventDownload=%@ url=%@",
                ((NSDictionary *)vidCands[0])[@"tag"], (unsigned long)vidCands.count, prevent ? @"YES" : @"NO", DHURLHostHint(firstURL)];
            dhHomeSaveProbe = [NSString stringWithFormat:@"视频 来源=%@ preventDownload=%@ url=%@ 结果=开始下载",
                ((NSDictionary *)vidCands[0])[@"tag"], prevent ? @"YES" : @"NO", DHURLHostHint(firstURL)];
            NSString *musicURL = DHMusicURLForAweme(aweme);
            DHDownloadCandidatesToPhotos(vidCands, YES, @"视频", musicURL);
            return;
        }
    }
    // 判据 3 — 图文（放宽列表）：视频无地址，但放宽图片列表非空。
    NSArray *album = DHAlbumImagesOfAweme(aweme);
    if (album.count) {
        dhDownloadBranchProbe = [NSString stringWithFormat:@"分支=图文（放宽列表 %ld张，视频无地址）→ 保存当前图片",
            (long)album.count];
        dhHomeSaveProbe = [NSString stringWithFormat:@"图文 awemeType=%@ albumImages=%ld images=%ld album=%ld imageList=%ld video=%@ 结果=保存当前图片（视频无地址）",
            DHValueForKeySafe(aweme, @"awemeType") ?: @"?",
            (long)DHArrayCount(DHValueForKeySafe(aweme, @"albumImages")),
            (long)DHArrayCount(DHValueForKeySafe(aweme, @"images")),
            (long)DHArrayCount(DHValueForKeySafe(aweme, @"album")),
            (long)DHArrayCount(DHValueForKeySafe(aweme, @"imageList")),
            video ? @"有" : @"nil"];
        DHSaveCurrentAlbumImage(aweme);
        return;
    }
    // 两条判据都不满足：一个准确的原因，不再报两条矛盾提示。
    BOOL isLive = [DHValueForKeySafe(aweme, @"isLive") boolValue] ||
        [DHValueForKeySafe(aweme, @"isLiveReplay") boolValue] ||
        [DHValueForKeySafe(aweme, @"isLivePlaybackPlaceholder") boolValue] ||
        DHValueForKeySafe(aweme, @"liveRoomModel") != nil;
    BOOL isAds = [DHValueForKeySafe(aweme, @"isAds") boolValue] ||
        DHValueForKeySafe(aweme, @"adInfo") != nil;
    BOOL isDuet = [DHValueForKeySafe(aweme, @"isDuetSing") boolValue];
    dhHomeSaveProbe = [NSString stringWithFormat:@"视频 awemeType=%@ isLive=%@ isAds=%@ isDuetSing=%@ albumImages=%ld images=%ld album=%ld imageList=%ld video=%@ 结果=视频无地址且无图片",
        DHValueForKeySafe(aweme, @"awemeType") ?: @"?",
        isLive ? @"YES" : @"NO", isAds ? @"YES" : @"NO", isDuet ? @"YES" : @"NO",
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"albumImages")),
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"images")),
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"album")),
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"imageList")),
        video ? @"有（地址全空）" : @"nil"];
    dhDownloadBranchProbe = [NSString stringWithFormat:@"分支=失败（视频无地址且无图片，awemeType=%@ isLive=%@ isAds=%@）",
        DHValueForKeySafe(aweme, @"awemeType") ?: @"?",
        isLive ? @"YES" : @"NO", isAds ? @"YES" : @"NO"];
    if (!video) DHShowToast(@"没取到这条视频的数据，请重试一次");
    else if (isLive || isAds) DHShowToast(@"这条没有可下载的视频（可能是直播或广告）");
    else DHShowToast(@"视频地址为空");
}

- (void)downloadAlbumImages:(id)aweme {
    // v1.7 (E): widened image list. Kept for a future "保存全部图片"
    // action; the gesture download now saves the current image.
    // v1.16 (item 5): DYKiller candidate chain via DHSelectAlbumEntry
    // (clipType==4 -> video, clipVideo+images -> LivePhoto, else
    // image); each image is enqueued with its full URL chain.
    NSArray *album = DHAlbumImagesOfAweme(aweme);
    if (![album isKindOfClass:[NSArray class]] || !album.count) {
        DHShowToast(@"这条不是图文");
        return;
    }
    NSInteger plainCount = 0;
    NSInteger liveCount = 0;
    NSInteger videoCount = 0;
    NSInteger noAddrCount = 0;
    NSMutableArray<NSNumber *> *noAddrIdx = [NSMutableArray array];
    for (NSUInteger i = 0; i < album.count; i++) {
        NSDictionary *entry = DHSelectAlbumEntry(album[i]);
        if (!entry) { noAddrCount++; [noAddrIdx addObject:@(i + 1)]; continue; }
        if ([entry[@"kind"] isEqualToString:@"live"]) liveCount++;
        else if ([entry[@"kind"] isEqualToString:@"video"]) videoCount++;
        else plainCount++;
    }
    dhAlbumSaveProbe = [NSString stringWithFormat:@"图文 共%lu张 普通%ld张 实况%ld张 视频%ld张 无地址%ld张%@",
        (unsigned long)album.count, (long)plainCount, (long)liveCount, (long)videoCount, (long)noAddrCount,
        noAddrIdx.count ? [NSString stringWithFormat:@"（第%@张）", [noAddrIdx componentsJoinedByString:@","]] : @""];
    if (plainCount > 0) {
        DHDownloadBatch *batch = DHDownloadBatchCreate(@"图片", plainCount);
        NSInteger n = 0;
        for (id img in album) {
            NSDictionary *entry = DHSelectAlbumEntry(img);
            if (!entry || ![entry[@"kind"] isEqualToString:@"image"]) continue;
            NSArray *urls = DHAlbumImageCandidateURLs(img);
            if (!urls.count) continue;
            n++;
            NSString *label = [NSString stringWithFormat:@"图片%ld/%ld", (long)n, (long)plainCount];
            [self dhEnqueueDownloadForBatch:batch urls:urls tags:@[] isVideo:NO label:label tag:@"album-image" musicURL:nil];
        }
    }
    for (id img in album) {
        NSDictionary *entry = DHSelectAlbumEntry(img);
        if (!entry) continue;
        if ([entry[@"kind"] isEqualToString:@"live"]) {
            DHDownloadLivePhotoCandidates(entry[@"images"], entry[@"videos"], @"实况照片");
        } else if ([entry[@"kind"] isEqualToString:@"video"]) {
            DHDownloadCandidatesToPhotos(entry[@"videos"], YES, @"图文视频", nil);
        }
    }
    if (plainCount == 0 && liveCount == 0 && videoCount == 0) {
        DHShowToast(@"拿不到图片地址");
        return;
    }
    if (plainCount == 0 && liveCount > 0) DHShowToast(@"开始保存实况照片…");
}

// Save ONE album image (the "保存当前图片" gesture action): index is
// 0-based here; the caller resolves currentImageIndex (1-based,
// DYYY-verified) and records the raw value for diagnosis.
- (void)downloadAlbumImageAtIndex:(id)aweme index:(NSInteger)idx {
    NSArray *album = DHAlbumImagesOfAweme(aweme);
    if (![album isKindOfClass:[NSArray class]] || !album.count) {
        DHShowToast(@"这条不是图文");
        return;
    }
    if (idx < 0 || idx >= (NSInteger)album.count) idx = 0;
    id img = album[(NSUInteger)idx];
    NSDictionary *entry = DHSelectAlbumEntry(img);
    if (!entry) {
        dhAlbumSaveProbe = [NSString stringWithFormat:@"图文当前张 第%ld张无可用地址", (long)idx + 1];
        DHShowToast(@"拿不到图片地址");
        return;
    }
    if ([entry[@"kind"] isEqualToString:@"live"]) {
        DHDownloadLivePhotoCandidates(entry[@"images"], entry[@"videos"], @"当前实况");
        return;
    }
    if ([entry[@"kind"] isEqualToString:@"video"]) {
        dhAlbumSaveProbe = [NSString stringWithFormat:@"图文当前张 第%ld/%lu张（视频） 结果=开始下载", (long)idx + 1, (unsigned long)album.count];
        DHDownloadCandidatesToPhotos(entry[@"videos"], YES, @"当前视频", nil);
        return;
    }
    dhAlbumSaveProbe = [NSString stringWithFormat:@"图文当前张 第%ld/%lu张 结果=开始下载", (long)idx + 1, (unsigned long)album.count];
    DHDownloadCandidatesToPhotos(entry[@"images"], NO, @"当前图片", nil);
}

@end

static id DHDownloadHelperShared(void) {
    static DHDownloadHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHDownloadHelper alloc] init]; });
    return helper;
}

static BOOL DHDownloadAweme(id aweme, UIViewController *fromVC) {
    if (!aweme) {
        // v1.5: never fail silently — the old code returned here with
        // no toast and no probe, which is why "long-press download
        // does nothing" was undiagnosable.
        dhHomeSaveProbe = @"视频 aweme=nil（三个来源都空） 结果=拿不到当前视频";
        DHShowToast(@"拿不到当前视频，请重试一次");
        return NO;
    }
    // Identity probe for the dhInteractor stale check: shareURL tail
    // + whether music has an audio URL (a silent-video downgrade).
    // v1.8: also record the aweme id + source for the download probe.
    dhLastDownloadAwemeID = DHAwemeID(aweme);
    NSString *shareURL = DHValueForKeySafe(aweme, @"shareURL");
    id music = DHValueForKeySafe(aweme, @"music");
    NSString *musicURL = DHOriginURLString(DHValueForKeySafe(music, @"playURL"));
    dhHomeSaveProbe = [NSString stringWithFormat:@"视频 shareURL尾=%@ music地址=%@ awemeType=%@",
        [shareURL isKindOfClass:[NSString class]] && shareURL.length > 80 ? [shareURL substringFromIndex:shareURL.length - 80] : (shareURL ?: @"?"),
        musicURL.length ? @"有" : @"无",
        DHValueForKeySafe(aweme, @"awemeType") ?: @"?"];
    // v1.9: resolve probe also for paths that did not go through
    // DHCurrentAweme (e.g. home-page save buttons).
    DHDownloadResolveProbe(aweme, dhAwemeSourceProbe ?: @"DHDownloadAweme:");
    BOOL prevent = [DHValueForKeySafe(aweme, @"preventDownload") boolValue];
    if (!prevent) {
        [DHDownloadHelperShared() downloadAweme:aweme fromViewController:fromVC];
        return YES;
    }
    // Author set preventDownload: confirm once before forcing the download.
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"强行下载"
        message:@"该视频作者设置了禁止下载，仍要下载到相册吗？"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"仍要下载" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [DHDownloadHelperShared() downloadAweme:aweme fromViewController:fromVC];
    }]];
    UIViewController *vc = fromVC ?: DHTopViewController();
    [vc presentViewController:alert animated:YES completion:nil];
    return YES;
}

// ---------- comment / chat sticker saves (v1.5) ----------
// Comment images + stickers share the long-press menu's own
// SaveImageElement (DYYY §1.3 entry B). The 41.4.0 context has NO
// selectdComment method — only context.params.selectdComment
// (DOWNLOAD_CHECK_v15 §2.3); calling [context selectdComment] would
// throw unrecognized selector, so it is never called here.
static void DHSaveEmoticonModel(id model) {
    if (!model) { DHShowToast(@"拿不到表情"); return; }
    // v1.16 (item 5): DYKiller deep collection — animate URLs first,
    // then static; the engine tries each candidate in order.
    NSArray *urls = DHStickerCandidateURLs(model);
    if (!urls.count) {
        dhChatSaveProbe = @"表情预览 模型无可用地址";
        DHShowToast(@"拿不到表情地址");
        return;
    }
    dhChatSaveProbe = [NSString stringWithFormat:@"表情预览 来源=DHStickerCandidateURLs（%lu个候选） url=%@", (unsigned long)urls.count, DHURLHostHint(urls[0])];
    dhStickerProbe = [NSString stringWithFormat:@"聊天表情 来源=DHStickerCandidateURLs url=%@（格式见最近下载记录）", DHURLHostHint(urls[0])];
    DHDownloadCandidatesToPhotos(@[@{@"urls": urls, @"tag": @"sticker"}], NO, @"表情包", nil);
}

static void DHSaveChatStickerFromCell(id cell) {
    if (!DHSaveChatStickerEnabled()) return;
    id ctx = DHValueForKeySafe(cell, @"currentContext");
    id message = DHValueForKeySafe(ctx, @"message");
    Class giphyCls = NSClassFromString(@"AWEIMGiphyMessage");
    if (!giphyCls || ![message isKindOfClass:giphyCls]) {
        dhChatSaveProbe = @"聊天长按 非表情消息，未保存";
        DHShowToast(@"这条不是表情包");
        return;
    }
    // v1.16 (item 5): DYKiller deep collection over the whole message.
    NSArray *urls = DHStickerCandidateURLs(message);
    if (!urls.count) {
        dhChatSaveProbe = @"聊天长按 表情消息无可用地址";
        DHShowToast(@"拿不到表情地址");
        return;
    }
    dhChatSaveProbe = [NSString stringWithFormat:@"聊天长按 来源=DHStickerCandidateURLs（%lu个候选） url=%@", (unsigned long)urls.count, DHURLHostHint(urls[0])];
    DHDownloadCandidatesToPhotos(@[@{@"urls": urls, @"tag": @"sticker"}], NO, @"表情包", nil);
    DHMediaSaveRecord(@"私信与表情面板·保存聊天与表情面板表情包", DHURLHostHint(urls[0]), @"已开始下载");
}

// v1.5: append a "保存表情" item to a chat bubble menu list, but
// only for sticker (AWEIMGiphyMessage) messages. The menu model is
// built via NSClassFromString + KVC — its superclass is not
// statically resolvable, so it is never declared here. Only the two
// overloads WITH menuPanelOptions exist in 41.4.0 (the legacy one
// without it does not); the hooks below cover exactly those two.
static id DHChatMenuListByAddingSave(id menuItemList, id cell) {
    if (!DHSaveChatStickerEnabled()) return menuItemList;
    if (![menuItemList isKindOfClass:[NSArray class]]) return menuItemList;
    id ctx = DHValueForKeySafe(cell, @"currentContext");
    id message = DHValueForKeySafe(ctx, @"message");
    Class giphyCls = NSClassFromString(@"AWEIMGiphyMessage");
    if (!giphyCls || ![message isKindOfClass:giphyCls]) return menuItemList;
    Class modelCls = NSClassFromString(@"AWEIMCustomMenuModel");
    if (!modelCls) return menuItemList;
    id item = [[modelCls alloc] init];
    if (!item) return menuItemList;
    [item setValue:@"保存表情" forKey:@"title"];
    [item setValue:@"im_emoticon_interactive_tab_new" forKey:@"imageName"];
    [item setValue:@"保存表情" forKey:@"trackerName"];
    __weak id weakCell = cell;
    [item setValue:[^(id _unused) {
        id c = weakCell;
        if (c) DHSaveChatStickerFromCell(c);
    } copy] forKey:@"willPerformMenuActionSelectorBlock"];
    NSMutableArray *list = [(NSArray *)menuItemList mutableCopy];
    [list addObject:item];
    return [list copy];
}

static NSInteger DHIntegerIvarValue(id obj, const char *ivarName) {
    if (!obj || !ivarName) return -1;
    Class cls = object_getClass(obj);
    while (cls) {
        Ivar ivar = class_getInstanceVariable(cls, ivarName);
        if (ivar) {
            ptrdiff_t off = ivar_getOffset(ivar);
            return *(NSInteger *)((char *)(__bridge void *)obj + off);
        }
        cls = class_getSuperclass(cls);
    }
    return -1;
}

static NSString *DHCommentContentPrefix(id comment) {
    NSString *content = DHValueForKeySafe(comment, @"content");
    if (![content isKindOfClass:[NSString class]] || !content.length) return @"(无文字)";
    return [content substringToIndex:MIN(20, content.length)];
}

// v1.19 (item 6): DYYYManager downloadAndShareCommentAudio (DYYY.xm
// "保存评论区语音"). Parse audioContent JSON -> video_list[0]
// .main_url (fallback backup_url) -> download -> share sheet as
// <user>_<yyyy-MM-dd_HH-mm-ss>.m4a in tmp, deleted after sharing.
static void DHDownloadAndShareCommentAudio(NSString *audioContent, NSString *userName, NSNumber *createTime) {
    @try {
    if (!audioContent.length) { DHShowToast(@"语音内容为空"); return; }
    NSData *jsonData = [audioContent dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error = nil;
    NSDictionary *audioDict = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:&error];
    NSArray *videoList = [audioDict isKindOfClass:[NSDictionary class]] ? audioDict[@"video_list"] : nil;
    NSDictionary *videoInfo = ([videoList isKindOfClass:[NSArray class]] && videoList.count && [videoList[0] isKindOfClass:[NSDictionary class]]) ? videoList[0] : nil;
    NSString *audioURLString = videoInfo[@"main_url"];
    if (![audioURLString isKindOfClass:[NSString class]] || !audioURLString.length) audioURLString = videoInfo[@"backup_url"];
    if (![audioURLString isKindOfClass:[NSString class]] || !audioURLString.length) { DHShowToast(@"未找到语音URL"); return; }
    NSURL *audioURL = [NSURL URLWithString:audioURLString];
    if (!audioURL) { DHShowToast(@"语音URL格式错误"); return; }
    DHShowToast(@"正在下载语音...");
    NSURLSessionDownloadTask *task = [[NSURLSession sharedSession] downloadTaskWithURL:audioURL completionHandler:^(NSURL *location, NSURLResponse *response, NSError *taskError) {
        if (taskError || !location) { dispatch_async(dispatch_get_main_queue(), ^{ DHShowToast(@"下载失败"); }); return; }
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        NSTimeInterval timestamp = (createTime && [createTime doubleValue] > 0) ? [createTime doubleValue] : [[NSDate date] timeIntervalSince1970];
        NSString *timeString = [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:timestamp]];
        timeString = [timeString stringByReplacingOccurrencesOfString:@":" withString:@"-"];
        timeString = [timeString stringByReplacingOccurrencesOfString:@" " withString:@"_"];
        NSString *safeUserName = [userName ?: @"未知用户" stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
        safeUserName = [safeUserName stringByReplacingOccurrencesOfString:@"\\" withString:@"_"];
        NSString *fileName = [NSString stringWithFormat:@"%@_%@.m4a", safeUserName, timeString];
        NSString *targetPath = [NSTemporaryDirectory() stringByAppendingPathComponent:fileName];
        NSError *moveError = nil;
        [[NSFileManager defaultManager] removeItemAtPath:targetPath error:nil];
        [[NSFileManager defaultManager] moveItemAtPath:location.path toPath:targetPath error:&moveError];
        if (moveError) { dispatch_async(dispatch_get_main_queue(), ^{ DHShowToast(@"文件保存失败"); }); return; }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSURL *fileURL = [NSURL fileURLWithPath:targetPath];
            UIViewController *topVC = DHTopViewController();
            if (!topVC) { DHShowToast(@"无法显示分享界面"); return; }
            UIActivityViewController *activityVC = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
            activityVC.completionWithItemsHandler = ^(UIActivityType activityType, BOOL completed, NSArray *returnedItems, NSError *activityError) {
                [[NSFileManager defaultManager] removeItemAtPath:targetPath error:nil];
                if (completed) DHShowToast(@"分享成功");
                else if (activityError) DHShowToast(@"分享失败");
            };
            if ([activityVC respondsToSelector:@selector(popoverPresentationController)]) {
                activityVC.popoverPresentationController.sourceView = topVC.view;
                activityVC.popoverPresentationController.sourceRect = CGRectMake(topVC.view.bounds.size.width / 2, topVC.view.bounds.size.height / 2, 0, 0);
            }
            [topVC presentViewController:activityVC animated:YES completion:nil];
        });
    }];
    [task resume];

    } @catch (NSException *e) { return; }
}

static BOOL DHHandleCommentLongPressSave(id element) {
    id context = DHValueForKeySafe(element, @"commentPageContext");
    id params = DHValueForKeySafe(context, @"params");
    id selected = DHValueForKeySafe(params, @"selectdComment");
    id main = DHValueForKeySafe(params, @"mainComment");
    if (!selected) {
        // v1.6: do NOT fall back to mainComment. A nil selectdComment
        // with a silent mainComment fallback saved the PARENT
        // comment's images while reporting success. Fail loudly until
        // the probe proves what selectdComment is for sub-comments.
        dhCommentSaveProbe = [NSString stringWithFormat:@"评论长按 selectdComment=nil mainComment=%@ main内容=%@ 开关图=%@ 表情=%@ 结果=拿不到这条评论，未保存",
            main ? @"有" : @"无", DHCommentContentPrefix(main),
            DHSaveCommentImageEnabled() ? @"开" : @"关", DHSaveCommentStickerEnabled() ? @"开" : @"关"];
        DHShowToast(@"拿不到这条评论");
        return NO;
    }
    id comment = selected;
    dhLastStickerComment = comment;  // v1.11: sticker save reads the model from here (backup to the view chain).
    NSInteger selImages = [DHValueForKeySafe(selected, @"imageList") count];
    NSInteger mainImages = [DHValueForKeySafe(main, @"imageList") count];
    // Sticker first (DYYY priority: sticker -> audio -> image).
    // v1.16 (item 5): DYKiller deep collection over the sticker model.
    id sticker = DHValueForKeySafe(comment, @"sticker");
    if (sticker && DHSaveCommentStickerEnabled()) {
        NSArray *urls = DHStickerCandidateURLs(sticker);
        if (urls.count) {
            dhCommentSaveProbe = [NSString stringWithFormat:@"评论表情 来源=DHStickerCandidateURLs（%lu个候选） url=%@ 选中图%ld张 主评论图%ld张", (unsigned long)urls.count, DHURLHostHint(urls[0]), (long)selImages, (long)mainImages];
            // v1.8: the real format/size is recorded when the file
            // lands (magic-byte sniff in the download delegate);
            // the finish line carries 格式=gif/webp/… so a GIF
            // saved as a static image is visible in the report.
            dhStickerProbe = [NSString stringWithFormat:@"评论表情 来源=DHStickerCandidateURLs url=%@（格式见最近下载记录）", DHURLHostHint(urls[0])];
            // v1.37 (item ③): every animated candidate failed —
            // fall back to the in-memory frame rebuild instead of
            // reporting the animation lost.
            BOOL animated = DHStickerModelHasAnimatedURL(sticker);
            // v1.38: the fallback image comes from the global
            // dhTargetStickerView, which is only (re)set when a
            // long-press begins on a sticker — it may belong to
            // another comment by the time this runs. Verify it
            // against the selected comment first; a mismatch (or
            // an unresolvable view) means "do not use".
            UIImage *targetImage = nil;
            if (dhTargetStickerView) {
                id targetComment = DHCommentForStickerView(dhTargetStickerView);
                if (targetComment == selected) {
                    id targetImg = DHValueForKeySafe(dhTargetStickerView, @"image");
                    if ([targetImg isKindOfClass:[UIImage class]]) targetImage = (UIImage *)targetImg;
                } else {
                    dhStickerProbe = [dhStickerProbe stringByAppendingString:@" 兜底图非本条评论未用"];
                }
            }
            // v1.38: strong reference — the panel may close
            // before the download finishes, and a __weak image
            // would be released by then, turning the fallback
            // into "没拿到动图". The block runs once; no cycle.
            UIImage *fallbackImage = targetImage;
            DHDownloadCandidatesToPhotosWithCompletion(@[@{@"urls": urls, @"tag": @"sticker", @"animated": @(animated)}], NO, @"表情包", nil, ^(BOOL ok, NSString *reason) {
                if (ok) return;
                UIImage *strongImage = fallbackImage;
                if (!strongImage) { if (animated) DHShowToast(@"没拿到动图"); return; }
                DHSaveStickerFramesExpectAnimated(strongImage, animated, animated);
            });
            DHMediaSaveRecord(@"评论区·保存评论区表情包", DHURLHostHint(urls[0]), @"已开始下载");
            return YES;
        }
        dhCommentSaveProbe = [NSString stringWithFormat:@"评论表情 表情无可用地址（animate/static/thumbnail 全空） 选中图%ld张", (long)selImages];
        // fall through: the comment may also carry images
    }
    // v1.19 (item 6): DYYY priority sticker -> audio -> image.
    // Voice comments download + share (DYYYManager
    // downloadAndShareCommentAudio). Gated on the comment-save
    // switches (DYYY has its own "保存评论区语音" switch; DH has
    // none, so either comment-save switch on enables it).
    id audio = DHValueForKeySafe(comment, @"audioModel");
    NSString *audioContent = DHValueForKeySafe(audio, @"content");
    if (audio && [audioContent isKindOfClass:[NSString class]] && audioContent.length && (DHSaveCommentStickerEnabled() || DHSaveCommentImageEnabled())) {
        NSString *userName = @"未知用户";
        id author = DHValueForKeySafe(comment, @"author");
        NSString *nick = DHValueForKeySafe(author, @"nickname");
        if ([nick isKindOfClass:[NSString class]] && nick.length) userName = nick;
        NSNumber *createTime = DHValueForKeySafe(comment, @"createTime");
        if (![createTime isKindOfClass:[NSNumber class]]) createTime = nil;
        dhCommentSaveProbe = [NSString stringWithFormat:@"评论语音 选中内容=%@ 已开始下载并分享", DHCommentContentPrefix(comment)];
        DHDownloadAndShareCommentAudio(audioContent, userName, createTime);
        DHMediaSaveRecord(@"评论区·保存评论区语音", @"语音", @"已开始下载并分享");
        return YES;
    }
    NSArray *imageList = DHValueForKeySafe(comment, @"imageList");
    if ([imageList isKindOfClass:[NSArray class]] && imageList.count && DHSaveCommentImageEnabled()) {
        // Single-image mode when long-pressed from the big-image
        // viewer (params.extraParams["is_pic_inflow"] == 1). The
        // index now comes from the CACHED preview container/cell —
        // DHFindViewControllerNamed can never find the CellVC
        // because it is an NSObject, not a UIViewController.
        BOOL inflow = NO;
        id extra = DHValueForKeySafe(params, @"extraParams");
        if ([extra isKindOfClass:[NSDictionary class]]) inflow = [[extra objectForKey:@"is_pic_inflow"] integerValue] == 1;
        NSArray *targets = imageList;
        NSInteger idx = -1;
        NSString *idxSource = @"-";
        if (inflow) {
            idx = DHIntegerIvarValue(dhMediaFeedVC, "currentIndexInMultiImageList");
            if (idx >= 0) idxSource = @"预览容器";
            else if (dhMediaFeedCellVC) {
                idx = DHIntegerIvarValue(dhMediaFeedCellVC, "currentIndexInMultiImageList");
                if (idx >= 0) idxSource = @"预览Cell";
            }
            if (idx >= 0 && idx < (NSInteger)imageList.count) targets = @[imageList[(NSUInteger)idx]];
            else idx = -1;
        }
        NSMutableArray<NSArray<NSString *> *> *urlChains = [NSMutableArray array];
        NSInteger liveCount = 0;
        NSMutableArray<NSDictionary *> *livePairs = [NSMutableArray array];
        for (id img in targets) {
            id live = DHValueForKeySafe(img, @"livePhotoModel");
            // v1.16 (item 5): DYKiller order — originUrl first, then
            // mediumUrl, downloadUrl, aiUrl, with the full
            // originURLList of each; the engine tries the chain.
            NSArray *imgURLs = DHCommentImageCandidateURLs(img);
            NSString *u = imgURLs.firstObject;
            if (live) {
                liveCount++;
                NSString *vidURL = DHLivePhotoVideoURLString(live);
                NSArray *vArr = DHValueForKeySafe(live, @"videoUrl");
                NSString *vCls = ([vArr isKindOfClass:[NSArray class]] && vArr.count) ? NSStringFromClass([vArr[0] class]) : @"(空)";
                dhLivePhotoProbe = [NSString stringWithFormat:@"评论实况 videoUrl[0]类=%@ videoUrl数=%lu duration=%@ dataSize=%@",
                    vCls, (unsigned long)([vArr isKindOfClass:[NSArray class]] ? vArr.count : 0),
                    DHValueForKeySafe(live, @"duration") ?: @"?", DHValueForKeySafe(live, @"dataSize") ?: @"?"];
                if (u.length && vidURL.length) [livePairs addObject:@{@"image": u, @"video": vidURL}];
                continue;
            }
            if (u.length) [urlChains addObject:imgURLs];
        }
        NSInteger got = (NSInteger)urlChains.count;
        if (urlChains.count) {
            DHDownloadBatch *batch = DHDownloadBatchCreate(@"评论图片", (NSInteger)urlChains.count);
            for (NSUInteger i = 0; i < urlChains.count; i++) {
                NSString *label = urlChains.count > 1 ? [NSString stringWithFormat:@"评论图片%lu/%lu", (unsigned long)i + 1, (unsigned long)urlChains.count] : @"评论图片";
                [DHDownloadHelperShared() dhEnqueueDownloadForBatch:batch urls:urlChains[i] tags:@[] isVideo:NO label:label tag:@"comment-image" musicURL:nil];
            }
        }
        for (NSDictionary *pair in livePairs) {
            DHDownloadLivePhoto(pair[@"image"], pair[@"video"], @"评论实况");
        }
        dhCommentSaveProbe = [NSString stringWithFormat:@"评论图片 inflow=%@ 下标=%ld（%@） 共%lu张 拿到%ld张 实况%ld张（%ld对已合成） 选中内容=%@",
            inflow ? @"是" : @"否", (long)idx, idxSource, (unsigned long)targets.count, (long)got, (long)liveCount, (long)livePairs.count, DHCommentContentPrefix(comment)];
        if (got > 0 || livePairs.count > 0) DHMediaSaveRecord(@"评论区·保存评论区图片与视频", urlChains.count ? DHURLHostHint(urlChains[0][0]) : @"实况", [NSString stringWithFormat:@"已开始保存 %ld 张 + %lu 对实况", (long)got, (unsigned long)livePairs.count]);
        return got > 0 || livePairs.count > 0;
    }
    dhCommentSaveProbe = [NSString stringWithFormat:@"评论长按 无可保存内容 选中图%ld张 表情=%@ 开关图=%@ 表情=%@ 结果=NO（走原生）",
        (long)selImages, sticker ? @"有" : @"无",
        DHSaveCommentImageEnabled() ? @"开" : @"关", DHSaveCommentStickerEnabled() ? @"开" : @"关"];
    return NO;
}

// ---------- v1.6: home album "保存当前图片" (gesture action) ----------
// currentImageIndex is 1-based (DYYY-verified: albumImages[
// currentImageIndex - 1], guard 1<=idx<=count else first image).
// The raw runtime value is recorded so the 1-based claim can be
// checked against the device instead of trusted blindly.
static void DHSaveCurrentAlbumImage(id aweme) {
    if (!aweme) {
        DHShowToast(@"拿不到当前视频，请重试一次");
        return;
    }
    NSNumber *type = DHValueForKeySafe(aweme, @"awemeType");
    // v1.7 (E): widened image list — type==68 is no longer required.
    NSArray *album = DHAlbumImagesOfAweme(aweme);
    if (!album) {
        DHShowToast(@"这条不是图文");
        return;
    }
    NSInteger raw = [DHValueForKeySafe(aweme, @"currentImageIndex") integerValue];
    dhCurrentImageIndexSeen = raw;
    NSInteger idx = (raw >= 1 && raw <= (NSInteger)album.count) ? raw - 1 : 0;
    dhAlbumSaveProbe = [NSString stringWithFormat:@"图文当前张 awemeType=%@ currentImageIndex=%ld（按1-based取） 取第%ld/%lu张",
        type ?: @"?", (long)raw, (long)idx + 1, (unsigned long)album.count];
    [DHDownloadHelperShared() downloadAlbumImageAtIndex:aweme index:idx];
}

// ---------- v1.6: comment image preview page (A-line) ----------
// AWECommentMediaFeedViewController is an NSObject, not a
// UIViewController — its view is reached via view / rootView /
// collectionView.superview, and the container + cell are cached
// here (never DHFindVC) for the current-image index.
static const NSInteger kDHPreviewSaveTag = 987003;

static UIView *DHMediaFeedRootView(id feedVC) {
    if (!feedVC) return nil;
    UIView *v = DHValueForKeySafe(feedVC, @"view");
    if ([v isKindOfClass:[UIView class]]) return v;
    v = DHValueForKeySafe(feedVC, @"rootView");
    if ([v isKindOfClass:[UIView class]]) return v;
    UIView *cv = DHValueForKeySafe(feedVC, @"collectionView");
    if ([cv isKindOfClass:[UIView class]]) return cv.superview;
    return nil;
}

@interface DHPreviewSaveHelper : NSObject
- (void)previewSaveTapped:(UIButton *)sender;
@end

@implementation DHPreviewSaveHelper
- (void)previewSaveTapped:(UIButton *)sender {
    DHSaveCurrentPreviewImage();
}
@end

static DHPreviewSaveHelper *DHPreviewSaveHelperShared(void) {
    static DHPreviewSaveHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHPreviewSaveHelper alloc] init]; });
    return helper;
}

static void DHInstallPreviewSaveButton(id feedVC) {
    UIView *rootView = DHMediaFeedRootView(feedVC);
    if (!rootView) return;
    UIButton *btn = (UIButton *)[rootView viewWithTag:kDHPreviewSaveTag];
    if (!btn) {
        btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag = kDHPreviewSaveTag;
        btn.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.65];
        btn.layer.cornerRadius = 14;
        btn.clipsToBounds = YES;
        UIImage *icon = [UIImage systemImageNamed:@"arrow.down.circle"];
        if (icon) [btn setImage:icon forState:UIControlStateNormal];
        else [btn setTitle:@"↓" forState:UIControlStateNormal];
        btn.tintColor = [UIColor whiteColor];
        [btn addTarget:DHPreviewSaveHelperShared() action:@selector(previewSaveTapped:) forControlEvents:UIControlEventTouchUpInside];
        [rootView addSubview:btn];
    }
    // Sit left of the rightmost top-row button (back/delete live
    // there); fall back to the top-right corner.
    CGFloat w = rootView.bounds.size.width;
    CGFloat x = w > 0 ? w - 36 : [UIScreen mainScreen].bounds.size.width - 36;
    CGFloat y = 8;
    NSMutableArray<UIButton *> *top = [NSMutableArray array];
    for (UIView *sub in rootView.subviews) {
        if ([sub isKindOfClass:[UIButton class]] && sub != btn && sub.frame.origin.y < 120 && sub.frame.size.width > 0) [top addObject:(UIButton *)sub];
    }
    for (UIButton *b in top) {
        if (CGRectGetMaxX(b.frame) > x + 28) x = CGRectGetMinX(b.frame) - 12 - 28;
        if (b.frame.origin.y > 0 && b.frame.origin.y < 60) y = b.frame.origin.y;
    }
    btn.frame = CGRectMake(x, y, 28, 28);
}

static void DHSaveCurrentPreviewImage(void) {
    id feedVC = dhMediaFeedVC;
    if (!feedVC) {
        DHShowToast(@"拿不到预览页");
        return;
    }
    if (!DHSaveCommentImageEnabled()) {
        DHShowToast(@"评论图片保存开关已关");
        return;
    }
    NSInteger feedIdx = [DHValueForKeySafe(feedVC, @"currentIndex") integerValue];
    NSInteger multiIdx = DHIntegerIvarValue(feedVC, "currentIndexInMultiImageList");
    NSString *idxSource = @"预览容器";
    if (multiIdx < 0 && dhMediaFeedCellVC) {
        multiIdx = DHIntegerIvarValue(dhMediaFeedCellVC, "currentIndexInMultiImageList");
        if (multiIdx >= 0) idxSource = @"预览Cell";
    }
    NSArray *dataList = DHValueForKeySafe(feedVC, @"dataList");
    if (![dataList isKindOfClass:[NSArray class]]) dataList = DHIvarValue(feedVC, "dataList");
    BOOL dlEnabled = NO;
    // v1.6 fix: isDownloadEnabled is not declared anywhere visible
    // to the compiler (ObjC++ errors on an undeclared selector even
    // on an id receiver), and it is only used for the probe line.
    // Read the flag via KVC/ivar instead.
    id dlFlag = DHValueForKeySafe(feedVC, @"downloadEnabled");
    if (!dlFlag) dlFlag = DHIvarValue(feedVC, "downloadEnabled");
    dlEnabled = [dlFlag boolValue];
    id item = nil;
    if ([dataList isKindOfClass:[NSArray class]] && feedIdx >= 0 && feedIdx < (NSInteger)dataList.count) item = dataList[(NSUInteger)feedIdx];
    id comment = DHValueForKeySafe(item, @"commentModel");
    if (!comment) comment = DHIvarValue(item, "commentModel");
    if (!comment) comment = item;
    NSArray *imageList = DHValueForKeySafe(comment, @"imageList");
    NSString *itemCls = item ? NSStringFromClass([item class]) : @"(nil)";
    dhPreviewSaveProbe = [NSString stringWithFormat:@"预览页 currentIndex=%ld multiIdx=%ld（%@） dataList=%lu 元素类=%@ isDownloadEnabled=%@ imageList=%lu张 内容=%@",
        (long)feedIdx, (long)multiIdx, idxSource,
        (unsigned long)([dataList isKindOfClass:[NSArray class]] ? dataList.count : 0),
        itemCls, dlEnabled ? @"YES" : @"NO",
        (unsigned long)([imageList isKindOfClass:[NSArray class]] ? imageList.count : 0),
        DHCommentContentPrefix(comment)];
    if (![imageList isKindOfClass:[NSArray class]] || !imageList.count) {
        DHShowToast(@"这张没有可保存的图片");
        return;
    }
    NSInteger idx = (multiIdx >= 0 && multiIdx < (NSInteger)imageList.count) ? multiIdx : 0;
    id img = imageList[(NSUInteger)idx];
    id live = DHValueForKeySafe(img, @"livePhotoModel");
    NSString *imgURL = DHCommentImageURLString(img);
    if (live) {
        NSString *vidURL = DHLivePhotoVideoURLString(live);
        NSArray *vArr = DHValueForKeySafe(live, @"videoUrl");
        NSString *vCls = ([vArr isKindOfClass:[NSArray class]] && vArr.count) ? NSStringFromClass([vArr[0] class]) : @"(空)";
        dhLivePhotoProbe = [NSString stringWithFormat:@"预览实况 videoUrl[0]类=%@ 图片=%@ 视频=%@", vCls, DHURLHostHint(imgURL), DHURLHostHint(vidURL)];
        DHDownloadLivePhoto(imgURL, vidURL, @"预览实况");
        return;
    }
    if (!imgURL.length) {
        DHShowToast(@"拿不到图片地址");
        return;
    }
    DHDownloadURLStringToPhotos(imgURL, NO, @"预览图片");
}

// v1.38: animated HEIF (image sequences) use major brands msf1 /
// hevc / hevx / ... which the old table (heic/heix/heif/mif1
// only) missed — the sniff returned nil, preFmt stayed nil, and
// the whole GIF pipeline in dhSaveFileForState was skipped, so an
// animated HEIF was stored as a static image. One shared table
// for both sniffers.
static BOOL DHIsHEIFBrand(const unsigned char *p) {
    static const char *brands[] = {"heic", "heix", "heim", "heis", "hevc", "hevx", "hevm", "hevs", "heif", "mif1", "msf1"};
    for (int i = 0; i < 11; i++) if (memcmp(p, brands[i], 4) == 0) return YES;
    return NO;
}

// v1.38: ftyp sniff over the first 64 bytes — major brand at b+8,
// then compatible brands from b+16 every 4 bytes, never past the
// ftyp box length. AVIF brands are checked FIRST so an avif file
// whose compatible-brand list contains mif1 is not misread as
// HEIF. Returns gif / webp / png / jpg / heic / avif, or nil.
static NSString *DHFileFormatForBytes(const unsigned char *b, NSUInteger len) {
    if (!b || len < 4) return nil;
    if (len >= 6 && memcmp(b, "GIF8", 4) == 0) return @"gif";
    if (len >= 12 && memcmp(b, "RIFF", 4) == 0 && memcmp(b + 8, "WEBP", 4) == 0) return @"webp";
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return @"png";
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return @"jpg";
    if (len >= 12 && memcmp(b + 4, "ftyp", 4) == 0) {
        // AVIF first (v1.12/v1.13: avif, avis, vvic).
        if (memcmp(b + 8, "avif", 4) == 0 || memcmp(b + 8, "avis", 4) == 0 ||
            memcmp(b + 8, "vvic", 4) == 0) return @"avif";
        if (DHIsHEIFBrand(b + 8)) return @"heic";
        // Compatible brands: ftyp box length is a big-endian
        // uint32 at b+0 (0 = to end of file, 1 = 64-bit largesize
        // — both treated as "unknown", scan the 64-byte head).
        // Scan b+16 step 4, capped at 64 bytes and at the box
        // length so a short/truncated head cannot over-read.
        NSUInteger boxLen = ((NSUInteger)b[0] << 24) | ((NSUInteger)b[1] << 16) | ((NSUInteger)b[2] << 8) | (NSUInteger)b[3];
        NSUInteger limit = MIN((NSUInteger)64, len);
        if (boxLen > 1) limit = MIN(limit, boxLen);
        for (NSUInteger off = 16; off + 4 <= limit; off += 4) {
            if (DHIsHEIFBrand(b + off)) return @"heic";
        }
    }
    return nil;
}

// v1.10: sniff format from raw bytes (shared magic table with
// DHFileFormatAtPath, without touching the filesystem).
static NSString *DHFileFormatForData(NSData *data) {
    if (!data || data.length < 4) return nil;
    return DHFileFormatForBytes((const unsigned char *)data.bytes, data.length);
}

// v1.18 (item 2): normalize sniffed format labels - "heif" is
// the same container as "heic" for every decoder check here.
static NSString *DHNormalizeImageFormat(NSString *format) {
    if ([format isEqualToString:@"heif"]) return @"heic";
    if ([format isEqualToString:@"jpeg"]) return @"jpg";
    return format;
}

// v1.12: first-16-bytes hex of downloaded data, so a "格式=?" "
// failure can be identified from the diagnosis alone (ftypavif,
// an HTML error page, a truncated file) instead of guessing.
static NSString *DHHexHeadString(NSData *data) {
    if (!data.length) return @"(空)";
    NSUInteger n = MIN((NSUInteger)16, data.length);
    const unsigned char *b = (const unsigned char *)data.bytes;
    NSMutableString *s = [NSMutableString stringWithCapacity:n * 3];
    for (NSUInteger i = 0; i < n; i++) [s appendFormat:@"%02X%@", b[i], i + 1 < n ? @" " : @""];
    return [s copy];
}

// v1.13: first-N-bytes hex (the probe uses 64 for a failing image,
// so a truncated file can be told from a complete one).
static NSString *DHHexHeadStringN(NSData *data, NSUInteger n) {
    if (!data.length) return @"(空)";
    NSUInteger m = MIN(n, data.length);
    const unsigned char *b = (const unsigned char *)data.bytes;
    NSMutableString *s = [NSMutableString stringWithCapacity:m * 3];
    for (NSUInteger i = 0; i < m; i++) [s appendFormat:@"%02X%@", b[i], i + 1 < m ? @" " : @""];
    return [s copy];
}

// v1.13: what ImageIO itself says about downloaded bytes — source
// count + type + pixel size. The 09:58:16 UTC report's AVIF decoded
// to 0 frames in both ImageIO and YYImageDecoder; this line tells
// the next report whether the bytes are undecodable, truncated, or
// a complete file ImageIO simply refuses (e.g. a vvic brand it does
// not know).
static NSString *DHImageIODiagString(NSData *data) {
    if (!data.length) return @"无数据";
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return @"ImageIO无法创建解码源";
    size_t count = CGImageSourceGetCount(src);
    NSString *type = (__bridge NSString *)CGImageSourceGetType(src);
    NSDictionary *props = (__bridge_transfer NSDictionary *)CGImageSourceCopyProperties(src, NULL);
    NSString *size = @"?";
    if (props) {
        NSNumber *w = props[(__bridge NSString *)kCGImagePropertyPixelWidth];
        NSNumber *h = props[(__bridge NSString *)kCGImagePropertyPixelHeight];
        if (w && h) size = [NSString stringWithFormat:@"%@x%@", w, h];
    }
    NSString *r = [NSString stringWithFormat:@"ImageIO %lu帧 type=%@ size=%@ 数据=%lld字节", (unsigned long)count, type ?: @"?", size, (long long)data.length];
    CFRelease(src);
    return r;
}

// v1.18 (item 2): frame counts from all three decoders, so the
// probe can say whether the original is animated at all -
// ImageIO alone exposes only 1 frame for some animated HEIF.
static void DHAnimatedFrameCountsForData(NSData *data, NSUInteger *imageIOCountOut, NSUInteger *yyCountOut, NSUInteger *heicCountOut) {
    NSUInteger io = 0, yy = 0, heic = 0;
    if (data.length) {
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
        if (src) { io = CGImageSourceGetCount(src); CFRelease(src); }
        Class yyCls = NSClassFromString(@"YYImageDecoder");
        if (yyCls && [yyCls respondsToSelector:@selector(decoderWithData:scale:)]) {
            id dec = ((id(*)(id, SEL, NSData *, CGFloat))objc_msgSend)((id)yyCls, @selector(decoderWithData:scale:), data, 1.0);
            if (dec && [dec respondsToSelector:@selector(frameCount)]) yy = ((NSUInteger(*)(id, SEL))objc_msgSend)(dec, @selector(frameCount));
        }
        Class heicCls = NSClassFromString(@"BDImageDecoderHeic");
        if (heicCls) {
            id dec = [heicCls alloc];
            if ([dec respondsToSelector:@selector(initWithData:)]) {
                dec = ((id(*)(id, SEL, NSData *))objc_msgSend)(dec, @selector(initWithData:), data);
                if (dec && [dec respondsToSelector:@selector(imageCount)]) heic = ((NSUInteger(*)(id, SEL))objc_msgSend)(dec, @selector(imageCount));
                // v1.30 (item c): imageCount undercounts some
                // animated HEIF (the v1.28 sticker: every decoder
                // said 1 frame, yet the sticker animates in-app).
                // isAnimation is the decoder's own verdict — if
                // it says animated, count it as 2 so the
                // pre-transcode gate treats it as animated.
                if (heic <= 1 && dec && [dec respondsToSelector:@selector(isAnimation)]) {
                    BOOL anim = ((BOOL(*)(id, SEL))objc_msgSend)(dec, @selector(isAnimation));
                    if (anim) heic = 2;
                }
            }
        }
    }
    if (imageIOCountOut) *imageIOCountOut = io;
    if (yyCountOut) *yyCountOut = yy;
    if (heicCountOut) *heicCountOut = heic;
}

// v1.13: the largest currently displayed image on screen — the
// last resort when downloaded bytes decode to nothing (the album
// page's UIImageView already holds a decoded image). Walks the key
// window for visible UIImageViews with an image and returns the
// biggest one; *infoOut names its class and pixel size for the
// probe, or why nothing was found.
static UIImage *DHLargestDisplayedImage(NSString **infoOut) {
    __block UIImage *best = nil;
    __block CGFloat bestArea = 0;
    __block NSString *bestInfo = nil;
    UIWindow *win = DHKeyWindow();
    if (!win) { if (infoOut) *infoOut = @"无keyWindow"; return nil; }
    NSMutableArray *stack = [NSMutableArray arrayWithObject:win];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)v;
            UIImage *img = iv.image;
            if (img && !iv.hidden && iv.alpha > 0.01 && iv.window) {
                CGFloat area = iv.bounds.size.width * iv.bounds.size.height;
                if (area > bestArea) {
                    bestArea = area;
                    best = img;
                    bestInfo = [NSString stringWithFormat:@"%@ %.0fx%.0f 图%.0fx%.0f", NSStringFromClass([v class]), iv.bounds.size.width, iv.bounds.size.height, img.size.width, img.size.height];
                }
            }
        }
        for (UIView *sub in v.subviews) [stack addObject:sub];
    }
    if (infoOut) *infoOut = best ? bestInfo : @"未找到可用的已显示图片";
    return best;
}

// v1.12: file extension for an HTTP Content-Type, so a download
// whose bytes the sniff table does not know can still be saved
// under the right extension (a file with no/wrong extension is
// what PHPhotosError 3302 often means).
static NSString *DHExtensionForMIMEType(NSString *mime) {
    if (!mime.length) return nil;
    NSString *m = mime.lowercaseString;
    if ([m isEqualToString:@"image/gif"]) return @"gif";
    if ([m isEqualToString:@"image/png"]) return @"png";
    if ([m isEqualToString:@"image/jpeg"]) return @"jpg";
    if ([m isEqualToString:@"image/webp"]) return @"webp";
    if ([m isEqualToString:@"image/heic"]) return @"heic";
    if ([m isEqualToString:@"image/heif"]) return @"heic";
    if ([m isEqualToString:@"image/avif"]) return @"avif";
    if ([m isEqualToString:@"image/vvic"]) return @"avif";
    return nil;
}

// v1.12: compact per-frame-delay summary for the diagnosis probe
// ("0.10,0.10,0.12…" — first 6 values, then an ellipsis when
// there are more).
static NSString *DHDelayListSummary(NSArray *delays) {
    if (![delays isKindOfClass:[NSArray class]] || !delays.count) return @"?";
    NSUInteger shown = MIN((NSUInteger)6, delays.count);
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 0; i < shown; i++) {
        if (i) [s appendString:@","];
        [s appendFormat:@"%.2f", [delays[i] doubleValue]];
    }
    if (delays.count > shown) [s appendString:@"…"];
    return [s copy];
}

// v1.10: save raw image bytes to Photos with an explicit UTI, so a
// GIF keeps its animation. UIImageWriteToSavedPhotosAlbum and a
// fileURL named ".jpg" both store a single static frame; DYYY's
// saveGifToPhotoLibrary uses exactly this call
// (addResourceWithType:Photo data: + UTI com.compuserve.gif).
// Unsupported formats (webp) report NO via completion so the
// caller can fall back to the frame rebuild.

// v1.11: quiet raw-data save (no toast — the download pipeline's
// capsule already reports the outcome).
static void DHSaveRawDataToPhotosQuiet(NSData *data, NSString *uti, void (^completion)(BOOL success, NSError *error)) {
    if (!data.length || !uti.length) { if (completion) completion(NO, nil); return; }
    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
        PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];
        PHAssetResourceCreationOptions *opts = [[PHAssetResourceCreationOptions alloc] init];
        opts.uniformTypeIdentifier = uti;
        [req addResourceWithType:PHAssetResourceTypePhoto data:data options:opts];
    } completionHandler:^(BOOL success, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(success, error); });
    }];
}

// v1.12: rebuild a real GIF from raw animated bytes with Douyin's
// bundled YYImageDecoder (DYYY's convertWebpToGifSafely /
// DYYYUtilsConvertAnimatedDataWithYYDecoder route, same
// frameAtIndex:decodeForDisplay: + per-frame duration read).
// ImageIO may decode a webp but expose only its first frame (or
// none at all), so the ImageIO transcode alone can still land a
// static image; the libwebp-backed YYImage decoder is the
// authority for webp frames. The class is resolved at runtime via
// NSClassFromString (no link-time dependency); frame image and
// duration are read with the file's safe KVC helper, so a missing
// selector degrades to "no frames" instead of a crash. Runs
// synchronously like the ImageIO transcode below; the Photos save
// itself stays async. Returns YES when it took over saving
// (completion is then called exactly once with a probe-ready
// reason); NO when the decoder class is missing or yields fewer
// than 2 frames — *noteOut then carries the short cause for the
// diagnosis probe.
// v1.22 (item 6): GIF入库 + PHAsset校验。DYYY的saveAnimatedSticker用的是
// saveGIFToPhotoLibrary(fileURL, options:nil)——不带UTI；saveHeifSticker
// 转GIF后同样fileURL直存；只有saveGifToPhotoLibrary(data + UTI
// com.compuserve.gif)才强制GIF。所以DYYY的路不能照抄：这里一律先校验
// GIF数据（头/尾/帧数），再用data + 显式GIF UTI入库，然后取占位符的
// localIdentifier查PHAsset的uniformTypeIdentifier，确实是
// com.compuserve.gif才算成功；否则如实报告，不写“已保存 GIF”。
static void DHSaveGIFDataToPhotosVerified(NSData *gifData, NSString *detailPrefix, void (^completion)(BOOL success, BOOL verifiedGIF, NSString *detail)) {

    if (!gifData.length || !DHGIFDataIsValid(gifData)) {
        if (completion) completion(NO, NO, @"GIF数据无效（头/尾/帧数校验失败）");
        return;
    }
    __block NSString *localId = nil;
    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
        PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];
        PHAssetResourceCreationOptions *opts = [[PHAssetResourceCreationOptions alloc] init];
        opts.uniformTypeIdentifier = @"com.compuserve.gif";
        [req addResourceWithType:PHAssetResourceTypePhoto data:gifData options:opts];
        localId = req.placeholderForCreatedAsset.localIdentifier;
    } completionHandler:^(BOOL success, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!success) {
                if (completion) completion(NO, NO, [NSString stringWithFormat:@"GIF入库失败 code=%ld %@", (long)error.code, error.localizedDescription ?: @"?"]);
                return;
            }
            NSString *uti = nil;
            if (localId.length) {
                PHAsset *asset = [PHAsset fetchAssetsWithLocalIdentifiers:@[localId] options:nil].firstObject;
                uti = [[PHAssetResource assetResourcesForAsset:asset].firstObject uniformTypeIdentifier];
            }
            BOOL verified = [uti isEqualToString:@"com.compuserve.gif"];
            if (completion) completion(YES, verified, [NSString stringWithFormat:@"%@ GIF %lld字节 入库格式=com.compuserve.gif 校验=%@", detailPrefix ?: @"", (long long)gifData.length, verified ? @"com.compuserve.gif ✓" : [NSString stringWithFormat:@"%@（不是GIF！）", uti ?: @"取不到asset"]]);
        });
    }];
}
static BOOL DHTrySaveAnimatedDataViaYYDecoder(NSData *data, NSString *format, NSString **noteOut, void (^completion)(BOOL success, NSString *reason)) {
    if (!data.length || !completion) { if (noteOut) *noteOut = @"无数据"; return NO; }
    Class decoderClass = NSClassFromString(@"YYImageDecoder");
    if (!decoderClass || ![decoderClass respondsToSelector:@selector(decoderWithData:scale:)]) {
        if (noteOut) *noteOut = @"YYImageDecoder类缺失";
        return NO;
    }
    // The class is only ever reached via NSClassFromString; the
    // factory call goes through objc_msgSend (this file's usual
    // pattern for runtime-only selectors) so no interface
    // declaration is needed.
    id decoder = ((id(*)(id, SEL, NSData *, CGFloat))objc_msgSend)((id)decoderClass, @selector(decoderWithData:scale:), data, 1.0);
    NSUInteger frameCount = 0;
    if ([decoder respondsToSelector:@selector(frameCount)]) frameCount = ((NSUInteger(*)(id, SEL))objc_msgSend)(decoder, @selector(frameCount));
    if (frameCount == 0) {
        if (noteOut) *noteOut = @"YYImageDecoder 0帧";
        return NO;
    }
    if (frameCount == 1) {
        // One frame is not an animation: leave it to the caller's
        // single-frame JPEG path instead of building a 1-frame GIF.
        if (noteOut) *noteOut = @"YYImageDecoder 仅1帧";
        return NO;
    }
    // v1.37 (item ④): collect first — same declared-vs-added
    // Finalize failure as the HEIC decoder had.
    NSMutableArray<UIImage *> *collected = [NSMutableArray arrayWithCapacity:frameCount];
    NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:frameCount];
    SEL frameSel = NSSelectorFromString(@"frameAtIndex:decodeForDisplay:");
    for (NSUInteger i = 0; i < frameCount; i++) {
        id frameObj = nil;
        if ([decoder respondsToSelector:frameSel]) frameObj = ((id(*)(id, SEL, NSUInteger, BOOL))objc_msgSend)(decoder, frameSel, i, YES);
        UIImage *fImage = DHValueForKeySafe(frameObj, @"image");
        if (![fImage isKindOfClass:[UIImage class]] || !fImage.CGImage) continue;
        double delay = 0.1;
        NSNumber *dNum = DHValueForKeySafe(frameObj, @"duration");
        // DYYY's rule: a missing, non-finite or < 0.01s delay
        // becomes the 0.1s default instead of a 0-delay frame.
        if ([dNum isKindOfClass:[NSNumber class]] && isfinite(dNum.doubleValue) && dNum.doubleValue >= 0.01) delay = dNum.doubleValue;
        [collected addObject:fImage];
        [delays addObject:@(delay)];
    }
    NSUInteger added = collected.count;
    if (added < 2) {
        if (noteOut) *noteOut = [NSString stringWithFormat:@"YYImageDecoder 实际可取 %lu 帧", (unsigned long)added];
        return NO;
    }
    NSMutableData *gifData = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)gifData, (CFStringRef)@"com.compuserve.gif", added, NULL);
    if (!dest) { if (noteOut) *noteOut = @"GIF目标创建失败"; return NO; }
    NSDictionary *gifProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @0}};
    CGImageDestinationSetProperties(dest, (__bridge CFDictionaryRef)gifProps);
    for (NSUInteger i = 0; i < added; i++) {
        NSDictionary *frameProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: delays[i]}};
        CGImageDestinationAddImage(dest, collected[i].CGImage, (__bridge CFDictionaryRef)frameProps);
    }
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    if (!ok || !gifData.length) { if (noteOut) *noteOut = [NSString stringWithFormat:@"YYImageDecoder %lu帧但GIF重建失败", (unsigned long)added]; return NO; }
    // v1.15 (DYKiller 7d): strict GIF validation — a truncated
    // stream can still finalize; require GIF8 header + trailer +
    // the frame count ImageIO sees, before anything is saved.
    if (!DHGIFDataIsValid(gifData)) { if (noteOut) *noteOut = @"GIF校验失败（截断或帧数不符）"; return NO; }
    NSString *fmtLabel = format ?: @"?";
    NSString *delaySummary = DHDelayListSummary(delays);
    NSUInteger savedFrames = added;
    long long gifBytes = (long long)gifData.length;
    DHSaveGIFDataToPhotosVerified(gifData, [NSString stringWithFormat:@"原格式%@→GIF，YYImageDecoder %lu帧 %lld字节，延时%@", fmtLabel, (unsigned long)savedFrames, gifBytes, delaySummary], ^(BOOL vSuccess, BOOL verifiedGIF, NSString *detail) {
        if (vSuccess && verifiedGIF) completion(YES, [NSString stringWithFormat:@"已按动图保存（%@，校验GIF ✓）", detail]);
        else if (vSuccess) completion(YES, [NSString stringWithFormat:@"已保存，GIF校验失败：%@", detail]);
        else completion(NO, [NSString stringWithFormat:@"YYImageDecoder转码GIF入库失败 %@", detail]);
    });
    return YES;
}

// v1.18 (item 8): UTI for the original file format — static
// images are stored with their own UTI, never flattened to
// JPEG unless Photos rejects the raw bytes. (Declared in
// chunk 1, defined here.)
static NSString *DHUTIForImageFormat(NSString *format) {
    format = DHNormalizeImageFormat(format);
    if ([format isEqualToString:@"gif"]) return @"com.compuserve.gif";
    if ([format isEqualToString:@"png"]) return @"public.png";
    if ([format isEqualToString:@"jpg"]) return @"public.jpeg";
    if ([format isEqualToString:@"heic"]) return @"public.heic";
    if ([format isEqualToString:@"webp"]) return @"org.webmproject.webp";
    if ([format isEqualToString:@"avif"]) return @"public.avif";
    return nil;
}

// v1.37 (item ⑤): per-frame delay the DYKiller way
// (DKMediaFormat.m DKFrameDelay, verbatim) — GIF, WebP and APNG
// dictionaries in turn, Unclamped first, then the plain value.
// The old code read p[@"WebP"][@"DelayTime"], whose key does not
// exist, so every frame fell back to 0.1s and the animation ran
// at the wrong speed. (No HEICS group: the HEIC decoder path
// uses the decoder's own frameDelayAtIndex:, not ImageIO
// properties — this fix lives in the ImageIO branch only.)
static double DHFrameDelayFromImageSource(CGImageSourceRef src, size_t index) {
    if (!src) return 0.1;
    NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, index, NULL));
    if (![props isKindOfClass:[NSDictionary class]]) return 0.1;
    NSArray *groups = @[
        @[(__bridge NSString *)kCGImagePropertyGIFDictionary, (__bridge NSString *)kCGImagePropertyGIFUnclampedDelayTime, (__bridge NSString *)kCGImagePropertyGIFDelayTime],
        @[(__bridge NSString *)kCGImagePropertyWebPDictionary, (__bridge NSString *)kCGImagePropertyWebPUnclampedDelayTime, (__bridge NSString *)kCGImagePropertyWebPDelayTime],
        @[(__bridge NSString *)kCGImagePropertyPNGDictionary, (__bridge NSString *)kCGImagePropertyAPNGUnclampedDelayTime, (__bridge NSString *)kCGImagePropertyAPNGDelayTime],
    ];
    for (NSArray *group in groups) {
        NSDictionary *dict = props[group[0]];
        if (![dict isKindOfClass:[NSDictionary class]]) continue;
        for (NSUInteger k = 1; k < group.count; k++) {
            double delay = [dict[group[k]] doubleValue];
            if (delay > 0) return delay;
        }
    }
    return 0.1;
}

// v1.11: transcode image bytes ImageIO can decode but PhotoKit's
// file-URL save rejects (webp/heic from Douyin's CDN — the usual
// reason a plain image save ended in "存相册失败"). Animated
// sources (frame count > 1) are rebuilt into a GIF with per-frame
// delays; a single frame becomes JPEG. Returns YES when it took
// over saving (completion is then called exactly once with a short
// reason for the probe); NO when the bytes cannot even be decoded
// (caller falls back to the UIImage single-frame path).
static BOOL DHTrySaveImageDataTranscoded(NSData *data, NSString *format, BOOL expectAnimated, NSString **decodeNoteOut, void (^completion)(BOOL success, NSString *reason)) {
    if (!data.length || !completion) return NO;
    format = DHNormalizeImageFormat(format);
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) {
        // v1.12: ImageIO cannot even open the bytes — the YYImage
        // decoder (libwebp-backed) is the second opinion before
        // giving up. *decodeNoteOut names the cause either way.
        NSString *yyNote = nil;
        if (([format isEqualToString:@"heic"] || [format isEqualToString:@"heif"]) && DHTrySaveAnimatedDataViaHeicDecoder(data, format, &yyNote, completion)) return YES;
        if (DHTrySaveAnimatedDataViaYYDecoder(data, format, &yyNote, completion)) return YES;
        if (decodeNoteOut) *decodeNoteOut = [NSString stringWithFormat:@"ImageIO无法创建解码源；%@", yyNote ?: @"?"];
        return NO;
    }
    size_t count = CGImageSourceGetCount(src);
    if (count == 0) {
        CFRelease(src);
        NSString *yyNote = nil;
        if (([format isEqualToString:@"heic"] || [format isEqualToString:@"heif"]) && DHTrySaveAnimatedDataViaHeicDecoder(data, format, &yyNote, completion)) return YES;
        if (DHTrySaveAnimatedDataViaYYDecoder(data, format, &yyNote, completion)) return YES;
        if (decodeNoteOut) *decodeNoteOut = [NSString stringWithFormat:@"ImageIO 0帧；%@", yyNote ?: @"?"];
        return NO;
    }
    NSString *fmtLabel = format ?: @"?";
    if (count > 1) {
        NSMutableData *gifData = [NSMutableData data];
        // v1.28 (item 6): HEIF frames go through the host's own
        // BDImageDecoderHeic first — ImageIO reports 1 frame for
        // animated HEIF, so the ImageIO rebuild below would keep
        // only the first frame. When the HEIC decoder declines
        // (1 frame / no class) the ImageIO rebuild still runs.
        if ([format isEqualToString:@"heic"]) {
            NSString *heicNote = nil;
            if (DHTrySaveAnimatedDataViaHeicDecoder(data, format, &heicNote, completion)) { CFRelease(src); return YES; }
            if (decodeNoteOut) *decodeNoteOut = [NSString stringWithFormat:@"ImageIO %lu帧；%@", (unsigned long)count, heicNote ?: @"?"];
        }
        // v1.37 (item ④): collect the frames that decode first,
        // then create the destination with the real count — a
        // skipped nil frame used to make Finalize fail.
        // v1.37 (item ⑤): delays via DHFrameDelayFromImageSource
        // (DYKiller DKFrameDelay) — the old WebP read used the
        // wrong dictionary key and always fell back to 0.1s.
        CGImageRef *collected = (CGImageRef *)calloc(count, sizeof(CGImageRef));
        NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:count];
        NSUInteger added = 0;
        for (size_t i = 0; i < count; i++) {
            CGImageRef frame = CGImageSourceCreateImageAtIndex(src, i, NULL);
            if (!frame) continue;
            collected[added] = frame;
            [delays addObject:@(DHFrameDelayFromImageSource(src, i))];
            added++;
        }
        if (added < 2) {
            for (NSUInteger i = 0; i < added; i++) CGImageRelease(collected[i]);
            free(collected);
            CFRelease(src);
            return NO;
        }
        CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)gifData, (CFStringRef)@"com.compuserve.gif", added, NULL);
        if (!dest) {
            for (NSUInteger i = 0; i < added; i++) CGImageRelease(collected[i]);
            free(collected);
            CFRelease(src);
            return NO;
        }
        NSDictionary *gifProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @0}};
        CGImageDestinationSetProperties(dest, (__bridge CFDictionaryRef)gifProps);
        for (NSUInteger i = 0; i < added; i++) {
            NSDictionary *frameProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: delays[i]}};
            CGImageDestinationAddImage(dest, collected[i], (__bridge CFDictionaryRef)frameProps);
            CGImageRelease(collected[i]);
        }
        free(collected);
        BOOL ok = CGImageDestinationFinalize(dest);
        CFRelease(dest);
        CFRelease(src);
        if (!ok || !gifData.length) return NO;
        NSString *delaySummary = DHDelayListSummary(delays);
        long long gifBytes = (long long)gifData.length;
        NSUInteger savedFrames = added;
        DHSaveGIFDataToPhotosVerified(gifData, [NSString stringWithFormat:@"原格式%@→GIF，ImageIO %lu帧 %lld字节，延时%@", fmtLabel, (unsigned long)savedFrames, gifBytes, delaySummary], ^(BOOL vSuccess, BOOL verifiedGIF, NSString *detail) {
            if (vSuccess && verifiedGIF) completion(YES, [NSString stringWithFormat:@"已按动图保存（%@，校验GIF ✓）", detail]);
            else if (vSuccess) completion(YES, [NSString stringWithFormat:@"已保存，GIF校验失败：%@", detail]);
            else completion(NO, [NSString stringWithFormat:@"动图转码GIF入库失败 %@", detail]);
        });
        return YES;
    }
    // v1.12: ImageIO may expose only the first frame of an animated
    // webp/avif — before flattening to JPEG, let the YYImage
    // decoder try to recover the real frame list.
    // v1.13: heic too (animated HEIF stickers).
    if ([format isEqualToString:@"webp"] || [format isEqualToString:@"avif"] || [format isEqualToString:@"heic"]) {
        NSString *yyNote = nil;
        if (([format isEqualToString:@"heic"] || [format isEqualToString:@"heif"]) && DHTrySaveAnimatedDataViaHeicDecoder(data, format, &yyNote, completion)) { CFRelease(src); return YES; }
        if (DHTrySaveAnimatedDataViaYYDecoder(data, format, &yyNote, completion)) { CFRelease(src); return YES; }
        if (decodeNoteOut) *decodeNoteOut = [NSString stringWithFormat:@"ImageIO仅1帧；%@", yyNote ?: @"?"];
    }
    CGImageRef frame = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    if (!frame) return NO;
    // v1.37 (item ③): animation was promised but only one frame
    // could be decoded — do not store it as a static image and
    // report success; decline so the caller falls back (pipeline:
    // next candidate / "没拿到动图"; original-bytes path: frame
    // rebuild).
    if (expectAnimated) {
        CGImageRelease(frame);
        if (decodeNoteOut) *decodeNoteOut = @"仅1帧，没拿到动图";
        return NO;
    }
    // v1.18 (item 8): static images keep their original file —
    // PNG stays PNG, HEIF stays HEIF, webp stays webp. Encode
    // the JPEG fallback first (synchronously), then try the
    // raw bytes with their own UTI; JPEG is used only if
    // Photos rejects the raw data. Animated sources never
    // reach this tail (they are rebuilt into GIF above).
    NSMutableData *jpgData = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpgData, (CFStringRef)@"public.jpeg", 1, NULL);
    BOOL jpgOK = NO;
    if (dest) {
        NSDictionary *props = @{(__bridge NSString *)kCGImageDestinationLossyCompressionQuality: @0.92};
        CGImageDestinationAddImage(dest, frame, (__bridge CFDictionaryRef)props);
        jpgOK = CGImageDestinationFinalize(dest);
        CFRelease(dest);
    }
    CGImageRelease(frame);
    NSString *rawUTI = DHUTIForImageFormat(format);
    if (!rawUTI.length) {
        // Unknown format: keep the old JPEG behaviour.
        if (!jpgOK || !jpgData.length) return NO;
        DHSaveRawDataToPhotosQuiet(jpgData, @"public.jpeg", ^(BOOL success, NSError *error) {
            if (success) completion(YES, [NSString stringWithFormat:@"已按JPEG保存（原格式%@，仅1帧）", fmtLabel]);
            else completion(NO, [NSString stringWithFormat:@"转码入库失败 code=%ld %@", (long)error.code, error.localizedDescription ?: @"?"]);
        });
        return YES;
    }
    DHSaveRawDataToPhotosQuiet(data, rawUTI, ^(BOOL success, NSError *error) {
        if (success) {
            completion(YES, [NSString stringWithFormat:@"已按原格式%@保存（仅1帧）", fmtLabel]);
        } else if (jpgOK && jpgData.length) {
            DHSaveRawDataToPhotosQuiet(jpgData, @"public.jpeg", ^(BOOL jpgSuccess, NSError *jpgError) {
                if (jpgSuccess) completion(YES, [NSString stringWithFormat:@"原格式%@直存失败，已按JPEG保存（仅1帧）", fmtLabel]);
                else completion(NO, [NSString stringWithFormat:@"原格式%@直存失败 code=%ld；JPEG入库也失败 code=%ld %@", fmtLabel, (long)error.code, (long)jpgError.code, jpgError.localizedDescription ?: @"?"]);
            });
        } else {
            completion(NO, [NSString stringWithFormat:@"原格式%@直存失败 code=%ld；%@；JPEG转码也失败", fmtLabel, (long)error.code, error.localizedDescription ?: @"?"]);
        }
    });
    return YES;
}
static void DHSaveImageDataToPhotos(NSData *data, NSString *format, NSString *sourceLabel, BOOL expectAnimated, void (^completion)(BOOL success)) {
    if (!data.length) {
        if (completion) completion(NO);
        return;
    }
    NSString *uti = nil;
    if ([format isEqualToString:@"gif"]) uti = @"com.compuserve.gif";
    else if ([format isEqualToString:@"png"]) uti = @"public.png";
    else if ([format isEqualToString:@"jpg"]) uti = @"public.jpeg";
    else if ([format isEqualToString:@"heic"]) uti = @"public.heic";
    // v1.13: this function only serves sticker original files
    // (bd_webURL / animatedImageData), so heic/avif go through the
    // transcode first too — a HEIF sticker must land as a GIF, not
    // as a stored HEIF (09:58:16 UTC report: 121665 bytes heif,
    // "已保存到相册" but not a GIF).
    if (!uti || [format isEqualToString:@"webp"] || [format isEqualToString:@"heic"] || [format isEqualToString:@"avif"]) {
        // v1.11: webp (Douyin's usual sticker/image format) has no
        // PhotoKit UTI, and an unknown format may still decode —
        // transcode instead of refusing outright: animated -> GIF,
        // still -> JPEG. NO means the caller falls back to frame
        // rebuild.
        // v1.12: the transcode now tries YYImageDecoder frames
        // after ImageIO (see DHTrySaveImageDataTranscoded), and
        // the probe keeps the decode cause when nothing worked.
        __block NSString *decodeNote = nil;
        BOOL tookOver = DHTrySaveImageDataTranscoded(data, format, expectAnimated, &decodeNote, ^(BOOL ok, NSString *reason) {
            if (ok) {
                dhStickerProbe = [NSString stringWithFormat:@"表情原文件 来源=%@ 格式=%@ 大小=%lld字节 入库=%@", sourceLabel ?: @"?", format ?: @"?", (long long)data.length, reason ?: @"已保存"];
                DHShowToast([reason containsString:@"GIF校验失败"] ? @"已保存，但相册里不是 GIF" : ((ok && [reason containsString:@"动图"]) ? @"已保存 GIF" : @"已保存到相册"));
            } else {
                dhStickerProbe = [NSString stringWithFormat:@"表情原文件 来源=%@ 格式=%@ 大小=%lld字节 入库=转码失败 %@，转重建", sourceLabel ?: @"?", format ?: @"?", (long long)data.length, reason ?: @"?"];
            }
            if (completion) completion(ok);
        });
        if (tookOver) return;
        dhStickerProbe = [NSString stringWithFormat:@"表情原文件 格式=%@ 大小=%lld字节 入库=相册不支持该格式且解码失败（%@），转重建", format ?: @"?", (long long)data.length, decodeNote ?: @"?"];
        if (completion) completion(NO);
        return;
    }
    if ([format isEqualToString:@"gif"]) {
        // v1.22 (item 6): GIF原文件也要验 — UTI写对了也不等于相册里
        // 就是GIF，入库后查PHAsset的uniformTypeIdentifier才算数。
        DHSaveGIFDataToPhotosVerified(data, [NSString stringWithFormat:@"表情原文件 来源=%@ 格式=gif 大小=%lld字节", sourceLabel ?: @"?", (long long)data.length], ^(BOOL vSuccess, BOOL verifiedGIF, NSString *detail) {
            if (vSuccess && verifiedGIF) {
                dhStickerProbe = [detail copy];
                DHShowToast(@"已保存 GIF");
            } else if (vSuccess) {
                dhStickerProbe = [detail copy];
                DHShowToast(@"已保存，但相册里不是 GIF");
            } else {
                dhStickerProbe = [NSString stringWithFormat:@"表情原文件 来源=%@ 格式=gif 大小=%lld字节 入库失败 %@", sourceLabel ?: @"?", (long long)data.length, detail ?: @"?"];
                DHShowToast(@"保存到相册失败");
            }
            if (completion) completion(vSuccess && verifiedGIF);
        });
        return;
    }
    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
        PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];
        PHAssetResourceCreationOptions *opts = [[PHAssetResourceCreationOptions alloc] init];
        opts.uniformTypeIdentifier = uti;
        [req addResourceWithType:PHAssetResourceTypePhoto data:data options:opts];
    } completionHandler:^(BOOL success, NSError *phError) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (success) {
                dhStickerProbe = [NSString stringWithFormat:@"表情原文件 来源=%@ 格式=%@ 大小=%lld字节 入库=原文件+UTI 已保存到相册",
                    sourceLabel ?: @"?", format ?: @"?", (long long)data.length];
                DHShowToast([format isEqualToString:@"gif"] ? @"已保存 GIF" : @"已保存到相册");
            } else {
                dhStickerProbe = [NSString stringWithFormat:@"表情原文件 来源=%@ 格式=%@ 大小=%lld字节 入库失败 %@",
                    sourceLabel ?: @"?", format ?: @"?", (long long)data.length, phError.localizedDescription ?: @"?"];
                DHShowToast(@"保存到相册失败");
            }
            if (completion) completion(success);
        });
    }];
}


// v1.37: cheap animated check — frame count only, no frame
// materialisation (DHAnimatedFramesFromImage builds every frame).
static NSUInteger DHAnimatedImageFrameCount(UIImage *image) {
    if (!image) return 0;
    SEL countSel = NSSelectorFromString(@"animatedImageFrameCount");
    if ([image respondsToSelector:countSel]) return ((NSUInteger(*)(id, SEL))objc_msgSend)(image, countSel);
    NSArray *imgs = image.images;
    return [imgs isKindOfClass:[NSArray class]] ? imgs.count : 0;
}

// v1.12: frame list + per-frame delays for a decoded animated
// image. YYImage/BDImage expose animatedImageFrameCount /
// animatedImageFrameAtIndex: / animatedImageDurationAtIndex:
// (DYYY's getDuration reads the same selectors); a plain UIImage
// exposes images + duration. image.images is nil for
// YYImage/BDImage, which is why the old rebuild always saved one
// static frame for them. Returns the frame count (0 when the image
// has no frames at all); *sourceOut names the route used.
static NSUInteger DHAnimatedFramesFromImage(UIImage *image, NSArray **framesOut, NSArray **delaysOut, NSString **sourceOut) {
    if (!image) return 0;
    SEL countSel = NSSelectorFromString(@"animatedImageFrameCount");
    SEL frameSel = NSSelectorFromString(@"animatedImageFrameAtIndex:");
    SEL durSel = NSSelectorFromString(@"animatedImageDurationAtIndex:");
    if ([image respondsToSelector:countSel] && [image respondsToSelector:frameSel]) {
        NSUInteger n = ((NSUInteger(*)(id, SEL))objc_msgSend)(image, countSel);
        if (n > 0) {
            NSMutableArray *fs = [NSMutableArray arrayWithCapacity:n];
            NSMutableArray *ds = [NSMutableArray arrayWithCapacity:n];
            BOOL hasDur = [image respondsToSelector:durSel];
            for (NSUInteger i = 0; i < n; i++) {
                UIImage *f = ((UIImage *(*)(id, SEL, NSUInteger))objc_msgSend)(image, frameSel, i);
                if (![f isKindOfClass:[UIImage class]]) continue;
                [fs addObject:f];
                double d = 0.1;
                if (hasDur) {
                    CGFloat dd = ((CGFloat(*)(id, SEL, NSUInteger))objc_msgSend)(image, durSel, i);
                    if (isfinite(dd) && dd >= 0.01) d = dd;
                }
                [ds addObject:@(d)];
            }
            if (fs.count) {
                if (framesOut) *framesOut = [fs copy];
                if (delaysOut) *delaysOut = [ds copy];
                if (sourceOut) *sourceOut = @"YYImage帧";
                return fs.count;
            }
        }
    }
    NSArray *imgs = image.images;
    if ([imgs isKindOfClass:[NSArray class]] && imgs.count) {
        if (framesOut) *framesOut = imgs;
        if (delaysOut) {
            NSMutableArray *ds = [NSMutableArray arrayWithCapacity:imgs.count];
            BOOL perFrame = [image respondsToSelector:durSel];
            double uniform = (image.duration > 0 && imgs.count) ? image.duration / (double)imgs.count : 0.1;
            for (NSUInteger i = 0; i < imgs.count; i++) {
                double d = uniform;
                if (perFrame) {
                    CGFloat dd = 0;
                    @try { dd = ((CGFloat(*)(id, SEL, NSUInteger))objc_msgSend)(image, durSel, i); } @catch (NSException *e) { dd = 0; }
                    if (dd > 0.01) d = dd;
                }
                [ds addObject:@(d)];
            }
            *delaysOut = [ds copy];
        }
        if (sourceOut) *sourceOut = @"images";
        return imgs.count;
    }
    return 0;
}

// v1.10: frame rebuild, extracted from DHSaveStickerView so the
// original-file paths can fall back to it. Delays are per-frame
// when the image exposes animatedImageDurationAtIndex: (DYYY's
// getDuration reads the same selector); otherwise uniform.
// v1.11: expectAnimated — when the caller expected an animated
// sticker but only one frame could be rebuilt, say so
// ("已存为静态图（原动图取不到）") instead of claiming the GIF
// was saved.
// v1.37: animatedOnly — animation was promised (animated URLs
// existed); a 1-frame rebuild is a failure ("没拿到动图"), not
// a static save.
static void DHSaveStickerFramesExpectAnimated(UIImage *image, BOOL expectAnimated, BOOL animatedOnly) {
    if (!image) { DHShowToast(@"拿不到表情图片"); return; }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        // v1.12: frames via YYImage/BDImage selectors first —
        // image.images is nil for them, which is why the old
        // rebuild always saved one static frame.
        NSArray *frames = nil;
        NSArray *delays = nil;
        NSString *frameSource = nil;
        NSUInteger frameCount = DHAnimatedFramesFromImage(image, &frames, &delays, &frameSource);
        if (!frameCount) { frames = @[image]; frameCount = 1; }
        // v1.37 (item ③): animation was promised but only one
        // frame could be rebuilt — do not store it as a static
        // image; say so instead.
        if (animatedOnly && frameCount <= 1) {
            dispatch_async(dispatch_get_main_queue(), ^{
                dhStickerProbe = @"表情长按重建GIF 内存只有 1 帧，没拿到动图";
                DHShowToast(@"没拿到动图");
            });
            return;
        }
        NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"dh_sticker_%@.%@", [[NSProcessInfo processInfo] globallyUniqueString], frameCount > 1 ? @"gif" : @"png"]];
        BOOL ok = NO;
        BOOL perFrame = (delays.count == frameCount && frameCount > 1);
        long long gifBytes = 0;
        if (frameCount > 1) {
            CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:tmpPath], (CFStringRef)@"com.compuserve.gif", frameCount, NULL);
            if (dest) {
                NSDictionary *gifProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @0}};
                CGImageDestinationSetProperties(dest, (__bridge CFDictionaryRef)gifProps);
                NSTimeInterval dur = image.duration > 0 ? image.duration : 1.0;
                double uniformDelay = dur / (double)frameCount;
                for (NSUInteger fi = 0; fi < frameCount; fi++) {
                    UIImage *f = frames[fi];
                    double delay = perFrame ? [delays[fi] doubleValue] : uniformDelay;
                    NSDictionary *frameProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: @(delay)}};
                    if (f.CGImage) CGImageDestinationAddImage(dest, f.CGImage, (__bridge CFDictionaryRef)frameProps);
                }
                ok = CGImageDestinationFinalize(dest);
                CFRelease(dest);
                if (ok) {
                    NSNumber *sz = [[NSFileManager defaultManager] attributesOfItemAtPath:tmpPath error:nil][NSFileSize];
                    gifBytes = [sz longLongValue];
                }
            }
        } else {
            NSData *data = UIImagePNGRepresentation(image);
            ok = data ? [data writeToFile:tmpPath atomically:YES] : NO;
        }
        if (!ok) {
            dispatch_async(dispatch_get_main_queue(), ^{ DHShowToast(@"表情保存失败"); });
            return;
        }
        if (frameCount > 1) {
            // v1.22 (item 6): rebuilt GIF goes through the verified
            // save (explicit GIF UTI + PHAsset UTI check) — the old
            // fileURL save with options:nil never proved the album
            // actually holds a GIF. Only a verified GIF toasts GIF.
            NSData *gifFileData = [NSData dataWithContentsOfFile:tmpPath];
            [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
            DHSaveGIFDataToPhotosVerified(gifFileData, [NSString stringWithFormat:@"表情长按重建GIF %ld帧 %@ 延时%@", (long)frameCount, frameSource ?: @"?", perFrame ? @"逐帧延时" : @"均匀延时"], ^(BOOL vSuccess, BOOL verifiedGIF, NSString *detail) {
                if (vSuccess && verifiedGIF) {
                    dhCommentSaveProbe = [NSString stringWithFormat:@"表情长按 %ld帧 已保存 GIF", (long)frameCount];
                    dhStickerProbe = [detail copy];
                    DHShowToast(@"已保存 GIF");
                } else if (vSuccess) {
                    dhCommentSaveProbe = [NSString stringWithFormat:@"表情长按 %ld帧 已保存但不是GIF", (long)frameCount];
                    dhStickerProbe = [detail copy];
                    DHShowToast(@"已保存，但相册里不是 GIF");
                } else {
                    dhCommentSaveProbe = [NSString stringWithFormat:@"表情长按 存相册失败 %@", detail ?: @"?"];
                    DHShowToast(@"保存到相册失败");
                }
            });
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetCreationRequest *req = [PHAssetCreationRequest creationRequestForAsset];
            [req addResourceWithType:PHAssetResourceTypePhoto fileURL:[NSURL fileURLWithPath:tmpPath] options:nil];
        } completionHandler:^(BOOL success, NSError *phError) {
            [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (success) {
                    BOOL singleStatic = expectAnimated && frameCount <= 1;
                    dhCommentSaveProbe = [NSString stringWithFormat:@"表情长按 %ld帧 %@", (long)frameCount, singleStatic ? @"已存为静态图（原动图取不到）" : @"已保存 GIF"];
                    dhStickerProbe = [NSString stringWithFormat:@"表情长按重建GIF %ld帧 %@ %@ 延时%@ GIF %lld字节 %@", (long)frameCount, frameSource ?: @"?", perFrame ? @"逐帧延时" : @"均匀延时", DHDelayListSummary(delays), gifBytes, singleStatic ? @"单帧（原动图取不到）" : @"已保存到相册"];
                    DHShowToast(singleStatic ? @"已存为静态图（原动图取不到）" : @"已保存 GIF");
                } else {
                    dhCommentSaveProbe = [NSString stringWithFormat:@"表情长按 存相册失败 %@", phError.localizedDescription];
                    DHShowToast(@"保存到相册失败");
                }
            });
        }];
    });
}

// v1.11: original-file URL of a comment's sticker, straight from
// the comment model (does not depend on the sticker view's image
// object, which often carries no animated bytes at all). Field
// order follows DHHandleCommentLongPressSave: sticker
// animateURLModel -> staticURLModel -> thumbnailURLModel ->
// animate_url / static_url strings, then decoratedEmojiInfo.
static NSString *DHStickerModelURLString(id comment, NSString **sourceOut) {
    if (!comment) return nil;
    id sticker = DHValueForKeySafe(comment, @"sticker");
    if (sticker) {
        for (NSString *key in @[@"animateURLModel", @"staticURLModel", @"thumbnailURLModel"]) {
            NSString *u = DHOriginURLString(DHValueForKeySafe(sticker, key));
            if (u.length) { if (sourceOut) *sourceOut = [@"sticker." stringByAppendingString:key]; return u; }
        }
        for (NSString *key in @[@"animate_url", @"static_url"]) {
            id v = DHValueForKeySafe(sticker, key);
            if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) { if (sourceOut) *sourceOut = [@"sticker." stringByAppendingString:key]; return v; }
        }
    }
    id emojiInfo = DHValueForKeySafe(comment, @"decoratedEmojiInfo");
    if ([emojiInfo isKindOfClass:[NSArray class]]) {
        for (id e in (NSArray *)emojiInfo) {
            for (NSString *key in @[@"animateURLModel", @"staticURLModel"]) {
                NSString *u = DHOriginURLString(DHValueForKeySafe(e, key));
                if (u.length) { if (sourceOut) *sourceOut = [@"decoratedEmojiInfo." stringByAppendingString:key]; return u; }
            }
            id urlList = DHValueForKeySafe(e, @"urlList");
            if ([urlList isKindOfClass:[NSArray class]] && [(NSArray *)urlList count] > 0) {
                NSString *u = DHURLStringFromURLValue([(NSArray *)urlList objectAtIndex:0]);
                if (u.length) { if (sourceOut) *sourceOut = @"decoratedEmojiInfo.urlList"; return u; }
            }
        }
    }
    return nil;
}

// v1.11: the long-pressed comment for a sticker view, found by
// walking up the superview chain for a cell carrying a comment
// model with a sticker / emoji info / image list.
static id DHCommentForStickerView(UIView *view) {
    UIView *v = view;
    for (int i = 0; i < 10 && v; i++, v = v.superview) {
        for (NSString *key in @[@"commentModel", @"comment", @"model"]) {
            id c = DHValueForKeySafe(v, key);
            if (!c) continue;
            if (DHValueForKeySafe(c, @"sticker") || DHValueForKeySafe(c, @"decoratedEmojiInfo") || DHValueForKeySafe(c, @"imageList")) return c;
        }
    }
    return nil;
}

// ---------- v1.6: comment sticker long-press (UIMenu entry) ----------
// The sticker view captured in CommentCellStickerComponent.
// handleLongPressWithGes: is a YYAnimatedImageView (DYYY entry A).
// v1.10: the old code rebuilt a GIF from `image.images` — but that
// array is nil for YYImage/BDImage (frames live in
// `animatedImageData`, and the original file URL in `bd_webURL`),
// so every GIF fell through to the single-frame PNG branch
// ("只保存了一帧"). Now the ORIGINAL bytes go first
// (animatedImageData, else bd_webURL download — DYYY's
// saveAnimatedSticker / saveHeifSticker read the same selectors),
// stored with an explicit GIF UTI; frame rebuild is only the
// last fallback, now with per-frame delays.
// v1.11: the view's image often has NO animated bytes at all, so
// the long-pressed comment is captured in elementShouldShow /
// DHHandleCommentLongPressSave (dhLastStickerComment) and from the
// sticker view's superview chain.
// v1.37 (item ②): the old model-first Path 0 is gone — the view's
// own bytes/URL go first (steps 1–2); the model is step 3 and is
// dropped when its sticker URL does not match bd_webURL.
// v1.19 (item 6): DYYY's sticker-save shape (DYYYManager
// saveAnimatedSticker: / saveHeifSticker:, DYYY.xm
// EnableStickerSaveMenu). Animated stickers rebuild to GIF from
// frames; BDImage stickers whose web URL is a .heif/.heic file go
// through saveHeifSticker (animated HEIF is rebuilt to GIF by the
// download pipeline's frame probe, static HEIF is stored as HEIF).
// v1.22 (item 6): correction — DYYY's saveAnimatedSticker saves via
// saveGIFToPhotoLibrary (fileURL, options:nil, NO UTI) and
// saveHeifSticker the same; only DYYY's saveGifToPhotoLibrary
// (data + UTI com.compuserve.gif) forces GIF. DYYY's shape is
// therefore NOT copied: every GIF save here goes through
// DHSaveGIFDataToPhotosVerified (explicit GIF UTI + PHAsset UTI check).
// v1.37 (item ②/③): step 3 (model animated URLs) then step 4
// (in-memory frame rebuild). A static-only model URL is never
// downloaded as the animated sticker — fall through to the
// rebuild instead.
static void DHSaveStickerFromModel(UIImage *image, id modelComment, NSString *modelURL, NSString *modelSource) {
    if (modelURL.length) {
        id stickerModel = DHValueForKeySafe(modelComment, @"sticker");
        NSArray *allURLs = stickerModel ? DHStickerCandidateURLs(stickerModel) : @[];
        BOOL animated = DHStickerModelHasAnimatedURL(stickerModel);
        if (allURLs.count) {
            __weak typeof(image) weakImage = image;
            DHDownloadCandidatesToPhotosWithCompletion(@[@{@"urls": allURLs, @"tag": @"sticker", @"animated": @(animated)}], NO, @"表情包", nil, ^(BOOL ok, NSString *reason) {
                if (ok) return;
                UIImage *strongImage = weakImage;
                if (!strongImage) { if (animated) DHShowToast(@"没拿到动图"); return; }
                DHSaveStickerFramesExpectAnimated(strongImage, animated, animated);
            });
            return;
        }
        if ([modelSource containsString:@"animate"]) {
            __weak typeof(image) weakImage = image;
            DHDownloadCandidatesToPhotosWithCompletion(@[@{@"urls": @[modelURL], @"tag": @"sticker", @"animated": @(YES)}], NO, @"表情包", nil, ^(BOOL ok, NSString *reason) {
                if (ok) return;
                UIImage *strongImage = weakImage;
                if (!strongImage) { DHShowToast(@"没拿到动图"); return; }
                DHSaveStickerFramesExpectAnimated(strongImage, YES, YES);
            });
            return;
        }
        // static-only model URL: fall through to the rebuild.
    }
    if (!image) { DHShowToast(@"没拿到动图"); return; }
    NSUInteger inMem = DHAnimatedImageFrameCount(image);
    DHSaveStickerFramesExpectAnimated(image, inMem > 1, inMem > 1);
}


// v1.38: compare only the uri — the last path component up to
// '~'. Douyin serves the same image under different tplv suffixes
// and domains, so a full-path compare drops correct models.
static NSString *DHStickerURIKey(NSString *urlString) {
    NSString *path = urlString;
    NSURL *u = [NSURL URLWithString:urlString];
    if (u.path.length) path = u.path;
    NSString *last = [path lastPathComponent];
    NSRange t = [last rangeOfString:@"~"];
    if (t.location != NSNotFound) last = [last substringToIndex:t.location];
    return [last stringByDeletingPathExtension];
}

static void DHSaveStickerView(UIView *view) {
    if (!view) {
        DHShowToast(@"拿不到表情视图");
        return;
    }
    id img = DHValueForKeySafe(view, @"image");
    if (![img isKindOfClass:[UIImage class]]) {
        DHShowToast(@"拿不到表情图片");
        return;
    }
    UIImage *image = (UIImage *)img;
    // v1.37 (item ②): view first — what animates on screen IS
    // this sticker. The model URL may be another encoding or a
    // static file, so it is only consulted when the view itself
    // carries no animated bytes and no original-file URL.
    NSData *animData = nil;
    if ([image respondsToSelector:@selector(animatedImageData)]) {
        @try { animData = ((NSData *(*)(id, SEL))objc_msgSend)(image, @selector(animatedImageData)); } @catch (NSException *e) { animData = nil; }
    }
    NSURL *webURL = nil;
    if ([image respondsToSelector:@selector(bd_webURL)]) {
        @try { webURL = [image performSelector:@selector(bd_webURL)]; } @catch (NSException *e) { webURL = nil; }
    }
    // v1.37 (item ①): the view's own superview chain first — the
    // global only backs it up. The global is stale whenever the
    // save comes from the "保存表情包" bubble (no long-press panel
    // opened for this sticker), so it used to resolve the PREVIOUS
    // comment's sticker URL.
    id modelComment = DHCommentForStickerView(view) ?: dhLastStickerComment;
    NSString *modelSource = nil;
    NSString *modelURL = DHStickerModelURLString(modelComment, &modelSource);
    // v1.37 (item ①): cross-check the model against the view —
    // the model's sticker URL must match the image on screen
    // (bd_webURL); otherwise the model is a different sticker —
    // drop it. v1.38: compare only the uri (last component up to
    // '~') — the same image comes under different tplv suffixes
    // and domains, and a full-path compare dropped correct models.
    if (modelURL.length && webURL) {
        NSString *mKey = DHStickerURIKey(modelURL);
        NSString *wKey = DHStickerURIKey(webURL.absoluteString);
        if (mKey.length && wKey.length && ![mKey isEqualToString:wKey]) { modelComment = nil; modelURL = nil; modelSource = nil; }
    }
    dhStickerProbe = [NSString stringWithFormat:@"表情长按 视图=%@ 图片=%@ animatedImageData=%@ bd_webURL=%@ 帧数=%ld model=%@ model地址=%@（%@）",
        NSStringFromClass([view class]), NSStringFromClass([image class]),
        animData.length ? [NSString stringWithFormat:@"%lld字节", (long long)animData.length] : @"空",
        webURL ? @"有" : @"空",
        (long)([image.images isKindOfClass:[NSArray class]] ? image.images.count : 0),
        modelComment ? @"有" : @"无",
        modelURL ? DHURLHostHint(modelURL) : @"空", modelSource ?: @"-"];
    if (dhStickerSaveEntryProbe.length) dhStickerProbe = [dhStickerProbe stringByAppendingFormat:@" %@", dhStickerSaveEntryProbe];
    // Step 1 — the original bytes in memory.
    if (animData.length) {
        NSString *fmt = DHFileFormatForData(animData);
        if ([fmt isEqualToString:@"gif"] || [fmt isEqualToString:@"png"] || [fmt isEqualToString:@"jpg"] || [fmt isEqualToString:@"heic"] || [fmt isEqualToString:@"webp"] || [fmt isEqualToString:@"avif"]) {
            dhLastStickerComment = nil;
            dhStickerProbe = [dhStickerProbe stringByAppendingString:@" 入口=saveStickerView 原文件=animatedImageData"];
            DHSaveImageDataToPhotos(animData, fmt, @"animatedImageData原文件", YES, ^(BOOL success) {
                if (!success) DHSaveStickerFramesExpectAnimated(image, YES, NO);
            });
            return;
        }
        dhStickerProbe = [dhStickerProbe stringByAppendingFormat:@" 入口=saveStickerView 原文件格式=%@ 转下一步", fmt ?: @"?"];
    }
    // Step 2 — the view's own original-file URL, through the
    // GIF-prefer download pipeline. On failure the model is tried
    // (step 3), then the in-memory frame rebuild (step 4).
    if (webURL) {
        BOOL animated = DHAnimatedImageFrameCount(image) > 1;
        dhLastStickerComment = nil;
        dhStickerProbe = [dhStickerProbe stringByAppendingString:@" 入口=saveStickerView 原文件=bd_webURL"];
        __weak typeof(image) weakImage = image;
        DHDownloadCandidatesToPhotosWithCompletion(@[@{@"urls": @[webURL.absoluteString], @"tag": @"sticker", @"animated": @(animated)}], NO, @"表情包", nil, ^(BOOL ok, NSString *reason) {
            if (ok) return;
            UIImage *strongImage = weakImage;
            if (!strongImage) { if (animated) DHShowToast(@"没拿到动图"); return; }
            DHSaveStickerFromModel(strongImage, modelComment, modelURL, modelSource);
        });
        return;
    }
    // Step 3 + 4 — no bytes on the view: model, then rebuild.
    dhLastStickerComment = nil;
    DHSaveStickerFromModel(image, modelComment, modelURL, modelSource);
}

// v1.9: companion "保存表情包" capsule next to the "添加到表情"
// bubble. The bubble is the system's single-action edit menu: a
// small pill with a "添加到表情" label. 0.35s after the sticker
// long-press begins, scan the key window for that label, find its
// enclosing pill, and put a same-height liquid-glass capsule
// immediately to its right (or left if there is no room on the
// right). Tap saves the captured sticker view (GIF keeps its
// original file — see DHSaveStickerView). The button removes
// itself after 6s or on tap. Best effort: if the bubble is not
// found, the UIMenu "保存到相册" item (gate removed in v1.9) is
// still there.
@interface DHStickerBubbleHelper : NSObject
- (void)stickerBubbleSaveTapped:(UIButton *)sender;
@end
@implementation DHStickerBubbleHelper
- (void)stickerBubbleSaveTapped:(UIButton *)sender {
    [sender removeFromSuperview];
    dhStickerSaveEntryProbe = @"入口=气泡 保存表情包";
    DHSaveStickerView(dhTargetStickerView);
}
@end
static DHStickerBubbleHelper *DHStickerBubbleHelperShared(void) {
    static DHStickerBubbleHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHStickerBubbleHelper alloc] init]; });
    return helper;
}

static void DHInstallStickerSaveBubbleButton(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = DHKeyWindow();
        if (!win) { dhStickerBubbleProbe = @"气泡按钮：无 keyWindow"; return; }
        UIView *old = [win viewWithTag:987004];
        [old removeFromSuperview];
        UILabel *found = nil;
        NSMutableArray *stack = [NSMutableArray arrayWithObject:win];
        while (stack.count && !found) {
            UIView *v = stack.lastObject;
            [stack removeLastObject];
            if ([v isKindOfClass:[UILabel class]] && [[(UILabel *)v text] containsString:@"添加到表情"]) { found = (UILabel *)v; break; }
            for (UIView *sub in v.subviews) [stack addObject:sub];
        }
        if (!found) { dhStickerBubbleProbe = @"气泡按钮：未找到“添加到表情”气泡"; return; }
        UIView *pill = found.superview;
        while (pill && pill != win && (pill.bounds.size.height > 60 || pill.bounds.size.width > 320)) pill = pill.superview;
        if (!pill || pill == win) pill = found.superview;
        CGRect pillFrame = [pill.superview convertRect:pill.frame toView:win];
        CGFloat h = pillFrame.size.height;
        if (h < 28) h = 36;
        if (h > 56) h = 44;
        CGFloat bw = 118;
        CGFloat bx = CGRectGetMaxX(pillFrame) + 8;
        if (bx + bw > win.bounds.size.width - 8) bx = CGRectGetMinX(pillFrame) - 8 - bw;
        if (bx < 8) { dhStickerBubbleProbe = @"气泡按钮：气泡旁无空位"; return; }
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag = 987004;
        btn.frame = CGRectMake(bx, pillFrame.origin.y + (pillFrame.size.height - h) / 2, bw, h);
        btn.layer.cornerRadius = h / 2;
        btn.clipsToBounds = YES;
        btn.layer.borderWidth = 0.5;
        btn.layer.borderColor = [UIColor separatorColor].CGColor;
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:DHEffectForWindowMode()];
        blur.frame = btn.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.layer.cornerRadius = h / 2;
        blur.clipsToBounds = YES;
        [btn addSubview:blur];
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, bw, h)];
        label.text = @"保存表情包";
        label.font = [UIFont systemFontOfSize:14];
        label.textColor = [UIColor labelColor];
        label.textAlignment = NSTextAlignmentCenter;
        [blur.contentView addSubview:label];
        [btn addTarget:DHStickerBubbleHelperShared() action:@selector(stickerBubbleSaveTapped:) forControlEvents:UIControlEventTouchUpInside];
        [win addSubview:btn];
        dhStickerBubbleProbe = @"气泡按钮：已放在“添加到表情”气泡旁边";
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *b = [DHKeyWindow() viewWithTag:987004];
            [b removeFromSuperview];
        });
    });
}

// Chat emoticon preview download button target. The model is kept
// as an associated object on the button (the preview object itself
// is an NSObject, not a view — the button lives on its container).
static char kDHEmoticonModelKey;

@interface DHChatSaveHelper : NSObject
- (void)emoticonSaveTapped:(UIButton *)sender;
@end

@implementation DHChatSaveHelper

- (void)emoticonSaveTapped:(UIButton *)sender {
    if (!DHSaveChatStickerEnabled()) return;
    id model = objc_getAssociatedObject(sender, &kDHEmoticonModelKey);
    DHSaveEmoticonModel(model);
}

@end

static DHChatSaveHelper *DHChatSaveHelperShared(void) {
    static DHChatSaveHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHChatSaveHelper alloc] init]; });
    return helper;
}

// ---------- comment sort ----------
// v1.3 (COMMENT_VM_CHECK_v13.md): a section VM has NO commentModel ivar
// (only 2 special sections in all of AwemeCore do). The real read is
// two levels: section VM -> modelsArray -> element, which is either an
// AWECommentModel directly, or an AWECommentCellViewModel whose
// commentModel ivar is the AWECommentModel. Accept both shapes; the
// old direct-ivar read survives only as a fallback for special sections.
static id DHCommentModelFromObject(id obj) {
    if (!obj) return nil;
    if ([obj respondsToSelector:@selector(diggCount)]) return obj;
    id model = DHIvarValue(obj, "commentModel");
    if (!model) model = DHValueForKeySafe(obj, @"commentModel");
    if (model && [model respondsToSelector:@selector(diggCount)]) return model;
    return nil;
}

static id DHCommentModelFromSectionVM(id sectionVM) {
    if (!sectionVM) return nil;
    // v1.5 perf: model reads are cached for one apply pass (the
    // comparator + probe + rebuild used to walk ivar/KVC 3-4x per
    // section). The cache is rebuilt at the start of every
    // DHApplySortToViewModel call, so it can never go stale.
    if (dhModelCache) {
        id cached = dhModelCache[[NSValue valueWithNonretainedObject:sectionVM]];
        if (cached) return cached == (id)[NSNull null] ? nil : cached;
    }
    id found = nil;
    if ([sectionVM respondsToSelector:@selector(diggCount)]) found = sectionVM;
    else {
        NSArray *models = DHValueForKeySafe(sectionVM, @"modelsArray");
        if (![models isKindOfClass:[NSArray class]]) models = DHIvarValue(sectionVM, "_modelsArray");
        if ([models isKindOfClass:[NSArray class]]) {
            for (id el in models) {
                id model = DHCommentModelFromObject(el);
                if (model) { found = model; break; }
            }
        } else {
            found = DHCommentModelFromObject(sectionVM);
        }
    }
    if (dhModelCache) dhModelCache[[NSValue valueWithNonretainedObject:sectionVM]] = found ?: (id)[NSNull null];
    return found;
}

// v1.3 probe (feeds the diagnosis report): how many section VMs yield
// a comment model, whether diggCount is all zero, and the modelsArray
// shape (direct model vs cell VM, one section = how many models).
static void DHUpdateCommentProbe(NSArray *sections) {
    if (!sections) return;
    NSInteger models = 0;
    NSInteger zeroDigg = 0;
    NSInteger totalModels = 0;
    NSString *firstCls = nil;
    BOOL direct = NO;
    NSMutableString *counts = [NSMutableString string];
    for (id svm in sections) {
        NSArray *arr = DHValueForKeySafe(svm, @"modelsArray");
        if (![arr isKindOfClass:[NSArray class]]) arr = DHIvarValue(svm, "_modelsArray");
        if ([arr isKindOfClass:[NSArray class]]) {
            totalModels += (NSInteger)arr.count;
            if (counts.length) [counts appendString:@","];
            [counts appendFormat:@"%lu", (unsigned long)arr.count];
            if (!firstCls && arr.count) {
                firstCls = NSStringFromClass([arr[0] class]);
                direct = [arr[0] respondsToSelector:@selector(diggCount)];
            }
        } else {
            if (counts.length) [counts appendString:@","];
            [counts appendString:@"?"];
        }
        id m = DHCommentModelFromSectionVM(svm);
        if (m) {
            models++;
            if ([DHValueForKeySafe(m, @"diggCount") longLongValue] == 0) zeroDigg++;
        }
    }
    dhCommentModelsRead = models;
    dhCommentDiggAllZero = (models == 0) ? YES : (zeroDigg == models);
    dhCommentProbe = [NSString stringWithFormat:@"sections=%lu 有模型=%ld modelsArray元素=%ld 首元素=%@ 直接digg=%@ 每section models数=[%@]",
        (unsigned long)sections.count, (long)models, (long)totalModels,
        firstCls ?: @"?", direct ? @"是" : @"否", counts];
}

// v1.18 (original modes): category checks for the image / emoji /
// voice partitions. A comment carries its sticker model in
// `sticker` (or decoratedEmojiInfo), its voice in `audioModel`.
// v1.68: 实况图 count as images too - besides the flag, a comment can
// carry its live photo only as a model (AWECommentLivePhotoModel).
static BOOL DHCommentIsImageLive(id model) {
    if ([DHValueForKeySafe(model, @"imageList") count] > 0) return YES;
    if ([DHValueForKeySafe(model, @"isContainImage") boolValue]) return YES;
    if ([DHValueForKeySafe(model, @"isContainLivePhoto") boolValue]) return YES;
    for (NSString *k in @[@"livePhoto", @"livePhotoModel", @"commentLivePhoto", @"livePhotoList"]) {
        id v = DHValueForKeySafe(model, k);
        if ([v isKindOfClass:[NSArray class]] ? [(NSArray *)v count] > 0 : v != nil) return YES;
    }
    return NO;
}
static BOOL DHCommentIsEmoji(id model) {
    if (DHValueForKeySafe(model, @"sticker")) return YES;
    if ([DHValueForKeySafe(model, @"decoratedEmojiInfo") count] > 0) return YES;
    return NO;
}
static BOOL DHCommentIsVoice(id model) {
    if (DHValueForKeySafe(model, @"audioModel")) return YES;
    return NO;
}

static BOOL DHCommentIsPin(id model) {
    return [DHValueForKeySafe(model, @"isPin") boolValue];
}

// Rebuild the section array: pinned / special comments KEEP their
// slots; only the non-pinned comment sections are reordered among
// themselves, so the count never changes and nothing is ever filtered
// out. Replies move with their main comment because each section VM
// carries its main model + replies together.
// - likes: diggCount desc. - image/emoji/voice: stable partition,
//   matching comments first in original order, then the rest in
//   original order. - default: original order.
// v1.7-5: diag showed "diggCount 全 0" on some lists; read the other
// spellings the Swift model uses too.
static long long DHCommentNumber(id m, NSArray<NSString *> *keys) {
    for (NSString *k in keys) {
        id v = DHValueForKeySafe(m, k);
        if ([v respondsToSelector:@selector(longLongValue)] && [v longLongValue] != 0) return [v longLongValue];
    }
    return 0;
}
static NSArray *DHReorderedSections(NSArray *original, NSString *mode) {
    NSMutableArray *commentVMs = [NSMutableArray array];
    for (id vm in original) {
        if (DHCommentModelFromSectionVM(vm)) [commentVMs addObject:vm];
    }
    if ([mode isEqualToString:kDHSortModeDefault]) return [original copy];
    // Split pins (fixed slots) from sortable non-pins.
    NSMutableArray *sortable = [NSMutableArray array];
    for (id vm in commentVMs) {
        if (!DHCommentIsPin(DHCommentModelFromSectionVM(vm))) [sortable addObject:vm];
    }
    NSArray *ordered = sortable;
    if ([mode isEqualToString:kDHSortModeLikes]) {
        ordered = [sortable sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            NSArray *dk = @[@"diggCount", @"digg_count", @"likeCount", @"likedCount"];
            long long da = DHCommentNumber(DHCommentModelFromSectionVM(a), dk);
            long long db = DHCommentNumber(DHCommentModelFromSectionVM(b), dk);
            if (da != db) return da > db ? NSOrderedAscending : NSOrderedDescending;
            return NSOrderedSame;
        }];
    } else if ([mode isEqualToString:kDHSortModeTime]) {
        ordered = [sortable sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            NSArray *tk = @[@"createTime", @"create_time", @"createdAt"];
            long long ta = DHCommentNumber(DHCommentModelFromSectionVM(a), tk);
            long long tb = DHCommentNumber(DHCommentModelFromSectionVM(b), tk);
            if (ta != tb) return ta > tb ? NSOrderedAscending : NSOrderedDescending;
            return NSOrderedSame;
        }];
    } else if ([mode isEqualToString:kDHSortModeImage] ||
               [mode isEqualToString:kDHSortModeEmoji] ||
               [mode isEqualToString:kDHSortModeVoice]) {
        NSMutableArray *first = [NSMutableArray array];
        NSMutableArray *rest = [NSMutableArray array];
        for (id vm in sortable) {
            id m = DHCommentModelFromSectionVM(vm);
            BOOL match = NO;
            if ([mode isEqualToString:kDHSortModeImage]) match = DHCommentIsImageLive(m);
            else if ([mode isEqualToString:kDHSortModeEmoji]) match = DHCommentIsEmoji(m);
            else match = DHCommentIsVoice(m);
            if (match) [first addObject:vm];
            else [rest addObject:vm];
        }
        ordered = [first arrayByAddingObjectsFromArray:rest];
    }
    // Rebuild: pin slots keep their original VM; non-pin slots take
    // the next VM from the reordered non-pin list, in order.
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger idx = 0;
    for (id vm in original) {
        id model = DHCommentModelFromSectionVM(vm);
        if (!model) { [result addObject:vm]; continue; }
        if (DHCommentIsPin(model)) { [result addObject:vm]; continue; }
        if (idx < ordered.count) [result addObject:ordered[idx++]];
    }
    return [result copy];
}

// v1.16 (DY778 正文显示): per-model text features, applied to
// the models that are about to be written back. Runs on every apply;
// first-sight tracking inside keeps it idempotent.
static NSString *DHCommentIDString(id model) {
    id cid = DHValueForKeySafe(model, @"commentID");
    if ([cid respondsToSelector:@selector(stringValue)]) return [cid stringValue];
    if ([cid isKindOfClass:[NSString class]]) return cid;
    return nil;
}


static void DHApplyCommentTextFeaturesForModel(id model) {
    if (!model) return;
    NSString *cid = DHCommentIDString(model);
    // Expand (DY778 正文显示): first sight only in this panel
    // session; a model the user manually collapsed is recorded in
    // dhManualCollapsedCommentIDs and never re-expanded here.
    if (DHCommentExpandEnabled() && cid.length &&
        ![dhManualCollapsedCommentIDs containsObject:cid] &&
        ![dhExpandedCommentIDs containsObject:cid]) {
        dhSettingExpandFromPlugin = YES;
        @try {
            [model setValue:@(YES) forKey:@"expanded"];
            [model setValue:@(YES) forKey:@"forceExpand"];
        } @catch (NSException *e) {}
        dhSettingExpandFromPlugin = NO;
        if (!dhExpandedCommentIDs) dhExpandedCommentIDs = [NSMutableSet set];
        [dhExpandedCommentIDs addObject:cid];
    }
}

static BOOL DHIsCommentViewModel(id vm) {
    if (!vm) return NO;
    Class baseCls = NSClassFromString(@"AWEBaseListViewModel");
    if (baseCls && ![vm isKindOfClass:baseCls]) return NO;
    // v1.16: the comment LONG-PRESS menu's list VM is also an
    // AWEBaseListViewModel whose class name contains "Comment" — but
    // it is NOT the comment list. Sorting must never touch it (the
    // old code could write the comment list's sections into the
    // menu). Reject it here, before the name check below.
    NSString *earlyName = NSStringFromClass([vm class]);
    if ([earlyName containsString:@"LongPressPanel"]) return NO;
    // v1.1: do NOT require the exact Swift class name. Accept the
    // comment list's own view model, a previously-seen one, or any
    // AWEBaseListViewModel subclass whose class name mentions Comment.
    id listVM = dhCommentListVC ? DHValueForKeySafe(dhCommentListVC, @"viewModel") : nil;
    if (!listVM && dhCommentListVC) listVM = DHIvarValue(dhCommentListVC, "viewModel");
    if (!listVM && dhCommentListVC) listVM = DHIvarValue(dhCommentListVC, "_viewModel");
    if (listVM == vm || dhOriginalVM == vm || dhCurrentVM == vm) return YES;
    NSString *name = NSStringFromClass([vm class]);
    if ([name containsString:@"Comment"]) return YES;
    return NO;
}

// v1.7 (F): count comment sections in an array, for the
// write-back probe (原始/当前/写回).
static NSUInteger DHCommentSectionCount(NSArray *sections) {
    NSUInteger n = 0;
    for (id item in sections) if (DHCommentModelFromSectionVM(item)) n++;
    return n;
}

// v1.7 (F): record every write-back (or skipped write-back) with
// the original / current / written-back comment counts.
static void DHRecordSortWrite(NSString *mode, NSArray *orig, NSArray *cur, NSArray *written, BOOL skipped) {
    dhSortWriteProbe = [NSString stringWithFormat:@"%@ 档=%@ 原始=%lu 当前=%lu 写回=%lu",
        skipped ? @"跳过写回" : @"写回",
        mode ?: @"?", (unsigned long)DHCommentSectionCount(orig),
        (unsigned long)DHCommentSectionCount(cur), (unsigned long)DHCommentSectionCount(written)];
}

// v1.14 (3): the comment list VC / VM is REUSED across videos —
// viewDidLoad does NOT fire again when the user opens comments
// for the next video, only viewDidAppear does. The old code only
// reset the sort cache in viewDidLoad, so dhOriginalSections kept
// the PREVIOUS video's comments and the write-back path wrote
// them back into the new video's panel ("切视频还是同一个评论").
// Reset everything on every panel open (viewDidAppear) and from
// the disjoint-list guard below, so the next apply re-captures
// the original list from the CURRENT array. dhCommentPanelAppearedAt
// is deliberately NOT touched here: viewDidAppear sets it right
// after the reset, and the disjoint guard must keep the panel's
// real appear time so the first-page 0.5s gate still works.
static void DHResetCommentSortCache(void) {
    dhSortSessionAwemeId = nil;
    dhOriginalSections = nil;
    dhOriginalVM = nil;
    dhCurrentVM = nil;
    dhLastSortMode = nil;
    dhLastSortOutput = nil;
    dhModelCache = nil;
    dhCommentOpenProbeCounted = NO;
    dhSortFirstPageReady = NO;
    dhSortLastSectionCount = 0;
    dhSortStableApplyCount = 0;
    dhSortDeferredPending = NO;
    // v1.16: a new panel open forgets which comments were expanded
    // or manually collapsed in the previous panel.
    dhManualCollapsedCommentIDs = nil;
    dhExpandedCommentIDs = nil;
}

// v1.14 (3): when the comment panel opens, record the video it
// actually shows — the aweme id if the list VC carries one, and
// how many comment sections were read at open time — so the user
// can cross-check the probe against the video on screen after
// swiping to the next video. Called from viewDidAppear (count may
// still be 0 — the first page is not loaded yet) and again when
// the first page becomes ready in DHApplySortToViewModel; the
// tail after " 面板打开时" is rewritten each time, so the probe
// ends up with the loaded count, not the at-open count.
static void DHRecordCommentPanelOpenedProbe(void) {
    id listVC = dhCommentListVC;
    id vm = nil;
    if (listVC) {
        vm = DHValueForKeySafe(listVC, @"viewModel");
        if (!vm) vm = DHIvarValue(listVC, "viewModel");
        if (!vm) vm = DHIvarValue(listVC, "_viewModel");
    }
    id aweme = listVC ? DHValueForAwemeModel(listVC) : nil;
    if (!aweme && vm) aweme = DHValueForAwemeModel(vm);
    NSString *aid = aweme ? DHAwemeID(aweme) : @"未取到";
    // v1.18 (item 11): the panel-open capture — the list VC/VM
    // may be the only place carrying the aweme when the panel
    // opens without a gesture (no chain capture) or the
    // interactor capture in viewDidAppear failed. Store it so
    // the sort session can really be established by aweme id.
    if (aweme && DHValidateAweme(aweme) && aid.length && ![aid isEqualToString:@"未取到"]) dhCommentPanelOpenedAwemeId = aid;
    if (!dhCommentOpenProbe) return;
    NSUInteger count = 0;
    if (vm && [vm respondsToSelector:@selector(sectionViewModelsArray)]) {
        @try { count = [[vm sectionViewModelsArray] count]; } @catch (NSException *e) {}
    }
    NSRange r = [dhCommentOpenProbe rangeOfString:@" 面板打开时"];
    NSString *base = (r.location != NSNotFound) ? [dhCommentOpenProbe substringToIndex:r.location] : dhCommentOpenProbe;
    dhCommentOpenProbe = [base stringByAppendingFormat:@" 面板打开时读到%lu条（面板awemeId=%@）", (unsigned long)count, aid];
}

static void DHApplySortToViewModel(id vm) {
    // v1.22 (item 2): the replaceBySectionViewModels: hooks can fire off
    // the main thread (and while the panel is being torn down) — a
    // background-thread write-back into the list is the prime suspect
    // for the occasional crash when the native comment button is
    // tapped. Never sort off-main: re-dispatch and return.
    if (![NSThread isMainThread]) {
        __weak id weakVM = vm;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (weakVM) DHApplySortToViewModel(weakVM);
        });
        return;
    }
    if (!vm || ![vm respondsToSelector:@selector(sectionViewModelsArray)]) return;
    // AWEBaseListViewModel is shared by many lists — only ever touch the
    // comment panel's view model (see DHIsCommentViewModel).
    if (!DHIsCommentViewModel(vm)) return;
    // v1.5 close path: when the comment panel is closing / closed,
    // never run a full re-sort or model read — just let it go.
    // (dhCommentPanelVisible is set by the CommentViewController
    // viewDidAppear/viewWillDisappear hooks; the first apply after
    // viewDidLoad runs before appear, so allow it when no original
    // list has been captured yet.)
    if (!dhCommentPanelVisible && dhOriginalVM == vm && dhOriginalSections) return;
    CFAbsoluteTime sortStart = CFAbsoluteTimeGetCurrent();
    dhModelCache = [NSMutableDictionary dictionary];
    // v1.2 (B): remember the VM the first time we see it, so switching
    // the sort mode later does not depend on KVC reaching "viewModel"
    // on the (Swift) list view controller.
    dhCurrentVM = vm;
    // v1.15 (clean refactor): the session is keyed by the panel's
    // aweme id, not by VM object identity. Switching videos changes
    // the id, which resets the cache before anything is captured or
    // written back; the selected mode (NSUserDefaults) is untouched,
    // so every new video keeps sorting with the chosen mode until
    // the user picks another one.
    DHSortEnsureSessionForVM(vm);
    dhCurrentVM = vm; // the reset above clears it when the video changed
    dhSeenCommentVM = [NSStringFromClass([vm class]) copy];
    dhSortApplyCount++;
    NSArray *current = [vm sectionViewModelsArray];
    if (!current) { dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0; return; }
    if (dhOriginalVM != vm) {
        dhOriginalVM = vm;
        dhOriginalSections = [current copy];
        // v1.7 (F): a new view model means a new first page.
        dhSortFirstPageReady = NO;
        dhSortLastSectionCount = 0;
        dhSortStableApplyCount = 0;
        dhSortDeferredPending = NO;
        dhCommentPanelAppearedAt = 0;
    } else if (dhOriginalSections) {
        // v1.14 (3): if the current list shares NO section object
        // with the captured original (and both are non-empty), the
        // VM was repopulated with a DIFFERENT video's comments —
        // the list VC/VM is reused across videos, and viewDidAppear
        // is not the only path that can repopulate it. Merging
        // would keep the old video's sections and write them back
        // into the new video's panel. Reset and re-capture from
        // the current list instead. (Our own filtered/reordered
        // output is always a subset of the original, so it can
        // never trip this guard; a same-video refresh also lands
        // here, which is correct — new objects mean new data.)
        BOOL disjoint = current.count > 0 && dhOriginalSections.count > 0;
        if (disjoint) {
            for (id item in current) {
                if ([dhOriginalSections containsObject:item]) { disjoint = NO; break; }
            }
        }
        if (disjoint) {
            DHResetCommentSortCache();
            dhOriginalVM = vm;
            dhCurrentVM = vm;
            dhOriginalSections = [current copy];
            // v1.18 (item 11): the reset above cleared the
            // session id, and DHSortEnsureSessionForVM already
            // ran earlier in this apply — re-establish it here
            // from the panel's aweme id instead of leaving
            // "未建立" until the next apply. No second reset:
            // the original list was just re-captured from
            // the current video.
            NSString *reAid = DHCommentPanelAwemeID();
            if (reAid.length) {
                dhSortSessionAwemeId = [reAid copy];
                dhSortSessionProbe = [NSString stringWithFormat:@"%@（已建立·disjoint后重建）", reAid];
            }
        } else {
            // v1.2 (A): a new page may arrive via replaceBySectionViewModels: /
            // setSectionViewModelsArray: with a LARGER current array. The old
            // code kept the first-seen (smaller) dhOriginalSections and
            // wrote it back, truncating the list and dropping the new
            // comments. Merge any sections in current that are not in the
            // original yet, in current order, before reordering. Never
            // shrink dhOriginalSections here: current may itself be our
            // own filtered/reordered output, which is legitimately shorter.
            BOOL grew = NO;
            NSMutableArray *merged = [dhOriginalSections mutableCopy];
            for (id item in current) {
                if (![merged containsObject:item]) {
                    [merged addObject:item];
                    grew = YES;
                }
            }
            if (grew) dhOriginalSections = [merged copy];
        }
    }
    // v1.5 perf: "抖音默认" skips the reorder logic entirely, and a
    // re-sort is skipped when the mode did not change and the list is
    // already exactly the output of the last apply. Model reads
    // (probe) only happen when we actually have work to do.
    NSString *mode = DHSortMode();
    BOOL sortOff = !DHCommentSortEnabled();
    // v1.7 (F): do not reorder until the first page has loaded —
    // either 0.5s after the panel appeared, or the section count
    // is unchanged across two consecutive applies. Otherwise a
    // filter mode drops not-yet-loaded comments and the list looks
    // truncated (e.g. 6538 shown as 2). A deferred re-apply is
    // scheduled once so the sort still lands after the page loads.
    if (!dhSortFirstPageReady) {
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        BOOL timeReady = dhCommentPanelAppearedAt > 0 && (now - dhCommentPanelAppearedAt) >= 0.5;
        BOOL countStable = NO;
        if (current.count > 0 && current.count == dhSortLastSectionCount) {
            dhSortStableApplyCount++;
            countStable = dhSortStableApplyCount >= 1;
        } else {
            dhSortStableApplyCount = 0;
        }
        dhSortLastSectionCount = current.count;
        if (timeReady || countStable) {
            dhSortFirstPageReady = YES;
        } else {
            if (!dhSortDeferredPending) {
                dhSortDeferredPending = YES;
                __weak id weakVM = vm;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    dhSortDeferredPending = NO;
                    if (weakVM) DHApplySortToViewModel(weakVM);
                });
            }
            dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
            return;
        }
    }
    // v1.14 (3): first page loaded — refresh the open-comment probe
    // with the actually loaded count, once per panel open (the
    // viewDidAppear call may have recorded 0 before the page
    // loaded; DHRecordCommentPanelOpenedProbe rewrites the tail).
    if (dhSortFirstPageReady && !dhCommentOpenProbeCounted) {
        dhCommentOpenProbeCounted = YES;
        DHRecordCommentPanelOpenedProbe();
    }
    if ((sortOff || [mode isEqualToString:kDHSortModeDefault]) &&
        [current isEqualToArray:dhOriginalSections]) {
        // v1.17: count the no-op skip so the diagnosis can explain
        // "apply 209 / write 2" honestly — most applies find the
        // list already in the wanted order and must NOT rewrite it.
        dhSortWriteSkippedNoOp++;
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    if (!sortOff && ![mode isEqualToString:kDHSortModeDefault] &&
        [mode isEqualToString:dhLastSortMode] && dhLastSortOutput &&
        [current isEqualToArray:dhLastSortOutput]) {
        dhSortWriteSkippedNoOp++;
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    DHUpdateCommentProbe(dhOriginalSections);
    // v1.16 (DY778 正文显示): expand the models that are about to be
    // written back. Runs on every apply (sort on or off — expand is
    // independent of the sort switch); the first-sight tracking
    // inside keeps it idempotent.
    for (id svm in dhOriginalSections) {
        id sm = DHCommentModelFromSectionVM(svm);
        if (sm) DHApplyCommentTextFeaturesForModel(sm);
    }
    if (sortOff) {
        if (dhOriginalVM == vm && dhOriginalSections) {
            if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
                DHRecordSortWrite(mode, dhOriginalSections, current, dhOriginalSections, NO);
                dhApplyingSort = YES;
                dhSortWriteCount++; @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
                dhApplyingSort = NO;
            }
        }
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    if ([mode isEqualToString:kDHSortModeDefault]) {
        // Default writes dhOriginalSections itself, so its length
        // matches the original comment count by construction.
        if (![current isEqualToArray:dhOriginalSections] && !dhApplyingSort) {
            DHRecordSortWrite(mode, dhOriginalSections, current, dhOriginalSections, NO);
            dhApplyingSort = YES;
            dhSortWriteCount++; @try { [vm replaceBySectionViewModels:dhOriginalSections]; } @catch (NSException *e) {}
            dhApplyingSort = NO;
        }
        dhLastSortMode = kDHSortModeDefault;
        dhLastSortOutput = dhOriginalSections;
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    NSArray *reordered = DHReorderedSections(dhOriginalSections, mode);
    // v1.2 (A) safety, generalized in v1.16: no mode filters anything
    // out anymore, so the written-back array must contain exactly as
    // many comment sections as dhOriginalSections does. If it does
    // not, do not write it back.
    {
        NSUInteger want = 0, got = 0;
        for (id item in dhOriginalSections) if (DHCommentModelFromSectionVM(item)) want++;
        for (id item in reordered) if (DHCommentModelFromSectionVM(item)) got++;
        if (got != want) {
            DHRecordSortWrite(mode, dhOriginalSections, current, reordered, YES);
            dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
            return;
        }
    }
    if (![reordered isEqualToArray:current] && !dhApplyingSort) {
        DHRecordSortWrite(mode, dhOriginalSections, current, reordered, NO);
        dhApplyingSort = YES;
        dhSortWriteCount++; @try { [vm replaceBySectionViewModels:reordered]; } @catch (NSException *e) {}
        dhApplyingSort = NO;
    }
    dhLastSortMode = [mode copy];
    dhLastSortOutput = [reordered copy];
    dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
}

static void DHApplyCurrentSort(void) {
    // v1.2 (B): KVC for "viewModel" on the Swift list VC may not work,
    // so try in order: KVC, ivars, the VM remembered by
    // DHApplySortToViewModel, then the original VM. If nothing is
    // reachable yet, retry once after 0.3s.
    id vm = nil;
    id listVC = dhCommentListVC;
    if (listVC) {
        vm = DHValueForKeySafe(listVC, @"viewModel");
        if (!vm) vm = DHIvarValue(listVC, "viewModel");
        if (!vm) vm = DHIvarValue(listVC, "_viewModel");
    }
    if (!vm) vm = dhCurrentVM;
    if (!vm) vm = dhOriginalVM;
    if (vm) {
        DHApplySortToViewModel(vm);
        return;
    }
    if (!dhSortRetryPending) {
        dhSortRetryPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            dhSortRetryPending = NO;
            DHApplyCurrentSort();
        });
    }
}

// ---------- sort button on the comment panel top row ----------
@interface DHSortHelper : NSObject
- (void)sortButtonTapped:(UIButton *)sender;
- (void)commentSwitchChanged:(UISwitch *)sender;
- (void)shareSwitchChanged:(UISwitch *)sender;
@end

@implementation DHSortHelper

- (void)sortButtonTapped:(UIButton *)sender {
    // v1.22: v1.5 UIAlertController actionSheet (see DHShowSortPanelFromButton).
    static NSInteger taps = 0;
    taps++;
    dhSortTapProbe = [NSString stringWithFormat:@"第 %ld 次 @%.1fs", (long)taps, CACurrentMediaTime()];
    DHShowSortPanelFromButton(sender);
}

// v1.22 (item 3): sortPanelRowTapped:/sortPanelDismissTapped: deleted with the custom panel.

- (void)commentSwitchChanged:(UISwitch *)sender {
    [DHDefaults() setBool:sender.isOn forKey:@"DouyinHelperCommentSortEnabled"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
    if (!sender.isOn) {
        DHSetSortMode(kDHSortModeDefault);
    }
    DHApplyCurrentSort();
    if (dhSortButtonContainer) dhSortButtonContainer.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
    else if (dhSortButton) dhSortButton.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
}

- (void)shareSwitchChanged:(UISwitch *)sender {
    [DHDefaults() setBool:sender.isOn forKey:@"DouyinHelperHideCreateGroup"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
}

// v1.5: one handler for the save/haptics switches (tag 101-105).
- (void)saveSwitchChanged:(UISwitch *)sender {
    // v1.19 (item 10): bottom-bar switches (214-218) now mean
    // "hide this tab": ON = hidden. The stored key already meant
    // "hide", so the switch value is stored directly (no inversion
    // of old values — the tab-bar display state is unchanged).
    if (sender.tag >= 214 && sender.tag <= 218) {
        NSArray *ids = @[@"homepage_familiar", @"homepage_mall", @"homepage_notification", @"homepage_profile", @"homepage_publish"];
        NSString *tid = ids[sender.tag - 214];
        [DHDefaults() setBool:sender.isOn forKey:[@"DouyinHelperHideBottomBar." stringByAppendingString:tid]];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        DHTabBarRemovalRefresh();
        return;
    }
    NSString *key = nil;
    switch (sender.tag) {
        case 102: key = @"DouyinHelperSaveCommentImageEnabled"; break;
        case 103: key = @"DouyinHelperSaveCommentStickerEnabled"; break;
        case 104: key = @"DouyinHelperSaveChatStickerEnabled"; break;
        case 105: key = @"DouyinHelperGestureHapticsEnabled"; break;
        case 204: key = @"DouyinHelperProgressAlwaysVisible"; break;
        case 205: key = @"DouyinHelperProgressPlayedOnly"; break;
        case 206: key = @"DouyinHelperBlockNowPlaying"; break;
        case 207: key = @"DouyinHelperLongPressCopyNickname"; break;
        case 208: key = @"DouyinHelperLongPressCopyDescription"; break;
        case 209: key = @"DouyinHelperCommentCopyWithoutName"; break;
        case 210: key = @"DouyinHelperBlockSideBarSwipe"; break;
        case 211: key = @"DouyinHelperVideoAudioMix"; break;
        case 212: key = @"DouyinHelperCommentImageNoWatermark"; break;
        case 213: key = @"DouyinHelperCommentLiveNoWatermark"; break;
        case 225: key = @"DouyinHelperProfileHideEmptyGuide"; break;
        // v1.16: item-3 switches (226-229) + comment-settings switches (240-247).
        case 228: key = @"DouyinHelperShowPublishTime"; break;
        case 229: key = @"DouyinHelperShowPublishRegion"; break;
        case 240: key = @"DouyinHelperCommentSortEnabled"; break;
        case 241: key = @"DouyinHelperCommentExpandEnabled"; break;
        // v1.17 (item 7): media-save switches from DYKiller 0.7.4.
        case 260: key = @"DouyinHelperMediaSaveFeedVideo"; break;
        case 261: key = @"DouyinHelperMediaSaveFeedCurrentImage"; break;
        case 262: key = @"DouyinHelperMediaSaveFeedAllImages"; break;
        case 263: key = @"DouyinHelperMediaSaveFeedCover"; break;
        case 264: key = @"DouyinHelperMediaSaveFeedMusic"; break;
        case 265: key = @"DouyinHelperMediaSaveHaptic"; break;
        // v1.18 (item 12): privacy.
        case 273: key = @"DouyinHelperBlockProfileVisit"; break;
        case 274: key = @"DouyinHelperBlockChatReadReceipt"; break;
        // v1.19 (item 5): diagnosis floating button switch.
        case 275: key = @"DouyinHelperShowDiagButton"; break;
        // v1.20 (crash fix): table-stretch kill-switch.
        // v1.21: profile-tab forced refresh kill-switch, default OFF.
        case 277: key = @"DouyinHelperProfileTabsForceRefresh"; break;
        case 278: key = @"DouyinHelperFullscreenEnabled"; break;
        // v1.52: related-search/collection bar background transparency.
        case 279: key = @"DouyinHelperRelatedBarTransparent"; break;
        case 280: key = @"DouyinHelperCollectionBarTransparent"; break;
        case 281: key = @"DouyinHelperTwoFingerSettings"; break;
        case 282: key = @"DouyinHelperBlockUpgradeAlert"; break;
        case 283: key = @"DouyinHelperShareLivePhotoNoWatermark"; break;
        // v1.23: tab-bar extras clear kill-switch.
        default: return;
    }
    [DHDefaults() setBool:sender.isOn forKey:key];
    [DHDefaults() synchronize]; DHPrefCacheReset();
    // v1.21: record the last changed setting for crash tracing.
    dhLastChangedSetting = [key copy];
    DHNoteLastAction([NSString stringWithFormat:@"改设置 %@=%@", key, sender.isOn ? @"开" : @"关"]);
    if (sender.tag == 204 || sender.tag == 205) DHProgressRefreshAll();
    else if (sender.tag == 206 && sender.isOn) DHClearNowPlayingIfBlocked();
    else if (sender.tag == 225) DHProfileCleanRefreshAll();
    else if (sender.tag == 228 || sender.tag == 229) DHRefreshPublishInfo();
    else if (sender.tag == 240) {
        if (dhSortButtonContainer) dhSortButtonContainer.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
        else if (dhSortButton) dhSortButton.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
        DHApplyCurrentSort();
    } else if (sender.tag == 241 && sender.isOn) DHApplyCurrentSort();
    else if (sender.tag == 275) DHDiagButtonRefresh();
    else if (sender.tag == 277) DHProfileCleanRefreshAll();
    else if (sender.tag == 278) DHFullscreenApplyToggle();
    else if (sender.tag == 279 || sender.tag == 280) { DHBarRestoreIfNeeded(); DHBarSweepRun(); }
    else if (sender.tag == 281 && sender.isOn) DHTwoFingerInstallIfNeeded();
}

@end

static DHSortHelper *DHSortHelperShared(void) {
    static DHSortHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHSortHelper alloc] init]; });
    return helper;
}


// ============================================================
// v1.15 — DY778 + DYKiller ported helpers.
// Sources (full clones, see V115_CHECK.md for the evidence
// table): DY778 has NO comment-sort code and NO save code —
// those parts are DouyinHelper's own logic or designed here;
// DYKiller is the source for the slimming / bottom-bar /
// enhancement / media-save items below.
// ============================================================
static char kDHFadeOrigKey;
static char kDHCopyInstalledKey;

// ---------- DYKiller DKViewAdjust port ----------
// "Hide" keeps the layout slot but makes the view invisible and
// untappable; restoring puts back the original interaction flag
// (recorded in an associated object, so a view that was already
// non-interactive stays that way).
static void DHAdjustFade(UIView *view, CGFloat factor, CGSize outset) {
    if (![view isKindOfClass:[UIView class]]) return;
    (void)outset;
    if (factor >= 0.999) {
        view.alpha = 1;
        NSNumber *orig = objc_getAssociatedObject(view, &kDHFadeOrigKey);
        if (orig) view.userInteractionEnabled = [orig boolValue];
        objc_setAssociatedObject(view, &kDHFadeOrigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!objc_getAssociatedObject(view, &kDHFadeOrigKey)) {
        objc_setAssociatedObject(view, &kDHFadeOrigKey, @(view.userInteractionEnabled), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    view.alpha = factor;
    view.userInteractionEnabled = NO;
}
// ---------- DY778 appearance (D1 theme + D2 accent) ----------
// Structure copied; values are DouyinHelper's own (default accent
// stays blue — DY778's #55CDB9 is its brand colour, not ours).
// v1.17 (item 5): DHAccentColor was removed — its only consumer was
// the sort button, which now uses the system label colour; the
// accent picker still stores the choice (DHAccentColorName) for
// future use.
// v1.16 (DY778 Fig 1): settings-row icons are DY778's teal (#55CDB9).
// v1.66 (item 6): 主题颜色. Icons, switches and the panel's card tiles
// all take this one colour; default stays the original 青绿 #55CDB9.
static NSArray<NSArray *> *DHAccentOptions(void) {
    return @[@[@"青绿", @0x55CDB9], @[@"抖音红", @0xFE2C55], @[@"天蓝", @0x0A84FF], @[@"紫罗兰", @0xAF52DE],
             @[@"橙色", @0xFF9F0A], @[@"樱花粉", @0xFF6B9D], @[@"翠绿", @0x34C759], @[@"香槟金", @0xE5B95C]];
}
static NSInteger DHAccentIndex(void) {
    id v = DHPrefObject(@"DouyinHelperAccentIndex");
    NSInteger i = [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
    return (i >= 0 && i < (NSInteger)DHAccentOptions().count) ? i : 0;
}
static UIColor *DHIconTintColor(void) {
    NSUInteger hex = [DHAccentOptions()[DHAccentIndex()][1] unsignedIntegerValue];
    return [UIColor colorWithRed:((hex >> 16) & 0xFF)/255.0 green:((hex >> 8) & 0xFF)/255.0 blue:(hex & 0xFF)/255.0 alpha:1];
}
static void DHApplyAppearanceTheme(void) {
    NSString *theme = DHAppearanceTheme();
    UIUserInterfaceStyle style = UIUserInterfaceStyleUnspecified;
    if ([theme isEqualToString:@"light"]) style = UIUserInterfaceStyleLight;
    else if ([theme isEqualToString:@"dark"]) style = UIUserInterfaceStyleDark;
    // v1.17 (item 4): apply to EVERY window in every scene, not just
    // the key window — at tweak load the key window often does not
    // exist yet, so the old single-window call was a no-op and the
    // theme never took effect.
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *win in ((UIWindowScene *)scene).windows) {
            win.overrideUserInterfaceStyle = style;
        }
    }
}

// ---------- DYKiller 3-mode display (0 show / 1 hide / 2 remove) ----------
static NSString *DHDisplayModeName(NSInteger mode) {
    if (mode == 1) return @"隐藏";
    if (mode == 2) return @"移除";
    return @"显示";
}
static void DHShowModePicker(UIViewController *vc, NSString *title, NSInteger current, void (^setter)(NSInteger mode), void (^onChange)(void)) {
    if (!vc) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *names = @[@"显示", @"隐藏", @"移除"];
    for (NSInteger i = 0; i < 3; i++) {
        NSString *label = names[i];
        if (i == current) label = [@"✓ " stringByAppendingString:label];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            if (setter) setter(i);
            if (onChange) onChange();
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:ac animated:YES completion:nil];
}

// ---------- v1.18 (item 4/5): Fig-4 glass option panel ----------
// UIVisualEffectView card, title on top, systemGray5 capsule rows
// with centred text, small triangle on top, tap-outside dismiss.
@interface DHGlassOptionPanelViewController ()
@property (nonatomic, copy) NSString *panelTitle;
@property (nonatomic, copy) NSArray<NSString *> *panelOptions;
@property (nonatomic) NSInteger panelCurrent;
@property (nonatomic, copy) void (^panelOnSelect)(NSInteger index);
@property (nonatomic, strong) UIVisualEffectView *panelCard;
@property (nonatomic, strong) UIView *panelTriangle;
@property (nonatomic, strong) NSMutableArray<UIButton *> *panelRows;
@end
@implementation DHGlassOptionPanelViewController
+ (void)showFrom:(UIViewController *)vc title:(NSString *)title options:(NSArray<NSString *> *)options current:(NSInteger)current onSelect:(void (^)(NSInteger))onSelect {
    if (!vc || !options.count) return;
    DHGlassOptionPanelViewController *panel = [[self alloc] init];
    panel.panelTitle = title;
    panel.panelOptions = options;
    panel.panelCurrent = current;
    panel.panelOnSelect = onSelect;
    panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
    panel.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [vc presentViewController:panel animated:YES completion:nil];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dhPanelDismiss)];
    tap.delegate = self;
    [self.view addGestureRecognizer:tap];
    UIVisualEffectView *card = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    card.layer.cornerRadius = 18;
    card.clipsToBounds = YES;
    self.panelCard = card;
    [self.view addSubview:card];
    UIView *triangle = [[UIView alloc] init];
    triangle.backgroundColor = [UIColor clearColor];
    self.panelTriangle = triangle;
    [self.view addSubview:triangle];
    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = self.panelTitle;
    titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.tag = 1001;
    [card.contentView addSubview:titleLabel];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)self.panelOptions.count; i++) {
        UIButton *row = [UIButton buttonWithType:UIButtonTypeSystem];
        row.tag = 2000 + i;
        NSString *label = self.panelOptions[i];
        if (i == self.panelCurrent) label = [@"✓ " stringByAppendingString:label];
        [row setTitle:label forState:UIControlStateNormal];
        row.titleLabel.font = [UIFont systemFontOfSize:15 weight:(i == self.panelCurrent ? UIFontWeightSemibold : UIFontWeightRegular)];
        [row setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
        row.backgroundColor = [UIColor systemGray5Color];
        row.layer.cornerRadius = 13;
        row.clipsToBounds = YES;
        [row addTarget:self action:@selector(dhPanelRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        [card.contentView addSubview:row];
        [rows addObject:row];
    }
    self.panelRows = rows;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    CGFloat cardW = MIN(size.width - 72, 300);
    CGFloat rowsH = self.panelRows.count * 46 + (self.panelRows.count - 1) * 8;
    CGFloat cardH = 18 + 22 + 14 + rowsH + 18;
    CGFloat cardX = (size.width - cardW) / 2;
    CGFloat cardY = (size.height - cardH) / 2;
    self.panelCard.frame = CGRectMake(cardX, cardY, cardW, cardH);
    CGFloat triW = 18, triH = 9;
    self.panelTriangle.frame = CGRectMake(cardX + (cardW - triW) / 2, cardY - triH + 1, triW, triH);
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(0, triH)];
    [path addLineToPoint:CGPointMake(triW / 2, 0)];
    [path addLineToPoint:CGPointMake(triW, triH)];
    [path closePath];
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.path = path.CGPath;
    self.panelTriangle.layer.mask = mask;
    self.panelTriangle.backgroundColor = [UIColor systemBackgroundColor];
    UILabel *titleLabel = (UILabel *)[self.panelCard.contentView viewWithTag:1001];
    titleLabel.frame = CGRectMake(16, 18, cardW - 32, 22);
    CGFloat y = 18 + 22 + 14;
    for (UIButton *row in self.panelRows) {
        row.frame = CGRectMake(16, y, cardW - 32, 46);
        y += 46 + 8;
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    CGPoint p = [touch locationInView:self.view];
    return !CGRectContainsPoint(self.panelCard.frame, p);
}
- (void)dhPanelRowTapped:(UIButton *)row {
    NSInteger index = row.tag - 2000;
    void (^handler)(NSInteger) = self.panelOnSelect;
    [self dismissViewControllerAnimated:YES completion:^{
        if (handler) handler(index);
    }];
}
- (void)dhPanelDismiss {
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end


// ---------- DYKiller 7a: video candidate priority ----------
// bitrateModels (resolution desc, then bitrate desc, bytevc2
// excluded) -> h264URL -> playURL. downloadURL is never used:
// DYKiller has zero references to it.
static NSString *DHMusicURLForAweme(id aweme) {
    id music = DHValueForKeySafe(aweme, @"music");
    if (!music) return nil;
    return DHOriginURLString(DHValueForKeySafe(music, @"playURL"));
}
// ---------- DYKiller 7b: codec precheck + audio presence ----------
static BOOL DHVideoFileHasAudio(NSString *path) {
    if (!path.length) return NO;
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    return [[asset tracksWithMediaType:AVMediaTypeAudio] count] > 0;
}
static NSString *DHVideoFileCodecName(NSString *path) {
    if (!path.length) return nil;
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    NSArray *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
    if (!tracks.count) return nil;
    AVAssetTrack *t = tracks[0];
    NSArray *descs = t.formatDescriptions;
    if (!descs.count) return nil;
    CMFormatDescriptionRef desc = (__bridge CMFormatDescriptionRef)descs[0];
    FourCharCode sub = CMFormatDescriptionGetMediaSubType(desc);
    char buf[5] = {0};
    buf[0] = (char)((sub >> 24) & 0xFF); buf[1] = (char)((sub >> 16) & 0xFF);
    buf[2] = (char)((sub >> 8) & 0xFF); buf[3] = (char)(sub & 0xFF);
    return [NSString stringWithUTF8String:buf];
}

// ---------- DYKiller 7d: strict GIF validation + HEIF decoder ----------
// A GIF must start with GIF8, end with the 0x3B trailer, and the
// frame count ImageIO sees must be >= 2. A stream that finalizes
// but is truncated fails here instead of being saved half-broken.
// v1.16 (item 5): DYKiller DK GIFBlockFrames port — walk the GIF
// block structure (header, logical screen descriptor, optional
// global color table, then image/extension blocks) and require it
// to end at the Trailer byte. A file that merely starts with GIF8
// and ends with 0x3B but has a truncated middle must not count.
static BOOL DHGIFBlockWalk(NSData *data, size_t *framesOut) {
    const unsigned char *b = (const unsigned char *)data.bytes;
    size_t len = data.length;
    size_t frames = 0;
    if (len < 13 || memcmp(b, "GIF8", 4) != 0) return NO;
    size_t p = 6;
    // Logical Screen Descriptor: 7 bytes.
    unsigned char packed = b[10];
    p += 7;
    if (packed & 0x80) {
        size_t gctSize = 3 * (1 << ((packed & 0x07) + 1));
        if (p + gctSize > len) return NO;
        p += gctSize;
    }
    while (p < len) {
        unsigned char tag = b[p];
        if (tag == 0x3B) {
            if (framesOut) *framesOut = frames;
            return frames >= 1;
        }
        if (tag == 0x2C) {
            // Image Descriptor: 10 bytes, optional local color table,
            // then LZW minimum code size + data sub-blocks.
            if (p + 10 > len) return NO;
            unsigned char ipacked = b[p + 9];
            p += 10;
            if (ipacked & 0x80) {
                size_t lctSize = 3 * (1 << ((ipacked & 0x07) + 1));
                if (p + lctSize > len) return NO;
                p += lctSize;
            }
            if (p >= len) return NO;
            p++; // LZW minimum code size
            while (p < len) {
                unsigned char sz = b[p++];
                if (sz == 0) break;
                if (p + sz > len) return NO;
                p += sz;
            }
            frames++;
            continue;
        }
        if (tag == 0x21) {
            // Extension: label + data sub-blocks.
            if (p + 2 > len) return NO;
            p += 2;
            while (p < len) {
                unsigned char sz = b[p++];
                if (sz == 0) break;
                if (p + sz > len) return NO;
                p += sz;
            }
            continue;
        }
        return NO;
    }
    return NO;
}

static BOOL DHGIFDataIsValid(NSData *data) {
    if (!data || data.length < 6) return NO;
    if (memcmp(data.bytes, "GIF8", 4) != 0) return NO;
    if (((const unsigned char *)data.bytes)[data.length - 1] != 0x3B) return NO;
    size_t blockFrames = 0;
    if (!DHGIFBlockWalk(data, &blockFrames) || blockFrames < 2) return NO;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return NO;
    size_t count = CGImageSourceGetCount(src);
    CFRelease(src);
    return count >= 2;
}
// HEIF animation via the host's own BDImageDecoderHeic (the
// DYKiller 7d first choice; YYImage is the fallback). All five
// selectors are signature-checked before use; if the class or any
// selector is missing this returns NO and the caller falls through.
static BOOL DHTrySaveAnimatedDataViaHeicDecoder(NSData *data, NSString *format, NSString **noteOut, void (^completion)(BOOL success, NSString *reason)) {
    if (!data.length || !completion) { if (noteOut) *noteOut = @"无数据"; return NO; }
    Class decoderClass = NSClassFromString(@"BDImageDecoderHeic");
    if (!decoderClass) { if (noteOut) *noteOut = @"BDImageDecoderHeic类缺失"; return NO; }
    id decoder = [decoderClass alloc];
    if (![decoder respondsToSelector:@selector(initWithData:)]) { if (noteOut) *noteOut = @"BDImageDecoderHeic无initWithData:"; return NO; }
    decoder = ((id(*)(id, SEL, NSData *))objc_msgSend)(decoder, @selector(initWithData:), data);
    if (!decoder) { if (noteOut) *noteOut = @"BDImageDecoderHeic初始化失败"; return NO; }
    if (![decoder respondsToSelector:@selector(imageCount)] || ![decoder respondsToSelector:@selector(frameDelayAtIndex:)] || ![decoder respondsToSelector:@selector(copyImageAtIndex:)]) {
        if (noteOut) *noteOut = @"BDImageDecoderHeic选择子不全";
        return NO;
    }
    NSUInteger frameCount = ((NSUInteger(*)(id, SEL))objc_msgSend)(decoder, @selector(imageCount));
    // v1.30 (item c): imageCount undercounts some animated HEIF
    // (the v1.28 sticker). The decoder also exposes a `frames`
    // array — if it holds more entries than imageCount reports,
    // trust it; the rebuild loop below decodes by index either way.
    if (frameCount <= 1 && [decoder respondsToSelector:@selector(frames)]) {
        id frames = ((id(*)(id, SEL))objc_msgSend)(decoder, @selector(frames));
        if ([frames isKindOfClass:[NSArray class]] && [(NSArray *)frames count] > 1) frameCount = [(NSArray *)frames count];
    }
    if (frameCount == 0) { if (noteOut) *noteOut = @"BDImageDecoderHeic 0帧"; return NO; }
    if (frameCount == 1) { if (noteOut) *noteOut = @"BDImageDecoderHeic 仅1帧"; return NO; }
    NSUInteger loopCount = 0;
    if ([decoder respondsToSelector:@selector(loopCount)]) loopCount = ((NSUInteger(*)(id, SEL))objc_msgSend)(decoder, @selector(loopCount));
    // v1.37 (item ④): collect the frames that can actually be
    // decoded FIRST, then create the GIF destination with the real
    // count. Declaring frameCount up front and skipping nil frames
    // made CGImageDestinationFinalize fail (added < declared); the
    // v1.30 `frames` override can also overstate the count.
    CGImageRef *collected = (CGImageRef *)calloc(frameCount, sizeof(CGImageRef));
    NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:frameCount];
    NSUInteger added = 0;
    for (NSUInteger i = 0; i < frameCount; i++) {
        CGImageRef cg = ((CGImageRef(*)(id, SEL, NSUInteger))objc_msgSend)(decoder, @selector(copyImageAtIndex:), i);
        if (!cg) break;
        double delay = ((double(*)(id, SEL, NSUInteger))objc_msgSend)(decoder, @selector(frameDelayAtIndex:), i);
        if (!isfinite(delay) || delay < 0.01) delay = 0.1;
        collected[added] = cg;
        [delays addObject:@(delay)];
        added++;
    }
    if (added < 2) {
        for (NSUInteger i = 0; i < added; i++) CFRelease(collected[i]);
        free(collected);
        if (noteOut) *noteOut = [NSString stringWithFormat:@"BDImageDecoderHeic 实际可取 %lu 帧", (unsigned long)added];
        return NO;
    }
    NSMutableData *gifData = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)gifData, (CFStringRef)@"com.compuserve.gif", added, NULL);
    if (!dest) {
        for (NSUInteger i = 0; i < added; i++) CFRelease(collected[i]);
        free(collected);
        if (noteOut) *noteOut = @"GIF目标创建失败";
        return NO;
    }
    NSDictionary *gifProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @(loopCount)}};
    CGImageDestinationSetProperties(dest, (__bridge CFDictionaryRef)gifProps);
    for (NSUInteger i = 0; i < added; i++) {
        NSDictionary *frameProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: delays[i]}};
        CGImageDestinationAddImage(dest, collected[i], (__bridge CFDictionaryRef)frameProps);
        CFRelease(collected[i]);
    }
    free(collected);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    if (!ok || !gifData.length) { if (noteOut) *noteOut = [NSString stringWithFormat:@"BDImageDecoderHeic %lu帧但GIF重建失败", (unsigned long)added]; return NO; }
    if (!DHGIFDataIsValid(gifData)) { if (noteOut) *noteOut = @"GIF校验失败（截断或帧数不符）"; return NO; }
    NSString *fmtLabel = format ?: @"?";
    NSString *delaySummary = DHDelayListSummary(delays);
    NSUInteger savedFrames = added;
    long long gifBytes = (long long)gifData.length;
    DHSaveGIFDataToPhotosVerified(gifData, [NSString stringWithFormat:@"原格式%@→GIF，BDImageDecoderHeic %lu帧 %lld字节，延时%@", fmtLabel, (unsigned long)savedFrames, gifBytes, delaySummary], ^(BOOL vSuccess, BOOL verifiedGIF, NSString *detail) {
        if (vSuccess && verifiedGIF) completion(YES, [NSString stringWithFormat:@"已按动图保存（%@，校验GIF ✓）", detail]);
        else if (vSuccess) completion(YES, [NSString stringWithFormat:@"已保存，GIF校验失败：%@", detail]);
        else completion(NO, [NSString stringWithFormat:@"BDImageDecoderHeic转码GIF入库失败 %@", detail]);
    });
    return YES;
}

// ---------- DYKiller 1: share-panel slimming ----------
// Dynamic catalog: a base list of known shareTypes, plus whatever
// the panel actually shows on first open (recorded from the live
// data source, stored in NSUserDefaults). Filtering happens in
// -setDataSource: of AWESharePanelFunctionsDataManager.
static NSArray *DHShareMenuCatalog(void) {
    static NSArray *base = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        base = @[
            @{@"id": @"share.weixin", @"title": @"微信好友"},
            @{@"id": @"share.weixin_timeline", @"title": @"朋友圈"},
            @{@"id": @"share.qq", @"title": @"QQ"},
            @{@"id": @"share.qq_zone", @"title": @"QQ空间"},
            @{@"id": @"share.weibo", @"title": @"微博"},
            @{@"id": @"share.copy_link", @"title": @"复制链接"},
            @{@"id": @"share.download", @"title": @"保存视频"},
            @{@"id": @"share.duoshan", @"title": @"多闪"},
            @{@"id": @"share.toutiao", @"title": @"今日头条"},
            @{@"id": @"share.im", @"title": @"私信"},
            @{@"id": @"share.more", @"title": @"更多"},
            @{@"id": @"share.report", @"title": @"举报"},
            @{@"id": @"share.favorite", @"title": @"收藏"},
            @{@"id": @"share.not_interested", @"title": @"不感兴趣"}
        ];
    });
    NSArray *extra = [DHDefaults() arrayForKey:@"DouyinHelperShareMenuCatalogExtra"];
    if (![extra isKindOfClass:[NSArray class]] || !extra.count) return base;
    NSMutableArray *out = [base mutableCopy];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *d in base) [seen addObject:d[@"id"]];
    for (id e in extra) {
        if (![e isKindOfClass:[NSDictionary class]]) continue;
        NSString *eid = e[@"id"];
        if (![eid isKindOfClass:[NSString class]] || !eid.length || [seen containsObject:eid]) continue;
        [seen addObject:eid];
        [out addObject:e];
    }
    return out;
}
static NSString *DHShareMenuHideKey(NSString *itemID) {
    return [@"DouyinHelperHideShareMenu." stringByAppendingString:itemID ?: @""];
}
static void DHShareMenuRecordSeen(NSArray *dataSource) {
    if (![dataSource isKindOfClass:[NSArray class]]) return;
    NSMutableArray *found = [NSMutableArray array];
    for (id row in dataSource) {
        NSArray *models = [row isKindOfClass:[NSArray class]] ? row : @[row];
        for (id model in models) {
            id fn = DHValueForKeySafe(model, @"function");
            NSString *type = DHValueForKeySafe(fn, @"shareType");
            if (![type isKindOfClass:[NSString class]] || !type.length) continue;
            NSString *title = DHValueForKeySafe(fn, @"title");
            if (![title isKindOfClass:[NSString class]] || !title.length) title = DHValueForKeySafe(model, @"title");
            if (![title isKindOfClass:[NSString class]] || !title.length) title = type;
            [found addObject:@{@"id": type, @"title": title}];
        }
    }
    if (!found.count) return;
    NSArray *old = [DHDefaults() arrayForKey:@"DouyinHelperShareMenuCatalogExtra"];
    NSMutableArray *merged = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id e in old) {
        if (![e isKindOfClass:[NSDictionary class]]) continue;
        NSString *eid = e[@"id"];
        if (![eid isKindOfClass:[NSString class]] || [seen containsObject:eid]) continue;
        [seen addObject:eid];
        [merged addObject:e];
    }
    for (NSDictionary *d in found) {
        if ([seen containsObject:d[@"id"]]) continue;
        [seen addObject:d[@"id"]];
        [merged addObject:d];
    }
    [DHDefaults() setObject:merged forKey:@"DouyinHelperShareMenuCatalogExtra"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
}
static NSArray *DHShareMenuFilterDataSource(NSArray *dataSource) {
    if (![dataSource isKindOfClass:[NSArray class]]) return dataSource;
    DHShareMenuRecordSeen(dataSource);
    NSMutableArray *out = [NSMutableArray array];
    for (id row in dataSource) {
        NSArray *models = [row isKindOfClass:[NSArray class]] ? row : @[row];
        NSMutableArray *kept = [NSMutableArray array];
        for (id model in models) {
            id fn = DHValueForKeySafe(model, @"function");
            NSString *type = DHValueForKeySafe(fn, @"shareType");
            if ([type isKindOfClass:[NSString class]] && type.length && DHPrefBool(DHShareMenuHideKey(type))) continue;
            [kept addObject:model];
        }
        if (kept.count) [out addObject:kept];
    }
    return out;
}

// v1.18 (item 10): view-level fallback for the main video
// share panel (AWESharePanelViewController). The data-source
// filter above only fires when Douyin routes the panel
// through setDataSource:; the main panel's rows can be built
// (or rebuilt) elsewhere, so hide by exact title match at the
// view level too. Reused cells are restored on every pass (only views we hid are
// un-hidden), and scans are throttled to 0.3s.
static char kDHShareRowHiddenKey;
static void DHShareMenuHideRowsInView(UIView *root) {
    if (![root isKindOfClass:[UIView class]]) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - dhShareMenuLastViewScan < 0.3) return;
    dhShareMenuLastViewScan = now;
    NSMutableSet *hiddenTitles = [NSMutableSet set];
    for (NSDictionary *item in DHShareMenuCatalog()) {
        NSString *tid = item[@"id"];
        if ([tid isKindOfClass:[NSString class]] && DHPrefBool(DHShareMenuHideKey(tid))) {
            NSString *title = item[@"title"];
            if ([title isKindOfClass:[NSString class]] && title.length) [hiddenTitles addObject:title];
        }
    }
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    NSInteger seen = 0, hidden = 0;
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        for (UIView *sub in v.subviews) [stack addObject:sub];
        NSString *text = nil;
        if ([v isKindOfClass:[UILabel class]]) text = ((UILabel *)v).text;
        else if ([v isKindOfClass:[UIButton class]]) text = [(UIButton *)v titleForState:UIControlStateNormal];
        if (!text.length) continue;
        seen++;
        BOOL shouldHide = [hiddenTitles containsObject:text];
        UIView *row = nil;
        NSUInteger depth = 0;
        for (UIView *a = v.superview; a && a != root && depth < 5; a = a.superview, depth++) {
            if ([a isKindOfClass:[UICollectionViewCell class]] || [a isKindOfClass:[UITableViewCell class]]) { row = a; break; }
        }
        if (!row) {
            UIView *parent = v.superview;
            if (parent && parent != root && ![parent isKindOfClass:[UICollectionView class]] && ![parent isKindOfClass:[UITableView class]] && ![parent isKindOfClass:[UIScrollView class]] && CGRectGetHeight(parent.bounds) <= 140) row = parent;
        }
        if (!row || row == root) continue;
        BOOL hiddenByUs = objc_getAssociatedObject(row, &kDHShareRowHiddenKey) != nil;
        if (shouldHide) {
            if (!row.hidden) row.hidden = YES;
            if (!hiddenByUs) {
                objc_setAssociatedObject(row, &kDHShareRowHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                hidden++;
            }
        } else if (hiddenByUs) {
            row.hidden = NO;
            objc_setAssociatedObject(row, &kDHShareRowHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    dhShareMenuViewSeen += seen;
    dhShareMenuViewHidden += hidden;
    if (seen > 0) {
        dhShareMenuProbe = [NSString stringWithFormat:@"视图层扫描：见过标题 %ld 个，本次隐藏 %ld 行（累计隐藏 %ld 行）", (long)seen, (long)hidden, (long)dhShareMenuViewHidden];
    }
}

// ---------- DYKiller 2/3/5 refresh helpers ----------
static void DHMessageCleanRefreshAll(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHMessageCleanRefreshAll(); }); return; }
    DHNoteRefreshRun(@"消息精简刷新");
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    NSMutableArray *views = [NSMutableArray array];
    Class listCls = NSClassFromString(@"AWEIMSkylightListView");
    if (listCls) DHFindViewsOfClass(win, listCls, views);
    for (UIView *v in views) {
        if ([v respondsToSelector:@selector(performShouldHiddenDelegate)]) ((void(*)(id, SEL))objc_msgSend)(v, @selector(performShouldHiddenDelegate));
    }
    UIViewController *vc = DHFindViewControllerNamed(@"AWEIMChatListViewController");
    if (vc && [vc respondsToSelector:@selector(reloadData)]) ((void(*)(id, SEL))objc_msgSend)(vc, @selector(reloadData));
}
static void DHProfileCleanRefreshAll(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHProfileCleanRefreshAll(); }); return; }
    DHNoteRefreshRun(@"主页精简刷新");
    @try {
    // v1.19 (item 9): the old version looked up
    // AWEUserProfileViewController / AWEProfileViewController —
    // NEITHER class exists in 41.4.0 — so it only did
    // [win setNeedsLayout] and a mode change did nothing until the
    // profile page was rebuilt. Now it drives the tracked objects
    // directly (DYKiller refresh model): nav components reloadData,
    // header view models reloadSections, tab components
    // updateUser:shouldRefreshTab: + p_updateTabView, avatar
    // sections reloadAvatarExtension, capsule components
    // setNeedsUpdate, plus a layout pass.
    dhProfileRefreshCount++;
    DHProfileTopBarRefresh();
    DHProfileHeaderRefresh();
    DHProfileNameAreaRefresh();
    DHProfileTabsRefresh();
    UIWindow *win = DHKeyWindow();
    if (win) [win setNeedsLayout];

    } @catch (NSException *e) { return; }
}
static void DHTabBarRemovalRefresh(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHTabBarRemovalRefresh(); }); return; }
    DHNoteRefreshRun(@"底栏移除刷新");
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    NSMutableArray *views = [NSMutableArray array];
    Class barCls = NSClassFromString(@"AWENormalModeTabBar");
    if (barCls) DHFindViewsOfClass(win, barCls, views);
    for (UIView *bar in views) [bar setNeedsLayout];
}
static void DHProgressRefreshAll(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHProgressRefreshAll(); }); return; }
    DHNoteRefreshRun(@"进度条/时长刷新");
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    NSMutableArray *views = [NSMutableArray array];
    Class sliderCls = NSClassFromString(@"AWEFeedProgressSlider");
    if (sliderCls) DHFindViewsOfClass(win, sliderCls, views);
    for (UIView *slider in views) {
        UIView *right = DHValueForKeySafe(slider, @"sliderRightView");
        if ([right isKindOfClass:[UIView class]]) {
            DHAdjustFade(right, DHProgressPlayedOnlyEnabled() ? 0 : 1, CGSizeZero);
        }
        [slider setNeedsLayout];
    }
    DHDurationRefreshAll();
}
static void DHClearNowPlayingIfBlocked(void) {
if (!DHBlockNowPlayingEnabled()) return;
// v1.28 (item 5): clear every tracked manager instance AND the
// shared instance (DYKiller DKClearFeedNowPlaying shape).
for (id inst in [DHNowPlayingManagers() allObjects]) {
if (inst && [inst respondsToSelector:@selector(clearNowPlayingInfo)]) {
((void(*)(id, SEL))objc_msgSend)(inst, @selector(clearNowPlayingInfo));
dhNowPlayingClearedCount++;
}
}
Class mgrCls = NSClassFromString(@"AWEFeedBackgroundPlayManager");
if (!mgrCls) return;
if (![mgrCls respondsToSelector:@selector(sharedInstance)]) return;
id inst = ((id(*)(id, SEL))objc_msgSend)(mgrCls, @selector(sharedInstance));
if (inst && [inst respondsToSelector:@selector(clearNowPlayingInfo)]) {
((void(*)(id, SEL))objc_msgSend)(inst, @selector(clearNowPlayingInfo));
dhNowPlayingClearedCount++;
}
}


// ---------- DYKiller 6.8: long-press copy on author/description rows ----------
// v1.28 (item 5): the old version was a shell — it read the text
// off the element via keys (nickname/text/title/content/desc) the
// element does not have (the description element only has
// _descriptionContext; there is no class named "Author"), so the
// recognizer was never installed, and it had no gesture delegate,
// so Douyin's own long-press would win anyway. This is the
// DYKiller 0.7.4 DKInfoLongPressCopy shape: identify rows by
// protocol (AWEPlayInteractionAuthorElementProtocol /
// AWEPlayInteractionDescriptionElementProtocol), read the text
// from element.model.author.nickname (@nickname) /
// model.descriptionString (model must be AWEAwemeModel), rows are
// AWEBaseElementView with an `element` property, and the text is
// read at touch time (the row is reused across videos) through a
// shared handler with a delegate (shouldReceiveTouch,
// shouldBeRequiredToFailByGestureRecognizer for ancestor
// long-press), 0.4s, toast + light haptic.
static NSInteger DHInfoCopyKindOfRow(UIView *row) {
static Protocol *authorProtocol = nil;
static Protocol *descriptionProtocol = nil;
static dispatch_once_t once;
dispatch_once(&once, ^{
authorProtocol = NSProtocolFromString(@"AWEPlayInteractionAuthorElementProtocol");
descriptionProtocol = NSProtocolFromString(@"AWEPlayInteractionDescriptionElementProtocol");
});
id element = DHValueForKeySafe(row, @"element");
if (!element) return 0;
if (authorProtocol && [element conformsToProtocol:authorProtocol]) return 1;
if (descriptionProtocol && [element conformsToProtocol:descriptionProtocol]) return 2;
// Fallback: class-name substring (protocol lookup can miss
// when the protocol is not in the runtime yet).
NSString *cls = NSStringFromClass([element class]);
if ([cls containsString:@"Author"]) return 1;
if ([cls containsString:@"Description"]) return 2;
return 0;
}

static NSString *DHInfoCopyTextForRow(UIView *row, NSInteger kind) {
if (kind!= 1 && kind!= 2) return nil;
if (kind == 1 &&!DHLongPressCopyNicknameEnabled()) return nil;
if (kind == 2 &&!DHLongPressCopyDescriptionEnabled()) return nil;
id element = DHValueForKeySafe(row, @"element");
id model = DHValueForKeySafe(element, @"model");
Class awemeCls = NSClassFromString(@"AWEAwemeModel");
if (!awemeCls || ![model isKindOfClass:awemeCls]) return nil;
if (kind == 1) {
NSString *name = DHValueForKeySafe(DHValueForKeySafe(model, @"author"), @"nickname");
return name.length? [@"@" stringByAppendingString:name]: nil;
}
NSString *text = DHValueForKeySafe(model, @"descriptionString");
return text.length? text: nil;
}

// v1.29 (item 2): fold-state snapshot of a description row —
// first UILabel with text in the row's subtree. numberOfLines
// is the fold signal: limited = folded, 0 = expanded.
static NSString *DHInfoCopyExpandStateOfRow(UIView *row) {
    if (!row) return @"无行";
    NSMutableArray *labels = [NSMutableArray array];
    DHFindViewsOfClass(row, [UILabel class], labels);
    for (UILabel *lb in labels) {
        if (![lb isKindOfClass:[UILabel class]] || !lb.text.length) continue;
        return [NSString stringWithFormat:@"行数=%ld 高=%.0f", (long)lb.numberOfLines, CGRectGetHeight(lb.frame)];
    }
    return @"无文案label";
}

@interface DHInfoLongPressCopyHandler: NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)handleLongPress:(UILongPressGestureRecognizer *)g;
@end
@implementation DHInfoLongPressCopyHandler
+ (instancetype)shared {
static DHInfoLongPressCopyHandler *s = nil;
static dispatch_once_t once;
dispatch_once(&once, ^{ s = [[self alloc] init];});
return s;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
return DHInfoCopyTextForRow(gesture.view, DHInfoCopyKindOfRow(gesture.view))!= nil;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
return [other isKindOfClass:[UILongPressGestureRecognizer class]] && other.view && other.view!= gesture.view
&& [gesture.view isDescendantOfView:other.view];
}
- (void)handleLongPress:(UILongPressGestureRecognizer *)g {
if (g.state!= UIGestureRecognizerStateBegan) return;
UIView *row = g.view;
NSInteger kind = DHInfoCopyKindOfRow(row);
NSString *text = DHInfoCopyTextForRow(row, kind);
if (!text.length) return;
[UIPasteboard generalPasteboard].string = text;
if (kind == 1) {
dhInfoCopyNicknameCount++;
DHShowToast(@"已复制用户名");
} else {
dhInfoCopyDescriptionCount++;
DHShowToast(@"已复制文案");
// v1.29 (item 2): snapshot the fold state now (finger still
// down, the tap hasn't fired yet) and re-check 0.6s later, so
// the diagnostic proves whether the caption expanded.
NSString *dhExpandBefore = DHInfoCopyExpandStateOfRow(row);
__weak UIView *dhExpandRow = row;
dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
dhInfoCopyExpandProbe = [NSString stringWithFormat:@"复制前 %@ 复制后0.6秒 %@", dhExpandBefore, DHInfoCopyExpandStateOfRow(dhExpandRow)];
});
}
@try {
UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
[gen impactOccurred];
} @catch (NSException *e) {}
}
@end

static void DHInfoLongPressCopyApplyStack(UIView *stackView) {
if (!DHLongPressCopyNicknameEnabled() &&!DHLongPressCopyDescriptionEnabled()) return;
NSArray *rows = DHValueForKeySafe(stackView, @"arrangedSubviews");
if (![rows isKindOfClass:[NSArray class]]) return;
DHInfoLongPressCopyHandler *handler = [DHInfoLongPressCopyHandler shared];
for (UIView *row in rows) {
if (![row isKindOfClass:[UIView class]]) continue;
if (objc_getAssociatedObject(row, &kDHCopyInstalledKey)) continue;
NSInteger kind = DHInfoCopyKindOfRow(row);
if (kind == 0) continue;
UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:handler action:@selector(handleLongPress:)];
g.minimumPressDuration = 0.4;
// v1.29 (item 2): v1.28 set cancelsTouchesInView = NO (DYKiller
// leaves the default YES). With NO, the touch-up after our
// long-press still reaches the description row's tap recognizer,
// which toggles expand — the caption auto-expanded after every
// copy. YES cancels the touch when our recognizer fires, so the
// tap never runs; it also stops Douyin's ancestor long-press
// panel from appearing, as DYKiller's copy intends.
g.cancelsTouchesInView = YES;
g.delegate = handler;
[row addGestureRecognizer:g];
objc_setAssociatedObject(row, &kDHCopyInstalledKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
if (kind == 1) dhInfoCopyInstalledNickname++;
else dhInfoCopyInstalledDescription++;
}
}


// ---------- DYKiller 6.9: copy comment without the @nickname: prefix ----------
static NSString *DHStripCommentCopyName(NSString *s) {
    if (!s.length || ![s hasPrefix:@"@"]) return s;
    NSRange r = [s rangeOfString:@":"];
    if (r.location == NSNotFound || r.location == 0) return s;
    NSString *rest = [s substringFromIndex:r.location + 1];
    return [rest stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

// ---------- v1.15 sort session (clean refactor) ----------
// The session is keyed by the comment panel's aweme id. Switching
// videos changes the id, which resets the cache before anything is
// captured or written back; the selected mode lives in
// NSUserDefaults and is untouched, so every new video keeps
// sorting with the chosen mode until the user picks another one.
// (DY778 has no sort code at all — see V115_CHECK.md — so this
// is a clean rebuild of DouyinHelper's own proven engine:
// DHReorderedSections / DHCommentModelFromSectionVM, with the v1.14
// disjoint-list guard kept only as a safety net inside
// DHApplySortToViewModel. v1.16: modes are DY778's 5, pins keep
// their slots, nothing is filtered out anymore.)
static NSString *DHCommentPanelAwemeID(void) {
    id aweme = nil;
    NSString *via = nil;
    if (dhCommentListVC) aweme = DHValueForAwemeModel(dhCommentListVC);
    if (aweme) via = @"listVC";
    if (!aweme && dhCommentListVC) {
        // v1.17: the comment list VC/VM expose no aweme property at
        // all (41.4.0 dump: only a pageContext ivar). Walk the
        // pageContext chain for an aweme model.
        id ctx = DHValueForKeySafe(dhCommentListVC, @"pageContext");
        if (!ctx) ctx = DHIvarValue(dhCommentListVC, "pageContext");
        if (ctx) aweme = DHValueForAwemeModel(ctx);
        if (!aweme) {
            id params = DHValueForKeySafe(ctx, @"params");
            if (params) aweme = DHValueForAwemeModel(params);
        }
        if (aweme) via = @"pageContext";
    }
    if (!aweme && dhCurrentVM) aweme = DHValueForAwemeModel(dhCurrentVM);
    if (aweme && !via) via = @"currentVM";
    if (!aweme && dhOriginalVM) aweme = DHValueForAwemeModel(dhOriginalVM);
    if (aweme && !via) via = @"originalVM";
    if (aweme) {
        dhSortSessionProbe = [NSString stringWithFormat:@"%@（%@）", DHAwemeID(aweme), via];
        return DHAwemeID(aweme);
    }
    // v1.17: fallback — the aweme captured at panel-open time from
    // the validated interactor (the panel always opens for the video
    // playing at that moment). Cleared when the panel closes, so it
    // can never leak into the next video's session.
    if (dhCommentPanelOpenedAwemeId.length) {
        dhSortSessionProbe = [NSString stringWithFormat:@"%@（面板打开时抓取）", dhCommentPanelOpenedAwemeId];
        return dhCommentPanelOpenedAwemeId;
    }
    return nil;
}
static void DHSortEnsureSessionForVM(id vm) {
    (void)vm;
    NSString *aid = DHCommentPanelAwemeID();
    if (!aid.length) return;
    if (![aid isEqualToString:dhSortSessionAwemeId ?: @""]) {
        DHResetCommentSortCache();
        dhSortSessionAwemeId = [aid copy];
        dhSortSessionProbe = [NSString stringWithFormat:@"%@（已建立）", aid];
    }
}

// ---------- Settings page cell builders (DY778-style rows) ----------
static UITableViewCell *DHSettingsSwitchCell(UITableView *tv, NSString *title, NSString *detail, NSString *icon, BOOL on, NSInteger tag) {
    static NSString *cid = @"DHSwitchCell";
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UISwitch *sw = [[UISwitch alloc] init];
        [sw addTarget:DHSortHelperShared() action:@selector(saveSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    }
    cell.textLabel.text = title;
    cell.detailTextLabel.text = detail;
    cell.imageView.image = [UIImage systemImageNamed:icon ?: @"circle"];
    cell.imageView.tintColor = DHIconTintColor();
    UISwitch *sw = (UISwitch *)cell.accessoryView;
    sw.on = on;
    sw.tag = tag;
    sw.onTintColor = DHIconTintColor();
    cell.backgroundColor = DHSettingsCardColor();
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    return cell;
}
static UITableViewCell *DHSettingsModeCell(UITableView *tv, NSString *title, NSString *detail, NSString *icon, NSInteger mode) {
    static NSString *cid = @"DHModeCell";
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.textLabel.text = title;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", detail, DHDisplayModeName(mode)];
    cell.imageView.image = [UIImage systemImageNamed:icon ?: @"circle"];
    cell.imageView.tintColor = DHIconTintColor();
    cell.backgroundColor = DHSettingsCardColor();
    return cell;
}
static UITableViewCell *DHSettingsNavCell(UITableView *tv, NSString *title, NSString *value, NSString *icon) {
    static NSString *cid = @"DHNavCell";
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.textLabel.text = title;
    cell.detailTextLabel.text = value;
    cell.imageView.image = [UIImage systemImageNamed:icon ?: @"circle"];
    cell.imageView.tintColor = DHIconTintColor();
    cell.backgroundColor = DHSettingsCardColor();
    return cell;
}

// ---------- Share-panel slimming sub-page (DYKiller 1) ----------
@interface DHShareMenuSettingsViewController : UITableViewController
@end
@implementation DHShareMenuSettingsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"分享面板精简";
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)DHShareMenuCatalog().count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *item = DHShareMenuCatalog()[indexPath.row];
    static NSString *cid = @"DHShareMenuCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.textLabel.text = item[@"title"];
    cell.detailTextLabel.text = @"打开后在分享面板隐藏该项";
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = DHPrefBool(DHShareMenuHideKey(item[@"id"]));
    sw.tag = 900 + (int)indexPath.row;
    [sw addTarget:self action:@selector(shareMenuSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}
- (void)shareMenuSwitchChanged:(UISwitch *)sw {
    NSInteger idx = sw.tag - 900;
    NSArray *cat = DHShareMenuCatalog();
    if (idx < 0 || idx >= (NSInteger)cat.count) return;
    NSString *key = DHShareMenuHideKey(cat[idx][@"id"]);
    [DHDefaults() setBool:sw.on forKey:key];
    [DHDefaults() synchronize]; DHPrefCacheReset();
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"首次打开分享面板时自动记录面板里的全部功能项；这里的开关在下次打开分享面板时生效。";
}
@end

// ---------- v1.16 (item 1): DY778 "评论设置" sub-page (Fig 2) ----------
// Layout mirrors the screenshot: 评论排序 group (enable switch +
// mode row + footnote), 正文显示 group (expand switch + footnote).
// Switch tags 240-241 are handled by
// DHSortHelper.saveSwitchChanged:.
@interface DHCommentSettingsViewController : UITableViewController
@end
@implementation DHCommentSettingsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    DHSettingsThemeAttach(self);
    self.title = @"评论设置";
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    return 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"评论排序";
    return @"正文显示";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"默认关闭。开启后重新打开评论区即可，在右上角放大按钮左侧显示排序图标；切换此开关无需重启抖音。安装新包后需完全退出并重开抖音。可选点赞数高的、图片分类、表情分类、语音分类或抖音默认；按当前作品记住选择。只整理已经加载的评论，继续下滑加载后会重新排序。图片/表情/语音分类把对应评论排在前面，其余评论保留原顺序；置顶与特殊内容保留位置，回复随主评论移动。";
    return @"默认关闭。开启后立即展开当前可见的长评论，后续浏览的长评论也会自动展开。仍可点击“收起”，在当前评论面板内不会再次自动展开您手动操作过的评论。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0 && indexPath.row == 0) {
        return DHSettingsSwitchCell(tableView, @"启用评论排序", @"点赞数高的·图片分类·表情分类·语音分类·抖音默认", @"arrow.up.arrow.down", DHCommentSortEnabled(), 240);
    }
    if (indexPath.section == 0) {
        return DHSettingsNavCell(tableView, @"当前排序", DHSortModeDisplayName(DHSortMode()), @"line.3.horizontal.decrease.circle");
    }
    return DHSettingsSwitchCell(tableView, @"评论正文默认展开", @"长评论自动展开，保留原生展开与收起操作", @"text.alignleft", DHCommentExpandEnabled(), 241);
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 1) {
        [self dhPickSortMode];
    }
}
- (void)dhPickSortMode {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"评论排序" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *mode in DHAllSortModes()) {
        NSString *title = DHSortModeDisplayName(mode);
        if ([mode isEqualToString:DHSortMode()]) title = [@"✓ " stringByAppendingString:title];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            DHSetSortMode(mode);
            DHApplyCurrentSort();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DHApplyCurrentSort();
            });
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, 100, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}
@end

// ---------- v1.16 (item 3): top-channel settings sub-page ----------
@interface DHChannelSettingsViewController : UITableViewController
@end
@implementation DHChannelSettingsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    DHSettingsThemeAttach(self);
    self.title = @"顶部频道";
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)DHChannelCatalog().count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *item = DHChannelCatalog()[indexPath.row];
    static NSString *cid = @"DHChannelCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.textLabel.text = item[@"title"];
    BOOL locked = [item[@"locked"] boolValue];
    cell.detailTextLabel.text = locked ? @"主频道/不可删除，不可隐藏" : ([item[@"present"] boolValue] ? @"打开隐藏该频道，关闭显示" : @"上次不在顶栏里");
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = DHChannelHidden(item[@"id"]);
    sw.enabled = !locked;
    sw.tag = 910 + (int)indexPath.row;
    [sw addTarget:self action:@selector(channelSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}
- (void)channelSwitchChanged:(UISwitch *)sw {
    NSInteger idx = sw.tag - 910;
    NSArray *cat = DHChannelCatalog();
    if (idx < 0 || idx >= (NSInteger)cat.count) return;
    [DHDefaults() setBool:sw.on forKey:[@"DouyinHelperHideTopChannel." stringByAppendingString:cat[idx][@"id"]]];
    [DHDefaults() synchronize]; DHPrefCacheReset();
    // v1.17 (item 1): refresh the probe live — the old probe only
    // updated inside the reload hook, so it still showed "已隐藏=0"
    // after toggling until the next home reload.
    dhTopChannelProbe = [NSString stringWithFormat:@"顶部频道 目录=%lu项 已隐藏=%ld（开关刚改，下次打开首页生效）",
        (unsigned long)DHChannelCatalog().count, (long)DHChannelHiddenCount()];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"打开开关隐藏该频道，关闭显示；主频道与不可删除的频道不会被隐藏。改动在下次打开首页时生效。";
}
@end

// ---------- v1.16 (item 3): work long-press menu settings sub-page ----------
@interface DHWorkMenuSettingsViewController : UITableViewController
@end
@implementation DHWorkMenuSettingsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    DHSettingsThemeAttach(self);
    self.title = @"作品长按菜单";
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)DHWorkMenuCatalog().count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *item = DHWorkMenuCatalog()[indexPath.row];
    static NSString *cid = @"DHWorkMenuCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.textLabel.text = item[@"title"];
    cell.detailTextLabel.text = @"打开后在作品长按菜单里隐藏该项";
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = DHWorkMenuHidden(item[@"id"]);
    sw.tag = 920 + (int)indexPath.row;
    [sw addTarget:self action:@selector(workMenuSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}
- (void)workMenuSwitchChanged:(UISwitch *)sw {
    NSInteger idx = sw.tag - 920;
    NSArray *cat = DHWorkMenuCatalog();
    if (idx < 0 || idx >= (NSInteger)cat.count) return;
    [DHDefaults() setBool:sw.on forKey:[@"DouyinHelperHideWorkMenu." stringByAppendingString:cat[idx][@"id"]]];
    [DHDefaults() synchronize]; DHPrefCacheReset();
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"首次打开作品长按菜单时自动记录菜单里的全部项目；这里的开关在下次打开菜单时生效。";
}
@end

// ---------- v1.16 (item 3): comment long-press menu settings sub-page ----------
@interface DHCommentMenuSettingsViewController : UITableViewController
@end
@implementation DHCommentMenuSettingsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    DHSettingsThemeAttach(self);
    self.title = @"评论长按菜单";
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)DHCommentMenuCatalog().count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *item = DHCommentMenuCatalog()[indexPath.row];
    static NSString *cid = @"DHCommentMenuCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.textLabel.text = item[@"title"];
    cell.detailTextLabel.text = @"打开后在评论长按菜单里隐藏该项";
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = DHCommentMenuHidden(item[@"id"]);
    sw.tag = 930 + (int)indexPath.row;
    [sw addTarget:self action:@selector(commentMenuSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}
- (void)commentMenuSwitchChanged:(UISwitch *)sw {
    NSInteger idx = sw.tag - 930;
    NSArray *cat = DHCommentMenuCatalog();
    if (idx < 0 || idx >= (NSInteger)cat.count) return;
    [DHDefaults() setBool:sw.on forKey:[@"DouyinHelperHideCommentMenu." stringByAppendingString:cat[idx][@"id"]]];
    [DHDefaults() synchronize]; DHPrefCacheReset();
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"首次打开评论长按菜单时自动记录菜单里的全部项目；这里的开关在下次打开菜单时生效。";
}
@end

static void DHCollectButtons(UIView *view, NSMutableArray<UIButton *> *out) {
    if (!view) return;
    if ([view isKindOfClass:[UIButton class]]) [out addObject:(UIButton *)view];
    for (UIView *sub in view.subviews) DHCollectButtons(sub, out);
}

// v1.4 (A): the top row holds (right to left) close X, fullscreen
// expand, and our sort button. v1.3 anchored a 64pt-wide text button
// immediately left of the close button, so it overlapped the expand
// button. Collect the top-row buttons sorted right-to-left; the sort
// button goes left of the SECOND-rightmost one (the expand button),
// never left of the close button alone.
static NSArray<UIButton *> *DHFindTopRowButtons(UIView *rootView) {
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    DHCollectButtons(rootView, buttons);
    NSMutableArray<UIButton *> *top = [NSMutableArray array];
    for (UIButton *b in buttons) {
        if (b.tag == kDHSortButtonTag) continue;
        if (b == dhSortButton) continue;
        if (dhSortButtonContainer && [b isDescendantOfView:dhSortButtonContainer]) continue;
        if (b.frame.size.width <= 0 || b.frame.size.height <= 0) continue;
        if (b.frame.origin.y > 120 || b.frame.size.height > 80) continue;
        [top addObject:b];
    }
    return [top sortedArrayUsingComparator:^NSComparisonResult(UIButton *a, UIButton *b) {
        if (a.frame.origin.x > b.frame.origin.x) return NSOrderedAscending;
        if (a.frame.origin.x < b.frame.origin.x) return NSOrderedDescending;
        return NSOrderedSame;
    }];
}

// ---------- v1.9 sort panel: custom panel anchored below the button ----------
// The v1.7 UIAlertController actionSheet is deleted; the panel is a
// ============================================================
// v1.16 — DY778 comment settings + DYKiller item 3 helpers.
// Sources: DY778 Fig 1/Fig 2 screenshots (the GitHub repo has no
// sort/blue-symbol code — see V116_CHECK.md); DYKiller full clone
// /tmp/dykiller-ref (TopChannel, LongPressMenu, VideoFullscreen,
// PublishInfo, Progress). All helpers use KVC/DHValueForKeySafe so
// a missing field degrades to "not found" instead of a crash.
// ============================================================

// ---------- v1.16 (item 3): top-channel catalog (DYKiller TopChannel) ----------
static NSArray *DHChannelCatalog(void) {
    id stored = DHPrefObject(@"DouyinHelperTopChannelCatalog");
    if (![stored isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (id entry in (NSArray *)stored) {
        if (![entry isKindOfClass:[NSDictionary class]]) continue;
        if ([entry[@"id"] isKindOfClass:[NSString class]] && [(NSString *)entry[@"id"] length]) [out addObject:entry];
    }
    return [out copy];
}

static void DHChannelRecord(NSArray *models, NSArray *channelIDs) {
    // Port of DKTopChannelRecord: rebuild the catalog in the current
    // top-bar order; channels missing from this reload are appended
    // with present=NO.
    NSMutableDictionary<NSString *, id> *modelByID = [NSMutableDictionary dictionary];
    for (id model in models) {
        id cid = DHValueForKeySafe(model, @"channelID");
        if ([cid isKindOfClass:[NSString class]] && [(NSString *)cid length] && !modelByID[cid]) modelByID[cid] = model;
    }
    NSArray *old = DHChannelCatalog();
    NSMutableDictionary<NSString *, NSDictionary *> *oldByID = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in old) oldByID[entry[@"id"]] = entry;
    NSMutableArray *catalog = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id channelID in channelIDs) {
        if (![channelID isKindOfClass:[NSString class]] || [seen containsObject:channelID]) continue;
        id model = modelByID[channelID];
        if (!model) continue;
        [seen addObject:channelID];
        id titleVal = DHValueForKeySafe(model, @"title");
        NSString *name = ([titleVal isKindOfClass:[NSString class]] && [(NSString *)titleVal length]) ? titleVal : channelID;
        id oldTitle = oldByID[channelID][@"title"];
        NSString *title = ([oldTitle isKindOfClass:[NSString class]] && [(NSString *)oldTitle length]) ? oldTitle : name;
        // DYKiller DKModelLocked: missing deletable counts as
        // deletable; locked only when deletable is explicitly NO,
        // or the channel is the main tab.
        id delVal = DHValueForKeySafe(model, @"deletable");
        BOOL locked = (delVal && ![delVal boolValue]) || [DHValueForKeySafe(model, @"isMainTab") boolValue];
        [catalog addObject:@{@"id": channelID, @"title": title, @"locked": @(locked), @"present": @YES}];
    }
    for (NSDictionary *entry in old) {
        if (![seen containsObject:entry[@"id"]]) {
            NSMutableDictionary *e = [entry mutableCopy];
            e[@"present"] = @NO;
            [catalog addObject:e];
        }
    }
    if (![catalog isEqualToArray:old]) {
        [DHDefaults() setObject:catalog forKey:@"DouyinHelperTopChannelCatalog"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
    }
}

static NSInteger DHChannelHiddenCount(void) {
    NSInteger n = 0;
    for (NSDictionary *entry in DHChannelCatalog()) {
        if ([entry[@"locked"] boolValue]) continue;
        if (DHChannelHidden(entry[@"id"])) n++;
    }
    return n;
}

static void DHSetAllTopChannelsHidden(BOOL hidden) {
    for (NSDictionary *entry in DHChannelCatalog()) {
        if ([entry[@"locked"] boolValue]) continue;
        [DHDefaults() setBool:hidden forKey:[@"DouyinHelperHideTopChannel." stringByAppendingString:entry[@"id"]]];
    }
    [DHDefaults() synchronize]; DHPrefCacheReset();
}

// ---------- v1.16 (item 3): long-press menu catalogs (DYKiller LongPressMenu) ----------
static NSArray *DHMenuCatalogForKey(NSString *key) {
    id stored = DHPrefObject(key);
    if (![stored isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (id entry in (NSArray *)stored) {
        if (![entry isKindOfClass:[NSDictionary class]]) continue;
        if ([entry[@"id"] isKindOfClass:[NSString class]] && [(NSString *)entry[@"id"] length]) [out addObject:entry];
    }
    return [out copy];
}

static void DHMenuRecordForKey(NSString *key, NSArray *entries) {
    if (!entries.count) return;
    NSArray *old = DHMenuCatalogForKey(key);
    NSMutableArray *merged = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *e in entries) {
        if ([seen containsObject:e[@"id"]]) continue;
        [seen addObject:e[@"id"]];
        [merged addObject:e];
    }
    for (NSDictionary *e in old) if (![seen containsObject:e[@"id"]]) [merged addObject:e];
    if (![merged isEqualToArray:old]) {
        [DHDefaults() setObject:merged forKey:key];
        [DHDefaults() synchronize]; DHPrefCacheReset();
    }
}

static NSArray *DHWorkMenuCatalog(void) {
    return DHMenuCatalogForKey(@"DouyinHelperWorkMenuCatalog");
}

static void DHWorkMenuRecord(NSArray *groups) {
    NSMutableArray *entries = [NSMutableArray array];
    for (id group in groups) {
        id items = DHValueForKeySafe(group, @"groupArr");
        if (![items isKindOfClass:[NSArray class]]) continue;
        for (id item in (NSArray *)items) {
            id itemID = DHValueForKeySafe(item, @"panelBizVMIdentifier");
            if (![itemID isKindOfClass:[NSString class]] || ![(NSString *)itemID length]) continue;
            id title = DHValueForKeySafe(item, @"describeString");
            NSString *t = ([title isKindOfClass:[NSString class]] && [(NSString *)title length]) ? title : itemID;
            [entries addObject:@{@"id": itemID, @"title": t}];
        }
    }
    DHMenuRecordForKey(@"DouyinHelperWorkMenuCatalog", entries);
}

static id DHFeedMenuCopyGroup(id source, NSArray *items) {
    Class cls = NSClassFromString(@"AWELongPressPanelViewGroupModel");
    if (!cls || ![source isKindOfClass:cls]) return nil;
    id group = [cls new];
    if (!group) return nil;
    @try {
        [group setValue:DHValueForKeySafe(source, @"groupType") forKey:@"groupType"];
        [group setValue:DHValueForKeySafe(source, @"isModern") forKey:@"isModern"];
        [group setValue:DHValueForKeySafe(source, @"cellHeight") forKey:@"cellHeight"];
        [group setValue:DHValueForKeySafe(source, @"hasMore") forKey:@"hasMore"];
        id before = DHValueForKeySafe(source, @"groupArr");
        long long rows = [DHValueForKeySafe(source, @"numberOfRowsInSection") longLongValue];
        long long beforeCount = [before isKindOfClass:[NSArray class]] ? (long long)[(NSArray *)before count] : -1;
        [group setValue:@(rows == beforeCount ? (long long)items.count : rows) forKey:@"numberOfRowsInSection"];
        [group setValue:items forKey:@"groupArr"];
    } @catch (NSException *e) { return nil; }
    return group;
}

static NSArray *DHWorkMenuFilter(NSArray *groups) {
    if (![groups isKindOfClass:[NSArray class]] || !groups.count) return groups;
    BOOL anyHidden = NO;
    NSMutableArray *out = [NSMutableArray array];
    for (id group in groups) {
        id items = DHValueForKeySafe(group, @"groupArr");
        if (![items isKindOfClass:[NSArray class]]) { [out addObject:group]; continue; }
        NSMutableArray *kept = [NSMutableArray array];
        for (id item in (NSArray *)items) {
            id itemID = DHValueForKeySafe(item, @"panelBizVMIdentifier");
            if ([itemID isKindOfClass:[NSString class]] && DHWorkMenuHidden(itemID)) { anyHidden = YES; continue; }
            [kept addObject:item];
        }
        if (kept.count == [(NSArray *)items count]) { [out addObject:group]; continue; }
        if (kept.count == 0) continue;
        id copy = DHFeedMenuCopyGroup(group, kept);
        if (copy) [out addObject:copy];
    }
    if (!anyHidden) return groups;
    if (!out.count) {
        // All native items removed: keep the first groupType==0
        // group's empty copy as the panel structure (DYKiller).
        for (id group in groups) {
            if ([DHValueForKeySafe(group, @"groupType") integerValue] == 0) {
                id empty = DHFeedMenuCopyGroup(group, @[]);
                if (empty) return @[empty];
            }
        }
        return groups;
    }
    return [out copy];
}

static NSArray *DHCommentMenuCatalog(void) {
    return DHMenuCatalogForKey(@"DouyinHelperCommentMenuCatalog");
}

static void DHCommentMenuRecord(NSArray *entries) {
    DHMenuRecordForKey(@"DouyinHelperCommentMenuCatalog", entries);
}

// v1.17 (item 1): DYKiller 0.7.4 hooks the dataArray GETTER, not
// setDataArray: — 41.4.0 populates the panel through the getter, so
// the v1.16 setter hook never fired (catalog stayed 0). Both entry
// points run the same record+filter; the counters prove which one
// actually ran on device. The panel VC is passed through so the
// media-save merge (item 7) can read its awemeModel.
static NSArray *DHWorkMenuProcessGroups(NSArray *groups, BOOL isGetter, id panel) {
    if (isGetter) dhWorkMenuDataArrayCalls++;
    else dhWorkMenuSetDataCalls++;
    if ([groups isKindOfClass:[NSArray class]]) {
        dhWorkMenuGroupsSeen += groups.count;
        for (id g in groups) {
            id items = DHValueForKeySafe(g, @"groupArr");
            if ([items isKindOfClass:[NSArray class]]) dhWorkMenuItemsSeen += [(NSArray *)items count];
        }
    }
    DHWorkMenuRecord(groups);
    NSArray *filtered = DHWorkMenuFilter(groups);
    NSArray *merged = DHFeedPanelMergeSaveItems(filtered, panel);
    dhWorkMenuProbe = [NSString stringWithFormat:@"setDataArray=%ld次 dataArray=%ld次 见过%ld组%ld项 目录=%lu项",
        (long)dhWorkMenuSetDataCalls, (long)dhWorkMenuDataArrayCalls,
        (long)dhWorkMenuGroupsSeen, (long)dhWorkMenuItemsSeen,
        (unsigned long)DHWorkMenuCatalog().count];
    return merged;
}

// ---------- v1.17 (item 7): feed long-press save (DYKiller 0.7.4) ----------
// DKFeedLongPressSave.xm, ported: plugin items are
// AWELongPressPanelBaseViewModel (actionType 7701+, duxIconName
// ic_boxarrowdownhigh_outlined, action block), merged next to the
// native save (actionType 121 — removed when video/current is on)
// or after speed (31), else into the last group; tapping dismisses
// the panel via AWELongPressPanelManager with a 0.6s fallback, then
// saves through our own engine (NSURLSession + progress capsule +
// PHPhotoLibrary), which keeps the AVIF screen-image fallback and
// the GIF frame-rebuild that DYKiller lacks (see V117_CHECK.md).
static void DHMediaSaveRecord(NSString *entry, NSString *source, NSString *result) {
    if (!dhMediaSaveEntries) dhMediaSaveEntries = [NSMutableArray array];
    NSString *line = [NSString stringWithFormat:@"%@ | %@ | %@", entry ?: @"?", source ?: @"?", result ?: @"?"];
    [dhMediaSaveEntries addObject:line];
    while (dhMediaSaveEntries.count > 10) [dhMediaSaveEntries removeObjectAtIndex:0];
}

static void DHMediaSaveHaptic(void) {
    if (!DHMediaSaveHapticEnabled()) return;
    if (@available(iOS 10.0, *)) {
        UINotificationFeedbackGenerator *gen = [[UINotificationFeedbackGenerator alloc] init];
        [gen prepare];
        [gen notificationOccurred:UINotificationFeedbackTypeSuccess];
    }
}

static id DHFeedPanelSaveItem(id aweme, NSString *title, unsigned long long actionType, NSInteger kind, id panel) {
    Class cls = NSClassFromString(@"AWELongPressPanelBaseViewModel");
    if (!cls) return nil;
    id model = [cls new];
    if ([model respondsToSelector:@selector(setAwemeModel:)]) [model setValue:aweme forKey:@"awemeModel"];
    if ([model respondsToSelector:@selector(setActionType:)]) [model setValue:@(actionType) forKey:@"actionType"];
    if ([model respondsToSelector:@selector(setDuxIconName:)]) [model setValue:@"ic_boxarrowdownhigh_outlined" forKey:@"duxIconName"];
    if ([model respondsToSelector:@selector(setDescribeString:)]) [model setValue:title forKey:@"describeString"];
    if ([model respondsToSelector:@selector(setAction:)]) {
        NSString *source = [@"长按面板·" stringByAppendingString:title];
        __weak id weakPanel = panel;
        void (^action)(void) = ^{ DHFeedSaveRun(aweme, kind, source, weakPanel); };
        [model setValue:[action copy] forKey:@"action"];
    }
    return model;
}

static id DHFeedPanelGroupCopy(id source, NSArray *items) {
    Class cls = NSClassFromString(@"AWELongPressPanelViewGroupModel");
    if (!cls) return nil;
    id group = [cls new];
    if ([source isKindOfClass:cls]) {
        @try {
            [group setValue:DHValueForKeySafe(source, @"groupType") forKey:@"groupType"];
            [group setValue:DHValueForKeySafe(source, @"isModern") forKey:@"isModern"];
            [group setValue:DHValueForKeySafe(source, @"cellHeight") forKey:@"cellHeight"];
            [group setValue:DHValueForKeySafe(source, @"hasMore") forKey:@"hasMore"];
            NSNumber *rows = DHValueForKeySafe(source, @"numberOfRowsInSection");
            NSArray *oldItems = DHValueForKeySafe(source, @"groupArr");
            if ([rows isKindOfClass:[NSNumber class]] && [oldItems isKindOfClass:[NSArray class]] && [rows longLongValue] == (long long)[(NSArray *)oldItems count]) {
                [group setValue:@(items.count) forKey:@"numberOfRowsInSection"];
            } else {
                [group setValue:rows forKey:@"numberOfRowsInSection"];
            }
        } @catch (NSException *e) { }
    }
    @try { [group setValue:items forKey:@"groupArr"]; } @catch (NSException *e) { return nil; }
    return group;
}

static NSArray *DHFeedPanelMergeGroups(NSArray *groups, NSArray *added, BOOL removeNative) {
    NSInteger nativeGroup = -1, nativeIndex = -1, speedGroup = -1;
    for (NSUInteger g = 0; g < groups.count; g++) {
        id items = DHValueForKeySafe(groups[g], @"groupArr");
        if (![items isKindOfClass:[NSArray class]]) continue;
        for (NSUInteger i = 0; i < [(NSArray *)items count]; i++) {
            id v = DHValueForKeySafe(items[i], @"actionType");
            unsigned long long t = [v respondsToSelector:@selector(unsignedLongLongValue)] ? [v unsignedLongLongValue] : 0;
            if (t == 121 && nativeGroup < 0) { nativeGroup = (NSInteger)g; nativeIndex = (NSInteger)i; }
            if (t == 31 && speedGroup < 0) speedGroup = (NSInteger)g;
        }
    }
    NSMutableArray *out = [groups mutableCopy];
    if (nativeGroup >= 0) {
        NSMutableArray *items = [DHValueForKeySafe(groups[nativeGroup], @"groupArr") mutableCopy];
        if (!items) return groups;
        if (removeNative) [items removeObjectAtIndex:nativeIndex];
        NSUInteger at = removeNative ? (NSUInteger)nativeIndex : (NSUInteger)nativeIndex + 1;
        if (at > items.count) at = items.count;
        [items insertObjects:added atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(at, added.count)]];
        id group = DHFeedPanelGroupCopy(groups[nativeGroup], items);
        if (group) out[nativeGroup] = group;
    } else if (speedGroup >= 0) {
        NSMutableArray *items = [DHValueForKeySafe(groups[speedGroup], @"groupArr") mutableCopy];
        if (!items) return groups;
        [items addObjectsFromArray:added];
        id group = DHFeedPanelGroupCopy(groups[speedGroup], items);
        if (group) out[speedGroup] = group;
    } else {
        id last = groups.lastObject;
        id lastItems = DHValueForKeySafe(last, @"groupArr");
        id group = DHFeedPanelGroupCopy(last, added);
        if (group && [lastItems isKindOfClass:[NSArray class]] && [(NSArray *)lastItems count] == 0) out[out.count - 1] = group;
        else if (group) [out addObject:group];
    }
    return out;
}

static NSArray *DHFeedPanelMergeSaveItems(NSArray *groups, id panel) {
    if (!DHMediaSaveFeedVideoEnabled() && !DHMediaSaveFeedCurrentImageEnabled() && !DHMediaSaveFeedAllImagesEnabled() && !DHMediaSaveFeedCoverEnabled() && !DHMediaSaveFeedMusicEnabled()) return groups;
    if (![groups isKindOfClass:[NSArray class]]) return groups;
    // DYKiller reads awemeModel off the panel VC; fall back to the
    // validated interactor model when the panel has none.
    id aweme = DHValueForKeySafe(panel, @"awemeModel");
    if (!DHValidateAweme(aweme)) {
        id interactorAweme = dhInteractor ? DHValueForKeySafe(dhInteractor, @"model") : nil;
        if (DHValidateAweme(interactorAweme)) aweme = interactorAweme;
    }
    if (!DHValidateAweme(aweme)) return groups;
    BOOL album = DHStrictAlbumImagesOfAweme(aweme).count > 0;
    id video = DHValueForKeySafe(aweme, @"video");
    BOOL animated = DHValueForKeySafe(aweme, @"animatedImageVideoInfo") != nil;
    NSMutableArray *added = [NSMutableArray array];
    BOOL removeNative = NO;
    if (!album && DHMediaSaveFeedVideoEnabled() && video && DHSelectVideoCandidates(video).count) {
        id item = DHFeedPanelSaveItem(aweme, animated ? @"保存实况" : @"保存视频", 7701, 0, panel);
        if (item) { [added addObject:item]; removeNative = YES; }
    }
    if (album && DHMediaSaveFeedCurrentImageEnabled() && DHAlbumImagesOfAweme(aweme).count) {
        id item = DHFeedPanelSaveItem(aweme, animated ? @"保存当前实况" : @"保存当前图片", 7702, 1, panel);
        if (item) { [added addObject:item]; removeNative = YES; }
    }
    if (album && DHMediaSaveFeedAllImagesEnabled() && DHAlbumImagesOfAweme(aweme).count > 1) {
        id item = DHFeedPanelSaveItem(aweme, @"保存全部图片", 7703, 2, panel);
        if (item) [added addObject:item];
    }
    if (!album && DHMediaSaveFeedCoverEnabled() && video) {
        NSString *cover = DHOriginURLString(DHValueForKeySafe(video, @"coverURL"));
        if (!cover.length) cover = DHOriginURLString(DHValueForKeySafe(aweme, @"coverURL"));
        if (cover.length) {
            id item = DHFeedPanelSaveItem(aweme, @"保存封面", 7704, 3, panel);
            if (item) [added addObject:item];
        }
    }
    if (DHMediaSaveFeedMusicEnabled() && DHMusicURLForAweme(aweme).length) {
        id item = DHFeedPanelSaveItem(aweme, @"保存音乐", 7705, 4, panel);
        if (item) [added addObject:item];
    }
    if (!added.count) return groups;
    return DHFeedPanelMergeGroups(groups, added, removeNative);
}

// kind: 0 video, 1 current image, 2 all images, 3 cover, 4 music.
static void DHFeedSaveVideo(id aweme, NSString *source) {
    DHDownloadResolveProbe(aweme, source);
    id video = DHValueForKeySafe(aweme, @"video");
    if (!video) { DHShowToast(@"拿不到视频地址"); DHMediaSaveRecord(source, @"—", @"无视频"); return; }
    id animInfo = DHValueForKeySafe(aweme, @"animatedImageVideoInfo");
    if (animInfo) {
        NSMutableArray *coverURLs = [NSMutableArray array];
        for (id src in @[video, aweme]) {
            NSString *c = DHOriginURLString(DHValueForKeySafe(src, @"coverURL"));
            if (c.length && ![coverURLs containsObject:c]) [coverURLs addObject:c];
        }
        NSArray *imgCands = DHSelectImageCandidates(coverURLs, nil);
        NSArray *vidCands = DHSelectVideoCandidates(video);
        DHDownloadLivePhotoCandidates(imgCands, vidCands, @"动图实况");
        DHMediaSaveRecord(source, @"封面+视频候选", @"已开始保存实况");
        return;
    }
    NSArray *vidCands = DHSelectVideoCandidates(video);
    if (!vidCands.count) { DHShowToast(@"拿不到视频地址"); DHMediaSaveRecord(source, @"—", @"无可用候选"); return; }
    // No preventDownload confirm for panel saves (DYKiller 0.7.4
    // saves regardless of the author's flag).
    NSString *musicURL = DHVideoAudioMixEnabled() ? DHMusicURLForAweme(aweme) : nil;
    NSString *firstURL = ((NSDictionary *)vidCands[0])[@"urls"][0];
    DHMediaSaveRecord(source, [NSString stringWithFormat:@"%@ %@", ((NSDictionary *)vidCands[0])[@"tag"] ?: @"?", DHURLHostHint(firstURL)], @"已开始下载");
    DHDownloadCandidatesToPhotos(vidCands, YES, @"视频", musicURL);
}

static void DHSaveAllAlbumImages(id aweme, NSString *source) {
    DHDownloadResolveProbe(aweme, source);
    NSArray *album = DHAlbumImagesOfAweme(aweme);
    DHMediaSaveRecord(source, [NSString stringWithFormat:@"图集 %lu 张", (unsigned long)album.count], album.count ? @"已开始保存" : @"不是图文");
    [DHDownloadHelperShared() downloadAlbumImages:aweme];
}

static void DHSaveCoverImage(id aweme, NSString *source) {
    DHDownloadResolveProbe(aweme, source);
    id video = DHValueForKeySafe(aweme, @"video");
    NSString *cover = DHOriginURLString(DHValueForKeySafe(video, @"coverURL"));
    if (!cover.length) cover = DHOriginURLString(DHValueForKeySafe(aweme, @"coverURL"));
    if (!cover.length) { DHShowToast(@"拿不到封面地址"); DHMediaSaveRecord(source, @"—", @"无封面地址"); return; }
    NSArray *cands = DHSelectImageCandidates(@[cover], nil);
    if (!cands.count) { DHShowToast(@"拿不到封面地址"); DHMediaSaveRecord(source, DHURLHostHint(cover), @"无可用候选"); return; }
    DHMediaSaveRecord(source, DHURLHostHint(cover), @"已开始下载");
    DHDownloadCandidatesToPhotos(cands, NO, @"封面", nil);
}

static void DHSaveMusic(id aweme, NSString *source) {
    DHDownloadResolveProbe(aweme, source);
    NSString *urlString = DHMusicURLForAweme(aweme);
    if (!urlString.length) { DHShowToast(@"这条没有可保存的音乐"); DHMediaSaveRecord(source, @"—", @"无音乐地址"); return; }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { DHShowToast(@"音乐地址无效"); DHMediaSaveRecord(source, @"—", @"地址无效"); return; }
    DHShowToast(@"正在下载音乐…");
    NSURLSession *session = [NSURLSession sharedSession];
    [[session downloadTaskWithURL:url completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        if (error || !location) {
            dispatch_async(dispatch_get_main_queue(), ^{ DHShowToast(@"音乐下载失败"); });
            DHMediaSaveRecord(source, DHURLHostHint(urlString), @"下载失败");
            return;
        }
        NSString *name = response.suggestedFilename.length ? response.suggestedFilename : @"douyin-music.mp3";
        NSString *dest = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
        [[NSFileManager defaultManager] removeItemAtPath:dest error:nil];
        NSError *moveError = nil;
        if (![[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:dest] error:&moveError]) {
            dispatch_async(dispatch_get_main_queue(), ^{ DHShowToast(@"音乐保存失败"); });
            DHMediaSaveRecord(source, DHURLHostHint(urlString), @"移动文件失败");
            return;
        }
        DHMediaSaveRecord(source, DHURLHostHint(urlString), @"已下载，弹出分享面板");
        dispatch_async(dispatch_get_main_queue(), ^{
            UIViewController *top = DHTopViewController();
            if (!top) return;
            UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:dest]] applicationActivities:nil];
            [top presentViewController:sheet animated:YES completion:nil];
        });
    }] resume];
}

static void DHFeedSaveRun(id aweme, NSInteger kind, NSString *source, id panel) {
    __block BOOL started = NO;
    void (^run)(void) = ^{
        if (started) return;
        started = YES;
        if (kind == 0) DHFeedSaveVideo(aweme, source);
        else if (kind == 1) { DHSaveCurrentAlbumImage(aweme); DHMediaSaveRecord(source, @"图集当前张", @"已开始保存"); }
        else if (kind == 2) DHSaveAllAlbumImages(aweme, source);
        else if (kind == 3) DHSaveCoverImage(aweme, source);
        else if (kind == 4) DHSaveMusic(aweme, source);
    };
    // Dismiss the panel first (DYKiller: manager dismiss + 0.6s
    // fallback so a missing completion can never swallow the save).
    Class managerClass = NSClassFromString(@"AWELongPressPanelManager");
    id manager = [managerClass respondsToSelector:@selector(shareInstance)] ? [managerClass shareInstance] : nil;
    if ([manager respondsToSelector:@selector(dismissWithAnimation:completion:)]) {
        [manager dismissWithAnimation:YES completion:^{ dispatch_async(dispatch_get_main_queue(), run); }];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), run);
}

static NSArray *DHCommentFilterModels(NSArray *models) {
    if (![models isKindOfClass:[NSArray class]] || !models.count) return models;
    NSMutableArray *entries = [NSMutableArray array];
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:models.count];
    for (id element in models) {
        NSString *itemID = nil;
        if ([element respondsToSelector:@selector(elementType)]) {
            unsigned long long type = ((unsigned long long (*)(id, SEL))objc_msgSend)(element, @selector(elementType));
            itemID = [NSString stringWithFormat:@"%llu", type];
        }
        if (!itemID) { [kept addObject:element]; continue; }
        id content = [element respondsToSelector:@selector(elementContent)] ? ((id (*)(id, SEL))objc_msgSend)(element, @selector(elementContent)) : nil;
        if ([content isKindOfClass:[NSAttributedString class]]) content = [(NSAttributedString *)content string];
        NSString *title = ([content isKindOfClass:[NSString class]] && [(NSString *)content length]) ? content : itemID;
        [entries addObject:@{@"id": itemID, @"title": title}];
        if (!DHCommentMenuHidden(itemID)) [kept addObject:element];
    }
    if (entries.count) DHCommentMenuRecord(entries);
    return kept.count == models.count ? models : [kept copy];
}

static NSArray *DHCommentFilterSections(NSArray *sections) {
    if (![sections isKindOfClass:[NSArray class]]) return sections;
    Class shareClass = NSClassFromString(@"AWEIMShareImpl.ShareCommentHorizontalSectionViewModel");
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:sections.count];
    BOOL found = NO;
    for (id section in sections) {
        if (shareClass && [section isKindOfClass:shareClass]) {
            found = YES;
            if (DHCommentMenuHidden(@"share")) continue;
        }
        [kept addObject:section];
    }
    if (found) DHCommentMenuRecord(@[@{@"id": @"share", @"title": @"分享评论给"}]);
    return kept.count == sections.count ? sections : [kept copy];
}








// v1.17 (item 1): re-nail the Merge container to full frame on demand
// (comment panel open, video change). The v1.16 setFrame: hook only
// fires when Douyin writes a different frame — when the video is
// shrunk by a layout pass that never touches the Merge root view's
// frame, nothing re-nails it. This walks the key window for the
// Merge VC's own view (nextResponder) and applies the target frame.

// ---------- v1.16 (item 3): publish time & region (DYKiller PublishInfo, simplified) ----------
// No GeoNames, no city-code tables: time from createTime, region from
// ipAttribution (minus the "IP属地：" prefix), falling back to region.
static const char kDHPublishBaseTextKey = 0;
static const char kDHPublishBaseWidthKey = 0;
static const char kDHPublishBaseFontKey = 0;
static const char kDHPublishFontLabelKey = 0;
// v1.29 (item 3): saved native height constants for the
// line-height tightening restore (label height + row height).
static const char kDHPublishBaseLabelHeightKey = 0;
static const char kDHPublishBaseRowHeightKey = 0;

static NSHashTable *DHPublishElements(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}

// v1.67 (item 4): 地级市. Code -> "省 市" table ported verbatim from
// DYYY CityManager (MIT, huami1314/DYYY 3.0.2); values already carry
// the province and city separated by a space ("江西 赣州").
static NSDictionary<NSString *, NSString *> *DHCityCodeMap(void) {
    static NSDictionary *m = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = @{
        // 直辖市（包含省级和市级代码）
        @"110000" : @"北京",
        @"110100" : @"北京",
        @"120000" : @"天津",
        @"120100" : @"天津",
        @"310000" : @"上海",
        @"310100" : @"上海",
        @"500000" : @"重庆",
        @"500100" : @"重庆",
        // 河北省
        @"130000" : @"河北",
        @"130100" : @"河北 石家庄",
        @"130200" : @"河北 唐山",
        @"130300" : @"河北 秦皇岛",
        @"130400" : @"河北 邯郸",
        @"130500" : @"河北 邢台",
        @"130600" : @"河北 保定",
        @"130700" : @"河北 张家口",
        @"130800" : @"河北 承德",
        @"130900" : @"河北 沧州",
        @"131000" : @"河北 廊坊",
        @"131100" : @"河北 衡水",
        // 山西省
        @"140000" : @"山西",
        @"140100" : @"山西 太原",
        @"140200" : @"山西 大同",
        @"140300" : @"山西 阳泉",
        @"140400" : @"山西 长治",
        @"140500" : @"山西 晋城",
        @"140600" : @"山西 朔州",
        @"140700" : @"山西 晋中",
        @"140800" : @"山西 运城",
        @"140900" : @"山西 忻州",
        @"141000" : @"山西 临汾",
        @"141100" : @"山西 吕梁",
        // 内蒙古自治区
        @"150000" : @"内蒙古",
        @"150100" : @"内蒙古 呼和浩特",
        @"150200" : @"内蒙古 包头",
        @"150300" : @"内蒙古 乌海",
        @"150400" : @"内蒙古 赤峰",
        @"150500" : @"内蒙古 通辽",
        @"150600" : @"内蒙古 鄂尔多斯",
        @"150700" : @"内蒙古 呼伦贝尔",
        @"150800" : @"内蒙古 巴彦淖尔",
        @"150900" : @"内蒙古 乌兰察布",
        @"152200" : @"内蒙古 兴安",
        @"152500" : @"内蒙古 锡林郭勒",
        @"152900" : @"内蒙古 阿拉善",
        // 辽宁省
        @"210000" : @"辽宁",
        @"210100" : @"辽宁 沈阳",
        @"210200" : @"辽宁 大连",
        @"210300" : @"辽宁 鞍山",
        @"210400" : @"辽宁 抚顺",
        @"210500" : @"辽宁 本溪",
        @"210600" : @"辽宁 丹东",
        @"210700" : @"辽宁 锦州",
        @"210800" : @"辽宁 营口",
        @"210900" : @"辽宁 阜新",
        @"211000" : @"辽宁 辽阳",
        @"211100" : @"辽宁 盘锦",
        @"211200" : @"辽宁 铁岭",
        @"211300" : @"辽宁 朝阳",
        @"211400" : @"辽宁 葫芦岛",
        // 吉林省
        @"220000" : @"吉林",
        @"220100" : @"吉林 长春",
        @"220200" : @"吉林 吉林",
        @"220300" : @"吉林 四平",
        @"220400" : @"吉林 辽源",
        @"220500" : @"吉林 通化",
        @"220600" : @"吉林 白山",
        @"220700" : @"吉林 松原",
        @"220800" : @"吉林 白城",
        @"222400" : @"吉林 延边",
        // 黑龙江省
        @"230000" : @"黑龙江",
        @"230100" : @"黑龙江 哈尔滨",
        @"230200" : @"黑龙江 齐齐哈尔",
        @"230300" : @"黑龙江 鸡西",
        @"230400" : @"黑龙江 鹤岗",
        @"230500" : @"黑龙江 双鸭山",
        @"230600" : @"黑龙江 大庆",
        @"230700" : @"黑龙江 伊春",
        @"230800" : @"黑龙江 佳木斯",
        @"230900" : @"黑龙江 七台河",
        @"231000" : @"黑龙江 牡丹江",
        @"231100" : @"黑龙江 黑河",
        @"231200" : @"黑龙江 绥化",
        @"232700" : @"黑龙江 大兴安岭",
        // 江苏省
        @"320000" : @"江苏",
        @"320100" : @"江苏 南京",
        @"320200" : @"江苏 无锡",
        @"320300" : @"江苏 徐州",
        @"320400" : @"江苏 常州",
        @"320500" : @"江苏 苏州",
        @"320600" : @"江苏 南通",
        @"320700" : @"江苏 连云港",
        @"320800" : @"江苏 淮安",
        @"320900" : @"江苏 盐城",
        @"321000" : @"江苏 扬州",
        @"321100" : @"江苏 镇江",
        @"321200" : @"江苏 泰州",
        @"321300" : @"江苏 宿迁",
        // 浙江省
        @"330000" : @"浙江",
        @"330100" : @"浙江 杭州",
        @"330200" : @"浙江 宁波",
        @"330300" : @"浙江 温州",
        @"330400" : @"浙江 嘉兴",
        @"330500" : @"浙江 湖州",
        @"330600" : @"浙江 绍兴",
        @"330700" : @"浙江 金华",
        @"330800" : @"浙江 衢州",
        @"330900" : @"浙江 舟山",
        @"331000" : @"浙江 台州",
        @"331100" : @"浙江 丽水",
        // 安徽省
        @"340000" : @"安徽",
        @"340100" : @"安徽 合肥",
        @"340200" : @"安徽 芜湖",
        @"340300" : @"安徽 蚌埠",
        @"340400" : @"安徽 淮南",
        @"340500" : @"安徽 马鞍山",
        @"340600" : @"安徽 淮北",
        @"340700" : @"安徽 铜陵",
        @"340800" : @"安徽 安庆",
        @"341000" : @"安徽 黄山",
        @"341100" : @"安徽 滁州",
        @"341200" : @"安徽 阜阳",
        @"341300" : @"安徽 宿州",
        @"341500" : @"安徽 六安",
        @"341600" : @"安徽 亳州",
        @"341700" : @"安徽 池州",
        @"341800" : @"安徽 宣城",
        // 福建省
        @"350000" : @"福建",
        @"350100" : @"福建 福州",
        @"350200" : @"福建 厦门",
        @"350300" : @"福建 莆田",
        @"350400" : @"福建 三明",
        @"350500" : @"福建 泉州",
        @"350600" : @"福建 漳州",
        @"350700" : @"福建 南平",
        @"350800" : @"福建 龙岩",
        @"350900" : @"福建 宁德",
        // 江西省
        @"360000" : @"江西",
        @"360100" : @"江西 南昌",
        @"360200" : @"江西 景德镇",
        @"360300" : @"江西 萍乡",
        @"360400" : @"江西 九江",
        @"360500" : @"江西 新余",
        @"360600" : @"江西 鹰潭",
        @"360700" : @"江西 赣州",
        @"360800" : @"江西 吉安",
        @"360900" : @"江西 宜春",
        @"361000" : @"江西 抚州",
        @"361100" : @"江西 上饶",
        // 山东省
        @"370000" : @"山东",
        @"370100" : @"山东 济南",
        @"370200" : @"山东 青岛",
        @"370300" : @"山东 淄博",
        @"370400" : @"山东 枣庄",
        @"370500" : @"山东 东营",
        @"370600" : @"山东 烟台",
        @"370700" : @"山东 潍坊",
        @"370800" : @"山东 济宁",
        @"370900" : @"山东 泰安",
        @"371000" : @"山东 威海",
        @"371100" : @"山东 日照",
        @"371200" : @"山东 莱芜",
        @"371300" : @"山东 临沂",
        @"371400" : @"山东 德州",
        @"371500" : @"山东 聊城",
        @"371600" : @"山东 滨州",
        @"371700" : @"山东 菏泽",
        // 河南省
        @"410000" : @"河南",
        @"410100" : @"河南 郑州",
        @"410200" : @"河南 开封",
        @"410300" : @"河南 洛阳",
        @"410400" : @"河南 平顶山",
        @"410500" : @"河南 安阳",
        @"410600" : @"河南 鹤壁",
        @"410700" : @"河南 新乡",
        @"410800" : @"河南 焦作",
        @"410900" : @"河南 濮阳",
        @"411000" : @"河南 许昌",
        @"411100" : @"河南 漯河",
        @"411200" : @"河南 三门峡",
        @"411300" : @"河南 南阳",
        @"411400" : @"河南 商丘",
        @"411500" : @"河南 信阳",
        @"411600" : @"河南 周口",
        @"411700" : @"河南 驻马店",
        @"419001" : @"河南 济源",
        // 湖北省
        @"420000" : @"湖北",
        @"420100" : @"湖北 武汉",
        @"420200" : @"湖北 黄石",
        @"420300" : @"湖北 十堰",
        @"420500" : @"湖北 宜昌",
        @"420600" : @"湖北 襄阳",
        @"420700" : @"湖北 鄂州",
        @"420800" : @"湖北 荆门",
        @"420900" : @"湖北 孝感",
        @"421000" : @"湖北 荆州",
        @"421100" : @"湖北 黄冈",
        @"421200" : @"湖北 咸宁",
        @"421300" : @"湖北 随州",
        @"422800" : @"湖北 恩施",
        @"429004" : @"湖北 仙桃",
        @"429005" : @"湖北 潜江",
        @"429006" : @"湖北 天门",
        @"429021" : @"湖北 神农架",
        // 湖南省
        @"430000" : @"湖南",
        @"430100" : @"湖南 长沙",
        @"430200" : @"湖南 株洲",
        @"430300" : @"湖南 湘潭",
        @"430400" : @"湖南 衡阳",
        @"430500" : @"湖南 邵阳",
        @"430600" : @"湖南 岳阳",
        @"430700" : @"湖南 常德",
        @"430800" : @"湖南 张家界",
        @"430900" : @"湖南 益阳",
        @"431000" : @"湖南 郴州",
        @"431100" : @"湖南 永州",
        @"431200" : @"湖南 怀化",
        @"431300" : @"湖南 娄底",
        @"433100" : @"湖南 湘西",
        // 广东省
        @"440000" : @"广东",
        @"440100" : @"广东 广州",
        @"440200" : @"广东 韶关",
        @"440300" : @"广东 深圳",
        @"440400" : @"广东 珠海",
        @"440500" : @"广东 汕头",
        @"440600" : @"广东 佛山",
        @"440700" : @"广东 江门",
        @"440800" : @"广东 湛江",
        @"440900" : @"广东 茂名",
        @"441200" : @"广东 肇庆",
        @"441300" : @"广东 惠州",
        @"441400" : @"广东 梅州",
        @"441500" : @"广东 汕尾",
        @"441600" : @"广东 河源",
        @"441700" : @"广东 阳江",
        @"441800" : @"广东 清远",
        @"441900" : @"广东 东莞",
        @"442000" : @"广东 中山",
        @"445100" : @"广东 潮州",
        @"445200" : @"广东 揭阳",
        @"445300" : @"广东 云浮",
        // 广西壮族自治区
        @"450000" : @"广西",
        @"450100" : @"广西 南宁",
        @"450200" : @"广西 柳州",
        @"450300" : @"广西 桂林",
        @"450400" : @"广西 梧州",
        @"450500" : @"广西 北海",
        @"450600" : @"广西 防城港",
        @"450700" : @"广西 钦州",
        @"450800" : @"广西 贵港",
        @"450900" : @"广西 玉林",
        @"451000" : @"广西 百色",
        @"451100" : @"广西 贺州",
        @"451200" : @"广西 河池",
        @"451300" : @"广西 来宾",
        @"451400" : @"广西 崇左",
        // 海南省
        @"460000" : @"海南",
        @"460100" : @"海南 海口",
        @"460200" : @"海南 三亚",
        @"460300" : @"海南 三沙",
        @"460400" : @"海南 儋州",
        @"469001" : @"海南 五指山",
        @"469002" : @"海南 琼海",
        @"469005" : @"海南 文昌",
        @"469006" : @"海南 万宁",
        @"469007" : @"海南 东方",
        @"469021" : @"海南 定安",
        @"469022" : @"海南 屯昌",
        @"469023" : @"海南 澄迈",
        @"469024" : @"海南 临高",
        @"469025" : @"海南 白沙",
        @"469026" : @"海南 昌江",
        @"469027" : @"海南 乐东",
        @"469028" : @"海南 陵水",
        @"469029" : @"海南 保亭",
        @"469030" : @"海南 琼中",
        // 四川省
        @"510000" : @"四川",
        @"510100" : @"四川 成都",
        @"510300" : @"四川 自贡",
        @"510400" : @"四川 攀枝花",
        @"510500" : @"四川 泸州",
        @"510600" : @"四川 德阳",
        @"510700" : @"四川 绵阳",
        @"510800" : @"四川 广元",
        @"510900" : @"四川 遂宁",
        @"511000" : @"四川 内江",
        @"511100" : @"四川 乐山",
        @"511300" : @"四川 南充",
        @"511400" : @"四川 眉山",
        @"511500" : @"四川 宜宾",
        @"511600" : @"四川 广安",
        @"511700" : @"四川 达州",
        @"511800" : @"四川 雅安",
        @"511900" : @"四川 巴中",
        @"512000" : @"四川 资阳",
        @"513200" : @"四川 阿坝",
        @"513300" : @"四川 甘孜",
        @"513400" : @"四川 凉山",
        // 贵州省
        @"520000" : @"贵州",
        @"520100" : @"贵州 贵阳",
        @"520200" : @"贵州 六盘水",
        @"520300" : @"贵州 遵义",
        @"520400" : @"贵州 安顺",
        @"520500" : @"贵州 毕节",
        @"520600" : @"贵州 铜仁",
        @"522300" : @"贵州 黔西南",
        @"522600" : @"贵州 黔东南",
        @"522700" : @"贵州 黔南",
        // 云南省
        @"530000" : @"云南",
        @"530100" : @"云南 昆明",
        @"530300" : @"云南 曲靖",
        @"530400" : @"云南 玉溪",
        @"530500" : @"云南 保山",
        @"530600" : @"云南 昭通",
        @"530700" : @"云南 丽江",
        @"530800" : @"云南 普洱",
        @"530900" : @"云南 临沧",
        @"532300" : @"云南 楚雄",
        @"532500" : @"云南 红河",
        @"532600" : @"云南 文山",
        @"532800" : @"云南 西双版纳",
        @"532900" : @"云南 大理",
        @"533100" : @"云南 德宏",
        @"533300" : @"云南 怒江",
        @"533400" : @"云南 迪庆",
        // 西藏自治区
        @"540000" : @"西藏",
        @"540100" : @"西藏 拉萨",
        @"540200" : @"西藏 日喀则",
        @"540300" : @"西藏 昌都",
        @"540400" : @"西藏 林芝",
        @"540500" : @"西藏 山南",
        @"542400" : @"西藏 那曲",
        @"542500" : @"西藏 阿里",
        // 陕西省
        @"610000" : @"陕西",
        @"610100" : @"陕西 西安",
        @"610200" : @"陕西 铜川",
        @"610300" : @"陕西 宝鸡",
        @"610400" : @"陕西 咸阳",
        @"610500" : @"陕西 渭南",
        @"610600" : @"陕西 延安",
        @"610700" : @"陕西 汉中",
        @"610800" : @"陕西 榆林",
        @"610900" : @"陕西 安康",
        @"611000" : @"陕西 商洛",
        // 甘肃省
        @"620000" : @"甘肃",
        @"620100" : @"甘肃 兰州",
        @"620200" : @"甘肃 嘉峪关",
        @"620300" : @"甘肃 金昌",
        @"620400" : @"甘肃 白银",
        @"620500" : @"甘肃 天水",
        @"620600" : @"甘肃 武威",
        @"620700" : @"甘肃 张掖",
        @"620800" : @"甘肃 平凉",
        @"620900" : @"甘肃 酒泉",
        @"621000" : @"甘肃 庆阳",
        @"621100" : @"甘肃 定西",
        @"621200" : @"甘肃 陇南",
        @"622900" : @"甘肃 临夏",
        @"623000" : @"甘肃 甘南",
        // 青海省
        @"630000" : @"青海",
        @"630100" : @"青海 西宁",
        @"630200" : @"青海 海东",
        @"632200" : @"青海 海北",
        @"632300" : @"青海 黄南",
        @"632500" : @"青海 海南",
        @"632600" : @"青海 果洛",
        @"632700" : @"青海 玉树",
        @"632800" : @"青海 海西",
        // 宁夏回族自治区
        @"640000" : @"宁夏",
        @"640100" : @"宁夏 银川",
        @"640200" : @"宁夏 石嘴山",
        @"640300" : @"宁夏 吴忠",
        @"640400" : @"宁夏 固原",
        @"640500" : @"宁夏 中卫",
        // 新疆维吾尔自治区
        @"650000" : @"新疆",
        @"650100" : @"新疆 乌鲁木齐",
        @"650200" : @"新疆 克拉玛依",
        @"650400" : @"新疆 吐鲁番",
        @"650500" : @"新疆 哈密",
        @"652300" : @"新疆 昌吉",
        @"652700" : @"新疆 博尔塔拉",
        @"652800" : @"新疆 巴音郭楞",
        @"652900" : @"新疆 阿克苏",
        @"653000" : @"新疆 克孜勒苏",
        @"653100" : @"新疆 喀什",
        @"653200" : @"新疆 和田",
        @"654000" : @"新疆 伊犁",
        @"654200" : @"新疆 塔城",
        @"654300" : @"新疆 阿勒泰",
        @"659001" : @"新疆 石河子",
        @"659002" : @"新疆 阿拉尔",
        @"659003" : @"新疆 图木舒克",
        @"659004" : @"新疆 五家渠",
        @"659005" : @"新疆 北屯",
        @"659006" : @"新疆 铁门关",
        @"659007" : @"新疆 双河",
        @"659008" : @"新疆 可克达拉",
        // 台湾省
        @"710000" : @"中国台湾",
        @"710100" : @"中国台湾 台北",
        @"710200" : @"中国台湾 高雄",
        @"710300" : @"中国台湾 台中",
        @"710400" : @"中国台湾 台北",
        @"710500" : @"中国台湾 桃园",
        @"710600" : @"中国台湾 台南",
        @"710700" : @"中国台湾 彰化",
        @"710800" : @"中国台湾 屏东",
        @"710900" : @"中国台湾 云林",
        @"711000" : @"中国台湾 苗栗",
        @"711100" : @"中国台湾",
        @"711200" : @"中国台湾 嘉义县",
        @"711300" : @"中国台湾 南投",
        @"711400" : @"中国台湾 宜兰",
        @"711500" : @"中国台湾",
        @"711600" : @"中国台湾",
        @"711700" : @"中国台湾 花莲",
        @"711800" : @"中国台湾 嘉义市",
        @"711900" : @"中国台湾 台东",
        @"712100" : @"中国台湾 澎湖",
        // 香港特别行政区
        @"810000" : @"中国香港",
        @"810100" : @"中国香港 香港岛",
        @"810200" : @"中国香港 九龙",
        @"810300" : @"中国香港 新界",
        // 澳门特别行政区
        @"820000" : @"中国澳门",
        @"820100" : @"中国澳门 澳门半岛",
        @"820200" : @"中国澳门 氹仔",
        @"820300" : @"中国澳门 路环",
        @"820400" : @"中国澳门 无堂",
        @"820500" : @"中国澳门",
        @"820600" : @"中国澳门",
        @"820700" : @"中国澳门",
    }; });
    return m;
}
static NSString *DHCityNameForCode(id code) {
    NSString *c = [code isKindOfClass:[NSString class]] ? code : ([code respondsToSelector:@selector(stringValue)] ? [code stringValue] : nil);
    if (c.length < 6 || [c integerValue] == 0) return nil;
    NSString *name = DHCityCodeMap()[c];
    if (!name.length) {
        // unknown county-level code: fall back to its city, then province
        name = DHCityCodeMap()[[[c substringToIndex:4] stringByAppendingString:@"00"]];
        if (!name.length) name = DHCityCodeMap()[[[c substringToIndex:2] stringByAppendingString:@"0000"]];
    }
    return name.length ? name : nil;
}

static NSString *DHPublishLineForModel(id model) {
    NSMutableArray *parts = [NSMutableArray array];
    if (DHShowPublishTimeEnabled()) {
        long long ct = [DHValueForKeySafe(model, @"createTime") longLongValue];
        if (ct > 0) {
            if (ct > 100000000000LL) ct /= 1000;
            NSDate *d = [NSDate dateWithTimeIntervalSince1970:ct];
            static NSDateFormatter *fmt = nil;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                fmt = [[NSDateFormatter alloc] init];
                fmt.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
            });
            NSString *pf = DHPublishFormat();
            if ([pf isEqualToString:@"relative"]) {
                NSTimeInterval delta = [[NSDate date] timeIntervalSinceDate:d];
                if (delta < 60) [parts addObject:@"刚刚"];
                else if (delta < 3600) [parts addObject:[NSString stringWithFormat:@"%ld分钟前", (long)(delta / 60)]];
                else if (delta < 86400) [parts addObject:[NSString stringWithFormat:@"%ld小时前", (long)(delta / 3600)]];
                else if (delta < 7 * 86400) [parts addObject:[NSString stringWithFormat:@"%ld天前", (long)(delta / 86400)]];
                else { fmt.dateFormat = @"MM-dd HH:mm"; [parts addObject:[fmt stringFromDate:d]]; }
            } else {
                fmt.dateFormat = [pf isEqualToString:@"short"] ? @"MM-dd HH:mm" : @"yyyy-MM-dd HH:mm";
                [parts addObject:[fmt stringFromDate:d]];
            }
        }
    }
    if (DHShowPublishRegionEnabled()) {
        NSString *region = nil;
        id ip = DHValueForKeySafe(model, @"ipAttribution");
        if ([ip isKindOfClass:[NSString class]] && [(NSString *)ip length]) {
            region = [(NSString *)ip stringByReplacingOccurrencesOfString:@"IP属地：" withString:@""];
        }
        // v1.67: add the prefecture city ("江西 赣州"). cityCode is the
        // publish city's admin code; only use it when it agrees with
        // the IP province (or there is no IP text), so a stale code
        // never shows a different province.
        NSString *city = DHCityNameForCode(DHValueForKeySafe(model, @"cityCode"));
        if (city.length) {
            NSString *prov = [[city componentsSeparatedByString:@" "] firstObject];
            if (!region.length || [region hasPrefix:prov] || [prov hasPrefix:region]) region = city;
        }
        if (!region.length) {
            id r = DHValueForKeySafe(model, @"region");
            if ([r isKindOfClass:[NSString class]]) region = r;
        }
        if (region.length) [parts addObject:region];
    }
    if (!parts.count) return nil;
    return [parts componentsJoinedByString:@" · "];
}

// v1.28 (item 4): publish time/region font size (settings slider,
// 10–20pt, default = the native size). The native size is captured
// on first apply; the slider value is read live, so a change
// applies immediately without restarting Douyin.
static CGFloat dhPublishNativeFontSize = 0;
static CGFloat DHPublishFontSize(void) {
    id saved = DHPrefObject(@"DouyinHelperPublishTimeFontSize");
    if ([saved respondsToSelector:@selector(doubleValue)]) {
        CGFloat v = [saved doubleValue];
        if (v >= 10 && v <= 20) return v;
    }
    return dhPublishNativeFontSize > 0 ? dhPublishNativeFontSize : 12;
}

static const char kDHPublishSigKey = 0;
static void DHPublishInfoApplyToElement(id element) {
    if (!element) return;
    UILabel *label = DHValueForKeySafe(element, @"timestampLabel");
    if (![label isKindOfClass:[UILabel class]]) return;
    // v1.64: skip the whole pass when nothing changed since the last
    // apply (same video, same settings, our text still on the label).
    id sigModel = DHValueForKeySafe(element, @"model");
    NSString *sig = [NSString stringWithFormat:@"%p|%d%d|%@|%.0f", sigModel, DHShowPublishTimeEnabled(), DHShowPublishRegionEnabled(), DHPublishFormat(), DHPublishFontSize()];
    NSArray *last = objc_getAssociatedObject(element, &kDHPublishSigKey);
    if (last.count == 2 && [last[0] isEqualToString:sig] && [label.text isEqualToString:last[1]]) return;
    // v1.17 (item 1): register FIRST — the v1.16 probe read the set
    // count before adding, so it always reported "已登记元素=0".
    [DHPublishElements() addObject:element];
    // v1.17: the row must be visible even when Douyin would hide it.
    @try { [element setValue:@(YES) forKey:@"appear"]; } @catch (NSException *e) {}
    id model = DHValueForKeySafe(element, @"model");
    NSString *line = DHPublishLineForModel(model);
    if (line.length) {
        if (!objc_getAssociatedObject(element, &kDHPublishBaseTextKey)) {
            objc_setAssociatedObject(element, &kDHPublishBaseTextKey, label.text ?: @"", OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        // v1.28 (item 4): font size from the settings slider.
        // The base font is captured once; the width calc below reads
        // label.font, so it sees the new size.
        if (!objc_getAssociatedObject(element, &kDHPublishBaseFontKey)) {
            objc_setAssociatedObject(element, &kDHPublishBaseFontKey, label.font ?: [UIFont systemFontOfSize:12], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (dhPublishNativeFontSize <= 0 && label.font) dhPublishNativeFontSize = label.font.pointSize;
        UIFont *dhBaseFont = objc_getAssociatedObject(element, &kDHPublishBaseFontKey);
        CGFloat dhWantSize = DHPublishFontSize();
        if (dhBaseFont && fabs(label.font.pointSize - dhWantSize) > 0.01) {
            label.font = [dhBaseFont fontWithSize:dhWantSize];
        }
        // v1.29 (item 3): tighten the line height to the font.
        // v1.28 changed the font size but left the native row
        // height, so the timestamp row kept its original vertical
        // padding and the spacing looked too big. Height = the
        // font's line height, no extra whitespace: a label height
        // constraint is adjusted if one drives it; the row height
        // (constraint + frame) is shrunk when the label is the
        // row's only subview; the label frame height is always set.
        CGFloat dhTightH = ceil(label.font.lineHeight);
        UIView *dhRow = label.superview;
        for (NSLayoutConstraint *c in label.constraints) {
            if (c.firstItem == label && c.firstAttribute == NSLayoutAttributeHeight && c.relation == NSLayoutRelationEqual) {
                if (!objc_getAssociatedObject(element, &kDHPublishBaseLabelHeightKey)) {
                    objc_setAssociatedObject(element, &kDHPublishBaseLabelHeightKey, @(c.constant), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (fabs(c.constant - dhTightH) > 0.01) c.constant = dhTightH;
                break;
            }
        }
        BOOL dhRowShrunk = NO;
        if (dhRow) {
            BOOL dhRowOnlyLabel = YES;
            for (UIView *sv in dhRow.subviews) {
                if (sv != label && !sv.hidden && CGRectGetHeight(sv.frame) > 0.5) { dhRowOnlyLabel = NO; break; }
            }
            if (dhRowOnlyLabel) {
                for (NSLayoutConstraint *c in dhRow.constraints) {
                    if (c.firstItem == dhRow && c.firstAttribute == NSLayoutAttributeHeight && c.relation == NSLayoutRelationEqual) {
                        if (!objc_getAssociatedObject(element, &kDHPublishBaseRowHeightKey)) {
                            objc_setAssociatedObject(element, &kDHPublishBaseRowHeightKey, @(c.constant), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        }
                        if (fabs(c.constant - dhTightH) > 0.01) c.constant = dhTightH;
                        break;
                    }
                }
                CGRect dhRowFrame = dhRow.frame;
                if (CGRectGetHeight(dhRowFrame) > dhTightH + 0.01) {
                    dhRowFrame.size.height = dhTightH;
                    dhRow.frame = dhRowFrame;
                    dhRowShrunk = YES;
                }
            }
            dhPublishRowHeight = CGRectGetHeight(dhRow.frame);
        }
        CGRect dhLabelFrame = label.frame;
        if (fabs(CGRectGetHeight(dhLabelFrame) - dhTightH) > 0.01 || (dhRowShrunk && fabs(CGRectGetMinY(dhLabelFrame)) > 0.01)) {
            dhLabelFrame.size.height = dhTightH;
            if (dhRowShrunk) dhLabelFrame.origin.y = 0;
            label.frame = dhLabelFrame;
        }
        objc_setAssociatedObject(element, &kDHPublishSigKey, @[sig, line], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (![label.text isEqualToString:line]) {
            label.text = line;
            dhPublishInfoAppliedCount++;
            dhPublishInfoProbe = [NSString stringWithFormat:@"发布时间与地区 已登记元素=%lu 已应用=%ld 最近=%@",
                (unsigned long)[DHPublishElements() count], (long)dhPublishInfoAppliedCount, line];
        }
        // v1.17: widen the "label width == row width" constraint when
        // our line is longer (DYKiller 0.7.4 DKPublishFitWidth,
        // simplified) — otherwise "yyyy-MM-dd HH:mm · 广西" is
        // clipped to the native short-date width.
        UIView *row = label.superview;
        if (row) {
            CGFloat needed = ceil([line sizeWithAttributes:@{NSFontAttributeName: label.font ?: [UIFont systemFontOfSize:12]}].width);
            for (NSLayoutConstraint *c in row.constraints) {
                if (c.firstItem == label && c.firstAttribute == NSLayoutAttributeWidth &&
                    c.secondItem == row && c.secondAttribute == NSLayoutAttributeWidth &&
                    c.relation == NSLayoutRelationEqual && c.multiplier == 1) {
                    if (!objc_getAssociatedObject(element, &kDHPublishBaseWidthKey)) {
                        objc_setAssociatedObject(element, &kDHPublishBaseWidthKey, @(c.constant), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    CGFloat base = [objc_getAssociatedObject(element, &kDHPublishBaseWidthKey) doubleValue];
                    CGFloat nativeWidth = CGRectGetWidth(row.bounds) + base;
                    if (needed > nativeWidth && c.constant < base + (needed - nativeWidth)) {
                        c.constant = base + (needed - nativeWidth);
                    }
                    break;
                }
            }
        }
    } else {
        objc_setAssociatedObject(element, &kDHPublishSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSString *base = objc_getAssociatedObject(element, &kDHPublishBaseTextKey);
        if (base) {
            if (![label.text isEqualToString:base]) label.text = base;
            objc_setAssociatedObject(element, &kDHPublishBaseTextKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        UIFont *dhBaseFont = objc_getAssociatedObject(element, &kDHPublishBaseFontKey);
        if (dhBaseFont) label.font = dhBaseFont;
        objc_setAssociatedObject(element, &kDHPublishBaseFontKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSNumber *baseW = objc_getAssociatedObject(element, &kDHPublishBaseWidthKey);
        if (baseW) {
            UIView *row = label.superview;
            if (row) {
                for (NSLayoutConstraint *c in row.constraints) {
                    if (c.firstItem == label && c.firstAttribute == NSLayoutAttributeWidth) {
                        c.constant = [baseW doubleValue];
                        break;
                    }
                }
            }
            objc_setAssociatedObject(element, &kDHPublishBaseWidthKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // v1.29 (item 3): restore the native height constants.
        NSNumber *baseLH = objc_getAssociatedObject(element, &kDHPublishBaseLabelHeightKey);
        if (baseLH) {
            for (NSLayoutConstraint *c in label.constraints) {
                if (c.firstItem == label && c.firstAttribute == NSLayoutAttributeHeight) { c.constant = [baseLH doubleValue]; break; }
            }
            objc_setAssociatedObject(element, &kDHPublishBaseLabelHeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSNumber *baseRH = objc_getAssociatedObject(element, &kDHPublishBaseRowHeightKey);
        if (baseRH) {
            UIView *row = label.superview;
            if (row) {
                for (NSLayoutConstraint *c in row.constraints) {
                    if (c.firstItem == row && c.firstAttribute == NSLayoutAttributeHeight) { c.constant = [baseRH doubleValue]; break; }
                }
            }
            objc_setAssociatedObject(element, &kDHPublishBaseRowHeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        dhPublishRowHeight = 0;
    }
}

static void DHRefreshPublishInfo(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHRefreshPublishInfo(); }); return; }
    DHNoteRefreshRun(@"发布时间刷新");
    for (id element in [DHPublishElements() allObjects]) {
        if ([element respondsToSelector:@selector(layoutElementView)]) {
            @try { [element layoutElementView]; } @catch (NSException *e) {}
        }
    }
}

// ---------- v1.18 (item 4): video duration (DYKiller DKProgressTime port) ----------
// v1.16/v1.17 mounted a single label on the CoreContainer itself,
// but AWEDProgressCoreContainer is not a UIView, so the label never
// mounted (diagnosis: hook calls 219, applied 0). DYKiller mounts a
// two-label view on the progress container (the slider's superview,
// AWEDPlayerProgressContainerView) and drives it from
// updateProgressSliderWithTime:totalDuration: + setProgressState:.
// The AWEDProgressLayoutFeedStrategy margin hook is deliberately NOT
// ported (unverified edc chain): when the bar has no room for inline
// text the labels fall back below the bar and the fallback is counted.
// Styles (DYKiller DKProgressTimeStyle): 0 off, 1 inline (both ends),
// 2 trailing-above, 3 trailing-below, 4 split-above, 5 split-below.
// While dragging, Douyin's large readout takes over: our view follows
// the slider's alpha/hidden and the wakeup state (setProgressState: 2).
static const char kDHDurationViewKey = 0;
static const char kDHDurationLiftKey = 0;
static const CGFloat kDHDurationLiftHeight = 12;
static const CGFloat kDHDurationAboveGap = 7;
static const CGFloat kDHDurationBelowGap = 4;
static const CGFloat kDHDurationInlineGap = 8;
static const CGFloat kDHDurationInlineCenter = 1;
static const long long kDHDurationWakeupState = 2;

static NSString *DHDurationText(NSInteger seconds) {
    NSInteger h = seconds / 3600, m = seconds % 3600 / 60, s = seconds % 60;
    return h > 0 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s]
                 : [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
}
static NSString *DHDurationTextMatching(NSInteger seconds, NSInteger total) {
    NSInteger h = seconds / 3600, m = seconds % 3600 / 60, s = seconds % 60;
    NSInteger totalHours = total / 3600, totalMinutes = total % 3600 / 60;
    if (totalHours > 0) {
        int digits = (int)[NSString stringWithFormat:@"%ld", (long)totalHours].length;
        return [NSString stringWithFormat:@"%0*ld:%02ld:%02ld", digits, (long)h, (long)m, (long)s];
    }
    return [NSString stringWithFormat:@"%0*ld:%02ld", totalMinutes >= 10 ? 2 : 1, (long)m, (long)s];
}
static UIFont *DHDurationFont(void) {
    static UIFont *font;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    });
    return font;
}
static NSAttributedString *DHDurationRun(NSString *text, CGFloat white) {
    static NSShadow *shadow;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shadow = [NSShadow new];
        shadow.shadowColor = [UIColor colorWithWhite:0 alpha:0.4];
        shadow.shadowOffset = CGSizeMake(0, 0.5);
        shadow.shadowBlurRadius = 2;
    });
    return [[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: DHDurationFont(),
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:white],
        NSShadowAttributeName: shadow,
    }];
}
static UIView *DHDurationSliderIn(UIView *container) {
    Class sliderCls = NSClassFromString(@"AWEFeedProgressSlider");
    if (!sliderCls) return nil;
    for (UIView *sub in container.subviews) {
        if ([sub isKindOfClass:sliderCls]) return sub;
    }
    return nil;
}
static id DHDurationCore(UIView *slider) {
    id delegate = DHValueForKeySafe(slider, @"progressSliderDelegate");
    Class coreCls = NSClassFromString(@"AWEDProgressCoreContainer");
    return (coreCls && [delegate isKindOfClass:coreCls]) ? delegate : nil;
}
static NSInteger DHDurationTotal(id core, double playerDuration) {
    double ms = 0;
    if ([core respondsToSelector:@selector(videoDuration)]) ms = ((double (*)(id, SEL))objc_msgSend)(core, @selector(videoDuration));
    return (NSInteger)floor(ms > 0 ? ms / 1000.0 : playerDuration);
}
static BOOL DHDurationStyleAbove(NSInteger style) {
    return style == 2 || style == 4;
}
static BOOL DHDurationStyleSplit(NSInteger style) {
    return style == 1 || style == 4 || style == 5;
}

@interface DHDurationTimeView : UIView
@property (nonatomic, weak) UIView *slider;
@property (nonatomic, readonly) NSInteger elapsed;
@property (nonatomic, readonly) NSInteger total;
@property (nonatomic) BOOL wakeup;
@property (nonatomic, readonly) BOOL inlineFits;
@property (nonatomic, readonly) UILabel *leadingLabel;
@property (nonatomic, readonly) UILabel *trailingLabel;
- (void)setElapsed:(NSInteger)elapsed total:(NSInteger)total;
- (void)syncVisibility;
- (void)refresh;
- (void)layoutLabels;
@end
@implementation DHDurationTimeView {
    BOOL _inlineFallbackReported;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        _leadingLabel = [UILabel new];
        _trailingLabel = [UILabel new];
        [self addSubview:_leadingLabel];
        [self addSubview:_trailingLabel];
    }
    return self;
}
- (void)setElapsed:(NSInteger)elapsed total:(NSInteger)total {
    if (elapsed == _elapsed && total == _total) return;
    _elapsed = elapsed;
    _total = total;
    [self refresh];
}
- (void)setWakeup:(BOOL)wakeup {
    if (wakeup == _wakeup) return;
    _wakeup = wakeup;
    [self syncVisibility];
    [UIView transitionWithView:self duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ [self refresh]; } completion:nil];
}
- (void)syncVisibility {
    UIView *slider = self.slider;
    if (!slider) return;
    id core = DHDurationCore(slider);
    BOOL stableTransparent = NO;
    if (!_wakeup && [core respondsToSelector:@selector(shouldTransparentProgressSliderOnStableState)]) {
        stableTransparent = ((BOOL (*)(id, SEL))objc_msgSend)(core, @selector(shouldTransparentProgressSliderOnStableState));
    }
    self.alpha = stableTransparent ? 1 : slider.alpha;
    self.hidden = slider.hidden;
}
- (CGFloat)pixelAligned:(CGFloat)value {
    CGFloat scale = MAX(self.traitCollection.displayScale, 1);
    return round(value * scale) / scale;
}
- (void)refresh {
    UIView *slider = self.slider;
    NSInteger style = DHDurationStyle();
    if (!slider || style == 0) return;
    NSInteger shownElapsed = _total > 0 ? MIN(_elapsed, _total) : _elapsed;
    NSString *elapsed = style == 1 ? DHDurationTextMatching(shownElapsed, _total) : DHDurationText(shownElapsed);
    NSString *total = DHDurationText(_total);
    CGFloat elapsedWhite = _wakeup ? 1.0 : 0.92;
    CGFloat totalWhite = _wakeup ? 0.72 : 0.55;
    BOOL split = DHDurationStyleSplit(style);
    NSAttributedString *leadingText = nil;
    NSAttributedString *trailingText = nil;
    if (split) {
        leadingText = DHDurationRun(elapsed, elapsedWhite);
        trailingText = DHDurationRun(total, totalWhite);
    } else {
        NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
        [text appendAttributedString:DHDurationRun(elapsed, elapsedWhite)];
        [text appendAttributedString:DHDurationRun(@" / ", 0.35)];
        [text appendAttributedString:DHDurationRun(total, totalWhite)];
        trailingText = text;
    }
    NSAttributedString *empty = [[NSAttributedString alloc] initWithString:@""];
    NSAttributedString *oldLeading = _leadingLabel.attributedText ?: empty;
    NSAttributedString *newLeading = leadingText ?: empty;
    if (![oldLeading isEqualToAttributedString:newLeading] ||
        ![_trailingLabel.attributedText isEqualToAttributedString:trailingText]) {
        _leadingLabel.attributedText = leadingText;
        _trailingLabel.attributedText = trailingText;
        dhDurationAppliedCount++;
    }
    _leadingLabel.hidden = !split;
    [self layoutLabels];
}
- (void)layoutLabels {
    UIView *slider = self.slider;
    NSInteger style = DHDurationStyle();
    if (!slider || style == 0) return;
    UIFont *font = DHDurationFont();
    CGRect bar = [self convertRect:slider.bounds fromView:slider];
    BOOL split = DHDurationStyleSplit(style);
    CGFloat trailingWidth = ceil([_trailingLabel sizeThatFits:CGSizeZero].width);
    CGFloat leadingWidth = split ? ceil([_leadingLabel sizeThatFits:CGSizeZero].width) : 0;
    _inlineFits = style == 1
        && CGRectGetMinX(bar) - kDHDurationInlineGap - leadingWidth >= -0.5
        && CGRectGetMaxX(bar) + kDHDurationInlineGap + trailingWidth <= CGRectGetWidth(self.bounds) + 0.5;
    if (style == 1 && !_inlineFits && !_inlineFallbackReported) {
        _inlineFallbackReported = YES;
        dhDurationInlineFallbackCount++;
    } else if (_inlineFits) {
        _inlineFallbackReported = NO;
    }
    CGFloat baseline;
    if (_inlineFits) {
        baseline = CGRectGetMaxY(bar) - kDHDurationInlineCenter + font.capHeight / 2;
    } else if (DHDurationStyleAbove(style)) {
        baseline = CGRectGetMaxY(bar) - kDHDurationAboveGap;
    } else {
        baseline = CGRectGetMaxY(bar) + kDHDurationBelowGap + font.capHeight;
    }
    CGFloat top = [self pixelAligned:baseline - font.ascender];
    CGFloat height = ceil(font.lineHeight);
    CGFloat trailingX = _inlineFits ? CGRectGetMaxX(bar) + kDHDurationInlineGap : CGRectGetMaxX(bar) - trailingWidth;
    _trailingLabel.frame = CGRectMake([self pixelAligned:trailingX], top, trailingWidth, height);
    if (split) {
        CGFloat leadingX = _inlineFits ? CGRectGetMinX(bar) - kDHDurationInlineGap - leadingWidth : CGRectGetMinX(bar);
        _leadingLabel.frame = CGRectMake([self pixelAligned:leadingX], top, leadingWidth, height);
    }
}
@end

static DHDurationTimeView *DHDurationViewOf(UIView *container) {
    return container ? objc_getAssociatedObject(container, &kDHDurationViewKey) : nil;
}
static void DHDurationSync(UIView *container) {
    DHDurationTimeView *view = DHDurationViewOf(container);
    UIView *slider = DHDurationStyle() != 0 ? DHDurationSliderIn(container) : nil;
    if (!slider) {
        if (!view) return;
        [view removeFromSuperview];
        objc_setAssociatedObject(container, &kDHDurationViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!view) {
        view = [[DHDurationTimeView alloc] initWithFrame:container.bounds];
        objc_setAssociatedObject(container, &kDHDurationViewKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [container addSubview:view];
        view.slider = slider;
        id core = DHDurationCore(slider);
        double last = 0;
        if ([core respondsToSelector:@selector(lastProgressDuration)]) last = ((double (*)(id, SEL))objc_msgSend)(core, @selector(lastProgressDuration));
        [view setElapsed:(NSInteger)floor(last) total:DHDurationTotal(core, 0)];
    }
    view.slider = slider;
    view.frame = container.bounds;
    [view syncVisibility];
    [view refresh];
}
static void DHDurationLayoutContainer(UIView *container) {
    if (!dhDurationContainers) dhDurationContainers = [NSHashTable weakObjectsHashTable];
    [dhDurationContainers addObject:container];
    DHDurationSync(container);
}
static void DHDurationRefreshAll(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHDurationRefreshAll(); }); return; }
    DHNoteRefreshRun(@"视频时长刷新");
    if (!dhDurationContainers) return;
    for (UIView *container in [dhDurationContainers allObjects]) DHDurationSync(container);
}
static void DHUpdateDurationLabel(id container, double time, double duration) {
    UIView *slider = nil;
    if ([container respondsToSelector:@selector(progressSlider)]) {
        id s = ((id (*)(id, SEL))objc_msgSend)(container, @selector(progressSlider));
        if ([s isKindOfClass:[UIView class]]) slider = s;
    }
    UIView *superview = slider.superview;
    if (!superview && [container isKindOfClass:[UIView class]]) superview = (UIView *)container;
    if (!superview) return;
    DHDurationSync(superview);
    DHDurationTimeView *view = DHDurationViewOf(superview);
    if (view) [view setElapsed:(NSInteger)floor(time) total:DHDurationTotal(DHDurationCore(slider), duration)];
}
// Above styles lift the nickname/description + right-rail stacks at
// least 12pt (DYKiller DKProgressTimeLift). The lift is composed with
// the global-scale transform in DHGlobalScaleApplyStack (item 13),
// never applied as a second transform on its own.
static CGFloat DHDurationLiftForStack(UIView *stack) {
    if (!DHDurationStyleAbove(DHDurationStyle())) return 0;
    if (!dhDurationContainers) return 0;
    for (UIView *container in [dhDurationContainers allObjects]) {
        if (!container.window) continue;
        if (DHDurationSliderIn(container)) return kDHDurationLiftHeight;
    }
    return 0;
}
static void DHDurationLiftNoteApplied(UIView *stack, CGFloat lift) {
    NSNumber *prev = objc_getAssociatedObject(stack, &kDHDurationLiftKey);
    if (lift > 0 && (!prev || prev.doubleValue != lift)) {
        dhDurationLiftCount++;
        objc_setAssociatedObject(stack, &kDHDurationLiftKey, @(lift), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (lift <= 0 && prev) {
        objc_setAssociatedObject(stack, &kDHDurationLiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// ---------- v1.16 (item 6): gesture actions for the new features ----------
// Each toggle flips its switch, refreshes anything that reads the
// switch live, and toasts the result.
static BOOL DHToggleDuration(void) {
    NSInteger style = DHDurationStyle();
    NSInteger next = (style == 0) ? 1 : 0;
    [DHDefaults() setInteger:next forKey:@"DouyinHelperShowVideoDurationStyle"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
    DHProgressRefreshAll();
    DHDurationRefreshAll();
    DHShowToast(next == 0 ? @"视频时长已关闭" : [NSString stringWithFormat:@"视频时长：%@", DHDurationStyleName(next)]);
    return YES;
}
static BOOL DHTogglePublishInfo(void) {
    BOOL on = !(DHShowPublishTimeEnabled() || DHShowPublishRegionEnabled());
    [DHDefaults() setBool:on forKey:@"DouyinHelperShowPublishTime"];
    [DHDefaults() setBool:on forKey:@"DouyinHelperShowPublishRegion"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
    DHRefreshPublishInfo();
    DHShowToast(on ? @"发布时间与地区已开启" : @"发布时间与地区已关闭");
    return YES;
}
static BOOL DHToggleSort(void) {
    BOOL on = !DHCommentSortEnabled();
    [DHDefaults() setBool:on forKey:@"DouyinHelperCommentSortEnabled"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
    if (on) DHApplyCurrentSort();
    DHShowToast(on ? @"评论排序已开启" : @"评论排序已关闭");
    return YES;
}
static BOOL DHToggleExpand(void) {
    BOOL on = !DHCommentExpandEnabled();
    [DHDefaults() setBool:on forKey:@"DouyinHelperCommentExpandEnabled"];
    [DHDefaults() synchronize]; DHPrefCacheReset();
    if (on) DHApplyCurrentSort();
    DHShowToast(on ? @"正文展开已开启" : @"正文展开已关闭");
    return YES;
}
static BOOL DHToggleTopChannels(void) {
    BOOL anyHidden = DHChannelHiddenCount() > 0;
    DHSetAllTopChannelsHidden(!anyHidden);
    DHShowToast(!anyHidden ? @"顶部频道已全部隐藏（切换页面后生效）" : @"顶部频道已全部恢复（切换页面后生效）");
    return YES;
}
static BOOL DHToggleBottomBar(void) {
    NSArray *ids = @[@"homepage_familiar", @"homepage_mall", @"homepage_notification", @"homepage_profile", @"homepage_publish"];
    BOOL anyHidden = NO;
    for (NSString *tid in ids) if (DHBottomBarHidden(tid)) { anyHidden = YES; break; }
    for (NSString *tid in ids) {
        [DHDefaults() setBool:!anyHidden forKey:[@"DouyinHelperHideBottomBar." stringByAppendingString:tid]];
    }
    [DHDefaults() synchronize]; DHPrefCacheReset();
    DHTabBarRemovalRefresh();
    DHShowToast(!anyHidden ? @"底栏项目已全部隐藏" : @"底栏项目已全部恢复");
    return YES;
}
static BOOL DHCycleSortMode(void) {
    NSArray *modes = DHAllSortModes();
    NSString *cur = DHSortMode();
    NSUInteger idx = [modes indexOfObject:cur];
    NSString *next = modes[(idx == NSNotFound || idx + 1 >= modes.count) ? 0 : idx + 1];
    if (!DHCommentSortEnabled()) {
        [DHDefaults() setBool:YES forKey:@"DouyinHelperCommentSortEnabled"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
    }
    DHSetSortMode(next);
    DHApplyCurrentSort();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHApplyCurrentSort();
    });
    DHShowToast([NSString stringWithFormat:@"评论排序：%@", DHSortModeDisplayName(next)]);
    return YES;
}

// v1.16 (DY778 正文显示): a manual 收起 (setExpanded:NO on a model
// we expanded) is remembered for this panel session so the next
// apply does not re-expand it.
static void DHCommentModelDidSetExpanded(id model, BOOL expanded) {
    if (expanded || dhSettingExpandFromPlugin) return;
    NSString *cid = DHCommentIDString(model);
    if (!cid.length) return;
    if ([dhExpandedCommentIDs containsObject:cid]) {
        [dhExpandedCommentIDs removeObject:cid];
        if (!dhManualCollapsedCommentIDs) dhManualCollapsedCommentIDs = [NSMutableSet set];
        [dhManualCollapsedCommentIDs addObject:cid];
    }
}

// ---------- v1.16 (item 5): DYKiller candidate selection (DKMediaSelect) ----------
// One pipeline: every save entry builds candidate dicts
// @{@"urls": [...], @"tag": @"..."} and the downloader tries each
// URL in order. Tags are the "地址来源字段" recorded in diagnosis.
static NSArray<NSString *> *DHSelectCleanURLs(NSArray *urls) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id value in urls) {
        if (![value isKindOfClass:[NSString class]]) continue;
        NSString *url = (NSString *)value;
        if (!url.length || [url containsString:@"watermark=1"] || [out containsObject:url]) continue;
        [out addObject:url];
    }
    return [out copy];
}

static BOOL DHImageURLUsable(NSString *url) {
    NSString *path = [[NSURL URLWithString:url].path ?: url lowercaseString];
    if ([path hasSuffix:@".image"]) return NO;
    return ![url containsString:@"dy-water"] && ![url containsString:@"-download-webp"];
}

static NSInteger DHImageURLRank(NSString *url) {
    NSString *ext = [NSURL URLWithString:url].path.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"jpeg"] || [ext isEqualToString:@"jpg"]) return 0;
    if ([ext isEqualToString:@"heic"] || [ext isEqualToString:@"heif"] || [ext isEqualToString:@"png"]) return 1;
    if ([ext isEqualToString:@"webp"]) return 2;
    return 3;
}

static NSArray<NSString *> *DHSortedImageURLs(NSArray *urls) {
    NSMutableArray<NSString *> *usable = [NSMutableArray array];
    for (NSString *url in DHSelectCleanURLs(urls)) if (DHImageURLUsable(url)) [usable addObject:url];
    NSMutableArray<NSString *> *sorted = [NSMutableArray array];
    for (NSInteger rank = 0; rank <= 3; rank++) {
        for (NSString *url in usable) if (DHImageURLRank(url) == rank) [sorted addObject:url];
    }
    return [sorted copy];
}

static NSArray<NSDictionary *> *DHSelectImageCandidates(NSArray *urls, NSArray *free) {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    NSArray<NSString *> *freeURLs = DHSortedImageURLs(free ?: @[]);
    if (freeURLs.count) [out addObject:@{@"urls": freeURLs, @"tag": @"watermark_free"}];
    NSArray<NSString *> *listURLs = DHSortedImageURLs(urls ?: @[]);
    if (listURLs.count) {
        NSString *tag = [NSString stringWithFormat:@"url_list.%@", [NSURL URLWithString:listURLs[0]].path.pathExtension ?: @"?"];
        [out addObject:@{@"urls": listURLs, @"tag": tag}];
    }
    return [out copy];
}

static NSString *DHCodecOfURLKey(NSString *key) {
    if (![key isKindOfClass:[NSString class]] || !key.length) return nil;
    for (NSString *codec in @[@"bytevc2", @"bytevc1", @"h264"]) {
        if ([key containsString:[NSString stringWithFormat:@"_%@_", codec]]) return codec;
    }
    return nil;
}

static NSArray<NSDictionary *> *DHSelectVideoCandidates(id video) {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    if (!video) return out;
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    void (^add)(NSDictionary *, NSString *) = ^(NSDictionary *addr, NSString *tag) {
        NSArray<NSString *> *urls = DHSelectCleanURLs(DHValueForKeySafe(addr, @"originURLList"));
        if (!urls.count || [seen containsObject:urls[0]]) return;
        [seen addObject:urls[0]];
        [out addObject:@{@"urls": urls, @"tag": tag}];
    };
    // bitrateModels gears: isH265 0 = H.264, 1 = bytevc1, 2 = bytevc2
    // (Photos cannot decode); sort by area then bitrate desc.
    NSArray *models = DHValueForKeySafe(video, @"bitrateModels");
    NSMutableArray *gears = [NSMutableArray array];
    if ([models isKindOfClass:[NSArray class]]) {
        for (id m in (NSArray *)models) {
            id addr = DHValueForKeySafe(m, @"playAddr");
            if (!addr) addr = DHValueForKeySafe(m, @"addr");
            if (!addr) continue;
            id codecVal = DHValueForKeySafe(m, @"isH265");
            if (!codecVal) codecVal = DHValueForKeySafe(m, @"codec");
            long long codec = [codecVal respondsToSelector:@selector(longLongValue)] ? [codecVal longLongValue] : 0;
            if (codec < 0 || codec > 1) continue;
            if ([DHCodecOfURLKey(DHValueForKeySafe(addr, @"URLKey")) isEqualToString:@"bytevc2"]) continue;
            long long w = [DHValueForKeySafe(addr, @"imageWidth") longLongValue];
            if (w == 0) w = [DHValueForKeySafe(addr, @"width") longLongValue];
            long long h = [DHValueForKeySafe(addr, @"imageHeight") longLongValue];
            if (h == 0) h = [DHValueForKeySafe(addr, @"height") longLongValue];
            long long br = [DHValueForKeySafe(m, @"bitrate") longLongValue];
            [gears addObject:@{@"addr": addr, @"codec": @(codec), @"area": @(w * h), @"bitrate": @(br), @"w": @(w), @"h": @(h), @"gear": DHValueForKeySafe(m, @"gearName") ?: @""}];
        }
    }
    [gears sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult r = [b[@"area"] compare:a[@"area"]];
        if (r != NSOrderedSame) return r;
        return [b[@"bitrate"] compare:a[@"bitrate"]];
    }];
    for (NSDictionary *gear in gears) {
        NSDictionary *addr = gear[@"addr"];
        NSString *tag = [NSString stringWithFormat:@"%@ %lldx%lld %@", [gear[@"codec"] longLongValue] == 1 ? @"bytevc1" : @"h264", [gear[@"w"] longLongValue], [gear[@"h"] longLongValue], gear[@"gear"]];
        add(addr, tag);
    }
    id h264 = DHValueForKeySafe(video, @"h264URL");
    if (h264) {
        add(h264, [NSString stringWithFormat:@"h264URL %lldx%lld", [DHValueForKeySafe(h264, @"imageWidth") longLongValue], [DHValueForKeySafe(h264, @"imageHeight") longLongValue]]);
    }
    id play = DHValueForKeySafe(video, @"playURL");
    if (play && ![DHCodecOfURLKey(DHValueForKeySafe(play, @"URLKey")) isEqualToString:@"bytevc2"]) {
        add(play, [NSString stringWithFormat:@"playURL %@ %lldx%lld", DHCodecOfURLKey(DHValueForKeySafe(play, @"URLKey")) ?: @"unknown", [DHValueForKeySafe(play, @"imageWidth") longLongValue], [DHValueForKeySafe(play, @"imageHeight") longLongValue]]);
    }
    return [out copy];
}

// DYKiller DKSelectAlbumEntry: clipType==4 -> video; clipVideo+images
// -> LivePhoto; else image. kind: @"video"/@"live"/@"image".
static NSDictionary *DHSelectAlbumEntry(id img) {
    if (!img) return nil;
    NSArray *freeList = DHValueForKeySafe(img, @"watermarkFreeUrlList");
    NSArray *urlList = DHValueForKeySafe(img, @"urlList");
    NSArray *images = DHSelectImageCandidates([urlList isKindOfClass:[NSArray class]] ? urlList : @[], [freeList isKindOfClass:[NSArray class]] ? freeList : @[]);
    // Extra fallbacks (DY778 key priority, v1.14): url_list / URLListArray /
    // downloadURLList, then single-URL keys.
    if (!images.count) {
        for (NSString *key in @[@"url_list", @"URLListArray", @"downloadURLList"]) {
            NSArray *alt = DHValueForKeySafe(img, key);
            if ([alt isKindOfClass:[NSArray class]] && [(NSArray *)alt count]) {
                images = DHSelectImageCandidates(alt, nil);
                if (images.count) break;
            }
        }
    }
    if (!images.count) {
        NSString *direct = DHURLStringFromURLValue(img);
        if (!direct.length) {
            for (NSString *key in @[@"downloadUrl", @"originUrl", @"mediumUrl", @"aiUrl"]) {
                direct = DHOriginURLString(DHValueForKeySafe(img, key));
                if (direct.length) break;
            }
        }
        if (direct.length) images = @[@{@"urls": @[direct], @"tag": @"direct"}];
    }
    id clip = DHValueForKeySafe(img, @"clipVideo");
    NSArray *clipVideo = clip ? DHSelectVideoCandidates(clip) : @[];
    if (clipVideo.count && [DHValueForKeySafe(img, @"type") integerValue] == 4) {
        return @{@"kind": @"video", @"videos": clipVideo, @"images": images};
    }
    if (clipVideo.count && images.count) {
        return @{@"kind": @"live", @"images": images, @"videos": clipVideo};
    }
    if (images.count) return @{@"kind": @"image", @"images": images, @"videos": @[]};
    if (clipVideo.count) return @{@"kind": @"video", @"videos": clipVideo, @"images": @[]};
    return nil;
}

static NSArray<NSString *> *DHAlbumImageCandidateURLs(id img) {
    NSDictionary *entry = DHSelectAlbumEntry(img);
    if (!entry) return @[];
    NSMutableArray *urls = [NSMutableArray array];
    for (NSDictionary *cand in (NSArray *)entry[@"images"]) [urls addObjectsFromArray:cand[@"urls"]];
    return [urls copy];
}

static NSArray<NSString *> *DHCommentImageCandidateURLs(id img) {
    if (!img) return @[];
    NSMutableArray *urls = [NSMutableArray array];
    // DYKiller resolver: originUrl first, then mediumUrl. AI images
    // try aiUrl first (existing behavior kept).
    if ([DHValueForKeySafe(img, @"isAICreateImage") boolValue]) {
        NSString *ai = DHOriginURLString(DHValueForKeySafe(img, @"aiUrl"));
        if (ai.length) [urls addObject:ai];
    }
    for (NSString *key in @[@"originUrl", @"mediumUrl", @"downloadUrl", @"aiUrl"]) {
        id model = DHValueForKeySafe(img, key);
        NSArray *list = DHValueForKeySafe(model, @"originURLList");
        if ([list isKindOfClass:[NSArray class]]) {
            for (NSString *u in DHSelectCleanURLs(list)) if (![urls containsObject:u]) [urls addObject:u];
        } else {
            NSString *u = DHURLStringFromURLValue(model);
            if (u.length && ![urls containsObject:u]) [urls addObject:u];
        }
    }
    return [urls copy];
}

// v1.37 (item ③): does this sticker model promise animation?
// Mirrors the animated half of DHCollectStickerURLs.
static BOOL DHStickerModelHasAnimatedURL(id model) {
    if (!model) return NO;
    for (NSString *key in @[@"animationURL", @"animateURL", @"animate_url"]) {
        id v = DHValueForKeySafe(model, key);
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) return YES;
    }
    for (NSString *key in @[@"giphyURL", @"animateURLModel"]) {
        NSArray *list = DHValueForKeySafe(DHValueForKeySafe(model, key), @"originURLList");
        if ([list isKindOfClass:[NSArray class]] && [(NSArray *)list count] > 0) return YES;
    }
    return NO;
}

static void DHCollectStickerURLs(id model, NSMutableArray *animated, NSMutableArray *still, NSHashTable *visited) {
    if (!model || [visited containsObject:model]) return;
    [visited addObject:model];
    for (NSString *key in @[@"animationURL", @"animateURL", @"animate_url"]) {
        id v = DHValueForKeySafe(model, key);
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] && ![animated containsObject:v]) [animated addObject:v];
    }
    for (NSString *key in @[@"giphyURL", @"animateURLModel"]) {
        NSArray *list = DHValueForKeySafe(DHValueForKeySafe(model, key), @"originURLList");
        if ([list isKindOfClass:[NSArray class]]) for (NSString *u in DHSelectCleanURLs(list)) if (![animated containsObject:u]) [animated addObject:u];
    }
    for (NSString *key in @[@"staticURL", @"static_url", @"displayIconURL"]) {
        id v = DHValueForKeySafe(model, key);
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] && ![still containsObject:v]) [still addObject:v];
    }
    for (NSString *key in @[@"staticURLModel", @"thumbnailURLModel"]) {
        NSArray *list = DHValueForKeySafe(DHValueForKeySafe(model, key), @"originURLList");
        if ([list isKindOfClass:[NSArray class]]) for (NSString *u in DHSelectCleanURLs(list)) if (![still containsObject:u]) [still addObject:u];
    }
    for (NSString *key in @[@"emoticonModel", @"giphyMessage"]) {
        DHCollectStickerURLs(DHValueForKeySafe(model, key), animated, still, visited);
    }
}

static NSArray<NSString *> *DHStickerCandidateURLs(id model) {
    NSMutableArray *animated = [NSMutableArray array], *still = [NSMutableArray array];
    NSHashTable *visited = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality];
    DHCollectStickerURLs(model, animated, still, visited);
    // v1.28 (item 6): animated addresses only when any exist
    // (DYKiller DKResolveStickerURLGroups: animated.count ?
    // animated : still). The old chain appended the still URLs
    // behind the animated ones, so a 1-frame animated decode
    // fell through to a static image and saved that instead of
    // reporting the animation as unrecoverable. When no animated
    // address exists at all, the still list is the whole chain
    // (a genuinely static sticker still saves).
    if (animated.count) {
        if (still.count) dhGIFStickerStaticDropped += still.count;
        return [animated copy];
    }
    return [still copy];
}

static void DHDownloadCandidatesToPhotosWithCompletion(NSArray<NSDictionary *> *candidates, BOOL isVideo, NSString *label, NSString *musicURL, void (^completion)(BOOL success, NSString *reason)) {
    if (!candidates.count) { DHShowToast(@"拿不到下载地址"); return; }
    NSMutableArray *urls = [NSMutableArray array];
    NSMutableArray *tags = [NSMutableArray array];
    for (NSDictionary *cand in candidates) {
        for (NSString *u in (NSArray *)cand[@"urls"]) { [urls addObject:u]; [tags addObject:cand[@"tag"] ?: @"?"]; }
    }
    if (!urls.count) { DHShowToast(@"拿不到下载地址"); return; }
    if (DHDedupCheckSaveKey([urls componentsJoinedByString:@"|"], label ?: (isVideo ? @"视频" : @"图片"))) return;
    NSString *shortLabel = label ?: (isVideo ? @"视频" : @"图片");
    DHDownloadBatch *batch = DHDownloadBatchCreate(shortLabel, 1);
    // v1.37 (item ③): the chain promised animation — the pipeline
    // must not store a 1-frame decode as a static image.
    for (NSDictionary *cand in candidates) { if ([cand[@"animated"] boolValue]) { batch.stickerAnimatedExpected = YES; break; } }
    batch.completion = completion;
    [DHDownloadHelperShared() dhEnqueueDownloadForBatch:batch urls:urls tags:tags isVideo:isVideo label:shortLabel tag:((NSDictionary *)candidates[0])[@"tag"] musicURL:musicURL];
}

static void DHDownloadCandidatesToPhotos(NSArray<NSDictionary *> *candidates, BOOL isVideo, NSString *label, NSString *musicURL) {
    DHDownloadCandidatesToPhotosWithCompletion(candidates, isVideo, label, musicURL, nil);
}

static void DHDownloadLivePhotoCandidates(NSArray<NSDictionary *> *imageCandidates, NSArray<NSDictionary *> *videoCandidates, NSString *label) {
    if (!imageCandidates.count || !videoCandidates.count) {
        dhLivePhotoProbe = [NSString stringWithFormat:@"实况 图片候选=%lu 视频候选=%lu 结果=地址缺失",
            (unsigned long)imageCandidates.count, (unsigned long)videoCandidates.count];
        DHShowToast(@"拿不到实况地址");
        return;
    }
    DHDownloadBatch *batch = DHDownloadBatchCreate(label ?: @"实况照片", 2);
    batch.isLivePhotoPair = YES;
    id helper = DHDownloadHelperShared();
    NSMutableArray *iUrls = [NSMutableArray array], *iTags = [NSMutableArray array];
    for (NSDictionary *cand in imageCandidates) for (NSString *u in (NSArray *)cand[@"urls"]) { [iUrls addObject:u]; [iTags addObject:cand[@"tag"] ?: @"?"]; }
    NSMutableArray *vUrls = [NSMutableArray array], *vTags = [NSMutableArray array];
    for (NSDictionary *cand in videoCandidates) for (NSString *u in (NSArray *)cand[@"urls"]) { [vUrls addObject:u]; [vTags addObject:cand[@"tag"] ?: @"?"]; }
    if (iUrls.count && vUrls.count && DHDedupCheckSaveKey([NSString stringWithFormat:@"%@|%@", iUrls[0], vUrls[0]], label ?: @"实况照片")) return;
    [helper dhEnqueueDownloadForBatch:batch urls:iUrls tags:iTags isVideo:NO label:@"实况图片" tag:((NSDictionary *)imageCandidates[0])[@"tag"] musicURL:nil];
    [helper dhEnqueueDownloadForBatch:batch urls:vUrls tags:vTags isVideo:YES label:@"实况视频" tag:((NSDictionary *)videoCandidates[0])[@"tag"] musicURL:nil];
}

// v1.22 (item 3): the sort panel is the v1.5 UIAlertController actionSheet;
// DHDismissSortPanel dismisses that sheet. The legacy custom-panel views
// are removed as a safety net (always nil since v1.22).

// v1.68 (item 4): own liquid-glass popover. 160pt wide, rows centred
// (icon + text), centred under the sort button and 12pt below it,
// clamped to the screen. It grows out of the button and shrinks back
// into it; the button dips and turns accent-coloured while open, so
// the arrow never disappears (the v1.67 system menu lifted it away).
@interface DHSortMenuTarget : NSObject
+ (instancetype)shared;
@end
static void DHDismissSortPanel(void);
@implementation DHSortMenuTarget
+ (instancetype)shared { static DHSortMenuTarget *t; static dispatch_once_t o; dispatch_once(&o, ^{ t = [DHSortMenuTarget new]; }); return t; }
- (void)dhPick:(UIButton *)b {
    NSArray *modes = DHAllSortModes();
    if (b.tag < 0 || b.tag >= (NSInteger)modes.count) { DHDismissSortPanel(); return; }
    NSString *mode = modes[b.tag];
    DHSetSortMode(mode);
    DHApplyCurrentSort();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ DHApplyCurrentSort(); });
    DHDismissSortPanel();
}
@end

static CGPoint dhSortPanelOrigin;   // the button centre in window coords
// v1.7-0 (item 2): the outside-tap catcher never takes a touch. The
// v1.68/1.69 full-window UIButton swallowed the closing touch and was
// pulled out from under it mid-touch, which left the comment panel and
// the sort button deaf for a while. This view returns nil from hitTest
// (the touch goes to whatever is underneath) and just closes the panel;
// a touch on the sort button itself is left to the button's own toggle.
@interface DHSortOutsideCatcher : UIView
@property (nonatomic, weak) UIView *dhKeep;
@end
@implementation DHSortOutsideCatcher
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *keep = self.dhKeep;
    BOOL onButton = keep.window && CGRectContainsPoint(CGRectInset([keep convertRect:keep.bounds toView:self], -8, -8), point);
    if (!onButton) dispatch_async(dispatch_get_main_queue(), ^{ DHDismissSortPanel(); });
    return nil;
}
@end
static UIColor *dhSortButtonTintBefore = nil;
static void DHSortButtonOpenState(BOOL open) {
    UIView *c = dhSortButtonContainer;
    UIButton *btn = dhSortButton;
    if (open) {
        if (btn) { dhSortButtonTintBefore = btn.tintColor; btn.tintColor = DHIconTintColor(); }
        // v1.69: AllowUserInteraction - a UIView animation blocks touches on
        // the view it moves until it ends, which froze the sort button.
        [UIView animateWithDuration:0.1 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ c.transform = CGAffineTransformMakeScale(0.86, 0.86); } completion:^(__unused BOOL f) {
            [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.55 initialSpringVelocity:0.8 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ c.transform = CGAffineTransformIdentity; } completion:nil];
        }];
    } else {
        if (btn && dhSortButtonTintBefore) btn.tintColor = dhSortButtonTintBefore;
        dhSortButtonTintBefore = nil;
        if (c) c.transform = CGAffineTransformIdentity;
    }
}

static void DHDismissSortPanel(void) {
    if (dhSortSheetVC) {
        UIViewController *sheet = dhSortSheetVC;
        dhSortSheetVC = nil;
        if (sheet.presentingViewController) {
            @try { [sheet dismissViewControllerAnimated:YES completion:nil]; } @catch (NSException *e) {}
        }
    }
    if (dhSortPanelTriangle) { [dhSortPanelTriangle removeFromSuperview]; dhSortPanelTriangle = nil; }
    UIView *panel = dhSortPanelView;
    UIView *mask = dhSortPanelMask;
    dhSortPanelView = nil;
    dhSortPanelMask = nil;
    if (!panel && !mask) return;
    DHSortButtonOpenState(NO);
    [mask removeFromSuperview];
    if (!panel) return;
    // v1.69: the closing panel takes no touches, and the glass is faded via
    // its effect (alpha on a glass effect view stalls rendering).
    panel.userInteractionEnabled = NO;
    CGFloat dx = dhSortPanelOrigin.x - panel.center.x, dy = dhSortPanelOrigin.y - panel.center.y;
    UIVisualEffectView *ev = [panel isKindOfClass:[UIVisualEffectView class]] ? (UIVisualEffectView *)panel : nil;
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction animations:^{
        panel.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(dx, dy), 0.2, 0.2);
        if (ev) { ev.effect = nil; ev.contentView.alpha = 0; } else panel.alpha = 0;
    } completion:^(__unused BOOL f) { [panel removeFromSuperview]; }];
}

static void DHShowSortPanelFromButton(UIButton *sender) {
    if (!sender || !sender.window) return;
    if (dhSortPanelView) { DHDismissSortPanel(); return; }   // second tap closes
    UIWindow *win = sender.window;
    CGRect bf = [sender convertRect:sender.bounds toView:win];
    dhSortPanelOrigin = CGPointMake(CGRectGetMidX(bf), CGRectGetMidY(bf));

    DHSortOutsideCatcher *mask = [[DHSortOutsideCatcher alloc] initWithFrame:win.bounds];
    mask.backgroundColor = [UIColor clearColor];
    mask.dhKeep = dhSortButtonContainer ?: sender;
    [win addSubview:mask];
    dhSortPanelMask = mask;

    NSArray *modes = DHAllSortModes();
    NSString *current = DHSortMode();
    const CGFloat W = 160, rowH = 44, pad = 8;
    CGFloat H = pad * 2 + rowH * modes.count;
    CGFloat x = MIN(MAX(CGRectGetMidX(bf) - W / 2, 10), CGRectGetWidth(win.bounds) - W - 10);
    CGFloat y = CGRectGetMaxY(bf) + 12;
    UIVisualEffect *eff = DHLiquidGlassEffect() ?: [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    UIVisualEffectView *panel = [[UIVisualEffectView alloc] initWithEffect:eff];
    panel.frame = CGRectMake(x, y, W, H);
    panel.layer.cornerRadius = 24;
    if (@available(iOS 13.0, *)) panel.layer.cornerCurve = kCACornerCurveContinuous;
    panel.clipsToBounds = YES;
    panel.layer.borderWidth = 0.6;
    panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    if (@available(iOS 13.0, *)) panel.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIView *tint = [[UIView alloc] initWithFrame:panel.bounds];
    tint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.18];
    tint.userInteractionEnabled = NO;
    [panel.contentView addSubview:tint];
    UIColor *accent = DHIconTintColor();
    for (NSInteger i = 0; i < (NSInteger)modes.count; i++) {
        BOOL on = [modes[i] isEqualToString:current];
        UIButton *row = [UIButton buttonWithType:UIButtonTypeSystem];
        row.tag = i;
        row.frame = CGRectMake(pad, pad + rowH * i, W - pad * 2, rowH);
        row.layer.cornerRadius = 16;
        if (@available(iOS 13.0, *)) row.layer.cornerCurve = kCACornerCurveContinuous;
        row.backgroundColor = on ? [UIColor colorWithWhite:1 alpha:0.14] : [UIColor clearColor];
        row.tintColor = on ? accent : [UIColor whiteColor];
        UIImage *img = [UIImage systemImageNamed:DHSortModeIcon(modes[i]) withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]];
        [row setImage:img forState:UIControlStateNormal];
        [row setTitle:DHSortModeDisplayName(modes[i]) forState:UIControlStateNormal];
        [row setTitleColor:on ? accent : [UIColor whiteColor] forState:UIControlStateNormal];
        row.titleLabel.font = [UIFont systemFontOfSize:15 weight:on ? UIFontWeightBold : UIFontWeightMedium];
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
        if (@available(iOS 15.0, *)) {
            UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
            cfg.image = img;
            cfg.imagePadding = 7;
            cfg.baseForegroundColor = on ? accent : [UIColor whiteColor];
            NSAttributedString *t = [[NSAttributedString alloc] initWithString:DHSortModeDisplayName(modes[i]) attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:on ? UIFontWeightBold : UIFontWeightMedium]}];
            cfg.attributedTitle = t;
            row.configuration = cfg;
        } else {
            row.titleEdgeInsets = UIEdgeInsetsMake(0, 7, 0, -7);
        }
        [row addTarget:[DHSortMenuTarget shared] action:@selector(dhPick:) forControlEvents:UIControlEventTouchUpInside];
        [panel.contentView addSubview:row];
    }
    [win addSubview:panel];
    dhSortPanelView = panel;

    CGFloat dx = dhSortPanelOrigin.x - panel.center.x, dy = dhSortPanelOrigin.y - panel.center.y;
    panel.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(dx, dy), 0.2, 0.2);
    panel.effect = nil;
    panel.contentView.alpha = 0;
    DHSortButtonOpenState(YES);
    [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.6 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        panel.transform = CGAffineTransformIdentity;
        panel.effect = eff;
        panel.contentView.alpha = 1;
    } completion:nil];
    UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [fb impactOccurred];
    dhSortPanelProbe = [NSString stringWithFormat:@"面板 v1.68 液态玻璃弹层（按钮下方居中）当前档=%@", DHSortModeDisplayName(current)];
}

// v1.6: the sort button is a frosted rounded container sized to the
// anchor (expand) button: outer UIView + UIVisualEffectView
// (systemMaterial) + the inner icon button (arrow.up.arrow.down,
// labelColor). The old bare 28x28 UIButton is gone.
static UIButton *DHSortInnerButton(UIView *container) {
    if (!container) return nil;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:container];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        if ([v isKindOfClass:[UIButton class]]) return (UIButton *)v;
        for (UIView *sub in v.subviews) [stack addObject:sub];
    }
    return nil;
}

// v1.41: shared colour helpers — describe a colour as RGBA and
// decide whether it is the grey band (greyish or dark, not clear).
static NSString *DHGreyColorDesc(UIColor *c) {
    if (!c) return @"nil";
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) return @"?";
    return [NSString stringWithFormat:@"%.2f,%.2f,%.2f,%.2f", r, g, b, a];
}

// v1.63: Douyin's dark theme is not the UIKit trait — the comment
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

// ---------- v1.62: related-search / collection bar background transparency ----------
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
    if (DHPrefObject(@"DouyinHelperCollectionBarTransparent") == nil) return YES;
    return DHPrefBool(@"DouyinHelperCollectionBarTransparent");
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


// v1.18 (item 9): the sort button container re-tints itself
// when the system switches light/dark (traitCollectionDidChange
// fires on the container because it inherits the panel's
// trait). The open sort panel + triangle are refreshed too —
// their effects were also picked once at creation.
@interface DHSortButtonContainerView : UIView
@end
@implementation DHSortButtonContainerView
- (void)layoutSubviews {
    [super layoutSubviews];
    DHApplySortButtonAppearance(self, DHSortInnerButton(self), @"布局");
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) DHApplySortButtonAppearance(self, DHSortInnerButton(self), @"入窗");
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) return;
    DHApplySortButtonAppearance(self, DHSortInnerButton(self), @"trait");
    // v1.22 (item 3): no custom panel/triangle any more — the v1.5
    // actionSheet handles trait changes itself.
}
@end

static void DHInstallSortButton(id innerVC) {

    if (!innerVC) return;
    dhInnerVC = innerVC;
    UIView *rootView = nil;
    if ([innerVC respondsToSelector:@selector(view)]) {
        @try { rootView = [innerVC view]; } @catch (NSException *e) { rootView = nil; }
    }
    if (![rootView isKindOfClass:[UIView class]]) {
        rootView = DHValueForKeySafe(innerVC, @"view");
    }
    if (![rootView isKindOfClass:[UIView class]]) return;
    UIView *existing = [rootView viewWithTag:kDHSortButtonTag];
    if (existing) {
        dhSortButtonContainer = existing;
        dhSortButton = DHSortInnerButton(existing);
        DHRepositionSortButton();
        return;
    }
    UIView *container = [[DHSortButtonContainerView alloc] init];
    container.tag = kDHSortButtonTag;
    container.clipsToBounds = YES;
    container.layer.borderWidth = 0.5;
    container.layer.borderColor = [UIColor separatorColor].CGColor;
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:DHEffectForWindowMode()];
    blur.frame = container.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [container addSubview:blur];
    UIButton *sortBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImage *icon = [UIImage systemImageNamed:@"arrow.up.arrow.down"];
    if (icon) {
        // v1.17: same small icon as the reposition path (0.38x).
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:28 * 0.38 weight:UIImageSymbolWeightRegular];
        [sortBtn setImage:[icon imageWithConfiguration:cfg] forState:UIControlStateNormal];
    }
    else [sortBtn setTitle:@"⇅" forState:UIControlStateNormal];
    sortBtn.imageView.contentMode = UIViewContentModeScaleAspectFit;
    [sortBtn addTarget:DHSortHelperShared() action:@selector(sortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [blur.contentView addSubview:sortBtn];
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    container.frame = CGRectMake(w - 72, 8, 28, 28);
    container.layer.cornerRadius = 14;
    sortBtn.frame = container.bounds;
    [rootView addSubview:container];
    dhSortButtonContainer = container;
    dhSortButton = sortBtn;
    DHApplySortButtonAppearance(container, sortBtn, @"创建");
    dhSortButtonPositioned = NO;
    dhSortAnchorFrame = CGRectZero;
    container.hidden = !DHCommentSortEnabled();
    DHRepositionSortButton();
}

static void DHRepositionSortButton(void) {

    // v1.6: re-layout only when the anchor moved (the old code
    // positioned once and never followed the anchor again).
    UIView *container = dhSortButtonContainer;
    UIButton *sortBtn = dhSortButton;
    id innerVC = dhInnerVC;
    if (!container || !sortBtn || !innerVC) return;
    UIView *rootView = nil;
    if ([innerVC respondsToSelector:@selector(view)]) {
        @try { rootView = [innerVC view]; } @catch (NSException *e) { rootView = nil; }
    }
    if (![rootView isKindOfClass:[UIView class]]) return;
    if (![container isDescendantOfView:rootView]) return;
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    NSArray<UIButton *> *topRow = DHFindTopRowButtons(rootView);
    UIButton *anchor = topRow.count >= 2 ? topRow[1] : topRow.firstObject;
    dhSortAnchorButton = anchor;
    if (anchor && anchor.superview) {
        CGRect f = anchor.frame;
        if (anchor.superview != container.superview) {
            f = [anchor.superview convertRect:f toView:container.superview];
        }
        if (f.size.width > 0) {
            if (dhSortButtonPositioned && CGRectEqualToRect(f, dhSortAnchorFrame)) { DHApplySortButtonAppearance(container, sortBtn, @"布局"); return; }
            dhSortAnchorFrame = f;
            // v1.17: same size as the anchor (expand) button, not
            // one size smaller — the user asked for the same style.
            CGFloat size = f.size.height;
            if (size < 24) size = 24;
            if (size > 30) size = 30;
            CGFloat y = f.origin.y + (f.size.height - size) / 2;
            container.frame = CGRectMake(CGRectGetMinX(f) - 12 - size, y, size, size);
            container.layer.cornerRadius = size / 2;
            sortBtn.frame = container.bounds;
            UIImage *icon = [UIImage systemImageNamed:@"arrow.up.arrow.down"];
            if (icon) {
                UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:size * 0.38 weight:UIImageSymbolWeightRegular];
                [sortBtn setImage:[icon imageWithConfiguration:cfg] forState:UIControlStateNormal];
            }
        } else {
            container.frame = CGRectMake(w - 72, 8, 28, 28);
            container.layer.cornerRadius = 14;
            sortBtn.frame = container.bounds;
        }
    } else {
        container.frame = CGRectMake(w - 72, 8, 28, 28);
        container.layer.cornerRadius = 14;
        sortBtn.frame = container.bounds;
    }
    DHApplySortButtonAppearance(container, sortBtn, @"布局");
    dhSortButtonPositioned = YES;
    container.hidden = !DHCommentSortEnabled() || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
}

// ---------- share: hide "建群并发送", widen "分别发送" ----------
// v1.4 (E): exact-title matching is proven impossible (SHARE_CHECK_v14
// §3): "建群并发送" does not exist in the binary (only the confirm
// dialog "确认建群并发送") and the send title is rewritten from a
// customSendButtonMultiTitle template on every selection change, so
// it may carry a count suffix. Identify the pair by identity instead:
// vc.sendButton + the other element of bottomButtons. Titles are
// only a check, after normalisation + contains matching.
// Title of a button-like view: UIButton title, or the text of a UILabel
// inside it (the Swift side may build the buttons as plain views).
// AWEButton's superclass cannot be confirmed statically, so a button
// is recognised by UIButton OR by class name "AWEButton".
static BOOL DHIsButtonView(UIView *v) {
    if ([v isKindOfClass:[UIControl class]]) return YES;
    return [NSStringFromClass([v class]) isEqualToString:@"AWEButton"];
}

static NSString *DHButtonTitle(UIView *v) {
    if ([v isKindOfClass:[UIButton class]]) {
        NSString *t = [(UIButton *)v currentTitle];
        if (t.length) return t;
        t = [(UIButton *)v titleForState:UIControlStateNormal];
        if (t.length) return t;
        NSAttributedString *at = [(UIButton *)v attributedTitleForState:UIControlStateNormal];
        if (at.string.length) return at.string;
    }
    id titleLabel = DHValueForKeySafe(v, @"titleLabel");
    if ([titleLabel isKindOfClass:[UILabel class]] && [(UILabel *)titleLabel text].length) {
        return [(UILabel *)titleLabel text];
    }
    NSMutableArray *labels = [NSMutableArray array];
    DHFindViewsOfClass(v, [UILabel class], labels);
    for (UILabel *l in labels) {
        if (l.text.length) return l.text;
    }
    return nil;
}

// Normalise a button title: trim whitespace/newlines, strip a
// trailing count suffix such as "（2）" / "(2)" / "·2" / " 2".
static NSString *DHNormalizedTitle(NSString *title) {
    if (!title.length) return @"";
    NSString *t = [title stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while (t.length) {
        unichar last = [t characterAtIndex:t.length - 1];
        if (last == ')' || last == 0xFF09) { // ')' / '）'
            NSRange open = [t rangeOfString:@"(" options:NSBackwardsSearch];
            NSRange openFull = [t rangeOfString:@"（" options:NSBackwardsSearch];
            NSUInteger idx = NSNotFound;
            if (open.location != NSNotFound) idx = open.location;
            if (openFull.location != NSNotFound && (idx == NSNotFound || openFull.location > idx)) idx = openFull.location;
            if (idx == NSNotFound) break;
            t = [[t substringToIndex:idx] stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        } else if (last >= '0' && last <= '9') {
            // Trailing digits: strip them plus any preceding space/·.
            NSUInteger i = t.length;
            while (i > 0) {
                unichar c = [t characterAtIndex:i - 1];
                if ((c >= '0' && c <= '9') || c == ' ' || c == 0x00B7) i--;
                else break;
            }
            if (i == t.length) break;
            t = [t substringToIndex:i];
        } else break;
    }
    return t;
}

// v1.7 (A): only REAL buttons are collected (UIControl or
// AWEButton). The old title branch collected any container
// whose first UILabel read "建群"/"分别发送" — and DHButtonTitle
// returns exactly that for a container — so the container
// holding both buttons was collected as a candidate and the
// real buttons were never reached.
static void DHCollectButtonViews(UIView *root, NSMutableArray<UIView *> *out) {
    if (!root) return;
    if (DHIsButtonView(root)) {
        [out addObject:root];
        return; // do not descend into a button's internals
    }
    for (UIView *sub in root.subviews) DHCollectButtonViews(sub, out);
}

// v1.6 share probe: a full button census on EVERY scan — the
// v1.5 probe only ran after the gate passed, so a silent gate left
// nothing but one line. Diagnosis only — never changes hidden/frame.
static void DHCountViewsWithNameSubstring(UIView *root, NSString *substr, NSInteger *outCount, NSInteger *outHidden, CGFloat *outMaxHeight) {
if (!root ||!substr.length) return;
if ([NSStringFromClass([root class]) containsString:substr]) {
if (outCount) (*outCount)++;
if (root.hidden && outHidden) (*outHidden)++;
if (outMaxHeight) *outMaxHeight = MAX(*outMaxHeight, root.frame.size.height);
}
for (UIView *sub in root.subviews) DHCountViewsWithNameSubstring(sub, substr, outCount, outHidden, outMaxHeight);
}

static void DHRecordShareProbeFull(id vc, UIView *vcView, NSArray *bottomButtons, UIView *sendButton, NSString *stage) {
NSMutableString *p = [NSMutableString string];
[p appendFormat:@"触发=%@ VC=%@ bottomButtons=%lu selectList=%lu multiTitle=%@\n",
stage?: @"扫描", NSStringFromClass([vc class]),
(unsigned long)(bottomButtons? bottomButtons.count: 0),
(unsigned long)[DHValueForKeySafe(vc, @"selectList") count],
DHValueForKeySafe(vc, @"customSendButtonMultiTitle")?: @"(nil)"];
id panelShareButton = DHValueForKeySafe(vc, @"shareButton");
if ([bottomButtons isKindOfClass:[NSArray class]]) {
for (NSUInteger i = 0; i < bottomButtons.count; i++) {
UIView *b = bottomButtons[i];
if (![b isKindOfClass:[UIView class]]) continue;
[p appendFormat:@"bottomButtons[%lu] 类=%@ 标题原文=\"%@\" 归一化=\"%@\" UIButton子类=%@ 是sendButton=%@\n",
(unsigned long)i, NSStringFromClass([b class]),
DHButtonTitle(b)?: @"(nil)", DHNormalizedTitle(DHButtonTitle(b)),
[b isKindOfClass:[UIButton class]]? @"是": @"否",
(b == sendButton)? @"是": @"否"];
}
}
NSMutableArray<UIView *> *all = [NSMutableArray array];
if ([vcView isKindOfClass:[UIView class]]) DHCollectButtonViews(vcView, all);
id stackView = DHValueForKeySafe(vc, @"containerStackView");
for (NSUInteger i = 0; i < all.count && i < 30; i++) {
UIView *b = all[i];
NSMutableArray<NSString *> *chain = [NSMutableArray array];
UIView *v = b;
BOOL throughStack = NO;
while (v && v!= vcView) {
[chain addObject:NSStringFromClass([v class])];
if (stackView && v == stackView) throughStack = YES;
v = v.superview;
}
CGRect inRoot = vcView? [b convertRect:b.bounds toView:vcView]: b.frame;
[p appendFormat:@"[%lu] 标题原文=\"%@\" 归一化=\"%@\" 类=%@ UIButton子类=%@ frame=(%.0f,%.0f,%.0f,%.0f)@父视图 frame@根=(%.0f,%.0f,%.0f,%.0f) 链=%@ hidden=%@ 是shareButton=%@ 经过containerStackView=%@ bottomButtons下标=%@\n",
(unsigned long)i, DHButtonTitle(b)?: @"(nil)", DHNormalizedTitle(DHButtonTitle(b)),
NSStringFromClass([b class]),
[b isKindOfClass:[UIButton class]]? @"是": @"否",
b.frame.origin.x, b.frame.origin.y, b.frame.size.width, b.frame.size.height,
inRoot.origin.x, inRoot.origin.y, inRoot.size.width, inRoot.size.height,
[chain componentsJoinedByString:@" > "],
b.hidden? @"是": @"否",
(panelShareButton && b == panelShareButton)? @"是": @"否",
throughStack? @"是": @"否",
(!bottomButtons || [bottomButtons indexOfObject:b] == NSNotFound)? @"-":
[NSString stringWithFormat:@"%lu", (unsigned long)[bottomButtons indexOfObject:b]]];
}
// Avatar bar census (item 4): read-only, before vs after apply.
NSInteger contactViews = 0, contactHidden = 0;
CGFloat contactMaxH = 0;
NSInteger collectionViews = 0, collectionHidden = 0;
CGFloat collectionMaxH = 0;
if ([vcView isKindOfClass:[UIView class]]) {
DHCountViewsWithNameSubstring(vcView, @"ShareContactListView", &contactViews, &contactHidden, &contactMaxH);
DHCountViewsWithNameSubstring(vcView, @"UICollectionView", &collectionViews, &collectionHidden, &collectionMaxH);
}
[p appendFormat:@"头像栏：ShareContactListView=%ld个（隐藏%ld个，最大高%.0f） collectionView=%ld个（隐藏%ld个，最大高%.0f） vc.shareButton=%@\n",
(long)contactViews, (long)contactHidden, contactMaxH,
(long)collectionViews, (long)collectionHidden, collectionMaxH,
[panelShareButton isKindOfClass:[UIView class]]? @"有": @"nil"];
if (p.length > 6000) p = [[p substringToIndex:6000] mutableCopy];
dhShareProbe = [p copy];
}

// v1.6: the gate is gone, so this only records the scan attempt,
// trigger, parent chain and the content VC with its SOURCE
// (contentViewController = half-screen container only;
// presentedController = outer container). The old "gate pass/fail"
// line is deleted with the gate.
static void DHRecordShareScan(id vc, UIView *vcView, NSString *trigger) {
dhShareScanAttempts++;
dhShareLastTrigger = [trigger copy];
NSMutableArray<NSString *> *chain = [NSMutableArray array];
id p = vc;
while (p && [p respondsToSelector:@selector(parentViewController)]) {
@try { p = [p parentViewController];} @catch (NSException *e) { p = nil;}
if (!p) break;
[chain addObject:NSStringFromClass([p class])];
if (chain.count >= 8) break;
}
dhShareParentChain = chain.count? [chain componentsJoinedByString:@" > "]: @"(顶层)";
id content = DHValueForKeySafe(vc, @"contentViewController");
if ([content isKindOfClass:[UIViewController class]]) {
dhShareContentVCName = [NSString stringWithFormat:@"%@（经contentViewController）", NSStringFromClass([content class])];
} else {
id presented = DHValueForKeySafe(vc, @"presentedController");
if ([presented isKindOfClass:[UIViewController class]]) {
dhShareContentVCName = [NSString stringWithFormat:@"%@（经presentedController）", NSStringFromClass([presented class])];
}
}
(void)vcView;
}

static UIView *DHCommonSuperview(UIView *a, UIView *b) {
if (!a ||!b) return nil;
NSMutableSet *ancestors = [NSMutableSet set];
UIView *v = a;
while (v) { [ancestors addObject:v]; v = v.superview;}
v = b;
while (v) {
if ([ancestors containsObject:v]) return v;
v = v.superview;
}
return nil;
}

// v1.26 (item 2): label fallback — the comment-share panel's buttons
// may not be UIControls (DHCollectButtonViews only takes UIControl /
// AWEButton). Find the UILabel and use its nearest UIControl ancestor.
static UIView *DHShareLabelButton(UIView *root, NSString *needle) {
    if (!root || !needle.length) return nil;
    NSMutableArray *labels = [NSMutableArray array];
    DHFindViewsOfClass(root, [UILabel class], labels);
    for (UILabel *l in labels) {
        if (![l.text containsString:needle]) continue;
        for (UIView *v = l; v; v = v.superview) {
            if ([v isKindOfClass:[UIControl class]]) return v;
            if (v == root) break;
        }
    }
    return nil;
}
static NSInteger DHShareLabelCount(UIView *root, NSString *needle) {
    if (!root || !needle.length) return 0;
    NSMutableArray *labels = [NSMutableArray array];
    DHFindViewsOfClass(root, [UILabel class], labels);
    NSInteger n = 0;
    for (UILabel *l in labels) {
        if ([l.text containsString:needle]) n++;
    }
    return n;
}

// v1.27: arm/disarm event ring (last 6) for the share tick.
static void DHRecordShareArmEvent(NSString *event) {
    if (!event.length) return;
    if (!dhShareArmEvents) dhShareArmEvents = [NSMutableArray array];
    NSString *ts = [NSString stringWithFormat:@"%.0fs", [[NSDate date] timeIntervalSince1970] - dhStartupTime];
    [dhShareArmEvents addObject:[NSString stringWithFormat:@"[%@] %@", ts, event]];
    while (dhShareArmEvents.count > 6) [dhShareArmEvents removeObjectAtIndex:0];
}

// v1.28 (item 7): the v1.27 tree census is deleted — the comment
// long-press share panel is now handled by hooking the input
// overlay's own layout (DHShareAddText, below), not by scanning
// trees. Counters for the new path live in the 【分享】 diagnostic
// block ("评论分享输入区").


static void DHApplyShareButtonsFrom(id vc, NSString *trigger) {
if (!vc) return;
// v1.30 (item b): defense in depth — never scan our own pages
// (DHShareMenuSettingsViewController etc. carry "Share" in the
// name and hold UISwitches, not share buttons).
if ([NSStringFromClass([vc class]) hasPrefix:@"DH"]) return;
// v1.6: the panel is AWESharePanelViewController (outer DUXSheet
// panel) or AWEIMShareContactListViewController (half-screen);
// either way the buttons live in the VIEW TREE, not in VC ivars.
UIView *vcView = nil;
if ([vc respondsToSelector:@selector(view)]) {
@try { vcView = [vc view];} @catch (NSException *e) { vcView = nil;}
}
NSArray *buttons = DHValueForKeySafe(vc, @"bottomButtons");
UIView *sendButton = DHValueForKeySafe(vc, @"sendButton");
if (![sendButton isKindOfClass:[UIView class]]) sendButton = DHIvarValue(vc, "_sendButton");
DHRecordShareScan(vc, vcView, trigger);
NSMutableArray<UIView *> *candidates = [NSMutableArray array];
if ([buttons isKindOfClass:[NSArray class]]) {
for (id b in buttons) {
if ([b isKindOfClass:[UIView class]] && ![candidates containsObject:b]) [candidates addObject:b];
}
}
if ([vcView isKindOfClass:[UIView class]]) DHCollectButtonViews(vcView, candidates);
if (candidates.count == 0) {
dhShareCandidatesFound = 0;
DHRecordShareProbeFull(vc, vcView, buttons, sendButton, @"扫描（无候选）");
return;
}
dhShareCandidatesFound = (NSInteger)candidates.count;
dhSharePairFound = NO;
DHRecordShareProbeFull(vc, vcView, buttons, sendButton, @"扫描");
// Identify by title first; identity (vc.sendButton / the other
// bottomButtons element) second. No position fallback.
UIView *createGroupBtn = nil;
UIView *sendBtn = sendButton;
if (![sendBtn isKindOfClass:[UIView class]]) {
for (UIView *b in candidates) {
if ([DHNormalizedTitle(DHButtonTitle(b)) containsString:@"分别发送"]) { sendBtn = b; break;}
}
}
if ([buttons isKindOfClass:[NSArray class]]) {
for (id b in (NSArray *)buttons) {
if (![b isKindOfClass:[UIView class]]) continue;
if (b == sendBtn) continue;
NSString *nt = DHNormalizedTitle(DHButtonTitle((UIView *)b));
if ([nt containsString:@"建群"]) { createGroupBtn = (UIView *)b; break; }
}
}
if (!createGroupBtn) {
for (UIView *b in candidates) {
if (b == sendBtn) continue;
if ([DHNormalizedTitle(DHButtonTitle(b)) containsString:@"建群"]) { createGroupBtn = b; break;}
}
}
// v1.26 (item 2): label fallback — the comment-share panel's buttons
// may not be UIControls. Find the UILabels and use their nearest
// UIControl ancestor as the button.
BOOL labelFallbackUsed = NO;
if (!sendBtn || !createGroupBtn) {
if (!sendBtn) {
UIView *lb = DHShareLabelButton(vcView, @"分别发送");
if (lb) { sendBtn = lb; labelFallbackUsed = YES; }
}
if (!createGroupBtn) {
UIView *lb = DHShareLabelButton(vcView, @"建群");
if (lb) { createGroupBtn = lb; labelFallbackUsed = YES; }
}
}
// Remember original frames once, so turning the switch off restores
// them — only for the identified pair, never for unrelated buttons
// (contact avatars etc. also live in this view and scroll around).
NSMutableDictionary *saved = objc_getAssociatedObject(vc, &kDHShareFramesKey);
if (!saved) {
saved = [NSMutableDictionary dictionary];
objc_setAssociatedObject(vc, &kDHShareFramesKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
if (createGroupBtn) saved[[NSValue valueWithNonretainedObject:createGroupBtn]] = [NSValue valueWithCGRect:createGroupBtn.frame];
if (sendBtn) saved[[NSValue valueWithNonretainedObject:sendBtn]] = [NSValue valueWithCGRect:sendBtn.frame];
if (!DHShareHideEnabled()) {
NSMutableArray<UIView *> *pair = [NSMutableArray array];
if ([createGroupBtn isKindOfClass:[UIView class]]) [pair addObject:createGroupBtn];
if ([sendBtn isKindOfClass:[UIView class]]) [pair addObject:sendBtn];
for (UIView *b in pair) {
if (!b.window) continue;
NSValue *f = saved[[NSValue valueWithNonretainedObject:b]];
if (f) b.frame = [f CGRectValue];
b.hidden = NO;
}
return;
}
if (!createGroupBtn ||!sendBtn) {
dhShareApplyProbe = [NSString stringWithFormat:@"触发=%@ VC=%@ 未识别到按钮对：候选=%ld个 分别发送标签=%ld个 建群标签=%ld个", trigger ?: @"?", NSStringFromClass([vc class]), (long)candidates.count, (long)DHShareLabelCount(vcView, @"分别发送"), (long)DHShareLabelCount(vcView, @"建群")];

return;
}
dhSharePairFound = YES;
dhSeenShareVC = [NSStringFromClass([vc class]) copy];
// Apply-time census: pair frames + avatar bar, before the change.
NSInteger contactBefore = 0, collectionBefore = 0;
if ([vcView isKindOfClass:[UIView class]]) {
DHCountViewsWithNameSubstring(vcView, @"ShareContactListView", &contactBefore, nil, nil);
DHCountViewsWithNameSubstring(vcView, @"UICollectionView", &collectionBefore, nil, nil);
}
CGRect sendBefore = sendBtn.frame;
CGRect groupBefore = createGroupBtn.frame;
createGroupBtn.hidden = YES;
// Unify both frames into their nearest common superview (NOT
// bottomButtonView — the outer panel has none), take MIN/MAX
// there, then convert the target rect back into the send
// button's own superview before writing the frame.
UIView *base = DHCommonSuperview(createGroupBtn, sendBtn)?: vcView;
CGFloat targetWidth = 0;
if (createGroupBtn.superview && sendBtn.superview && [base isKindOfClass:[UIView class]]) {
CGRect cg = [createGroupBtn.superview convertRect:createGroupBtn.frame toView:base];
CGRect sg = [sendBtn.superview convertRect:sendBtn.frame toView:base];
CGFloat left = MIN(CGRectGetMinX(cg), CGRectGetMinX(sg));
CGFloat right = MAX(CGRectGetMaxX(cg), CGRectGetMaxX(sg));
targetWidth = right - left;
if (targetWidth > 0) {
CGRect targetInBase = CGRectMake(left, CGRectGetMinY(sg), targetWidth, CGRectGetHeight(sg));
sendBtn.frame = [base convertRect:targetInBase toView:sendBtn.superview];
}
} else {
CGFloat left = MIN(createGroupBtn.frame.origin.x, sendBtn.frame.origin.x);
CGFloat right = MAX(CGRectGetMaxX(createGroupBtn.frame), CGRectGetMaxX(sendBtn.frame));
targetWidth = right - left;
if (targetWidth > 0) {
CGRect f = sendBtn.frame;
f.origin.x = left;
f.size.width = targetWidth;
sendBtn.frame = f;
}
}
// Frames still 0 (layout not done yet): do NOT force the parent's
// full width here — on the outer panel the parent may be the whole
// contentView. Record and wait for the next layout/tick.
if (targetWidth <= 0) {
dhShareApplyProbe = [NSString stringWithFormat:@"应用 %@：目标宽<=0（布局未完成），等下次布局/tick。应用前 send=(%.0f,%.0f,%.0f,%.0f) group=(%.0f,%.0f,%.0f,%.0f) 头像栏 contact=%ld collection=%ld",
trigger?: @"?", sendBefore.origin.x, sendBefore.origin.y, sendBefore.size.width, sendBefore.size.height,
groupBefore.origin.x, groupBefore.origin.y, groupBefore.size.width, groupBefore.size.height,
(long)contactBefore, (long)collectionBefore];
return;
}
// If Auto Layout is in play, widen the send button's width constraint
// and zero the hidden button's width constraint (best effort).
@try {
UIView *constraintParent = sendBtn.superview?: vcView;
for (NSLayoutConstraint *c in constraintParent.constraints) {
if (c.firstItem == sendBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = targetWidth;
if (c.firstItem == createGroupBtn && c.firstAttribute == NSLayoutAttributeWidth) c.constant = 0;
}
for (NSLayoutConstraint *c in sendBtn.constraints) {
if (c.firstAttribute == NSLayoutAttributeWidth) c.constant = targetWidth;
}
} @catch (NSException *e) {}
dhShareApplyCount++;
// Re-read 0.3s later: frame + avatar bar, three groups of values
// (before / right after / 0.3s recheck) for the diagnosis.
CGFloat sendAfterWidth = sendBtn.frame.size.width;
__weak UIView *weakSend = sendBtn;
__weak UIView *weakGroup = createGroupBtn;
__weak id weakVC = vc;
__weak UIView *weakVCView = vcView;
CGFloat wantWidth = targetWidth;
dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
UIView *s = weakSend;
if (!s) return;
NSInteger contactAfter = 0, collectionAfter = 0;
UIView *rv = weakVCView;
if ([rv isKindOfClass:[UIView class]]) {
DHCountViewsWithNameSubstring(rv, @"ShareContactListView", &contactAfter, nil, nil);
DHCountViewsWithNameSubstring(rv, @"UICollectionView", &collectionAfter, nil, nil);
}
dhShareApplyProbe = [NSString stringWithFormat:@"应用 %@：应用前 send宽=%.0f group宽=%.0f 头像栏 contact=%ld collection=%ld；应用后即刻 send宽=%.0f；0.3s复核 send宽=%.0f（目标%.0f，差%.0f，translatesAutoresizingMask=%d） 头像栏 contact=%ld collection=%ld 建群hidden=%@ send框=(%.0f,%.0f,%.0f,%.0f) 目标按钮数=%ld 标签兜底=%@",
trigger?: @"?", sendBefore.size.width, groupBefore.size.width,
(long)contactBefore, (long)collectionBefore,
sendAfterWidth, s.frame.size.width, wantWidth, fabs(s.frame.size.width - wantWidth),
(int)s.translatesAutoresizingMaskIntoConstraints,
(long)contactAfter, (long)collectionAfter,
weakGroup.hidden ? @"是" : @"否", s.frame.origin.x, s.frame.origin.y, s.frame.size.width, s.frame.size.height,
(long)dhShareCandidatesFound, labelFallbackUsed ? @"是" : @"否"];
(void)weakVC;
});
}

// ---------- four-zone gestures ----------
// v1.28 (item 7): comment long-press share panel — "分享评论给"
// (user plan §2, DYKiller DKShareSelectionHooks.xm +
// DKSharePanelGlass.xm). Proven structure: the panel is NOT in any
// Share-class VC. Shell:
// AWECommentLongPressPanelSwiftImpl.CommentLongPressPanelSheet,
// list VC ...CommentLongPressPanelCollectionViewController, bottom
// input overlay AWEIMShareImpl.ShareAdditionTextView (a DIRECT
// subview of the list VC's view), buttons are the Swift private
// class ...ShareAdditionTextButton (UIButton subclass, hashed
// name). The overlay is created lazily by
// ShareCommentHorizontalSectionController's
// createAdditionTextAndAppendToViewHierarchyWithShareContactList:
// only AFTER a contact is picked, so a tick scan at panel-open
// time can never see it; and the buttons are Auto Layout laid
// out, so a one-off frame write is reverted on the next layout.
// Fix: hook the overlay's own layoutSubviews (every layout
// re-applies) + the section controller's state-change callback
// (first appearance, no flash).
//
// Division of labour with the old machinery (which keeps running):
// DHShareTick + DHApplyShareButtonsFrom still own the MAIN video
// share panel (AWESharePanelViewController /
// AWEIMShareContactListViewController) — user-confirmed working,
// untouched. DHFixShareButtons below SKIPS any overlay whose
// responder chain reaches AWESharePanelViewController, so the two
// paths can never fight over the same buttons.
static char kDHShareAddTextFrameKey;

static Class DHShareAddTextOverlayClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEIMShareImpl.ShareAdditionTextView"); });
    return cls;
}

// DYKiller DKShareFindSendButtonClass, verbatim logic: scan the
// image that owns ShareAdditionTextView for a class whose name
// contains both AWEIMShareImpl and ShareAdditionTextButton, and
// verify it is a UIButton subclass. The Swift hash in the name is
// never hard-coded. Resolved lazily (first overlay layout), when
// the image is certainly loaded.
static Class DHShareFindSendButtonClass(void) {
    Class overlay = DHShareAddTextOverlayClass();
    const char *image = overlay ? class_getImageName(overlay) : NULL;
    if (!image) return Nil;
    unsigned int count = 0;
    const char **names = objc_copyClassNamesForImage(image, &count);
    Class found = Nil;
    for (unsigned int i = 0; i < count; i++) {
        if (!strstr(names[i], "AWEIMShareImpl")
            || !strstr(names[i], "ShareAdditionTextButton")) continue;
        Class candidate = objc_getClass(names[i]);
        for (Class parent = candidate; parent; parent = class_getSuperclass(parent)) {
            if (parent == UIButton.class) { found = candidate; break; }
        }
        if (found) break;
    }
    free(names);
    return found;
}

static Class DHShareAddTextButtonClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = DHShareFindSendButtonClass();
        if (cls) dhShareAddTextButtonClassName = [NSStringFromClass(cls) copy];
    });
    return cls;
}

// Collect the send buttons under the overlay. When the button
// class was resolved, only views of that class qualify (precise);
// otherwise fall back to any UIButton whose title matches.
static void DHShareAddTextCollectButtons(UIView *view, NSMutableArray<UIView *> *out, NSUInteger depth) {
    if (!view || depth > 8) return;
    Class btnCls = DHShareAddTextButtonClass();
    if (btnCls) {
        if ([view isKindOfClass:btnCls]) { [out addObject:view]; return; }
    } else if ([view isKindOfClass:[UIButton class]]) {
        NSString *nt = DHNormalizedTitle(DHButtonTitle(view));
        if ([nt containsString:@"分别发送"] || [nt containsString:@"建群"]) { [out addObject:view]; return; }
    }
    for (UIView *sub in view.subviews) DHShareAddTextCollectButtons(sub, out, depth + 1);
}

// Find the overlay (direct subview of the list VC's view) from a
// section controller, mirroring DYKiller
// DKShareCommentSelectionChanged (viewController is probed, not
// assumed). v1.30 (item b): the v1.28 report showed the overlay
// never found as a direct subview (0/3) — search the whole VC
// subtree (depth <= 6), then the key window (depth <= 8), and
// record which search found it. The overlay may be nested inside
// a container, not a direct subview of the list VC's view.
static UIView *DHShareAddTextOverlayDeepSearch(UIView *view, Class overlayCls, NSUInteger depth, NSUInteger maxDepth, NSUInteger *nodesOut) {
    if (!view || !overlayCls || depth > maxDepth) return nil;
    if (nodesOut) (*nodesOut)++;
    if ([view isKindOfClass:overlayCls]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = DHShareAddTextOverlayDeepSearch(sub, overlayCls, depth + 1, maxDepth, nodesOut);
        if (found) return found;
    }
    return nil;
}
static UIView *DHShareAddTextOverlayForSection(id section) {
    Class overlayCls = DHShareAddTextOverlayClass();
    if (!overlayCls) { dhShareAddTextSearchProbe = @"搜索：输入区类未找到"; return nil; }
    id vc = nil;
    if ([section respondsToSelector:@selector(viewController)]) {
        @try { vc = [section viewController]; } @catch (NSException *e) { vc = nil; }
    }
    UIView *view = nil;
    if ([vc respondsToSelector:@selector(view)]) {
        @try { view = [vc view]; } @catch (NSException *e) { view = nil; }
    }
    NSUInteger nodes = 0;
    if ([view isKindOfClass:[UIView class]]) {
        UIView *found = DHShareAddTextOverlayDeepSearch(view, overlayCls, 0, 6, &nodes);
        if (found) { dhShareAddTextSearchProbe = [NSString stringWithFormat:@"搜索：选区VC子树找到（节点%lu）", (unsigned long)nodes]; return found; }
    }
    UIWindow *win = DHKeyWindow();
    if (win) {
        nodes = 0;
        UIView *found = DHShareAddTextOverlayDeepSearch(win, overlayCls, 0, 8, &nodes);
        if (found) { dhShareAddTextSearchProbe = [NSString stringWithFormat:@"搜索：keyWindow找到（节点%lu）", (unsigned long)nodes]; return found; }
    }
    dhShareAddTextSearchProbe = @"搜索：选区VC子树无，keyWindow无";
    return nil;
}

// Hide "建群并发送" and widen "分别发送" across the pair's span.
// Frame-only (no setNeedsLayout — the layout hook re-applies on
// the next pass, so a layout loop is impossible). Original frames
// are saved once per button so switching the toggle off restores
// them. When the switch is off this only restores, never hides.
// The span math (common superview, MIN left / MAX right) is the
// same as DHApplyShareButtonsFrom; the plan's "origin.x = 建群
// minX, width = 分别发送 maxX − 建群 minX" is the same-superview
// special case of it.
static void DHFixShareButtons(UIView *overlay) {
    if (!overlay || !NSThread.isMainThread) return;
    BOOL isVideoPanel = NO;
    NSString *host = nil;
    for (UIResponder *r = overlay.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:[UIViewController class]]) continue;
        NSString *cn = NSStringFromClass([r class]);
        host = cn;
        if ([cn isEqualToString:@"AWESharePanelViewController"]) { isVideoPanel = YES; break; }
    }
    if (host) dhShareAddTextLastHost = [host copy];
    if (isVideoPanel) {
        dhShareAddTextVideoSkippedCount++;
        return;
    }
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    DHShareAddTextCollectButtons(overlay, candidates, 0);
    UIView *sendBtn = nil;
    UIView *createGroupBtn = nil;
    for (UIView *b in candidates) {
        NSString *nt = DHNormalizedTitle(DHButtonTitle(b));
        if (!sendBtn && [nt containsString:@"分别发送"]) sendBtn = b;
        else if (!createGroupBtn && [nt containsString:@"建群"]) createGroupBtn = b;
    }
    if (!sendBtn || !createGroupBtn) {
        dhShareAddTextLastPair = [NSString stringWithFormat:@"未找到按钮对（候选 %ld 个，宿主 %@）", (long)candidates.count, host ?: @"?"];
        return;
    }
    dhShareAddTextFoundCount++;
    if (!objc_getAssociatedObject(createGroupBtn, &kDHShareAddTextFrameKey)) {
        objc_setAssociatedObject(createGroupBtn, &kDHShareAddTextFrameKey, [NSValue valueWithCGRect:createGroupBtn.frame], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!objc_getAssociatedObject(sendBtn, &kDHShareAddTextFrameKey)) {
        objc_setAssociatedObject(sendBtn, &kDHShareAddTextFrameKey, [NSValue valueWithCGRect:sendBtn.frame], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!DHShareHideEnabled()) {
        NSValue *gf = objc_getAssociatedObject(createGroupBtn, &kDHShareAddTextFrameKey);
        NSValue *sf = objc_getAssociatedObject(sendBtn, &kDHShareAddTextFrameKey);
        if (gf) createGroupBtn.frame = [gf CGRectValue];
        if (sf) sendBtn.frame = [sf CGRectValue];
        createGroupBtn.hidden = NO;
        dhShareAddTextLastPair = @"开关已关：已恢复按钮原框";
        return;
    }
    if (!createGroupBtn.superview || !sendBtn.superview) {
        dhShareAddTextLastPair = @"按钮对已找到，但无 superview，等下次布局";
        return;
    }
    UIView *base = DHCommonSuperview(createGroupBtn, sendBtn) ?: overlay;
    CGRect cg = [createGroupBtn.superview convertRect:createGroupBtn.frame toView:base];
    CGRect sg = [sendBtn.superview convertRect:sendBtn.frame toView:base];
    CGFloat left = MIN(CGRectGetMinX(cg), CGRectGetMinX(sg));
    CGFloat right = MAX(CGRectGetMaxX(cg), CGRectGetMaxX(sg));
    CGFloat targetWidth = right - left;
    if (targetWidth <= 0) {
        dhShareAddTextLastPair = @"按钮对已找到，但目标宽<=0（布局未完成），等下次布局";
        return;
    }
    createGroupBtn.hidden = YES;
    CGRect targetInBase = CGRectMake(left, CGRectGetMinY(sg), targetWidth, CGRectGetHeight(sg));
    sendBtn.frame = [base convertRect:targetInBase toView:sendBtn.superview];
    dhShareAddTextHideCount++;
    dhShareAddTextWidenCount++;
    dhShareAddTextLastPair = [NSString stringWithFormat:@"已隐藏建群，分别发送宽=%.0f（目标 %.0f）", sendBtn.frame.size.width, targetWidth];
}

// Dynamic bindings (DYKiller DKShareSelectionHooks.xm pattern):
// the placeholder class names below are bound to the runtime
// Swift classes by %init in %ctor; nothing is %hook'd by a
// literal mangled name.
@interface DHShareAdditionTextView : UIView
@end
@interface DHShareCommentSection : NSObject
- (UIView *)createAdditionTextAndAppendToViewHierarchyWithShareContactList:(id)list;
- (void)shareContactList:(id)list stateDidChangeFromState:(NSUInteger)fromState toState:(NSUInteger)toState;
@end

%group DHShareAddText
%hook DHShareAdditionTextView
- (void)layoutSubviews {
    %orig;
    dhShareAddTextLayoutCount++;
    DHFixShareButtons((UIView *)self);
}
// v1.30 (item b): the class implements didMoveToWindow and
// didMoveToSuperview (41.4.0 method list) — they fire the moment
// the lazily created overlay is added, earlier and more reliably
// than layoutSubviews (which was 0 in the v1.28 report). A
// delayed re-apply covers buttons not laid out yet.
- (void)didMoveToWindow {
    %orig;
    if (!((UIView *)self).window) return;
    dhShareAddTextWindowCount++;
    UIView *overlay = (UIView *)self;
    DHFixShareButtons(overlay);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (overlay.window) DHFixShareButtons(overlay);
    });
}
- (void)didMoveToSuperview {
    %orig;
    if (!((UIView *)self).superview) return;
    dhShareAddTextSuperviewCount++;
    DHFixShareButtons((UIView *)self);
}
%end
%end

%group DHShareSection
%hook DHShareCommentSection
- (UIView *)createAdditionTextAndAppendToViewHierarchyWithShareContactList:(id)list {
    UIView *overlay = %orig;
    dhShareAddTextSectionCount++;
    // v1.30 (item b): do not trust %orig's return value alone —
    // the Swift method may return Void; if it does, %orig's
    // return is garbage/nil and the overlay still exists in the
    // hierarchy. Deep-search when the return is empty.
    if (!overlay) overlay = DHShareAddTextOverlayForSection(self);
    if (overlay) {
        dhShareAddTextSectionOverlayCount++;
        DHFixShareButtons(overlay);
    }
    return overlay;
}
- (void)shareContactList:(id)list stateDidChangeFromState:(NSUInteger)fromState toState:(NSUInteger)toState {
    %orig;
    dhShareAddTextSectionCount++;
    UIView *overlay = DHShareAddTextOverlayForSection(self);
    if (overlay) {
        dhShareAddTextSectionOverlayCount++;
        DHFixShareButtons(overlay);
    } else {
        // v1.30 (item b): the overlay is created lazily AFTER
        // the state change — retry once at 0.5s instead of
        // giving up with 0/3.
        id sectionSelf = self;
        dhShareAddTextRetryCount++;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *retryOverlay = DHShareAddTextOverlayForSection(sectionSelf);
            if (retryOverlay) {
                dhShareAddTextSectionOverlayCount++;
                DHFixShareButtons(retryOverlay);
            }
        });
    }
}
%end
%end

static NSInteger DHZoneForPoint(CGPoint point, CGSize size) {
    CGFloat midX = size.width / 2;
    CGFloat midY = size.height / 2;
    if (point.x < midX && point.y < midY) return 1;
    if (point.x >= midX && point.y < midY) return 2;
    if (point.x < midX && point.y >= midY) return 3;
    return 4;
}

// v1.6: last-10 gesture event ring (trigger / gate / dedupe /
// execute, four levels). The old code kept one "last blocked"
// string and one probe string, both overwritten by the next tap.
static void DHRecordGestureEvent(NSString *event) {
    if (!event.length) return;
    if (!dhGestureEvents) dhGestureEvents = [NSMutableArray array];
    NSString *ts = [NSString stringWithFormat:@"%.1f", [[NSDate date] timeIntervalSince1970] - dhStartupTime];
    [dhGestureEvents addObject:[NSString stringWithFormat:@"[+%@s] %@", ts, event]];
    while (dhGestureEvents.count > 10) [dhGestureEvents removeObjectAtIndex:0];
}

// v1.6: only the hit view itself or its DIRECT UIControl parent
// blocks. The old code walked every ancestor, so a button's
// container (or a full-screen gesture container that happens to be
// a UIControl) blocked taps on empty space. The nearest UIControl
// ancestor's class is recorded for the whitelist.
static BOOL DHPointHitsControl(UIView *view, CGPoint point) {
    UIView *hit = [view hitTest:point withEvent:nil];
    dhGestureLastHitControl = nil;
    if ([hit isKindOfClass:[UIControl class]]) {
        dhGestureLastHitControl = [NSStringFromClass([hit class]) copy];
        return YES;
    }
    UIView *parent = hit.superview;
    if ([parent isKindOfClass:[UIControl class]]) {
        dhGestureLastHitControl = [NSStringFromClass([parent class]) copy];
        return YES;
    }
    UIView *v = hit;
    while (v && v != view) {
        if ([v isKindOfClass:[UIControl class]]) {
            dhGestureLastHitControl = [NSString stringWithFormat:@"远祖:%@", NSStringFromClass([v class])];
            break;
        }
        v = v.superview;
    }
    return NO;
}

static NSString *dhPanelShowingSource = nil;

// v1.6: three routes, each recorded. (a) dhCommentPanelVisible —
// the plugin's own panel state, previously ignored here. (b)
// isCommentPanelShowing on BOTH feed VCs. (c) exact panel class
// names (no more containsString: on any VC). Close-animation grace:
// if the panel closed <0.35s ago and both isCommentPanelShowing
// routes already say NO, the top-VC match is treated as animation
// tail and does NOT block.
static BOOL DHPanelShowing(void) {
    dhPanelShowingSource = nil;
    UIViewController *top = DHTopViewController();
    NSString *name = NSStringFromClass([top class]);
    BOOL byClass = [name isEqualToString:@"_TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController"] ||
        [name isEqualToString:@"AWECommentContainerViewController"] ||
        [name isEqualToString:@"_TtC28AWECommentPanelListSwiftImpl21CommentViewController"] ||
        [name isEqualToString:@"AWESharePanelViewController"] ||
        [name isEqualToString:@"AWESharePanelContainerViewController"] ||
        [name isEqualToString:@"AWEIMShareContactListViewController"] ||
        [name isEqualToString:@"AWEIMHalfScreenContainerViewController"] ||
        [name hasPrefix:@"_TtC28AWECommentPanelListSwiftImpl"] ||
        [name hasPrefix:@"_TtC33AWECommentPanel"];
    BOOL feedTableShowing = NO, feedRootShowing = NO;
    id feedTable = DHFindViewControllerNamed(@"AWEFeedTableViewController");
    if (feedTable && [feedTable respondsToSelector:@selector(isCommentPanelShowing)]) {
        @try {
            BOOL (*msgSendBOOL)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
            feedTableShowing = msgSendBOOL(feedTable, @selector(isCommentPanelShowing));
        } @catch (NSException *e) {}
    }
    id feedRoot = DHFindViewControllerNamed(@"AWEFeedRootViewController");
    if (feedRoot && [feedRoot respondsToSelector:@selector(isCommentPanelShowing)]) {
        @try {
            BOOL (*msgSendBOOL2)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
            feedRootShowing = msgSendBOOL2(feedRoot, @selector(isCommentPanelShowing));
        } @catch (NSException *e) {}
    }
    if (dhCommentPanelVisible) {
        // v1.16 (item 4): stale-flag safety — if the flag is YES but
        // neither feed reports a panel showing and the top VC is a
        // feed VC (not a panel class), the flag is stale (e.g.
        // viewWillDisappear never fired) — clear it and don't block.
        if (!feedTableShowing && !feedRootShowing && !byClass) {
            dhCommentPanelVisible = NO;
            dhPanelShowingSource = @"dhCommentPanelVisible 已过期，已清除";
        } else {
            dhPanelShowingSource = @"dhCommentPanelVisible";
            return YES;
        }
    }
    if (feedTableShowing) { dhPanelShowingSource = @"FeedTable.isCommentPanelShowing"; return YES; }
    if (feedRootShowing) { dhPanelShowingSource = @"FeedRoot.isCommentPanelShowing"; return YES; }
    if (byClass) {
        NSTimeInterval sinceClose = [[NSDate date] timeIntervalSince1970] - dhCommentPanelClosedAt;
        if (dhCommentPanelClosedAt > 0 && sinceClose < 0.35) {
            dhPanelShowingSource = @"顶层类名（关面板动画尾巴，已宽限放行）";
            return NO;
        }
        dhPanelShowingSource = [NSString stringWithFormat:@"顶层类名=%@", name];
        return YES;
    }
    return NO;
}

// v1.6: resolve the current aweme. The old code read
// interactionView.model only; the long-press entries pass the top
// VC's plain container view (no model), so aweme was nil. The
// interactor's model is the reliable source (captured in init /
// setupContext); the play-interaction VC is the last fallback.
// Stale guard: if the interactor model and the VC model exist but
// disagree (different shareURL), the interactor is stale and the VC
// model wins; the disagreement is recorded for diagnosis.
// v1.8: sniff the real format of a downloaded file from its magic
// bytes. Douyin sticker/image URLs often carry no usable extension
// (or a ".image" placeholder), so the URL suffix cannot be trusted
// — a GIF saved as ".jpg" comes out a static image. Returns one of
// gif / webp / png / jpg / heic / avif, or nil when unrecognised.
static NSString *DHFileFormatAtPath(NSString *path) {
    if (!path.length) return nil;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return nil;
    // v1.38: 64 bytes, not 16 — the compatible-brand list of an
    // animated HEIF (msf1/hevc/...) lives past byte 16.
    NSData *head = [fh readDataOfLength:64];
    [fh closeFile];
    if (head.length < 4) return nil;
    return DHFileFormatForBytes((const unsigned char *)head.bytes, head.length);
}

// v1.8: the AWEPlayInteractionViewController that owns the view a
// gesture landed on, found by walking the responder chain. This is
// the CURRENT video's controller — unlike DHFindViewControllerNamed,
// which returns the first match in the whole window tree and can
// hand back an old video's controller.
static id DHCurrentPlayInteractionVC(UIView *fromView) {
    UIResponder *r = (UIResponder *)fromView;
    Class picCls = NSClassFromString(@"AWEPlayInteractionViewController");
    while (r) {
        // v1.10: isKindOfClass, not exact class-name equality — the
        // live controller is usually a SUBCLASS (e.g. the feed base
        // VC), and the exact match missed it, so the fallback
        // DHFindViewControllerNamed returned the FIRST interaction
        // VC in the window tree — often the NEXT preloaded video's.
        if ((picCls && [r isKindOfClass:picCls]) ||
            [NSStringFromClass([r class]) isEqualToString:@"AWEAwemeBaseViewController"]) return r;
        r = r.nextResponder;
    }
    return DHFindViewControllerNamed(@"AWEPlayInteractionViewController");
}

// v1.10: the interaction VC that owns a gesture source object.
// For the speed/panel controllers (plain NSObject controllers, one
// instance per preloaded cell) the owning VC is reached through
// the controller's own long-press gesture view — that view belongs
// to the cell whose recognizer actually fired, so it can never be
// a neighbour cell. A plain UIView/UIViewController source walks
// its own responder chain. Returns nil when nothing is found.
static id DHInteractionVCFromObject(id obj) {
    if (!obj) return nil;
    UIView *startView = nil;
    if ([obj isKindOfClass:[UIView class]]) startView = (UIView *)obj;
    else if ([obj isKindOfClass:[UIViewController class]]) startView = [(UIViewController *)obj view];
    if (startView) return DHCurrentPlayInteractionVC(startView);
    for (NSString *key in @[@"longPressFastSpeedGesture", @"realGesture", @"dislikeGesture"]) {
        id gr = DHValueForKeySafe(obj, key);
        if ([gr isKindOfClass:[UIGestureRecognizer class]]) {
            UIView *gv = [(UIGestureRecognizer *)gr view];
            if (gv) {
                id vc = DHCurrentPlayInteractionVC(gv);
                if (vc) return vc;
            }
        }
    }
    return nil;
}

// v1.8: short identity of an aweme for probes (awemeId, fallbacks).
static NSString *DHAwemeID(id aweme) {
    for (NSString *key in @[@"awemeId", @"awemeID", @"aid", @"id"]) {
        id v = DHValueForKeySafe(aweme, key);
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) return v;
        if ([v isKindOfClass:[NSNumber class]]) return [(NSNumber *)v stringValue];
    }
    NSString *url = DHValueForKeySafe(aweme, @"shareURL");
    if ([url isKindOfClass:[NSString class]] && url.length > 20) return [url substringFromIndex:url.length - 20];
    return @"?";
}

// v1.9: read an aweme model off any object — awemeModel first
// (DYYY reads [playInteractionVC awemeModel]), then model,
// currentAweme, then the _awemeModel ivar. Only an AWEAwemeModel
// counts (a view model or feed model named "model" must never
// pass as the current video — that is how the old code could
// return a wrong object whose video AND album were both nil).
static id DHValueForAwemeModel(id obj) {
    if (!obj) return nil;
    Class awemeCls = NSClassFromString(@"AWEAwemeModel");
    for (NSString *key in @[@"awemeModel", @"model", @"currentAweme"]) {
        id v = DHValueForKeySafe(obj, key);
        if (v && (!awemeCls || [v isKindOfClass:awemeCls])) return v;
    }
    id v = DHIvarValue(obj, "_awemeModel");
    if (v && (!awemeCls || [v isKindOfClass:awemeCls])) return v;
    return nil;
}

// v1.9: an aweme is usable for download only if it has a video
// address (any of h264/play/download) or a non-empty image list.
// A candidate with neither is NOT the current video — reject it.
static BOOL DHValidateAweme(id aweme) {
    if (!aweme) return NO;
    id video = DHValueForKeySafe(aweme, @"video");
    if (video) {
        if (DHOriginURLString(DHValueForKeySafe(video, @"h264URL")).length) return YES;
        if (DHOriginURLString(DHValueForKeySafe(video, @"playURL")).length) return YES;
        if (DHOriginURLString(DHValueForKeySafe(video, @"downloadURL")).length) return YES;
    }
    NSArray *album = DHAlbumImagesOfAweme(aweme);
    if (album.count) return YES;
    return NO;
}

// v1.9: resolve probe — the RAW values of the accepted (or
// rejected) aweme, so the diagnosis can be checked against the
// video actually on screen (author / type / video / URL lists /
// image lists / currentImageIndex).
static NSString *DHDownloadResolveProbe(id aweme, NSString *source) {
    if (!aweme) {
        dhDownloadResolveProbe = [NSString stringWithFormat:@"来源=%@ aweme=nil（各来源都空或都未通过校验）", source ?: @"?"];
        return dhDownloadResolveProbe;
    }
    id video = DHValueForKeySafe(aweme, @"video");
    id author = DHValueForKeySafe(aweme, @"author");
    NSString *nick = DHValueForKeySafe(author, @"nickname");
    if (![nick isKindOfClass:[NSString class]]) nick = @"?";
    id h264 = DHValueForKeySafe(video, @"h264URL");
    id play = DHValueForKeySafe(video, @"playURL");
    id dl = DHValueForKeySafe(video, @"downloadURL");
    NSArray *strictAlbum = DHStrictAlbumImagesOfAweme(aweme);
    NSString *imgURL1 = @"-";
    if (strictAlbum.count) {
        NSString *u = DHAlbumImageURLString(strictAlbum[0]);
        if (u.length) imgURL1 = [u substringToIndex:MIN(40, u.length)];
    }
    dhDownloadResolveProbe = [NSString stringWithFormat:@"来源=%@ awemeId=%@ 作者=%@ awemeType=%@ video=%@ h264=%ld play=%ld download=%ld albumImages=%ld images=%ld album=%ld imageList=%ld strictAlbum=%ld 图1=%@ currentImageIndex=%@ 已校验=%@",
        source ?: @"?",
        DHAwemeID(aweme), nick,
        DHValueForKeySafe(aweme, @"awemeType") ?: @"?",
        video ? @"有" : @"nil",
        (long)DHArrayCount(DHValueForKeySafe(h264, @"originURLList")),
        (long)DHArrayCount(DHValueForKeySafe(play, @"originURLList")),
        (long)DHArrayCount(DHValueForKeySafe(dl, @"originURLList")),
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"albumImages")),
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"images")),
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"album")),
        (long)DHArrayCount(DHValueForKeySafe(aweme, @"imageList")),
        (long)strictAlbum.count, imgURL1,
        DHValueForKeySafe(aweme, @"currentImageIndex") ?: @"?",
        DHValidateAweme(aweme) ? @"是" : @"否"];
    return dhDownloadResolveProbe;
}

static id DHCurrentAwemeFromSource(id sourceObj, UIView *interactionView) {
    // v1.10 REBUILD of the resolution order. v1.9 trusted
    // DHCurrentPlayInteractionVC, but that helper matched the class
    // name EXACTLY — the live controller is a subclass, so the match
    // missed and the DHFindViewControllerNamed fallback returned the
    // FIRST interaction VC in the window tree, i.e. a preloaded
    // neighbour cell. On a video post the neighbour is usually the
    // current video by luck (video download "worked"); on an album
    // post the album cell has no interaction VC of its own, so the
    // neighbour video's aweme was returned — "保存当前图片" then
    // either downloaded that NEXT video (video-first order) or,
    // when the neighbour was stale, said "这条不是图文". The hook's
    // own self is now source 0 (the double-tap hook's self IS the
    // current base VC; the speed/panel hooks' self IS the firing
    // cell's controller), the gesture view's responder chain is
    // source 1, and the window-wide finder is NEVER a source any
    // more. Every candidate is validated (has a video URL or an
    // album); a candidate with neither is rejected.
    NSMutableArray *tried = [NSMutableArray array];
    id cand = DHValueForAwemeModel(sourceObj);
    if (cand) {
        if (DHValidateAweme(cand)) {
            dhAwemeSourceProbe = @"⓪ hook self（已校验）";
            DHDownloadResolveProbe(cand, dhAwemeSourceProbe);
            return cand;
        }
        [tried addObject:@"⓪hook self（无视频地址、无图片，已拒）"];
    } else if (sourceObj) {
        [tried addObject:@"⓪hook self（空）"];
    }
    id vc = DHInteractionVCFromObject(sourceObj);
    if (!vc) vc = DHCurrentPlayInteractionVC(interactionView);
    cand = DHValueForAwemeModel(vc);
    if (cand) {
        if (DHValidateAweme(cand)) {
            dhAwemeSourceProbe = @"① 手势链VC（已校验）";
            DHDownloadResolveProbe(cand, dhAwemeSourceProbe);
            return cand;
        }
        [tried addObject:@"①手势链VC（无视频地址、无图片，已拒）"];
    } else {
        [tried addObject:@"①手势链VC（空）"];
    }
    cand = DHValueForAwemeModel(dhInteractor);
    if (cand) {
        if (DHValidateAweme(cand)) {
            dhAwemeSourceProbe = @"② interactor（已校验）";
            DHDownloadResolveProbe(cand, dhAwemeSourceProbe);
            return cand;
        }
        [tried addObject:@"②interactor（无视频地址、无图片，已拒）"];
    } else {
        [tried addObject:@"②interactor（空）"];
    }
    // Nothing validated: return the first non-nil candidate anyway
    // so the caller can report ONE precise reason, but mark it
    // rejected — the download branches must not guess from it.
    id first = DHValueForAwemeModel(sourceObj);
    if (!first) first = DHValueForAwemeModel(vc);
    if (!first) first = DHValueForAwemeModel(dhInteractor);
    dhAwemeSourceProbe = [NSString stringWithFormat:@"全未通过校验：%@（interactor=%@ VC=%@）",
        [tried componentsJoinedByString:@"；"], dhInteractor ? @"有" : @"nil", vc ? @"有" : @"否"];
    DHDownloadResolveProbe(first, dhAwemeSourceProbe);
    return first;
}

// v1.7 (G): 0.8s after a gesture opens the share panel, record
// whether the contact avatar bar is actually on screen
// (ShareContactListView / collectionView in the key window).
// v1.8: how the gesture opened the share panel (simulated tap /
// showSharePanel / transfer / onShareButtonTapped), kept so the
// 0.8s avatar-bar probe can include it instead of overwriting it.
static NSString *dhShareOpenMethod = nil;

static void DHRecordShareOpenProbe(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = DHKeyWindow();
        NSInteger contactViews = 0, contactHidden = 0;
        NSInteger collectionViews = 0, collectionHidden = 0;
        if (win) {
            DHCountViewsWithNameSubstring(win, @"ShareContactListView", &contactViews, &contactHidden, nil);
            DHCountViewsWithNameSubstring(win, @"UICollectionView", &collectionViews, &collectionHidden, nil);
        }
        dhShareOpenProbe = [NSString stringWithFormat:@"手势打开分享 方式=%@ 0.8s后头像栏 ShareContactListView=%ld个（隐藏%ld个） collectionView=%ld个（隐藏%ld个）",
            dhShareOpenMethod ?: @"?",
            (long)contactViews, (long)contactHidden, (long)collectionViews, (long)collectionHidden];
    });
}

// v1.8: collect views whose class name contains a substring.
static void DHCollectViewsWithNameSubstring(UIView *root, NSString *sub, NSMutableArray *out) {
    if (!root || !sub || !out) return;
    if ([NSStringFromClass([root class]) containsString:sub]) [out addObject:root];
    for (UIView *v in root.subviews) DHCollectViewsWithNameSubstring(v, sub, out);
}

// v1.8: simulate tapping the share button below the favorite button.
// The share element lives in the current interaction VC's right
// column (class name contains "Share"); a real tap on it invokes
// its viewModel's onShareButtonTapped: with the button view itself,
// so invoking that handler with the button is the same call.
// Second try: a right-column UIControl whose action mentions
// "Share". Returns YES only if a tap was actually dispatched.
static BOOL DHOpenShareBySimulatedTap(UIView *interactionView, id aweme) {
    (void)aweme;
    id vc = DHCurrentPlayInteractionVC(interactionView);
    if (!vc || ![vc isKindOfClass:[UIViewController class]]) {
        dhShareOpenMethod = @"模拟点击失败：找不到当前播放页控制器";
        return NO;
    }
    UIView *root = [(UIViewController *)vc view];
    if (!root) {
        dhShareOpenMethod = @"模拟点击失败：播放页无 view";
        return NO;
    }
    CGFloat w = root.bounds.size.width;
    NSMutableArray *shareViews = [NSMutableArray array];
    DHCollectViewsWithNameSubstring(root, @"Share", shareViews);
    for (UIView *cand in shareViews) {
        CGPoint c = [cand.superview convertPoint:cand.center toView:root];
        if (c.x < w * 0.6) continue; // right column only (below favorite)
        id vm = DHValueForKeySafe(cand, @"viewModel");
        if (!vm) vm = DHIvarValue(cand, "viewModel");
        if (vm && [vm respondsToSelector:@selector(onShareButtonTapped:)]) {
            @try {
                [vm onShareButtonTapped:cand];
                dhShareOpenMethod = [NSString stringWithFormat:@"模拟点击分享按钮 %@（viewModel onShareButtonTapped:）", NSStringFromClass([cand class])];
                return YES;
            } @catch (NSException *e) {}
        }
        if (vm && [vm respondsToSelector:@selector(p_showSharePanelWithEnterMethod:shareButton:)]) {
            @try {
                [vm p_showSharePanelWithEnterMethod:@"click" shareButton:cand];
                dhShareOpenMethod = [NSString stringWithFormat:@"模拟点击分享按钮 %@（p_showSharePanelWithEnterMethod:）", NSStringFromClass([cand class])];
                return YES;
            } @catch (NSException *e) {}
        }
        if ([cand isKindOfClass:[UIControl class]]) {
            @try {
                [(UIControl *)cand sendActionsForControlEvents:UIControlEventTouchUpInside];
                dhShareOpenMethod = [NSString stringWithFormat:@"模拟点击分享按钮 %@（sendActions）", NSStringFromClass([cand class])];
                return YES;
            } @catch (NSException *e) {}
        }
    }
    // Second try: any right-column UIControl whose action mentions Share.
    NSMutableArray *controls = [NSMutableArray array];
    DHFindViewsOfClass(root, [UIControl class], controls);
    NSMutableArray *right = [NSMutableArray array];
    for (UIControl *ctl in controls) {
        CGPoint c = [ctl.superview convertPoint:ctl.center toView:root];
        if (c.x > w * 0.7) [right addObject:ctl];
    }
    [right sortUsingComparator:^NSComparisonResult(id aObj, id bObj) {
        UIControl *a = (UIControl *)aObj;
        UIControl *b = (UIControl *)bObj;
        CGFloat ya = [a.superview convertPoint:a.center toView:root].y;
        CGFloat yb = [b.superview convertPoint:b.center toView:root].y;
        return ya < yb ? NSOrderedAscending : (ya > yb ? NSOrderedDescending : NSOrderedSame);
    }];
    for (UIControl *ctl in right) {
        for (id target in ctl.allTargets) {
            NSArray *actions = [ctl actionsForTarget:target forControlEvent:UIControlEventTouchUpInside];
            for (NSString *sel in actions) {
                if ([[sel lowercaseString] containsString:@"share"]) {
                    @try {
                        [ctl sendActionsForControlEvents:UIControlEventTouchUpInside];
                        dhShareOpenMethod = [NSString stringWithFormat:@"模拟点击右栏分享按钮 %@（action %@）", NSStringFromClass([ctl class]), sel];
                        return YES;
                    } @catch (NSException *e) {}
                }
            }
        }
    }
    dhShareOpenMethod = @"模拟点击失败：右栏未找到分享按钮";
    return NO;
}

// v1.28 (item 1): v1.27's finder is deleted (see below).

// v1.17 (item 2): is the comment panel really on screen right now?
// Walks the presented chain from the key window for the comment
// container (or the inner VC), and accepts the panel-visible flag
// as a second signal.
static BOOL DHCommentPanelVisibleNow(void) {
    if (dhCommentPanelVisible) return YES;
    UIViewController *vc = DHKeyWindow().rootViewController;
    NSInteger hops = 0;
    while (vc && hops++ < 12) {
        NSString *name = NSStringFromClass([vc class]);
        if ([name containsString:@"AWECommentContainerViewController"] ||
            [name containsString:@"CommentContainerInnerViewController"]) return YES;
        for (UIViewController *child in vc.childViewControllers) {
            NSString *cn = NSStringFromClass([child class]);
            if ([cn containsString:@"AWECommentContainerViewController"] ||
                [cn containsString:@"CommentContainerInnerViewController"]) return YES;
        }
        vc = vc.presentedViewController;
    }
    return NO;
}

// v1.30 (black cover): re-added from v1.25 — the v1.26 revert to
// the v1.24 baseline dropped it (v1.24 never had it). When the
// comment panel opens, the HUD top black cover (exact-UIView,
// opaque, black, full-width, safe-area-high at the HUD top)
// reads as a black band above the video; hide it on open,
// restore on close. Only the video layout is untouched — the
// cover view alone is hidden. The comment key is separate from
// fullscreen's key so the two hiders never fight.
static BOOL DHColorIsOpaqueBlack(UIColor *color) {
    if (![color isKindOfClass:[UIColor class]]) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return NO;
    return a >= 0.95 && r < 0.08 && g < 0.08 && b < 0.08;
}
static char kDHCommentBlackCoverHiddenKey;
static UIView *DHFindHUDStatusBarCover(UIView *hudView) {
    if (!hudView) return nil;
    UIWindow *win = hudView.window ?: DHKeyWindow();
    CGFloat safeTop = win ? win.safeAreaInsets.top : hudView.safeAreaInsets.top;
    CGFloat width = CGRectGetWidth(hudView.bounds);
    if (safeTop <= 1.0 || width <= 0) return nil;
    for (UIView *view in hudView.subviews) {
        if (object_getClass(view) != [UIView class]) continue;
        if (!view.opaque || view.hidden) continue;
        CGRect f = view.frame;
        if (fabs(CGRectGetMinX(f)) > 1.0 || fabs(CGRectGetMinY(f)) > 1.0 ||
            fabs(CGRectGetWidth(f) - width) > 1.0 || fabs(CGRectGetHeight(f) - safeTop) > 2.0) continue;
        if (DHColorIsOpaqueBlack(view.backgroundColor)) return view;
    }
    return nil;
}
static BOOL DHViewIsOwnedHUDCover(UIView *v);
static BOOL dhCoverRestoring = NO;   // v1.66: lets restore un-hide past the setHidden: guard
static void DHCommentBlackCoverRestore(void) {
    dhCoverRestoring = YES;
    @try {
    id ivc = DHCurrentPlayInteractionVC(DHKeyWindow());
    UIView *hudView = [ivc isKindOfClass:[UIViewController class]] ? [(UIViewController *)ivc view] : nil;
    if (!hudView) { dhBlackBlockLastHiddenCover = nil; return; }
    for (UIView *view in hudView.subviews) {
        if (!objc_getAssociatedObject(view, &kDHCommentBlackCoverHiddenKey)) continue;
        if (DHViewIsOwnedHUDCover(view)) continue;   // v1.67: the HUD cover stays hidden
        view.hidden = NO;
        objc_setAssociatedObject(view, &kDHCommentBlackCoverHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        dhBlackBlockRestoredCount++;
    }
    } @catch (NSException *e) {}
    dhCoverRestoring = NO;
    dhBlackBlockLastHiddenCover = nil;
}
// v1.31 (black cover, continuous): hide one found cover, counting
// re-appearances. A cover that is a different instance than the
// last one hidden (or the same instance visible again after being
// hidden) means the black band came back while the panel was open.
static BOOL DHBlackCoverHideFound(UIView *cover, BOOL countAsFlash) {
    if (!cover || cover.hidden) return NO;
    if (dhBlackBlockLastHiddenCover) dhBlackBlockReappearedCount++;
    if (countAsFlash) dhBlackBlockFlashCount++;
    // v1.39 (item 1): first-hide latency for this panel open.
    if (!dhBlackBlockFirstHideRecordedThisOpen && dhBlackBlockOpenStartedAt > 0) {
        NSTimeInterval ms = ([[NSDate date] timeIntervalSince1970] - dhBlackBlockOpenStartedAt) * 1000.0;
        dhBlackBlockFirstHideDesc = [NSString stringWithFormat:@"%ldms", (long)llround(ms)];
        dhBlackBlockFirstHideRecordedThisOpen = YES;
    }
    cover.hidden = YES;
    objc_setAssociatedObject(cover, &kDHCommentBlackCoverHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dhBlackBlockHiddenCount++;
    dhBlackBlockLastHiddenCover = cover;
    dhBlackBlockHiddenCoverDesc = [NSString stringWithFormat:@"%@ (%.0f,%.0f %.0fx%.0f) %p",
        NSStringFromClass([cover class]), CGRectGetMinX(cover.frame), CGRectGetMinY(cover.frame),
        CGRectGetWidth(cover.frame), CGRectGetHeight(cover.frame), cover];
    return YES;
}

// v1.66: first comment open per video still flashed the cover: on a
// video's first open Douyin builds the cover BEFORE the list VC's
// viewWillAppear (so the panel flag was still NO when it entered the
// window), and gives it its frame / black colour only after adding
// it, so the didMoveToWindow check saw a zero-size clear view. The
// gate now opens as soon as the comment container lays out on
// screen, and the cover is re-checked when its frame, colour or
// hidden state changes - before it is ever drawn.
static NSTimeInterval dhCommentOpenIntentAt = 0;
static NSTimeInterval dhCommentPanelClosedAtForCover = 0;
static BOOL DHCommentCoverGateOpen(void) {
    if (dhCommentPanelVisible) return YES;
    if (dhCommentOpenIntentAt <= 0 || dhCommentOpenIntentAt < dhCommentPanelClosedAtForCover) return NO;
    return [[NSDate date] timeIntervalSince1970] - dhCommentOpenIntentAt < 2.0;
}
static void DHNoteCommentOpenIntent(void) {
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - dhCommentPanelClosedAtForCover < 1.0) return;   // closing animation, not an open
    if (!dhCommentPanelVisible && now - dhCommentOpenIntentAt > 2.0) {
        dhBlackBlockOpenStartedAt = now;
        dhBlackBlockFirstHideDesc = nil;
        dhBlackBlockFirstHideRecordedThisOpen = NO;
    }
    dhCommentOpenIntentAt = now;
}
// Same shape test as DHFindTopmostHUDStatusBarCover, minus the alpha
// filter (the cover may be fading in) - plain UIView, opaque black,
// full width, status-bar height, at the window's top.
static BOOL DHViewIsHUDTopCover(UIView *v) {
    if (object_getClass(v) != [UIView class]) return NO;
    if (!v.window) return NO;
    if (!DHColorIsOpaqueBlack(v.backgroundColor)) return NO;
    UIWindow *win = v.window;
    CGFloat safeTop = win.safeAreaInsets.top;
    CGFloat width = CGRectGetWidth(win.bounds);
    if (safeTop <= 1.0 || width <= 0) return NO;
    CGRect f = [v convertRect:v.bounds toView:win];
    return !(fabs(CGRectGetMinX(f)) > 1.0 || fabs(CGRectGetMinY(f)) > 1.0 ||
             fabs(CGRectGetWidth(f) - width) > 1.0 || fabs(CGRectGetHeight(f) - safeTop) > 2.0);
}
// v1.67: v1.66 still flashed on a video's first open. The cover is
// owned by THAT video's AWEPlayInteractionViewController (one per
// cell), and it can be built and shown before any comment VC exists,
// so a time gate keyed on the panel is always a frame late. The
// cover is now recognised by its owner instead - a plain black
// status-bar-height strip that is a direct subview of a play-
// interaction VC's view - and kept hidden at all times, gate or not.
static Class DHPlayInteractionVCClass(void) {
    static Class c = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = NSClassFromString(@"AWEPlayInteractionViewController"); });
    return c;
}
static BOOL DHViewIsOwnedHUDCover(UIView *v) {
    if (object_getClass(v) != [UIView class]) return NO;
    UIView *sup = v.superview;
    Class pc = DHPlayInteractionVCClass();
    if (!sup || !pc || ![sup.nextResponder isKindOfClass:pc]) return NO;
    if (!DHColorIsOpaqueBlack(v.backgroundColor)) return NO;
    UIWindow *kw = v.window ?: DHKeyWindow();
    CGFloat safeTop = kw.safeAreaInsets.top;
    CGFloat width = CGRectGetWidth(sup.bounds);
    if (safeTop <= 1.0 || width <= 0) return NO;
    CGRect f = v.frame;
    return fabs(CGRectGetMinX(f)) <= 1.0 && fabs(CGRectGetMinY(f)) <= 1.0 &&
           fabs(CGRectGetWidth(f) - width) <= 1.0 && fabs(CGRectGetHeight(f) - safeTop) <= 2.0;
}
static void DHHideIfHUDTopCover(UIView *v) {
    if (v.hidden) return;
    if (DHViewIsOwnedHUDCover(v)) { DHBlackCoverHideFound(v, NO); return; }
    if (!DHCommentCoverGateOpen()) return;
    if (!DHViewIsHUDTopCover(v)) return;
    DHBlackCoverHideFound(v, NO);
}

// v1.31: find the topmost actually-visible HUD status-bar cover in
// the whole window, not just the first match under the HUD view.
// A hit-test at the top-center point tells which black view is
// really on top; the old hudView-subview scan is the fallback.
static UIView *DHFindTopmostHUDStatusBarCover(UIWindow *win, UIView *hudView) {
    if (!win) return nil;
    CGFloat safeTop = win.safeAreaInsets.top;
    CGFloat width = CGRectGetWidth(win.bounds);
    if (safeTop <= 1.0 || width <= 0) return nil;
    NSMutableArray *allViews = [NSMutableArray array];
    DHFindViewsOfClass(win, [UIView class], allViews);
    NSMutableArray *cands = [NSMutableArray array];
    for (UIView *v in allViews) {
        if (object_getClass(v) != [UIView class]) continue;
        if (v.hidden || v.alpha < 0.9 || !v.window) continue;
        if (!DHColorIsOpaqueBlack(v.backgroundColor)) continue;
        CGRect wf = [v convertRect:v.bounds toView:win];
        if (fabs(CGRectGetMinX(wf)) > 1.0 || fabs(CGRectGetMinY(wf)) > 1.0 ||
            fabs(CGRectGetWidth(wf) - width) > 1.0 || fabs(CGRectGetHeight(wf) - safeTop) > 2.0) continue;
        [cands addObject:v];
    }
    if (cands.count) {
        UIView *hit = [win hitTest:CGPointMake(width / 2, safeTop / 2) withEvent:nil];
        for (UIView *up = hit; up; up = up.superview) {
            if ([cands containsObject:up]) return up;
        }
        return cands.lastObject;
    }
    return DHFindHUDStatusBarCover(hudView);
}

// v1.31: one light re-check — hide the cover again if it (re-)appeared.
// v1.39: fromLoop=YES counts the hide as a flash (the cover was on
// screen until this delayed check); immediate open sweeps pass NO.
static void DHBlackCoverSweep(BOOL fromLoop) {
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    id ivc = DHCurrentPlayInteractionVC(win);
    UIView *hudView = [ivc isKindOfClass:[UIViewController class]] ? [(UIViewController *)ivc view] : nil;
    UIView *cover = DHFindTopmostHUDStatusBarCover(win, hudView);
    if (cover) DHBlackCoverHideFound(cover, fromLoop);
}

// v1.31: re-check every 0.5s while the comment panel is open; the
// loop stops itself as soon as the panel closes.
static void DHBlackCoverSweepLoop(void) {
    if (!dhCommentPanelVisible) return;
    DHBlackCoverSweep(YES);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHBlackCoverSweepLoop();
    });
}

static void DHProbeCommentTopBlackBlock(void) {
    UIWindow *win = DHKeyWindow();
    if (!win) { dhCommentBlackBlockProbe = @"黑块探查：无 keyWindow"; return; }
    UIViewController *panelVC = nil;
    NSMutableArray *stack = [NSMutableArray array];
    if (win.rootViewController) [stack addObject:win.rootViewController];
    while (stack.count && !panelVC) {
        UIViewController *vc = stack.lastObject;
        [stack removeLastObject];
        NSString *name = NSStringFromClass([vc class]);
        if ([name containsString:@"AWECommentContainerViewController"] ||
            [name containsString:@"CommentContainerInnerViewController"]) { panelVC = vc; break; }
        for (UIViewController *child in vc.childViewControllers) [stack addObject:child];
        if (vc.presentedViewController) [stack addObject:vc.presentedViewController];
    }
    UIView *panel = [panelVC isKindOfClass:[UIViewController class]] ? [(UIViewController *)panelVC view] : nil;
    if (!panel) { dhCommentBlackBlockProbe = @"黑块探查：0.5秒后面板已不在（可能已关闭）"; return; }
    CGRect panelFrame = [panel convertRect:panel.bounds toView:win];
    CGFloat panelTop = CGRectGetMinY(panelFrame);
    CGFloat safeTop = win.safeAreaInsets.top;
    id ivc = DHCurrentPlayInteractionVC(win);
    UIView *hudView = [ivc isKindOfClass:[UIViewController class]] ? [(UIViewController *)ivc view] : nil;
    UIView *cover = DHFindTopmostHUDStatusBarCover(win, hudView);
    if (cover) DHBlackCoverHideFound(cover, YES);
    NSString *coverInfo = cover ? [NSString stringWithFormat:@"HUD顶栏黑盖存在%@（高%.0f）", cover.hidden ? @"（已隐藏）" : @"（可见！）", CGRectGetHeight(cover.frame)] : @"HUD顶栏黑盖无";
    CGRect band = CGRectMake(0, panelTop - 140, CGRectGetWidth(win.bounds), 148);
    NSMutableArray *cands = [NSMutableArray array];
    NSMutableArray *allViews = [NSMutableArray array];
    DHFindViewsOfClass(win, [UIView class], allViews);
    for (UIView *v in allViews) {
        if (v.hidden || v.alpha < 0.9) continue;
        if (!DHColorIsOpaqueBlack(v.backgroundColor)) continue;
        CGRect wf = [v convertRect:v.bounds toView:win];
        if (!CGRectIntersectsRect(wf, band)) continue;
        NSString *kind = nil;
        if (v == dhSortButtonContainer || v == dhSortPanelView || v == dhSortPanelMask || v == dhSortPanelTriangle) kind = @"我们的排序UI";
        else if (object_getClass(v) == [UIView class] && fabs(CGRectGetMinY(wf)) < 5 && fabs(CGRectGetHeight(wf) - safeTop) <= 2.0) kind = @"HUD顶栏黑盖";
        else {
            NSString *cn = NSStringFromClass([v class]);
            NSString *lower = [cn lowercaseString];
            if ([lower containsString:@"playerbackground"] || [lower containsString:@"gradient"]) kind = @"播放器背景";
            else kind = cn;
        }
        [cands addObject:[NSString stringWithFormat:@"%@ %@ (%.0f,%.0f %.0fx%.0f)", kind, NSStringFromClass([v class]), CGRectGetMinX(wf), CGRectGetMinY(wf), CGRectGetWidth(wf), CGRectGetHeight(wf)]];
        if (cands.count >= 6) break;
    }
    dhBlackBlockLastOpenCandidates = cands.count;
    UIView *hitView = [win hitTest:CGPointMake(CGRectGetWidth(win.bounds) / 2, safeTop / 2) withEvent:nil];
    dhCommentBlackBlockProbe = [NSString stringWithFormat:@"面板顶y=%.0f %@；黑块候选%ld个：%@；最上层=%@",
        panelTop, coverInfo, (long)cands.count,
        cands.count ? [cands componentsJoinedByString:@"；"] : @"无",
        hitView ? NSStringFromClass([hitView class]) : @"（无）"];
}

// v1.28 (item 1): element-first comment opener (user-supplied fix
// plan in ~/workspace/user/files/upload.txt — replaces the "copy
// share" approach).
// v1.27's errors, per the plan:
//  (a) the finder collected views by class-name substring "Comment"
//      (DFS, parents first) — the real button is AWEFeedVideoButton,
//      whose class name has no "Comment", so it never became a
//      candidate and cands[0] was an outer container; attempts 0/1
//      hit the container ("未派发"). And the element is not a UIView,
//      so the superview walk could never find it.
//  (b) 0.5s verification is too short — panel animation + first
//      screen load often exceed 0.5s, so the next method fired
//      while the panel was still opening (open-then-close).
//  (c) every branch did `if (cands.count) branch = ...`, so later
//      branches overwrote earlier ones and the diagnosis always
//      showed "位置第2个".
//  (d) touchUpInsideBlock was called with no argument; if the block
//      is ^(id sender) the argument is garbage. And v1.26 deleted
//      the v1.16-verified interactor.commentViewModel path.
// Fix (plan): (1) find the ELEMENT first (exact class
// AWEPlayInteractionCommentElement — as a view, or off its row via
// the `element` property), then take commentButton off the element
// (KVC, then _commentButton ivar), falling back to an
// AWEFeedVideoButton in the element's subtree; filter hidden /
// alpha<0.01 / window==nil views and require the button to sit
// above the 收藏 button. (2) call the block WITH the button.
// (3) verify with a 1.5s window (poll 0.3s) on
// dhCommentPanelVisible (comment VC viewDidAppear) and dispatch
// only ONE method per window. (4) final fallback is
// interactor.commentViewModel onCommentButtonClicked: (with the
// interactor.model == current aweme check). (5) branch labels are
// only assigned when the branch actually added a candidate.
// The diagnostic states the button class, whether the block
// exists, and which method opened the panel.

// Compile-time only: the no-arg element methods must be declared
// somewhere for the compiler (ObjC++ errors on an undeclared
// selector even for an id receiver). Restored verbatim from v1.27 —
// the class is really AWEPlayInteractionRightElement, not a UIView;
// the UIView superclass here is only for compilation.
@interface AWEPlayInteractionCommentElement : UIView
- (id)commentButton;
- (id)viewModel;
- (void)onCommentButtonClicked;
- (void)commentButtonClicked;
// v1.30 (item a): lifecycle methods, for the capture hook —
// the element instance is taken from the live element itself,
// not searched in the view tree.
- (void)viewController_willDisplay;
- (void)viewController_didEndDisplaying;
- (void)activateInfoWithData:(id)data;
@end

// Attempt-chain state (one chain at a time; a new gesture bumps
// the id and orphaned polls/steps stop).
static NSInteger dhCommentAttemptID = 0;
static UIView *dhCommentAttemptButton = nil;
static id dhCommentAttemptElement = nil;
static id dhCommentAttemptVM = nil;
static id dhCommentAttemptInteractor = nil;
static id dhCommentAttemptAweme = nil;
static NSString *dhCommentAttemptAid = nil;
static NSString *dhCommentAttemptMethod = nil;
static NSMutableArray *dhCommentAttemptResults = nil;

// Visibility filter (plan fix 1): hidden / transparent /
// windowless views are not tappable.
static BOOL DHCommentViewIsUsable(UIView *v) {
    if (!v || v.hidden || v.alpha < 0.01 || !v.window) return NO;
    return YES;
}

// Find the comment ELEMENT. Branches (plan fix 1):
// (a) a view whose class is EXACTLY AWEPlayInteractionCommentElement;
// (b) the `element` property of a right-column AWEBaseElementView row;
// (c) the _element ivar of a right-column row.
// *branchOut is set only by the branch that produced the element
// (plan fix 5: no later overwrite).
// v1.30 (item a): capture the live comment element by hooking
// its lifecycle — viewController_willDisplay fires for the
// element on screen, activateInfoWithData: fires per video.
// The captured element is a weak reference; the opener checks
// it is still usable and belongs to the current video before
// trusting it.
%group DHCommentElementCapture
%hook AWEPlayInteractionCommentElement
- (void)viewController_willDisplay {
    %orig;
    dhCapturedCommentElement = self;
    dhCapturedCommentElementCount++;
    id vm = DHValueForKeySafe(self, @"viewModel");
    id m = vm ? DHValueForKeySafe(vm, @"model") : nil;
    dhCapturedCommentElementProbe = [NSString stringWithFormat:@"捕获元素：willDisplay #%ld awemeId=%@（当前视频 %@）", (long)dhCapturedCommentElementCount, m ? DHAwemeID(m) ?: @"?" : @"(viewModel无model)", @"?"];
}
- (void)viewController_didEndDisplaying {
    %orig;
    if (dhCapturedCommentElement == self) {
        dhCapturedCommentElement = nil;
        dhCapturedCommentElementProbe = @"捕获元素：didEndDisplaying，已清除";
    }
}
- (void)activateInfoWithData:(id)data {
    %orig;
    dhCapturedCommentElement = self;
    dhCapturedCommentElementCount++;
    id m = DHValueForKeySafe(data, @"model");
    if (!m) m = DHValueForKeySafe(data, @"aweme");
    dhCapturedCommentElementProbe = [NSString stringWithFormat:@"捕获元素：activateInfo #%ld awemeId=%@", (long)dhCapturedCommentElementCount, m ? DHAwemeID(m) ?: @"?" : @"(data无model)"];
}
%end
%end

// v1.30 (item a) route 2: find the comment button by identity —
// an AWEFeedVideoButton in the right column whose accessibility
// label contains 评论. Records every right-rail button's label
// so the next report shows what the labels actually are.
static UIView *DHCommentButtonByIdentity(UIView *root, NSString **detailOut) {
    if (!root) return nil;
    CGFloat w = CGRectGetWidth(root.bounds);
    Class btnCls = NSClassFromString(@"AWEFeedVideoButton");
    if (!btnCls) { if (detailOut) *detailOut = @"AWEFeedVideoButton类未找到"; return nil; }
    NSMutableArray *btns = [NSMutableArray array];
    DHFindViewsOfClass(root, btnCls, btns);
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    UIView *found = nil;
    for (UIView *b in btns) {
        CGPoint c = b.superview ? [b.superview convertPoint:b.center toView:root] : b.center;
        if (c.x < w * 0.6) continue;
        NSString *label = b.accessibilityLabel ?: @"(无标签)";
        [labels addObject:[NSString stringWithFormat:@"%@ y=%.0f %@", label, c.y, DHCommentViewIsUsable(b) ? @"可用" : @"不可用"]];
        if (!found && DHCommentViewIsUsable(b) && [label containsString:@"评论"]) found = b;
    }
    if (detailOut) *detailOut = [NSString stringWithFormat:@"右栏按钮 %ld 个：%@", (long)labels.count, labels.count ? [labels componentsJoinedByString:@"；"] : @"无"];
    return found;
}

static id DHFindCommentElement(UIView *root, NSString **branchOut, NSString **detailOut) {
    if (!root) return nil;
    CGFloat w = CGRectGetWidth(root.bounds);
    Class elementCls = NSClassFromString(@"AWEPlayInteractionCommentElement");
    if (elementCls) {
        NSMutableArray *exact = [NSMutableArray array];
        DHFindViewsOfClass(root, elementCls, exact);
        for (UIView *v in exact) {
            if (!DHCommentViewIsUsable(v)) continue;
            if (branchOut) *branchOut = @"元素视图（类名精确）";
            if (detailOut) *detailOut = [NSString stringWithFormat:@"类=%@ frame=(%.0f,%.0f,%.0f,%.0f)", NSStringFromClass([v class]), v.frame.origin.x, v.frame.origin.y, v.frame.size.width, v.frame.size.height];
            return v;
        }
    }
    Class rowCls = NSClassFromString(@"AWEBaseElementView");
    if (rowCls) {
        NSMutableArray *rows = [NSMutableArray array];
        DHFindViewsOfClass(root, rowCls, rows);
        NSInteger rowTotal = rows.count;
        NSInteger rowRight = 0;
        for (UIView *row in rows) {
            CGPoint c = row.superview ? [row.superview convertPoint:row.center toView:root] : row.center;
            if (c.x < w * 0.6) continue;
            rowRight++;
            if (!DHCommentViewIsUsable(row)) continue;
            id element = DHValueForKeySafe(row, @"element");
            if (!element) element = DHIvarValue(row, "_element");
            if (element && [NSStringFromClass([element class]) isEqualToString:@"AWEPlayInteractionCommentElement"]) {
                if (branchOut) *branchOut = @"元素行（AWEBaseElementView.element）";
                if (detailOut) *detailOut = [NSString stringWithFormat:@"行=%ld个 右栏=%ld个 元素类=%@", (long)rowTotal, (long)rowRight, NSStringFromClass([element class])];
                return element;
            }
        }
        if (detailOut) *detailOut = [NSString stringWithFormat:@"行=%ld个 右栏=%ld个 均无匹配元素", (long)rowTotal, (long)rowRight];
    }
    return nil;
}

static UIView *DHCommentButtonFromElement(id element) {
    if (!element) return nil;
    id b = DHValueForKeySafe(element, @"commentButton");
    if (!b) b = DHIvarValue(element, "_commentButton");
    if (!b) b = DHValueForKeySafe(element, @"button");
    if ([b isKindOfClass:[UIView class]]) return b;
    return nil;
}

// Fallback (plan fix 1): an AWEFeedVideoButton in the element's
// subtree (the element's `view` is its row).
static UIView *DHCommentButtonInElementSubtree(id element, UIView *root) {
    if (!element) return nil;
    UIView *ev = DHValueForKeySafe(element, @"view");
    if (![ev isKindOfClass:[UIView class]]) ev = DHValueForKeySafe(element, @"button");
    if (![ev isKindOfClass:[UIView class]]) return nil;
    Class btnCls = NSClassFromString(@"AWEFeedVideoButton");
    if (!btnCls) return nil;
    NSMutableArray *btns = [NSMutableArray array];
    DHFindViewsOfClass(ev, btnCls, btns);
    for (UIView *b in btns) {
        if (!DHCommentViewIsUsable(b)) continue;
        return b;
    }
    return nil;
}

// The comment button must sit above the 收藏 button (plan fix 1).
// No favorite button found -> do not block.
static BOOL DHCommentButtonAboveFavorite(UIView *button, UIView *root, NSString **favLabelOut) {
    if (!button || !root) return NO;
    CGFloat w = CGRectGetWidth(root.bounds);
    NSMutableArray *all = [NSMutableArray array];
    DHFindViewsOfClass(root, [UIView class], all);
    UIView *fav = nil;
    for (UIView *v in all) {
        NSString *label = v.accessibilityLabel;
        if (!label || ![label containsString:@"收藏"]) continue;
        if (!DHCommentViewIsUsable(v)) continue;
        CGPoint c = v.superview ? [v.superview convertPoint:v.center toView:root] : v.center;
        if (c.x < w * 0.6) continue;
        fav = v;
        break;
    }
    if (!fav) {
        if (favLabelOut) *favLabelOut = @"未找到";
        return YES;
    }
    if (favLabelOut) *favLabelOut = fav.accessibilityLabel;
    CGPoint bc = button.superview ? [button.superview convertPoint:button.center toView:root] : button.center;
    CGPoint fc = fav.superview ? [fav.superview convertPoint:fav.center toView:root] : fav.center;
    return bc.y < fc.y;
}

// One dispatch method (plan fixes 2 + 4). Returns YES only when a
// handler actually ran; *methodOut names it, *reasonOut explains
// a non-dispatch.
static BOOL DHCommentDispatchMethod(NSInteger step, UIView *button, id element, id vm, id interactor, id aweme, NSString **methodOut, NSString **reasonOut) {
    switch (step) {
        case 0: {
            if (vm && [vm respondsToSelector:@selector(onCommentButtonClicked:)]) {
                @try {
                    [vm onCommentButtonClicked:button];
                    if (methodOut) *methodOut = @"元素viewModel onCommentButtonClicked:";
                    return YES;
                } @catch (NSException *e) {
                    if (reasonOut) *reasonOut = @"viewModel 调用抛异常";
                    return NO;
                }
            }
            if (reasonOut) *reasonOut = vm ? @"viewModel 无 onCommentButtonClicked:" : @"viewModel=nil";
            return NO;
        }
        case 1: {
            if (element && [element respondsToSelector:@selector(onCommentButtonClicked)]) {
                @try {
                    [element onCommentButtonClicked];
                    if (methodOut) *methodOut = @"元素 onCommentButtonClicked";
                    return YES;
                } @catch (NSException *e) {
                    if (reasonOut) *reasonOut = @"元素方法抛异常";
                    return NO;
                }
            }
            if (element && [element respondsToSelector:@selector(commentButtonClicked)]) {
                @try {
                    [element commentButtonClicked];
                    if (methodOut) *methodOut = @"元素 commentButtonClicked";
                    return YES;
                } @catch (NSException *e) {
                    if (reasonOut) *reasonOut = @"元素方法抛异常";
                    return NO;
                }
            }
            if (reasonOut) *reasonOut = element ? @"元素无无参点击方法" : @"元素=nil";
            return NO;
        }
        case 2: {
            id block = DHIvarValue(button, "_touchUpInsideBlock");
            if (!block) block = DHValueForKeySafe(button, @"touchUpInsideBlock");
            if (block) {
                @try {
                    // Plan fix 2: pass the button — the block is
                    // ^(id sender); a no-arg call passes garbage.
                    ((void (^)(id))block)(button);
                    if (methodOut) *methodOut = @"按钮块 touchUpInsideBlock(按钮)";
                    return YES;
                } @catch (NSException *e) {
                    if (reasonOut) *reasonOut = @"块调用抛异常";
                    return NO;
                }
            }
            if (reasonOut) *reasonOut = @"按钮无 touchUpInsideBlock";
            return NO;
        }
        case 3: {
            if ([button isKindOfClass:[UIControl class]] && [(UIControl *)button allTargets].count > 0) {
                @try {
                    [(UIControl *)button sendActionsForControlEvents:UIControlEventTouchUpInside];
                    if (methodOut) *methodOut = @"sendActions TouchUpInside";
                    return YES;
                } @catch (NSException *e) {
                    if (reasonOut) *reasonOut = @"sendActions 抛异常";
                    return NO;
                }
            }
            if (reasonOut) *reasonOut = @"UIControl target 数=0（点击由父视图手势处理）";
            return NO;
        }
        case 4: {
            // Plan fix 4: interactor.commentViewModel as the final
            // fallback — only when the interactor's model is the
            // current aweme.
            if (interactor) {
                id ivm = DHValueForKeySafe(interactor, @"commentViewModel");
                id imodel = DHValueForKeySafe(interactor, @"model");
                if (ivm && [ivm respondsToSelector:@selector(onCommentButtonClicked:)] && imodel && imodel == aweme) {
                    @try {
                        [ivm onCommentButtonClicked:button];
                        if (methodOut) *methodOut = @"interactor.commentViewModel onCommentButtonClicked:";
                        return YES;
                    } @catch (NSException *e) {
                        if (reasonOut) *reasonOut = @"commentViewModel 调用抛异常";
                        return NO;
                    }
                }
                if (reasonOut) *reasonOut = (!ivm ? @"无 commentViewModel" : (!imodel ? @"interactor.model=nil" : (imodel == aweme ? @"commentViewModel 无此方法" : @"interactor.model 不是当前视频")));
                return NO;
            }
            if (reasonOut) *reasonOut = @"interactor=nil";
            return NO;
        }
        default:
            return NO;
    }
}

static void DHOpenCommentAttemptStep(NSInteger attemptID, NSInteger step);
static void DHOpenCommentAttemptPoll(NSInteger attemptID, NSInteger step, NSTimeInterval deadline);

static void DHOpenCommentAttemptFinish(NSInteger attemptID, BOOL opened) {
    if (attemptID != dhCommentAttemptID) return;
    if (opened) {
        dhCommentOpenPollProbe = [NSString stringWithFormat:@"确认：面板已出现（%@）", dhCommentAttemptMethod ?: @"?"];
        if (dhCommentAttemptAid.length && ![dhCommentAttemptAid isEqualToString:@"?"]) {
            dhCommentPanelOpenedAwemeId = dhCommentAttemptAid;
            dhSortSessionProbe = [NSString stringWithFormat:@"手势打开评论 awemeId=%@", dhCommentAttemptAid];
        }
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=%@\n%@\n%@", dhCommentAttemptAid, dhCommentAttemptMethod ?: @"?", dhCommentButtonFindProbe ?: @"", [dhCommentAttemptResults componentsJoinedByString:@"\n"]];
        dhLastActionFailure = nil;
    } else {
        dhCommentOpenPollProbe = @"确认：1.5秒×5种均未见面板";
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=全部失败 面板未出现\n%@\n%@", dhCommentAttemptAid, dhCommentButtonFindProbe ?: @"", [dhCommentAttemptResults componentsJoinedByString:@"\n"]];
        dhLastActionFailure = @"打开评论失败，原因见诊断";
        DHShowToast(@"打开评论失败，原因见诊断");
    }
    dhCommentAttemptButton = nil;
    dhCommentAttemptElement = nil;
    dhCommentAttemptVM = nil;
    dhCommentAttemptInteractor = nil;
    dhCommentAttemptAweme = nil;
    dhCommentAttemptAid = nil;
    dhCommentAttemptMethod = nil;
    dhCommentAttemptResults = nil;
}

static void DHOpenCommentAttemptPoll(NSInteger attemptID, NSInteger step, NSTimeInterval deadline) {
    if (attemptID != dhCommentAttemptID) return;
    if (DHCommentPanelVisibleNow()) {
        DHOpenCommentAttemptFinish(attemptID, YES);
        return;
    }
    if ([[NSDate date] timeIntervalSince1970] >= deadline) {
        [dhCommentAttemptResults addObject:[NSString stringWithFormat:@"试%ld：1.5秒未见面板", (long)step]];
        DHOpenCommentAttemptStep(attemptID, step + 1);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHOpenCommentAttemptPoll(attemptID, step, deadline);
    });
}

static void DHOpenCommentAttemptStep(NSInteger attemptID, NSInteger step) {
    if (attemptID != dhCommentAttemptID) return;
    if (step > 4) {
        DHOpenCommentAttemptFinish(attemptID, NO);
        return;
    }
    NSString *method = nil;
    NSString *reason = nil;
    BOOL dispatched = DHCommentDispatchMethod(step, dhCommentAttemptButton, dhCommentAttemptElement, dhCommentAttemptVM, dhCommentAttemptInteractor, dhCommentAttemptAweme, &method, &reason);
    if (!dispatched) {
        [dhCommentAttemptResults addObject:[NSString stringWithFormat:@"试%ld：未派发（%@）", (long)step, reason ?: @"?"]];
        DHOpenCommentAttemptStep(attemptID, step + 1);
        return;
    }
    dhCommentAttemptMethod = method;
    [dhCommentAttemptResults addObject:[NSString stringWithFormat:@"试%ld %@：已派发，1.5秒内验证", (long)step, method]];
    NSTimeInterval deadline = [[NSDate date] timeIntervalSince1970] + 1.5;
    DHOpenCommentAttemptPoll(attemptID, step, deadline);
}

// v1.28 (item 1): element-first opener. Returns YES when a button
// was found and the first method dispatched (the chain then
// confirms async); NO when no button could be identified — the
// caller toasts the failure from dhLastActionFailure.
static BOOL DHOpenCommentByButtonTap(UIView *interactionView, id aweme, id interactor) {
    NSString *aid = DHAwemeID(aweme);
    if (!aweme) {
        dhCommentOpenProbe = @"打开评论 awemeId=? 方式=失败：拿不到当前视频";
        dhLastActionFailure = @"打开评论失败：拿不到当前视频";
        return NO;
    }
    id vc = DHCurrentPlayInteractionVC(interactionView);
    if (!vc || ![vc isKindOfClass:[UIViewController class]]) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：找不到当前播放页控制器", aid];
        dhLastActionFailure = @"打开评论失败：找不到当前播放页";
        return NO;
    }
    UIView *root = [(UIViewController *)vc view];
    if (!root) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：播放页无 view", aid];
        dhLastActionFailure = @"打开评论失败：找不到当前播放页";
        return NO;
    }
    // v1.30 (item a): four routes, in order. The v1.28 element-first
    // search is now route 3 — it scanned 13 rows / 6 right-rail
    // rows and found nothing, so it can no longer be the only way.
    // Route 1: the hook-captured live element (its view must be
    // usable and its viewModel's model must be the current video).
    // Route 2: button identity (AWEFeedVideoButton + 评论 label).
    // Route 4: no button at all — the interactor.commentViewModel
    // chain step (step 4) runs with a nil button.
    id element = nil;
    UIView *button = nil;
    NSString *buttonBranch = nil;
    NSString *elementDetail = nil;
    NSString *routeNote = nil;
    id captured = dhCapturedCommentElement;
    if (captured) {
        id cvm = DHValueForKeySafe(captured, @"viewModel");
        if (!cvm) cvm = DHIvarValue(captured, "viewModel");
        id cmodel = cvm ? DHValueForKeySafe(cvm, @"model") : nil;
        // model readable and different -> stale element from
        // another video, reject. Model unreadable -> accept on
        // the button being on screen (willDisplay/didEndDisplaying
        // already scope the capture to the displayed element).
        BOOL modelOK = (!cmodel || cmodel == aweme);
        UIView *cb = DHCommentButtonFromElement(captured);
        if (!cb) cb = DHCommentButtonInElementSubtree(captured, root);
        if (cb && DHCommentViewIsUsable(cb) && modelOK) {
            element = captured;
            button = cb;
            buttonBranch = @"钩子捕获元素 commentButton";
            elementDetail = dhCapturedCommentElementProbe ?: @"";
            routeNote = @"路由1 钩子捕获元素";
        } else {
            routeNote = [NSString stringWithFormat:@"路由1 钩子捕获元素不可用（按钮=%@ model匹配=%@）", cb ? @"有" : @"无", modelOK ? @"是" : @"否"];
        }
    } else {
        routeNote = @"路由1 无捕获元素";
    }
    if (!button) {
        NSString *idDetail = nil;
        UIView *idButton = DHCommentButtonByIdentity(root, &idDetail);
        if (idButton) {
            button = idButton;
            buttonBranch = @"按钮身份（评论标签）";
            elementDetail = idDetail ?: @"";
            routeNote = [routeNote stringByAppendingString:@"；路由2 按钮身份命中"];
        } else {
            routeNote = [routeNote stringByAppendingString:[NSString stringWithFormat:@"；路由2 按钮身份未命中（%@）", idDetail ?: @"?"]];
        }
    }
    if (!button) {
        NSString *elementBranch = nil;
        element = DHFindCommentElement(root, &elementBranch, &elementDetail);
        button = DHCommentButtonFromElement(element);
        buttonBranch = @"元素 commentButton";
        if (!button && element) {
            button = DHCommentButtonInElementSubtree(element, root);
            buttonBranch = @"元素子树 AWEFeedVideoButton";
        }
        routeNote = [routeNote stringByAppendingString:[NSString stringWithFormat:@"；路由3 元素行（分支=%@，%@）", elementBranch ?: @"无", elementDetail ?: @""]];
    }
    id block = nil;
    if (button) {
        block = DHIvarValue(button, "_touchUpInsideBlock");
        if (!block) block = DHValueForKeySafe(button, @"touchUpInsideBlock");
    }
    if (!button) {
        // Route 4: no button at all — run the chain with a nil
        // button; steps 0–3 record why they cannot dispatch and
        // step 4 (interactor.commentViewModel) is the last chance.
        id ivm = interactor ? DHValueForKeySafe(interactor, @"commentViewModel") : nil;
        if (ivm && [ivm respondsToSelector:@selector(onCommentButtonClicked:)]) {
            dhCommentButtonFindProbe = [NSString stringWithFormat:@"按钮查找：%@；路由4 无按钮走interactor.commentViewModel（%@）", routeNote, dhCapturedCommentElementProbe ?: @"无捕获"];
            dhCommentAttemptID++;
            dhCommentAttemptButton = nil;
            dhCommentAttemptElement = nil;
            dhCommentAttemptVM = ivm;
            dhCommentAttemptInteractor = interactor;
            dhCommentAttemptAweme = aweme;
            dhCommentAttemptAid = aid;
            dhCommentAttemptMethod = nil;
            dhCommentAttemptResults = [NSMutableArray array];
            dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=链式尝试中（1.5秒/种，无按钮）\n%@", aid, dhCommentButtonFindProbe];
            DHOpenCommentAttemptStep(dhCommentAttemptID, 0);
            return YES;
        }
        dhCommentButtonFindProbe = [NSString stringWithFormat:@"按钮查找：%@；路由4 无interactor.commentViewModel（未派发：找不到可用按钮）", routeNote];
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=全部失败 面板未出现\n%@", aid, dhCommentButtonFindProbe];
        dhLastActionFailure = @"打开评论失败，原因见诊断";
        return NO;
    }
    if (!DHCommentViewIsUsable(button)) {
        dhCommentButtonFindProbe = [NSString stringWithFormat:@"按钮查找：%@ 按钮=%@（不可用：隐藏/透明/无窗口）", routeNote, NSStringFromClass([button class])];
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=全部失败 面板未出现\n%@", aid, dhCommentButtonFindProbe];
        dhLastActionFailure = @"打开评论失败，原因见诊断";
        return NO;
    }
    NSString *favLabel = nil;
    if (!DHCommentButtonAboveFavorite(button, root, &favLabel)) {
        dhCommentButtonFindProbe = [NSString stringWithFormat:@"按钮查找：%@ 分支=%@ 类=%@ 标签=%@ frame=(%.0f,%.0f,%.0f,%.0f) 元素=%@ 块=%@ 收藏按钮=%@（未派发：按钮不在收藏按钮上面，疑似找错）",
            routeNote, buttonBranch, NSStringFromClass([button class]), button.accessibilityLabel ?: @"(无)",
            button.frame.origin.x, button.frame.origin.y, button.frame.size.width, button.frame.size.height,
            element ? NSStringFromClass([element class]) : @"无", block ? @"有" : @"无", favLabel ?: @"?"];
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=全部失败 面板未出现\n%@", aid, dhCommentButtonFindProbe];
        dhLastActionFailure = @"打开评论失败，原因见诊断";
        return NO;
    }
    id vm = DHValueForKeySafe(element, @"viewModel");
    if (!vm) vm = DHIvarValue(element, "viewModel");
    if (!vm && interactor) vm = DHValueForKeySafe(interactor, @"commentViewModel");
    dhCommentButtonFindProbe = [NSString stringWithFormat:@"按钮查找：%@ 分支=%@ 类=%@ 标签=%@ frame=(%.0f,%.0f,%.0f,%.0f) 元素=%@（%@）块=%@ 收藏按钮=%@",
        routeNote, buttonBranch, NSStringFromClass([button class]), button.accessibilityLabel ?: @"(无)",
        button.frame.origin.x, button.frame.origin.y, button.frame.size.width, button.frame.size.height,
        element ? NSStringFromClass([element class]) : @"无", elementDetail ?: @"", block ? @"有" : @"无", favLabel ?: @"未找到"];
    dhCommentAttemptID++;
    dhCommentAttemptButton = button;
    dhCommentAttemptElement = element;
    dhCommentAttemptVM = vm;
    dhCommentAttemptInteractor = interactor;
    dhCommentAttemptAweme = aweme;
    dhCommentAttemptAid = aid;
    dhCommentAttemptMethod = nil;
    dhCommentAttemptResults = [NSMutableArray array];
    dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=链式尝试中（1.5秒/种）\n%@", aid, dhCommentButtonFindProbe];
    DHOpenCommentAttemptStep(dhCommentAttemptID, 0);
    return YES;
}


// Returns YES only if the action was actually dispatched. A failure
// (nil viewModel / nil aweme) returns NO so the caller does not
// occupy the long-press dedupe window and records the cause.
static BOOL DHPerformGestureAction(NSString *action, CGPoint point, UIView *interactionView, id sourceObj) {
    if ([action isEqualToString:@"default"]) return NO;
    dhLastActionFailure = nil; // v1.16: fresh reason per action.
    id aweme = DHCurrentAwemeFromSource(sourceObj, interactionView);
    id interactor = dhInteractor;
    if (interactor) {
        id interactorModel = DHValueForKeySafe(interactor, @"model");
        if (interactorModel && aweme && interactorModel != aweme) interactor = nil;
    }
    if ([action isEqualToString:@"comment"]) {
        // v1.28 (item 1): element-first opener (user plan). The
        // opener dispatches one method per 1.5s window and falls
        // back to interactor.commentViewModel last; the branch just
        // starts the chain.
        if (!aweme) {
            dhCommentOpenProbe = @"打开评论 awemeId=? 方式=失败：拿不到当前视频";
            dhLastActionFailure = @"打开评论失败：拿不到当前视频";
            return NO;
        }
        if (DHOpenCommentByButtonTap(interactionView, aweme, interactor)) return YES;
        return NO;
    }
    if ([action isEqualToString:@"share"]) {
        // v1.8: simulate tapping the share button below the
        // favorite button (right column) — DHOpenShareBySimulatedTap
        // invokes the button's own tap handler with the button
        // itself. Fallbacks, in order: DYYY's showSharePanel on the
        // current interaction VC, then transferToShareListWithModel:,
        // then onShareButtonTapped:. The avatar bar is probed 0.8s
        // after opening (see DHRecordShareOpenProbe).
        if (DHOpenShareBySimulatedTap(interactionView, aweme)) {
            DHRecordShareOpenProbe();
            return YES;
        }
        id vc = DHInteractionVCFromObject(sourceObj);
        if (!vc) vc = DHCurrentPlayInteractionVC(interactionView);
        if (vc && [vc respondsToSelector:@selector(showSharePanel)]) {
            @try {
                [vc showSharePanel];
                dhShareOpenMethod = @"showSharePanel（当前播放页VC，模拟点击未命中）";
                DHRecordShareOpenProbe();
                return YES;
            } @catch (NSException *e) {}
        }
        Class utilsCls = NSClassFromString(@"AWEIMShareServiceUtils");
        if (aweme && utilsCls && [utilsCls respondsToSelector:@selector(transferToShareListWithModel:)]) {
            @try {
                void (*msgSendVoid)(id, SEL, id) = (void (*)(id, SEL, id))objc_msgSend;
                msgSendVoid(utilsCls, @selector(transferToShareListWithModel:), aweme);
                dhShareOpenMethod = @"transferToShareListWithModel:（模拟点击、showSharePanel都未命中）";
                DHRecordShareOpenProbe();
                return YES;
            } @catch (NSException *e) {}
        }
        if (interactor && [interactor respondsToSelector:@selector(onShareButtonTapped:)]) {
            @try {
                [interactor onShareButtonTapped:nil];
                dhShareOpenMethod = @"onShareButtonTapped:（最后兜底）";
                DHRecordShareOpenProbe();
                return YES;
            } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"favorite"]) {
        id favVM = interactor ? DHValueForKeySafe(interactor, @"favoriteViewModel") : nil;
        if (favVM && [favVM respondsToSelector:@selector(onFavoriteButtonClicked:)]) {
            @try { [favVM onFavoriteButtonClicked:nil]; return YES; } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"like"]) {
        id likeVM = interactor ? DHValueForKeySafe(interactor, @"likeViewModel") : nil;
        if (likeVM && [likeVM respondsToSelector:@selector(onVideoPlayerViewDoubleClickedAtPoint:)]) {
            @try { [likeVM onVideoPlayerViewDoubleClickedAtPoint:point]; return YES; } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"follow"]) {
        if (interactor && [interactor respondsToSelector:@selector(onFollowViewClicked:comletion:)]) {
            @try { [interactor onFollowViewClicked:nil comletion:nil]; return YES; } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"next"]) {
        AWEAwemeDetailTableViewController *vc = (AWEAwemeDetailTableViewController *)DHFindViewControllerNamed(@"AWEAwemeDetailTableViewController");
        if (vc && [vc respondsToSelector:@selector(scrollToNextVideo)]) {
            @try { [vc scrollToNextVideo]; return YES; } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"prev"]) {
        AWEAwemeDetailTableViewController *vc = (AWEAwemeDetailTableViewController *)DHFindViewControllerNamed(@"AWEAwemeDetailTableViewController");
        if (vc && [vc respondsToSelector:@selector(scrollToPriviousVideo:)]) {
            @try { [vc scrollToPriviousVideo:NO]; return YES; } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"speed"]) {
        Class mgrCls = NSClassFromString(@"AWEAwemeSpeedManager");
        if (mgrCls && [mgrCls respondsToSelector:@selector(shareManager)]) {
            @try {
                AWEAwemeSpeedManager *mgr = [mgrCls performSelector:@selector(shareManager)];
                double cur = mgr.currentSpeedInHomepage;
                [mgr adjustCurrentSpeedwithFloatValue:(cur > 1.5 ? 1.0 : 2.0)];
                DHShowToast(cur > 1.5 ? @"倍速：1x" : @"倍速：2x");
                return YES;
            } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"mute"]) {
        id playerVC = DHValueForKeySafe(interactionView, @"viewController");
        if (!playerVC || ![playerVC respondsToSelector:@selector(setMute:)]) {
            playerVC = DHFindViewControllerNamed(@"AWEDPlayerViewController");
        }
        if (!playerVC || ![playerVC respondsToSelector:@selector(setMute:)]) {
            playerVC = DHFindViewControllerNamed(@"AWEDPlayerViewController_Merge");
        }
        if (playerVC && [playerVC respondsToSelector:@selector(setMute:)]) {
            dhMuted = !dhMuted;
            @try { [playerVC setMute:dhMuted]; } @catch (NSException *e) { return NO; }
            DHShowToast(dhMuted ? @"已静音" : @"已取消静音");
            return YES;
        }
        return NO;
    }
    if ([action isEqualToString:@"copylink"]) {
        NSString *url = DHValueForKeySafe(aweme, @"shareURL");
        if ([url isKindOfClass:[NSString class]] && url.length) {
            [UIPasteboard generalPasteboard].string = url;
            DHShowToast(@"链接已复制");
            return YES;
        }
        return NO;
    }
    if ([action isEqualToString:@"author"]) {
        id personVM = interactor ? DHValueForKeySafe(interactor, @"personViewModel") : nil;
        if (personVM && [personVM respondsToSelector:@selector(enterUserDetailWithEnterMethod:enterPosition:)]) {
            @try { [personVM enterUserDetailWithEnterMethod:@"click" enterPosition:@"author"]; return YES; } @catch (NSException *e) { return NO; }
        }
        return NO;
    }
    if ([action isEqualToString:@"download"]) {
        return DHDownloadAweme(DHCurrentAwemeFromSource(sourceObj, interactionView), DHTopViewController());
    }
    if ([action isEqualToString:@"saveimage"]) {
        id a = DHCurrentAwemeFromSource(sourceObj, interactionView);
        if (!a) return NO;
        DHSaveCurrentAlbumImage(a);
        return YES;
    }
    // v1.16 (item 6): new-feature actions from DY778/DYKiller. Each
    // toggle helper flips its switch and toasts the result itself.
    if ([action isEqualToString:@"duration"]) { DHToggleDuration(); return YES; }
    if ([action isEqualToString:@"publishinfo"]) { DHTogglePublishInfo(); return YES; }
    if ([action isEqualToString:@"topchannel"]) { DHToggleTopChannels(); return YES; }
    if ([action isEqualToString:@"sortcycle"]) { DHCycleSortMode(); return YES; }
    if ([action isEqualToString:@"sorttoggle"]) { DHToggleSort(); return YES; }
    if ([action isEqualToString:@"expandtoggle"]) { DHToggleExpand(); return YES; }
    if ([action isEqualToString:@"bottombar"]) { DHToggleBottomBar(); return YES; }
    return NO;
}

// Returns YES if the plugin consumed the gesture (native must not run).
// v1.4 (D): point-based, called from the TRUE entries
// (AWEAwemeBaseViewController._onVideoPlayerViewDoubleClicked: and the
// two long-press controllers). The old recogniser-based DHHandleGesture
// is gone with the AWEDPlayerInteractionView hooks: that class is an
// NSObject, not a UIView, and its handleResponse* methods are empty
// stubs that are never the action entry (GESTURE_CHECK_v14.md §1/§5).
// v1.6 long-press dedupe: same zone + same action only, 0.4s window
// (report: measure first, 0.35-0.5s for now, cap 0.5s); a failed
// action does not occupy the window; a deduped press is counted and
// logged instead of silently returning YES.
static BOOL DHHandleGestureAtPoint(UIView *rootView, CGPoint point, BOOL isLongPress, id sourceObj) {
    if (![rootView isKindOfClass:[UIView class]]) return NO;
    CGSize size = rootView.bounds.size;
    if (size.width <= 0 || size.height <= 0) {
        DHRecordGestureEvent([NSString stringWithFormat:@"%@ rootView尺寸为0，未处理", isLongPress ? @"长按" : @"双击"]);
        return NO;
    }
    NSInteger zone = DHZoneForPoint(point, size);
    NSString *action = DHGestureAction(zone, isLongPress);
    NSString *reason = nil;
    NSString *detail = @"";
    if (DHPanelShowing()) {
        reason = @"面板 showing";
        detail = [NSString stringWithFormat:@"（来源=%@）", dhPanelShowingSource ?: @"?"];
    } else if (point.y > size.height - 24) {
        reason = @"底部进度条";
        detail = [NSString stringWithFormat:@"（距底边%.0fpt）", size.height - point.y];
    } else if (DHPointHitsControl(rootView, point)) {
        reason = @"命中 UIControl";
        detail = [NSString stringWithFormat:@"（%@）", dhGestureLastHitControl ?: @"?"];
    } else if ([action isEqualToString:@"default"]) {
        reason = @"默认动作";
    }
    if (reason) {
        dhGestureLastBlocked = [NSString stringWithFormat:@"%@ %ld区 %@（%@%@） 点(%.0f,%.0f)",
            isLongPress ? @"长按" : @"双击", (long)zone,
            DHActionDisplayName(action), reason, detail, point.x, point.y];
        DHRecordGestureEvent([NSString stringWithFormat:@"%@ %ld区 %@ 被拦：%@%@ 点(%.0f,%.0f)",
            isLongPress ? @"长按" : @"双击", (long)zone, DHActionDisplayName(action), reason, detail, point.x, point.y]);
        // v1.16 (item 4): a blocked open-comment records the block
        // reason in the open-comment probe instead of failing
        // silently.
        if ([action isEqualToString:@"comment"]) {
            dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 被拦：%@%@（%ld区）", reason, detail, (long)zone];
        }
        return NO;
    }
    if (isLongPress) {
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        if (zone == dhGestureLastLongZone && [action isEqualToString:dhGestureLastLongAction ?: @""] && now - dhGestureLastLongHandled < 0.4) {
            dhGestureLongDedupedCount++;
            DHRecordGestureEvent([NSString stringWithFormat:@"长按 %ld区 %@ 被去重吞（%.2fs内同区同动作，已吞%ld次）",
                (long)zone, DHActionDisplayName(action), now - dhGestureLastLongHandled, (long)dhGestureLongDedupedCount]);
            return YES;
        }
        BOOL ok = DHPerformGestureAction(action, point, rootView, sourceObj);
        if (!ok) {
            DHRecordGestureEvent([NSString stringWithFormat:@"长按 %ld区 %@ 执行失败（未占去重窗口，可立刻重试）",
                (long)zone, DHActionDisplayName(action)]);
            // v1.16 (item 4): never fail silently — toast the reason
            // when the action recorded one.
            if (dhLastActionFailure) DHShowToast(dhLastActionFailure);
            return YES;
        }
        dhGestureLastLongHandled = now;
        dhGestureLastLongZone = zone;
        dhGestureLastLongAction = [action copy];
        dhGestureLongCount++;
    } else {
        BOOL ok = DHPerformGestureAction(action, point, rootView, sourceObj);
        if (!ok) {
            DHRecordGestureEvent([NSString stringWithFormat:@"双击 %ld区 %@ 执行失败",
                (long)zone, DHActionDisplayName(action)]);
            // v1.16 (item 4): never fail silently — toast the reason
            // when the action recorded one.
            if (dhLastActionFailure) DHShowToast(dhLastActionFailure);
            return YES;
        }
        dhGestureDoubleCount++;
    }
    dhGestureLast = [NSString stringWithFormat:@"%@ %ld区 %@",
        isLongPress ? @"长按" : @"双击", (long)zone, DHActionDisplayName(action)];
    DHRecordGestureEvent([NSString stringWithFormat:@"%@ %ld区 %@ 已执行 点(%.0f,%.0f)",
        isLongPress ? @"长按" : @"双击", (long)zone, DHActionDisplayName(action), point.x, point.y]);
    // v1.5: one medium haptic when a configured non-default action
    // actually ran. Default actions (passed to native) and blocked
    // gestures never reach this line, so they never vibrate.
    if (DHGestureHapticsEnabled()) {
        static UIImpactFeedbackGenerator *dhHapticGen = nil;
        if (!dhHapticGen) dhHapticGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [dhHapticGen prepare];
        [dhHapticGen impactOccurred];
    }
    return YES;
}

// v1.4 (D): probe the native tap recogniser chain once per tap so the
// diagnosis can prove whether the software double-click synthesis
// runs at all (GESTURE_CHECK_v14.md §7.1).
static void DHRecordGestureProbe(id cellVC) {
    if (!cellVC) return;
    id tap = nil;
    if ([cellVC respondsToSelector:@selector(tapGesture)]) {
        @try { tap = [cellVC tapGesture]; } @catch (NSException *e) { tap = nil; }
    }
    UIView *rootView = nil;
    if ([cellVC respondsToSelector:@selector(playerGestureRootView)]) {
        @try { rootView = [cellVC playerGestureRootView]; } @catch (NSException *e) { rootView = nil; }
    }
    UIView *tapView = nil;
    BOOL tapEnabled = NO;
    NSInteger tapsRequired = -1;
    if ([tap isKindOfClass:[UIGestureRecognizer class]]) {
        tapView = [(UIGestureRecognizer *)tap view];
        tapEnabled = [(UIGestureRecognizer *)tap isEnabled];
        if ([tap isKindOfClass:[UITapGestureRecognizer class]]) tapsRequired = [(UITapGestureRecognizer *)tap numberOfTapsRequired];
    }
    dhGestureProbe = [NSString stringWithFormat:
        @"cell=%@ tapGesture=%@ enabled=%@ tapsRequired=%ld tapView=%@ rootView=%@ rootView==tapView:%@ rootView.window=%@ rootView.bounds=(%.0f,%.0f)",
        NSStringFromClass([cellVC class]),
        tap ? NSStringFromClass([tap class]) : @"nil",
        tapEnabled ? @"是" : @"否", (long)tapsRequired,
        tapView ? NSStringFromClass([tapView class]) : @"nil",
        rootView ? NSStringFromClass([rootView class]) : @"nil",
        (rootView && rootView == tapView) ? @"是" : @"否",
        (rootView && rootView.window) ? @"有" : @"nil",
        rootView ? rootView.bounds.size.width : 0, rootView ? rootView.bounds.size.height : 0];
}

// v1.3: recent-pages record (last 30 real viewDidAppear class names;
// plugin classes excluded) and the throttled share scan used by the
// generic UIViewController hooks below.
static void DHRecordRecentPage(NSString *clsName) {
    if (!clsName.length || [clsName hasPrefix:@"DH"]) return;
    if (!dhRecentPages) dhRecentPages = [NSMutableArray array];
    if ([dhRecentPages.lastObject isEqualToString:clsName]) return;
    [dhRecentPages addObject:clsName];
    while (dhRecentPages.count > 30) [dhRecentPages removeObjectAtIndex:0];
    DHNoteLastAction([NSString stringWithFormat:@"打开页面 %@", clsName]);
}

static void DHScanShareThrottled(id vc) {
    if (!vc) return;
    NSString *name = NSStringFromClass([vc class]);
    // v1.30 (item b): never scan our own settings pages — the
    // v1.28 report showed the tick arming on
    // DHShareMenuSettingsViewController and scanning its 14
    // UISwitches. Any DH* class is ours.
    if ([name hasPrefix:@"DH"]) return;
    if (![name containsString:@"Share"] && ![name containsString:@"HalfScreen"]) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    // v1.6: panel / outer-container VCs scan on every layout (their
    // layouts are few, and the buttons may only appear on a later
    // one); other VCs keep the 0.5s throttle.
    BOOL isPanelVC = [name isEqualToString:@"AWESharePanelViewController"] ||
        [name isEqualToString:@"AWESharePanelContainerViewController"];
    if (!isPanelVC && vc == dhShareLastVC && now - dhShareLastScan < 0.5) return;
    dhShareLastScan = now;
    dhShareLastVC = vc;
    DHApplyShareButtonsFrom(vc, @"通用布局");
}

// v1.5 (SHARE_CHECK_v15 §5.2): keyWindow 0.5s tick, four-level
// funnel. v1.6: Level 1 finds the PANEL VC first (the contact VC is
// the half-screen fallback); Level 2 reads contentViewController
// only for the half-screen container and presentedController for
// the outer container (the old code read contentViewController for
// both, which the outer container does not have, so L2 never
// scanned the panel). Level 3 (only if 1+2 missed): whole-window
// text gate, early exit, 300 nodes / 12 levels hard cap; only a hit
// runs a full scan. v1.27: misses no longer disarm the tick (the
// comment long-press share panel opens AFTER the tick armed, so a
// miss-3 disarm killed it before the panel existed); the tick only
// stops when the panel has been closed for 10 consecutive misses
// (5s), or after 120 ticks (60s) total. Every arm/disarm is recorded.
static BOOL DHWindowHasShareText(void) {
    UIWindow *win = DHKeyWindow();
    if (!win) return NO;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:@[win, @0]];
    NSInteger seen = 0;
    while (stack.count) {
        NSArray *pair = stack.lastObject;
        [stack removeLastObject];
        UIView *v = pair[0];
        NSInteger depth = [pair[1] integerValue];
        if (++seen > 300 || depth > 12) return NO;
        NSString *t = nil;
        if ([v isKindOfClass:[UILabel class]]) t = [(UILabel *)v text];
        else if ([v isKindOfClass:[UIButton class]]) t = [(UIButton *)v currentTitle];
        if (t.length && ([t containsString:@"分享给"] || [t containsString:@"分享评论给"] || [t containsString:@"分别发送"] || [t containsString:@"建群"])) return YES;
        for (UIView *sub in v.subviews) [stack addObject:@[sub, @(depth + 1)]];
    }
    return NO;
}

// v1.26 (item 2): find ANY share-panel host in the VC tree — the
// comment long-press share panel's host class is not one of the two
// known classes, so the tick's exact-match L1/L2 never see it.
static UIViewController *DHFindSharePanelVC(UIViewController *root) {
    if (!root) return nil;
    NSString *name = NSStringFromClass([root class]);
    // v1.30 (item b): our own settings pages contain "Share" in
    // the name (DHShareMenuSettingsViewController) — never match
    // them, only keep recursing into their children/presented.
    if (![name hasPrefix:@"DH"] && [name containsString:@"Share"]) return root;
    for (UIViewController *child in root.childViewControllers) {
        UIViewController *found = DHFindSharePanelVC(child);
        if (found) return found;
    }
    if (root.presentedViewController) {
        UIViewController *found = DHFindSharePanelVC(root.presentedViewController);
        if (found) return found;
    }
    return nil;
}

static void DHShareTick(void) {
    if (!dhShareTickArmed) return;
    if (!DHShareHideEnabled() ||
        [UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        dhShareTickArmed = NO;
        dhShareTickDisarmReason = @"background/switch-off";
        DHRecordShareArmEvent(@"停用:background/switch-off");
        return;
    }
    dhShareTickCount++;
    if (dhShareTickCount > 120) {
        dhShareTickArmed = NO;
        dhShareTickDisarmReason = @"cap-120";
        DHRecordShareArmEvent(@"停用:cap-120");
        return;
    }
    UIViewController *root = DHKeyWindow().rootViewController;
    // v1.27: scan EVERY host, not first-only. The v1.26 diagnosis
    // showed the tick finding AWESharePanelViewController (whose
    // tree holds only the close button) and never reaching the
    // contact-list VC that owns the bottom buttons.
    NSMutableArray *hosts = [NSMutableArray array];
    id panelVC = DHFindVC(root, @"AWESharePanelViewController");
    if (panelVC) [hosts addObject:panelVC];
    id contactVC = DHFindVC(root, @"AWEIMShareContactListViewController");
    if (contactVC && ![hosts containsObject:contactVC]) [hosts addObject:contactVC];
    id anyShareVC = DHFindSharePanelVC(root);
    if (anyShareVC && ![hosts containsObject:anyShareVC]) [hosts addObject:anyShareVC];
    id halfContainer = DHFindVC(root, @"AWEIMHalfScreenContainerViewController");
    if (halfContainer) {
        id content = DHValueForKeySafe(halfContainer, @"contentViewController");
        if (content && ![hosts containsObject:content]) [hosts addObject:content];
        if (![hosts containsObject:halfContainer]) [hosts addObject:halfContainer];
    }
    id outerContainer = DHFindVC(root, @"AWESharePanelContainerViewController");
    if (outerContainer) {
        id presented = DHValueForKeySafe(outerContainer, @"presentedController");
        if (presented && ![hosts containsObject:presented]) [hosts addObject:presented];
        if (![hosts containsObject:outerContainer]) [hosts addObject:outerContainer];
    }
    if (hosts.count) {
        dhShareTickMisses = 0;
        for (id h in hosts) DHApplyShareButtonsFrom(h, @"keyWindow tick 多宿主");
    } else if (DHWindowHasShareText()) {
        dhShareTickMisses = 0;
        id top = DHTopViewController();
        if (top) DHApplyShareButtonsFrom(top, @"keyWindow tick L3");
    } else {
        dhShareTickMisses++;
        // v1.27: miss 不再停用 tick——评论长按分享面板在 tick 武装后才打开，
        // miss-3 停用会让它永远等不到面板。只在面板关闭后连续 miss 10 次
        // （5 秒）才停用；面板每次出现都会重新武装。
        if (dhShareTickMisses >= 10) {
            dhShareTickArmed = NO;
            dhShareTickDisarmReason = @"面板已关闭(连续miss 10次)";
            DHRecordShareArmEvent(@"停用:面板已关闭(连续miss 10次)");
            return;
        }
    }
    if (!dhShareTickArmed) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHShareTick();
    });
}


static void DHArmShareTick(NSString *trigger) {
    if (!DHShareHideEnabled()) return;
    if (dhShareTickArmed) {
        // Already running: just reset the miss counter and record
        // the new trigger — do NOT schedule a second tick loop.
        dhShareTickMisses = 0;
        dhShareTickArmedBy = [trigger copy];
        DHRecordShareArmEvent([NSString stringWithFormat:@"重武装:%@", trigger]);
        return;
    }
    dhShareTickArmed = YES;
    dhShareTickCount = 0;
    dhShareTickMisses = 0;
    dhShareTickDisarmReason = nil;
    dhShareTickArmedBy = [trigger copy];
    DHRecordShareArmEvent([NSString stringWithFormat:@"武装:%@", trigger]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHShareTick();
    });
}


// ---------- our own settings page (pushed from the Settings top row; modal fallback via DHOpenSettingsFrom) ----------
// ---------- v1.8: gesture action picker (scrollable bottom sheet) ----------
// dhPickGestureForZone used to present a UIAlertController actionSheet
// with 14 actions + cancel (15 rows). On iPhone that sheet is taller
// than the usable height, so its top is cut off and it covers the
// whole settings page (screenshot, v1.7 feedback 1). This sheet caps
// its height at 60% of the screen and scrolls the action list.
@interface DHGestureActionPickerViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, assign) NSInteger zone;
@property (nonatomic, assign) BOOL isLongPress;
@property (nonatomic, weak) UITableViewController *settingsVC;
@property (nonatomic, strong) UIView *sheetView;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation DHGestureActionPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    // v1.13: same window-trait match as the settings page (the
    // picker inherits the settings page's possibly light-forced
    // trait otherwise).
    DHSettingsThemeAttach(self);
    self.view.backgroundColor = [UIColor clearColor];
    self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    UIButton *dim = [UIButton buttonWithType:UIButtonTypeCustom];
    dim.frame = self.view.bounds;
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    [dim addTarget:self action:@selector(dhDismiss) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:dim];

    // v1.9: screen-CENTERED liquid-glass dialog (not a bottom sheet,
    // not an actionSheet): side margins, 24pt corners, systemMaterial
    // blur, max 70% of screen height, rows scroll inside.
    CGSize screen = [UIScreen mainScreen].bounds.size;
    NSArray *actions = DHAllActions();
    CGFloat rowH = 48;
    CGFloat titleH = 52;
    CGFloat cancelH = 52;
    CGFloat contentH = titleH + actions.count * rowH + cancelH;
    CGFloat sheetW = MIN(screen.width - 48, 380);
    CGFloat sheetH = MIN(contentH, screen.height * 0.7);
    CGFloat sheetX = (screen.width - sheetW) / 2;
    CGFloat sheetY = (screen.height - sheetH) / 2;
    UIView *sheet = [[UIView alloc] initWithFrame:CGRectMake(sheetX, sheetY, sheetW, sheetH)];
    sheet.backgroundColor = [UIColor clearColor];
    sheet.layer.cornerRadius = 24;
    sheet.layer.borderWidth = 0.5;
    sheet.layer.borderColor = [UIColor separatorColor].CGColor;
    sheet.clipsToBounds = YES;
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:DHEffectForWindowMode()];
    blur.frame = sheet.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    blur.layer.cornerRadius = 24;
    blur.clipsToBounds = YES;
    [sheet addSubview:blur];
    [self.view addSubview:sheet];
    self.sheetView = sheet;

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, sheetW, titleH)];
    title.text = [NSString stringWithFormat:@"%ld区 %@", (long)self.zone, self.isLongPress ? @"长按" : @"双击"];
    title.font = [UIFont boldSystemFontOfSize:17];
    title.textAlignment = NSTextAlignmentCenter;
    title.textColor = [UIColor labelColor];
    [sheet addSubview:title];

    UITableView *tv = [[UITableView alloc] initWithFrame:CGRectMake(0, titleH, sheetW, sheetH - titleH - cancelH) style:UITableViewStylePlain];
    tv.dataSource = self;
    tv.delegate = self;
    tv.rowHeight = rowH;
    tv.showsVerticalScrollIndicator = YES;
    tv.backgroundColor = [UIColor clearColor];
    [sheet addSubview:tv];
    self.tableView = tv;

    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    cancel.frame = CGRectMake(0, sheetH - cancelH, sheetW, cancelH);
    [cancel setTitle:@"取消" forState:UIControlStateNormal];
    cancel.titleLabel.font = [UIFont systemFontOfSize:17];
    [cancel setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
    [cancel addTarget:self action:@selector(dhDismiss) forControlEvents:UIControlEventTouchUpInside];
    [sheet addSubview:cancel];
    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0, sheetH - cancelH, sheetW, 0.5)];
    sep.backgroundColor = [UIColor separatorColor];
    [sheet addSubview:sep];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.sheetView.transform = CGAffineTransformMakeScale(0.95, 0.95);
    self.sheetView.alpha = 0;
    [UIView animateWithDuration:0.25 animations:^{
        self.sheetView.transform = CGAffineTransformIdentity;
        self.sheetView.alpha = 1;
    }];
}

- (void)dhDismiss {
    [UIView animateWithDuration:0.2 animations:^{
        self.sheetView.transform = CGAffineTransformMakeScale(0.95, 0.95);
        self.sheetView.alpha = 0;
    } completion:^(BOOL finished) {
        [self dismissViewControllerAnimated:NO completion:nil];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)DHAllActions().count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"DHGestureActionCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    cell.backgroundColor = [UIColor clearColor];
    NSString *action = DHAllActions()[(NSUInteger)indexPath.row];
    cell.textLabel.text = DHActionDisplayName(action);
    cell.textLabel.textAlignment = NSTextAlignmentCenter;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.accessoryType = [action isEqualToString:DHGestureAction(self.zone, self.isLongPress)] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *action = DHAllActions()[(NSUInteger)indexPath.row];
    DHSetGestureAction(self.zone, self.isLongPress, action);
    [self.settingsVC.tableView reloadData];
    [self dhDismiss];
}

@end

@interface DHSettingsViewController : UITableViewController
@end
static void DHHomeLeftSideRefresh(void);
static void DHFullscreenEntryRefresh(void);   // v1.69

// v1.63: the cell engine stays in DHSettingsViewController (every
// row keeps its tag, key and picker). DHSettingsListViewController
// shows any set of engine rows, regrouped under its own headers;
// DHSettingsMainViewController is the category list.
@interface DHSettingsListViewController : DHSettingsViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *groups;   // @{@"t": header, @"f": footer, @"i": @[@[@section, @row], ...]}
@property (nonatomic, copy) NSString *pageTitle;
@end
@interface DHSettingsMainViewController : UITableViewController <UITextFieldDelegate>
@end
@interface DHMediaSaveSettingsViewController : UITableViewController
@end
@interface DHAboutViewController : UITableViewController
@end

@implementation DHSettingsViewController

- (instancetype)init {
    // v1.16 (DY778 Fig 1): InsetGrouped cards, no header card — the
    // title stays in the nav bar, like DY778's main page.
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"DouyinHelper";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // v1.13: follow the key window's dark/light mode — Douyin's
    // settings navigation can force light appearance, which made
    // this page render light in dark mode. All colours below are
    // dynamic (systemBackground / grouped backgrounds / labelColor),
    // so matching the trait is enough.
    // v1.17 (item 4): re-apply the theme to all windows on open, so
    // a theme picked earlier is not lost when the app was relaunched
    // before any window existed.
    DHApplyAppearanceTheme();
    DHSettingsThemeAttach(self);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
}

- (void)dhDone {
    // v1.3: pushed from the Settings top row -> pop; modal (fallback or
    // the v1.63 two-finger gesture) -> dismiss.
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.firstObject != self) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (NSString *)zoneLabel:(NSInteger)row {
    NSInteger zone = row / 2 + 1;
    BOOL isLong = (row % 2) == 1;
    return [NSString stringWithFormat:@"%ld区 %@", (long)zone, isLong ? @"长按" : @"双击"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    // v1.4 (B): Subtitle style everywhere so each row can carry a
    // small explanation; SF Symbol icon per row, system colours only.
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DHCellSub"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"DHCellSub"];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.detailTextLabel.text = nil;
    cell.imageView.image = nil;
    cell.imageView.tintColor = DHIconTintColor();
    if (indexPath.section == 0) {
        // v1.16 (DY778 Fig 1): single nav row into the comment-settings
        // sub-page, with a "已开启·…/未开启" status subtitle.
        return DHSettingsNavCell(tableView, @"评论设置", DHCommentSettingsStatusText(), @"text.bubble");
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"隐藏“建群并发送”";
            cell.detailTextLabel.text = @"多选时只留“分别发送”，拉宽到整行";
            cell.imageView.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
            UISwitch *sw = [[UISwitch alloc] init];
            sw.on = DHShareHideEnabled();
            [sw addTarget:DHSortHelperShared() action:@selector(shareSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            return DHSettingsNavCell(tableView, @"分享面板功能行精简", @"逐项开关", @"square.and.arrow.up");
        }
    } else if (indexPath.section == 3) {
        // v1.15: DYKiller message list-top slimming.
        NSArray *titles = @[@"限时日常", @"好友大头像", @"互动消息"];
        NSArray *details = @[@"消息页列表顶部的限时日常", @"消息页列表顶部的好友大头像", @"消息页列表顶部的互动消息"];
        NSArray *keys = @[@"DouyinHelperMessageDailyMode", @"DouyinHelperMessageFriendAvatarMode", @"DouyinHelperMessageInteractionMode"];
        return DHSettingsModeCell(tableView, titles[indexPath.row], details[indexPath.row], @"message", DHDisplayModeForKey(keys[indexPath.row]));
    } else if (indexPath.section == 4) {
        // v1.15: DYKiller profile slimming (own profile only).
        if (indexPath.row == 11) return DHSettingsSwitchCell(tableView, @"隐藏作品空态引导", @"作品为空时的引导卡片", @"rectangle", DHPrefBool(@"DouyinHelperProfileHideEmptyGuide"), 225);
        NSArray *titles = @[@"顶栏·添加好友", @"顶栏·访客", @"顶栏·搜索图标", @"顶栏·侧栏图标", @"头像加号", @"切换账号箭头", @"抖音号下方胶囊行", @"数据行", @"编辑主页", @"功能区", @"发布引导横幅", @"作品空态引导", @"分页·作品", @"分页·日常", @"分页·收藏", @"分页·喜欢", @"分页·足迹", @"分页·评价"];
        NSArray *details = @[@"顶栏右侧添加好友入口", @"顶栏访客入口", @"顶栏搜索图标", @"顶栏左侧栏图标", @"头像右下角的加号", @"名字旁的切换账号箭头", @"抖音号下方的胶囊操作行", @"获赞 / 关注 / 粉丝一行", @"编辑主页入口", @"观看历史等功能区", @"发布引导横幅", @"作品为空时的引导卡片", @"作品分页", @"日常分页", @"收藏分页", @"喜欢分页", @"足迹分页", @"评价分页"];
        NSArray *keys = @[@"DouyinHelperProfileNavAddFriend", @"DouyinHelperProfileNavVisitor", @"DouyinHelperProfileNavSearch", @"DouyinHelperProfileNavMore", @"DouyinHelperProfileAvatarPlus", @"DouyinHelperProfileSwitchAccount", @"DouyinHelperProfileGenericCapsule", @"DouyinHelperProfileDataRow", @"DouyinHelperProfileEditProfile", @"DouyinHelperProfileShortcutRow", @"DouyinHelperProfileGuideBanner", @"", @"DouyinHelperProfileTabWorks", @"DouyinHelperProfileTabDaily", @"DouyinHelperProfileTabFavorites", @"DouyinHelperProfileTabLikes", @"DouyinHelperProfileTabFootprint", @"DouyinHelperProfileTabReview"];
        return DHSettingsModeCell(tableView, titles[indexPath.row], details[indexPath.row], @"person.crop.circle", DHDisplayModeForKey(keys[indexPath.row]));
    } else if (indexPath.section == 5) {
        // v1.19 (item 10): switch ON = HIDE this tab, OFF = show.
        // Default all OFF (all five shown). The stored keys already
        // mean "hide" (DouyinHelperHideBottomBar.*), so no stored
        // values change and nobody's tab bar flips on upgrade.
        NSArray *titles = @[@"朋友", @"商城", @"消息", @"我", @"拍摄"];
        NSArray *details = @[@"打开隐藏底栏“朋友”", @"打开隐藏底栏“商城”", @"打开隐藏底栏“消息”", @"打开隐藏底栏“我”（隐藏后设置入口也随之隐藏）", @"打开隐藏底栏“拍摄”"];
        NSArray *ids = @[@"homepage_familiar", @"homepage_mall", @"homepage_notification", @"homepage_profile", @"homepage_publish"];
        return DHSettingsSwitchCell(tableView, titles[indexPath.row], details[indexPath.row], @"rectangle.3.offgrid", DHBottomBarHidden(ids[indexPath.row]), 214 + indexPath.row);
    } else if (indexPath.section == 6) {
        // v1.15: DY778 appearance (theme + accent, structure only).
        if (indexPath.row == 0) {
            NSString *themeName = @"跟随系统";
            if ([DHAppearanceTheme() isEqualToString:@"light"]) themeName = @"浅色";
            else if ([DHAppearanceTheme() isEqualToString:@"dark"]) themeName = @"深色";
            return DHSettingsNavCell(tableView, @"主题", themeName, @"circle.lefthalf.filled");
        }
        if (indexPath.row == 2) {
            // v1.18 (item 13): global scale (DYYY port - one row
            // drives both the right rail and the nickname stack).
            return DHSettingsNavCell(tableView, @"设置全局缩放", DHGlobalScaleDisplayText(), @"magnifyingglass");
        }
        if (indexPath.row == 1) return DHSettingsNavCell(tableView, @"主题颜色", DHAccentOptions()[DHAccentIndex()][0], @"paintpalette");
        if (indexPath.row == 3) return DHSettingsNavCell(tableView, @"双指面板风格", DHPanelStyleName(DHPanelStyle()), @"square.on.square");
        return DHSettingsNavCell(tableView, @"主题", @"", @"circle.lefthalf.filled");
    } else if (indexPath.section == 7) {
        // v1.26: the four fullscreen switches are deleted (user
        // request) — duration is a 6-option picker row (row 6),
        // publish format a 3-option picker row (row 9).
        if (indexPath.row == 6) {
            return DHSettingsNavCell(tableView, @"显示视频时长", DHDurationStyleName(DHDurationStyle()), @"clock");
        }
        if (indexPath.row == 9) {
            return DHSettingsNavCell(tableView, @"发布时间显示方式", DHPublishFormatName(DHPublishFormat()), @"calendar");
        }
        if (indexPath.row == 10) {
            return DHSettingsNavCell(tableView, @"发布时间字号", [NSString stringWithFormat:@"%.0f pt", DHPublishFontSize()], @"textformat.size");
        }
        NSArray *titles = @[@"进度条常显", @"进度条只显示已播", @"屏蔽灵动岛", @"长按复制用户名", @"长按复制文案", @"复制评论去用户名", @"显示发布时间", @"显示地区"];
        NSArray *details = @[@"播放时进度条一直可见", @"进度条只显示已播放部分", @"不在灵动岛显示当前播放", @"长按作者名复制用户名", @"长按视频文案复制文字", @"复制评论时去掉开头的 @昵称:", @"视频左下角显示发布时间", @"视频左下角显示发布地区"];
        NSArray *tags = @[@204, @205, @206, @207, @208, @209, @228, @229];
        NSArray *ons = @[@(DHProgressAlwaysVisibleEnabled()), @(DHProgressPlayedOnlyEnabled()), @(DHBlockNowPlayingEnabled()), @(DHLongPressCopyNicknameEnabled()), @(DHLongPressCopyDescriptionEnabled()), @(DHCommentCopyWithoutNameEnabled()), @(DHShowPublishTimeEnabled()), @(DHShowPublishRegionEnabled())];
        NSInteger i = indexPath.row > 6 ? indexPath.row - 1 : indexPath.row;
        return DHSettingsSwitchCell(tableView, titles[i], details[i], @"wand.and.stars", [ons[i] boolValue], [tags[i] integerValue]);
    } else if (indexPath.section == 10) {
        if (indexPath.row == 0) {
            return DHSettingsSwitchCell(tableView, @"手势震动", @"执行已配置的手势动作时震动一次", @"waveform", DHGestureHapticsEnabled(), 105);
        }
        if (indexPath.row == 1) {
            return DHSettingsSwitchCell(tableView, @"屏蔽左滑展开左侧栏", @"禁止左滑手势展开左侧栏", @"sidebar.left", DHBlockSideBarSwipeEnabled(), 210);
        }
        // v1.19 (item 5): the report row opens the same diagnosis
        // the floating button shows; (item 8) the edge-width row.
        if (indexPath.row == 2) {
            return DHSettingsNavCell(tableView, @"诊断报告", @"查看 / 复制诊断报告", @"stethoscope");
        }
        if (indexPath.row == 3) {
            return DHSettingsSwitchCell(tableView, @"显示诊断悬浮按钮", @"打开后屏幕上显示“诊”悬浮按钮，默认不显示", @"plus.circle", DHShowDiagButtonEnabled(), 275);
        }
        if (indexPath.row == 4) {
            return DHSettingsNavCell(tableView, @"长按倍速边缘宽度", DHSpeedEdgeWidthDisplayText(), @"slider.horizontal.3");
        }
        // v1.20 (crash fix): table-stretch kill-switch, default OFF.
        // v1.21: profile-tab forced refresh kill-switch, default OFF.
        if (indexPath.row == 5) {
            return DHSettingsSwitchCell(tableView, @"主页分页强制刷新（实验）", @"默认关闭；分页移除下次打开主页时生效。打开后改分页设置会立即刷新主页", @"arrow.triangle.2.circlepath", DHProfileTabsForceRefreshEnabled(), 277);
        }
        // v1.28 (item 8): 视频全屏总开关，默认关（之前全屏是闪退嫌疑项，先让用户手动开）。
        if (indexPath.row == 7) {
            return DHSettingsSwitchCell(tableView, @"双指长按呼出设置", @"在首页两根手指同时长按，弹出本设置面板", @"hand.raised", DHTwoFingerSettingsEnabled(), 281);
        }
        if (indexPath.row == 6) {
            return DHSettingsSwitchCell(tableView, @"视频全屏", @"视频铺满整屏、底栏透明；默认关闭。打开后滑动或切页生效，关闭立即还原，不用重启", @"rectangle.expand.vertical", DHFullscreenOn(), 278);
        }
    } else if (indexPath.section == 11) {
        // v1.16 (item 3): 界面精简 sub-pages.
        if (indexPath.row == 0) {
            NSInteger hidden = DHChannelHiddenCount();
            NSString *sub = hidden > 0 ? [NSString stringWithFormat:@"已隐藏 %ld 个频道", (long)hidden] : @"逐项开关";
            return DHSettingsNavCell(tableView, @"顶部频道", sub, @"rectangle.3.offgrid");
        }
        if (indexPath.row == 1) {
            return DHSettingsNavCell(tableView, @"作品长按菜单", @"逐项开关", @"hand.tap");
        }
        if (indexPath.row == 3) {
            return DHSettingsSwitchCell(tableView, @"相关搜索背景透明", @"底部「相关搜索」条去掉灰底、变全透明；打开=隐藏灰底，关闭=恢复原色", @"magnifyingglass", DHRelatedBarTransparentEnabled(), 279);
        }
        if (indexPath.row == 4) {
            return DHSettingsSwitchCell(tableView, @"合集背景透明", @"底部「合集」条去掉灰底、变全透明；打开=隐藏灰底，关闭=恢复原色", @"square.stack", DHCollectionBarTransparentEnabled(), 280);
        }
        if (indexPath.row == 5) {
            return DHSettingsModeCell(tableView, @"左上角侧栏按钮", @"首页左上角的三横线按钮", @"line.3.horizontal", DHDisplayModeForKey(@"DouyinHelperHomeLeftSideMode"));
        }
        if (indexPath.row == 6) {
            return DHSettingsModeCell(tableView, @"全屏观看按钮", @"横屏视频中间的「全屏观看」", @"rectangle.landscape.rotate", DHDisplayModeForKey(@"DouyinHelperFullscreenEntryMode"));
        }
        return DHSettingsNavCell(tableView, @"评论长按菜单", @"逐项开关", @"text.bubble");
    } else if (indexPath.section == 12) {
        // v1.18 (item 12): privacy. Copy per the user's screenshots.
        if (indexPath.row == 0) return DHSettingsSwitchCell(tableView, @"屏蔽主页访客", @"启用后 当你进入别人主页时将不会上传访客记录！对方就看不到你访问了Ta的主页咯", @"eye.slash", DHBlockProfileVisitEnabled(), 273);
        if (indexPath.row == 2) return DHSettingsSwitchCell(tableView, @"屏蔽版本更新弹窗", @"不再弹出低版本的“立即升级”提示", @"arrow.up.circle", DHBlockUpgradeAlertEnabled(), 282);
        return DHSettingsSwitchCell(tableView, @"屏蔽聊天已读", @"启用后对方收不到已读回执；本地红点、tab 总数照常清除", @"envelope.badge", DHBlockChatReadReceiptEnabled(), 274);
    } else {
        NSInteger zone = indexPath.row / 2 + 1;
        BOOL isLong = (indexPath.row % 2) == 1;
        cell.textLabel.text = [self zoneLabel:indexPath.row];
        cell.detailTextLabel.text = DHActionDisplayName(DHGestureAction(zone, isLong));
        cell.imageView.image = [UIImage systemImageNamed:isLong ? @"hand.tap.fill" : @"hand.tap"];
        cell.imageView.tintColor = DHIconTintColor();   // v1.66: same colour as every other icon
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)dhPickDisplayModeWithTitle:(NSString *)title key:(NSString *)key refresh:(void (^)(void))refresh {
    DHShowModePicker(self, title, DHDisplayModeForKey(key), ^(NSInteger mode) {
        [DHDefaults() setObject:@(mode) forKey:key];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        [self.tableView reloadData];
    }, refresh);
}

- (void)dhPickAccent {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"主题颜色" message:@"图标、开关和面板卡片统一使用这个颜色" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *opts = DHAccentOptions();
    for (NSInteger i = 0; i < (NSInteger)opts.count; i++) {
        NSString *label = opts[i][0];
        if (i == DHAccentIndex()) label = [@"✓ " stringByAppendingString:label];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [DHDefaults() setObject:@(i) forKey:@"DouyinHelperAccentIndex"];
            [DHDefaults() synchronize]; DHPrefCacheReset();
            DHPostSettingsThemeChanged();
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}
- (void)dhPickPanelStyle {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"双指面板风格" message:@"液态玻璃需要 iOS 26 及以上，更低的系统用半透明材质代替" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < 2; i++) {
        NSString *label = DHPanelStyleName(i);
        if (i == DHPanelStyle()) label = [@"✓ " stringByAppendingString:label];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [DHDefaults() setObject:@(i) forKey:@"DouyinHelperPanelStyle"];
            [DHDefaults() synchronize]; DHPrefCacheReset();
            DHPostSettingsThemeChanged();
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dhPickTheme {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"主题" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *values = @[@"system", @"light", @"dark"];
    NSArray *names = @[@"跟随系统", @"浅色", @"深色"];
    for (NSInteger i = 0; i < 3; i++) {
        NSString *label = names[i];
        if ([values[i] isEqualToString:DHAppearanceTheme()]) label = [@"✓ " stringByAppendingString:label];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [DHDefaults() setObject:values[i] forKey:@"DouyinHelperAppearanceTheme"];
            [DHDefaults() synchronize]; DHPrefCacheReset();
            DHApplyAppearanceTheme();
            DHPostSettingsThemeChanged();
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dhPickSortMode {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"评论排序"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *modes = DHAllSortModes();
    for (NSString *mode in modes) {
        NSString *title = DHSortModeDisplayName(mode);
        if ([mode isEqualToString:DHSortMode()]) title = [@"✓ " stringByAppendingString:title];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            DHSetSortMode(mode);
            DHApplyCurrentSort();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DHApplyCurrentSort();
            });
            [self.tableView reloadData];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, 100, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)dhPickGlobalScale {
    // v1.18 (item 13): DYYY-style text input - empty means default.
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"设置全局缩放" message:@"输入缩放比例，如 1.2；不填恢复默认。右侧栏与昵称文案按此比例缩放，重启抖音后仍生效。" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"不填写默认";
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = [DHDefaults() stringForKey:@"DouyinHelperGlobalScale"] ?: @"";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"清除（恢复默认）" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
        [DHDefaults() removeObjectForKey:@"DouyinHelperGlobalScale"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        DHGlobalScaleRefreshAll();
        [self.tableView reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        NSString *text = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length) {
            CGFloat v = [text floatValue];
            if (v <= 0) { DHShowToast(@"请输入大于 0 的数字"); return; }
            if (v > 3.0) { DHShowToast(@"最大 3.0，已按 3.0 保存"); text = @"3.0"; }
            [DHDefaults() setObject:text forKey:@"DouyinHelperGlobalScale"];
        } else {
            [DHDefaults() removeObjectForKey:@"DouyinHelperGlobalScale"];
        }
        [DHDefaults() synchronize]; DHPrefCacheReset();
        DHGlobalScaleRefreshAll();
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dhPickDurationStyle {
    NSArray *options = @[@"关闭", @"两端", @"右端 · 上方", @"右端 · 下方", @"两端 · 上方", @"两端 · 下方"];
    __weak typeof(self) weakSelf = self;
    [DHGlassOptionPanelViewController showFrom:self title:@"显示视频时长" options:options current:DHDurationStyle() onSelect:^(NSInteger index) {
        [DHDefaults() setInteger:index forKey:@"DouyinHelperShowVideoDurationStyle"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        DHProgressRefreshAll();
        DHDurationRefreshAll();
        [weakSelf.tableView reloadData];
    }];
}
- (void)dhPickSpeedEdgeWidth {
    // v1.19 (item 8): long-press speed edge-strip width, each side.
    // Default 40pt; 0 disables edge speed entirely.
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"长按倍速边缘宽度" message:@"左右各多宽的窄条里长按才触发倍速（默认 40pt）；填 0 关闭边缘倍速。中间长按走长按菜单/四区手势。" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"不填写默认 40pt";
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        CGFloat w = DHSpeedEdgeWidth();
        tf.text = w > 0 ? [NSString stringWithFormat:@"%.0f", w] : @"";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"清除（恢复默认 40pt）" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
        [DHDefaults() removeObjectForKey:@"DouyinHelperSpeedEdgeWidth"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        [self.tableView reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        NSString *text = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length) {
            CGFloat v = [text floatValue];
            if (v < 0) { DHShowToast(@"请输入大于等于 0 的数字"); return; }
            if (v > 150) { DHShowToast(@"最大 150，已按 150 保存"); text = @"150"; }
            [DHDefaults() setObject:text forKey:@"DouyinHelperSpeedEdgeWidth"];
        } else {
            [DHDefaults() removeObjectForKey:@"DouyinHelperSpeedEdgeWidth"];
        }
        [DHDefaults() synchronize]; DHPrefCacheReset();
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dhPublishFontSliderChanged:(UISlider *)slider {
    // v1.64: snap to whole points and only act when the value really
    // changes. v1.28–v1.63 reloaded the settings table under the alert
    // on every pixel of travel, which made the alert flicker.
    CGFloat v = roundf(slider.value);
    if (fabs(slider.value - v) > 0.001) slider.value = (float)v;
    if (fabs(DHPublishFontSize() - v) < 0.01 && [DHPrefObject(@"DouyinHelperPublishTimeFontSize") respondsToSelector:@selector(doubleValue)]) return;
    UILabel *label = objc_getAssociatedObject(slider, &kDHPublishFontLabelKey);
    if (label) label.text = [NSString stringWithFormat:@"%.0f pt", v];
    [DHDefaults() setObject:@(v) forKey:@"DouyinHelperPublishTimeFontSize"];
    DHPrefCacheReset();
    DHRefreshPublishInfo();
}

- (void)dhPickPublishFontSize {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"发布时间字号" message:nil preferredStyle:UIAlertControllerStyleAlert];
    // v1.64: a real content controller with Auto Layout, so the value
    // and the slider are centred in the alert (v1.28 passed a fixed
    // 250pt UIView, which sat off-centre).
    UIViewController *content = [[UIViewController alloc] init];
    content.preferredContentSize = CGSizeMake(270, 72);
    UILabel *valueLabel = [[UILabel alloc] init];
    valueLabel.textAlignment = NSTextAlignmentCenter;
    valueLabel.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightSemibold];
    valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    UISlider *slider = [[UISlider alloc] init];
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    slider.minimumValue = 10;
    slider.maximumValue = 20;
    slider.value = (float)roundf(DHPublishFontSize());
    slider.continuous = YES;
    valueLabel.text = [NSString stringWithFormat:@"%.0f pt", slider.value];
    objc_setAssociatedObject(slider, &kDHPublishFontLabelKey, valueLabel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [slider addTarget:self action:@selector(dhPublishFontSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [content.view addSubview:valueLabel];
    [content.view addSubview:slider];
    [NSLayoutConstraint activateConstraints:@[
        [valueLabel.topAnchor constraintEqualToAnchor:content.view.topAnchor constant:4],
        [valueLabel.centerXAnchor constraintEqualToAnchor:content.view.centerXAnchor],
        [slider.topAnchor constraintEqualToAnchor:valueLabel.bottomAnchor constant:8],
        [slider.leadingAnchor constraintEqualToAnchor:content.view.leadingAnchor constant:20],
        [slider.trailingAnchor constraintEqualToAnchor:content.view.trailingAnchor constant:-20],
        [slider.centerXAnchor constraintEqualToAnchor:content.view.centerXAnchor],
    ]];
    [alert setValue:content forKey:@"contentViewController"];
    __weak typeof(self) weakSelf = self;
    UIAlertAction *reset = [UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [DHDefaults() removeObjectForKey:@"DouyinHelperPublishTimeFontSize"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        DHRefreshPublishInfo();
        [weakSelf.tableView reloadData];
    }];
    UIAlertAction *done = [UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [DHDefaults() synchronize];
        [weakSelf.tableView reloadData];   // the "xx pt" value, once
    }];
    [alert addAction:reset];
    [alert addAction:done];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dhPickPublishFormat {
    NSArray *options = @[@"完整日期", @"短日期", @"相对时间"];
    NSArray *values = @[@"full", @"short", @"relative"];
    NSInteger current = [values indexOfObject:DHPublishFormat()];
    __weak typeof(self) weakSelf = self;
    [DHGlassOptionPanelViewController showFrom:self title:@"发布时间显示方式" options:options current:current onSelect:^(NSInteger index) {
        [DHDefaults() setObject:values[index] forKey:@"DouyinHelperPublishTimeFormat"];
        [DHDefaults() synchronize]; DHPrefCacheReset();
        DHRefreshPublishInfo();
        [weakSelf.tableView reloadData];
    }];
}

- (void)dhPickGestureForZone:(NSInteger)zone isLongPress:(BOOL)isLongPress {
    // v1.8: custom scrollable bottom sheet (max 60% screen height).
    // The old UIAlertController actionSheet had 15 rows and its top
    // was cut off while covering the whole settings page.
    DHGestureActionPickerViewController *picker = [[DHGestureActionPickerViewController alloc] init];
    picker.zone = zone;
    picker.isLongPress = isLongPress;
    picker.settingsVC = self;
    picker.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [self presentViewController:picker animated:NO completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        DHCommentSettingsViewController *sub = [[DHCommentSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:sub animated:YES];
    } else if (indexPath.section == 2 && indexPath.row == 1) {
        DHShareMenuSettingsViewController *sub = [[DHShareMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:sub animated:YES];
    } else if (indexPath.section == 3) {
        NSArray *keys = @[@"DouyinHelperMessageDailyMode", @"DouyinHelperMessageFriendAvatarMode", @"DouyinHelperMessageInteractionMode"];
        NSArray *titles = @[@"限时日常", @"好友大头像", @"互动消息"];
        [self dhPickDisplayModeWithTitle:titles[indexPath.row] key:keys[indexPath.row] refresh:^{ DHMessageCleanRefreshAll(); }];
    } else if (indexPath.section == 4 && indexPath.row != 11) {
        NSArray *keys = @[@"DouyinHelperProfileNavAddFriend", @"DouyinHelperProfileNavVisitor", @"DouyinHelperProfileNavSearch", @"DouyinHelperProfileNavMore", @"DouyinHelperProfileAvatarPlus", @"DouyinHelperProfileSwitchAccount", @"DouyinHelperProfileGenericCapsule", @"DouyinHelperProfileDataRow", @"DouyinHelperProfileEditProfile", @"DouyinHelperProfileShortcutRow", @"DouyinHelperProfileGuideBanner", @"", @"DouyinHelperProfileTabWorks", @"DouyinHelperProfileTabDaily", @"DouyinHelperProfileTabFavorites", @"DouyinHelperProfileTabLikes", @"DouyinHelperProfileTabFootprint", @"DouyinHelperProfileTabReview"];
        NSArray *titles = @[@"顶栏·添加好友", @"顶栏·访客", @"顶栏·搜索图标", @"顶栏·侧栏图标", @"头像加号", @"切换账号箭头", @"抖音号下方胶囊行", @"数据行", @"编辑主页", @"功能区", @"发布引导横幅", @"作品空态引导", @"分页·作品", @"分页·日常", @"分页·收藏", @"分页·喜欢", @"分页·足迹", @"分页·评价"];
        [self dhPickDisplayModeWithTitle:titles[indexPath.row] key:keys[indexPath.row] refresh:^{ DHProfileCleanRefreshAll(); }];
    } else if (indexPath.section == 6) {
        if (indexPath.row == 0) [self dhPickTheme];
        else if (indexPath.row == 1) [self dhPickAccent];
        else if (indexPath.row == 2) [self dhPickGlobalScale];
        else if (indexPath.row == 3) [self dhPickPanelStyle];
    } else if (indexPath.section == 7) {
        if (indexPath.row == 6) [self dhPickDurationStyle];
        else if (indexPath.row == 9) [self dhPickPublishFormat];
        else if (indexPath.row == 10) [self dhPickPublishFontSize];
    } else if (indexPath.section == 9) {
        [self dhPickGestureForZone:(indexPath.row / 2 + 1) isLongPress:(indexPath.row % 2) == 1];
    } else if (indexPath.section == 10) {
        // v1.19 (item 5): report row; (item 8) edge-width picker.
        if (indexPath.row == 2) DHShowDiagnosis();
        else if (indexPath.row == 4) [self dhPickSpeedEdgeWidth];
    } else if (indexPath.section == 11) {
        if (indexPath.row == 0) {
            DHChannelSettingsViewController *sub = [[DHChannelSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        } else if (indexPath.row == 1) {
            DHWorkMenuSettingsViewController *sub = [[DHWorkMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        } else if (indexPath.row == 2) {
            DHCommentMenuSettingsViewController *sub = [[DHCommentMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        } else if (indexPath.row == 5) {
            [self dhPickDisplayModeWithTitle:@"左上角侧栏按钮" key:@"DouyinHelperHomeLeftSideMode" refresh:^{ DHHomeLeftSideRefresh(); }];
        } else if (indexPath.row == 6) {
            [self dhPickDisplayModeWithTitle:@"全屏观看按钮" key:@"DouyinHelperFullscreenEntryMode" refresh:^{ DHFullscreenEntryRefresh(); }];
        }
    }
}

@end

// ---------- settings pages (v1.63) ----------
// A list page shows engine rows regrouped under its own headers. The
// index translation keeps every row's original switch tag, key and
// picker behaviour, so nothing a user set changes.
@implementation DHSettingsListViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.pageTitle ?: @"设置";
    self.navigationItem.rightBarButtonItem = nil;
}
- (NSIndexPath *)dhRealPath:(NSIndexPath *)ip {
    NSArray *pair = self.groups[ip.section][@"i"][ip.row];
    return [NSIndexPath indexPathForRow:[pair[1] integerValue] inSection:[pair[0] integerValue]];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)self.groups.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self.groups[section][@"i"] count];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSString *t = self.groups[section][@"t"];
    return t.length ? t : nil;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    NSString *f = self.groups[section][@"f"];
    return f.length ? f : nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [super tableView:tableView cellForRowAtIndexPath:[self dhRealPath:indexPath]];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [super tableView:tableView didSelectRowAtIndexPath:[self dhRealPath:indexPath]];
}
@end

static NSArray *DHRows(NSInteger section, NSArray<NSNumber *> *rows) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSNumber *r in rows) [out addObject:@[@(section), r]];
    return out;
}
static NSArray *DHRowRange(NSInteger section, NSInteger count) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSInteger r = 0; r < count; r++) [out addObject:@[@(section), @(r)]];
    return out;
}

// Pages, by id. Engine sections: 2 分享, 3 消息, 4 主页, 5 底栏, 6 外观,
// 7 视频增强, 9 四区手势, 10 工具, 11 界面精简, 12 隐私.
static NSArray<NSDictionary *> *DHSettingsPage(NSInteger page) {
    switch (page) {
        case 0: return @[
            @{@"t": @"进度条", @"f": @"时长显示在进度条旁，播放页立即生效。", @"i": DHRows(7, @[@0, @1, @6])},
            @{@"t": @"发布信息", @"f": @"显示在视频左下角，播放页立即生效。", @"i": DHRows(7, @[@7, @8, @9, @10])},
            @{@"t": @"播放", @"f": @"视频全屏默认关闭，关掉立即还原。长按倍速只在左右边缘窄条里触发，填 0 关闭。全屏观看按钮：隐藏只是看不见、点原位置照样进横屏；移除连按钮一起去掉。", @"i": @[@[@10, @6], @[@10, @4], @[@7, @2], @[@11, @6]]},
            @{@"t": @"长按复制", @"f": @"", @"i": DHRows(7, @[@3, @4, @5])},
            @{@"t": @"底部条", @"f": @"打开 = 去掉灰底变全透明，关闭 = 恢复原色。", @"i": DHRows(11, @[@3, @4])},
        ];
        case 2: return @[
            @{@"t": @"双击 / 长按", @"f": @"在播放页双击 / 长按屏幕的四个区域，可分别指定操作；选“默认”时保持抖音原生行为。", @"i": DHRowRange(9, 8)},
            @{@"t": @"反馈", @"f": @"执行已配置的手势动作时震动一次；默认动作不震动。", @"i": @[@[@10, @0]]},
        ];
        case 3: return @[
            @{@"t": @"", @"f": @"多选联系人时，底部只留“分别发送”并拉宽到整行；分享面板功能行在子页里逐项开关。", @"i": DHRowRange(2, 2)},
        ];
        case 4: return @[
            @{@"t": @"顶部", @"f": @"首次打开首页时自动记录全部频道。左上角按钮：隐藏只藏图标、点原位置照样能打开侧栏；移除连按钮一起去掉。", @"i": @[@[@11, @0], @[@11, @5]]},
            @{@"t": @"底栏", @"f": @"打开隐藏该项，关闭显示。隐藏后剩余按钮自动均分；“我”隐藏后设置入口也随之隐藏。", @"i": DHRowRange(5, 5)},
            @{@"t": @"侧栏", @"f": @"", @"i": @[@[@10, @1]]},
        ];
        case 5: return @[
            @{@"t": @"", @"f": @"首次打开对应菜单时自动记录全部项目，再逐项开关。", @"i": DHRows(11, @[@1, @2])},
        ];
        case 6: return @[
            @{@"t": @"列表顶部", @"f": @"隐藏保留占位、只看不见；移除连占位一起去掉。", @"i": DHRowRange(3, 3)},
        ];
        case 7: return @[
            @{@"t": @"自己的主页", @"f": @"只对自己的个人主页生效；改动后返回主页即生效。", @"i": DHRowRange(4, 18)},
            @{@"t": @"实验", @"f": @"", @"i": @[@[@10, @5]]},
        ];
        case 8: return @[
            @{@"t": @"隐私", @"f": @"屏蔽主页访客：进入别人主页时不上传访客记录；屏蔽聊天已读：只拦已读回执的发送，本地红点、tab 总数照常清除。", @"i": DHRowRange(12, 2)},
            @{@"t": @"弹窗", @"f": @"只是不显示弹窗；低版本被服务器拦下的登录、发布等操作仍会失败。", @"i": @[@[@12, @2]]},
        ];
        case 9: return @[
            @{@"t": @"外观", @"f": @"主题颜色统一图标、开关和卡片；双指面板可选毛玻璃或液态玻璃。全局缩放作用于右侧栏与昵称文案。", @"i": DHRows(6, @[@0, @1, @3, @2])},
            @{@"t": @"呼出设置", @"f": @"在首页两根手指同时按住约半秒即可打开；只认两根手指，单指的长按、倍速和四区手势照常。", @"i": @[@[@10, @7]]},
        ];
        default: return @[
            @{@"t": @"", @"f": @"诊断报告记录各功能的运行情况，出问题时复制给开发者。", @"i": DHRows(10, @[@2, @3])},
        ];
    }
}

static NSString *DHGestureConfiguredText(void) {
    NSInteger n = 0;
    for (NSInteger z = 1; z <= 4; z++) {
        if (![DHGestureAction(z, NO) isEqualToString:@"default"]) n++;
        if (![DHGestureAction(z, YES) isEqualToString:@"default"]) n++;
    }
    return n == 0 ? @"未配置" : [NSString stringWithFormat:@"已配置 %ld/8", (long)n];
}

// Main page: categories in four groups. Rows: @[title, icon, page id]
// (page id >= 0 a list page, -1 comment settings, -2 media save, -3 about).
static NSArray<NSDictionary *> *DHSettingsMainLayout(void) {
    return @[
        @{@"t": @"播放", @"r": @[@[@"播放与视频", @"play.rectangle", @0], @[@"四区手势", @"hand.tap", @2]]},
        @{@"t": @"互动", @"r": @[@[@"评论", @"text.bubble", @-1], @[@"分享", @"square.and.arrow.up", @3], @[@"媒体保存", @"arrow.down.circle", @-2]]},
        @{@"t": @"界面精简", @"r": @[@[@"首页与底栏", @"rectangle.3.offgrid", @4], @[@"长按菜单", @"list.bullet.rectangle", @5], @[@"消息页", @"message", @6], @[@"个人主页", @"person.crop.circle", @7]]},
        @{@"t": @"其他", @"r": @[@[@"隐私与弹窗", @"eye.slash", @8], @[@"外观与呼出", @"paintpalette", @9], @[@"诊断", @"stethoscope", @10], @[@"关于插件", @"info.circle", @-3]]},
    ];
}
static NSString *DHSettingsMainSubtitle(NSInteger page) {
    switch (page) {
        case -1: return DHCommentSettingsStatusText();
        case 0: return @"进度条 · 发布信息 · 全屏 · 倍速 · 复制";
        case 2: return DHGestureConfiguredText();
        case 3: return DHShareHideEnabled() ? @"隐藏建群并发送 · 已开启" : @"建群按钮 · 功能行";
        case -2: return @"作品 · 评论 · 聊天表情";
        case 4: {
            NSInteger h = DHChannelHiddenCount();
            return h > 0 ? [NSString stringWithFormat:@"已隐藏 %ld 个频道", (long)h] : @"顶部频道 · 底栏 · 侧栏";
        }
        case 5: return @"作品 · 评论长按菜单";
        case 6: return @"列表顶部精简";
        case 7: return @"顶栏 · 数据行 · 分页";
        case 8: {
            NSInteger n = (DHBlockProfileVisitEnabled() ? 1 : 0) + (DHBlockChatReadReceiptEnabled() ? 1 : 0) + (DHBlockUpgradeAlertEnabled() ? 1 : 0);
            return n ? [NSString stringWithFormat:@"已开启 %ld 项", (long)n] : @"访客 · 已读 · 更新弹窗";
        }
        case 9: {
            NSString *t = DHAppearanceTheme();
            return [t isEqualToString:@"light"] ? @"浅色" : ([t isEqualToString:@"dark"] ? @"深色" : @"跟随系统");
        }
        case 10: return @"诊断报告 · 悬浮按钮";
        default: return [@"v" stringByAppendingString:DH_PLUGIN_VERSION];
    }
}

// v1.67: search index over every engine row reachable from the
// category pages: title, the row's address, its category, and whether
// it is a switch that is on (for the header's "N 项设置 · M 项已开启").
static NSArray<NSDictionary *> *DHSettingsSearchIndex(void) {
    static DHSettingsViewController *eng = nil;
    if (!eng) eng = [[DHSettingsViewController alloc] init];
    UITableView *tv = eng.tableView;
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *g in DHSettingsMainLayout()) {
        for (NSArray *r in g[@"r"]) {
            NSInteger page = [r[2] integerValue];
            if (page < 0) continue;
            for (NSDictionary *grp in DHSettingsPage(page)) {
                for (NSArray *pair in grp[@"i"]) {
                    NSString *key = [NSString stringWithFormat:@"%@-%@", pair[0], pair[1]];
                    if ([seen containsObject:key]) continue;
                    [seen addObject:key];
                    UITableViewCell *cell = nil;
                    @try { cell = [eng tableView:tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:[pair[1] integerValue] inSection:[pair[0] integerValue]]]; } @catch (NSException *e) { cell = nil; }
                    NSString *title = cell.textLabel.text;
                    if (!title.length) continue;
                    [out addObject:@{@"t": title, @"d": cell.detailTextLabel.text ?: @"", @"p": pair, @"c": r[0], @"page": @(page)}];
                }
            }
        }
    }
    return out;
}

// v1.7-6 (item 5): the signed-in user's nickname + avatar for the panel
// header. Probed from account services, else cached from the user's
// own profile page the last time it was opened.
static NSString *DHUserAvatarURL(id user) {
    for (NSString *k in @[@"avatarMedium", @"avatarThumb", @"avatarLarger", @"avatar168x168", @"avatar300x300"]) {
        id m = DHValueForKeySafe(user, k);
        id l = DHValueForKeySafe(m, @"URLList") ?: DHValueForKeySafe(m, @"urlList");
        if ([l isKindOfClass:[NSArray class]] && [l count] && [[l firstObject] isKindOfClass:[NSString class]]) return [l firstObject];
    }
    return nil;
}
// v1.7-7: avatar bytes kept on disk so the panel shows it instantly
static NSString *DHMeAvatarFile(void) {
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    return [dir stringByAppendingPathComponent:@"DouyinHelperMeAvatar.img"];
}
static void DHPrefetchMeAvatar(NSString *url, void (^done)(UIImage *img)) {
    NSURL *u = url.length ? [NSURL URLWithString:url] : nil;
    if (!u) return;
    [[[NSURLSession sharedSession] dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        UIImage *img = d.length ? [UIImage imageWithData:d] : nil;
        if (!img) return;
        [d writeToFile:DHMeAvatarFile() atomically:YES];
        [DHDefaults() setObject:url forKey:@"DouyinHelperMeAvatarSaved"];
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(img); });
    }] resume];
}
static void DHCacheMeUser(id user) {
    if (!user) return;
    NSString *nick = DHValueForKeySafe(user, @"nickname");
    NSString *av = DHUserAvatarURL(user);
    if ([nick isKindOfClass:[NSString class]] && nick.length) [DHDefaults() setObject:nick forKey:@"DouyinHelperMeNick"];
    if (av.length) {
        [DHDefaults() setObject:av forKey:@"DouyinHelperMeAvatar"];
        if (![[DHDefaults() stringForKey:@"DouyinHelperMeAvatarSaved"] isEqualToString:av]) DHPrefetchMeAvatar(av, nil);
    }
}
static id DHProbeCurrentUser(void) {
    NSArray *classes = @[@"AWEUserService", @"TTAccount", @"TTAccountManager", @"AWEAccountManager", @"IESAccountManager", @"AWEUserManager"];
    NSArray *shared = @[@"sharedInstance", @"defaultService", @"sharedService", @"sharedManager", @"shared"];
    NSArray *getters = @[@"currentUser", @"currentUserModel", @"curUser", @"user", @"userModel"];
    for (NSString *cn in classes) {
        Class c = NSClassFromString(cn);
        if (!c) continue;
        @try {
            for (NSString *g in getters) {
                SEL sg = NSSelectorFromString(g);
                if ([c respondsToSelector:sg]) { id u = ((id (*)(id, SEL))objc_msgSend)(c, sg); if (DHValueForKeySafe(u, @"nickname")) return u; }
            }
            for (NSString *sn in shared) {
                SEL ss = NSSelectorFromString(sn);
                if (![c respondsToSelector:ss]) continue;
                id inst = ((id (*)(id, SEL))objc_msgSend)(c, ss);
                for (NSString *g in getters) {
                    SEL sg = NSSelectorFromString(g);
                    if ([inst respondsToSelector:sg]) { id u = ((id (*)(id, SEL))objc_msgSend)(inst, sg); if (DHValueForKeySafe(u, @"nickname")) return u; }
                }
            }
        } @catch (NSException *e) {}
    }
    return nil;
}
static void DHRelayoutTree(UIView *v, int depth) {
    if (!v || depth > 4) return;
    [v setNeedsLayout];
    for (UIView *s in v.subviews) DHRelayoutTree(s, depth + 1);
}
static void DHRelayoutVisibleCells(UITableView *tv) {
    for (UITableViewCell *c in tv.visibleCells) { DHRelayoutTree(c, 0); [c layoutIfNeeded]; }
}
// v1.7-6 (items 3/4): soft blur band whose edge fades out (no hard line)
static UIVisualEffectView *DHSoftFadeBand(BOOL fromTop, CGFloat strength) {
    UIVisualEffectView *fade = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    fade.userInteractionEnabled = NO;
    fade.alpha = strength;
    CAGradientLayer *m = [CAGradientLayer layer];
    NSMutableArray *cols = [NSMutableArray array];
    NSMutableArray *locs = [NSMutableArray array];
    for (int i = 0; i <= 10; i++) {   // smoothstep falloff
        CGFloat t = i / 10.0;
        CGFloat a = 1 - t * t * (3 - 2 * t);
        [cols addObject:(__bridge id)[UIColor colorWithWhite:0 alpha:a].CGColor];
        [locs addObject:@(t)];
    }
    m.colors = cols; m.locations = locs;
    m.startPoint = CGPointMake(0.5, fromTop ? 0 : 1);
    m.endPoint = CGPointMake(0.5, fromTop ? 1 : 0);
    fade.layer.mask = m;
    return fade;
}

@implementation DHSettingsMainViewController
- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"DouyinHelper";
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DHApplyAppearanceTheme();
    DHSettingsThemeAttach(self);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
    if (DHSettingsIsFloating(self)) [self dhBuildFloatingChrome];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (DHSettingsIsFloating(self)) [self dhBuildFloatingChrome];   // counts + theme colour
    [self.tableView reloadData];   // subtitles reflect changes made in sub-pages
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self dhPinChrome];
    UIView *h = self.tableView.tableHeaderView;
    if (h && fabs(CGRectGetWidth(h.frame) - CGRectGetWidth(self.tableView.bounds)) > 0.5) {
        CGRect f = h.frame; f.size.width = CGRectGetWidth(self.tableView.bounds); h.frame = f;
        self.tableView.tableHeaderView = h;
        UIView *ft = self.tableView.tableFooterView;
        if (ft) { CGRect ff = ft.frame; ff.size.width = f.size.width; ft.frame = ff; self.tableView.tableFooterView = ft; }
    }
}
// v1.67 (item 1): XUU-style chrome inside the floating card - a header
// card (badge, name, version, setting counts, close button), a search
// capsule, and a bottom row of quick entries.
- (void)dhBuildFloatingChrome {
    CGFloat W = MAX(CGRectGetWidth(self.tableView.bounds), 300);
    UIColor *accent = DHIconTintColor();
    // v1.68: count rows straight from the page layout; the cell-rendering
    // search index is only built when a search is actually run.
    NSMutableSet *uniq = [NSMutableSet set];
    for (NSDictionary *g in DHSettingsMainLayout()) for (NSArray *r in g[@"r"]) {
        NSInteger page = [r[2] integerValue];
        if (page < 0) continue;
        for (NSDictionary *grp in DHSettingsPage(page)) for (NSArray *pair in grp[@"i"]) [uniq addObject:[NSString stringWithFormat:@"%@-%@", pair[0], pair[1]]];
    }

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 152)];
    UIView *card = DHPanelCardBackgroundViewR(18);
    card.tag = 0;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:card];

    UIView *badge = [[UIView alloc] init];
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    badge.layer.cornerRadius = 22;
    badge.clipsToBounds = YES;
    CAGradientLayer *bg = [CAGradientLayer layer];
    bg.frame = CGRectMake(0, 0, 44, 44);
    bg.colors = @[(__bridge id)accent.CGColor, (__bridge id)[accent colorWithAlphaComponent:0.55].CGColor];
    bg.startPoint = CGPointMake(0, 0); bg.endPoint = CGPointMake(1, 1);
    [badge.layer addSublayer:bg];
    UILabel *mono = [[UILabel alloc] init];
    mono.translatesAutoresizingMaskIntoConstraints = NO;
    mono.text = @"DH";
    mono.font = [UIFont systemFontOfSize:17 weight:UIFontWeightHeavy];
    mono.textColor = [UIColor whiteColor];
    [badge addSubview:mono];

    UILabel *name = [[UILabel alloc] init];
    id meUser = DHProbeCurrentUser();
    if (meUser) DHCacheMeUser(meUser);
    NSString *meNick = [DHDefaults() stringForKey:@"DouyinHelperMeNick"];
    NSString *meAvatar = [DHDefaults() stringForKey:@"DouyinHelperMeAvatar"];
    name.text = meNick.length ? meNick : @"DouYinHelper";
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    if (meAvatar.length) {
        // v1.7-7: pinned to the 44pt badge (autoresizing from a zero-size
        // badge had doubled it to 88pt, so it looked zoomed in)
        UIImageView *avatar = [[UIImageView alloc] init];
        avatar.translatesAutoresizingMaskIntoConstraints = NO;
        avatar.contentMode = UIViewContentModeScaleAspectFill;
        avatar.clipsToBounds = YES;
        [badge addSubview:avatar];
        [NSLayoutConstraint activateConstraints:@[
            [avatar.leadingAnchor constraintEqualToAnchor:badge.leadingAnchor],
            [avatar.trailingAnchor constraintEqualToAnchor:badge.trailingAnchor],
            [avatar.topAnchor constraintEqualToAnchor:badge.topAnchor],
            [avatar.bottomAnchor constraintEqualToAnchor:badge.bottomAnchor],
        ]];
        NSData *cached = [NSData dataWithContentsOfFile:DHMeAvatarFile()];
        UIImage *cimg = cached.length ? [UIImage imageWithData:cached] : nil;
        if (cimg) { avatar.image = cimg; mono.hidden = YES; }
        if (!cimg || ![[DHDefaults() stringForKey:@"DouyinHelperMeAvatarSaved"] isEqualToString:meAvatar]) {
            __weak UIImageView *wa = avatar;
            __weak UILabel *wm = mono;
            DHPrefetchMeAvatar(meAvatar, ^(UIImage *img) { wa.image = img; wm.hidden = YES; });
        }
    }
    name.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    name.textColor = [UIColor whiteColor];
    UILabel *ver = [[UILabel alloc] init];
    ver.text = [NSString stringWithFormat:@"DouYinHelper v%@", DH_PLUGIN_VERSION];
    ver.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    ver.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    UILabel *stat = [[UILabel alloc] init];
    NSMutableAttributedString *st = [[NSMutableAttributedString alloc] initWithString:@"● " attributes:@{NSForegroundColorAttributeName: [UIColor systemGreenColor], NSFontAttributeName: [UIFont systemFontOfSize:8]}];
    [st appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%lu 项设置 · 双指长按呼出", (unsigned long)uniq.count] attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.75], NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightMedium]}]];
    stat.attributedText = st;
    UIView *pill = [[UIView alloc] init];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    pill.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    pill.layer.cornerRadius = 10;
    stat.translatesAutoresizingMaskIntoConstraints = NO;
    [pill addSubview:stat];
    UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[name, ver]];
    texts.axis = UILayoutConstraintAxisVertical;
    texts.spacing = 1;
    texts.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    close.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
    close.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    close.layer.cornerRadius = 14;
    [close addTarget:self action:@selector(dhDone) forControlEvents:UIControlEventTouchUpInside];

    for (UIView *v in @[badge, texts, pill, close]) [DHCardHost(card) addSubview:v];

    UISearchTextField *search = [[UISearchTextField alloc] init];
    search.translatesAutoresizingMaskIntoConstraints = NO;
    search.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"搜索设置" attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.5]}];
    search.textColor = [UIColor whiteColor];
    search.tintColor = accent;
    search.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    search.borderStyle = UITextBorderStyleNone;
    search.layer.cornerRadius = 14;   // v1.69: match the rows
    search.layer.borderWidth = 0.5;
    search.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
    search.clipsToBounds = YES;
    search.returnKeyType = UIReturnKeySearch;
    search.leftView.tintColor = [UIColor colorWithWhite:1 alpha:0.6];
    search.delegate = self;
    // v1.7-4: same glass card as the rows, so the search row matches them
    search.backgroundColor = [UIColor clearColor];
    search.layer.borderWidth = 0;
    UIView *searchBg = DHPanelCardBackgroundViewR(14);
    searchBg.translatesAutoresizingMaskIntoConstraints = NO;
    searchBg.userInteractionEnabled = NO;
    [header addSubview:searchBg];
    [header addSubview:search];
    [NSLayoutConstraint activateConstraints:@[
        [searchBg.leadingAnchor constraintEqualToAnchor:search.leadingAnchor],
        [searchBg.trailingAnchor constraintEqualToAnchor:search.trailingAnchor],
        [searchBg.topAnchor constraintEqualToAnchor:search.topAnchor],
        [searchBg.bottomAnchor constraintEqualToAnchor:search.bottomAnchor]]];

    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:header.topAnchor constant:12],
        [card.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:14],
        [card.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-14],
        [card.heightAnchor constraintEqualToConstant:80],
        [badge.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [badge.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [badge.widthAnchor constraintEqualToConstant:44],
        [badge.heightAnchor constraintEqualToConstant:44],
        [mono.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [mono.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
        [texts.leadingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:11],
        [texts.topAnchor constraintEqualToAnchor:card.topAnchor constant:13],
        [texts.trailingAnchor constraintLessThanOrEqualToAnchor:close.leadingAnchor constant:-8],
        [pill.leadingAnchor constraintEqualToAnchor:texts.leadingAnchor],
        [pill.topAnchor constraintEqualToAnchor:texts.bottomAnchor constant:5],
        [pill.heightAnchor constraintEqualToConstant:20],
        [pill.trailingAnchor constraintLessThanOrEqualToAnchor:card.trailingAnchor constant:-12],
        [stat.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:8],
        [stat.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-8],
        [stat.centerYAnchor constraintEqualToAnchor:pill.centerYAnchor],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [close.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [close.widthAnchor constraintEqualToConstant:28],
        [close.heightAnchor constraintEqualToConstant:28],
        [search.topAnchor constraintEqualToAnchor:card.bottomAnchor constant:10],
        [search.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:14],
        [search.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-14],
        [search.heightAnchor constraintEqualToConstant:36],
    ]];
    // v1.7-6 (item 3): header stays fixed at the top (not a table header)
    for (NSNumber *t in @[@9301, @9302, @9303, @9304]) [[self.tableView viewWithTag:t.integerValue] removeFromSuperview];
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 0.01)];
    header.tag = 9301;

    // bottom quick entries
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 74)];
    UIView *fcard = DHPanelCardBackgroundViewR(16);
    fcard.tag = 0;
    fcard.translatesAutoresizingMaskIntoConstraints = NO;
    [footer addSubview:fcard];
    NSArray *entries = @[@[@"关于插件", @"info.circle", @-3], @[@"诊断报告", @"stethoscope", @-10], @[@"外观设置", @"paintpalette", @9]];
    NSMutableArray *btns = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)entries.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = 9100 + i;
        b.tintColor = accent;
        UIImage *img = [UIImage systemImageNamed:entries[i][1] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium]];
        UIImageView *iv = [[UIImageView alloc] initWithImage:img];
        iv.tintColor = accent;
        UILabel *l = [[UILabel alloc] init];
        l.text = entries[i][0];
        l.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
        l.textColor = [UIColor colorWithWhite:1 alpha:0.7];
        UIStackView *sv = [[UIStackView alloc] initWithArrangedSubviews:@[iv, l]];
        sv.axis = UILayoutConstraintAxisVertical;
        sv.alignment = UIStackViewAlignmentCenter;
        sv.spacing = 4;
        sv.userInteractionEnabled = NO;
        sv.translatesAutoresizingMaskIntoConstraints = NO;
        [b addSubview:sv];
        [NSLayoutConstraint activateConstraints:@[[sv.centerXAnchor constraintEqualToAnchor:b.centerXAnchor], [sv.centerYAnchor constraintEqualToAnchor:b.centerYAnchor]]];
        [b addTarget:self action:@selector(dhQuickEntry:) forControlEvents:UIControlEventTouchUpInside];
        [btns addObject:b];
    }
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:btns];
    row.distribution = UIStackViewDistributionFillEqually;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [DHCardHost(fcard) addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [fcard.topAnchor constraintEqualToAnchor:footer.topAnchor constant:8],
        [fcard.leadingAnchor constraintEqualToAnchor:footer.leadingAnchor constant:14],
        [fcard.trailingAnchor constraintEqualToAnchor:footer.trailingAnchor constant:-14],
        [fcard.heightAnchor constraintEqualToConstant:54],
        [row.topAnchor constraintEqualToAnchor:fcard.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:fcard.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:fcard.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:fcard.trailingAnchor],
    ]];
    footer.tag = 9302;
    UIVisualEffectView *hb = DHSoftFadeBand(YES, 1);
    hb.tag = 9303;
    UIVisualEffectView *fb = DHSoftFadeBand(NO, 1);
    fb.tag = 9304;
    for (UIView *v in @[hb, fb, header, footer]) [self.tableView addSubview:v];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 0.01)];
    UIEdgeInsets ins = self.tableView.contentInset;
    // v1.7-8 (item 5): rows start 6pt higher, right under the search field
    if (fabs(ins.top - 146) > 0.5 || fabs(ins.bottom - 74) > 0.5) {
        self.tableView.contentInset = UIEdgeInsetsMake(146, ins.left, 74, ins.right);
        self.tableView.scrollIndicatorInsets = self.tableView.contentInset;
        self.tableView.contentOffset = CGPointMake(0, -self.tableView.adjustedContentInset.top);
    }
    [self dhPinChrome];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    // v1.68: inset-grouped cards follow the table's layout margins (20pt);
    // pin them to 14pt so every block in the card shares one edge.
    self.viewRespectsSystemMinimumLayoutMargins = NO;   // else iOS keeps 16-20pt
    self.tableView.insetsLayoutMarginsFromSafeArea = NO;
    self.tableView.cellLayoutMarginsFollowReadableWidth = NO;
    self.tableView.layoutMargins = UIEdgeInsetsMake(0, 14, 0, 14);
    if (@available(iOS 11.0, *)) self.tableView.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
}
- (void)dhPinChrome {
    UITableView *tv = self.tableView;
    UIView *h = [tv viewWithTag:9301], *f = [tv viewWithTag:9302];
    if (!h || !f) return;
    CGFloat W = CGRectGetWidth(tv.bounds);
    CGPoint off = tv.contentOffset;
    UIEdgeInsets adj = tv.adjustedContentInset;
    h.frame = CGRectMake(0, off.y + adj.top - 146, W, 152);
    f.frame = CGRectMake(0, off.y + CGRectGetHeight(tv.bounds) - adj.bottom, W, 74);
    UIView *hb = [tv viewWithTag:9303], *fb = [tv viewWithTag:9304];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    hb.frame = CGRectMake(0, CGRectGetMinY(h.frame) - 20, W, 152 + 20 + 22);
    fb.frame = CGRectMake(0, CGRectGetMinY(f.frame) - 22, W, 74 + 22 + 20);
    hb.layer.mask.frame = CGRectMake(0, 0, W, CGRectGetHeight(hb.frame));
    fb.layer.mask.frame = CGRectMake(0, 0, W, CGRectGetHeight(fb.frame));
    [CATransaction commit];
    for (UIView *v in @[hb ?: h, fb ?: f, h, f]) [tv bringSubviewToFront:v];
}
- (void)scrollViewDidScroll:(UIScrollView *)sv {
    if (sv == self.tableView) [self dhPinChrome];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // v1.7-6 (item 1): rows only took their 14pt glass shape after a
    // scroll; lay them out again once they are on screen
    UITableView *tv = self.tableView;
    DHRelayoutVisibleCells(tv);
    __weak UITableView *wtv = tv;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (wtv) DHRelayoutVisibleCells(wtv); });
}
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    __weak UITableViewCell *wc = cell;
    dispatch_async(dispatch_get_main_queue(), ^{ UITableViewCell *c = wc; if (c) { DHRelayoutTree(c, 0); [c layoutIfNeeded]; } });
}
- (void)dhQuickEntry:(UIButton *)b {
    NSInteger i = b.tag - 9100;
    if (i == 0) [self dhOpenRow:@[@"关于插件", @"info.circle", @-3]];
    else if (i == 1) DHShowDiagnosis();
    else [self dhOpenRow:@[@"外观与呼出", @"paintpalette", @9]];
}
- (BOOL)textFieldShouldReturn:(UITextField *)tf {
    [tf resignFirstResponder];
    NSString *q = [tf.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!q.length) return YES;
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSDictionary *d in DHSettingsSearchIndex()) {
        if ([d[@"t"] localizedCaseInsensitiveContainsString:q] || [d[@"d"] localizedCaseInsensitiveContainsString:q] || [d[@"c"] localizedCaseInsensitiveContainsString:q]) [pairs addObject:d[@"p"]];
    }
    DHSettingsListViewController *list = [[DHSettingsListViewController alloc] init];
    list.pageTitle = [NSString stringWithFormat:@"搜索 “%@”", q];
    list.groups = @[@{@"t": pairs.count ? [NSString stringWithFormat:@"%lu 个结果", (unsigned long)pairs.count] : @"", @"f": pairs.count ? @"" : @"没有找到相关设置，换个词试试。", @"i": pairs}];
    [self.navigationController pushViewController:list animated:YES];
    return YES;
}
- (void)dhDone {
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.firstObject != self) {
        [nav popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}
// v1.66 (item 1): inside the two-finger sheet every category is its
// own card (DYYY-style) - one row per section, group title over the
// first card of each group. Opened from 抖音 设置 the page keeps the
// grouped list.
- (BOOL)dhCards { return DHSettingsIsGlass(self); }
- (NSArray<NSDictionary *> *)dhFlat {
    NSMutableArray *out = [NSMutableArray array];
    // v1.69: in the floating card 外观 / 诊断 / 关于 live in the quick row.
    BOOL floating = DHSettingsIsFloating(self);
    for (NSDictionary *g in DHSettingsMainLayout()) {
        BOOL first = YES;
        for (NSArray *r in g[@"r"]) {
            NSInteger pg = [r[2] integerValue];
            if (floating && (pg == 9 || pg == -10 || pg == -3)) continue;
            [out addObject:@{@"t": first ? g[@"t"] : @"", @"r": r}];
            first = NO;
        }
    }
    return out;
}
- (NSArray *)dhRow:(NSIndexPath *)ip {
    if ([self dhCards]) return [self dhFlat][ip.section][@"r"];
    return DHSettingsMainLayout()[ip.section][@"r"][ip.row];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    // v1.68 (item 6): iOS 15 adds 22pt of padding above every section
    // header; with one card per section that made the gaps ~35pt.
    if ([self dhCards]) { if (@available(iOS 15.0, *)) tableView.sectionHeaderTopPadding = 0; }
    return (NSInteger)([self dhCards] ? [self dhFlat].count : DHSettingsMainLayout().count);
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if ([self dhCards]) return 1;
    return (NSInteger)[DHSettingsMainLayout()[section][@"r"] count];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if ([self dhCards]) return nil;
    return DHSettingsMainLayout()[section][@"t"];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (DHSettingsIsFloating(self)) return nil;   // version lives in the header card
    NSInteger last = [self numberOfSectionsInTableView:tableView] - 1;
    if (section != last) return nil;
    return [NSString stringWithFormat:@"DouyinHelper v%@ · 适用于抖音 41.4.0", DH_PLUGIN_VERSION];
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [self dhCards] ? 50 : UITableViewAutomaticDimension;   // v1.68: compact
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (![self dhCards]) return UITableViewAutomaticDimension;
    return section == 0 ? 2 : 8;
}
- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    if (![self dhCards]) return UITableViewAutomaticDimension;
    return 0.01;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (![self dhCards]) return nil;
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = [UIColor clearColor];
    return v;
}
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    if (![self dhCards]) return nil;
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = [UIColor clearColor];
    return v;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray *row = [self dhRow:indexPath];
    if ([self dhCards]) {
        static NSString *cid = @"DHCardCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
        if (!cell) {
            cell = [[DHFixedCornerCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
            if (@available(iOS 14.0, *)) cell.backgroundConfiguration = [UIBackgroundConfiguration clearConfiguration];
            UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]]];
            chev.tintColor = [UIColor colorWithWhite:1 alpha:0.4];
            cell.accessoryView = chev;
        }
        cell.backgroundView = DHPanelCardBackgroundViewR(14);   // rebuilt so a theme switch takes effect; v1.69 14pt corners
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.text = row[0];
        // v1.68: compact, one style for every row - fixed icon box so all
        // titles line up, no item count (some pages had none).
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.detailTextLabel.text = @"";
        cell.imageView.image = DHFixedBoxSymbol(row[1], 16, 24);
        cell.imageView.tintColor = DHIconTintColor();
        return cell;
    }
    return DHSettingsNavCell(tableView, row[0], DHSettingsMainSubtitle([row[2] integerValue]), row[1]);
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self dhOpenRow:[self dhRow:indexPath]];
}
- (void)dhOpenRow:(NSArray *)row {
    NSInteger page = [row[2] integerValue];
    UIViewController *sub = nil;
    if (page == -1) sub = [[DHCommentSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    else if (page == -2) sub = [[DHMediaSaveSettingsViewController alloc] init];
    else if (page == -3) sub = [[DHAboutViewController alloc] init];
    else {
        DHSettingsListViewController *list = [[DHSettingsListViewController alloc] init];
        list.groups = DHSettingsPage(page);
        list.pageTitle = row[0];
        sub = list;
    }
    [self.navigationController pushViewController:sub animated:YES];
}
@end

@implementation DHAboutViewController
- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"关于插件";
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DHSettingsThemeAttach(self);
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 2; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"在首页双指长按也能打开设置；诊断报告在设置页“诊断”里。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DHAboutCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"DHAboutCell"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    if (indexPath.row == 0) { cell.textLabel.text = @"插件版本"; cell.detailTextLabel.text = [@"v" stringByAppendingString:DH_PLUGIN_VERSION]; }
    else {
        NSString *dv = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        cell.textLabel.text = @"抖音版本";
        cell.detailTextLabel.text = dv.length ? dv : @"41.4.0";
    }
    return cell;
}
@end

// ---------- media save settings (v1.17, item 7) ----------
// Groups and switches copied item by item from DYKiller 0.7.4's
// "媒体保存" page (DKSettingsLayout.m). Switches control whether
// the corresponding entry appears; tapping the entry really saves
// (see the feed-panel merge and the comment/chat save hooks).
@implementation DHMediaSaveSettingsViewController
- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"媒体保存";
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DHSettingsThemeAttach(self);
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 7;
    if (section == 1) return 4;
    if (section == 2) return 1;
    return 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"作品长按面板";
    if (section == 1) return @"评论区";
    if (section == 2) return @"私信与表情面板";
    return @"反馈";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"长按作品弹出的菜单里出现对应的保存项，点了真的保存（无水印）。视频/当前图片开启时，原生“保存至相册”会被移走。";
    if (section == 1) return @"评论区图片与视频、表情包在评论长按菜单里保存；后两项是抖音原生保存入口，保存时去掉水印。";
    if (section == 2) return @"聊天与表情面板里的表情包，在长按菜单或预览页里保存。";
    return @"保存成功后震动一下。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        NSArray *titles = @[@"保存视频", @"保存当前图片", @"保存全部图片", @"保存封面", @"保存音乐", @"视频无音轨时补音", @"分享面板实况照片去水印"];
        NSArray *details = @[@"长按菜单保存无水印视频", @"只保存当前这张图", @"保存图集全部图片", @"保存视频封面图", @"保存背景音乐（分享面板存文件）", @"无声视频保存时把原声混进去", @"分享面板“实况照片”保存时不加水印，默认开启"];
        NSArray *icons = @[@"video", @"photo", @"photo.on.rectangle", @"rectangle", @"music.note", @"speaker.wave.2", @"livephoto"];
        NSArray *ons = @[@(DHMediaSaveFeedVideoEnabled()), @(DHMediaSaveFeedCurrentImageEnabled()), @(DHMediaSaveFeedAllImagesEnabled()), @(DHMediaSaveFeedCoverEnabled()), @(DHMediaSaveFeedMusicEnabled()), @(DHVideoAudioMixEnabled()), @(DHShareLivePhotoNoWatermarkEnabled())];
        NSArray *tags = @[@260, @261, @262, @263, @264, @211, @283];
        return DHSettingsSwitchCell(tableView, titles[indexPath.row], details[indexPath.row], icons[indexPath.row], [ons[indexPath.row] boolValue], [tags[indexPath.row] integerValue]);
    }
    if (indexPath.section == 1) {
        NSArray *titles = @[@"保存评论区图片与视频", @"保存评论区表情包", @"原生保存评论图片去水印", @"原生保存评论实况去水印"];
        NSArray *details = @[@"评论长按菜单保存图片/视频", @"评论长按菜单保存表情包", @"抖音原生保存入口去掉水印", @"抖音原生保存实况去掉水印"];
        NSArray *icons = @[@"photo", @"face.smiling", @"photo.badge.minus", @"livephoto"];
        NSArray *ons = @[@(DHSaveCommentImageEnabled()), @(DHSaveCommentStickerEnabled()), @(DHCommentImageNoWatermarkEnabled()), @(DHCommentLiveNoWatermarkEnabled())];
        NSArray *tags = @[@102, @103, @212, @213];
        return DHSettingsSwitchCell(tableView, titles[indexPath.row], details[indexPath.row], icons[indexPath.row], [ons[indexPath.row] boolValue], [tags[indexPath.row] integerValue]);
    }
    if (indexPath.section == 2) {
        return DHSettingsSwitchCell(tableView, @"保存聊天与表情面板表情包", @"聊天与表情面板里长按保存表情包", @"face.smiling", DHSaveChatStickerEnabled(), 104);
    }
    return DHSettingsSwitchCell(tableView, @"保存完成震动", @"保存成功后震动一下", @"iphone.radiowaves.left.and.right", DHMediaSaveHapticEnabled(), 265);
}
@end

// ---------- diagnosis report page (v1.3) ----------
@interface DHDiagnosisViewController : UIViewController
@end

@implementation DHDiagnosisViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    // v1.13: match the key window's dark/light mode.
    DHSettingsThemeAttach(self);
    self.title = @"DouyinHelper 诊断";
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"复制" style:UIBarButtonItemStylePlain
        target:self action:@selector(dhCopy)];
    UITextView *tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.backgroundColor = [UIColor systemBackgroundColor];
    tv.textColor = [UIColor labelColor];
    tv.editable = NO;
    tv.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    tv.text = DHDiagnosisReport();
    [self.view addSubview:tv];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // v1.7-8 (item 2): the bar turned white once scrolled (system light
    // standardAppearance over a dark page); same opaque page colour always
    UINavigationController *nav = self.navigationController;
    if (!nav) return;
    if (@available(iOS 13.0, *)) {
        nav.overrideUserInterfaceStyle = self.traitCollection.userInterfaceStyle;
        UIColor *bgc = [self.view.backgroundColor resolvedColorWithTraitCollection:self.traitCollection] ?: [UIColor blackColor];
        UIColor *fg = [[UIColor labelColor] resolvedColorWithTraitCollection:self.traitCollection];
        UINavigationBarAppearance *ap = [[UINavigationBarAppearance alloc] init];
        [ap configureWithOpaqueBackground];
        ap.backgroundColor = bgc;
        ap.shadowColor = [UIColor clearColor];
        ap.titleTextAttributes = @{NSForegroundColorAttributeName: fg};
        nav.navigationBar.standardAppearance = ap;
        nav.navigationBar.scrollEdgeAppearance = ap;
        nav.navigationBar.compactAppearance = ap;
        nav.navigationBar.tintColor = fg;
    }
}

- (void)dhDone {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)dhCopy {
    [UIPasteboard generalPasteboard].string = DHDiagnosisReport();
    DHShowToast(@"诊断报告已复制");
}

@end

static void DHShowDiagnosis(void) {
    DHDiagnosisViewController *vc = [[DHDiagnosisViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    UIViewController *top = DHTopViewController();
    [top presentViewController:nav animated:YES completion:nil];
}

@interface DHSortHelper (Settings)
- (void)openSettings:(id)sender;
@end

@implementation DHSortHelper (Settings)

- (void)openSettings:(id)sender {
    DHSettingsMainViewController *vc = [[DHSettingsMainViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    UIViewController *top = DHTopViewController();
    [top presentViewController:nav animated:YES completion:nil];
}

@end

// ---------- settings top row (v1.3, SETTINGS_ROW_CHECK_v13.md) ----------
// Scheme B: hook AWESettingBaseViewController's dataSource methods
// (AWESettingsTableViewController itself declares none). Every hook
// is gated by isMemberOfClass:[AWESettingsTableViewController class]
// so the 30+ sub-settings pages are untouched. Section 0 gains one
// row ("DouyinHelper >"); all other section-0 rows are translated
// row-1 before calling %orig. willDisplayCell is translated too
// (controller binding wins over corner-type risk — verify the top
// corner radius on device). No heightForRow hook exists; do not
// invent one and do not touch tableView.rowHeight.
static BOOL DHIsRootSettingsPage(id vc) {
    Class rootCls = NSClassFromString(@"AWESettingsTableViewController");
    if (!rootCls) return NO;
    return [vc isMemberOfClass:rootCls];
}

// Diagnosis: how many sections, how many rows section 0 has, and its
// first title. The identity of section 0 is not known statically.
static void DHRecordSettingsInfo(id settingsVC) {
    id vm = DHValueForKeySafe(settingsVC, @"viewModel");
    if (!vm) vm = DHIvarValue(settingsVC, "viewModel");
    if (!vm) vm = DHIvarValue(settingsVC, "_viewModel");
    NSArray *sections = DHValueForKeySafe(vm, @"sectionDataArray");
    if (![sections isKindOfClass:[NSArray class]]) {
        dhSettingsSectionCount = -1;
        return;
    }
    dhSettingsSectionCount = (NSInteger)sections.count;
    dhSettingsSection0Rows = -1;
    dhSettingsSection0FirstTitle = nil;
    if (sections.count > 0) {
        NSArray *items = DHValueForKeySafe(sections[0], @"itemArray");
        if ([items isKindOfClass:[NSArray class]]) {
            dhSettingsSection0Rows = (NSInteger)items.count;
            if (items.count > 0) {
                NSString *t = DHValueForKeySafe(items[0], @"title");
                if ([t isKindOfClass:[NSString class]]) dhSettingsSection0FirstTitle = [t copy];
            }
        }
    }
}

// v1.4 (C): the row must be a real card row, not a bare cell.
// Native cards (SETTINGS_CELL_CHECK_v14.md §1) are a _containerView
// inside the cell: BGCardSolid background, 10pt rounded mask, 16pt
// side insets, title + chevron inside the container, cell itself
// transparent with no selection style. Our v1.3 plain cell had none
// of that, so it floated outside the card. This subclass rebuilds
// the container (approach ② in the report — the native-cell route
// needs a cellType enum value that is not statically known).
// v1.64: the entry is its own card ABOVE Douyin's list (the table's
// header view), so Douyin's rows, their corner rounding and their
// index paths are untouched (v1.3–v1.63 inserted a row into section 0,
// which broke the native last row's bottom corners). Colours, font,
// icon size/position and chevron are copied live from the native first
// row, so dark/light follow Douyin on every layout.
static void DHOpenSettingsFrom(id settingsVC);

@interface DHSettingsEntryHeader : UIView
@property (nonatomic, weak) UIViewController *dhVC;
@property (nonatomic, weak) UITableView *dhTable;
@property (nonatomic, strong) UIView *dhCard;
@property (nonatomic, strong) UIImageView *dhIcon;
@property (nonatomic, strong) UILabel *dhTitle;
@property (nonatomic, strong) UILabel *dhValue;
@property (nonatomic, strong) UIImageView *dhChevron;
@property (nonatomic, strong) UIView *dhOldHeader;
@property (nonatomic, assign) CGFloat dhCardX;
@property (nonatomic, assign) CGFloat dhCardH;
@property (nonatomic, assign) CGRect dhIconFrame;
@property (nonatomic, assign) CGFloat dhTitleX;
@property (nonatomic, assign) CGRect dhChevronFrame;
@end

static UILabel *DHFirstTextLabel(UIView *v, NSInteger depth) {
    if (!v || depth > 5) return nil;
    if ([v isKindOfClass:[UILabel class]] && ((UILabel *)v).text.length && !v.hidden) return (UILabel *)v;
    for (UIView *sub in v.subviews) {
        UILabel *l = DHFirstTextLabel(sub, depth + 1);
        if (l) return l;
    }
    return nil;
}
static void DHCollectImageViews(UIView *v, NSInteger depth, NSMutableArray<UIImageView *> *out) {
    if (!v || depth > 5) return;
    if ([v isKindOfClass:[UIImageView class]] && !v.hidden && ((UIImageView *)v).image && v.bounds.size.width > 4) [out addObject:(UIImageView *)v];
    for (UIView *sub in v.subviews) DHCollectImageViews(sub, depth + 1, out);
}

@implementation DHSettingsEntryHeader
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        UIView *card = [[UIView alloc] init];
        card.layer.cornerRadius = 12;
        if (@available(iOS 13.0, *)) card.layer.cornerCurve = kCACornerCurveContinuous;
        card.clipsToBounds = YES;
        [self addSubview:card];
        self.dhCard = card;
        UIImage *img = [UIImage systemImageNamed:@"puzzlepiece.extension"] ?: [UIImage systemImageNamed:@"slider.horizontal.3"];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [card addSubview:icon];
        self.dhIcon = icon;
        UILabel *title = [[UILabel alloc] init];
        title.text = @"DouyinHelper";
        title.font = [UIFont systemFontOfSize:16];
        [card addSubview:title];
        self.dhTitle = title;
        UILabel *value = [[UILabel alloc] init];
        value.font = [UIFont systemFontOfSize:14];
        value.textAlignment = NSTextAlignmentRight;
        value.text = [@"v" stringByAppendingString:DH_PLUGIN_VERSION];
        [card addSubview:value];
        self.dhValue = value;
        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        chevron.contentMode = UIViewContentModeScaleAspectFit;
        [card addSubview:chevron];
        self.dhChevron = chevron;
        UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dhPress:)];
        press.minimumPressDuration = 0;
        [card addGestureRecognizer:press];
        [self dhApplyFallback];
    }
    return self;
}
- (void)dhApplyFallback {
    BOOL dark = DHDouyinIsDark();
    self.dhCard.backgroundColor = dark ? [UIColor colorWithRed:37/255.0 green:39/255.0 blue:51/255.0 alpha:1] : [UIColor whiteColor];
    UIColor *text = dark ? [UIColor colorWithWhite:1 alpha:0.9] : [UIColor colorWithWhite:0.08 alpha:1];
    self.dhTitle.textColor = text;
    self.dhIcon.tintColor = text;
    UIColor *dim = dark ? [UIColor colorWithWhite:1 alpha:0.35] : [UIColor colorWithWhite:0 alpha:0.3];
    self.dhValue.textColor = dim;
    self.dhChevron.tintColor = dim;
}
- (void)dhPress:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        self.dhCard.alpha = 0.6;
    } else if (g.state == UIGestureRecognizerStateEnded) {
        self.dhCard.alpha = 1;
        CGPoint p = [g locationInView:self.dhCard];
        if (CGRectContainsPoint(self.dhCard.bounds, p) && self.dhVC) DHOpenSettingsFrom(self.dhVC);
    } else if (g.state == UIGestureRecognizerStateCancelled || g.state == UIGestureRecognizerStateFailed) {
        self.dhCard.alpha = 1;
    }
}
// Read the native first row: card x/height, colours, font, icon, chevron.
- (void)dhAdoptFromTable {
    UITableView *t = self.dhTable;
    if (!t || [t numberOfSections] < 1 || [t numberOfRowsInSection:0] < 1) { [self dhApplyFallback]; return; }
    UITableViewCell *native = [t cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    if (!native) { [self dhApplyFallback]; return; }
    UIView *nc = nil;
    @try { id v = [native valueForKey:@"containerView"]; if ([v isKindOfClass:[UIView class]]) nc = v; } @catch (NSException *e) {}
    if (!nc) for (UIView *sub in native.contentView.subviews) if (!nc || sub.bounds.size.width > nc.bounds.size.width) nc = sub;
    if (!nc || nc.bounds.size.width <= 0) { [self dhApplyFallback]; return; }
    UIColor *bg = DHOpaqueBgOf(nc);
    UILabel *title = DHFirstTextLabel(nc, 0);
    if (!bg || !title) { [self dhApplyFallback]; return; }
    CGRect ncInTable = [nc convertRect:nc.bounds toView:t];
    self.dhCardX = CGRectGetMinX(ncInTable);
    self.dhCardH = CGRectGetHeight(ncInTable);
    self.dhCard.backgroundColor = bg;
    self.dhTitle.textColor = title.textColor;
    self.dhTitle.font = title.font;
    self.dhTitleX = [title convertRect:title.bounds toView:nc].origin.x;
    NSMutableArray<UIImageView *> *imgs = [NSMutableArray array];
    DHCollectImageViews(nc, 0, imgs);
    CGFloat mid = nc.bounds.size.width / 2;
    UIImageView *bestLeft = nil;
    for (UIImageView *iv in imgs) {
        CGRect f = [iv convertRect:iv.bounds toView:nc];
        if (CGRectGetMidX(f) < mid) {
            if (!bestLeft || f.size.width * f.size.height > bestLeft.bounds.size.width * bestLeft.bounds.size.height) bestLeft = iv;
        } else {
            self.dhChevronFrame = f;
            self.dhChevron.image = iv.image;
            self.dhChevron.tintColor = iv.tintColor;
            self.dhValue.textColor = iv.tintColor;
        }
    }
    if (bestLeft) {
        self.dhIconFrame = [bestLeft convertRect:bestLeft.bounds toView:nc];
        self.dhIcon.tintColor = bestLeft.tintColor ?: title.textColor;
        CGFloat side = MIN(self.dhIconFrame.size.width, self.dhIconFrame.size.height);
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.82 weight:UIImageSymbolWeightRegular];
        self.dhIcon.preferredSymbolConfiguration = cfg;
    } else {
        self.dhIcon.tintColor = title.textColor;
    }
    // remember Douyin's palette for the plugin pages
    NSInteger idx = DHDouyinIsDark() ? 1 : 0;
    dhNativeSettingsCard[idx] = bg;
    UIColor *pageBG = DHOpaqueBgOf(t);
    if (pageBG) dhNativeSettingsBG[idx] = pageBG;
    [self setNeedsLayout];
}
- (CGFloat)dhHeightForWidth:(CGFloat)w {
    CGFloat h = (self.dhCardH > 20 ? self.dhCardH : 56) + 14;
    if (self.dhOldHeader) h += self.dhOldHeader.frame.size.height;
    return h;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat x = self.dhCardX > 0 ? self.dhCardX : 16;
    CGFloat h = self.dhCardH > 20 ? self.dhCardH : 56;
    self.dhCard.frame = CGRectMake(x, 10, w - 2 * x, h);
    CGFloat cw = w - 2 * x;
    CGRect icon = self.dhIconFrame;
    if (icon.size.width <= 0) icon = CGRectMake(16, 0, 24, 24);
    icon.origin.y = (h - icon.size.height) / 2;
    self.dhIcon.frame = icon;
    CGRect chev = self.dhChevronFrame;
    if (chev.size.width <= 0) chev = CGRectMake(cw - 16 - 8, 0, 8, 14);
    chev.origin.y = (h - chev.size.height) / 2;
    self.dhChevron.frame = chev;
    CGFloat tx = self.dhTitleX > 0 ? self.dhTitleX : CGRectGetMaxX(icon) + 14;
    CGFloat vw = 64;
    self.dhValue.frame = CGRectMake(CGRectGetMinX(chev) - 6 - vw, 0, vw, h);
    self.dhTitle.frame = CGRectMake(tx, 0, CGRectGetMinX(self.dhValue.frame) - tx - 8, h);
    if (self.dhOldHeader) {
        CGRect f = self.dhOldHeader.frame;
        f.origin = CGPointMake(0, CGRectGetMaxY(self.dhCard.frame) + 4);
        f.size.width = w;
        self.dhOldHeader.frame = f;
    }
}
@end

static const char kDHEntryHeaderKey = 0;
// Install (once) and refresh the header card on the root settings table.
static void DHSettingsEntryRefresh(UIViewController *vc, UITableView *tableView) {
    if (!vc || !tableView || tableView.bounds.size.width <= 0) return;
    DHSettingsEntryHeader *hdr = objc_getAssociatedObject(tableView, &kDHEntryHeaderKey);
    if (!hdr) {
        hdr = [[DHSettingsEntryHeader alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 70)];
        UIView *old = tableView.tableHeaderView;
        if (old && ![old isKindOfClass:[DHSettingsEntryHeader class]] && old.frame.size.height > 1) {
            hdr.dhOldHeader = old;
            [hdr addSubview:old];
        }
        objc_setAssociatedObject(tableView, &kDHEntryHeaderKey, hdr, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // the native rows usually exist only after the first layout
        __weak UIViewController *wvc = vc;
        __weak UITableView *wt = tableView;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (wvc && wt) DHSettingsEntryRefresh(wvc, wt);
        });
    }
    hdr.dhVC = vc;
    hdr.dhTable = tableView;
    [hdr dhAdoptFromTable];
    CGFloat w = tableView.bounds.size.width;
    CGFloat h = [hdr dhHeightForWidth:w];
    if (tableView.tableHeaderView != hdr || fabs(hdr.frame.size.height - h) > 0.5 || fabs(hdr.frame.size.width - w) > 0.5) {
        hdr.frame = CGRectMake(0, 0, w, h);
        tableView.tableHeaderView = hdr;
    }
    hdr.dhValue.text = [@"v" stringByAppendingString:DH_PLUGIN_VERSION];
}

static void DHOpenSettingsFrom(id settingsVC) {
    DHSettingsMainViewController *vc = [[DHSettingsMainViewController alloc] init];
    UINavigationController *nav = nil;
    if ([settingsVC respondsToSelector:@selector(navigationController)]) {
        @try { nav = [settingsVC navigationController]; } @catch (NSException *e) { nav = nil; }
    }
    if (nav) {
        [nav pushViewController:vc animated:YES];
        return;
    }
    // Fallback: modal (same as the old footer path).
    UINavigationController *modalNav = [[UINavigationController alloc] initWithRootViewController:vc];
    UIViewController *top = DHTopViewController();
    [top presentViewController:modalNav animated:YES completion:nil];
}

// ---------- v1.64: block the "版本更新" popup ----------
// Douyin shows it as a view on a window, a separate window, or a
// presented controller. Each entry point checks the new view tree for
// the popup's own words (cheap: only views added to a window / shown
// windows / presented controllers are walked, max depth 8).
static NSInteger dhUpgradeBlockedCount = 0;
static BOOL DHTreeHasUpgradeText(UIView *v, NSInteger depth) {
    if (!v || depth > 8) return NO;
    if ([v isKindOfClass:[UILabel class]]) {
        NSString *t = ((UILabel *)v).text;
        if (!t.length) t = ((UILabel *)v).attributedText.string;
        if ([t containsString:@"版本过低"] || [t containsString:@"非官方渠道下载"]) return YES;
    } else if ([v isKindOfClass:[UITextView class]]) {
        NSString *t = ((UITextView *)v).text;
        if ([t containsString:@"版本过低"] || [t containsString:@"非官方渠道下载"]) return YES;
    }
    for (UIView *sub in v.subviews) if (DHTreeHasUpgradeText(sub, depth + 1)) return YES;
    return NO;
}
static void DHUpgradeCheckView(UIView *view) {
    if (!DHBlockUpgradeAlertEnabled() || !view) return;
    __weak UIView *wv = view;
    // the labels get their text right after the view is added
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *v = wv;
        if (!v || !v.superview) return;
        if (!DHTreeHasUpgradeText(v, 0)) return;
        v.hidden = YES;
        [v removeFromSuperview];
        dhUpgradeBlockedCount++;
        DHNoteLastAction(@"屏蔽版本更新弹窗");
    });
}

%hook UIWindow
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    %orig;
    if (@available(iOS 13.0, *)) {
        if (previous && previous.userInterfaceStyle != self.traitCollection.userInterfaceStyle) DHPostSettingsThemeChanged();
    }
}
- (void)addSubview:(UIView *)view {
    %orig;
    if (DHBlockUpgradeAlertEnabled()) DHUpgradeCheckView(view);
}
- (void)makeKeyAndVisible {
    %orig;
    if (!DHBlockUpgradeAlertEnabled()) return;
    __weak UIWindow *ww = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *w = ww;
        if (!w || w.hidden) return;
        UIView *root = w.rootViewController.view ?: w;
        if (w.windowLevel > UIWindowLevelNormal && DHTreeHasUpgradeText(root, 0)) {
            w.hidden = YES;
            dhUpgradeBlockedCount++;
            DHNoteLastAction(@"屏蔽版本更新弹窗（窗口）");
            for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
                if (![scene isKindOfClass:[UIWindowScene class]]) continue;
                for (UIWindow *other in ((UIWindowScene *)scene).windows) {
                    if (other != w && !other.hidden && other.windowLevel == UIWindowLevelNormal) { [other makeKeyWindow]; return; }
                }
            }
        }
    });
}
%end


// ---------- v1.63: two-finger long press opens settings (DYYY port) ----------
// DYYY adds a 2-touch UILongPressGestureRecognizer to every window and
// presents its settings as a page sheet. Here it is installed on the
// key window when the feed appears, and only begins on the feed with
// nothing presented over it. No conflict with the four-zone actions
// or the long-press speed / menu (all single-finger):
// - the recognizer fails 0.15s after a touch-down that is still one
//   finger, so single-finger long presses are never delayed;
// - Douyin's long presses are required to wait for it, so a real
//   two-finger hold opens settings and never also triggers speed or
//   the long-press menu.
@interface DHTwoFingerPress : UILongPressGestureRecognizer
@end
@implementation DHTwoFingerPress
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (self.state != UIGestureRecognizerStatePossible) return;
    if (self.numberOfTouches >= 2) return;
    __weak DHTwoFingerPress *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHTwoFingerPress *g = ws;
        if (g && g.state == UIGestureRecognizerStatePossible && g.numberOfTouches < 2) g.state = UIGestureRecognizerStateFailed;
    });
}
@end

@interface DHTwoFingerHelper : NSObject <UIGestureRecognizerDelegate>
@end
static NSInteger dhTwoFingerOpenCount = 0;
// v1.66 (item 7): own push/pop animation for the glass sheet - the new
// page slides in 36pt while fading in, the old one fades out and
// drifts 18pt back; pop is the mirror. No parallax dimming view, so
// nothing turns black mid-way. Edge swipe drives the same animation.
@interface DHGlassFadeAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic, assign) BOOL pushing;
@end
@implementation DHGlassFadeAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)ctx { return 0.34; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)ctx {
    UIView *container = [ctx containerView];
    UIViewController *fromVC = [ctx viewControllerForKey:UITransitionContextFromViewControllerKey];
    UIViewController *toVC = [ctx viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *fromV = [ctx viewForKey:UITransitionContextFromViewKey] ?: fromVC.view;
    UIView *toV = [ctx viewForKey:UITransitionContextToViewKey] ?: toVC.view;
    container.backgroundColor = [UIColor clearColor];
    toV.frame = [ctx finalFrameForViewController:toVC];
    BOOL push = self.pushing;
    [toV setNeedsLayout];
    [toV layoutIfNeeded];   // v1.68: land in final layout, no settle after the push
    if (push) [container addSubview:toV];
    else [container insertSubview:toV belowSubview:fromV];
    toV.alpha = 0;
    toV.transform = CGAffineTransformMakeTranslation(push ? 36 : -18, 0);
    BOOL interactive = [ctx isInteractive];
    void (^anim)(void) = ^{
        toV.alpha = 1;
        toV.transform = CGAffineTransformIdentity;
        fromV.alpha = 0;
        fromV.transform = CGAffineTransformMakeTranslation(push ? -18 : 36, 0);
    };
    void (^done)(BOOL) = ^(__unused BOOL finished) {
        BOOL cancelled = [ctx transitionWasCancelled];
        fromV.alpha = 1;
        fromV.transform = CGAffineTransformIdentity;
        toV.alpha = 1;
        toV.transform = CGAffineTransformIdentity;
        if (cancelled) [toV removeFromSuperview];
        [ctx completeTransition:!cancelled];
    };
    if (interactive) {
        [UIView animateWithDuration:[self transitionDuration:ctx] delay:0 options:UIViewAnimationOptionCurveLinear animations:anim completion:done];
    } else {
        [UIView animateWithDuration:[self transitionDuration:ctx] delay:0 usingSpringWithDamping:0.92 initialSpringVelocity:0 options:UIViewAnimationOptionCurveEaseOut animations:anim completion:done];
    }
}
@end

@interface DHGlassNavController : UINavigationController <UINavigationControllerDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIVisualEffectView *dhTopFade;
@property (nonatomic, strong) CAGradientLayer *dhTopFadeMask;
@property (nonatomic, strong) UIPanGestureRecognizer *dhBackPan;
@property (nonatomic, strong) UIView *dhBackground;
@property (nonatomic, strong) UIPercentDrivenInteractiveTransition *dhInteraction;
@property (nonatomic, strong) id dhThemeToken;
@end
@implementation DHGlassNavController
- (void)viewDidLoad {
    [super viewDidLoad];
    objc_setAssociatedObject(self, &kDHGlassNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (@available(iOS 13.0, *)) self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [UIColor clearColor];
    self.delegate = self;
    [self dhInstallBackground];
    DHGlassStyleNavBar(self);
    self.interactivePopGestureRecognizer.enabled = NO;
    // v1.69 (item 7): the floating card does not touch the screen edge, so
    // a screen-edge pan only fired by luck. A plain pan that starts in the
    // left part of the page and moves right drives the pop instead.
    UIPanGestureRecognizer *edge = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dhEdgePan:)];
    edge.delegate = self;
    edge.maximumNumberOfTouches = 1;
    [self.view addGestureRecognizer:edge];
    self.dhBackPan = edge;
    __weak DHGlassNavController *ws = self;
    self.dhThemeToken = [[NSNotificationCenter defaultCenter] addObserverForName:kDHSettingsThemeNote object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
        [ws dhRestyle];
    }];
}
- (void)dealloc {
    if (self.dhThemeToken) [[NSNotificationCenter defaultCenter] removeObserver:self.dhThemeToken];
}
- (void)dhInstallBackground {
    [self.dhBackground removeFromSuperview];
    self.dhBackground = nil;
    if (DHSettingsIsFloating(self)) return;   // the floating card draws the glass
    UIView *bg = DHPanelBackgroundView();
    bg.frame = self.view.bounds;
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bg.userInteractionEnabled = NO;
    [self.view insertSubview:bg atIndex:0];
    self.dhBackground = bg;
}
- (void)dhRestyle {
    [self dhInstallBackground];
    DHGlassStyleNavBar(self);
    for (UIViewController *vc in self.viewControllers) {
        DHGlassStyleVC(vc);
        if ([vc isKindOfClass:[UITableViewController class]] && vc.isViewLoaded) [((UITableViewController *)vc).tableView reloadData];
    }
}
- (void)navigationController:(UINavigationController *)nc willShowViewController:(UIViewController *)vc animated:(BOOL)animated {
    DHGlassStyleVC(vc);
    // v1.68 (item 7): switch the bar before the page is laid out, not
    // animated with the push - the sliding bar changed the safe area
    // mid-push, so every page jumped down once it landed.
    if (DHSettingsIsFloating(self)) {
        [nc setNavigationBarHidden:(vc == nc.viewControllers.firstObject) animated:NO];
        vc.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    }
}
- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)nc animationControllerForOperation:(UINavigationControllerOperation)op fromViewController:(UIViewController *)fromVC toViewController:(UIViewController *)toVC {
    if (op == UINavigationControllerOperationNone) return nil;
    DHGlassFadeAnimator *a = [[DHGlassFadeAnimator alloc] init];
    a.pushing = (op == UINavigationControllerOperationPush);
    return a;
}
- (id<UIViewControllerInteractiveTransitioning>)navigationController:(UINavigationController *)nc interactionControllerForAnimationController:(id<UIViewControllerAnimatedTransitioning>)ac {
    return self.dhInteraction;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (g != self.dhBackPan) return YES;
    if (self.viewControllers.count < 2 || self.dhInteraction || self.transitionCoordinator) return NO;
    UIPanGestureRecognizer *p = (UIPanGestureRecognizer *)g;
    // v1.7-4: a right swipe anywhere on the page goes back
    CGPoint v = [p velocityInView:self.view];
    return v.x > 0 && fabs(v.x) > fabs(v.y);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    // the page's own vertical scroll waits for a horizontal back swipe to fail
    // (v1.7-5: see shouldReceiveTouch below for switches / sliders)
    return g == self.dhBackPan && [other.view isKindOfClass:[UIScrollView class]];
}
// v1.7-5: grouped rows (cells with switches) kept the swipe. Run beside
// any non-scroll recogniser; a touch that starts on a switch or slider
// stays theirs.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return g == self.dhBackPan && ![other.view isKindOfClass:[UIScrollView class]];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    if (g != self.dhBackPan) return YES;
    for (UIView *u = touch.view; u && u != self.view; u = u.superview) {
        if ([u isKindOfClass:[UISwitch class]] || [u isKindOfClass:[UISlider class]]) return NO;
    }
    return YES;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self dhLayoutTopFade];
}
- (void)navigationController:(UINavigationController *)nc didShowViewController:(UIViewController *)vc animated:(BOOL)animated {
    self.dhInteraction = nil;
    [self dhLayoutTopFade];
}
- (void)dhLayoutTopFade {
    BOOL want = DHSettingsIsFloating(self) && self.viewControllers.count > 1;
    if (!want) { self.dhTopFade.hidden = YES; return; }
    if (!self.dhTopFade) {
        // v1.7-6 (item 4): lighter, long smooth falloff instead of a hard edge
        UIVisualEffectView *fade = DHSoftFadeBand(YES, 1);   // v1.7-8: blur 100% at the top → 0%
        CAGradientLayer *m = (CAGradientLayer *)fade.layer.mask;
        self.dhTopFade = fade;
        self.dhTopFadeMask = m;
    }
    UIView *fade = self.dhTopFade;
    [self.view insertSubview:fade belowSubview:self.navigationBar];
    CGFloat h = CGRectGetMaxY(self.navigationBar.frame) + 48;
    fade.frame = CGRectMake(0, 0, CGRectGetWidth(self.view.bounds), h);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.dhTopFadeMask.frame = fade.bounds;
    [CATransaction commit];
    fade.hidden = NO;
    // v1.7-8 (item 1): iOS 26 draws its own scroll-edge band under the
    // bar with a hard bottom edge; hide it so only our soft fade remains
    UIViewController *top = self.topViewController;
    UIScrollView *sv = [top isKindOfClass:[UITableViewController class]] ? ((UITableViewController *)top).tableView : ([top.view isKindOfClass:[UIScrollView class]] ? (UIScrollView *)top.view : nil);
    if (!sv) for (UIView *v in top.view.subviews) if ([v isKindOfClass:[UIScrollView class]]) { sv = (UIScrollView *)v; break; }
    if ([sv respondsToSelector:NSSelectorFromString(@"topEdgeEffect")]) {
        @try { [[sv valueForKey:@"topEdgeEffect"] setValue:@YES forKey:@"hidden"]; } @catch (NSException *e) {}
    }
}
- (void)dhEdgePan:(UIPanGestureRecognizer *)g {
    CGFloat w = MAX(CGRectGetWidth(self.view.bounds), 1);
    CGFloat t = [g translationInView:self.view].x;
    CGFloat progress = MIN(MAX(t / w, 0), 1);
    switch (g.state) {
        case UIGestureRecognizerStateBegan:
            self.dhInteraction = [[UIPercentDrivenInteractiveTransition alloc] init];
            [self popViewControllerAnimated:YES];
            break;
        case UIGestureRecognizerStateChanged:
            [self.dhInteraction updateInteractiveTransition:progress];
            break;
        case UIGestureRecognizerStateEnded: {
            CGFloat v = [g velocityInView:self.view].x;
            if (progress > 0.3 || v > 500) {
                [self.dhInteraction finishInteractiveTransition];
                UIImpactFeedbackGenerator *hap = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];   // v1.7-8 (item 4)
                [hap impactOccurred];
            }
            else [self.dhInteraction cancelInteractiveTransition];
            self.dhInteraction = nil;
            break;
        }
        default:
            [self.dhInteraction cancelInteractiveTransition];
            self.dhInteraction = nil;
            break;
    }
}
@end

// v1.67 (item 1): centred floating card over the video (XUU style).
// The card itself is the glass (毛玻璃 or 液态玻璃); the settings
// navigation lives inside it, so pages push and pop within the card.
// Tap outside or the ✕ closes it. Open: grows from 88% with a soft
// spring; close: shrinks and fades - the liquid-glass pop.
@interface DHFloatingPanelController : UIViewController <UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning>
@property (nonatomic, strong) UIView *dhDim;
@property (nonatomic, strong) UIView *dhCard;
@property (nonatomic, strong) UIView *dhCardBG;
@property (nonatomic, strong) DHGlassNavController *dhNav;
@property (nonatomic, assign) BOOL dhPresenting;
@property (nonatomic, strong) id dhThemeToken;
@end
@implementation DHFloatingPanelController
- (instancetype)init {
    self = [super init];
    if (self) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.transitioningDelegate = self;
        if (@available(iOS 13.0, *)) self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.dhDim = [[UIView alloc] initWithFrame:self.view.bounds];
    self.dhDim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dhDim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
    [self.dhDim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dhClose)]];
    [self.view addSubview:self.dhDim];

    self.dhCard = [[UIView alloc] init];
    self.dhCard.layer.cornerRadius = 30;
    if (@available(iOS 13.0, *)) self.dhCard.layer.cornerCurve = kCACornerCurveContinuous;
    self.dhCard.clipsToBounds = YES;
    [self.view addSubview:self.dhCard];
    [self dhInstallCardBackground];

    DHSettingsMainViewController *root = [[DHSettingsMainViewController alloc] init];
    DHGlassNavController *nav = [[DHGlassNavController alloc] init];
    objc_setAssociatedObject(nav, &kDHGlassNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(nav, &kDHFloatingNavKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    nav.viewControllers = @[root];
    [nav setNavigationBarHidden:YES animated:NO];
    [self addChildViewController:nav];
    nav.view.frame = self.dhCard.bounds;
    nav.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.dhCard addSubview:nav.view];
    [nav didMoveToParentViewController:self];
    self.dhNav = nav;

    __weak DHFloatingPanelController *ws = self;
    self.dhThemeToken = [[NSNotificationCenter defaultCenter] addObserverForName:kDHSettingsThemeNote object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *n) {
        [ws dhInstallCardBackground];
    }];
}
- (void)dealloc {
    if (self.dhThemeToken) [[NSNotificationCenter defaultCenter] removeObserver:self.dhThemeToken];
}
- (void)dhInstallCardBackground {
    [self.dhCardBG removeFromSuperview];
    UIView *bg = DHPanelBackgroundView();
    bg.frame = self.dhCard.bounds;
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    bg.userInteractionEnabled = NO;
    [self.dhCard insertSubview:bg atIndex:0];
    self.dhCardBG = bg;
    BOOL liquid = DHPanelStyle() == 1;
    self.dhCard.layer.borderWidth = liquid ? 0.8 : 0.5;
    self.dhCard.layer.borderColor = [UIColor colorWithWhite:1 alpha:liquid ? 0.32 : 0.12].CGColor;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    UIEdgeInsets sa = self.view.safeAreaInsets;
    // v1.68: smaller card (was up to 400 x 700)
    CGFloat w = MIN(CGRectGetWidth(b) - 64, 340);
    CGFloat h = MIN(CGRectGetHeight(b) - sa.top - sa.bottom - 200, 560);
    self.dhCard.bounds = CGRectMake(0, 0, w, MAX(h, 340));
    self.dhCard.center = CGPointMake(CGRectGetMidX(b), sa.top + (CGRectGetHeight(b) - sa.top - sa.bottom) / 2);
}
- (void)dhClose { [self dismissViewControllerAnimated:YES completion:nil]; }
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)p presentingController:(UIViewController *)pc sourceController:(UIViewController *)s {
    self.dhPresenting = YES; return self;
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)d {
    self.dhPresenting = NO; return self;
}
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)ctx { return self.dhPresenting ? 0.5 : 0.28; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)ctx {
    UIView *container = [ctx containerView];
    if (self.dhPresenting) {
        self.view.frame = container.bounds;
        [container addSubview:self.view];
        [self.view layoutIfNeeded];
        self.dhDim.alpha = 0;
        self.dhCard.alpha = 0;
        self.dhCard.transform = CGAffineTransformMakeScale(0.88, 0.88);
        [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.4 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.dhDim.alpha = 1;
            self.dhCard.alpha = 1;
            self.dhCard.transform = CGAffineTransformIdentity;
        } completion:^(__unused BOOL f) { [ctx completeTransition:![ctx transitionWasCancelled]]; }];
    } else {
        [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            self.dhDim.alpha = 0;
            self.dhCard.alpha = 0;
            self.dhCard.transform = CGAffineTransformMakeScale(0.9, 0.9);
        } completion:^(__unused BOOL f) {
            [self.view removeFromSuperview];
            [ctx completeTransition:![ctx transitionWasCancelled]];
        }];
    }
}
@end

static void DHPresentSettingsSheet(void) {
    UIViewController *top = DHTopViewController();
    if (!top) return;
    DHFloatingPanelController *panel = [[DHFloatingPanelController alloc] init];
    dhTwoFingerOpenCount++;
    DHNoteLastAction(@"双指长按呼出设置");
    [top presentViewController:panel animated:YES completion:nil];
}
@implementation DHTwoFingerHelper
- (void)handle:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [fb impactOccurred];
    DHPresentSettingsSheet();
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)g {
    if (!DHTwoFingerSettingsEnabled()) return NO;
    UIWindow *win = (UIWindow *)g.view;
    if (!dhBarFeedVisible && [win isKindOfClass:[UIWindow class]]) {
        // v1.7-1: a share panel closed by 实况照片 / save never gives the
        // feed a viewDidAppear, so the flag stayed NO. If the feed is
        // what is actually under the finger area, it is visible again.
        UIViewController *feed = DHFindViewControllerNamed(@"AWEFeedTableViewController");
        UIView *hit = [win hitTest:CGPointMake(CGRectGetMidX(win.bounds), CGRectGetMidY(win.bounds)) withEvent:nil];
        if (feed.isViewLoaded && feed.view.window == win && hit && [hit isDescendantOfView:feed.view]) DHBarFeedVisibilityChanged(YES);
    }
    if (!dhBarFeedVisible) return NO;
    UIViewController *root = [win isKindOfClass:[UIWindow class]] ? win.rootViewController : nil;
    UIViewController *top = DHTopViewController();
    // a sheet, panel or page presented over the feed keeps its own gestures
    if (!root || (top && top != root && top.presentingViewController)) return NO;
    return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return ![other isKindOfClass:[UILongPressGestureRecognizer class]];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:[UILongPressGestureRecognizer class]] && ![other isKindOfClass:[DHTwoFingerPress class]];
}
@end

static DHTwoFingerHelper *DHTwoFingerHelperShared(void) {
    static DHTwoFingerHelper *h = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ h = [[DHTwoFingerHelper alloc] init]; });
    return h;
}
static void DHTwoFingerInstallIfNeeded(void) {
    if (!DHTwoFingerSettingsEnabled()) return;
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    for (UIGestureRecognizer *g in win.gestureRecognizers) if ([g isKindOfClass:[DHTwoFingerPress class]]) return;
    DHTwoFingerPress *g = [[DHTwoFingerPress alloc] initWithTarget:DHTwoFingerHelperShared() action:@selector(handle:)];
    g.numberOfTouchesRequired = 2;
    g.minimumPressDuration = 0.5;
    g.cancelsTouchesInView = YES;
    g.delegate = DHTwoFingerHelperShared();
    [win addGestureRecognizer:g];
}

// ================= hooks =================
// NOTE: %ctor must come AFTER all %hook blocks (at the end of the
// file): %init expands inline and references the hook symbols
// generated from the %hook blocks above it. Putting %ctor before
// them fails to compile with undeclared _logos_method identifiers.
%hook _TtC28AWECommentPanelListSwiftImpl21CommentViewController
- (void)viewDidLoad {
    %orig;
    dhCommentListVC = self;
    dhSeenCommentListVC = [NSStringFromClass(object_getClass(self)) copy];
    // v1.14 (3): same reset as viewDidAppear (see below) — a fresh
    // list VC starts with no sort cache at all.
    DHResetCommentSortCache();
    dhCommentPanelAppearedAt = 0;
    dhSortButtonPositioned = NO;
    dhCurrentTabIndex = -1;
}
// v1.5: panel visibility gates the sort — closing the panel must
// never trigger a full re-sort / model read (see DHApplySortToViewModel).
// v1.39 (item 1): the cover flashes during the panel-open
// animation because the first hide waited for the +0.5s probe.
// Hide synchronously as the panel starts opening (viewWillAppear)
// and again in viewDidAppear; the didMoveToWindow hook below
// catches covers created after this, and the 0.5s loop stays as
// the backstop until the panel closes.
- (void)viewWillAppear:(BOOL)arg1 {
    %orig;
    dhCommentPanelVisible = YES;
    dhBlackBlockOpenStartedAt = [[NSDate date] timeIntervalSince1970];
    dhBlackBlockFirstHideDesc = nil;
    dhBlackBlockFirstHideRecordedThisOpen = NO;
    DHBlackCoverSweep(NO);
    // v1.41 (item 2): land the sort-button disc colour on every
    // panel open, not only after a settings visit — the button
    // must be right from the first frame.
    if (dhSortButtonContainer) DHApplySortButtonAppearance(dhSortButtonContainer, dhSortButton, @"面板打开");
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    // v1.14 (3): the list VC / VM is REUSED across videos — this
    // hook fires on every panel open, viewDidLoad does not. Reset
    // the sort cache here so the next apply re-captures the
    // original list from the CURRENT video's comments instead of
    // writing back the previous video's (that is how "切视频还是
    // 同一个评论" happened). Record the open in the probe too.
    DHResetCommentSortCache();
    dhCommentPanelVisible = YES;
    DHBlackCoverSweep(NO); // v1.39 (item 1): hide at once, do not wait for the +0.5s probe.
    if (dhSortButtonContainer) DHApplySortButtonAppearance(dhSortButtonContainer, dhSortButton, @"面板打开");
    dhCommentPanelAppearedAt = [[NSDate date] timeIntervalSince1970];
    // v1.30 (black cover): 0.5s after the panel opens, hide the
    // HUD top black cover if it is there (re-added from v1.25).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (dhCommentPanelVisible) DHProbeCommentTopBlackBlock();
    });
    // v1.31 (black cover, continuous): the cover can appear later
    // than the 0.5s probe, or be re-created after being hidden, so
    // keep re-checking every 0.5s while the panel is open. The loop
    // stops itself when the panel closes (dhCommentPanelVisible).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHBlackCoverSweepLoop();
    });
    // v1.17: capture the panel's aweme id at open time from the
    // validated interactor — the list VC/VM carry no aweme property
    // (41.4.0 dump: only pageContext), so without this the sort
    // session key is never established and the mode is not reliably
    // kept per video. Cleared in viewWillDisappear below.
    dhCommentPanelOpenedAwemeId = nil;
    if (dhInteractor) {
        id openAweme = DHValueForKeySafe(dhInteractor, @"model");
        if (openAweme && DHValidateAweme(openAweme)) dhCommentPanelOpenedAwemeId = DHAwemeID(openAweme);
    }
    DHRecordCommentPanelOpenedProbe();
}
- (void)viewWillDisappear:(BOOL)arg1 {
    dhCommentPanelVisible = NO;
    dhCommentPanelClosedAt = [[NSDate date] timeIntervalSince1970];
    dhCommentPanelClosedAtForCover = dhCommentPanelClosedAt;
    dhCommentPanelAppearedAt = 0;
    dhCommentPanelOpenedAwemeId = nil;
    // v1.30 (black cover): restore the HUD top black cover the
    // comment probe hid (separate key from fullscreen's, so the
    // two never fight).
    DHCommentBlackCoverRestore();
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHRepositionSortButton();
}
%end

%hook _TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController
- (void)viewDidLoad {
    DHNoteCommentOpenIntent();   // v1.66: a video's first open builds this VC
    %orig;
    dhInnerVC = self;
    dhSeenCommentInnerVC = [NSStringFromClass(object_getClass(self)) copy];
    id innerSelf = self;
    // Install twice (0.4s and 1.0s): the top row may not be laid out
    // at 0.4s yet. DHInstallSortButton is idempotent (tag check).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSortButton(innerSelf);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallSortButton(innerSelf);
        DHRepositionSortButton();
    });
}
- (void)tabContainerSectionController:(id)arg1 didSelectItemAtIndex:(NSInteger)arg2 itemViewController:(id)arg3 isByTap:(BOOL)arg4 {
    %orig;
    dhCurrentTabIndex = arg2;
    if (dhSortButtonContainer) dhSortButtonContainer.hidden = !DHCommentSortEnabled() || (arg2 != 0);
    else if (dhSortButton) dhSortButton.hidden = !DHCommentSortEnabled() || (arg2 != 0);
}
%end

%hook AWECommentContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;

    // v1.22 (item 2): layout fires constantly, including while the panel
    // is being torn down — only touch the sort button when this
    // container is actually on screen and its inner VC is alive in
    // the same window, and never let our install crash the layout.
    @try {
        if (!((UIViewController *)self).view.window) return;
        DHNoteCommentOpenIntent();   // v1.66
        if (dhInnerVC) {
            UIView *innerView = nil;
            @try { innerView = [(UIViewController *)dhInnerVC view]; } @catch (NSException *e) { innerView = nil; }
            if (innerView && innerView.window == ((UIViewController *)self).view.window) DHInstallSortButton(dhInnerVC);
        }
        DHRepositionSortButton();
    } @catch (NSException *e) {}
}
%end

// v1.16 (item 3): comment long-press menu slimming — runs FIRST in
// the replaceBySectionViewModels: hooks, only when self is the
// long-press list VM (…CommentLongPressPanel…ListViewModel).
// Returns YES when it handled the call (caller must skip the sort
// apply — the sort engine itself also refuses LongPressPanel VMs).
static BOOL DHFilterCommentMenuSections(id vm, NSArray *sections) {
    NSString *clsName = NSStringFromClass([vm class]);
    if (![clsName containsString:@"CommentLongPressPanel"] || ![clsName containsString:@"ListViewModel"]) return NO;
    dhCommentMenuSectionCalls++;
    NSArray *filtered = DHCommentFilterSections(sections);
    dhCommentMenuProbe = [NSString stringWithFormat:@"分区调用=%ld次 模型调用=%ld次 目录=%lu项",
        (long)dhCommentMenuSectionCalls, (long)dhCommentMenuModelCalls,
        (unsigned long)DHCommentMenuCatalog().count];
    if (filtered.count != sections.count) {
        dhApplyingSort = YES;
        @try { [vm replaceBySectionViewModels:filtered]; } @catch (NSException *e) {}
        dhApplyingSort = NO;
    }
    return YES;
}

%hook AWEBaseListViewModel
- (void)replaceBySectionViewModels:(NSArray *)arg1 {
    %orig;
    if (dhApplyingSort) return;
    if (DHFilterCommentMenuSections(self, arg1)) return;
    DHApplySortToViewModel(self);
}
// v1.1: the real data flow may go through the sync variants or the
// plain setter instead of replaceBySectionViewModels: (see
// DIAGNOSIS_v1.md §2 root cause 4). All three are confirmed in
// AWEBaseListViewModel.h. dhApplyingSort guards re-entry.
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (dhApplyingSort) return;
    if (DHFilterCommentMenuSections(self, arg1)) return;
    DHApplySortToViewModel(self);
}
- (void)bdv_replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)setSectionViewModelsArray:(NSArray *)arg1 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)appendSectionViewModels:(NSArray *)arg1 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections) {
        // Dedupe: base-class and Swift-subclass hooks can both fire for one
        // append if the override calls super.
        NSMutableArray *grown = [dhOriginalSections mutableCopy];
        for (id item in arg1) {
            if (![grown containsObject:item]) [grown addObject:item];
        }
        dhOriginalSections = [grown copy];
    }
    DHApplySortToViewModel(self);
}
- (void)updateBySectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections &&
        [[self sectionViewModelsArray] count] == [dhOriginalSections count]) {
        DHApplySortToViewModel(self);
    }
}
%end

%hook _TtC19AWECommentSwiftImpl27AWECommentBaseListViewModel
- (void)replaceBySectionViewModels:(NSArray *)arg1 {
    %orig;
    if (dhApplyingSort) return;
    if (DHFilterCommentMenuSections(self, arg1)) return;
    DHApplySortToViewModel(self);
}
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (dhApplyingSort) return;
    if (DHFilterCommentMenuSections(self, arg1)) return;
    DHApplySortToViewModel(self);
}
- (void)appendSectionViewModels:(NSArray *)arg1 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections) {
        // Dedupe: base-class and Swift-subclass hooks can both fire for one
        // append if the override calls super.
        NSMutableArray *grown = [dhOriginalSections mutableCopy];
        for (id item in arg1) {
            if (![grown containsObject:item]) [grown addObject:item];
        }
        dhOriginalSections = [grown copy];
    }
    DHApplySortToViewModel(self);
}
- (void)updateBySectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2 {
    %orig;
    if (dhApplyingSort) return;
    if (dhOriginalVM == self && dhOriginalSections &&
        [[(id)self sectionViewModelsArray] count] == [dhOriginalSections count]) {
        DHApplySortToViewModel(self);
    }
}
%end

// v1.6 share hooks: the panel VC is the real host — apply directly
// to self in its viewDidAppear / viewDidLayoutSubviews instead of
// hunting for the contact-list VC (v1.5 never found it). The
// setBottomButtons: filter below is only the half-screen backup.
%hook AWEIMShareContactListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    dhShareContactLayoutCount++;
    DHApplyShareButtonsFrom(self, @"联系人VC布局");
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhShareContactAppearCount++;
    DHApplyShareButtonsFrom(self, @"联系人VC出现");
    DHArmShareTick(@"联系人VC出现");
}
- (void)setBottomButtons:(NSArray *)arg1 {
    // v1.6: filter at the data source (half-screen path only):
    // rebuild the array without any element whose title contains
    // "建群", then %orig with the new array. (The old code called
    // %orig with the original array and relied on the UI scan.)
    dhShareSetBottomButtonsCount++;
    if (DHShareHideEnabled() && arg1) {
        NSMutableArray *filtered = [arg1 mutableCopy];
        BOOL removed = NO;
        for (NSInteger i = (NSInteger)filtered.count - 1; i >= 0; i--) {
            id el = filtered[i];
            NSString *t = DHValueForKeySafe(el, @"title");
            if (![t isKindOfClass:[NSString class]] && [el respondsToSelector:@selector(title)]) {
                @try { t = [el title]; } @catch (NSException *e) { t = nil; }
            }
            if ([t isKindOfClass:[NSString class]] && [t containsString:@"建群"]) {
                [filtered removeObjectAtIndex:i];
                removed = YES;
            }
        }
        if (removed) {
            %orig(filtered);
            DHApplyShareButtonsFrom(self, @"setBottomButtons过滤");
            return;
        }
    }
    %orig;
    DHApplyShareButtonsFrom(self, @"setBottomButtons");
}
// v1.2 (D): Douyin re-titles/re-enables the send button here on every
// selection change, which can undo our hide/widen — re-apply after it.
- (void)updateSendButtonWithSelectdCount:(NSUInteger)arg1 {
    %orig;
    DHApplyShareButtonsFrom(self, @"选人改标题");
}
// v1.4 (E): also re-apply after updateSendButtonState (header:
// - updateSendButtonState // v16@0:8), which can re-title the send
// button without going through updateSendButtonWithSelectdCount:.
- (void)updateSendButtonState {
    %orig;
    DHApplyShareButtonsFrom(self, @"updateSendButtonState");
}
%end

// v1.5 (SHARE_CHECK_v15 §5.1): factory + container + outer-panel
// triggers. The factory hook records the VC class actually built
// (three-way choice) — that alone settles whether the contact-list
// VC is ever created on this device.
%hook AWEIMShareServiceUtils
+ (id)shareListViewControllerWithModel:(id)arg1 {
    id vc = %orig;
    dhShareFactoryCount++;
    dhShareFactoryVCName = vc ? [NSStringFromClass([vc class]) copy] : @"(nil)";
    if (vc) DHApplyShareButtonsFrom(vc, @"工厂");
    DHArmShareTick(@"工厂");
    return vc;
}
+ (void)transferToShareListWithModel:(id)arg1 {
    %orig;
    dhShareTransferCount++;
    dhShareLastTrigger = @"transferToShareList";
    DHArmShareTick(@"transferToShareList");
}
%end

%hook AWEIMShareModuleService
- (void)p_openSharePanelWithTransferModel:(id)arg1 config:(id)arg2 {
    %orig;
    dhSharePOpenCount++;
    dhShareLastTrigger = @"p_openSharePanel";
    DHArmShareTick(@"p_openSharePanel");
}
%end

%hook AWEIMHalfScreenContainerViewController
- (id)initWithRootViewController:(id)arg1 {
    id result = %orig;
    dhShareContainerInitCount++;
    dhShareContentVCName = arg1 ? [NSStringFromClass([arg1 class]) copy] : @"(nil)";
    dhShareLastTrigger = @"容器init";
    DHArmShareTick(@"容器init");
    return result;
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhShareContainerAppearCount++;
    id content = DHValueForKeySafe(self, @"contentViewController");
    if (content) {
        dhShareContentVCName = [NSStringFromClass([content class]) copy];
        DHApplyShareButtonsFrom(content, @"容器出现");
    } else {
        DHApplyShareButtonsFrom(self, @"容器出现");
    }
    DHArmShareTick(@"容器出现");
}
// NOTE: this class has viewWillLayoutSubviews but NO
// viewDidLayoutSubviews — never hook a method that does not exist.
- (void)viewWillLayoutSubviews {
    %orig;
    dhShareContainerLayoutCount++;
    id content = DHValueForKeySafe(self, @"contentViewController");
    if (content) DHApplyShareButtonsFrom(content, @"容器布局");
}
%end

%hook AWESharePanelContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    dhShareOuterLayoutCount++;
    id presented = DHValueForKeySafe(self, @"presentedController");
    if (presented) DHApplyShareButtonsFrom(presented, @"外层布局");
    else DHApplyShareButtonsFrom(self, @"外层布局");
    DHArmShareTick(@"外层布局");
}
%end

// v1.69 (item 4): the v1.68 config patch found nothing to strip - the
// share panel's 实况照片 makes the Live Photo from the video's download
// address, and that file already carries the watermark. Douyin's own flow
// stays; only the moment it is used is intercepted:
//  - a touch on the 实况照片 cell arms a 45 s window (the recogniser never
//    recognises, so the native tap runs exactly as before);
//  - while armed, AWEVideoModel's download address getters return the
//    play address (the clean stream), and any client watermark switch on
//    a LivePhoto / WaterMark config class returns NO / nil.
static CFAbsoluteTime dhShareLiveArmedUntil = 0;
static BOOL DHShareLiveArmed(void) {
    return DHShareLivePhotoNoWatermarkEnabled() && CFAbsoluteTimeGetCurrent() < dhShareLiveArmedUntil;
}
static BOOL DHShareLiveIsCommentConfig(id obj) {
    static Class cc = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cc = NSClassFromString(@"AWECommentMediaDownloadConfigLivePhoto"); });
    return cc && [obj isKindOfClass:cc];
}
static void DHPatchLiveWatermarkSelector(Class cls, SEL sel, BOOL isObject, NSMutableArray *log) {
    unsigned int n = 0;
    Method *list = class_copyMethodList(cls, &n);
    Method own = NULL;
    for (unsigned int i = 0; i < n; i++) if (method_getName(list[i]) == sel) { own = list[i]; break; }
    free(list);
    if (!own) return;
    IMP orig = method_getImplementation(own);
    const char *types = method_getTypeEncoding(own);
    // v1.7-1: forbidWatermark / shouldForbidWartermark mean "no watermark"
    // when YES; v1.7-0 returned NO there, which asked for the watermark.
    BOOL forbid = [NSStringFromSelector(sel) rangeOfString:@"forbid" options:NSCaseInsensitiveSearch].location != NSNotFound;
    // v1.7-4: isForbidDownload / checkShouldForbidDownload... block the
    // native 实况照片 on some videos ("此类视频暂不支持下载"): NO while armed.
    if ([NSStringFromSelector(sel) rangeOfString:@"Download"].location != NSNotFound) forbid = NO;
    if (isObject) {
        if (!types || types[0] != '@') return;
        id (*fo)(id, SEL) = (id (*)(id, SEL))orig;
        IMP imp = imp_implementationWithBlock(^id(id self_) {
            BOOL strip = DHShareLiveIsCommentConfig(self_) ? DHCommentLiveNoWatermarkEnabled() : DHShareLiveArmed();
            if (strip) { DHShareLiveHit([NSString stringWithFormat:@"%s.%@", class_getName(object_getClass(self_)), NSStringFromSelector(sel)]); return nil; }
            return fo(self_, sel);
        });
        method_setImplementation(own, imp);
    } else {
        if (!types) return;
        if (types[0] == 'q' || types[0] == 'Q' || types[0] == 'i' || types[0] == 'I' || types[0] == 'l' || types[0] == 'L') {
            // integer watermark switches / types -> 0 while armed
            long long (*fi)(id, SEL) = (long long (*)(id, SEL))orig;
            IMP iimp = imp_implementationWithBlock(^long long(id self_) {
                BOOL strip = DHShareLiveIsCommentConfig(self_) ? DHCommentLiveNoWatermarkEnabled() : DHShareLiveArmed();
                if (strip) { DHShareLiveHit([NSString stringWithFormat:@"%s.%@", class_getName(object_getClass(self_)), NSStringFromSelector(sel)]); return forbid ? 1 : 0; }
                return fi(self_, sel);
            });
            method_setImplementation(own, iimp);
            [log addObject:[NSString stringWithFormat:@"%s.%@", class_getName(cls), NSStringFromSelector(sel)]];
            return;
        }
        if (types[0] != 'B' && types[0] != 'c') return;
        BOOL (*fb)(id, SEL) = (BOOL (*)(id, SEL))orig;
        IMP imp = imp_implementationWithBlock(^BOOL(id self_) {
            BOOL strip = DHShareLiveIsCommentConfig(self_) ? DHCommentLiveNoWatermarkEnabled() : DHShareLiveArmed();
            if (strip) { DHShareLiveHit([NSString stringWithFormat:@"%s.%@", class_getName(object_getClass(self_)), NSStringFromSelector(sel)]); return forbid ? YES : NO; }
            return fb(self_, sel);
        });
        method_setImplementation(own, imp);
    }
    [log addObject:[NSString stringWithFormat:@"%s.%@", class_getName(cls), NSStringFromSelector(sel)]];
}
// the download address -> play address while armed
static void DHPatchVideoDownloadURL(Class cls, NSString *selName, NSMutableArray *log) {
    SEL sel = NSSelectorFromString(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    const char *types = method_getTypeEncoding(m);
    if (!types || types[0] != '@') return;
    IMP orig = method_getImplementation(m);
    id (*fo)(id, SEL) = (id (*)(id, SEL))orig;
    IMP imp = imp_implementationWithBlock(^id(id self_) {
        id o = fo(self_, sel);
        if (!DHShareLiveArmed()) return o;
        for (NSString *k in @[@"playURL", @"h264URL", @"playAddr"]) {
            id clean = DHValueForKeySafe(self_, k);
            if (clean && clean != o) { DHShareLiveHit([@"AWEVideoModel." stringByAppendingString:selName]); return clean; }
        }
        return o;
    });
    class_replaceMethod(cls, sel, imp, types);
    [log addObject:[NSString stringWithFormat:@"%s.%@", class_getName(cls), selName]];
}
static void DHInstallShareLiveNoWatermark(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    NSMutableArray *log = [NSMutableArray array];
    Class vm = NSClassFromString(@"AWEVideoModel");
    if (vm) for (NSString *sn in @[@"downloadURL", @"downloadAddr", @"downloadURLModel", @"watermarkDownloadURL"]) DHPatchVideoDownloadURL(vm, sn, log);
    NSMutableSet *images = [NSMutableSet set];
    Class anchor = NSClassFromString(@"AWECommentMediaDownloadConfigLivePhoto");
    if (anchor && class_getImageName(anchor)) [images addObject:@(class_getImageName(anchor))];
    if (vm && class_getImageName(vm)) [images addObject:@(class_getImageName(vm))];
    NSArray *boolSels = @[@"needClientWaterMark", @"needClientEndWaterMark", @"needWaterMark", @"needWatermark", @"needServerWaterMark", @"shouldAddWaterMark", @"shouldAddWatermark", @"enableWaterMark", @"needAddWaterMark", @"needEndWaterMark", @"isNeedWaterMark", @"enableClientWaterMark", @"shouldAddEndWatermark"];
    NSArray *objSels = @[@"watermarkConfig", @"waterMarkConfig"];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *img in images) {
        unsigned int count = 0;
        const char **names = objc_copyClassNamesForImage(img.UTF8String, &count);
        if (!names) continue;
        for (unsigned int i = 0; i < count; i++) {
            const char *nm = names[i];
            BOOL live = strstr(nm, "LivePhoto") != NULL;
            BOOL wm = strstr(nm, "WaterMark") || strstr(nm, "Watermark");
            if (!live && !wm) continue;
            if (live && !wm && !(strstr(nm, "Config") || strstr(nm, "Download") || strstr(nm, "Save") || strstr(nm, "Export"))) continue;
            if (strstr(nm, "AWECommentMediaDownloadConfigLivePhoto") || strstr(nm, "Invisible")) continue;
            NSString *key = @(nm);
            if ([seen containsObject:key]) continue;
            [seen addObject:key];
            Class cls = objc_getClass(nm);
            if (!cls) continue;
            for (NSString *sn in boolSels) DHPatchLiveWatermarkSelector(cls, NSSelectorFromString(sn), NO, log);
            for (NSString *sn in objSels) DHPatchLiveWatermarkSelector(cls, NSSelectorFromString(sn), YES, log);
        }
        free(names);
    }
    // v1.7-0: every AWEMediaDownloadConfig* class (and its own superclass
    // chain): any no-argument getter whose name mentions watermark.
    NSMutableArray *dump = [NSMutableArray array];
    NSMutableSet *patched = [NSMutableSet set];
    for (NSString *img in images) {
        unsigned int count = 0;
        const char **names = objc_copyClassNamesForImage(img.UTF8String, &count);
        if (!names) continue;
        for (unsigned int i = 0; i < count; i++) {
            if (strncmp(names[i], "AWEMediaDownloadConfig", 22) != 0) continue;
            for (Class c = objc_getClass(names[i]); c && c != [NSObject class]; c = class_getSuperclass(c)) {
                NSString *cn = @(class_getName(c));
                if ([patched containsObject:cn]) break;
                [patched addObject:cn];
                unsigned int mc = 0;
                Method *ml = class_copyMethodList(c, &mc);
                NSMutableArray *ms = [NSMutableArray array];
                for (unsigned int k = 0; k < mc; k++) {
                    NSString *sn = NSStringFromSelector(method_getName(ml[k]));
                    if ([sn containsString:@":"] || [sn hasPrefix:@"."] || [sn hasPrefix:@"set"]) continue;
                    [ms addObject:sn];
                    BOOL dlForbid = [sn isEqualToString:@"isForbidDownload"] || [sn hasPrefix:@"checkShouldForbidDownload"];
                    if (!dlForbid && [sn rangeOfString:@"watermark" options:NSCaseInsensitiveSearch].location == NSNotFound
                        && [sn rangeOfString:@"wartermark" options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
                    if ([log containsObject:[NSString stringWithFormat:@"%@.%@", cn, sn]]) continue;
                    const char *ty = method_getTypeEncoding(ml[k]);
                    BOOL isObj = ty && ty[0] == '@';
                    DHPatchLiveWatermarkSelector(c, method_getName(ml[k]), isObj, log);
                }
                free(ml);
                if ((dump.count < 8 && [cn containsString:@"LivePhoto"]) || [cn isEqualToString:@"AWEMediaDownloadConfig"] || [cn containsString:@"NoWatermark"]) {
                    NSArray *firstMs = ms.count > 40 ? [ms subarrayWithRange:NSMakeRange(0, 40)] : ms;
                    [dump addObject:[NSString stringWithFormat:@"%@{%@}", cn, [firstMs componentsJoinedByString:@" "]]];
                }
            }
        }
        free(names);
    }
    dhShareLiveMethodDump = dump.count ? [dump componentsJoinedByString:@"；"] : @"（没找到 AWEMediaDownloadConfig 类）";
    dhShareLiveWMProbe = log.count ? [NSString stringWithFormat:@"已挂 %lu 处：%@", (unsigned long)log.count, [log componentsJoinedByString:@"，"]] : @"没找到可拦截的方法";
}

// v1.7-5: the author turned saving off (保存至相册 grey), so Douyin
// toasts 此类型视频暂不支持下载. The plugin then downloads the video and
// cover itself and saves them as a Live Photo (once per tap).
static BOOL dhShareLiveFallbackDone = NO;
static void DHShareLiveFallback(void) {
    if (dhShareLiveFallbackDone) return;
    dhShareLiveFallbackDone = YES;
    id aweme = DHCurrentAwemeFromSource(nil, nil);
    id video = DHValueForKeySafe(aweme, @"video");
    NSArray *vids = DHSelectVideoCandidates(video);
    NSArray *urls = nil;
    for (NSString *k in @[@"originCover", @"coverURL", @"cover"]) {
        id c = DHValueForKeySafe(video, k);
        id l = DHValueForKeySafe(c, @"URLList") ?: DHValueForKeySafe(c, @"originURLList");
        if ([l isKindOfClass:[NSArray class]] && [l count]) { urls = l; break; }
    }
    NSArray *imgs = urls ? DHSelectImageCandidates(urls, nil) : nil;
    dhShareLiveWMProbe2 = [NSString stringWithFormat:@"作者禁存，插件接管：视频候选 %lu 个，封面候选 %lu 个", (unsigned long)vids.count, (unsigned long)imgs.count];
    if (!vids.count || !imgs.count) { DHShowToast(@"作者禁止保存，插件也没取到地址"); return; }
    DHShowToast(@"作者禁止保存，改用插件保存实况");
    DHDownloadLivePhotoCandidates(imgs, vids, @"分享·实况照片（作者禁存）");
}
// catch Douyin's "not downloadable" toast while 实况照片 is armed
static void DHShareLiveInstallToastWatch(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method m = class_getInstanceMethod([UILabel class], @selector(setText:));
        if (!m) return;
        void (*orig)(id, SEL, NSString *) = (void (*)(id, SEL, NSString *))method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(id self_, NSString *text) {
            orig(self_, @selector(setText:), text);
            if (text.length && DHShareLiveArmed() && [text containsString:@"暂不支持下载"]) {
                dispatch_async(dispatch_get_main_queue(), ^{ DHShareLiveFallback(); });
            }
        }));
    });
}
// touch-down arm, never recognises
@interface DHShareLiveArmRecognizer : UIGestureRecognizer
@end
@implementation DHShareLiveArmRecognizer
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (DHShareLivePhotoNoWatermarkEnabled()) {
        dhShareLiveArmedUntil = CFAbsoluteTimeGetCurrent() + 45;
        dhShareLiveHits = 0;
        [dhShareLiveHitMap removeAllObjects];
        [dhShareLiveURLLog removeAllObjects];
        dhShareLiveWMProbe2 = @"已点实况照片，拦截窗口 45 秒";
        dhShareLiveFallbackDone = NO;
        DHShareLiveInstallToastWatch();
    }
    self.state = UIGestureRecognizerStateFailed;
}
@end
static char kDHShareLiveArmKey;
static void DHShareLiveArmInstall(UIViewController *panel) {
    if (!DHShareLivePhotoNoWatermarkEnabled()) return;
    UIView *root = panel.view;
    if (!root) return;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    while (stack.count) {
        UIView *v = stack.lastObject;
        [stack removeLastObject];
        for (UIView *sub in v.subviews) [stack addObject:sub];
        if (![v isKindOfClass:[UILabel class]] || ![((UILabel *)v).text isEqualToString:@"实况照片"]) continue;
        UIView *cell = v.superview;
        for (UIView *up = v.superview; up && up != root; up = up.superview) {
            if ([up isKindOfClass:[UICollectionViewCell class]] || [up isKindOfClass:[UITableViewCell class]] || [up isKindOfClass:[UIControl class]]) { cell = up; break; }
        }
        if (!cell || objc_getAssociatedObject(cell, &kDHShareLiveArmKey)) continue;
        DHShareLiveArmRecognizer *g = [[DHShareLiveArmRecognizer alloc] initWithTarget:nil action:nil];
        g.cancelsTouchesInView = NO;
        g.delaysTouchesBegan = NO;
        g.delaysTouchesEnded = NO;
        [cell addGestureRecognizer:g];
        objc_setAssociatedObject(cell, &kDHShareLiveArmKey, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%hook AWESharePanelViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    DHInstallShareLiveNoWatermark();
    @try { DHShareLiveArmInstall((UIViewController *)self); } @catch (NSException *e) {}
    dhSharePanelAppearCount++;
    DHApplyShareButtonsFrom(self, @"面板出现");
    DHArmShareTick(@"面板出现");
    dhSharePanelOpenProbe = [NSString stringWithFormat:@"面板 %@ 目录 %lu 项（过滤累计 %ld 项，视图隐藏累计 %ld 行）", NSStringFromClass(object_getClass(self)), (unsigned long)DHShareMenuCatalog().count, (long)dhShareMenuFilteredOut, (long)dhShareMenuViewHidden];
    DHShareMenuHideRowsInView(((UIViewController *)self).view);
}
- (void)viewDidLayoutSubviews {
    %orig;
    dhSharePanelLayoutCount++;
    DHApplyShareButtonsFrom(self, @"面板布局");
    DHShareMenuHideRowsInView(((UIViewController *)self).view);
}
%end

// v1.5: comment long-press menu — our own save runs instead of the
// native one when it handles a sticker/image; otherwise %orig keeps
// the native "保存到相册" behaviour.
// v1.6: also hook elementShouldShow — v1.5 never hooked it and the
// native one returns NO for most comment types, so the menu item
// never appeared. Widen: YES when the comment has a sticker, any
// image, or any live photo, even when %orig says NO. The result and
// the content type are recorded in dhCommentShowProbe.
%hook _TtC33AWECommentLongPressPanelSwiftImpl37CommentLongPressPanelSaveImageElement
- (BOOL)elementShouldShow {
    BOOL orig = %orig;
    if (orig) {
        dhCommentShowProbe = @"elementShouldShow=原生YES";
        return YES;
    }
    // v1.7 (D): read the comment the SAME way
    // DHHandleCommentLongPressSave does —
    // element.commentPageContext.params.selectdComment — with
    // fallbacks to param.selectdComment, then params.mainComment.
    // The old code only read self.param, which can miss the
    // comment and return NO, so the menu item never appeared.
    id context = DHValueForKeySafe(self, @"commentPageContext");
    id params = DHValueForKeySafe(context, @"params");
    id comment = DHValueForKeySafe(params, @"selectdComment");
    if (!comment) {
        id param = DHValueForKeySafe(self, @"param");
        comment = DHValueForKeySafe(param, @"selectdComment");
    }
    if (!comment) comment = DHValueForKeySafe(params, @"mainComment");
    BOOL hasSticker = NO, hasImage = NO, hasLive = NO, hasEmoji = NO, hasAudio = NO;
    if ([comment isKindOfClass:[NSObject class]]) {
        id sticker = DHValueForKeySafe(comment, @"sticker");
        if (sticker) hasSticker = YES;
        NSArray *images = DHValueForKeySafe(comment, @"imageList");
        if ([images isKindOfClass:[NSArray class]]) {
            hasImage = images.count > 0;
            for (id img in images) {
                if (DHValueForKeySafe(img, @"livePhotoModel")) { hasLive = YES; break; }
            }
        }
        if ([DHValueForKeySafe(comment, @"decoratedEmojiInfo") count] > 0) hasEmoji = YES;
        // v1.19 (item 6): voice comments — DYYY saves comment audio
        // from audioModel.content.
        id audioM = DHValueForKeySafe(comment, @"audioModel");
        if (audioM && [(NSString *)DHValueForKeySafe(audioM, @"content") length] > 0) hasAudio = YES;
        // v1.6 fix: isContainLivePhoto is not declared anywhere
        // visible to the compiler (same undeclared-selector error
        // class as selectdComment above, hidden only because the
        // compiler stopped at the 20-error limit). Read it via KVC.
        if (!hasLive) {
            id liveFlag = DHValueForKeySafe(comment, @"isContainLivePhoto");
            if (liveFlag && [liveFlag boolValue]) hasLive = YES;
        }
    }
    BOOL show = hasSticker || hasImage || hasLive || hasEmoji || hasAudio;
    if (comment) dhLastStickerComment = comment;  // v1.11: sticker save reads the model from here (backup to the view chain).
    dhCommentShowProbe = [NSString stringWithFormat:@"elementShouldShow 原生NO → %@（表情=%@ 图片=%@ 实况=%@ 装饰表情=%@ 音频=%@）",
        show ? @"放宽YES" : @"仍NO", hasSticker ? @"有" : @"无", hasImage ? @"有" : @"无", hasLive ? @"有" : @"无", hasEmoji ? @"有" : @"无", hasAudio ? @"有" : @"无"];
    return show;
}
- (void)elementTapped {
    BOOL handled = DHHandleCommentLongPressSave(self);
    dhLastStickerComment = nil;  // v1.37 (item ①): never keep a stale comment
    if (handled) return;
    %orig;
}
%end

// v1.6: capture the long-pressed sticker view for the UIMenu fallback
// (DYYY: targetStickerView is set in handleLongPressWithGes: when
// the gesture begins on a YYAnimatedImageView).
%hook CommentCellStickerComponent
- (void)handleLongPressWithGes:(UIGestureRecognizer *)arg1 {
    if (arg1.state == UIGestureRecognizerStateBegan) {
        UIView *v = arg1.view;
        // v1.9: any image view counts (YYAnimatedImageView is a
        // UIImageView; the old exact class-name match missed
        // subclasses). The companion "保存表情包" capsule is placed
        // next to the "添加到表情" bubble once it appears.
        if (v && [v isKindOfClass:[UIImageView class]]) {
            dhTargetStickerView = v;
            dhLastStickerComment = nil;  // v1.37 (item ①): a new long-press starts fresh; the panel re-sets it
            DHInstallStickerSaveBubbleButton();
        }
    }
    %orig;
}
%end

// v1.6: UIMenu fallback — if a menu has "添加到表情" but no
// "保存到相册", append one that saves the captured sticker view.
// v1.9: no captured-view gate any more — the v1.8 gate required
// dhTargetStickerView to be set at menu-build time, and when the
// long-press capture missed the view the menu got no save item
// at all. The handler resolves the sticker at tap time instead.
%hook UIMenu
+ (UIMenu *)menuWithTitle:(NSString *)title image:(UIImage *)image identifier:(UIMenuIdentifier)identifier options:(UIMenuOptions)options children:(NSArray<UIMenuElement *> *)children {
    UIMenu *menu = %orig;
    if (children.count) {
        BOOL hasAddSticker = NO, hasSave = NO;
        for (id el in children) {
            if (![el isKindOfClass:[UIAction class]]) continue;
            NSString *t = [(UIAction *)el title];
            if ([t containsString:@"添加到表情"]) hasAddSticker = YES;
            if ([t containsString:@"保存到相册"]) hasSave = YES;
        }
        if (hasAddSticker && !hasSave) {
            // v1.10: resolve the captured view at TAP time, not
            // menu-build time — the old capture could be nil when
            // the long-press capture missed, and the item then did
            // nothing.
            UIAction *saveAction = [UIAction actionWithTitle:@"保存到相册" image:nil identifier:nil handler:^(__kindof UIAction *action) {
                dhStickerSaveEntryProbe = @"入口=UIMenu 保存到相册";
                DHSaveStickerView(dhTargetStickerView);
            }];
            NSMutableArray *newChildren = [children mutableCopy];
            [newChildren addObject:saveAction];
            menu = [[UIMenu alloc] initWithTitle:title image:image identifier:identifier options:options children:newChildren];
        }
    }
    return menu;
}
%end

// v1.6: comment image preview page — cache the VC + CellVC and
// install the "保存当前图" button.
%hook AWECommentMediaFeedViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhMediaFeedVC = self;
    NSInteger idx = -1;
    // v1.6 fix: currentIndex is not declared anywhere visible to
    // the compiler (same undeclared-selector error class, hidden
    // only by the 20-error limit). Read it via KVC; nil keeps -1.
    id curIdx = DHValueForKeySafe(self, @"currentIndex");
    if (curIdx) idx = (NSInteger)[curIdx integerValue];
    dhPreviewSaveProbe = [NSString stringWithFormat:@"预览页出现 currentIndex=%ld", (long)idx];
    DHInstallPreviewSaveButton(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    dhMediaFeedVC = self;
    DHInstallPreviewSaveButton(self);
}
- (void)viewDidDisappear:(BOOL)arg1 {
    %orig;
    UIButton *btn = (UIButton *)[self.view viewWithTag:987003];
    [btn removeFromSuperview];
    if (dhMediaFeedVC == self) dhMediaFeedVC = nil;
}
%end

%hook CommentMediaFeedCellViewController
- (void)viewDidLoad {
    %orig;
    dhMediaFeedCellVC = self;
}
- (void)viewDidLayoutSubviews {
    %orig;
    dhMediaFeedCellVC = self;
}
%end

// v1.6: preview-page long-press component — cache + probe only;
// the save itself runs through the long-press menu element.
%hook AWECommentMediaFeedNewLongPressComponent
- (void)handleLongPressWithGes:(UIGestureRecognizer *)arg1 {
    id c = DHValueForKeySafe(self, @"container");
    if (c && [NSStringFromClass([c class]) isEqualToString:@"AWECommentMediaFeedViewController"]) dhMediaFeedVC = c;
    %orig;
}
%end

// v1.5: chat emoticon preview — a download button on the preview
// container (the preview object itself is an NSObject, not a view).
%hook AWEIMEmoticonPreviewV2
- (void)layoutSubviews {
    %orig;
    if (!DHSaveChatStickerEnabled()) return;
    UIView *container = DHValueForKeySafe(self, @"container");
    if (![container isKindOfClass:[UIView class]]) return;
    UIButton *btn = (UIButton *)[container viewWithTag:kDHEmoticonSaveTag];
    if (!btn) {
        btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag = kDHEmoticonSaveTag;
        UIImage *icon = [UIImage systemImageNamed:@"arrow.down.circle"];
        if (icon) [btn setImage:icon forState:UIControlStateNormal];
        else [btn setTitle:@"↓" forState:UIControlStateNormal];
        btn.tintColor = [UIColor labelColor];
        [btn addTarget:DHChatSaveHelperShared() action:@selector(emoticonSaveTapped:) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:btn];
    }
    id model = DHValueForKeySafe(self, @"model");
    if (model) objc_setAssociatedObject(btn, &kDHEmoticonModelKey, model, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat w = container.bounds.size.width;
    if (w > 0) btn.frame = CGRectMake(w - 36, 8, 28, 28);
}
%end

// v1.5: chat bubble long-press menu — append "保存表情" for sticker
// messages only. Both hooked overloads carry menuPanelOptions; the
// legacy overload without it does NOT exist in 41.4.0 and is not hooked.
%hook AWEIMCustomMenuComponent
- (void)msg_showMenuForBubbleFrameInScreen:(CGRect)arg1 tapLocationInScreen:(CGPoint)arg2 menuItemList:(id)arg3 menuPanelOptions:(NSUInteger)arg4 moreEmoticon:(BOOL)arg5 onCell:(id)arg6 extra:(id)arg7 {
    id list = DHChatMenuListByAddingSave(arg3, arg6);
    %orig(arg1, arg2, list, arg4, arg5, arg6, arg7);
}
- (void)msg_showMenuForBubbleFrameInScreen:(CGRect)arg1 highLocationInScreen:(CGPoint)arg2 lowLocationInScreen:(CGPoint)arg3 tryHighLocationFirst:(BOOL)arg4 menuItemList:(id)arg5 menuPanelOptions:(NSUInteger)arg6 onCell:(id)arg7 extra:(id)arg8 {
    id list = DHChatMenuListByAddingSave(arg5, arg7);
    %orig(arg1, arg2, arg3, arg4, list, arg6, arg7, arg8);
}
%end

%hook AWEAwemePlayInteractionInteractor
- (id)init {
    id result = %orig;
    dhInteractor = result;
    return result;
}
- (void)setupContext {
    %orig;
    dhInteractor = self;
}
%end

// v1.4 (D): true double-tap entry. Feed double-tap is synthesised
// in software from the single-tap recogniser (GESTURE_CHECK_v14 §2):
// tapGesture -> _onVideoPlayerViewClicked: ->
// _onVideoPlayerViewDoubleClicked: -> onPlayer:didDoubleClick:.
// Skipping %orig here stops the native double-tap like. The old
// AWEDPlayerInteractionView.handleResponse* hooks are deleted: those
// methods are single-instruction stubs to a hasResponded query and
// are never called on the feed path, and that class is an NSObject,
// not a UIView, so a point taken from it was meaningless.
%hook AWEAwemeBaseViewController
- (void)_onVideoPlayerViewClicked:(id)arg1 {
    dhTapClickHookCount++;
    DHRecordGestureProbe(self);
    // v1.6: record the fresh tap point — the double-click hook
    // synthesises from this recogniser and needs a point younger
    // than 0.5s.
    if ([arg1 isKindOfClass:[UIGestureRecognizer class]]) {
        UIView *rv = nil;
        if ([self respondsToSelector:@selector(playerGestureRootView)]) {
            @try { rv = [self playerGestureRootView]; } @catch (NSException *e) { rv = nil; }
        }
        if (![rv isKindOfClass:[UIView class]]) rv = self.view;
        if ([rv isKindOfClass:[UIView class]]) {
            dhLastTapPoint = [(UIGestureRecognizer *)arg1 locationInView:rv];
            dhLastTapTime = [[NSDate date] timeIntervalSince1970];
        }
    }
    %orig;
}
- (void)_onVideoPlayerViewDoubleClicked:(id)arg1 {
    dhDoubleHookCount++;
    DHRecordGestureProbe(self);
    UIView *rootView = nil;
    if ([self respondsToSelector:@selector(playerGestureRootView)]) {
        @try { rootView = [self playerGestureRootView]; } @catch (NSException *e) { rootView = nil; }
    }
    if (![rootView isKindOfClass:[UIView class]]) rootView = self.view;
    if (![rootView isKindOfClass:[UIView class]] || !rootView.window) {
        dhDoubleNoPointCount++;
        dhGestureProbe = @"双击：无 rootView/窗口，跳过";
        %orig;
        return;
    }
    CGPoint point = CGPointZero;
    BOOL havePoint = NO;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - dhLastTapTime < 0.5) {
        // v1.6: prefer the fresh single-tap point (the double tap
        // is synthesised from the single-tap recogniser).
        point = dhLastTapPoint;
        havePoint = YES;
    } else if ([arg1 isKindOfClass:[NSValue class]]) {
        point = [(NSValue *)arg1 CGPointValue];
        havePoint = YES;
    } else if ([arg1 isKindOfClass:[UIGestureRecognizer class]]) {
        point = [(UIGestureRecognizer *)arg1 locationInView:rootView];
        havePoint = YES;
    }
    if (!havePoint) {
        id tap = nil;
        if ([self respondsToSelector:@selector(tapGesture)]) {
            @try { tap = [self tapGesture]; } @catch (NSException *e) { tap = nil; }
        }
        if ([tap isKindOfClass:[UIGestureRecognizer class]]) {
            point = [(UIGestureRecognizer *)tap locationInView:rootView];
            havePoint = YES;
        }
    }
    if (havePoint) {
        if (point.x < 0 || point.y < 0 || point.x > rootView.bounds.size.width || point.y > rootView.bounds.size.height) {
            dhDoubleNoPointCount++;
            dhGestureProbe = [NSString stringWithFormat:@"双击：落点 (%.0f,%.0f) 超出 rootView (%.0f×%.0f)，跳过", point.x, point.y, rootView.bounds.size.width, rootView.bounds.size.height];
            %orig;
            return;
        }
        if (DHHandleGestureAtPoint(rootView, point, NO, self)) return;
    } else {
        dhDoubleNoPointCount++;
        dhGestureProbe = @"双击：无落点（单击未先到 / 参数无点），跳过";
    }
    %orig;
}
%end

// v1.19 (item 8): native long-press speed lives ONLY in the
// left/right edge strips (each DHSpeedEdgeWidth() wide, default
// 40pt). The v1.10 central 30%x20% rect is deleted — it was the
// opposite direction: the middle of the screen is where four-zone
// long-press and the long-press menu live, so middle long-press
// must NOT speed. (Douyin's own hot area is a big U-shape around
// the edges — AWEFeedLongPressSpeedUHotAreaGeometryProvider.)
static BOOL DHPointInSpeedEdgeStrip(CGPoint point, CGSize size) {

    CGFloat w = DHSpeedEdgeWidth();
    if (w <= 0 || size.width <= 0 || size.height <= 0) return NO;
    return point.x < w || point.x > size.width - w;
}

%hook AWEPlayInteractionSpeedController
- (void)handleLongPressFastSpeedStart:(CGPoint)arg1 {
    // v1.20: Start/End keep the v1.4 CGPoint declaration (working
    // since v1.4; only the continuous callback is DYYY-proven to
    // take a gesture). Body is exception-guarded.
    @try {
    dhSpeedHookCount++;
    UIView *rootView = DHTopViewController().view;
    if (!rootView) rootView = DHKeyWindow();
    if (rootView) {
        if (DHPointInSpeedEdgeStrip(arg1, rootView.bounds.size)) {
            dhSpeedEdgeTriggeredCount++;
            dhSpeedRectProbe = [NSString stringWithFormat:@"长按 (%.0f,%.0f) 在边缘倍速条内（宽%.0fpt）→ 原生倍速", arg1.x, arg1.y, DHSpeedEdgeWidth()];
            DHRecordGestureEvent(@"长按 边缘倍速条内 → 原生倍速");
            %orig;
            return;
        }
        dhSpeedEdgeIgnoredCount++;
        dhSpeedRectProbe = [NSString stringWithFormat:@"长按 (%.0f,%.0f) 在边缘倍速条外 → 按四区配置", arg1.x, arg1.y];
        // v1.6: arg1 is passed through as rootView coordinates (v1.4
        // behaviour). Its true coordinate space is still unverified —
        // if long-press zones land in the wrong quadrant on device,
        // this is the first suspect (the probe above records the
        // raw point, so it can be checked).
        if (DHHandleGestureAtPoint(rootView, arg1, YES, self)) return;
        // Outside the edge strips and not handled (default action
        // or a blocked point): do NOT start native speed. The
        // long-press menu still arrives via showDislikeOnVideo: for
        // default zones; a custom action already ran above.
        DHRecordGestureEvent([NSString stringWithFormat:@"长按 (%.0f,%.0f) 边缘条外未启动倍速（默认/被拦）", arg1.x, arg1.y]);
        return;
    }
    %orig;
    } @catch (NSException *e) { }
}
- (void)handleLongPressFastSpeed:(UIGestureRecognizer *)gesture {
    // v1.20: the native arg is the gesture — DYYY hooks this same
    // method as handleLongPressFastSpeed:(UILongPressGestureRecognizer *).
    // The v1.4-v1.19 CGPoint declaration read garbage coordinates
    // and forwarded a mismatched argument to %orig.

    @try {
        UIView *rootView = DHTopViewController().view;
        if (!rootView) rootView = DHKeyWindow();
        CGPoint p = (rootView && [gesture isKindOfClass:[UIGestureRecognizer class]]) ? [gesture locationInView:rootView] : CGPointZero;
        if (rootView && !DHPointInSpeedEdgeStrip(p, rootView.bounds.size)) return;
    } @catch (NSException *e) { return; }
    %orig;
}
- (void)handleLongPressFastSpeedEnd:(CGPoint)arg1 {
    // Native stop always runs, so speed started inside the rect is
    // reliably stopped on finger lift (a no-op when never started).
    @try {
        DHRecordGestureEvent(@"长按结束（倍速停止）");
        %orig;
    } @catch (NSException *e) { }
}
%end

// v1.59: the real 41.x speed path. The feed now plays through the
// DPlayer stack (AWEDPlayerViewController_Merge in the page list), and
// long-press speed is driven by AWEDSpeedCoreContainer
// handleFastSpeed:(gesture) — DYYY hooks this same method for 41.x.
// The old AWEPlayInteractionSpeedController hooks never fire on this
// path (report: 倍速长按 0 次), which is why the edge width had no
// effect. Here the press point is read from the gesture in WINDOW
// coordinates and the strip measured from the screen edges. Outside
// the strips the whole gesture (began..ended) is swallowed so native
// speed never starts; inside, everything goes to %orig unchanged.
// Four-zone long-press actions are not touched (they live in
// showDislikeOnVideo:).
static __weak UIGestureRecognizer *dhDSpeedBlockedGesture = nil;
%group DHDSpeed
%hook AWEDSpeedCoreContainer
- (void)handleFastSpeed:(id)gesture {
    @try {
        if ([gesture isKindOfClass:[UIGestureRecognizer class]]) {
            UIGestureRecognizer *g = (UIGestureRecognizer *)gesture;
            UIGestureRecognizerState st = g.state;
            if (st == UIGestureRecognizerStateBegan) {
                dhDSpeedBeganCount++;
                UIWindow *w = g.view.window;
                CGPoint p = w ? [g locationInView:nil] : [g locationInView:g.view];
                CGSize sz = w ? w.bounds.size : g.view.bounds.size;
                BOOL inStrip = DHPointInSpeedEdgeStrip(p, sz);
                dhDSpeedProbe = [NSString stringWithFormat:@"(%.0f,%.0f) 屏宽%.0f 边缘%.0fpt → %@", p.x, p.y, sz.width, DHSpeedEdgeWidth(), inStrip ? @"边缘内·原生倍速" : @"边缘外·不倍速"];
                if (!inStrip) {
                    // v1.66: no dead band. Douyin only routes a press here
                    // when it lies in its own speed hot area; when our
                    // strip is narrower than that, the band in between
                    // used to do nothing (speed swallowed, the long-press
                    // panel never fires). Now that band runs the
                    // four-zone action; a zone left on 默认 gets native
                    // speed. Either native or plugin, never neither.
                    UIView *zr = DHTopViewController().view ?: (UIView *)w;
                    CGPoint zp = (zr && w) ? [zr convertPoint:p fromView:nil] : p;
                    if (zr && DHHandleGestureAtPoint(zr, zp, YES, self)) {
                        dhDSpeedBlockedCount++;
                        dhDSpeedBlockedGesture = g;
                        dhDSpeedProbe = [dhDSpeedProbe stringByAppendingString:@" → 四区手势"];
                        return;
                    }
                    dhDSpeedProbe = [dhDSpeedProbe stringByAppendingString:@" → 四区默认·原生倍速"];
                }
                dhDSpeedAllowedCount++;
                dhDSpeedBlockedGesture = nil;
            } else if (dhDSpeedBlockedGesture && g == dhDSpeedBlockedGesture) {
                if (st == UIGestureRecognizerStateEnded || st == UIGestureRecognizerStateCancelled || st == UIGestureRecognizerStateFailed) {
                    dhDSpeedBlockedGesture = nil;
                }
                return;
            }
        }
    } @catch (NSException *e) { }
    %orig;
}
%end
%end

%hook AWEPlayInteractionLongPressPanelController
- (void)showDislikeOnVideo:(id)arg1 {
    dhPanelHookCount++;
    CGPoint point = CGPointZero;
    BOOL havePoint = NO;
    if ([arg1 isKindOfClass:[UIGestureRecognizer class]]) {
        point = [(UIGestureRecognizer *)arg1 locationInView:nil];
        havePoint = YES;
    } else if ([arg1 isKindOfClass:[NSValue class]]) {
        point = [(NSValue *)arg1 CGPointValue];
        havePoint = YES;
    }
    if (havePoint) {
        UIView *rootView = DHTopViewController().view;
        if (!rootView) rootView = DHKeyWindow();
        if (rootView) {
            // v1.6: locationInView:nil is in window coordinates —
            // convert to rootView coordinates first.
            CGPoint p = [rootView convertPoint:point fromView:nil];
            if (DHPointInSpeedEdgeStrip(p, rootView.bounds.size)) {
                // Inside an edge speed strip: pure native behaviour
                // (speed already started in Start) — do not run a
                // custom action on top of it.
                %orig;
                return;
            }
            if (DHHandleGestureAtPoint(rootView, p, YES, self)) return;
        }
    }
    %orig;
}
%end

// v1.3: the REAL "我 → 设置" entry — top row via the base class
// dataSource hooks (see helpers above). The old footer hooks on
// AWESettingsTableViewController / FlowKit are deleted.
%hook AWESettingBaseViewController
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0 && DHIsRootSettingsPage(self)) DHRecordSettingsInfo(self);
    return %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!DHIsRootSettingsPage(self)) return;
    UITableView *t = nil;
    @try { id v = [(id)self valueForKey:@"tableView"]; if ([v isKindOfClass:[UITableView class]]) t = v; } @catch (NSException *e) {}
    if (t) DHSettingsEntryRefresh((UIViewController *)self, t);
}
%end

// v1.3 fallback: if any of the Swift/ObjC %hooks above never registered
// (e.g. their framework was not loaded when the tweak initialised),
// this UIViewController hook still fires for every VC appearance and
// dispatches by runtime class name. It records the last 30 real pages
// and runs the throttled share scan on layout. No footer is installed.
%hook UIViewController
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    UIViewController *dhRootOfVC = [vc isKindOfClass:[UINavigationController class]] ? ((UINavigationController *)vc).viewControllers.firstObject : vc;
    if (DHBlockUpgradeAlertEnabled() && vc && ![vc isKindOfClass:[UIAlertController class]] && ![NSStringFromClass([dhRootOfVC class]) hasPrefix:@"DH"]) {
        NSString *cn = NSStringFromClass([vc class]);
        BOOL suspect = [cn rangeOfString:@"Upgrade" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Update" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Alert" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Popup" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [cn rangeOfString:@"Dialog" options:NSCaseInsensitiveSearch].location != NSNotFound;
        if (suspect && vc.isViewLoaded == NO) [vc loadViewIfNeeded];
        if (suspect && DHTreeHasUpgradeText(vc.view, 0)) {
            dhUpgradeBlockedCount++;
            DHNoteLastAction([@"屏蔽版本更新弹窗 " stringByAppendingString:cn]);
            return;
        }
        if (!suspect) {
            %orig;
            // other popups fill their labels after presenting: check once
            __weak UIViewController *wvc = vc;
            dispatch_async(dispatch_get_main_queue(), ^{
                UIViewController *p = wvc;
                if (p && p.presentingViewController && p.isViewLoaded && DHTreeHasUpgradeText(p.view, 0)) {
                    dhUpgradeBlockedCount++;
                    DHNoteLastAction(@"屏蔽版本更新弹窗（已呈现）");
                    [p dismissViewControllerAnimated:NO completion:nil];
                }
            });
            return;
        }
    }
    %orig;
}
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    // v1.5 perf: keep this hook light — class-name checks first,
    // no view-tree walks. The diag button installs once (the helper
    // itself is idempotent, but do not even call it when installed).
    CFAbsoluteTime hookStart = CFAbsoluteTimeGetCurrent();
    if (!dhDiagButton || !dhDiagButton.superview || dhDiagButton.window != DHKeyWindow()) DHInstallDiagButton();
    NSString *clsName = NSStringFromClass([self class]);
    DHRecordRecentPage(clsName);
    // v1.62: feed appearances run the bar backup sweep (2s throttle)
    // and start its 2s tick timer; leaving the feed stops it.
    if ([clsName isEqualToString:@"AWEFeedTableViewController"] ||
        [clsName isEqualToString:@"AWEFeedCellViewController"] ||
        [clsName isEqualToString:@"AWEPlayVideoViewController"] ||
        [clsName isEqualToString:@"AWEPlayInteractionViewController"] ||
        [clsName isEqualToString:@"AWEDPlayerViewController_Merge"]) {
        DHBarFeedVisibilityChanged(YES);
        DHBarSweepIfNeeded();
        DHTwoFingerInstallIfNeeded();
        DHGapRefreshForController(self);   // v1.7-11: re-measure once the video is the current one
    } else if ([clsName isEqualToString:@"AWESettingsTableViewController"] ||
        [clsName isEqualToString:@"AWEIMChatListViewController"] ||
        [clsName isEqualToString:@"AWEProfileBaseContainerViewController"] ||
        [clsName isEqualToString:@"AWEIMConversationViewController"] ||
        [clsName isEqualToString:@"_TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController"] ||
        [clsName isEqualToString:@"_TtC28AWECommentPanelListSwiftImpl21CommentViewController"] ||
        [clsName isEqualToString:@"AWESharePanelContainerViewController"] ||
        [clsName isEqualToString:@"AWEIMHalfScreenContainerViewController"] ||
        [clsName isEqualToString:@"AWESearchResultViewController"] ||
        [clsName isEqualToString:@"AWESearchSlidingViewController"] ||
        [clsName isEqualToString:@"AWEGeneralSearchCachalotViewController"]) {
        DHBarFeedVisibilityChanged(NO);
    }
    // v1.33: when the message list appears, record the tab-bar
    // badge value — evidence that local clearing works (tab -> 0
    // after reading). Read-only diagnostic, no badge logic.
    if ([clsName containsString:@"ChatList"]) {
        NSString *tab = DHMessageTabBadgeText() ?: @"?";
        dhBadgeTabProbe = [NSString stringWithFormat:@"%@ tab角标=%@", clsName, tab];
    }
    // Settings page: only the exact root class counts.
    if ([clsName isEqualToString:@"AWESettingsTableViewController"]) dhSeenSettingsVC = [clsName copy];
    if ([clsName isEqualToString:@"_TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController"]) {
        dhInnerVC = self;
        id innerSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DHInstallSortButton(innerSelf);
        });
    } else if ([clsName isEqualToString:@"_TtC28AWECommentPanelListSwiftImpl21CommentViewController"]) {
        dhCommentListVC = self;
        dhOriginalSections = nil;
        dhOriginalVM = nil;
        dhCurrentTabIndex = -1;
    } else if (([clsName containsString:@"Share"] || [clsName containsString:@"HalfScreen"]) && ![clsName hasPrefix:@"DH"]) {
        // v1.30 (item b): our own DHShareMenuSettingsViewController
        // contains "Share" — it used to arm the tick and get
        // scanned (14 UISwitches). DH* classes are never share
        // panels. v1.26 (item 2): ANY share-panel host — the comment long-press
        // share panel ("分享评论给") is not AWESharePanelViewController
        // and its host class was never armed, so hide+widen never ran
        // there. Arm the tick + delayed apply for every Share-class VC.
        id shareSelf = self;
        NSString *hostCls = [clsName copy];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            // v1.28 (item 7): 树探查调用已删；1s/2s 重探不再需要——
            // 评论分享面板改由输入区 layout hook + 选人状态 hook 直接改按钮。
            DHApplyShareButtonsFrom(shareSelf, [NSString stringWithFormat:@"出现:%@", hostCls]);
            DHArmShareTick([NSString stringWithFormat:@"出现:%@", hostCls]);
        });
    }

    dhPageHookLastMs = (CFAbsoluteTimeGetCurrent() - hookStart) * 1000.0;
    if (dhPageHookLastMs > dhPageHookMaxMs) dhPageHookMaxMs = dhPageHookLastMs;
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHScanShareThrottled(self);
}
%end

// ============================================================
// v1.15 hooks (DY778 + DYKiller ports). Inserted before %ctor.
// Class/method existence was verified against the 41.4.0
// AwemeCore binary (see V115_CHECK.md); every hook is guarded
// so a missing class/method simply never fires.
// ============================================================
// v1.6 precedent: Logos only forward-declares hooked classes, so
// UIKit-inherited properties (view / contentView / subviews /
// bounds / hidden) are invisible to the compiler without these.
// They are compile-time only; the runtime classes are untouched.
@interface AWEIMSkylightCommonCell : UICollectionViewCell
@end
@interface AWEIMChatListCommonCell : UICollectionViewCell
@end
@interface AWEProfileNavigationContainerView : UIView
@end
@interface AWEProfileHeaderNameLabelContainerView : UIView
@end
@interface AWEProfileHeaderNameAreaSectionCell_New : UICollectionViewCell
@end
@interface AWEProfileHeaderSocialStatisticCollectionViewCellV2 : UICollectionViewCell
@end
@interface AWEProfileHeaderHomeShortcutCell : UICollectionViewCell
@end
@interface AWEUserProfileUGCHeaderContributionGuideBannerSectionCell : UICollectionViewCell
@end
@interface AWEUserProfileUGCContributionGuideEmptyCollectionViewCell : UICollectionViewCell
@end
@interface AWENormalModeTabBar : UIView
@end
@interface AWENormalModeTabBarButton : UIView
@end
@interface AWEFeedProgressSlider : UIView
@end
@interface AWEElementStackView : UIStackView
@end
static char kDHHiddenByUsKey;


// ---------- DYKiller 1: share-panel slimming ----------
// v1.57: the old hook declared
// generateCutomShareFunctionDataSourceWithshareContext:... as
// returning NSArray *, but the 41.4.0 binary says it returns void
// (v40@0:8@16@24@32) — the "filtered" array was discarded by the
// caller and %orig read a garbage return value. The data actually
// enters the manager through setDataSource: (v24@0:8@16, verified
// against the binary; DYKiller hooked it on 41.3.0 — the old
// comment claiming it does not exist on 41.4.0 was wrong). Filter
// there; the filter also records newly seen items, so the catalog
// learns new entries (e.g. 分享链接) and they show up in settings.
%hook AWESharePanelFunctionsDataManager
// Count-only probe with the correct void signature, to confirm
// whether 41.4.0 routes through generate... at all.
- (void)generateCutomShareFunctionDataSourceWithshareContext:(id)shareContext CustomConfiguration:(id)configuration shareView:(id)shareView {
    dhShareMenuGenerateCalls++;
    %orig(shareContext, configuration, shareView);
}
- (void)setDataSource:(NSArray *)dataSource {
    dhShareMenuSetDataSourceCalls++;
    NSUInteger before = 0;
    for (id row in dataSource) before += [row isKindOfClass:[NSArray class]] ? [(NSArray *)row count] : 1;
    NSArray *filtered = DHShareMenuFilterDataSource(dataSource);
    NSUInteger after = 0;
    for (id row in filtered) after += [row isKindOfClass:[NSArray class]] ? [(NSArray *)row count] : 1;
    dhShareMenuSetDataSourceLastFiltered = (NSInteger)(before - after);
    dhShareMenuFilteredOut += (NSInteger)(before - after);
    dhShareMenuProbe = [NSString stringWithFormat:@"setDataSource过滤调用 %ld 次，目录 %lu 项，本次过滤掉 %lu 项（累计 %ld）", (long)dhShareMenuSetDataSourceCalls, (unsigned long)DHShareMenuCatalog().count, (unsigned long)(before - after), (long)dhShareMenuFilteredOut];
    %orig(filtered);
}
%end

// ---------- DYKiller 2: message-page list-top slimming ----------
// Whole-section removal when both skylight items are removed;
// single items are hidden at the cell level (the snapshot API
// differs between versions, so cell fade is the safe path).
%hook AWEIMSkylightDataComponent
- (BOOL)shouldHidden {
    if (DHMessageDailyMode() == 2 && DHMessageFriendAvatarMode() == 2) return YES;
    return %orig;
}
%end

%hook AWEIMSkylightCommonCell
- (void)renderWithViewModel:(id)viewModel {
    %orig;
    NSString *cn = NSStringFromClass([viewModel class]);
    NSInteger m = 0;
    if ([cn containsString:@"SkylightBiz"]) m = DHMessageDailyMode();
    else if ([cn containsString:@"OnlineContactAvatar"]) m = DHMessageFriendAvatarMode();
    else return;
    if (m == 0) { DHAdjustFade(self.contentView, 1, CGSizeZero); self.contentView.hidden = NO; }
    else DHAdjustFade(self.contentView, 0, CGSizeZero);
}
%end

%hook AWEIMChatListCommonCell
- (void)renderWithHolder:(id)holder {
    %orig;
    NSInteger m = DHMessageInteractionMode();
    if (m == 0) { DHAdjustFade(self.contentView, 1, CGSizeZero); return; }
    id chat = DHValueForKeySafe(holder, @"chatModel");
    if (!chat) chat = DHValueForKeySafe(holder, @"model");
    if (!chat) chat = holder;
    BOOL isInteraction = NO;
    id typeVal = DHValueForKeySafe(chat, @"type");
    if ([typeVal respondsToSelector:@selector(integerValue)] && [typeVal integerValue] == 1003) isInteraction = YES;
    NSString *sid = DHValueForKeySafe(chat, @"sessionID");
    if ([sid isKindOfClass:[NSString class]] && [sid isEqualToString:@"-1003"]) isInteraction = YES;
    if (isInteraction) DHAdjustFade(self.contentView, 0, CGSizeZero);
}
%end

%hook IESIMOfficialChatDataSource
- (BOOL)p_canShowOfficialChat:(id)chat {
    if (DHMessageInteractionMode() == 2) {
        id typeVal = DHValueForKeySafe(chat, @"type");
        if ([typeVal respondsToSelector:@selector(integerValue)] && [typeVal integerValue] == 1003) return NO;
        NSString *sid = DHValueForKeySafe(chat, @"sessionID");
        if ([sid isKindOfClass:[NSString class]] && [sid isEqualToString:@"-1003"]) return NO;
    }
    return %orig;
}
%end

// ---------- DYKiller 3: profile slimming (own profile only) ----------
// Faded views (our hide mode) never receive touches: a hit that
// lands on a view we faded is dropped.
static BOOL DHViewOrAncestorFaded(UIView *hit, UIView *root) {
    UIView *v = hit;
    while (v && v != root) {
        if (objc_getAssociatedObject(v, &kDHFadeOrigKey) && v.alpha < 0.99) return YES;
        v = v.superview;
    }
    return NO;
}
static void DHApplyFadeToSubviewsMatching(UIView *root, NSString *substr, CGFloat factor) {
    if (!root || !substr.length) return;
    for (UIView *sub in root.subviews) {
        if ([NSStringFromClass([sub class]) containsString:substr]) DHAdjustFade(sub, factor, CGSizeZero);
        DHApplyFadeToSubviewsMatching(sub, substr, factor);
    }
}

// v1.19 (item 9): own-profile gate (DYKiller: isCurrentUser on the
// profile context). The settings footer promises own-profile-only,
// but v1.18 never checked — every hook below applied to any
// profile page. All profile hooks now check this first.
static BOOL DHProfileIsCurrentUser(id context) {
    if (!context) return NO;
    if (![context respondsToSelector:@selector(isCurrentUser)]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(context, @selector(isCurrentUser));
}
static BOOL DHProfileControllerIsMine(id controller) {
    id ctx = DHValueForKeySafe(controller, @"profileContext");
    if (!ctx) ctx = DHValueForKeySafe(controller, @"context");
    return DHProfileIsCurrentUser(ctx);
}
static BOOL DHProfileContainerIsMine(id container) {
    return DHProfileIsCurrentUser(DHValueForKeySafe(container, @"context"));
}
static char kDHProfileNaviItemKey;
static NSHashTable *DHProfileNaviViews(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHProfileNaviComponents(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSArray<NSString *> *DHProfileNavKeys(void) {
    return @[@"DouyinHelperProfileNavAddFriend", @"DouyinHelperProfileNavVisitor", @"DouyinHelperProfileNavSearch", @"DouyinHelperProfileNavMore"];
}
static void DHProfileNaviTrackView(id controller, NSInteger item, UIView *view) {
    @try {

    if (![view isKindOfClass:[UIView class]]) return;
    BOOL mine = DHProfileControllerIsMine(controller);
    objc_setAssociatedObject(view, &kDHProfileNaviItemKey, mine ? @(item + 1) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DHProfileNaviViews() addObject:view];
    if (mine) dhProfileNavSeen[item]++;
    id component = DHValueForKeySafe(controller, @"delegate");
    if (mine && [component isKindOfClass:NSClassFromString(@"AWEProfileNavigationBaseComponent")]) [DHProfileNaviComponents() addObject:component];

    } @catch (NSException *e) { return; }
}
static void DHProfileNaviApplyView(UIView *view) {
    @try {

    NSNumber *n = objc_getAssociatedObject(view, &kDHProfileNaviItemKey);
    if (!n) return;
    NSInteger item = [n integerValue] - 1;
    if (item < 0 || item > 3) return;
    NSInteger m = DHProfileModeForKey(DHProfileNavKeys()[item]);
    DHAdjustFade(view, m == 1 ? 0 : 1, CGSizeZero);
    if (m == 2) { view.hidden = YES; objc_setAssociatedObject(view, &kDHHiddenByUsKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    else if (objc_getAssociatedObject(view, &kDHHiddenByUsKey)) { view.hidden = NO; objc_setAssociatedObject(view, &kDHHiddenByUsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (m != 0) dhProfileNavApplied[item]++;

    } @catch (NSException *e) { return; }
}
static void DHProfileTopBarRefresh(void) {
    @try {
    for (id component in [DHProfileNaviComponents() allObjects]) {
        @try { if ([component respondsToSelector:@selector(reloadData)]) ((void (*)(id, SEL))objc_msgSend)(component, @selector(reloadData)); } @catch (NSException *e) { continue; }
    }
    for (UIView *view in [DHProfileNaviViews() allObjects]) DHProfileNaviApplyView(view);

    } @catch (NSException *e) { return; }
}
static NSHashTable *DHProfilePlusControllers(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHProfileAvatarSections(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static void DHProfilePlusApply(id controller, UIView *anchor) {
    @try {

    NSInteger m = DHProfileModeForKey(@"DouyinHelperProfileAvatarPlus");
    BOOL mine = DHProfileControllerIsMine(controller);
    UIView *btn = DHValueForKeySafe(controller, @"story25PublishButton");
    if (m != 0 && mine) {
        if ([btn isKindOfClass:[UIView class]]) DHAdjustFade(btn, 0, CGSizeZero);
        if ([anchor isKindOfClass:[UIView class]]) DHAdjustFade(anchor, 0, CGSizeZero);
        dhProfilePlusApplied++;
    } else if (m == 0) {
        if ([btn isKindOfClass:[UIView class]]) DHAdjustFade(btn, 1, CGSizeZero);
        if ([anchor isKindOfClass:[UIView class]]) DHAdjustFade(anchor, 1, CGSizeZero);
    }

    } @catch (NSException *e) { return; }
}
static NSHashTable *DHProfileNameContainers(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHProfileCapsuleComponents(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static UIView *DHProfileCapsuleView(id component) {
    id node = DHValueForKeySafe(component, @"containerNode");
    if (!node) node = DHIvarValue(component, "containerNode");
    UIView *view = DHValueForKeySafe(node, @"renderedView");
    return [view isKindOfClass:[UIView class]] ? view : nil;
}
static void DHProfileCapsuleApplyAll(void) {
    @try {

    NSInteger m = DHProfileModeForKey(@"DouyinHelperProfileGenericCapsule");
    for (id component in [DHProfileCapsuleComponents() allObjects]) {
        UIView *view = DHProfileCapsuleView(component);
        if (!view) continue;
        dhProfileCapsuleSeen++;
        if (m == 1) {
            DHAdjustFade(view, 0, CGSizeZero);
            dhProfileCapsuleApplied++;
        } else if (m == 0) {
            DHAdjustFade(view, 1, CGSizeZero);
        }
    }

    } @catch (NSException *e) { return; }
}
static void DHProfileNameAreaRefresh(void) {
    @try {
    for (id section in [DHProfileAvatarSections() allObjects]) {
        @try { if ([section respondsToSelector:@selector(reloadAvatarExtension)]) ((void (*)(id, SEL))objc_msgSend)(section, @selector(reloadAvatarExtension)); } @catch (NSException *e) { continue; }
    }
    for (id controller in [DHProfilePlusControllers() allObjects]) DHProfilePlusApply(controller, nil);
    for (UIView *container in [DHProfileNameContainers() allObjects]) [container setNeedsLayout];
    for (id component in [DHProfileCapsuleComponents() allObjects]) {
        @try { if ([component respondsToSelector:@selector(setNeedsUpdate)]) ((void (*)(id, SEL))objc_msgSend)(component, @selector(setNeedsUpdate)); } @catch (NSException *e) { continue; }
    }
    DHProfileCapsuleApplyAll();

    } @catch (NSException *e) { return; }
}
static NSHashTable *DHProfileHeaderCells(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHProfileHeaderViewModels(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static char kDHProfileHeaderCellKey;
// DYKiller: fade the cell's contentView (not the cell itself); a
// faded cell must not receive touches either (hide and remove).
static void DHProfileHeaderApplyCell(UIView *cell) {
    @try {

    if (!cell) return;
    NSString *key = objc_getAssociatedObject(cell, &kDHProfileHeaderCellKey);
    if (!key.length) return;
    NSInteger m = DHProfileModeForKey(key);
    UIView *content = [cell isKindOfClass:[UITableViewCell class]] ? ((UITableViewCell *)cell).contentView : cell;
    if (m != 0) {
        DHAdjustFade(content, 0, CGSizeZero);
        dhProfileCellApplied++;
    } else {
        DHAdjustFade(content, 1, CGSizeZero);
    }

    } @catch (NSException *e) { return; }
}
static void DHProfileHeaderRefresh(void) {
    @try {
    for (id vm in [DHProfileHeaderViewModels() allObjects]) {
        @try { if ([vm respondsToSelector:@selector(reloadSections)]) ((void (*)(id, SEL))objc_msgSend)(vm, @selector(reloadSections)); } @catch (NSException *e) { continue; }
    }
    for (UIView *cell in [DHProfileHeaderCells() allObjects]) DHProfileHeaderApplyCell(cell);

    } @catch (NSException *e) { return; }
}
static NSString *DHProfileCleanStatusReport(void) {
    NSMutableString *r = [NSMutableString string];
    NSArray *navTitles = @[@"顶栏·添加好友", @"顶栏·访客", @"顶栏·搜索图标", @"顶栏·侧栏图标"];
    NSArray *navKeys = DHProfileNavKeys();
    for (NSInteger i = 0; i < 4; i++) {
        [r appendFormat:@"%@: %@（目标已见 %ld 次，已应用 %ld 次）\n", navTitles[i], DHDisplayModeName(DHProfileModeForKey(navKeys[i])), (long)dhProfileNavSeen[i], (long)dhProfileNavApplied[i]];
    }
    [r appendFormat:@"头像加号: %@（目标已见 %ld 次，已应用 %ld 次）\n", DHDisplayModeName(DHProfileModeForKey(@"DouyinHelperProfileAvatarPlus")), (long)dhProfilePlusSeen, (long)dhProfilePlusApplied];
    [r appendFormat:@"切换账号箭头: %@（目标已见 %ld 次，已应用 %ld 次）\n", DHDisplayModeName(DHProfileModeForKey(@"DouyinHelperProfileSwitchAccount")), (long)dhProfileArrowSeen, (long)dhProfileArrowApplied];
    [r appendFormat:@"抖音号下方胶囊行: %@（目标已见 %ld 次，已应用 %ld 次，buildVirtualView 返回 nil %ld 次）\n", DHDisplayModeName(DHProfileModeForKey(@"DouyinHelperProfileGenericCapsule")), (long)dhProfileCapsuleSeen, (long)dhProfileCapsuleApplied, (long)dhProfileCapsuleBuildNil];
    [r appendFormat:@"数据行/编辑主页/功能区/发布引导横幅: %@\n", dhProfileSectionProbe ?: @"（未过滤过）"];
    [r appendFormat:@"头部单元格: 已见 %ld 个，已应用 %ld 次\n", (long)dhProfileCellSeen, (long)dhProfileCellApplied];
    [r appendFormat:@"隐藏作品空态引导: viewHeight 返回 0 共 %ld 次\n", (long)dhProfileEmptyGuideHiddenCount];
    [r appendFormat:@"分页: %@（组件已见 %ld 个，过滤 %ld 次，去掉 %ld 个分页）\n", dhProfileTabProbe ?: @"（未过滤过）", (long)dhProfileTabComponentsSeen, (long)dhProfileTabFilterRuns, (long)dhProfileTabRemovedCount];
    [r appendFormat:@"刷新: 应用 %ld 次", (long)dhProfileRefreshCount];
    return r;
}

%hook AWEProfileNaviAddFriendItemController
- (BOOL)canShow {
    if (DHProfileModeForKey(@"DouyinHelperProfileNavAddFriend") == 2 && DHProfileControllerIsMine(self)) return NO;
    return %orig;
}
- (UIView *)navigationItemView {
    UIView *v = %orig;
    DHProfileNaviTrackView(self, 0, v);
    DHProfileNaviApplyView(v);
    return v;
}
%end

%hook AWEProfileNavVisitorItemController
- (BOOL)canShow {
    if (DHProfileModeForKey(@"DouyinHelperProfileNavVisitor") == 2 && DHProfileControllerIsMine(self)) return NO;
    return %orig;
}
- (UIView *)navigationItemView {
    UIView *v = %orig;
    DHProfileNaviTrackView(self, 1, v);
    DHProfileNaviApplyView(v);
    return v;
}
%end

%hook AWEProfileNavSearchItemController
- (BOOL)canShow {
    if (DHProfileModeForKey(@"DouyinHelperProfileNavSearch") == 2 && DHProfileControllerIsMine(self)) return NO;
    return %orig;
}
- (UIView *)navigationItemView {
    UIView *v = %orig;
    DHProfileNaviTrackView(self, 2, v);
    DHProfileNaviApplyView(v);
    return v;
}
%end

%hook AWEProfileNavMoreFuncItemController
- (BOOL)canShow {
    if (DHProfileModeForKey(@"DouyinHelperProfileNavMore") == 2 && DHProfileControllerIsMine(self)) return NO;
    return %orig;
}
- (UIView *)navigationItemView {
    UIView *v = %orig;
    DHProfileNaviTrackView(self, 3, v);
    DHProfileNaviApplyView(v);
    return v;
}
%end

%hook AWEProfileNavigationContainerView
- (void)layoutSubviews {
    %orig;
    // v1.19 (item 9): tracked views only — the old class-name
    // substring match (AddFriend/Visitor/Search/MoreFunc|More)
    // faded any subview whose class happened to contain those
    // words, and never knew whether it was the user's own profile.
    for (UIView *sub in self.subviews) DHProfileNaviApplyView(sub);
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    if (hit && DHViewOrAncestorFaded(hit, self)) return nil;
    return hit;
}
%end

%hook AWEProfileAvatarStoryPublishController
- (BOOL)canShow {
    if (DHProfileModeForKey(@"DouyinHelperProfileAvatarPlus") == 2 && DHProfileControllerIsMine(self)) return NO;
    return %orig;
}
- (BOOL)p_shouldAddHollowMasks {
    BOOL should = %orig;
    if (!should || DHProfileModeForKey(@"DouyinHelperProfileAvatarPlus") == 0) return should;
    return !DHProfileControllerIsMine(self);
}
- (void)updateUIWithContainerView:(UIView *)container anchorView:(UIView *)anchor {
    %orig;
    [DHProfilePlusControllers() addObject:self];
    dhProfilePlusSeen++;
    DHProfilePlusApply(self, anchor);
}
%end

// 主页精简组 — %hook AWEProfileAvatarSectionControllerV2
%group DHG20
%hook AWEProfileAvatarSectionControllerV2
- (void)configCell:(id)cell index:(NSInteger)index model:(id)model {
    %orig;
    if (DHProfileControllerIsMine(self)) [DHProfileAvatarSections() addObject:self];
}
%end
%end

%hook AWEProfileHeaderNameLabelContainerView
- (void)layoutSubviews {
    %orig;
    [DHProfileNameContainers() addObject:self];
    dhProfileArrowSeen++;
    NSInteger m = DHProfileModeForKey(@"DouyinHelperProfileSwitchAccount");
    BOOL mine = DHProfileContainerIsMine(self);
    NSMutableArray *views = [NSMutableArray array];
    UIView *btn = DHValueForKeySafe(self, @"switchAccountButton");
    UIView *dot = DHValueForKeySafe(self, @"noticeUnreadDotView");
    UIView *multi = DHValueForKeySafe(self, @"multiAccountNoticeUnreadDotView");
    if ([btn isKindOfClass:[UIView class]]) [views addObject:btn];
    if ([dot isKindOfClass:[UIView class]]) [views addObject:dot];
    if ([multi isKindOfClass:[UIView class]]) [views addObject:multi];
    for (UIView *v in views) {
        if (m == 1 && mine) DHAdjustFade(v, 0, CGSizeZero);
        else if (m == 2 && mine) { v.hidden = YES; objc_setAssociatedObject(v, &kDHHiddenByUsKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        else {
            DHAdjustFade(v, 1, CGSizeZero);
            if (objc_getAssociatedObject(v, &kDHHiddenByUsKey)) { v.hidden = NO; objc_setAssociatedObject(v, &kDHHiddenByUsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        }
    }
    if (m != 0 && mine) dhProfileArrowApplied++;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    if (hit && DHViewOrAncestorFaded(hit, self)) return nil;
    return hit;
}
%end

%hook AWEProfileHeaderGenericOperationComponent
- (id)buildVirtualView:(id)data {
    BOOL mine = DHProfileContainerIsMine(self);
    if (mine) [DHProfileCapsuleComponents() addObject:self];
    if (mine && DHProfileModeForKey(@"DouyinHelperProfileGenericCapsule") == 2) {
        dhProfileCapsuleBuildNil++;
        return nil;
    }
    id node = %orig;
    if (mine && DHProfileModeForKey(@"DouyinHelperProfileGenericCapsule") == 1) {
        dispatch_async(dispatch_get_main_queue(), ^{ DHProfileCapsuleApplyAll(); });
    }
    return node;
}
%end

%hook AWEProfileHeaderNameAreaSectionCell_New
- (void)layoutSubviews {
    %orig;
    // v1.19 (item 9): the tracked component's renderedView is the
    // primary path; the substring fallback only runs when no
    // component was ever tracked (capsule never built via our hook).
    if ([DHProfileCapsuleComponents() count]) { DHProfileCapsuleApplyAll(); return; }
    NSInteger m = DHProfileModeForKey(@"DouyinHelperProfileGenericCapsule");
    if (m == 1) DHApplyFadeToSubviewsMatching(self, @"GenericOperation", 0);
    else if (m == 0) DHApplyFadeToSubviewsMatching(self, @"GenericOperation", 1);
}
%end

// 主页精简组 — %hook AWEProfileHeaderViewModel
%group DHG21
%hook AWEProfileHeaderViewModel
- (void)reloadSections {
    %orig;
    id me = self;
    if (!NSThread.isMainThread || ![me respondsToSelector:@selector(isCurrentUser)] || !((BOOL (*)(id, SEL))objc_msgSend)(me, @selector(isCurrentUser))) return;
    [DHProfileHeaderViewModels() addObject:self];
}
%end
%end

%hook AWEProfileHeaderSectionProviderManager
- (NSArray *)sectionViewModelArray {
    NSArray *arr = %orig;
    if (![arr isKindOfClass:[NSArray class]] || !arr.count) return arr;
    dhProfileSectionFilterRuns++;
    // v1.19 (item 9): own-profile gate + EXACT classes. The old
    // substring filter could never match "Edit" — no section VM
    // class in 41.4.0 contains "Edit" — which is why "编辑主页"
    // remove did nothing. DYKiller maps "编辑主页" to
    // AWEProfileHeaderHomeShortcutSectionViewModel, the same
    // section as "功能区": removing either row removes the whole
    // section (they share it in 41.4.0); hide mode is handled at
    // the cell level instead.
    BOOL mine = DHProfileIsCurrentUser(DHValueForKeySafe(self, @"context"));
    if (mine) {   // v1.7-6: remember own nickname / avatar for the panel header
        id ctx = DHValueForKeySafe(self, @"context");
        DHCacheMeUser(DHValueForKeySafe(ctx, @"user") ?: DHValueForKeySafe(ctx, @"userModel") ?: DHValueForKeySafe(ctx, @"currentUser"));
    }
    if (!mine) { dhProfileSectionProbe = @"非自己主页，不过滤"; return arr; }
    BOOL removeData = DHProfileModeForKey(@"DouyinHelperProfileDataRow") == 2;
    BOOL removeEdit = DHProfileModeForKey(@"DouyinHelperProfileEditProfile") == 2;
    BOOL removeShortcut = DHProfileModeForKey(@"DouyinHelperProfileShortcutRow") == 2;
    BOOL removeBanner = DHProfileModeForKey(@"DouyinHelperProfileGuideBanner") == 2;
    if (!removeData && !removeEdit && !removeShortcut && !removeBanner) return arr;
    // DYKiller rule: the data row is only deleted when edit is also removed.
    if (removeData && !removeEdit) removeData = NO;
    Class editCls = NSClassFromString(@"AWEProfileHeaderHomeShortcutSectionViewModel");
    Class statsCls = NSClassFromString(@"AWEProfileHeaderSocialStatisticSectionViewModelV2");
    Class bannerCls = NSClassFromString(@"AWEUserProfileUGCHeaderContributionGuideBannerSectionViewModel");
    NSMutableArray *out = [NSMutableArray array];
    NSInteger dropped = 0;
    for (id vm in arr) {
        BOOL drop = NO;
        if (removeData && statsCls && [vm isKindOfClass:statsCls]) drop = YES;
        else if ((removeEdit || removeShortcut) && editCls && [vm isKindOfClass:editCls]) drop = YES;
        else if (removeBanner && bannerCls && [vm isKindOfClass:bannerCls]) drop = YES;
        if (drop) dropped++;
        else [out addObject:vm];
    }
    dhProfileSectionProbe = [NSString stringWithFormat:@"过滤 %ld 次，本次去掉 %ld 个 section（数据=%@ 编辑/功能区=%@ 横幅=%@）", (long)dhProfileSectionFilterRuns, (long)dropped, removeData ? @"是" : @"否", (removeEdit || removeShortcut) ? @"是" : @"否", removeBanner ? @"是" : @"否"];
    return out;
}
%end

%hook AWEProfileHeaderSocialStatisticCollectionViewCellV2
- (void)layoutSubviews {
    %orig;
    BOOL mine = [self respondsToSelector:@selector(isCurrentUser)] ? ((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(isCurrentUser)) : NO;
    if (mine) {
        objc_setAssociatedObject(self, &kDHProfileHeaderCellKey, @"DouyinHelperProfileDataRow", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DHProfileHeaderCells() addObject:self];
        dhProfileCellSeen++;
        DHProfileHeaderApplyCell((UIView *)self);
    }
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    if (hit && DHViewOrAncestorFaded(hit, self)) return nil;
    return hit;
}
%end

%hook AWEProfileHeaderHomeShortcutCell
- (void)layoutSubviews {
    %orig;
    BOOL mine = DHProfileIsCurrentUser(DHValueForKeySafe(self, @"profileContext"));
    if (mine) {
        objc_setAssociatedObject(self, &kDHProfileHeaderCellKey, @"DouyinHelperProfileShortcutRow", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DHProfileHeaderCells() addObject:self];
        dhProfileCellSeen++;
        DHProfileHeaderApplyCell((UIView *)self);
    }
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    if (hit && DHViewOrAncestorFaded(hit, self)) return nil;
    return hit;
}
%end

%hook AWEUserProfileUGCHeaderContributionGuideBannerSectionCell
- (void)layoutSubviews {
    %orig;
    BOOL mine = DHProfileContainerIsMine(self);
    if (mine) {
        objc_setAssociatedObject(self, &kDHProfileHeaderCellKey, @"DouyinHelperProfileGuideBanner", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DHProfileHeaderCells() addObject:self];
        dhProfileCellSeen++;
        DHProfileHeaderApplyCell((UIView *)self);
    }
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    if (hit && DHViewOrAncestorFaded(hit, self)) return nil;
    return hit;
}
%end

%hook AWEUserProfileUGCContributionGuideEmptyCollectionViewCell
+ (double)viewHeight {
    if (DHPrefBool(@"DouyinHelperProfileHideEmptyGuide")) {
        dhProfileEmptyGuideHiddenCount++;
        return 0;
    }
    return %orig;
}
- (void)configWithUserModel:(id)user context:(id)context {
    %orig;
    UIView *body = DHValueForKeySafe(self, @"bodyView");
    if (![body isKindOfClass:[UIView class]]) return;
    if (DHPrefBool(@"DouyinHelperProfileHideEmptyGuide")) body.hidden = YES;
    else body.hidden = NO;
}
%end

// ---------- v1.19 (item 9): DYKiller 3 (tabs), tabArray filter ----------
// The v1.18 comment "41.4.0 has no tabArray" was WRONG: tabArray,
// _tabArray, _numOfTab, p_isCurrentUser and profileTabType all
// exist in the 41.4.0 binary (DYKiller 0.7.4 DKProfileCleanTabs.xm
// hooks tabArray the same way). The old tabRemoveWithTabType: call
// ran once per session, never retried when helper/segmentView were
// nil at viewDidAppear, and could never restore a tab — deleted.
// Tab type numbers (0 works / 38 daily / 16 favorites / 2 likes /
// 46 footprint) are DYKiller's and need on-device confirmation.
static NSHashTable *DHProfileTabComponents(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static BOOL DHProfileTabHelperMine(id helper) {
    if (!helper || ![helper respondsToSelector:@selector(p_isCurrentUser)]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(helper, @selector(p_isCurrentUser));
}
// v1.21: DHProfileTabStore DELETED — it wrote _tabArray/_numOfTab
// ivars from inside the tabArray getter (object_setIvarWithStrongDefault
// + KVC). If the helper's ivars are Swift value types, that corrupts
// the heap and the crash surfaces later, on an unrelated layout
// (e.g. returning home after a settings change). The getter filter
// below is the only enforcement now: every read of tabArray returns
// the filtered list, so removal still works.
static NSArray *DHProfileTabFilter(id helper, NSArray *tabs) {
    @try {
    dhProfileTabFilterRuns++;
    BOOL removeWorks = DHDisplayModeForKey(@"DouyinHelperProfileTabWorks") == 2;
    BOOL removeDaily = DHDisplayModeForKey(@"DouyinHelperProfileTabDaily") == 2;
    BOOL removeFavorites = DHDisplayModeForKey(@"DouyinHelperProfileTabFavorites") == 2;
    BOOL removeLikes = DHDisplayModeForKey(@"DouyinHelperProfileTabLikes") == 2;
    BOOL removeFootprint = DHDisplayModeForKey(@"DouyinHelperProfileTabFootprint") == 2;
    // v1.39 (item 3): 评价分页 — its profileTabType number is
    // not in DYKiller's table (0/38/16/2/46), so match by title
    // instead; the type number is recorded in the probe so a
    // later version can switch to the type.
    BOOL removeReview = DHDisplayModeForKey(@"DouyinHelperProfileTabReview") == 2;
    if (!removeWorks && !removeDaily && !removeFavorites && !removeLikes && !removeFootprint && !removeReview) return tabs;
    NSInteger removed = 0;
    BOOL droppedReview = NO;
    NSInteger reviewType = -1;
    NSMutableArray *kept = [NSMutableArray array];
    for (id tab in tabs) {
        if (![tab respondsToSelector:@selector(profileTabType)]) { [kept addObject:tab]; continue; }
        NSInteger type = ((NSInteger (*)(id, SEL))objc_msgSend)(tab, @selector(profileTabType));
        NSString *tabTitle = DHValueForKeySafe(tab, @"title");
        if (![tabTitle isKindOfClass:[NSString class]]) tabTitle = nil;
        BOOL isReview = [tabTitle isEqualToString:@"评价"];
        if (isReview) reviewType = type;
        BOOL drop = (type == 0 && removeWorks) || (type == 38 && removeDaily) || (type == 16 && removeFavorites) || (type == 2 && removeLikes) || (type == 46 && removeFootprint) || (isReview && removeReview);
        if (drop) { removed++; if (isReview) droppedReview = YES; }
        else [kept addObject:tab];
    }
    if (removed) {
        // v1.21: do NOT write the filtered list back into the
        // helper (see the DHProfileTabStore note above) —
        // returning the filtered array from this getter is
        // the enforcement.
        dhProfileTabRemovedCount += removed;
        dhProfileTabProbe = [NSString stringWithFormat:@"过滤 %ld 次，本次去掉 %ld 个分页（作品=%@ 日常=%@ 收藏=%@ 喜欢=%@ 足迹=%@ 评价=%@%@）", (long)dhProfileTabFilterRuns, (long)removed, removeWorks ? @"是" : @"否", removeDaily ? @"是" : @"否", removeFavorites ? @"是" : @"否", removeLikes ? @"是" : @"否", removeFootprint ? @"是" : @"否", droppedReview ? @"是" : @"否", reviewType >= 0 ? [NSString stringWithFormat:@"（type=%ld）", (long)reviewType] : @""];
    }
    return kept;

    } @catch (NSException *e) { return tabs; }
}
static void DHProfileTabsHideRefresh(void) {
    @try {

    // Hide mode (1) has no DYKiller equivalent for tabs — fade the
    // segment button whose title matches the tab name (v1.18
    // behaviour, kept so the 隐藏 option still does something).
    NSArray *keys = @[@"DouyinHelperProfileTabWorks", @"DouyinHelperProfileTabDaily", @"DouyinHelperProfileTabFavorites", @"DouyinHelperProfileTabLikes", @"DouyinHelperProfileTabFootprint", @"DouyinHelperProfileTabReview"];
    NSArray *names = @[@"作品", @"日常", @"收藏", @"喜欢", @"足迹", @"评价"];
    for (id component in [DHProfileTabComponents() allObjects]) {
        if (!DHProfileTabHelperMine(DHValueForKeySafe(component, @"tabHelper"))) continue;
        id segmentView = DHValueForKeySafe(component, @"segmentView");
        if (!segmentView) segmentView = DHValueForKeySafe(component, @"tabSegmentView");
        if (![segmentView isKindOfClass:[UIView class]]) continue;
        NSMutableArray *buttons = [NSMutableArray array];
        DHFindViewsOfClass(segmentView, [UIButton class], buttons);
        for (NSUInteger i = 0; i < keys.count; i++) {
            NSInteger m = DHDisplayModeForKey(keys[i]);
            for (UIButton *b in buttons) {
                if (![[b titleForState:UIControlStateNormal] isEqualToString:names[i]]) continue;
                if (m == 1) DHAdjustFade(b, 0, CGSizeZero);
                else if (m == 0) DHAdjustFade(b, 1, CGSizeZero);
            }
        }
    }
    } @catch (NSException *e) { return; }
}
// v1.21: forced refresh kill-switch (default OFF). Forcing
// updateUser: + p_updateTabView on a profile component while its
// page is off-screen (e.g. right after a settings change) is the
// most uncertain refresh in v1.19 — the tabArray getter filter
// already enforces removal on next profile open, so the forced
// refresh is unnecessary by default.
static BOOL DHProfileTabsForceRefreshEnabled(void) {
    return DHPrefBool(@"DouyinHelperProfileTabsForceRefresh");
}
static void DHProfileTabsRefresh(void) {

    if (DHProfileTabsForceRefreshEnabled()) {
        for (id component in [DHProfileTabComponents() allObjects]) {
            @try {
            id helper = DHValueForKeySafe(component, @"tabHelper");
            if (!DHProfileTabHelperMine(helper)) continue;
            if (![helper respondsToSelector:@selector(user)] || ![helper respondsToSelector:@selector(updateUser:shouldRefreshTab:)]) continue;
            if (![component respondsToSelector:@selector(p_updateTabView)]) continue;
            // Only refresh a component whose view is actually on
            // screen — never force a backgrounded profile page.
            if ([component isKindOfClass:[UIViewController class]]) {
                UIView *v = [(UIViewController *)component viewIfLoaded];
                if (!v || !v.window) continue;
            }
            id user = DHValueForKeySafe(helper, @"user");
            if (!user) continue;
            ((void (*)(id, SEL, id, BOOL))objc_msgSend)(helper, @selector(updateUser:shouldRefreshTab:), user, YES);
            ((void (*)(id, SEL))objc_msgSend)(component, @selector(p_updateTabView));
            } @catch (NSException *e) { continue; }
        }
    }
    DHProfileTabsHideRefresh();
}
// 主页精简组 — %hook AWEUserProfileTabHelper
%group DHG22
%hook AWEUserProfileTabHelper
- (NSArray *)tabArray {
    NSArray *tabs = %orig;
    if (![tabs isKindOfClass:[NSArray class]] || !tabs.count || !DHProfileTabHelperMine(self)) return tabs;
    return DHProfileTabFilter(self, tabs);
}
%end
%end

%hook AWEUIOrchestrationHomeComponent
- (void)viewDidAppear {
    %orig;
    id helper = DHValueForKeySafe(self, @"tabHelper");
    if (!DHProfileTabHelperMine(helper)) return;
    [DHProfileTabComponents() addObject:self];
    dhProfileTabComponentsSeen++;
    DHProfileTabsHideRefresh();
}
%end

// v1.39 (item 1): hide a black cover the moment it enters a window
// while the comment panel is open — before the next draw, so the
// open flash never reaches the screen. Gated on the panel flag
// first: when the panel is closed this is just %orig. Only exact
// plain UIViews with an opaque black background at the very top
// (full width, status-bar height) qualify.
%hook UIView
- (void)didMoveToWindow {
    %orig;
    if (object_getClass(self) != [UIView class]) return;
    DHHideIfHUDTopCover(self);
}
// v1.66: the cover gets its frame / colour after it is added.
- (void)setFrame:(CGRect)frame {
    %orig;
    if (object_getClass(self) != [UIView class] || !self.window) return;
    DHHideIfHUDTopCover(self);
}
- (void)setBackgroundColor:(UIColor *)color {
    %orig;
    if (object_getClass(self) != [UIView class] || !self.window) return;
    DHHideIfHUDTopCover(self);
}
- (void)setHidden:(BOOL)hidden {
    // Douyin un-hiding a cover we hid while the panel is open: keep it
    // hidden (restore on close passes through).
    if (!hidden && !dhCoverRestoring && object_getClass(self) == [UIView class] &&
        objc_getAssociatedObject(self, &kDHCommentBlackCoverHiddenKey) &&
        (DHCommentCoverGateOpen() || DHViewIsOwnedHUDCover(self))) {
        %orig(YES);
        return;
    }
    %orig;
    if (!hidden && object_getClass(self) == [UIView class]) DHHideIfHUDTopCover(self);
}
- (void)didMoveToSuperview {
    %orig;
    if (object_getClass(self) != [UIView class]) return;
    DHHideIfHUDTopCover(self);
}
%end


// ---------- DYKiller 4: block left-swipe sidebar ----------
// v1.66 (item 4): home top-left sidebar button (三横线) - 显示 / 隐藏 /
// 移除, DYKiller 3-mode. Only the button on the home feed
// (AWEFeedContainerViewController, as DYYY checks) is touched.
// 隐藏 = invisible and untappable, its slot stays; 移除 = also zero
// width. 显示 restores everything at once.
static char kDHLeftSideHomeKey;
static BOOL DHLeftSideIsHome(UIView *v) {
    NSNumber *cached = objc_getAssociatedObject(v, &kDHLeftSideHomeKey);
    if (cached) return cached.boolValue;
    if (!v.window) return NO;   // not in the hierarchy yet - decide later
    Class fc = NSClassFromString(@"AWEFeedContainerViewController");
    BOOL home = NO;
    for (UIResponder *r = v.nextResponder; r && fc; r = r.nextResponder) {
        if ([r isKindOfClass:fc]) { home = YES; break; }
    }
    objc_setAssociatedObject(v, &kDHLeftSideHomeKey, @(home), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return home;
}
// v1.67 (user): 隐藏 = only the icon (and its badge) disappears, the
// button keeps working; 移除 = gone and untappable, zero width.
static void DHApplyHomeLeftSide(UIView *v) {
    if (!DHLeftSideIsHome(v)) return;
    NSInteger mode = DHDisplayModeForKey(@"DouyinHelperHomeLeftSideMode");
    CGFloat a = mode == 2 ? 0.0 : 1.0;
    if (v.alpha != a) v.alpha = a;
    v.userInteractionEnabled = (mode != 2);
    for (UIView *sub in v.subviews) {
        BOOL icon = [sub isKindOfClass:[UIImageView class]] ||
                    [NSStringFromClass([sub class]) containsString:@"ImageView"] ||
                    [NSStringFromClass([sub class]) containsString:@"Badge"];
        if (!icon) continue;
        CGFloat ia = mode == 1 ? 0.0 : 1.0;
        if (sub.alpha != ia) sub.alpha = ia;
    }
}
// v1.66 build fix: the build machine errors "no matching function for call
// to 'DHApplyHomeLeftSide'" because the class is only forward-declared by
// %hook, so self cannot convert to UIView *. Declaring the superclass
// (same fix as v1.49's TTPlayerView) makes the conversion legal.
// Kept in v1.67: the user's patch base predates this fix, so the uploaded
// Tweak.xm does not contain it; without it the build fails the same way.
@interface AWELeftSideBarEntranceView : UIView @end
%hook AWELeftSideBarEntranceView
- (void)layoutSubviews {
    %orig;
    @try { DHApplyHomeLeftSide(self); } @catch (NSException *e) {}
}
- (void)didMoveToWindow {
    %orig;
    @try { DHApplyHomeLeftSide(self); } @catch (NSException *e) {}
}
- (void)setAlpha:(CGFloat)alpha {
    // Douyin fades the button in/out on its own; keep it hidden.
    if (alpha > 0 && DHLeftSideIsHome(self) && DHDisplayModeForKey(@"DouyinHelperHomeLeftSideMode") == 2) { %orig(0); return; }
    %orig;
}
- (void)setFrame:(CGRect)frame {
    if (DHLeftSideIsHome(self) && DHDisplayModeForKey(@"DouyinHelperHomeLeftSideMode") == 2) {
        frame.size.width = 0;
    }
    %orig(frame);
}
%end
static void DHHomeLeftSideRefresh(void) {
    Class c = NSClassFromString(@"AWELeftSideBarEntranceView");
    if (!c) return;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *win in ((UIWindowScene *)scene).windows) {
            NSMutableArray *found = [NSMutableArray array];
            DHFindViewsOfClass(win, c, found);
            for (UIView *v in found) {
                DHApplyHomeLeftSide(v);
                [v.superview setNeedsLayout];
                [v setNeedsLayout];
            }
        }
    }
}

// v1.69 (item 8): 横屏视频中间的「全屏观看」. 隐藏 = an empty layer mask
// (invisible, the tap still lands); 移除 = hidden and Douyin is told not
// to show the entry at all.
@interface AWELandscapeFeedEntryView : UIView @end
static NSHashTable *dhFullscreenEntries = nil;
static char kDHFullscreenEntryHostHidden;
static void DHApplyFullscreenEntry(UIView *v) {
    NSInteger mode = DHDisplayModeForKey(@"DouyinHelperFullscreenEntryMode");
    if (mode == 1) {
        if (![v.layer.mask.name isEqualToString:@"dhHide"]) { CALayer *m = [CALayer layer]; m.name = @"dhHide"; v.layer.mask = m; }
    } else if ([v.layer.mask.name isEqualToString:@"dhHide"]) {
        v.layer.mask = nil;
    }
    BOOL hostHidden = [objc_getAssociatedObject(v, &kDHFullscreenEntryHostHidden) boolValue];
    BOOL want = hostHidden || mode == 2;
    if (v.hidden != want) v.hidden = want;
}
%hook AWELandscapeFeedEntryView
- (void)setHidden:(BOOL)hidden {
    objc_setAssociatedObject(self, &kDHFullscreenEntryHostHidden, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig(hidden || DHDisplayModeForKey(@"DouyinHelperFullscreenEntryMode") == 2);
}
- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;
    if (!dhFullscreenEntries) dhFullscreenEntries = [NSHashTable weakObjectsHashTable];
    [dhFullscreenEntries addObject:self];
    @try { DHApplyFullscreenEntry(self); } @catch (NSException *e) {}
}
- (void)layoutSubviews {
    %orig;
    @try { DHApplyFullscreenEntry(self); } @catch (NSException *e) {}
}
%end
%hook AWEPlayInteractionLandscapeFeedController
- (BOOL)enableShowEntryView {
    if (DHDisplayModeForKey(@"DouyinHelperFullscreenEntryMode") == 2) return NO;
    return %orig;
}
%end
static void DHFullscreenEntryRefresh(void) {
    for (UIView *v in dhFullscreenEntries.allObjects) { @try { DHApplyFullscreenEntry(v); } @catch (NSException *e) {} }
}

%hook AWELeftSideBarManager
- (BOOL)canShowLeftSideBarWithPanGesture:(id)identification {
    if (DHBlockSideBarSwipeEnabled()) return NO;
    return %orig;
}
%end

// ---------- DYKiller 5: remove bottom-bar items ----------
// type -> tabID via AWENormalModeTabBarItemConfigsMap (sharedMap /
// getTabIdWithTabBarItemType:); hidden tabs are forced to a zero
// frame and the remaining buttons are re-spaced equally.
static NSString *DHTabBarButtonTabID(id btn) {
    if (!btn) return nil;
    id typeVal = DHValueForKeySafe(btn, @"type");
    if (![typeVal respondsToSelector:@selector(integerValue)]) return nil;
    NSInteger type = [typeVal integerValue];
    Class mapCls = NSClassFromString(@"AWENormalModeTabBarItemConfigsMap");
    if (!mapCls || ![mapCls respondsToSelector:@selector(sharedMap)]) return nil;
    id map = ((id(*)(id, SEL))objc_msgSend)(mapCls, @selector(sharedMap));
    if (!map || ![map respondsToSelector:@selector(getTabIdWithTabBarItemType:)]) return nil;
    id tabID = ((id(*)(id, SEL, NSInteger))objc_msgSend)(map, @selector(getTabIdWithTabBarItemType:), type);
    return [tabID isKindOfClass:[NSString class]] ? tabID : nil;
}

// v1.21: reentrancy guard — layoutSubviews sets button frames,
// which re-enter via the button setFrame: hook, and the backdrop
// sync touches backgroundImage, which can re-trigger layout.
// Without the guard a settings change that re-lays the bar can
// spin layout until the app is killed.
static BOOL dhTabBarLayoutBusy = NO;
%hook AWENormalModeTabBar
- (void)layoutSubviews {
    %orig;
    if (dhTabBarLayoutBusy) return;
    dhTabBarLayoutBusy = YES;
    @try {
    NSArray *buttons = DHValueForKeySafe(self, @"tabBarButtons");
    if (![buttons isKindOfClass:[NSArray class]]) { dhTabBarLayoutBusy = NO; return; }
    NSMutableArray *visible = [NSMutableArray array];
    for (id btn in buttons) {
        if (![btn isKindOfClass:[UIView class]]) continue;
        NSString *tabID = DHTabBarButtonTabID(btn);
        if (tabID.length && DHBottomBarHidden(tabID)) {
            ((UIView *)btn).hidden = YES;
            continue;
        }
        ((UIView *)btn).hidden = NO;
        [visible addObject:btn];
    }
    if (!visible.count) { dhTabBarLayoutBusy = NO; return; }
    CGFloat w = self.bounds.size.width / (CGFloat)visible.count;
    for (NSInteger i = 0; i < (NSInteger)visible.count; i++) {
        UIView *btn = visible[i];
        CGRect f = btn.frame;
        // v1.21: only write when the frame actually differs —
        // assigning the same frame still marks the superview
        // dirty and can re-enter layoutSubviews.
        if (fabs(f.origin.x - i * w) > 0.5 || fabs(f.size.width - w) > 0.5) {
            btn.frame = CGRectMake(i * w, f.origin.y, w, f.size.height);
        }
    }
    } @catch (NSException *e) { } @finally { dhTabBarLayoutBusy = NO; }
}
%end

%hook AWENormalModeTabBarButton
- (void)setHidden:(BOOL)hidden {
    NSString *tabID = DHTabBarButtonTabID(self);
    if (tabID.length && DHBottomBarHidden(tabID)) { %orig(YES); return; }
    %orig(hidden);
}
- (void)setFrame:(CGRect)frame {
    NSString *tabID = DHTabBarButtonTabID(self);
    if (tabID.length && DHBottomBarHidden(tabID)) { %orig(CGRectZero); self.hidden = YES; return; }
    %orig(frame);
}
%end

// ---------- DYKiller 6.2 / 6.3: progress bar ----------
%hook AWEDProgressHidePluginContainer
- (BOOL)shouldTransparentProgressSliderOnStableState {
    dhProgressAlwaysCalls++;
    if (DHProgressAlwaysVisibleEnabled()) { dhProgressAlwaysEffective++; return NO; }
    return %orig;
}
%end

%hook AWEFeedProgressSlider
- (void)layoutSubviews {
    %orig;
    UIView *right = DHValueForKeySafe(self, @"sliderRightView");
    dhProgressPlayedCalls++;
    if ([right isKindOfClass:[UIView class]]) {
        BOOL fade = DHProgressPlayedOnlyEnabled();
        if (fade) dhProgressPlayedFaded++;
        DHAdjustFade(right, fade ? 0 : 1, CGSizeZero);
    }
}
- (void)setFrame:(CGRect)frame {
    %orig;
    [DHDurationViewOf(self.superview) layoutLabels];
}
- (void)setAlpha:(CGFloat)alpha {
    %orig;
    [DHDurationViewOf(self.superview) syncVisibility];
}
- (void)setHidden:(BOOL)hidden {
    %orig;
    [DHDurationViewOf(self.superview) syncVisibility];
}
- (void)setValue:(float)value {
    %orig;
    if (value != 0) return;
    DHDurationTimeView *view = DHDurationViewOf(self.superview);
    if (view) [view setElapsed:0 total:DHDurationTotal(DHDurationCore(self), 0)];
}
%end

// ---------- DYKiller 6.5: block Dynamic Island (Now Playing) ----------
// v1.28 (item 5): the old hooks were a shell — updateNowPlayingInfo
// does NOT exist on AWEFeedBackgroundPlayManager, so the only real
// write path (updateNowPlayingInfoWhenResiginActive on the module)
// was hooked while the manager's real write paths ran free. This
// is the DYKiller 0.7.4 DKFeedNowPlayingBlock shape: hook every
// real write path on the manager (updateNowPlayingInfoPlayback /
// refreshNowPlayingInfo / refreshNowPlayingInfoIsForce:) and on
// the module (refreshNowPlayingInfoIfNeeded /
// updateNowPlayingInfoAfterSetModel / updateNowPlayingInfoPlayback /
// updateNowPlayingInfoWhenResiginActive), track manager instances
// in a weak set, and clear tracked + shared instances when the
// switch turns on (DHClearNowPlayingIfBlocked).
static NSHashTable *DHNowPlayingManagers(void) {
static NSHashTable *t = nil;
static dispatch_once_t once;
dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable];});
return t;
}

static BOOL DHNowPlayingTrackAndBlock(id manager) {
if (manager) [DHNowPlayingManagers() addObject:manager];
return DHBlockNowPlayingEnabled();
}

%hook AWEFeedBackgroundPlayManager
- (void)updateNowPlayingInfoPlayback {
if (DHNowPlayingTrackAndBlock(self)) { dhNowPlayingBlockedCount++; return;}
%orig;
}
- (void)refreshNowPlayingInfo {
if (DHNowPlayingTrackAndBlock(self)) { dhNowPlayingBlockedCount++; return;}
%orig;
}
- (void)refreshNowPlayingInfoIsForce:(BOOL)force {
if (DHNowPlayingTrackAndBlock(self)) { dhNowPlayingBlockedCount++; return;}
%orig;
}
%end

%hook AWEAwemeBackgroundPlayModule
- (void)refreshNowPlayingInfoIfNeeded {
if (DHBlockNowPlayingEnabled()) { dhNowPlayingBlockedCount++; return;}
%orig;
}
- (void)updateNowPlayingInfoAfterSetModel {
if (DHBlockNowPlayingEnabled()) { dhNowPlayingBlockedCount++; return;}
%orig;
}
- (void)updateNowPlayingInfoPlayback {
if (DHBlockNowPlayingEnabled()) { dhNowPlayingBlockedCount++; return;}
%orig;
}
- (BOOL)updateNowPlayingInfoWhenResiginActive {
if (DHBlockNowPlayingEnabled()) { dhNowPlayingBlockedCount++; return NO;}
return %orig;
}
%end


// ---------- v1.18 (item 13): global scale (DYYY port) ----------
// DYYY scales exactly two stacks on the play page: the right rail
// (DYYYElementScale) and the nickname/description stack
// (DYYYNicknameScale), via CGAffineTransform in AWEElementStackView
// layoutSubviews (+ left also in arrangedSubviews). One
// DouyinHelper value drives both. Values are read live from
// NSUserDefaults on every layout, so a change applies immediately
// and survives a restart. NOTE (item 4): the duration "above"
// lift composes on top of this transform - it must read
// DHGlobalScaleValue() and build a combined transform, not
// overwrite self.transform.
static BOOL DHStackHasSubviewOfClass(UIView *container, Class cls) {
    if (!cls) return NO;
    NSMutableArray *found = [NSMutableArray array];
    DHFindViewsOfClass(container, cls, found);
    return found.count > 0;
}
static BOOL DHStackIsRight(UIView *stack) {
    if ([stack.accessibilityLabel isEqualToString:@"right"]) return YES;
    if (DHStackHasSubviewOfClass(stack, NSClassFromString(@"AWEPlayInteractionUserAvatarView"))) return YES;
    for (UIView *sub in stack.subviews) {
        if ([sub respondsToSelector:@selector(elementClassName)]) {
            NSString *n = ((NSString *(*)(id, SEL))objc_msgSend)(sub, @selector(elementClassName));
            if ([n isEqualToString:@"AWEPlayInteractionUserAvatarOptElementElement"]) return YES;
        }
    }
    return NO;
}
static BOOL DHStackIsLeft(UIView *stack) {
    if ([stack.accessibilityLabel isEqualToString:@"left"]) return YES;
    if (DHStackHasSubviewOfClass(stack, NSClassFromString(@"AWEFeedAnchorContainerView"))) return YES;
    for (UIView *sub in stack.subviews) {
        if ([sub respondsToSelector:@selector(elementClassName)]) {
            NSString *n = ((NSString *(*)(id, SEL))objc_msgSend)(sub, @selector(elementClassName));
            if ([n isEqualToString:@"AWEPlayInteractionDescriptionElement"]) return YES;
        }
    }
    return NO;
}
static BOOL DHStackIsInPlayInteractionVC(UIView *stack) {
    Class picCls = NSClassFromString(@"AWEPlayInteractionViewController");
    UIResponder *r = (UIResponder *)stack;
    while (r) {
        if (picCls && [r isKindOfClass:picCls]) return YES;
        r = r.nextResponder;
    }
    return NO;
}
static void DHGlobalScaleApplyStack(UIView *stack) {
    if (![stack isKindOfClass:[UIStackView class]]) return;
    if (!DHStackIsInPlayInteractionVC(stack)) return;
    BOOL isRight = DHStackIsRight(stack);
    BOOL isLeft = !isRight && DHStackIsLeft(stack);
    if (!isRight && !isLeft) return;
    CGFloat scale = DHGlobalScaleValue();
    CGFloat lift = DHDurationLiftForStack(stack);
    if (scale == 0 || scale == 1.0) {
        CGAffineTransform target = lift > 0 ? CGAffineTransformMakeTranslation(0, -lift) : CGAffineTransformIdentity;
        if (!CGAffineTransformEqualToTransform(stack.transform, target)) {
            stack.transform = target;
            dhGlobalScaleAppliedCount++;
            dhGlobalScaleProbe = [NSString stringWithFormat:@"%@ 恢复默认%@（已应用 %ld 次）", isRight ? @"右侧栏" : @"昵称文案", lift > 0 ? @"·文案上移12pt" : @"", (long)dhGlobalScaleAppliedCount];
            DHDurationLiftNoteApplied(stack, lift);
        }
        return;
    }
    CGFloat ty = 0;
    for (UIView *view in [stack.subviews copy]) {
        CGFloat h = view.frame.size.height;
        ty += (h - h * scale) / 2;
    }
    CGFloat w = stack.frame.size.width;
    CGAffineTransform t;
    if (isRight) {
        CGFloat tx = (w - w * scale) / 2;
        t = CGAffineTransformMake(scale, 0, 0, scale, tx, ty);
    } else {
        CGFloat tx = (w - w * scale) / 2 - w * (1 - scale);
        t = CGAffineTransformMakeScale(scale, scale);
        t = CGAffineTransformTranslate(t, tx / scale, ty / scale);
    }
    if (lift > 0) t = CGAffineTransformTranslate(t, 0, -lift / scale);
    t.ty += [objc_getAssociatedObject(stack, &kDHBarGapTyKey) doubleValue];   // v1.7-8
    if (!CGAffineTransformEqualToTransform(stack.transform, t)) {
        stack.transform = t;
        dhGlobalScaleAppliedCount++;
        dhGlobalScaleProbe = [NSString stringWithFormat:@"%@ ×%@（已应用 %ld 次）", isRight ? @"右侧栏" : @"昵称文案", [DHDefaults() stringForKey:@"DouyinHelperGlobalScale"] ?: @"?", (long)dhGlobalScaleAppliedCount];
        DHDurationLiftNoteApplied(stack, lift);
    }
}
static void DHGlobalScaleRefreshAll(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHGlobalScaleRefreshAll(); }); return; }
    DHNoteRefreshRun(@"全局缩放刷新");
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    Class stackCls = NSClassFromString(@"AWEElementStackView");
    if (!stackCls) return;
    NSMutableArray *stacks = [NSMutableArray array];
    DHFindViewsOfClass(win, stackCls, stacks);
    for (UIView *s in stacks) [s setNeedsLayout];
    for (UIView *s in stacks) DHGlobalScaleApplyStack(s);
}

// ---------- DYKiller 6.8: long-press copy on author/description ----------
%hook AWEElementStackView
- (void)layoutSubviews {
    %orig;
    DHInfoLongPressCopyApplyStack(self);
    DHGlobalScaleApplyStack(self);
}
- (NSArray<__kindof UIView *> *)arrangedSubviews {
    // DYYY applies the left-stack scale here too (layoutSubviews
    // alone does not always re-run when arranged subviews change).
    DHGlobalScaleApplyStack(self);
    return %orig;
}
%end

// ---------- DYKiller 6.9: copy comment without the @nickname: prefix ----------
// ---------- DYKiller 6.9: copy comment without the @nickname: prefix ----------
%hook _TtC33AWECommentLongPressPanelSwiftImpl32CommentLongPressPanelCopyElement
- (void)elementTapped {
dhCommentCopyTappedCount++;
NSInteger before = [UIPasteboard generalPasteboard].changeCount;
%orig;
if (!DHCommentCopyWithoutNameEnabled()) return;
// DYKiller DKCommentCopyName: the pasteboard write can be
// async — check changeCount and re-check on the next runloop
// before deciding there is nothing to strip.
void (^stripNow)(void) = ^{
UIPasteboard *pb = [UIPasteboard generalPasteboard];
NSString *s = pb.string;
NSString *stripped = DHStripCommentCopyName(s);
if (stripped && ![stripped isEqualToString:s]) {
pb.string = stripped;
dhCommentCopyStrippedCount++;
}
};
stripNow();
if ([UIPasteboard generalPasteboard].changeCount == before) {
dispatch_async(dispatch_get_main_queue(), stripNow);
}
}
%end


// ---------- DYKiller 7e: native watermark removal ----------
%hook AWECommentImageModel
- (id)downloadUrl {
    if (DHCommentImageNoWatermarkEnabled()) {
        id origin = ((id(*)(id, SEL))objc_msgSend)(self, @selector(originUrl));
        if (origin) {
            DHMediaSaveRecord(@"评论区·原生保存评论图片去水印", DHURLHostHint(DHOriginURLString(origin)), @"已用 originUrl 替换 downloadUrl");
            return origin;
        }
    }
    return %orig;
}
%end

%hook AWECommentMediaDownloadConfigLivePhoto
- (BOOL)needClientWaterMark {
    if (DHCommentLiveNoWatermarkEnabled()) return NO;
    return %orig;
}
- (BOOL)needClientEndWaterMark {
    if (DHCommentLiveNoWatermarkEnabled()) return NO;
    return %orig;
}
- (id)watermarkConfig {
    if (DHCommentLiveNoWatermarkEnabled()) return nil;
    return %orig;
}
%end

// ================= v1.16 hooks (DY778 comment settings + DYKiller item 3) =================

// ---------- DYKiller TopChannel: remove top channels ----------
%hook AWEFeedChannelManager
- (void)reloadChannelWithChannelModels:(NSArray *)arg1 currentChannelIDList:(NSArray *)arg2 reloadType:(NSInteger)arg3 selectedChannelID:(NSString *)arg4 {
    DHChannelRecord(arg1, arg2);
    dhTopChannelProbe = [NSString stringWithFormat:@"顶部频道 目录=%lu项 已隐藏=%ld",
        (unsigned long)DHChannelCatalog().count, (long)DHChannelHiddenCount()];
    NSArray *models = arg1;
    NSArray *idList = arg2;
    NSString *selected = arg4;
    if (DHChannelHiddenCount() > 0) {
        NSMutableArray *kept = [NSMutableArray array];
        for (id m in arg1) {
            id cid = DHValueForKeySafe(m, @"channelID");
            if ([cid isKindOfClass:[NSString class]] && DHChannelHidden(cid)) continue;
            [kept addObject:m];
        }
        if ([arg2 isKindOfClass:[NSArray class]]) {
            NSMutableArray *keptIDs = [NSMutableArray array];
            for (id cid in (NSArray *)arg2) {
                if ([cid isKindOfClass:[NSString class]] && DHChannelHidden(cid)) continue;
                [keptIDs addObject:cid];
            }
            idList = keptIDs;
        }
        if (selected && DHChannelHidden(selected)) {
            selected = nil;
            for (id m in kept) {
                if ([DHValueForKeySafe(m, @"isMainTab") boolValue]) {
                    id cid = DHValueForKeySafe(m, @"channelID");
                    if ([cid isKindOfClass:[NSString class]]) selected = cid;
                    break;
                }
            }
            if (!selected && kept.count) {
                id cid = DHValueForKeySafe(kept[0], @"channelID");
                if ([cid isKindOfClass:[NSString class]]) selected = cid;
            }
            if (!selected) selected = arg4;
        }
        // v1.21: never hand Douyin an empty channel list — if the
        // user hid every channel, %orig with 0 models can crash
        // the channel reload (which runs when returning home).
        // Pass the originals untouched instead.
        if (!kept.count) {
            models = arg1;
            idList = arg2;
            selected = arg4;
        } else {
            models = kept;
        }
    }
    %orig(models, idList, arg3, selected);
}
%end

// ---------- DYKiller LongPressMenu: work long-press menu ----------
// v1.17 (item 1): the v1.16 setDataArray: hook is kept, but the real
// 41.4.0 entry is the dataArray getter (DYKiller 0.7.4
// DKFeedLongPressSave.xm) — that is where recording + filtering now
// happen. The modern panel variant gets the same getter hook.
%hook AWELongPressPanelTableViewController
- (void)setDataArray:(NSArray *)arg1 {
    %orig(DHWorkMenuProcessGroups(arg1, NO, self));
}
- (NSArray *)dataArray {
    NSArray *orig = %orig;
    return DHWorkMenuProcessGroups(orig, YES, self);
}
%end

%hook AWEModernLongPressPanelTableViewController
- (NSArray *)dataArray {
    NSArray *orig = %orig;
    return DHWorkMenuProcessGroups(orig, YES, self);
}
%end

// ---------- DYKiller LongPressMenu: comment long-press menu ----------
// The section filter lives in the AWEBaseListViewModel
// replaceBySectionViewModels: hooks above (DHFilterCommentMenuSections);
// this hook filters the normal section's item models.
// v1.17 (item 1): DYKiller 0.7.4 gates on the class
// "...CommentLongPressPanelNormalSectionViewModel", but that class does
// NOT exist in 41.4.0 (only NormalSectionController + CollectionViewModel
// do). Gate on content instead: a section whose models all answer
// elementType IS a long-press menu section — comment-list models never
// answer it. The class-name gate stays as a fast path.
%hook AWEBaseListSectionViewModel
- (void)replaceByModels:(NSArray *)arg1 animated:(BOOL)arg2 sync:(BOOL)arg3 {
    dhCommentMenuModelCalls++;
    if ([arg1 isKindOfClass:[NSArray class]]) dhCommentMenuModelsSeen += arg1.count;
    NSString *clsName = NSStringFromClass([self class]);
    BOOL nameGate = [clsName containsString:@"CommentLongPressPanel"] && [clsName containsString:@"NormalSectionViewModel"];
    BOOL contentGate = NO;
    if (!nameGate && [arg1 isKindOfClass:[NSArray class]] && arg1.count) {
        contentGate = YES;
        for (id el in (NSArray *)arg1) {
            if (![el respondsToSelector:@selector(elementType)]) { contentGate = NO; break; }
        }
    }
    if (nameGate || contentGate) {
        NSArray *filtered = DHCommentFilterModels(arg1);
        dhCommentMenuProbe = [NSString stringWithFormat:@"分区调用=%ld次 模型调用=%ld次 见过模型=%ld项 目录=%lu项 入口=%@",
            (long)dhCommentMenuSectionCalls, (long)dhCommentMenuModelCalls,
            (long)dhCommentMenuModelsSeen, (unsigned long)DHCommentMenuCatalog().count,
            nameGate ? @"类名" : @"内容判定（elementType）"];
        %orig(filtered, arg2, arg3);
        return;
    }
    %orig;
}
%end

// v1.17 (item 1): the 41.4.0 long-press ListVM
// (_TtC33AWECommentLongPressPanelSwiftImpl37AWECommentLongPressPanelListViewModel)
// OVERRIDES the 1-arg replaceBySectionViewModels: (and both
// updateBySectionViewModels: variants), so the AWEBaseListViewModel
// hooks above never see its data flow. Hook the Swift class directly
// and filter BEFORE %orig, DYKiller 0.7.4 style. The :sync: variant
// is not overridden, so the base hook still covers it.
%hook _TtC33AWECommentLongPressPanelSwiftImpl37AWECommentLongPressPanelListViewModel
- (void)replaceBySectionViewModels:(NSArray *)arg1 {
    dhCommentMenuSectionCalls++;
    NSArray *filtered = DHCommentFilterSections(arg1);
    dhCommentMenuProbe = [NSString stringWithFormat:@"分区调用=%ld次 模型调用=%ld次 目录=%lu项 入口=ListVM直连",
        (long)dhCommentMenuSectionCalls, (long)dhCommentMenuModelCalls,
        (unsigned long)DHCommentMenuCatalog().count];
    %orig(filtered);
}
- (void)updateBySectionViewModels:(NSArray *)arg1 {
    dhCommentMenuSectionCalls++;
    %orig(DHCommentFilterSections(arg1));
}
- (void)updateBySectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2 {
    dhCommentMenuSectionCalls++;
    %orig(DHCommentFilterSections(arg1), arg2);
}
- (void)appendSectionViewModels:(NSArray *)arg1 {
    dhCommentMenuSectionCalls++;
    %orig(DHCommentFilterSections(arg1));
}
- (void)appendSectionViewModels:(NSArray *)arg1 animated:(BOOL)arg2 {
    dhCommentMenuSectionCalls++;
    %orig(DHCommentFilterSections(arg1), arg2);
}
%end












// ---------- DYKiller PublishInfo: publish time & region ----------
%hook AWEPlayInteractionTimestampElement
+ (BOOL)shouldActiveWithData:(id)arg1 context:(id)arg2 {
    if (DHShowPublishTimeEnabled() || DHShowPublishRegionEnabled()) return YES;
    return %orig;
}
- (void)layoutElementView {
    %orig;
    DHPublishInfoApplyToElement(self);
    UILabel *dhGapLabel = DHValueForKeySafe(self, @"timestampLabel");
    if ([dhGapLabel isKindOfClass:[UILabel class]]) DHSchedulePublishBarGap(dhGapLabel);
}
// v1.64 (DYYY DYYY.xm AWEPlayInteractionTimestampElement -timestampLabel):
// apply in the label getter too, so the text is ours before Douyin
// draws it (no native-text flash). Re-entry guard: the apply itself
// reads timestampLabel.
- (id)timestampLabel {
    id label = %orig;
    static BOOL inApply = NO;
    if (!inApply && (DHShowPublishTimeEnabled() || DHShowPublishRegionEnabled())) {
        inApply = YES;
        DHPublishInfoApplyToElement(self);
        inApply = NO;
    }
    return label;
}
%end

// ---------- DYKiller Progress: video duration at the progress bar's right end ----------
%hook AWEDProgressCoreContainer
- (void)updateProgressSliderWithTime:(double)arg1 totalDuration:(double)arg2 {
    %orig;
    dhDurationHookCalls++;
    DHUpdateDurationLabel(self, arg1, arg2);
}
- (void)setProgressState:(long long)state {
    %orig;
    id slider = nil;
    if ([self respondsToSelector:@selector(progressSlider)]) slider = ((id (*)(id, SEL))objc_msgSend)(self, @selector(progressSlider));
    UIView *superview = [slider isKindOfClass:[UIView class]] ? ((UIView *)slider).superview : nil;
    DHDurationViewOf(superview).wakeup = state == kDHDurationWakeupState;
}
%end

// v1.18 (item 4): DYKiller 0.7.4 mounts the time view in
// AWEDPlayerProgressContainerView layoutSubviews (DKProgressContainerHooks.xm).
// The mount registers the container and syncs the two-label view;
// the progress callback above still drives the per-second updates.
%hook AWEDPlayerProgressContainerView
- (void)layoutSubviews {
    %orig;
    dhDurationContainerSeen++;
    DHDurationLayoutContainer((UIView *)self);
}
%end

%hook AWEDPlayerViewController_Merge
- (void)updateProgressSliderWithTime:(double)arg1 totalDuration:(double)arg2 {
    %orig;
    if (!DHShowDurationEnabled()) return;
    dhDurationHookCalls++;
    Class coreCls = NSClassFromString(@"AWEDProgressCoreContainer");
    if (!coreCls || ![(id)self isKindOfClass:[UIViewController class]]) return;
    UIView *root = [(UIViewController *)self view];
    if (!root) return;
    NSMutableArray *cores = [NSMutableArray array];
    DHFindViewsOfClass(root, coreCls, cores);
    for (UIView *core in cores) DHUpdateDurationLabel(core, arg1, arg2);
}
%end

// ---------- v1.16 (item 1): manual collapse tracking for comment text expand ----------
%hook AWECommentModel
- (void)setExpanded:(BOOL)arg1 {
    DHCommentModelDidSetExpanded(self, arg1);
    %orig;
}
%end

// ================= constructor (must be last: %init references the
// hook symbols generated from the %hook blocks above) =================
// ============================================================
// v1.18 (item 12): privacy - block profile-visitor record
// upload and chat read-receipt reports. Verified on 41.4.0
// (see the defaults comment above for the evidence).
// ============================================================
static BOOL DHPrivacyShouldBlockProfileRecordURLString(NSString *urlString) {
    if (!DHBlockProfileVisitEnabled()) return NO;
    if (![urlString isKindOfClass:[NSString class]] || urlString.length == 0) return NO;
    return [urlString containsString:@"/profile/record"];
}
static void DHPrivacyNoteVisitBlocked(NSString *source) {
    dhPrivacyVisitBlockedCount++;
    dhPrivacyVisitBlockedProbe = [NSString stringWithFormat:@"已拦截 %ld 次，最近：%@", (long)dhPrivacyVisitBlockedCount, source];
}
static void DHPrivacyNoteReadBlocked(NSString *source) {
    dhPrivacyReadBlockedCount++;
    dhPrivacyReadBlockedProbe = [NSString stringWithFormat:@"已拦截 %ld 次，最近：%@", (long)dhPrivacyReadBlockedCount, source];
}
// v1.34 (badge): read-receipt probe — RECORD ONLY, never blocks.
// v1.33 blocked the two pigeon send methods and they never fired
// (0 interceptions; the other side still shows 已读), so the
// receipt goes another way. Each candidate call notes name +
// count + last time; %orig always runs. The next diagnostic
// names the real send path; the block lands in v1.36
// (TIMX runTaskWithTaskId:).
static void DHReadProbeInitIfNeeded(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dhReadProbeCounts = [NSMutableDictionary dictionary];
        dhReadProbeTimes = [NSMutableDictionary dictionary];
        dhReadProbeNetURLs = [NSMutableArray array];
        dhReadProbeLock = [NSObject new];
    });
}
static void DHNoteReadReceiptProbe(NSString *name) {
    DHReadProbeInitIfNeeded();
    @synchronized (dhReadProbeLock) {
        NSInteger c = [dhReadProbeCounts[name] integerValue] + 1;
        dhReadProbeCounts[name] = @(c);
        dhReadProbeTimes[name] = [NSString stringWithFormat:@"%.1fs", [[NSDate date] timeIntervalSince1970] - dhStartupTime];
    }
}
static void DHNoteReadReceiptNetURL(NSString *urlString) {
    if (![urlString isKindOfClass:[NSString class]] || urlString.length == 0) return;
    if ([[urlString lowercaseString] rangeOfString:@"read"].location == NSNotFound) return;
    NSString *path = urlString;
    NSRange q = [path rangeOfString:@"?"];
    if (q.location != NSNotFound) path = [path substringToIndex:q.location];
    if (path.length > 160) path = [path substringFromIndex:path.length - 160];
    DHReadProbeInitIfNeeded();
    @synchronized (dhReadProbeLock) {
        [dhReadProbeNetURLs addObject:[NSString stringWithFormat:@"%.1fs %@", [[NSDate date] timeIntervalSince1970] - dhStartupTime, path]];
        while (dhReadProbeNetURLs.count > 3) [dhReadProbeNetURLs removeObjectAtIndex:0];
    }
}
static NSString *DHReadReceiptProbeReport(void) {
    DHReadProbeInitIfNeeded();
    NSArray *names = @[
        @"TIMX.runTaskWithTaskId:",
        @"TIMX.addTask:withId:",
        @"NewMsg.markConversationRead",
        @"NewMsg.msg_markMessageRead:",
        @"NewMsg.p_recordReadIndex:ofConvID:",
        @"NewMsg.p_publishLoadedMessageReadIndex",
        @"NewMsg.sendUserAction:extra:completion:",
        @"IESIM.markMessageRead",
        @"IESIM.markAllMessagesReadBeforeMessage:",
        @"PigeonMgr.markAllMessagesAsRead",
        @"PigeonClient.sendReadMesssage",
        @"PigeonClient.markAllMessagesAsRead"
    ];
    NSMutableArray *lines = [NSMutableArray array];
    @synchronized (dhReadProbeLock) {
        for (NSString *n in names) {
            NSInteger c = [dhReadProbeCounts[n] integerValue];
            NSString *t = dhReadProbeTimes[n];
            [lines addObject:[NSString stringWithFormat:@"%@ %ld次%@", n, (long)c, t ? [@" 最近" stringByAppendingString:t] : @""]];
        }
        for (NSString *u in dhReadProbeNetURLs) [lines addObject:[@"网络read: " stringByAppendingString:u]];
    }
    return [lines componentsJoinedByString:@"\n  "];
}
// v1.33 (badge): direction change — NO data-layer patch set any
// more. Blocking markConversationRead / markMessageRead /
// markAllMessagesAsRead also blocked local unread clearing, so
// every badge problem needed getter adjustments, render
// backstops and a read-point dictionary. Deleted here: the
// read-point dictionary + baseline (DHPrivacyReadPoints /
// DHPrivacyMarkConversationReadPoint / DHAdjustedUnread /
// DHPrivacyUnreadBaselineForVC), the id walk
// (DHPrivacyConversationIDsFromObject /
// DHPrivacyIDsFromCellContext), the trace rings, DHG26
// (enter/leave read points), DHG29 (real/thread getter
// adjustment), DHG30 (presenter backstop) and DHG31 (tab
// probe). Local state now clears the way Douyin does it;
// only the actual receipt SEND is blocked (see the pigeon
// hooks below). DHMessageTabBadgeText is kept — it only
// reads the tab number for the diagnostic.

// v1.30 (item i/e): read the message tab's badge text (DUXBadge
// labels in the key window). Read-only diagnostic.
static NSString *DHMessageTabBadgeText(void) {
    UIWindow *win = DHKeyWindow();
    if (!win) return nil;
    Class badgeCls = NSClassFromString(@"DUXBadge");
    NSMutableArray *badges = [NSMutableArray array];
    if (badgeCls) DHFindViewsOfClass(win, badgeCls, badges);
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (UIView *b in badges) {
        for (UIView *sub in b.subviews) {
            if ([sub isKindOfClass:[UILabel class]]) {
                NSString *t = [(UILabel *)sub text];
                if (t.length) [texts addObject:t];
            }
        }
        if (!texts.count) {
            // Badge text may sit on the badge view itself.
            NSString *t = [b valueForKey:@"text"];
            if ([t isKindOfClass:[NSString class]] && [(NSString *)t length]) [texts addObject:(NSString *)t];
        }
    }
    if (!texts.count) return @"未找到DUXBadge";
    return [texts componentsJoinedByString:@","];
}

static BOOL DHPrivacyIsBlockObject(id object) {
    if (!object) return NO;
    NSString *name = NSStringFromClass(object_getClass(object));
    return [name containsString:@"Block"];
}

%hook AWEProfileUserDetailComponent
- (void)reportUserDetailVisitIfNeeded:(id)user {
    if (DHBlockProfileVisitEnabled()) { DHPrivacyNoteVisitBlocked(@"reportUserDetailVisitIfNeeded"); return; }
    %orig;
}
%end

%hook AWEProfileRecordHelper
+ (void)postProfileRecordWithParams:(id)params {
    if (DHBlockProfileVisitEnabled()) { DHPrivacyNoteVisitBlocked(@"postProfileRecordWithParams"); return; }
    %orig;
}
+ (void)postProfileRecordWithParams:(id)params completionBlock:(id)completionBlock {
    if (DHBlockProfileVisitEnabled()) { DHPrivacyNoteVisitBlocked(@"postProfileRecordWithParams:completionBlock:"); return; }
    %orig;
}
+ (void)postProfileRecordWithKey:(id)key valueDic:(id)valueDic {
    if (DHBlockProfileVisitEnabled()) { DHPrivacyNoteVisitBlocked(@"postProfileRecordWithKey:valueDic:"); return; }
    %orig;
}
+ (void)postProfileRecordWithKey:(id)key valueDic:(id)valueDic completionBlock:(id)completionBlock {
    if (DHBlockProfileVisitEnabled()) { DHPrivacyNoteVisitBlocked(@"postProfileRecordWithKey:valueDic:completionBlock:"); return; }
    %orig;
}
%end

%hook AWENetworkService
+ (id)postWithURLString:(NSString *)URLString params:(id)params completion:(id)completion {
    DHNoteReadReceiptNetURL(URLString);
    if (DHPrivacyShouldBlockProfileRecordURLString(URLString)) {
        DHPrivacyNoteVisitBlocked(@"AWENetworkService.post");
        if (DHPrivacyIsBlockObject(completion)) {
            @try { ((void (^)(id, NSError *))completion)(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:@{NSLocalizedDescriptionKey : @"cancelled by DouyinHelper privacy"}]); } @catch (__unused NSException *e) {}
        }
        return nil;
    }
    return %orig;
}
+ (id)getWithURLString:(NSString *)URLString params:(id)params completion:(id)completion {
    DHNoteReadReceiptNetURL(URLString);
    if (DHPrivacyShouldBlockProfileRecordURLString(URLString)) {
        DHPrivacyNoteVisitBlocked(@"AWENetworkService.get");
        if (DHPrivacyIsBlockObject(completion)) {
            @try { ((void (^)(id, NSError *))completion)(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:@{NSLocalizedDescriptionKey : @"cancelled by DouyinHelper privacy"}]); } @catch (__unused NSException *e) {}
        }
        return nil;
    }
    return %orig;
}
%end

// v1.33 (badge): only the receipt SEND is blocked. The mark*
// methods run normally (no hook) so local read-index
// recording and unread clearing work the way Douyin does
// them (list red dots disappear, tab total drops, the
// "新消息" pill goes away). Blocked instead, when the
// switch is on, are the two pigeon send methods that
// actually put the read receipt on the wire (binary
// method list verified in 41.4.0).
// markAllMessagesAsReadInConversation:mode:completion:
// runs normally too — its send goes through
// sendConversationAllReadMesssage... below, so the receipt
// is still stopped while its completion fires.
// p_publishLoadedMessageReadIndex is deliberately NOT
// blocked: it publishes the read index locally (the
// UI/list update depends on it).
%hook BDECPigeonConversationManager
- (void)sendReadMesssageInConversation:(id)conversation markedMessage:(id)message {
    if (DHBlockChatReadReceiptEnabled()) { DHPrivacyNoteReadBlocked(@"sendReadMesssageInConversation"); return; }
    %orig;
}
- (void)sendConversationAllReadMesssageWithBizConversationID:(id)bizConversationID conGroupId:(id)conGroupId pigeonBizType:(id)pigeonBizType {
    if (DHBlockChatReadReceiptEnabled()) { DHPrivacyNoteReadBlocked(@"sendConversationAllReadMesssage"); return; }
    %orig;
}
%end
// v1.36 (badge): BLOCK runTaskWithTaskId: when the switch
// is on — the probe count below only counts runs that
// actually executed, so a blocked run shows 0 here while
// the 屏蔽聊天已读 line counts the block. addTask:withId:
// stays record-only (enqueue only; the class has no other
// executor, so a queued task never sends while runTask is
// blocked). Upstream mark* / sendUserAction / IESIM hooks
// stay record-only — local clearing must keep running.
// v1.35 (badge): crash fix — sendUserAction: first arg is
// really NSInteger (v1.34 declared it id; ARC retained the
// small integer and crashed on chat entry); p_publishLoaded-
// MessageReadIndex: takes an NSInteger arg (v1.34 hooked a
// no-arg selector that does not exist). Read-receipt probe
// group DHG32 — RECORD ONLY.
// Every hook calls %orig and just notes the call; nothing is
// blocked here. The two pigeon send blocks above stay as they
// are (they never fired, but blocking them is harmless). Once
// a diagnostic shows which candidate actually runs when
// entering an unread chat, a later version blocks that one.
%group DHG32
%hook TIMXMarkReadSendToServerManager
- (void)runTaskWithTaskId:(id)taskId {
    if (DHBlockChatReadReceiptEnabled()) { DHPrivacyNoteReadBlocked(@"TIMX.runTaskWithTaskId:"); return; }
    DHNoteReadReceiptProbe(@"TIMX.runTaskWithTaskId:");
    %orig;
}
- (void)addTask:(id)task withId:(id)taskId {
    DHNoteReadReceiptProbe(@"TIMX.addTask:withId:");
    %orig;
}
%end
%hook AWEIMNewMessageDataController
- (void)markConversationRead {
    DHNoteReadReceiptProbe(@"NewMsg.markConversationRead");
    %orig;
}
- (void)msg_markMessageRead:(id)message {
    DHNoteReadReceiptProbe(@"NewMsg.msg_markMessageRead:");
    %orig;
}
- (void)p_recordReadIndex:(NSInteger)readIndex ofConvID:(id)convID {
    DHNoteReadReceiptProbe(@"NewMsg.p_recordReadIndex:ofConvID:");
    %orig;
}
- (void)p_publishLoadedMessageReadIndex:(NSInteger)readIndex {
    DHNoteReadReceiptProbe(@"NewMsg.p_publishLoadedMessageReadIndex");
    %orig;
}
- (void)sendUserAction:(NSInteger)action extra:(id)extra completion:(id)completion {
    DHNoteReadReceiptProbe(@"NewMsg.sendUserAction:extra:completion:");
    %orig;
}
%end
%hook IESIMMessageDataManager
- (void)markMessageRead {
    DHNoteReadReceiptProbe(@"IESIM.markMessageRead");
    %orig;
}
- (void)markAllMessagesReadBeforeMessage:(id)message {
    DHNoteReadReceiptProbe(@"IESIM.markAllMessagesReadBeforeMessage:");
    %orig;
}
%end
%hook BDECPigeonConversationManager
- (void)markAllMessagesAsReadInConversation:(id)conversation mode:(NSUInteger)mode completion:(id)completion {
    DHNoteReadReceiptProbe(@"PigeonMgr.markAllMessagesAsRead");
    %orig;
}
%end
%hook BDECPigeonClient
- (void)sendReadMesssageInConversation:(id)conversation markedMessage:(id)message {
    DHNoteReadReceiptProbe(@"PigeonClient.sendReadMesssage");
    %orig;
}
- (void)markAllMessagesAsReadInConversation:(id)conversation mode:(NSUInteger)mode completion:(id)completion {
    DHNoteReadReceiptProbe(@"PigeonClient.markAllMessagesAsRead");
    %orig;
}
%end
%end
// v1.33 (badge): DHG26 deleted — enter/leave read-point
// recording is gone with the read-point dictionary. Local
// clearing is Douyin's own now.
// v1.28 (item 2): deleted — the DHG24 (chat-list component VC
// sweep) and DHG23 (chat-list VC sweep) groups. The sweep hid
// badges after render on a 1s throttle; it was part of the
// flicker, and the data layer makes it unnecessary.

// v1.28 (item 2): deleted — the DHG27 (DUXBadge setHidden) and
// DHG25 (AWEIMChatPanelCellBadgeView setHidden) groups. Hiding
// the badge view after it was drawn is the flicker source; the
// data layer prevents the draw.

// v1.33 (badge): DHG29 (real/thread getter adjustment), DHG30
// (presenter render backstop) and DHG31 (tab probe) deleted —
// the data-layer patch set is gone; only the receipt send is
// blocked now (see the pigeon hooks above).


// ---------- v1.62: bar hooks + 2s backup sweep ----------
// Immediate clear: the related-search anchor view itself, and every
// AWEBaseElementView row whose element is a related-search or
// collection bar (classified by DHBarKindOfRow). Each runs at layout,
// at window entry, and once more on the next runloop turn.
// Backup: the 2s feed tick sweeps the key window for a visible bar
// (anchor view, classified row, or 相关搜索 / 合集 text) in case a
// colour lands after every layout pass.
static void DHBarClearRowNow(UIView *row) {
    if (!row || !row.window) return;
    if (!DHRelatedBarTransparentEnabled() && !DHCollectionBarTransparentEnabled()) { DHBarRestoreIfNeeded(); return; }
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

static void DHPublishBarGapFromBar(UIView *bar, NSInteger kind);
static void DHGapPokeFromView(UIView *v);   // v1.7-13
static UIView *DHGapCurrentLabel(UIView *set, BOOL write);   // v1.7-14
%hook AWEPlayInteractionSearchAnchorView
- (void)layoutSubviews {
    %orig;
    @try { DHBarClearSearchAnchorNow((UIView *)(id)self); } @catch (NSException *e) { }
    @try { DHPublishBarGapFromBar((UIView *)(id)self, DHBarKindRelated); } @catch (NSException *e) { }
}
// v1.7-13: the bar going away (hidden / faded / removed) re-measures its
// video, so a shift made for it never outlives it
- (void)setHidden:(BOOL)h {
    BOOL was = ((UIView *)(id)self).hidden;
    %orig;
    if (was != h) { @try { DHGapPokeFromView((UIView *)(id)self); } @catch (NSException *e) { } }
}
- (void)setAlpha:(CGFloat)a {
    CGFloat was = ((UIView *)(id)self).alpha;
    %orig;
    if ((was < 0.05) != (a < 0.05)) { @try { DHGapPokeFromView((UIView *)(id)self); } @catch (NSException *e) { } }
}
- (void)willMoveToWindow:(UIWindow *)w {
    if (!w) { @try { DHGapPokeFromView((UIView *)(id)self); } @catch (NSException *e) { } }
    %orig;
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
    UIView *dhRow = (UIView *)(id)self;
    if (dhRow.window) { @try { DHPublishBarGapFromBar(dhRow, DHBarKindOfRow(dhRow)); } @catch (NSException *e) { } }
}
- (void)setHidden:(BOOL)h {
    BOOL was = ((UIView *)(id)self).hidden;
    %orig;
    if (was != h) { @try { DHGapPokeFromView((UIView *)(id)self); } @catch (NSException *e) { } }
}
- (void)setAlpha:(CGFloat)a {
    CGFloat was = ((UIView *)(id)self).alpha;
    %orig;
    if ((was < 0.05) != (a < 0.05)) { @try { DHGapPokeFromView((UIView *)(id)self); } @catch (NSException *e) { } }
}
- (void)willMoveToWindow:(UIWindow *)w {
    if (!w) { @try { DHGapPokeFromView((UIView *)(id)self); } @catch (NSException *e) { } }
    %orig;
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
    if (v.clipsToBounds || [v isKindOfClass:[UITableViewCell class]] || [v isKindOfClass:[UICollectionViewCell class]]) {
        // prefetched neighbour cells sit outside the window; nothing to clear there.
        // v1.7-11 (perf): any clipping view that is fully offscreen can't hold a visible bar
        if (v != win && !CGRectIntersectsRect([v convertRect:v.bounds toView:win], win.bounds)) return;
    }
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

// v1.68 (item 5): when a 相关搜索 / 合集 bar sits under the publish
// line, Douyin leaves a tall gap between them. The left info block
// (the ancestor of the timestamp row that does not contain the bar) is
// moved down so the gap is 6pt. No bar, or a gap already small: our
// offset is removed. Only our own translation is ever touched.
static char kDHBarGapShiftKey;
// v1.69: the bar usually lands after the publish line has laid out, so
// the bar's own layout also triggers this (via the label kept on the
// interaction controller), and the bar it found is used directly.
static char kDHPublishLabelKey;
// v1.7-4: the bar's frame includes a transparent band above its text, so
// the gap is measured to the 相关搜索 / 合集 text itself.
static UIView *DHBarTextView(UIView *v, int depth) {
    if (!v || v.hidden || v.alpha < 0.01 || depth > 9) return nil;
    if ([v isKindOfClass:[UILabel class]]) {
        NSString *t = ((UILabel *)v).text ?: ((UILabel *)v).attributedText.string;
        if ([t containsString:@"相关搜索"] || [t containsString:@"合集"]) return v;
    }
    for (UIView *s in v.subviews) { UIView *r = DHBarTextView(s, depth + 1); if (r) return r; }
    return nil;
}
// v1.7-9: label and bar must belong to the same video. The full-screen
// feed cell is the unit; prefetched neighbour cells (diag: 发布行 y-2024)
// used to overwrite the visible video's label and pair with its bar.
static char kDHBarGapRightKey;
static UIView *DHGapCellOf(UIView *v) {
    UIWindow *w = v.window;
    CGFloat minH = (w ? w.bounds.size.height : UIScreen.mainScreen.bounds.size.height) * 0.6;
    for (UIView *u = v.superview; u; u = u.superview) {
        if (([u isKindOfClass:[UITableViewCell class]] || [u isKindOfClass:[UICollectionViewCell class]]) && u.bounds.size.height >= minH) return u;
    }
    return nil;
}
static BOOL DHGapOnScreen(UIView *v) {
    UIWindow *w = v.window;
    if (!w || v.hidden) return NO;
    CGRect f = [v convertRect:v.bounds toView:w];
    return CGRectGetMidY(f) > 0 && CGRectGetMidY(f) < w.bounds.size.height && CGRectGetMidX(f) > 0 && CGRectGetMidX(f) < w.bounds.size.width;
}
// the right-hand button column (avatar / like / comment / share): moves
// down with the caption block
static char kDHGapRightCacheKey;
static UIView *DHGapRightColumn(UIView *root, UIWindow *win, UIView *block) {
    if (!root) return nil;
    // v1.7-11 (perf): reuse the column found last time for this cell
    UIView *(^cachedBox)(void) = objc_getAssociatedObject(root, &kDHGapRightCacheKey);
    UIView *cached = cachedBox ? cachedBox() : nil;
    if (cached && !cached.hidden && [cached isDescendantOfView:root] && block && ![cached isDescendantOfView:block] && ![block isDescendantOfView:cached]) return cached;
    static Class stackCls = nil;
    if (!stackCls) stackCls = NSClassFromString(@"AWEElementStackView");
    if (!stackCls) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:root];
    NSInteger seen = 0;
    while (q.count && seen < 4000) {
        UIView *v = q.firstObject; [q removeObjectAtIndex:0]; seen++;
        if (v.hidden || v.alpha < 0.01) continue;
        if (v != block && [v isKindOfClass:stackCls] && ![v isDescendantOfView:block] && ![block isDescendantOfView:v]) {
            CGRect f = [v convertRect:v.bounds toView:win];
            if (CGRectGetMinX(f) > win.bounds.size.width * 0.6 && f.size.height > 120) {
                __weak UIView *wv = v;
                UIView *(^box)(void) = ^UIView *{ return wv; };
                objc_setAssociatedObject(root, &kDHGapRightCacheKey, [box copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                return v;
            }
        }
        [q addObjectsFromArray:v.subviews];
    }
    return nil;
}
static void DHGapSetExtra(UIView *v, CGFloat want) {
    if (!v) return;
    CGFloat cur = [objc_getAssociatedObject(v, &kDHBarGapTyKey) doubleValue];
    if (fabs(want - cur) < 1.0) return;
    CGAffineTransform t = v.transform;
    t.ty += want - cur;
    v.transform = t;
    objc_setAssociatedObject(v, &kDHBarGapTyKey, want > 0 ? @(want) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// v1.7-10: 相关搜索 draws its text without a UILabel (window text scan
// found 0), so the row's frame top (a transparent band above the text)
// was used and the gap read too small. Use the top of its visible leaf
// content (icon / text) instead.
static CGFloat DHBarContentTop(UIView *bar, UIWindow *win, int depth) {
    CGFloat best = CGFLOAT_MAX;
    if (!bar || depth > 8) return best;
    CGRect bf = [bar convertRect:bar.bounds toView:win];
    for (UIView *s in bar.subviews) {
        if (s.hidden || s.alpha < 0.01) continue;
        CGRect f = [s convertRect:s.bounds toView:win];
        if (f.size.width < 2 || f.size.height < 2) continue;
        // a full-size background layer is not content
        if (fabs(f.size.width - bf.size.width) < 2 && fabs(f.size.height - bf.size.height) < 2 && s.subviews.count == 0) continue;
        CGFloat t = s.subviews.count ? DHBarContentTop(s, win, depth + 1) : CGRectGetMinY(f);
        if (t == CGFLOAT_MAX && s.subviews.count) t = CGRectGetMinY(f);
        if (t < best) best = t;
    }
    return best;
}
// v1.7-12 (item 1): a bar kept in the tree under a hidden / transparent
// container (videos with no 相关搜索 / 合集) is not a bar: walk up to the
// cell and require every ancestor to be shown, plus some visible content.
static BOOL DHGapBarReallyVisible(UIView *v, UIView *cell, UIWindow *win) {
    if (!v || !win) return NO;
    for (UIView *u = v; u && u != cell && u != win; u = u.superview) {
        if (u.hidden || u.alpha < 0.05 || u.layer.opacity < 0.05) return NO;
    }
    CGRect f = [v convertRect:v.bounds toView:win];
    if (f.size.width < 20 || f.size.height < 8) return NO;
    if (!CGRectIntersectsRect(f, win.bounds)) return NO;
    if ([v isKindOfClass:[UILabel class]]) { NSString *t = ((UILabel *)v).text ?: ((UILabel *)v).attributedText.string; return t.length > 0; }
    return v.subviews.count == 0 || DHBarContentTop(v, win, 0) != CGFLOAT_MAX;
}
// v1.7-12 (item 2): the caption block can hold more lines under the
// publish line (作者声明 etc.); the gap is measured from the lowest
// visible text line of the block, not from the publish label.
static CGFloat DHBlockContentBottom(UIView *v, UIWindow *win, int depth) {
    CGFloat best = -CGFLOAT_MAX;
    if (!v || depth > 10) return best;
    for (UIView *s in v.subviews) {
        if (s.hidden || s.alpha < 0.05) continue;
        CGRect f = [s convertRect:s.bounds toView:win];
        if (f.size.width < 2 || f.size.height < 2) continue;
        CGFloat b;
        // v1.7-14: text lines only (an icon / spacer / gradient pinned low in
        // the block made the gap read 0 and the 相关搜索 video stayed put)
        NSString *t = DHBarTextOf(s);
        if (t.length && f.size.height <= 60) b = CGRectGetMaxY(f);
        else if (s.subviews.count) b = DHBlockContentBottom(s, win, depth + 1);
        else b = -CGFLOAT_MAX;
        if (b > best) best = b;
    }
    return best;
}
// v1.7-14 (normal video moved down): a real 相关搜索 / 合集 row spreads its
// content (icon, text, arrow) across most of the width; an element row
// that only looks like one (empty, or another bottom element) does not.
static void DHBarContentSpanAcc(UIView *v, UIView *cs, CGFloat *lo, CGFloat *hi, int depth) {
    if (depth > 8) return;
    for (UIView *s in v.subviews) {
        if (s.hidden || s.alpha < 0.05) continue;
        CGRect f = [s convertRect:s.bounds toView:cs];
        if (f.size.width < 2 || f.size.height < 2) continue;
        if (s.subviews.count && !DHBarTextOf(s).length) { DHBarContentSpanAcc(s, cs, lo, hi, depth + 1); continue; }
        if (f.size.height > 60) continue;
        *lo = MIN(*lo, CGRectGetMinX(f)); *hi = MAX(*hi, CGRectGetMaxX(f));
    }
}
static CGFloat DHBarContentSpan(UIView *bar, UIView *cs) {
    CGFloat lo = CGFLOAT_MAX, hi = -CGFLOAT_MAX;
    DHBarContentSpanAcc(bar, cs, &lo, &hi, 0);
    return hi > lo ? hi - lo : 0;
}
static void DHTightenPublishBarGapCore(UIView *label, UIView *knownBar) {
    UIWindow *win = label.window;
    if (!win || label.hidden) { dhBarGapProbe = @"发布行不在屏上"; return; }
    UIView *gapCell = DHGapCellOf(label);
    UIViewController *vc = DHCurrentPlayInteractionVC(label);
    UIView *root = gapCell ?: ([vc isKindOfClass:[UIViewController class]] ? vc.view : nil);
    if (!root) {   // v1.7-0: climb to the feed cell instead of giving up
        for (UIView *u = label.superview; u; u = u.superview) {
            root = u;
            if ([u isKindOfClass:[UITableViewCell class]] || [u isKindOfClass:[UICollectionViewCell class]]) break;
        }
    }
    if (!root) { dhBarGapProbe = @"找不到播放页"; return; }
    // v1.7-14: everything is measured in the video's own cell, so a
    // prefetched / mid-swipe video measures the same as a resting one and
    // its shift is in place before it shows (no visible move afterwards)
    UIWindow *cs = gapCell ? (UIWindow *)gapCell : win;
    if (!gapCell && !DHGapOnScreen(label)) return;
    if (DHGapOnScreen(label)) DHGapCurrentLabel(label, YES);
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    NSMutableArray<NSNumber *> *kinds = [NSMutableArray array];
    if (knownBar && knownBar.window == win && !knownBar.hidden && (!gapCell || [knownBar isDescendantOfView:gapCell])) [views addObject:knownBar];
    NSInteger visited = 0;
    if (!views.count) { @try { DHBarSweepFind(root, cs, 0, &visited, views, kinds); } @catch (NSException *e) { return; } }
    // v1.7-1: the bar is often not inside the play VC's view / cell
    // (diag: 候选 0 个), so fall back to the whole window
    // v1.7-11 (perf): with a feed cell, anything outside it is rejected
    // anyway (不在同一视频), so the window-wide sweep is skipped
    if (!views.count && !gapCell) { visited = 0; @try { DHBarSweepFind(win, win, 0, &visited, views, kinds); } @catch (NSException *e) { return; } }
    CGRect labelF = [label convertRect:label.bounds toView:cs];
    CGFloat labelBottom0 = CGRectGetMaxY(labelF);
    UIView *bar = nil;
    CGFloat barTop = 0;
    NSMutableArray *why = [NSMutableArray array];   // v1.7-7 diag
    for (UIView *v0 in views) {
        UIView *v = DHBarTextView(v0, 0) ?: v0;
        CGRect f = [v convertRect:v.bounds toView:cs];
        if (v == v0) {   // v1.7-10: no text label inside, use its content top
            CGFloat ct = DHBarContentTop(v0, cs, 0);
            if (ct != CGFLOAT_MAX && ct > CGRectGetMinY(f) && ct < CGRectGetMaxY(f)) { f.size.height = CGRectGetMaxY(f) - ct; f.origin.y = ct; }
        }
        NSString *tag = [NSString stringWithFormat:@"%@ y%.0f-%.0f x%.0f-%.0f", NSStringFromClass([v class]), CGRectGetMinY(f), CGRectGetMaxY(f), CGRectGetMinX(f), CGRectGetMaxX(f)];
        if (v == label || [label isDescendantOfView:v] || [v isDescendantOfView:label]) { [why addObject:[tag stringByAppendingString:@" 含发布行"]]; continue; }
        if (gapCell && ![v isDescendantOfView:gapCell]) { [why addObject:[tag stringByAppendingString:@" 不在同一视频"]]; continue; }
        if (!DHGapBarReallyVisible(v0, gapCell, cs) || (v != v0 && !DHGapBarReallyVisible(v, gapCell, cs))) { [why addObject:[tag stringByAppendingString:@" 不可见"]]; continue; }
        if (v == v0 && DHBarContentSpan(v0, cs) < cs.bounds.size.width * 0.4) { [why addObject:[tag stringByAppendingString:@" 内容太窄"]]; continue; }
        // a tall container: use its bottom-most text line instead
        if (CGRectGetHeight(f) > 80 && CGRectGetMaxY(f) > labelBottom0) {
            UIView *t = DHBarTextView(v, 0);
            if (t && t != v) { v = t; f = [v convertRect:v.bounds toView:cs]; }
        }
        if (CGRectGetMinY(f) < labelBottom0 - 80) { [why addObject:[tag stringByAppendingString:@" 偏上"]]; continue; }
        if (CGRectGetMinY(f) > labelBottom0 + 200) { [why addObject:[tag stringByAppendingString:@" 偏下"]]; continue; }
        if (CGRectGetMaxX(f) < CGRectGetMinX(labelF) || CGRectGetMinX(f) > CGRectGetMaxX(labelF) + 40) { [why addObject:[tag stringByAppendingString:@" 横向不重叠"]]; continue; }
        if (!bar || CGRectGetMinY(f) < barTop) { bar = v; barTop = CGRectGetMinY(f); }
    }
    // v1.7-6 (item 2): still nothing — look for the 相关搜索/合集 text
    // itself anywhere in the window, just below the caption
    if (!bar) {
        NSMutableArray<UIView *> *stack = [NSMutableArray array];
        if (gapCell) [stack addObject:gapCell];   // v1.7-11 (perf): same video only
        else for (UIWindow *w in UIApplication.sharedApplication.windows) if (!w.hidden) [stack addObject:w];
        NSInteger seen = 0, textHits = 0;
        while (stack.count && seen < 6000) {
            UIView *v = stack.lastObject; [stack removeLastObject]; seen++;
            if (v.hidden || v.alpha < 0.01) continue;
            NSString *t = nil;
            if ([v isKindOfClass:[UILabel class]]) t = ((UILabel *)v).text ?: ((UILabel *)v).attributedText.string;
            else if ([v respondsToSelector:@selector(attributedText)]) { @try { id at = [v valueForKey:@"attributedText"]; if ([at isKindOfClass:[NSAttributedString class]]) t = [at string]; } @catch (NSException *e) {} }
            else if ([v respondsToSelector:@selector(text)]) { @try { id tx = [v valueForKey:@"text"]; if ([tx isKindOfClass:[NSString class]]) t = tx; } @catch (NSException *e) {} }
            if ([t containsString:@"相关搜索"]) textHits++;
            if (t.length && t.length < 60 && ([t containsString:@"相关搜索"] || [t hasPrefix:@"合集"]) && v != label && ![v isDescendantOfView:label] && ![label isDescendantOfView:v] && (!gapCell || [v isDescendantOfView:gapCell])) {
                CGRect f = [v convertRect:v.bounds toView:cs];
                if (CGRectGetMinY(f) >= labelBottom0 - 4 && CGRectGetMinY(f) <= labelBottom0 + 200 && (!bar || CGRectGetMinY(f) < barTop) && DHGapBarReallyVisible(v, gapCell, cs)) { bar = v; barTop = CGRectGetMinY(f); }
                continue;
            }
            [stack addObjectsFromArray:v.subviews];
        }
        [why addObject:[NSString stringWithFormat:@"%@文字扫 %ld 个视图，含“相关搜索” %ld 个", gapCell ? @"本视频" : @"全窗", (long)seen, (long)textHits]];
        if (bar) views = [NSMutableArray arrayWithObject:bar];
    }
    // the block to move: the highest ancestor of the label that does not
    // contain the bar and is no taller than the left info area
    UIView *block = nil;
    if (bar) {
        CGFloat maxH = cs.bounds.size.height * 0.45;
        for (UIView *u = label; u && u != cs; u = u.superview) {
            if ([bar isDescendantOfView:u]) break;
            if ([u isKindOfClass:[UITableViewCell class]] || [u isKindOfClass:[UICollectionViewCell class]] || [u isKindOfClass:[UIScrollView class]]) break;
            if (u.bounds.size.height > maxH) break;
            block = u;
        }
    }
    // undo our shift on any earlier block / right column of this row
    UIView *prev = objc_getAssociatedObject(label, &kDHBarGapShiftKey);
    if (prev && prev != block) DHGapSetExtra(prev, 0);
    UIView *right = block ? DHGapRightColumn(gapCell ?: root, cs, block) : nil;
    UIView *prevRight = objc_getAssociatedObject(label, &kDHBarGapRightKey);
    if (prevRight && prevRight != right) DHGapSetExtra(prevRight, 0);
    if (!block || !bar) {
        DHGapSetExtra(prevRight, 0);
        objc_setAssociatedObject(label, &kDHBarGapShiftKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(label, &kDHBarGapRightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        dhBarGapProbe = [NSString stringWithFormat:@"没对上底部条（候选 %lu 个，%@）发布行 %@ y%.0f-%.0f；%@", (unsigned long)views.count, bar ? @"无可移动的块" : @"都不在发布行下方", NSStringFromClass([label class]), CGRectGetMinY(labelF), labelBottom0, [why componentsJoinedByString:@"；"]];
        return;
    }
    // v1.7-8: the block can already carry a transform (our own ×0.95
    // global scale on AWEElementStackView); our shift rides on top of it
    // and the scale code keeps it (kDHBarGapTyKey).
    CGFloat shift = [objc_getAssociatedObject(block, &kDHBarGapTyKey) doubleValue];
    CGFloat labelBottomRaw = CGRectGetMaxY([label convertRect:label.bounds toView:cs]);
    CGFloat blockBottom = DHBlockContentBottom(block, cs, 0);
    // only lines that sit above the bar count (the bar itself is never in the block)
    if (blockBottom > labelBottomRaw && blockBottom <= labelBottomRaw + 50 && blockBottom < barTop + shift + 2) labelBottomRaw = blockBottom;
    CGFloat labelBottom = labelBottomRaw - shift;
    CGFloat gap = barTop - labelBottom;
    CGFloat want = (gap > 8 && gap < 160) ? MIN(gap - 6, 90) : 0;   // v1.7-4: text-to-text gap 6pt
    want = round(want);   // v1.7-9: whole points, no back-and-forth on sub-point jitter
    DHGapSetExtra(block, want);
    DHGapSetExtra(right, want);   // v1.7-9 (item 1): right column follows
    objc_setAssociatedObject(label, &kDHBarGapShiftKey, want > 0 ? block : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &kDHBarGapRightKey, want > 0 ? right : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dhBarGapProbe = [NSString stringWithFormat:@"原间隙 %.0fpt → 下移 %.0fpt（%@%@；右侧栏%@；条=%@ 顶y%.0f）", gap, want, NSStringFromClass([block class]), block.transform.a != 1 ? @"，叠在缩放上" : @"", right ? @"跟随" : @"没找到", DHBarTextOf(bar) ?: NSStringFromClass([bar class]), barTop];
    {
        static Class anchorCls2 = nil, rowCls2 = nil;
        if (!anchorCls2) anchorCls2 = NSClassFromString(@"AWEPlayInteractionSearchAnchorView");
        if (!rowCls2) rowCls2 = NSClassFromString(@"AWEBaseElementView");
        NSInteger kind = DHBarKindNone;
        for (UIView *u = bar; u && kind == DHBarKindNone; u = u.superview) {
            if (anchorCls2 && [u isKindOfClass:anchorCls2]) kind = DHBarKindRelated;
            else if (rowCls2 && [u isKindOfClass:rowCls2]) kind = DHBarKindOfRow(u);
            else { NSString *t = DHBarTextOf(u); if ([t containsString:@"相关搜索"]) kind = DHBarKindRelated; else if ([t hasPrefix:@"合集"]) kind = DHBarKindCollection; }
            if (u == gapCell) break;
        }
        if (kind == DHBarKindRelated) dhBarGapProbeRelated = dhBarGapProbe;
        else if (kind == DHBarKindCollection) dhBarGapProbeCollection = dhBarGapProbe;
    }
}
static UIView *DHGapCurrentLabel(UIView *set, BOOL write) {
    static __weak UIView *cur = nil;
    if (write) cur = set;
    return cur;
}
// v1.7-15 (diag: 本视频文字扫 1 个视图, 候选 0): Douyin keeps a coming-up
// video's cell hidden / transparent until it shows. Measuring then found
// nothing and cleared the shift, and nothing re-measured once it showed.
// Now a hidden video waits and retries, and only the on-screen video
// writes the diag lines.
static char kDHGapHiddenTriesKey;
static BOOL DHGapChainHidden(UIView *v) {
    for (UIView *u = v; u; u = u.superview) {
        if (u.hidden || u.alpha < 0.05 || u.layer.opacity < 0.05) return YES;
        if ([u isKindOfClass:[UIWindow class]]) break;
    }
    return NO;
}
static void DHSchedulePublishBarGapWithBar(UIView *label, UIView *bar);
static void DHTightenPublishBarGap(UIView *label, UIView *knownBar) {
    if (!label.window) return;
    if (DHGapChainHidden(label)) {
        NSInteger n = [objc_getAssociatedObject(label, &kDHGapHiddenTriesKey) integerValue];
        if (n >= 30) return;
        objc_setAssociatedObject(label, &kDHGapHiddenTriesKey, @(n + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *wl = label, *wb = knownBar;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *l = wl;
            if (l.window) DHSchedulePublishBarGapWithBar(l, wb);
        });
        return;
    }
    objc_setAssociatedObject(label, &kDHGapHiddenTriesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL onScreen = DHGapOnScreen(label);
    NSString *p0 = dhBarGapProbe, *p1 = dhBarGapProbeRelated, *p2 = dhBarGapProbeCollection;
    DHTightenPublishBarGapCore(label, knownBar);
    if (!onScreen) { dhBarGapProbe = p0; dhBarGapProbeRelated = p1; dhBarGapProbeCollection = p2; }
}
static void DHSchedulePublishBarGapWithBar(UIView *label, UIView *bar) {
    if (!label) return;
    static NSHashTable *pending = nil;
    if (!pending) pending = [NSHashTable weakObjectsHashTable];
    // v1.7-9: remember the label on its own feed cell, not on "the current
    // play VC" (a prefetched cell's label used to overwrite the visible one)
    UIView *cell = DHGapCellOf(label);
    UIViewController *vc = cell ? nil : DHCurrentPlayInteractionVC(label);
    if (cell) objc_setAssociatedObject(cell, &kDHPublishLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    else if (vc) objc_setAssociatedObject(vc, &kDHPublishLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!label.window || (!cell && !DHGapOnScreen(label))) return;   // v1.7-14: cells measure offscreen too
    if ([pending containsObject:label]) return;
    [pending addObject:label];
    // v1.7-13 (first-view misjudge): measuring while the feed is still
    // scrolling saw half the video (the bar below the screen edge was
    // "不可见", or a neighbour's view was mid-flight) and nothing measured
    // again once it stopped. Wait until the video has stopped moving.
    __weak UIView *wl = label, *wb = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *l = wl;
        if (!l) return;
        [pending removeObject:l];
        if (l.window) { @try { DHTightenPublishBarGap(l, wb); } @catch (NSException *e) {} }
    });
}
static void DHSchedulePublishBarGap(UIView *label) {
    DHSchedulePublishBarGapWithBar(label, nil);
    // the bar can arrive a moment later; check again then.
    // v1.7-11 (perf): one delayed re-check per label at a time, not one
    // per layout pass
    static NSHashTable *later = nil;
    if (!later) later = [NSHashTable weakObjectsHashTable];
    if (!label || [later containsObject:label]) return;
    [later addObject:label];
    __weak UIView *wl = label;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *l = wl;
        if (!l) return;
        [later removeObject:l];
        DHSchedulePublishBarGapWithBar(l, nil);
    });
}
// v1.7-11 (item 1): the first pass often runs while the video is still a
// prefetched neighbour (skipped as offscreen) or before the bar / our
// ×0.95 scale has settled, and nothing re-ran it until the cell laid out
// again (hence "swipe away and back fixes it"). When a feed video
// becomes the current one, re-measure now and after it settles.
static void DHGapRefreshForController(UIViewController *vc) {
    if (!vc.isViewLoaded || !vc.view.window) return;
    UIView *cell = DHGapCellOf(vc.view);
    UIView *label = objc_getAssociatedObject(cell ?: (id)vc, &kDHPublishLabelKey);
    if (!label && !cell) {   // the play VC may sit above the cell's label holder
        for (UIViewController *p = vc.parentViewController; p && !label; p = p.parentViewController) label = objc_getAssociatedObject(p, &kDHPublishLabelKey);
    }
    if (!label) return;
    // several feed VCs appear for one swipe: one refresh round per label
    static char kDHGapRefreshAtKey;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - [objc_getAssociatedObject(label, &kDHGapRefreshAtKey) doubleValue] < 0.25) return;
    objc_setAssociatedObject(label, &kDHGapRefreshAtKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *wl = label;
    NSArray<NSNumber *> *delays = @[@0.05, @0.3, @0.8, @1.6];   // v1.7-13: + late bars
    for (NSNumber *d in delays) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *l = wl;
            if (l.window) DHSchedulePublishBarGapWithBar(l, nil);
        });
    }
}
static void DHPublishBarGapFromBar(UIView *bar, NSInteger kind) {
    if (!bar.window || kind == DHBarKindNone) return;
    UIView *cell = DHGapCellOf(bar);
    UIViewController *vc = cell ? nil : DHCurrentPlayInteractionVC(bar);
    if (!cell && !vc) return;
    UIView *label = objc_getAssociatedObject(cell ?: (id)vc, &kDHPublishLabelKey);
    if (label.window) DHSchedulePublishBarGapWithBar(label, bar);
}
// v1.7-13: a bar of this video changed visibility: measure it again
// (without the bar, so the sweep decides afresh)
static void DHGapPokeFromView(UIView *v) {
    UIView *cell = DHGapCellOf(v);
    if (!cell) return;
    UIView *label = objc_getAssociatedObject(cell, &kDHPublishLabelKey);
    if (!label.window) return;
    __weak UIView *wl = label;
    dispatch_async(dispatch_get_main_queue(), ^{ UIView *l = wl; if (l.window) DHSchedulePublishBarGapWithBar(l, nil); });
}
// v1.7-13: the 2 s feed tick re-checks the current video, catching a bar
// that came or went without any layout pass
static void DHGapTick(void) {
    UIView *l = DHGapCurrentLabel(nil, NO);
    if (l.window && DHGapOnScreen(l)) DHSchedulePublishBarGapWithBar(l, nil);
}

// v1.62: 2s backup-sweep timer, running only while the feed is in the
// foreground (flag set/cleared from viewDidAppear). Main thread only,
// common run-loop modes so scrolling does not stall it.

static void DHBarTickTimerStop(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHBarTickTimerStop(); }); return; }
    [dhBarTickTimer invalidate];
    dhBarTickTimer = nil;
}

static void DHBarTickTimerEnsure(void) {
    if (dhBarTickTimer) return;
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHBarTickTimerEnsure(); }); return; }
    NSTimer *t = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        if (!dhBarFeedVisible) { DHBarTickTimerStop(); return; }
        DHGapTick();   // v1.7-13
        DHBarSweepRun();
    }];
    dhBarTickTimer = t;
    [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
}

static void DHBarFeedVisibilityChanged(BOOL feedVisible) {
    dhBarFeedVisible = feedVisible;
    if (feedVisible) DHBarTickTimerEnsure();
    else DHBarTickTimerStop();
}

// v1.7-1: share 实况照片 — while armed, (a) log what NSURLSession fetches
// and turn known watermark addresses into clean ones (playwm -> play,
// watermark=1 -> 0), (b) drop the CoreAnimation overlay (the logo layer)
// from any export composition. Douyin's own flow is otherwise untouched.
static NSURLRequest *DHShareLiveRewriteRequest(NSURLRequest *req) {
    if (!DHShareLiveArmed() || !req.URL) return req;
    NSString *u = req.URL.absoluteString;
    if (!dhShareLiveURLLog) dhShareLiveURLLog = [NSMutableArray array];
    NSString *clean = u;
    if ([clean containsString:@"/playwm/"]) clean = [clean stringByReplacingOccurrencesOfString:@"/playwm/" withString:@"/play/"];
    if ([clean containsString:@"watermark=1"]) clean = [clean stringByReplacingOccurrencesOfString:@"watermark=1" withString:@"watermark=0"];
    BOOL changed = ![clean isEqualToString:u];
    if (dhShareLiveURLLog.count < 8) {
        NSString *q = req.URL.query ?: @"";
        NSMutableArray *keys = [NSMutableArray array];
        for (NSString *kv in [q componentsSeparatedByString:@"&"]) { NSString *k = [kv componentsSeparatedByString:@"="].firstObject; if (k.length && keys.count < 10) [keys addObject:k]; }
        [dhShareLiveURLLog addObject:[NSString stringWithFormat:@"%@%@ ?%@%@", req.URL.host ?: @"?", req.URL.path.length > 60 ? [req.URL.path substringToIndex:60] : (req.URL.path ?: @""), [keys componentsJoinedByString:@","], changed ? @"（已改无水印）" : @""]];
    }
    if (!changed) return req;
    NSURL *nu = [NSURL URLWithString:clean];
    if (!nu) return req;
    DHShareLiveHit(@"NSURLSession.水印地址改写");
    NSMutableURLRequest *m = [req mutableCopy];
    m.URL = nu;
    return m;
}
%hook NSURLSession
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(id)completionHandler {
    return %orig(DHShareLiveRewriteRequest(request), completionHandler);
}
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)request completionHandler:(id)completionHandler {
    return %orig(DHShareLiveRewriteRequest(request), completionHandler);
}
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request {
    return %orig(DHShareLiveRewriteRequest(request));
}
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)request {
    return %orig(DHShareLiveRewriteRequest(request));
}
%end
%hook AVAssetExportSession
- (void)exportAsynchronouslyWithCompletionHandler:(void (^)(void))handler {
    if (DHShareLiveArmed()) {
        AVVideoComposition *vc = self.videoComposition;
        if (vc.animationTool) {
            AVMutableVideoComposition *m = [vc mutableCopy];
            m.animationTool = nil;
            self.videoComposition = m;
            DHShareLiveHit(@"AVAssetExportSession.去掉叠加层");
        } else if (vc) {
            DHShareLiveHit(@"AVAssetExportSession.有合成无叠加层");
        } else {
            DHShareLiveHit(@"AVAssetExportSession.无合成");
        }
    }
    %orig;
}
%end

%ctor {
    %init;
    // v1.64: plugin pages get Douyin's card colour on every cell (Douyin's
    // global cell appearance made them transparent on the grey page).
    {
        NSArray *dhPageClasses = @[[DHSettingsViewController class], [DHSettingsMainViewController class], [DHAboutViewController class],
            [DHMediaSaveSettingsViewController class], [DHShareMenuSettingsViewController class], [DHCommentSettingsViewController class],
            [DHChannelSettingsViewController class], [DHWorkMenuSettingsViewController class], [DHCommentMenuSettingsViewController class],
            [DHGestureActionPickerViewController class], [DHDiagnosisViewController class]];
        for (Class c in dhPageClasses) {
            [[UITableViewCell appearanceWhenContainedInInstancesOfClasses:@[c]] setBackgroundColor:DHSettingsCardColor()];
            // v1.65: glass-sheet restyle hooks (only added where the page
            // does not implement them itself; subclasses inherit).
            class_addMethod(c, @selector(tableView:willDisplayCell:forRowAtIndexPath:), (IMP)DHGlassWillDisplayCell, "v@:@@@");
            class_addMethod(c, @selector(tableView:willDisplayHeaderView:forSection:), (IMP)DHGlassWillDisplayHeader, "v@:@@q");
            class_addMethod(c, @selector(tableView:willDisplayFooterView:forSection:), (IMP)DHGlassWillDisplayFooter, "v@:@@q");
        }
    }
    dhStartupTime = [[NSDate date] timeIntervalSince1970];
    NSLog(@"[DouyinHelper] loaded v%@", DH_PLUGIN_VERSION);
    DHNoteLastAction(@"启动 App");
    DHApplyAppearanceTheme();
    DHClearNowPlayingIfBlocked();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallDiagButton();
        DHNoteLastAction(@"启动完成 2秒");
    });
    // v1.27: safe mode deleted — the hook groups below are always
    // initialised (the launch-crash culprit was the fullscreen
    // four switches, deleted in v1.26).
    %init(DHG20);
    %init(DHG21);
    %init(DHG22);
    // v1.59: DPlayer speed path, only when the class + method exist.
    @try {
        Class dsCls = NSClassFromString(@"AWEDSpeedCoreContainer");
        if (dsCls && class_getInstanceMethod(dsCls, @selector(handleFastSpeed:))) {
            %init(DHDSpeed);
            dhDSpeedInstallProbe = @"已安装";
        } else {
            dhDSpeedInstallProbe = dsCls ? @"类在·方法未找到" : @"类未找到";
        }
    } @catch (NSException *e) { dhDSpeedInstallProbe = @"安装异常"; }
    // v1.33 (badge): DHG26/DHG29/DHG30/DHG31 deleted — no
    // read-point / getter / presenter / tab-probe init any more.
    // v1.34 (badge): read-receipt probe DHG32 — record-only hooks
    // on every candidate send path (methods binary-verified in
    // 41.4.0; theos skips any hook whose class/method is missing).
    @try {
        NSArray *probeClasses = @[@"TIMXMarkReadSendToServerManager", @"AWEIMNewMessageDataController", @"IESIMMessageDataManager", @"BDECPigeonConversationManager", @"BDECPigeonClient"];
        NSMutableArray *probeMissing = [NSMutableArray array];
        for (NSString *cn in probeClasses) {
            if (!NSClassFromString(cn)) [probeMissing addObject:cn];
        }
        dhReadProbeInstall = [NSString stringWithFormat:@"探查hook=%@%@", probeMissing.count ? @"部分安装" : @"已安装", probeMissing.count ? [@" 未找到:" stringByAppendingString:[probeMissing componentsJoinedByString:@","]] : @""];
        %init(DHG32);
    } @catch (NSException *e) { dhReadProbeInstall = @"安装异常"; }
    // v1.28 (item 7): comment long-press share panel (user plan §2).
    // v1.30 (item b): record whether the classes were found and
    // %init actually ran — the v1.28 report's "layout 0" must be
    // provable as "hook installed, overlay never appeared" vs
    // "hook never installed".
    @try {
        Class addTextCls = NSClassFromString(@"AWEIMShareImpl.ShareAdditionTextView");
        BOOL addTextInstalled = NO;
        if (addTextCls) {
            dhShareAddTextOverlayClassName = [NSStringFromClass(addTextCls) copy];
            %init(DHShareAddText, DHShareAdditionTextView = addTextCls);
            addTextInstalled = YES;
        }
        Class sectionCls = NSClassFromString(@"AWEIMShareImpl.ShareCommentHorizontalSectionController");
        BOOL sectionInstalled = NO;
        if (sectionCls
            && class_getInstanceMethod(sectionCls, @selector(createAdditionTextAndAppendToViewHierarchyWithShareContactList:))
            && class_getInstanceMethod(sectionCls, @selector(shareContactList:stateDidChangeFromState:toState:))) {
            %init(DHShareSection, DHShareCommentSection = sectionCls);
            sectionInstalled = YES;
        }
        dhShareAddTextInstallProbe = [NSString stringWithFormat:@"输入区hook=%@ 选区hook=%@", addTextInstalled ? @"已安装" : @"类未找到", sectionInstalled ? @"已安装" : @"类/方法未找到"];
    } @catch (NSException *e) { }
    // v1.30 (item a): capture the live comment element by hooking
    // its lifecycle (viewController_willDisplay /
    // activateInfoWithData:).
    @try {
        Class cmtElCls = NSClassFromString(@"AWEPlayInteractionCommentElement");
        if (cmtElCls && class_getInstanceMethod(cmtElCls, @selector(viewController_willDisplay)) && class_getInstanceMethod(cmtElCls, @selector(activateInfoWithData:))) {
            %init(DHCommentElementCapture);
            dhCapturedCommentElementProbe = @"钩子安装：已安装（待捕获）";
        } else {
            dhCapturedCommentElementProbe = @"钩子安装：类/方法未找到";
        }
    } @catch (NSException *e) { }
    // NOTE: Logos forbids a second %init of the same group (compile
    // error "re-%init"), so there is no late re-%init here. Classes
    // whose framework loads after the tweak are covered instead by
    // the UIViewController viewDidAppear fallback hook above, which
    // dispatches by runtime class name.
}
