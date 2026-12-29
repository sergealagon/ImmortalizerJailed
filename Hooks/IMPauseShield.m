//
//  IMPauseShield.m
//  ImmortalizerJailed
//
//  Stops apps from pausing their own media during the background transition.
//  Pause calls are blocked for a short window (so hardware media controls still
//  work later) and audio-session deactivation is blocked while backgrounded.
//

#import "IMPauseShield.h"
#import "IMState.h"
#import "IMAudioKeepAlive.h"
#import "IMLog.h"
#import "Compat.h"
#import <AVFoundation/AVFoundation.h>

static void (*orig_avplayer_pause)(id, SEL);
static void (*orig_avplayer_setRate)(id, SEL, float);
static void (*orig_avaudioplayer_pause)(id, SEL);
static void (*orig_avaudioplayer_stop)(id, SEL);
static BOOL (*orig_session_setActive)(id, SEL, BOOL, NSError **);
static BOOL (*orig_session_setActiveOptions)(id, SEL, BOOL, AVAudioSessionSetActiveOptions, NSError **);

static BOOL IMShouldBlockPause(void) {
    IMState *state = IMState.shared;
    return state.enabled && state.physicalBackground && state.pauseShieldActive;
}

static BOOL IMShouldBlockDeactivation(void) {
    IMState *state = IMState.shared;
    return state.enabled && state.physicalBackground;
}

static void hook_avplayer_pause(id self, SEL _cmd) {
    if (IMShouldBlockPause()) {
        IMLog(@"blocked AVPlayer pause");
        return;
    }
    if (orig_avplayer_pause) orig_avplayer_pause(self, _cmd);
}

static void hook_avplayer_setRate(id self, SEL _cmd, float rate) {
    if (rate == 0.0f && IMShouldBlockPause()) {
        IMLog(@"blocked AVPlayer setRate:0");
        return;
    }
    if (orig_avplayer_setRate) orig_avplayer_setRate(self, _cmd, rate);
}

static void hook_avaudioplayer_pause(id self, SEL _cmd) {
    if (IMShouldBlockPause()) {
        IMLog(@"blocked AVAudioPlayer pause");
        return;
    }
    if (orig_avaudioplayer_pause) orig_avaudioplayer_pause(self, _cmd);
}

static void hook_avaudioplayer_stop(id self, SEL _cmd) {
    if (IMShouldBlockPause()) {
        IMLog(@"blocked AVAudioPlayer stop");
        return;
    }
    if (orig_avaudioplayer_stop) orig_avaudioplayer_stop(self, _cmd);
}

static BOOL hook_session_setActive(id self, SEL _cmd, BOOL active, NSError **error) {
    if (!active && IMShouldBlockDeactivation()) {
        IMLog(@"blocked AVAudioSession setActive:NO");
        return YES;
    }
    BOOL success = orig_session_setActive ? orig_session_setActive(self, _cmd, active, error) : NO;
    if (success) IMAudioSessionDidSetActive(active);
    return success;
}

static BOOL hook_session_setActiveOptions(id self, SEL _cmd, BOOL active, AVAudioSessionSetActiveOptions options, NSError **error) {
    if (!active && IMShouldBlockDeactivation()) {
        IMLog(@"blocked AVAudioSession setActive:NO options:%lu", (unsigned long)options);
        return YES;
    }
    BOOL success = orig_session_setActiveOptions ? orig_session_setActiveOptions(self, _cmd, active, options, error) : NO;
    if (success) IMAudioSessionDidSetActive(active);
    return success;
}

@implementation IMPauseShield

+ (BOOL)install {
    static BOOL installed = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        BOOL playerPause = IMReplaceInstanceMethod(NSClassFromString(@"AVPlayer"), @selector(pause), (IMP)hook_avplayer_pause, (IMP *)&orig_avplayer_pause);
        BOOL playerRate = IMReplaceInstanceMethod(NSClassFromString(@"AVPlayer"), @selector(setRate:), (IMP)hook_avplayer_setRate, (IMP *)&orig_avplayer_setRate);
        BOOL audioPause = IMReplaceInstanceMethod(NSClassFromString(@"AVAudioPlayer"), @selector(pause), (IMP)hook_avaudioplayer_pause, (IMP *)&orig_avaudioplayer_pause);
        BOOL audioStop = IMReplaceInstanceMethod(NSClassFromString(@"AVAudioPlayer"), @selector(stop), (IMP)hook_avaudioplayer_stop, (IMP *)&orig_avaudioplayer_stop);

        Class sessionClass = NSClassFromString(@"AVAudioSession");
        BOOL session = IMReplaceInstanceMethod(sessionClass, @selector(setActive:error:), (IMP)hook_session_setActive, (IMP *)&orig_session_setActive);
        BOOL sessionOptions = IMReplaceInstanceMethod(sessionClass, @selector(setActive:withOptions:error:), (IMP)hook_session_setActiveOptions, (IMP *)&orig_session_setActiveOptions);

        installed = playerPause || playerRate || audioPause || audioStop || session || sessionOptions;
        [IMState shared].pauseShieldInstalled = installed;
        IMLog(@"pause shield: playerPause=%d playerRate=%d audioPause=%d audioStop=%d session=%d sessionOptions=%d",
              playerPause, playerRate, audioPause, audioStop, session, sessionOptions);
    });
    return installed;
}

@end
