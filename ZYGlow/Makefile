TARGET = iphone:clang:16.5:14.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = Zuiyou

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZuiyouVip
ZuiyouVip_FILES = Tweak.x ZVIPEdit.m
ZuiyouVip_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function
ZuiyouVip_FRAMEWORKS = Foundation UIKit CoreFoundation CoreGraphics CoreImage QuartzCore
ZuiyouVip_PRIVATE_FRAMEWORKS =

include $(THEOS_MAKE_PATH)/tweak.mk
# 说明：arm64e 需要 clang>=12 的 iOS14+ ABI；当前 Linux 工具链是 LLVM11，
# 编出来的 arm64e 会带 "incompatible arm64e ABI compiler" 警告，故只出 arm64 slice
# arm64 slice 可被 arm64e 进程正常 dlopen。
