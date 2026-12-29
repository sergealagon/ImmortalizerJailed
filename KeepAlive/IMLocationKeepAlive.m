//
//  IMLocationKeepAlive.m
//  ImmortalizerJailed
//
//  Opt-in fallback for apps that declare the location background mode.
//

#import "IMStrings.h"
#import "IMLocationKeepAlive.h"
#import "IMState.h"
#import "IMKeepAlive.h"
#import "IMLog.h"
#import <CoreLocation/CoreLocation.h>

@interface IMLocationKeepAlive () <CLLocationManagerDelegate>
@property (nonatomic, strong, nullable) CLLocationManager *manager;
@property (nonatomic, assign) BOOL shouldRun;
@end

@implementation IMLocationKeepAlive

+ (void)requestPermission {
    static CLLocationManager *permissionManager = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        permissionManager = [[CLLocationManager alloc] init];
    });
    if (!IMState.shared.locationUsageDeclared) return;
    id always = [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSLocationAlwaysAndWhenInUseUsageDescription"];
    if ([always isKindOfClass:NSString.class] && [always length]) [permissionManager requestAlwaysAuthorization];
    else [permissionManager requestWhenInUseAuthorization];
}

- (BOOL)running {
    return self.shouldRun;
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
    if (!state.hasLocationMode) {
        state.lastError = IMLocalized(@"Location keepalive needs UIBackgroundModes = location.");
        IMLog(@"location keepalive unavailable: no location mode");
        return NO;
    }
    if (!state.locationUsageDeclared) {
        state.lastError = IMLocalized(@"Location keepalive needs a location usage description in Info.plist.");
        IMLog(@"location keepalive unavailable: no usage description");
        return NO;
    }

    if (!self.manager) {
        CLLocationManager *manager = [[CLLocationManager alloc] init];
        manager.delegate = self;
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers;
        manager.distanceFilter = 1500;
        manager.pausesLocationUpdatesAutomatically = NO;
        if ([manager respondsToSelector:@selector(setAllowsBackgroundLocationUpdates:)]) {
            @try {
                manager.allowsBackgroundLocationUpdates = YES;
            } @catch (NSException *exception) {
                IMLog(@"location background updates unavailable: %@", exception.reason);
            }
        }
        self.manager = manager;
    }

    self.shouldRun = YES;
    CLAuthorizationStatus status = self.manager.authorizationStatus;
    if (status == kCLAuthorizationStatusNotDetermined) {
        self.shouldRun = NO;
        state.lastError = IMLocalized(@"Grant location permission in the foreground before using location keepalive.");
        return NO;
    }
    if (status == kCLAuthorizationStatusDenied || status == kCLAuthorizationStatusRestricted) {
        self.shouldRun = NO;
        state.lastError = IMLocalized(@"Location permission denied.");
        IMLog(@"location permission denied");
        return NO;
    }

    [self.manager startUpdatingLocation];
    state.locationRunning = YES;
    IMLog(@"location keepalive started (status %ld)", (long)status);
    return YES;
}

- (void)stop {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stop];
        });
        return;
    }

    self.shouldRun = NO;
    [self.manager stopUpdatingLocation];
    [IMState shared].locationRunning = NO;
    IMLog(@"location keepalive stopped");
}

#pragma mark - CLLocationManagerDelegate

- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager {
    if (!self.shouldRun) return;
    CLAuthorizationStatus status = manager.authorizationStatus;
    IMLog(@"location authorization changed: %ld", (long)status);
    if (status == kCLAuthorizationStatusAuthorizedAlways ||
        status == kCLAuthorizationStatusAuthorizedWhenInUse) {
        [manager startUpdatingLocation];
        [IMState shared].locationRunning = YES;
    } else if (status == kCLAuthorizationStatusDenied || status == kCLAuthorizationStatusRestricted) {
        self.shouldRun = NO;
        [IMState shared].lastError = IMLocalized(@"Location permission denied.");
        [IMState shared].locationRunning = NO;
        [[IMKeepAlive shared] strategyFailed:IMStrategyLocation message:IMLocalized(@"Location permission denied.")];
    }
}

- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
    IMLog(@"location error: %@", error.localizedDescription);
    if (self.shouldRun && error.code == kCLErrorDenied) {
        [self stop];
        [IMKeepAlive.shared strategyFailed:IMStrategyLocation message:IMLocalized(@"Location services are unavailable.")];
    }
}

@end
