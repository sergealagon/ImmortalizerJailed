//
//  IMPiPKeepAlive.m
//  ImmortalizerJailed
//
//  Visible Picture-in-Picture keepalive for apps that need to keep rendering.
//  iOS 15+ uses the video-call PiP API; iOS 14 is reported unavailable.
//
//  PiP is armed while the app is in the foreground. iOS only allows the
//  controller to start during the foreground -> background transition, so the
//  source view and controller are built ahead of time and kept alive.
//

#import "IMPiPKeepAlive.h"
#import "IMState.h"
#import "IMKeepAlive.h"
#import "IMLog.h"
#import "IMUI.h"
#import "IMStrings.h"
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>

@interface IMPiPKeepAlive () <AVPictureInPictureControllerDelegate>
@property (nonatomic, strong, nullable) UIView *sourceView;
@property (nonatomic, strong, nullable) UIView *contentView;
@property (nonatomic, strong, nullable) UIImageView *snapshotView;
@property (nonatomic, strong, nullable) UILabel *statusLabel;
@property (nonatomic, strong, nullable) AVPictureInPictureController *controller;
// Kept as id so the class loads on iOS 14 without availability warnings.
@property (nonatomic, strong, nullable) id contentSource;
@property (nonatomic, strong, nullable) id contentViewController;
@property (nonatomic, strong, nullable) NSTimer *snapshotTimer;
@property (nonatomic, strong, nullable) NSTimer *startTimer;
@property (nonatomic, assign) BOOL shouldRun;
@property (nonatomic, assign) BOOL starting;
@property (nonatomic, assign) BOOL observingPossible;
@property (nonatomic, assign) NSInteger startAttempts;
@property (nonatomic, assign) NSInteger failureCount;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, assign, readwrite) BOOL unavailableThisSession;
@end

@implementation IMPiPKeepAlive

- (instancetype)init {
    if ((self = [super init])) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(languageChanged:) name:IMLanguageDidChangeNotification object:nil];
    }
    return self;
}
- (void)languageChanged:(NSNotification *)note {
    self.statusLabel.text = [NSString stringWithFormat:IMLocalized(@"%@ • Immortalized"), IMState.shared.appName];
    self.contentView.semanticContentAttribute = IMIsRightToLeft() ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self stopObservingPossible];
}

- (BOOL)running {
    return self.controller.isPictureInPictureActive;
}

#pragma mark - Preparation

- (BOOL)canPrepare {
    IMState *state = IMState.shared;
    if (!state.enabled) return NO;
    if (!state.pipEnabled) return NO;
    if (!state.hasAudioMode) return NO;
    if (!state.pipAvailable) return NO;
    if (self.unavailableThisSession) return NO;
    return YES;
}

- (void)prepare {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self prepare];
        });
        return;
    }

    if (![self canPrepare]) return;

    if (@available(iOS 15.0, *)) {
        if (![AVPictureInPictureController isPictureInPictureSupported]) return;
        [self buildSourceViewIfNeeded];
        [self buildControllerIfNeeded];
        [self startObservingPossible];
        IMState.shared.pictureInPicturePossible = self.controller.isPictureInPicturePossible;
        [self captureSnapshot];
        IMLog(@"PiP armed (possible=%d)", self.controller.isPictureInPicturePossible);
    }
}

- (BOOL)start {
    if (!NSThread.isMainThread) {
        __block BOOL result = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result = [self start];
        });
        return result;
    }

    IMState *state = IMState.shared;
    if (!state.hasAudioMode) {
        state.lastError = IMLocalized(@"Picture in Picture needs the audio background mode.");
        IMLog(@"PiP unavailable: no audio background mode");
        return NO;
    }

    if (@available(iOS 15.0, *)) {
        if (![AVPictureInPictureController isPictureInPictureSupported]) {
            state.lastError = IMLocalized(@"Picture in Picture is not supported on this device.");
            IMLog(@"PiP unavailable: not supported");
            return NO;
        }

        if (self.unavailableThisSession) {
            IMLog(@"PiP unavailable after repeated failures");
            return NO;
        }

        self.shouldRun = YES;
        [self prepare];

        if (self.controller.isPictureInPictureActive) return YES;
        if (self.starting) return YES;

        if (!self.controller) {
            state.lastError = IMLocalized(@"Picture in Picture could not be prepared.");
            IMLog(@"PiP unavailable: controller could not be built");
            return NO;
        }

        // The controller can report not-possible for a moment while the source
        // view settles. Poll instead of burning retries.
        [self captureSnapshot];
        [self attemptStart];
        return YES;
    }

    state.lastError = IMLocalized(@"Picture in Picture requires iOS 15 or newer.");
    IMLog(@"PiP unavailable: iOS < 15");
    return NO;
}

- (void)stop {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stop];
        });
        return;
    }

    self.generation += 1;
    self.shouldRun = NO;
    self.starting = NO;
    self.startAttempts = 0;
    self.failureCount = 0;
    [self.startTimer invalidate];
    self.startTimer = nil;
    [self.snapshotTimer invalidate];
    self.snapshotTimer = nil;

    IMState *state = IMState.shared;

    // Never tear down a running window while the app is backgrounded and PiP is
    // still the chosen strategy. The stop animation returns the window to the
    // source view (the middle of the screen) and it usually cannot be started
    // again from the background.
    BOOL keepRunning = self.controller.isPictureInPictureActive &&
                       state.enabled &&
                       state.physicalBackground &&
                       state.preferredStrategy == IMStrategyPiP;
    if (keepRunning) {
        IMLog(@"keeping active PiP while backgrounded");
        self.shouldRun = YES;
        return;
    }

    if (@available(iOS 15.0, *)) {
        if (self.controller.isPictureInPictureActive) {
            // When the app is coming back to the foreground, disarm auto-start
            // for the duration of the transition. Otherwise iOS can start the
            // window again while the app is still becoming active, and it then
            // floats over the app with a stale snapshot.
            BOOL returningToForeground = !state.physicalBackground;
            if (returningToForeground) {
                self.controller.canStartPictureInPictureAutomaticallyFromInline = NO;
            }
            [self.controller stopPictureInPicture];

            if (returningToForeground) {
                AVPictureInPictureController *stoppingController = self.controller;
                __weak typeof(self) weakSelf = self;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) self = weakSelf;
                    if (self.controller != stoppingController) return;
                    IMState *current = IMState.shared;
                    if (current.enabled && current.preferredStrategy == IMStrategyPiP && !self.unavailableThisSession) {
                        self.controller.canStartPictureInPictureAutomaticallyFromInline = YES;
                    }
                });
            }
        }
    }

    [IMState shared].pictureInPictureRunning = NO;

    // Keep the controller armed while PiP is still the chosen strategy so the
    // next background transition can start instantly. Tear it down otherwise.
    BOOL keepArmed = state.enabled && state.pipEnabled &&
                     state.preferredStrategy == IMStrategyPiP &&
                     !self.unavailableThisSession;
    if (!keepArmed) {
        [self teardown];
    }
}

// Closes the window on demand. Unlike -stop this bypasses the "keep an active
// PiP alive while backgrounded" guard, and marks PiP unavailable for this
// session so a background re-evaluate cannot immediately reopen it.
- (void)close {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self close];
        });
        return;
    }

    self.generation += 1;
    self.shouldRun = NO;
    self.unavailableThisSession = YES;
    self.starting = NO;
    self.startAttempts = 0;
    self.failureCount = 0;
    [self.startTimer invalidate];
    self.startTimer = nil;
    [self.snapshotTimer invalidate];
    self.snapshotTimer = nil;

    if (@available(iOS 15.0, *)) {
        if (self.controller.isPictureInPictureActive) {
            [self.controller stopPictureInPicture];
        }
    }

    IMLog(@"PiP closed manually");
    [self teardown];
}

- (void)teardown {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self teardown];
        });
        return;
    }

    self.generation += 1;
    self.shouldRun = NO;
    self.starting = NO;
    self.startAttempts = 0;
    self.failureCount = 0;
    [self.startTimer invalidate];
    self.startTimer = nil;
    [self.snapshotTimer invalidate];
    self.snapshotTimer = nil;
    [self stopObservingPossible];

    if (@available(iOS 15.0, *)) {
        self.controller.canStartPictureInPictureAutomaticallyFromInline = NO;
        if (self.controller.isPictureInPictureActive) {
            [self.controller stopPictureInPicture];
        }
    }

    self.controller = nil;
    self.contentSource = nil;
    self.contentViewController = nil;
    [self.sourceView removeFromSuperview];
    self.sourceView = nil;
    self.contentView = nil;
    self.snapshotView = nil;
    [IMState shared].pictureInPictureRunning = NO;
    [IMState shared].pictureInPicturePossible = NO;
}

- (void)resetAvailability {
    self.generation += 1;
    self.unavailableThisSession = NO;
    self.starting = NO;
    self.startAttempts = 0;
    self.failureCount = 0;
    [self.startTimer invalidate];
    self.startTimer = nil;
}

#pragma mark - Views

- (void)buildSourceViewIfNeeded {
    if (self.sourceView) {
        if (!self.sourceView.window) {
            // The window was replaced (scene reconnect); re-home the view.
            [self.sourceView removeFromSuperview];
            self.sourceView = nil;
        } else {
            return;
        }
    }

    UIWindow *window = IMKeyWindow();
    if (!window) {
        IMLog(@"PiP source view has no window yet");
        return;
    }

    // AVKit wants an inline, on-screen source view. It is also the view the
    // system shrinks into the floating window, so match the content size.
    UIView *host = window.rootViewController.view ?: window;
    if (host.bounds.size.width < 2 || host.bounds.size.height < 2) {
        IMLog(@"PiP source view host has no size yet");
        return;
    }

    CGSize size = CGSizeMake(160, 90);
    CGRect frame = CGRectMake((host.bounds.size.width - size.width) / 2.0,
                              (host.bounds.size.height - size.height) / 2.0,
                              size.width, size.height);
    UIView *source = [[UIView alloc] initWithFrame:frame];
    source.backgroundColor = UIColor.clearColor;
    source.opaque = NO;
    source.alpha = 1.0;
    source.hidden = NO;
    source.userInteractionEnabled = NO;
    source.clipsToBounds = YES;
    source.layer.cornerRadius = 18;
    source.layer.cornerCurve = kCACornerCurveContinuous;
    source.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                              UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [host addSubview:source];
    self.sourceView = source;
    IMLog(@"PiP source view added to %@ (%.0fx%.0f)", NSStringFromClass(host.class), size.width, size.height);
}

- (void)buildControllerIfNeeded {
    if (self.controller) return;
    if (!self.sourceView) return;

    if (@available(iOS 15.0, *)) {
        UIView *content = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 180)];
        content.backgroundColor = UIColor.blackColor;
        content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        UIImageView *snapshot = [[UIImageView alloc] initWithFrame:content.bounds];
        snapshot.contentMode = UIViewContentModeScaleAspectFill;
        snapshot.clipsToBounds = YES;
        snapshot.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [content addSubview:snapshot];

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(12, 12, 260, 20)];
        label.text = [NSString stringWithFormat:IMLocalized(@"%@ • Immortalized"), IMState.shared.appName];
        label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        label.textColor = UIColor.whiteColor;
        label.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleRightMargin;
        [content addSubview:label];
        self.statusLabel = label;
        content.semanticContentAttribute = IMIsRightToLeft() ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;

        self.contentView = content;
        self.snapshotView = snapshot;

        AVPictureInPictureVideoCallViewController *viewController =
            [[AVPictureInPictureVideoCallViewController alloc] init];
        viewController.preferredContentSize = CGSizeMake(320, 180);
        viewController.view.backgroundColor = UIColor.blackColor;
        content.translatesAutoresizingMaskIntoConstraints = NO;
        [viewController.view addSubview:content];
        [NSLayoutConstraint activateConstraints:@[
            [content.leadingAnchor constraintEqualToAnchor:viewController.view.leadingAnchor],
            [content.trailingAnchor constraintEqualToAnchor:viewController.view.trailingAnchor],
            [content.topAnchor constraintEqualToAnchor:viewController.view.topAnchor],
            [content.bottomAnchor constraintEqualToAnchor:viewController.view.bottomAnchor],
        ]];

        AVPictureInPictureControllerContentSource *source =
            [[AVPictureInPictureControllerContentSource alloc]
                initWithActiveVideoCallSourceView:self.sourceView
                             contentViewController:viewController];

        AVPictureInPictureController *controller =
            [[AVPictureInPictureController alloc] initWithContentSource:source];
        controller.delegate = self;
        if ([controller respondsToSelector:@selector(setCanStartPictureInPictureAutomaticallyFromInline:)]) {
            controller.canStartPictureInPictureAutomaticallyFromInline = YES;
        }

        self.contentViewController = viewController;
        self.contentSource = source;
        self.controller = controller;
        IMLog(@"PiP controller built");
    }
}

#pragma mark - Start attempts

- (void)attemptStart {
    if (!self.shouldRun) return;
    if (!self.controller) return;
    if (self.controller.isPictureInPictureActive) return;
    if (self.starting) return;

    if (!self.controller.isPictureInPicturePossible) {
        [self scheduleStartRetry];
        return;
    }

    self.generation += 1;
    self.starting = YES;
    IMLog(@"PiP starting (attempt %ld)", (long)self.startAttempts);
    [self.controller startPictureInPicture];
    [self startSnapshotTimer];

    NSUInteger generation = self.generation;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.generation != generation || !self.starting) return;
        if (self.controller.isPictureInPictureActive) return;
        IMLog(@"PiP start timed out");
        [self handleStartFailure:nil];
    });
}

- (void)scheduleStartRetry {
    if (self.startTimer) return;

    if (self.startAttempts >= 40) {
        IMLog(@"PiP never became possible");
        [self handleStartFailure:nil];
        return;
    }

    self.startAttempts += 1;
    __weak typeof(self) weakSelf = self;
    self.startTimer = [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:NO block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.startTimer = nil;
        [self attemptStart];
    }];
}

- (void)handleStartFailure:(nullable NSError *)error {
    self.starting = NO;
    self.startAttempts = 0;
    [self.startTimer invalidate];
    self.startTimer = nil;
    [IMState shared].pictureInPictureRunning = NO;

    self.failureCount += 1;
    if (error) {
        IMLog(@"PiP failed to start: %@", error.localizedDescription);
        [IMState shared].lastError = [NSString stringWithFormat:IMLocalized(@"PiP: %@"), error.localizedDescription];
    }

    if (self.shouldRun && self.failureCount < 3) {
        NSUInteger generation = self.generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (self.generation == generation) [self attemptStart];
        });
        return;
    }

    // Give up on PiP for this background session so IMKeepAlive can move down
    // the fallback ladder instead of retrying a strategy that cannot start.
    self.unavailableThisSession = YES;
    self.shouldRun = NO;
    [self teardown];
    if (!error) [IMState shared].lastError = IMLocalized(@"Picture in Picture could not start.");
    [[IMKeepAlive shared] reevaluate];
}

#pragma mark - Snapshot

- (void)startSnapshotTimer {
    [self.snapshotTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.snapshotTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf captureSnapshot];
    }];
    [self captureSnapshot];
}

- (void)captureSnapshot {
    if (!self.snapshotView) return;
    // Rendering a backgrounded (or resigning-active) app produces a black
    // frame. Freeze the last foreground snapshot instead of overwriting it.
    IMState *state = IMState.shared;
    if (state.physicalBackground || state.appInactive) return;

    UIWindow *window = IMKeyWindow();
    if (!window || window.bounds.size.width <= 1 || window.bounds.size.height <= 1) return;

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
    }];
    if (image) self.snapshotView.image = image;
}

#pragma mark - KVO

- (void)startObservingPossible {
    if (self.observingPossible || !self.controller) return;
    @try {
        [self.controller addObserver:self
                          forKeyPath:@"pictureInPicturePossible"
                             options:NSKeyValueObservingOptionNew
                             context:NULL];
        self.observingPossible = YES;
    } @catch (__unused NSException *exception) {
        IMLog(@"PiP possible KVO unavailable");
    }
}

- (void)stopObservingPossible {
    if (!self.observingPossible || !self.controller) {
        self.observingPossible = NO;
        return;
    }
    @try {
        [self.controller removeObserver:self forKeyPath:@"pictureInPicturePossible"];
    } @catch (__unused NSException *exception) {
    }
    self.observingPossible = NO;
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
    if ([keyPath isEqualToString:@"pictureInPicturePossible"]) {
        IMState *state = IMState.shared;
        state.pictureInPicturePossible = self.controller.isPictureInPicturePossible;
        IMLog(@"PiP possible = %d", state.pictureInPicturePossible);
        return;
    }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}

#pragma mark - AVPictureInPictureControllerDelegate

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)pictureInPictureController {
    if (pictureInPictureController != self.controller) return;
    IMLog(@"PiP started");
    self.shouldRun = YES;
    self.starting = NO;
    self.startAttempts = 0;
    self.failureCount = 0;
    [self.startTimer invalidate];
    self.startTimer = nil;
    [IMState shared].pictureInPictureRunning = YES;
    [IMState shared].lastError = nil;
}

- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)pictureInPictureController {
    if (pictureInPictureController != self.controller) return;
    IMLog(@"PiP stopped");
    [IMState shared].pictureInPictureRunning = NO;

    // If we did not stop it ourselves, the user closed the window (or tapped it
    // to return to the app). Do not reopen it automatically: destroy the
    // controller so `canStartPictureInPictureAutomaticallyFromInline` cannot
    // restart it during the foreground transition, then re-evaluate.
    if (self.shouldRun) {
        self.shouldRun = NO;
        self.unavailableThisSession = YES;
        if (@available(iOS 15.0, *)) {
            // Disarm immediately so the foreground transition cannot auto-start
            // the window again before the async teardown runs.
            self.controller.canStartPictureInPictureAutomaticallyFromInline = NO;
        }
        NSUInteger generation = self.generation;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.generation != generation || self.controller != pictureInPictureController) return;
            [self teardown];
            [[IMKeepAlive shared] reevaluate];
        });
    }
}

- (void)pictureInPictureController:(AVPictureInPictureController *)pictureInPictureController
    failedToStartPictureInPictureWithError:(NSError *)error {
    if (pictureInPictureController != self.controller) return;
    // A timeout may already have handled this attempt.
    if (!self.starting) {
        IMLog(@"PiP late failure ignored: %@", error.localizedDescription);
        return;
    }
    [self handleStartFailure:error];
}

@end
