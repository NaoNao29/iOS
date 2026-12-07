# DouyinHelper v1.77 检查记录

- 日期：2026-12-07 23:44 CST
- 来源：用户自己写的 patch（`~/workspace/user/files/DouyinHelper-v1.77.patch`，156 行）
- 上传文件：`Tweak-073a79d1.xm`（19,359 行）、`control-8046b6fd.bin`（内容为纯文本 control，Version 1.77.0；`.bin` 只是手机上传改的后缀）
- 基线：本地 v1.76（19,320 行，版本 `@"1.7-6"`，control 1.76.0，commit c8051f88，构建 #177）

## 核对结论

- Patch base `ebfbf3f` 正好是 v1.76 的目标 blob；`git apply --check` 通过。
- Apply 到本地 v1.76 的结果与用户上传的 `Tweak-073a79d1.xm` **逐字节一致**
  （SHA-256 `073a79d18bb57b04ebbefa24ef11a4cb2c305c9c4ad7c2ce95fba349ffa3ad62`）。
- control 与 `control-8046b6fd.bin` 内容一致（Version 1.77.0）。
- 版本：`DH_PLUGIN_VERSION @"1.7-7"`（显示 v1.7-6 → v1.7-7），无 `@"1.7-6"` 残留（7 处均为版本历史注释）。
- `@interface AWELeftSideBarEntranceView : UIView @end` 保留在 17912 行。
- DHIconTile 未加回（仅 2804 行 v1.67 注释，1 处）。
- 两处 v1.70 构建修复都在上传文件里（1678 行 `static UIView *dhSortPanelMask`，
  16326 行 `||` 加括号版），没有丢失，不用额外修。
- 无新增 %hook / %group（91 / 8，与 v1.76 相同），纯 ObjC/UIKit/Foundation 代码，
  不用对 AwemeCore 查二进制签名。
- 新增 static 函数都有调用者：DHMeAvatarFile（定义 + 2 处调用）、
  DHPrefetchMeAvatar（定义 + 2 处调用：DHCacheMeUser 内、面板头部内）。
- 本地 logos 预处理 exit 0；`verify/v177_full.py` **35/35 全过**。
- 开工时没有被安全检查拦下。
- 备份：`Tweak.xm.v176.bak` / `control.v176.bak` 已留。

## v1.77 改动摘要

1. **头像存磁盘，面板打开立刻显示**：新 `DHMeAvatarFile`（NSCachesDirectory 下
   `DouyinHelperMeAvatar.img`）和 `DHPrefetchMeAvatar`（NSURLSession 下载头像字节，
   写磁盘，记 `DouyinHelperMeAvatarSaved` key 标明已存的 URL）。`DHCacheMeUser` 在头像
   URL 变化时才重新预取；面板头部先读磁盘缓存立刻显示，缓存缺失或 URL 变了再重新下载。
2. **头像 88pt 放大修了**：头像 UIImageView 原先从 0 尺寸 badge 用 autoresizing 撑开，
   被翻倍到 88pt、看起来被放大；现在用 Auto Layout 四边钉在 44pt badge 上
   （translatesAutoresizingMaskIntoConstraints = NO + clipsToBounds）。
3. **间隙探查诊断更全**：`DHTightenPublishBarGap` 里每个候选都记一条排除原因
   （含发布行 / 偏上 / 偏下 / 横向不重叠）；高容器（>80pt）改取其最底下的文字行；
   全窗文字兜底改扫所有未隐藏窗口（原来只扫 win），并多查 `text` 选择器，
   统计含“相关搜索”的个数；失败时的 probe 串带上发布行类名、y 范围和全部排除原因。
4. **回归**：v1.76（面板头部昵称+头像、头部/底部钉住、软渐隐带、行出现时取玻璃形状、
   间隙探查兜底）、v1.75（时间分类生效、多字段排序、返回手势不抢开关、作者禁存接管
   实况照片）、v1.74（卡片圆角根因、搜索玻璃卡片）不受影响。

## 构建历史

（推送后补）
