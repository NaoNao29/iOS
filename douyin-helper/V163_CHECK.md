# V1.63 CHECK

## 来源
- 用户自己写的 patch：`~/workspace/user/files/0001-DouyinHelper-v1.63-sort-button-copies-neighbour-disc.patch`（2,727 行，From: NaoNao29，2026-12-06 10:51:24 +0000）
- 上传的已打补丁文件：`~/workspace/user/files/Tweak-22ee070e.xm`（16,575 行）、`~/workspace/user/files/DHFullscreen.xm`（1,141 行）
- Patch 统计：DHFullscreen.xm 5 行，Tweak.xm 1,053 行，control 2 行，新增 verify/v163_edit.py（230 行）+ verify/v163_edit2.py（583 行）；合计 1,434 增 / 439 删。

## 核对（构建前）
- Patch 基底与本地 v1.62 一致：Tweak.xm base index c9f9a8a == 本地 blob c9f9a8a5a059d82814660154629b3b8366902ff6；DHFullscreen.xm base e3f1029 == 本地 blob e3f1029eec4e47479dc6e839ebfe7b28ef30a3d6；control base da82c0a（v1.62）。
- `git apply --check` 通过；apply 后与上传的两个文件**逐字节一致**（cmp 无差异）。
- **脚本与 Tweak.xm 对不上，以 Tweak.xm 为准（v1.60/v1.62 同款问题）**：v163_edit.py + v163_edit2.py 顺序跑完（都输出 ok），DHFullscreen.xm 输出与上传文件逐字节一致；但 Tweak.xm 输出差 71 行——脚本漏删了：DHSaveAlbumEnabled（声明+定义+case 101）、DHAccentColorName 定义、DHEffectForTrait 及其注释块、v1.40/v1.41 排序按钮注释块；脚本漏加了：DHPrefCacheReset / DHPrefObject / DHPrefBool 前置声明、dhSortButtonLastStyle 改成 NSInteger = -1。入库用上传的 Tweak.xm；两个脚本按 patch 原样入库（未改）。
- **新增 %hook 块：0 个**（patch 里 `^+%hook` 0 行，`^-%hook` 0 行；上传与本地 %hook 计数同为 97）。双指是纯 UIKit 子类、排序按钮和设置重组都是内部 UI，不 hook 抖音类——**无新增 hook，无需签名核验**。
- 已删符号在上传 Tweak.xm 里 0 次：DHEffectForTrait、DHSettingsGroupViewController、DHCategoryStatusVideo/Media/Privacy、DHSaveAlbumEnabled、DHLogHookClasses。DHAccentColorName 剩 1 处，是注释里的旧说明（6957 行），函数定义已删、key DouyinHelperAccentColor 引用 0 次，无编译影响。
- 新符号在位：DHPrefObject 40、DHPrefBool 46、DHPrefCacheReset 35、DHPrefObjectShared 1、DHTwoFingerPress 7、DHBarKindOfRow 4、DHCollectionBarTransparentEnabled 8、DHSettingsMainLayout 6、DHSettingsRowAdoptNative 3、DHViewSitsOnDark 3、DHButtonDiscColor 2、dhTwoFingerOpenCount 2；tag 281（双指开关，key DouyinHelperTwoFingerSettings，默认开）在位。
- v1.62 保留项在位：DHBarKindOfRow 4、DHCollectionBarTransparentEnabled 8、DHDSpeed 2、setDataSource 6、TIMXMarkReadSendToServerManager 4。
- `@"1.62"` 残留 0 次；`@"1.63"` 1 次（版本行 1289）。NSLog 只剩 2 处（v1.1 注释 + 加载日志），DHInstallSortButton 里的 NSLog 已删。
- DHFullscreen.xm：`extern id DHPrefObjectShared(NSString *key);` + DHFullscreenOn 走 `DHPrefObjectShared(kDHFullscreenKey)`。
- `perl logos.pl Tweak.xm` exit 0（输出 16,603 行）。括号 {} 2501=2501、[] 4095=4095、() 10592/10593——±1 与 v1.62 基线一致（10502/10503），基线原有。

## 入库
- 备份：Tweak.xm.v162.bak、DHFullscreen.xm.v162.bak、control.v162.bak。
- control Version 1.62.0 → 1.63.0；DH_PLUGIN_VERSION @"1.63"。

## 推送与构建
- （推送后补写）
