#import "IMUpdateChecker.h"
#import "IMVersion.h"
#import "IMState.h"
#import "IMStrings.h"

NSNotificationName const IMUpdateDidChangeNotification = @"com.sergy.immortalizerjailed.updatechanged";
static NSString *const IMPrefix = @"com.sergy.immortalizerjailed.updates.";

@interface IMUpdateChecker ()
@property (nonatomic, readwrite) BOOL checking;
@property (nonatomic, copy) NSString *latestTag;
@property (nonatomic, copy) NSString *statusKey;
@property (nonatomic, strong) NSURLSession *session;
@end
@implementation IMUpdateChecker
+ (instancetype)shared {
    static IMUpdateChecker *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        id tag = [NSUserDefaults.standardUserDefaults objectForKey:[IMPrefix stringByAppendingString:@"tag"]];
        NSComparisonResult comparison;
        if ([tag isKindOfClass:NSString.class] && IMCompareVersions(tag, IMVersionString, &comparison)) self.latestTag = tag;
        self.statusKey = self.latestTag ? @"" : @"Not checked";
    }
    return self;
}
- (BOOL)automaticChecks {
    return [NSUserDefaults.standardUserDefaults boolForKey:[IMPrefix stringByAppendingString:@"automatic"]];
}
- (void)setAutomaticChecks:(BOOL)value {
    [NSUserDefaults.standardUserDefaults setBool:value forKey:[IMPrefix stringByAppendingString:@"automatic"]];
    [self changed];
    if (value) [self checkIfNeeded];
}
- (BOOL)updateAvailable {
    NSComparisonResult comparison;
    return self.latestTag && IMCompareVersions(self.latestTag, IMVersionString, &comparison) && comparison == NSOrderedDescending;
}
- (NSURL *)releaseURL {
    // Fixed destination: never open an arbitrary URL supplied by a response.
    return [NSURL URLWithString:@"https://github.com/sergealagon/ImmortalizerJailed/releases/latest"];
}
- (NSString *)statusText {
    if (self.checking) return IMLocalized(@"Checking…");
    if (self.statusKey.length) return IMLocalized(self.statusKey);
    if (self.updateAvailable) return [NSString stringWithFormat:IMLocalized(@"%@ available"), self.latestTag];
    return IMLocalized(@"Up to date");
}
- (void)changed {
    [NSNotificationCenter.defaultCenter postNotificationName:IMUpdateDidChangeNotification object:self];
}
- (void)checkIfNeeded { if (self.automaticChecks) [self check:NO]; }
- (void)checkManually { [self check:YES]; }
- (void)check:(BOOL)manual {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self check:manual]; });
        return;
    }
    if (self.checking) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval retry = [defaults doubleForKey:[IMPrefix stringByAppendingString:@"retryAfter"]];
    NSTimeInterval last = [defaults doubleForKey:[IMPrefix stringByAppendingString:@"lastAttempt"]];
    if (retry > now) {
        self.statusKey = @"GitHub rate limit reached. Try again later.";
        [self changed];
        return;
    }
    if (last > 0 && now >= last && now - last < (manual ? 60 : 86400)) {
        if (manual) { self.statusKey = @"Please wait a minute before checking again."; [self changed]; }
        return;
    }
    [defaults setDouble:now forKey:[IMPrefix stringByAppendingString:@"lastAttempt"]];
    self.checking = YES;
    [self changed];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.github.com/repos/sergealagon/ImmortalizerJailed/releases/latest"]];
    [request setValue:[@"ImmortalizerJailed/" stringByAppendingString:IMVersionString] forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = 15;
    configuration.timeoutIntervalForResource = 20;
    configuration.HTTPCookieStorage = nil;
    configuration.URLCache = nil;
    self.session = [NSURLSession sessionWithConfiguration:configuration];
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
        id body = (!error && http.statusCode == 200 && data.length <= 1024 * 1024) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id tag = [body isKindOfClass:NSDictionary.class] ? body[@"tag_name"] : nil;
        BOOL stable = [body isKindOfClass:NSDictionary.class] && [body[@"draft"] isKindOfClass:NSNumber.class] &&
            [body[@"prerelease"] isKindOfClass:NSNumber.class] && ![body[@"draft"] boolValue] && ![body[@"prerelease"] boolValue];
        NSComparisonResult comparison;
        BOOL valid = stable && [tag isKindOfClass:NSString.class] && IMCompareVersions(tag, IMVersionString, &comparison);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.checking = NO;
            if (valid) {
                self.latestTag = tag;
                self.statusKey = @"";
                [defaults setObject:tag forKey:[IMPrefix stringByAppendingString:@"tag"]];
            } else if (http.statusCode == 403 || http.statusCode == 429) {
                NSTimeInterval retryAt = [http valueForHTTPHeaderField:@"X-RateLimit-Reset"].doubleValue;
                NSTimeInterval delay = [http valueForHTTPHeaderField:@"Retry-After"].doubleValue;
                [defaults setDouble:MAX(NSDate.date.timeIntervalSince1970 + MAX(delay, 60), retryAt) forKey:[IMPrefix stringByAppendingString:@"retryAfter"]];
                self.statusKey = @"GitHub rate limit reached. Try again later.";
            } else {
                self.statusKey = error ? @"Unable to check. Check your connection." : @"Unable to read the latest release.";
            }
            [self.session finishTasksAndInvalidate];
            self.session = nil;
            [self changed];
        });
    }] resume];
}
@end
