#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import "SwapFixCommon.h"

@interface PSViewController : UIViewController
@end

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
        @{@"label": @"3 GB", @"gb": @3.0},
        @{@"label": @"4 GB", @"gb": @4.0},
    ];

    NSDictionary *prefs = SFReadPrefs();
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
    double prevGB = self.selectedGB;
    double newGB = [item[@"gb"] doubleValue];
    self.selectedGB = newGB;

    NSMutableDictionary *d = SFReadPrefs();
    d[@"swap_gb"] = @(self.selectedGB);
    SFWritePrefs(d);

    [tableView reloadData];

    if (newGB < prevGB - 0.01) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"容量已調小"
                                                                       message:@"縮小 Swap 容量已儲存，需要重新啟動手機（或 Userspace Reboot）後才會完全釋放舊的 swapfile。"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}

@end
