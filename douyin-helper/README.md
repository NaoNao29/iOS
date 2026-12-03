# DouyinHelper

抖音 iOS 插件（dylib，注入 com.ss.iphone.ugc.Aweme），v1.1.0。

功能（全部默认开启，开关都在抖音设置页底部的 DouyinHelper 一组里）：
1. 评论排序：评论面板顶部加“排序”按钮，5 档（点赞数高的 / 图片 / 表情 / 语音 / 抖音默认），选定后持久化，每次打开评论自动沿用。
2. 分享去建群：分享面板选多人时隐藏“建群并发送”，“分别发送”扩宽到整行。
3. 四区手势：屏幕分 4 区，每区双击/长按各可配一个操作（打开评论、分享、收藏、点赞、关注、上下一条、倍速切换、静音、复制链接、打开作者主页、强行下载视频、默认）。

构建：GitHub Actions（.github/workflows/build-douyin-helper.yml），Theos。

构建 workflow 在仓库根目录 `.github/workflows/build-douyin-helper.yml`。
