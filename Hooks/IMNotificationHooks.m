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
static NSMutableDictionary<NSString *, NSValue *> *IMOriginalWillPresentIMPs(void) {
    static NSMutableDictionary<NSString *, NSValue *> *imps = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        imps = [NSMutableDictionary dictionary];
    });
    return imps;
}

// Returns the class in the hierarchy that actually implements `sel`, so the
// original IMP is stored under the class that owns the method. This matters
// when two delegates inherit willPresent from the same superclass.
static Class IMClassOwningInstanceMethod(Class cls, SEL sel) {
    for (Class current = cls; current; current = class_getSuperclass(current)) {
        unsigned int count = 0;
        Method *methods = class_copyMethodList(current, &count);
        BOOL found = NO;
        for (unsigned int index = 0; index < count; index++) {
            if (method_getName(methods[index]) == sel) {
                found = YES;
                break;
            }
        }
        free(methods);
        if (found) return current;
    }
    return Nil;
}

static IMP IMOriginalWillPresentForObject(id object) {
    Class cls = [object class];
    IMP result = NULL;
    @synchronized (IMOriginalWillPresentIMPs()) {
        while (cls && !result) {
            NSValue *value = IMOriginalWillPresentIMPs()[NSStringFromClass(cls)];
            if (value) result = [value pointerValue];
            cls = class_getSuperclass(cls);
        }
    }
    return result;
}

typedef void (*IMWillPresentIMP)(id, SEL, UNUserNotificationCenter *, UNNotification *, void (^)(UNNotificationPresentationOptions));

static void hook_willPresent(id self, SEL _cmd, UNUserNotificationCenter *center, UNNotification *notification, void (^completionHandler)(UNNotificationPresentationOptions)) {
    IMState *state = IMState.shared;
    if (state.enabled && state.physicalBackground) {
        IMLog(@"forcing notification presentation while backgrounded");
        completionHandler(UNNotificationPresentationOptionBanner |
                          UNNotificationPresentationOptionList |
                          UNNotificationPresentationOptionSound |
                          UNNotificationPresentationOptionBadge);
        return;
    }

    IMP original = IMOriginalWillPresentForObject(self);
    if (original) {
        IMWillPresentIMP function = (IMWillPresentIMP)original;
        function(self, _cmd, center, notification, completionHandler);
        return;
    }

    completionHandler(UNNotificationPresentationOptionNone);
}

static void hook_setDelegate(id self, SEL _cmd, id<UNUserNotificationCenterDelegate> delegate) {
    if (orig_setDelegate) orig_setDelegate(self, _cmd, delegate);
    if (!delegate) return;

    Class delegateClass = [delegate class];
    SEL selector = @selector(userNotificationCenter:willPresentNotification:withCompletionHandler:);
    Class owner = IMClassOwningInstanceMethod(delegateClass, selector);
    Method method = class_getInstanceMethod(owner ?: delegateClass, selector);
    NSString *key = NSStringFromClass(owner ?: delegateClass);

    if (method) {
        IMP current = method_getImplementation(method);
        if (current == (IMP)hook_willPresent) return;
        @synchronized (IMOriginalWillPresentIMPs()) {
            IMOriginalWillPresentIMPs()[key] = [NSValue valueWithPointer:current];
        }
        method_setImplementation(method, (IMP)hook_willPresent);
        IMLog(@"hooked willPresent on %@", key);
        return;
    }

    struct objc_method_description description =
        protocol_getMethodDescription(@protocol(UNUserNotificationCenterDelegate), selector, NO, YES);
    const char *types = description.types ?: "v@:@@@?";
    if (class_addMethod(delegateClass, selector, (IMP)hook_willPresent, types)) {
        IMLog(@"added willPresent to %@", key);
    }
}

@implementation IMNotificationHooks

+ (BOOL)install {
    static BOOL installed = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class centerClass = NSClassFromString(@"UNUserNotificationCenter");
        installed = IMReplaceInstanceMethod(centerClass, @selector(setDelegate:), (IMP)hook_setDelegate, (IMP *)&orig_setDelegate);
        [IMState shared].notificationHookInstalled = installed;
        IMLog(@"notification hook installed = %d", installed);
    });
    return installed;
}

@end
