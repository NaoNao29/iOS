ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:14.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ClassInspector
ClassInspector_FILES = Tweak.xm
ClassInspector_CFLAGS = -fobjc-arc
ClassInspector_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
