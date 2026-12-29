//
//  IMKeepAlive.h
//  ImmortalizerJailed
//

#import <Foundation/Foundation.h>
#import "IMState.h"

NS_ASSUME_NONNULL_BEGIN

@interface IMKeepAlive : NSObject
@property (class, nonatomic, readonly) IMKeepAlive *shared;
@property (nonatomic, readonly) IMStrategy activeStrategy;
- (void)reevaluate;
- (void)strategyFailed:(IMStrategy)strategy message:(NSString *)message;
- (void)handleBackground;
- (void)handleForeground;
- (void)prepareStrategy:(IMStrategy)strategy;
/// Closes a running PiP window and re-evaluates the keepalive.
- (void)closePictureInPicture;
@end

NS_ASSUME_NONNULL_END
