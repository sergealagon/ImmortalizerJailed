//
//  IMTheme.m
//  ImmortalizerJailed
//

#import "IMTheme.h"

@implementation IMTheme

+ (UIColor *)accent { return UIColor.systemBlueColor; }
+ (UIColor *)warning { return UIColor.systemOrangeColor; }
+ (UIColor *)danger { return UIColor.systemRedColor; }
+ (UIColor *)success { return UIColor.systemGreenColor; }
+ (UIColor *)cardBackground { return UIColor.secondarySystemGroupedBackgroundColor; }
+ (UIColor *)elevatedBackground { return UIColor.tertiarySystemGroupedBackgroundColor; }
+ (UIColor *)separator { return UIColor.separatorColor; }
+ (UIColor *)secondaryLabel { return UIColor.secondaryLabelColor; }

+ (UIFont *)titleFont {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]];
}
+ (UIFont *)headlineFont {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
}
+ (UIFont *)bodyFont {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightRegular]];
}
+ (UIFont *)captionFont {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:12 weight:UIFontWeightRegular]];
}
+ (UIFont *)monoFont {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular]];
}

+ (BOOL)reduceTransparency { return UIAccessibilityIsReduceTransparencyEnabled(); }
+ (BOOL)reduceMotion { return UIAccessibilityIsReduceMotionEnabled(); }

+ (UIVisualEffectView *)materialViewWithStyle:(UIBlurEffectStyle)style cornerRadius:(CGFloat)radius {
    UIVisualEffectView *view;
    if ([self reduceTransparency]) {
        view = [[UIVisualEffectView alloc] initWithEffect:nil];
        view.backgroundColor = UIColor.secondarySystemBackgroundColor;
    } else {
        view = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:style]];
    }
    view.layer.cornerRadius = radius;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.clipsToBounds = YES;
    return view;
}

+ (void)applyCardStyle:(UIView *)view {
    view.backgroundColor = [self cardBackground];
    view.layer.cornerRadius = 16;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.layer.borderWidth = 0.5;
    view.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.4].CGColor;
}

+ (void)applyPillStyle:(UIView *)view {
    view.layer.cornerRadius = 9;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.clipsToBounds = YES;
}

+ (void)applyShadow:(CALayer *)layer {
    layer.shadowColor = UIColor.blackColor.CGColor;
    layer.shadowOpacity = 0.18;
    layer.shadowRadius = 12;
    layer.shadowOffset = CGSizeMake(0, 4);
}

@end
