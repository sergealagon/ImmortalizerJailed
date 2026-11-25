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

@protocol IMBSSettings <NSObject>
- (NSIndexSet *)allSettings;
- (BOOL)boolForSetting:(NSUInteger)setting;
- (id)objectForSetting:(NSUInteger)setting;
@end

static void (*orig_sceneUpdate)(id, SEL, id, id, id, id);

static BOOL IMStringDiffSaysForegroundOff(NSString *description) {
    if (description.length == 0) return NO;
    return [description containsString:@"foreground = NotSet"] ||
           [description containsString:@"foreground = No"] ||
           [description containsString:@"foreground = BSSettingFlagNo"] ||
           [description containsString:@"foreground = NO"];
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

static IMDiffAnalysis IMAnalyzeDiff(id diff) {
    IMDiffAnalysis analysis = {0};
    if (!diff) return analysis;

    @try {
        id changes = [diff valueForKey:@"changes"];
        if (changes && [changes respondsToSelector:@selector(allSettings)]) {
            analysis.hasTypedSettings = YES;
            NSIndexSet *allSettings = [(id<IMBSSettings>)changes allSettings];
            if ([allSettings isKindOfClass:[NSIndexSet class]] && [allSettings containsIndex:6]) {
                analysis.foregroundKnown = YES;
                if ([changes respondsToSelector:@selector(boolForSetting:)]) {
                    analysis.foreground = [(id<IMBSSettings>)changes boolForSetting:6];
                }
            }
        }

        id otherChanges = [diff valueForKeyPath:@"otherSettingsDiff.changes"];
        if (otherChanges && [otherChanges respondsToSelector:@selector(objectForSetting:)]) {
            id reasons = [(id<IMBSSettings>)otherChanges objectForSetting:3];
            if (reasons) {
                analysis.reasonsKnown = YES;
                analysis.deactivationReasons = [reasons intValue];
            }
        }
    } @catch (NSException *exception) {
        IMLog(@"scene diff analysis failed: %@", exception.reason);
    }
    return analysis;
}

static void hook_sceneUpdate(id self, SEL _cmd, id sceneID, id diff, id context, id completion) {
    IMState *state = IMState.shared;

    if (!state.enabled) {
        orig_sceneUpdate(self, _cmd, sceneID, diff, context, completion);
        return;
    }

    IMDiffAnalysis analysis = IMAnalyzeDiff(diff);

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
        } else {
            allow = YES;
        }
    } else {
        NSString *description = [diff description] ?: @"";
        if (IMStringDiffSaysForegroundOff(description)) {
            allow = NO;
        } else if (IMStringDiffIsSnapshotNoise(description)) {
            allow = NO;
        }
        IMLog(@"scene diff used string fallback: %@", description);
    }

    if (!allow) {
        IMLog(@"dropped scene diff (fg known=%d fg=%d reasons=%d): %@",
              analysis.foregroundKnown, analysis.foreground,
              analysis.reasonsKnown ? analysis.deactivationReasons : -1,
              [diff description]);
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
