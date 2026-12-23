#import "OCConnectionViewController.h"
#import "OCGlass.h"
#import "OCQRScannerViewController.h"
#import "OCResonanceView.h"
#import "OCServerFormViewController.h"
#import "OCStore.h"

@implementation OCConnectionViewController {
    OCStore *_store;
    OCResonanceView *_resonance;
    UIStackView *_bottomCol;
    UILabel *_titleLbl;
    UISegmentedControl *_modeSeg;
    UIStackView *_desktopSteps;
    UIStackView *_cliSteps;
    UIStackView *_savedList;
    UILabel *_errorLabel;
    UIActivityIndicatorView *_spinner;
    UIButton *_scanBtn;
    UIButton *_copyCmdBtn;
}

- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _store = store;
    return self;
}

- (UIView *)stepRow:(NSInteger)num text:(NSString *)plain bold:(NSString *)boldPart {
    UIStackView *h = [[UIStackView alloc] init];
    h.axis = UILayoutConstraintAxisHorizontal;
    h.alignment = UIStackViewAlignmentFirstBaseline;
    h.spacing = 0.0;

    UILabel *n = [[UILabel alloc] init];
    n.text = [NSString stringWithFormat:@"%ld", (long)num];
    n.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightMedium];
    n.textColor = UIColor.tertiaryLabelColor;
    [n.widthAnchor constraintEqualToConstant:25.0].active = YES;

    NSMutableAttributedString *a = [[NSMutableAttributedString alloc] initWithString:plain attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: [UIColor.labelColor colorWithAlphaComponent:0.82],
    }];
    if (boldPart.length > 0) {
        NSRange r = [plain rangeOfString:boldPart];
        if (r.location != NSNotFound) {
            [a addAttributes:@{
                NSFontAttributeName: [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold],
                NSForegroundColorAttributeName: UIColor.labelColor,
            } range:r];
        }
    }
    UILabel *lbl = [[UILabel alloc] init];
    lbl.attributedText = a;
    lbl.numberOfLines = 0;

    [h addArrangedSubview:n];
    [h addArrangedSubview:lbl];
    return h;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    // Full-screen Resonance Metal needle field + glowing OpenCode mark
    _resonance = [[OCResonanceView alloc] initWithFrame:CGRectZero];
    _resonance.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_resonance];
    [NSLayoutConstraint activateConstraints:@[
        [_resonance.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_resonance.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_resonance.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_resonance.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    ]];

    // Bottom-anchored onboarding column (matches ResonanceOnboardingPage)
    _bottomCol = [[UIStackView alloc] init];
    _bottomCol.translatesAutoresizingMaskIntoConstraints = NO;
    _bottomCol.axis = UILayoutConstraintAxisVertical;
    _bottomCol.alignment = UIStackViewAlignmentCenter;
    _bottomCol.spacing = 12.0;

    _titleLbl = [[UILabel alloc] init];
    NSMutableAttributedString *ta = [[NSMutableAttributedString alloc] initWithString:@"Pair with your computer" attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:25.0 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: UIColor.labelColor,
        NSKernAttributeName: @(-0.72),
    }];
    _titleLbl.attributedText = ta;
    _titleLbl.textAlignment = NSTextAlignmentCenter;

    _errorLabel = [[UILabel alloc] init];
    _errorLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
    _errorLabel.textColor = [UIColor colorWithRed:0.87 green:0.35 blue:0.23 alpha:1.0];
    _errorLabel.textAlignment = NSTextAlignmentCenter;
    _errorLabel.numberOfLines = 0;
    _errorLabel.hidden = YES;

    _modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"Desktop", @"CLI"]];
    _modeSeg.selectedSegmentIndex = 0;
    _modeSeg.accessibilityIdentifier = @"onboarding-mode";
    [_modeSeg setWidth:104.0 forSegmentAtIndex:0];
    [_modeSeg setWidth:104.0 forSegmentAtIndex:1];
    [_modeSeg addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];

    _desktopSteps = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self stepRow:1 text:@"Open OpenCode on your computer" bold:@"OpenCode"],
        [self stepRow:2 text:@"Go to Settings → Pairing" bold:@"Settings → Pairing"],
        [self stepRow:3 text:@"Click Pair device" bold:@"Pair device"],
    ]];
    _desktopSteps.axis = UILayoutConstraintAxisVertical;
    _desktopSteps.spacing = 12.0;

    _copyCmdBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cc = [UIButtonConfiguration filledButtonConfiguration];
    cc.title = @"opencode pair --remote";
    cc.image = [UIImage systemImageNamed:@"doc.on.doc" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightMedium]];
    cc.imagePlacement = NSDirectionalRectEdgeTrailing;
    cc.imagePadding = 10.0;
    cc.baseBackgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.08];
    cc.baseForegroundColor = UIColor.labelColor;
    cc.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    cc.background.cornerRadius = 10.0;
    cc.contentInsets = NSDirectionalEdgeInsetsMake(9, 12, 9, 12);
    cc.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont monospacedSystemFontOfSize:12.5 weight:UIFontWeightMedium];
        return d;
    };
    _copyCmdBtn.configuration = cc;
    _copyCmdBtn.accessibilityIdentifier = @"onboarding-copy-cli";
    [_copyCmdBtn addTarget:self action:@selector(copyCliCommand) forControlEvents:UIControlEventTouchUpInside];
    UIView *cmdIndent = [[UIView alloc] init];
    _copyCmdBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [cmdIndent addSubview:_copyCmdBtn];
    [NSLayoutConstraint activateConstraints:@[
        [_copyCmdBtn.leadingAnchor constraintEqualToAnchor:cmdIndent.leadingAnchor constant:25.0],
        [_copyCmdBtn.trailingAnchor constraintLessThanOrEqualToAnchor:cmdIndent.trailingAnchor],
        [_copyCmdBtn.topAnchor constraintEqualToAnchor:cmdIndent.topAnchor],
        [_copyCmdBtn.bottomAnchor constraintEqualToAnchor:cmdIndent.bottomAnchor],
    ]];

    _cliSteps = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self stepRow:1 text:@"Run in your terminal" bold:@""],
        cmdIndent,
        [self stepRow:2 text:@"Scan the QR code it prints" bold:@""],
    ]];
    _cliSteps.axis = UILayoutConstraintAxisVertical;
    _cliSteps.spacing = 8.0;
    _cliSteps.hidden = YES;

    _savedList = [[UIStackView alloc] init];
    _savedList.axis = UILayoutConstraintAxisVertical;
    _savedList.spacing = 10.0;
    _savedList.hidden = YES;

    [_bottomCol addArrangedSubview:_titleLbl];
    [_bottomCol addArrangedSubview:_errorLabel];
    [_bottomCol addArrangedSubview:_modeSeg];
    [_bottomCol setCustomSpacing:18.0 afterView:_modeSeg];
    [_bottomCol addArrangedSubview:_desktopSteps];
    [_bottomCol addArrangedSubview:_cliSteps];
    [_bottomCol addArrangedSubview:_savedList];
    [_savedList.widthAnchor constraintEqualToAnchor:_bottomCol.widthAnchor].active = YES;

    // Actions stack at bottom: Scan Code (primary capsule) + quiet row (Add Server Manually · Paste Link)
    _scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _scanBtn.translatesAutoresizingMaskIntoConstraints = NO;
    UIButtonConfiguration *sc = [UIButtonConfiguration filledButtonConfiguration];
    sc.title = @"Scan Code";
    sc.image = [UIImage systemImageNamed:@"qrcode.viewfinder" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]];
    sc.imagePadding = 8.0;
    sc.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    sc.baseBackgroundColor = UIColor.labelColor;
    sc.baseForegroundColor = UIColor.systemBackgroundColor;
    sc.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
        return d;
    };
    _scanBtn.configuration = sc;
    _scanBtn.accessibilityIdentifier = @"onboarding-scan";
    [_scanBtn addTarget:self action:@selector(openScanner) forControlEvents:UIControlEventTouchUpInside];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.translatesAutoresizingMaskIntoConstraints = NO;
    _spinner.hidesWhenStopped = YES;
    [_scanBtn addSubview:_spinner];

    UIButton *manualBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *mc = [UIButtonConfiguration plainButtonConfiguration];
    mc.title = @"Add Server Manually";
    mc.baseForegroundColor = UIColor.secondaryLabelColor;
    mc.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
        return d;
    };
    manualBtn.configuration = mc;
    manualBtn.accessibilityIdentifier = @"onboarding-manual";
    [manualBtn addTarget:self action:@selector(openManual) forControlEvents:UIControlEventTouchUpInside];

    UIButton *pasteBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *pc = [UIButtonConfiguration plainButtonConfiguration];
    pc.title = @"Paste Link";
    pc.baseForegroundColor = UIColor.secondaryLabelColor;
    pc.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
        return d;
    };
    pasteBtn.configuration = pc;
    pasteBtn.accessibilityIdentifier = @"onboarding-paste";
    [pasteBtn addTarget:self action:@selector(pasteLink) forControlEvents:UIControlEventTouchUpInside];

    UILabel *sepDot = [[UILabel alloc] init];
    sepDot.text = @"·";
    sepDot.textColor = UIColor.tertiaryLabelColor;

    UIStackView *quietRow = [[UIStackView alloc] initWithArrangedSubviews:@[manualBtn, sepDot, pasteBtn]];
    quietRow.axis = UILayoutConstraintAxisHorizontal;
    quietRow.alignment = UIStackViewAlignmentCenter;
    quietRow.spacing = 4.0;
    quietRow.translatesAutoresizingMaskIntoConstraints = NO;

    [self.view addSubview:_bottomCol];
    [self.view addSubview:_scanBtn];
    [self.view addSubview:quietRow];

    [NSLayoutConstraint activateConstraints:@[
        [quietRow.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [quietRow.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-10.0],
        [quietRow.heightAnchor constraintEqualToConstant:40.0],

        [_scanBtn.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24.0],
        [_scanBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24.0],
        [_scanBtn.bottomAnchor constraintEqualToAnchor:quietRow.topAnchor constant:-6.0],
        [_scanBtn.heightAnchor constraintEqualToConstant:52.0],
        [_spinner.trailingAnchor constraintEqualToAnchor:_scanBtn.trailingAnchor constant:-18.0],
        [_spinner.centerYAnchor constraintEqualToAnchor:_scanBtn.centerYAnchor],

        [_bottomCol.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24.0],
        [_bottomCol.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24.0],
        [_bottomCol.bottomAnchor constraintEqualToAnchor:_scanBtn.topAnchor constant:-24.0],
    ]];

    [self reloadFromStore];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Tell the Resonance needle field where the text begins so it clears cleanly above it!
    CGFloat topY = CGRectGetMinY(_bottomCol.frame);
    if (topY > 140.0) _resonance.maskBottomPt = topY + 6.0;
}

// Forward background touches to the Resonance needle field for interactive ripples & drag combing!
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    UITouch *t = touches.anyObject;
    if (t) [_resonance handleTouchBeganAt:[t locationInView:_resonance]];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    UITouch *t = touches.anyObject;
    if (t) [_resonance handleTouchMovedTo:[t locationInView:_resonance]];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    UITouch *t = touches.anyObject;
    if (t) [_resonance handleTouchEndedAt:[t locationInView:_resonance]];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    UITouch *t = touches.anyObject;
    if (t) [_resonance handleTouchEndedAt:[t locationInView:_resonance]];
}

- (void)modeChanged {
    BOOL isCli = _modeSeg.selectedSegmentIndex == 1;
    _desktopSteps.hidden = isCli;
    _cliSteps.hidden = !isCli;
    [self.view setNeedsLayout];
}

- (void)copyCliCommand {
    UIPasteboard.generalPasteboard.string = @"opencode pair --remote";
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    UIButtonConfiguration *c = _copyCmdBtn.configuration;
    c.image = [UIImage systemImageNamed:@"checkmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]];
    _copyCmdBtn.configuration = c;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIButtonConfiguration *c2 = self->_copyCmdBtn.configuration;
        c2.image = [UIImage systemImageNamed:@"doc.on.doc" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightMedium]];
        self->_copyCmdBtn.configuration = c2;
    });
}

- (void)reloadFromStore {
    if (_store.pairingBusy) [_spinner startAnimating]; else [_spinner stopAnimating];
    _scanBtn.enabled = !_store.pairingBusy;
    _resonance.phase = _store.pairingBusy ? 1 : (_store.pairingError.length > 0 ? 3 : 0);

    NSString *err = _store.pairingError.length > 0 ? _store.pairingError : _store.errorBanner;
    _errorLabel.text = err;
    _errorLabel.hidden = err.length == 0;

    BOOL hasServers = _store.servers.count > 0;
    _savedList.hidden = !hasServers;
    _modeSeg.hidden = hasServers;
    _desktopSteps.hidden = hasServers || (_modeSeg.selectedSegmentIndex == 1);
    _cliSteps.hidden = hasServers || (_modeSeg.selectedSegmentIndex == 0);
    _titleLbl.text = hasServers ? @"Your servers" : @"Pair with your computer";

    for (UIView *v in [_savedList.arrangedSubviews copy]) {
        [_savedList removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    if (hasServers) {
        NSUInteger cap = MIN(_store.servers.count, (NSUInteger)3);
        for (NSUInteger i = 0; i < cap; i++) {
            OCServer *srv = _store.servers[i];
            UIVisualEffectView *card = OCMakeGlassRect(18.0, YES);
            UIStackView *row = [[UIStackView alloc] init];
            row.translatesAutoresizingMaskIntoConstraints = NO;
            row.axis = UILayoutConstraintAxisHorizontal;
            row.alignment = UIStackViewAlignmentCenter;
            row.spacing = 12.0;

            UIImageView *ic = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(srv.isSecure ? @"lock.fill" : @"server.rack")]];
            ic.tintColor = UIColor.secondaryLabelColor;
            ic.contentMode = UIViewContentModeScaleAspectFit;
            [ic.widthAnchor constraintEqualToConstant:20.0].active = YES;

            UIStackView *meta = [[UIStackView alloc] init];
            meta.axis = UILayoutConstraintAxisVertical;
            meta.spacing = 2.0;
            UILabel *nm = [[UILabel alloc] init];
            nm.text = srv.name;
            nm.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
            UILabel *host = [[UILabel alloc] init];
            host.text = srv.displayHost;
            host.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
            host.textColor = UIColor.secondaryLabelColor;
            [meta addArrangedSubview:nm];
            [meta addArrangedSubview:host];

            UIButton *editBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            [editBtn setImage:[UIImage systemImageNamed:@"pencil"] forState:UIControlStateNormal];
            editBtn.tintColor = UIColor.secondaryLabelColor;
            editBtn.accessibilityIdentifier = srv.serverId;
            [editBtn addTarget:self action:@selector(editServer:) forControlEvents:UIControlEventTouchUpInside];
            [editBtn.widthAnchor constraintEqualToConstant:34.0].active = YES;

            UIButton *delBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            [delBtn setImage:[UIImage systemImageNamed:@"trash"] forState:UIControlStateNormal];
            delBtn.tintColor = UIColor.secondaryLabelColor;
            delBtn.accessibilityIdentifier = srv.serverId;
            [delBtn addTarget:self action:@selector(deleteServer:) forControlEvents:UIControlEventTouchUpInside];
            [delBtn.widthAnchor constraintEqualToConstant:34.0].active = YES;

            [row addArrangedSubview:ic];
            [row addArrangedSubview:meta];
            [row addArrangedSubview:editBtn];
            [row addArrangedSubview:delBtn];
            [card.contentView addSubview:row];
            [NSLayoutConstraint activateConstraints:@[
                [row.topAnchor constraintEqualToAnchor:card.contentView.topAnchor constant:14.0],
                [row.bottomAnchor constraintEqualToAnchor:card.contentView.bottomAnchor constant:-14.0],
                [row.leadingAnchor constraintEqualToAnchor:card.contentView.leadingAnchor constant:16.0],
                [row.trailingAnchor constraintEqualToAnchor:card.contentView.trailingAnchor constant:-10.0],
            ]];
            card.accessibilityIdentifier = srv.serverId;
            [card addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapServerCard:)]];
            [_savedList addArrangedSubview:card];
        }
    }
    [self.view setNeedsLayout];
}

- (void)pasteLink { [_store redeemPairingString:(UIPasteboard.generalPasteboard.string ?: @"")]; }
- (void)openManual {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:
        [[OCServerFormViewController alloc] initWithStore:_store editingServer:nil]];
    nav.navigationBar.tintColor = UIColor.labelColor;
    [self presentViewController:nav animated:YES completion:nil];
}
- (void)openScanner {
    OCQRScannerViewController *qr = [[OCQRScannerViewController alloc] init];
    qr.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self) ws = self;
    qr.onScan = ^(NSString *code) {
        OCConnectionViewController *ss = ws;
        if (ss) [ss->_store redeemPairingString:code];
    };
    [self presentViewController:qr animated:YES completion:nil];
}
- (void)tapServerCard:(UITapGestureRecognizer *)gr {
    if (gr.view.accessibilityIdentifier.length > 0) [_store selectServer:gr.view.accessibilityIdentifier];
}
- (void)editServer:(UIButton *)btn {
    OCServer *srv = [_store serverWithId:btn.accessibilityIdentifier ?: @""];
    if (!srv) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:
        [[OCServerFormViewController alloc] initWithStore:_store editingServer:srv]];
    nav.navigationBar.tintColor = UIColor.labelColor;
    [self presentViewController:nav animated:YES completion:nil];
}
- (void)deleteServer:(UIButton *)btn {
    if (btn.accessibilityIdentifier.length > 0) [_store deleteServer:btn.accessibilityIdentifier];
}
@end