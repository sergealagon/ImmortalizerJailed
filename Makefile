# TARGET = simulator:clang::14.0
# ARCHS = x86_64

TARGET := iphone:clang:16.5:14.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZImmortalizerJailed

ZImmortalizerJailed_FILES = \
	main.m \
	Support/Compat.m \
	Support/IMStrings.m \
	Support/IMVersion.m \
	Support/IMUpdateChecker.m \
	Support/IMLog.m \
	State/IMState.m \
	Hooks/IMSceneHooks.m \
	Hooks/IMLifecycleHooks.m \
	Hooks/IMPauseShield.m \
	Hooks/IMNotificationHooks.m \
	KeepAlive/IMKeepAlive.m \
	KeepAlive/IMAudioKeepAlive.m \
	KeepAlive/IMPiPKeepAlive.m \
	KeepAlive/IMLocationKeepAlive.m \
	KeepAlive/IMBackgroundTaskKeepAlive.m \
	UI/IMUI.m \
	UI/IMTheme.m \
	UI/IMStatusCapsule.m \
	UI/IMOrbWindow.m \
	UI/IMControlSheetViewController.m \
	UI/IMDiagnosticsSheetViewController.m

ZImmortalizerJailed_CFLAGS = -fobjc-arc -fcommon -Wno-error -Wno-deprecated-declarations \
	-ISupport -IState -IHooks -IKeepAlive -IUI -I$(THEOS_PROJECT_DIR)/.theos/generated

ZImmortalizerJailed_FRAMEWORKS = UIKit Foundation AVFoundation AVKit CoreLocation \
	UserNotifications QuartzCore CoreMedia CoreVideo

include $(THEOS_MAKE_PATH)/tweak.mk

.PHONY: before-all
before-all::
	python3 tools/compile-translations.py --output .theos/generated/IMTranslations.inc
