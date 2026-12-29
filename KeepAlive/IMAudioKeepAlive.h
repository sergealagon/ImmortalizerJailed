//
//  IMAudioKeepAlive.h
//  ImmortalizerJailed
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL IMAudioSessionIsActive(void);
FOUNDATION_EXPORT void IMAudioSessionDidSetActive(BOOL active);

@interface IMAudioKeepAlive : NSObject
@property (nonatomic, readonly) BOOL running;
/// YES while a system audio interruption (call, Siri, alarm) is in progress.
/// Start failures during an interruption are expected and must not be treated
/// as a broken strategy.
@property (nonatomic, readonly) BOOL interrupted;
- (BOOL)start;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
