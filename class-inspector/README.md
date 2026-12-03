# ClassInspector v2.0 — 通用版 dylib

v2.0 重构：不再建自己的 UIWindow。
v1.0/v1.1 用自己的窗（initWithFrame、initWithWindowScene），在抖音/最右里都画不出来，只剩黑/白方块，点了也是白块。这次悬浮按钮、类名列表、详情、点选全部直接加到 App 自己的主窗口上，主窗口本来就在场景里、一直在渲染，所以肯定能画出来。

- 悬浮按钮：黑圆钮，白字「类」，白边，可拖动，点开是类名列表。主窗口换了会自动跟过去。
- 启动时只在后台记类名，搜到/点到哪个类才 dump 那个类的方法、属性、成员变量。
- 列表里搜类名，点一条看详情，可复制；「点选」再点界面任意位置，红框标出那个 view，显示它的类、父类链、所属 ViewController。
- 导出：详情页点「导出」，存成 `Documents/ClassInspector/<类名>.h`，同时弹出分享（可发给别人）。文件头写明类名、父类、App 名和包名、导出时间，文件名本身就是类名，所以发过来的文件一看就知道是哪个类的头文件；文件正文第一行也是 `@interface <类名> : <父类>`。

## 怎么装
用 LCSign 把 `ClassInspector.dylib` 注入到目标 App 的 IPA 里，一个 App 注入一次，只能查被注入的那个 App。独立 IPA 查不到别的 App。

## 限制
- iPhone 18 Pro Max + iOS 27.0.1 目前没有公开越狱，系统级「打开任何 App 自动生效」要等越狱；现在能用的是 LCSign 逐个 App 注入。
- 静态 dump 里外部父类（如 UIView）在文件里 superclass 为 0，运行时才能看到真父类链。
