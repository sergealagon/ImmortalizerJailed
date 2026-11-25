//
//  IMStatusCapsule.m
//  ImmortalizerJailed
//

#import "IMStatusCapsule.h"
#import "IMTheme.h"
#import "IMLog.h"

static IMStatusCapsuleView *IMCurrentCapsule = nil;

@interface IMStatusCapsuleView () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIVisualEffectView *material;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UIView *iconContainer;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *actionButton;
@property (nonatomic, copy, nullable) void (^actionHandler)(void);
@property (nonatomic, assign) NSTimeInterval autoHide;
@end

@implementation IMStatusCapsuleView

+ (void)showInView:(UIView *)view
             title:(NSString *)title
          subtitle:(NSString *)subtitle
              icon:(NSString *)iconName
             style:(IMStatusStyle)style
       actionTitle:(NSString *)actionTitle
            action:(void (^)(void))action
          duration:(NSTimeInterval)duration {
    if (!view) return;

    [self dismiss];

    IMStatusCapsuleView *capsule = [[IMStatusCapsuleView alloc] initWithFrame:CGRectZero];
    capsule.actionHandler = action;
    capsule.autoHide = duration;
    [capsule buildWithTitle:title subtitle:subtitle icon:iconName style:style actionTitle:actionTitle];
    [view addSubview:capsule];
    IMLog(@"capsule: %@", title);
    [capsule installConstraintsInView:view];
    [capsule animateIn];
    IMCurrentCapsule = capsule;
}

+ (void)dismiss {
    if (!IMCurrentCapsule) return;
    [IMCurrentCapsule animateOut];
    IMCurrentCapsule = nil;
}

- (void)buildWithTitle:(NSString *)title
              subtitle:(NSString *)subtitle
                  icon:(NSString *)iconName
                 style:(IMStatusStyle)style
           actionTitle:(NSString *)actionTitle {
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.16;
    self.layer.shadowRadius = 18;
    self.layer.shadowOffset = CGSizeMake(0, 6);

    self.material = [IMTheme materialViewWithStyle:UIBlurEffectStyleSystemThickMaterial cornerRadius:18];
    self.material.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:self.material];

    UIColor *tint = [self colorForStyle:style];
    UIView *iconContainer = [[UIView alloc] initWithFrame:CGRectZero];
    iconContainer.translatesAutoresizingMaskIntoConstraints = NO;
    iconContainer.backgroundColor = [tint colorWithAlphaComponent:0.16];
    iconContainer.layer.cornerRadius = 14;
    [iconContainer.widthAnchor constraintEqualToConstant:28].active = YES;
    [iconContainer.heightAnchor constraintEqualToConstant:28].active = YES;

    UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:iconName]];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.tintColor = tint;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    [iconContainer addSubview:iconView];
    [NSLayoutConstraint activateConstraints:@[
        [iconView.centerXAnchor constraintEqualToAnchor:iconContainer.centerXAnchor],
        [iconView.centerYAnchor constraintEqualToAnchor:iconContainer.centerYAnchor],
        [iconView.widthAnchor constraintEqualToConstant:16],
        [iconView.heightAnchor constraintEqualToConstant:16],
    ]];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.numberOfLines = 1;
    titleLabel.adjustsFontForContentSizeCategory = YES;

    UILabel *subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    subtitleLabel.text = subtitle;
    subtitleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    subtitleLabel.textColor = IMTheme.secondaryLabel;
    subtitleLabel.numberOfLines = 2;
    subtitleLabel.adjustsFontForContentSizeCategory = YES;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subtitleLabel]];
    textStack.translatesAutoresizingMaskIntoConstraints = NO;
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 1;
    textStack.alignment = UIStackViewAlignmentLeading;
    subtitleLabel.hidden = subtitle.length == 0;

    NSMutableArray<UIView *> *arranged = [NSMutableArray arrayWithObjects:iconContainer, textStack, nil];

    if (actionTitle.length > 0) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.translatesAutoresizingMaskIntoConstraints = NO;
        [button setTitle:actionTitle forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        [button setTitleColor:tint forState:UIControlStateNormal];
        [button addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
        [arranged addObject:button];
        self.actionButton = button;
    }

    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:arranged];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    content.axis = UILayoutConstraintAxisHorizontal;
    content.alignment = UIStackViewAlignmentCenter;
    content.spacing = 10;
    [self addSubview:content];
    self.contentStack = content;
    self.iconContainer = iconContainer;
    self.iconView = iconView;
    self.titleLabel = titleLabel;
    self.subtitleLabel = subtitleLabel;

    [NSLayoutConstraint activateConstraints:@[
        [self.material.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.material.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.material.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.material.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

        [content.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12],
        [content.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
        [content.topAnchor constraintEqualToAnchor:self.topAnchor constant:10],
        [content.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
    ]];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [self addGestureRecognizer:pan];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissTapped)];
    tap.delegate = self;
    [self addGestureRecognizer:tap];
}

- (UIColor *)colorForStyle:(IMStatusStyle)style {
    switch (style) {
        case IMStatusStyleSuccess: return IMTheme.success;
        case IMStatusStyleWarning: return IMTheme.warning;
        case IMStatusStyleError: return IMTheme.danger;
        case IMStatusStyleInfo: return IMTheme.accent;
    }
    return IMTheme.accent;
}

- (void)installConstraintsInView:(UIView *)view {
    [NSLayoutConstraint activateConstraints:@[
        [self.centerXAnchor constraintEqualToAnchor:view.centerXAnchor],
        [self.topAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.topAnchor constant:12],
        [self.leadingAnchor constraintGreaterThanOrEqualToAnchor:view.leadingAnchor constant:16],
        [self.trailingAnchor constraintLessThanOrEqualToAnchor:view.trailingAnchor constant:-16],
    ]];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:18].CGPath;
}

- (void)animateIn {
    if (IMTheme.reduceMotion) {
        self.alpha = 1;
        self.transform = CGAffineTransformIdentity;
    } else {
        self.alpha = 0;
        self.transform = CGAffineTransformMakeTranslation(0, -16);
        [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.4 options:0 animations:^{
            self.alpha = 1;
            self.transform = CGAffineTransformIdentity;
        } completion:nil];
    }

    if (self.autoHide > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(self.autoHide * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (IMCurrentCapsule == self) [self animateOut];
        });
    }
}

- (void)animateOut {
    if (IMTheme.reduceMotion) {
        [self removeFromSuperview];
        if (IMCurrentCapsule == self) IMCurrentCapsule = nil;
        return;
    }

    [UIView animateWithDuration:0.22 animations:^{
        self.alpha = 0;
        self.transform = CGAffineTransformMakeTranslation(0, -12);
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
        if (IMCurrentCapsule == self) IMCurrentCapsule = nil;
    }];
}

- (void)actionTapped {
    void (^handler)(void) = self.actionHandler;
    [self animateOut];
    IMCurrentCapsule = nil;
    if (handler) handler();
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    // The action button handles its own tap. Letting the dismissal gesture
    // fire first would remove the capsule before the action animates.
    UIView *view = touch.view;
    while (view && ![view isKindOfClass:[UIControl class]]) view = view.superview;
    return view == nil;
}

- (void)dismissTapped {
    [self animateOut];
    IMCurrentCapsule = nil;
}

- (void)handlePan:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.superview];
    if (gesture.state == UIGestureRecognizerStateChanged) {
        self.transform = CGAffineTransformMakeTranslation(0, MIN(0, translation.y));
        self.alpha = MAX(0.2, 1.0 - fabs(translation.y) / 80.0);
    } else if (gesture.state == UIGestureRecognizerStateEnded) {
        if (translation.y < -24) {
            [self animateOut];
            IMCurrentCapsule = nil;
        } else {
            [UIView animateWithDuration:0.2 animations:^{
                self.transform = CGAffineTransformIdentity;
                self.alpha = 1;
            }];
        }
    }
}

@end
