//
//  IMState.h
//  ImmortalizerJailed
//
//  Single source of truth for the tweak. Every hook and keepalive reads from
//  here instead of keeping its own flags.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const IMStateDidChangeNotification;
FOUNDATION_EXPORT NSString * const IMVersionString;

typedef NS_ENUM(NSInteger, IMStrategy) {
    IMStrategyAuto = 0,
    IMStrategyAppAudio,
    IMStrategySilentAudio,
    IMStrategyPiP,
    IMStrategyLocation,
    IMStrategyBluetooth,
    IMStrategyBackgroundTask,
    IMStrategyNone,
};

@interface IMState : NSObject

@property (class, nonatomic, readonly) IMState *shared;

// Persisted preferences
@property (nonatomic, assign, readonly) BOOL enabled;
@property (nonatomic, assign, readonly) BOOL suppressLifecycle;
@property (nonatomic, assign, readonly) IMStrategy preferredStrategy;
@property (nonatomic, assign, readonly) BOOL pipEnabled;
@property (nonatomic, assign, readonly) BOOL locationEnabled;
@property (nonatomic, assign, readonly) BOOL bluetoothEnabled;

// Live state
@property (nonatomic, assign, readonly) BOOL physicalBackground;
@property (nonatomic, assign, readonly) BOOL appInactive;
@property (nonatomic, assign, readonly) IMStrategy activeStrategy;
@property (nonatomic, assign, readonly) CFTimeInterval pauseShieldUntil;
@property (nonatomic, assign, readonly) BOOL pauseShieldActive;

// Capabilities
@property (nonatomic, copy, readonly) NSArray<NSString *> *backgroundModes;
@property (nonatomic, assign, readonly) BOOL hasAudioMode;
@property (nonatomic, assign, readonly) BOOL hasLocationMode;
@property (nonatomic, assign, readonly) BOOL hasBluetoothMode;
@property (nonatomic, assign, readonly) BOOL pipAvailable;
@property (nonatomic, assign, readonly) BOOL locationUsageDeclared;
@property (nonatomic, assign, readonly) BOOL bluetoothUsageDeclared;

// Hook availability
@property (nonatomic, assign) BOOL sceneHookInstalled;
@property (nonatomic, assign) BOOL lifecycleHookInstalled;
@property (nonatomic, assign) BOOL pauseShieldInstalled;
@property (nonatomic, assign) BOOL notificationHookInstalled;

// Diagnostics
@property (nonatomic, copy, nullable) NSString *lastError;
@property (nonatomic, assign) NSInteger interruptionCount;
@property (nonatomic, assign) BOOL silentAudioRunning;
@property (nonatomic, copy, nullable) NSString *audioCategory;
@property (nonatomic, assign) BOOL pictureInPictureRunning;
@property (nonatomic, assign) BOOL pictureInPicturePossible;
@property (nonatomic, assign) BOOL locationRunning;
@property (nonatomic, assign) BOOL bluetoothRunning;
@property (nonatomic, assign) BOOL backgroundTaskRunning;

@property (nonatomic, copy, readonly) NSString *appName;
@property (nonatomic, copy, readonly) NSString *bundleIdentifier;

- (void)reloadPrefs;
- (void)setEnabled:(BOOL)enabled;
- (void)setSuppressLifecycle:(BOOL)suppress;
- (void)setPreferredStrategy:(IMStrategy)strategy;
- (void)setPipEnabled:(BOOL)enabled;
- (void)setLocationEnabled:(BOOL)enabled;
- (void)setBluetoothEnabled:(BOOL)enabled;

- (void)notePhysicalBackground:(BOOL)background;
- (void)noteAppInactive:(BOOL)inactive;
- (void)noteForeground;
- (void)openPauseShield;
- (void)setActiveStrategyValue:(IMStrategy)strategy;
- (void)notifyChanged;

- (NSString *)strategyName:(IMStrategy)strategy;
- (NSString *)activeStrategyDescription;
- (NSString *)backgroundModesDescription;

@end

NS_ASSUME_NONNULL_END
