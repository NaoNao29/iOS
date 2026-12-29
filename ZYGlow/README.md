# 最右 VIP 解锁 Tweak — lcsign 注入与签名流程

## 0. 前置条件
- iPhone（本例 iPhone18 Pro Max / iOS 27.0.1）
- 已安装 **lcsign**（或 lcsign 的 IPA 注入 + 自签工具链）
- iSH / 越狱环境或 macOS 上的 Theos（交叉编译 arm64e）
- 解密后的 `Zuiyou.ipa`（App Store 原包内 `Zuiyou` Mach-O 为加密的，需先 dumpdecrypted / frida-ipa-dump 解密）

## 1. 编译 dylib
```sh
export THEOS=~/theos
cd /var/minis/workspace/zuiyou_vip
make package            # 产出 .deb 与 .
# 或只编译 dylib：
make
# 结果：./.theos/obj/debug/arm64e/ZuiyouVip.dylib
```

## 2. 准备注入包
1. 解压 IPA：`unzip Zuiyou.ipa -d payload` → `payload/Payload/Zuiyou.app/`
2. 拷贝 dylib 进主包：
   `cp ZuiyouVip.dylib payload/Payload/Zuiyou.app/ZuiyouVip.dylib`
3. 用 lcsign 注入（把 LC_LOAD_DYLIB 写进主二进制并完成签名）：
   ```sh
   lcsign --inject ZuiyouVip.dylib --ipa Zuiyou.ipa --bundleid com.zuiyou.app --output ZuiyouVip.ipa
   ```
   > 不同 lcsign 版本参数名可能为 `--dylib` / `-i` / `--sign`，请先 `lcsign -h` 确认。

## 3. 签名并安装
```sh
lcsign --sign ZuiyouVip.ipa --p12 my.p12 --mobileprovision my.mobileprovision --output ZuiyouVip-signed.ipa
# 或走 lcsign 的一步式：lcsign --all ...
```
用 AltStore / TrollStore / 自签工具安装到设备。

## 4. 验证
- 启动 App 后看 Console 日志：`log stream --predicate 'process == "Zuiyou"' | grep ZVIP`
- 应看到 `[ZVIP] scan done: +N hooks` 与 `json fix isVip -> 1`
- 打开「最右会员」页：应显示已开通 / 无广告 / 会员皮肤可用
- 若某项未生效：
  1. 打开 verbose 日志确认对应类是否被扫到（可能类名不含 vip/member 关键字）
  2. 用 `dump` 或 ida/frida 找到真实字段，补进 `zvip_vip_keys()` 或精准 `%hook`
  3. 也可能是服务端强校验（接口签名 / 时间戳校验），需自行抓包对比响应

## 5. 开关配置（NSUserDefaults）
```sh
defaults write com.zuiyou.app zvip_enabled -bool YES
defaults write com.zuiyou.app zvip_verbose -bool YES
```
