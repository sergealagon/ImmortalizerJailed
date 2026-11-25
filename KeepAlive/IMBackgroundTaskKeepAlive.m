//
//  IMBackgroundTaskKeepAlive.m
//  ImmortalizerJailed
//
//  Last-resort fallback. This buys time, it does not grant indefinite
//  execution. Used only when the app declares no usable background mode.
//

#import "IMBackgroundTaskKeepAlive.h"
#import "IMState.h"
#import "IMLog.h"
#import <UIKit/UIKit.h>

@interface IMBackgroundTaskKeepAlive ()
@property (nonatomic, assign) UIBackgroundTaskIdentifier task;
@property (nonatomic, strong, nullable) NSTimer *renewTimer;
@property (nonatomic, assign) BOOL shouldRun;
@end

@implementation IMBackgroundTaskKeepAlive

- (instancetype)init {
    self = [super init];
    if (self) {
        _task = UIBackgroundTaskInvalid;
    }
    return self;
}

- (BOOL)running {
    return self.shouldRun;
}

- (void)start {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self start];
        });
        return;
    }

    self.shouldRun = YES;
    [self beginTask];

    [self.renewTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.renewTimer = [NSTimer scheduledTimerWithTimeInterval:20.0 repeats:YES block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self.shouldRun) return;
        [self endTask];
        [self beginTask];
    }];
}

- (void)beginTask {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self beginTask];
        });
        return;
    }
    if (self.task != UIBackgroundTaskInvalid) return;

    UIApplication *application = UIApplication.sharedApplication;
    __weak typeof(self) weakSelf = self;
    self.task = [application beginBackgroundTaskWithName:@"ImmortalizerKeepAlive" expirationHandler:^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        IMLog(@"background task expired");
        [self endTask];
        // The renew timer will request a fresh task. Re-requesting immediately
        // here just spins against an exhausted background-time budget.
    }];

    [IMState shared].backgroundTaskRunning = (self.task != UIBackgroundTaskInvalid);
    IMLog(@"background task started (%lu)", (unsigned long)self.task);
}

- (void)endTask {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self endTask];
        });
        return;
    }
    if (self.task == UIBackgroundTaskInvalid) return;
    [UIApplication.sharedApplication endBackgroundTask:self.task];
    self.task = UIBackgroundTaskInvalid;
    [IMState shared].backgroundTaskRunning = NO;
}

- (void)stop {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stop];
        });
        return;
    }

    self.shouldRun = NO;
    [self.renewTimer invalidate];
    self.renewTimer = nil;
    [self endTask];
    IMLog(@"background task keepalive stopped");
}

@end
