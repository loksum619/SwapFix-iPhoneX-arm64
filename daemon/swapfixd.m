#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <glob.h>
#import <math.h>
#import <signal.h>
#import <stdint.h>
#import <string.h>
#import <sys/sysctl.h>
#import <unistd.h>

extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);
extern int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags, void *buffer, size_t buffersize);

#define SF_MEMSTATUS_CMD_GET_PRIORITY_LIST 1
#define SF_MEMSTATUS_CMD_SET_PRIORITY_PROPERTIES 2
#define SF_MEMSTATUS_STATE_FROZEN 0x02
#define SF_MEMSTATUS_STATE_ASSERTION 0x40

typedef struct {
    pid_t pid;
    int32_t priority;
    uint64_t user_data;
    int32_t limit;
    uint32_t state;
} sf_memstatus_entry_t;

typedef struct {
    int32_t priority;
    uint64_t user_data;
} sf_memstatus_props_t;

_Static_assert(sizeof(sf_memstatus_entry_t) == 24, "sf_memstatus_entry_t must be 24 bytes");
_Static_assert(sizeof(sf_memstatus_props_t) == 16, "sf_memstatus_props_t must be 16 bytes");

// Verified offsets for iPhone10,6 / iOS 16.7.16 (20H392)
static NSString *const kTargetMachine = @"iPhone10,6";
static NSString *const kTargetOSVersion = @"20H392";

static const uint64_t kOffConfig = 0x86E200ULL;
static const uint64_t kOffTriple = 0x86E290ULL;
static const uint64_t kOffReclaimThresh = 0x86E298ULL;
static const uint64_t kOffReclaimMin = 0x86E2A0ULL;

static const uint64_t kOffSwapAll = 0x8ADAD8ULL;
static const uint64_t kOffPagesMax = 0x8AD99CULL;
static const uint64_t kOffDemotions = 0x8AD9ACULL;
static const uint64_t kOffPagesMin = 0x8ADBC0ULL;
static const uint64_t kOffProcMax = 0x8ADBCCULL;

static const uint64_t kOffRatio = 0x84D780ULL;
static const uint64_t kOffMinProcs = 0x84D770ULL;
static const uint64_t kOffCandBand = 0x84D9B8ULL;

typedef int (*jb_init_fn)(void);
typedef uint32_t (*kread32_fn)(uint64_t addr);
typedef uint64_t (*kread64_fn)(uint64_t addr);
typedef int (*kwrite32_fn)(uint64_t addr, uint32_t val);
typedef int (*kwrite64_fn)(uint64_t addr, uint64_t val);

static volatile sig_atomic_t gRunning = 1;
static BOOL gQuietLog = NO;
static NSString *gJbroot = nil;
static NSString *gPrefsPath = nil;
static NSString *gDirectPrefsPath = @"/var/mobile/Library/Preferences/com.loksum619.swapfix.plist";
static NSString *gLogPath = nil;
static NSString *gStatusPath = nil;

static uint64_t gBase = 0;
static jb_init_fn fn_jb_init = NULL;
static kread32_fn fn_kread32 = NULL;
static kread64_fn fn_kread64 = NULL;
static kwrite32_fn fn_kwrite32 = NULL;
static kwrite64_fn fn_kwrite64 = NULL;

static void handle_sig(int sig) {
    (void)sig;
    gRunning = 0;
}

static void logmsg(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
static void logmsg(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], msg];
    fprintf(stderr, "%s", line.UTF8String);

    if (gLogPath.length > 0) {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *dir = [gLogPath stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSDictionary *attrs = [fm attributesOfItemAtPath:gLogPath error:nil];
        if (attrs && [attrs[NSFileSize] unsignedLongLongValue] > (256ULL * 1024ULL)) {
            NSString *oldPath = [gLogPath stringByAppendingString:@".old"];
            [fm removeItemAtPath:oldPath error:nil];
            [fm moveItemAtPath:gLogPath toPath:oldPath error:nil];
        }
        if (![fm fileExistsAtPath:gLogPath]) {
            [line writeToFile:gLogPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        } else {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:gLogPath];
            if (fh) {
                [fh seekToEndOfFile];
                [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
                [fh closeFile];
            }
        }
    }
}

static NSString *sysctl_string(const char *name) {
    size_t len = 0;
    if (sysctlbyname(name, NULL, &len, NULL, 0) != 0 || len == 0) {
        return nil;
    }
    char *buf = malloc(len);
    if (!buf) return nil;
    NSString *res = nil;
    if (sysctlbyname(name, buf, &len, NULL, 0) == 0) {
        res = [NSString stringWithUTF8String:buf];
    }
    free(buf);
    return res;
}

static BOOL sysctl_get_int(const char *name, int32_t *out) {
    int32_t val = 0;
    size_t len = sizeof(val);
    if (sysctlbyname(name, &val, &len, NULL, 0) != 0 || len != sizeof(val)) {
        return NO;
    }
    *out = val;
    return YES;
}

static BOOL sysctl_set_int(const char *name, int32_t val) {
    return sysctlbyname(name, NULL, 0, &val, sizeof(val)) == 0;
}

static void init_paths(void) {
    const char *home = getenv("CFFIXED_USER_HOME");
    if (home) {
        NSString *h = [NSString stringWithUTF8String:home];
        NSRange r = [h rangeOfString:@"/var/mobile"];
        if (r.location != NSNotFound && r.location > 0) {
            gJbroot = [h substringToIndex:r.location];
        }
    }
    if (!gJbroot) {
        glob_t g;
        if (glob("/var/containers/Bundle/Application/.jbroot-*", 0, NULL, &g) == 0 && g.gl_pathc > 0) {
            gJbroot = [NSString stringWithUTF8String:g.gl_pathv[0]];
        }
        globfree(&g);
    }
    if (!gJbroot) {
        gJbroot = @"/var/jb";
    }

    gPrefsPath = [gJbroot stringByAppendingString:@"/var/mobile/Library/Preferences/com.loksum619.swapfix.plist"];
    gLogPath = [gJbroot stringByAppendingString:@"/var/mobile/Library/Logs/swapfixd.log"];
    gStatusPath = [gJbroot stringByAppendingString:@"/var/mobile/Library/Preferences/swapfix.status.json"];
}

static BOOL load_libjailbreak(void) {
    NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithObjects:
        [gJbroot stringByAppendingString:@"/basebin/libjailbreak.dylib"],
        @"/var/jb/basebin/libjailbreak.dylib",
        @"/var/jb/usr/lib/libjailbreak.dylib",
        nil];

    glob_t g;
    if (glob("/var/containers/Bundle/Application/.jbroot-*/basebin/libjailbreak.dylib", 0, NULL, &g) == 0) {
        for (size_t i = 0; i < g.gl_pathc; i++) {
            [candidates addObject:[NSString stringWithUTF8String:g.gl_pathv[i]]];
        }
    }
    globfree(&g);

    void *handle = NULL;
    for (NSString *path in candidates) {
        handle = dlopen(path.UTF8String, RTLD_NOW);
        if (handle) {
            logmsg(@"loaded libjailbreak from %@", path);
            break;
        }
    }
    if (!handle) {
        logmsg(@"ERROR: failed to dlopen libjailbreak.dylib (%s)", dlerror());
        return NO;
    }

    fn_jb_init = (jb_init_fn)dlsym(handle, "jbclient_initialize_primitives");
    fn_kread32 = (kread32_fn)dlsym(handle, "kread32");
    fn_kread64 = (kread64_fn)dlsym(handle, "kread64");
    fn_kwrite32 = (kwrite32_fn)dlsym(handle, "kwrite32");
    fn_kwrite64 = (kwrite64_fn)dlsym(handle, "kwrite64");
    void *si = dlsym(handle, "gSystemInfo");

    if (!fn_jb_init || !fn_kread32 || !fn_kread64 || !fn_kwrite32 || !fn_kwrite64 || !si) {
        logmsg(@"ERROR: missing libjailbreak symbols");
        return NO;
    }

    int rc = fn_jb_init();
    if (rc != 0) {
        logmsg(@"ERROR: jbclient_initialize_primitives failed rc=%d", rc);
        return NO;
    }

    uint64_t *info = (uint64_t *)si;
    uint64_t slide = info[0];
    uint64_t sbase = info[1];
    uint64_t base = info[2];
    if (base == 0) base = sbase + slide;
    gBase = base;

    if (gBase == 0 || fn_kread32(gBase) != 0xFEEDFACF) {
        logmsg(@"ERROR: invalid kernel base 0x%llx", gBase);
        return NO;
    }

    logmsg(@"kernel base=0x%llx slide=0x%llx", gBase, slide);
    return YES;
}

static BOOL check_i32_match(const char *label, uint64_t off, int32_t a, int32_t b, const char *sysctlName) {
    int32_t cur = (int32_t)fn_kread32(gBase + off);
    if (cur != a && cur != b) {
        logmsg(@"VALIDATE FAIL %s off=0x%llx cur=%d expected=%d|%d", label, off, cur, a, b);
        return NO;
    }
    if (sysctlName) {
        int32_t sc = 0;
        if (!sysctl_get_int(sysctlName, &sc) || sc != cur) {
            logmsg(@"VALIDATE FAIL %s sysctl=%d kread=%d", label, sc, cur);
            return NO;
        }
    }
    return YES;
}

static BOOL validate_kernel_offsets(void) {
    uint64_t hiwater = fn_kread64(gBase + kOffTriple);
    uint64_t rthresh = fn_kread64(gBase + kOffReclaimThresh);
    uint64_t rmin = fn_kread64(gBase + kOffReclaimMin);
    if (hiwater != 256ULL) {
        logmsg(@"VALIDATE FAIL triple_hiwater=%llu", hiwater);
        return NO;
    }
    if (rthresh != 870ULL && rthresh != UINT64_MAX) {
        logmsg(@"VALIDATE FAIL reclaim_thresh=0x%llx", rthresh);
        return NO;
    }
    if (rmin != 665ULL && rmin != UINT64_MAX) {
        logmsg(@"VALIDATE FAIL reclaim_min=0x%llx", rmin);
        return NO;
    }

    uint32_t cfg = fn_kread32(gBase + kOffConfig);
    uint32_t files = fn_kread32(gBase + kOffConfig + 4);
    if (cfg < 1 || cfg > 64 || files > 64) {
        logmsg(@"VALIDATE FAIL config=%u files=%u", cfg, files);
        return NO;
    }

    if (!check_i32_match("swap_all", kOffSwapAll, 0, 1, "kern.memorystatus_swap_all_apps")) return NO;
    if (!check_i32_match("pages_max", kOffPagesMax, 118400, INT32_MAX, "kern.memorystatus_freeze_pages_max")) return NO;
    if (!check_i32_match("demotions", kOffDemotions, 2, 4, "kern.memorystatus_max_freeze_demotions_daily")) return NO;
    if (!check_i32_match("pages_min", kOffPagesMin, 512, 64, "kern.memorystatus_freeze_pages_min")) return NO;
    if (!check_i32_match("proc_max", kOffProcMax, 20, 32, "kern.memorystatus_freeze_processes_max")) return NO;
    if (!check_i32_match("ratio", kOffRatio, 2, 0, "kern.memorystatus_freeze_private_shared_pages_ratio")) return NO;
    if (!check_i32_match("min_procs", kOffMinProcs, 4, 0, "kern.memorystatus_freeze_min_processes")) return NO;
    if (!check_i32_match("cand_band", kOffCandBand, 20, 40, "kern.memorystatus_freeze_max_candidate_band")) return NO;

    return YES;
}

static BOOL apply_kernel(double swapGB, BOOL swapAll) {
    if (!validate_kernel_offsets()) {
        return NO;
    }

    if (swapGB < 0.625 || swapGB > 4.0) swapGB = 2.0;
    uint32_t targetFiles = (uint32_t)llround(swapGB * 8.0);
    if (targetFiles < 5) targetFiles = 5;
    if (targetFiles > 32) targetFiles = 32;

    BOOL ok = YES;
    ok &= (fn_kwrite32(gBase + kOffConfig, targetFiles) == 0);
    ok &= (fn_kwrite64(gBase + kOffReclaimThresh, UINT64_MAX) == 0);
    ok &= (fn_kwrite64(gBase + kOffReclaimMin, UINT64_MAX) == 0);
    ok &= (fn_kwrite32(gBase + kOffSwapAll, swapAll ? 1U : 0U) == 0);
    ok &= (fn_kwrite32(gBase + kOffPagesMax, (uint32_t)INT32_MAX) == 0);
    ok &= (fn_kwrite32(gBase + kOffDemotions, 4U) == 0);
    ok &= (fn_kwrite32(gBase + kOffPagesMin, 64U) == 0);
    ok &= (fn_kwrite32(gBase + kOffProcMax, 32U) == 0);
    ok &= (fn_kwrite32(gBase + kOffRatio, 0U) == 0);
    ok &= (fn_kwrite32(gBase + kOffMinProcs, 0U) == 0);
    ok &= (fn_kwrite32(gBase + kOffCandBand, 40U) == 0);

    sysctl_set_int("kern.memorystatus_apps_idle_delay_time", 0);
    sysctl_set_int("kern.memorystatus_sysprocs_idle_delay_time", 0);

    uint32_t rbCfg = fn_kread32(gBase + kOffConfig);
    uint32_t rbFiles = fn_kread32(gBase + kOffConfig + 4);
    logmsg(@"apply_kernel gb=%.3g targetFiles=%u rbCfg=%u curFiles=%u swapAll=%d ok=%d",
           swapGB, targetFiles, rbCfg, rbFiles, swapAll ? 1 : 0, ok ? 1 : 0);
    return ok;
}

static NSDictionary *load_prefs(NSDate **outMtime) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *chosen = nil;
    if ([fm fileExistsAtPath:gPrefsPath]) {
        chosen = gPrefsPath;
    } else if ([fm fileExistsAtPath:gDirectPrefsPath]) {
        chosen = gDirectPrefsPath;
    }
    if (!chosen) return @{};

    if (outMtime) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:chosen error:nil];
        *outMtime = attrs[NSFileModificationDate];
    }
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:chosen];
    return d ?: @{};
}

static NSString *bid_for_pid(pid_t pid, NSMutableDictionary<NSNumber *, NSString *> *cache) {
    NSNumber *key = @(pid);
    NSString *cached = cache[key];
    if (cached) return cached.length > 0 ? cached : nil;

    char buf[4096];
    int len = proc_pidpath(pid, buf, sizeof(buf));
    if (len <= 0) {
        cache[key] = @"";
        return nil;
    }
    NSString *path = [NSString stringWithUTF8String:buf];
    if ([path hasPrefix:@"/System/Library/CoreServices/"]) {
        cache[key] = @"";
        return nil;
    }
    NSRange appRange = [path rangeOfString:@".app/"];
    if (appRange.location == NSNotFound) {
        cache[key] = @"";
        return nil;
    }
    NSString *appDir = [path substringToIndex:appRange.location + 4];
    NSString *plistPath = [appDir stringByAppendingPathComponent:@"Info.plist"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    NSString *bid = info[@"CFBundleIdentifier"];
    if ([bid isKindOfClass:[NSString class]] && bid.length > 0) {
        cache[key] = bid;
        return bid;
    }
    cache[key] = @"";
    return nil;
}

static void protect_pass(NSSet<NSString *> *protectedBids, NSMutableDictionary<NSNumber *, NSString *> *pidCache) {
    const size_t bufSize = 65536;
    void *buf = malloc(bufSize);
    if (!buf) return;

    int bytes = memorystatus_control(SF_MEMSTATUS_CMD_GET_PRIORITY_LIST, 0, 0, buf, bufSize);
    if (bytes <= 0) {
        free(buf);
        return;
    }

    int count = bytes / (int)sizeof(sf_memstatus_entry_t);
    sf_memstatus_entry_t *entries = (sf_memstatus_entry_t *)buf;
    NSMutableSet<NSNumber *> *livePids = [NSMutableSet setWithCapacity:count];

    for (int i = 0; i < count; i++) {
        pid_t pid = entries[i].pid;
        if (pid <= 0) continue;
        [livePids addObject:@(pid)];

        // Skip processes with active assertions (foreground/system critical)
        if (entries[i].state & SF_MEMSTATUS_STATE_ASSERTION) continue;

        NSString *bid = bid_for_pid(pid, pidCache);
        if (!bid) continue;

        BOOL isProtected = [protectedBids containsObject:bid];
        int32_t curPrio = entries[i].priority;

        if (isProtected) {
            if (curPrio != 95) {
                sf_memstatus_props_t props = { .priority = 95, .user_data = 0 };
                int rc = memorystatus_control(SF_MEMSTATUS_CMD_SET_PRIORITY_PROPERTIES, pid, 0, &props, sizeof(props));
                if (!gQuietLog || rc != 0) {
                    logmsg(@"protect pid=%d %d->95 %@ rc=%d", pid, curPrio, bid, rc);
                }
            }
        } else {
            // Restore previously protected apps (band 95) back to 20 once unchecked
            if (!(entries[i].state & SF_MEMSTATUS_STATE_FROZEN) && curPrio == 95) {
                sf_memstatus_props_t props = { .priority = 20, .user_data = 0 };
                memorystatus_control(SF_MEMSTATUS_CMD_SET_PRIORITY_PROPERTIES, pid, 0, &props, sizeof(props));
            }
        }
    }

    // Prune dead PIDs from cache
    for (NSNumber *pidKey in [pidCache allKeys]) {
        if (![livePids containsObject:pidKey]) {
            [pidCache removeObjectForKey:pidKey];
        }
    }
    free(buf);
}

static void write_status(NSString *hw, NSString *osver, double swapGB, BOOL swapAll, NSUInteger protectedCount) {
    if (!gStatusPath.length) return;
    NSString *dir = [gStatusPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSDictionary *status = @{
        @"device": hw ?: @"",
        @"osversion": osver ?: @"",
        @"swap_gb": @(swapGB),
        @"swap_all_apps": @(swapAll),
        @"protected_count": @(protectedCount),
        @"updated": @([[NSDate date] timeIntervalSince1970]),
    };
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:status options:0 error:nil];
    if (jsonData) {
        [jsonData writeToFile:gStatusPath atomically:YES];
    }
}

int main(int argc, const char *argv[]) {
    (void)argc;
    (void)argv;

    signal(SIGTERM, handle_sig);
    signal(SIGINT, handle_sig);

    @autoreleasepool {
        init_paths();
        logmsg(@"swapfixd starting jbroot=%@", gJbroot);

        NSString *hw = sysctl_string("hw.machine");
        NSString *osver = sysctl_string("kern.osversion");
        if (![hw isEqualToString:kTargetMachine] || ![osver isEqualToString:kTargetOSVersion]) {
            logmsg(@"ABORT: unsupported device %@ / %@ (expected %@ / %@)", hw, osver, kTargetMachine, kTargetOSVersion);
            return 1;
        }

        if (!load_libjailbreak()) {
            return 1;
        }

        NSDate *lastMtime = nil;
        NSDictionary *prefs = load_prefs(&lastMtime);
        double swapGB = prefs[@"swap_gb"] ? [prefs[@"swap_gb"] doubleValue] : 2.0;
        BOOL swapAll = prefs[@"swap_all_apps"] ? [prefs[@"swap_all_apps"] boolValue] : YES;
        gQuietLog = prefs[@"quiet_log"] ? [prefs[@"quiet_log"] boolValue] : NO;
        double lastClearReq = [prefs[@"clear_log_req"] doubleValue];
        NSArray *protectArr = [prefs[@"protect_bids"] isKindOfClass:[NSArray class]] ? prefs[@"protect_bids"] : @[];
        NSSet<NSString *> *protectedBids = [NSSet setWithArray:protectArr];

        if (!apply_kernel(swapGB, swapAll)) {
            logmsg(@"ABORT: kernel validation failed, exiting without writing");
            return 2;
        }

        write_status(hw, osver, swapGB, swapAll, protectedBids.count);

        NSMutableDictionary<NSNumber *, NSString *> *pidCache = [NSMutableDictionary dictionary];
        int tick = 0;

        while (gRunning) {
            @autoreleasepool {
                NSDate *curMtime = nil;
                NSDictionary *newPrefs = load_prefs(&curMtime);
                if (curMtime && (!lastMtime || ![curMtime isEqualToDate:lastMtime])) {
                    lastMtime = curMtime;
                    double newGB = newPrefs[@"swap_gb"] ? [newPrefs[@"swap_gb"] doubleValue] : 2.0;
                    BOOL newAll = newPrefs[@"swap_all_apps"] ? [newPrefs[@"swap_all_apps"] boolValue] : YES;
                    gQuietLog = newPrefs[@"quiet_log"] ? [newPrefs[@"quiet_log"] boolValue] : NO;
                    double clearReq = [newPrefs[@"clear_log_req"] doubleValue];
                    if (clearReq > lastClearReq) {
                        lastClearReq = clearReq;
                        NSFileManager *fm = [NSFileManager defaultManager];
                        [fm removeItemAtPath:[gLogPath stringByAppendingString:@".old"] error:nil];
                        [[NSData data] writeToFile:gLogPath atomically:NO];
                        logmsg(@"log cleared by user");
                    }
                    NSArray *arr = [newPrefs[@"protect_bids"] isKindOfClass:[NSArray class]] ? newPrefs[@"protect_bids"] : @[];
                    protectedBids = [NSSet setWithArray:arr];
                    if (newGB != swapGB || newAll != swapAll) {
                        swapGB = newGB;
                        swapAll = newAll;
                        apply_kernel(swapGB, swapAll);
                    }
                    write_status(hw, osver, swapGB, swapAll, protectedBids.count);
                }

                if (protectedBids.count > 0) {
                    protect_pass(protectedBids, pidCache);
                }

                if (++tick >= 5) {
                    tick = 0;
                    write_status(hw, osver, swapGB, swapAll, protectedBids.count);
                }
            }
            sleep(3);
        }
    }
    return 0;
}
