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

// UIScrollView's default `touchesShouldCancelInContentView:` returns NO for
// UIControls, so a full-width tappable row swallows the pan and the sheet only
// scrolls when the drag starts in a margin. This subclass always lets the pan
// win; a tap still reaches the control because the pan only cancels once it
// actually begins.
@interface IMSheetScrollView : UIScrollView
@end

FOUNDATION_EXPORT UIWindow * _Nullable IMKeyWindow(void);
FOUNDATION_EXPORT UIViewController * _Nullable IMTopViewController(void);
FOUNDATION_EXPORT UIViewController * _Nullable IMVisibleViewController(UIViewController * _Nullable controller);

NS_ASSUME_NONNULL_END
