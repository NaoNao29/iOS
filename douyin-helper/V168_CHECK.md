# v1.68 check notes

## 来源
- 用户上传 full patch：`~/workspace/user/files/DouyinHelper-v1.68-full.patch`（997 行，含
  `douyin-helper/Tweak.xm` base index c037e84 + `douyin-helper/control`）。
- 用户同时上传的完整文件：`~/workspace/user/files/Tweak-448bb25f.xm`（18,608 行）。
- 0003 patch（3/3 单独文件）用户已明确不用管，未采用；本地按 full patch 重做。

## 核对结论
- full patch `git apply --check` 通过，apply 到本地 v1.67（18,414 行）后得到
  18,608 行，**与上传的 Tweak-448bb25f.xm 逐字节一致**（diff 空，SHA-256
  `448bb25f53760612c598257f7b0ae35b22e647f664294a9f4a3e028a081880ed`）。
  即 full patch 就是 1/3+2/3+3/3 的合集，不存在 patch 之外的改动。
- control 由 patch 一并改为 1.68.0；`DH_PLUGIN_VERSION @"1.6-8"`（用户写法，
  显示 v1.6-8，不“修正”成 1.68）。
- `@interface AWELeftSideBarEntranceView : UIView @end` 保留在 17352 行（v1.66 构建修复）。
- DHIconTile 未加回，仅 2717 行注释说明它在 v1.67 被删。
- 无新增 %hook / %group（%hook 101 vs v1.67 的 100，多 1 是注释里
  "(%hook)" 字样；%group 9 不变）。
- 本地 logos 预处理 exit 0。

## v1.68 改动内容（相对 v1.67）
1. 评论排序 6 档：新增 时间分类（kDHSortModeTime，createTime 降序）；改名
   点赞数高的→热度分类、抖音默认→默认分类；新增 DHSortModeIcon 图标映射。
2. 排序面板（item 4）：删 v1.67 的 UIMenu（DHAttachSortMenu），换自绘液态玻璃弹层
   （160pt 宽，按钮下方居中，DHSortMenuTarget / DHDismissSortPanel /
   DHSortButtonOpenState，生长/收缩动画，打开时按钮下沉变强调色）。
3. 实况照片去水印（item 3）：删 v1.67 的点按拦截（DHShareLiveTapTarget /
   DHShareLiveInstall / DHSaveVideoAsLivePhotoNoWatermark），改运行时 patch：
   DHInstallShareLiveNoWatermark 枚举 Douyin 镜像里含 LivePhoto 且含
   DownloadConfig/SaveConfig/Watermark 的类，DHPatchLiveWatermarkSelector 把
   needClientWaterMark 等 BOOL 改返回 NO、watermarkConfig 返回 nil；
   AWECommentMediaDownloadConfigLivePhoto 跳过（已有 %hook）；评论/分享各走各的开关；
   安装点在 AWESharePanelViewController viewDidAppear（已有 hook）。
   二进制核对（dh_method_enc.py）：AWECommentMediaDownloadConfigLivePhoto 确有
   needClientWaterMark / needClientEndWaterMark（B16@0:8）与 watermarkConfig
   （@16@0:8），与代码的类型检查一致；其余类运行时动态枚举，只 patch 已存在的方法。
   诊断新增「实况照片去水印」行。
4. 发布行与条间隙（item 5）：DHTightenPublishBarGap / DHSchedulePublishBarGap，
   左信息块下移使与相关搜索/合集条的间隙为 6pt；调用点在 timestampLabel 相关 hook。
   诊断新增「相关搜索间隙」行。
5. 图片分类：实况图也算图片（livePhoto / livePhotoModel / commentLivePhoto /
   livePhotoList）。
6. 悬浮面板收紧（3/3）：头部 204→152、卡片 118→80、badge 64→44、字体缩小、
   搜索 46→36、底部 96→74、快捷行 70→54、行高 62→50、组头 4/10→2/8、
   sectionHeaderTopPadding=0、表边距 14pt、卡片圆角 34→30、卡片最大
   400×700→340×560、DHCardHost（液态玻璃卡片加子视图进 contentView）、
   DHFixedBoxSymbol（图标固定 24pt 方框对齐标题）、行详情数字去掉、
   浮动时不折叠大标题（prefersLargeTitles 关 + largeTitleDisplayMode Never +
   切栏不动画 + push 后 layoutIfNeeded）。
7. DHGlassBackgroundView 未变（sheen 代码两边一致）。
