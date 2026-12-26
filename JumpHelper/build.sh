#!/bin/sh
# macOS 上直接构建 libJumpHelper.dylib（只需要 Xcode 命令行工具，不需要 Theos）。
# 用法：在项目根目录执行  sh build.sh
# 产物：build/libJumpHelper.dylib  —— 交给 lcsign 注入微信 IPA。
set -eu
cd "$(dirname "$0")"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
mkdir -p build

xcrun --sdk iphoneos clang \
  -arch arm64 \
  -miphoneos-version-min=14.0 \
  -isysroot "$SDK" \
  -dynamiclib -fobjc-arc -O2 \
  -Wall -Wno-unused-variable -Wno-deprecated-declarations \
  -Isrc \
  src/JumpDetect.c src/JHTouch.m src/JumpHelper.m \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -Wl,-undefined,dynamic_lookup \
  -install_name @executable_path/Frameworks/libJumpHelper.dylib \
  -o build/libJumpHelper.dylib

echo "[ok] build/libJumpHelper.dylib"
xcrun --sdk iphoneos nm -gU build/libJumpHelper.dylib | grep -E 'JHJumpHelperInit|JHDetectRGBA|JHTouch|JHDetectInit' || true
file build/libJumpHelper.dylib