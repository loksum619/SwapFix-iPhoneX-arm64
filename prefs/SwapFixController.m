#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import "SwapFixCommon.h"

@class PSSpecifier;

@interface PSViewController : UIViewController
@end

@interface PSListController : PSViewController {
    NSArray *_specifiers;
}
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
@end

@interface SwapFixController : PSListController
@end

@implementation SwapFixController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSpecifiers];
}

- (NSDictionary *)latestDaemonStatus {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in SFCandidateStatusPaths()) {
        if ([fm fileExistsAtPath:path]) {
            NSData *data = [NSData dataWithContentsOfFile:path];
            if (data) {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([obj isKindOfClass:[NSDictionary class]]) {
                    return obj;
                }
            }
        }
    }
    return nil;
}

- (id)daemonStatusValue:(PSSpecifier *)specifier {
    (void)specifier;
    NSDictionary *status = [self latestDaemonStatus];
    int32_t swapAll = 0;
    size_t len = sizeof(swapAll);
    BOOL hasSysctl = (sysctlbyname("kern.memorystatus_swap_all_apps", &swapAll, &len, NULL, 0) == 0);

    if (status) {
        double updated = [status[@"updated"] doubleValue];
        double age = [[NSDate date] timeIntervalSince1970] - updated;
        if (age >= 0 && age < 60.0) {
            return hasSysctl && swapAll == 1 ? @"運行中（已生效）" : @"運行中";
        }
    }
    if (hasSysctl && swapAll == 1) {
        return @"內核已生效";
    }
    return @"未運行 / 待套用";
}

- (id)swapUsageValue:(PSSpecifier *)specifier {
    (void)specifier;
    double usedMB = 0.0, totalMB = 0.0;
    if (!SFReadSwapUsageMB(&usedMB, &totalMB)) {
        return @"讀取失敗";
    }
    return [NSString stringWithFormat:@"%.0f MB / %.0f MB", usedMB, totalMB];
}

- (id)capacitySummaryValue:(PSSpecifier *)specifier {
    (void)specifier;
    NSDictionary *d = SFReadPrefs();
    double gb = d[@"swap_gb"] ? [d[@"swap_gb"] doubleValue] : 2.0;
    if (fabs(gb - 0.625) < 0.02) return @"640 MB";
    if (fabs(gb - floor(gb)) < 0.01) return [NSString stringWithFormat:@"%.0f GB", gb];
    return [NSString stringWithFormat:@"%.1f GB", gb];
}

- (id)protectedCountValue:(PSSpecifier *)specifier {
    (void)specifier;
    NSDictionary *d = SFReadPrefs();
    NSArray *arr = [d[@"protect_bids"] isKindOfClass:[NSArray class]] ? d[@"protect_bids"] : @[];
    return [NSString stringWithFormat:@"已選 %lu 個", (unsigned long)arr.count];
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

- (id)quietLogValue:(PSSpecifier *)specifier {
    (void)specifier;
    NSDictionary *d = SFReadPrefs();
    id v = d[@"quiet_log"];
    return v ? @([v boolValue]) : @NO;
}

- (void)setQuietLogValue:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;
    NSMutableDictionary *d = SFReadPrefs();
    d[@"quiet_log"] = @([value boolValue]);
    SFWritePrefs(d);
}

- (id)logSizeValue:(PSSpecifier *)specifier {
    (void)specifier;
    NSFileManager *fm = [NSFileManager defaultManager];
    unsigned long long bytes = 0;
    for (NSString *path in SFCandidateLogPaths()) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
        if (attrs[NSFileSize]) {
            bytes = [attrs[NSFileSize] unsignedLongLongValue];
            break;
        }
    }
    if (bytes < 1024) return [NSString stringWithFormat:@"%llu B", bytes];
    if (bytes < 1024 * 1024) return [NSString stringWithFormat:@"%.1f KB", (double)bytes / 1024.0];
    return [NSString stringWithFormat:@"%.2f MB", (double)bytes / (1024.0 * 1024.0)];
}

- (void)refreshStatus:(PSSpecifier *)specifier {
    (void)specifier;
    [self reloadSpecifiers];
}

- (void)clearProtectedApps:(PSSpecifier *)specifier {
    (void)specifier;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空保護名單"
                                                                   message:@"確定要取消勾選所有後台保護的 App 嗎？"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"確定清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        (void)action;
        NSMutableDictionary *d = SFReadPrefs();
        d[@"protect_bids"] = @[];
        SFWritePrefs(d);
        [self reloadSpecifiers];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearLogs:(PSSpecifier *)specifier {
    (void)specifier;
    NSMutableDictionary *d = SFReadPrefs();
    d[@"clear_log_req"] = @([[NSDate date] timeIntervalSince1970]);
    SFWritePrefs(d);

    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *path in SFCandidateLogPaths()) {
        if ([fm fileExistsAtPath:path]) {
            [[NSData data] writeToFile:path atomically:NO];
            [fm removeItemAtPath:[path stringByAppendingString:@".old"] error:nil];
        }
    }
    [self reloadSpecifiers];

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"日誌清理"
                                                                   message:@"已發送清理日誌請求（常駐程式將在 3 秒內完成清空）。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
