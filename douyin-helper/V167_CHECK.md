# V167_CHECK.md — DouyinHelper v1.67 (显示 v1.6-7)

## 版本判定

- 用户 patch 是 v1.67（base = v1.66 第一次推送的 blob c867d0c）。
- 上传的 `Tweak-68a4bf78.xm`（18,419 行，版本行 `@"1.6-7"`）与 patch 在 c867d0c base 上的 apply 结果**逐字节一致（diff 0 行）**——这次没有像 v1.64 那样的额外代码。
- **但是**：patch base c867d0c 早于 v1.66 的构建修复 commit e020003f，所以上传文件**不含** `@interface AWELeftSideBarEntranceView : UIView @end` 那行。没有它构建会重蹈 v1.66 第一次构建的覆辙（运行 47660694834，4 处 `no matching function for call to 'DHApplyHomeLeftSide' / 'DHLeftSideIsHome'`）。已按任务要求把这行声明保留下来：本地安装文件 = 上传文件 + 7 行（4 行原注释 + 2 行 v1.67 说明 + 1 行 @interface），位于 `%hook AWELeftSideBarEntranceView` 之前（本地行 17238）。除此 7 行外与上传文件逐字节一致。
- 版本写法按用户定的：`DH_PLUGIN_VERSION @"1.6-7"`（显示 v1.6-7），control Version 1.67.0。`@"1.66"` 字面量残留 0 处。
- 用户授权：v1.67 开工又被安全检查拦下（patch 含可执行内容），用户 2026-12-07 00:15 明确“继续做 v1.67”，已授权。

## v1.67 内容（用户 patch 标题）

1. 悬浮 XUU 风格玻璃卡片面板：带头部、搜索、快捷行（`DHFloatingPanelController`、`DHSettingsIsFloating`、`kDHFloatingNavKey`、`DHSettingsSearchIndex`）。
2. 排序 UIMenu 液态玻璃（`DHAttachSortMenu`）。
3. 按归属隐藏黑块（`DHViewIsOwnedHUDCover` + `DHPlayInteractionVCClass`，owner = 该视频的 `AWEPlayInteractionViewController`）。
4. 首页左侧只隐藏图标（`DHApplyHomeLeftSide` 改写：mode 1 只藏图标+角标，按钮位置可点；mode 2 移除）。
5. 省市（`DHCityCodeMap` / `DHCityNameForCode`，发布时间/地区）。
6. 关于页版本号。
7. 分享实况照片去水印（`DHShareLivePhotoNoWatermarkEnabled`，开关 tag 283，默认开；`DHSaveVideoAsLivePhotoNoWatermark`；`DHShareLiveInstall` / `DHShareLiveTapTarget`）。

## 核验

- patch 在 c867d0c base 上 `git apply --check` 通过；在本地 v1.66 上直接 apply 失败（唯一冲突点 16217 行，正是 @interface 修复处），按任务要求走 base + 保留修复的路线合并。
- `verify/v167_floating.py`（503 行）从 patch 还原入库；脚本能跑（输出 ok）但只覆盖悬浮面板部分：脚本产物与上传文件差 752 行（缺版本行、分享实况照片、排序菜单、黑块、省市、关于页等）——以 Tweak.xm 为准，脚本原样入库（v1.60/v1.62/v1.63/v1.64/v1.66 同款问题）。
- 二进制核验：patch 里**没有任何新增 %hook**（`^+%hook` / `^+%group` / `^+%init` 均为 0）。唯一新增的 NSClassFromString 类是 `AWEPlayInteractionViewController`，经 dh_method_enc.py 核验存在（537 实例 + 3 类方法）。其余是纯 UIKit（玻璃卡片、UIMenu、动画）。
- 新符号全部有调用点（定义+调用 ≥2）：DHAttachSortMenu 2、DHCityCodeMap 4、DHCityNameForCode 2、DHPlayInteractionVCClass 2、DHSaveVideoAsLivePhotoNoWatermark 2、DHSettingsIsFloating 6、DHSettingsSearchIndex 3、DHShareLiveInstall 2、DHShareLivePhotoNoWatermarkEnabled 3、DHViewIsOwnedHUDCover 5、DHFloatingPanelController 4、DHShareLiveTapTarget 4。无重复 @interface/@implementation（DHFloatingPanelController、DHShareLiveTapTarget、DHSettingsMainViewController 各 1 处；DHSettingsMainViewController 的改动只是原声明加 `<UITextFieldDelegate>`）。
- `perl logos.pl Tweak.xm` exit 0（输出 18,454 行）。
- 括号：{} 2725=2725、[] 4725=4725、() 11429/11430（±1 与 v1.66 基线 11127/11128 一致，基线原有）。
- v1.66 保留项在位：DHApplyHomeLeftSide 5、DHLeftSideIsHome 4、@interface AWELeftSideBarEntranceView 1、DHBlockUpgradeAlertEnabled 7、DHGlassBackgroundView 3、DHTwoFingerPress 7、DHBarKindOfRow 4、DHDSpeed 2、setDataSource: 4、TIMXMarkReadSendToServerManager 4。
- 备份：Tweak.xm.v166.bak、control.v166.bak。

## 推送与构建

- 推送 commit `ee87a564544295e132b4f5c53a9920f6561bb4f3`（main），审批一次通过；路径 `--source-dir /home/hatch/workspace` + `douyin-helper/...`；推了 `douyin-helper/Tweak.xm`、`douyin-helper/control`、`douyin-helper/verify/v167_floating.py`。
- 读回校验：远端 `douyin-helper/Tweak.xm` blob SHA `3f9c30fdb214f333ac0fbe60484b9ddb917d8e29` 与本地 `git hash-object` 完全一致；远端 control blob SHA `d8751f75363ac7225c2b3b802d59b83d754dcb4f` 与本地一致，Version 1.67.0；v167_floating.py 本地 hash `1628c32ca13f9779a51a095f07069ed229dda918` 与 patch 标的 blob 前缀一致。
- **构建 #167 失败**：运行 47672211637（https://github.com/NaoNao29/iOS/actions/runs/47672211637），head_sha ee87a564，结论 failure；失败的是 Build 步骤（n=5），Collect dylib / Upload dylib 被跳过，**没有 artifact，不要发下载链接**。
- **日志未读到**：未认证 API 的 logs 端点返回 403；GitHub MCP 里没有 workflow run / job / log 工具；子 agent 无浏览器。需主 agent 用已登录浏览器会话读运行页 Build 步骤日志，把确切报错行告诉修复 agent（按 skill：先读日志、引用确切报错行再修，不要猜）。
- 本地已排除的：无新增 %hook；全部新 static 函数有调用点；无重复 @interface/@implementation；括号 {} [] 平衡、() ±1 与 v1.66 基线一致（基线原有，v1.66 构建成功）。失败原因未确定，等日志。

## v1.67 构建失败修复（同版本修构建，control 仍 1.67.0）

- **确切报错（主 agent 从运行页 Build 步骤日志逐字读到，唯一一个错）**：`Tweak.xm:2683:17: error: unused function 'DHIconTile' [-Werror,-Wunused-function]`。构建机带 -Werror，未使用的 static 函数直接当错误，make 失败 exit code 2。
- **核实**：`grep DHIconTile` 在本地文件里只有定义一处（2683 行），没有任何真实调用点（上一轮 agent 说的“定义+1 调用”不成立——调用点不存在）。按用户 v1.51 的规矩（删多余代码）把整个函数定义删掉（2682–2696 行，含注释行），原位留 3 行注释说明原因；没有编调用点、没有改成非 static、没有加 `__attribute__((unused))`、没有动构建配置。删后 `grep DHIconTile` 只剩注释里的 1 处提及。
- **其余不动**：v1.66 构建修复的 7 行（`@interface AWELeftSideBarEntranceView : UIView @end` + 注释，%hook 之前，现本地行 17226 附近）完整保留；v1.67 全部功能原样保留。与用户上传的 Tweak-68a4bf78.xm 的 diff 只有两处：①DHIconTile 删除（改成 3 行注释）；②保留的 7 行 @interface 修复。
- **复核**：`perl logos.pl Tweak.xm` exit 0；`@"1.66"` 字面量残留 0 处；保留项在位（DHApplyHomeLeftSide 5、DHLeftSideIsHome 4、@interface AWELeftSideBarEntranceView 1、DHBlockUpgradeAlertEnabled 7、DHGlassBackgroundView 3、DHTwoFingerPress 7、DHBarKindOfRow 4、DHDSpeed 2、setDataSource: 4、TIMXMarkReadSendToServerManager 4）；文件 18,414 行。
