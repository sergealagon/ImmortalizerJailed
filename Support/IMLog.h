//
//  IMLog.h
//  ImmortalizerJailed
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void IMLogMessage(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
FOUNDATION_EXPORT void IMLogClear(void);
FOUNDATION_EXPORT NSArray<NSString *> *IMLogRecentLines(NSUInteger max);
FOUNDATION_EXPORT NSString *IMLogRecentText(NSUInteger max);
FOUNDATION_EXPORT NSUInteger IMLogLineCount(void);

#define IMLog(fmt, ...) IMLogMessage(fmt, ##__VA_ARGS__)

NS_ASSUME_NONNULL_END
