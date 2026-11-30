# 加班记录 OvertimeTracker v1.0

iOS 记加班 App（SwiftUI，iOS 17+，无账号、无联网，数据只存在本机）。

## 功能

- 每天记一条加班：选日期，点 **3小时 / 8小时 / 11小时**，也可以点「自定义」用步进器调（0–16 小时，0.5 步进），可写备注，点「保存」。
- 已记过的日期点开会显示原来的时长和备注，改完再保存就是修改；点「删除」可删掉当天。
- 本月统计：顶部大字显示当月总时长和天数；下面分 3h / 8h / 11h 各有几天；日历格子里有记录的天会标小时数，点任意一天可以直接改那天。
- 本月明细：按日期倒序列出，可点一条回到上面修改；「复制本月汇总」会把当月总时长、天数、按时长分类和逐日清单复制成文字。
- 底部还有累计总加班时长。

## 打包

GitHub Actions 自动编（见 `.github/workflows/build-overtime.yml`）：XcodeGen 生成工程，`xcodebuild` 无签名编译，产物是未签名的 `OvertimeTracker.ipa`。

装到手机上需要自己签名，例如用 AltStore / Sideloadly / ESign 导入 IPA 签名安装；签名后数据存在本机，不会丢（卸载 App 会清掉）。

## 文件

- `OvertimeTracker/OvertimeTrackerApp.swift` — 入口
- `OvertimeTracker/OvertimeStore.swift` — 记录模型 + UserDefaults 存储 + 月统计
- `OvertimeTracker/ContentView.swift` — 全部界面
- `project.yml` — XcodeGen 工程定义
