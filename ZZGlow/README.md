# ZZGlow 0.0-1

转转 iOS 12.24.5（`com.wuba.zhuanzhuan`）搜索结果抓取 + 筛选面板（iOS 26 液态玻璃）。

## 功能
- 搜索后自动收集结果（按 infoId 去重，换关键词自动重置），不修改 App 数据
- 「开始爬取」自动翻页（每页间隔 0.8–1.2 秒，到底/出错/超时自动停）
- 筛选：机型、容量、电池（充电次数上限）、iOS 版本范围、功能等级、成色、仅国行、手机/平板；筛选条件会保存
- 列表：标题、价格、iOS、成色、功能、国行、充电次数；每条可「复制链接」「打开」
- 底部「复制全部内容」「复制全部链接」（复制当前筛选结果）
- 悬浮按钮只在搜索结果页出现：拖动后自动吸边，点按打开面板
- 长按悬浮按钮：诊断模式开关、导出诊断、隐藏悬浮按钮（隐藏后三指双击任意处恢复）

## 编译
```sh
export THEOS=/path/to/theos
make ADDITIONAL_LDFLAGS=-fuse-ld=lld   # Linux + clang-19；macOS 直接 make
# 产物：.theos/obj/debug/ZZGlow.dylib
```

## 安装（免越狱）
1. 准备已解密的转转 12.24.5 IPA
2. 用 lcsign 把 `ZZGlow.dylib` 注入 IPA
3. 用自己的证书重签 IPA
4. 安装到设备（iOS 15+，推荐 iOS 26/27 以获得液态玻璃效果）

## 首次使用请帮忙
搜索一次 → 长按悬浮按钮 → 打开诊断模式 → 再搜索并滑动一页 → 「导出诊断」，把复制的文本发回来，用于精确对齐字段。

## 注意
转转集成了腾讯 TuringShield 风控，重签名和频繁翻页可能触发滑块验证。爬取请适度。

## 0.0-7
- ⚡ removed: 补全 automatic (after crawl completes / 检查上新 adds items / first template learn); 风控 backoff unchanged.
- ↺ = 重置 filters only. 仅国行 chip removed. Selected chip shows value only, width follows content.
- Crawl pipelined (poll isLoading 50 ms, 0.12–0.25 s gap), same-page retry 2/4 s (风控 wording 4/8 s), stop after 3 failures.
- ▶ after 已到底 = 检查上新 (pages 1–3, merge new infoIds, auto-补全).
- 成色: conditionIntro selected-entry parse + grade_dump_<infoId>.json for the first 3 responses.
