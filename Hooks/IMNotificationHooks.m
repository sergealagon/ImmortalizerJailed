//
//  IMNotificationHooks.m
//  ImmortalizerJailed
//
//  Forces notification presentation while the app is really backgrounded.
//  The delegate hook is installed in the constructor so delegates set during
//  didFinishLaunchingWithOptions: are caught. Original IMPs are stored per
//  class, not globally.
//

#import "IMNotificationHooks.h"
#import "IMState.h"
#import "IMLog.h"
#import "Compat.h"
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>

static void (*orig_setDelegate)(id, SEL, id<UNUserNotificationCenterDelegate>);
// Each replacement captures its own original IMP. Looking up the original by
// the receiver's class recurses when a subclass implementation calls super.
static void IMHookNotificationDelegate(id<UNUserNotificationCenterDelegate> delegate) {
    if (!delegate) return;
    Class cls = object_getClass(delegate);
    SEL selector = @selector(userNotificationCenter:willPresentNotification:withCompletionHandler:);
    static NSMutableSet<NSString *> *hooked;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ hooked = [NSMutableSet set]; });
    @synchronized (hooked) {
        NSString *key = NSStringFromClass(cls);
        if ([hooked containsObject:key]) return;
        Method method = class_getInstanceMethod(cls, selector);
        IMP original = method ? method_getImplementation(method) : NULL;
        typedef void (*Handler)(id, SEL, UNUserNotificationCenter *, UNNotification *, void (^)(UNNotificationPresentationOptions));
        IMP replacement = imp_implementationWithBlock(^(id receiver, UNUserNotificationCenter *center,
                                                       UNNotification *notification,
                                                       void (^completion)(UNNotificationPresentationOptions)) {
            BOOL force = IMState.shared.enabled && IMState.shared.physicalBackground;
            // Preserve the app's processing, including asynchronous completion.
            // Defend against a delegate accidentally completing more than once.
            NSObject *lock = [NSObject new];
            __block BOOL completed = NO;
            void (^finish)(UNNotificationPresentationOptions) = ^(UNNotificationPresentationOptions options) {
                @synchronized (lock) {
                    if (completed) return;
                    completed = YES;
                }
                if (force) options |= UNNotificationPresentationOptionBanner |
                    UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound |
                    UNNotificationPresentationOptionBadge;
                if (completion) completion(options);
            };
            if (original) ((Handler)original)(receiver, selector, center, notification, finish);
            else finish(UNNotificationPresentationOptionNone);
        });
        struct objc_method_description description = protocol_getMethodDescription(
            @protocol(UNUserNotificationCenterDelegate), selector, NO, YES);
        const char *types = method ? method_getTypeEncoding(method) : (description.types ?: "v@:@@@?");
        // Add a class-local method if the implementation was inherited.
        if (!class_addMethod(cls, selector, replacement, types)) {
            method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
        }
        [hooked addObject:key];
        IMLog(@"hooked willPresent on %@", key);
    }
}

static void hook_setDelegate(id self, SEL _cmd, id<UNUserNotificationCenterDelegate> delegate) {
    // Install before UNUserNotificationCenter caches optional delegate methods.
    IMHookNotificationDelegate(delegate);
    if (orig_setDelegate) orig_setDelegate(self, _cmd, delegate);
}

@implementation IMNotificationHooks

+ (BOOL)install {
    static BOOL installed = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class centerClass = NSClassFromString(@"UNUserNotificationCenter");
        installed = IMReplaceInstanceMethod(centerClass, @selector(setDelegate:), (IMP)hook_setDelegate, (IMP *)&orig_setDelegate);
        if (installed) IMHookNotificationDelegate(UNUserNotificationCenter.currentNotificationCenter.delegate);
        [IMState shared].notificationHookInstalled = installed;
        IMLog(@"notification hook installed = %d", installed);
    });
    return installed;
}

@end
