//
//  IMAudioKeepAlive.m
//  ImmortalizerJailed
//
//  One AVAudioEngine with a zero-filled source node. No base64 blob, no
//  per-second player recreation, no repeated setActive:YES.
//

#import "IMAudioKeepAlive.h"
#import "IMState.h"
#import "IMLog.h"
#import <AVFoundation/AVFoundation.h>

BOOL IMAudioSessionIsActive(void) {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (![session respondsToSelector:NSSelectorFromString(@"isActive")]) return NO;
    @try {
        id value = [session valueForKey:@"active"];
        return [value boolValue];
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

@interface IMAudioKeepAlive ()
@property (nonatomic, strong, nullable) AVAudioEngine *engine;
@property (nonatomic, strong, nullable) AVAudioSourceNode *sourceNode;
@property (nonatomic, strong, nullable) NSTimer *watchdog;
@property (nonatomic, assign) BOOL shouldRun;
@property (nonatomic, assign) NSInteger restartAttempts;
@property (nonatomic, assign, readwrite) BOOL interrupted;
@end

@implementation IMAudioKeepAlive

- (instancetype)init {
    self = [super init];
    if (self) {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserver:self selector:@selector(handleInterruption:) name:AVAudioSessionInterruptionNotification object:nil];
        [center addObserver:self selector:@selector(handleRouteChange:) name:AVAudioSessionRouteChangeNotification object:nil];
        [center addObserver:self selector:@selector(handleMediaServicesReset:) name:AVAudioSessionMediaServicesWereResetNotification object:nil];
        [center addObserver:self selector:@selector(handleConfigurationChange:) name:AVAudioEngineConfigurationChangeNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.watchdog invalidate];
}

- (BOOL)running {
    return self.engine.isRunning;
}

- (BOOL)start {
    if (!NSThread.isMainThread) {
        __block BOOL result = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            result = [self start];
        });
        return result;
    }

    self.shouldRun = YES;
    if (self.engine.isRunning) {
        [IMState shared].silentAudioRunning = YES;
        return YES;
    }
    return [self startEngine];
}

- (void)stop {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stop];
        });
        return;
    }

    self.shouldRun = NO;
    self.interrupted = NO;
    self.restartAttempts = 0;
    [self.watchdog invalidate];
    self.watchdog = nil;
    [self teardownEngine];
    [IMState shared].silentAudioRunning = NO;
}

- (BOOL)startEngine {
    // Activating the session during an interruption always fails. Report it
    // without marking the strategy broken; the interruption handler restarts
    // the engine when the system releases the session.
    if (self.interrupted) return NO;

    AVAudioSession *session = AVAudioSession.sharedInstance;
    NSError *error = nil;

    // If the app is already playing media, its session is active with a
    // playback category. Reusing it keeps the app's Now Playing metadata (and
    // therefore the lock-screen player) intact; re-setting the category and
    // re-activating here is what makes the lock-screen player disappear.
    NSString *existingCategory = session.category;
    BOOL reuseAppSession = IMAudioSessionIsActive() &&
        ([existingCategory isEqualToString:AVAudioSessionCategoryPlayback] ||
         [existingCategory isEqualToString:AVAudioSessionCategoryPlayAndRecord]);

    if (reuseAppSession) {
        IMLog(@"reusing the app's active audio session (%@)", existingCategory);
    } else {
        if (![session setCategory:AVAudioSessionCategoryPlayback
                             mode:AVAudioSessionModeDefault
                          options:AVAudioSessionCategoryOptionMixWithOthers
                            error:&error]) {
            IMLog(@"audio session category failed: %@", error.localizedDescription);
        }

        error = nil;
        if (![session setActive:YES error:&error]) {
            NSString *message = error.localizedDescription ?: @"unknown error";
            IMLog(@"audio session activation failed: %@", message);
            [IMState shared].lastError = [NSString stringWithFormat:@"Audio session: %@", message];
            return NO;
        }
    }

    [self teardownEngine];

    AVAudioEngine *engine = [[AVAudioEngine alloc] init];
    AVAudioSourceNode *source = [[AVAudioSourceNode alloc] initWithRenderBlock:^OSStatus(BOOL *isSilence, const AudioTimeStamp *timestamp, AVAudioFrameCount frameCount, AudioBufferList *outputData) {
        // Report the buffer as non-silent even though it is zero-filled. The
        // silence hint lets the audio system skip rendering, which can drop the
        // process out of the background-audio exemption.
        if (isSilence) *isSilence = NO;
        if (!outputData) return noErr;
        for (UInt32 index = 0; index < outputData->mNumberBuffers; index++) {
            AudioBuffer buffer = outputData->mBuffers[index];
            if (buffer.mData && buffer.mDataByteSize > 0) {
                memset(buffer.mData, 0, buffer.mDataByteSize);
            }
        }
        return noErr;
    }];

    [engine attachNode:source];
    [engine connect:source to:engine.mainMixerNode format:nil];
    [engine prepare];

    error = nil;
    if (![engine startAndReturnError:&error]) {
        NSString *message = error.localizedDescription ?: @"unknown error";
        IMLog(@"audio engine start failed: %@", message);
        [IMState shared].lastError = [NSString stringWithFormat:@"Audio engine: %@", message];
        [engine detachNode:source];
        return NO;
    }

    self.engine = engine;
    self.sourceNode = source;
    self.restartAttempts = 0;

    IMState *state = IMState.shared;
    state.silentAudioRunning = YES;
    state.audioCategory = session.category;
    state.lastError = nil;
    IMLog(@"silent audio engine started (%@)", session.category);
    [self startWatchdog];
    return YES;
}

- (void)teardownEngine {
    if (self.engine) {
        [self.engine stop];
        if (self.sourceNode) {
            [self.engine detachNode:self.sourceNode];
        }
    }
    self.engine = nil;
    self.sourceNode = nil;
    [IMState shared].silentAudioRunning = NO;
}

- (void)startWatchdog {
    [self.watchdog invalidate];
    __weak typeof(self) weakSelf = self;
    self.watchdog = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.shouldRun) return;
        if (self.interrupted) return;

        if (self.engine.isRunning) {
            // The engine can stay "running" after another app takes the audio
            // session. Re-activate so the process remains eligible to run.
            if (!IMAudioSessionIsActive()) {
                NSError *error = nil;
                if (![AVAudioSession.sharedInstance setActive:YES error:&error]) {
                    IMLog(@"audio session reactivation failed: %@", error.localizedDescription);
                }
            }
            return;
        }

        if (self.restartAttempts >= 6) {
            IMLog(@"audio watchdog backing off after %ld attempts", (long)self.restartAttempts);
            return;
        }
        self.restartAttempts += 1;
        IMLog(@"audio watchdog restarting engine (attempt %ld)", (long)self.restartAttempts);
        [self startEngine];
    }];
}

- (void)restartIfNeeded {
    if (!self.shouldRun || self.interrupted) return;
    if (self.engine.isRunning) return;
    [self startEngine];
}

- (void)handleInterruption:(NSNotification *)notification {
    NSNumber *type = notification.userInfo[AVAudioSessionInterruptionTypeKey];
    if (type.integerValue == AVAudioSessionInterruptionTypeBegan) {
        IMLog(@"audio interruption began");
        self.interrupted = YES;
        [IMState shared].interruptionCount += 1;
        // Do not tear the engine down here. The state change that teardown
        // posts would make IMKeepAlive treat a normal phone call as a broken
        // strategy and fall all the way down the ladder.
        return;
    }

    IMLog(@"audio interruption ended");
    self.interrupted = NO;
    self.restartAttempts = 0;
    if (self.shouldRun) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self restartIfNeeded];
        });
    }
}

- (void)handleRouteChange:(NSNotification *)notification {
    if (self.interrupted) return;
    NSNumber *reason = notification.userInfo[AVAudioSessionRouteChangeReasonKey];
    IMLog(@"audio route changed (reason %@)", reason);
    if (self.shouldRun) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self restartIfNeeded];
        });
    }
}

- (void)handleMediaServicesReset:(NSNotification *)notification {
    IMLog(@"media services reset");
    self.interrupted = NO;
    [self teardownEngine];
    if (self.shouldRun) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self startEngine];
        });
    }
}

- (void)handleConfigurationChange:(NSNotification *)notification {
    if (!self.shouldRun || self.interrupted) return;
    IMLog(@"audio engine configuration changed");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self restartIfNeeded];
    });
}

@end
