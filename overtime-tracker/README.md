# 牛马日记 v4.1

## v4.1 改了什么

- 背景色回归：v4 加 TabBar 后，TabView 自带的不透明底色把 v3 的渐变背景盖住了，整页变成死灰色、玻璃也没东西可折，看着怪。v4.1 把渐变 + 模糊色块放进每页里面各一份，TabView 背景设透明，背景色和 v3 一样了。

## v4 改了什么

- 首页一屏：日历格 64pt 降到 48pt，顶部大卡片收紧（大字 52→46、内边距 20→16、标题 34→30），首页内容刚好一屏，不用上下滑。
- TabBar：底部两页，首页（记加班：标题、总时长卡片、换月、日历）和明细（本月明细、复制汇总、清零本月、累计总时长）。
- 点某天的小窗：3 / 8 / 11 小时改成并排一排三个小卡片，不再每行占一整行。
- 自定义时长：加了直接输入数字的框（数字键盘），加减号还留着，两种都能用；批量小窗里也一样。
- 日历周一开头：表头改成一二三四五六日，周日移到周六右边。

## v3 改了什么

- 满屏根因：v2 下载 IPA 亲手查过，内置 Info.plist 是 XcodeGen 生成的默认值，根本没有 UILaunchScreen 和「牛马日记」，所以 iOS 按兼容尺寸显示、上下黑边。真正修好的是：把所有 plist 键写进 project.yml 的 `info.properties`（XcodeGen 会按它生成 Info.plist，只写 `info.path` 不够，生成出来还是默认值；settings 里加 `GENERATE_INFOPLIST_FILE=NO` 也会被盖掉，#32 第 3 次尝试就是这么失败的）。workflow 在打包后校验内置 Info.plist，必须有 UILaunchScreen 且显示名是「牛马日记」，否则构建直接失败，不再悄悄出一个黑边的包。
- 日历滑动：v2 日历卡上挂了一个 DragGesture 换月，把上下滑动都拦截了，所以在日历上滑不动。v3 把它删了，只留左右箭头换月，日历上上下滑就是页面滚动。
- 液态玻璃（iOS 27）：底层放柔和渐变 + 模糊色块，日历、明细、批量条、复制按钮、月份箭头都用 `glassEffect(.regular)`（iOS 26+），低版本自动回退磨砂。
- 每天清零：顶部「清零今天」（今天有记录时才出现）、点某天小窗里的「清零当天」、明细左滑「清零」、底部「清零本月」，都要二次确认才删。


iOS 记加班 App（SwiftUI，iOS 17+，无账号、无联网，数据只存在本机）。
Bundle ID 保持 `com.naonao.overtime` 不变，所以 v1 记过的数据升级后还在。

## 用法

- 点日历上任意一天，就会弹一个底部小窗，点 **3小时 / 8小时 / 11小时** 立刻记上，不用再点保存；也可以自定义时长（直接输数字，或用加减号）、写备注，或清除那天。
- 日历格按时长着色：3h 绿色、8h 橙色、11h 红色；今天有蓝圈；周一开头、周日最后；点左右箭头换月。
- 长按某天可以快速记/改/删，不用打开小窗。
- 批量：点右上角「批量」，在日历上点多天（可一键选工作日 / 全选本月），底部点「去记录」，选一个时长一次保存到所有选中的天。
- 顶部绿色卡片是当月总时长、天数、平均和 3h / 8h / 11h 各几天；明细页里是本月明细，点一条可以改，左滑可以删；「复制本月汇总」把当月清单复制成文字。

## 满屏适配

v1 在 iPhone 18 Pro Max 上上下有黑边，是因为没有启动屏，系统按旧尺寸兼容显示。v2 在 Info.plist 里加了 `UILaunchScreen`，并去掉 NavigationStack 大标题、改用全宽 ScrollView 布局，Pro Max 上就是满屏。

## 图标和名字

- 应用名：牛马日记（CFBundleDisplayName / CFBundleName）
- 图标：用户发的奶牛图（`Assets.xcassets/AppIcon.appiconset`，1024px 原图生成全尺寸）

## 打包

GitHub Actions 自动编（见 `.github/workflows/build-overtime.yml`）：XcodeGen 生成工程，`xcodebuild` 无签名编译，产物是未签名的 IPA。

装到手机上需要自己签名，例如用 AltStore / Sideloadly / ESign 导入 IPA 签名安装；签名后数据存在本机，不会丢（卸载 App 会清掉）。

## 文件

- `OvertimeTracker/OvertimeTrackerApp.swift` — 入口
- `OvertimeTracker/OvertimeStore.swift` — 记录模型 + UserDefaults 存储 + 月统计 + 批量保存
- `OvertimeTracker/ContentView.swift` — 全部界面（日历、底部小窗、批量）
- `OvertimeTracker/Assets.xcassets/AppIcon.appiconset/` — 奶牛图标
- `project.yml` — XcodeGen 工程定义
