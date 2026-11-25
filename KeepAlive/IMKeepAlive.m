//
//  IMKeepAlive.m
//  ImmortalizerJailed
//
//  Chooses and runs the best keepalive for the current app.
//

#import "IMKeepAlive.h"
#import "IMAudioKeepAlive.h"
#import "IMPiPKeepAlive.h"
#import "IMLocationKeepAlive.h"
#import "IMBluetoothKeepAlive.h"
#import "IMBackgroundTaskKeepAlive.h"
#import "IMLog.h"
#import <AVFoundation/AVFoundation.h>

@interface IMKeepAlive ()
@property (nonatomic, strong) IMAudioKeepAlive *audio;
@property (nonatomic, strong) IMPiPKeepAlive *pip;
@property (nonatomic, strong) IMLocationKeepAlive *location;
@property (nonatomic, strong) IMBluetoothKeepAlive *bluetooth;
@property (nonatomic, strong) IMBackgroundTaskKeepAlive *backgroundTask;
@property (nonatomic, assign, readwrite) IMStrategy activeStrategy;
@property (nonatomic, assign) IMStrategy lastPreferredStrategy;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *failedStrategies;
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
        _bluetooth = [[IMBluetoothKeepAlive alloc] init];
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

- (void)dealloc {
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
        if (strategy == IMStrategyPiP) {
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
    if (self.activeStrategy == IMStrategyNone &&
        !self.audio.running && !self.pip.running && !self.location.running &&
        !self.bluetooth.running && !self.backgroundTask.running) {
        return;
    }

    [self.audio stop];
    [self.pip stop];
    [self.location stop];
    [self.bluetooth stop];
    [self.backgroundTask stop];
    self.activeStrategy = IMStrategyNone;
    [IMState shared].silentAudioRunning = NO;
    [IMState shared].pictureInPictureRunning = NO;
    [IMState shared].locationRunning = NO;
    [IMState shared].bluetoothRunning = NO;
    [IMState shared].backgroundTaskRunning = NO;
}

- (BOOL)audioUsable {
    return IMState.shared.hasAudioMode;
}

- (BOOL)locationUsable {
    IMState *state = IMState.shared;
    return state.hasLocationMode && state.locationEnabled && state.locationUsageDeclared;
}

- (BOOL)bluetoothUsable {
    IMState *state = IMState.shared;
    return state.hasBluetoothMode && state.bluetoothEnabled && state.bluetoothUsageDeclared;
}

- (BOOL)pipUsable {
    IMState *state = IMState.shared;
    return state.pipEnabled && state.pipAvailable && state.hasAudioMode && !self.pip.unavailableThisSession;
}

- (BOOL)strategyRunning:(IMStrategy)strategy {
    switch (strategy) {
        case IMStrategyAppAudio: return IMState.shared.hasAudioMode;
        case IMStrategySilentAudio: return self.audio.running;
        case IMStrategyPiP: return self.pip.running;
        case IMStrategyLocation: return self.location.running;
        case IMStrategyBluetooth: return self.bluetooth.running;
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
    if ([self bluetoothUsable]) return IMStrategyBluetooth;
    return IMStrategyBackgroundTask;
}

- (BOOL)strategyUsable:(IMStrategy)strategy {
    switch (strategy) {
        case IMStrategyAuto: return YES;
        case IMStrategyAppAudio:
        case IMStrategySilentAudio: return [self audioUsable];
        case IMStrategyPiP: return [self pipUsable];
        case IMStrategyLocation: return [self locationUsable];
        case IMStrategyBluetooth: return [self bluetoothUsable];
        case IMStrategyBackgroundTask: return YES;
        case IMStrategyNone: return NO;
    }
    return NO;
}

- (void)applyStrategy:(IMStrategy)strategy {
    IMState *state = IMState.shared;
    if (strategy == IMStrategyNone) return;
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
        } else if (strategy == IMStrategyBluetooth && !self.bluetooth.running) {
            restarted = [self.bluetooth start];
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

    [self stopAll];
    self.activeStrategy = strategy;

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
        case IMStrategyBluetooth:
            started = [self.bluetooth start];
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
        @(IMStrategyBluetooth),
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
    } else if (strategy == IMStrategyBluetooth) {
        [IMBluetoothKeepAlive requestPermission];
    } else if (strategy == IMStrategyPiP) {
        [self.pip prepare];
    }
}

- (void)preparePiPIfNeeded {
    IMState *state = IMState.shared;
    if (!state.enabled) return;
    if (state.preferredStrategy != IMStrategyPiP) return;
    [self.pip prepare];
}

@end
