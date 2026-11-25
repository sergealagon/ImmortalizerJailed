//
//  IMStatusCapsule.h
//  ImmortalizerJailed
//

#import <UIKit/UIKit.h>
#import "IMUI.h"

NS_ASSUME_NONNULL_BEGIN

@interface IMStatusCapsuleView : UIView

+ (void)showInView:(UIView *)view
             title:(NSString *)title
          subtitle:(nullable NSString *)subtitle
              icon:(NSString *)iconName
             style:(IMStatusStyle)style
       actionTitle:(nullable NSString *)actionTitle
            action:(nullable void (^)(void))action
          duration:(NSTimeInterval)duration;

+ (void)dismiss;

@end

NS_ASSUME_NONNULL_END
