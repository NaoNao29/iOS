# DouyinHelper v1.7-19 CHECK

- Patch: `~/workspace/user/files/DouyinHelper-v1.7-19.patch` (429 行), base
blob `519751f` = v1.7-18 目标 blob, target `8a6dc51`; control base
`3319d75` -> `3de0c26`.
- Uploads: `Tweak-276f09d2.xm` (20,003 行), `control-f84f2c03.bin`
(内容就是纯文本 control, Version 1.719.0).
- `git apply --check` 通过; apply 到本地 v1.7-18 的结果与上传的
Tweak-276f09d2.xm **逐字节一致**; control 与上传文件逐字节一致。
- 版本: `DH_PLUGIN_VERSION @"1.7-19"` (显示 v1.7-19); 无 `@"1.7-18"` 残留
(剩余 2 处 "1.7-18" 全是注释)。
- 保留项: `@interface AWELeftSideBarEntranceView: UIView @end` 在 18168 行;
DHIconTile 未加回 (仅 v1.67 注释 1 处); 两处 v1.70 构建修复都在
(1680 行 `static UIView *dhSortPanelMask`, 16583 行 `||` 加括号版)。
- 无新增 %hook / %group (91 / 8, 与 v1.7-18 相同), 纯 ObjC/UIKit 代码,
不用对 AwemeCore 查二进制签名。
- 新增 static 函数都有调用者 (见 verify/v1719_full.py, 50/50 全过):
接口解析链 DHParseAPIPrefix / DHParseAPIShowQualityEnabled / DHAPIStr /
DHAPIStrList / DHAPISaveVideoURL / DHAPISaveImageURLs / DHAPIHandleData /
DHAPISave / DHSaveMusicURL; 探查链 DHAdSkipProbeReport /
DHAdProbeNameHit / DHAdProbeValue / DHAdProbeProps / DHAdProbeMethods /
DHAdProbeCollectVCs / DHAdProbeCollectSliders。
- 本地 logos 预处理 exit 0。
- 开工时没有被安全检查拦下。

## v1.7-19 改动

1. **接口解析保存媒体 (DYYY README 格式)**:
- `DHParseAPIPrefix()` 读 `DouyinHelperParseAPI` (去空白, 空则 nil);
`DHParseAPIShowQualityEnabled()` 读 `DouyinHelperParseAPIShowQuality`
(默认关)。
- GET `<prefix><percent-encoded 分享链接>`; JSON `{code: 0|200, data:{
video_list:[{url,level}], videos:[], video_url/video/url, cover/pics,
music/music_url, images:[]/img:[]}}`。
- 不开清晰选项: 直接存最好 (第一个) 清晰度; 开了: 弹出玻璃选项面板
(DHGlassOptionPanelViewController), 可选各清晰度 / 图片 / 封面 / 音乐。
- 音乐走 `DHSaveMusicURL` (从 DHSaveMusic 里抽出来的新函数, 也被
接口链调用)。
- 长按作品菜单新增 "接口保存" (kind 7706 / 5); `DHFeedSaveRun` kind 5
-> DHAPISave; 面板入口 gate 加了 `!DHParseAPIPrefix()`。
- 设置: 媒体保存页 4 -> 5 组, 新第 3 组 "接口解析": 导航行
"接口解析保存媒体" (显示已填前缀或 "不填关闭"), 开关
"接口显示清晰选项" (tag 284 -> `DouyinHelperParseAPIShowQuality`)。
点导航行弹 UIAlertController 填地址, 校验 http(s):// 前缀, 保存到
`DouyinHelperParseAPI` (空则删除), DHPrefCacheReset + reloadData。
- 诊断: 每次接口调用都经 DHMediaSaveRecord 记结果 (解析摘要 / 错误码)。
2. **插播广告探查 (只读诊断, v1.7-19)**:
- 诊断报告新增 "" 一节 (try/catch 包着,
`DHAdSkipProbeReport()` 前向声明在 DHDiagnosisReport 之前)。
- 读当前作品的 chapter/keypoint/node 类字段 (chapterList/chapterInfo/
keyPointList/videoChapterList 各最多 8 个, 每个最多 24 个属性)、播放
VC 的方法/字段、player 对象的 seek/currentTime 类方法、进度条
slider 的节点字段和小节点 (宽 < 12 的子视图)。
- 只读: 不改播放, 不 seek; 为后续做跳过提供真实字段名。

## Push/Build

(推送后补)
