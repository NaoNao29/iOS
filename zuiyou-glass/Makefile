ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:14.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZuiyouGlassTabBar
ZuiyouGlassTabBar_FILES = Tweak.xm
ZuiyouGlassTabBar_CFLAGS = -fobjc-arc
ZuiyouGlassTabBar_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
