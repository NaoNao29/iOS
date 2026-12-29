TARGET = iphone:clang:latest:14.0
ARCHS = arm64e arm64
INSTALL_TARGET_PROCESSES = Zuiyou

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZuiyouVip
ZuiyouVip_FILES = Tweak.x
ZuiyouVip_CFLAGS = -fobjc-arc -fno-rtti -Wno-deprecated-declarations
ZuiyouVip_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
