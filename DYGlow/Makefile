ARCHS = arm64 arm64e
TARGET := iphone:clang:latest:14.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = DYGlow
DYGlow_FILES = Tweak.xm DHFullscreen.xm DHAdFilter.xm
DYGlow_CFLAGS = -fobjc-arc
DYGlow_FRAMEWORKS = UIKit Foundation Photos PhotosUI AVFoundation ImageIO CoreMedia

include $(THEOS_MAKE_PATH)/tweak.mk
