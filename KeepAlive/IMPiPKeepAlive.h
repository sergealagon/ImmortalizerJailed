//
//  IMPiPKeepAlive.h
//  ImmortalizerJailed
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface IMPiPKeepAlive : NSObject
@property (nonatomic, readonly) BOOL running;
/// Set when PiP has exhausted its retries. Keeps the keepalive from picking
/// the same failing strategy again until the app returns to the foreground.
@property (nonatomic, readonly) BOOL unavailableThisSession;
- (BOOL)start;
- (void)stop;
- (void)resetAvailability;
@end

NS_ASSUME_NONNULL_END
