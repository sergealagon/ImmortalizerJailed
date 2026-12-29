#import <Foundation/Foundation.h>

/// Compare release tags, including legacy v2/v2.1 and SemVer prereleases.
/// Returns NO for malformed versions; leaves result untouched on failure.
FOUNDATION_EXPORT BOOL IMCompareVersions(NSString *left, NSString *right, NSComparisonResult *result);
