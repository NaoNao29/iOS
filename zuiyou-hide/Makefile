ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:14.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZuiyouHide
ZuiyouHide_FILES = Tweak.xm
ZuiyouHide_CFLAGS = -fobjc-arc
ZuiyouHide_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
