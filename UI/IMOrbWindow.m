#import "IMStrings.h"
//
//  IMOrbWindow.m
//  ImmortalizerJailed
//
//  "Instrument" orb: a restrained material control with a status ring, drag to
//  move, tap to toggle, long-press for the control sheet, auto-dock to a grip.
//

#import "IMOrbWindow.h"
#import "IMControlSheetViewController.h"
#import "IMDiagnosticsSheetViewController.h"
#import "IMStatusCapsule.h"
#import "IMTheme.h"
#import "IMUI.h"
#import "IMState.h"
#import "IMKeepAlive.h"
#import "IMLog.h"

static const CGFloat kIMOrbSize = 56.0;
static const CGFloat kIMOrbVisualSize = 48.0;
static const CGFloat kIMOrbMargin = 14.0;

@interface IMOrbWindow () <UIAdaptivePresentationControllerDelegate>
@property (nonatomic, strong) UIView *orbContainer;
@property (nonatomic, strong) UIVisualEffectView *orbMaterial;
@property (nonatomic, strong) CAShapeLayer *ringLayer;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UIView *badgeView;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIView *handleView;
@property (nonatomic, strong) UIView *handleGrip;
@property (nonatomic, strong) NSTimer *dockTimer;
@property (nonatomic, assign) BOOL docked;
@property (nonatomic, assign) BOOL dragging;
@property (nonatomic, assign) NSInteger attachAttempts;
@property (nonatomic, assign) BOOL didWarnAudioMode;
@end

@implementation IMOrbWindow

+ (IMOrbWindow *)shared {
    static IMOrbWindow *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[IMOrbWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    });
    return shared;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.windowLevel = UIWindowLevelAlert + 1;
        self.backgroundColor = UIColor.clearColor;

        UIViewController *root = [[UIViewController alloc] init];
        root.view.backgroundColor = UIColor.clearColor;
        self.rootViewController = root;

        self.hidden = YES;
        [self buildOrb];
        [self observe];
        [self refresh];
    }
    return self;
}

- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)canBecomeFocused {
    return NO;
}

#pragma mark - Build

- (void)buildOrb {
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kIMOrbSize, kIMOrbSize)];
    container.backgroundColor = UIColor.clearColor;
    container.isAccessibilityElement = YES;
    container.accessibilityTraits = UIAccessibilityTraitButton;
    container.accessibilityLabel = IMLocalized(@"Immortalizer");
    container.accessibilityHint = IMLocalized(@"Double tap to toggle. Long press or use the actions rotor for settings.");
    container.accessibilityCustomActions = @[
        [[UIAccessibilityCustomAction alloc] initWithName:IMLocalized(@"Open settings") target:self selector:@selector(accessibilityOpenSettings)],
    ];
    container.layer.shadowColor = UIColor.blackColor.CGColor;
    container.layer.shadowOpacity = 0.18;
    container.layer.shadowRadius = 12;
    container.layer.shadowOffset = CGSizeMake(0, 4);
    [self.rootViewController.view addSubview:container];
    self.orbContainer = container;

    UIVisualEffectView *material = [IMTheme materialViewWithStyle:UIBlurEffectStyleSystemUltraThinMaterial cornerRadius:kIMOrbVisualSize / 2.0];
    material.frame = CGRectMake((kIMOrbSize - kIMOrbVisualSize) / 2.0,
                                (kIMOrbSize - kIMOrbVisualSize) / 2.0,
                                kIMOrbVisualSize, kIMOrbVisualSize);
    material.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    material.layer.borderWidth = 0.5;
    material.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.18].CGColor;
    [container addSubview:material];
    self.orbMaterial = material;
    container.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:material.frame].CGPath;

    CAShapeLayer *ring = [CAShapeLayer layer];
    ring.frame = container.bounds;
    CGRect ringRect = CGRectInset(material.frame, 2.5, 2.5);
    ring.path = [UIBezierPath bezierPathWithOvalInRect:ringRect].CGPath;
    ring.fillColor = UIColor.clearColor.CGColor;
    ring.strokeColor = IMTheme.accent.CGColor;
    ring.lineWidth = 2.0;
    ring.lineCap = kCALineCapRound;
    ring.strokeStart = 0.0;
    ring.strokeEnd = 0.0;
    [container.layer addSublayer:ring];
    self.ringLayer = ring;

    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 22, 22)];
    icon.center = CGPointMake(kIMOrbSize / 2.0, kIMOrbSize / 2.0);
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.tintColor = IMTheme.accent;
    icon.image = [UIImage systemImageNamed:@"hourglass.tophalf.fill"];
    [container addSubview:icon];
    self.iconView = icon;

    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(kIMOrbSize - 18, 0, 18, 18)];
    badge.backgroundColor = IMTheme.warning;
    badge.layer.cornerRadius = 9;
    badge.layer.borderWidth = 2;
    badge.layer.borderColor = UIColor.systemBackgroundColor.CGColor;
    badge.hidden = YES;
    [container addSubview:badge];
    self.badgeView = badge;

    UILabel *badgeLabel = [[UILabel alloc] initWithFrame:badge.bounds];
    badgeLabel.text = @"!";
    badgeLabel.textAlignment = NSTextAlignmentCenter;
    badgeLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
    badgeLabel.textColor = UIColor.whiteColor;
    [badge addSubview:badgeLabel];
    self.badgeLabel = badgeLabel;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [container addGestureRecognizer:pan];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    [container addGestureRecognizer:tap];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.45;
    [container addGestureRecognizer:longPress];

    UIView *handle = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 28, 56)];
    handle.backgroundColor = UIColor.clearColor;
    handle.hidden = YES;
    handle.alpha = 0;
    handle.isAccessibilityElement = YES;
    handle.accessibilityTraits = UIAccessibilityTraitButton;
    handle.accessibilityLabel = IMLocalized(@"Immortalizer grip");
    handle.accessibilityHint = IMLocalized(@"Double tap to show the control.");
    handle.accessibilityCustomActions = @[
        [[UIAccessibilityCustomAction alloc] initWithName:IMLocalized(@"Open settings") target:self selector:@selector(accessibilityOpenSettings)],
    ];
    [self.rootViewController.view addSubview:handle];
    self.handleView = handle;

    UIVisualEffectView *handleMaterial = [IMTheme materialViewWithStyle:UIBlurEffectStyleSystemThinMaterial cornerRadius:4];
    handleMaterial.frame = CGRectMake((28 - 8) / 2.0, (56 - 46) / 2.0, 8, 46);
    handleMaterial.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [handle addSubview:handleMaterial];

    UIView *grip = [[UIView alloc] initWithFrame:CGRectMake((28 - 2) / 2.0, (56 - 24) / 2.0, 2, 24)];
    grip.backgroundColor = UIColor.tertiaryLabelColor;
    grip.layer.cornerRadius = 1;
    grip.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [handle addSubview:grip];
    self.handleGrip = grip;

    UIPanGestureRecognizer *handlePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleHandlePan:)];
    [handle addGestureRecognizer:handlePan];

    UITapGestureRecognizer *handleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(undockOrb)];
    [handle addGestureRecognizer:handleTap];

    container.center = CGPointMake(self.bounds.size.width - kIMOrbVisualSize / 2.0 - kIMOrbMargin, 170);
    [self updateHandlePosition];
}

#pragma mark - Window lifecycle

- (void)showOrb {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showOrb];
        });
        return;
    }

    [self attachToActiveScene];
    self.hidden = NO;
    [self refresh];
    [self startDockTimer];
}

- (void)attachToActiveScene {
    UIWindowScene *best = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState == UISceneActivationStateForegroundActive) {
            best = windowScene;
            break;
        }
        if (!best && windowScene.activationState == UISceneActivationStateForegroundInactive) {
            best = windowScene;
        }
    }

    if (best) {
        if (self.windowScene != best) {
            self.windowScene = best;
            IMLog(@"orb attached to scene %@", best.session.persistentIdentifier ?: @"(scene)");
        }
        CGRect sceneBounds = best.coordinateSpace.bounds;
        if (!CGRectEqualToRect(self.frame, sceneBounds)) {
            self.frame = sceneBounds;
        }
        self.attachAttempts = 0;
        return;
    }

    if (self.attachAttempts < 20) {
        self.attachAttempts += 1;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self attachToActiveScene];
        });
    }
}

- (void)observe {
    [UIDevice.currentDevice beginGeneratingDeviceOrientationNotifications];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(stateChanged:) name:IMStateDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(stateChanged:) name:IMLanguageDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(sheetDismissed:) name:IMSheetDidDismissNotification object:nil];
    [center addObserver:self selector:@selector(sceneActivated:) name:UISceneDidActivateNotification object:nil];
    [center addObserver:self selector:@selector(appActivated:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(appActivated:) name:UIApplicationWillEnterForegroundNotification object:nil];
    [center addObserver:self selector:@selector(orientationChanged:) name:UIDeviceOrientationDidChangeNotification object:nil];
}

- (void)stateChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refresh];
    });
}

- (void)sheetDismissed:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self showOrb];
    });
}

- (void)sceneActivated:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self attachToActiveScene];
        [self refresh];
    });
}

- (void)appActivated:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self attachToActiveScene];
        [self refresh];
    });
}

- (void)orientationChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.windowScene) {
            CGRect sceneBounds = self.windowScene.coordinateSpace.bounds;
            if (!CGRectEqualToRect(self.frame, sceneBounds)) self.frame = sceneBounds;
        }
        [self clampOrb];
        [self updateHandlePosition];
    });
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self clampOrb];
    [self updateHandlePosition];
}

#pragma mark - Appearance

- (void)refresh {
    self.orbContainer.accessibilityLabel = IMLocalized(@"Immortalizer");
    self.orbContainer.accessibilityHint = IMLocalized(@"Double tap to toggle. Long press or use the actions rotor for settings.");
    self.orbContainer.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc] initWithName:IMLocalized(@"Open settings") target:self selector:@selector(accessibilityOpenSettings)]];
    self.handleView.accessibilityLabel = IMLocalized(@"Immortalizer grip");
    self.handleView.accessibilityHint = IMLocalized(@"Double tap to show the control.");
    self.handleView.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc] initWithName:IMLocalized(@"Open settings") target:self selector:@selector(accessibilityOpenSettings)]];
    IMState *state = IMState.shared;
    BOOL enabled = state.enabled;

    UIColor *tint = enabled ? IMTheme.accent : IMTheme.secondaryLabel;
    self.iconView.tintColor = tint;
    self.iconView.image = [UIImage systemImageNamed:(enabled ? @"hourglass.bottomhalf.fill" : @"hourglass.tophalf.fill")];

    BOOL warning = enabled && !state.hasAudioMode;
    BOOL error = enabled && state.lastError.length > 0;

    self.ringLayer.strokeColor = (enabled ? (warning ? IMTheme.warning : tint) : UIColor.clearColor).CGColor;
    self.ringLayer.strokeEnd = enabled ? 1.0 : 0.0;
    [self updateRingAnimation];

    self.badgeView.hidden = !(warning || error);
    self.badgeView.backgroundColor = error ? IMTheme.danger : IMTheme.warning;
    self.badgeLabel.text = @"!";
    self.orbContainer.accessibilityValue = enabled ? IMLocalized(@"Immortalized") : IMLocalized(@"At rest");

    if (warning && !self.didWarnAudioMode && !self.hidden && self.window) {
        self.didWarnAudioMode = YES;
        [self showCapsuleTitle:IMLocalized(@"Audio mode missing")
                      subtitle:IMLocalized(@"Add UIBackgroundModes = audio for reliable keepalive")
                          icon:@"exclamationmark.triangle.fill"
                         style:IMStatusStyleWarning
                   actionTitle:IMLocalized(@"Fix")
                        action:^{
                            [self presentControlSheet];
                        }];
    }
}

- (void)updateRingAnimation {
    [self.ringLayer removeAnimationForKey:@"pulse"];
    IMState *state = IMState.shared;
    if (!state.enabled || IMTheme.reduceMotion) return;

    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    pulse.fromValue = @0.22;
    pulse.toValue = @1.0;
    pulse.duration = 1.7;
    pulse.autoreverses = YES;
    pulse.repeatCount = HUGE_VALF;
    pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.ringLayer addAnimation:pulse forKey:@"pulse"];
}

- (void)showCapsuleTitle:(NSString *)title
                subtitle:(NSString *)subtitle
                    icon:(NSString *)icon
                   style:(IMStatusStyle)style
             actionTitle:(NSString *)actionTitle
                  action:(void (^)(void))action {
    [IMStatusCapsuleView showInView:self.rootViewController.view
                              title:title
                           subtitle:subtitle
                               icon:icon
                              style:style
                        actionTitle:actionTitle
                             action:action
                           duration:3.0];
}

#pragma mark - Geometry

- (void)clampOrb {
    CGFloat half = kIMOrbVisualSize / 2.0;
    CGFloat minX = half + kIMOrbMargin;
    CGFloat maxX = self.bounds.size.width - half - kIMOrbMargin;
    CGFloat minY = half + 56.0;
    CGFloat maxY = self.bounds.size.height - half - 72.0;

    CGPoint center = self.orbContainer.center;
    center.x = MAX(minX, MIN(maxX, center.x));
    center.y = MAX(minY, MIN(maxY, center.y));
    self.orbContainer.center = center;
}

- (void)updateHandlePosition {
    if (!self.docked) return;
    BOOL isLeft = self.orbContainer.center.x < self.bounds.size.width / 2.0;
    CGFloat x = isLeft ? 4.0 : self.bounds.size.width - 4.0;
    self.handleView.center = CGPointMake(x, self.orbContainer.center.y);
}

- (void)snapOrb {
    CGFloat half = kIMOrbVisualSize / 2.0;
    BOOL isLeft = self.orbContainer.center.x < self.bounds.size.width / 2.0;
    CGPoint center = self.orbContainer.center;
    center.x = isLeft ? half + kIMOrbMargin : self.bounds.size.width - half - kIMOrbMargin;
    center.y = MAX(half + 56.0, MIN(self.bounds.size.height - half - 72.0, center.y));

    [UIView animateWithDuration:(IMTheme.reduceMotion ? 0.0 : 0.34) delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.3 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.orbContainer.center = center;
    } completion:nil];
}

#pragma mark - Dock

- (void)startDockTimer {
    [self.dockTimer invalidate];
    if (self.docked) return;
    self.dockTimer = [NSTimer scheduledTimerWithTimeInterval:4.0 target:self selector:@selector(dockOrb) userInfo:nil repeats:NO];
}

- (void)resetDockTimer {
    if (self.docked) return;
    [self.dockTimer invalidate];
    [self startDockTimer];
}

- (void)dockOrb {
    if (self.docked || self.dragging || self.hidden) return;
    self.docked = YES;

    [self updateHandlePosition];
    self.handleView.hidden = NO;
    self.handleView.alpha = 0;

    [UIView animateWithDuration:(IMTheme.reduceMotion ? 0.0 : 0.26) animations:^{
        self.orbContainer.alpha = 0;
        self.orbContainer.transform = CGAffineTransformMakeScale(0.6, 0.6);
        self.handleView.alpha = 1;
    } completion:^(BOOL finished) {
        if (self.docked) self.orbContainer.hidden = YES;
    }];
}

- (void)undockOrb {
    if (!self.docked) return;
    self.docked = NO;
    self.orbContainer.hidden = NO;

    BOOL isLeft = self.handleView.center.x < self.bounds.size.width / 2.0;
    CGPoint center = self.handleView.center;
    center.x = isLeft
        ? kIMOrbVisualSize / 2.0 + kIMOrbMargin
        : self.bounds.size.width - kIMOrbVisualSize / 2.0 - kIMOrbMargin;
    self.orbContainer.center = center;

    [UIView animateWithDuration:(IMTheme.reduceMotion ? 0.0 : 0.26) animations:^{
        self.handleView.alpha = 0;
        self.orbContainer.alpha = 1;
        self.orbContainer.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) {
        if (!self.docked) self.handleView.hidden = YES;
        [self startDockTimer];
    }];
}

#pragma mark - Gestures

- (void)handlePan:(UIPanGestureRecognizer *)gesture {
    if (self.docked) return;
    [self resetDockTimer];

    CGPoint translation = [gesture translationInView:self];

    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.dragging = YES;
        [UIView animateWithDuration:0.16 animations:^{
            self.orbContainer.transform = CGAffineTransformMakeScale(1.08, 1.08);
        }];
    }

    CGPoint center = self.orbContainer.center;
    center.x += translation.x;
    center.y += translation.y;
    self.orbContainer.center = center;
    [gesture setTranslation:CGPointZero inView:self];

    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
        self.dragging = NO;
        [UIView animateWithDuration:0.16 animations:^{
            self.orbContainer.transform = CGAffineTransformIdentity;
        }];
        [self snapOrb];
        [self startDockTimer];
    }
}

- (void)handleHandlePan:(UIPanGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        [self undockOrb];
        self.dragging = YES;
        return;
    }

    CGPoint translation = [gesture translationInView:self];
    CGPoint center = self.orbContainer.center;
    center.x += translation.x;
    center.y += translation.y;
    self.orbContainer.center = center;
    [gesture setTranslation:CGPointZero inView:self];

    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
        self.dragging = NO;
        [self snapOrb];
        [self startDockTimer];
    }
}

- (void)handleTap:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized) return;

    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [haptic prepare];
    [haptic impactOccurred];

    IMState *state = IMState.shared;
    BOOL newValue = !state.enabled;
    [state setEnabled:newValue];
    [IMKeepAlive.shared reevaluate];
    [self refresh];

    if (newValue) {
        [self showCapsuleTitle:IMLocalized(@"Immortalized")
                      subtitle:(state.hasAudioMode ? IMLocalized(@"Background keepalive armed") : IMLocalized(@"Add audio background mode for reliability"))
                          icon:@"hourglass.bottomhalf.fill"
                         style:(state.hasAudioMode ? IMStatusStyleSuccess : IMStatusStyleWarning)
                   actionTitle:(state.hasAudioMode ? nil : IMLocalized(@"Fix"))
                        action:^{
                            [self presentControlSheet];
                        }];
    } else {
        [self showCapsuleTitle:IMLocalized(@"At rest")
                      subtitle:IMLocalized(@"This app may be suspended in the background")
                          icon:@"arrow.uturn.left.circle.fill"
                         style:IMStatusStyleInfo
                   actionTitle:nil
                        action:nil];
    }

    [self resetDockTimer];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
    [haptic prepare];
    [haptic impactOccurred];
    [self presentControlSheet];
}

- (BOOL)accessibilityOpenSettings {
    [self presentControlSheet];
    return YES;
}

#pragma mark - Sheets

- (UIViewController *)appTopViewController {
    UIViewController *top = IMTopViewController();
    return top ?: self.rootViewController;
}

- (void)presentControlSheet {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self presentControlSheet];
        });
        return;
    }

    UIViewController *presenter = [self appTopViewController];
    if (presenter.presentedViewController) return;

    IMControlSheetViewController *sheet = [[IMControlSheetViewController alloc] init];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:sheet];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;

    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *presentation = navigation.sheetPresentationController;
        presentation.detents = @[
            UISheetPresentationControllerDetent.mediumDetent,
            UISheetPresentationControllerDetent.largeDetent,
        ];
        presentation.prefersGrabberVisible = YES;
        presentation.preferredCornerRadius = 24;
    }

    self.hidden = YES;
    navigation.presentationController.delegate = self;
    [presenter presentViewController:navigation animated:YES completion:^{
        // If UIKit refused the presentation, do not leave the orb stranded.
        if (!presenter.presentedViewController) [self showOrb];
    }];
}

- (void)presentDiagnostics {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self presentDiagnostics];
        });
        return;
    }

    UIViewController *presenter = [self appTopViewController];
    if (presenter.presentedViewController) return;

    IMDiagnosticsSheetViewController *controller = [[IMDiagnosticsSheetViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    self.hidden = YES;
    navigation.presentationController.delegate = self;
    [presenter presentViewController:navigation animated:YES completion:^{
        // If UIKit refused the presentation, do not leave the orb stranded.
        if (!presenter.presentedViewController) [self showOrb];
    }];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    [self showOrb];
}

#pragma mark - Hit testing

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit || hit == self || hit == self.rootViewController.view) return nil;
    return hit;
}

@end
