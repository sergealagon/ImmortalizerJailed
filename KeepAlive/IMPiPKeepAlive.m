//
//  IMPiPKeepAlive.m
//  ImmortalizerJailed
//
//  Visible Picture-in-Picture keepalive for apps that need to keep rendering.
//  iOS 15+ uses the video-call PiP API; iOS 14 is reported unavailable.
//

#import "IMPiPKeepAlive.h"
#import "IMState.h"
#import "IMKeepAlive.h"
#import "IMLog.h"
#import "IMUI.h"
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>

@interface IMPiPKeepAlive () <AVPictureInPictureControllerDelegate>
@property (nonatomic, strong, nullable) UIView *sourceView;
@property (nonatomic, strong, nullable) UIView *contentView;
@property (nonatomic, strong, nullable) UIImageView *snapshotView;
@property (nonatomic, strong, nullable) AVPictureInPictureController *controller;
@property (nonatomic, strong, nullable) NSTimer *snapshotTimer;
@property (nonatomic, assign) BOOL shouldRun;
@property (nonatomic, assign) BOOL starting;
@property (nonatomic, assign) NSInteger startAttempts;
@property (nonatomic, assign, readwrite) BOOL unavailableThisSession;
@end

@implementation IMPiPKeepAlive

- (BOOL)running {
    return self.controller.isPictureInPictureActive;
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
        state.lastError = @"Picture in Picture needs the audio background mode.";
        IMLog(@"PiP unavailable: no audio background mode");
        return NO;
    }

    if (@available(iOS 15.0, *)) {
        if (![AVPictureInPictureController isPictureInPictureSupported]) {
            state.lastError = @"Picture in Picture is not supported on this device.";
            IMLog(@"PiP unavailable: not supported");
            return NO;
        }

        if (self.unavailableThisSession) {
            IMLog(@"PiP unavailable after repeated failures");
            return NO;
        }

        self.shouldRun = YES;
        if (self.controller.isPictureInPictureActive) return YES;
        if (self.starting) return YES;
        [self buildSourceViewIfNeeded];
        [self buildControllerIfNeeded];

        if (!self.controller) {
            state.lastError = @"Picture in Picture could not be prepared.";
            IMLog(@"PiP unavailable: controller could not be built");
            return NO;
        }
        if (self.startAttempts >= 3 && !self.controller.isPictureInPictureActive) {
            IMLog(@"PiP retry limit reached");
            return NO;
        }

        [self startPictureInPicture];
        return YES;
    }

    state.lastError = @"Picture in Picture requires iOS 15 or newer.";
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

    self.shouldRun = NO;
    self.starting = NO;
    self.startAttempts = 0;
    [self.snapshotTimer invalidate];
    self.snapshotTimer = nil;

    if (@available(iOS 15.0, *)) {
        if (self.controller.isPictureInPictureActive) {
            [self.controller stopPictureInPicture];
        }
    }

    self.controller = nil;
    [self.sourceView removeFromSuperview];
    self.sourceView = nil;
    self.contentView = nil;
    self.snapshotView = nil;
    [IMState shared].pictureInPictureRunning = NO;
}

- (void)resetAvailability {
    self.unavailableThisSession = NO;
    self.starting = NO;
    self.startAttempts = 0;
}

- (void)buildSourceViewIfNeeded {
    if (self.sourceView) return;

    UIWindow *window = IMKeyWindow();
    if (!window) {
        IMLog(@"PiP source view has no window yet");
        return;
    }

    UIView *source = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 2, 2)];
    source.backgroundColor = UIColor.clearColor;
    source.alpha = 0.02;
    source.userInteractionEnabled = NO;
    [window addSubview:source];
    self.sourceView = source;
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

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(12, 12, 220, 20)];
        label.text = [NSString stringWithFormat:@"%@ • Immortalized", IMState.shared.appName];
        label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        label.textColor = UIColor.whiteColor;
        label.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleRightMargin;
        [content addSubview:label];

        self.contentView = content;
        self.snapshotView = snapshot;

        AVPictureInPictureVideoCallViewController *viewController =
            [[AVPictureInPictureVideoCallViewController alloc] init];
        viewController.preferredContentSize = CGSizeMake(320, 180);
        content.frame = viewController.view.bounds;
        [viewController.view addSubview:content];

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
        self.controller = controller;
        IMLog(@"PiP controller built");
    }
}

- (void)startPictureInPicture {
    if (!self.controller) return;
    if (self.controller.isPictureInPictureActive) return;
    if (self.starting) return;
    if (!self.controller.isPictureInPicturePossible) {
        IMLog(@"PiP not possible yet (attempt %ld)", (long)self.startAttempts);
    }
    self.starting = YES;
    self.startAttempts += 1;
    [self.controller startPictureInPicture];
    [self startSnapshotTimer];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.starting) return;
        if (self.controller.isPictureInPictureActive) return;
        self.starting = NO;
        IMLog(@"PiP start timed out");
    });
}

- (void)startSnapshotTimer {
    [self.snapshotTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.snapshotTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf captureSnapshot];
    }];
    [self captureSnapshot];
}

- (void)captureSnapshot {
    if (!self.shouldRun) return;
    if (!self.snapshotView) return;

    UIWindow *window = IMKeyWindow();
    if (!window || window.bounds.size.width <= 1 || window.bounds.size.height <= 1) return;

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
    }];
    if (image) self.snapshotView.image = image;
}

#pragma mark - AVPictureInPictureControllerDelegate

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)pictureInPictureController {
    IMLog(@"PiP started");
    self.starting = NO;
    self.startAttempts = 0;
    [IMState shared].pictureInPictureRunning = YES;
    [IMState shared].lastError = nil;
}

- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)pictureInPictureController {
    IMLog(@"PiP stopped");
    [IMState shared].pictureInPictureRunning = NO;

    // If we did not stop it ourselves, the user closed the window. Do not
    // reopen it automatically, but do move the keepalive down the ladder.
    if (self.shouldRun) {
        self.shouldRun = NO;
        self.unavailableThisSession = YES;
        [[IMKeepAlive shared] reevaluate];
    }
}

- (void)pictureInPictureController:(AVPictureInPictureController *)pictureInPictureController
    failedToStartPictureInPictureWithError:(NSError *)error {
    IMLog(@"PiP failed to start: %@", error.localizedDescription);
    self.starting = NO;
    [IMState shared].pictureInPictureRunning = NO;

    if (self.shouldRun && self.startAttempts < 3) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self startPictureInPicture];
        });
        return;
    }

    // Give up on PiP for this background session so IMKeepAlive can move down
    // the fallback ladder instead of retrying a strategy that cannot start.
    self.unavailableThisSession = YES;
    [self stop];
    [IMState shared].lastError = [NSString stringWithFormat:@"PiP: %@", error.localizedDescription];
    [[IMKeepAlive shared] reevaluate];
}

@end
