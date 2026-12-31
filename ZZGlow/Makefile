TARGET = iphone:clang:16.5:15.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = zhuanzhuan

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZZGlow
ZZGlow_FILES = Tweak.x ZZStore.m ZZDetail.m ZZPanel.m
ZZGlow_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Werror
ZZGlow_FRAMEWORKS = Foundation UIKit CoreGraphics QuartzCore WebKit

include $(THEOS_MAKE_PATH)/tweak.mk
