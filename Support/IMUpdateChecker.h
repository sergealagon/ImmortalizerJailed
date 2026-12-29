#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSNotificationName const IMUpdateDidChangeNotification;
@interface IMUpdateChecker : NSObject
@property (class, nonatomic, readonly) IMUpdateChecker *shared;
@property (nonatomic) BOOL automaticChecks;
@property (nonatomic, readonly) BOOL checking;
@property (nonatomic, readonly) BOOL updateAvailable;
@property (nonatomic, readonly) NSString *statusText;
@property (nonatomic, readonly) NSURL *releaseURL;
- (void)checkIfNeeded;
- (void)checkManually;
@end
