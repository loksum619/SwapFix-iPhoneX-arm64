#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "SwapFixCommon.h"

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

@interface SwapFixAppPicker : PSViewController <UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) NSArray<NSDictionary *> *allApps;
@property (nonatomic, strong) NSArray<NSDictionary *> *selectedApps;
@property (nonatomic, strong) NSArray<NSDictionary *> *unselectedApps;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedBids;
@property (nonatomic, copy) NSString *query;
@end

@implementation SwapFixAppPicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"選擇保護 App";

    NSDictionary *prefs = SFReadPrefs();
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
    self.allApps = list;

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchBar.placeholder = @"搜尋 App 名稱或 Bundle ID";
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"全不選"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(clearAllTapped)];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    [self.view addSubview:self.tableView];

    [self rebuildSections];
}

- (void)rebuildSections {
    NSMutableArray<NSDictionary *> *sel = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *unsel = [NSMutableArray array];
    NSString *q = [self.query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    for (NSDictionary *item in self.allApps) {
        NSString *name = item[@"name"];
        NSString *bid = item[@"bid"];
        if (q.length > 0) {
            BOOL hitName = ([name rangeOfString:q options:NSCaseInsensitiveSearch].location != NSNotFound);
            BOOL hitBid = ([bid rangeOfString:q options:NSCaseInsensitiveSearch].location != NSNotFound);
            if (!hitName && !hitBid) continue;
        }
        if ([self.selectedBids containsObject:bid]) {
            [sel addObject:item];
        } else {
            [unsel addObject:item];
        }
    }

    self.selectedApps = sel;
    self.unselectedApps = unsel;
    self.title = [NSString stringWithFormat:@"保護 App (%lu)", (unsigned long)self.selectedBids.count];
    self.navigationItem.rightBarButtonItem.enabled = (self.selectedBids.count > 0);
}

- (void)saveSelection {
    NSMutableDictionary *d = SFReadPrefs();
    d[@"protect_bids"] = [[self.selectedBids allObjects] sortedArrayUsingSelector:@selector(compare:)];
    SFWritePrefs(d);
}

- (void)clearAllTapped {
    if (self.selectedBids.count == 0) return;
    [self.selectedBids removeAllObjects];
    [self saveSelection];
    [self rebuildSections];
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.query = searchController.searchBar.text ?: @"";
    [self rebuildSections];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0) {
        return [NSString stringWithFormat:@"已勾選保護 (%lu)", (unsigned long)self.selectedApps.count];
    }
    return [NSString stringWithFormat:@"其他應用程式 (%lu)", (unsigned long)self.unselectedApps.count];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    return (section == 0) ? (NSInteger)self.selectedApps.count : (NSInteger)self.unselectedApps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"AppCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    NSArray<NSDictionary *> *arr = (indexPath.section == 0) ? self.selectedApps : self.unselectedApps;
    NSDictionary *item = arr[(NSUInteger)indexPath.row];
    NSString *bid = item[@"bid"];
    cell.textLabel.text = item[@"name"];
    cell.detailTextLabel.text = bid;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.accessoryType = [self.selectedBids containsObject:bid] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray<NSDictionary *> *arr = (indexPath.section == 0) ? self.selectedApps : self.unselectedApps;
    NSDictionary *item = arr[(NSUInteger)indexPath.row];
    NSString *bid = item[@"bid"];

    if ([self.selectedBids containsObject:bid]) {
        [self.selectedBids removeObject:bid];
    } else {
        [self.selectedBids addObject:bid];
    }

    [self saveSelection];
    [self rebuildSections];
    [tableView reloadData];
}

@end
