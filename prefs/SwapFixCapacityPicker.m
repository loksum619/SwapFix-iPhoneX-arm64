#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <math.h>

@interface PSViewController : UIViewController
@end

static NSString *const kSwapFixCapPrefsPath = @"/var/mobile/Library/Preferences/com.gavin.swapfix.plist";

@interface SwapFixCapacityPicker : PSViewController <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSDictionary *> *options;
@property (nonatomic, assign) double selectedGB;
@end

@implementation SwapFixCapacityPicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"swap 容量";

    self.options = @[
        @{@"label": @"640 MB（預設）", @"gb": @0.625},
        @{@"label": @"1 GB", @"gb": @1.0},
        @{@"label": @"2 GB（推薦 iPhone X）", @"gb": @2.0},
        @{@"label": @"4 GB", @"gb": @4.0},
    ];

    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kSwapFixCapPrefsPath];
    self.selectedGB = prefs[@"swap_gb"] ? [prefs[@"swap_gb"] doubleValue] : 2.0;

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    [self.view addSubview:self.tableView];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    (void)section;
    return (NSInteger)self.options.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"CapCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellID];
    }
    NSDictionary *item = self.options[(NSUInteger)indexPath.row];
    double gb = [item[@"gb"] doubleValue];
    cell.textLabel.text = item[@"label"];
    cell.accessoryType = (fabs(gb - self.selectedGB) < 0.01) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = self.options[(NSUInteger)indexPath.row];
    self.selectedGB = [item[@"gb"] doubleValue];

    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:kSwapFixCapPrefsPath];
    NSMutableDictionary *d = old ? [old mutableCopy] : [NSMutableDictionary dictionary];
    d[@"swap_gb"] = @(self.selectedGB);
    NSString *dir = [kSwapFixCapPrefsPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [d writeToFile:kSwapFixCapPrefsPath atomically:YES];

    [tableView reloadData];
}

@end
