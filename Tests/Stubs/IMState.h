#import <Foundation/Foundation.h>
#import "../../State/IMStrategy.h"
FOUNDATION_EXPORT NSString *const IMVersionString;
FOUNDATION_EXPORT NSNotificationName const IMStateDidChangeNotification;
@interface IMState : NSObject
@property (class, nonatomic, readonly) IMState *shared;
@property BOOL enabled;
@property BOOL physicalBackground;
@property BOOL notificationHookInstalled;
@property BOOL suppressLifecycle;
@property IMStrategy preferredStrategy;
@property BOOL hasAudioMode;
@property BOOL hasLocationMode;
@property BOOL locationEnabled;
@property BOOL locationUsageDeclared;
@property BOOL pipEnabled;
@property BOOL pipAvailable;
@property BOOL appInactive;
@property BOOL silentAudioRunning;
@property BOOL pictureInPictureRunning;
@property BOOL locationRunning;
@property BOOL backgroundTaskRunning;
@property (copy) NSString *lastError;
@property IMStrategy activeStrategy;
- (void)setActiveStrategyValue:(IMStrategy)strategy;
- (NSString *)strategyName:(IMStrategy)strategy;
@end
