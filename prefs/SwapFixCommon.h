#import <Foundation/Foundation.h>
#import <glob.h>
#import <sys/sysctl.h>

static NSString *const kSwapFixPrefsPath = @"/var/mobile/Library/Preferences/com.loksum619.swapfix.plist";
static NSString *const kSwapFixStatusPath = @"/var/mobile/Library/Preferences/swapfix.status.json";
static NSString *const kSwapFixLogRelPath = @"/var/mobile/Library/Logs/swapfixd.log";

static inline NSMutableDictionary *SFReadPrefs(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kSwapFixPrefsPath];
    return d ? [d mutableCopy] : [NSMutableDictionary dictionary];
}

static inline void SFWritePrefs(NSDictionary *dict) {
    NSString *dir = [kSwapFixPrefsPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [dict writeToFile:kSwapFixPrefsPath atomically:YES];
}

static inline NSArray<NSString *> *SFCandidateLogPaths(void) {
    NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithObject:kSwapFixLogRelPath];
    [paths addObject:[@"/var/jb" stringByAppendingString:kSwapFixLogRelPath]];
    glob_t g;
    if (glob("/var/containers/Bundle/Application/.jbroot-*", 0, NULL, &g) == 0) {
        for (size_t i = 0; i < g.gl_pathc; i++) {
            NSString *root = [NSString stringWithUTF8String:g.gl_pathv[i]];
            [paths addObject:[root stringByAppendingString:kSwapFixLogRelPath]];
        }
    }
    globfree(&g);
    return paths;
}

static inline NSArray<NSString *> *SFCandidateStatusPaths(void) {
    NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithObject:kSwapFixStatusPath];
    [paths addObject:[@"/var/jb" stringByAppendingString:kSwapFixStatusPath]];
    glob_t g;
    if (glob("/var/containers/Bundle/Application/.jbroot-*", 0, NULL, &g) == 0) {
        for (size_t i = 0; i < g.gl_pathc; i++) {
            NSString *root = [NSString stringWithUTF8String:g.gl_pathv[i]];
            [paths addObject:[root stringByAppendingString:kSwapFixStatusPath]];
        }
    }
    globfree(&g);
    return paths;
}

static inline BOOL SFReadSwapUsageMB(double *outUsedMB, double *outTotalMB) {
    struct xsw_usage xsw;
    size_t len = sizeof(xsw);
    if (sysctlbyname("vm.swapusage", &xsw, &len, NULL, 0) != 0 || len != sizeof(xsw)) {
        return NO;
    }
    const double mb = 1024.0 * 1024.0;
    if (outUsedMB) *outUsedMB = (double)xsw.xsu_used / mb;
    if (outTotalMB) *outTotalMB = (double)xsw.xsu_total / mb;
    return YES;
}
