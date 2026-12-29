#import "IMVersion.h"

static BOOL IMIsNumeric(NSString *value);

static NSArray *IMVersionParts(NSString *value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:@"^[vV]?([0-9]+)(?:\\.([0-9]+))?(?:\\.([0-9]+))?(?:-([0-9A-Za-z-]+(?:\\.[0-9A-Za-z-]+)*))?(?:\\+[0-9A-Za-z-]+(?:\\.[0-9A-Za-z-]+)*)?$" options:0 error:nil];
    });
    NSTextCheckingResult *match = [pattern firstMatchInString:value options:0 range:NSMakeRange(0, value.length)];
    if (!match || match.range.length != value.length) return nil;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger index = 1; index <= 4; index++) {
        NSRange range = [match rangeAtIndex:index];
        [parts addObject:range.location == NSNotFound ? (index == 4 ? @"" : @"0") : [value substringWithRange:range]];
    }
    for (NSUInteger index = 0; index < 3; index++) {
        NSString *number = parts[index];
        if (number.length > 1 && [number hasPrefix:@"0"]) return nil;
    }
    if ([parts[3] length]) {
        for (NSString *identifier in [parts[3] componentsSeparatedByString:@"."]) {
            if (IMIsNumeric(identifier) && identifier.length > 1 && [identifier hasPrefix:@"0"]) return nil;
        }
    }
    return parts;
}

static BOOL IMIsNumeric(NSString *value) {
    return value.length && [value rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound;
}

static NSComparisonResult IMCompareNumber(NSString *left, NSString *right) {
    while (left.length > 1 && [left hasPrefix:@"0"]) left = [left substringFromIndex:1];
    while (right.length > 1 && [right hasPrefix:@"0"]) right = [right substringFromIndex:1];
    if (left.length != right.length) return left.length < right.length ? NSOrderedAscending : NSOrderedDescending;
    return [left compare:right options:NSLiteralSearch];
}

BOOL IMCompareVersions(NSString *left, NSString *right, NSComparisonResult *result) {
    NSArray *a = IMVersionParts(left), *b = IMVersionParts(right);
    if (!a || !b || !result) return NO;
    for (NSUInteger index = 0; index < 3; index++) {
        NSComparisonResult comparison = IMCompareNumber(a[index], b[index]);
        if (comparison != NSOrderedSame) { *result = comparison; return YES; }
    }
    NSString *preA = a[3], *preB = b[3];
    if (!preA.length || !preB.length) {
        *result = preA.length == preB.length ? NSOrderedSame : (preA.length ? NSOrderedAscending : NSOrderedDescending);
        return YES;
    }
    NSArray *idsA = [preA componentsSeparatedByString:@"."], *idsB = [preB componentsSeparatedByString:@"."];
    for (NSUInteger index = 0; index < MIN(idsA.count, idsB.count); index++) {
        NSString *x = idsA[index], *y = idsB[index];
        BOOL numericX = IMIsNumeric(x), numericY = IMIsNumeric(y);
        NSComparisonResult comparison = numericX && numericY ? IMCompareNumber(x, y) :
            (numericX != numericY ? (numericX ? NSOrderedAscending : NSOrderedDescending) : [x compare:y options:NSLiteralSearch]);
        if (comparison != NSOrderedSame) { *result = comparison; return YES; }
    }
    *result = idsA.count == idsB.count ? NSOrderedSame : (idsA.count < idsB.count ? NSOrderedAscending : NSOrderedDescending);
    return YES;
}
