#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class PSSpecifier;

@interface PSViewController : UIViewController
@end

@interface PSListController : PSViewController {
    NSArray *_specifiers;
}
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
@end

static NSString *const kSwapFixPrefsPath = @"/var/mobile/Library/Preferences/com.gavin.swapfix.plist";

static NSMutableDictionary *SFReadPrefs(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kSwapFixPrefsPath];
    return d ? [d mutableCopy] : [NSMutableDictionary dictionary];
}

static void SFWritePrefs(NSDictionary *dict) {
    NSString *dir = [kSwapFixPrefsPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [dict writeToFile:kSwapFixPrefsPath atomically:YES];
}

@interface SwapFixController : PSListController
@end

@implementation SwapFixController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (id)swapAllValue:(PSSpecifier *)specifier {
    (void)specifier;
    NSDictionary *d = SFReadPrefs();
    id v = d[@"swap_all_apps"];
    return v ? @([v boolValue]) : @YES;
}

- (void)setSwapAllValue:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;
    NSMutableDictionary *d = SFReadPrefs();
    d[@"swap_all_apps"] = @([value boolValue]);
    SFWritePrefs(d);
}

@end
