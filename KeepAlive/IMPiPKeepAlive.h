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

/// Builds the source view and controller while the app is still in the
/// foreground. PiP must be armed before the app backgrounds; creating the
/// controller during the background transition is usually too late.
- (void)prepare;
- (BOOL)start;
- (void)stop;
/// Closes a running PiP window immediately and tears the controller down. The
/// video-call PiP window does not deliver touches to its content view, so this
/// is the only in-app way to close it without returning to the app.
- (void)close;
/// Destroys the source view and controller. Called when PiP is no longer the
/// preferred strategy or the tweak is disabled.
- (void)teardown;
- (void)resetAvailability;
@end

NS_ASSUME_NONNULL_END
