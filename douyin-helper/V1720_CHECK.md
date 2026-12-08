# DouyinHelper v1.7-20 CHECK

- Patch: `~/workspace/user/files/DouyinHelper-v1.7-20.patch` (142 行), base
blob `8a6dc51` = v1.7-19 目标 blob, target `6733729`; control base
`3de0c26` -> `acfd43d`.
- Uploads: `Tweak-0dfb857f.xm` (20,042 行), `control-742f51e2.bin`
(内容就是纯文本 control, Version 1.720.0).
- `git apply --check` 通过; apply 到本地 v1.7-19 的结果与上传的
Tweak-0dfb857f.xm **逐字节一致**; control 与上传文件逐字节一致。
- 版本: `DH_PLUGIN_VERSION @"1.7-20"` (显示 v1.7-20); 无 `@"1.7-19"` 残留。
- 保留项: `@interface AWELeftSideBarEntranceView: UIView @end` 在 18177 行;
DHIconTile 未加回 (仅 v1.67 注释 1 处); 两处 v1.70 构建修复都在
(1680 行 `static UIView *dhSortPanelMask`, 16592 行 `||` 加括号版)。
- 无新增 %hook / %group (91 / 8, 与 v1.7-19 相同), 纯 ObjC/UIKit 代码,
不用对 AwemeCore 查二进制签名。
- 新增 static 函数都有调用者 (见 verify/v1720_full.py, 36/36 全过):
`DHAdProbeOnCentre` (被 DHAdProbeCollectVCs 调)、`DHAdSkipProbeBuild`
(被 DHAdSkipProbeTick 和 DHAdSkipProbeReport 调)、`DHAdSkipProbeTick`
(被 DHBarTickTimerEnsure 的 2 s tick 调)。`DHAdSkipProbeReport` 前向声明
(2315 行) 与唯一定义 (19842 行) 一致; `dhInteractor` 仍在 13 处使用,
旧 report 体改走 VC 收集后无无用静态变量。
- 引用核对: `DHAPISave(id, NSString *)` (9137 行定义, 与手势调用
`DHAPISave(a, @"手势·接口保存")` 签名一致)、`DHParseAPIPrefix`
(2056 行)、`DHShowToast` (前向声明 887 行 + 定义 3050 行)、
`DHCurrentAwemeFromSource` (前向声明 952 行 + 定义 12271 行)、
`DHValueForAwemeModel` (前向声明 1097 行)、`DHKeyWindow`
(前向声明 885 行 + 定义 2558 行) 都在 v1.7-19 里已存在。
- 本地 logos 预处理 exit 0。
- 开工时没有被安全检查拦下。

## v1.7-20 改动

1. **四区手势新增「接口保存」动作 (apisave)**:
- `DHAllActions` 列表加 `@\"apisave\"`; `DHActionDisplayName` 加
`@\"apisave\": @\"接口保存\"` —— 手势配置页里能选到。
- `DHPerformGestureAction` 处理 `apisave`: 没填解析接口时弹 toast
「还没填写解析接口（设置 → 媒体保存 → 接口解析）」并返回 YES;
有则取当前作品调 `DHAPISave(a, @\"手势·接口保存\")`, 返回 YES; 取不到
作品返回 NO (与 download/saveimage 的处理一致)。
2. **插播广告探查改成只探屏中央的视频 + 缓存**:
- 新增 `DHAdProbeOnCentre`: 只有 view 覆盖屏幕中心点的 VC 才算;
预加载的邻视频、盖在上面的页面不再被探。
- `DHAdProbeCollectVCs`: 深度上限 14 -> 18; 匹配类名加
`PlayInteraction`; 准入条件改成 `DHAdProbeOnCentre(vc)`。
- `DHAdSkipProbeReport` 拆成 `DHAdSkipProbeBuild` (实做) +
`DHAdSkipProbeReport` (先现场建, 建不出就回上次缓存, 再没有才提示
「还没记录到视频（在首页停在带插播节点的视频上 3 秒，再打开诊断）」)。
作品不再从 `dhInteractor.model` 取, 改从收集到的 VC 里
`DHValueForAwemeModel` 逐个取; 命中行加记录时间戳
(`作品 %@（%@）记录于 %@`)。
- 新增 `DHAdSkipProbeTick`: 2 s feed tick 里跑, 只有屏上视频的
awemeId 变了才重建缓存 (`dhAdProbeCache` / `dhAdProbeCacheId`),
`DHBarTickTimerEnsure` 里 `DHGapTick()` 之后调。
3. 回归: v1.7-19 (接口解析保存媒体、插播广告探查)、v1.7-18 (清灰底
登记表配对、DHGapPoke 合并)、v1.7-17、v1.7-16、v1.7-15、v1.7-14、
v1.7-12、v1.7-11、v1.7-10、v1.79、v1.78、v1.77、v1.76、v1.75 不受影响;
v1.59 长按倍速真机测试仍待用户做。

## 测试清单

- 手势页把某个区配成「接口保存」: 没填接口时触发应弹 toast 提示去填;
填好接口后触发应走接口保存 (与长按菜单「接口保存」同一链路)。
- 带插播节点的视频: 在首页停 3 秒再开诊断, 「」一节
应是当前视频的记录 (带记录时间); 滑到下一条再开诊断, 应换成新视频
的记录, 不是上一条的缓存; 预加载的邻视频不应出现在探查结果里。
