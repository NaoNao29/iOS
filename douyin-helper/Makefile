ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:14.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = DouyinHelper
DouyinHelper_FILES = Tweak.xm
DouyinHelper_CFLAGS = -fobjc-arc
DouyinHelper_FRAMEWORKS = UIKit Foundation Photos

include $(THEOS_MAKE_PATH)/tweak.mk
