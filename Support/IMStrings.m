#import "IMStrings.h"
#import "IMTranslations.inc"

NSNotificationName const IMLanguageDidChangeNotification = @"com.sergy.immortalizerjailed.languagechanged";
static NSString *const IMPreference = @"com.sergy.immortalizerjailed.language";

NSArray<NSString *> *IMLanguageCodes(void) {
    return @[@"system", @"en", @"ar", @"de", @"es", @"fr", @"ja", @"ru", @"uk", @"vi", @"zh-Hans", @"zh-Hant"];
}
NSString *IMLanguageName(NSString *code) {
    NSDictionary *names = @{@"system": IMLocalized(@"System language"), @"en": @"English", @"ar": @"العربية",
        @"de": @"Deutsch", @"es": @"Español", @"fr": @"Français", @"ja": @"日本語", @"ru": @"Русский",
        @"uk": @"Українська", @"vi": @"Tiếng Việt", @"zh-Hans": @"简体中文", @"zh-Hant": @"繁體中文"};
    return names[code] ?: @"English";
}
NSString *IMSelectedLanguage(void) {
    id code = [NSUserDefaults.standardUserDefaults objectForKey:IMPreference];
    return [code isKindOfClass:NSString.class] && [IMLanguageCodes() containsObject:code] ? code : @"system";
}
NSString *IMResolvedLanguage(void) {
    NSString *selected = IMSelectedLanguage();
    if (![selected isEqualToString:@"system"]) return selected;
    // Walk the user's preferred list before falling back to English.
    for (NSString *language in NSLocale.preferredLanguages) {
        NSDictionary *parts = [NSLocale componentsFromLocaleIdentifier:language];
        NSString *base = parts[NSLocaleLanguageCode];
        if ([base isEqualToString:@"zh"]) {
            NSString *script = parts[NSLocaleScriptCode];
            NSString *region = parts[NSLocaleCountryCode];
            return [script isEqualToString:@"Hant"] || (!script && [@[@"TW", @"HK", @"MO"] containsObject:region ?: @""]) ? @"zh-Hant" : @"zh-Hans";
        }
        if ([IMLanguageCodes() containsObject:base]) return base;
    }
    return @"en";
}
NSString *IMLocalized(NSString *key) {
    NSString *value = IMTranslationTables()[IMResolvedLanguage()][key];
    return value.length ? value : key;
}
void IMSetLanguage(NSString *code) {
    if (![IMLanguageCodes() containsObject:code]) return;
    [NSUserDefaults.standardUserDefaults setObject:code forKey:IMPreference];
    [NSNotificationCenter.defaultCenter postNotificationName:IMLanguageDidChangeNotification object:nil];
}
BOOL IMIsRightToLeft(void) { return [IMResolvedLanguage() isEqualToString:@"ar"]; }
