//
//  IMBackgroundTaskKeepAlive.h
//  ImmortalizerJailed
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface IMBackgroundTaskKeepAlive : NSObject
@property (nonatomic, readonly) BOOL running;
- (void)start;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
