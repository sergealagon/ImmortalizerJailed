//
//  IMUI.h
//  ImmortalizerJailed
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, IMStatusStyle) {
    IMStatusStyleInfo = 0,
    IMStatusStyleSuccess,
    IMStatusStyleWarning,
    IMStatusStyleError,
};

FOUNDATION_EXPORT NSNotificationName const IMSheetDidDismissNotification;

FOUNDATION_EXPORT UIWindow * _Nullable IMKeyWindow(void);
FOUNDATION_EXPORT UIViewController * _Nullable IMTopViewController(void);
FOUNDATION_EXPORT UIViewController * _Nullable IMVisibleViewController(UIViewController * _Nullable controller);

NS_ASSUME_NONNULL_END
