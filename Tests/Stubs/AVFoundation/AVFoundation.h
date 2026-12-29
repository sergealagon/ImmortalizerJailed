#import <Foundation/Foundation.h>
#define AVAudioSession IMTestAudioSession
FOUNDATION_EXPORT NSString *const AVAudioSessionCategoryPlayback;
FOUNDATION_EXPORT NSString *const AVAudioSessionCategoryPlayAndRecord;
@interface AVAudioSession : NSObject
@property (class, nonatomic, readonly) AVAudioSession *sharedInstance;
@property (copy) NSString *category;
@end
