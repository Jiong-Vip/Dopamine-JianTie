TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := JianTieCC
JianTieCC_FILES := JianTieCC.m
JianTieCC_CFLAGS := -fobjc-arc
JianTieCC_FRAMEWORKS := UIKit
JianTieCC_PRIVATE_FRAMEWORKS := ControlCenterUIKit
JianTieCC_INSTALL_PATH := /Library/ControlCenter/Bundles
JianTieCC_PLIST := Info.plist

include $(THEOS_MAKE_PATH)/bundle.mk
JianTieCC_LDFLAGS += -Wl,-install_name,/var/jb/Library/ControlCenter/Bundles/JianTieCC.bundle/JianTieCC
