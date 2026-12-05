#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreMedia/CoreMedia.h>
#import <objc/runtime.h>
#import <objc/message.h>

// DouyinHelper v1.25 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
// v1.25 changes (6 items, on top of the v1.24 bisection):
// (1) Fullscreen: the four switches are deleted (master + 3 subs +
//     v1.22 master/slave linkage + v1.23 tab-bar-extras experiment +
//     v1.20 table-stretch experiment) and replaced by DYKiller's single
//     "视频全屏" switch (DKVideoFullscreen semantics, default OFF);
//     tab-bar transparency is the 4-ivar fade only (the v1.22
//     appearance/glassEffect/filler clear is deleted).
// (2) Gesture open-comment refactored: simulated tap first,
//     performCommentAction last with a freshness check; verification
//     no longer counts fallback ids as "一致"; 1s triple check
//     (panel id / list fingerprint / current video id).
// (3) Badge: conversation id now read via cellViewModel.chat
//     (sessionId/peerUser.uid/conversationID) + render-point
//     suppression in AWEIMChatListHintProviderUnreadCountComponent.
// (4) Comment top black cover is hidden when the panel opens.
// (5) Comment-open crash guards: delayed callbacks check the panel
//     is still in a window; no reload/reopen of a closed panel.
// (6) Long-press speed: edge strips no longer depend on the v1.24
//     bisection group (its fallback silently restored the v1.18
//     central rect); the gesture hook is instrumented per press.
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
// 默认展开, 发布样式, 自定义蓝色符号 (AI《》/私信【】/链接{}/播放<>/对话
// 「」/纯蓝色 — local display rendering only; DY778's publish-side
// wire format is NOT in its open-source repo, see V116_CHECK.md).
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
// 评论排序开关/正文展开开关/变身小丑开关/顶部频道开关/底栏开关;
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
// (3) DY778 comment settings (like/dislike confirm) copied;
// appearance (theme + accent structure) copied; clown mode is
// our own design (DY778/DYYY have no clown feature, no count
// limit exists anywhere to remove).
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
static BOOL DHSaveAlbumEnabled(void);
static BOOL DHSaveCommentImageEnabled(void);
static BOOL DHSaveCommentStickerEnabled(void);
static BOOL DHSaveChatStickerEnabled(void);
static void DHLogHookClasses(NSString *when);
static void DHFindViewsOfClass(UIView *root, Class cls, NSMutableArray *out);
static NSString *DHDiagnosisReport(void);
static void DHInstallDiagButton(void);
static void DHShowDiagnosis(void);
// v1.19 forward declarations (defined later, called from earlier code).
static void DHDiagButtonRefresh(void);
static void DHVerifyCommentPanelAweme(NSString *source);
static void DHVerifyCommentPanelTriple(NSString *source);
static NSString *DHCommentListFingerprint(void);
static void DHSaveAnimatedSticker(UIView *view);
static void DHSaveHeifSticker(UIView *view);
static void DHDownloadAndShareCommentAudio(NSString *audioContent, NSString *userName, NSNumber *createTime);
static void DHProfileTopBarRefresh(void);
static void DHProfileHeaderRefresh(void);
static void DHProfileNameAreaRefresh(void);
static void DHProfileTabsRefresh(void);
static BOOL DHProfileTabsForceRefreshEnabled(void);
static NSString *DHProfileCleanStatusReport(void);
static void DHFullscreenTableRestore(void);
static void DHFeedCardRestore(void);
static void DHPageChromeVisualRestore(void);
static void DHFullscreenRefreshPurePages(void);
static NSString *DHFeedCardStats(void);
static void DHImmersionSetNeedsUpdate(void);
static UIView *DHFeedTableForView(UIView *view);
static BOOL DHTableViewOf(UIView *view, UITableView **out);
static BOOL DHFeedTableAdjustFrame(UITableView *table);
static void DHFeedTableLayoutSync(UITableView *table);
static BOOL DHPrepareDetailTable(id controller);
static CGFloat DHDetailRowHeight(id controller, CGFloat nativeHeight);
static void DHPureProgressLayout(UIView *container);
static NSHashTable *DHPureProgressViews(void);
static void DHPurePageSync(id page);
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
static void DHSaveStickerFramesExpectAnimated(UIImage *image, BOOL expectAnimated);
static void DHSaveImageDataToPhotos(NSData *data, NSString *format, NSString *sourceLabel, void (^completion)(BOOL success));
static void DHDownloadStickerOriginalFile(NSURL *url, UIImage *fallbackImage);
static NSString *DHFileFormatForData(NSData *data);
static BOOL DHPanelShowing(void);
static void DHRecordGestureEvent(NSString *event);
static void DHShowSortPanelFromButton(UIButton *sender);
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
static BOOL DHTrySaveImageDataTranscoded(NSData *data, NSString *format, NSString **decodeNoteOut, void (^completion)(BOOL success, NSString *reason));
static NSString *DHStickerModelURLString(id comment, NSString **sourceOut);
// v1.12 forward declarations.
static NSString *DHHexHeadString(NSData *data);
// v1.15 forward declarations.
static void DHSortEnsureSessionForVM(id vm);
static NSString *DHCommentPanelAwemeID(void);
static void DHOpenCommentChain(id aweme, UIView *interactionView, id sourceObj);
static UIViewController *DHFindCommentContainerVC(void);
static void DHForceReloadCommentPanel(void);
static void DHReloadVisibleSettingsTable(void);
static void DHSaveGIFDataToPhotosVerified(NSData *gifData, NSString *detailPrefix, void (^completion)(BOOL success, BOOL verifiedGIF, NSString *detail));
static void DHPrivacySweepMessageList(UIView *root, BOOL recordProbe);
static NSArray<NSString *> *DHPrivacyIDsFromChat(id chat);
static BOOL DHPrivacyHintShouldSuppress(id cellContext);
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
static void DHProbeCommentTopBlackBlock(void);
static void DHHUDStatusBarCoverSync(id interactionVC);
static void DHHUDStatusBarCoverRestore(id interactionVC);
static void DHCommentBlackCoverRestore(void);
static void DHFullscreenRefreshAll(void);
static void DHDurationRefreshAll(void);
// v1.18 (item 3): fullscreen backdrop / transparency helpers.
static void DHFullscreenTabBarBackdropSync(id bar);
static void DHFullscreenProbeTabBar(id bar, BOOL applied);
static NSUserDefaults *DHDefaults(void);
static void DHNoteLastAction(NSString *desc);
static void DHFullscreenSpeedSync(UIView *view);
static void DHFullscreenPureSync(UIView *box);
static void DHFullscreenRefreshOverlays(void);
static void DHAdjustClearBackground(UIView *view, BOOL clear);
static void DHShareMenuHideRowsInView(UIView *root);
// v1.18 (item 12): privacy.
static BOOL DHPrivacyShouldBlockProfileRecordURLString(NSString *urlString);
static void DHPrivacyNoteVisitBlocked(NSString *source);
static void DHPrivacyNoteReadBlocked(NSString *source);
static BOOL DHPrivacyIsBlockObject(id object);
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
static UIImage *DHClownImage(void);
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
static void DHRefreshPublishInfo(void);
static void DHUpdateDurationLabel(id container, double time, double duration);
static BOOL DHFullscreenEnabled(void);
// v1.24 bisection switches.
static BOOL DHV124MasterEnabled(void);
static BOOL DHV124FullscreenEnabled(void);
static BOOL DHV124ProfileEnabled(void);
static BOOL DHV124CommentOpenEnabled(void);
static BOOL DHV124SortPanelEnabled(void);
static BOOL DHV124StickerSaveEnabled(void);
static BOOL DHV124BadgeEnabled(void);
static BOOL DHV124TabBarEnabled(void);
static void DHV124NoteInitStep(NSString *step);
static BOOL DHShowDurationEnabled(void);
static BOOL DHShowPublishTimeEnabled(void);
static BOOL DHShowPublishRegionEnabled(void);
static BOOL DHCommentExpandEnabled(void);
static BOOL DHBlueSymbolEnabled(NSInteger idx);
static NSString *DHCommentSettingsStatusText(void);
static void DHCommentModelDidSetExpanded(id model, BOOL expanded);
// v1.14 forward declarations.
static void DHResetCommentSortCache(void);
static void DHRecordCommentPanelOpenedProbe(void);
static BOOL DHOpenCommentBySimulatedTap(UIView *interactionView, id aweme);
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
static NSString *const kDHSortModeLikes = @"likes";
static NSString *const kDHSortModeImage = @"image";
static NSString *const kDHSortModeEmoji = @"emoji";
static NSString *const kDHSortModeVoice = @"voice";
// v1.16 (DY778 评论设置): blue-symbol marker pairs, index-aligned with
// DHBlueSymbolNames. Index 5 ("纯蓝色") has no markers: when it is
// on, a comment carrying any enabled marker renders fully blue.
static NSArray<NSArray<NSString *> *> *DHBlueSymbolMarkers(void) {
    static NSArray *m = nil;
    if (!m) m = @[@[@"《", @"》"], @[@"【", @"】"], @[@"{", @"}"], @[@"<", @">"], @[@"「", @"」"], @[@"", @""]];
    return m;
}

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
static NSString *dhSortFewToastKey = nil;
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
static BOOL dhCommentPanelVisible = NO;
// v1.5: share probe (every scan attempt) + factory/container counters.
static NSInteger dhShareScanAttempts = 0;
static NSInteger dhShareFactoryCount = 0;
static NSString *dhShareFactoryVCName = nil;
static NSString *dhShareContentVCName = nil;
static NSString *dhShareParentChain = nil;
static NSString *dhShareLastTrigger = nil;
static NSInteger dhShareContactLayoutCount = 0;
static NSInteger dhShareContainerAppearCount = 0;
static NSInteger dhShareContainerLayoutCount = 0;
static BOOL dhShareTickArmed = NO;
static NSInteger dhShareTickCount = 0;
static NSInteger dhShareTickMisses = 0;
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
        [DHDefaults() synchronize];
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
// v1.14 (3): whether the "面板打开时读到N条" tail of
// dhCommentOpenProbe has been refreshed with the loaded list for
// the current panel open (reset by DHResetCommentSortCache).
static BOOL dhCommentOpenProbeCounted = NO;
static NSString *dhStickerProbe = nil;
static NSString *dhImageSaveProbe = nil;
static NSString *dhLastDownloadAwemeID = nil;
static NSString *dhPreviewSaveProbe = nil;
static NSString *dhLivePhotoProbe = nil;
static NSString *dhCommentShowProbe = nil;
// v1.6 fix: these two probes were defined after DHDiagnosisReport
// (which uses them), so the compiler saw them as undeclared.
// They live here now, with their only definition.
static NSString *dhSortPanelProbe = nil;
static NSString *dhAwemeSourceProbe = nil;
// v1.9: download resolve probe (awemeId/author/type/URL counts) and
// the sticker-bubble companion-button probe.
static NSString *dhDownloadResolveProbe = nil;
static NSString *dhStickerBubbleProbe = nil;
// v1.16: comment text features (DY778 正文展开 + 蓝字).
static NSMutableSet<NSString *> *dhManualCollapsedCommentIDs = nil;
static NSMutableSet<NSString *> *dhExpandedCommentIDs = nil;
static BOOL dhSettingExpandFromPlugin = NO;
static NSInteger dhBlueColoredCount = 0;
static NSString *dhCommentSettingsProbe = nil;
// v1.17: item-3 probes + fullscreen cache.
static NSString *dhTopChannelProbe = nil;
static NSString *dhFullscreenProbe = nil;
static NSString *dhPublishInfoProbe = nil;
static NSString *dhDurationProbe = nil;
static NSInteger dhFullscreenAdjustedCount = 0;
static NSInteger dhPublishInfoAppliedCount = 0;
static NSInteger dhDurationAppliedCount = 0;
static BOOL dhFullscreenOnCached = NO;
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
static NSInteger dhFullscreenMergeSeen = 0;
static NSInteger dhFullscreenTargetComputed = 0;
static NSString *dhSortSessionProbe = nil;
static NSInteger dhSortWriteSkippedNoOp = 0;
static NSString *dhCommentPanelOpenedAwemeId = nil;
// v1.17 (item 2): open-comment verification chain state.
static NSString *dhCommentOpenVerifyProbe = nil;
// v1.18: item-1 black-block probe + open latency; item-3 fullscreen
// sub-option counters; item-4 duration style probe; item-7 dedup;
// item-10 share-menu rows.
static NSString *dhCommentBlackBlockProbe = nil;
static NSInteger dhBlackBlockHiddenCount = 0;
static NSTimeInterval dhCommentOpenTriggerAt = 0;
static double dhCommentOpenLatencyMs = -1;
static NSInteger dhFullscreenPinWillDisplayCount = 0;
static NSInteger dhFullscreenBackdropAppliedCount = 0;
static NSInteger dhFullscreenTransparentAppliedCount = 0;
static NSInteger dhDurationInlineFallbackCount = 0;
static NSInteger dhDurationLiftCount = 0;
static NSString *dhDurationInlineProbe = nil;
static NSInteger dhShareMenuGenerateCalls = 0;
static NSInteger dhShareMenuFilteredOut = 0;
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
// v1.19 (item 1): local badge clear — sessions whose badge was
// cleared locally after entering the chat (display only, no read
// receipt sent). Persisted in NSUserDefaults, capped at 200.
static NSInteger dhPrivacyLocalBadgeClearedCount = 0;
static NSInteger dhPrivacyLocalBadgeHiddenCount = 0;
static NSString *dhPrivacyLocalBadgeProbe = nil;
static NSString *dhPrivacyBadgeScanProbe = nil;
static NSTimeInterval dhPrivacyBadgeLastSweepAt = 0;
// v1.25 (item 3): render-point suppression count + the id-source key
// that actually worked (the sweep's sample was "未取到" for 0/8).
static NSInteger dhPrivacyHintSuppressedCount = 0;
static NSString *dhPrivacyBadgeIDSourceProbe = nil;
// v1.19 (item 3): comment-panel aweme verification.
static NSInteger dhCommentVerifyCount = 0;
static NSInteger dhCommentVerifyMismatchCount = 0;
static NSString *dhCommentVerifyProbe = nil;
// v1.25 (item 2): triple-check state — panel id / list fingerprint /
// current video id. via records which source each id came from;
// a fallback source is "未判定", never "一致".
static NSString *dhCommentPanelAwemeVia = nil;
static NSString *dhCommentTripleProbe = nil;
static NSString *dhCommentOpenEntryProbe = nil;
static NSString *dhCommentOpenEntryOverride = nil;
static NSString *dhCommentCallbackProbe = nil;
static BOOL dhCommentTriplePending = NO;
static NSString *dhCommentOpenLastReloadAid = nil;
static NSString *dhSortInstallProbe = nil;
// v1.19 (item 6): DYYY-style sticker save + comment audio save.
static NSString *dhStickerSaveEntryProbe = nil;
static NSInteger dhCommentAudioSavedCount = 0;
// v1.19 (item 7): DYKiller fullscreen port counters (the v1.17/v1.18
// window-walk "renail" is deleted — diagnosis showed 0 adjustments).
static NSInteger dhFullscreenPinLayoutCount = 0;
static NSInteger dhFullscreenTableStretchedCount = 0;
static NSInteger dhFullscreenHUDPinCount = 0;
static NSInteger dhFullscreenDetailPrepareCount = 0;
static NSInteger dhFullscreenDetailRowCount = 0;
static NSInteger dhFullscreenTabBarBgClearedCount = 0;
static NSString *dhFullscreenTabBarProbe = nil;
static NSInteger dhFullscreenFeedCardFitCount = 0;
static NSInteger dhFullscreenPurePageCount = 0;
static NSInteger dhFullscreenImmersionCount = 0;
static NSString *dhFeedCardProbe = nil;
// v1.19 (item 8): long-press speed edge strips.
static NSInteger dhSpeedEdgeTriggeredCount = 0;
static NSInteger dhSpeedEdgeIgnoredCount = 0;
// v1.25 (item 6): gesture-hook instrumentation — that hook recorded
// nothing before, so "never called" and "suppressed" looked identical.
static NSInteger dhSpeedGestureCalls = 0;
static NSInteger dhSpeedGestureSuppressedCount = 0;
static NSString *dhSpeedGestureProbe = nil;
static NSString *dhSpeedPanelProbe = nil;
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
static NSInteger dhProfileSectionDropped = 0;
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
static UIButton *dhSortPanelMask = nil;
static UIView *dhSortPanelTriangle = nil;
static __weak UIViewController *dhSortSheetVC = nil;
static NSMutableArray<NSString *> *dhDownloadProbeLines = nil;
static __weak id dhMediaFeedVC = nil;
static __weak id dhMediaFeedCellVC = nil;
static __weak UIView *dhTargetStickerView = nil;
static id dhLastStickerComment = nil;
static NSInteger dhCurrentImageIndexSeen = -1;
static NSInteger dhPreviewSaveCount = 0;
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
// v1.15: clown mode (DY778 has no clown feature — designed here).
static BOOL dhClownOn;
static NSUInteger dhClownReplaceCount;
static __weak id dhInteractor = nil;
static BOOL dhMuted = NO;
static char kDHShareFramesKey;
static const NSInteger kDHSortButtonTag = 987001;

// ---------- NSUserDefaults ----------
static NSUserDefaults *DHDefaults(void) {
    return [NSUserDefaults standardUserDefaults];
}

static BOOL DHCommentSortEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentSortEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentSortEnabled"];
}

static BOOL DHShareHideEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperHideCreateGroup"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperHideCreateGroup"];
}

// v1.5: new save switches (all default on) + gesture haptics (default on).
static BOOL DHSaveAlbumEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveAlbumEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveAlbumEnabled"];
}

static BOOL DHSaveCommentImageEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveCommentImageEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveCommentImageEnabled"];
}

static BOOL DHSaveCommentStickerEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveCommentStickerEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveCommentStickerEnabled"];
}

static BOOL DHSaveChatStickerEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperSaveChatStickerEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperSaveChatStickerEnabled"];
}

static BOOL DHGestureHapticsEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperGestureHapticsEnabled"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperGestureHapticsEnabled"];
}

// ---------- v1.15 defaults ----------
// DY778 comment settings (B1/B2): like/dislike confirm, default OFF
// (DY778's own default). Clown is our own design (DY778 has none).
static BOOL DHCommentLikeConfirmEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentLikeConfirm"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentLikeConfirm"];
}
static BOOL DHCommentDislikeConfirmEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentDislikeConfirm"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentDislikeConfirm"];
}
static BOOL DHClownEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperClownEnabled"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperClownEnabled"];
}
// DY778 appearance (D1/D2): theme system/light/dark + accent colour.
// Defaults stay DouyinHelper blue — DY778's #55CDB9 is its own brand.
static NSString *DHAppearanceTheme(void) {
    NSString *t = [DHDefaults() stringForKey:@"DouyinHelperAppearanceTheme"];
    return t.length ? t : @"system";
}
static NSString *DHAccentColorName(void) {
    NSString *n = [DHDefaults() stringForKey:@"DouyinHelperAccentColor"];
    return n.length ? n : @"blue";
}
// DYKiller feature switches (all default OFF except the two native
// watermark removals, which only remove a watermark the user already
// asked to remove everywhere else in this plugin).
static BOOL DHBlockSideBarSwipeEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperBlockSideBarSwipe"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperBlockSideBarSwipe"];
}
static BOOL DHProgressAlwaysVisibleEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperProgressAlwaysVisible"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperProgressAlwaysVisible"];
}
static BOOL DHProgressPlayedOnlyEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperProgressPlayedOnly"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperProgressPlayedOnly"];
}
static BOOL DHBlockNowPlayingEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperBlockNowPlaying"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperBlockNowPlaying"];
}
static BOOL DHLongPressCopyNicknameEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperLongPressCopyNickname"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperLongPressCopyNickname"];
}
static BOOL DHLongPressCopyDescriptionEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperLongPressCopyDescription"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperLongPressCopyDescription"];
}
static BOOL DHCommentCopyWithoutNameEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentCopyWithoutName"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentCopyWithoutName"];
}
static BOOL DHVideoAudioMixEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperVideoAudioMix"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperVideoAudioMix"];
}
static BOOL DHCommentImageNoWatermarkEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentImageNoWatermark"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentImageNoWatermark"];
}
static BOOL DHCommentLiveNoWatermarkEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentLiveNoWatermark"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentLiveNoWatermark"];
}
// ---------- v1.16 defaults (DY778 comment settings + DYKiller item 3) ----------
// DY778's own defaults: sort OFF, expand OFF, blue symbols OFF, publish
// style default text. DYKiller item-3 switches: all default OFF.
static BOOL DHCommentExpandEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperCommentExpandEnabled"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperCommentExpandEnabled"];
}
static BOOL DHBlueSymbolEnabled(NSInteger idx) {
    if (idx < 0 || idx > 5) return NO;
    NSString *key = [NSString stringWithFormat:@"DouyinHelperBlueSymbol%ld", (long)idx];
    if ([DHDefaults() objectForKey:key] == nil) return NO;
    return [DHDefaults() boolForKey:key];
}
static NSString *DHPublishStyle(void) {
    NSString *s = [DHDefaults() stringForKey:@"DouyinHelperCommentPublishStyle"];
    return s.length ? s : @"default";
}
static NSString *DHPublishStyleDisplayName(NSString *style) {
    if ([style isEqualToString:@"ai"]) return @"AI 蓝字《》";
    if ([style isEqualToString:@"dm"]) return @"私信蓝字【】";
    if ([style isEqualToString:@"link"]) return @"链接蓝字{}";
    if ([style isEqualToString:@"play"]) return @"播放蓝字<>";
    if ([style isEqualToString:@"chat"]) return @"对话蓝字「」";
    if ([style isEqualToString:@"pure"]) return @"纯蓝色";
    return @"默认文字";
}
static BOOL DHFullscreenEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperVideoFullscreen"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperVideoFullscreen"];
}
// ---------- v1.18 defaults (options for copied features) ----------
// Duration style (DYKiller DKProgressTimeStyle): 0 off, 1 inline
// (both ends), 2 trailing-above, 3 trailing-below, 4 split-above,
// 5 split-below. Migration: a v1.16/v1.17 ON switch becomes style 1.
static NSInteger DHDurationStyle(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperShowVideoDurationStyle"] == nil) {
        if ([DHDefaults() objectForKey:@"DouyinHelperShowVideoDuration"] != nil &&
            [DHDefaults() boolForKey:@"DouyinHelperShowVideoDuration"]) return 1;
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
// v1.24: bisection safe mode. v1.18 is the last version that launched
// cleanly; every hook/helper added in v1.19+ is gated by these switches
// so the launch crash can be bisected one group at a time. Master OFF
// (default) = only v1.18-verified code paths run. Group switches take
// effect only after fully quitting and reopening Douyin (%init at load).
static NSMutableString *dhV124InitSteps;
static void DHV124NoteInitStep(NSString *step) {
    if (!dhV124InitSteps) dhV124InitSteps = [NSMutableString string];
    [dhV124InitSteps appendFormat:@"%@; ", step];
}
static BOOL DHV124MasterEnabled(void) {
    return [DHDefaults() boolForKey:@"DouyinHelperV124NewFeaturesEnabled"];
}
static BOOL DHV124FullscreenEnabled(void) {
    return DHV124MasterEnabled() && [DHDefaults() boolForKey:@"DouyinHelperV124GroupFullscreen"];
}
static BOOL DHV124ProfileEnabled(void) {
    return DHV124MasterEnabled() && [DHDefaults() boolForKey:@"DouyinHelperV124GroupProfile"];
}
static BOOL DHV124CommentOpenEnabled(void) {
    return DHV124MasterEnabled() && [DHDefaults() boolForKey:@"DouyinHelperV124GroupCommentOpen"];
}
static BOOL DHV124SortPanelEnabled(void) {
    return DHV124MasterEnabled() && [DHDefaults() boolForKey:@"DouyinHelperV124GroupSortPanel"];
}
static BOOL DHV124StickerSaveEnabled(void) {
    return DHV124MasterEnabled() && [DHDefaults() boolForKey:@"DouyinHelperV124GroupStickerSave"];
}
static BOOL DHV124BadgeEnabled(void) {
    return DHV124MasterEnabled() && [DHDefaults() boolForKey:@"DouyinHelperV124GroupBadge"];
}
static BOOL DHV124TabBarEnabled(void) {
    return DHV124MasterEnabled() && [DHDefaults() boolForKey:@"DouyinHelperV124GroupTabBar"];
}
// v1.18 (item 12): privacy. Both default OFF - the user must opt in.
// Verified on 41.4.0: /aweme/v1/profile/record exists in AwemeCore,
// as do AWEProfileUserDetailComponent reportUserDetailVisitIfNeeded:
// and AWEProfileRecordHelper postProfileRecordWithParams:/WithKey:.
// Read receipts: AWEIMNewMessageDataController markConversationRead
// and IESIMMessageDataManager markMessageRead are the app/SDK
// entries (TIMXPBNMarkMessageReadRequestBody confirms the server
// report); BDECPigeonConversationManager covers shop/CS chats.
// /aweme/v1/im/read_once/* is view-once, NOT normal chat - excluded.
static BOOL DHBlockProfileVisitEnabled(void) {
    return [DHDefaults() boolForKey:@"DouyinHelperBlockProfileVisit"];
}
static BOOL DHBlockChatReadReceiptEnabled(void) {
    return [DHDefaults() boolForKey:@"DouyinHelperBlockChatReadReceipt"];
}
// v1.19 (item 5): diagnosis floating button, default OFF — the
// report itself is always reachable from the settings page.
static BOOL DHShowDiagButtonEnabled(void) {
    return [DHDefaults() boolForKey:@"DouyinHelperShowDiagButton"];
}
// v1.19 (item 8): long-press speed edge-strip width in points
// (each side). Default 40pt; 0 disables edge speed entirely.
// Stored as a number; clamped to [0, 150].
static CGFloat DHSpeedEdgeWidth(void) {
    id v = [DHDefaults() objectForKey:@"DouyinHelperSpeedEdgeWidth"];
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
    if ([DHDefaults() objectForKey:@"DouyinHelperShowPublishTime"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperShowPublishTime"];
}
static BOOL DHShowPublishRegionEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperShowPublishRegion"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperShowPublishRegion"];
}
static BOOL DHChannelHidden(NSString *channelID) {
    if (!channelID.length) return NO;
    return [DHDefaults() boolForKey:[@"DouyinHelperHideTopChannel." stringByAppendingString:channelID]];
}
static BOOL DHWorkMenuHidden(NSString *itemID) {
    if (!itemID.length) return NO;
    return [DHDefaults() boolForKey:[@"DouyinHelperHideWorkMenu." stringByAppendingString:itemID]];
}
static BOOL DHCommentMenuHidden(NSString *itemID) {
    if (!itemID.length) return NO;
    return [DHDefaults() boolForKey:[@"DouyinHelperHideCommentMenu." stringByAppendingString:itemID]];
}
// v1.22 (item 4): hidden counts for the unified hide-switch diagnosis.
static NSInteger DHShareMenuHiddenCount(void) {
    NSInteger n = 0;
    for (NSDictionary *item in DHShareMenuCatalog()) {
        if ([DHDefaults() boolForKey:DHShareMenuHideKey(item[@"id"])]) n++;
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
    if ([DHDefaults() objectForKey:@"DouyinHelperMediaSaveFeedVideo"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperMediaSaveFeedVideo"];
}
static BOOL DHMediaSaveFeedCurrentImageEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperMediaSaveFeedCurrentImage"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperMediaSaveFeedCurrentImage"];
}
static BOOL DHMediaSaveFeedAllImagesEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperMediaSaveFeedAllImages"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperMediaSaveFeedAllImages"];
}
static BOOL DHMediaSaveFeedCoverEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperMediaSaveFeedCover"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperMediaSaveFeedCover"];
}
static BOOL DHMediaSaveFeedMusicEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperMediaSaveFeedMusic"] == nil) return NO;
    return [DHDefaults() boolForKey:@"DouyinHelperMediaSaveFeedMusic"];
}
static BOOL DHMediaSaveHapticEnabled(void) {
    if ([DHDefaults() objectForKey:@"DouyinHelperMediaSaveHaptic"] == nil) return YES;
    return [DHDefaults() boolForKey:@"DouyinHelperMediaSaveHaptic"];
}
// v1.16 (DY778 Fig 2 status line): "已开启·评论排序、正文展开与蓝字" etc.
static NSString *DHCommentSettingsStatusText(void) {
    BOOL sortOn = DHCommentSortEnabled();
    BOOL expandOn = DHCommentExpandEnabled();
    BOOL blueOn = NO;
    for (NSInteger i = 0; i < 6; i++) if (DHBlueSymbolEnabled(i)) { blueOn = YES; break; }
    if (!sortOn && !expandOn && !blueOn) return @"未开启";
    NSMutableArray *parts = [NSMutableArray array];
    if (sortOn) [parts addObject:@"评论排序"];
    if (expandOn) [parts addObject:@"正文展开"];
    if (blueOn) [parts addObject:@"蓝字"];
    return [@"已开启·" stringByAppendingString:[parts componentsJoinedByString:@"、"]];
}
// 3-mode display values (DYKiller DKDisplayMode): 0 show / 1 hide / 2 remove.
static NSInteger DHDisplayModeForKey(NSString *key) {
    return [[DHDefaults() objectForKey:key] integerValue];
}
static NSInteger DHMessageDailyMode(void) { return DHDisplayModeForKey(@"DouyinHelperMessageDailyMode"); }
static NSInteger DHMessageFriendAvatarMode(void) { return DHDisplayModeForKey(@"DouyinHelperMessageFriendAvatarMode"); }
static NSInteger DHMessageInteractionMode(void) { return DHDisplayModeForKey(@"DouyinHelperMessageInteractionMode"); }
static NSInteger DHProfileModeForKey(NSString *key) {
    // v1.24: profile group off = show everything (mode 0).
    if (!DHV124ProfileEnabled()) return 0;
    return DHDisplayModeForKey(key);
}
static BOOL DHBottomBarHidden(NSString *tabID) {
    // v1.24: tab-bar group off = show all tabs.
    if (!DHV124TabBarEnabled()) return NO;
    return [DHDefaults() boolForKey:[@"DouyinHelperHideBottomBar." stringByAppendingString:tabID]];
}

static NSString *DHSortMode(void) {
    NSString *m = [DHDefaults() stringForKey:@"DouyinHelperCommentSortMode"];
    if (!m.length) return kDHSortModeDefault;
    // v1.18: back to the original 5 modes (likes/image/emoji/voice/
    // default). v1.16-v1.17 DY778 modes (replies/time/imagelive) map
    // to default; the stored value is left alone until the user
    // picks again.
    if ([m isEqualToString:@"replies"] || [m isEqualToString:@"time"] ||
        [m isEqualToString:@"imagelive"]) return kDHSortModeDefault;
    return m;
}

static void DHSetSortMode(NSString *mode) {
    [DHDefaults() setObject:mode forKey:@"DouyinHelperCommentSortMode"];
    [DHDefaults() synchronize];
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
    [DHDefaults() synchronize];
}

static NSArray<NSString *> *DHAllActions(void) {
    return @[@"default", @"comment", @"share", @"favorite", @"like", @"follow",
             @"next", @"prev", @"speed", @"mute", @"copylink", @"author", @"download", @"saveimage",
             // v1.16 (item 6): every new v1.16 feature is gesture-triggerable.
             @"fullscreen", @"duration", @"publishinfo", @"sortcycle",
             @"sorttoggle", @"expandtoggle", @"clowntoggle", @"topchannel", @"bottombar"];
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
            @"fullscreen": @"全屏显示（开关）", @"duration": @"显示视频时长（开关）",
            @"publishinfo": @"发布时间与地区（开关）", @"sortcycle": @"切换评论排序",
            @"sorttoggle": @"评论排序（开关）", @"expandtoggle": @"正文展开（开关）",
            @"clowntoggle": @"变身小丑（开关）", @"topchannel": @"顶部频道（开关）",
            @"bottombar": @"底栏项目（开关）"
        };
    }
    NSString *n = names[action];
    return n ? n : @"默认";
}

static NSString *DHSortModeDisplayName(NSString *mode) {
    if ([mode isEqualToString:kDHSortModeLikes]) return @"点赞数高的";
    if ([mode isEqualToString:kDHSortModeImage]) return @"图片分类";
    if ([mode isEqualToString:kDHSortModeEmoji]) return @"表情分类";
    if ([mode isEqualToString:kDHSortModeVoice]) return @"语音分类";
    return @"抖音默认";
}
// v1.18: the original 5 modes in panel order.
static NSArray<NSString *> *DHAllSortModes(void) {
    return @[kDHSortModeLikes, kDHSortModeImage, kDHSortModeEmoji, kDHSortModeVoice, kDHSortModeDefault];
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

static void DHLogHookClasses(NSString *when) {
    for (NSString *name in DHHookTargetNames()) {
        Class cls = objc_getClass([name UTF8String]);
        NSLog(@"[DouyinHelper] %@ class %@ = %@", when, name, cls ? @"found" : @"MISSING");
    }
}

// ---------- built-in diagnosis report (v1.2 E) ----------
// Everything the user used to need ClassInspector for, collected by
// the plugin itself. Shown only when the floating "诊" button is
// tapped; the Copy button puts the whole report on the clipboard.
static NSString *DHDiagnosisReport(void) {
    NSMutableString *r = [NSMutableString string];
    NSString *dv = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    [r appendFormat:@"DouyinHelper 诊断报告\n抖音版本: %@\n插件版本: v1.24\n启动时间: %@\n\n", dv ?: @"?",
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
    [r appendFormat:@"正文展开: %@（已展开 %ld 条，手动收起 %ld 条）\n发布样式: %@\n蓝字状态: %@（已上色 %ld 次）\n",
        DHCommentExpandEnabled() ? @"开" : @"关",
        (long)dhExpandedCommentIDs.count, (long)dhManualCollapsedCommentIDs.count,
        DHPublishStyleDisplayName(DHPublishStyle()),
        DHCommentSettingsStatusText(),
        (long)dhBlueColoredCount];
    [r appendString:@"\n【分享】\n"];
    [r appendFormat:@"开关（隐藏建群）: %@\n扫描尝试: %ld 次\n找到目标对: %@\n找到的按钮数: %ld\n隐藏/扩宽应用次数: %ld\n最近触发: %@\n工厂建出VC: %@\n工厂调用: %ld 次\nsetBottomButtons: %ld 次\ntransferToShareList: %ld 次\np_openSharePanel: %ld 次\n半屏容器init: %ld 次\n容器内容VC: %@\n父链: %@\n联系人VC布局: %ld 次\n容器出现: %ld 次\n容器布局: %ld 次\n面板出现: %ld 次\n面板布局: %ld 次\n外层布局: %ld 次\nkeyWindow tick: 已跑 %ld 次 / 连续miss %ld 次 / 已武装: %@ / 武装来源: %@ / 停用原因: %@\n应用前后对照: %@\n手势打开分享: %@\n",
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
    [r appendString:@"\n【下载 / 保存】\n"];
    [r appendFormat:@"下载探查: %@\n首页保存: %@\n图文保存: %@\n评论保存探查: %@\n菜单显隐探查: %@\n预览页保存: %@\n实况探查: %@\n聊天表情探查: %@\n打开评论探查: %@\n表情格式探查: %@\n图片保存探查: %@\naweme来源: %@\ncurrentImageIndex: %ld\n",
        dhDownloadProbe ?: @"（未下载过）",
        dhHomeSaveProbe ?: @"（未保存过）",
        dhAlbumSaveProbe ?: @"（未保存过）",
        dhCommentSaveProbe ?: @"（未保存过）",
        dhCommentShowProbe ?: @"（未探查）",
        dhPreviewSaveProbe ?: @"（未打开过预览页）",
        dhLivePhotoProbe ?: @"（无实况）",
        dhChatSaveProbe ?: @"（未保存过）",
        dhCommentOpenProbe ?: @"（未用手势打开过评论）",
        dhStickerProbe ?: @"（未保存过表情包）",
        dhImageSaveProbe ?: @"（未保存过图片）",
        dhAwemeSourceProbe ?: @"（未取过）",
        (long)dhCurrentImageIndexSeen];
    [r appendFormat:@"下载解析: %@\n下载分支: %@\n气泡按钮: %@\n",
        dhDownloadResolveProbe ?: @"（未解析过）",
        dhDownloadBranchProbe ?: @"（未下载过）",
        dhStickerBubbleProbe ?: @"（未探查）"];
    if (dhDownloadProbeLines.count) {
        [r appendString:@"最近下载记录:\n"];
        for (NSString *line in dhDownloadProbeLines) [r appendFormat:@"%@\n", line];
    }
    [r appendFormat:@"排序面板: %@\n", dhSortPanelProbe ?: @"（未打开过）"];
    [r appendString:@"\n【v1.15 新功能】\n"];
    [r appendFormat:@"变身小丑: %@（已替换 %lu 次）\n", dhClownOn ? @"开" : @"关", (unsigned long)dhClownReplaceCount];
    [r appendFormat:@"分享精简目录: %lu 项（generate调用 %ld 次，过滤掉 %ld 项，视图层见过标题 %ld 个、隐藏 %ld 行）\n探查: %@\n分享面板打开: %@\n", (unsigned long)DHShareMenuCatalog().count, (long)dhShareMenuGenerateCalls, (long)dhShareMenuFilteredOut, (long)dhShareMenuViewSeen, (long)dhShareMenuViewHidden, dhShareMenuProbe ?: @"（未扫描过）", dhSharePanelOpenProbe ?: @"（未打开过）"];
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
    [r appendFormat:@"打开评论校验: %@（校验 %ld 次，不一致 %ld 次）\n", dhCommentVerifyProbe ?: @"（未校验）", (long)dhCommentVerifyCount, (long)dhCommentVerifyMismatchCount];
    [r appendFormat:@"打开评论入口: %@\n三元校验: %@\n回调状态: %@\n", dhCommentOpenEntryProbe ?: @"（未打开过）", dhCommentTripleProbe ?: @"（未校验）", dhCommentCallbackProbe ?: @"（无回调）"];
    [r appendFormat:@"安全模式(v1.24): 总开关=%@ 全屏=%@ 主页精简=%@ 评论打开=%@ 排序面板=%@ 表情包保存=%@ 未读角标=%@ 底栏=%@（默认全关；逐组打开、每组完全退出重进抖音验证）\n启动初始化步骤: %@\n", DHV124MasterEnabled() ? @"开" : @"关", DHV124FullscreenEnabled() ? @"开" : @"关", DHV124ProfileEnabled() ? @"开" : @"关", DHV124CommentOpenEnabled() ? @"开" : @"关", DHV124SortPanelEnabled() ? @"开" : @"关", DHV124StickerSaveEnabled() ? @"开" : @"关", DHV124BadgeEnabled() ? @"开" : @"关", DHV124TabBarEnabled() ? @"开" : @"关", dhV124InitSteps ?: @"（未记录）"];
    [r appendString:@"\n【闪退前最后操作】\n"];
    [r appendFormat:@"最后操作: %@\n", dhLastActionProbe ?: ([DHDefaults() objectForKey:@"DouyinHelperLastActionBeforeCrash"] ?: @"（本次启动未记录）")];
    [r appendString:@"\n【v1.16 新功能】\n"];
    [r appendFormat:@"顶部频道: 目录=%lu项 已隐藏=%ld（%@）\n视频全屏: %@（已调整 %ld 次，见过 Merge 容器 %ld 次，算出目标 %ld 次，布局重钉 %ld 次，willDisplay 重钉 %ld 次，视频表撑高 %ld 次，HUD 钉位 %ld 次，详情表准备 %ld 次（行高修正 %ld 次），背景延伸 %ld 次，透明 %ld 次，底栏底色清 %ld 次，卡片收短 %ld 次，清屏页同步 %ld 次，沉浸 %ld 次)\n显示视频时长: %@（样式=%@，hook 调用 %ld 次，已见进度容器 %ld 次，已应用 %ld 次，同行回退下方 %ld 次，文案上移 %ld 次）\n发布时间与地区: %@（格式=%@）\n作品长按菜单: 目录=%lu 项（setDataArray 调用 %ld 次，dataArray 取值 %ld 次，见过 %ld 组 %ld 项）%@\n评论长按菜单: 目录=%lu 项（分区调用 %ld 次，模型调用 %ld 次，见过模型 %ld 项）%@\n",
        (unsigned long)DHChannelCatalog().count, (long)DHChannelHiddenCount(),
        dhTopChannelProbe ?: @"未打开过首页频道",
        DHFullscreenEnabled() ? @"开" : @"关", (long)dhFullscreenAdjustedCount,
        (long)dhFullscreenMergeSeen, (long)dhFullscreenTargetComputed, (long)dhFullscreenPinLayoutCount, (long)dhFullscreenPinWillDisplayCount, (long)dhFullscreenTableStretchedCount, (long)dhFullscreenHUDPinCount, (long)dhFullscreenDetailPrepareCount, (long)dhFullscreenDetailRowCount, (long)dhFullscreenBackdropAppliedCount, (long)dhFullscreenTransparentAppliedCount, (long)dhFullscreenTabBarBgClearedCount, (long)dhFullscreenFeedCardFitCount, (long)dhFullscreenPurePageCount, (long)dhFullscreenImmersionCount,
        DHShowDurationEnabled() ? @"开" : @"关", DHDurationStyleName(DHDurationStyle()), (long)dhDurationHookCalls,
        (long)dhDurationContainerSeen, (long)dhDurationAppliedCount, (long)dhDurationInlineFallbackCount, (long)dhDurationLiftCount,
        dhPublishInfoProbe ?: @"（未应用过）", DHPublishFormatName(DHPublishFormat()),
        (unsigned long)DHWorkMenuCatalog().count,
        (long)dhWorkMenuSetDataCalls, (long)dhWorkMenuDataArrayCalls,
        (long)dhWorkMenuGroupsSeen, (long)dhWorkMenuItemsSeen,
        dhWorkMenuProbe ? [@"\n  " stringByAppendingString:dhWorkMenuProbe] : @"",
        (unsigned long)DHCommentMenuCatalog().count,
        (long)dhCommentMenuSectionCalls, (long)dhCommentMenuModelCalls,
        (long)dhCommentMenuModelsSeen,
        dhCommentMenuProbe ? [@"\n  " stringByAppendingString:dhCommentMenuProbe] : @""];    [r appendFormat:@"卡片收短: %@\n", DHFeedCardStats()];
    [r appendFormat:@"底栏背景探查: %@\n", dhFullscreenTabBarProbe ?: @"（全屏透明未应用过）"];
    [r appendFormat:@"打开评论验证: %@\n", dhCommentOpenVerifyProbe ?: dhCommentOpenProbe ?: @"（未用手势打开过评论）"];
    [r appendFormat:@"评论顶部黑块探查: %@（已隐藏黑盖 %ld 次）\n", dhCommentBlackBlockProbe ?: @"（未探查）", (long)dhBlackBlockHiddenCount];
    [r appendFormat:@"全局缩放: %@（已应用 %ld 次）\n探查: %@\n", DHGlobalScaleDisplayText(), (long)dhGlobalScaleAppliedCount, dhGlobalScaleProbe ?: @"（未应用过）"];
    [r appendString:@"\n【隐私】\n"];
    [r appendFormat:@"屏蔽主页访客: %@（已拦截上传 %ld 次）\n探查: %@\n屏蔽聊天已读: %@（已拦截已读上报 %ld 次）\n探查: %@\n",
        DHBlockProfileVisitEnabled() ? @"开" : @"关", (long)dhPrivacyVisitBlockedCount,
        dhPrivacyVisitBlockedProbe ?: @"（未拦截过访客上传）",
        DHBlockChatReadReceiptEnabled() ? @"开" : @"关", (long)dhPrivacyReadBlockedCount,
        dhPrivacyReadBlockedProbe ?: @"（未拦截过已读上报）"];
    [r appendFormat:@"本机清角标: 已进聊天清 %ld 个会话（隐藏角标 %ld 次，角标渲染抑制 %ld 次，id来源键=%@）\n探查: %@\n角标扫描: %@\n", (long)dhPrivacyLocalBadgeClearedCount, (long)dhPrivacyLocalBadgeHiddenCount, (long)dhPrivacyHintSuppressedCount, dhPrivacyBadgeIDSourceProbe ?: @"未取到", dhPrivacyLocalBadgeProbe ?: @"（未进过聊天）", dhPrivacyBadgeScanProbe ?: @"（未扫描过消息列表）"];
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
    [r appendFormat:@"长按倍速边缘条: 宽度=%.0fpt 边缘触发 %ld 次 边缘外 %ld 次 手势回调 %ld 次（开始时抑制 %ld 次）\n探查: %@\n手势: %@\n菜单: %@\n", DHSpeedEdgeWidth(), (long)dhSpeedEdgeTriggeredCount, (long)dhSpeedEdgeIgnoredCount, (long)dhSpeedGestureCalls, (long)dhSpeedGestureSuppressedCount, dhSpeedRectProbe ?: @"（未长按过）", dhSpeedGestureProbe ?: @"（手势回调未到过）", dhSpeedPanelProbe ?: @"（长按菜单未到过）"];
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
static void DHMatchWindowAppearanceForVC(UIViewController *vc) {
    if (!vc) return;
    if (@available(iOS 13.0, *)) {
        // v1.17 (item 4): always set the override explicitly — the
        // old code only set it when the VC's transient trait at
        // viewDidLoad differed from the target, so when Douyin's
        // settings nav later forced light, the page followed it
        // into light even in dark mode. The plugin's own theme
        // setting wins; "system" follows the key window's trait
        // (the system trait), never the nav controller's forced one.
        NSString *theme = DHAppearanceTheme();
        UIUserInterfaceStyle want;
        if ([theme isEqualToString:@"light"]) want = UIUserInterfaceStyleLight;
        else if ([theme isEqualToString:@"dark"]) want = UIUserInterfaceStyleDark;
        else want = DHWindowIsDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        vc.overrideUserInterfaceStyle = want;
    }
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
        capsule.alpha = 0;
        [win addSubview:capsule];
        [UIView animateWithDuration:0.25 animations:^{
            capsule.alpha = 1;
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:0.3 delay:1.6 options:0 animations:^{
                capsule.alpha = 0;
            } completion:^(BOOL done) { [capsule removeFromSuperview]; }];
        }];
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
        [win addSubview:capsule];
        batch.card = capsule;
        capsule.alpha = 0;
        [UIView animateWithDuration:0.2 animations:^{ capsule.alpha = 1; }];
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
    state.task = [[self dhSession] downloadTaskWithURL:url];
    [state.task resume];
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
            state.musicURL = item[@"music"];
            state.batch = batch;
            [batch.tasks addObject:state];
            if (!url) {
                [self dhFinishTaskState:state success:NO reason:@"下载地址无效"];
                continue;
            }
            state.task = [[self dhSession] downloadTaskWithURL:url];
            [state.task resume];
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
    // v1.12: a sticker must land as a real GIF, not as the original
    // animated webp. Photos accepts a .webp file, so the direct
    // fileURL save below would "succeed" and store webp (v1.9
    // report: 287868 bytes, format=webp, 已保存到相册 — but the
    // album then holds a webp, not the GIF the user asked for), and
    // the v1.11 transcode fallback never ran. For label 表情包 +
    // webp/avif/heic (v1.13: the 09:58:16 UTC report's sticker
    // was HEIF, not webp), transcode to GIF FIRST (ImageIO, then
    // YYImageDecoder frames); only when nothing can decode the
    // bytes at all fall through to the direct save, and the probe
    // records why the GIF route died.
    if ([state.label isEqualToString:@"表情包"] && !state.stickerWebpPreTried) {
        NSData *preData = [NSData dataWithContentsOfFile:state.tmpPath];
        NSString *preFmt = preData ? DHNormalizeImageFormat(DHFileFormatAtPath(state.tmpPath)) : nil;
        if (preData.length && preFmt.length) {
            // v1.18 (item 2): frame counts from all three decoders,
            // recorded before any save decision - a static first
            // candidate must not be stored while an animated one
            // may still be in the chain.
            NSUInteger ioFrames = 0, yyFrames = 0, heicFrames = 0;
            DHAnimatedFrameCountsForData(preData, &ioFrames, &yyFrames, &heicFrames);
            dhStickerProbe = [NSString stringWithFormat:@"表情包 %@ %lld字节 帧数 ImageIO=%lu YY=%lu HEIF=%lu", preFmt, (long long)preData.length, (unsigned long)ioFrames, (unsigned long)yyFrames, (unsigned long)heicFrames];
            NSUInteger bestFrames = MAX(MAX(ioFrames, yyFrames), heicFrames);
            if (bestFrames <= 1 && state.urlIndex + 1 < (NSInteger)state.urls.count) {
                dhStickerProbe = [dhStickerProbe stringByAppendingFormat:@" 原文件只有 1 帧，换下一个候选 %ld/%lu", (long)state.urlIndex + 2, (unsigned long)state.urls.count];
                state.saving = NO;
                [self dhTryNextURLForState:state reason:@"原文件只有 1 帧"];
                return;
            }
        }
        if (([preFmt isEqualToString:@"webp"] || [preFmt isEqualToString:@"avif"] || [preFmt isEqualToString:@"heic"]) && preData.length) {
            state.stickerWebpPreTried = YES;
            __block NSString *preNote = nil;
            __weak typeof(self) weakSelf = self;
            BOOL tookOver = DHTrySaveImageDataTranscoded(preData, preFmt, &preNote, ^(BOOL ok, NSString *reason) {
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (ok) {
                    // v1.13: only a real GIF rebuild counts as GIF —
                    // a 1-frame original lands as JPEG and must not
                    // be reported as "→GIF".
                    BOOL isGIF = [reason containsString:@"动图"];
                    BOOL isRaw = [reason containsString:@"原格式"];
                    state.savedAsGIF = isGIF;
                    dhStickerProbe = [NSString stringWithFormat:@"表情包 %@→%@ %@", preFmt, isGIF ? @"GIF" : (isRaw ? @"原格式" : @"静态图（仅1帧，转不成GIF）"), reason ?: @"已保存"];
                    [strongSelf dhFinishTaskState:state success:YES reason:reason];
                } else {
                    // Nothing decoded it: fall through to the direct
                    // save (may still store the original, or fail
                    // with the full probe in the fallback below).
                    dhStickerProbe = [NSString stringWithFormat:@"表情包 %@预转码失败 %@，改直存原文件", preFmt, reason ?: (preNote ?: @"?")];
                    state.saving = NO;
                    [strongSelf dhSaveFileForState:state];
                }
            });
            if (tookOver) return;
            // Not taken over (undecodable): fall through to the
            // direct save below; the fallback records the chain.
            dhStickerProbe = [NSString stringWithFormat:@"表情包 %@预转码未接管 %@，改直存原文件", preFmt, preNote ?: @"?"];
        }
    }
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
                BOOL tookOver = DHTrySaveImageDataTranscoded(data, fmt, &decodeNote, ^(BOOL ok, NSString *reason) {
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
            dhCommentAudioSavedCount++;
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
    dhLastStickerComment = comment;  // v1.11: sticker save Path 0 reads the model from here.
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
            DHDownloadCandidatesToPhotos(@[@{@"urls": urls, @"tag": @"sticker"}], NO, @"表情包", nil);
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
        dhPreviewSaveCount++;
        return;
    }
    if (!imgURL.length) {
        DHShowToast(@"拿不到图片地址");
        return;
    }
    DHDownloadURLStringToPhotos(imgURL, NO, @"预览图片");
    dhPreviewSaveCount++;
}

// v1.10: sniff format from raw bytes (same magic table as
// DHFileFormatAtPath, without touching the filesystem).
static NSString *DHFileFormatForData(NSData *data) {
    if (!data || data.length < 4) return nil;
    const unsigned char *b = (const unsigned char *)data.bytes;
    if (data.length >= 6 && memcmp(b, "GIF8", 4) == 0) return @"gif";
    if (data.length >= 12 && memcmp(b, "RIFF", 4) == 0 && memcmp(b + 8, "WEBP", 4) == 0) return @"webp";
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return @"png";
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return @"jpg";
    if (data.length >= 12 && memcmp(b + 4, "ftyp", 4) == 0) {
        if (memcmp(b + 8, "heic", 4) == 0 || memcmp(b + 8, "heix", 4) == 0 ||
            memcmp(b + 8, "heif", 4) == 0 || memcmp(b + 8, "mif1", 4) == 0) return @"heic";
        // v1.12: AVIF (Douyin's CDN serves it for some images) —
        // the old table returned nil for ftypavif, so the probe
        // said "格式=?" and the save died as "not an image".
        if (memcmp(b + 8, "avif", 4) == 0 || memcmp(b + 8, "avis", 4) == 0 ||
            memcmp(b + 8, "vvic", 4) == 0) return @"avif";
    }
    return nil;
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
    if (!DHV124StickerSaveEnabled()) { if (completion) completion(NO, NO, @"安全模式：表情包保存未启用"); return; }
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
    NSMutableData *gifData = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)gifData, (CFStringRef)@"com.compuserve.gif", frameCount, NULL);
    if (!dest) { if (noteOut) *noteOut = @"GIF目标创建失败"; return NO; }
    NSDictionary *gifProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @0}};
    CGImageDestinationSetProperties(dest, (__bridge CFDictionaryRef)gifProps);
    NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:frameCount];
    NSUInteger added = 0;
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
        [delays addObject:@(delay)];
        NSDictionary *frameProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: @(delay)}};
        CGImageDestinationAddImage(dest, fImage.CGImage, (__bridge CFDictionaryRef)frameProps);
        added++;
    }
    BOOL ok = (added > 0) ? CGImageDestinationFinalize(dest) : NO;
    CFRelease(dest);
    if (!ok || !gifData.length) { if (noteOut) *noteOut = [NSString stringWithFormat:@"YYImageDecoder %lu帧但GIF重建失败", (unsigned long)frameCount]; return NO; }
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

// v1.11: transcode image bytes ImageIO can decode but PhotoKit's
// file-URL save rejects (webp/heic from Douyin's CDN — the usual
// reason a plain image save ended in "存相册失败"). Animated
// sources (frame count > 1) are rebuilt into a GIF with per-frame
// delays; a single frame becomes JPEG. Returns YES when it took
// over saving (completion is then called exactly once with a short
// reason for the probe); NO when the bytes cannot even be decoded
// (caller falls back to the UIImage single-frame path).
static BOOL DHTrySaveImageDataTranscoded(NSData *data, NSString *format, NSString **decodeNoteOut, void (^completion)(BOOL success, NSString *reason)) {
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
        CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)gifData, (CFStringRef)@"com.compuserve.gif", count, NULL);
        if (!dest) { CFRelease(src); return NO; }
        NSDictionary *gifProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @0}};
        CGImageDestinationSetProperties(dest, (__bridge CFDictionaryRef)gifProps);
        // v1.12: keep the per-frame delays for the probe.
        NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:count];
        NSUInteger added = 0;
        for (size_t i = 0; i < count; i++) {
            CGImageRef frame = CGImageSourceCreateImageAtIndex(src, i, NULL);
            if (!frame) continue;
            double delay = 0.1;
            CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(src, i, NULL);
            if (props) {
                NSDictionary *p = (__bridge NSDictionary *)props;
                NSDictionary *gifDict = p[(__bridge NSString *)kCGImagePropertyGIFDictionary];
                NSNumber *d = gifDict[(__bridge NSString *)kCGImagePropertyGIFUnclampedDelayTime];
                if (!d) d = gifDict[(__bridge NSString *)kCGImagePropertyGIFDelayTime];
                if (!d) {
                    NSDictionary *webpDict = p[@"WebP"];
                    d = webpDict[@"DelayTime"];
                }
                if (d.doubleValue > 0) delay = d.doubleValue;
                CFRelease(props);
            }
            [delays addObject:@(delay)];
            NSDictionary *frameProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: @(delay)}};
            CGImageDestinationAddImage(dest, frame, (__bridge CFDictionaryRef)frameProps);
            CGImageRelease(frame);
            added++;
        }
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
static void DHSaveImageDataToPhotos(NSData *data, NSString *format, NSString *sourceLabel, void (^completion)(BOOL success)) {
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
        BOOL tookOver = DHTrySaveImageDataTranscoded(data, format, &decodeNote, ^(BOOL ok, NSString *reason) {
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

// v1.10: download a sticker's original file (BDImage bd_webURL —
// the same selector DYYY's saveHeifSticker reads) and save its
// bytes with a UTI, never through UIImage. On an unsupported
// format the fallback image is rebuilt into a GIF instead.
static void DHDownloadStickerOriginalFile(NSURL *url, UIImage *fallbackImage) {
    if (!url) {
        if (fallbackImage) DHSaveStickerFramesExpectAnimated(fallbackImage, YES);
        return;
    }
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error || !data.length) {
                dhStickerProbe = [NSString stringWithFormat:@"表情原文件下载 失败 %@ 大小=%lld字节，转重建", error.localizedDescription ?: @"?", (long long)data.length];
                if (fallbackImage) DHSaveStickerFramesExpectAnimated(fallbackImage, YES);
                else DHShowToast(@"表情保存失败");
                return;
            }
            NSString *fmt = DHFileFormatForData(data);
            if ([fmt isEqualToString:@"gif"] || [fmt isEqualToString:@"png"] || [fmt isEqualToString:@"jpg"] || [fmt isEqualToString:@"heic"] || [fmt isEqualToString:@"webp"] || [fmt isEqualToString:@"avif"]) {
                DHSaveImageDataToPhotos(data, fmt, @"bd_webURL原文件下载", ^(BOOL success) {
                    if (!success && fallbackImage) DHSaveStickerFramesExpectAnimated(fallbackImage, YES);
                });
            } else {
                dhStickerProbe = [NSString stringWithFormat:@"表情原文件下载 格式=%@ 大小=%lld字节 hex=%@ 转重建", fmt ?: @"?", (long long)data.length, DHHexHeadString(data)];
                if (fallbackImage) DHSaveStickerFramesExpectAnimated(fallbackImage, YES);
                else DHShowToast(@"表情格式暂不支持");
            }
        });
    }];
    [task resume];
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
static void DHSaveStickerFramesExpectAnimated(UIImage *image, BOOL expectAnimated) {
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
// the model URL goes first (see DHSaveStickerView Path 0) and the
// long-pressed comment is captured in elementShouldShow /
// DHHandleCommentLongPressSave (dhLastStickerComment) and from the
// sticker view's superview chain.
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
static BOOL DHStickerImageIsHeif(UIImage *image) {
    if (!image) return NO;
    if (![NSStringFromClass([image class]) containsString:@"BDImage"]) return NO;
    if (![image respondsToSelector:@selector(bd_webURL)]) return NO;
    NSURL *webURL = nil;
    @try { webURL = [image performSelector:@selector(bd_webURL)]; } @catch (NSException *e) {}
    NSString *u = webURL.absoluteString ?: @"";
    return [u containsString:@".heif"] || [u containsString:@".heic"];
}
static void DHSaveHeifSticker(UIView *view) {
    @try {
    if (!DHV124StickerSaveEnabled()) return;
    id img = DHValueForKeySafe(view, @"image");
    UIImage *image = [img isKindOfClass:[UIImage class]] ? img : nil;
    NSURL *webURL = nil;
    if (image && [image respondsToSelector:@selector(bd_webURL)]) {
        @try { webURL = [image performSelector:@selector(bd_webURL)]; } @catch (NSException *e) {}
    }
    if (webURL) {
        // The download pipeline probes frame counts (ImageIO/YY/Heic):
        // animated HEIF is rebuilt to GIF, static HEIF is stored as HEIF.
        dhStickerProbe = [dhStickerProbe ?: @"" stringByAppendingString:@" 入口=saveHeifSticker 原格式=heif"];
        DHDownloadURLStringToPhotos(webURL.absoluteString, NO, @"表情包");
        return;
    }
    dhStickerProbe = [dhStickerProbe ?: @"" stringByAppendingString:@" 入口=saveHeifSticker 无bd_webURL，转逐帧重建"];
    if (image) DHSaveStickerFramesExpectAnimated(image, YES);
    else DHShowToast(@"拿不到表情图片");

    } @catch (NSException *e) { return; }
}
static void DHSaveAnimatedSticker(UIView *view) {
    @try {
    if (!DHV124StickerSaveEnabled()) return;
    if (!view) { DHShowToast(@"拿不到表情视图"); return; }
    id img = DHValueForKeySafe(view, @"image");
    if (![img isKindOfClass:[UIImage class]]) { DHShowToast(@"拿不到表情图片"); return; }
    UIImage *image = (UIImage *)img;
    if (DHStickerImageIsHeif(image)) { DHSaveHeifSticker(view); return; }
    // Original animated bytes on the image object.
    NSData *animData = nil;
    if ([image respondsToSelector:@selector(animatedImageData)]) {
        @try { animData = ((NSData *(*)(id, SEL))objc_msgSend)(image, @selector(animatedImageData)); } @catch (NSException *e) { animData = nil; }
    }
    if (animData.length) {
        NSString *fmt = DHFileFormatForData(animData);
        if ([fmt isEqualToString:@"gif"] || [fmt isEqualToString:@"png"] || [fmt isEqualToString:@"jpg"] || [fmt isEqualToString:@"heic"] || [fmt isEqualToString:@"webp"] || [fmt isEqualToString:@"avif"]) {
            dhStickerProbe = [dhStickerProbe ?: @"" stringByAppendingString:@" 入口=saveAnimatedSticker 原文件=animatedImageData"];
            DHSaveImageDataToPhotos(animData, fmt, @"animatedImageData原文件", ^(BOOL success) {
                if (!success) DHSaveStickerFramesExpectAnimated(image, YES);
            });
            return;
        }
        dhStickerProbe = [dhStickerProbe ?: @"" stringByAppendingFormat:@" 入口=saveAnimatedSticker 原文件格式=%@ 转重建GIF", fmt ?: @"?"];
    }
    // Original file URL on the image (BDImage bd_webURL).
    NSURL *webURL = nil;
    if ([image respondsToSelector:@selector(bd_webURL)]) {
        @try { webURL = [image performSelector:@selector(bd_webURL)]; } @catch (NSException *e) {}
    }
    if (webURL) {
        dhStickerProbe = [dhStickerProbe ?: @"" stringByAppendingString:@" 入口=saveAnimatedSticker 原文件=bd_webURL"];
        DHDownloadStickerOriginalFile(webURL, image);
        return;
    }
    // Frame rebuild (last fallback).
    dhStickerProbe = [dhStickerProbe ?: @"" stringByAppendingString:@" 入口=saveAnimatedSticker 逐帧重建"];
    DHSaveStickerFramesExpectAnimated(image, YES);

    } @catch (NSException *e) { return; }
}

static void DHSaveStickerView(UIView *view) {
    if (!DHV124StickerSaveEnabled()) { DHShowToast(@"安全模式：表情包保存未启用"); return; }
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
    // v1.11 entry probe: everything the save can draw on — view and
    // image classes, animated bytes, bd_webURL, frame count, and
    // the comment model's sticker URL fields.
    NSData *animData = nil;
    if ([image respondsToSelector:@selector(animatedImageData)]) {
        @try { animData = ((NSData *(*)(id, SEL))objc_msgSend)(image, @selector(animatedImageData)); } @catch (NSException *e) { animData = nil; }
    }
    NSURL *webURL = nil;
    if ([image respondsToSelector:@selector(bd_webURL)]) {
        @try { webURL = [image performSelector:@selector(bd_webURL)]; } @catch (NSException *e) { webURL = nil; }
    }
    id modelComment = dhLastStickerComment ?: DHCommentForStickerView(view);
    NSString *modelSource = nil;
    NSString *modelURL = DHStickerModelURLString(modelComment, &modelSource);
    dhStickerProbe = [NSString stringWithFormat:@"表情长按 视图=%@ 图片=%@ animatedImageData=%@ bd_webURL=%@ 帧数=%ld model=%@ model地址=%@（%@）",
        NSStringFromClass([view class]), NSStringFromClass([image class]),
        animData.length ? [NSString stringWithFormat:@"%lld字节", (long long)animData.length] : @"空",
        webURL ? @"有" : @"空",
        (long)([image.images isKindOfClass:[NSArray class]] ? image.images.count : 0),
        modelComment ? @"有" : @"无",
        modelURL ? DHURLHostHint(modelURL) : @"空", modelSource ?: @"-"];
    // Path 0 — comment model URL first (v1.11): the original file
    // often lives ONLY in the model — the view's image object may
    // carry no animated bytes at all. The download pipeline
    // preserves animation (GIF retry + webp->GIF transcode).
    // v1.18 (item 2): the full candidate list, not just the
    // first URL — the first (animated) URL may itself be a
    // static file, and the pipeline diverts to the next
    // candidate when it is.
    if (modelURL.length) {
        id stickerModel = DHValueForKeySafe(modelComment, @"sticker");
        NSArray *allURLs = stickerModel ? DHStickerCandidateURLs(stickerModel) : @[];
        if (allURLs.count > 1 && [allURLs containsObject:modelURL]) {
            DHDownloadCandidatesToPhotos(@[@{@"urls": allURLs, @"tag": @"sticker"}], NO, @"表情包", nil);
        } else {
            DHDownloadURLStringToPhotos(modelURL, NO, @"表情包");
        }
        return;
    }
    // Paths 1-3 — DYYY saveAnimatedSticker: (animated bytes,
    // bd_webURL, frame rebuild); HEIF images go through
    // saveHeifSticker: inside it. The model-URL path above stays
    // first: the original file often lives ONLY in the model.
    if (!animData.length && !webURL) {
        dhStickerProbe = [dhStickerProbe stringByAppendingString:@" 原文件无处可取（model地址空/animatedImageData空/bd_webURL空），存单帧"];
    }
    if (dhStickerSaveEntryProbe.length) dhStickerProbe = [dhStickerProbe stringByAppendingFormat:@" %@", dhStickerSaveEntryProbe];
    DHSaveAnimatedSticker(view);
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
static BOOL DHCommentIsImageLive(id model) {
    if ([DHValueForKeySafe(model, @"imageList") count] > 0) return YES;
    if ([DHValueForKeySafe(model, @"isContainImage") boolValue]) return YES;
    if ([DHValueForKeySafe(model, @"isContainLivePhoto") boolValue]) return YES;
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
            long long da = [DHValueForKeySafe(DHCommentModelFromSectionVM(a), @"diggCount") longLongValue];
            long long db = [DHValueForKeySafe(DHCommentModelFromSectionVM(b), @"diggCount") longLongValue];
            if (da != db) return da > db ? NSOrderedAscending : NSOrderedDescending;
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

// v1.16 (DY778 正文显示/蓝字): per-model text features, applied to
// the models that are about to be written back. Runs on every apply;
// first-sight tracking inside keeps it idempotent.
static NSString *DHCommentIDString(id model) {
    id cid = DHValueForKeySafe(model, @"commentID");
    if ([cid respondsToSelector:@selector(stringValue)]) return [cid stringValue];
    if ([cid isKindOfClass:[NSString class]]) return cid;
    return nil;
}

static void DHColorizeBlueSymbolsInModel(id model) {
    if (!model) return;
    BOOL anyOn = NO;
    for (NSInteger i = 0; i < 6; i++) if (DHBlueSymbolEnabled(i)) { anyOn = YES; break; }
    if (!anyOn) return;
    id dc = DHValueForKeySafe(model, @"displayContent");
    if (![dc isKindOfClass:[NSAttributedString class]]) return;
    NSMutableAttributedString *mut = [(NSAttributedString *)dc mutableCopy];
    NSString *plain = mut.string;
    if (!plain.length) return;
    UIColor *blue = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
    NSInteger colored = 0;
    // "纯蓝色" on: the whole comment renders blue, not just the spans.
    if (DHBlueSymbolEnabled(5)) {
        [mut addAttribute:NSForegroundColorAttributeName value:blue range:NSMakeRange(0, plain.length)];
        colored++;
    } else {
        for (NSInteger i = 0; i < 5; i++) {
            if (!DHBlueSymbolEnabled(i)) continue;
            NSArray *pair = DHBlueSymbolMarkers()[(NSUInteger)i];
            NSString *open = pair[0], *close = pair[1];
            NSUInteger searchFrom = 0;
            while (searchFrom < plain.length) {
                NSRange o = [plain rangeOfString:open options:0 range:NSMakeRange(searchFrom, plain.length - searchFrom)];
                if (o.location == NSNotFound) break;
                NSRange c = [plain rangeOfString:close options:0 range:NSMakeRange(NSMaxRange(o), plain.length - NSMaxRange(o))];
                if (c.location == NSNotFound) break;
                NSRange inner = NSMakeRange(NSMaxRange(o), c.location - NSMaxRange(o));
                if (inner.length > 0) {
                    [mut addAttribute:NSForegroundColorAttributeName value:blue range:inner];
                    colored++;
                }
                searchFrom = NSMaxRange(c);
            }
        }
    }
    if (colored > 0) {
        @try { [model setValue:mut forKey:@"displayContent"]; } @catch (NSException *e) {}
        id pre = DHValueForKeySafe(model, @"preProcessedAttributedString");
        if ([pre isKindOfClass:[NSAttributedString class]]) {
            @try { [model setValue:mut forKey:@"preProcessedAttributedString"]; } @catch (NSException *e) {}
        }
        dhBlueColoredCount += colored;
    }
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
    DHColorizeBlueSymbolsInModel(model);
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
    dhSortFewToastKey = nil;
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
    // v1.25 (item 5): a delayed sort apply (0.3s retry from the sort
    // action, or a late replace hook) must not write into a panel
    // the user already closed.
    if (!dhCommentPanelVisible && dhCommentPanelClosedAt > 0) return;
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
    NSLog(@"[DouyinHelper] apply sort mode=%@ vm=%@", DHSortMode(), NSStringFromClass([vm class]));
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
    // v1.16 (DY778 正文显示/蓝字): expand + colorize the models that
    // are about to be written back. Runs on every apply (sort on or
    // off — expand/blue are independent of the sort switch); the
    // first-sight tracking inside keeps it idempotent.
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
            NSLog(@"[DouyinHelper] reorder count mismatch want=%lu got=%lu, skipping write-back", (unsigned long)want, (unsigned long)got);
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
    DHShowSortPanelFromButton(sender);
}

// v1.22 (item 3): sortPanelRowTapped:/sortPanelDismissTapped: deleted with the custom panel.

- (void)commentSwitchChanged:(UISwitch *)sender {
    [DHDefaults() setBool:sender.isOn forKey:@"DouyinHelperCommentSortEnabled"];
    [DHDefaults() synchronize];
    if (!sender.isOn) {
        DHSetSortMode(kDHSortModeDefault);
    }
    DHApplyCurrentSort();
    if (dhSortButtonContainer) dhSortButtonContainer.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
    else if (dhSortButton) dhSortButton.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
}

- (void)shareSwitchChanged:(UISwitch *)sender {
    [DHDefaults() setBool:sender.isOn forKey:@"DouyinHelperHideCreateGroup"];
    [DHDefaults() synchronize];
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
        [DHDefaults() synchronize];
        DHTabBarRemovalRefresh();
        return;
    }
    NSString *key = nil;
    switch (sender.tag) {
        case 101: key = @"DouyinHelperSaveAlbumEnabled"; break;
        case 102: key = @"DouyinHelperSaveCommentImageEnabled"; break;
        case 103: key = @"DouyinHelperSaveCommentStickerEnabled"; break;
        case 104: key = @"DouyinHelperSaveChatStickerEnabled"; break;
        case 105: key = @"DouyinHelperGestureHapticsEnabled"; break;
        case 201: key = @"DouyinHelperClownEnabled"; break;
        case 202: key = @"DouyinHelperCommentLikeConfirm"; break;
        case 203: key = @"DouyinHelperCommentDislikeConfirm"; break;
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
        case 226: key = @"DouyinHelperVideoFullscreen"; break;
        case 228: key = @"DouyinHelperShowPublishTime"; break;
        case 229: key = @"DouyinHelperShowPublishRegion"; break;
        case 240: key = @"DouyinHelperCommentSortEnabled"; break;
        case 241: key = @"DouyinHelperCommentExpandEnabled"; break;
        case 242: key = @"DouyinHelperBlueSymbol0"; break;
        case 243: key = @"DouyinHelperBlueSymbol1"; break;
        case 244: key = @"DouyinHelperBlueSymbol2"; break;
        case 245: key = @"DouyinHelperBlueSymbol3"; break;
        case 246: key = @"DouyinHelperBlueSymbol4"; break;
        case 247: key = @"DouyinHelperBlueSymbol5"; break;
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
        // v1.23: tab-bar extras clear kill-switch.
        // v1.24: bisection safe mode — master + per-group switches.
        case 279: key = @"DouyinHelperV124NewFeaturesEnabled"; break;
        case 280: key = @"DouyinHelperV124GroupFullscreen"; break;
        case 281: key = @"DouyinHelperV124GroupProfile"; break;
        case 283: key = @"DouyinHelperV124GroupCommentOpen"; break;
        case 284: key = @"DouyinHelperV124GroupSortPanel"; break;
        case 285: key = @"DouyinHelperV124GroupStickerSave"; break;
        case 286: key = @"DouyinHelperV124GroupBadge"; break;
        case 287: key = @"DouyinHelperV124GroupTabBar"; break;
        default: return;
    }
    [DHDefaults() setBool:sender.isOn forKey:key];
    [DHDefaults() synchronize];
    // v1.21: record the last changed setting for crash tracing.
    dhLastChangedSetting = [key copy];
    DHNoteLastAction([NSString stringWithFormat:@"改设置 %@=%@", key, sender.isOn ? @"开" : @"关"]);
    if (sender.tag == 201) dhClownOn = sender.isOn;
    else if (sender.tag == 204 || sender.tag == 205) DHProgressRefreshAll();
    else if (sender.tag == 206 && sender.isOn) DHClearNowPlayingIfBlocked();
    else if (sender.tag == 225) DHProfileCleanRefreshAll();
    else if (sender.tag == 226) { DHFullscreenRefreshAll(); DHReloadVisibleSettingsTable(); }
    else if (sender.tag == 228 || sender.tag == 229) DHRefreshPublishInfo();
    else if (sender.tag == 240) {
        if (dhSortButtonContainer) dhSortButtonContainer.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
        else if (dhSortButton) dhSortButton.hidden = !sender.isOn || (dhCurrentTabIndex >= 0 && dhCurrentTabIndex != 0);
        DHApplyCurrentSort();
    } else if (sender.tag == 241 && sender.isOn) DHApplyCurrentSort();
    else if (sender.tag == 275) DHDiagButtonRefresh();
    else if (sender.tag == 277) DHProfileCleanRefreshAll();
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
// table): DY778 has NO comment-sort code and NO clown feature
// and NO save code — those parts are DouyinHelper's own logic
// or designed here; DYKiller is the source for the slimming /
// bottom-bar / enhancement / media-save items below.
// ============================================================
static char kDHFadeOrigKey;
static char kDHCopyTextKey;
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
static UIColor *DHIconTintColor(void) {
    return [UIColor colorWithRed:0x55/255.0 green:0xCD/255.0 blue:0xB9/255.0 alpha:1];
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

// ---------- Clown mode (our own design — DY778/DYYY have none) ----------
// Renders the 🤡 emoji into a cached image; the UIImageView
// -setImage: hook swaps comment-list avatars for it while on.
// No count limit exists anywhere (there was nothing to remove).
static UIImage *DHClownImage(void) {
    static UIImage *cached = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGSize size = CGSizeMake(64, 64);
        UIGraphicsBeginImageContextWithOptions(size, NO, 0);
        [@"🤡" drawInRect:CGRectMake(0, 0, 64, 64) withAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:52]}];
        cached = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return cached;
}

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
    if (frameCount == 0) { if (noteOut) *noteOut = @"BDImageDecoderHeic 0帧"; return NO; }
    if (frameCount == 1) { if (noteOut) *noteOut = @"BDImageDecoderHeic 仅1帧"; return NO; }
    NSUInteger loopCount = 0;
    if ([decoder respondsToSelector:@selector(loopCount)]) loopCount = ((NSUInteger(*)(id, SEL))objc_msgSend)(decoder, @selector(loopCount));
    NSMutableData *gifData = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)gifData, (CFStringRef)@"com.compuserve.gif", frameCount, NULL);
    if (!dest) { if (noteOut) *noteOut = @"GIF目标创建失败"; return NO; }
    NSDictionary *gifProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @(loopCount)}};
    CGImageDestinationSetProperties(dest, (__bridge CFDictionaryRef)gifProps);
    NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:frameCount];
    NSUInteger added = 0;
    for (NSUInteger i = 0; i < frameCount; i++) {
        CGImageRef cg = ((CGImageRef(*)(id, SEL, NSUInteger))objc_msgSend)(decoder, @selector(copyImageAtIndex:), i);
        if (!cg) continue;
        double delay = ((double(*)(id, SEL, NSUInteger))objc_msgSend)(decoder, @selector(frameDelayAtIndex:), i);
        if (!isfinite(delay) || delay < 0.01) delay = 0.1;
        [delays addObject:@(delay)];
        NSDictionary *frameProps = @{(__bridge NSString *)kCGImagePropertyGIFDictionary: @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: @(delay)}};
        CGImageDestinationAddImage(dest, cg, (__bridge CFDictionaryRef)frameProps);
        CFRelease(cg);
        added++;
    }
    BOOL ok = (added > 0) ? CGImageDestinationFinalize(dest) : NO;
    CFRelease(dest);
    if (!ok || !gifData.length) { if (noteOut) *noteOut = [NSString stringWithFormat:@"BDImageDecoderHeic %lu帧但GIF重建失败", (unsigned long)frameCount]; return NO; }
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
    [DHDefaults() synchronize];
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
            if ([type isKindOfClass:[NSString class]] && type.length && [DHDefaults() boolForKey:DHShareMenuHideKey(type)]) continue;
            [kept addObject:model];
        }
        if (kept.count) [out addObject:kept];
    }
    return out;
}

// v1.18 (item 10): view-level fallback for the main video
// share panel (AWESharePanelViewController). The data-source
// filter above only fires when Douyin routes the panel
// through generateCutomShareFunctionDataSource...; the main
// panel's rows can be built (or rebuilt) elsewhere, so hide
// by exact title match at the view level too. Reused cells
// are restored on every pass (only views we hid are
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
        if ([tid isKindOfClass:[NSString class]] && [DHDefaults() boolForKey:DHShareMenuHideKey(tid)]) {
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
    Class mgrCls = NSClassFromString(@"AWEFeedBackgroundPlayManager");
    if (!mgrCls) return;
    if (![mgrCls respondsToSelector:@selector(sharedInstance)]) return;
    id inst = ((id(*)(id, SEL))objc_msgSend)(mgrCls, @selector(sharedInstance));
    if (inst && [inst respondsToSelector:@selector(clearNowPlayingInfo)]) ((void(*)(id, SEL))objc_msgSend)(inst, @selector(clearNowPlayingInfo));
}

// ---------- DYKiller 6.8: long-press copy on author/description rows ----------
static NSString *DHElementRowName(id element) {
    if (!element) return nil;
    NSString *name = NSStringFromClass([element class]);
    if ([name containsString:@"Author"]) return @"author";
    if ([name containsString:@"Description"]) return @"description";
    return name;
}
static NSString *DHElementRowText(id element) {
    if (!element) return nil;
    for (NSString *k in @[@"nickname", @"text", @"title", @"content", @"desc"]) {
        id v = DHValueForKeySafe(element, k);
        if ([v isKindOfClass:[NSString class]] && ((NSString *)v).length) return v;
    }
    return nil;
}
@interface DHInfoLongPressCopyHandler : NSObject
+ (void)installOnView:(UIView *)view withText:(NSString *)text;
+ (void)handleLongPress:(UILongPressGestureRecognizer *)g;
@end
@implementation DHInfoLongPressCopyHandler
+ (void)installOnView:(UIView *)view withText:(NSString *)text {
    if (!view || !text.length) return;
    if (objc_getAssociatedObject(view, &kDHCopyInstalledKey)) return;
    objc_setAssociatedObject(view, &kDHCopyInstalledKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    g.minimumPressDuration = 0.4;
    g.cancelsTouchesInView = NO;
    objc_setAssociatedObject(g, &kDHCopyTextKey, text, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [view addGestureRecognizer:g];
}
+ (void)handleLongPress:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    NSString *text = objc_getAssociatedObject(g, &kDHCopyTextKey);
    if (!text.length) return;
    [UIPasteboard generalPasteboard].string = text;
    DHShowToast(@"已复制");
}
@end
static void DHInfoLongPressCopyApplyStack(UIView *stackView) {
    if (!DHLongPressCopyNicknameEnabled() && !DHLongPressCopyDescriptionEnabled()) return;
    NSArray *rows = DHValueForKeySafe(stackView, @"arrangedSubviews");
    if (![rows isKindOfClass:[NSArray class]]) return;
    for (UIView *row in rows) {
        if (![row isKindOfClass:[UIView class]]) continue;
        id element = DHValueForKeySafe(row, @"element");
        NSString *name = DHElementRowName(element);
        NSString *text = DHElementRowText(element);
        if (!text.length) continue;
        if ([name containsString:@"author"] && DHLongPressCopyNicknameEnabled()) {
            [DHInfoLongPressCopyHandler installOnView:row withText:text];
        } else if ([name containsString:@"description"] && DHLongPressCopyDescriptionEnabled()) {
            [DHInfoLongPressCopyHandler installOnView:row withText:text];
        }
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
    // v1.25 (item 2): the container's own model FIRST — the v1.23
    // report proved the listVC/pageContext/VM chain reads usually
    // fail (the Swift list VC/VM expose no aweme property), so the
    // id fell back to the open-time capture and every check read
    // "一致". AWECommentContainerViewController.model is a real
    // AWEAwemeModel property (41.4.0 headers, L112).
    UIViewController *container = DHFindCommentContainerVC();
    if (container) {
        aweme = DHValueForAwemeModel(container);
        if (aweme) via = @"容器model";
    }
    if (!aweme && dhCommentListVC) aweme = DHValueForAwemeModel(dhCommentListVC);
    if (aweme && !via) via = @"listVC";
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
    dhCommentPanelAwemeVia = via;
    if (aweme) {
        dhSortSessionProbe = [NSString stringWithFormat:@"%@（%@）", DHAwemeID(aweme), via];
        return DHAwemeID(aweme);
    }
    // v1.17: fallback — the aweme captured at panel-open time from
    // the validated interactor (the panel always opens for the video
    // playing at that moment). Cleared when the panel closes, so it
    // can never leak into the next video's session.
    // v1.25: this fallback is recorded as via=@"fallback打开时抓取"
    // and the verifier treats it as "未判定", never "一致".
    if (dhCommentPanelOpenedAwemeId.length) {
        dhCommentPanelAwemeVia = @"fallback打开时抓取";
        dhSortSessionProbe = [NSString stringWithFormat:@"%@（面板打开时抓取）", dhCommentPanelOpenedAwemeId];
        return dhCommentPanelOpenedAwemeId;
    }
    dhCommentPanelAwemeVia = nil;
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
    sw.on = [DHDefaults() boolForKey:DHShareMenuHideKey(item[@"id"])];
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
    [DHDefaults() synchronize];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"首次打开分享面板时自动记录面板里的全部功能项；这里的开关在下次打开分享面板时生效。";
}
@end

// ---------- v1.16 (item 1): DY778 "评论设置" sub-page (Fig 2) ----------
// Layout mirrors the screenshot: 评论排序 group (enable switch +
// mode row + footnote), 正文显示 group (expand switch + footnote),
// 评论文字样式 group (publish-style row), 自定义蓝色符号 group
// (6 switches). Switch tags 240-247 are handled by
// DHSortHelper.saveSwitchChanged:.
@interface DHCommentSettingsViewController : UITableViewController
@end
@implementation DHCommentSettingsViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    DHMatchWindowAppearanceForVC(self);
    self.title = @"评论设置";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    if (section == 1) return 1;
    if (section == 2) return 1;
    if (section == 3) return 6;
    return 2;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"评论排序";
    if (section == 1) return @"正文显示";
    if (section == 2) return @"评论文字样式";
    if (section == 3) return @"自定义蓝色符号";
    return @"操作确认";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"默认关闭。开启后重新打开评论区即可，在右上角放大按钮左侧显示排序图标；切换此开关无需重启抖音。安装新包后需完全退出并重开抖音。可选点赞数高的、图片分类、表情分类、语音分类或抖音默认；按当前作品记住选择。只整理已经加载的评论，继续下滑加载后会重新排序。图片/表情/语音分类把对应评论排在前面，其余评论保留原顺序；置顶与特殊内容保留位置，回复随主评论移动。";
    if (section == 1) return @"默认关闭。开启后立即展开当前可见的长评论，后续浏览的长评论也会自动展开。仍可点击“收起”，在当前评论面板内不会再次自动展开您手动操作过的评论。";
    if (section == 2) return @"用于新发布的文字评论和回复。默认保持客户端文字样式，也可用自定义符号标记蓝色文字。";
    if (section == 3) return @"发布评论时，符号内的文字按所选样式渲染为蓝色（本机显示）。";
    return @"点赞/点踩前先弹确认。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0 && indexPath.row == 0) {
        return DHSettingsSwitchCell(tableView, @"启用评论排序", @"点赞数高的·图片分类·表情分类·语音分类·抖音默认", @"arrow.up.arrow.down", DHCommentSortEnabled(), 240);
    }
    if (indexPath.section == 0) {
        return DHSettingsNavCell(tableView, @"当前排序", DHSortModeDisplayName(DHSortMode()), @"line.3.horizontal.decrease.circle");
    }
    if (indexPath.section == 1) {
        return DHSettingsSwitchCell(tableView, @"评论正文默认展开", @"长评论自动展开，保留原生展开与收起操作", @"text.alignleft", DHCommentExpandEnabled(), 241);
    }
    if (indexPath.section == 2) {
        return DHSettingsNavCell(tableView, @"发布样式", DHPublishStyleDisplayName(DHPublishStyle()), @"textformat");
    }
    if (indexPath.section == 4) {
        // v1.17 (item 3): moved from the old main page section 1.
        if (indexPath.row == 0) return DHSettingsSwitchCell(tableView, @"点赞前确认", @"评论点赞前先弹确认框", @"hand.thumbsup", DHCommentLikeConfirmEnabled(), 202);
        return DHSettingsSwitchCell(tableView, @"点踩前确认", @"评论点踩前先弹确认框", @"hand.thumbsdown", DHCommentDislikeConfirmEnabled(), 203);
    }
    NSArray *titles = @[@"AI 蓝字", @"私信蓝字", @"链接蓝字", @"播放蓝字", @"对话蓝字", @"纯蓝色"];
    NSArray *details = @[@"《文字》·AI 气泡标识", @"【文字】·纸飞机标识", @"{文字}·链条标识", @"<文字>·播放标识", @"「文字」·双对话气泡标识", @"全部蓝字用纯蓝色"];
    return DHSettingsSwitchCell(tableView, titles[indexPath.row], details[indexPath.row], @"paintbrush", DHBlueSymbolEnabled(indexPath.row), 242 + indexPath.row);
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 1) {
        [self dhPickSortMode];
    } else if (indexPath.section == 2) {
        [self dhPickPublishStyle];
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
- (void)dhPickPublishStyle {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"发布样式" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *values = @[@"default", @"ai", @"dm", @"link", @"play", @"chat", @"pure"];
    for (NSString *value in values) {
        NSString *title = DHPublishStyleDisplayName(value);
        if ([value isEqualToString:DHPublishStyle()]) title = [@"✓ " stringByAppendingString:title];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [DHDefaults() setObject:value forKey:@"DouyinHelperCommentPublishStyle"];
            [DHDefaults() synchronize];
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
    DHMatchWindowAppearanceForVC(self);
    self.title = @"顶部频道";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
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
    [DHDefaults() synchronize];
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
    DHMatchWindowAppearanceForVC(self);
    self.title = @"作品长按菜单";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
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
    [DHDefaults() synchronize];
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
    DHMatchWindowAppearanceForVC(self);
    self.title = @"评论长按菜单";
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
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
    [DHDefaults() synchronize];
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
    id stored = [DHDefaults() objectForKey:@"DouyinHelperTopChannelCatalog"];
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
        [DHDefaults() synchronize];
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
    [DHDefaults() synchronize];
}

// ---------- v1.16 (item 3): long-press menu catalogs (DYKiller LongPressMenu) ----------
static NSArray *DHMenuCatalogForKey(NSString *key) {
    id stored = [DHDefaults() objectForKey:key];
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
        [DHDefaults() synchronize];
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

// ---------- v1.16 (item 3): fullscreen (DYKiller VideoFullscreen, simplified) ----------
// Only the Merge video container is adjusted (DYKiller also adjusts
// the PlayInteraction HUD and tab-bar immersion — not ported).
static Class DHMergeClassCached(void) {
    static Class cls = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"AWEDPlayerViewController_Merge"); });
    return cls;
}

static UIView *DHCellContentViewOf(UIView *view) {
    @try {
    static Class contentCls = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ contentCls = NSClassFromString(@"UITableViewCellContentView"); });
    if (!contentCls) return nil;
    for (NSUInteger i = 0; view && i < 12; i++) {
        if ([view isKindOfClass:contentCls]) return view;
        view = view.superview;
    }
    return nil;

    } @catch (NSException *e) { return nil; }
}

static CGFloat DHFullCellHeight(UIView *view) {
    @try {
    UIView *contentView = DHCellContentViewOf(view.superview);
    return contentView ? CGRectGetHeight(contentView.bounds) : 0.0;

    } @catch (NSException *e) { return 0.0; }
}

static BOOL DHMergeCanCoverScreen(id merge) {
    @try {
    Class mergeCls = DHMergeClassCached();
    if (!mergeCls || ![merge isKindOfClass:mergeCls]) return NO;
    id model = DHValueForKeySafe(merge, @"model");
    if ([DHValueForKeySafe(model, @"awemeType") integerValue] == 68) return NO;
    if ([DHValueForKeySafe(merge, @"hasInlandscape") boolValue]) return NO;
    if ([merge respondsToSelector:@selector(isInLandscapeFeedStatus)]) {
        BOOL (*msgSendBOOL)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
        if (msgSendBOOL(merge, @selector(isInLandscapeFeedStatus))) return NO;
    }
    id video = DHValueForKeySafe(model, @"video");
    double w = [DHValueForKeySafe(video, @"width") doubleValue];
    double h = [DHValueForKeySafe(video, @"height") doubleValue];
    return w <= 0.0 || h <= 0.0 || (h / w) >= 1.70;

    } @catch (NSException *e) { return NO; }
}

static CGRect DHFullscreenTargetFrame(UIView *view) {
    @try {
    if (!DHV124FullscreenEnabled()) return CGRectNull;
    if (!dhFullscreenOnCached) return CGRectNull;
    // v1.19 (item 7, DYKiller DKVideoGeometry): ALL Merge containers
    // take the parent bounds — this is what suppresses the comment
    // shrink. Only coverable videos are stretched to the full cell
    // height; non-coverable videos keep the parent height.
    Class mergeCls = DHMergeClassCached();
    if (!mergeCls || ![view.nextResponder isKindOfClass:mergeCls]) return CGRectNull;
    UIWindow *window = view.window;
    if (window && window.windowLevel != UIWindowLevelNormal) return CGRectNull;
    UIView *parent = view.superview;
    if (!parent) return CGRectNull;
    CGFloat width = CGRectGetWidth(parent.bounds);
    CGFloat height = CGRectGetHeight(parent.bounds);
    if (width <= 0.0 || height <= 0.0) return CGRectNull;
    if (DHMergeCanCoverScreen(view.nextResponder)) {
        CGFloat full = DHFullCellHeight(view);
        if (full > height) height = full;
    }
    return CGRectMake(0.0, 0.0, width, height);

    } @catch (NSException *e) { return CGRectNull; }
}

static CGFloat DHAbsCGFloat(CGFloat v) { return v < 0 ? -v : v; }

static BOOL DHRectsClose(CGRect a, CGRect b) {
    return DHAbsCGFloat(CGRectGetMinX(a) - CGRectGetMinX(b)) <= 0.5 &&
        DHAbsCGFloat(CGRectGetMinY(a) - CGRectGetMinY(b)) <= 0.5 &&
        DHAbsCGFloat(CGRectGetWidth(a) - CGRectGetWidth(b)) <= 0.5 &&
        DHAbsCGFloat(CGRectGetHeight(a) - CGRectGetHeight(b)) <= 0.5;
}

// v1.17 (item 1): re-nail the Merge container to full frame on demand
// (comment panel open, video change). The v1.16 setFrame: hook only
// fires when Douyin writes a different frame — when the video is
// shrunk by a layout pass that never touches the Merge root view's
// frame, nothing re-nails it. This walks the key window for the
// Merge VC's own view (nextResponder) and applies the target frame.
// v1.19 (item 7): DHFullscreenRenail (v1.17) deleted — diagnosis
// proved it ran 0 times (the window walk never found the Merge
// container). DYKiller replaces it: Merge pin via setFrame: +
// willDisplay + layout, and the feed-table stretch below.

// ---------- v1.16 (item 3): publish time & region (DYKiller PublishInfo, simplified) ----------
// No GeoNames, no city-code tables: time from createTime, region from
// ipAttribution (minus the "IP属地：" prefix), falling back to region.
static const char kDHPublishBaseTextKey = 0;
static const char kDHPublishBaseWidthKey = 0;

static NSHashTable *DHPublishElements(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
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
        if (!region.length) {
            id r = DHValueForKeySafe(model, @"region");
            if ([r isKindOfClass:[NSString class]]) region = r;
        }
        if (!region.length) {
            id c = DHValueForKeySafe(model, @"cityCode");
            if ([c isKindOfClass:[NSString class]]) region = c;
        }
        if (region.length) [parts addObject:region];
    }
    if (!parts.count) return nil;
    return [parts componentsJoinedByString:@" · "];
}

static void DHPublishInfoApplyToElement(id element) {
    if (!element) return;
    UILabel *label = DHValueForKeySafe(element, @"timestampLabel");
    if (![label isKindOfClass:[UILabel class]]) return;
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
        NSString *base = objc_getAssociatedObject(element, &kDHPublishBaseTextKey);
        if (base) {
            if (![label.text isEqualToString:base]) label.text = base;
            objc_setAssociatedObject(element, &kDHPublishBaseTextKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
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
static double dhDurationLastTime = 0;
static double dhDurationLastDuration = 0;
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
        dhDurationProbe = [NSString stringWithFormat:@"视频时长 已更新=%ld次 最近=%@ / %@", (long)dhDurationAppliedCount, elapsed, total];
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
        dhDurationInlineProbe = [NSString stringWithFormat:@"两端 同行放不下，已回退下方（%ld次）", (long)dhDurationInlineFallbackCount];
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
    dhDurationLastTime = time;
    dhDurationLastDuration = duration;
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
static BOOL DHToggleFullscreen(void) {
    BOOL on = !DHFullscreenEnabled();
    [DHDefaults() setBool:on forKey:@"DouyinHelperVideoFullscreen"];
    [DHDefaults() synchronize];
    dhFullscreenOnCached = on;
    DHShowToast(on ? @"全屏显示已开启" : @"全屏显示已关闭");
    return YES;
}
static BOOL DHToggleDuration(void) {
    NSInteger style = DHDurationStyle();
    NSInteger next = (style == 0) ? 1 : 0;
    [DHDefaults() setInteger:next forKey:@"DouyinHelperShowVideoDurationStyle"];
    [DHDefaults() synchronize];
    DHProgressRefreshAll();
    DHDurationRefreshAll();
    DHShowToast(next == 0 ? @"视频时长已关闭" : [NSString stringWithFormat:@"视频时长：%@", DHDurationStyleName(next)]);
    return YES;
}
static BOOL DHTogglePublishInfo(void) {
    BOOL on = !(DHShowPublishTimeEnabled() || DHShowPublishRegionEnabled());
    [DHDefaults() setBool:on forKey:@"DouyinHelperShowPublishTime"];
    [DHDefaults() setBool:on forKey:@"DouyinHelperShowPublishRegion"];
    [DHDefaults() synchronize];
    DHRefreshPublishInfo();
    DHShowToast(on ? @"发布时间与地区已开启" : @"发布时间与地区已关闭");
    return YES;
}
static BOOL DHToggleSort(void) {
    BOOL on = !DHCommentSortEnabled();
    [DHDefaults() setBool:on forKey:@"DouyinHelperCommentSortEnabled"];
    [DHDefaults() synchronize];
    if (on) DHApplyCurrentSort();
    DHShowToast(on ? @"评论排序已开启" : @"评论排序已关闭");
    return YES;
}
static BOOL DHToggleExpand(void) {
    BOOL on = !DHCommentExpandEnabled();
    [DHDefaults() setBool:on forKey:@"DouyinHelperCommentExpandEnabled"];
    [DHDefaults() synchronize];
    if (on) DHApplyCurrentSort();
    DHShowToast(on ? @"正文展开已开启" : @"正文展开已关闭");
    return YES;
}
static BOOL DHToggleClown(void) {
    BOOL on = !DHClownEnabled();
    [DHDefaults() setBool:on forKey:@"DouyinHelperClownEnabled"];
    [DHDefaults() synchronize];
    dhClownOn = on;
    DHShowToast(on ? @"变身小丑已开启" : @"变身小丑已关闭");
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
    [DHDefaults() synchronize];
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
        [DHDefaults() synchronize];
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
    // v1.18 (item 2): animated first, then still - the first
    // animated URL may itself be a static file, so the still
    // candidates stay in the chain instead of being dropped.
    NSMutableArray *all = [animated mutableCopy];
    [all addObjectsFromArray:still];
    return [all copy];
}

static void DHDownloadCandidatesToPhotos(NSArray<NSDictionary *> *candidates, BOOL isVideo, NSString *label, NSString *musicURL) {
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
    [DHDownloadHelperShared() dhEnqueueDownloadForBatch:batch urls:urls tags:tags isVideo:isVideo label:shortLabel tag:((NSDictionary *)candidates[0])[@"tag"] musicURL:musicURL];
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

static void DHDismissSortPanel(void) {
    if (dhSortSheetVC) {
        UIViewController *sheet = dhSortSheetVC;
        dhSortSheetVC = nil;
        if (sheet.presentingViewController) {
            @try { [sheet dismissViewControllerAnimated:YES completion:nil]; } @catch (NSException *e) {}
        }
    }
    if (dhSortPanelMask) { [dhSortPanelMask removeFromSuperview]; dhSortPanelMask = nil; }
    if (dhSortPanelTriangle) { [dhSortPanelTriangle removeFromSuperview]; dhSortPanelTriangle = nil; }
    if (dhSortPanelView) { [dhSortPanelView removeFromSuperview]; dhSortPanelView = nil; }
}

// v1.22 (item 3): sort panel restored to the v1.5 ORIGINAL — a plain
// UIAlertController actionSheet (title 评论排序, 5 modes + 取消,
// popover anchored on the sort button), exactly as v1.5 shipped it
// (commit f63314b35191). On this device the sheet renders as a
// floating liquid-glass block with darker grey capsule rows, bigger
// than the v1.8/v1.21 custom 210pt panel and anchored up-left of the
// button — that is the look in the user's 图三. The v1.14/v1.19 custom
// UIVisualEffectView rebuild (210pt, forced light, 24pt corners,
// systemGray5 rows) is deleted, not tweaked: every attempt to
// re-approximate the sheet drifted from it.
static void DHShowSortPanelFromButton(UIButton *sender) {
    if (!sender) return;
    DHDismissSortPanel();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"评论排序"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *modes = DHAllSortModes();
    NSString *current = DHSortMode();
    for (NSString *mode in modes) {
        NSString *title = DHSortModeDisplayName(mode);
        if ([mode isEqualToString:current]) title = [@"✓ " stringByAppendingString:title];
        UIAlertAction *action = [UIAlertAction actionWithTitle:title
            style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
                DHSetSortMode(mode);
                DHApplyCurrentSort();
                // v1.2 (B): re-apply 0.3s later in case the first
                // application was swallowed by an in-flight list update.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    DHApplyCurrentSort();
                });
            }];
        [sheet addAction:action];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sender) {
        sheet.popoverPresentationController.sourceView = sender;
        sheet.popoverPresentationController.sourceRect = sender.bounds;
    }
    UIViewController *vc = DHTopViewController();
    // v1.23: never present from a VC whose view is not in a window
    // (the comment panel can be mid-teardown when the button is hit).
    if (!vc || !vc.view.window) return;
    // v1.25 (item 5): presenting while another presentation is in
    // flight throws — skip and record instead of crashing.
    if (vc.presentedViewController) { dhSortPanelProbe = @"已有弹窗呈现中，跳过排序面板"; return; }
    dhSortSheetVC = sheet;
    @try { [vc presentViewController:sheet animated:YES completion:nil]; } @catch (NSException *e) { dhSortSheetVC = nil; }
    dhSortPanelProbe = [NSString stringWithFormat:@"面板 v1.5 UIAlertController actionSheet（系统液态玻璃）当前档=%@", DHSortModeDisplayName(current)];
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

// v1.18 (item 9): blur material from a trait, not the key
// window — the comment panel can carry a different trait
// than the key window, and the button must match its
// neighbours (the expand/close buttons) in the same panel.
static UIBlurEffect *DHEffectForTrait(UITraitCollection *trait) {
    if (@available(iOS 13.0, *)) {
        UIUserInterfaceStyle style = trait.userInterfaceStyle;
        if (style == UIUserInterfaceStyleUnspecified) style = DHWindowIsDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        return [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleDark ? UIBlurEffectStyleSystemMaterialDark : UIBlurEffectStyleSystemMaterialLight];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
}

// v1.17 (item 5): the sort button matches the expand/close button
// next to it — same size, same frosted material, icon in the system
// default colour (labelColor, never the green/teal accent), smaller
// arrow. The old button was a tinted disc (accent-coloured arrow on
// a translucent white/black base) and read as a grey disc in light
// mode and a black disc with a green arrow in dark mode.
// v1.18 (item 9): the material is read from the container's OWN
// traitCollection (falling back to the key window only before
// the container is in a hierarchy), and NO override is forced
// on the button any more — it inherits the panel's trait like
// its neighbours, so light mode is a light frosted base with a
// dark arrow and dark mode a dark base with a light arrow.
static void DHApplySortButtonAppearance(UIView *container, UIButton *btn) {
    if (!container) return;
    // No extra base colour under the blur — the disc look came from
    // the white/black translucent fill.
    container.backgroundColor = [UIColor clearColor];
    container.layer.borderColor = [UIColor separatorColor].CGColor;
    UIVisualEffectView *blur = nil;
    for (UIView *sub in container.subviews) {
        if ([sub isKindOfClass:[UIVisualEffectView class]]) { blur = (UIVisualEffectView *)sub; break; }
    }
    if (blur) blur.effect = DHEffectForTrait(container.traitCollection);
    if (btn) {
        btn.tintColor = [UIColor labelColor];
        [btn setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
    }
}

// v1.18 (item 9): the sort button container re-tints itself
// when the system switches light/dark (traitCollectionDidChange
// fires on the container because it inherits the panel's
// trait). The open sort panel + triangle are refreshed too —
// their effects were also picked once at creation.
@interface DHSortButtonContainerView : UIView
@end
@implementation DHSortButtonContainerView
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (![self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) return;
    DHApplySortButtonAppearance(self, DHSortInnerButton(self));
    // v1.22 (item 3): no custom panel/triangle any more — the v1.5
    // actionSheet handles trait changes itself.
}
@end

static void DHInstallSortButton(id innerVC) {
    if (!DHV124SortPanelEnabled()) return;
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
    // v1.25 (item 5): the delayed installs (0.4s/1.0s in the inner
    // VC's viewDidLoad, the generic fallback hook) can fire after
    // the panel left the window — installing into a detached view
    // is a crash vector. Skip and record.
    if (!rootView.window) { dhSortInstallProbe = @"面板未进窗口，跳过安装"; return; }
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
    DHApplySortButtonAppearance(container, sortBtn);
    dhSortButtonPositioned = NO;
    dhSortAnchorFrame = CGRectZero;
    container.hidden = !DHCommentSortEnabled();
    if ([innerVC respondsToSelector:@selector(currentTab)]) {
        @try {
            NSUInteger tab = (NSUInteger)[innerVC performSelector:@selector(currentTab)];
            NSLog(@"[DouyinHelper] comment currentTab=%lu", (unsigned long)tab);
        } @catch (NSException *e) {}
    }
    NSLog(@"[DouyinHelper] sort button installed in %@", NSStringFromClass([innerVC class]));
    DHRepositionSortButton();
}

static void DHRepositionSortButton(void) {
    if (!DHV124SortPanelEnabled()) return;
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
    if (!rootView.window) return;
    if (![container isDescendantOfView:rootView]) return;
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    NSArray<UIButton *> *topRow = DHFindTopRowButtons(rootView);
    UIButton *anchor = topRow.count >= 2 ? topRow[1] : topRow.firstObject;
    if (anchor && anchor.superview) {
        CGRect f = anchor.frame;
        if (anchor.superview != container.superview) {
            f = [anchor.superview convertRect:f toView:container.superview];
        }
        if (f.size.width > 0) {
            if (dhSortButtonPositioned && CGRectEqualToRect(f, dhSortAnchorFrame)) return;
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
    DHApplySortButtonAppearance(container, sortBtn);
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

static void DHApplyShareButtonsFrom(id vc, NSString *trigger) {
if (!vc) return;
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
NSLog(@"[DouyinHelper] share: found %lu buttons, could not identify pair", (unsigned long)candidates.count);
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
NSLog(@"[DouyinHelper] share: hiding '%@', widening '%@'", DHButtonTitle(createGroupBtn), DHButtonTitle(sendBtn));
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
dhShareApplyProbe = [NSString stringWithFormat:@"应用 %@：应用前 send宽=%.0f group宽=%.0f 头像栏 contact=%ld collection=%ld；应用后即刻 send宽=%.0f；0.3s复核 send宽=%.0f（目标%.0f，差%.0f，translatesAutoresizingMask=%d） 头像栏 contact=%ld collection=%ld 建群hidden=%@ send框=(%.0f,%.0f,%.0f,%.0f) 目标按钮数=%ld",
trigger?: @"?", sendBefore.size.width, groupBefore.size.width,
(long)contactBefore, (long)collectionBefore,
sendAfterWidth, s.frame.size.width, wantWidth, fabs(s.frame.size.width - wantWidth),
(int)s.translatesAutoresizingMaskIntoConstraints,
(long)contactAfter, (long)collectionAfter,
weakGroup.hidden ? @"是" : @"否", s.frame.origin.x, s.frame.origin.y, s.frame.size.width, s.frame.size.height,
(long)dhShareCandidatesFound];
(void)weakVC;
if (fabs(s.frame.size.width - wantWidth) > 1.0) {
NSLog(@"[DouyinHelper] share: widen reverted (now %.0f, want %.0f, translatesAutoresizingMask=%d)",
s.frame.size.width, wantWidth, (int)s.translatesAutoresizingMaskIntoConstraints);
}
});
}

// ---------- four-zone gestures ----------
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
    NSData *head = [fh readDataOfLength:16];
    [fh closeFile];
    if (head.length < 4) return nil;
    const unsigned char *b = (const unsigned char *)head.bytes;
    if (head.length >= 6 && memcmp(b, "GIF8", 4) == 0) return @"gif";
    if (head.length >= 12 && memcmp(b, "RIFF", 4) == 0 && memcmp(b + 8, "WEBP", 4) == 0) return @"webp";
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return @"png";
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return @"jpg";
    if (head.length >= 12 && memcmp(b + 4, "ftyp", 4) == 0) {
        if (memcmp(b + 8, "heic", 4) == 0 || memcmp(b + 8, "heix", 4) == 0 ||
            memcmp(b + 8, "heif", 4) == 0 || memcmp(b + 8, "mif1", 4) == 0) return @"heic";
        // v1.12: AVIF — see DHFileFormatForData.
        // v1.13: "vvic" brand (09:58:16 UTC report) is AVIF too.
        if (memcmp(b + 8, "avif", 4) == 0 || memcmp(b + 8, "avis", 4) == 0 ||
            memcmp(b + 8, "vvic", 4) == 0) return @"avif";
    }
    return nil;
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

// v1.17 (item 2): find the right-rail comment button view. Search
// order: (a) class name containing "Comment" in the right column;
// (b) right-column control whose tap action mentions "comment";
// (c) views whose VIEWMODEL class contains "Comment"; (d) position
// — the second action button down the right rail, skipping the
// author avatar. Returns nil when no candidate is found.
static UIView *DHFindCommentButton(UIView *interactionView, id aweme) {
    id vc = DHCurrentPlayInteractionVC(interactionView);
    if (!vc || ![vc isKindOfClass:[UIViewController class]]) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：找不到当前播放页控制器", DHAwemeID(aweme)];
        return nil;
    }
    UIView *root = [(UIViewController *)vc view];
    if (!root) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：播放页无 view", DHAwemeID(aweme)];
        return nil;
    }
    CGFloat w = root.bounds.size.width;
    NSMutableArray *cands = [NSMutableArray array];
    NSMutableArray *commentViews = [NSMutableArray array];
    DHCollectViewsWithNameSubstring(root, @"Comment", commentViews);
    for (UIView *cand in commentViews) {
        CGPoint c = [cand.superview convertPoint:cand.center toView:root];
        if (c.x < w * 0.6) continue; // right column only
        [cands addObject:cand];
    }
    if (!cands.count) {
        NSMutableArray *controls = [NSMutableArray array];
        DHFindViewsOfClass(root, [UIControl class], controls);
        for (UIControl *ctl in controls) {
            CGPoint c = [ctl.superview convertPoint:ctl.center toView:root];
            if (c.x < w * 0.7) continue;
            for (id target in ctl.allTargets) {
                NSArray *actions = [ctl actionsForTarget:target forControlEvent:UIControlEventTouchUpInside];
                for (NSString *sel in actions) {
                    if ([[sel lowercaseString] containsString:@"comment"]) { [cands addObject:ctl]; break; }
                }
                if (cands.count && cands.lastObject == ctl) break;
            }
        }
    }
    if (!cands.count) {
        NSMutableArray *all = [NSMutableArray array];
        DHFindViewsOfClass(root, [UIView class], all);
        for (UIView *v in all) {
            id vm = DHValueForKeySafe(v, @"viewModel");
            if (!vm) vm = DHIvarValue(v, "viewModel");
            if (vm && [NSStringFromClass([vm class]) containsString:@"Comment"]) {
                CGPoint c = [v.superview convertPoint:v.center toView:root];
                if (c.x < w * 0.6) continue;
                [cands addObject:v];
            }
        }
    }
    if (!cands.count) {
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
        NSMutableArray *actionButtons = [NSMutableArray array];
        for (UIControl *ctl in right) {
            NSString *low = [NSStringFromClass([ctl class]) lowercaseString];
            if ([low containsString:@"avatar"] || [low containsString:@"head"]) continue;
            [actionButtons addObject:ctl];
        }
        if (actionButtons.count >= 2) [cands addObject:actionButtons[1]];
    }
    if (!cands.count) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：右栏未找到评论按钮（Comment 视图 %lu 个）", DHAwemeID(aweme), (unsigned long)commentViews.count];
        return nil;
    }
    return cands[0];
}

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

// v1.18 (item 1): black-block probe. 0.5s after the comment panel
// opens, look at the band above the panel top and at the HUD top
// cover DYKiller documents ("评论展开时 HUD 顶部会插入安全区高
// 的纯黑遮罩"): an exact-UIView, opaque, black, full-width,
// safe-area-high view at the HUD top. Our own sort UI (button
// container / panel / mask / triangle) is clear, not black - the
// probe names it explicitly if it ever shows up black, so a
// misread cannot hide behind "ours". Also records whether the
// Merge container is shorter than its fullscreen target (the
// video-shrink gap shows the black player background there).
static BOOL DHColorIsOpaqueBlack(UIColor *color) {
    if (![color isKindOfClass:[UIColor class]]) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return NO;
    return a >= 0.95 && r < 0.08 && g < 0.08 && b < 0.08;
}
static char kDHBlackCoverHiddenKey;
static char kDHCommentBlackCoverHiddenKey; // v1.25 (item 4): comment-panel hide, separate from the fullscreen sync's key.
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
static void DHHUDStatusBarCoverSync(id interactionVC) {
    // Hide Douyin's HUD-top black cover while fullscreen is on
    // (the video does not shrink, so the cover reads as a black
    // band); restore it when fullscreen is off.
    if (!DHV124FullscreenEnabled()) { DHHUDStatusBarCoverRestore(interactionVC); return; }
    UIView *hudView = [interactionVC isKindOfClass:[UIViewController class]] ? [(UIViewController *)interactionVC view] : nil;
    if (!hudView) return;
    if (DHFullscreenEnabled()) {
        UIView *cover = DHFindHUDStatusBarCover(hudView);
        if (cover) {
            if (!cover.hidden) dhBlackBlockHiddenCount++;
            cover.hidden = YES;
            objc_setAssociatedObject(cover, &kDHBlackCoverHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    DHHUDStatusBarCoverRestore(interactionVC);
}
static void DHHUDStatusBarCoverRestore(id interactionVC) {
    UIView *hudView = [interactionVC isKindOfClass:[UIViewController class]] ? [(UIViewController *)interactionVC view] : nil;
    if (!hudView) return;
    for (UIView *view in hudView.subviews) {
        if (!objc_getAssociatedObject(view, &kDHBlackCoverHiddenKey)) continue;
        view.hidden = NO;
        objc_setAssociatedObject(view, &kDHBlackCoverHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
// v1.25 (item 4): restore only the covers the comment probe hid
// (kDHCommentBlackCoverHiddenKey) in the current interaction VC's
// view — the fullscreen sync's covers (kDHBlackCoverHiddenKey) are
// untouched, so the two hiders never fight.
static void DHCommentBlackCoverRestore(void) {
    id ivc = DHCurrentPlayInteractionVC(DHKeyWindow());
    UIView *hudView = [ivc isKindOfClass:[UIViewController class]] ? [(UIViewController *)ivc view] : nil;
    if (!hudView) return;
    for (UIView *view in hudView.subviews) {
        if (!objc_getAssociatedObject(view, &kDHCommentBlackCoverHiddenKey)) continue;
        view.hidden = NO;
        objc_setAssociatedObject(view, &kDHCommentBlackCoverHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static void DHProbeCommentTopBlackBlock(void) {
    UIWindow *win = DHKeyWindow();
    if (!win) { dhCommentBlackBlockProbe = @"黑块探查：无 keyWindow"; return; }
    // Panel top: the comment container VC's view in window coords.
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
    // HUD-top cover (DYKiller signature) in the interaction view.
    id ivc = DHCurrentPlayInteractionVC(win);
    UIView *hudView = [ivc isKindOfClass:[UIViewController class]] ? [(UIViewController *)ivc view] : nil;
    UIView *cover = DHFindHUDStatusBarCover(hudView);
    // v1.25 (item 4): the v1.23 report proved the HUD top black
    // cover exists and is visible (62pt) but was hidden 0 times —
    // DHHUDStatusBarCoverSync only hides it while fullscreen is on,
    // and the user's report had fullscreen off. Hide it here when
    // the comment panel is open, regardless of fullscreen.
    if (cover && !cover.hidden) {
        cover.hidden = YES;
        objc_setAssociatedObject(cover, &kDHCommentBlackCoverHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        dhBlackBlockHiddenCount++;
    }
    NSString *coverInfo = cover ? [NSString stringWithFormat:@"HUD顶栏黑盖存在%@（高%.0f）", cover.hidden ? @"（已隐藏）" : @"（可见！）", CGRectGetHeight(cover.frame)] : @"HUD顶栏黑盖无";
    // Merge container vs fullscreen target (shrink gap).
    NSString *mergeInfo = @"Merge未见";
    Class mergeCls = DHMergeClassCached();
    if (mergeCls) {
        NSMutableArray *all = [NSMutableArray array];
        DHFindViewsOfClass(win, [UIView class], all);
        for (UIView *v in all) {
            if (![v.nextResponder isKindOfClass:mergeCls]) continue;
            CGRect target = DHFullscreenTargetFrame(v);
            if (CGRectIsNull(target)) continue;
            CGFloat gap = CGRectGetHeight(target) - CGRectGetHeight(v.frame);
            mergeInfo = [NSString stringWithFormat:@"Merge高%.0f 目标高%.0f 缺口%.0f", CGRectGetHeight(v.frame), CGRectGetHeight(target), gap];
            break;
        }
    }
    // Band scan: 140pt above the panel top to 8pt into the panel.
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
            else if (mergeCls && [v.nextResponder isKindOfClass:mergeCls]) kind = @"Merge容器";
            else kind = cn;
        }
        [cands addObject:[NSString stringWithFormat:@"%@ %@ (%.0f,%.0f %.0fx%.0f)", kind, NSStringFromClass([v class]), CGRectGetMinX(wf), CGRectGetMinY(wf), CGRectGetWidth(wf), CGRectGetHeight(wf)]];
        if (cands.count >= 6) break;
    }
    dhCommentBlackBlockProbe = [NSString stringWithFormat:@"面板顶y=%.0f %@；%@；黑块候选%ld个：%@",
        panelTop, coverInfo, mergeInfo, (long)cands.count,
        cands.count ? [cands componentsJoinedByString:@"；"] : @"无"];
}

// v1.18 (item 1): open comments FAST. v1.17 tried 4 paths in the
// wrong order and waited a fixed 0.5s after EACH dispatch.
// v1.25 (item 2): order reverted to v1.14's — (0) simulated tap on
// the current page's right-rail comment button (physically bound
// to the current video, so it cannot open a stale video's
// comments); (1) interactor.commentViewModel
// onCommentButtonClicked:; (2) interactor onCommentButtonClicked:;
// (3) performCommentAction LAST, with the same freshness check
// steps 1-2 have (v1.18's performCommentAction-first order is what
// broke follow-the-video: step 0 almost always "succeeded" and the
// later paths never ran). The button is resolved lazily, only for
// steps 0-2. After a dispatch, poll DHCommentPanelVisibleNow()
// every 0.1s (max 0.4s) instead of one fixed 0.5s wait, and move
// on the moment a step fails. Immediate feedback is the medium
// haptic DHHandleGestureAtPoint fires synchronously at trigger
// (it runs right after DHPerformGestureAction returns YES), so
// no second haptic is added here. Latency from trigger to panel
// visible is recorded in dhCommentOpenLatencyMs.
// v1.22 (item 2): the reload helpers use these five statics, so they
// are declared HERE, before DHFindCommentContainerVC /
// DHForceReloadCommentPanel (C requires declaration before use).
static NSString *dhCommentOpenExpectedAid = nil;
static NSTimeInterval dhCommentOpenLastReloadAt = 0;
static __weak UIView *dhCommentOpenRetryView = nil;
static __weak id dhCommentOpenRetrySource = nil;
static NSString *dhCommentOpenStaleNote = nil;
// v1.22 (item 2, DYKiller DKDoubleTapComment做法): 强制重载评论面板 —
// 先关掉当前面板，再用重新取到的当前视频 aweme 重开一次。5 秒内同一
// 视频最多重载 1 次（打开时和打开后 0.5 秒的校验都会调这里，按时间窗限
// 流，不会来回重载；换视频不受限）。
// v1.25 (item 5): never reload a panel the user already closed —
// the 0.3s reopen block re-checks the panel is still gone and the
// retry view is still in a window before reopening.
static UIViewController *DHFindCommentContainerVC(void) {
    UIViewController *vc = DHKeyWindow().rootViewController;
    NSInteger hops = 0;
    while (vc && hops++ < 12) {
        NSString *name = NSStringFromClass([vc class]);
        if ([name containsString:@"AWECommentContainerViewController"]) return vc;
        for (UIViewController *child in vc.childViewControllers) {
            if ([NSStringFromClass([child class]) containsString:@"AWECommentContainerViewController"]) return child;
        }
        vc = vc.presentedViewController;
    }
    return nil;
}
static void DHForceReloadCommentPanel(void) {
    if (!DHV124CommentOpenEnabled()) return;
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHForceReloadCommentPanel(); }); return; }
    // v1.25 (item 5): never dismiss/reopen a panel the user already closed.
    if (!DHCommentPanelVisibleNow()) {
        dhCommentVerifyProbe = [dhCommentVerifyProbe ?: @"" stringByAppendingString:@"（面板已关，跳过重载）"];
        DHResetCommentSortCache();
        return;
    }
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSString *aid = dhCommentOpenExpectedAid;
    // v1.25 (item 2): the 5s throttle is per-video now — a confirmed
    // mismatch on a NEW video must not be blocked by a reload of the
    // previous one.
    if (now - dhCommentOpenLastReloadAt < 5.0 && [aid isEqualToString:dhCommentOpenLastReloadAid ?: @""]) {
        dhCommentVerifyProbe = [dhCommentVerifyProbe ?: @"" stringByAppendingString:@"（5秒内已重载过同一视频，不再重载）"];
        DHResetCommentSortCache();
        return;
    }
    dhCommentOpenLastReloadAt = now;
    dhCommentOpenLastReloadAid = [aid copy];
    UIViewController *container = DHFindCommentContainerVC();
    UIView *retryView = dhCommentOpenRetryView;
    id retrySource = dhCommentOpenRetrySource;
    if (!container || !retryView) { DHResetCommentSortCache(); return; }
    DHResetCommentSortCache();
    @try {
        [container dismissViewControllerAnimated:NO completion:^{
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                // v1.25 (item 5): the user may have closed the panel
                // (or another panel opened) during the 0.3s wait —
                // do not reopen into a stale retry view.
                if (DHCommentPanelVisibleNow()) return;
                UIView *view = dhCommentOpenRetryView ?: retryView;
                if (!view || !view.window) return;
                id source = dhCommentOpenRetrySource ?: retrySource;
                id vc = DHCurrentPlayInteractionVC(view);
                id freshAweme = vc ? DHValueForAwemeModel(vc) : nil;
                if (!freshAweme || !DHValidateAweme(freshAweme)) return;
                dhCommentOpenEntryOverride = [NSString stringWithFormat:@"强制重载重开 awemeId=%@", DHAwemeID(freshAweme)];
                DHOpenCommentChain(freshAweme, view, source);
            });
        }];
    } @catch (NSException *e) { DHResetCommentSortCache(); }
}
static NSInteger dhCommentOpenChainID = 0;
static void DHOpenCommentChainSucceeded(NSString *method, NSString *aid) {
    NSString *lat = @"";
    if (dhCommentOpenTriggerAt > 0) {
        dhCommentOpenLatencyMs = ([[NSDate date] timeIntervalSince1970] - dhCommentOpenTriggerAt) * 1000.0;
        lat = [NSString stringWithFormat:@" 耗时%.0fms", dhCommentOpenLatencyMs];
    }
    dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=%@ 面板已出现%@", aid, method, lat];
    dhCommentOpenVerifyProbe = dhCommentOpenProbe;
    // v1.18 (item 11): the sort session is really established by
    // aweme id - the chain knows the id at gesture time, so capture
    // it here instead of hoping the panel's list VC carries one.
    if (aid.length && ![aid isEqualToString:@"?"]) {
        dhCommentPanelOpenedAwemeId = aid;
        dhSortSessionProbe = [NSString stringWithFormat:@"手势打开评论 awemeId=%@", aid];
    }
    DHRecordGestureEvent([NSString stringWithFormat:@"打开评论 面板已打开（%@%@）", method, lat]);
    DHVerifyCommentPanelAweme(@"打开时");
    // v1.25 (item 2): 1s after open, run the triple check (panel id /
    // list fingerprint / current video id) — the 0.5s id-only check
    // above cannot see a stale list inside a correctly-identified panel.
    dhCommentTriplePending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHVerifyCommentPanelTriple(@"打开后1秒");
    });
    // v1.18 (item 1): 0.5s after the panel opens, probe the black
    // region at the panel top and record its source.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHProbeCommentTopBlackBlock();
    });
}
// v1.19 (item 3): verify the panel shows the current video's
// comments. The comment list VC/VM is reused across videos, so a
// stale write-back can leave the previous video's comments on
// screen after a swipe. Compare the panel's aweme id (container
// model / listVC / pageContext / VM) with the video playing now
// (validated interactor model). On mismatch (v1.22), FORCE-RELOAD
// the panel with the current video (dismiss + re-open once, max 1
// per 5s per video) instead of only clearing the sort cache and
// re-applying the stale list. The 0.5s post-open probe records both
// ids in the diagnosis.
// v1.25 (item 2): the open-time capture is NO LONGER a valid side
// of the comparison — both sides fell back to it, which is why the
// v1.23 report showed 18 "一致" while the list was stale. A
// fallback id now records "未判定", never "一致".
// v1.25 (item 5): a delayed callback must not verify (and reload)
// a panel the user already closed.
static void DHVerifyCommentPanelAweme(NSString *source) {
    @try {
    if (!DHV124CommentOpenEnabled()) return;
    // v1.25 (item 5): a 0.5s delayed callback must not touch a panel
    // the user already closed — a verify on a closed panel could
    // mismatch and force-reload (dismiss + reopen) a panel the user
    // just dismissed.
    if (!DHCommentPanelVisibleNow()) {
        dhCommentCallbackProbe = [NSString stringWithFormat:@"%@ 回调时面板已关，未判定", source ?: @"?"];
        return;
    }
    dhCommentVerifyCount++;
    NSString *panelAid = DHCommentPanelAwemeID();
    NSString *panelVia = dhCommentPanelAwemeVia ?: @"?";
    id curAweme = dhInteractor ? DHValueForAwemeModel(dhInteractor) : nil;
    NSString *curAid = (curAweme && DHValidateAweme(curAweme)) ? DHAwemeID(curAweme) : nil;
    NSString *curVia = @"interactor";
    if (!curAid.length && dhCommentOpenExpectedAid.length) { curAid = dhCommentOpenExpectedAid; curVia = @"fallback预期"; }
    NSString *stale = dhCommentOpenStaleNote.length ? [@"；" stringByAppendingString:dhCommentOpenStaleNote] : @"";
    if (!panelAid.length || !curAid.length) {
        dhCommentVerifyProbe = [NSString stringWithFormat:@"%@ 面板=%@(%@) 当前=%@(%@)（有取不到的，未判定）%@", source ?: @"?", panelAid ?: @"?", panelVia, curAid ?: @"?", curVia, stale];
        return;
    }
    // v1.25 (item 2): a fallback id is not evidence — the v1.23
    // "校验 18 次，不一致 0 次" was vacuous because both sides fell
    // back to the same open-time capture. Never count it as 一致
    // and never force-reload on it either.
    if ([panelVia hasPrefix:@"fallback"] || [curVia hasPrefix:@"fallback"]) {
        dhCommentVerifyProbe = [NSString stringWithFormat:@"%@ 面板=%@(%@) 当前=%@(%@) 未判定（来源=fallback）%@", source ?: @"?", panelAid, panelVia, curAid, curVia, stale];
        return;
    }
    if ([panelAid isEqualToString:curAid]) {
        dhCommentVerifyProbe = [NSString stringWithFormat:@"%@ 面板=%@(%@) 当前=%@(%@) 一致%@", source ?: @"?", panelAid, panelVia, curAid, curVia, stale];
        return;
    }
    dhCommentVerifyMismatchCount++;
    dhCommentVerifyProbe = [NSString stringWithFormat:@"%@ 面板=%@(%@) 当前=%@(%@) 不一致，强制重载面板%@", source ?: @"?", panelAid, panelVia, curAid, curVia, stale];
    DHForceReloadCommentPanel();

    } @catch (NSException *e) { return; }
}
// v1.25 (item 2): list fingerprint — comments carry no parent-video
// id (AWECommentModel has no aweme field), so the list's identity
// is its section count + its first comment's id. A stale list shows
// the previous video's fingerprint.
static NSString *DHCommentListFingerprint(void) {
    id vm = dhCurrentVM ?: dhOriginalVM;
    if (!vm) return nil;
    NSArray *sections = nil;
    @try { sections = [vm sectionViewModelsArray]; } @catch (NSException *e) { return nil; }
    if (![sections isKindOfClass:[NSArray class]]) return nil;
    NSString *firstCid = nil;
    if (sections.count) {
        id model = DHCommentModelFromSectionVM(sections[0]);
        id cid = model ? DHValueForKeySafe(model, @"commentID") : nil;
        if ([cid isKindOfClass:[NSString class]]) firstCid = cid;
        else if ([cid isKindOfClass:[NSNumber class]]) firstCid = [cid stringValue];
    }
    return [NSString stringWithFormat:@"%lu条·首评%@",
        (unsigned long)sections.count, firstCid ?: @"?"];
}
// v1.25 (item 2): the triple check — panel id (container model),
// list fingerprint, and the current video id read fresh from the
// playing page (never dhInteractor, which is last-wins global and
// preloaded neighbours set it too). Any side that cannot be read
// live is "未判定", never "一致". On a live mismatch, force-reload
// the list itself.
static void DHVerifyCommentPanelTriple(NSString *source) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHVerifyCommentPanelTriple(source); }); return; }
    dhCommentTriplePending = NO;
    if (!DHV124CommentOpenEnabled()) return;
    if (!DHCommentPanelVisibleNow()) {
        dhCommentCallbackProbe = [NSString stringWithFormat:@"%@ 三元校验回调时面板已关，未判定", source ?: @"?"];
        return;
    }
    NSString *panelAid = DHCommentPanelAwemeID();
    NSString *panelVia = dhCommentPanelAwemeVia ?: @"?";
    NSString *fingerprint = DHCommentListFingerprint();
    UIView *win = DHKeyWindow();
    id freshVC = DHCurrentPlayInteractionVC(win);
    id freshAweme = freshVC ? DHValueForAwemeModel(freshVC) : nil;
    NSString *curAid = (freshAweme && DHValidateAweme(freshAweme)) ? DHAwemeID(freshAweme) : nil;
    if (!panelAid.length || !fingerprint.length || !curAid.length || [panelVia hasPrefix:@"fallback"]) {
        dhCommentTripleProbe = [NSString stringWithFormat:@"%@ 面板=%@(%@) 列表=%@ 当前=%@ 未判定（有取不到的/来源=fallback）",
            source ?: @"?", panelAid ?: @"?", panelVia, fingerprint ?: @"?", curAid ?: @"?"];
        return;
    }
    if ([panelAid isEqualToString:curAid]) {
        dhCommentTripleProbe = [NSString stringWithFormat:@"%@ 面板=%@ 列表=%@ 当前=%@ 三者一致", source ?: @"?", panelAid, fingerprint, curAid];
        return;
    }
    dhCommentTripleProbe = [NSString stringWithFormat:@"%@ 面板=%@ 列表=%@ 当前=%@ 不一致，强制重载列表", source ?: @"?", panelAid, fingerprint, curAid];
    DHForceReloadCommentPanel();
}
static void DHOpenCommentChainPoll(NSInteger step, NSString *method, NSString *aid, UIView *interactionView, id sourceObj, id interactor, NSInteger ticksLeft);
static void DHOpenCommentChainStep(NSInteger step, NSString *aid, UIView *interactionView, id sourceObj, id interactor) {
    static NSArray<NSString *> *stepNames = nil;
    if (!stepNames) {
        stepNames = @[@"模拟点击评论按钮",
                      @"interactor.commentViewModel onCommentButtonClicked:",
                      @"interactor onCommentButtonClicked:",
                      @"performCommentAction"];
    }
    if (step < 0 || step > 3) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=全部失败 面板未出现", aid];
        dhCommentOpenVerifyProbe = dhCommentOpenProbe;
        dhLastActionFailure = @"打开评论失败：试了 4 种方法，评论面板都没出现";
        DHRecordGestureEvent(@"打开评论 全部失败（4 种方法，面板未出现）");
        DHShowToast(dhLastActionFailure);
        return;
    }
    NSString *method = stepNames[step];
    BOOL dispatched = NO;
    if (step == 0) {
        // v1.25 (item 2): simulated tap FIRST again (v1.14) — the
        // button belongs to the current video's page, so tapping it
        // can only open the current video's comments.
        dispatched = DHOpenCommentBySimulatedTap(interactionView, nil);
        if (!dispatched) dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败", aid];
    } else if (step == 1 || step == 2) {
        // Lazy button: only resolve the tree walk when a step needs it.
        UIView *button = DHFindCommentButton(interactionView, nil);
        // v1.22 (item 2): the chain is async (0.1s polls) — by the time
        // this step runs the user may have swiped. Re-read the
        // interactor's model id fresh; if it no longer matches the
        // video this chain opened for, skip to the next step instead
        // of calling into a stale viewModel/interactor.
        if (interactor) {
            id freshModel = DHValueForKeySafe(interactor, @"model");
            NSString *freshId = (freshModel && DHValidateAweme(freshModel)) ? DHAwemeID(freshModel) : nil;
            if (freshId.length && ![freshId isEqualToString:aid]) {
                dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=%@ 已过期（interactor现为%@），跳过", aid, method, freshId];
                DHOpenCommentChainStep(step + 1, aid, interactionView, sourceObj, nil);
                return;
            }
        }
        if (step == 1) {
            id commentVM = interactor ? DHValueForKeySafe(interactor, @"commentViewModel") : nil;
            if (commentVM && [commentVM respondsToSelector:@selector(onCommentButtonClicked:)]) {
                @try { [commentVM onCommentButtonClicked:button]; dispatched = YES; } @catch (NSException *e) {
                    dhLastActionFailure = [NSString stringWithFormat:@"评论 viewModel 调用异常：%@", e.reason ?: e.name];
                }
            }
        } else if (interactor && [interactor respondsToSelector:@selector(onCommentButtonClicked:)]) {
            @try { [interactor onCommentButtonClicked:button]; dispatched = YES; } @catch (NSException *e) {
                dhLastActionFailure = [NSString stringWithFormat:@"评论 interactor 调用异常：%@", e.reason ?: e.name];
            }
        }
    } else {
        // v1.25 (item 2): performCommentAction LAST again (v1.14's
        // warning: calling it on a possibly-reused controller is how
        // a stale video's comments open) — with the same freshness
        // check steps 1-2 have: re-read the VC's model id and skip
        // the step when it no longer matches this chain's video.
        id vc = DHInteractionVCFromObject(sourceObj);
        if (!vc) vc = DHCurrentPlayInteractionVC(interactionView);
        if (vc) {
            id vcModel = DHValueForAwemeModel(vc);
            NSString *vcId = (vcModel && DHValidateAweme(vcModel)) ? DHAwemeID(vcModel) : nil;
            if (vcId.length && ![vcId isEqualToString:aid]) {
                dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=%@ 已过期（播放页现为%@），跳过", aid, method, vcId];
                DHOpenCommentChainStep(step + 1, aid, interactionView, sourceObj, nil);
                return;
            }
        }
        if (vc && [vc respondsToSelector:@selector(performCommentAction)]) {
            @try { [vc performCommentAction]; dispatched = YES; } @catch (NSException *e) {}
        }
    }
    if (!dispatched) {
        // This path could not even dispatch - try the next one at once.
        DHOpenCommentChainStep(step + 1, aid, interactionView, sourceObj, interactor);
        return;
    }
    dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=%@（已派发，验证中）", aid, method];
    DHOpenCommentChainPoll(step, method, aid, interactionView, sourceObj, interactor, 3);
}
static void DHOpenCommentChainPoll(NSInteger step, NSString *method, NSString *aid, UIView *interactionView, id sourceObj, id interactor, NSInteger ticksLeft) {
    NSInteger myID = dhCommentOpenChainID;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (myID != dhCommentOpenChainID) return; // superseded by a newer chain
        // v1.25 (item 5): the source view left the window and no
        // panel appeared — stop polling instead of advancing to the
        // next step against a dead page.
        if ((!interactionView || !interactionView.window) && !DHCommentPanelVisibleNow()) {
            dhCommentCallbackProbe = @"打开评论轮询：源视图已离窗且面板未出现，停止轮询";
            return;
        }
        if (DHCommentPanelVisibleNow()) {
            DHOpenCommentChainSucceeded(method, aid);
            return;
        }
        if (ticksLeft > 0) {
            DHOpenCommentChainPoll(step, method, aid, interactionView, sourceObj, interactor, ticksLeft - 1);
            return;
        }
        DHOpenCommentChainStep(step + 1, aid, interactionView, sourceObj, interactor);
    });
}
static void DHOpenCommentChain(id aweme, UIView *interactionView, id sourceObj) {
    NSString *aid = DHAwemeID(aweme);
    // v1.25 (item 2/5): record the entry — the diagnostic now shows
    // which path opened the panel (gesture chain vs forced reload),
    // not just that it opened.
    if (dhCommentOpenEntryOverride.length) {
        dhCommentOpenEntryProbe = dhCommentOpenEntryOverride;
        dhCommentOpenEntryOverride = nil;
    } else {
        dhCommentOpenEntryProbe = [NSString stringWithFormat:@"手势双击打开评论 awemeId=%@（面板%@）", aid, DHCommentPanelVisibleNow() ? @"已在" : @"未在"];
    }
    // v1.22 (item 2, DYKiller做法): 打开前以当前播放页 VC 的模型为准 —
    // 手势来源的 aweme 可能来自复用的上一条视频。当前视频 id 不一致时
    // 用当前视频的，并记在探查里；重载重试用这里存的 view/source。
    dhCommentOpenRetryView = interactionView;
    dhCommentOpenRetrySource = sourceObj;
    id freshVC = DHCurrentPlayInteractionVC(interactionView);
    if (!freshVC) freshVC = DHInteractionVCFromObject(sourceObj);
    id freshAweme = freshVC ? DHValueForAwemeModel(freshVC) : nil;
    NSString *freshAid = (freshAweme && DHValidateAweme(freshAweme)) ? DHAwemeID(freshAweme) : nil;
    if (freshAid.length && ![freshAid isEqualToString:aid]) {
        dhCommentOpenStaleNote = [NSString stringWithFormat:@"手势aweme=%@ 已过期，取当前视频=%@", aid, freshAid];
        aid = freshAid;
        aweme = freshAweme;
    } else {
        dhCommentOpenStaleNote = nil;
    }
    dhCommentOpenExpectedAid = [aid copy];
    id interactor = dhInteractor;
    if (interactor) {
        id interactorModel = DHValueForKeySafe(interactor, @"model");
        if (interactorModel && aweme && interactorModel != aweme) interactor = nil;
    }
    // v1.18 (item 1): no button tree walk up front - step 0 needs
    // no button, and steps 1-3 resolve it lazily.
    dhCommentOpenVerifyProbe = nil;
    dhCommentOpenTriggerAt = [[NSDate date] timeIntervalSince1970];
    dhCommentOpenLatencyMs = -1;
    dhCommentOpenChainID++;
    DHOpenCommentChainStep(0, aid, interactionView, sourceObj, interactor);
}

// v1.14 (3): open comments by SIMULATING A TAP on the current
// playing page's right-rail comment button — the same idea as
// v1.8's share opener (DHOpenShareBySimulatedTap). The button
// belongs to the CURRENT video's page, so tapping it can only
// open the current video's comments; calling performCommentAction
// / showCommentPanelWithParams: on a (possibly reused) controller
// is how a stale video's comments could open. The button is found
// (a) by class name containing "Comment" in the right column;
// (b) by a right-column control whose tap action mentions
// "comment"; (c) by position — the second action button down the
// right rail, skipping the author avatar at the top. The tap goes
// through the button's viewModel onCommentButtonClicked: with the
// button as the argument, or sendActionsForControlEvents: on the
// control. Returns NO when no button is found, so the caller can
// fall back to performCommentAction — and the probe records which
// path ran and the video id at the time.
static BOOL DHOpenCommentBySimulatedTap(UIView *interactionView, id aweme) {
    // v1.17 (item 2): the button search now lives in
    // DHFindCommentButton; this only dispatches the tap. The caller
    // (DHOpenCommentChainStep) verifies 0.5s later whether the panel
    // really appeared — a sendActions that opens nothing no longer
    // counts as success.
    UIView *cand = DHFindCommentButton(interactionView, aweme);
    if (!cand) return NO;
    id vm = DHValueForKeySafe(cand, @"viewModel");
    if (!vm) vm = DHIvarValue(cand, "viewModel");
    if (vm && [vm respondsToSelector:@selector(onCommentButtonClicked:)]) {
        @try {
            [vm onCommentButtonClicked:cand];
            dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击评论按钮 %@（viewModel onCommentButtonClicked:）", DHAwemeID(aweme), NSStringFromClass([cand class])];
            return YES;
        } @catch (NSException *e) {}
    }
    if ([cand isKindOfClass:[UIControl class]]) {
        @try {
            [(UIControl *)cand sendActionsForControlEvents:UIControlEventTouchUpInside];
            dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击评论按钮 %@（sendActions）", DHAwemeID(aweme), NSStringFromClass([cand class])];
            return YES;
        } @catch (NSException *e) {}
    }
    dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：按钮无可用入口", DHAwemeID(aweme)];
    return NO;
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
        // v1.18 (item 1): fast chain (DHOpenCommentChain) —
        // v1.25 (item 2): simulated tap first, performCommentAction
        // last, 0.1s polls (max 0.4s per step), lazy button. The medium haptic fires synchronously
        // in DHHandleGestureAtPoint right after this returns, so
        // the tap feels instant. Returns YES = chain started
        // (async); the chain toasts the reason itself if all four
        // paths fail.
        if (!aweme) {
            dhCommentOpenProbe = @"打开评论 awemeId=? 方式=失败：拿不到当前视频";
            dhLastActionFailure = @"打开评论失败：拿不到当前视频";
            return NO;
        }
        DHOpenCommentChain(aweme, interactionView, sourceObj);
        return YES;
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
    if ([action isEqualToString:@"fullscreen"]) { DHToggleFullscreen(); return YES; }
    if ([action isEqualToString:@"duration"]) { DHToggleDuration(); return YES; }
    if ([action isEqualToString:@"publishinfo"]) { DHTogglePublishInfo(); return YES; }
    if ([action isEqualToString:@"topchannel"]) { DHToggleTopChannels(); return YES; }
    if ([action isEqualToString:@"sortcycle"]) { DHCycleSortMode(); return YES; }
    if ([action isEqualToString:@"sorttoggle"]) { DHToggleSort(); return YES; }
    if ([action isEqualToString:@"expandtoggle"]) { DHToggleExpand(); return YES; }
    if ([action isEqualToString:@"clowntoggle"]) { DHToggleClown(); return YES; }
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
// runs a full scan. Disarm after 3 consecutive misses, or 120 ticks
// (60s) total. Every disarm records its reason.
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
        if (t.length && ([t containsString:@"分享给"] || [t containsString:@"分别发送"] || [t containsString:@"建群"])) return YES;
        for (UIView *sub in v.subviews) [stack addObject:@[sub, @(depth + 1)]];
    }
    return NO;
}

static void DHShareTick(void) {
    if (!dhShareTickArmed) return;
    if (!DHShareHideEnabled() ||
        [UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        dhShareTickArmed = NO;
        dhShareTickDisarmReason = @"background/switch-off";
        return;
    }
    dhShareTickCount++;
    if (dhShareTickCount > 120) {
        dhShareTickArmed = NO;
        dhShareTickDisarmReason = @"cap-120";
        return;
    }
    UIViewController *root = DHKeyWindow().rootViewController;
    id panelVC = DHFindVC(root, @"AWESharePanelViewController");
    if (panelVC) {
        dhShareTickMisses = 0;
        DHApplyShareButtonsFrom(panelVC, @"keyWindow tick L1");
    } else {
        id contactVC = DHFindVC(root, @"AWEIMShareContactListViewController");
        if (contactVC) {
            dhShareTickMisses = 0;
            DHApplyShareButtonsFrom(contactVC, @"keyWindow tick L1");
        } else {
            id halfContainer = DHFindVC(root, @"AWEIMHalfScreenContainerViewController");
            id outerContainer = DHFindVC(root, @"AWESharePanelContainerViewController");
            if (halfContainer) {
                dhShareTickMisses = 0;
                id content = DHValueForKeySafe(halfContainer, @"contentViewController");
                DHApplyShareButtonsFrom(content ?: halfContainer, @"keyWindow tick L2");
            } else if (outerContainer) {
                dhShareTickMisses = 0;
                id presented = DHValueForKeySafe(outerContainer, @"presentedController");
                DHApplyShareButtonsFrom(presented ?: outerContainer, @"keyWindow tick L2");
            } else if (DHWindowHasShareText()) {
                dhShareTickMisses = 0;
                id top = DHTopViewController();
                if (top) DHApplyShareButtonsFrom(top, @"keyWindow tick L3");
            } else {
                dhShareTickMisses++;
                if (dhShareTickMisses >= 3) {
                    dhShareTickArmed = NO;
                    dhShareTickDisarmReason = @"miss-3";
                    return;
                }
            }
        }
    }
    if (!dhShareTickArmed) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHShareTick();
    });
}

static void DHArmShareTick(NSString *trigger) {
    if (dhShareTickArmed) return;
    if (!DHShareHideEnabled()) return;
    dhShareTickArmed = YES;
    dhShareTickCount = 0;
    dhShareTickMisses = 0;
    dhShareTickDisarmReason = nil;
    dhShareTickArmedBy = [trigger copy];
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
    DHMatchWindowAppearanceForVC(self);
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

// v1.17 (item 3): two-level settings. The 12-section engine stays in
// DHSettingsViewController; DHSettingsGroupViewController hosts a
// subset of its sections under one category title, and
// DHSettingsMainViewController is the category list.
@interface DHSettingsGroupViewController : DHSettingsViewController
@property (nonatomic, copy) NSArray<NSNumber *> *sections;
@property (nonatomic, copy) NSString *groupTitle;
@end
@interface DHSettingsMainViewController : UITableViewController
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
    DHMatchWindowAppearanceForVC(self);
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
}

- (void)dhDone {
    // v1.3: pushed from the Settings top row -> pop; modal fallback -> dismiss.
    if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 13; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    if (section == 1) return 2;
    if (section == 2) return 2;
    if (section == 3) return 3;
    if (section == 4) return 17;
    if (section == 5) return 5;
    if (section == 6) return 3;
    if (section == 7) return 11;
    if (section == 8) return 7;
    if (section == 9) return 8;
    if (section == 10) return 15;
    if (section == 12) return 2;
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"评论设置";
    if (section == 1) return @"操作确认";
    if (section == 2) return @"分享";
    if (section == 3) return @"消息精简";
    if (section == 4) return @"个人主页精简";
    if (section == 5) return @"底栏";
    if (section == 6) return @"外观";
    if (section == 7) return @"功能增强";
    if (section == 8) return @"保存（无水印）";
    if (section == 9) return @"四区手势（双击 / 长按）";
    if (section == 10) return @"工具与外观";
    if (section == 12) return @"隐私";
    return @"界面精简";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"排序、展开与蓝字都在子页里；状态会显示在行尾。";
    if (section == 1) return @"点赞/点踩前先弹确认。";
    if (section == 2) return @"多选联系人时，底部只留“分别发送”，并拉宽到整行；分享面板功能行的精简在子页里逐项开关。";
    if (section == 3) return @"隐藏保留占位、只看不见；移除连占位一起去掉。";
    if (section == 4) return @"只对自己的个人主页生效；改动后返回主页即生效。";
    if (section == 5) return @"打开隐藏该项，关闭显示；默认全部关闭（五项都显示）。隐藏后剩余按钮自动均分；“我”隐藏后设置入口也随之隐藏。";
    if (section == 6) return @"主题跟随系统/浅色/深色；点缀色暂无使用处（排序按钮已改回系统色）。";
    if (section == 7) return @"进度条与复制类增强；全屏、时长与发布时间在播放页立即生效。";
    if (section == 8) return @"图文用手势“强行下载视频”保存全部原图、“保存当前图片”只存当前这张；评论图片/表情/语音在长按菜单里保存；聊天表情在预览页按钮或长按菜单里保存。原生保存评论图片/实况时去掉水印；视频无音轨时自动把原声混进去。";
    if (section == 9) return @"在播放页双击 / 长按屏幕的四个区域，可分别指定操作；选“默认”时保持抖音原生行为。";
    if (section == 10) return @"命中已配置的手势动作并执行时震动一次；默认动作不震动。左滑展开左侧栏在开启后完全屏蔽。DouyinHelper v1.24 · 评论排序 · 分享去建群 · 四区手势 · 无水印保存";
    if (section == 12) return @"屏蔽主页访客：进入别人主页时不上传访客记录；屏蔽聊天已读：对方收不到你已读了它的消息。进聊天页后本机会清掉该会话的未读角标（只清显示，不发已读回执）。";
    return @"顶部频道与长按菜单的精简都在子页里逐项开关；首次打开对应页面时自动记录全部项目。";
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
    } else if (indexPath.section == 1) {
        // v1.15: DY778 comment settings (like/dislike confirm).
        // Clown moved to section 10 (工具与外观), like DY778 Fig 1.
        if (indexPath.row == 0) return DHSettingsSwitchCell(tableView, @"点赞前确认", @"评论点赞前先弹确认框", @"hand.thumbsup", DHCommentLikeConfirmEnabled(), 202);
        return DHSettingsSwitchCell(tableView, @"点踩前确认", @"评论点踩前先弹确认框", @"hand.thumbsdown", DHCommentDislikeConfirmEnabled(), 203);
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
        if (indexPath.row == 11) return DHSettingsSwitchCell(tableView, @"隐藏作品空态引导", @"作品为空时的引导卡片", @"rectangle", [DHDefaults() boolForKey:@"DouyinHelperProfileHideEmptyGuide"], 225);
        NSArray *titles = @[@"顶栏·添加好友", @"顶栏·访客", @"顶栏·搜索图标", @"顶栏·侧栏图标", @"头像加号", @"切换账号箭头", @"抖音号下方胶囊行", @"数据行", @"编辑主页", @"功能区", @"发布引导横幅", @"作品空态引导", @"分页·作品", @"分页·日常", @"分页·收藏", @"分页·喜欢", @"分页·足迹"];
        NSArray *details = @[@"顶栏右侧添加好友入口", @"顶栏访客入口", @"顶栏搜索图标", @"顶栏左侧栏图标", @"头像右下角的加号", @"名字旁的切换账号箭头", @"抖音号下方的胶囊操作行", @"获赞 / 关注 / 粉丝一行", @"编辑主页入口", @"观看历史等功能区", @"发布引导横幅", @"作品为空时的引导卡片", @"作品分页", @"日常分页", @"收藏分页", @"喜欢分页", @"足迹分页"];
        NSArray *keys = @[@"DouyinHelperProfileNavAddFriend", @"DouyinHelperProfileNavVisitor", @"DouyinHelperProfileNavSearch", @"DouyinHelperProfileNavMore", @"DouyinHelperProfileAvatarPlus", @"DouyinHelperProfileSwitchAccount", @"DouyinHelperProfileGenericCapsule", @"DouyinHelperProfileDataRow", @"DouyinHelperProfileEditProfile", @"DouyinHelperProfileShortcutRow", @"DouyinHelperProfileGuideBanner", @"", @"DouyinHelperProfileTabWorks", @"DouyinHelperProfileTabDaily", @"DouyinHelperProfileTabFavorites", @"DouyinHelperProfileTabLikes", @"DouyinHelperProfileTabFootprint"];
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
        NSString *accentName = @"蓝色";
        if ([DHAccentColorName() isEqualToString:@"green"]) accentName = @"绿色";
        else if ([DHAccentColorName() isEqualToString:@"red"]) accentName = @"红色";
        else if ([DHAccentColorName() isEqualToString:@"purple"]) accentName = @"紫色";
        else if ([DHAccentColorName() isEqualToString:@"orange"]) accentName = @"橙色";
        else if ([DHAccentColorName() isEqualToString:@"teal"]) accentName = @"青色";
        return DHSettingsNavCell(tableView, @"点缀色", accentName, @"paintpalette");
    } else if (indexPath.section == 7) {
        // v1.25 (item 1): fullscreen is ONE switch now (DYKiller
        // "视频全屏") — the three sub-switches (270-272) are deleted.
        // Duration picker is row 7, publish-format picker row 10.
        if (indexPath.row == 7) {
            return DHSettingsNavCell(tableView, @"显示视频时长", DHDurationStyleName(DHDurationStyle()), @"clock");
        }
        if (indexPath.row == 10) {
            return DHSettingsNavCell(tableView, @"发布时间显示方式", DHPublishFormatName(DHPublishFormat()), @"calendar");
        }
        NSArray *titles = @[@"进度条常显", @"进度条只显示已播", @"屏蔽灵动岛", @"长按复制用户名", @"长按复制文案", @"复制评论去用户名", @"视频全屏", @"显示发布时间", @"显示地区"];
        NSArray *details = @[@"播放时进度条一直可见", @"进度条只显示已播放部分", @"不在灵动岛显示当前播放", @"长按作者名复制用户名", @"长按视频文案复制文字", @"复制评论时去掉开头的 @昵称:", @"首页、朋友页、好友聊天页、搜索页、用户作品页统一铺满整屏；其他比例视频的原生背景延伸至底栏，文案与进度条保持原位；底栏、清屏模式与长按倍速提示的背景透明，按钮与文字悬浮在画面上", @"视频左下角显示发布时间", @"视频左下角显示发布地区"];
        NSArray *tags = @[@204, @205, @206, @207, @208, @209, @226, @228, @229];
        NSArray *ons = @[@(DHProgressAlwaysVisibleEnabled()), @(DHProgressPlayedOnlyEnabled()), @(DHBlockNowPlayingEnabled()), @(DHLongPressCopyNicknameEnabled()), @(DHLongPressCopyDescriptionEnabled()), @(DHCommentCopyWithoutNameEnabled()), @(DHFullscreenEnabled()), @(DHShowPublishTimeEnabled()), @(DHShowPublishRegionEnabled())];
        NSInteger i = indexPath.row > 7 ? indexPath.row - 1 : indexPath.row;
        return DHSettingsSwitchCell(tableView, titles[i], details[i], @"wand.and.stars", [ons[i] boolValue], [tags[i] integerValue]);
    } else if (indexPath.section == 8) {
        // v1.15: watermark-free saves, all in this section.
        NSArray *titles = @[@"图文保存全部图片", @"评论图片保存", @"评论表情保存", @"聊天表情保存", @"原生保存评论图片去水印", @"原生保存评论实况去水印", @"视频无音轨时补音"];
        NSArray *details = @[@"手势“强行下载视频”时，图文存全部原图",
                             @"评论长按菜单保存原图",
                             @"评论长按菜单保存表情包",
                             @"聊天长按菜单 / 表情预览页保存",
                             @"评论图片走抖音原生保存时去掉水印",
                             @"评论实况走抖音原生保存时去掉水印",
                             @"保存的视频没有声音时，把原声混进去"];
        NSArray *icons = @[@"photo.stack", @"photo", @"face.smiling", @"arrow.down.circle", @"photo", @"livephoto", @"music.note"];
        NSArray *tags = @[@101, @102, @103, @104, @212, @213, @211];
        NSArray *ons = @[@(DHSaveAlbumEnabled()), @(DHSaveCommentImageEnabled()), @(DHSaveCommentStickerEnabled()), @(DHSaveChatStickerEnabled()), @(DHCommentImageNoWatermarkEnabled()), @(DHCommentLiveNoWatermarkEnabled()), @(DHVideoAudioMixEnabled())];
        return DHSettingsSwitchCell(tableView, titles[indexPath.row], details[indexPath.row], icons[indexPath.row], [ons[indexPath.row] boolValue], [tags[indexPath.row] integerValue]);
    } else if (indexPath.section == 10) {
        // v1.16: DY778 Fig 1 "工具与外观" — clown lives here now.
        if (indexPath.row == 0) {
            return DHSettingsSwitchCell(tableView, @"变身小丑", @"评论区头像换成小丑，没有次数限制", @"face.smiling", DHClownEnabled(), 201);
        }
        if (indexPath.row == 1) {
            return DHSettingsSwitchCell(tableView, @"手势震动", @"执行已配置的手势动作时震动一次", @"waveform", DHGestureHapticsEnabled(), 105);
        }
        if (indexPath.row == 2) {
            return DHSettingsSwitchCell(tableView, @"屏蔽左滑展开左侧栏", @"禁止左滑手势展开左侧栏", @"sidebar.left", DHBlockSideBarSwipeEnabled(), 210);
        }
        // v1.19 (item 5): the report row opens the same diagnosis
        // the floating button shows; (item 8) the edge-width row.
        if (indexPath.row == 3) {
            return DHSettingsNavCell(tableView, @"诊断报告", @"查看 / 复制诊断报告", @"stethoscope");
        }
        if (indexPath.row == 4) {
            return DHSettingsSwitchCell(tableView, @"显示诊断悬浮按钮", @"打开后屏幕上显示“诊”悬浮按钮，默认不显示", @"plus.circle", DHShowDiagButtonEnabled(), 275);
        }
        if (indexPath.row == 5) {
            return DHSettingsNavCell(tableView, @"长按倍速边缘宽度", DHSpeedEdgeWidthDisplayText(), @"slider.horizontal.3");
        }
        // v1.21: profile-tab forced refresh kill-switch, default OFF.
        if (indexPath.row == 6) {
            return DHSettingsSwitchCell(tableView, @"主页分页强制刷新（实验）", @"默认关闭；分页移除下次打开主页时生效。打开后改分页设置会立即刷新主页", @"arrow.triangle.2.circlepath", DHProfileTabsForceRefreshEnabled(), 277);
        }
        // v1.24: bisection safe mode — master + per-group switches.
        // All default OFF. A change takes effect only after fully
        // quitting and reopening Douyin (%init happens at load).
        // v1.25: the table-stretch (276) and tab-bar-extras (278)
        // experiment switches are deleted with the four fullscreen
        // switches; the speed group (282) is deleted too — its hooks
        // are top-level, it never gated anything, it only swapped
        // edge strips for the old central rect (see
        // DHPointInSpeedEdgeStrip).
        if (indexPath.row == 7) {
            return DHSettingsSwitchCell(tableView, @"安全模式总开关（v1.24）", @"默认关闭：只保留 v1.18 已验证的功能。打开后按下面分组逐个启用，改动后需完全退出重进抖音", @"shield", DHV124MasterEnabled(), 279);
        }
        if (indexPath.row == 8) {
            return DHSettingsSwitchCell(tableView, @"安全模式：全屏组", @"v1.19+ 全屏/DYKiller 移植 hook（视频表、详情表、卡片、沉浸、底栏透明）。需总开关开才生效", @"rectangle.expand.vertical", DHV124FullscreenEnabled(), 280);
        }
        if (indexPath.row == 9) {
            return DHSettingsSwitchCell(tableView, @"安全模式：主页精简组", @"v1.19+ 个人主页精简 hook（顶栏、头像、数据行、分页）。需总开关开才生效", @"person.crop.circle", DHV124ProfileEnabled(), 281);
        }
        if (indexPath.row == 10) {
            return DHSettingsSwitchCell(tableView, @"安全模式：评论打开组", @"v1.19+ 双击/手势打开评论与跟随视频校验。需总开关开才生效", @"text.bubble", DHV124CommentOpenEnabled(), 283);
        }
        if (indexPath.row == 11) {
            return DHSettingsSwitchCell(tableView, @"安全模式：排序面板组", @"v1.19+ 评论排序按钮与面板。需总开关开才生效", @"arrow.up.arrow.down", DHV124SortPanelEnabled(), 284);
        }
        if (indexPath.row == 12) {
            return DHSettingsSwitchCell(tableView, @"安全模式：表情包保存组", @"v1.19+ 评论区表情包/图片/语音保存。需总开关开才生效", @"face.smiling", DHV124StickerSaveEnabled(), 285);
        }
        if (indexPath.row == 13) {
            return DHSettingsSwitchCell(tableView, @"安全模式：未读角标组", @"v1.19+ 未读角标隐藏 hook 与隐私扫描。需总开关开才生效", @"envelope.badge", DHV124BadgeEnabled(), 286);
        }
        return DHSettingsSwitchCell(tableView, @"安全模式：底栏组", @"v1.19+ 底栏隐藏逻辑。需总开关开才生效", @"rectangle.3.offgrid", DHV124TabBarEnabled(), 287);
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
        return DHSettingsNavCell(tableView, @"评论长按菜单", @"逐项开关", @"text.bubble");
    } else if (indexPath.section == 12) {
        // v1.18 (item 12): privacy. Copy per the user's screenshots.
        if (indexPath.row == 0) return DHSettingsSwitchCell(tableView, @"屏蔽主页访客", @"启用后 当你进入别人主页时将不会上传访客记录！对方就看不到你访问了Ta的主页咯", @"eye.slash", DHBlockProfileVisitEnabled(), 273);
        return DHSettingsSwitchCell(tableView, @"屏蔽聊天已读", @"启用后 聊天时对方将收不到你已读了它的消息", @"envelope.badge", DHBlockChatReadReceiptEnabled(), 274);
    } else {
        NSInteger zone = indexPath.row / 2 + 1;
        BOOL isLong = (indexPath.row % 2) == 1;
        cell.textLabel.text = [self zoneLabel:indexPath.row];
        cell.detailTextLabel.text = DHActionDisplayName(DHGestureAction(zone, isLong));
        cell.imageView.image = [UIImage systemImageNamed:isLong ? @"hand.tap.fill" : @"hand.tap"];
        cell.imageView.tintColor = [UIColor systemOrangeColor];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)dhPickDisplayModeWithTitle:(NSString *)title key:(NSString *)key refresh:(void (^)(void))refresh {
    DHShowModePicker(self, title, DHDisplayModeForKey(key), ^(NSInteger mode) {
        [DHDefaults() setObject:@(mode) forKey:key];
        [DHDefaults() synchronize];
        [self.tableView reloadData];
    }, refresh);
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
            [DHDefaults() synchronize];
            DHApplyAppearanceTheme();
            [self.tableView reloadData];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dhPickAccent {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"点缀色" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *values = @[@"blue", @"green", @"red", @"purple", @"orange", @"teal"];
    NSArray *names = @[@"蓝色", @"绿色", @"红色", @"紫色", @"橙色", @"青色"];
    for (NSInteger i = 0; i < 6; i++) {
        NSString *label = names[i];
        if ([values[i] isEqualToString:DHAccentColorName()]) label = [@"✓ " stringByAppendingString:label];
        [ac addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            [DHDefaults() setObject:values[i] forKey:@"DouyinHelperAccentColor"];
            [DHDefaults() synchronize];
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
        [DHDefaults() synchronize];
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
        [DHDefaults() synchronize];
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
        [DHDefaults() synchronize];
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
        [DHDefaults() synchronize];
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
        [DHDefaults() synchronize];
        [self.tableView reloadData];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dhPickPublishFormat {
    NSArray *options = @[@"完整日期", @"短日期", @"相对时间"];
    NSArray *values = @[@"full", @"short", @"relative"];
    NSInteger current = [values indexOfObject:DHPublishFormat()];
    __weak typeof(self) weakSelf = self;
    [DHGlassOptionPanelViewController showFrom:self title:@"发布时间显示方式" options:options current:current onSelect:^(NSInteger index) {
        [DHDefaults() setObject:values[index] forKey:@"DouyinHelperPublishTimeFormat"];
        [DHDefaults() synchronize];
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
        NSArray *keys = @[@"DouyinHelperProfileNavAddFriend", @"DouyinHelperProfileNavVisitor", @"DouyinHelperProfileNavSearch", @"DouyinHelperProfileNavMore", @"DouyinHelperProfileAvatarPlus", @"DouyinHelperProfileSwitchAccount", @"DouyinHelperProfileGenericCapsule", @"DouyinHelperProfileDataRow", @"DouyinHelperProfileEditProfile", @"DouyinHelperProfileShortcutRow", @"DouyinHelperProfileGuideBanner", @"", @"DouyinHelperProfileTabWorks", @"DouyinHelperProfileTabDaily", @"DouyinHelperProfileTabFavorites", @"DouyinHelperProfileTabLikes", @"DouyinHelperProfileTabFootprint"];
        NSArray *titles = @[@"顶栏·添加好友", @"顶栏·访客", @"顶栏·搜索图标", @"顶栏·侧栏图标", @"头像加号", @"切换账号箭头", @"抖音号下方胶囊行", @"数据行", @"编辑主页", @"功能区", @"发布引导横幅", @"作品空态引导", @"分页·作品", @"分页·日常", @"分页·收藏", @"分页·喜欢", @"分页·足迹"];
        [self dhPickDisplayModeWithTitle:titles[indexPath.row] key:keys[indexPath.row] refresh:^{ DHProfileCleanRefreshAll(); }];
    } else if (indexPath.section == 6) {
        if (indexPath.row == 0) [self dhPickTheme];
        else if (indexPath.row == 2) [self dhPickGlobalScale];
        else [self dhPickAccent];
    } else if (indexPath.section == 7) {
        if (indexPath.row == 10) [self dhPickDurationStyle];
        else if (indexPath.row == 13) [self dhPickPublishFormat];
    } else if (indexPath.section == 9) {
        [self dhPickGestureForZone:(indexPath.row / 2 + 1) isLongPress:(indexPath.row % 2) == 1];
    } else if (indexPath.section == 10) {
        // v1.19 (item 5): report row; (item 8) edge-width picker.
        if (indexPath.row == 3) DHShowDiagnosis();
        else if (indexPath.row == 5) [self dhPickSpeedEdgeWidth];
    } else if (indexPath.section == 11) {
        if (indexPath.row == 0) {
            DHChannelSettingsViewController *sub = [[DHChannelSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        } else if (indexPath.row == 1) {
            DHWorkMenuSettingsViewController *sub = [[DHWorkMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        } else {
            DHCommentMenuSettingsViewController *sub = [[DHCommentMenuSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            [self.navigationController pushViewController:sub animated:YES];
        }
    }
}

@end

// ---------- two-level settings (v1.17, item 3) ----------
// The 12-section engine above stays as the content source. A group
// page is a DHSettingsViewController whose section indices are
// translated through its `sections` array, so every row keeps its
// original switch tag, NSUserDefaults key and picker behaviour.

// Hosts a subset of the engine's sections under one category title.
@implementation DHSettingsGroupViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.groupTitle ?: @"设置";
    // Sub-pages use the nav back button, like the other sub-pages.
    self.navigationItem.rightBarButtonItem = nil;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)self.sections.count;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [super tableView:tableView numberOfRowsInSection:[self.sections[section] integerValue]];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return [super tableView:tableView titleForHeaderInSection:[self.sections[section] integerValue]];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return [super tableView:tableView titleForFooterInSection:[self.sections[section] integerValue]];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSIndexPath *real = [NSIndexPath indexPathForRow:indexPath.row inSection:[self.sections[indexPath.section] integerValue]];
    return [super tableView:tableView cellForRowAtIndexPath:real];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSIndexPath *real = [NSIndexPath indexPathForRow:indexPath.row inSection:[self.sections[indexPath.section] integerValue]];
    [super tableView:tableView didSelectRowAtIndexPath:real];
}
@end

// Category subtitles: how many switches in the category are on.
static NSString *DHCategoryStatusVideo(void) {
    NSInteger n = 0;
    if (DHProgressAlwaysVisibleEnabled()) n++;
    if (DHProgressPlayedOnlyEnabled()) n++;
    if (DHBlockNowPlayingEnabled()) n++;
    if (DHLongPressCopyNicknameEnabled()) n++;
    if (DHLongPressCopyDescriptionEnabled()) n++;
    if (DHCommentCopyWithoutNameEnabled()) n++;
    if (DHFullscreenEnabled()) n++;
    if (DHShowDurationEnabled()) n++;
    if (DHShowPublishTimeEnabled()) n++;
    if (DHShowPublishRegionEnabled()) n++;
    return n == 0 ? @"未开启" : [NSString stringWithFormat:@"已开启 %ld 项", (long)n];
}
static NSString *DHCategoryStatusMedia(void) {
    NSInteger n = 0;
    if (DHMediaSaveFeedVideoEnabled()) n++;
    if (DHMediaSaveFeedCurrentImageEnabled()) n++;
    if (DHMediaSaveFeedAllImagesEnabled()) n++;
    if (DHMediaSaveFeedCoverEnabled()) n++;
    if (DHMediaSaveFeedMusicEnabled()) n++;
    if (DHSaveCommentImageEnabled()) n++;
    if (DHSaveCommentStickerEnabled()) n++;
    if (DHSaveChatStickerEnabled()) n++;
    return n == 0 ? @"未开启" : [NSString stringWithFormat:@"已开启 %ld 项", (long)n];
}

static NSString *DHCategoryStatusPrivacy(void) {
    NSInteger n = 0;
    if (DHBlockProfileVisitEnabled()) n++;
    if (DHBlockChatReadReceiptEnabled()) n++;
    return n == 0 ? @"未开启" : [NSString stringWithFormat:@"已开启 %ld 项", (long)n];
}

// Main settings page: 8 category rows, each with icon + title +
// status subtitle + disclosure arrow. All switches live in the
// sub-pages; no key changes.
@implementation DHSettingsMainViewController
- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) self.title = @"DouyinHelper";
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DHApplyAppearanceTheme();
    DHMatchWindowAppearanceForVC(self);
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
}
- (void)dhDone {
    if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 9; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"DouyinHelper v1.22 · 适用于抖音 41.4.0";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSArray *titles = @[@"评论设置", @"视频与互动", @"分享与保存", @"媒体保存", @"界面精简", @"工具与外观", @"四区手势", @"隐私", @"关于插件"];
    NSArray *icons = @[@"text.bubble", @"wand.and.stars", @"square.and.arrow.up", @"arrow.down.circle", @"rectangle.3.offgrid", @"paintpalette", @"hand.tap", @"eye.slash", @"info.circle"];
    NSString *sub = @"";
    switch (indexPath.row) {
        case 0: sub = DHCommentSettingsStatusText(); break;
        case 1: sub = DHCategoryStatusVideo(); break;
        case 2: sub = DHShareHideEnabled() ? @"隐藏建群并发送 · 已开启" : @"未开启"; break;
        case 3: sub = DHCategoryStatusMedia(); break;
        case 4: {
            NSInteger h = DHChannelHiddenCount();
            sub = h > 0 ? [NSString stringWithFormat:@"已隐藏 %ld 个频道", (long)h] : @"逐项开关";
            break;
        }
        case 5: {
            NSString *t = DHAppearanceTheme();
            NSString *tn = [t isEqualToString:@"light"] ? @"浅色" : ([t isEqualToString:@"dark"] ? @"深色" : @"跟随系统");
            sub = [NSString stringWithFormat:@"%@ · 小丑%@", tn, DHClownEnabled() ? @"开" : @"关"];
            break;
        }
        case 6: {
            NSInteger n = 0;
            for (NSInteger z = 1; z <= 4; z++) {
                if (![DHGestureAction(z, NO) isEqualToString:@"default"]) n++;
                if (![DHGestureAction(z, YES) isEqualToString:@"default"]) n++;
            }
            sub = n == 0 ? @"未配置" : [NSString stringWithFormat:@"已配置 %ld/8", (long)n];
            break;
        }
        case 7: sub = DHCategoryStatusPrivacy(); break;
        case 8: sub = @"v1.22"; break;
    }
    return DHSettingsNavCell(tableView, titles[indexPath.row], sub, icons[indexPath.row]);
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row == 0) {
        DHCommentSettingsViewController *sub = [[DHCommentSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [self.navigationController pushViewController:sub animated:YES];
    } else if (indexPath.row == 1 || indexPath.row == 2 || indexPath.row == 4 || indexPath.row == 5 || indexPath.row == 6) {
        DHSettingsGroupViewController *g = [[DHSettingsGroupViewController alloc] init];
        if (indexPath.row == 1) { g.sections = @[@7]; g.groupTitle = @"视频与互动"; }
        else if (indexPath.row == 2) { g.sections = @[@2]; g.groupTitle = @"分享与保存"; }
        else if (indexPath.row == 4) { g.sections = @[@3, @4, @5, @11]; g.groupTitle = @"界面精简"; }
        else if (indexPath.row == 5) { g.sections = @[@6, @10]; g.groupTitle = @"工具与外观"; }
        else { g.sections = @[@9]; g.groupTitle = @"四区手势"; }
        [self.navigationController pushViewController:g animated:YES];
    } else if (indexPath.row == 3) {
        DHMediaSaveSettingsViewController *sub = [[DHMediaSaveSettingsViewController alloc] init];
        [self.navigationController pushViewController:sub animated:YES];
    } else if (indexPath.row == 7) {
        DHSettingsGroupViewController *g = [[DHSettingsGroupViewController alloc] init];
        g.sections = @[@12]; g.groupTitle = @"隐私";
        [self.navigationController pushViewController:g animated:YES];
    } else {
        DHAboutViewController *sub = [[DHAboutViewController alloc] init];
        [self.navigationController pushViewController:sub animated:YES];
    }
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
    DHMatchWindowAppearanceForVC(self);
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 3; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"DouyinHelper v1.22 · 评论排序、媒体保存、四区手势等功能都在设置页里；诊断在设置页“工具与外观”里点“诊断报告”查看。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DHAboutCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"DHAboutCell"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    if (indexPath.row == 0) { cell.textLabel.text = @"版本"; cell.detailTextLabel.text = @"v1.18"; }
    else if (indexPath.row == 1) { cell.textLabel.text = @"目标抖音"; cell.detailTextLabel.text = @"41.4.0"; }
    else { cell.textLabel.text = @"源码"; cell.detailTextLabel.text = @"NaoNao29/iOS"; }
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
    DHMatchWindowAppearanceForVC(self);
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 6;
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
        NSArray *titles = @[@"保存视频", @"保存当前图片", @"保存全部图片", @"保存封面", @"保存音乐", @"视频无音轨时补音"];
        NSArray *details = @[@"长按菜单保存无水印视频", @"只保存当前这张图", @"保存图集全部图片", @"保存视频封面图", @"保存背景音乐（分享面板存文件）", @"无声视频保存时把原声混进去"];
        NSArray *icons = @[@"video", @"photo", @"photo.on.rectangle", @"rectangle", @"music.note", @"speaker.wave.2"];
        NSArray *ons = @[@(DHMediaSaveFeedVideoEnabled()), @(DHMediaSaveFeedCurrentImageEnabled()), @(DHMediaSaveFeedAllImagesEnabled()), @(DHMediaSaveFeedCoverEnabled()), @(DHMediaSaveFeedMusicEnabled()), @(DHVideoAudioMixEnabled())];
        NSArray *tags = @[@260, @261, @262, @263, @264, @211];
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
    DHMatchWindowAppearanceForVC(self);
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
@interface DHSettingsRowCell : UITableViewCell
@property (nonatomic, strong) UIView *dhContainer;
@property (nonatomic, strong) UILabel *dhTitleLabel;
@property (nonatomic, strong) UIImageView *dhChevron;
@end

@implementation DHSettingsRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        UIView *container = [[UIView alloc] init];
        // BGCardSolid is a dynamic colour (light/dark each have one);
        // take it from AWEUIColor at runtime, never hard-code RGB.
        Class aweColorCls = NSClassFromString(@"AWEUIColor");
        UIColor *cardColor = nil;
        if (aweColorCls && [aweColorCls respondsToSelector:@selector(colorNamed:)]) {
            @try { cardColor = [aweColorCls performSelector:@selector(colorNamed:) withObject:@"BGCardSolid"]; } @catch (NSException *e) { cardColor = nil; }
        }
        container.backgroundColor = [cardColor isKindOfClass:[UIColor class]] ? cardColor : [UIColor secondarySystemGroupedBackgroundColor];
        container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.contentView addSubview:container];
        self.dhContainer = container;
        UILabel *title = [[UILabel alloc] init];
        title.text = @"DouyinHelper";
        title.font = [UIFont systemFontOfSize:17];
        title.textColor = [UIColor labelColor];
        [container addSubview:title];
        self.dhTitleLabel = title;
        UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
        chevron.tintColor = [UIColor tertiaryLabelColor];
        chevron.contentMode = UIViewContentModeScaleAspectFit;
        [container addSubview:chevron];
        self.dhChevron = chevron;
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    if (w <= 0 || h <= 0) return;
    // 16pt side insets (right -16 confirmed in the report, left 16
    // is the symmetric inference); container fills the row height.
    self.dhContainer.frame = CGRectMake(16, 0, w - 32, h);
    // First row of the card: round only the top two corners, 10pt.
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:self.dhContainer.bounds
        byRoundingCorners:(UIRectCornerTopLeft | UIRectCornerTopRight)
        cornerRadii:CGSizeMake(10, 10)];
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = self.dhContainer.bounds;
    mask.path = path.CGPath;
    self.dhContainer.layer.mask = mask;
    self.dhTitleLabel.frame = CGRectMake(16, 0, w - 32 - 16 - 32, h);
    self.dhChevron.frame = CGRectMake(w - 32 - 16 - 12, (h - 18) / 2, 12, 18);
}

@end

static UITableViewCell *DHMakeSettingsRowCell(UITableView *tableView) {
    DHSettingsRowCell *cell = (DHSettingsRowCell *)[tableView dequeueReusableCellWithIdentifier:@"DHSettingsRow"];
    if (!cell) {
        cell = [[DHSettingsRowCell alloc] initWithStyle:UITableViewCellStyleDefault
                                        reuseIdentifier:@"DHSettingsRow"];
    }
    cell.dhTitleLabel.text = @"DouyinHelper";
    return cell;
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
    dhCommentPanelClosedAt = 0; // v1.25 (item 5): fresh panel, clear the closed discriminator.
    dhCommentPanelAppearedAt = 0;
    dhSortButtonPositioned = NO;
    dhCurrentTabIndex = -1;
}
// v1.5: panel visibility gates the sort — closing the panel must
// never trigger a full re-sort / model read (see DHApplySortToViewModel).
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
    // v1.25 (item 5): the panel is open again — clear the closed
    // discriminator so delayed callbacks from the previous open do
    // not act on this one, and record how it was opened.
    dhCommentPanelClosedAt = 0;
    NSTimeInterval sinceChain = [[NSDate date] timeIntervalSince1970] - dhCommentOpenTriggerAt;
    dhCommentOpenEntryProbe = (dhCommentOpenTriggerAt > 0 && sinceChain < 2.0)
        ? [NSString stringWithFormat:@"手势双击打开（链路触发 %.1fs 前）", sinceChain]
        : @"原生评论按钮打开";
    dhCommentPanelAppearedAt = [[NSDate date] timeIntervalSince1970];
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
    // v1.19 (item 3): 0.5s after open, verify the panel really shows
    // the current video's comments (panel aweme id vs current video
    // id). The list VM is reused across videos — on mismatch (v1.22)
    // the panel is force-reloaded with the current video.
    // v1.24: gated by the CommentOpen bisection group.
    if (DHV124CommentOpenEnabled()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            // v1.25 (item 5): the user may have closed the panel in
            // the meantime — the verify itself now guards, but record
            // the skip here so the diagnostic shows it.
            if (!dhCommentPanelVisible || !dhCommentListVC || !((UIViewController *)dhCommentListVC).view.window) {
                dhCommentCallbackProbe = @"打开后0.5秒 回调时面板已关，跳过校验";
                return;
            }
            DHVerifyCommentPanelAweme(@"打开后0.5秒");
        });
        dhCommentTriplePending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DHVerifyCommentPanelTriple(@"打开后1秒");
        });
    }
    DHRecordCommentPanelOpenedProbe();
}
- (void)viewWillDisappear:(BOOL)arg1 {
    dhCommentPanelVisible = NO;
    dhCommentPanelClosedAt = [[NSDate date] timeIntervalSince1970];
    dhCommentPanelAppearedAt = 0;
    dhCommentPanelOpenedAwemeId = nil;
    // v1.25 (item 4): restore the HUD top cover the probe hid, so
    // the next video's HUD is not left without its cover (the
    // fullscreen sync owns its own restore when fullscreen is on).
    if (!DHFullscreenEnabled()) DHCommentBlackCoverRestore();
    %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHRepositionSortButton();
}
%end

%hook _TtC33AWECommentPanelContainerSwiftImpl35CommentContainerInnerViewController
- (void)viewDidLoad {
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
    // v1.24: sort button install gated by the SortPanel bisection group.
    if (!DHV124SortPanelEnabled()) return;
    // v1.22 (item 2): layout fires constantly, including while the panel
    // is being torn down — only touch the sort button when this
    // container is actually on screen and its inner VC is alive in
    // the same window, and never let our install crash the layout.
    @try {
        if (!((UIViewController *)self).view.window) return;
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
    // v1.25 (item 2): data just landed — re-run the triple check if
    // one is pending (the panel id can be right while the rows are
    // still the previous video's).
    if (dhCommentTriplePending) DHVerifyCommentPanelTriple(@"数据落地");
}
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (dhApplyingSort) return;
    if (DHFilterCommentMenuSections(self, arg1)) return;
    DHApplySortToViewModel(self);
    if (dhCommentTriplePending) DHVerifyCommentPanelTriple(@"数据落地");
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

%hook AWESharePanelViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    dhSharePanelAppearCount++;
    DHApplyShareButtonsFrom(self, @"面板出现");
    DHArmShareTick(@"面板出现");
    dhSharePanelOpenProbe = [NSString stringWithFormat:@"面板 %@ 目录 %lu 项（generate过滤累计 %ld 项，视图隐藏累计 %ld 行）", NSStringFromClass(object_getClass(self)), (unsigned long)DHShareMenuCatalog().count, (long)dhShareMenuFilteredOut, (long)dhShareMenuViewHidden];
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
        // v1.24: gated by the StickerSave bisection group.
        if (DHV124StickerSaveEnabled()) {
            id audioM = DHValueForKeySafe(comment, @"audioModel");
            if (audioM && [(NSString *)DHValueForKeySafe(audioM, @"content") length] > 0) hasAudio = YES;
        }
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
    if (comment) dhLastStickerComment = comment;  // v1.11: sticker save Path 0 reads the model from here.
    dhCommentShowProbe = [NSString stringWithFormat:@"elementShouldShow 原生NO → %@（表情=%@ 图片=%@ 实况=%@ 装饰表情=%@ 音频=%@）",
        show ? @"放宽YES" : @"仍NO", hasSticker ? @"有" : @"无", hasImage ? @"有" : @"无", hasLive ? @"有" : @"无", hasEmoji ? @"有" : @"无", hasAudio ? @"有" : @"无"];
    return show;
}
- (void)elementTapped {
    if (DHHandleCommentLongPressSave(self)) return;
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
    // v1.25 (item 6): edge strips ALWAYS apply — the v1.24 bisection
    // fallback to the v1.18 central rect silently disabled the width
    // setting whenever the speed group was off (the default), and the
    // centre is exactly where four-zone long-press lives. Width is
    // read live from settings on every call, so a change takes effect
    // on the next long-press with no restart.
    CGFloat w = DHSpeedEdgeWidth();
    if (w <= 0 || size.width <= 0 || size.height <= 0) return NO;
    return point.x < w || point.x > size.width - w;
}

%hook AWEPlayInteractionSpeedController
- (void)handleLongPressFastSpeedStart:(CGPoint)arg1 {
    // v1.20: Start/End keep the v1.4 CGPoint declaration (working
    // since v1.4; only the continuous callback is DYYY-proven to
    // take a gesture). Body is exception-guarded.
    // v1.25 (item 6): arg1's coordinate space was never verified
    // (v1.6 comment) — prefer the recognizer's own location in the
    // root view (authoritative finger position). The controller
    // keeps it in longPressFastSpeedGesture / realGesture (41.4.0
    // static headers). Both points are recorded, so the next
    // diagnostic shows whether they disagree.
    @try {
    dhSpeedHookCount++;
    UIView *rootView = DHTopViewController().view;
    if (!rootView) rootView = DHKeyWindow();
    CGPoint p = arg1;
    NSString *pointSrc = @"arg1";
    id g = DHValueForKeySafe(self, @"longPressFastSpeedGesture");
    if (![g isKindOfClass:[UIGestureRecognizer class]]) g = DHValueForKeySafe(self, @"realGesture");
    if (rootView && [g isKindOfClass:[UIGestureRecognizer class]]) {
        p = [(UIGestureRecognizer *)g locationInView:rootView];
        pointSrc = @"手势落点";
    }
    if (!rootView) {
        dhSpeedRectProbe = [NSString stringWithFormat:@"长按开始 (%.0f,%.0f) 无 rootView → 原生倍速（未判边缘）", arg1.x, arg1.y];
        %orig;
        return;
    }
    if (DHPointInSpeedEdgeStrip(p, rootView.bounds.size)) {
        dhSpeedEdgeTriggeredCount++;
        dhSpeedRectProbe = [NSString stringWithFormat:@"长按 (%.0f,%.0f)[%@] arg1=(%.0f,%.0f) 在边缘倍速条内（宽%.0fpt）→ 原生倍速", p.x, p.y, pointSrc, arg1.x, arg1.y, DHSpeedEdgeWidth()];
        DHRecordGestureEvent(@"长按 边缘倍速条内 → 原生倍速");
        %orig;
        return;
    }
    dhSpeedEdgeIgnoredCount++;
    dhSpeedRectProbe = [NSString stringWithFormat:@"长按 (%.0f,%.0f)[%@] arg1=(%.0f,%.0f) 在边缘倍速条外（宽%.0fpt）→ 按四区配置", p.x, p.y, pointSrc, arg1.x, arg1.y, DHSpeedEdgeWidth()];
    // v1.6: the point below is the authoritative finger position
    // (gesture location when available, else arg1).
    if (DHHandleGestureAtPoint(rootView, p, YES, self)) return;
    // Outside the edge strips and not handled (default action
    // or a blocked point): do NOT start native speed. The
    // long-press menu still arrives via showDislikeOnVideo: for
    // default zones; a custom action already ran above.
    DHRecordGestureEvent([NSString stringWithFormat:@"长按 (%.0f,%.0f) 边缘条外未启动倍速（默认/被拦）", p.x, p.y]);
    return;
    } @catch (NSException *e) { }
}
- (void)handleLongPressFastSpeed:(UIGestureRecognizer *)gesture {
    // v1.20: the native arg is the gesture — DYYY hooks this same
    // method as handleLongPressFastSpeed:(UILongPressGestureRecognizer *).
    // The v1.4-v1.19 CGPoint declaration read garbage coordinates
    // and forwarded a mismatched argument to %orig.
    // v1.25 (item 6): record every Began/Ended call (x, width,
    // in-strip, %orig or suppressed) — this hook recorded nothing
    // before, so a never-called hook was indistinguishable from a
    // suppressed one. The edge check no longer depends on the
    // v1.24 bisection group (see DHPointInSpeedEdgeStrip).
    BOOL isEdgeEvent = NO;
    if ([gesture isKindOfClass:[UIGestureRecognizer class]] &&
        (gesture.state == UIGestureRecognizerStateBegan || gesture.state == UIGestureRecognizerStateEnded ||
         gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed)) {
        dhSpeedGestureCalls++;
        isEdgeEvent = (gesture.state == UIGestureRecognizerStateBegan);
    }
    @try {
        UIView *rootView = DHTopViewController().view;
        if (!rootView) rootView = DHKeyWindow();
        CGPoint p = (rootView && [gesture isKindOfClass:[UIGestureRecognizer class]]) ? [gesture locationInView:rootView] : CGPointZero;
        if (rootView && !DHPointInSpeedEdgeStrip(p, rootView.bounds.size)) {
            if (isEdgeEvent) {
                dhSpeedGestureSuppressedCount++;
                dhSpeedGestureProbe = [NSString stringWithFormat:@"手势长按开始 (%.0f,%.0f) 边缘外（宽%.0fpt）→ 抑制原生倍速", p.x, p.y, DHSpeedEdgeWidth()];
            }
            return;
        }
        if (isEdgeEvent) {
            dhSpeedGestureProbe = [NSString stringWithFormat:@"手势长按开始 (%.0f,%.0f) 边缘内（宽%.0fpt）→ 原生倍速", p.x, p.y, DHSpeedEdgeWidth()];
        }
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

%hook AWEPlayInteractionLongPressPanelController
- (void)showDislikeOnVideo:(id)arg1 {
    dhPanelHookCount++;
    dhSpeedPanelProbe = @"长按菜单（无落点）→ 原生";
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
                dhSpeedPanelProbe = [NSString stringWithFormat:@"长按菜单 (%.0f,%.0f) 边缘内 → 原生长按菜单", p.x, p.y];
                %orig;
                return;
            }
            if (DHHandleGestureAtPoint(rootView, p, YES, self)) { dhSpeedPanelProbe = [NSString stringWithFormat:@"长按菜单 (%.0f,%.0f) 边缘外 → 四区动作已处理", p.x, p.y]; return; }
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
    if (!DHIsRootSettingsPage(self)) return %orig;
    if (section == 0) DHRecordSettingsInfo(self);
    NSInteger n = %orig;
    return section == 0 ? n + 1 : n;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) return %orig;
    if (indexPath.section == 0 && indexPath.row == 0) return DHMakeSettingsRowCell(tableView);
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        UITableViewCell *cell = %orig(tableView, translated);
        // v1.4 (C): the native first row (translated row 0) gets
        // cornerType 1 (top rounded) from %orig, but our row above
        // it already rounds the card top. Reset it to 0 (middle, no
        // rounding) so the junction has no double-rounded notch.
        if (indexPath.row == 1 && [cell respondsToSelector:@selector(setCornerType:)]) {
            @try { [(AWESettingsTableViewCell *)cell setCornerType:0]; } @catch (NSException *e) {}
        }
        return cell;
    }
    return %orig;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) { %orig; return; }
    if (indexPath.section == 0 && indexPath.row == 0) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        DHOpenSettingsFrom(self);
        return;
    }
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        %orig(tableView, translated);
        return;
    }
    %orig;
}
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) { %orig; return; }
    if (indexPath.section == 0 && indexPath.row == 0) return;
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        %orig(tableView, cell, translated);
        return;
    }
    %orig;
}
- (void)tableView:(UITableView *)tableView didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (!DHIsRootSettingsPage(self)) { %orig; return; }
    if (indexPath.section == 0 && indexPath.row == 0) return;
    if (indexPath.section == 0) {
        NSIndexPath *translated = [NSIndexPath indexPathForRow:indexPath.row - 1 inSection:0];
        %orig(tableView, cell, translated);
        return;
    }
    %orig;
}
%end

// v1.3 fallback: if any of the Swift/ObjC %hooks above never registered
// (e.g. their framework was not loaded when the tweak initialised),
// this UIViewController hook still fires for every VC appearance and
// dispatches by runtime class name. It records the last 30 real pages
// and runs the throttled share scan on layout. No footer is installed.
%hook UIViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    // v1.5 perf: keep this hook light — class-name checks first,
    // no view-tree walks. The diag button installs once (the helper
    // itself is idempotent, but do not even call it when installed).
    CFAbsoluteTime hookStart = CFAbsoluteTimeGetCurrent();
    if (!dhDiagButton || !dhDiagButton.superview || dhDiagButton.window != DHKeyWindow()) DHInstallDiagButton();
    NSString *clsName = NSStringFromClass([self class]);
    DHRecordRecentPage(clsName);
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
    } else if ([clsName isEqualToString:@"AWEIMShareContactListViewController"]) {
        id shareSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DHApplyShareButtonsFrom(shareSelf, @"出现回调");
        });
    } else if ([clsName isEqualToString:@"AWESharePanelViewController"]) {
        id shareSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DHApplyShareButtonsFrom(shareSelf, @"面板出现回调");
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
// v1.6 precedent again: the three Swift like/dislike components
// are only forward-declared by Logos, so the confirm handlers'
// re-entrant calls ([weakSelf likeButtonTapped] etc.) do not
// compile without these declarations.
@interface _TtCV28AWECommentPanelListSwiftImpl6NEWAPI24CommentCellLikeComponent : NSObject
- (void)likeButtonTapped;
@end
@interface _TtCV28AWECommentPanelListSwiftImpl6NEWAPI27CommentCellOldLikeComponent : NSObject
- (void)singleTapAction;
@end
@interface _TtCV28AWECommentPanelListSwiftImpl6NEWAPI27CommentCellDislikeComponent : NSObject
- (void)disLikeButtonTapped;
@end

static char kDHHiddenByUsKey;
static BOOL dhLikeConfirmBypass = NO;
static BOOL dhOldLikeConfirmBypass = NO;
static BOOL dhDislikeConfirmBypass = NO;

// DY778 B1/B2 helper: read the liked state off the component's
// comment model (context commentModel/data ivar, userDigged /
// isLiked). Unreadable state just means a generic confirm title.
static BOOL DHCommentComponentLiked(id component) {
    id model = DHValueForKeySafe(component, @"commentModel");
    if (!model) model = DHIvarValue(component, "commentModel");
    if (!model) model = DHValueForKeySafe(component, @"data");
    if (!model) return NO;
    id v = DHValueForKeySafe(model, @"userDigged");
    if ([v respondsToSelector:@selector(boolValue)]) return [v boolValue];
    v = DHValueForKeySafe(model, @"isLiked");
    if ([v respondsToSelector:@selector(boolValue)]) return [v boolValue];
    return NO;
}

// ---------- DY778 comment settings: like / dislike confirm ----------
%hook _TtCV28AWECommentPanelListSwiftImpl6NEWAPI24CommentCellLikeComponent
- (void)likeButtonTapped {
    if (DHCommentLikeConfirmEnabled() && !dhLikeConfirmBypass) {
        BOOL liked = DHCommentComponentLiked(self);
        __weak typeof(self) weakSelf = self;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认操作" message:(liked ? @"取消点赞这条评论？" : @"点赞这条评论？") preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:liked ? @"取消点赞" : @"点赞" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            dhLikeConfirmBypass = YES;
            [weakSelf likeButtonTapped];
            dhLikeConfirmBypass = NO;
        }]];
        [DHTopViewController() presentViewController:ac animated:YES completion:nil];
        return;
    }
    %orig;
}
%end

%hook _TtCV28AWECommentPanelListSwiftImpl6NEWAPI27CommentCellOldLikeComponent
- (void)singleTapAction {
    if (DHCommentLikeConfirmEnabled() && !dhOldLikeConfirmBypass) {
        BOOL liked = DHCommentComponentLiked(self);
        __weak typeof(self) weakSelf = self;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认操作" message:(liked ? @"取消点赞这条评论？" : @"点赞这条评论？") preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:liked ? @"取消点赞" : @"点赞" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            dhOldLikeConfirmBypass = YES;
            [weakSelf singleTapAction];
            dhOldLikeConfirmBypass = NO;
        }]];
        [DHTopViewController() presentViewController:ac animated:YES completion:nil];
        return;
    }
    %orig;
}
%end

%hook _TtCV28AWECommentPanelListSwiftImpl6NEWAPI27CommentCellDislikeComponent
- (void)disLikeButtonTapped {
    if (DHCommentDislikeConfirmEnabled() && !dhDislikeConfirmBypass) {
        __weak typeof(self) weakSelf = self;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认操作" message:@"点踩这条评论？" preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:@"点踩" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            dhDislikeConfirmBypass = YES;
            [weakSelf disLikeButtonTapped];
            dhDislikeConfirmBypass = NO;
        }]];
        [DHTopViewController() presentViewController:ac animated:YES completion:nil];
        return;
    }
    %orig;
}
%end

// ---------- Clown mode (our own design — DY778/DYYY have none) ----------
// Comment-list avatars (24-60pt image views inside the comment
// panel) are swapped for the rendered clown image. Two cheap
// static gates keep this off the hot path when clown mode is off
// or the comment panel is not open. No count limit exists.
%hook UIImageView
- (void)setImage:(UIImage *)image {
    if (dhClownOn && dhCommentPanelVisible && image && image != DHClownImage()) {
        CGSize s = self.bounds.size;
        if (s.width >= 24 && s.width <= 60 && s.height >= 24 && s.height <= 60) {
            id vc = DHInteractionVCFromObject(self);
            NSString *vcName = vc ? NSStringFromClass([vc class]) : @"";
            if ([vcName containsString:@"CommentViewController"] || vc == dhCommentListVC) {
                dhClownReplaceCount++;
                %orig(DHClownImage());
                return;
            }
        }
    }
    %orig;
}
%end

// ---------- DYKiller 1: share-panel slimming ----------
// 41.4.0 builds the function rows in
// generateCutomShareFunctionDataSourceWithshareContext:... (the
// setDataSource: entry DYKiller used on 41.3.0 does not exist on
// this class in 41.4.0). Filter the generated rows by the catalog
// switches; the filter also records newly seen items.
%hook AWESharePanelFunctionsDataManager
- (NSArray *)generateCutomShareFunctionDataSourceWithshareContext:(id)shareContext CustomConfiguration:(id)configuration shareView:(id)shareView {
    dhShareMenuGenerateCalls++;
    NSArray *ds = %orig(shareContext, configuration, shareView);
    NSUInteger before = 0;
    for (id row in ds) before += [row isKindOfClass:[NSArray class]] ? [(NSArray *)row count] : 1;
    NSArray *filtered = DHShareMenuFilterDataSource(ds);
    NSUInteger after = 0;
    for (id row in filtered) after += [row isKindOfClass:[NSArray class]] ? [(NSArray *)row count] : 1;
    dhShareMenuFilteredOut += (NSInteger)(before - after);
    dhShareMenuProbe = [NSString stringWithFormat:@"generate调用 %ld 次，目录 %lu 项，本次过滤掉 %lu 项（累计 %ld）", (long)dhShareMenuGenerateCalls, (unsigned long)DHShareMenuCatalog().count, (unsigned long)(before - after), (long)dhShareMenuFilteredOut];
    return filtered;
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
    if (!DHV124ProfileEnabled()) return;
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
    if (!DHV124ProfileEnabled()) return;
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
    if (!DHV124ProfileEnabled()) return;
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
    if (!DHV124ProfileEnabled()) return;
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
    if (!DHV124ProfileEnabled()) return;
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

// v1.24 bisection: 主页精简组 — %hook AWEProfileAvatarSectionControllerV2 (v1.19+ new, gated by DHV124 switches)
%group DHV124G20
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
    // v1.24: gated by the Profile bisection group.
    if (DHV124ProfileEnabled() && [DHProfileCapsuleComponents() count]) { DHProfileCapsuleApplyAll(); return; }
    NSInteger m = DHProfileModeForKey(@"DouyinHelperProfileGenericCapsule");
    if (m == 1) DHApplyFadeToSubviewsMatching(self, @"GenericOperation", 0);
    else if (m == 0) DHApplyFadeToSubviewsMatching(self, @"GenericOperation", 1);
}
%end

// v1.24 bisection: 主页精简组 — %hook AWEProfileHeaderViewModel (v1.19+ new, gated by DHV124 switches)
%group DHV124G21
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
    dhProfileSectionDropped += dropped;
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
    if (DHV124ProfileEnabled() && [DHDefaults() boolForKey:@"DouyinHelperProfileHideEmptyGuide"]) {
        dhProfileEmptyGuideHiddenCount++;
        return 0;
    }
    return %orig;
}
- (void)configWithUserModel:(id)user context:(id)context {
    %orig;
    UIView *body = DHValueForKeySafe(self, @"bodyView");
    if (![body isKindOfClass:[UIView class]]) return;
    if (DHV124ProfileEnabled() && [DHDefaults() boolForKey:@"DouyinHelperProfileHideEmptyGuide"]) body.hidden = YES;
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
    if (!removeWorks && !removeDaily && !removeFavorites && !removeLikes && !removeFootprint) return tabs;
    NSInteger removed = 0;
    NSMutableArray *kept = [NSMutableArray array];
    for (id tab in tabs) {
        if (![tab respondsToSelector:@selector(profileTabType)]) { [kept addObject:tab]; continue; }
        NSInteger type = ((NSInteger (*)(id, SEL))objc_msgSend)(tab, @selector(profileTabType));
        BOOL drop = (type == 0 && removeWorks) || (type == 38 && removeDaily) || (type == 16 && removeFavorites) || (type == 2 && removeLikes) || (type == 46 && removeFootprint);
        if (drop) removed++;
        else [kept addObject:tab];
    }
    if (removed) {
        // v1.21: do NOT write the filtered list back into the
        // helper (see the DHProfileTabStore note above) —
        // returning the filtered array from this getter is
        // the enforcement.
        dhProfileTabRemovedCount += removed;
        dhProfileTabProbe = [NSString stringWithFormat:@"过滤 %ld 次，本次去掉 %ld 个分页（作品=%@ 日常=%@ 收藏=%@ 喜欢=%@ 足迹=%@）", (long)dhProfileTabFilterRuns, (long)removed, removeWorks ? @"是" : @"否", removeDaily ? @"是" : @"否", removeFavorites ? @"是" : @"否", removeLikes ? @"是" : @"否", removeFootprint ? @"是" : @"否"];
    }
    return kept;

    } @catch (NSException *e) { return tabs; }
}
static void DHProfileTabsHideRefresh(void) {
    @try {
    if (!DHV124ProfileEnabled()) return;
    // Hide mode (1) has no DYKiller equivalent for tabs — fade the
    // segment button whose title matches the tab name (v1.18
    // behaviour, kept so the 隐藏 option still does something).
    NSArray *keys = @[@"DouyinHelperProfileTabWorks", @"DouyinHelperProfileTabDaily", @"DouyinHelperProfileTabFavorites", @"DouyinHelperProfileTabLikes", @"DouyinHelperProfileTabFootprint"];
    NSArray *names = @[@"作品", @"日常", @"收藏", @"喜欢", @"足迹"];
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
    return [DHDefaults() boolForKey:@"DouyinHelperProfileTabsForceRefresh"];
}
static void DHProfileTabsRefresh(void) {
    if (!DHV124ProfileEnabled()) return;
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
// v1.24 bisection: 主页精简组 — %hook AWEUserProfileTabHelper (v1.19+ new, gated by DHV124 switches)
%group DHV124G22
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

// ---------- DYKiller 4: block left-swipe sidebar ----------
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
    // v1.18 (item 3): fullscreen -> tab bar background transparent.
    DHFullscreenTabBarBackdropSync(self);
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
    if (DHProgressAlwaysVisibleEnabled()) return NO;
    return %orig;
}
%end

%hook AWEFeedProgressSlider
- (void)layoutSubviews {
    %orig;
    UIView *right = DHValueForKeySafe(self, @"sliderRightView");
    if ([right isKindOfClass:[UIView class]]) DHAdjustFade(right, DHProgressPlayedOnlyEnabled() ? 0 : 1, CGSizeZero);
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
%hook AWEFeedBackgroundPlayManager
- (void)updateNowPlayingInfoWhenResiginActive {
    if (DHBlockNowPlayingEnabled()) return;
    %orig;
}
- (void)updateNowPlayingInfo {
    if (DHBlockNowPlayingEnabled()) return;
    %orig;
}
%end

%hook AWEAwemeBackgroundPlayModule
- (BOOL)updateNowPlayingInfoWhenResiginActive {
    if (DHBlockNowPlayingEnabled()) return NO;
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
%hook _TtC33AWECommentLongPressPanelSwiftImpl32CommentLongPressPanelCopyElement
- (void)elementTapped {
    %orig;
    if (!DHCommentCopyWithoutNameEnabled()) return;
    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    NSString *s = pb.string;
    NSString *stripped = DHStripCommentCopyName(s);
    if (stripped && ![stripped isEqualToString:s]) pb.string = stripped;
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

// ---------- v1.19 (item 7): DYKiller DKVideoFeedTable port ----------
// THE core missing piece in v1.18: the video table itself must be
// stretched to the superview height, otherwise the video never
// extends behind the tab bar and black shows through. The original
// height is recorded once via assoc so fullscreen-off restores it.
static char kDHFeedTableOrigHeightKey;
static char kDHFeedTablePinnedHeightKey;
static BOOL DHFeedTableIsTable(UITableView *table) {
    if (![table isKindOfClass:[UITableView class]]) return NO;
    NSString *cn = NSStringFromClass([table class]);
    return [cn isEqualToString:@"AWEFeedDataSafeTableView"] || [cn isEqualToString:@"AWEFeedTableView"];
}
static BOOL DHTableViewOf(UIView *view, UITableView **out) {
    if (!view) return NO;
    UIView *cursor = view;
    for (NSInteger i = 0; i < 8; i++) {
        cursor = cursor.superview;
        if (!cursor) return NO;
        if (DHFeedTableIsTable((UITableView *)cursor)) { *out = (UITableView *)cursor; return YES; }
    }
    return NO;
}
static UIView *DHFeedTableForView(UIView *view) {
    UITableView *table = nil;
    if (!DHTableViewOf(view, &table)) return nil;
    return table;
}
static BOOL DHFeedTableAdjustFrame(UITableView *table) {
    @try {
    if (!DHV124FullscreenEnabled()) return NO;
    if (!DHFullscreenEnabled()) return NO;
    if (!DHFeedTableIsTable(table)) return NO;
    CGRect frame = table.frame;
    CGFloat target = table.superview.bounds.size.height;
    if (target < 1) return NO;
    // Guard (DYKiller): already at target, or the current height is
    // less than half the target (early layout half-size) — leave it.
    if (frame.size.height >= target - 0.5 || frame.size.height < target * 0.5) return NO;
    NSNumber *original = objc_getAssociatedObject(table, &kDHFeedTableOrigHeightKey);
    if (!original) objc_setAssociatedObject(table, &kDHFeedTableOrigHeightKey, @(frame.size.height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dhFullscreenTableStretchedCount++;
    frame.size.height = target;
    table.frame = frame;
    return YES;

    } @catch (NSException *e) { return NO; }
}
static void DHFeedTableLayoutSync(UITableView *table) {
    @try {
    if (!table || !DHFeedTableIsTable(table)) return;
    if (![table.superview isKindOfClass:[UIView class]] || !table.window) return;
    // A table whose height was stretched keeps its original height
    // recorded; on every layout sync it back to full height.
    if (DHFeedTableAdjustFrame(table)) return;
    NSNumber *original = objc_getAssociatedObject(table, &kDHFeedTableOrigHeightKey);
    if (!original) return;
    if (!DHFullscreenEnabled()) return;
    CGRect frame = table.frame;
    CGFloat target = table.superview.bounds.size.height;
    if (target < 1 || frame.size.height >= target - 0.5) return;
    frame.size.height = target;
    table.frame = frame;

    } @catch (NSException *e) { return; }
}
static CGFloat DHFeedOriginalHeight(UITableView *table) {
    if (!table) return -1;
    NSNumber *original = objc_getAssociatedObject(table, &kDHFeedTableOrigHeightKey);
    return original ? [original doubleValue] : -1;
}
static void DHFullscreenTableRestore(void) {
    @try {
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    NSMutableArray *all = [NSMutableArray array];
    DHFindViewsOfClass(win, [UITableView class], all);
    for (UITableView *table in all) {
        if (!DHFeedTableIsTable(table)) continue;
        NSNumber *original = objc_getAssociatedObject(table, &kDHFeedTableOrigHeightKey);
        if (!original) continue;
        if (fabs(table.frame.size.height - [original doubleValue]) > 0.5) {
            CGRect frame = table.frame;
            frame.size.height = [original doubleValue];
            table.frame = frame;
        }
        objc_setAssociatedObject(table, &kDHFeedTableOrigHeightKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    } @catch (NSException *e) { return; }
}
static BOOL DHFeedHUDAdjustFrame(UIView *view) {
    @try {
    if (!DHV124FullscreenEnabled()) return NO;
    if (!DHFullscreenEnabled()) return NO;
    UITableView *table = nil;
    if (!DHTableViewOf(view, &table)) return NO;
    if (!table.window || table.transform.a != 1.0) return NO;
    NSNumber *pinned = objc_getAssociatedObject(table, &kDHFeedTablePinnedHeightKey);
    if (!pinned) return NO;
    CGFloat pinnedHeight = [pinned doubleValue];
    CGRect frame = view.frame;
    if (frame.size.height <= pinnedHeight + 0.5) return NO;
    dhFullscreenHUDPinCount++;
    frame.size.height = pinnedHeight;
    view.frame = frame;
    return YES;

    } @catch (NSException *e) { return NO; }
}
static BOOL DHPrepareDetailTable(id controller) {
    @try {
    if (!DHV124FullscreenEnabled()) return NO;
    if (!controller) return NO;
    UIViewController *vc = (UIViewController *)controller;
    if (!vc.viewIfLoaded) return NO;
    if (!vc.view.window || vc.view.window.windowLevel != UIWindowLevelNormal) return NO;
    UITableView *table = nil;
    for (UIView *sub in vc.view.subviews) {
        if ([sub isKindOfClass:[UITableView class]] && DHFeedTableIsTable((UITableView *)sub)) { table = (UITableView *)sub; break; }
    }
    if (!table) return NO;
    if (table.superview && table.superview != vc.view && ![table isDescendantOfView:vc.view]) return NO;
    if (table.transform.a != 1.0) return NO;
    return DHFeedTableAdjustFrame(table);

    } @catch (NSException *e) { return NO; }
}

// ---------- DYKiller VideoFullscreen: stretch the Merge container ----------
// Hot path: every UIView setFrame: runs here, so the first check is a
// single BOOL read; DHFullscreenTargetFrame returns CGRectNull for
// every view except the Merge VC's own container (see its comment).
%hook UIView
- (void)setFrame:(CGRect)frame {
    if (dhFullscreenOnCached) {
        // DYKiller DKVideoGeometry DKAdjustFrame: the Merge container
        // takes the target frame; the PlayInteraction HUD is pinned
        // to the table's recorded original height.
        Class mergeCls = DHMergeClassCached();
        if (mergeCls && [self.nextResponder isKindOfClass:mergeCls]) dhFullscreenMergeSeen++;
        CGRect target = DHFullscreenTargetFrame(self);
        if (!CGRectIsNull(target)) {
            dhFullscreenTargetComputed++;
            if (!DHRectsClose(target, frame)) {
                dhFullscreenAdjustedCount++;
                %orig(target);
                return;
            }
        }
        NSString *cn = NSStringFromClass([self class]);
        if ([cn isEqualToString:@"AWEPlayInteractionView"] || [cn isEqualToString:@"AWEPlayInteractionViewController"]) {
            if (DHFeedHUDAdjustFrame(self)) return;
        }
    }
    %orig(frame);
}
%end

// v1.19 (item 7): feed-table stretch + VC layout sync (DKVideoFeedTable).
// v1.24 bisection: 全屏组 — %hook AWEFeedDataSafeTableView (v1.19+ new, gated by DHV124 switches)
%group DHV124G09
%hook AWEFeedDataSafeTableView
- (void)setFrame:(CGRect)frame {
    %orig;
    DHFeedTableLayoutSync((UITableView *)self);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEFeedTableView (v1.19+ new, gated by DHV124 switches)
%group DHV124G10
%hook AWEFeedTableView
- (void)setFrame:(CGRect)frame {
    %orig;
    DHFeedTableLayoutSync((UITableView *)self);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEFeedTableViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G11
%hook AWEFeedTableViewController
- (void)viewDidLayoutSubviews {
    %orig;
    DHPrepareDetailTable(self);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEAwemeDetailTableViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G02
%hook AWEAwemeDetailTableViewController
- (void)viewDidLayoutSubviews {
    %orig;
    DHPrepareDetailTable(self);
}
%end
%end

// v1.17 (item 1): layout-time補正 — when Douyin lays the Merge VC out
// (e.g. after the comment panel shrinks it), re-nail the root view
// here too, not only in setFrame:.
%hook AWEDPlayerViewController_Merge
- (void)viewDidLayoutSubviews {
    %orig;
    if (!dhFullscreenOnCached) return;
    UIView *root = [(UIViewController *)self view];
    if (![root isKindOfClass:[UIView class]]) return;
    if (!DHMergeCanCoverScreen(self)) return;
    CGRect target = DHFullscreenTargetFrame(root);
    if (CGRectIsNull(target) || DHRectsClose(target, root.frame)) return;
    root.frame = target;
    dhFullscreenPinLayoutCount++;
}
%end

// v1.18 (item 1 + item 3): DYKiller DKVideoPageChrome port.
// willDisplay pins the Merge container to the fullscreen target
// (fixes the "先写 frame 后绑 model" reuse lag); videoDidShrink
// is skipped while fullscreen is on, so opening the comment
// panel no longer leaves a black shrink gap above the panel -
// the video stays full-frame behind the panel. The gradient is
// kept at alpha 1.0 like DYKiller. When fullscreen is off, both
// behave natively.
%hook AWEDPlayerViewController_Merge
- (void)willDisplay {
    %orig;
    if (!dhFullscreenOnCached) return;
    if (!DHMergeCanCoverScreen(self)) return;
    UIView *root = [(UIViewController *)self view];
    if (![root isKindOfClass:[UIView class]]) return;
    CGRect target = DHFullscreenTargetFrame(root);
    if (CGRectIsNull(target) || DHRectsClose(target, root.frame)) return;
    root.frame = target;
    dhFullscreenPinWillDisplayCount++;
}
- (void)videoDidShrink {
    if (!dhFullscreenOnCached) { %orig; return; }
    UIView *gradient = DHValueForKeySafe(self, @"gradientBackgroundView");
    if ([gradient isKindOfClass:[UIView class]] && gradient.alpha < 1.0) gradient.alpha = 1.0;
    // Skipped on purpose: the video stays full-frame, so no black
    // gap opens between the video and the comment panel.
}
%end

// ---------- v1.18 (item 3): fullscreen backdrop + transparency (DYKiller port) ----------
// Backdrop: AWEPlayVideoViewController's playerBackgroundView color
// is extended onto the first ancestor that sticks out below the
// content (DKVideoPageChrome DKSyncBackdrop); the saved color is
// restored when fullscreen/backdrop is off. Tab bar: the 4 backdrop
// ivars fade to 0 (DKTabBarBackdrop). Long-press speed hint:
// AFDFastSpeedView's 3 background slots go clear; clear-screen
// controls: AFDRoundRectangleBoxView goes clear + its blurView
// fades, but only inside the pure-mode page (DKPlaybackOverlay).
// Progress underline: the feed container's progressSliderUnderView
// fades out (DKProgressUnderline).
static char kDHBackdropAppliedKey;
static char kDHCellBackdropKey;
static char kDHClearBackgroundKey;
static __weak UITabBar *dhLastTabBar = nil;
static char kDHTabBarOrigBGKey;
static char kDHTabBarOrigOpaqueKey;
static const char *kDHBackdropIvars[] = {"_backgroundView", "_awe_blurView", "_skinContainerView", "_separatorLine"};
static CGFloat dhFullscreenLastTabBarFactor = -1;
static NSHashTable *DHFullscreenUnderlineFeeds(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHFullscreenUnderlineViews(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHFullscreenUnderlineStates(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHFullscreenSpeedViews(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static NSHashTable *DHFullscreenPureControls(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static void DHAdjustClearBackground(UIView *view, BOOL clear) {
    if (![view isKindOfClass:[UIView class]]) return;
    if (clear) {
        if (!objc_getAssociatedObject(view, &kDHClearBackgroundKey)) {
            objc_setAssociatedObject(view, &kDHClearBackgroundKey, view.backgroundColor ?: (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        view.backgroundColor = [UIColor clearColor];
        return;
    }
    id orig = objc_getAssociatedObject(view, &kDHClearBackgroundKey);
    if (orig) {
        view.backgroundColor = orig == (id)[NSNull null] ? nil : (UIColor *)orig;
        objc_setAssociatedObject(view, &kDHClearBackgroundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static UIView *DHBackdropCanvas(UIView *anchor) {
    UIView *contentView = DHCellContentViewOf(anchor);
    if (!contentView) return nil;
    for (UIView *ancestor = anchor.superview; ancestor; ancestor = ancestor.superview) {
        CGRect rect = [anchor convertRect:anchor.bounds toView:ancestor];
        if (CGRectGetHeight(ancestor.bounds) > CGRectGetMaxY(rect) + 0.5) return ancestor;
        if (ancestor == contentView) break;
    }
    return nil;
}
static void DHRestoreBackdrop(UIView *anchor, UIView *except) {
    UIView *ancestor = anchor.superview;
    for (NSUInteger i = 0; ancestor && i < 12; i++, ancestor = ancestor.superview) {
        if (ancestor == except) continue;
        id baseline = objc_getAssociatedObject(ancestor, &kDHCellBackdropKey);
        if (!baseline) continue;
        ancestor.backgroundColor = baseline == (id)[NSNull null] ? nil : (UIColor *)baseline;
        objc_setAssociatedObject(ancestor, &kDHCellBackdropKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static void DHSyncBackdrop(id owner, UIView *anchor, UIColor *color) {
    BOOL applied = objc_getAssociatedObject(owner, &kDHBackdropAppliedKey) != nil;
    if (!anchor || (!color && !applied)) return;
    UIView *canvas = color ? DHBackdropCanvas(anchor) : nil;
    DHRestoreBackdrop(anchor, canvas);
    if (!canvas) {
        objc_setAssociatedObject(owner, &kDHBackdropAppliedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!objc_getAssociatedObject(canvas, &kDHCellBackdropKey)) {
        objc_setAssociatedObject(canvas, &kDHCellBackdropKey, canvas.backgroundColor ?: (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![canvas.backgroundColor isEqual:color]) {
        canvas.backgroundColor = color;
        dhFullscreenBackdropAppliedCount++;
    }
    objc_setAssociatedObject(owner, &kDHBackdropAppliedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static UIColor *DHPlayerBackdropColor(id controller) {
    UIView *backdrop = nil;
    if ([controller respondsToSelector:@selector(getPlayerBackgroundView)]) {
        backdrop = ((UIView *(*)(id, SEL))objc_msgSend)(controller, @selector(getPlayerBackgroundView));
    } else {
        backdrop = DHValueForKeySafe(controller, @"playerBackgroundView");
    }
    return (backdrop.superview && !backdrop.hidden) ? backdrop.backgroundColor : nil;
}
static BOOL DHIsUnderRichContent(id controller) {
    Class richCls = NSClassFromString(@"RichContentContainerViewController");
    if (!richCls) return NO;
    id c = controller;
    for (NSUInteger i = 0; c && i < 12; i++) {
        if ([c isKindOfClass:richCls]) return YES;
        if (![c isKindOfClass:[UIViewController class]]) break;
        c = [(UIViewController *)c parentViewController];
    }
    return NO;
}
static void DHSyncPlayerBackdrop(id controller) {
    if (DHIsUnderRichContent(controller)) return;
    UIView *anchor = nil;
    if ([controller isKindOfClass:[UIViewController class]]) anchor = [(UIViewController *)controller view];
    BOOL on = DHFullscreenEnabled();
    DHSyncBackdrop(controller, anchor, on ? DHPlayerBackdropColor(controller) : nil);
}
// v1.22 (item 5): "rgba(r,g,b,a)" for the tab-bar probe.
static NSString *DHColorDesc(UIColor *c) {
    if (!c) return @"nil";
    if (c == [UIColor clearColor]) return @"clear";
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([c getRed:&r green:&g blue:&b alpha:&a]) {
        return [NSString stringWithFormat:@"rgba(%.2f,%.2f,%.2f,%.2f)", r, g, b, a];
    }
    CGFloat w = 0;
    if ([c getWhite:&w alpha:&a]) {
        return [NSString stringWithFormat:@"gray(%.2f,%.2f)", w, a];
    }
    return @"?";
}

// v1.22 (item 5): record the tab bar's REAL background on 41.4.0 —
// appearance effects, every subview's class + background color, the
// floating platter's glassEffect, and the filler below the bar. This
// is the evidence for what actually paints the black home tab bar;
// no more guessing from DYKiller's class names.
static void DHFullscreenProbeTabBar(id bar, BOOL applied) {
    @try {
    if (![bar isKindOfClass:[UIView class]]) return;
    UITabBar *tabBar = (UITabBar *)bar;
    NSMutableString *out = [NSMutableString stringWithFormat:@"%@ 背景=%@ opaque=%@ 透明%@",
        NSStringFromClass([tabBar class]), DHColorDesc(tabBar.backgroundColor),
        tabBar.opaque ? @"YES" : @"NO", applied ? @"已应用" : @"未应用"];
    if ([tabBar isKindOfClass:[UITabBar class]]) {
        UITabBarAppearance *stdApp = tabBar.standardAppearance;
        UITabBarAppearance *edgeApp = nil;
        if (@available(iOS 15.0, *)) edgeApp = tabBar.scrollEdgeAppearance;
        [out appendFormat:@" 外观bg=%@/%@ effect=%@/%@",
            DHColorDesc(stdApp.backgroundColor), DHColorDesc(edgeApp.backgroundColor),
            stdApp.backgroundEffect ? NSStringFromClass([stdApp.backgroundEffect class]) : @"nil",
            edgeApp.backgroundEffect ? NSStringFromClass([edgeApp.backgroundEffect class]) : @"nil"];
    }
    NSMutableArray *all = [NSMutableArray array];
    DHFindViewsOfClass(tabBar, [UIView class], all);
    NSInteger shown = 0;
    for (UIView *v in all) {
        if (v == tabBar) continue;
        NSString *cn = NSStringFromClass([v class]);
        BOOL interesting = [cn containsString:@"Background"] || [cn containsString:@"Platter"] ||
            [cn containsString:@"Blur"] || [v isKindOfClass:[UIVisualEffectView class]];
        if (!interesting) continue;
        id glass = nil;
        @try { glass = [v valueForKey:@"glassEffect"]; } @catch (NSException *e) { glass = nil; }
        [out appendFormat:@" [%@ bg=%@ a=%.2f%@%@]",
            cn, DHColorDesc(v.backgroundColor), v.alpha,
            v.hidden ? @" hidden" : @"",
            glass ? @" glassEffect有" : @""];
        if (++shown >= 6) break;
    }
    if (tabBar.superview) {
        [out appendFormat:@" 父=%@ bg=%@ 子数=%lu",
            NSStringFromClass([tabBar.superview class]), DHColorDesc(tabBar.superview.backgroundColor),
            (unsigned long)tabBar.superview.subviews.count];
        for (UIView *sib in tabBar.superview.subviews) {
            if (sib == tabBar) continue;
            if (CGRectGetMinY(sib.frame) < CGRectGetMaxY(tabBar.frame) - 1) continue;
            [out appendFormat:@" 下方填充=%@ bg=%@", NSStringFromClass([sib class]), DHColorDesc(sib.backgroundColor)];
        }
    }
    if (out.length > 900) out = [[out substringToIndex:900] mutableCopy];
    dhFullscreenTabBarProbe = [out copy];
    } @catch (NSException *e) { return; }
}

// v1.22 (item 5): clear/restore the tab bar's real background layers.
// v1.19 only cleared backgroundColor/backgroundImage + 4 ivars, but on
// 41.4.0/iOS 27 the home bar is a floating capsule: its background comes
// from the UITabBarAppearance (standard/scrollEdge) and the platter's
// glassEffect, neither of which the v1.19 clear touched — that is why
// the bar stayed black. Everything cleared here is saved per-view and
// restored when fullscreen/transparent turns off.
static void DHFullscreenTabBarBackdropSync(id bar) {
    @try {
    if (!DHV124FullscreenEnabled()) return;
    if (![bar isKindOfClass:[UIView class]]) return;
    CGFloat factor = (DHFullscreenEnabled()) ? 0.0 : 1.0;
    if (factor != dhFullscreenLastTabBarFactor) {
        dhFullscreenLastTabBarFactor = factor;
        if (factor < 0.5) dhFullscreenTransparentAppliedCount++;
    }
    for (NSUInteger i = 0; i < 4; i++) {
        UIView *view = DHIvarValue(bar, kDHBackdropIvars[i]);
        DHAdjustFade(view, factor, CGSizeZero);
    }
    // v1.19 (item 7): clear the tab bar's OWN background too — the
    // 4-ivar fade above hides the backdrop views, but the bar's
    // backgroundColor / backgroundImage / blur can still paint a
    // black opaque rectangle under the video (item 2's screenshot).
    // Originals are recorded once and restored when transparent
    // mode turns off.
    if ([bar isKindOfClass:[UITabBar class]]) {
        UITabBar *tabBar = (UITabBar *)bar;
        dhLastTabBar = tabBar;
        if (factor < 0.5) {
            if (!objc_getAssociatedObject(tabBar, &kDHTabBarOrigBGKey)) {
                objc_setAssociatedObject(tabBar, &kDHTabBarOrigBGKey, tabBar.backgroundColor ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(tabBar, &kDHTabBarOrigOpaqueKey, @(tabBar.opaque), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (tabBar.backgroundColor != [UIColor clearColor] || tabBar.backgroundImage || tabBar.opaque) {
                tabBar.backgroundColor = [UIColor clearColor];
                tabBar.backgroundImage = nil;
                tabBar.shadowImage = nil;
                tabBar.opaque = NO;
                dhFullscreenTabBarBgClearedCount++;
            }
        } else {
            id origBG = objc_getAssociatedObject(tabBar, &kDHTabBarOrigBGKey);
            if (origBG) {
                tabBar.backgroundColor = (origBG == [NSNull null]) ? nil : origBG;
                NSNumber *origOpaque = objc_getAssociatedObject(tabBar, &kDHTabBarOrigOpaqueKey);
                if (origOpaque) tabBar.opaque = [origOpaque boolValue];
                objc_setAssociatedObject(tabBar, &kDHTabBarOrigBGKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(tabBar, &kDHTabBarOrigOpaqueKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }

    } @catch (NSException *e) { return; }
}
static void DHFullscreenSpeedSync(UIView *view) {
    if (![view isKindOfClass:[UIView class]]) return;
    [DHFullscreenSpeedViews() addObject:view];
    BOOL active = DHFullscreenEnabled();
    for (NSString *key in @[@"bottomBlackView", @"bottomBackGroundView", @"foldableBottomTextBackgroundView"]) {
        UIView *bg = DHValueForKeySafe(view, key);
        if (![bg isKindOfClass:[UIView class]]) continue;
        DHAdjustClearBackground(bg, active);
    }
}
static BOOL DHFullscreenIsPureControl(UIView *view) {
    Class pureCls = NSClassFromString(@"AFDPureModePageContainerViewController");
    if (!pureCls) return NO;
    for (UIResponder *owner = view.nextResponder; owner; owner = owner.nextResponder) {
        if ([owner isKindOfClass:pureCls]) return YES;
    }
    return NO;
}
static void DHFullscreenPureSync(UIView *box) {
    if (![box isKindOfClass:[UIView class]]) return;
    BOOL active = DHFullscreenEnabled() && DHFullscreenIsPureControl(box);
    if (active) [DHFullscreenPureControls() addObject:box];
    DHAdjustClearBackground(box, active);
    UIView *blur = DHValueForKeySafe(box, @"blurView");
    DHAdjustFade(blur, active ? 0.0 : 1.0, CGSizeZero);
}
static void DHFullscreenRefreshOverlays(void) {
    @try {
    for (UIView *view in [DHFullscreenUnderlineViews() allObjects]) {
        DHAdjustFade(view, (DHFullscreenEnabled()) ? 0 : 1, CGSizeZero);
    }
    for (id state in [DHFullscreenUnderlineStates() allObjects]) {
        if ([state respondsToSelector:@selector(updateProgressSliderUnderView)]) {
            ((void (*)(id, SEL))objc_msgSend)(state, @selector(updateProgressSliderUnderView));
        }
    }
    for (UIView *view in [DHFullscreenSpeedViews() allObjects]) DHFullscreenSpeedSync(view);
    for (UIView *box in [DHFullscreenPureControls() allObjects]) DHFullscreenPureSync(box);
    for (UIView *progress in [DHPureProgressViews() allObjects]) DHPureProgressLayout(progress);

    } @catch (NSException *e) { return; }
}
static void DHFullscreenRefreshAll(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ DHFullscreenRefreshAll(); }); return; }
    DHNoteRefreshRun(@"全屏刷新");
    @try {
    dhFullscreenOnCached = DHFullscreenEnabled();
    // v1.19 (item 7): DYKiller restore/refresh model — no more
    // re-nail. When off: restore stretched tables, card fits, page
    // chrome, immersion; when on: sync pure pages and immersion.
    if (!dhFullscreenOnCached) {
        DHFullscreenTableRestore();
        DHFeedCardRestore();
        DHPageChromeVisualRestore();
    }
    DHFullscreenRefreshPurePages();
    DHImmersionSetNeedsUpdate();
    DHFullscreenRefreshOverlays();
    if (dhLastTabBar) DHFullscreenTabBarBackdropSync(dhLastTabBar);
    UIWindow *win = DHKeyWindow();
    if (win) [[win rootViewController].view setNeedsLayout];

    } @catch (NSException *e) { return; }
}
// ---------- v1.19 (item 7): DYKiller DKVideoDetailTable port ----------
// The detail (related-video) table's rows are sized for the
// tab-bar height; in fullscreen they must be full-page height.
static id DHDetailTableReference(id controller) {
    // NOTE: [AWEAwemeDetailTableViewController class] would emit
    // _OBJC_CLASS_$_AWEAwemeDetailTableViewController, which does not
    // exist at link time (the class only exists inside Douyin).
    Class cls = NSClassFromString(@"AWEAwemeDetailTableViewController");
    if (cls && [controller isKindOfClass:cls]) return controller;
    return nil;
}
static CGFloat DHDetailFullPageHeight(UITableView *table, CGFloat nativeHeight, BOOL alignTarget) {
    CGFloat original = DHFeedOriginalHeight(table);
    if (original < 0) return nativeHeight;
    CGFloat target = table.superview.bounds.size.height;
    if (target <= original + 0.5) return nativeHeight;
    if (fabs(nativeHeight - original) > 0.5 && (!alignTarget || fabs(nativeHeight - target) > 0.5)) return nativeHeight;
    return target;
}
static void DHBindLiveCardTable(UIViewController *controller) {
    @try {
    id layoutController = DHValueForKeySafe(controller, @"liveCardLayoutController");
    id dataLayer = DHValueForKeySafe(layoutController, @"dataLayer");
    if (!dataLayer || ![dataLayer respondsToSelector:@selector(normalHeight)]) return;
    if (![dataLayer respondsToSelector:@selector(setNormalHeight:)]) return;
    UITableView *table = nil;
    for (UIView *sub in controller.view.subviews) {
        if ([sub isKindOfClass:[UITableView class]] && DHFeedTableIsTable((UITableView *)sub)) { table = (UITableView *)sub; break; }
    }
    if (!table) return;
    CGFloat target = table.superview.bounds.size.height;
    if (target < 1) return;
    ((void (*)(id, SEL, CGFloat))objc_msgSend)(dataLayer, @selector(setNormalHeight:), target);

    } @catch (NSException *e) { return; }
}
static CGFloat DHDetailRowHeight(id controller, CGFloat nativeHeight) {
    @try {
    if (!DHFullscreenEnabled()) return nativeHeight;
    UITableView *table = nil;
    UIViewController *vc = (UIViewController *)controller;
    for (UIView *sub in vc.view.subviews) {
        if ([sub isKindOfClass:[UITableView class]] && DHFeedTableIsTable((UITableView *)sub)) { table = (UITableView *)sub; break; }
    }
    if (!table) return nativeHeight;
    CGFloat h = DHDetailFullPageHeight(table, nativeHeight, YES);
    if (fabs(h - nativeHeight) > 0.5) dhFullscreenDetailRowCount++;
    return h;

    } @catch (NSException *e) { return nativeHeight; }
}
// v1.24 bisection: 全屏组 — %hook AWEAwemeDetailTableViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G03
%hook AWEAwemeDetailTableViewController
- (void)setupDetailTableView {
    %orig;
    if (DHPrepareDetailTable(self)) dhFullscreenDetailPrepareCount++;
}
- (void)viewWillLayoutSubviews {
    %orig;
    DHBindLiveCardTable(self);
    DHPrepareDetailTable(self);
}
- (CGFloat)fixedCellHeight {
    return DHDetailRowHeight(self, %orig);
}
- (CGFloat)cellHeightAtIndex:(NSInteger)index {
    return DHDetailRowHeight(self, %orig);
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return DHDetailRowHeight(self, %orig);
}
- (CGFloat)contentOffsetYForCellAtIndex:(NSInteger)index {
    CGFloat y = %orig;
    if (!DHFullscreenEnabled()) return y;
    UITableView *table = nil;
    for (UIView *sub in ((UIViewController *)self).view.subviews) {
        if ([sub isKindOfClass:[UITableView class]] && DHFeedTableIsTable((UITableView *)sub)) { table = (UITableView *)sub; break; }
    }
    if (!table) return y;
    CGFloat native = DHFeedOriginalHeight(table);
    if (native < 0) return y;
    CGFloat target = table.superview.bounds.size.height;
    if (target <= native + 0.5) return y;
    return y * (target / native);
}
- (void)adjustTableViewHeightForTargetIndex:(NSInteger)index {
    %orig;
    DHPrepareDetailTable(self);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEDetailFeedListContainer (v1.19+ new, gated by DHV124 switches)
%group DHV124G06
%hook AWEDetailFeedListContainer
- (CGFloat)heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat h = %orig;
    id detail = DHDetailTableReference(DHValueForKeySafe(self, @"tmp_containerVC"));
    if (!detail) return h;
    return DHDetailRowHeight(detail, h);
}
%end
%end
// (The live card's height is set via DHBindLiveCardTable ->
// setNormalHeight:; a normalHeight getter hook would have no table
// to measure against, so there is none.)
// ---------- v1.19 (item 7): DYKiller DKPlaybackOverlay port ----------
// Pure-mode page sync: the pure container's bottom constraint is
// zeroed so the page extends to the screen bottom, and the progress
// container is translated so the progress bar stays at the original
// bottom position.
static char kDKPureInsetKey;
static char kDKTransformBaseKey;
static char kDKTransformAppliedKey;
static NSHashTable *DHPureProgressViews(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static UIViewController *DHPurePageForContainer(UIView *container) {
    if (!container) return nil;
    UIResponder *r = container.nextResponder;
    while (r) {
        if ([r isKindOfClass:[UIViewController class]] && [NSStringFromClass([r class]) containsString:@"PureMode"]) return (UIViewController *)r;
        r = r.nextResponder;
    }
    return nil;
}
static BOOL DHPurePageFullscreen(UIViewController *page) {
    if (!page) return NO;
    NSNumber *inset = objc_getAssociatedObject(page, &kDKPureInsetKey);
    return inset && [inset doubleValue] > 0;
}
static void DHPurePageSync(id page) {
    @try {
    if (!page) return;
    if (!DHFullscreenEnabled()) {
        objc_setAssociatedObject(page, &kDKPureInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UIView *view = ((UIViewController *)page).viewIfLoaded;
    if (!view) return;
    // Find the bottom constraint of the page's view and zero it.
    CGFloat inset = 0;
    for (NSLayoutConstraint *c in view.constraints) {
        if (c.firstAttribute == NSLayoutAttributeBottom && c.firstItem == view) { inset = c.constant; break; }
    }
    if (inset <= 0) return;
    objc_setAssociatedObject(page, &kDKPureInsetKey, @(inset), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSLayoutConstraint *c in view.constraints) {
        if (c.firstAttribute == NSLayoutAttributeBottom && c.firstItem == view) { c.constant = 0; dhFullscreenPurePageCount++; break; }
    }

    } @catch (NSException *e) { return; }
}
static void DHAdjustTransform(UIView *view, CGAffineTransform delta) {
    if (!view) return;
    NSValue *base = objc_getAssociatedObject(view, &kDKTransformBaseKey);
    if (!base) {
        base = [NSValue valueWithCGAffineTransform:view.transform];
        objc_setAssociatedObject(view, &kDKTransformBaseKey, base, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGAffineTransform original = [base CGAffineTransformValue];
    if (CGAffineTransformIsIdentity(delta)) {
        view.transform = original;
        objc_setAssociatedObject(view, &kDKTransformAppliedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    view.transform = CGAffineTransformConcat(original, delta);
    objc_setAssociatedObject(view, &kDKTransformAppliedKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void DHPureProgressLayout(UIView *progress) {
    if (!DHV124FullscreenEnabled()) return;
    if (!progress) return;
    UIViewController *page = DHPurePageForContainer(progress);
    if (!page || !DHPurePageFullscreen(page)) {
        DHAdjustTransform(progress, CGAffineTransformIdentity);
        return;
    }
    NSNumber *inset = objc_getAssociatedObject(page, &kDKPureInsetKey);
    if (!inset || [inset doubleValue] <= 0 || !progress.superview) {
        DHAdjustTransform(progress, CGAffineTransformIdentity);
        return;
    }
    UIView *pageView = page.viewIfLoaded;
    if (!pageView) return;
    CGPoint origin = [progress.superview convertPoint:progress.frame.origin toView:pageView];
    CGFloat dy = (pageView.bounds.size.height - [inset doubleValue]) - origin.y;
    DHAdjustTransform(progress, CGAffineTransformMakeTranslation(0, dy));
}
static void DHFullscreenRefreshPurePages(void) {
    @try {
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    NSMutableArray *all = [NSMutableArray array];
    DHFindViewsOfClass(win, [UIView class], all);
    for (UIView *v in all) {
        UIViewController *page = DHPurePageForContainer(v);
        if (page) DHPurePageSync(page);
    }

    } @catch (NSException *e) { return; }
}
// v1.24 bisection: 全屏组 — %hook AFDPureModePageContainerViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G01
%hook AFDPureModePageContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    DHPurePageSync(self);
}
%end
%end

// ---------- v1.19 (item 7): DYKiller DKVideoPageChrome port ----------
// Rich-content shrink suppression + gradient stretch + live lift.
// v1.24 bisection: 全屏组 — %hook RichContentContainerViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G19
%hook RichContentContainerViewController
- (void)updateShrinkState:(id)state insets:(UIEdgeInsets)insets animated:(BOOL)animated {
    if (DHFullscreenEnabled()) return;
    %orig;
}
- (void)updateShrinkState:(id)state insets:(UIEdgeInsets)insets animated:(BOOL)animated animationDuration:(double)duration {
    if (DHFullscreenEnabled()) return;
    %orig;
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEKnowledgeGradientView (v1.19+ new, gated by DHV124 switches)
%group DHV124G13
%hook AWEKnowledgeGradientView
- (void)layoutSubviews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    UIView *merge = nil;
    UIView *me = (UIView *)self;
    UIResponder *r = me.nextResponder;
    while (r) {
        if ([r isKindOfClass:[UIViewController class]] && [NSStringFromClass([r class]) containsString:@"Merge"]) { merge = ((UIViewController *)r).view; break; }
        r = r.nextResponder;
    }
    if (!merge) return;
    CGFloat targetH = DHFullCellHeight(merge);
    if (targetH < 1) return;
    CGRect f = me.frame;
    if (fabs(f.size.height - targetH) > 0.5) { f.size.height = targetH; me.frame = f; }
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEGradientView (v1.19+ new, gated by DHV124 switches)
%group DHV124G12
%hook AWEGradientView
- (void)layoutSubviews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    UIView *merge = nil;
    UIView *me = (UIView *)self;
    UIResponder *r = me.nextResponder;
    while (r) {
        if ([r isKindOfClass:[UIViewController class]] && [NSStringFromClass([r class]) containsString:@"Merge"]) { merge = ((UIViewController *)r).view; break; }
        r = r.nextResponder;
    }
    if (!merge) return;
    CGFloat targetH = DHFullCellHeight(merge);
    if (targetH < 1) return;
    CGRect f = me.frame;
    if (fabs(f.size.height - targetH) > 0.5) { f.size.height = targetH; me.frame = f; }
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEDPlayerComponentInteraction (v1.19+ new, gated by DHV124 switches)
%group DHV124G05
%hook AWEDPlayerComponentInteraction
- (void)addGradientViews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    id me = self;
    if ([me respondsToSelector:@selector(hideGradientViewIfNeeded:)]) ((void (*)(id, SEL, BOOL))objc_msgSend)(me, @selector(hideGradientViewIfNeeded:), YES);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWELivePreStream4LayerContainerView (v1.19+ new, gated by DHV124 switches)
%group DHV124G14
%hook AWELivePreStream4LayerContainerView
- (void)layoutSubviews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    UITableView *table = nil;
    if (!DHTableViewOf((UIView *)self, &table) || !table) return;
    NSNumber *original = objc_getAssociatedObject(table, &kDHFeedTableOrigHeightKey);
    if (!original) return;
    CGFloat lift = table.superview.bounds.size.height - [original doubleValue];
    if (lift < 1) return;
    UIView *control = DHValueForKeySafe(self, @"controlContainer");
    UIView *watermark = DHValueForKeySafe(self, @"bottomDarkWatermark");
    for (UIView *v in @[control, watermark]) {
        if (![v isKindOfClass:[UIView class]]) continue;
        CGAffineTransform t = v.transform;
        if (fabs(t.ty - lift) > 0.5) { v.transform = CGAffineTransformMakeTranslation(0, lift); }
    }
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEStoryContainerCollectionView (v1.19+ new, gated by DHV124 switches)
%group DHV124G16
%hook AWEStoryContainerCollectionView
- (void)layoutSubviews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    // Rich bottom gradients: stretch any gradient view inside the
    // centered media views to the full cell height.
    for (UIView *sub in ((UIView *)self).subviews) {
        if (![NSStringFromClass([sub class]) containsString:@"Gradient"]) continue;
        CGRect f = sub.frame;
        CGFloat targetH = DHFullCellHeight((UIView *)self);
        if (targetH > 1 && fabs(f.size.height - targetH) > 0.5) { f.size.height = targetH; sub.frame = f; }
    }
}
%end
%end
static void DHPageChromeVisualRestore(void) {
    @try {
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    NSMutableArray *all = [NSMutableArray array];
    DHFindViewsOfClass(win, [UIView class], all);
    for (UIView *v in all) {
        NSValue *base = objc_getAssociatedObject(v, &kDKTransformBaseKey);
        if (base) { v.transform = [base CGAffineTransformValue]; objc_setAssociatedObject(v, &kDKTransformBaseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    }

    } @catch (NSException *e) { return; }
}

// ---------- v1.19 (item 7): DYKiller DKRichContentCenter port ----------
// Center image / live-photo / video content inside rich (multi-image)
// posts by translating the media view to the cell center.
@interface DHRichImageView : UIView @end
@interface DHRichLivePhotoView : UIView @end
@interface DHRichVideoView : UIView @end
%group DHRichImageCenter
%hook DHRichImageView
- (void)layoutSubviews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    UITableView *table = nil;
    if (!DHTableViewOf((UIView *)self, &table) || !table) return;
    CGFloat targetH = table.superview.bounds.size.height;
    if (targetH < 1) return;
    UIView *me = (UIView *)self;
    CGRect f = me.frame;
    CGFloat dy = (targetH - f.size.height) / 2 - f.origin.y;
    if (fabs(dy) > 0.5) { me.transform = CGAffineTransformMakeTranslation(0, dy); }
}
%end
%end
%group DHRichLivePhotoCenter
%hook DHRichLivePhotoView
- (void)layoutSubviews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    UITableView *table = nil;
    if (!DHTableViewOf((UIView *)self, &table) || !table) return;
    CGFloat targetH = table.superview.bounds.size.height;
    if (targetH < 1) return;
    UIView *me = (UIView *)self;
    CGRect f = me.frame;
    CGFloat dy = (targetH - f.size.height) / 2 - f.origin.y;
    if (fabs(dy) > 0.5) { me.transform = CGAffineTransformMakeTranslation(0, dy); }
}
%end
%end
%group DHRichVideoCenter
%hook DHRichVideoView
- (void)layoutSubviews {
    %orig;
    if (!DHFullscreenEnabled()) return;
    UITableView *table = nil;
    if (!DHTableViewOf((UIView *)self, &table) || !table) return;
    CGFloat targetH = table.superview.bounds.size.height;
    if (targetH < 1) return;
    UIView *me = (UIView *)self;
    CGRect f = me.frame;
    CGFloat dy = (targetH - f.size.height) / 2 - f.origin.y;
    if (fabs(dy) > 0.5) { me.transform = CGAffineTransformMakeTranslation(0, dy); }
}
%end
%end
// ---------- v1.19 (item 7): DYKiller DKFeedCardFit port ----------
// Special / music / POI cards are shorter than a full video cell;
// in fullscreen the gap below them shows black. Shorten the card's
// bottom constraint by 8pt and fill the remaining gap with a strip
// sampled from the video frame at that row (renderInContext).
// Article cards are SKIPPED: AWESearchFeedArticleViewController
// lives in AWESearchFramework, not in AwemeCore (verified: the
// class name is absent from ALL_classnames.txt); DYKiller reaches
// it via a dyld callback for the late-loaded framework.
typedef NS_ENUM(NSUInteger, DHFeedCardType) { DHFeedCardTypeSpecial, DHFeedCardTypeMusic, DHFeedCardTypePOI };
@interface DHFeedCardBackdropView : UIImageView @end
@implementation DHFeedCardBackdropView @end
static char kDHFeedCardOrigConstantKey;
static UIColor *DHFeedCardSampleColor(UIView *view, CGPoint point) {
    @try {
    if (!view || point.x < 0 || point.y < 0) return nil;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1, 1), NO, 1);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) { UIGraphicsEndImageContext(); return nil; }
    CGContextTranslateCTM(ctx, -point.x, -point.y);
    [view.layer renderInContext:ctx];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!img) return nil;
    return [UIColor colorWithPatternImage:img];

    } @catch (NSException *e) { return nil; }
}
static void DHFeedCardFit(UIView *view, DHFeedCardType type, BOOL shortBottom) {
    @try {
    if (!DHFullscreenEnabled()) return;
    if (!view) return;
    UITableView *table = (UITableView *)DHFeedTableForView(view);
    if (!table || table != view.superview) return;
    CGFloat fullH = DHFullCellHeight(table);
    if (fullH < 1) return;
    if (shortBottom) {
        for (NSLayoutConstraint *c in view.constraints) {
            if ((c.firstAttribute == NSLayoutAttributeBottom || c.secondAttribute == NSLayoutAttributeBottom) &&
                (c.firstItem == view || c.secondItem == view)) {
                if (!objc_getAssociatedObject(c, &kDHFeedCardOrigConstantKey)) objc_setAssociatedObject(c, &kDHFeedCardOrigConstantKey, @(c.constant), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (fabs(c.constant + 8) > 0.5) { c.constant = -8; dhFullscreenFeedCardFitCount++; }
                break;
            }
        }
    }
    CGFloat cardBottom = view.frame.origin.y + view.frame.size.height;
    CGFloat gap = fullH - cardBottom;
    if (gap < 1) return;
    DHFeedCardBackdropView *backdrop = nil;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[DHFeedCardBackdropView class]]) { backdrop = (DHFeedCardBackdropView *)sub; break; }
    }
    if (!backdrop) {
        backdrop = [[DHFeedCardBackdropView alloc] init];
        backdrop.contentMode = UIViewContentModeScaleToFill;
        [view addSubview:backdrop];
    }
    backdrop.frame = CGRectMake(0, view.bounds.size.height, view.bounds.size.width, gap);
    UIView *source = view;
    UIResponder *r = view.nextResponder;
    for (NSInteger i = 0; i < 12 && r; i++) {
        if ([r isKindOfClass:[UITableViewCell class]]) { source = ((UITableViewCell *)r).contentView; break; }
        r = r.nextResponder;
    }
    UIColor *sample = DHFeedCardSampleColor(source, CGPointMake(view.bounds.size.width / 2, cardBottom - 1));
    if (sample) {
        backdrop.backgroundColor = sample;
        dhFeedCardProbe = [NSString stringWithFormat:@"%@ 卡片收短 %ld 次，取样已应用", type == DHFeedCardTypeSpecial ? @"特殊" : type == DHFeedCardTypeMusic ? @"音乐" : @"POI", (long)dhFullscreenFeedCardFitCount];
    }

    } @catch (NSException *e) { return; }
}
static void DHFeedCardRestore(void) {
    @try {
    UIWindow *win = DHKeyWindow();
    if (!win) return;
    NSMutableArray *all = [NSMutableArray array];
    DHFindViewsOfClass(win, [UIView class], all);
    for (UIView *v in all) {
        for (UIView *sub in [v.subviews copy]) {
            if ([sub isKindOfClass:[DHFeedCardBackdropView class]]) [sub removeFromSuperview];
        }
        for (NSLayoutConstraint *c in v.constraints) {
            NSNumber *orig = objc_getAssociatedObject(c, &kDHFeedCardOrigConstantKey);
            if (orig) { c.constant = [orig doubleValue]; objc_setAssociatedObject(c, &kDHFeedCardOrigConstantKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        }
    }

    } @catch (NSException *e) { return; }
}
static NSString *DHFeedCardStats(void) {
    return dhFeedCardProbe ?: [NSString stringWithFormat:@"收短 %ld 次（未取样过）", (long)dhFullscreenFeedCardFitCount];
}
%group DHFeedCardSpecial
%hook AWESpecialCardTemplateLynxViewController
- (void)hunterContainerDidFinishLoadWithURL:(NSURL *)url {
    %orig;
    DHFeedCardFit((UIView *)((UIViewController *)self).view, DHFeedCardTypeSpecial, YES);
}
- (void)willDisplay {
    %orig;
    DHFeedCardFit((UIView *)((UIViewController *)self).view, DHFeedCardTypeSpecial, YES);
}
%end
%hook AWESpecialCardTemplatePureCell
// v1.24: this hook lives inside the existing %group DHFeedCardSpecial
// (it shares the group with AWESpecialCardTemplateLynxViewController),
// so it is gated through that group's conditional %init in %ctor
// (B13f adds && DHV124FullscreenEnabled()), not via its own %group.
- (void)configureWithModel:(id)model {
    %orig;
    UIViewController *vc = DHValueForKeySafe(self, @"viewController");
    if ([vc isKindOfClass:[UIViewController class]]) DHFeedCardFit((UIView *)vc.view, DHFeedCardTypeSpecial, YES);
}
%end
%end
@interface DHMusicCardController : UIViewController @end
%group DHMusicCardFit
%hook DHMusicCardController
- (void)viewDidLayoutSubviews {
    %orig;
    DHFeedCardFit((UIView *)((UIViewController *)self).view, DHFeedCardTypeMusic, YES);
}
%end
%end
%group DHFeedCardPOI
%hook AWEFeedPOIDynamicCardCellViewController
- (void)willDisplay {
    %orig;
    DHFeedCardFit((UIView *)((UIViewController *)self).view, DHFeedCardTypePOI, YES);
}
- (void)didEndDisplaying {
    %orig;
    DHFeedCardFit((UIView *)((UIViewController *)self).view, DHFeedCardTypePOI, NO);
}
%end
%end
%group DHFeedCardNative
%hook AWESpecialCardTemplateNativeViewController
- (void)panelViewController {
    %orig;
    UIViewController *panel = DHValueForKeySafe(self, @"panelViewController");
    if ([panel isKindOfClass:[UIViewController class]]) DHFeedCardFit((UIView *)panel.view, DHFeedCardTypeSpecial, YES);
}
- (void)attachPanelViewControllerIfNeeded {
    %orig;
    UIViewController *panel = DHValueForKeySafe(self, @"panelViewController");
    if ([panel isKindOfClass:[UIViewController class]]) DHFeedCardFit((UIView *)panel.view, DHFeedCardTypeSpecial, YES);
}
- (void)willDisplay {
    %orig;
    DHFeedCardFit((UIView *)((UIViewController *)self).view, DHFeedCardTypeSpecial, YES);
}
- (void)didEndDisplaying {
    %orig;
    DHFeedCardFit((UIView *)((UIViewController *)self).view, DHFeedCardTypeSpecial, NO);
}
%end
%end

// ---------- v1.19 (item 7): DYKiller DKTabBarPageImmersion port ----------
// Mall + profile pages: the content extends below the tab bar so no
// black band shows under the video. Gated on fullscreen only
// (DYKiller also gates on its glass tab bar, which DH does not have).
static char kDHImmersionMallConstraintKey;
static char kDHImmersionProfileInsetKey;
static NSHashTable *DHImmersionControllers(void) {
    static NSHashTable *t = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
    return t;
}
static void DHImmersionRefreshMall(id vc) {
    @try {
    if (!DHV124FullscreenEnabled()) return;
    if (!vc) return;
    NSLayoutConstraint *c = objc_getAssociatedObject(vc, &kDHImmersionMallConstraintKey);
    if (!c) return;
    if (DHFullscreenEnabled()) {
        if (fabs(c.constant) > 0.5) { c.constant = 0; dhFullscreenImmersionCount++; }
    }

    } @catch (NSException *e) { return; }
}
static void DHImmersionRefreshProfile(id vc) {
    @try {
    if (!DHV124FullscreenEnabled()) return;
    if (!vc) return;
    NSNumber *inset = objc_getAssociatedObject(vc, &kDHImmersionProfileInsetKey);
    if (!inset) return;
    UICollectionView *collection = DHValueForKeySafe(vc, @"awe_baseCollectionView");
    if (![collection isKindOfClass:[UICollectionView class]]) return;
    UIEdgeInsets insets = collection.contentInset;
    if (DHFullscreenEnabled()) {
        if (fabs(insets.bottom) > 0.5) { insets.bottom = 0; collection.contentInset = insets; dhFullscreenImmersionCount++; }
    } else if (fabs(insets.bottom - [inset doubleValue]) > 0.5) {
        insets.bottom = [inset doubleValue];
        collection.contentInset = insets;
    }

    } @catch (NSException *e) { return; }
}
static void DHImmersionSetNeedsUpdate(void) {
    @try {
    if (!DHV124FullscreenEnabled()) return;
    for (UIViewController *vc in [DHImmersionControllers() allObjects]) {
        if ([NSStringFromClass([vc class]) containsString:@"Mall"]) DHImmersionRefreshMall(vc);
        else DHImmersionRefreshProfile(vc);
    }

    } @catch (NSException *e) { return; }
}
// v1.24 bisection: 全屏组 — %hook AWEECNewBottomMallViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G07
%hook AWEECNewBottomMallViewController
- (void)buildUI {
    %orig;
    [DHImmersionControllers() addObject:self];
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view) return;
    for (NSLayoutConstraint *c in view.constraints) {
        if (c.firstAttribute == NSLayoutAttributeBottom && c.firstItem == view) {
            objc_setAssociatedObject(self, &kDHImmersionMallConstraintKey, c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            break;
        }
    }
    DHImmersionRefreshMall(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHImmersionRefreshMall(self);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEECNewMallViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G08
%hook AWEECNewMallViewController
- (void)buildUI {
    %orig;
    [DHImmersionControllers() addObject:self];
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view) return;
    for (NSLayoutConstraint *c in view.constraints) {
        if (c.firstAttribute == NSLayoutAttributeBottom && c.firstItem == view) {
            objc_setAssociatedObject(self, &kDHImmersionMallConstraintKey, c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            break;
        }
    }
    DHImmersionRefreshMall(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHImmersionRefreshMall(self);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEProfileBaseContainerViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G15
%hook AWEProfileBaseContainerViewController
- (void)setupCollectionView {
    %orig;
    [DHImmersionControllers() addObject:self];
    UICollectionView *collection = DHValueForKeySafe(self, @"awe_baseCollectionView");
    if ([collection isKindOfClass:[UICollectionView class]]) {
        objc_setAssociatedObject(self, &kDHImmersionProfileInsetKey, @(collection.contentInset.bottom), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DHImmersionRefreshProfile(self);
}
- (double)heightForSectionController:(id)section {
    // DYKiller: toggle isInUserHomePage NO around the call so the
    // section height is computed for the immersed layout.
    BOOL had = NO;
    id tabContent = DHValueForKeySafe(self, @"tabContentViewController");
    if ([tabContent respondsToSelector:@selector(setIsInUserHomePage:)]) {
        had = YES;
        ((void (*)(id, SEL, BOOL))objc_msgSend)(tabContent, @selector(setIsInUserHomePage:), NO);
    }
    double h = 0;
    @try { h = %orig; } @catch (NSException *e) { h = 0; } @finally {
        if (had) ((void (*)(id, SEL, BOOL))objc_msgSend)(tabContent, @selector(setIsInUserHomePage:), YES);
    }
    return h;
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHImmersionRefreshProfile(self);
}
%end
%end

// ---------- v1.19 (item 7): DYKiller DKChatVideoBottomBar port ----------
// Transparency only — the separate "detail bottom bar removal"
// setting (DKKeyDetailHideBottomBar) was NOT asked for and is not
// ported. The fill view is a plain opaque UIView filling its
// superview at depth 1.
static UIView *DHDetailBarFillView(UIView *bar) {
    if (!bar) return nil;
    for (UIView *sub in bar.subviews) {
        if (![sub isKindOfClass:[UIView class]]) continue;
        if (fabs(sub.frame.size.width - bar.bounds.size.width) > 1 || fabs(sub.frame.size.height - bar.bounds.size.height) > 1) continue;
        UIColor *bg = sub.backgroundColor;
        CGFloat a = 1;
        if (bg) [bg getRed:NULL green:NULL blue:NULL alpha:&a];
        if (a > 0.99) return sub;
    }
    return nil;
}
static void DHApplyDetailBarBackground(UIView *bar) {
    @try {
    if (!bar || !DHFullscreenEnabled()) return;
    UIView *fill = DHDetailBarFillView(bar);
    if (fill) {
        fill.backgroundColor = [UIColor clearColor];
        dhFullscreenTransparentAppliedCount++;
    }
    if (bar.backgroundColor && CGColorGetAlpha(bar.backgroundColor.CGColor) > 0) bar.backgroundColor = [UIColor clearColor];

    } @catch (NSException *e) { return; }
}
// v1.24 bisection: 全屏组 — %hook AWECommentInputBackgroundView (v1.19+ new, gated by DHV124 switches)
%group DHV124G04
%hook AWECommentInputBackgroundView
- (void)layoutSubviews {
    %orig;
    DHApplyDetailBarBackground((UIView *)self);
}
%end
%end
// v1.24 bisection: 全屏组 — %hook AWEIMFeedVideoQuickReplayInputViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G18
%hook AWEIMFeedVideoQuickReplayInputViewController
- (void)viewDidLayoutSubviews {
    %orig;
    DHApplyDetailBarBackground((UIView *)((UIViewController *)self).view);
}
%end
%end
%group DHDetailBarFill
%hook AWEAwemeDetailBottomBarCoordinator
- (void)updateBottomBarBackgroundViewWithBottomBarView:(UIView *)bar {
    %orig;
    DHApplyDetailBarBackground(bar);
}
%end
%end
%hook AWEPlayVideoViewController
- (void)setPlayerBackgroundView:(UIView *)backgroundView {
    %orig;
    DHSyncPlayerBackdrop(self);
}
- (void)updatePlayerBackgroundViewIfNeededWhenLandscape:(BOOL)landscape fromHomepageHot:(BOOL)fromHomepageHot {
    %orig;
    DHSyncPlayerBackdrop(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    DHSyncPlayerBackdrop(self);
}
%end
%hook AFDFastSpeedView
- (void)layoutSubviews { %orig; DHFullscreenSpeedSync((UIView *)self); }
- (void)didMoveToWindow { %orig; DHFullscreenSpeedSync((UIView *)self); }
%end
%hook AFDRoundRectangleBoxView
- (void)layoutSubviews { %orig; DHFullscreenPureSync((UIView *)self); }
- (void)didMoveToWindow { %orig; DHFullscreenPureSync((UIView *)self); }
%end
%hook AWEDProgressFeedContainer
- (UIView *)progressSliderUnderView {
    UIView *view = %orig;
    [DHFullscreenUnderlineFeeds() addObject:self];
    if (view) {
        [DHFullscreenUnderlineViews() addObject:view];
        DHAdjustFade(view, (DHFullscreenEnabled()) ? 0 : 1, CGSizeZero);
    }
    return view;
}
%end
%hook AWEDProgressStateChangeContainer
- (void)updateProgressSliderUnderView {
    [DHFullscreenUnderlineStates() addObject:self];
    %orig;
    if (DHFullscreenEnabled()) {
        UIView *under = ((UIView *(*)(id, SEL))objc_msgSend)(self, @selector(progressSliderUnderView));
        under.hidden = YES;
    }
}
%end

// v1.18 (item 1): hide Douyin's HUD-top black cover while
// fullscreen is on (DYKiller DKHUDStatusBarCoverSync); the
// sync restores it when fullscreen is off.
%hook AWEPlayInteractionViewController
- (void)viewDidLayoutSubviews {
    %orig;
    // v1.19 (item 7): record the table's original height once and
    // pin the HUD to it, so the HUD keeps its place while the table
    // stretches behind the tab bar.
    // v1.24: gated by the Fullscreen bisection group.
    if (DHV124FullscreenEnabled()) {
        UITableView *table = nil;
        if (DHTableViewOf((UIView *)self.view, &table) && table) {
            NSNumber *original = objc_getAssociatedObject(table, &kDHFeedTableOrigHeightKey);
            if (original) objc_setAssociatedObject(table, &kDHFeedTablePinnedHeightKey, original, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        DHHUDStatusBarCoverSync((UIViewController *)self);
    }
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
    if (DHV124FullscreenEnabled()) { [DHPureProgressViews() addObject:(UIView *)self]; DHPureProgressLayout((UIView *)self); }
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
// v1.19 (item 1): locally-clear the unread badge. Blocking
// markConversationRead stops the read receipt, but the local badge
// then never clears. When the user ENTERS a chat page, remember
// that conversation's id (persisted, so it survives restarts) and
// hide its badge in the message list — display only, no receipt
// is sent. The message-list badge is a DUXBadge (DYKiller's
// UnreadBadge module hooks the same class); the sweep below also
// covers any other "Badge" view in the list.
// v1.22 (item 7): DUXBadge was the WRONG class for the message list —
// DYKiller's UnreadBadge + DYYY only prove DUXBadge for the tab bar /
// top bar / side bar. The 41.4.0 binary's class list has
// AWEIMChatPanelCellBadgeView (AWEIM chat-panel cell badge view) and
// the runtime scan below records which badge class actually appears
// in the list, so no unverified class is acted on. v1.19 also failed
// because (a) the sweep ran once in viewDidAppear and cell reuse /
// reload resurrected the badge, and (b) the conversation-id walk
// missed the cell's real model keys, so ShouldHide was almost always
// NO. Both are fixed here: sweep on every list layout (1s throttle)
// + id matching on conversation id OR peer user id + a red-dot shape
// fallback for badge views without "Badge" in the class name.
static NSMutableSet<NSString *> *DHPrivacyLocallyReadSet(void) {
    static NSMutableSet<NSString *> *set = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *saved = [DHDefaults() objectForKey:@"DouyinHelperLocallyReadConversations"];
        set = [NSMutableSet setWithArray:[saved isKindOfClass:[NSArray class]] ? saved : @[]];
    });
    return set;
}
// v1.22 (item 7): all candidate ids for an object — conversation id
// keys plus the peer user id (the conversation id and the peer id live
// in different namespaces: the chat VC records one, the list cell the
// other; matching on either is what makes the hide stick).
static NSArray<NSString *> *DHPrivacyConversationIDsFromObject(id obj) {
    @try {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (!obj) return out;
    for (NSString *key in @[@"conversationID", @"conversationId", @"convID", @"conversationIdentifier", @"chatID", @"sessionID", @"sessionId"]) {
        id v = DHValueForKeySafe(obj, key);
        NSString *s = nil;
        if ([v isKindOfClass:[NSString class]]) s = v;
        else if ([v isKindOfClass:[NSNumber class]]) s = [v stringValue];
        if (s.length && ![out containsObject:s]) [out addObject:s];
    }
    id peer = DHValueForKeySafe(obj, @"peerUser");
    if (!peer) peer = DHValueForKeySafe(obj, @"targetUser");
    if (!peer) peer = DHValueForKeySafe(obj, @"user");
    if (!peer) peer = obj;
    for (NSString *key in @[@"peerUserID", @"userID", @"targetUserID", @"userId", @"uid", @"secUserID", @"secPeerID", @"peerID", @"groupID"]) {
        id v = DHValueForKeySafe(peer, key);
        NSString *s = nil;
        if ([v isKindOfClass:[NSString class]]) s = v;
        else if ([v isKindOfClass:[NSNumber class]]) s = [v stringValue];
        if (s.length && ![out containsObject:s]) [out addObject:s];
    }
    return out;
    } @catch (NSException *e) { return @[]; }
}
static void DHPrivacyMarkConversationIDsLocallyRead(NSArray<NSString *> *ids, NSString *source) {
    @try {
    if (!DHV124BadgeEnabled()) return;
    if (!ids.count) return;
    NSMutableSet<NSString *> *set = DHPrivacyLocallyReadSet();
    BOOL isNew = NO;
    for (NSString *cid in ids) {
        if (!cid.length) continue;
        if (![set containsObject:cid]) isNew = YES;
        [set addObject:cid];
    }
    while (set.count > 200) [set removeObject:set.anyObject];
    [DHDefaults() setObject:set.allObjects forKey:@"DouyinHelperLocallyReadConversations"];
    [DHDefaults() synchronize];
    if (isNew) dhPrivacyLocalBadgeClearedCount++;
    dhPrivacyLocalBadgeProbe = [NSString stringWithFormat:@"%@ 会话=%@（本机已清 %ld 个会话）", source ?: @"?", ids.firstObject ?: @"?", (long)dhPrivacyLocalBadgeClearedCount];
    } @catch (NSException *e) { return; }
}
static NSString *DHPrivacyConversationIDFromObject(id obj) {
    @try {
    if ([obj isKindOfClass:[NSString class]] && [(NSString *)obj length]) return obj;
    if (!obj) return nil;
    for (NSString *key in @[@"conversationID", @"conversationId", @"convID", @"conversationIdentifier", @"peerUserID", @"userID", @"targetUserID", @"chatID", @"sessionID", @"sessionId", @"userId", @"secUserID", @"secPeerID", @"peerID", @"groupID"]) {
        id v = DHValueForKeySafe(obj, key);
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) return v;
        if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    }
    return nil;

    } @catch (NSException *e) { return nil; }
}
// v1.25 (item 3): the id walk stopped at cellViewModel — the VM has
// no id keys at all. The real path is cellViewModel.chat
// (AWEIMChatModel): conversation.conversationID, sessionId (lowercase
// d — the old "sessionID" key never matched), peerUser.uid /
// secUserID, peerID / secPeerID, groupID for group chats.
static NSArray<NSString *> *DHPrivacyIDsFromChat(id chat) {
    @try {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (!chat) return out;
    id conv = DHValueForKeySafe(chat, @"conversation");
    if (conv) for (NSString *cid in DHPrivacyConversationIDsFromObject(conv)) if (![out containsObject:cid]) [out addObject:cid];
    for (NSString *key in @[@"sessionId", @"peerID", @"secPeerID", @"groupID"]) {
        id v = DHValueForKeySafe(chat, key);
        NSString *s = nil;
        if ([v isKindOfClass:[NSString class]]) s = v;
        else if ([v isKindOfClass:[NSNumber class]]) s = [v stringValue];
        if (s.length && ![out containsObject:s]) [out addObject:s];
    }
    id peer = DHValueForKeySafe(chat, @"peerUser");
    if (peer) for (NSString *cid in DHPrivacyConversationIDsFromObject(peer)) if (![out containsObject:cid]) [out addObject:cid];
    return out;
    } @catch (NSException *e) { return @[]; }
}
static NSArray<NSString *> *DHPrivacyConversationIDsForBadge(UIView *badge) {
    @try {
    if (!badge) return @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *cid in DHPrivacyConversationIDsFromObject(badge)) {
        if (![out containsObject:cid]) [out addObject:cid];
    }
    UIView *cell = badge;
    for (NSUInteger i = 0; cell && i < 8; i++) {
        if ([cell isKindOfClass:[UITableViewCell class]]) break;
        cell = cell.superview;
    }
    if ([cell isKindOfClass:[UITableViewCell class]]) {
        for (NSString *key in @[@"model", @"cellModel", @"conversationModel", @"conversation", @"dataModel", @"itemModel", @"viewModel", @"cellViewModel", @"data", @"item", @"conversationViewModel", @"chatModel"]) {
            for (NSString *cid in DHPrivacyConversationIDsFromObject(DHValueForKeySafe(cell, key))) {
                if (![out containsObject:cid]) [out addObject:cid];
            }
        }
        for (NSString *cid in DHPrivacyConversationIDsFromObject(cell)) {
            if (![out containsObject:cid]) [out addObject:cid];
        }
        // v1.25 (item 3): the real path — cell.cellViewModel.chat
        // (AWEIMChatModel). The generic key walk above never reaches
        // it because cellViewModel itself carries no id keys.
        id vm = DHValueForKeySafe(cell, @"cellViewModel");
        id chat = vm ? DHValueForKeySafe(vm, @"chat") : nil;
        for (NSString *cid in DHPrivacyIDsFromChat(chat)) {
            if (![out containsObject:cid]) [out addObject:cid];
        }
    }
    return out;
    } @catch (NSException *e) { return @[]; }
}
static BOOL DHPrivacyBadgeShouldHide(UIView *badge) {
    @try {
    if (!DHV124BadgeEnabled()) return NO;
    if (!DHBlockChatReadReceiptEnabled()) return NO;
    NSSet *read = DHPrivacyLocallyReadSet();
    for (NSString *cid in DHPrivacyConversationIDsForBadge(badge)) {
        if (cid.length && [read containsObject:cid]) return YES;
    }
    return NO;
    } @catch (NSException *e) { return NO; }
}
static void DHPrivacyApplyBadgeForIDs(UIView *badge, NSArray<NSString *> *ids) {
    @try {
    if (![badge isKindOfClass:[UIView class]] || badge.hidden) return;
    if (!DHBlockChatReadReceiptEnabled()) return;
    NSSet *read = DHPrivacyLocallyReadSet();
    for (NSString *cid in ids) {
        if (cid.length && [read containsObject:cid]) {
            badge.hidden = YES;
            dhPrivacyLocalBadgeHiddenCount++;
            return;
        }
    }
    } @catch (NSException *e) { return; }
}
// v1.22 (item 7): a red unread dot by shape, not by class name —
// a small view with an opaque red background (the badge number
// label usually sits inside such a container).
static BOOL DHPrivacyBadgeLooksLikeRedDot(UIView *v) {
    if (!v || v.hidden) return NO;
    CGFloat w = CGRectGetWidth(v.bounds), h = CGRectGetHeight(v.bounds);
    if (w < 6 || w > 64 || h < 6 || h > 30) return NO;
    UIColor *bg = v.backgroundColor;
    if (!bg) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![bg getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat white = 0;
        if ([bg getWhite:&white alpha:&a]) { r = g = b = white; } else return NO;
    }
    if (a < 0.5 || r < 0.7 || g > 0.45 || b > 0.45) return NO;
    return YES;
}
static void DHPrivacyApplyBadge(UIView *badge) {
    @try {
    if (!DHV124BadgeEnabled()) return;
    if (![badge isKindOfClass:[UIView class]]) return;
    if (!DHPrivacyBadgeShouldHide(badge)) return;
    if (badge.hidden) return;
    badge.hidden = YES;
    dhPrivacyLocalBadgeHiddenCount++;

    } @catch (NSException *e) { return; }
}
// v1.22 (item 7): runtime scan of the message list — walk the visible
// cells, record the REAL badge view class (not the assumed DUXBadge) +
// which model key yields the conversation id, and hide the badges of
// conversations the user has entered. Runs on every list layout
// (1s throttle): v1.19 swept once in viewDidAppear and cell reuse /
// reload resurrected the badge.
static void DHPrivacySweepMessageList(UIView *root, BOOL recordProbe) {
    @try {
    if (!DHV124BadgeEnabled()) return;
    if (![root isKindOfClass:[UIView class]]) return;
    if (!DHBlockChatReadReceiptEnabled()) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    if (now - dhPrivacyBadgeLastSweepAt < 1.0) return;
    dhPrivacyBadgeLastSweepAt = now;
    UITableView *table = nil;
    NSMutableArray *tables = [NSMutableArray array];
    DHFindViewsOfClass(root, [UITableView class], tables);
    if (tables.count) table = tables[0];
    NSArray *cells = nil;
    if (table) cells = [table visibleCells];
    if (!cells.count) {
        NSMutableArray *all = [NSMutableArray array];
        DHFindViewsOfClass(root, [UITableViewCell class], all);
        cells = all;
    }
    NSMutableDictionary *badgeClasses = [NSMutableDictionary dictionary];
    NSMutableDictionary *cellClasses = [NSMutableDictionary dictionary];
    NSInteger idsFound = 0, idsInSet = 0, redDots = 0;
    NSString *idKeySample = nil;
    NSInteger hiddenBefore = dhPrivacyLocalBadgeHiddenCount;
    for (UITableViewCell *cell in cells) {
        if (![cell isKindOfClass:[UITableViewCell class]]) continue;
        NSString *ccn = NSStringFromClass([cell class]);
        cellClasses[ccn] = @([cellClasses[ccn] integerValue] + 1);
        NSArray *ids = DHPrivacyConversationIDsForBadge(cell.contentView ?: (UIView *)cell);
        if (ids.count) {
            idsFound++;
            NSSet *read = DHPrivacyLocallyReadSet();
            for (NSString *cid in ids) if ([read containsObject:cid]) { idsInSet++; break; }
            if (!idKeySample) {
                for (NSString *key in @[@"conversation", @"conversationModel", @"model", @"cellModel", @"dataModel", @"itemModel", @"viewModel", @"cellViewModel", @"data", @"item"]) {
                    if (DHPrivacyConversationIDFromObject(DHValueForKeySafe(cell, key)).length) { idKeySample = key; break; }
                }
                // v1.25 (item 3): the chat-descent path — the old key
                // list never reached the ids, so the sample stayed
                // "未取到" even when ids were found.
                if (!idKeySample) {
                    id vm = DHValueForKeySafe(cell, @"cellViewModel");
                    id chat = vm ? DHValueForKeySafe(vm, @"chat") : nil;
                    if (chat) {
                        if (DHPrivacyConversationIDFromObject(DHValueForKeySafe(chat, @"conversation")).length) idKeySample = @"chat.conversation.conversationID";
                        else if (DHPrivacyConversationIDFromObject(DHValueForKeySafe(chat, @"sessionId")).length) idKeySample = @"chat.sessionId";
                        else if (DHPrivacyConversationIDFromObject(DHValueForKeySafe(chat, @"peerUser")).length) idKeySample = @"chat.peerUser.uid";
                    }
                }
            }
        }
        UIView *content = cell.contentView ?: (UIView *)cell;
        NSMutableArray *subs = [NSMutableArray array];
        DHFindViewsOfClass(content, [UIView class], subs);
        for (UIView *v in subs) {
            NSString *vcn = NSStringFromClass([v class]);
            BOOL isBadgeClass = [vcn containsString:@"Badge"];
            BOOL isRedDot = DHPrivacyBadgeLooksLikeRedDot(v);
            if (isBadgeClass) badgeClasses[vcn] = @([badgeClasses[vcn] integerValue] + 1);
            if (isRedDot) redDots++;
            if (isBadgeClass || isRedDot) DHPrivacyApplyBadgeForIDs(v, ids);
        }
    }
    NSInteger hiddenNow = dhPrivacyLocalBadgeHiddenCount - hiddenBefore;
    if (!recordProbe && !hiddenNow) return;
    NSMutableArray *badgeParts = [NSMutableArray array];
    for (NSString *k in badgeClasses) [badgeParts addObject:[NSString stringWithFormat:@"%@×%@", k, badgeClasses[k]]];
    NSMutableArray *cellParts = [NSMutableArray array];
    for (NSString *k in cellClasses) [cellParts addObject:[NSString stringWithFormat:@"%@×%@", k, cellClasses[k]]];
    dhPrivacyBadgeScanProbe = [NSString stringWithFormat:@"cell %ld个[%@] 角标类=%@ 红点候选=%ld 会话id取到 %ld/%ld（在已读集 %ld，id来源键=%@）本次隐藏 %ld",
        (long)cells.count, [cellParts componentsJoinedByString:@"，"],
        badgeParts.count ? [badgeParts componentsJoinedByString:@"，"] : @"无Badge类视图",
        (long)redDots, (long)idsFound, (long)cells.count, (long)idsInSet,
        idKeySample ?: @"未取到", (long)hiddenNow];
    dhPrivacyBadgeIDSourceProbe = idKeySample;
    } @catch (NSException *e) { return; }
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

%hook AWEIMNewMessageDataController
- (void)markConversationRead {
    if (DHBlockChatReadReceiptEnabled()) { DHPrivacyNoteReadBlocked(@"markConversationRead"); return; }
    %orig;
}
%end

%hook IESIMMessageDataManager
- (void)markMessageRead {
    if (DHBlockChatReadReceiptEnabled()) { DHPrivacyNoteReadBlocked(@"markMessageRead"); return; }
    %orig;
}
%end

%hook BDECPigeonConversationManager
- (void)sendReadMesssageInConversation:(id)conversation markedMessage:(id)message {
    if (DHBlockChatReadReceiptEnabled()) { DHPrivacyNoteReadBlocked(@"sendReadMesssageInConversation"); return; }
    %orig;
}
- (void)markAllMessagesAsReadInConversation:(id)conversation mode:(NSInteger)mode completion:(id)completion {
    if (DHBlockChatReadReceiptEnabled()) { DHPrivacyNoteReadBlocked(@"markAllMessagesAsReadInConversation"); return; }
    %orig;
}
%end
// v1.19 (item 1): entering a chat page locally clears that
// conversation's unread badge; the list sweep + DUXBadge hooks
// hide it when the list is shown again.
// v1.24 bisection: 角标组 — %hook AWEIMConversationViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G26
%hook AWEIMConversationViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    if (!DHBlockChatReadReceiptEnabled()) return;
    // v1.22 (item 7): record conversation id AND peer user id — the list
    // cell may key on either namespace.
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    id convObj = DHValueForKeySafe(self, @"conversation");
    if (convObj) for (NSString *cid in DHPrivacyConversationIDsFromObject(convObj)) if (![ids containsObject:cid]) [ids addObject:cid];
    id userObj = DHValueForKeySafe(self, @"userModel");
    if (userObj) for (NSString *cid in DHPrivacyConversationIDsFromObject(userObj)) if (![ids containsObject:cid]) [ids addObject:cid];
    for (NSString *cid in DHPrivacyConversationIDsFromObject(self)) if (![ids containsObject:cid]) [ids addObject:cid];
    if (ids.count) DHPrivacyMarkConversationIDsLocallyRead(ids, @"进聊天页");
    else dhPrivacyLocalBadgeProbe = @"进聊天页 未取到会话ID（未清角标）";
}
%end
%end

// v1.24 bisection: 角标组 — %hook AWEIMChatListViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G24
%hook AWEIMChatListViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    DHPrivacySweepMessageList([(UIViewController *)self view], YES);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHPrivacySweepMessageList([(UIViewController *)self view], YES);
    });
}
// v1.23 (launch-crash fix): the viewDidLayoutSubviews sweep is
// removed — it ran on every list layout and the list may be
// preloaded at launch. viewDidAppear + the 0.8s delayed sweep
// above keep the badge hide working.
%end
%end

// v1.22 (item 7): the list may also be hosted by the component VC
// (both classes exist in 41.4.0) — same sweep there.
// v1.24 bisection: 角标组 — %hook AWEIMChatListComponentViewController (v1.19+ new, gated by DHV124 switches)
%group DHV124G23
%hook AWEIMChatListComponentViewController
- (void)viewDidAppear:(BOOL)arg1 {
    %orig;
    DHPrivacySweepMessageList([(UIViewController *)self view], YES);
}
// v1.23: same as above — no viewDidLayoutSubviews sweep.
%end
%end

// v1.24 bisection: 角标组 — %hook DUXBadge (v1.19+ new, gated by DHV124 switches)
%group DHV124G27
%hook DUXBadge
- (void)setHidden:(BOOL)hidden {
    if (DHPrivacyBadgeShouldHide((UIView *)self)) { %orig(YES); return; }
    %orig(hidden);
}
- (void)didMoveToSuperview {
    %orig;
    DHPrivacyApplyBadge((UIView *)self);
}
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window) DHPrivacyApplyBadge((UIView *)self);
}
%end
%end

// v1.22 (item 7): the message-list badge itself — AWEIMChatPanelCellBadgeView
// (in the 41.4.0 binary class list; the runtime scan above confirms it on
// device). Same interception as DUXBadge: Douyin re-showing the badge is
// forced back to hidden for locally-read conversations.
// v1.24 bisection: 角标组 — %hook AWEIMChatPanelCellBadgeView (v1.19+ new, gated by DHV124 switches)
%group DHV124G25
%hook AWEIMChatPanelCellBadgeView
- (void)setHidden:(BOOL)hidden {
    if (DHPrivacyBadgeShouldHide((UIView *)self)) { %orig(YES); return; }
    %orig(hidden);
}
- (void)didMoveToSuperview {
    %orig;
    DHPrivacyApplyBadge((UIView *)self);
}
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window) DHPrivacyApplyBadge((UIView *)self);
}
%end
%end

// v1.25 (item 3): render-point suppression — the per-row red dot is
// rendered by AWEIMChatListHintProviderUnreadCountComponent
// (reloadHintWithCellContext: / updateCellComponentWhenChatUpdate:);
// the rendered dot is a plain red UIView with no Badge class name,
// so the view-tree sweep could see it but never hide it when the
// id walk failed. Suppressing at render time uses the component's
// own cellContext (cellViewModel.chat), so it works even when the
// sweep cannot match an id. Local display only — no read receipt.
static BOOL DHPrivacyHintShouldSuppress(id cellContext) {
    @try {
    if (!DHV124BadgeEnabled()) return NO;
    if (!DHBlockChatReadReceiptEnabled()) return NO;
    id chat = DHValueForKeySafe(cellContext, @"chat");
    if (!chat) {
        id vm = DHValueForKeySafe(cellContext, @"cellViewModel");
        if (vm) chat = DHValueForKeySafe(vm, @"chat");
    }
    // The update: arg may be the chat itself, not a context.
    if (!chat) chat = cellContext;
    NSArray *ids = DHPrivacyIDsFromChat(chat);
    NSSet *read = DHPrivacyLocallyReadSet();
    for (NSString *cid in ids) {
        if (cid.length && [read containsObject:cid]) return YES;
    }
    return NO;
    } @catch (NSException *e) { return NO; }
}
%group DHV124G28
%hook AWEIMChatListHintProviderUnreadCountComponent
- (void)reloadHintWithCellContext:(id)arg1 {
    if (DHPrivacyHintShouldSuppress(arg1)) { dhPrivacyHintSuppressedCount++; return; }
    %orig;
}
- (void)updateCellComponentWhenChatUpdate:(id)arg1 {
    if (DHPrivacyHintShouldSuppress(arg1)) { dhPrivacyHintSuppressedCount++; return; }
    %orig;
}
%end
%end

%ctor {
    %init;
    dhStartupTime = [[NSDate date] timeIntervalSince1970];
    NSLog(@"[DouyinHelper] loaded v1.25");
    DHNoteLastAction(@"启动 App");
    // v1.15: restore persisted clown/appearance state at load.
    dhClownOn = DHClownEnabled();
    // v1.16: cache the fullscreen switch for the setFrame: hot path.
    dhFullscreenOnCached = DHFullscreenEnabled();
    DHApplyAppearanceTheme();
    DHClearNowPlayingIfBlocked();
    DHLogHookClasses(@"load");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallDiagButton();
        DHNoteLastAction(@"启动完成 2秒");
    });
    // v1.19 (item 7): conditional %init for the ported DYKiller
    // groups. Each guard checks the 41.4.0 class and the selectors
    // the group hooks; a missing class simply skips the group.
    // v1.20: the whole conditional %init is exception-guarded —
    // the %ctor must never throw.
    @try {
    Class detailBarCoord = NSClassFromString(@"AWEAwemeDetailBottomBarCoordinator");
    if (detailBarCoord && [detailBarCoord instancesRespondToSelector:@selector(updateBottomBarBackgroundViewWithBottomBarView:)] && DHV124FullscreenEnabled()) %init(DHDetailBarFill);
    Class richImage = NSClassFromString(@"BDMultiContentContainer.ImageContentView");
    if (richImage && DHV124FullscreenEnabled()) %init(DHRichImageCenter, DHRichImageView = richImage);
    Class richLive = NSClassFromString(@"BDMultiContentContainer.LivePhotoContentView");
    if (richLive && DHV124FullscreenEnabled()) %init(DHRichLivePhotoCenter, DHRichLivePhotoView = richLive);
    Class richVideo = NSClassFromString(@"BDMultiContentContainer.VideoContentView");
    if (richVideo && DHV124FullscreenEnabled()) %init(DHRichVideoCenter, DHRichVideoView = richVideo);
    Class specialCard = NSClassFromString(@"AWESpecialCardTemplateLynxViewController");
    if (specialCard && [specialCard instancesRespondToSelector:@selector(hunterContainerDidFinishLoadWithURL:)] && [specialCard instancesRespondToSelector:@selector(willDisplay)] && DHV124FullscreenEnabled()) %init(DHFeedCardSpecial);
    Class musicCard = NSClassFromString(@"AWEMusicStreamingSwiftImpl.MusicCardViewController");
    if (musicCard && DHV124FullscreenEnabled()) %init(DHMusicCardFit, DHMusicCardController = musicCard);
    Class poiCard = NSClassFromString(@"AWEFeedPOIDynamicCardCellViewController");
    if (poiCard && [poiCard instancesRespondToSelector:@selector(willDisplay)] && DHV124FullscreenEnabled()) %init(DHFeedCardPOI);
    Class nativeCard = NSClassFromString(@"AWESpecialCardTemplateNativeViewController");
    if (nativeCard && [nativeCard instancesRespondToSelector:@selector(panelViewController)] && [nativeCard instancesRespondToSelector:@selector(attachPanelViewControllerIfNeeded)] && [nativeCard instancesRespondToSelector:@selector(willDisplay)] && [nativeCard instancesRespondToSelector:@selector(didEndDisplaying)] && DHV124FullscreenEnabled()) %init(DHFeedCardNative);
    } @catch (NSException *e) { }
    // v1.24: bisection — the v1.19+ hook groups below are %init'd only
    // when the master switch AND the group's own switch are both on
    // (defaults OFF). Every decision is recorded for the diagnostic
    // report; a group switch needs a full Douyin restart to take
    // effect (%init happens at load).
    @try {
    DHV124NoteInitStep(DHV124MasterEnabled() ? @"总开关: 开" : @"总开关: 关（仅 v1.18 功能）");
        if (DHV124FullscreenEnabled()) %init(DHV124G01);
    if (DHV124FullscreenEnabled()) %init(DHV124G02);
    if (DHV124FullscreenEnabled()) %init(DHV124G03);
    if (DHV124FullscreenEnabled()) %init(DHV124G04);
    if (DHV124FullscreenEnabled()) %init(DHV124G05);
    if (DHV124FullscreenEnabled()) %init(DHV124G06);
    if (DHV124FullscreenEnabled()) %init(DHV124G07);
    if (DHV124FullscreenEnabled()) %init(DHV124G08);
    if (DHV124FullscreenEnabled()) %init(DHV124G09);
        if (DHV124FullscreenEnabled()) %init(DHV124G10);
    if (DHV124FullscreenEnabled()) %init(DHV124G11);
    if (DHV124FullscreenEnabled()) %init(DHV124G12);
    if (DHV124FullscreenEnabled()) %init(DHV124G13);
    if (DHV124FullscreenEnabled()) %init(DHV124G14);
    if (DHV124FullscreenEnabled()) %init(DHV124G15);
    if (DHV124FullscreenEnabled()) %init(DHV124G16);
    if (DHV124FullscreenEnabled()) %init(DHV124G18);
    if (DHV124FullscreenEnabled()) %init(DHV124G19);
    if (DHV124FullscreenEnabled()) DHV124NoteInitStep(@"全屏组 G01-G19（G17 随 DHFeedCardSpecial 组）: 已初始化"); else DHV124NoteInitStep(@"全屏组 G01-G19（G17 随 DHFeedCardSpecial 组）: 未初始化（开关关）");
        if (DHV124ProfileEnabled()) %init(DHV124G20);
    if (DHV124ProfileEnabled()) %init(DHV124G21);
    if (DHV124ProfileEnabled()) %init(DHV124G22);
    if (DHV124ProfileEnabled()) DHV124NoteInitStep(@"主页精简组 G20-G22: 已初始化"); else DHV124NoteInitStep(@"主页精简组 G20-G22: 未初始化（开关关）");
        if (DHV124BadgeEnabled()) %init(DHV124G23);
    if (DHV124BadgeEnabled()) %init(DHV124G24);
    if (DHV124BadgeEnabled()) %init(DHV124G25);
    if (DHV124BadgeEnabled()) %init(DHV124G26);
    if (DHV124BadgeEnabled()) %init(DHV124G27);
    if (DHV124BadgeEnabled()) {
        Class hintComp = NSClassFromString(@"AWEIMChatListHintProviderUnreadCountComponent");
        if (hintComp && [hintComp instancesRespondToSelector:@selector(reloadHintWithCellContext:)] && [hintComp instancesRespondToSelector:@selector(updateCellComponentWhenChatUpdate:)]) %init(DHV124G28);
    }
    if (DHV124BadgeEnabled()) DHV124NoteInitStep(@"角标组 G23-G28: 已初始化"); else DHV124NoteInitStep(@"角标组 G23-G28: 未初始化（开关关）");
    } @catch (NSException *e) { }
    // NOTE: Logos forbids a second %init of the same group (compile
    // error "re-%init"), so there is no late re-%init here. Classes
    // whose framework loads after the tweak are covered instead by
    // the UIViewController viewDidAppear fallback hook above, which
    // dispatches by runtime class name.
}
