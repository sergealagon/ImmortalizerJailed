//
//  IMLocationKeepAlive.h
//  ImmortalizerJailed
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface IMLocationKeepAlive : NSObject
@property (nonatomic, readonly) BOOL running;
+ (void)requestPermission;
- (BOOL)start;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
