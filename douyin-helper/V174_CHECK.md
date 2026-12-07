# DouyinHelper v1.74 — check notes

## Patch / file核对

- Patch：`~/workspace/user/files/DouyinHelper-v1.74.patch`（155 行，Tweak.xm + control）
- 已打好补丁的文件：`~/workspace/user/files/Tweak-20b2c3ea.xm`（19,091 行）
- control 文件：`~/workspace/user/files/control-92a6558d.bin`（.bin 只是手机上传改的后缀，内容就是纯文本 control，Version 1.74.0）
- Patch base：`048e42f` = v1.73 的目标 blob，就是基于本地 v1.73 做的。
- `git apply --check` 通过；apply 到本地 v1.73 的结果与上传的 Tweak-20b2c3ea.xm **逐字节一致**（SHA-256 `20b2c3ea6fa0b9485f0ba395d4c094a63d2d4f523423dd431eb3f785609f921e`）；control 与 control-92a6558d.bin 内容一致。
- 版本：`DH_PLUGIN_VERSION @"1.7-4"`（显示 v1.7-4），control 1.74.0，无 `@"1.7-3"` 残留（仅 v1.7-3 的注释行保留）。

## 保留项

- `@interface AWELeftSideBarEntranceView : UIView @end` 保留在 17675 行。
- 两处 v1.70 构建修复都在：1678 行 `static UIView *dhSortPanelMask`、16132 行 `||` 加括号版。
- DHIconTile 未加回（仅 2803 行 v1.67 注释）。

## 新代码检查

- 无新增 %hook / %group（91 / 8，与 v1.73 相同），纯 UIKit/ObjC，不用对 AwemeCore 查二进制签名。
- 本地 logos 预处理 exit 0；`verify/v174_full.py` 24 项全过。

## v1.74 改动摘要

1. **卡片圆角根因修正（DHFixedCornerCell）**：胶囊形原来是 table cell 自身（iOS 26 按行高给 inset 行倒圆角），不是卡片。新 UITableViewCell 子类 `DHFixedCornerCell`，layoutSubviews 里固定 14pt（MIN(14, height/2)）、continuous 圆角曲线、四角全开、clipsToBounds，contentView/backgroundView 同样处理；浮动面板卡片 cell 改用它 + `UIBackgroundConfiguration clearConfiguration`。
2. **搜索行同款玻璃卡片**：搜索框后面加一块 `DHPanelCardBackgroundViewR(14)` 玻璃卡片背景，搜索框本身背景清掉、边框 0，和下面的行对齐。
3. **返回手势放宽**：边缘滑动的左半区起手限制删掉，页面任意位置右滑都返回（只要横向速度向右且大于纵向速度）；v.x > 0 && |v.x| > |v.y|。
4. **实况照片去水印补漏**：`isForbidDownload` / `checkShouldForbidDownload...` 这类方法会在某些视频上拦住原生实况照片（“此类视频暂不支持下载”）——armed 时含 Download 的 selector 一律按 forbid=NO 处理；扫描器也把这两个方法名纳入 patch 列表。
5. **发布行与相关搜索/合集条间隙改按文字量**：条的 frame 上方有一段透明带，之前量到 frame 顶会偏大；新增 `DHBarTextView` 找到含“相关搜索”/“合集”的 UILabel，间隙量到文字本身；公式改成 gap>8 且 <160 时 MIN(gap-6, 90)，目标文字到文字 6pt。

## 备份

- `Tweak.xm.v173.bak` / `control.v173.bak` 已留。
