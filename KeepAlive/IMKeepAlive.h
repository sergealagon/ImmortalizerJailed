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
- (void)handleBackground;
- (void)handleForeground;
- (void)prepareStrategy:(IMStrategy)strategy;
@end

NS_ASSUME_NONNULL_END
