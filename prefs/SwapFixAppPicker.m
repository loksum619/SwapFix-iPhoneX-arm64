#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface PSViewController : UIViewController
@end

@interface LSApplicationProxy : NSObject
@property (nonatomic, readonly) NSString *applicationIdentifier;
@property (nonatomic, readonly) NSString *applicationType;
- (NSString *)localizedName;
@end

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (NSArray<LSApplicationProxy *> *)allInstalledApplications;
@end

static NSString *const kSwapFixAppPrefsPath = @"/var/mobile/Library/Preferences/com.gavin.swapfix.plist";

@interface SwapFixAppPicker : PSViewController <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSDictionary *> *apps;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedBids;
@end

@implementation SwapFixAppPicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"選擇保護 App";

    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kSwapFixAppPrefsPath];
    NSArray *saved = [prefs[@"protect_bids"] isKindOfClass:[NSArray class]] ? prefs[@"protect_bids"] : @[];
    self.selectedBids = [NSMutableSet setWithArray:saved];

    NSMutableArray<NSDictionary *> *list = [NSMutableArray array];
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    if (wsClass) {
        LSApplicationWorkspace *ws = [wsClass defaultWorkspace];
        for (LSApplicationProxy *proxy in [ws allInstalledApplications]) {
            NSString *bid = proxy.applicationIdentifier;
            NSString *type = proxy.applicationType;
            if (!bid.length || ![type isEqualToString:@"User"]) continue;
            NSString *name = [proxy localizedName] ?: bid;
            [list addObject:@{@"name": name, @"bid": bid}];
        }
    }

    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    self.apps = list;

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    [self.view addSubview:self.tableView];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    (void)section;
    return (NSInteger)self.apps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"AppCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    NSDictionary *item = self.apps[(NSUInteger)indexPath.row];
    NSString *bid = item[@"bid"];
    cell.textLabel.text = item[@"name"];
    cell.detailTextLabel.text = bid;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.accessoryType = [self.selectedBids containsObject:bid] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = self.apps[(NSUInteger)indexPath.row];
    NSString *bid = item[@"bid"];

    if ([self.selectedBids containsObject:bid]) {
        [self.selectedBids removeObject:bid];
    } else {
        [self.selectedBids addObject:bid];
    }

    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:kSwapFixAppPrefsPath];
    NSMutableDictionary *d = old ? [old mutableCopy] : [NSMutableDictionary dictionary];
    d[@"protect_bids"] = [[self.selectedBids allObjects] sortedArrayUsingSelector:@selector(compare:)];
    NSString *dir = [kSwapFixAppPrefsPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [d writeToFile:kSwapFixAppPrefsPath atomically:YES];

    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end
