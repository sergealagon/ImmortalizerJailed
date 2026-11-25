//
//  Compat.h
//  ImmortalizerJailed
//
//  Small runtime helpers so every hook can fail soft on newer iOS versions.
//

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL IMClassHasInstanceMethod(Class _Nullable cls, SEL _Nullable sel);
FOUNDATION_EXPORT BOOL IMClassHasClassMethod(Class _Nullable cls, SEL _Nullable sel);

/// Replaces an instance method. Returns NO when the class or method is missing.
FOUNDATION_EXPORT BOOL IMReplaceInstanceMethod(Class _Nullable cls, SEL _Nullable sel, IMP imp, IMP _Nullable * _Nullable original);

/// Replaces a class method. Returns NO when the class or method is missing.
FOUNDATION_EXPORT BOOL IMReplaceClassMethod(Class _Nullable cls, SEL _Nullable sel, IMP imp, IMP _Nullable * _Nullable original);

/// Resolves an image path for a return address captured with __builtin_return_address(0).
FOUNDATION_EXPORT NSString * _Nullable IMImagePathForAddress(void * _Nullable address);

/// YES when the image at `address` matches one of the supplied path fragments.
FOUNDATION_EXPORT BOOL IMAddressIsFromImages(void * _Nullable address, NSArray<NSString *> *fragments);

/// Human readable hardware identifier, e.g. iPhone15,2.
FOUNDATION_EXPORT NSString *IMHardwareModel(void);

/// Human readable OS string, e.g. "iOS 17.0".
FOUNDATION_EXPORT NSString *IMOSVersionString(void);

NS_ASSUME_NONNULL_END
