//
//  IMDiagnosticsSheetViewController.m
//  ImmortalizerJailed
//

#import "IMDiagnosticsSheetViewController.h"
#import "IMTheme.h"
#import "IMState.h"
#import "IMLog.h"
#import "IMUI.h"
#import "Compat.h"
#import "IMStrings.h"
#import "IMAudioKeepAlive.h"
#import <AVFoundation/AVFoundation.h>

@interface IMDiagnosticsSheetViewController ()
@property (nonatomic, copy) NSArray<NSArray<NSDictionary<NSString *, id> *> *> *sections;
@property (nonatomic, copy) NSArray<NSString *> *sectionTitles;
@end

@implementation IMDiagnosticsSheetViewController

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = IMLocalized(@"Diagnostics");
    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44;

    UIBarButtonItem *share = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(shareTapped)];
    UIBarButtonItem *copy = [[UIBarButtonItem alloc] initWithTitle:IMLocalized(@"Copy") style:UIBarButtonItemStylePlain target:self action:@selector(copyTapped)];
    UIBarButtonItem *clear = [[UIBarButtonItem alloc] initWithTitle:IMLocalized(@"Clear") style:UIBarButtonItemStylePlain target:self action:@selector(clearTapped)];
    clear.tintColor = IMTheme.danger;
    self.navigationItem.rightBarButtonItems = @[share, copy, clear];

    if (self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                              target:self
                                                                                              action:@selector(doneTapped)];
    }

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(languageChanged:) name:IMLanguageDidChangeNotification object:nil];
    [self rebuild];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self languageChanged:nil];
}
- (void)languageChanged:(NSNotification *)note {
    self.title = IMLocalized(@"Diagnostics");
    self.view.semanticContentAttribute = IMIsRightToLeft() ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    self.navigationItem.rightBarButtonItems[1].title = IMLocalized(@"Copy");
    self.navigationItem.rightBarButtonItems[2].title = IMLocalized(@"Clear");
    [self rebuild];
}

- (void)doneTapped {
    [self dismissViewControllerAnimated:YES completion:^{
        [[NSNotificationCenter defaultCenter] postNotificationName:IMSheetDidDismissNotification object:self];
    }];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    // Covers dismissal initiated by the host app or by UIKit, where neither
    // Done nor the interactive presentation delegate runs.
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [[NSNotificationCenter defaultCenter] postNotificationName:IMSheetDidDismissNotification object:self];
    }
}

- (void)rebuild {
    IMState *state = IMState.shared;
    AVAudioSession *session = AVAudioSession.sharedInstance;

    NSArray *status = @[
        @{@"key": @"Enabled", @"value": state.enabled ? @"Yes" : @"No"},
        @{@"key": @"Active strategy", @"value": state.activeStrategyDescription},
        @{@"key": @"Preferred strategy", @"value": [state strategyName:state.preferredStrategy]},
        @{@"key": @"Physical background", @"value": state.physicalBackground ? @"Yes" : @"No"},
        @{@"key": @"App inactive", @"value": state.appInactive ? @"Yes" : @"No"},
        @{@"key": @"Pause shield", @"value": state.pauseShieldActive ? @"Active" : @"Expired"},
        @{@"key": @"Action", @"value": @"Run checks"},
    ];

    NSArray *environment = @[
        @{@"key": @"iOS", @"value": IMOSVersionString()},
        @{@"key": @"Device", @"value": IMHardwareModel()},
        @{@"key": @"App", @"value": state.appName},
        @{@"key": @"Bundle", @"value": state.bundleIdentifier},
        @{@"key": @"Background modes", @"value": [state backgroundModesDescription]},
        @{@"key": @"Scenes", @"value": [NSString stringWithFormat:@"%lu", (unsigned long)UIApplication.sharedApplication.connectedScenes.count]},
        @{@"key": @"Tweak", @"value": IMVersionString},
    ];

    NSArray *hooks = @[
        @{@"key": @"Scene filtering", @"value": state.sceneHookInstalled ? @"Installed" : @"Unavailable"},
        @{@"key": @"Lifecycle suppression", @"value": state.lifecycleHookInstalled ? @"Installed" : @"Unavailable"},
        @{@"key": @"Pause shield", @"value": state.pauseShieldInstalled ? @"Installed" : @"Unavailable"},
        @{@"key": @"Notification forwarding", @"value": state.notificationHookInstalled ? @"Installed" : @"Unavailable"},
        @{@"key": @"Picture in Picture", @"value": state.pipAvailable ? @"Available" : @"Unavailable"},
    ];

    NSArray *audio = @[
        @{@"key": @"Audio mode", @"value": state.hasAudioMode ? @"Declared" : @"Missing"},
        @{@"key": @"Session category", @"value": state.audioCategory ?: session.category ?: @"unknown"},
        @{@"key": @"Session active", @"value": IMAudioSessionIsActive() ? @"Yes" : @"No"},
        @{@"key": @"Silent engine", @"value": state.silentAudioRunning ? @"Running" : @"Stopped"},
        @{@"key": @"Interruptions", @"value": [NSString stringWithFormat:@"%ld", (long)state.interruptionCount]},
        @{@"key": @"PiP running", @"value": state.pictureInPictureRunning ? @"Yes" : @"No"},
        @{@"key": @"PiP possible", @"value": state.pictureInPicturePossible ? @"Yes" : @"No"},
        @{@"key": @"Location running", @"value": state.locationRunning ? @"Yes" : @"No"},
        @{@"key": @"Background task", @"value": state.backgroundTaskRunning ? @"Active" : @"Inactive"},
        @{@"key": @"Last error", @"value": state.lastError ?: @"None"},
    ];

    NSMutableArray *log = [NSMutableArray array];
    for (NSString *line in IMLogRecentLines(120)) {
        [log addObject:@{@"key": line, @"value": @"", @"log": @YES}];
    }
    if (log.count == 0) {
        [log addObject:@{@"key": @"No log entries yet.", @"value": @"", @"log": @YES}];
    }

    self.sectionTitles = @[@"Status", @"Environment", @"Hooks", @"Audio & keepalive", @"Recent log"];
    self.sections = @[status, environment, hooks, audio, log];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return IMLocalized(self.sectionTitles[section]);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *row = self.sections[indexPath.section][indexPath.row];
    BOOL isLog = [row[@"log"] boolValue];

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"cell"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.backgroundColor = IMTheme.cardBackground;
    }

    cell.textLabel.text = isLog ? row[@"key"] : IMLocalized(row[@"key"]);
    cell.detailTextLabel.text = IMLocalized(row[@"value"]);
    cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.textLabel.textColor = UIColor.labelColor;

    if (isLog) {
        cell.textLabel.font = IMTheme.monoFont;
        cell.textLabel.numberOfLines = 0;
        cell.detailTextLabel.text = nil;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else {
        cell.textLabel.font = IMTheme.bodyFont;
        cell.textLabel.numberOfLines = 0;
        cell.detailTextLabel.font = IMTheme.captionFont;
        cell.detailTextLabel.textColor = IMTheme.secondaryLabel;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        if ([row[@"key"] isEqualToString:@"Action"]) {
            cell.textLabel.textColor = IMTheme.accent;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = self.sections[indexPath.section][indexPath.row];
    if ([row[@"key"] isEqualToString:@"Action"]) {
        [self runChecks];
    }
}

- (void)runChecks {
    IMState *state = IMState.shared;
    IMLog(@"--- diagnostics check ---");
    IMLog(@"enabled=%d suppress=%d preferred=%@ active=%@",
          state.enabled, state.suppressLifecycle,
          [state strategyName:state.preferredStrategy],
          [state strategyName:state.activeStrategy]);
    IMLog(@"background=%d inactive=%d modes=%@ audio=%d location=%d pip=%d",
          state.physicalBackground, state.appInactive,
          [state backgroundModesDescription], state.hasAudioMode,
          state.hasLocationMode, state.pipAvailable);
    IMLog(@"hooks scene=%d lifecycle=%d pause=%d notifications=%d",
          state.sceneHookInstalled, state.lifecycleHookInstalled,
          state.pauseShieldInstalled, state.notificationHookInstalled);
    IMLog(@"audio engine=%d sessionActive=%d category=%@",
          state.silentAudioRunning, IMAudioSessionIsActive(),
          state.audioCategory ?: @"unknown");
    [self rebuild];
}

- (NSString *)reportText {
    NSMutableString *report = [NSMutableString string];
    [report appendFormat:@"Immortalizer %@ diagnostics\n", IMVersionString];
    [report appendFormat:@"%@ • %@\n\n", IMOSVersionString(), IMHardwareModel()];

    [self.sections enumerateObjectsUsingBlock:^(NSArray<NSDictionary<NSString *,id> *> *rows, NSUInteger section, BOOL *stop) {
        if (section >= 4) return;
        [report appendFormat:@"== %@ ==\n", self.sectionTitles[section]];
        for (NSDictionary *row in rows) {
            NSString *value = row[@"value"];
            if (value.length) {
                [report appendFormat:@"%@: %@\n", row[@"key"], value];
            } else {
                [report appendFormat:@"%@\n", row[@"key"]];
            }
        }
        [report appendString:@"\n"];
    }];

    [report appendString:@"== Recent log ==\n"];
    [report appendString:IMLogRecentText(200)];
    [report appendString:@"\n"];
    return report;
}

- (void)copyTapped {
    UIPasteboard.generalPasteboard.string = [self reportText];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:IMLocalized(@"Copied")
                                                                   message:IMLocalized(@"Diagnostics copied to the clipboard.")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:IMLocalized(@"OK") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearTapped {
    IMLogClear();
    [self rebuild];
}

- (void)shareTapped {
    UIActivityViewController *controller = [[UIActivityViewController alloc] initWithActivityItems:@[[self reportText]] applicationActivities:nil];
    controller.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.firstObject;
    [self presentViewController:controller animated:YES completion:nil];
}

@end
