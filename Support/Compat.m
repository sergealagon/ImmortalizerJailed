//
//  Compat.m
//  ImmortalizerJailed
//

#import "Compat.h"
#import <dlfcn.h>
#import <sys/sysctl.h>
#import <UIKit/UIKit.h>

BOOL IMClassHasInstanceMethod(Class cls, SEL sel) {
    if (!cls || !sel) return NO;
    return class_getInstanceMethod(cls, sel) != NULL;
}

BOOL IMClassHasClassMethod(Class cls, SEL sel) {
    if (!cls || !sel) return NO;
    return class_getClassMethod(cls, sel) != NULL;
}

BOOL IMReplaceInstanceMethod(Class cls, SEL sel, IMP imp, IMP *original) {
    if (!cls || !sel || !imp) return NO;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    if (original) *original = method_getImplementation(method);
    method_setImplementation(method, imp);
    return YES;
}

BOOL IMReplaceClassMethod(Class cls, SEL sel, IMP imp, IMP *original) {
    if (!cls || !sel || !imp) return NO;
    Method method = class_getClassMethod(cls, sel);
    if (!method) return NO;
    if (original) *original = method_getImplementation(method);
    method_setImplementation(method, imp);
    return YES;
}

NSString *IMImagePathForAddress(void *address) {
    if (!address) return nil;

    static NSMutableDictionary<NSNumber *, NSString *> *cache = nil;
    static NSLock *cacheLock = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSMutableDictionary dictionary];
        cacheLock = [[NSLock alloc] init];
    });

    NSNumber *key = @((uintptr_t)address);
    [cacheLock lock];
    NSString *cached = cache[key];
    [cacheLock unlock];
    if (cached) return cached;

    Dl_info info;
    if (dladdr(address, &info) == 0 || !info.dli_fname) return nil;
    NSString *path = [NSString stringWithUTF8String:info.dli_fname];
    if (path) {
        [cacheLock lock];
        if (cache.count < 512) cache[key] = path;
        [cacheLock unlock];
    }
    return path;
}

BOOL IMAddressIsFromImages(void *address, NSArray<NSString *> *fragments) {
    NSString *path = IMImagePathForAddress(address);
    if (path.length == 0) return NO;
    for (NSString *fragment in fragments) {
        if (fragment.length && [path containsString:fragment]) return YES;
    }
    return NO;
}

NSString *IMHardwareModel(void) {
    static NSString *model = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        size_t size = 0;
        if (sysctlbyname("hw.machine", NULL, &size, NULL, 0) == 0 && size > 0) {
            char *buffer = malloc(size);
            if (buffer && sysctlbyname("hw.machine", buffer, &size, NULL, 0) == 0) {
                model = [NSString stringWithUTF8String:buffer];
            }
            free(buffer);
        }
        if (model.length == 0) model = UIDevice.currentDevice.model ?: @"unknown";
    });
    return model;
}

NSString *IMOSVersionString(void) {
    UIDevice *device = UIDevice.currentDevice;
    return [NSString stringWithFormat:@"%@ %@", device.systemName ?: @"iOS", device.systemVersion ?: @"?"];
}
