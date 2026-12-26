# 可选：用 Theos 构建（已装 Theos 的 Mac/Linux 上用）
#   make
# 产物在 .theos/obj/libJumpHelper.dylib
TARGET := iphone:clang:latest:14.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = JumpHelper
JumpHelper_FILES = src/JumpDetect.c src/JHTouch.m src/JumpHelper.m
JumpHelper_CFLAGS = -fobjc-arc -O2 -Isrc
JumpHelper_FRAMEWORKS = UIKit Foundation CoreGraphics
JumpHelper_LDFLAGS = -Wl,-undefined,dynamic_lookup

include $(THEOS_MAKE_PATH)/library.mk
