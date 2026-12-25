ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:14.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = DYGame
DYGame_FILES = Tweak.xm
DYGame_CFLAGS = -fobjc-arc
DYGame_FRAMEWORKS = UIKit Foundation AVFoundation CoreMedia CoreVideo QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
