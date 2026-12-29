#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSNotificationName const IMLanguageDidChangeNotification;
FOUNDATION_EXPORT NSString *IMLocalized(NSString *key);
FOUNDATION_EXPORT NSArray<NSString *> *IMLanguageCodes(void);
FOUNDATION_EXPORT NSString *IMLanguageName(NSString *code);
FOUNDATION_EXPORT NSString *IMSelectedLanguage(void);
FOUNDATION_EXPORT NSString *IMResolvedLanguage(void);
FOUNDATION_EXPORT void IMSetLanguage(NSString *code);
FOUNDATION_EXPORT BOOL IMIsRightToLeft(void);
