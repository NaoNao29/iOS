TARGET = iphone:clang:16.5:14.0
ARCHS = arm64e arm64
INSTALL_TARGET_PROCESSES = Zuiyou

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZuiyouVip
ZuiyouVip_FILES = Tweak.x
ZuiyouVip_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function
ZuiyouVip_FRAMEWORKS = Foundation UIKit CoreFoundation
ZuiyouVip_PRIVATE_FRAMEWORKS =

include $(THEOS_MAKE_PATH)/tweak.mk
