//
//  IMOrbWindow.h
//  ImmortalizerJailed
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface IMOrbWindow : UIWindow

@property (class, nonatomic, readonly) IMOrbWindow *shared;

- (void)showOrb;
- (void)refresh;
- (void)attachToActiveScene;
- (void)presentControlSheet;
- (void)presentDiagnostics;
- (UIViewController *)appTopViewController;

@end

NS_ASSUME_NONNULL_END
