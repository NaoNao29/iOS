# DouyinHelper v1.7-22 核对记录

- 版本：`DH_PLUGIN_VERSION @"1.7-22"`（显示 v1.7-22），control 1.722.0。
- 上传文件：`~/workspace/user/files/DouyinHelper-v1.7-22.patch`（226 行）、
`~/workspace/user/files/Tweak-09c1f227.xm`（20,207 行）、
`~/workspace/user/files/control-c08705f9.bin`（内容即纯文本 control 1.722.0，
`.bin` 只是手机上传改的后缀）。
- Patch base：`c62831a`，即 v1.7-21 的目标 blob；本地备份
`Tweak.xm.v1721.bak` 的 hash 以 `c62831a` 开头，base 确认。
- `git apply --check` 通过；apply 到本地 v1.7-21 的结果与用户上传的
`Tweak-09c1f227.xm` **逐字节一致**；control 与 `control-c08705f9.bin`
内容一致。
- 无 `@"1.7-21"` 残留（剩余 "1.7-21" 命中全是注释）。

## 保留项

- `@interface AWELeftSideBarEntranceView: UIView @end` 保留在 18224 行。
- DHIconTile 未加回（仅 v1.67 注释，1 处）。
- 两处 v1.70 构建修复都在：1680 行 `static UIView *dhSortPanelMask`，
16639 行 `||` 加括号版。
- 无新增 %hook / %group（91 / 8，与 v1.7-21 相同），纯 ObjC/UIKit +
runtime 代码，不用对 AwemeCore 查二进制签名。
`#import <objc/runtime.h>`（第 7 行）、`#import <objc/message.h>`（第 10 行）已存在，
`class_getInstanceMethod` / `method_getArgumentType` / `objc_msgSend` 可用。
- `static __weak` 全局变量有先例（1301、1302、1345、1347、1348 行），
`dhAdSkipPlayer` 的写法与之一致。

## v1.7-22 新增：跳过视频内广告章节（默认关）

- 偏好读取：`DHAdSkipEnabled`（`DouyinHelperAdSkip`，默认 NO）、
`DHAdSkipDefaultKeywords`（默认「广告 推广 赞助 恰饭 植入 安利 口播 软广
商务合作 品牌合作」）、`DHAdSkipKeywords`（读
`DouyinHelperAdSkipKeywords`，按空格/逗号/顿号/分号/换行切分）。
- 全局量：`dhAdSkipTimer` / `dhAdSkipPlayer`（弱引用）/ `dhAdSkipDone`
（已跳过集合）/ `dhAdSkipCount` / `dhAdSkipProbe`，都在 2329–2333 行附近。
- 设置入口：设置页新增「插播广告」组（`DHRows(7, @[@11, @12])`）；
row 11 开关「跳过插播广告」（tag 285，`case 285` → `DouyinHelperAdSkip`），
row 12 导航行「广告章节关键词」；点 row 12 弹
`dhPickAdSkipKeywords` 输入框（保存写 `DouyinHelperAdSkipKeywords`，
空则删除恢复默认，`DHPrefCacheReset` + reloadData）。
`didSelectRowAtIndexPath` section 7 row 12 → `dhPickAdSkipKeywords`，已核对。
- 诊断：`DHDiagnosisReport` 新增「」一行（开/关、关键词、
已跳次数、最近一次），计数器 `dhAdSkipCount`。
- 跳过链路（`DHAdSkipTick`，0.7 s 定时器 `DHAdSkipTimerEnsure`，
由 `DHBarFeedVisibilityChanged(feedVisible)` 触发创建）：
`DHAdSkipFindPlayer`（先复用 `dhAdSkipPlayer`，需 `DHAdProbeOnCentre`；
否则 `DHAdProbeCollectVCs` 找同时响应 `seekToTime:completion:` 与
`currentPlaybackTime` 的 VC）→ `DHAdSkipAwemeNear`（player 及其父/子 VC
逐个 `DHValueForAwemeModel`）→ `DHAdProbeSafeGet(aweme, @"chapterList")`
（v1.7-21 安全读）→ 章节 `desc` 含关键词 → `timestamp`/`endTime`
（无 endTime 则取下一章 timestamp）→ 当前时间在 `[start, end-0.5)` 内
且本段没跳过（`dhAdSkipDone` key `awemeId#start`）→ 按 seek 参数类型
（`method_getArgumentType(m, 2)`，`d` double / `f` float）调
`seekToTime:completion:` 跳到 end，计数 +1，记 `dhAdSkipProbe`，
`DHShowToast(@"已跳过插播：%@")`。每段每视频只跳一次，拖回去还能看。
数据依据（patch 注释）：`aweme.chapterList` = AWEChapterInfo
{desc, timestamp(ms), endTime}；屏中央 AWEDPlayerViewController_Merge 有
`currentPlaybackTime`（double s）与 `seekToTime:completion:`。
- 新 static 函数都有调用者：`DHAdSkipEnabled`（4 处）、
`DHAdSkipDefaultKeywords`（3 处）、`DHAdSkipKeywords`（4 处）、
`DHAdSkipFindPlayer`（2 处）、`DHAdSkipAwemeNear`（2 处）、
`DHAdSkipNumber`（5 处）、`DHAdSkipTick`（2 处）、
`DHAdSkipTimerEnsure`（3 处：定义 + `DHBarFeedVisibilityChanged` 调用 +
主线程 dispatch 内递归调用）、`dhPickAdSkipKeywords`（2 处）。
- 引用核对：`DHAdProbeOnCentre`、`DHAdProbeCollectVCs`、
`DHValueForAwemeModel`、`DHValueForKeySafe`、`DHAdProbeSafeGet`、
`DHShowToast`、`DHKeyWindow`、`DHBarTickTimerEnsure` /
`DHBarTickTimerStop`、`DHSettingsSwitchCell` / `DHSettingsNavCell` /
`DHRows`、`DHPrefObject` / `DHPrefBool` / `DHDefaults` /
`DHPrefCacheReset` 均已在 v1.7-21 文件里存在。
- 本地 logos 预处理 exit 0；核对脚本 `verify/v1722_full.py` 全过。

## Push / Build

（推送后补）
