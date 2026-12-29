#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <UserNotifications/UserNotifications.h>
#import "IMState.h"
#import "IMVersion.h"
#import "IMStrings.h"
#import "IMUpdateChecker.h"
// Include the production hook to exercise installation without requiring APNs.
#import "../Hooks/IMNotificationHooks.m"

NSString *const IMVersionString = @"4.0.0";
@implementation IMState
+ (instancetype)shared { static id state; if (!state) state = [self new]; return state; }
- (void)setActiveStrategyValue:(IMStrategy)strategy { self.activeStrategy = strategy; }
- (NSString *)strategyName:(IMStrategy)strategy { return [@(strategy) stringValue]; }
@end
BOOL IMReplaceInstanceMethod(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    *original = method_getImplementation(method);
    method_setImplementation(method, replacement);
    return YES;
}

static void Check(BOOL condition, NSString *message) {
    if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}
static void Compare(NSString *a, NSString *b, NSComparisonResult expected) {
    NSComparisonResult result = NSOrderedSame;
    Check(IMCompareVersions(a, b, &result) && result == expected, [NSString stringWithFormat:@"compare %@ / %@", a, b]);
}

// No preferences are written to disk by this test process.
@interface MemoryDefaults : NSUserDefaults
@property NSMutableDictionary *values;
@end
@implementation MemoryDefaults
- (instancetype)init { if ((self = [super initWithSuiteName:@"ImmortalizerTests"])) _values = [NSMutableDictionary new]; return self; }
- (id)objectForKey:(NSString *)key { return self.values[key]; }
- (void)setObject:(id)value forKey:(NSString *)key { if (value) self.values[key] = value; else [self.values removeObjectForKey:key]; }
- (BOOL)boolForKey:(NSString *)key { return [self.values[key] boolValue]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { self.values[key] = @(value); }
- (double)doubleForKey:(NSString *)key { return [self.values[key] doubleValue]; }
- (void)setDouble:(double)value forKey:(NSString *)key { self.values[key] = @(value); }
@end
static MemoryDefaults *defaults;
static id TestDefaults(id self, SEL selector) { return defaults; }
static NSArray *languages;
static id TestLanguages(id self, SEL selector) { return languages; }

static NSInteger baseCalls, childCalls, completions;
@interface BaseDelegate : NSObject <UNUserNotificationCenterDelegate>
@end
@implementation BaseDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completion {
    baseCalls++;
    completion(UNNotificationPresentationOptionBadge);
}
@end
@interface ChildDelegate : BaseDelegate
@end
@implementation ChildDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completion {
    childCalls++;
    [super userNotificationCenter:center willPresentNotification:notification withCompletionHandler:completion];
}
@end
@interface InheritedDelegate : BaseDelegate @end
@implementation InheritedDelegate @end
@interface EmptyDelegate : NSObject <UNUserNotificationCenterDelegate> @end
@implementation EmptyDelegate @end
@interface DuplicateDelegate : NSObject <UNUserNotificationCenterDelegate> @end
@implementation DuplicateDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completion {
    completion(0); completion(0);
}
@end
@interface AsyncDelegate : NSObject <UNUserNotificationCenterDelegate> @end
@implementation AsyncDelegate
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completion {
    dispatch_async(dispatch_get_main_queue(), ^{ baseCalls++; completion(0); });
}
@end
static void WaitUntil(BOOL (^condition)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!condition() && deadline.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    Check(condition(), @"asynchronous operation finished");
}
static UNNotificationPresentationOptions Present(id delegate) {
    __block UNNotificationPresentationOptions result = 0;
    __block BOOL done = NO;
    id centerFixture = [NSObject new], notificationFixture = [NSObject new];
    [delegate userNotificationCenter:centerFixture willPresentNotification:notificationFixture withCompletionHandler:^(UNNotificationPresentationOptions options) {
        completions++; result = options; done = YES;
    }];
    WaitUntil(^BOOL { return done; });
    return result;
}

// Exercise the real checker against deterministic HTTP responses.
static NSInteger requests, responseStatus = 200;
static id responseBody;
static NSDictionary *responseHeaders;
@interface ReleaseProtocol : NSURLProtocol @end
@implementation ReleaseProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.host isEqualToString:@"api.github.com"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    requests++;
    Check([[self.request valueForHTTPHeaderField:@"User-Agent"] isEqualToString:@"ImmortalizerJailed/4.0.0"], @"versioned User-Agent");
    Check([self.request valueForHTTPHeaderField:@"Authorization"] == nil, @"no credentials");
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:responseStatus HTTPVersion:@"HTTP/1.1" headerFields:responseHeaders];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    NSData *data = [responseBody isKindOfClass:NSData.class] ? responseBody : [NSJSONSerialization dataWithJSONObject:responseBody options:0 error:nil];
    [self.client URLProtocol:self didLoadData:data];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end
static IMP originalConfiguration;
static id TestConfiguration(id self, SEL selector) {
    NSURLSessionConfiguration *configuration = ((id (*)(id, SEL))originalConfiguration)(self, selector);
    configuration.protocolClasses = @[ReleaseProtocol.class];
    return configuration;
}
static void ResetCheck(void) {
    [defaults.values removeObjectForKey:@"com.sergy.immortalizerjailed.updates.lastAttempt"];
    [defaults.values removeObjectForKey:@"com.sergy.immortalizerjailed.updates.retryAfter"];
    responseStatus = 200; responseHeaders = @{};
}
static void CheckRelease(id body) {
    ResetCheck(); responseBody = body;
    [IMUpdateChecker.shared checkManually];
    WaitUntil(^BOOL { return !IMUpdateChecker.shared.checking; });
}
int main(void) {
    @autoreleasepool {
        defaults = [MemoryDefaults new]; languages = @[@"en-US"];
        method_setImplementation(class_getClassMethod(NSUserDefaults.class, @selector(standardUserDefaults)), (IMP)TestDefaults);
        method_setImplementation(class_getClassMethod(NSLocale.class, @selector(preferredLanguages)), (IMP)TestLanguages);
        Method configuration = class_getClassMethod(NSURLSessionConfiguration.class, @selector(ephemeralSessionConfiguration));
        originalConfiguration = method_setImplementation(configuration, (IMP)TestConfiguration);
        Compare(@"v3", @"4.0.0", NSOrderedAscending);
        Compare(@"v4", @"4.0.0", NSOrderedSame);
        Compare(@"4.10", @"4.9.99", NSOrderedDescending);
        Compare(@"4.0.0-beta.2", @"4.0.0-beta.10", NSOrderedAscending);
        Compare(@"4.0.0-beta", @"4.0.0", NSOrderedAscending);
        Compare(@"4.0.0+build.9", @"4.0.0+build.1", NSOrderedSame);
        Compare(@"999999999999999999999999999", @"999999999999999999999999998", NSOrderedDescending);
        for (NSString *bad in @[@"", @"latest", @"4.0.0.1", @"4..0", @"4.0-", @"4.0.0\n", @"04.0.0", @"4.0.0-beta.01"]) {
            NSComparisonResult result = NSOrderedDescending;
            Check(!IMCompareVersions(bad, @"4.0.0", &result) && result == NSOrderedDescending, @"reject malformed version");
        }
        Check([IMLanguageName(IMSelectedLanguage()) isEqualToString:@"Auto"], @"default language is labeled Auto");
        IMSetLanguage(@"de");
        Check([IMLocalized(@"Language") isEqualToString:@"DE_TEST"], @"embedded translation fixture");
        Check([IMLocalized(@"Cancel") isEqualToString:@"Cancel"], @"empty translation falls back to English");
        IMSetLanguage(@"ar"); Check(IMIsRightToLeft(), @"Arabic layout direction");
        IMSetLanguage(@"system"); languages = @[@"zh-TW"]; Check([IMResolvedLanguage() isEqualToString:@"zh-Hant"], @"Traditional Chinese region");
        languages = @[@"zh-Hans-HK"]; Check([IMResolvedLanguage() isEqualToString:@"zh-Hans"], @"explicit Chinese script wins");
        languages = @[@"zz-ZZ", @"ja-JP"]; Check([IMResolvedLanguage() isEqualToString:@"ja"], @"preferred language fallback");
        IMSetLanguage(@"en"); IMSetLanguage(@"invalid"); Check([IMSelectedLanguage() isEqualToString:@"en"], @"invalid preference rejected");
        BaseDelegate *base = [BaseDelegate new]; ChildDelegate *child = [ChildDelegate new];
        InheritedDelegate *inherited = [InheritedDelegate new];
        // Install child first, then base; inherited implementation must remain safe.
        IMHookNotificationDelegate(child); IMHookNotificationDelegate(base); IMHookNotificationDelegate(inherited);
        IMHookNotificationDelegate(child); // Idempotent.
        IMState.shared.enabled = YES; IMState.shared.physicalBackground = YES;
        UNNotificationPresentationOptions forced = Present(child);
        Check(baseCalls == 1 && childCalls == 1 && completions == 1, @"super chain and original processing execute once");
        Check((forced & UNNotificationPresentationOptionBanner) && (forced & UNNotificationPresentationOptionBadge), @"background presentation preserved");
        Present(inherited); Check(baseCalls == 2, @"inherited delegate processing");
        IMState.shared.physicalBackground = NO;
        Check(Present(child) == UNNotificationPresentationOptionBadge, @"foreground options unchanged");
        IMState.shared.physicalBackground = YES; IMState.shared.enabled = NO;
        Check(Present(base) == UNNotificationPresentationOptionBadge, @"disabled options unchanged");
        EmptyDelegate *empty = [EmptyDelegate new]; IMHookNotificationDelegate(empty);
        Check(Present(empty) == 0, @"delegate without optional method");
        DuplicateDelegate *duplicate = [DuplicateDelegate new]; IMHookNotificationDelegate(duplicate);
        NSInteger before = completions; Present(duplicate); Check(completions == before + 1, @"duplicate completion suppressed");
        AsyncDelegate *async = [AsyncDelegate new]; IMHookNotificationDelegate(async);
        IMState.shared.enabled = YES; before = baseCalls;
        Check((Present(async) & UNNotificationPresentationOptionBanner) && baseCalls == before + 1, @"asynchronous processing preserved");
        Check(!IMUpdateChecker.shared.automaticChecks, @"automatic checks default off");
        [IMUpdateChecker.shared checkIfNeeded]; Check(requests == 0, @"no automatic request without opt-in");
        CheckRelease(@{@"tag_name": @"v4.1.0", @"draft": @NO, @"prerelease": @NO});
        Check(IMUpdateChecker.shared.updateAvailable, @"newer release detected");
        NSInteger requestCount = requests; [IMUpdateChecker.shared checkManually];
        Check(requests == requestCount, @"manual cooldown");
        CheckRelease(@{@"tag_name": @"v3", @"draft": @NO, @"prerelease": @NO});
        Check(!IMUpdateChecker.shared.updateAvailable && [IMUpdateChecker.shared.statusText isEqualToString:@"Up to date"], @"legacy older release ignored");
        CheckRelease(@{@"tag_name": @"garbage", @"draft": @NO, @"prerelease": @NO});
        Check([IMUpdateChecker.shared.statusText isEqualToString:@"Unable to read the latest release."], @"malformed tag rejected");
        CheckRelease(@{@"tag_name": @"v9", @"draft": @NO, @"prerelease": @YES});
        Check(!IMUpdateChecker.shared.updateAvailable, @"prerelease excluded");
        CheckRelease([@"not JSON" dataUsingEncoding:NSUTF8StringEncoding]);
        Check([IMUpdateChecker.shared.statusText isEqualToString:@"Unable to read the latest release."], @"invalid JSON handled");
        ResetCheck(); responseStatus = 429; responseHeaders = @{@"Retry-After": @"120"}; responseBody = @{};
        [IMUpdateChecker.shared checkManually]; WaitUntil(^BOOL { return !IMUpdateChecker.shared.checking; });
        requestCount = requests;
        [defaults.values removeObjectForKey:@"com.sergy.immortalizerjailed.updates.lastAttempt"];
        [IMUpdateChecker.shared checkManually]; Check(requests == requestCount, @"rate-limit retry respected");
        ResetCheck(); responseBody = @{@"tag_name": @"v4.0.0", @"draft": @NO, @"prerelease": @NO};
        IMUpdateChecker.shared.automaticChecks = YES;
        WaitUntil(^BOOL { return !IMUpdateChecker.shared.checking; });
        requestCount = requests; [IMUpdateChecker.shared checkIfNeeded]; Check(requests == requestCount, @"daily automatic throttle");
        NSLog(@"PASS: version comparisons, localization, notification hooks, and update checker");
    }
    return 0;
}
