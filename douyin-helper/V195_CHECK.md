# DouyinHelper v1.9-5 — 核对记录

- 上传：2026-12-09 11:17，用户自己写的 patch
  - `~/workspace/user/files/DouyinHelper-v1.9-5.patch`（658 行，43KB）
  - `~/workspace/user/files/Tweak-3d7392d8.xm`（19,348 行）
  - `~/workspace/user/files/control-2f808a9f.bin`（内容即纯文本 control）
  - `~/workspace/user/files/Makefile.bin`（内容即纯文本 Makefile）
- 本地基线：v1.7-23（Tweak.xm 19,076 行，commit 56ed0e78，构建 #196）
- 版本跳号：1.7-23 → **1.9-5**（control 1.905.0），patch 里有处注释写 v1.7-24，
  中间可能有未交付的版本或用户重新编了号；按用户文件里的 1.9-5 / 1.905.0 用，不纠正。

## Patch 核对

- Patch base `e4177e3` = v1.7-23 的目标 blob；`git apply --check` 通过。
- Apply 结果：Tweak.xm / control / Makefile 三个文件与上传文件**逐字节一致**
  （Makefile 唯一差别是 `DouyinHelper_FRAMEWORKS` 里加了 `PhotosUI`）。
- 目标 blob：Tweak.xm `d76d5ec`，control `a285256`，Makefile `d127d94`。
- 版本：`DH_PLUGIN_VERSION @"1.9-5"`（441 行），无 `@"1.7-23"` 版本行残留；
  control `Version: 1.905.0`。净增 272 行（19,076 → 19,348）。

## 保留项

- `@interface AWELeftSideBarEntranceView : UIView @end` 保留（17499 行，+2 行是本次补的声明）。
- DHIconTile 未加回（仅 v1.67 注释 1 处）。
- 两处 v1.70 构建修复都在（`static UIView *dhSortPanelMask`；`||` 加括号版水印条件）。
- 回归符号都在：v1.7-22 跳过插播广告（DHAdSkipEnabled / DHAdSkipTick /
  DHAdSkipTimerEnsure / DHAdSkipTimes）、v1.7-19 接口解析保存（DHParseAPIPrefix /
  DHAPISave）、v1.36 已读拦截（TIMX runTaskWithTaskId:）。

## v1.9-5 构建修复（本地加的改动，用户 patch 里没有）

用户 patch 有两处“先用后声明”，不补会编不过（现代 Clang 下未声明标识符是错误，
本地 logos 预处理不做类型检查所以看不出来）：

1. `DHHotBarTransparentEnabled()` 在诊断 `DHDiagnosisReport`（约 1619 行）里被调用，
   定义在约 10145 行，且无前向声明 → 在 v1.62 前向声明块（`DHCollectionBarTransparentEnabled`
   旁）加了 `static BOOL DHHotBarTransparentEnabled(void);`。这行没出问题。
2. `dhBarHotProbe` 在诊断（约 1619 行）里被读，定义（`= nil`）在约 10154 行，
   且无前向声明。**第一次尝试是错的**：在探针变量块加了 tentative 声明
   `static NSString *dhBarHotProbe;`，结果构建 #197（run 48220973204）失败，
   唯一报错：`Tweak.xm:10154:18: error: redefinition of 'dhBarHotProbe'`
   （前一个定义在 648 行）——因为 .xm 按 Objective-C++ 编译，C 的 tentative
   定义规则不适用，文件作用域的无初始化声明本身就是一个定义。
   **正确做法是把定义整个上移**：`static NSString *dhBarHotProbe = nil;`
   从 10154 行移到探针变量块（648 行，`dhBarGapProbeHot` 旁），原位置删除；
   其余内容一字未动。`verify/v195_full.py` 专门核对这两处声明在首次使用之前、
   且 `dhBarHotProbe` 只有一个定义。

## 改动摘要

### Makefile / 导入
- Makefile `DouyinHelper_FRAMEWORKS` 加 `PhotosUI`；Tweak.xm 加
  `#import <PhotosUI/PhotosUI.h>`（PHPicker 用）。

### 图标自定义（v1.7-24，DYYY 图标自定义）
- `DHIconSpecs` 7 项：未点赞 like_before.png / 已点赞 like_after.png /
  评论 comment.png / 未收藏 unfavorite.png / 已收藏 favorite.png /
  分享 share.png / 拍摄 tab_plus.png（DYYY 文件名）。
- 文件存 `Documents/DouyinHelper/Icons/`（`DHIconDir`/`DHIconPath`），
  NSCache + `dhIconMissing` 集合（已知不存在的文件不再重复读盘），
  `DHIconCacheReset` 清缓存；`DHIconImage(file, fit)` 按 fit 缩放后
  `UIImageRenderingModeAlwaysOriginal`。
- 设置入口：设置页第 9 页分出「缩放与大小」组（右侧栏缩放度、昵称文案缩放）
  和「图标自定义」组（7 行，显示 已设置/默认）；点行弹 ActionSheet：
  从相册选择（PHPicker，单选图片）/ 恢复默认（删文件）/ 取消；
  `DHIconPickerDelegate`（PHPickerViewControllerDelegate）把选图存成 PNG，
  存好弹 toast「已设置，滑到下一个视频生效」。
- 替换机制：`%hook AWEFeedVideoButton -setImage:` 按 `imageNameString`
  映射（`DHIconFileForButtonName`，前缀 icon_home_like_after 等）；
  `%hook AWENormalModeTabBarGeneralPlusButton -setImage:forState:`，
  accessibilityLabel 为「拍摄」时换 tab_plus.png。
- 钩子签名核对（AwemeCore 方法表）：`AWEFeedVideoButton setImage:`
  `v24@0:8@16` 存在，`imageNameString` `@16@0:8` 存在；
  `AWECommentModel content` `@16@0:8` 存在。

### ⚠️ 待真机验证：拍摄图标那个 hook 可能不触发
- `AWENormalModeTabBarGeneralPlusButton` 自身方法表（12 个）里**没有**
  `setImage:forState:`，其父类 `AWENormalModeTabBarPlusButton`（113 个）
  和 `AWENormalModeTabBarButton`（36 个）的方法表里也没有；
  这一支真正改图标的方法是 `setImageForSpecialButtonState:`（v24@0:8@16，
  PlusButton 和 GeneralPlusButton 上都有）和 `refreshIconWithImage:` /
  `updateImage`。即使用户 patch 的 hook 能编过、运行时能装上，抖音本身
  很可能从不调这个按钮的 `setImage:forState:`，tab_plus.png 可能换不上。
  其余 6 个右侧栏图标走已核对的 `AWEFeedVideoButton setImage:`，不受影响。
  **没有擅自改用户的 hook**（改成 setImageForSpecialButtonState: 是另一套
  做法，且不知道它收到的参数是 UIImage 还是名字，盲换可能弄坏拍摄按钮），
  等用户真机验证后再定。

### 右侧栏 / 昵称文案分开缩放（v1.7-24）
- `DHGlobalScaleValue(BOOL right)`：右侧栏读 `DouyinHelperRightScale`，
  昵称文案读 `DouyinHelperNicknameScale`；旧共用键 `DouyinHelperGlobalScale`
  仍作兜底（没设分键的一侧继续继承旧值，现有设置不断档）。
- 设置页第 6 组：行 2「右侧栏缩放度」、行 4「昵称文案缩放」，
  `dhPickGlobalScale` 改成 `dhPickScaleRight:(BOOL)right`；
  首次给一侧单独存值时，旧共用值会先迁移给另一侧；旧调用处全部同步改了
  （无 `DHGlobalScaleValue()` 无参调用残留，无 `dhPickGlobalScale` 引用残留）。

### 上升热点条透明（v1.8-0）
- 新 `DHBarKindHot = 4`；`DHHotBarTransparentEnabled`（tag 286）；
  `DHAnyBarTransparentEnabled`；`DHBarSubtreeHasHotText`（文字前缀
  上升热点 / 热点· / 热点 ·）；`DHBarKindOfRow` 按类名
  （hotspot / hotsearch / trending，template identifier 含 hot / trending）
  或文字识别；兜底扫描、DHBarTextView、间隙配对（`dhBarGapProbeHot`）都接了。
- 设置入口：第 11 组行 7「上升热点背景透明」（tag 286），第 9 页「底部条」组
  加行 7；诊断标题改成「相关搜索/合集/上升热点背景透明」，加「上升热点最近」
  和「上升热点：开关=，识别=」两行。
- **注意：这个开关默认开**（nil 时返回 YES），与隐藏类开关默认关的站规不同，
  但相关搜索/合集透明开关同样默认开（v1.52 既定行为），按用户 patch 原样保留。

### 我的评论变色（v1.9-5，仅本机显示）
- 开关 tag 287 `DouyinHelperMyCommentColor`；评论设置页第 1 组加两行：
  行 1「我的评论变色」开关，行 2「评论颜色」点按在红/蓝之间切换
  （`DouyinHelperMyCommentColorName`，默认蓝）。
- 识别：`DHCacheMeUser` 记自己的 uid（`DouyinHelperMeUID`，userID/uid），
  `DHCommentIsMine` 先比 uid，无 uid 时比昵称（`DouyinHelperMeNick`）；
  `AWECommentModel content` 里 `DHMyCommentNote` 每个 model 只认一次
  （associated object 标记），把自己评论的正文（去 U+FFFC、trim 后）记进
  `dhMyCommentTexts`；`%hook UILabel setAttributedText:` 里 `DHMyCommentPaint`
  把命中文本整段染成前景色（红 1.0/0.25/0.33，蓝 0.25/0.56/1.0），
  长度上限 2000。
- 诊断加「我的评论变色：开/关 红/蓝，认出我的评论 N 条，已上色 N 次，
  我的uid=有/无（用昵称匹配）」。

## 检查结果

- 本地 logos 预处理 exit 0（19,378 行输出）。
- 新写 `douyin-helper/verify/v195_full.py`，**全部通过**（版本/control/Makefile、
  保留项、两处补声明在首次使用之前、hook/group/end 平衡 90/8/98、
  全部新增 static 函数都有调用者、7 个图标 spec 与行 5–11 对应、
  热开关/评论变色开关接线、回归符号）。
- 开工时没有被安全检查拦下。
- 新增 static 函数调用者核对：DHIconSpecs 6 处、DHIconPath 7 处、
  DHIconCacheReset 4 处、DHIconDir 2 处、DHIconImage 3 处、
  DHIconFileForButtonName 2 处、DHScaleKey/Raw/Display 5/5/4 处、
  DHHotBarTransparentEnabled 6 处、DHAnyBarTransparentEnabled 3 处、
  DHBarSubtreeHasHotText 3 处、DHMyCommentColorEnabled/Red 各 6 处、
  DHMyCommentUIColor 2 处、DHMyCommentKey 3 处、DHCommentIsMine 2 处、
  DHMyCommentNote/Paint 各 2 处、dhPickScaleRight: 3 处、dhPickIconAtIndex: 2 处。

## Push / Build

- Commit：`1acaa8d7b14af910a733719c6f7bcedab490f75a`（"DouyinHelper v1.9-5: custom icons, split scale, hot-bar transparency, my-comment color"），审批卡已点允许。
- 读回远程核对一致：`douyin-helper/Tweak.xm` blob `525a4421002494821d96d0674893bf2ccf14175f`（= 本地 `git hash-object`，含上面两行构建修复；patch 目标 `d76d5ec` 是用户原文件）；`douyin-helper/control` blob `a285256609e2069d03c6dfd0cb6856ac7d3aa938`（= patch 目标 `a285256`），Version 1.905.0；`douyin-helper/Makefile` blob `d127d94863b7e50118244480844010f5b26f89f7`（= patch 目标 `d127d94`），FRAMEWORKS 里有 PhotosUI。
- 本地：`~/workspace/douyin-helper/Tweak.xm` = v1.9-5（19,349 行 = 上传 19,348 + 1 行前向声明；`dhBarHotProbe` 定义上移净 0 行），备份 `Tweak.xm.v1723.bak` / `control.v1723.bak` / `Makefile.v1723.bak` 已留。
- 轮询脚本：`douyin-helper/verify/v195_poll_build.py`（沿用 v1723 的，HEAD_SHA 已换成 1acaa8d7；若 run 被取消会自动重跑最多 2 次）。

## 构建 #197 失败（run 48220973204，2026-12-09 03:27:08Z，仅 53 秒）

- Build 步骤失败（19 秒，编译错误），其余步骤成功。Job 日志原文唯一报错：
  `Tweak.xm:10154:18: error: redefinition of 'dhBarHotProbe'`，
  前一个定义在 648 行（`static NSString *dhBarHotProbe;`），`1 error generated.`。
- 原因：第一次构建修复用的 tentative 声明在 ObjC++ 下就是重定义（见上节）。
  已按上节改成定义上移，重跑全部核对（`verify/v195_full.py` 全过，logos exit 0），
  重新推送。

## 构建 #198（重新推送后，待填）
