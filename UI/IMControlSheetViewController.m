//
//  IMControlSheetViewController.m
//  ImmortalizerJailed
//

#import "IMControlSheetViewController.h"
#import "IMDiagnosticsSheetViewController.h"
#import "IMStatusCapsule.h"
#import "IMTheme.h"
#import "IMUI.h"
#import "IMState.h"
#import "IMKeepAlive.h"
#import "IMLog.h"
#import "Compat.h"
#import "IMStrings.h"
#import "IMUpdateChecker.h"

@interface IMControlSheetViewController ()
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stackView;
@end

@implementation IMControlSheetViewController

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"ImmortalizerJailed";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self
                                                                                           action:@selector(doneTapped)];

    self.scrollView = [[IMSheetScrollView alloc] initWithFrame:CGRectZero];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.delaysContentTouches = NO;
    [self.view addSubview:self.scrollView];

    self.stackView = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.stackView.translatesAutoresizingMaskIntoConstraints = NO;
    self.stackView.axis = UILayoutConstraintAxisVertical;
    self.stackView.spacing = 12;
    self.stackView.layoutMargins = UIEdgeInsetsMake(20, 20, 28, 20);
    self.stackView.layoutMarginsRelativeArrangement = YES;
    [self.scrollView addSubview:self.stackView];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.stackView.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor],
        [self.stackView.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor],
        [self.stackView.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor],
        [self.stackView.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor],
        [self.stackView.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor],
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(stateChanged:)
                                                 name:IMStateDidChangeNotification
                                               object:nil];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stateChanged:) name:IMLanguageDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stateChanged:) name:IMUpdateDidChangeNotification object:nil];
    [self reloadContent];
    [IMUpdateChecker.shared checkIfNeeded];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)stateChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self reloadContent];
    });
}

- (void)doneTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        [[NSNotificationCenter defaultCenter] postNotificationName:IMSheetDidDismissNotification object:self];
    }
}

#pragma mark - Content

- (void)reloadContent {
    self.view.semanticContentAttribute = IMIsRightToLeft() ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    self.navigationController.navigationBar.semanticContentAttribute = self.view.semanticContentAttribute;
    for (UIView *view in self.stackView.arrangedSubviews) {
        [self.stackView removeArrangedSubview:view];
        [view removeFromSuperview];
    }

    IMState *state = IMState.shared;

    [self.stackView addArrangedSubview:[self headerCardForState:state]];
    [self.stackView addArrangedSubview:[self primaryCardForState:state]];

    if (!state.hasAudioMode) {
        [self.stackView addArrangedSubview:[self warningCard]];
    }

    [self.stackView addArrangedSubview:[self strategyCardForState:state]];
    [self.stackView addArrangedSubview:[self suppressionCardForState:state]];
    [self.stackView addArrangedSubview:[self preferencesCard]];
    [self.stackView addArrangedSubview:[self diagnosticsCard]];

    UIButton *github = [UIButton buttonWithType:UIButtonTypeSystem];
    [IMTheme applyCardStyle:github];
    [github setTitle:@"GitHub" forState:UIControlStateNormal];
    [github setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    github.titleLabel.font = IMTheme.headlineFont;
    github.titleLabel.adjustsFontForContentSizeCategory = YES;
    github.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    github.contentEdgeInsets = UIEdgeInsetsMake(14, 16, 14, 16);
    [github addTarget:self action:@selector(openGitHubTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.stackView addArrangedSubview:github];
    [github.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;

    UILabel *footer = [self labelWithText:[NSString stringWithFormat:IMLocalized(@"Immortalizer %@ © Sergy  •  %@"), IMVersionString, IMOSVersionString()]
                                     font:IMTheme.captionFont
                                    color:UIColor.tertiaryLabelColor];
    footer.textAlignment = NSTextAlignmentCenter;
    footer.numberOfLines = 0;
    [self.stackView addArrangedSubview:footer];
}

- (UIView *)headerCardForState:(IMState *)state {
    UIView *iconContainer = [[UIView alloc] initWithFrame:CGRectZero];
    iconContainer.translatesAutoresizingMaskIntoConstraints = NO;
    iconContainer.backgroundColor = [IMTheme.accent colorWithAlphaComponent:0.14];
    iconContainer.layer.cornerRadius = 12;
    iconContainer.layer.cornerCurve = kCACornerCurveContinuous;
    [iconContainer.widthAnchor constraintEqualToConstant:44].active = YES;
    [iconContainer.heightAnchor constraintEqualToConstant:44].active = YES;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"app.fill"]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = IMTheme.accent;
    [iconContainer addSubview:icon];
    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:iconContainer.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:iconContainer.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:22],
        [icon.heightAnchor constraintEqualToConstant:22],
    ]];

    UILabel *name = [self labelWithText:state.appName font:IMTheme.titleFont color:UIColor.labelColor];
    UILabel *bundle = [self labelWithText:state.bundleIdentifier font:IMTheme.captionFont color:IMTheme.secondaryLabel];

    UILabel *pill = [self labelWithText:(state.enabled ? IMLocalized(@"Immortalized") : IMLocalized(@"At rest"))
                                   font:[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]
                                  color:(state.enabled ? IMTheme.accent : IMTheme.secondaryLabel)];
    UIView *pillContainer = [[UIView alloc] initWithFrame:CGRectZero];
    pillContainer.translatesAutoresizingMaskIntoConstraints = NO;
    pillContainer.backgroundColor = state.enabled
        ? [IMTheme.accent colorWithAlphaComponent:0.12]
        : [UIColor.tertiaryLabelColor colorWithAlphaComponent:0.10];
    [IMTheme applyPillStyle:pillContainer];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    [pillContainer addSubview:pill];
    [NSLayoutConstraint activateConstraints:@[
        [pill.leadingAnchor constraintEqualToAnchor:pillContainer.leadingAnchor constant:7],
        [pill.trailingAnchor constraintEqualToAnchor:pillContainer.trailingAnchor constant:-7],
        [pill.topAnchor constraintEqualToAnchor:pillContainer.topAnchor constant:3],
        [pill.bottomAnchor constraintEqualToAnchor:pillContainer.bottomAnchor constant:-3],
    ]];

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[name, bundle, pillContainer]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 3;
    textStack.alignment = UIStackViewAlignmentLeading;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[iconContainer, textStack]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    return [self cardWithContent:row];
}

- (UIView *)primaryCardForState:(IMState *)state {
    UILabel *title = [self labelWithText:IMLocalized(@"Immortalize") font:IMTheme.titleFont color:UIColor.labelColor];
    UILabel *subtitle = [self labelWithText:IMLocalized(@"Keep this app running when it leaves the foreground.")
                                       font:IMTheme.captionFont
                                      color:IMTheme.secondaryLabel];
    subtitle.numberOfLines = 0;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 3;

    UISwitch *toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
    toggle.onTintColor = IMTheme.accent;
    toggle.on = state.enabled;
    [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[textStack, toggle]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 16;

    UIView *card = [self cardWithContent:row];
    return card;
}

- (UIView *)strategyCardForState:(IMState *)state {
    UILabel *title = [self labelWithText:IMLocalized(@"Mode") font:IMTheme.headlineFont color:UIColor.labelColor];
    UILabel *subtitle = [self labelWithText:IMLocalized(@"Auto picks the best option this app supports.")
                                       font:IMTheme.captionFont
                                      color:IMTheme.secondaryLabel];
    subtitle.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4;

    [stack addArrangedSubview:[self strategyRow:IMStrategyAuto
                                          title:IMLocalized(@"Auto")
                                       subtitle:IMLocalized(@"Choose automatically")
                                      available:YES
                                          state:state]];
    [stack addArrangedSubview:[self strategyRow:IMStrategyAppAudio
                                          title:IMLocalized(@"App audio")
                                       subtitle:[self subtitleForStrategy:IMStrategyAppAudio state:state]
                                      available:state.hasAudioMode
                                          state:state]];
    [stack addArrangedSubview:[self strategyRow:IMStrategySilentAudio
                                          title:IMLocalized(@"Silent audio")
                                       subtitle:(state.hasAudioMode ? IMLocalized(@"One silent audio engine") : IMLocalized(@"Needs UIBackgroundModes = audio"))
                                      available:state.hasAudioMode
                                          state:state]];
    [stack addArrangedSubview:[self strategyRow:IMStrategyPiP
                                          title:IMLocalized(@"Picture in Picture")
                                       subtitle:[self pipSubtitleForState:state]
                                      available:(state.pipAvailable && state.hasAudioMode)
                                          state:state]];
    [stack addArrangedSubview:[self strategyRow:IMStrategyLocation
                                          title:IMLocalized(@"Location")
                                       subtitle:[self locationSubtitleForState:state]
                                      available:(state.hasLocationMode && state.locationUsageDeclared)
                                          state:state]];

    if (state.pictureInPictureRunning) {
        [stack addArrangedSubview:[self closePiPRow]];
    }

    UILabel *active = [self labelWithText:[NSString stringWithFormat:IMLocalized(@"Active: %@"), state.activeStrategyDescription]
                                     font:IMTheme.captionFont
                                    color:IMTheme.secondaryLabel];
    [stack addArrangedSubview:active];

    return [self cardWithContent:stack];
}

- (UIControl *)closePiPRow {
    UILabel *titleLabel = [self labelWithText:IMLocalized(@"Close PiP window") font:IMTheme.bodyFont color:IMTheme.danger];
    UILabel *subtitleLabel = [self labelWithText:IMLocalized(@"You can also tap the window and use its X button.")
                                          font:IMTheme.captionFont
                                         color:IMTheme.secondaryLabel];
    subtitleLabel.numberOfLines = 0;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subtitleLabel]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 2;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"xmark.circle.fill"]];
    icon.tintColor = IMTheme.danger;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [icon.widthAnchor constraintEqualToConstant:20].active = YES;
    [icon.heightAnchor constraintEqualToConstant:20].active = YES;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[textStack, icon]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    row.userInteractionEnabled = NO;

    UIControl *control = [[UIControl alloc] initWithFrame:CGRectZero];
    control.translatesAutoresizingMaskIntoConstraints = NO;
    control.isAccessibilityElement = YES;
    control.accessibilityTraits = UIAccessibilityTraitButton;
    control.accessibilityLabel = IMLocalized(@"Close PiP window");
    [control addSubview:row];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:control.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:control.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:control.topAnchor constant:8],
        [row.bottomAnchor constraintEqualToAnchor:control.bottomAnchor constant:-8],
    ]];
    [control addTarget:self action:@selector(closePiPTapped) forControlEvents:UIControlEventTouchUpInside];
    return control;
}

- (UIView *)suppressionCardForState:(IMState *)state {
    UILabel *title = [self labelWithText:IMLocalized(@"Aggressive lifecycle suppression") font:IMTheme.headlineFont color:UIColor.labelColor];
    UILabel *subtitle = [self labelWithText:IMLocalized(@"Hide resign-active and background notifications from the app. Improves iOS 26/27 reliability; turn it off if the app loses state.")
                                       font:IMTheme.captionFont
                                      color:IMTheme.secondaryLabel];
    subtitle.numberOfLines = 0;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 4;

    UISwitch *toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
    toggle.onTintColor = IMTheme.accent;
    toggle.on = state.suppressLifecycle;
    [toggle addTarget:self action:@selector(suppressionChanged:) forControlEvents:UIControlEventValueChanged];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[textStack, toggle]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 16;

    return [self cardWithContent:row];
}

- (UIView *)diagnosticsCard {
    UILabel *title = [self labelWithText:IMLocalized(@"Diagnostics") font:IMTheme.headlineFont color:UIColor.labelColor];
    UILabel *subtitle = [self labelWithText:IMLocalized(@"Inspect hooks, audio, and the recent log.")
                                       font:IMTheme.captionFont
                                      color:IMTheme.secondaryLabel];

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 3;

    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
    chevron.tintColor = UIColor.tertiaryLabelColor;
    chevron.contentMode = UIViewContentModeScaleAspectFit;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[textStack, chevron]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;

    UIControl *control = [[UIControl alloc] initWithFrame:CGRectZero];
    control.translatesAutoresizingMaskIntoConstraints = NO;
    [control addSubview:row];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    // Same hit-testing rule as the strategy rows: let the control own touches.
    row.userInteractionEnabled = NO;
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:control.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:control.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:control.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:control.bottomAnchor],
    ]];
    [control addTarget:self action:@selector(diagnosticsTapped) forControlEvents:UIControlEventTouchUpInside];

    return [self cardWithContent:control];
}

- (UIView *)preferencesCard {
    UIButton *language = [UIButton buttonWithType:UIButtonTypeSystem];
    [language setTitle:[NSString stringWithFormat:IMLocalized(@"Language: %@"), IMLanguageName(IMSelectedLanguage())] forState:UIControlStateNormal];
    language.titleLabel.numberOfLines = 0;
    language.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [language addTarget:self action:@selector(languageTapped) forControlEvents:UIControlEventTouchUpInside];
    UILabel *automatic = [self labelWithText:IMLocalized(@"Automatic update checks") font:IMTheme.bodyFont color:UIColor.labelColor];
    automatic.numberOfLines = 0;
    UISwitch *toggle = [UISwitch new];
    toggle.on = IMUpdateChecker.shared.automaticChecks;
    toggle.accessibilityLabel = IMLocalized(@"Automatic update checks");
    [toggle addTarget:self action:@selector(updatePreferenceChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[automatic, toggle]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    UIButton *check = [UIButton buttonWithType:UIButtonTypeSystem];
    [check setTitle:IMLocalized(@"Check for updates") forState:UIControlStateNormal];
    check.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    check.enabled = !IMUpdateChecker.shared.checking;
    [check addTarget:self action:@selector(checkUpdatesTapped) forControlEvents:UIControlEventTouchUpInside];
    UILabel *status = [self labelWithText:IMUpdateChecker.shared.statusText font:IMTheme.captionFont color:IMTheme.secondaryLabel];
    status.numberOfLines = 0;
    UILabel *notice = [self labelWithText:IMLocalized(@"Updates require re-injection and signing.") font:IMTheme.captionFont color:IMTheme.secondaryLabel];
    notice.numberOfLines = 0;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[language, row, check, status, notice]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    if (IMUpdateChecker.shared.updateAvailable) {
        UIButton *release = [UIButton buttonWithType:UIButtonTypeSystem];
        [release setTitle:IMLocalized(@"Open release page") forState:UIControlStateNormal];
        release.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        [release addTarget:self action:@selector(openReleaseTapped) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:release];
    }
    return [self cardWithContent:stack];
}

- (void)languageTapped {
    UIAlertController *picker = [UIAlertController alertControllerWithTitle:IMLocalized(@"Language") message:IMLocalized(@"Untranslated text uses English.") preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *code in IMLanguageCodes()) {
        NSString *name = IMLanguageName(code);
        if ([code isEqualToString:IMSelectedLanguage()]) name = [@"✓ " stringByAppendingString:name];
        [picker addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            IMSetLanguage(code);
        }]];
    }
    [picker addAction:[UIAlertAction actionWithTitle:IMLocalized(@"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    picker.popoverPresentationController.sourceView = self.view;
    picker.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)updatePreferenceChanged:(UISwitch *)sender { IMUpdateChecker.shared.automaticChecks = sender.on; }
- (void)checkUpdatesTapped { [IMUpdateChecker.shared checkManually]; }
- (void)openReleaseTapped { [UIApplication.sharedApplication openURL:IMUpdateChecker.shared.releaseURL options:@{} completionHandler:nil]; }

- (void)openGitHubTapped {
    NSURL *url = [NSURL URLWithString:@"https://github.com/sergealagon/ImmortalizerJailed"];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

- (UIView *)warningCard {
    UILabel *title = [self labelWithText:IMLocalized(@"Background audio mode missing")
                                   font:IMTheme.headlineFont
                                  color:IMTheme.warning];
    UILabel *body = [self labelWithText:IMLocalized(@"This IPA does not declare audio in UIBackgroundModes. Reliable backgrounding needs it. Add it before signing.")
                                   font:IMTheme.captionFont
                                  color:IMTheme.secondaryLabel];
    body.numberOfLines = 0;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:IMLocalized(@"How to fix") forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [button setTitleColor:IMTheme.warning forState:UIControlStateNormal];
    [button addTarget:self action:@selector(showAudioModeHelp) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title, body, button]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 6;
    stack.alignment = UIStackViewAlignmentLeading;

    UIView *card = [self cardWithContent:stack];
    card.backgroundColor = [IMTheme.warning colorWithAlphaComponent:0.08];
    card.layer.borderColor = [IMTheme.warning colorWithAlphaComponent:0.25].CGColor;
    return card;
}

#pragma mark - Rows

- (UIControl *)strategyRow:(IMStrategy)strategy
                     title:(NSString *)title
                  subtitle:(NSString *)subtitle
                 available:(BOOL)available
                     state:(IMState *)state {
    BOOL selected = state.preferredStrategy == strategy;

    UILabel *titleLabel = [self labelWithText:title font:IMTheme.bodyFont color:UIColor.labelColor];
    UILabel *subtitleLabel = [self labelWithText:subtitle font:IMTheme.captionFont color:IMTheme.secondaryLabel];
    subtitleLabel.numberOfLines = 0;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, subtitleLabel]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 2;

    UIImageView *check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(selected ? @"checkmark.circle.fill" : @"circle")]];
    check.tintColor = selected ? IMTheme.accent : UIColor.tertiaryLabelColor;
    check.contentMode = UIViewContentModeScaleAspectFit;
    [check.widthAnchor constraintEqualToConstant:20].active = YES;
    [check.heightAnchor constraintEqualToConstant:20].active = YES;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[textStack, check]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;

    UIControl *control = [[UIControl alloc] initWithFrame:CGRectZero];
    control.translatesAutoresizingMaskIntoConstraints = NO;
    control.tag = strategy;
    // Keep the row tappable even when unavailable so tapping can explain why.
    control.enabled = YES;
    control.alpha = available ? 1.0 : 0.45;
    control.isAccessibilityElement = YES;
    control.accessibilityTraits = selected ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton;
    control.accessibilityLabel = title;
    control.accessibilityValue = subtitle;
    [control addSubview:row];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    // The row stack must not win hit-testing, otherwise most taps land on a
    // label/stack view and the control never receives its touch-up event.
    row.userInteractionEnabled = NO;
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:control.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:control.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:control.topAnchor constant:8],
        [row.bottomAnchor constraintEqualToAnchor:control.bottomAnchor constant:-8],
    ]];
    [control addTarget:self action:@selector(strategyTapped:) forControlEvents:UIControlEventTouchUpInside];
    return control;
}

- (UIView *)cardWithContent:(UIView *)content {
    UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
    [IMTheme applyCardStyle:card];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];
    return card;
}

- (UILabel *)labelWithText:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.text = text;
    label.font = font;
    label.textColor = color;
    label.adjustsFontForContentSizeCategory = YES;
    return label;
}

#pragma mark - Subtitles

- (BOOL)strategyAvailable:(IMStrategy)strategy state:(IMState *)state {
    switch (strategy) {
        case IMStrategyAuto: return YES;
        case IMStrategyAppAudio:
        case IMStrategySilentAudio: return state.hasAudioMode;
        case IMStrategyPiP: return state.pipAvailable && state.hasAudioMode;
        case IMStrategyLocation: return state.hasLocationMode && state.locationUsageDeclared;
        case IMStrategyBackgroundTask: return YES;
        case IMStrategyNone: return NO;
    }
    return NO;
}

- (NSString *)subtitleForStrategy:(IMStrategy)strategy state:(IMState *)state {
    switch (strategy) {
        case IMStrategyAuto: return IMLocalized(@"Choose automatically");
        case IMStrategyAppAudio: return IMLocalized(@"Uses app's own playback, which falls back automatically when inactive");
        case IMStrategySilentAudio:
            return state.hasAudioMode ? IMLocalized(@"One silent audio engine") : IMLocalized(@"Needs UIBackgroundModes = audio");
        case IMStrategyPiP: return [self pipSubtitleForState:state];
        case IMStrategyLocation: return [self locationSubtitleForState:state];
        case IMStrategyBackgroundTask: return IMLocalized(@"Time-limited fallback");
        case IMStrategyNone: return @"";
    }
    return @"";
}

- (NSString *)pipSubtitleForState:(IMState *)state {
    if (!state.pipAvailable) return IMLocalized(@"Not supported on this device");
    if (!state.hasAudioMode) return IMLocalized(@"Needs UIBackgroundModes = audio");
    return state.pipEnabled ? IMLocalized(@"Visible PiP window") : IMLocalized(@"Tap to enable a visible PiP window");
}

- (NSString *)locationSubtitleForState:(IMState *)state {
    if (!state.hasLocationMode) return IMLocalized(@"Needs UIBackgroundModes = location");
    if (!state.locationUsageDeclared) return IMLocalized(@"Needs a When-In-Use location usage description");
    return state.locationEnabled ? IMLocalized(@"Low-power location updates") : IMLocalized(@"Tap to enable and request permission");
}

#pragma mark - Actions

- (void)toggleChanged:(UISwitch *)sender {
    IMState *state = IMState.shared;
    [state setEnabled:sender.on];
    [IMKeepAlive.shared reevaluate];

    if (sender.on) {
        NSString *subtitle = state.hasAudioMode ? IMLocalized(@"Immortalizer enabled.") : IMLocalized(@"Add audio background mode for reliable keepalive");
        [IMStatusCapsuleView showInView:self.view
                                  title:IMLocalized(@"Immortalized")
                               subtitle:subtitle
                                   icon:@"hourglass.bottomhalf.fill"
                                  style:(state.hasAudioMode ? IMStatusStyleSuccess : IMStatusStyleWarning)
                            actionTitle:nil
                                 action:nil
                               duration:2.4];
    }
}

- (void)suppressionChanged:(UISwitch *)sender {
    [IMState.shared setSuppressLifecycle:sender.on];
    [IMKeepAlive.shared reevaluate];
}

- (void)strategyTapped:(UIControl *)sender {
    IMStrategy strategy = (IMStrategy)sender.tag;
    IMState *state = IMState.shared;

    if (![self strategyAvailable:strategy state:state]) {
        [IMStatusCapsuleView showInView:self.view
                                  title:IMLocalized(@"Not available")
                               subtitle:[self subtitleForStrategy:strategy state:state]
                                   icon:@"exclamationmark.triangle.fill"
                                  style:IMStatusStyleWarning
                            actionTitle:nil
                                 action:nil
                               duration:3.2];
        return;
    }

    switch (strategy) {
        case IMStrategyPiP:
            [state setPipEnabled:YES];
            break;
        case IMStrategyLocation:
            [state setLocationEnabled:YES];
            [IMKeepAlive.shared prepareStrategy:IMStrategyLocation];
            break;
        default:
            break;
    }

    [state setPreferredStrategy:strategy];
    [IMKeepAlive.shared reevaluate];
    [self reloadContent];

    if (strategy == IMStrategyPiP && state.pipEnabled) {
        BOOL armed = state.enabled;
        [IMStatusCapsuleView showInView:self.view
                                  title:(armed ? IMLocalized(@"Picture in Picture armed") : IMLocalized(@"Picture in Picture selected"))
                               subtitle:(armed ? IMLocalized(@"It starts when you leave the app.") : IMLocalized(@"Turn on Immortalize to use it."))
                                   icon:@"pip.fill"
                                  style:IMStatusStyleInfo
                            actionTitle:nil
                                 action:nil
                               duration:2.8];
    }
}

- (void)diagnosticsTapped {
    IMDiagnosticsSheetViewController *controller = [[IMDiagnosticsSheetViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [self.navigationController pushViewController:controller animated:YES];
}

- (void)closePiPTapped {
    [IMKeepAlive.shared closePictureInPicture];
    [self reloadContent];
    [IMStatusCapsuleView showInView:self.view
                              title:IMLocalized(@"PiP closed")
                           subtitle:IMLocalized(@"It will arm again when you leave the app.")
                               icon:@"pip.exit"
                              style:IMStatusStyleInfo
                        actionTitle:nil
                             action:nil
                           duration:2.4];
}

- (void)showAudioModeHelp {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:IMLocalized(@"Add background audio mode")
                                                                   message:IMLocalized(@"Unzip the IPA, open Payload/<App>.app/Info.plist, and add UIBackgroundModes with the value audio. Re-zip, then sign normally. The tools/patch-ipa.sh helper does this for you.")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:IMLocalized(@"OK") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
