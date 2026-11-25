//
//  IMLog.m
//  ImmortalizerJailed
//

#import "IMLog.h"

static const NSUInteger kIMLogCapacity = 500;

static NSMutableArray<NSString *> *IMLogLines(void) {
    static NSMutableArray<NSString *> *lines = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lines = [NSMutableArray arrayWithCapacity:kIMLogCapacity];
    });
    return lines;
}

static NSLock *IMLogLock(void) {
    static NSLock *lock = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lock = [[NSLock alloc] init];
    });
    return lock;
}

static NSDateFormatter *IMLogFormatter(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"HH:mm:ss.SSS";
    });
    return formatter;
}

void IMLogMessage(NSString *format, ...) {
    if (format.length == 0) return;

    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    if (message.length == 0) return;

    NSLock *lock = IMLogLock();
    [lock lock];
    NSString *stamp = [IMLogFormatter() stringFromDate:[NSDate date]];
    NSString *line = [NSString stringWithFormat:@"%@ %@", stamp, message];
    NSMutableArray<NSString *> *lines = IMLogLines();
    [lines addObject:line];
    if (lines.count > kIMLogCapacity) {
        [lines removeObjectsInRange:NSMakeRange(0, lines.count - kIMLogCapacity)];
    }
    [lock unlock];

    NSLog(@"[Immortalizer] %@", line);
}

void IMLogClear(void) {
    NSLock *lock = IMLogLock();
    [lock lock];
    [IMLogLines() removeAllObjects];
    [lock unlock];
}

NSArray<NSString *> *IMLogRecentLines(NSUInteger max) {
    NSLock *lock = IMLogLock();
    [lock lock];
    NSMutableArray<NSString *> *lines = IMLogLines();
    NSUInteger count = MIN(max, lines.count);
    NSArray<NSString *> *result = [lines subarrayWithRange:NSMakeRange(lines.count - count, count)];
    [lock unlock];
    return result;
}

NSString *IMLogRecentText(NSUInteger max) {
    return [IMLogRecentLines(max) componentsJoinedByString:@"\n"];
}

NSUInteger IMLogLineCount(void) {
    NSLock *lock = IMLogLock();
    [lock lock];
    NSUInteger count = IMLogLines().count;
    [lock unlock];
    return count;
}
