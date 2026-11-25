//
//  IMBluetoothKeepAlive.m
//  ImmortalizerJailed
//
//  Opt-in fallback for apps that declare the bluetooth-central background mode.
//

#import "IMBluetoothKeepAlive.h"
#import "IMState.h"
#import "IMKeepAlive.h"
#import "IMLog.h"
#import <CoreBluetooth/CoreBluetooth.h>

@interface IMBluetoothKeepAlive () <CBCentralManagerDelegate>
@property (nonatomic, strong, nullable) CBCentralManager *central;
@property (nonatomic, assign) BOOL shouldRun;
@end

@implementation IMBluetoothKeepAlive

+ (void)requestPermission {
    static CBCentralManager *permissionCentral = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        permissionCentral = [[CBCentralManager alloc] initWithDelegate:nil queue:nil
                                                               options:@{CBCentralManagerOptionShowPowerAlertKey: @NO}];
    });
    (void)permissionCentral;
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
    if (!state.hasBluetoothMode) {
        state.lastError = @"Bluetooth keepalive needs UIBackgroundModes = bluetooth-central.";
        IMLog(@"bluetooth keepalive unavailable: no bluetooth-central mode");
        return NO;
    }
    if (!state.bluetoothUsageDeclared) {
        state.lastError = @"Bluetooth keepalive needs a Bluetooth usage description in Info.plist.";
        IMLog(@"bluetooth keepalive unavailable: no usage description");
        return NO;
    }

    if (!self.central) {
        self.central = [[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()
                                                          options:@{CBCentralManagerOptionShowPowerAlertKey: @NO}];
    }

    self.shouldRun = YES;
    if (self.central.state == CBManagerStatePoweredOn) {
        [self startScan];
    } else {
        IMLog(@"bluetooth waiting for powered-on state (%ld)", (long)self.central.state);
    }
    return YES;
}

- (void)startScan {
    if (!self.shouldRun || !self.central) return;
    if (self.central.isScanning) return;
    [self.central scanForPeripheralsWithServices:nil
                                         options:@{CBCentralManagerScanOptionAllowDuplicatesKey: @NO}];
    [IMState shared].bluetoothRunning = YES;
    IMLog(@"bluetooth keepalive scanning");
}

- (void)stop {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stop];
        });
        return;
    }

    self.shouldRun = NO;
    [self.central stopScan];
    [IMState shared].bluetoothRunning = NO;
    IMLog(@"bluetooth keepalive stopped");
}

#pragma mark - CBCentralManagerDelegate

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    IMLog(@"bluetooth state: %ld", (long)central.state);
    if (central.state == CBManagerStatePoweredOn) {
        [self startScan];
    } else if (central.state == CBManagerStateUnauthorized) {
        self.shouldRun = NO;
        [IMState shared].lastError = @"Bluetooth permission denied.";
        [IMState shared].bluetoothRunning = NO;
        [[IMKeepAlive shared] reevaluate];
    }
}

@end
