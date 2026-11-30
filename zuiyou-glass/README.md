# ZuiyouGlassTabBar v1.4 — 最右液态玻璃 TabBar

## v1.4 改了什么（修截图反馈的三点）
- 底下背景清干净：除了 _footerBgView，footer 里可能还有别的背景图挡着（胶囊看着不透明就是底下还有一层白的），这回把 footer 直接子 view 里的图片全藏掉（按钮自己的图标是按钮的子 view，不会被藏掉）。
- 胶囊和按钮整体往上 8pt：按钮和文字跟着一起上移，按钮还正好在胶囊正中间；用记下的原始位置算，不会越移越歪。
- 高亮也做液态玻璃：选中的那块黑的改成 UIGlassEffect（带一点深色，比主胶囊暗一点），不再是一块黑色色块。
- 高亮错位和动画：之前点的 tab 和高亮对不上、动画也没有，是因为 setSelectedIndex 不一定在点的时候调。这回直接钩点按钮的方法（clickHomeButton / clickDiscoveryButton / clickMessageButton / clickProfileButton），点哪个高亮就滑到哪个；发布那个 + 号不是 tab，高亮不动。

## v1.3 改了什么（换真液态玻璃）
- v1.2 只是把磨砂调透了，还是没有液态玻璃的折射和玻璃光泽（普通磨砂只能糊，不能像水一样折）。iOS 26+ 有真的液态玻璃 API（UIGlassEffect，UIVisualEffect 的子类），用户是 iOS 27，直接用它。胶囊改成 UIGlassEffect，老系统回退到磨砂。注意：真玻璃不能用 layer.cornerRadius 裁形状（iOS 26 上不生效），得套一层裁剪 view（clipsToBounds）把它裁成胶囊；外层要留阴影所以不能裁，只能再套一层。

## v1.2 改了什么（调质感）
- 用户发了两个视频对比：v1.1 的胶囊是不透的黑色，选中的高亮是一团黑斑，跟 App Store 的 iOS 27 液态玻璃差太多。参考是透的灰玻璃（能看到后面内容糊着透出来），高亮只是比胶囊稍微暗一点的软椭圆。改法：磨砂上的黑色遮罩去掉，改成淡白提亮（白 0.12）；描边白 0.4 → 0.25；阴影 0.35 → 0.25；高亮黑 0.30 → 0.20；胶囊上下收紧一点。

## v1.1 改了什么（彻底重写 TabBar 部分）
- 找到真原因了：最右的底部栏根本不是系统的 UITabBar / UITabBarController，是一个 NSObject（ZYTabBarController）管着一个自定义的 footerView（里面是 5 个 UIButton + UILabel）。之前三个版本钩的都是系统类，一个都没跑起来，所以 TabBar 一点没变（设置页开关是另一个钩子，所以是好的）。现在直接钩 ZYTabBarController：建 footer、布局、重新排位置的时候都上玻璃，选中的 tab 变了就移动高亮。按钮和文字不动（最右自己排位置），只把玻璃胶囊包在外面。

## v1.0.2 改了什么
- 修 TabBar 不生效：之前只靠 keyWindow 去找主 TabBarController，最右的根控制器结构跟我想的不一样，找不到就一直不上玻璃（但设置页的开关是好的）。现在直接钩 UITabBarController（自己就是控制器，不用再找），再加 TabBar 沿响应链找控制器当兜底，两路都排队上玻璃。

## v1.0.1 改了什么
- 修启动闪退：v1.0 在 layoutSubviews 里直接改 TabBar 的外观和加子 view，启动时 TabBar 正在布局，直接改会跟它打架，卡在启动界面然后闪退。现在 layoutSubviews 里只排队，等布局结束后的下一轮主线程再真正上玻璃；开关切换也走排队。
- 修构建脚本误把 dSYM 调试文件当 dylib 打包的问题（find 要排除 .dSYM，打包后校验必须是真正的动态库）。

构建：v1.0 首次构建。

## 是什么
替代 ZuiyouHide（隐藏控件）的全新功能：把最右底部的 TabBar 变成悬浮的液态玻璃胶囊，像 iOS 26 的 TabBar 那样——圆角胶囊悬浮在内容上面，深色磨砂（超薄深色材质 + 黑色遮罩），边缘一圈淡淡的高光描边，柔和阴影；选中的 tab 下面有一圈更暗的高亮胶囊。

## 开关
开关在最右「设置」页的最顶部：一张卡片「液态玻璃 TabBar」，副标题「底部 TabBar 变成悬浮液态玻璃」，右边是个 UISwitch。开关即时生效，不用重启；状态存在独立的偏好设置里（`com.naonao.zuiyouglass`），默认开，装上就能看到效果。关掉就回原来的 TabBar。

## 实现
- 只改主 TabBar（keyWindow 根上的 UITabBarController 的 tabBar），别的 TabBar 不动。
- 不动 TabBar 的 frame（内容布局不跟着变），只把 TabBar 自己的背景清掉，在它里面放一个玻璃胶囊，再把按钮在胶囊里垂直居中。
- 关掉时把原来存下的背景（backgroundImage / barTintColor / appearance 等）原样恢复，再把玻璃和高亮拿掉。
- 设置页的开关用 tableHeaderView 实现（原来要是有表头，会接在卡片下面，不盖掉）。
