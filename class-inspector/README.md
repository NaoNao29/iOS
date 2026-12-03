# ClassInspector v1.1 — 通用版 dylib

v1.1 修了悬浮窗空白：窗口改成 initWithWindowScene 建，场景没就绪 2 秒重试最多 5 次。最右用 UIScene，不挂 scene 的窗在 iOS 13+ 上不渲染内容，只剩白方块，和 ZuiyouHide v1.0 同一个毛病。

不写死任何 App 的类名，注入到哪个 App，就查哪个 App。

## 能做什么
- 启动后 1.5 秒出现右边缘悬浮按钮「类」，可拖动，点开是类名列表。
- 启动时只在后台线程索引类名（`objc_copyClassList` 只取名字），不 dump 方法，所以不卡。
- 列表里搜类名，点一条才在后台 dump 那个类的方法 / ivar / 属性 / 协议，生成类似 .h 的文本。
- 点列表右上角「点选」，再点界面上任意位置：红框标出那个 view，显示它的类、父类链、所属 ViewController，再 dump 那个类。
- 详情页右上角「导出」：保存到该 App 的 Documents/ClassInspector/<类名>.h，可分享 / 发出来。

## 怎么装
1. 越狱：装 .deb，任意 App 里都会出现悬浮按钮。
2. 未越狱（LCSign 路线，和 WeChatReuse 一样）：把 `ClassInspector.dylib` 用 LCSign 注入到目标 App 的 IPA 里，一个 App 注入一次，只能查被注入的那个 App。独立 IPA 装到手机上是查不到别的 App 的，iOS 沙盒不允许跨进程读类。

## 性能设计
- 全量 dump 一个 App 的几万个类会卡死，所以 v1 只做两级懒加载：类名索引（轻）+ 单类 dump（按需）。
- 搜索结果上限 500 条，dump 结果有缓存，同一个类第二次点直接读缓存。

## 限制
- iPhone 18 Pro Max + iOS 27.0.1 目前没有公开越狱，只有演示，没有工具。系统级「打开任何 App 自动生效」要等越狱；现在能用的是 LCSign 逐个 App 注入。
- 系统 App、未解密的 App Store App 不能直接注入，需要解密后的 IPA。
