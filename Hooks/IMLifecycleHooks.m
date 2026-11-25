//
//  IMLifecycleHooks.m
//  ImmortalizerJailed
//
//  iOS 26/27 apps still receive resign-active/background notifications even
//  when the scene diff is filtered. Those notifications make many apps pause
//  themselves. While immortalized we update our own state and then swallow the
//  leaving notifications. Foreground/activation notifications always pass.
//

#import "IMLifecycleHooks.h"
#import "IMState.h"
#import "IMLog.h"
#import "Compat.h"
#import <UIKit/UIKit.h>

static void (*orig_postNameObject)(id, SEL, NSNotificationName, id);
static void (*orig_postNameObjectUserInfo)(id, SEL, NSNotificationName, id, NSDictionary *);
static void (*orig_postNotification)(id, SEL, NSNotification *);
static UIApplicationState (*orig_applicationState)(id, SEL);
static NSInteger (*orig_sceneActivationState)(id, SEL);

static NSSet<NSString *> *IMLeavingNotificationNames(void) {
    static NSSet<NSString *> *names = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        names = [NSSet setWithArray:@[
            UIApplicationWillResignActiveNotification,
            UIApplicationDidEnterBackgroundNotification,
            UISceneWillDeactivateNotification,
            UISceneDidEnterBackgroundNotification,
        ]];
    });
    return names;
}

static BOOL IMIsLeavingNotification(NSNotificationName name) {
    return name && [IMLeavingNotificationNames() containsObject:name];
}

static void IMHandleLeavingNotification(NSNotificationName name) {
    if (!IMIsLeavingNotification(name)) return;

    IMState *state = IMState.shared;
    if ([name isEqualToString:UIApplicationDidEnterBackgroundNotification] ||
        [name isEqualToString:UISceneDidEnterBackgroundNotification]) {
        [state notePhysicalBackground:YES];
    } else {
        [state noteAppInactive:YES];
    }
}

static BOOL IMShouldSwallow(NSNotificationName name) {
    IMState *state = IMState.shared;
    return state.enabled && state.suppressLifecycle && IMIsLeavingNotification(name);
}

static void hook_postNameObject(id self, SEL _cmd, NSNotificationName name, id object) {
    IMHandleLeavingNotification(name);
    if (IMShouldSwallow(name)) {
        IMLog(@"swallowed %@", name);
        return;
    }
    orig_postNameObject(self, _cmd, name, object);
}

static void hook_postNameObjectUserInfo(id self, SEL _cmd, NSNotificationName name, id object, NSDictionary *userInfo) {
    IMHandleLeavingNotification(name);
    if (IMShouldSwallow(name)) {
        IMLog(@"swallowed %@", name);
        return;
    }
    orig_postNameObjectUserInfo(self, _cmd, name, object, userInfo);
}

static void hook_postNotification(id self, SEL _cmd, NSNotification *notification) {
    IMHandleLeavingNotification(notification.name);
    if (IMShouldSwallow(notification.name)) {
        IMLog(@"swallowed %@", notification.name);
        return;
    }
    orig_postNotification(self, _cmd, notification);
}

static BOOL IMAddressBelongsToSystemOrTweak(void *address) {
    return IMAddressIsFromImages(address, @[
        @"UIKitCore",
        @"/UIKit.framework/",
        @"FrontBoard",
        @"SpringBoard",
        @"Immortalizer",
        @"ZImmortalizerJailed",
    ]);
}

static BOOL IMAddressBelongsToSystemService(void *address) {
    return IMAddressIsFromImages(address, @[
        @"UserNotifications",
        @"PushKit",
        @"SpringBoard",
        @"FrontBoard",
    ]);
}

static UIApplicationState hook_applicationState(id self, SEL _cmd) {
    IMState *state = IMState.shared;
    UIApplicationState real = orig_applicationState ? orig_applicationState(self, _cmd) : UIApplicationStateActive;
    if (!state.enabled || !state.physicalBackground) return real;

    void *returnAddress = __builtin_extract_return_addr(__builtin_return_address(0));
    if (IMAddressBelongsToSystemOrTweak(returnAddress)) return real;
    if (IMAddressBelongsToSystemService(returnAddress)) return UIApplicationStateBackground;
    return UIApplicationStateActive;
}

static NSInteger hook_sceneActivationState(id self, SEL _cmd) {
    IMState *state = IMState.shared;
    NSInteger real = orig_sceneActivationState ? orig_sceneActivationState(self, _cmd) : UISceneActivationStateForegroundActive;
    if (!state.enabled || !state.physicalBackground) return real;

    void *returnAddress = __builtin_extract_return_addr(__builtin_return_address(0));
    if (IMAddressBelongsToSystemOrTweak(returnAddress)) return real;
    return UISceneActivationStateForegroundActive;
}

@implementation IMLifecycleHooks

+ (BOOL)install {
    static BOOL installed = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class centerClass = NSClassFromString(@"NSNotificationCenter");
        Class defaultCenterClass = [[NSNotificationCenter defaultCenter] class];
        if (defaultCenterClass) centerClass = defaultCenterClass;
        BOOL names = IMReplaceInstanceMethod(centerClass, @selector(postNotificationName:object:), (IMP)hook_postNameObject, (IMP *)&orig_postNameObject);
        BOOL userInfo = IMReplaceInstanceMethod(centerClass, @selector(postNotificationName:object:userInfo:), (IMP)hook_postNameObjectUserInfo, (IMP *)&orig_postNameObjectUserInfo);
        BOOL notification = IMReplaceInstanceMethod(centerClass, @selector(postNotification:), (IMP)hook_postNotification, (IMP *)&orig_postNotification);

        BOOL appState = IMReplaceInstanceMethod(NSClassFromString(@"UIApplication"), @selector(applicationState), (IMP)hook_applicationState, (IMP *)&orig_applicationState);

        BOOL sceneState = NO;
        Class sceneClass = NSClassFromString(@"UIScene");
        if (IMClassHasInstanceMethod(sceneClass, @selector(activationState))) {
            sceneState = IMReplaceInstanceMethod(sceneClass, @selector(activationState), (IMP)hook_sceneActivationState, (IMP *)&orig_sceneActivationState);
        }

        installed = names && userInfo && notification && appState;
        IMState.shared.lifecycleHookInstalled = installed;
        IMLog(@"lifecycle hooks: notifications=%d/%d/%d appState=%d sceneState=%d",
              names, userInfo, notification, appState, sceneState);

        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            [IMState.shared noteForeground];
        }];
        [center addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            [IMState.shared noteForeground];
        }];
        [center addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            [IMState.shared noteForeground];
        }];
        [center addObserverForName:UISceneWillEnterForegroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            [IMState.shared noteForeground];
        }];
    });
    return installed;
}

@end
