//
//  IMTheme.h
//  ImmortalizerJailed
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface IMTheme : NSObject

+ (UIColor *)accent;
+ (UIColor *)warning;
+ (UIColor *)danger;
+ (UIColor *)success;
+ (UIColor *)cardBackground;
+ (UIColor *)elevatedBackground;
+ (UIColor *)separator;
+ (UIColor *)secondaryLabel;

+ (UIFont *)titleFont;
+ (UIFont *)headlineFont;
+ (UIFont *)bodyFont;
+ (UIFont *)captionFont;
+ (UIFont *)monoFont;

+ (BOOL)reduceTransparency;
+ (BOOL)reduceMotion;

+ (UIVisualEffectView *)materialViewWithStyle:(UIBlurEffectStyle)style cornerRadius:(CGFloat)radius;
+ (void)applyCardStyle:(UIView *)view;
+ (void)applyPillStyle:(UIView *)view;
+ (void)applyShadow:(CALayer *)layer;

@end

NS_ASSUME_NONNULL_END
