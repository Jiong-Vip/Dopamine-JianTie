TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := JianTie
JianTie_FILES := Tweak.m JianTieLogger.m JianTieStore.m JianTiePanel.m JianTieGestureBridge.m JianTiePasteHook.m
JianTie_CFLAGS := -fobjc-arc -Wno-deprecated-declarations
JianTie_FRAMEWORKS := UIKit Foundation CoreGraphics
JianTie_PLIST := JianTie.plist

include $(THEOS_MAKE_PATH)/tweak.mk
JianTie_LDFLAGS += -Wl,-install_name,/var/jb/Library/MobileSubstrate/DynamicLibraries/JianTie.dylib
