/*
    Copyright (C) 2025  Serge Alagon

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <notify.h>

#import "IMState.h"
#import "IMSceneHooks.h"
#import "IMLifecycleHooks.h"
#import "IMPauseShield.h"
#import "IMNotificationHooks.h"
#import "IMKeepAlive.h"
#import "IMOrbWindow.h"
#import "IMLog.h"
#import "Compat.h"
#import "IMStrings.h"
#import "IMUpdateChecker.h"

static void IMPrefsChanged(CFNotificationCenterRef center,
                           void *observer,
                           CFStringRef name,
                           const void *object,
                           CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        IMLog(@"prefs changed externally");
        [[IMState shared] reloadPrefs];
        [[IMKeepAlive shared] reevaluate];
        [[IMOrbWindow shared] refresh];
    });
}

__attribute__((constructor)) static void IMInitialize(void) {
    @autoreleasepool {
        IMLog(@"Immortalizer %@ starting on %@ (%@)", IMVersionString, IMOSVersionString(), IMHardwareModel());

        // Make sure the frameworks we hook are loaded before the app starts
        // using them. dlopen is idempotent.
        dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_NOW);
        dlopen("/System/Library/Frameworks/UserNotifications.framework/UserNotifications", RTLD_NOW);
        dlopen("/System/Library/Frameworks/CoreLocation.framework/CoreLocation", RTLD_NOW);

        [IMState shared];

        [IMSceneHooks install];
        [IMLifecycleHooks install];
        [IMPauseShield install];
        [IMNotificationHooks install];

        [IMKeepAlive shared];

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        IMPrefsChanged,
                                        CFSTR("com.sergy.immortalizerjailed.updateprefs"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [NSNotificationCenter.defaultCenter postNotificationName:IMLanguageDidChangeNotification object:nil];
            [IMUpdateChecker.shared checkIfNeeded];
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[IMOrbWindow shared] showOrb];
            [[IMKeepAlive shared] reevaluate];

            IMState *state = [IMState shared];
            if (state.enabled && state.physicalBackground) {
                [[IMKeepAlive shared] handleBackground];
            }
        });
    }
}
