#import <Foundation/Foundation.h>
#import "IMState.h"
#import "../KeepAlive/IMKeepAlive.m"

NSNotificationName const IMStateDidChangeNotification = @"test-state-change";
NSString *const AVAudioSessionCategoryPlayback = @"playback";
NSString *const AVAudioSessionCategoryPlayAndRecord = @"play-and-record";
static BOOL sessionActive, audioSucceeds = YES, locationSucceeds = YES, audioInterrupted;
static BOOL audioRunning, audioWantsToRun, pipRunning, locationRunning, taskRunning;
static NSInteger audioStarts, locationStarts;
@implementation IMState
+ (instancetype)shared { static id state; if (!state) state = [self new]; return state; }
- (void)setActiveStrategyValue:(IMStrategy)strategy { self.activeStrategy = strategy; }
- (NSString *)strategyName:(IMStrategy)strategy { return [@(strategy) stringValue]; }
@end
@implementation AVAudioSession
+ (instancetype)sharedInstance { static id session; if (!session) session = [self new]; return session; }
@end
BOOL IMAudioSessionIsActive(void) { return sessionActive; }
NSString *IMLocalized(NSString *key) { return key; }
@implementation IMAudioKeepAlive
- (BOOL)running { return audioRunning; }
- (BOOL)interrupted { return audioInterrupted; }
- (BOOL)start { audioStarts++; audioWantsToRun = YES; return audioRunning = audioSucceeds && !audioInterrupted; }
- (void)stop { audioRunning = NO; audioWantsToRun = NO; }
@end
@implementation IMPiPKeepAlive
- (BOOL)running { return pipRunning; }
- (BOOL)unavailableThisSession { return NO; }
- (BOOL)start { return pipRunning = YES; }
- (void)stop { pipRunning = NO; }
- (void)close { pipRunning = NO; }
- (void)teardown { pipRunning = NO; }
- (void)resetAvailability {}
- (void)prepare {}
@end
@implementation IMLocationKeepAlive
+ (void)requestPermission {}
- (BOOL)running { return locationRunning; }
- (BOOL)start { locationStarts++; return locationRunning = locationSucceeds; }
- (void)stop { locationRunning = NO; }
@end
@implementation IMBackgroundTaskKeepAlive
- (BOOL)running { return taskRunning; }
- (void)start { taskRunning = YES; }
- (void)stop { taskRunning = NO; }
@end
static void Check(BOOL condition, NSString *message) {
    if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}
static void Drain(void) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]; }
static void Reset(IMKeepAlive *manager) {
    IMState *state = IMState.shared;
    state.enabled = YES; state.physicalBackground = NO; state.appInactive = NO;
    [manager handleForeground];
    state.hasAudioMode = YES; state.hasLocationMode = YES;
    state.locationEnabled = YES; state.locationUsageDeclared = YES;
    state.pipEnabled = YES; state.pipAvailable = YES;
    state.preferredStrategy = IMStrategyAuto;
    AVAudioSession.sharedInstance.category = AVAudioSessionCategoryPlayback;
    sessionActive = NO; audioSucceeds = YES; locationSucceeds = YES; audioInterrupted = NO;
    audioStarts = 0; locationStarts = 0;
    state.physicalBackground = YES;
}
int main(void) {
    @autoreleasepool {
        IMKeepAlive *manager = [IMKeepAlive new];
        Reset(manager);
        IMState.shared.preferredStrategy = IMStrategyAppAudio;
        [manager reevaluate];
        Check(manager.activeStrategy == IMStrategySilentAudio && audioStarts == 1, @"plist declaration alone cannot activate app audio");
        Reset(manager); IMState.shared.preferredStrategy = IMStrategyAppAudio; sessionActive = YES;
        [manager reevaluate];
        Check(manager.activeStrategy == IMStrategyAppAudio && audioStarts == 0, @"active app audio does not create a silent engine");
        sessionActive = NO;
        [manager.healthTimer fire]; Drain();
        Check(manager.activeStrategy == IMStrategySilentAudio, @"lost app session falls back");
        Reset(manager); audioSucceeds = NO;
        [manager reevaluate];
        Check(manager.activeStrategy == IMStrategyLocation && locationStarts == 1 && !audioWantsToRun, @"failed audio cleaned up before location fallback");
        Reset(manager); audioSucceeds = NO; audioInterrupted = YES;
        [manager reevaluate];
        Check(manager.activeStrategy == IMStrategySilentAudio && locationStarts == 0, @"interruption waits instead of blacklisting audio");
        audioInterrupted = NO;
        [manager strategyFailed:IMStrategySilentAudio message:@"exhausted recovery"]; Drain();
        Check(manager.activeStrategy == IMStrategyLocation && !audioWantsToRun, @"watchdog failure advances ladder and cancels recovery");
        [manager strategyFailed:IMStrategyLocation message:@"permission revoked"]; Drain();
        Check(manager.activeStrategy == IMStrategyBackgroundTask, @"revoked location uses bounded fallback");
        Reset(manager); IMState.shared.preferredStrategy = IMPreferredStrategyFromStoredValue(5);
        Check(IMState.shared.preferredStrategy == IMStrategyAuto, @"legacy Bluetooth preference becomes Auto");
        Check(IMPreferredStrategyFromStoredValue(6) == IMStrategyBackgroundTask, @"saved background task preference stays valid");
        [manager reevaluate];
        Check(manager.activeStrategy == IMStrategySilentAudio, @"Auto selects silent audio after preference migration");
        Reset(manager); IMState.shared.preferredStrategy = IMStrategyPiP;
        [manager reevaluate];
        Check(manager.activeStrategy == IMStrategyPiP && pipRunning, @"PiP selected");
        [manager strategyFailed:IMStrategyPiP message:@"audio failed"]; Drain();
        Check(manager.activeStrategy == IMStrategySilentAudio && !pipRunning, @"PiP failure tears down window before fallback");
        Reset(manager); IMState.shared.preferredStrategy = IMStrategyLocation;
        IMState.shared.physicalBackground = NO; IMState.shared.appInactive = YES;
        [manager reevaluate];
        Check(locationRunning, @"location starts during inactive transition");
        IMState.shared.enabled = NO; [manager reevaluate];
        Check(!locationRunning && !audioWantsToRun && !manager.healthTimer, @"disable stops all work");
        NSLog(@"PASS: keepalive fallback and cleanup regressions");
    }
    return 0;
}
