#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreMedia/CoreMedia.h>
#import <objc/runtime.h>
#import <objc/message.h>

// DouyinHelper v1.14 — Douyin (com.ss.iphone.ugc.Aweme) 41.4.0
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
// v1.6 forward declarations.
static void DHDownloadLivePhoto(NSString *imageURLString, NSString *videoURLString, NSString *label);
static void DHDownloadLivePhotoFromClipVideo(id clipVideo, NSString *imageURLString, NSString *label);
static NSString *DHCommentImageURLString(id img);
static NSString *DHLivePhotoVideoURLString(id livePhotoModel);
static NSString *DHOriginURLString(id urlModel);
static NSString *DHURLStringFromURLValue(id value);
static NSString *DHURLHostHint(NSString *urlString);
static id DHCurrentAwemeFromSource(id sourceObj, UIView *interactionView);
static id DHInteractionVCFromObject(id obj);
static NSArray *DHStrictAlbumImagesOfAweme(id aweme);
static BOOL DHPointInSpeedRect(CGPoint point, CGSize size);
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
// v1.13 forward declarations.
static NSString *DHHexHeadStringN(NSData *data, NSUInteger n);
static NSString *DHImageIODiagString(NSData *data);
static UIImage *DHLargestDisplayedImage(NSString **infoOut);
static NSString *DHExtensionForMIMEType(NSString *mime);
static NSString *DHDelayListSummary(NSArray *delays);
static BOOL DHTrySaveAnimatedDataViaYYDecoder(NSData *data, NSString *format, NSString **noteOut, void (^completion)(BOOL success, NSString *reason));
static NSUInteger DHAnimatedFramesFromImage(UIImage *image, NSArray **framesOut, NSArray **delaysOut, NSString **sourceOut);
static id DHCommentForStickerView(UIView *view);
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
// v1.10: long-press speed central-rect probe + download branch probe.
static NSString *dhSpeedRectProbe = nil;
static NSString *dhDownloadBranchProbe = nil;
// v1.9: the anchored sort panel + its outside-tap mask (both live
// inside the comment panel root view, so they vanish with it).
static UIView *dhSortPanelView = nil;
static UIButton *dhSortPanelMask = nil;
static UIView *dhSortPanelTriangle = nil;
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
static BOOL dhApplyingSort = NO;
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

static NSString *DHSortMode(void) {
    NSString *m = [DHDefaults() stringForKey:@"DouyinHelperCommentSortMode"];
    return m.length ? m : kDHSortModeDefault;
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
             @"next", @"prev", @"speed", @"mute", @"copylink", @"author", @"download", @"saveimage"];
}

static NSString *DHActionDisplayName(NSString *action) {
    static NSDictionary *names = nil;
    if (!names) {
        names = @{
            @"default": @"默认", @"comment": @"打开评论", @"share": @"打开分享",
            @"favorite": @"收藏", @"like": @"点赞", @"follow": @"关注",
            @"next": @"下一条", @"prev": @"上一条", @"speed": @"倍速切换",
            @"mute": @"静音", @"copylink": @"复制链接", @"author": @"打开作者主页",
            @"download": @"强行下载视频", @"saveimage": @"保存当前图片"
        };
    }
    NSString *n = names[action];
    return n ? n : @"默认";
}

static NSString *DHSortModeDisplayName(NSString *mode) {
    if ([mode isEqualToString:kDHSortModeLikes]) return @"点赞数高的";
    if ([mode isEqualToString:kDHSortModeImage]) return @"图片";
    if ([mode isEqualToString:kDHSortModeEmoji]) return @"表情";
    if ([mode isEqualToString:kDHSortModeVoice]) return @"语音";
    return @"抖音默认";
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
            @"AWEIMCustomMenuComponent"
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
    [r appendFormat:@"DouyinHelper 诊断报告\n抖音版本: %@\n插件版本: v1.9\n启动时间: %@\n\n", dv ?: @"?",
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
    [r appendFormat:@"长按倍速区: %@\n", dhSpeedRectProbe ?: @"（未长按过）"];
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
static void DHMatchWindowAppearance(UIView *view) {
    if (!view) return;
    if (@available(iOS 13.0, *)) {
        UIUserInterfaceStyle want = DHWindowIsDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        if (view.traitCollection.userInterfaceStyle != want) view.overrideUserInterfaceStyle = want;
    }
}
static void DHMatchWindowAppearanceForVC(UIViewController *vc) {
    if (!vc) return;
    if (@available(iOS 13.0, *)) {
        UIUserInterfaceStyle want = DHWindowIsDark() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        if (vc.traitCollection.userInterfaceStyle != want) vc.overrideUserInterfaceStyle = want;
    }
}

static UIViewController *DHTopViewController(void) {
    UIViewController *vc = DHKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) vc = ((UINavigationController *)vc).visibleViewController;
    if ([vc isKindOfClass:[UITabBarController class]]) vc = ((UITabBarController *)vc).selectedViewController;
    return vc;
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

static void DHInstallDiagButton(void) {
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

// DYYY's getDYYYSrcURLDownload (DYYY.xm, re-verified): prefer a URL
// containing video_mp4 / .jpeg / .mp3, else the first origin URL.
static NSString *DHBestSrcURLString(id urlModel) {
    if (!urlModel) return nil;
    NSArray *list = DHValueForKeySafe(urlModel, @"originURLList");
    if (![list isKindOfClass:[NSArray class]] || !list.count) {
        @try { list = [urlModel URLList]; } @catch (NSException *e) { list = nil; }
    }
    if (![list isKindOfClass:[NSArray class]]) return nil;
    NSString *best = nil;
    for (id u in list) {
        if (![u isKindOfClass:[NSString class]]) continue;
        if ([u containsString:@"video_mp4"] || [u containsString:@".jpeg"] || [u containsString:@".mp3"]) best = u;
    }
    if (best.length) return best;
    for (id u in list) {
        if ([u isKindOfClass:[NSString class]] && [(NSString *)u length]) return u;
    }
    return nil;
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
- (void)progressCardPanned:(UIPanGestureRecognizer *)pan;
- (void)progressCardTapped:(UITapGestureRecognizer *)tap;
- (void)dhTrySaveDisplayedImageForState:(DHDownloadTaskState *)state data:(NSData *)data fmt:(NSString *)fmt phError:(NSError *)phError transcodeReason:(NSString *)transcodeReason decodeNote:(NSString *)decodeNote;
@end

// Live Photo pair download: two tasks in one batch/card; synthesis
// runs only when both files are downloaded (see
// dhMaybeSynthesizeLivePhotoForBatch in DHDownloadHelper).
static void DHDownloadLivePhoto(NSString *imageURLString, NSString *videoURLString, NSString *label) {
    if (!imageURLString.length || !videoURLString.length) {
        dhLivePhotoProbe = [NSString stringWithFormat:@"实况 图片地址=%@ 视频地址=%@ 结果=地址缺失",
            imageURLString.length ? @"有" : @"无", videoURLString.length ? @"有" : @"无"];
        DHShowToast(@"拿不到实况地址");
        return;
    }
    DHDownloadBatch *batch = DHDownloadBatchCreate(label ?: @"实况照片", 2);
    batch.isLivePhotoPair = YES;
    id helper = DHDownloadHelperShared();
    [helper dhEnqueueDownloadForBatch:batch urlString:imageURLString isVideo:NO label:@"实况图片"];
    [helper dhEnqueueDownloadForBatch:batch urlString:videoURLString isVideo:YES label:@"实况视频"];
}

static void DHDownloadLivePhotoFromClipVideo(id clipVideo, NSString *imageURLString, NSString *label) {
    NSString *videoURL = DHBestSrcURLString(DHValueForKeySafe(clipVideo, @"playURL"));
    NSString *source = @"clipVideo.playURL";
    if (!videoURL.length) {
        videoURL = DHBestSrcURLString(DHValueForKeySafe(clipVideo, @"h264URL"));
        source = @"clipVideo.h264URL";
    }
    dhLivePhotoProbe = [NSString stringWithFormat:@"图文实况 来源=%@ 视频=%@ 图片=%@", source, DHURLHostHint(videoURL), DHURLHostHint(imageURLString)];
    DHDownloadLivePhoto(imageURLString, videoURL, label);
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
    if (!batch || !urlString.length) return;
    @synchronized (batch) {
        [batch.pending addObject:@{@"url": urlString, @"isVideo": @(isVideo), @"label": label ?: (isVideo ? @"视频" : @"图片")}];
    }
    [self dhStartNextPendingForBatch:batch];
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
            NSURL *url = [NSURL URLWithString:urlString];
            DHDownloadTaskState *state = [[DHDownloadTaskState alloc] init];
            state.urlString = urlString;
            state.isVideo = [item[@"isVideo"] boolValue];
            state.label = item[@"label"];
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


- (void)dhFinishTaskState:(DHDownloadTaskState *)state success:(BOOL)success reason:(NSString *)reason {
    DHDownloadBatch *batch = (DHDownloadBatch *)state.batch;
    if (!batch) return;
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
    NSString *line = [NSString stringWithFormat:@"%@ awemeId=%@ 来源=%@ url=%@ http=%ld 字节=%lld 格式=%@ ct=%@ 结果=%@",
        state.label ?: @"", dhLastDownloadAwemeID ?: @"?", dhAwemeSourceProbe ?: @"?",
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
        NSString *preFmt = preData ? DHFileFormatAtPath(state.tmpPath) : nil;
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
                    state.savedAsGIF = isGIF;
                    dhStickerProbe = [NSString stringWithFormat:@"表情包 %@→%@ %@", preFmt, isGIF ? @"GIF" : @"静态图（仅1帧，转不成GIF）", reason ?: @"已保存"];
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
    // 判据 2 — 视频：video 有地址就下视频。
    NSString *urlString = nil;
    NSString *source = nil;
    if (video) {
        urlString = DHOriginURLString(DHValueForKeySafe(video, @"h264URL"));
        source = @"h264URL.originURLList";
        if (!urlString.length) {
            urlString = DHOriginURLString(DHValueForKeySafe(video, @"playURL"));
            source = @"playURL.originURLList";
        }
        if (!urlString.length) {
            urlString = DHOriginURLString(DHValueForKeySafe(video, @"downloadURL"));
            source = @"downloadURL.originURLList";
        }
    }
    if (urlString.length) {
        BOOL prevent = [DHValueForKeySafe(aweme, @"preventDownload") boolValue];
        dhDownloadBranchProbe = [NSString stringWithFormat:@"分支=视频 来源=%@ preventDownload=%@ url=%@",
            source, prevent ? @"YES" : @"NO", DHURLHostHint(urlString)];
        dhHomeSaveProbe = [NSString stringWithFormat:@"视频 来源=%@ preventDownload=%@ url=%@ 结果=开始下载",
            source, prevent ? @"YES" : @"NO", DHURLHostHint(urlString)];
        DHDownloadURLStringToPhotos(urlString, YES, @"视频");
        return;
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
    NSArray *album = DHAlbumImagesOfAweme(aweme);
    if (![album isKindOfClass:[NSArray class]] || !album.count) {
        DHShowToast(@"这条不是图文");
        return;
    }
    // Live-photo images go through their own pair batch (synthesis
    // needs image+video together); plain images share one batch/card.
    NSInteger plainCount = 0;
    NSInteger liveCount = 0;
    NSInteger noAddrCount = 0;
    NSMutableArray<NSNumber *> *noAddrIdx = [NSMutableArray array];
    for (NSUInteger i = 0; i < album.count; i++) {
        id img = album[i];
        if (DHValueForKeySafe(img, @"clipVideo")) liveCount++;
        else if (DHAlbumImageURLString(img)) plainCount++;
        else { noAddrCount++; [noAddrIdx addObject:@(i + 1)]; }
    }
    dhAlbumSaveProbe = [NSString stringWithFormat:@"图文 共%lu张 普通%ld张 实况%ld张 无地址%ld张%@",
        (unsigned long)album.count, (long)plainCount, (long)liveCount, (long)noAddrCount,
        noAddrIdx.count ? [NSString stringWithFormat:@"（第%@张）", [noAddrIdx componentsJoinedByString:@","]] : @""];
    if (plainCount > 0) {
        DHDownloadBatch *batch = DHDownloadBatchCreate(@"图片", plainCount);
        NSInteger n = 0;
        for (id img in album) {
            if (DHValueForKeySafe(img, @"clipVideo")) continue;
            NSString *picked = DHAlbumImageURLString(img);
            if (!picked) continue;
            n++;
            NSString *label = [NSString stringWithFormat:@"图片%ld/%ld", (long)n, (long)plainCount];
            [self dhEnqueueDownloadForBatch:batch urlString:picked isVideo:NO label:label];
        }
    }
    for (id img in album) {
        id clip = DHValueForKeySafe(img, @"clipVideo");
        if (!clip) continue;
        NSString *picked = DHAlbumImageURLString(img);
        if (!picked) continue;
        DHDownloadLivePhotoFromClipVideo(clip, picked, @"实况照片");
    }
    if (plainCount == 0 && liveCount == 0) {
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
    NSString *picked = DHAlbumImageURLString(img);
    if (!picked) {
        dhAlbumSaveProbe = [NSString stringWithFormat:@"图文当前张 第%ld张无可用地址", (long)idx + 1];
        DHShowToast(@"拿不到图片地址");
        return;
    }
    id clip = DHValueForKeySafe(img, @"clipVideo");
    if (clip) {
        DHDownloadLivePhotoFromClipVideo(clip, picked, @"当前实况");
        return;
    }
    dhAlbumSaveProbe = [NSString stringWithFormat:@"图文当前张 第%ld/%lu张 结果=开始下载", (long)idx + 1, (unsigned long)album.count];
    DHDownloadURLStringToPhotos(picked, NO, @"当前图片");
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
    NSString *urlString = DHValueForKeySafe(model, @"animate_url");
    NSString *source = @"animate_url";
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        urlString = DHValueForKeySafe(model, @"static_url");
        source = @"static_url";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        urlString = DHOriginURLString(DHValueForKeySafe(model, @"animateURLModel"));
        source = @"animateURLModel.originURLList";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        dhChatSaveProbe = @"表情预览 模型无可用地址";
        DHShowToast(@"拿不到表情地址");
        return;
    }
    dhChatSaveProbe = [NSString stringWithFormat:@"表情预览 来源=%@ url=%@", source, DHURLHostHint(urlString)];
    dhStickerProbe = [NSString stringWithFormat:@"聊天表情 来源=%@ url=%@（格式见最近下载记录）", source, DHURLHostHint(urlString)];
    DHDownloadURLStringToPhotos(urlString, NO, @"表情包");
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
    NSString *urlString = DHOriginURLString(DHValueForKeySafe(message, @"giphyURL"));
    NSString *source = @"giphyURL.originURLList";
    if (!urlString.length) {
        urlString = DHValueForKeySafe(message, @"animateURL");
        source = @"animateURL";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        urlString = DHValueForKeySafe(message, @"displayIconURL");
        source = @"displayIconURL";
    }
    if (![urlString isKindOfClass:[NSString class]] || !urlString.length) {
        dhChatSaveProbe = @"聊天长按 表情消息无可用地址";
        DHShowToast(@"拿不到表情地址");
        return;
    }
    dhChatSaveProbe = [NSString stringWithFormat:@"聊天长按 来源=%@ url=%@", source, DHURLHostHint(urlString)];
    DHDownloadURLStringToPhotos(urlString, NO, @"表情包");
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
    id sticker = DHValueForKeySafe(comment, @"sticker");
    if (sticker && DHSaveCommentStickerEnabled()) {
        NSString *urlString = DHOriginURLString(DHValueForKeySafe(sticker, @"animateURLModel"));
        NSString *source = @"animateURLModel.originURLList";
        if (!urlString.length) {
            urlString = DHOriginURLString(DHValueForKeySafe(sticker, @"staticURLModel"));
            source = @"staticURLModel.originURLList";
        }
        if (!urlString.length) {
            urlString = DHOriginURLString(DHValueForKeySafe(sticker, @"thumbnailURLModel"));
            source = @"thumbnailURLModel.originURLList";
        }
        if (urlString.length) {
            dhCommentSaveProbe = [NSString stringWithFormat:@"评论表情 来源=%@ url=%@ 选中图%ld张 主评论图%ld张", source, DHURLHostHint(urlString), (long)selImages, (long)mainImages];
            // v1.8: the real format/size is recorded when the file
            // lands (magic-byte sniff in the download delegate);
            // the finish line carries 格式=gif/webp/… so a GIF
            // saved as a static image is visible in the report.
            dhStickerProbe = [NSString stringWithFormat:@"评论表情 来源=%@ url=%@（格式见最近下载记录）", source, DHURLHostHint(urlString)];
            DHDownloadURLStringToPhotos(urlString, NO, @"表情包");
            return YES;
        }
        dhCommentSaveProbe = [NSString stringWithFormat:@"评论表情 表情无可用地址（animate/static/thumbnail 全空） 选中图%ld张", (long)selImages];
        // fall through: the comment may also carry images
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
        NSMutableArray<NSString *> *urls = [NSMutableArray array];
        NSInteger liveCount = 0;
        NSMutableArray<NSDictionary *> *livePairs = [NSMutableArray array];
        for (id img in targets) {
            id live = DHValueForKeySafe(img, @"livePhotoModel");
            NSString *u = DHCommentImageURLString(img);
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
            if (u.length) [urls addObject:u];
        }
        NSInteger got = (NSInteger)urls.count;
        if (urls.count) {
            DHDownloadBatch *batch = DHDownloadBatchCreate(@"评论图片", (NSInteger)urls.count);
            for (NSUInteger i = 0; i < urls.count; i++) {
                NSString *label = urls.count > 1 ? [NSString stringWithFormat:@"评论图片%lu/%lu", (unsigned long)i + 1, (unsigned long)urls.count] : @"评论图片";
                [DHDownloadHelperShared() dhEnqueueDownloadForBatch:batch urlString:urls[i] isVideo:NO label:label];
            }
        }
        for (NSDictionary *pair in livePairs) {
            DHDownloadLivePhoto(pair[@"image"], pair[@"video"], @"评论实况");
        }
        dhCommentSaveProbe = [NSString stringWithFormat:@"评论图片 inflow=%@ 下标=%ld（%@） 共%lu张 拿到%ld张 实况%ld张（%ld对已合成） 选中内容=%@",
            inflow ? @"是" : @"否", (long)idx, idxSource, (unsigned long)targets.count, (long)got, (long)liveCount, (long)livePairs.count, DHCommentContentPrefix(comment)];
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
    NSString *fmtLabel = format ?: @"?";
    NSString *delaySummary = DHDelayListSummary(delays);
    NSUInteger savedFrames = added;
    long long gifBytes = (long long)gifData.length;
    DHSaveRawDataToPhotosQuiet(gifData, @"com.compuserve.gif", ^(BOOL success, NSError *error) {
        if (success) completion(YES, [NSString stringWithFormat:@"已按动图保存（原格式%@→GIF，YYImageDecoder %lu帧，延时%@，GIF %lld字节）", fmtLabel, (unsigned long)savedFrames, delaySummary, gifBytes]);
        else completion(NO, [NSString stringWithFormat:@"YYImageDecoder转码GIF入库失败 code=%ld %@", (long)error.code, error.localizedDescription ?: @"?"]);
    });
    return YES;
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
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) {
        // v1.12: ImageIO cannot even open the bytes — the YYImage
        // decoder (libwebp-backed) is the second opinion before
        // giving up. *decodeNoteOut names the cause either way.
        NSString *yyNote = nil;
        if (DHTrySaveAnimatedDataViaYYDecoder(data, format, &yyNote, completion)) return YES;
        if (decodeNoteOut) *decodeNoteOut = [NSString stringWithFormat:@"ImageIO无法创建解码源；%@", yyNote ?: @"?"];
        return NO;
    }
    size_t count = CGImageSourceGetCount(src);
    if (count == 0) {
        CFRelease(src);
        NSString *yyNote = nil;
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
        DHSaveRawDataToPhotosQuiet(gifData, @"com.compuserve.gif", ^(BOOL success, NSError *error) {
            if (success) completion(YES, [NSString stringWithFormat:@"已按动图保存（原格式%@→GIF，ImageIO %lu帧，延时%@，GIF %lld字节）", fmtLabel, (unsigned long)savedFrames, delaySummary, gifBytes]);
            else completion(NO, [NSString stringWithFormat:@"动图转码入库失败 code=%ld %@", (long)error.code, error.localizedDescription ?: @"?"]);
        });
        return YES;
    }
    // v1.12: ImageIO may expose only the first frame of an animated
    // webp/avif — before flattening to JPEG, let the YYImage
    // decoder try to recover the real frame list.
    // v1.13: heic too (animated HEIF stickers).
    if ([format isEqualToString:@"webp"] || [format isEqualToString:@"avif"] || [format isEqualToString:@"heic"]) {
        NSString *yyNote = nil;
        if (DHTrySaveAnimatedDataViaYYDecoder(data, format, &yyNote, completion)) { CFRelease(src); return YES; }
        if (decodeNoteOut) *decodeNoteOut = [NSString stringWithFormat:@"ImageIO仅1帧；%@", yyNote ?: @"?"];
    }
    CGImageRef frame = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    if (!frame) return NO;
    NSMutableData *jpgData = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpgData, (CFStringRef)@"public.jpeg", 1, NULL);
    if (!dest) { CGImageRelease(frame); return NO; }
    NSDictionary *props = @{(__bridge NSString *)kCGImageDestinationLossyCompressionQuality: @0.92};
    CGImageDestinationAddImage(dest, frame, (__bridge CFDictionaryRef)props);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CGImageRelease(frame);
    if (!ok || !jpgData.length) return NO;
    DHSaveRawDataToPhotosQuiet(jpgData, @"public.jpeg", ^(BOOL success, NSError *error) {
        // v1.13: a 1-frame original is a static image — say so
        // (the sticker probe turns this into "仅1帧，转不成GIF"
        // instead of pretending it is a GIF).
        if (success) completion(YES, [NSString stringWithFormat:@"已按JPEG保存（原格式%@，仅1帧）", fmtLabel]);
        else completion(NO, [NSString stringWithFormat:@"转码入库失败 code=%ld %@", (long)error.code, error.localizedDescription ?: @"?"]);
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
                DHShowToast((ok && [reason containsString:@"动图"]) ? @"已保存 GIF" : @"已保存到相册");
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
    if (modelURL.length) {
        DHDownloadURLStringToPhotos(modelURL, NO, @"表情包");
        return;
    }
    // Path 1 — original animated bytes on the image object.
    if (animData.length) {
        NSString *fmt = DHFileFormatForData(animData);
        if ([fmt isEqualToString:@"gif"] || [fmt isEqualToString:@"png"] || [fmt isEqualToString:@"jpg"] || [fmt isEqualToString:@"heic"] || [fmt isEqualToString:@"webp"] || [fmt isEqualToString:@"avif"]) {
            DHSaveImageDataToPhotos(animData, fmt, @"animatedImageData原文件", ^(BOOL success) {
                if (!success) DHSaveStickerFramesExpectAnimated(image, YES);
            });
            return;
        }
        dhStickerProbe = [dhStickerProbe stringByAppendingFormat:@" 原文件格式=%@ 转重建GIF", fmt ?: @"?"];
    }
    // Path 2 — original file URL on the image (BDImage bd_webURL).
    if (webURL) {
        DHDownloadStickerOriginalFile(webURL, image);
        return;
    }
    // Path 3 — frame rebuild (last fallback). If no original-file
    // route existed at all, say so plainly in the probe.
    if (!animData.length && !webURL) {
        dhStickerProbe = [dhStickerProbe stringByAppendingString:@" 原文件无处可取（model地址空/animatedImageData空/bd_webURL空），存单帧"];
    }
    DHSaveStickerFramesExpectAnimated(image, YES);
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

static BOOL DHCommentMatchesMode(id model, NSString *mode) {
    if ([mode isEqualToString:kDHSortModeImage]) {
        return [DHValueForKeySafe(model, @"imageList") count] > 0;
    }
    if ([mode isEqualToString:kDHSortModeEmoji]) {
        return DHValueForKeySafe(model, @"sticker") != nil ||
               [DHValueForKeySafe(model, @"decoratedEmojiInfo") count] > 0;
    }
    if ([mode isEqualToString:kDHSortModeVoice]) {
        return DHValueForKeySafe(model, @"audioModel") != nil;
    }
    return YES;
}

// Rebuild the section array: non-comment sections stay in place; comment
// sections are replaced, in order, by the sorted/filtered comment sections.
static NSArray *DHReorderedSections(NSArray *original, NSString *mode) {
    NSMutableArray *commentVMs = [NSMutableArray array];
    for (id vm in original) {
        if (DHCommentModelFromSectionVM(vm)) [commentVMs addObject:vm];
    }
    NSArray *ordered = commentVMs;
    if ([mode isEqualToString:kDHSortModeLikes]) {
        ordered = [commentVMs sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            id ma = DHCommentModelFromSectionVM(a);
            id mb = DHCommentModelFromSectionVM(b);
            BOOL pa = [DHValueForKeySafe(ma, @"isPin") boolValue];
            BOOL pb = [DHValueForKeySafe(mb, @"isPin") boolValue];
            if (pa != pb) return pa ? NSOrderedAscending : NSOrderedDescending;
            long long da = [DHValueForKeySafe(ma, @"diggCount") longLongValue];
            long long db = [DHValueForKeySafe(mb, @"diggCount") longLongValue];
            if (da != db) return da > db ? NSOrderedAscending : NSOrderedDescending;
            return NSOrderedSame;
        }];
    } else if (![mode isEqualToString:kDHSortModeDefault]) {
        NSMutableArray *filtered = [NSMutableArray array];
        for (id vm in commentVMs) {
            if (DHCommentMatchesMode(DHCommentModelFromSectionVM(vm), mode)) [filtered addObject:vm];
        }
        ordered = filtered;
    }
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger idx = 0;
    for (id vm in original) {
        if (DHCommentModelFromSectionVM(vm)) {
            if (idx < ordered.count) [result addObject:ordered[idx++]];
            // else: filtered out, drop this slot
        } else {
            [result addObject:vm];
        }
    }
    return [result copy];
}

static BOOL DHIsCommentViewModel(id vm) {
    if (!vm) return NO;
    Class baseCls = NSClassFromString(@"AWEBaseListViewModel");
    if (baseCls && ![vm isKindOfClass:baseCls]) return NO;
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
    if (!dhCommentOpenProbe) return;
    id listVC = dhCommentListVC;
    id vm = nil;
    if (listVC) {
        vm = DHValueForKeySafe(listVC, @"viewModel");
        if (!vm) vm = DHIvarValue(listVC, "viewModel");
        if (!vm) vm = DHIvarValue(listVC, "_viewModel");
    }
    NSUInteger count = 0;
    if (vm && [vm respondsToSelector:@selector(sectionViewModelsArray)]) {
        @try { count = [[vm sectionViewModelsArray] count]; } @catch (NSException *e) {}
    }
    id aweme = listVC ? DHValueForAwemeModel(listVC) : nil;
    if (!aweme && vm) aweme = DHValueForAwemeModel(vm);
    NSString *aid = aweme ? DHAwemeID(aweme) : @"未取到";
    NSRange r = [dhCommentOpenProbe rangeOfString:@" 面板打开时"];
    NSString *base = (r.location != NSNotFound) ? [dhCommentOpenProbe substringToIndex:r.location] : dhCommentOpenProbe;
    dhCommentOpenProbe = [base stringByAppendingFormat:@" 面板打开时读到%lu条（面板awemeId=%@）", (unsigned long)count, aid];
}

static void DHApplySortToViewModel(id vm) {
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
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    if (!sortOff && ![mode isEqualToString:kDHSortModeDefault] &&
        [mode isEqualToString:dhLastSortMode] && dhLastSortOutput &&
        [current isEqualToArray:dhLastSortOutput]) {
        dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
        return;
    }
    DHUpdateCommentProbe(dhOriginalSections);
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
    // v1.2 (A) safety: in likes mode nothing is filtered, so the
    // written-back array must contain exactly as many comment sections
    // as dhOriginalSections does. If it does not, do not write it back.
    if ([mode isEqualToString:kDHSortModeLikes]) {
        NSUInteger want = 0, got = 0;
        for (id item in dhOriginalSections) if (DHCommentModelFromSectionVM(item)) want++;
        for (id item in reordered) if (DHCommentModelFromSectionVM(item)) got++;
        if (got != want) {
            NSLog(@"[DouyinHelper] likes reorder count mismatch want=%lu got=%lu, skipping write-back", (unsigned long)want, (unsigned long)got);
            DHRecordSortWrite(mode, dhOriginalSections, current, reordered, YES);
            dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
            return;
        }
    }
    // v1.7 (F): a filter write-back must be a subset of the loaded
    // original list — never write a section the original list does
    // not contain. And a filter matching fewer than 3 loaded
    // comments toasts once (more may load on scroll). The toast is
    // shortened so it fits the 30pt capsule on one line.
    if (![mode isEqualToString:kDHSortModeLikes] && ![mode isEqualToString:kDHSortModeDefault]) {
        for (id item in reordered) {
            if (![dhOriginalSections containsObject:item]) {
                DHRecordSortWrite(mode, dhOriginalSections, current, reordered, YES);
                dhSortLastMs = (CFAbsoluteTimeGetCurrent() - sortStart) * 1000.0;
                return;
            }
        }
        NSUInteger kept = DHCommentSectionCount(reordered);
        if (kept < 3) {
            NSString *key = [NSString stringWithFormat:@"%@-%lu", mode, (unsigned long)kept];
            if (![key isEqualToString:dhSortFewToastKey ?: @""]) {
                dhSortFewToastKey = key;
                DHShowToast([NSString stringWithFormat:@"只有 %lu 条符合该分类，下滑可加载更多", (unsigned long)kept]);
            }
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
- (void)sortPanelRowTapped:(UIButton *)sender;
- (void)sortPanelDismissTapped:(id)sender;
- (void)commentSwitchChanged:(UISwitch *)sender;
- (void)shareSwitchChanged:(UISwitch *)sender;
@end

@implementation DHSortHelper

- (void)sortButtonTapped:(UIButton *)sender {
    // v1.9: custom anchored panel below the sort button
    // (see DHShowSortPanelFromButton). The v1.7 actionSheet is gone.
    DHShowSortPanelFromButton(sender);
}

// v1.9: anchored sort-panel row tap — mode by tag, then dismiss.
- (void)sortPanelRowTapped:(UIButton *)sender {
    NSArray *modes = @[kDHSortModeLikes, kDHSortModeImage, kDHSortModeEmoji, kDHSortModeVoice, kDHSortModeDefault];
    NSInteger idx = sender.tag - 100;
    if (idx < 0 || idx >= (NSInteger)modes.count) return;
    NSString *mode = modes[(NSUInteger)idx];
    DHSetSortMode(mode);
    DHApplyCurrentSort();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHApplyCurrentSort();
    });
    DHDismissSortPanel();
}

- (void)sortPanelDismissTapped:(id)sender {
    DHDismissSortPanel();
}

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
    NSString *key = nil;
    switch (sender.tag) {
        case 101: key = @"DouyinHelperSaveAlbumEnabled"; break;
        case 102: key = @"DouyinHelperSaveCommentImageEnabled"; break;
        case 103: key = @"DouyinHelperSaveCommentStickerEnabled"; break;
        case 104: key = @"DouyinHelperSaveChatStickerEnabled"; break;
        case 105: key = @"DouyinHelperGestureHapticsEnabled"; break;
        default: return;
    }
    [DHDefaults() setBool:sender.isOn forKey:key];
    [DHDefaults() synchronize];
}

@end

static DHSortHelper *DHSortHelperShared(void) {
    static DHSortHelper *helper = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ helper = [[DHSortHelper alloc] init]; });
    return helper;
}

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
// small custom liquid-glass view again (see DHShowSortPanelFromButton),
// 210pt wide, anchored below the sort button.

static void DHDismissSortPanel(void) {
    if (dhSortPanelMask) { [dhSortPanelMask removeFromSuperview]; dhSortPanelMask = nil; }
    if (dhSortPanelTriangle) { [dhSortPanelTriangle removeFromSuperview]; dhSortPanelTriangle = nil; }
    if (dhSortPanelView) { [dhSortPanelView removeFromSuperview]; dhSortPanelView = nil; }
}

// v1.14: sort panel restored to the v1.8 menu look — the v1.7/v1.8
// UIAlertController actionSheet (title "评论排序", 5 grey capsule
// rows, centred text) is what the user liked; on this device the
// sheet rendered as a floating block, not a bottom sheet, so the
// look is rebuilt here as a custom panel (no UIAlertController).
// The panel is a UIVisualEffectView itself (not a plain UIView
// holding one), so it can never render as an opaque light-grey/
// white card; the material style is picked from the key window's
// trait (DHEffectForWindowMode), because Douyin forces some of
// its own hierarchies to light appearance and a plain
// systemMaterial inside them renders light even in dark mode.
// Anchored below the button by converting the button's own rect
// into the root view (the old code used the container's frame,
// which could sit in another coordinate space and leave the panel
// floating mid-screen); right edge aligned to the button's right
// edge; flips above the button when there is no room below, and
// the triangle flips with it. Rows are visibly GREY rounded-rect
// capsules (systemGray5, like the iOS 27 actionSheet buttons),
// NOT the v1.13 full-pill stadium rows with a blue current row.
static void DHShowSortPanelFromButton(UIButton *sender) {
    if (!sender) return;
    DHDismissSortPanel();
    UIView *rootView = nil;
    if (dhInnerVC && [dhInnerVC respondsToSelector:@selector(view)]) {
        @try { rootView = [dhInnerVC view]; } @catch (NSException *e) { rootView = nil; }
    }
    if (![rootView isKindOfClass:[UIView class]]) rootView = sender.superview;
    if (![rootView isKindOfClass:[UIView class]]) return;
    // Anchor from the button itself, in root-view coordinates.
    CGRect anchor = [sender convertRect:sender.bounds toView:rootView];
    CGFloat panelW = 210;
    CGFloat titleH = 34;
    CGFloat rowH = 42;
    CGFloat rowGap = 8;
    NSArray *modes = @[kDHSortModeLikes, kDHSortModeImage, kDHSortModeEmoji, kDHSortModeVoice, kDHSortModeDefault];
    CGFloat panelH = titleH + 8 + rowH * modes.count + rowGap * (modes.count - 1) + 12;
    CGFloat rootW = rootView.bounds.size.width;
    CGFloat rootH = rootView.bounds.size.height;
    CGFloat x = CGRectGetMaxX(anchor) - panelW;
    if (x < 8) x = 8;
    if (x + panelW > rootW - 8) x = rootW - panelW - 8;
    BOOL below = YES;
    CGFloat y = CGRectGetMaxY(anchor) + 6;
    if (y + panelH > rootH - 8) {
        y = CGRectGetMinY(anchor) - 6 - panelH;
        below = NO;
    }
    if (y < 8) { y = 8; below = YES; }
    UIButton *mask = [UIButton buttonWithType:UIButtonTypeCustom];
    mask.frame = rootView.bounds;
    mask.backgroundColor = [UIColor clearColor];
    [mask addTarget:DHSortHelperShared() action:@selector(sortPanelDismissTapped:) forControlEvents:UIControlEventTouchUpInside];
    [rootView addSubview:mask];
    dhSortPanelMask = mask;
    UIVisualEffectView *panel = [[UIVisualEffectView alloc] initWithEffect:DHEffectForWindowMode()];
    panel.frame = CGRectMake(x, y, panelW, panelH);
    panel.layer.cornerRadius = 24;
    panel.layer.borderWidth = 0.5;
    panel.layer.borderColor = [UIColor separatorColor].CGColor;
    panel.clipsToBounds = YES;
    DHMatchWindowAppearance(panel);
    UIView *content = panel.contentView;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, panelW, titleH)];
    title.text = @"评论排序";
    title.font = [UIFont boldSystemFontOfSize:15];
    title.textColor = [UIColor labelColor];
    title.textAlignment = NSTextAlignmentCenter;
    [content addSubview:title];
    NSString *current = DHSortMode();
    for (NSUInteger idx = 0; idx < modes.count; idx++) {
        NSString *mode = modes[idx];
        CGFloat ry = titleH + 8 + idx * (rowH + rowGap);
        UIButton *row = [UIButton buttonWithType:UIButtonTypeSystem];
        row.frame = CGRectMake(12, ry, panelW - 24, rowH);
        row.tag = 100 + (NSInteger)idx;
        row.layer.cornerRadius = 12;
        row.clipsToBounds = YES;
        NSString *t = DHSortModeDisplayName(mode);
        BOOL isCur = [mode isEqualToString:current];
        if (isCur) t = [@"✓ " stringByAppendingString:t];
        [row setTitle:t forState:UIControlStateNormal];
        [row setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
        row.titleLabel.font = isCur ? [UIFont boldSystemFontOfSize:15] : [UIFont systemFontOfSize:15];
        row.titleLabel.textAlignment = NSTextAlignmentCenter;
        // v1.14: v1.8 menu look — the iOS 27 actionSheet's grey
        // capsule rows: visibly grey fill on every row. The current
        // row is marked by "✓ " + bold only, exactly like the v1.8
        // actionSheet (no blue tint, no stadium pill shape).
        row.backgroundColor = [UIColor systemGray5Color];
        [row addTarget:DHSortHelperShared() action:@selector(sortPanelRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        [content addSubview:row];
    }
    [rootView addSubview:panel];
    dhSortPanelView = panel;
    // v1.14: small glass triangle pointing at the button, same
    // material as the panel: a 16x10 effect view masked to a
    // triangle. When the panel sits BELOW the button the triangle
    // sits on the panel's TOP edge with its tip pointing UP at the
    // button (this is the direction the user asked for — the
    // previous version's tip pointed the wrong way); when the
    // panel flips ABOVE the button it moves to the bottom edge
    // with the tip pointing DOWN at the button. The base overlaps
    // the panel edge by 2pt so it reads as attached, not floating.
    CGFloat triW = 16, triH = 10;
    CGFloat triCX = CGRectGetMidX(anchor) - x;
    if (triCX < 22) triCX = 22;
    if (triCX > panelW - 22) triCX = panelW - 22;
    UIView *tri = [[UIView alloc] initWithFrame:CGRectMake(x + triCX - triW / 2, below ? y - triH + 2 : y + panelH - 2, triW, triH)];
    UIVisualEffectView *triBlur = [[UIVisualEffectView alloc] initWithEffect:DHEffectForWindowMode()];
    triBlur.frame = tri.bounds;
    triBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [tri addSubview:triBlur];
    DHMatchWindowAppearance(tri);
    CGMutablePathRef path = CGPathCreateMutable();
    if (below) { CGPathMoveToPoint(path, NULL, 0, triH); CGPathAddLineToPoint(path, NULL, triW / 2, 0); CGPathAddLineToPoint(path, NULL, triW, triH); }
    else { CGPathMoveToPoint(path, NULL, 0, 0); CGPathAddLineToPoint(path, NULL, triW / 2, triH); CGPathAddLineToPoint(path, NULL, triW, 0); }
    CGPathCloseSubpath(path);
    CAShapeLayer *triMask = [CAShapeLayer layer];
    triMask.frame = tri.bounds;
    triMask.path = path;
    tri.layer.mask = triMask;
    CGPathRelease(path);
    [rootView addSubview:tri];
    dhSortPanelTriangle = tri;
    dhSortPanelProbe = [NSString stringWithFormat:@"面板 v1.8菜单（灰色胶囊行）按钮%@方锚定 210pt 三角朝%@ 当前档=%@", below ? @"下" : @"上", below ? @"上" : @"下", DHSortModeDisplayName(current)];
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

// v1.13: sort button follows the key window's dark/light mode, not
// the comment panel's (possibly light-forced) trait: dark glass +
// white icon in dark mode, light glass + black icon in light mode.
// The container also gets a translucent base colour under the blur,
// so the disc can never render as a solid light disc in dark mode
// even if the blur fails to composite.
static void DHApplySortButtonAppearance(UIView *container, UIButton *btn) {
    if (!container) return;
    BOOL dark = DHWindowIsDark();
    DHMatchWindowAppearance(container);
    container.backgroundColor = dark ? [UIColor colorWithWhite:0 alpha:0.35] : [UIColor colorWithWhite:1 alpha:0.55];
    UIVisualEffectView *blur = nil;
    for (UIView *sub in container.subviews) {
        if ([sub isKindOfClass:[UIVisualEffectView class]]) { blur = (UIVisualEffectView *)sub; break; }
    }
    if (blur) blur.effect = DHEffectForWindowMode();
    if (btn) {
        UIColor *iconColor = dark ? [UIColor whiteColor] : [UIColor blackColor];
        btn.tintColor = iconColor;
        [btn setTitleColor:iconColor forState:UIControlStateNormal];
    }
}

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
    UIView *container = [[UIView alloc] init];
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
        // v1.7: same small icon as the reposition path (0.45x).
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:26 * 0.45 weight:UIImageSymbolWeightRegular];
        [sortBtn setImage:[icon imageWithConfiguration:cfg] forState:UIControlStateNormal];
    }
    else [sortBtn setTitle:@"⇅" forState:UIControlStateNormal];
    sortBtn.imageView.contentMode = UIViewContentModeScaleAspectFit;
    [sortBtn addTarget:DHSortHelperShared() action:@selector(sortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [blur.contentView addSubview:sortBtn];
    CGFloat w = rootView.bounds.size.width > 0 ? rootView.bounds.size.width : [UIScreen mainScreen].bounds.size.width;
    container.frame = CGRectMake(w - 72, 8, 26, 26);
    container.layer.cornerRadius = 13;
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
    if (anchor && anchor.superview) {
        CGRect f = anchor.frame;
        if (anchor.superview != container.superview) {
            f = [anchor.superview convertRect:f toView:container.superview];
        }
        if (f.size.width > 0) {
            if (dhSortButtonPositioned && CGRectEqualToRect(f, dhSortAnchorFrame)) return;
            dhSortAnchorFrame = f;
            // v1.9: one size smaller than the anchor buttons.
            CGFloat size = f.size.height * 0.85;
            if (size < 24) size = 24;
            if (size > 28) size = 28;
            CGFloat y = f.origin.y + (f.size.height - size) / 2;
            container.frame = CGRectMake(CGRectGetMinX(f) - 12 - size, y, size, size);
            container.layer.cornerRadius = size / 2;
            sortBtn.frame = container.bounds;
            UIImage *icon = [UIImage systemImageNamed:@"arrow.up.arrow.down"];
            if (icon) {
                UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:size * 0.45 weight:UIImageSymbolWeightRegular];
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
    if (dhCommentPanelVisible) { dhPanelShowingSource = @"dhCommentPanelVisible"; return YES; }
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
    id vc = DHCurrentPlayInteractionVC(interactionView);
    if (!vc || ![vc isKindOfClass:[UIViewController class]]) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：找不到当前播放页控制器", DHAwemeID(aweme)];
        return NO;
    }
    UIView *root = [(UIViewController *)vc view];
    if (!root) {
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：播放页无 view", DHAwemeID(aweme)];
        return NO;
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
    // Second try: any right-column UIControl whose tap action mentions comment.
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
    // Third try: position — the second action button down the right
    // rail, skipping the author avatar at the top.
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
    for (UIView *cand in cands) {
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
    }
    dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=模拟点击失败：右栏未找到评论按钮", DHAwemeID(aweme)];
    return NO;
}

// Returns YES only if the action was actually dispatched. A failure
// (nil viewModel / nil aweme) returns NO so the caller does not
// occupy the long-press dedupe window and records the cause.
static BOOL DHPerformGestureAction(NSString *action, CGPoint point, UIView *interactionView, id sourceObj) {
    if ([action isEqualToString:@"default"]) return NO;
    id aweme = DHCurrentAwemeFromSource(sourceObj, interactionView);
    id interactor = dhInteractor;
    if (interactor) {
        id interactorModel = DHValueForKeySafe(interactor, @"model");
        if (interactorModel && aweme && interactorModel != aweme) interactor = nil;
    }
    if ([action isEqualToString:@"comment"]) {
        // v1.14 (3): simulate tapping the CURRENT playing page's
        // right-rail comment button (DHOpenCommentBySimulatedTap) —
        // the same idea as v1.8's share opener. The button belongs
        // to the current video's page, so the panel can only show
        // the current video's comments. performCommentAction on the
        // interaction VC is ONLY the fallback when no button is
        // found. showCommentPanelWithParams: (which takes no aweme)
        // and the interactor path are gone — both could open a
        // reused controller's stale comments.
        if (DHOpenCommentBySimulatedTap(interactionView, aweme)) return YES;
        id vc = DHInteractionVCFromObject(sourceObj);
        if (!vc) vc = DHCurrentPlayInteractionVC(interactionView);
        NSString *aid = DHAwemeID(aweme);
        if (vc && [vc respondsToSelector:@selector(performCommentAction)]) {
            @try {
                [vc performCommentAction];
                dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=performCommentAction（模拟点击未命中，当前播放页VC）", aid];
                return YES;
            } @catch (NSException *e) {}
        }
        dhCommentOpenProbe = [NSString stringWithFormat:@"打开评论 awemeId=%@ 方式=全部失败", aid];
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

@implementation DHSettingsViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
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
    DHMatchWindowAppearanceForVC(self);
    self.tableView.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(dhDone)];
    // v1.4 (B): header card — icon + plugin name + version + summary.
    // Grouped table, system colours only, adapts to light/dark.
    CGFloat w = [UIScreen mainScreen].bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 108)];
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16, 12, w - 32, 84)];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.masksToBounds = YES;
    UIImageView *iconView = [[UIImageView alloc] initWithFrame:CGRectMake(14, 14, 56, 56)];
    iconView.backgroundColor = [UIColor systemBlueColor];
    iconView.layer.cornerRadius = 14;
    iconView.clipsToBounds = YES;
    iconView.contentMode = UIViewContentModeCenter;
    UIImage *icon = [UIImage systemImageNamed:@"slider.horizontal.3"];
    if (icon) {
        iconView.image = icon;
        iconView.tintColor = [UIColor whiteColor];
    }
    [card addSubview:iconView];
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(82, 14, w - 32 - 82 - 14, 26)];
    name.text = @"DouyinHelper";
    name.font = [UIFont boldSystemFontOfSize:21];
    name.textColor = [UIColor labelColor];
    [card addSubview:name];
    UILabel *ver = [[UILabel alloc] initWithFrame:CGRectMake(82, 42, w - 32 - 82 - 14, 18)];
    ver.text = @"抖音助手 · v1.14";
    ver.font = [UIFont systemFontOfSize:13];
    ver.textColor = [UIColor secondaryLabelColor];
    [card addSubview:ver];
    UILabel *sum = [[UILabel alloc] initWithFrame:CGRectMake(82, 60, w - 32 - 82 - 14, 18)];
    sum.text = @"评论排序 · 分享去建群 · 四区手势 · 无水印保存";
    sum.font = [UIFont systemFontOfSize:13];
    sum.textColor = [UIColor secondaryLabelColor];
    [card addSubview:sum];
    [header addSubview:card];
    self.tableView.tableHeaderView = header;
}

- (void)dhDone {
    // v1.3: pushed from the Settings top row -> pop; modal fallback -> dismiss.
    if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 2;
    if (section == 1) return 1;
    if (section == 2) return 8;
    if (section == 3) return 4;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"评论排序";
    if (section == 1) return @"分享";
    if (section == 2) return @"四区手势（双击 / 长按）";
    if (section == 3) return @"保存（无水印）";
    return @"其他";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开启后，评论面板顶部会出现排序图标；选中的排序会一直保持，直到下次手动切换。";
    if (section == 1) return @"多选联系人时，底部只留“分别发送”，并拉宽到整行。";
    if (section == 2) return @"在播放页双击 / 长按屏幕的四个区域，可分别指定操作；选“默认”时保持抖音原生行为。";
    if (section == 3) return @"图文用手势“强行下载视频”保存全部原图、“保存当前图片”只存当前这张；评论图片/表情在长按菜单里保存；聊天表情在预览页按钮或长按菜单里保存。";
    return @"命中已配置的手势动作并执行时震动一次；默认动作不震动。";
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
    cell.imageView.tintColor = [UIColor systemBlueColor];
    if (indexPath.section == 0 && indexPath.row == 0) {
        cell.textLabel.text = @"评论排序";
        cell.detailTextLabel.text = @"开启后评论顶部出现排序图标";
        cell.imageView.image = [UIImage systemImageNamed:@"arrow.up.arrow.down"];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = DHCommentSortEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(commentSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 0 && indexPath.row == 1) {
        cell.textLabel.text = @"当前排序";
        cell.detailTextLabel.text = DHSortModeDisplayName(DHSortMode());
        cell.imageView.image = [UIImage systemImageNamed:@"line.3.horizontal.decrease.circle"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 1) {
        cell.textLabel.text = @"隐藏“建群并发送”";
        cell.detailTextLabel.text = @"多选时只留“分别发送”，拉宽到整行";
        cell.imageView.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = DHShareHideEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(shareSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 3) {
        // v1.5: watermark-free saves, all in this section.
        NSArray *titles = @[@"图文保存全部图片", @"评论图片保存", @"评论表情保存", @"聊天表情保存"];
        NSArray *details = @[@"手势“强行下载视频”时，图文存全部原图",
                             @"评论长按菜单保存原图",
                             @"评论长按菜单保存表情包",
                             @"聊天长按菜单 / 表情预览页保存"];
        NSArray *icons = @[@"photo.stack", @"photo", @"face.smiling", @"arrow.down.circle"];
        NSArray *tags = @[@101, @102, @103, @104];
        cell.textLabel.text = titles[indexPath.row];
        cell.detailTextLabel.text = details[indexPath.row];
        cell.imageView.image = [UIImage systemImageNamed:icons[indexPath.row]];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.tag = [tags[indexPath.row] integerValue];
        if (indexPath.row == 0) sw.on = DHSaveAlbumEnabled();
        else if (indexPath.row == 1) sw.on = DHSaveCommentImageEnabled();
        else if (indexPath.row == 2) sw.on = DHSaveCommentStickerEnabled();
        else sw.on = DHSaveChatStickerEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(saveSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 4) {
        cell.textLabel.text = @"手势震动";
        cell.detailTextLabel.text = @"执行已配置的手势动作时震动一次";
        cell.imageView.image = [UIImage systemImageNamed:@"waveform"];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.tag = 105;
        sw.on = DHGestureHapticsEnabled();
        [sw addTarget:DHSortHelperShared() action:@selector(saveSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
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

- (void)dhPickSortMode {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"评论排序"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *modes = @[kDHSortModeLikes, kDHSortModeImage, kDHSortModeEmoji, kDHSortModeVoice, kDHSortModeDefault];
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
    if (indexPath.section == 0 && indexPath.row == 1) {
        [self dhPickSortMode];
    } else if (indexPath.section == 2) {
        [self dhPickGestureForZone:(indexPath.row / 2 + 1) isLongPress:(indexPath.row % 2) == 1];
    }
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
    DHSettingsViewController *vc = [[DHSettingsViewController alloc] init];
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
    DHSettingsViewController *vc = [[DHSettingsViewController alloc] init];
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
    dhCommentPanelAppearedAt = [[NSDate date] timeIntervalSince1970];
    DHRecordCommentPanelOpenedProbe();
}
- (void)viewWillDisappear:(BOOL)arg1 {
    dhCommentPanelVisible = NO;
    dhCommentPanelClosedAt = [[NSDate date] timeIntervalSince1970];
    dhCommentPanelAppearedAt = 0;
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
    if (dhInnerVC) DHInstallSortButton(dhInnerVC);
    DHRepositionSortButton();
}
%end

%hook AWEBaseListViewModel
- (void)replaceBySectionViewModels:(NSArray *)arg1 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
// v1.1: the real data flow may go through the sync variants or the
// plain setter instead of replaceBySectionViewModels: (see
// DIAGNOSIS_v1.md §2 root cause 4). All three are confirmed in
// AWEBaseListViewModel.h. dhApplyingSort guards re-entry.
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
    %orig;
    if (!dhApplyingSort) DHApplySortToViewModel(self);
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
    if (!dhApplyingSort) DHApplySortToViewModel(self);
}
- (void)replaceBySectionViewModels:(NSArray *)arg1 sync:(BOOL)arg2 {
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
}
- (void)viewDidLayoutSubviews {
    %orig;
    dhSharePanelLayoutCount++;
    DHApplyShareButtonsFrom(self, @"面板布局");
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
    BOOL hasSticker = NO, hasImage = NO, hasLive = NO, hasEmoji = NO;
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
        // v1.6 fix: isContainLivePhoto is not declared anywhere
        // visible to the compiler (same undeclared-selector error
        // class as selectdComment above, hidden only because the
        // compiler stopped at the 20-error limit). Read it via KVC.
        if (!hasLive) {
            id liveFlag = DHValueForKeySafe(comment, @"isContainLivePhoto");
            if (liveFlag && [liveFlag boolValue]) hasLive = YES;
        }
    }
    BOOL show = hasSticker || hasImage || hasLive || hasEmoji;
    if (comment) dhLastStickerComment = comment;  // v1.11: sticker save Path 0 reads the model from here.
    dhCommentShowProbe = [NSString stringWithFormat:@"elementShouldShow 原生NO → %@（表情=%@ 图片=%@ 实况=%@ 装饰表情=%@）",
        show ? @"放宽YES" : @"仍NO", hasSticker ? @"有" : @"无", hasImage ? @"有" : @"无", hasLive ? @"有" : @"无", hasEmoji ? @"有" : @"无"];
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

// v1.10: native long-press speed lives only in a small central
// rectangle (middle 30% wide, middle 20% high). Douyin's own
// speed hot area is a big U-shape around the edges
// (AWEFeedLongPressSpeedUHotAreaGeometryProvider), so a
// configured long-press almost always lost to native speed.
static BOOL DHPointInSpeedRect(CGPoint point, CGSize size) {
    if (size.width <= 0 || size.height <= 0) return NO;
    return point.x >= size.width * 0.35 && point.x <= size.width * 0.65 &&
           point.y >= size.height * 0.40 && point.y <= size.height * 0.60;
}

%hook AWEPlayInteractionSpeedController
- (void)handleLongPressFastSpeedStart:(CGPoint)arg1 {
    dhSpeedHookCount++;
    UIView *rootView = DHTopViewController().view;
    if (!rootView) rootView = DHKeyWindow();
    if (rootView) {
        if (DHPointInSpeedRect(arg1, rootView.bounds.size)) {
            dhSpeedRectProbe = [NSString stringWithFormat:@"长按 (%.0f,%.0f) 在中央倍速区内 → 原生倍速", arg1.x, arg1.y];
            DHRecordGestureEvent(@"长按 中央倍速区内 → 原生倍速");
            %orig;
            return;
        }
        dhSpeedRectProbe = [NSString stringWithFormat:@"长按 (%.0f,%.0f) 在中央倍速区外 → 按四区配置", arg1.x, arg1.y];
        // v1.6: arg1 is passed through as rootView coordinates (v1.4
        // behaviour). Its true coordinate space is still unverified —
        // if long-press zones land in the wrong quadrant on device,
        // this is the first suspect (the probe above records the
        // raw point, so it can be checked).
        if (DHHandleGestureAtPoint(rootView, arg1, YES, self)) return;
        // Outside the rect and not handled (default action or a
        // blocked point): do NOT start native speed. The long-press
        // menu still arrives via showDislikeOnVideo: for default
        // zones; a custom action already ran above.
        DHRecordGestureEvent([NSString stringWithFormat:@"长按 (%.0f,%.0f) 区外未启动倍速（默认/被拦）", arg1.x, arg1.y]);
        return;
    }
    %orig;
}
- (void)handleLongPressFastSpeedEnd:(CGPoint)arg1 {
    // Native stop always runs, so speed started inside the rect is
    // reliably stopped on finger lift (a no-op when never started).
    DHRecordGestureEvent(@"长按结束（倍速停止）");
    %orig;
}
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
            if (DHPointInSpeedRect(p, rootView.bounds.size)) {
                // Inside the central speed rect: pure native
                // behaviour (speed already started in Start) — do
                // not run a custom action on top of it.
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

// ================= constructor (must be last: %init references the
// hook symbols generated from the %hook blocks above) =================
%ctor {
    %init;
    dhStartupTime = [[NSDate date] timeIntervalSince1970];
    NSLog(@"[DouyinHelper] loaded v1.14");
    DHLogHookClasses(@"load");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DHInstallDiagButton();
    });
    // NOTE: Logos forbids a second %init of the same group (compile
    // error "re-%init"), so there is no late re-%init here. Classes
    // whose framework loads after the tweak are covered instead by
    // the UIViewController viewDidAppear fallback hook above, which
    // dispatches by runtime class name.
}
