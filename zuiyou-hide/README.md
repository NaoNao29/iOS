# ZuiyouHide v1.2 — 最右隐藏控件

## v1.2 改了什么
- 弹窗不再从 App 的 ViewController 里 `present` 出来（容易被 App 的层级挡住、看着像贴在悬浮窗上）。现在弹窗是自己的独立 window（层级比悬浮窗还高），全屏半透明遮罩 + 屏幕正中间一张圆角卡片，点「关闭」或点卡片外面的遮罩都能收起。悬浮按钮只负责开弹窗，弹窗跟悬浮窗没有任何从属关系。
- 悬浮按钮改成实色圆钮 + 白边，字不会再糊。

## v1.1 修了什么
- v1.0 的悬浮按钮打不开：最右用 UIScene（`ZYSceneDelegate`），v1.0 的悬浮窗是用 `initWithFrame` 建的、没挂到任何 `windowScene` 上，在 iOS 13+ 上根本显示不出来。v1.1 改成 `initWithWindowScene` 建窗，场景还没就绪就每 2 秒重试一次（最多 5 次），点选弹窗的窗也一样改了。

只给最右用（Bundle `cn.xiaochuankeji.tieba`，7.5.6）。

## 能做什么
- 启动后 1.5 秒出现右边缘悬浮按钮「隐藏」，可拖动，点开是弹窗。
- 弹窗里有一个开关「点选隐藏模式」：打开后弹窗收起，进入点选模式，点当前页面任意控件，会先红框标出它，再弹框让你选：
  - **隐藏**：控件看不见了，但位置留空，随时能恢复。
  - **移除**：控件从界面上拿掉，剩下的控件自动顶上；StackView 容器直接重排，普通 frame 容器尽力把下面的兄弟上移一格、把父 view 收矮一格。
  - 弹框里有个备注输入框，写这是什么控件/按钮，例如「顶部广告条」，会显示在列表里。
- 只要藏过东西，开关下面就会多出「已隐藏 / 已移除 (n)」列表，每一行都显示备注（没写备注就显示控件文字/类名）、状态、类名、所在页面，右边各有一个「恢复」按钮，点谁恢复谁。
- 恢复会把控件放回原来的位置、原来的顺序，约束、兄弟位置、父 view 高度都原样放回去。

## 怎么装
和 ClassInspector、WeChatReuse 一样：用 LCSign 把 `ZuiyouHide.dylib` 注入到解密版的最右 IPA 里（最右 7.5.6，`tieba.app`，已确认解密），一次注入一个 App。越狱机装 .deb 也行。

## 已知限制（先说清楚）
- 最右很多帖子 Cell 是手写 frame 布局（头文件里如 `ZYPostBriefCell` 是 `initWithFrame` + `configureSectionBean:layout:`，行高由布局对象算好），不是 Auto Layout。移除 Cell 里的子 view 后，那一行仍可能留白，恢复后即回原样；Auto Layout / StackView 的页面移除后顶得比较干净。
- 隐藏记录只在本次打开 App 内有效，关掉 App 重开要重新藏；控件所在的页面已经不在了（比如 Cell 被复用了），那一行就恢复不了，列表里会提示并把它清掉。

## 依据
头文件在 `~/workspace/zuiyou/headers/`（最右 7.5.6，12,329 个类），代码本身不写死任何最右类名，只用 UIKit 通用接口点选当前界面的 view。

构建由仓库根目录 `.github/workflows/build-zuiyou-hide.yml` 触发（GitHub 只认根目录的工作流）。
