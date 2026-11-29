# ZuiyouGlassTabBar v1.0 — 最右液态玻璃 TabBar

构建：v1.0 首次构建。v1.0.1：修构建脚本误把 dSYM 调试文件当 dylib 打包的问题。

## 是什么
替代 ZuiyouHide（隐藏控件）的全新功能：把最右底部的 TabBar 变成悬浮的液态玻璃胶囊，像 iOS 26 的 TabBar 那样——圆角胶囊悬浮在内容上面，深色磨砂（超薄深色材质 + 黑色遮罩），边缘一圈淡淡的高光描边，柔和阴影；选中的 tab 下面有一圈更暗的高亮胶囊。

## 开关
开关在最右「设置」页的最顶部：一张卡片「液态玻璃 TabBar」，副标题「底部 TabBar 变成悬浮液态玻璃」，右边是个 UISwitch。开关即时生效，不用重启；状态存在独立的偏好设置里（`com.naonao.zuiyouglass`），默认开，装上就能看到效果。关掉就回原来的 TabBar。

## 实现
- 只改主 TabBar（keyWindow 根上的 UITabBarController 的 tabBar），别的 TabBar 不动。
- 不动 TabBar 的 frame（内容布局不跟着变），只把 TabBar 自己的背景清掉，在它里面放一个玻璃胶囊，再把按钮在胶囊里垂直居中。
- 关掉时把原来存下的背景（backgroundImage / barTintColor / appearance 等）原样恢复，再把玻璃和高亮拿掉。
- 设置页的开关用 tableHeaderView 实现（原来要是有表头，会接在卡片下面，不盖掉）。
