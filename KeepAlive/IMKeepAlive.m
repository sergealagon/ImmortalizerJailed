//
//  IMKeepAlive.m
//  ImmortalizerJailed
//
//  Chooses and runs the best keepalive for the current app.
//

#import "IMStrings.h"
#import "IMKeepAlive.h"
#import "IMAudioKeepAlive.h"
#import "IMPiPKeepAlive.h"
#import "IMLocationKeepAlive.h"
#import "IMBackgroundTaskKeepAlive.h"
#import "IMLog.h"
#import <AVFoundation/AVFoundation.h>

@interface IMKeepAlive ()
@property (nonatomic, strong) IMAudioKeepAlive *audio;
@property (nonatomic, strong) IMPiPKeepAlive *pip;
@property (nonatomic, strong) IMLocationKeepAlive *location;
@property (nonatomic, strong) IMBackgroundTaskKeepAlive *backgroundTask;
@property (nonatomic, assign, readwrite) IMStrategy activeStrategy;
@property (nonatomic, assign) IMStrategy lastPreferredStrategy;
@property (nonatomic, strong) NSTimer *healthTimer;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *failedStrategies;
- (void)stopAllExcept:(IMStrategy)keep;
- (void)preparePiPIfNeeded;
@end

@implementation IMKeepAlive

+ (IMKeepAlive *)shared {
    static IMKeepAlive *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[IMKeepAlive alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _audio = [[IMAudioKeepAlive alloc] init];
        _pip = [[IMPiPKeepAlive alloc] init];
        _location = [[IMLocationKeepAlive alloc] init];
        _backgroundTask = [[IMBackgroundTaskKeepAlive alloc] init];
        _activeStrategy = IMStrategyNone;
        _failedStrategies = [NSMutableSet set];
        _lastPreferredStrategy = IMState.shared.preferredStrategy;

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(stateChanged:)
                                                     name:IMStateDidChangeNotification
                                                   object:nil];

        // The key window may not exist yet at constructor time. Arm PiP once
        // the app has finished launching, with a couple of late retries for
        // slow launches.
        for (NSNumber *delay in @[@1.0, @3.0, @6.0]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                [self preparePiPIfNeeded];
            });
        }
    }
    return self;
}

- (void)strategyFailed:(IMStrategy)strategy message:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!IMState.shared.enabled || !IMState.shared.physicalBackground || self.activeStrategy != strategy) return;
        IMState.shared.lastError = message;
        [self.failedStrategies addObject:@(strategy)];
        // Explicit failure must also bypass PiP's normal background-stop guard.
        if (strategy == IMStrategyPiP) [self.pip teardown];
        [self stopAll];
        [self fallbackFrom:strategy];
    });
}

- (BOOL)appAudioUsable {
    NSString *category = AVAudioSession.sharedInstance.category;
    return IMState.shared.hasAudioMode && !self.audio.running && IMAudioSessionIsActive() &&
        ([category isEqualToString:AVAudioSessionCategoryPlayback] ||
         [category isEqualToString:AVAudioSessionCategoryPlayAndRecord]);
}

- (void)startHealthTimer {
    if (self.healthTimer) return;
    __weak typeof(self) weakSelf = self;
    self.healthTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        typeof(self) self = weakSelf;
        if (self.activeStrategy == IMStrategyAppAudio && ![self appAudioUsable]) {
            [self strategyFailed:IMStrategyAppAudio message:IMLocalized(@"App audio session is inactive; using a fallback.")];
        }
    }];
}

- (void)dealloc {
    [self.healthTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)stateChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self reevaluate];
    });
}

- (void)reevaluate {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reevaluate];
        });
        return;
    }

    IMState *state = IMState.shared;

    // A preference change invalidates the current ladder even if the running
    // strategy still works. Do this here (not only in stateChanged:) so the
    // synchronous reevaluate from the control sheet picks it up immediately.
    if (state.preferredStrategy != self.lastPreferredStrategy) {
        self.lastPreferredStrategy = state.preferredStrategy;
        IMLog(@"preferred strategy changed; resetting the keepalive ladder");
        [self.failedStrategies removeAllObjects];
        [self.pip resetAvailability];
        [self stopAll];
        if (state.preferredStrategy == IMStrategyPiP) {
            [self.pip prepare];
        } else {
            [self.pip teardown];
        }
    }

    if (!state.enabled) {
        [self stopAll];
        [self.pip teardown];
        [state setActiveStrategyValue:IMStrategyNone];
        return;
    }

    if (state.physicalBackground) {
        [self handleBackground];
        return;
    }

    // Give PiP a chance to start while the app is still foreground-inactive.
    // Starting it after DidEnterBackground is usually too late.
    if (state.appInactive) {
        IMStrategy strategy = [self resolveStrategy];
        if (strategy == IMStrategyPiP || strategy == IMStrategyLocation) {
            [self applyStrategy:strategy];
            return;
        }
    }

    [self handleForeground];
}

- (void)handleBackground {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self handleBackground];
        });
        return;
    }

    IMState *state = IMState.shared;
    if (!state.enabled) {
        [self stopAll];
        return;
    }

    [self startHealthTimer];
    IMStrategy strategy = [self resolveStrategy];
    [self applyStrategy:strategy];
}

- (void)handleForeground {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self handleForeground];
        });
        return;
    }

    [self stopAll];
    [self.failedStrategies removeAllObjects];
    [self.pip resetAvailability];
    [IMState shared].lastError = nil;
    [[IMState shared] setActiveStrategyValue:IMStrategyNone];
    [self preparePiPIfNeeded];
}

- (void)stopAll {
    [self.healthTimer invalidate];
    self.healthTimer = nil;
    [self stopAllExcept:IMStrategyNone];
}

// Stops every strategy except `keep`. Used when applying a strategy so an
// already-running PiP window (which can auto-start when the app backgrounds
// before our async reevaluate runs) is adopted instead of being stopped and
// restarted. Stopping it animates the window back to the source view and can
// make it impossible to start again while backgrounded.
- (void)stopAllExcept:(IMStrategy)keep {
    BOOL keepAudio = (keep == IMStrategyAppAudio ||
                      keep == IMStrategySilentAudio ||
                      keep == IMStrategyPiP);
    if (!keepAudio) [self.audio stop];
    if (keep != IMStrategyPiP) {
        if (self.pip.running) {
            IMLog(@"stopping PiP (keep=%ld, background=%d)",
                  (long)keep, IMState.shared.physicalBackground);
        }
        [self.pip stop];
    }
    if (keep != IMStrategyLocation && self.location.running) [self.location stop];
    if (keep != IMStrategyBackgroundTask && self.backgroundTask.running) [self.backgroundTask stop];

    IMState *state = IMState.shared;
    if (!keepAudio) state.silentAudioRunning = NO;
    if (keep != IMStrategyPiP) state.pictureInPictureRunning = NO;
    if (keep != IMStrategyLocation) state.locationRunning = NO;
    if (keep != IMStrategyBackgroundTask) state.backgroundTaskRunning = NO;

    if (keep == IMStrategyNone) {
        self.activeStrategy = IMStrategyNone;
    }
}

- (BOOL)audioUsable {
    return IMState.shared.hasAudioMode;
}

- (BOOL)locationUsable {
    IMState *state = IMState.shared;
    return state.hasLocationMode && state.locationEnabled && state.locationUsageDeclared;
}

- (BOOL)pipUsable {
    IMState *state = IMState.shared;
    return state.pipEnabled && state.pipAvailable && state.hasAudioMode && !self.pip.unavailableThisSession;
}

- (BOOL)strategyRunning:(IMStrategy)strategy {
    switch (strategy) {
        case IMStrategyAppAudio: return [self appAudioUsable];
        case IMStrategySilentAudio: return self.audio.running;
        case IMStrategyPiP: return self.pip.running;
        case IMStrategyLocation: return self.location.running;
        case IMStrategyBackgroundTask: return self.backgroundTask.running;
        case IMStrategyAuto:
        case IMStrategyNone:
            return NO;
    }
    return NO;
}

- (IMStrategy)resolveStrategy {
    IMState *state = IMState.shared;

    // Once a strategy is running for this background session, keep it. Without
    // this, a transient failure (an audio interruption, a route change) would
    // re-resolve to the same strategy and restart the whole ladder.
    if (state.physicalBackground &&
        self.activeStrategy != IMStrategyNone &&
        self.activeStrategy != IMStrategyAuto &&
        [self strategyRunning:self.activeStrategy]) {
        return self.activeStrategy;
    }

    IMStrategy preferred = state.preferredStrategy;

    if (preferred != IMStrategyAuto) {
        if ([self strategyUsable:preferred]) return preferred;
        IMLog(@"preferred strategy %@ is not usable, falling back",
              [state strategyName:preferred]);
    }

    if ([self audioUsable]) {
        return IMStrategySilentAudio;
    }
    if ([self locationUsable]) return IMStrategyLocation;
    return IMStrategyBackgroundTask;
}

- (BOOL)strategyUsable:(IMStrategy)strategy {
    switch (strategy) {
        case IMStrategyAuto: return YES;
        case IMStrategyAppAudio: return [self appAudioUsable];
        case IMStrategySilentAudio: return [self audioUsable];
        case IMStrategyPiP: return [self pipUsable];
        case IMStrategyLocation: return [self locationUsable];
        case IMStrategyBackgroundTask: return YES;
        case IMStrategyNone: return NO;
    }
    return NO;
}

- (void)applyStrategy:(IMStrategy)strategy {
    IMState *state = IMState.shared;
    if (strategy == IMStrategyNone) return;
    [self startHealthTimer];
    if ([self.failedStrategies containsObject:@(strategy)]) {
        IMLog(@"strategy %@ already failed this session, falling back",
              [state strategyName:strategy]);
        [self fallbackFrom:strategy];
        return;
    }

    if (self.activeStrategy == strategy) {
        // Still make sure the underlying strategy is running.
        BOOL restarted = YES;
        if (strategy == IMStrategySilentAudio && !self.audio.running) {
            restarted = [self.audio start];
        } else if (strategy == IMStrategyPiP && !self.pip.running) {
            restarted = [self.pip start];
        } else if (strategy == IMStrategyLocation && !self.location.running) {
            restarted = [self.location start];
        }
        if (!restarted) {
            if (strategy == IMStrategySilentAudio && self.audio.interrupted) {
                IMLog(@"silent audio is interrupted; keeping the strategy and waiting");
                return;
            }
            IMLog(@"strategy %@ stopped unexpectedly", [state strategyName:strategy]);
            [self.failedStrategies addObject:@(strategy)];
            [self fallbackFrom:strategy];
        }
        return;
    }

    // PiP can auto-start as soon as the app backgrounds, before our async
    // reevaluate runs. Adopt a running strategy instead of stopping and
    // restarting it; a stop would animate the window away and often prevent it
    // from starting again while the app is in the background.
    BOOL alreadyRunning = [self strategyRunning:strategy];
    [self stopAllExcept:strategy];
    self.activeStrategy = strategy;

    if (alreadyRunning) {
        IMLog(@"adopting already-running strategy %@", [state strategyName:strategy]);
        if (strategy == IMStrategyPiP && !self.audio.running) {
            [self.audio start];
        }
        [state setActiveStrategyValue:strategy];
        return;
    }

    BOOL started = YES;
    switch (strategy) {
        case IMStrategyAppAudio:
            IMLog(@"keepalive: app audio strategy (no silent engine)");
            break;
        case IMStrategySilentAudio:
            started = [self.audio start];
            break;
        case IMStrategyPiP:
            // Activate the audio session before asking for PiP; the video-call
            // PiP path expects an app that is already producing audio.
            [self.audio start];
            started = [self.pip start];
            break;
        case IMStrategyLocation:
            started = [self.location start];
            break;
        case IMStrategyBackgroundTask:
            [self.backgroundTask start];
            IMLog(@"keepalive: time-limited fallback, background execution is not guaranteed");
            break;
        case IMStrategyAuto:
        case IMStrategyNone:
            started = NO;
            break;
    }

    if (!started && strategy != IMStrategyNone) {
        if (strategy == IMStrategySilentAudio && self.audio.interrupted) {
            IMLog(@"silent audio is interrupted; keeping the strategy and waiting");
            [state setActiveStrategyValue:strategy];
            return;
        }
        IMLog(@"strategy %@ failed to start", [state strategyName:strategy]);
        [self.failedStrategies addObject:@(strategy)];
        [self fallbackFrom:strategy];
        return;
    }

    [state setActiveStrategyValue:strategy];
}

- (void)fallbackFrom:(IMStrategy)strategy {
    IMState *state = IMState.shared;
    IMStrategy fallback = IMStrategyNone;

    // Walk the ladder in order, skipping the strategy that just failed and
    // anything that is not usable for this app.
    NSArray<NSNumber *> *ladder = @[
        @(IMStrategySilentAudio),
        @(IMStrategyLocation),
        @(IMStrategyBackgroundTask),
    ];
    for (NSNumber *candidate in ladder) {
        IMStrategy value = (IMStrategy)candidate.integerValue;
        if (value == strategy) continue;
        if ([self.failedStrategies containsObject:candidate]) continue;
        if ([self strategyUsable:value]) {
            fallback = value;
            break;
        }
    }
    if (fallback == IMStrategyNone || [self.failedStrategies containsObject:@(fallback)]) {
        // Nothing left. Stop rather than recursing through failed strategies.
        IMLog(@"no usable keepalive strategy remains");
        [self stopAll];
        [state setActiveStrategyValue:IMStrategyNone];
        return;
    }

    IMLog(@"falling back from %@ to %@",
          [state strategyName:strategy], [state strategyName:fallback]);
    [self applyStrategy:fallback];
}

- (void)prepareStrategy:(IMStrategy)strategy {
    if (strategy == IMStrategyLocation) {
        [IMLocationKeepAlive requestPermission];
    } else if (strategy == IMStrategyPiP) {
        [self.pip prepare];
    }
}

- (void)closePictureInPicture {
    [self.pip close];
    [self reevaluate];
}

- (void)preparePiPIfNeeded {
    IMState *state = IMState.shared;
    if (!state.enabled) return;
    if (state.preferredStrategy != IMStrategyPiP) return;
    [self.pip prepare];
}

@end
