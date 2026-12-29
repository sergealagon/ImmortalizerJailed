//
//  IMSceneHooks.m
//  ImmortalizerJailed
//
//  Keeps the app's in-process scene foreground by filtering the settings diff
//  sent to FBSWorkspaceScenesClient. The check is typed (BSSettings) and falls
//  back to the old string match only when the private API changes shape.
//

#import "IMSceneHooks.h"
#import "IMState.h"
#import "IMLog.h"
#import "Compat.h"
#import <dlfcn.h>
#import <objc/runtime.h>

@protocol IMBSSettings <NSObject>
- (NSIndexSet *)allSettings;
- (BOOL)boolForSetting:(NSUInteger)setting;
- (NSInteger)flagForSetting:(NSUInteger)setting;
- (id)objectForSetting:(NSUInteger)setting;
@end

// BSSettingFlag. `flagForSetting:` is the older accessor; `boolForSetting:`
// returns the same information as a BOOL on newer builds.
static const NSInteger IMBSSettingFlagYes = 1;

static void (*orig_sceneUpdate)(id, SEL, id, id, id, id);

static BOOL IMStringDiffSaysForegroundOff(NSString *description) {
    if (description.length == 0) return NO;
    return [description containsString:@"foreground = NotSet"] ||
           [description containsString:@"foreground = No"] ||
           [description containsString:@"foreground = BSSettingFlagNo"] ||
           [description containsString:@"foreground = NO"];
}

static BOOL IMStringDiffSaysForegroundOn(NSString *description) {
    if (description.length == 0) return NO;
    return [description containsString:@"foreground = Yes"] ||
           [description containsString:@"foreground = YES"] ||
           [description containsString:@"foreground = BSSettingFlagYes"];
}

static BOOL IMStringDiffIsSnapshotNoise(NSString *description) {
    if (description.length == 0) return NO;
    return [description containsString:@"hostContextIdentifierForSnapshotting = 0"] ||
           [description containsString:@"scenePresenterRenderIdentifierForSnapshotting = 0"] ||
           [description containsString:@"targetOfEventDeferringEnvironments = (empty)"] ||
           [description containsString:@"FBSceneSnapshotAction:"];
}

typedef struct {
    BOOL foregroundKnown;
    BOOL foreground;
    BOOL hasTypedSettings;
    int deactivationReasons;
    BOOL reasonsKnown;
} IMDiffAnalysis;

static Ivar IMFindIvar(Class cls, const char *name) {
    for (Class candidate = cls; candidate; candidate = class_getSuperclass(candidate)) {
        Ivar ivar = class_getInstanceVariable(candidate, name);
        if (ivar) return ivar;
    }
    return NULL;
}

// FBSSceneSettingsDiff changed shape in iOS 27. Older builds expose the base
// settings diff as `changes`; newer ones call it `settingsDiff`. KVC throws
// when a key is missing, so each lookup is isolated and falls back to reading
// the ivar directly (KVC can be disabled for private classes).
static id IMDiffChild(id diff, NSString *key, const char *ivarName) {
    if (!diff) return nil;

    @try {
        id value = [diff valueForKey:key];
        if (value) return value;
    } @catch (__unused NSException *exception) {
    }

    Ivar ivar = IMFindIvar([diff class], ivarName);
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (type && type[0] == '@') {
        id value = object_getIvar(diff, ivar);
        if (value) return value;
    }
    return nil;
}

static id IMBaseSettingsDiff(id diff) {
    id value = IMDiffChild(diff, @"settingsDiff", "_settingsDiff");
    if (value) return value;
    value = IMDiffChild(diff, @"changes", "_changes");
    if (value) return value;
    value = IMDiffChild(diff, @"settings", "_settings");
    // `settings` can be the full settings object on some builds. Only accept
    // it when it is actually a diff, otherwise every diff would look like it
    // changes the foreground setting.
    if (value && [NSStringFromClass([value class]) containsString:@"Diff"]) return value;
    return nil;
}

static id IMOtherSettingsDiff(id diff) {
    id value = IMDiffChild(diff, @"otherSettingsDiff", "_otherSettingsDiff");
    if (value) return value;
    value = IMDiffChild(diff, @"otherChanges", "_otherChanges");
    if (value) return value;
    value = IMDiffChild(diff, @"subclassSettings", "_subclassSettings");
    if (value && [NSStringFromClass([value class]) containsString:@"Diff"]) return value;
    return nil;
}

static IMDiffAnalysis IMAnalyzeDiff(id diff) {
    IMDiffAnalysis analysis = {0};
    if (!diff) return analysis;

    id settings = IMBaseSettingsDiff(diff);
    if (settings && [settings respondsToSelector:@selector(allSettings)]) {
        analysis.hasTypedSettings = YES;
        NSIndexSet *allSettings = [(id<IMBSSettings>)settings allSettings];
        if ([allSettings isKindOfClass:[NSIndexSet class]] &&
            [allSettings containsIndex:6]) {
            if ([settings respondsToSelector:@selector(boolForSetting:)]) {
                analysis.foregroundKnown = YES;
                analysis.foreground = [(id<IMBSSettings>)settings boolForSetting:6];
            } else if ([settings respondsToSelector:@selector(flagForSetting:)]) {
                analysis.foregroundKnown = YES;
                analysis.foreground =
                    ([(id<IMBSSettings>)settings flagForSetting:6] == IMBSSettingFlagYes);
            }
        }
    }

    id other = IMOtherSettingsDiff(diff);
    if (other && [other respondsToSelector:@selector(objectForSetting:)]) {
        id reasons = [(id<IMBSSettings>)other objectForSetting:3];
        if ([reasons respondsToSelector:@selector(intValue)]) {
            analysis.reasonsKnown = YES;
            analysis.deactivationReasons = [reasons intValue];
        }
    }
    return analysis;
}

static void hook_sceneUpdate(id self, SEL _cmd, id sceneID, id diff, id context, id completion) {
    IMState *state = IMState.shared;

    if (!state.enabled) {
        orig_sceneUpdate(self, _cmd, sceneID, diff, context, completion);
        return;
    }

    static BOOL loggedFallback = NO;
    IMDiffAnalysis analysis = IMAnalyzeDiff(diff);

    // The description still carries `foreground = …` on builds where the typed
    // accessors moved. Use it to keep physical-background tracking correct.
    NSString *description = nil;
    if (!analysis.foregroundKnown) {
        description = [diff description] ?: @"";
        if (IMStringDiffSaysForegroundOff(description)) {
            analysis.foregroundKnown = YES;
            analysis.foreground = NO;
        } else if (IMStringDiffSaysForegroundOn(description)) {
            analysis.foregroundKnown = YES;
            analysis.foreground = YES;
        }
    }

    if (analysis.foregroundKnown) {
        [state notePhysicalBackground:!analysis.foreground];
    }

    BOOL allow = YES;

    if (analysis.hasTypedSettings) {
        if (analysis.foregroundKnown) {
            // Only an explicit foreground=NO is dropped. Diffs that merely
            // carry deactivation reasons are allowed through: filtering those
            // caused iOS 27 to terminate apps when they were reopened.
            allow = analysis.foreground;
        }
    } else {
        if (!description) description = [diff description] ?: @"";
        if (IMStringDiffSaysForegroundOff(description)) {
            allow = NO;
        } else if (IMStringDiffIsSnapshotNoise(description)) {
            allow = NO;
        }
        if (!loggedFallback) {
            loggedFallback = YES;
            IMLog(@"scene diff typed analysis unavailable; using description matching");
        }
    }

    if (!allow) {
        // Keep this line short. Logging the full diff on every screen-brightness
        // change filled the diagnostics log and made real events impossible to
        // find.
        IMLog(@"dropped scene diff (typed=%d fg=%d reasons=%d)",
              analysis.hasTypedSettings, analysis.foreground,
              analysis.reasonsKnown ? analysis.deactivationReasons : -1);
        return;
    }

    orig_sceneUpdate(self, _cmd, sceneID, diff, context, completion);
}

@implementation IMSceneHooks

+ (BOOL)install {
    static BOOL installed = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_NOW);

        Class clientClass = objc_getClass("FBSWorkspaceScenesClient");
        SEL selector = @selector(sceneID:updateWithSettingsDiff:transitionContext:completion:);
        BOOL ok = IMReplaceInstanceMethod(clientClass, selector, (IMP)hook_sceneUpdate, (IMP *)&orig_sceneUpdate);
        IMState.shared.sceneHookInstalled = ok;
        if (ok) {
            IMLog(@"scene hook installed on %@", NSStringFromClass(clientClass));
        } else {
            IMLog(@"scene hook unavailable (class=%@)", NSStringFromClass(clientClass));
        }
        installed = ok;
    });
    return installed;
}

@end
