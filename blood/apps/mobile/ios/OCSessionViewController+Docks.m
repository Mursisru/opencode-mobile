#import "OCSessionViewController+Internal.h"
#import "OCGlass.h"
#import "OCStore.h"

@implementation OCSessionViewController (Docks)

- (void)buildPermissionDock {
    // Unified bottom glass card replacing the composer (matches opencode-ios RequestDockView D-31 B).
    _permDock = OCMakeGlassRect(28.0, NO);
    _permDock.hidden = YES;
    _permDock.accessibilityIdentifier = @"permission-dock";
    [self.view addSubview:_permDock];

    UIStackView *v = [[UIStackView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.axis = UILayoutConstraintAxisVertical;
    v.spacing = 12.0;

    _permTitle = [[UILabel alloc] init];
    _permTitle.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    _permTitle.textColor = UIColor.secondaryLabelColor;

    UIView *cmdRow = [[UIView alloc] init];
    cmdRow.userInteractionEnabled = YES;
    [cmdRow addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(togglePermExpand)]];
    _permDetail = [[UILabel alloc] init];
    _permDetail.translatesAutoresizingMaskIntoConstraints = NO;
    _permDetail.font = [UIFont monospacedSystemFontOfSize:14.5 weight:UIFontWeightRegular];
    _permDetail.textColor = UIColor.labelColor;
    _permDetail.numberOfLines = 2;
    _permChevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightMedium]]];
    _permChevron.translatesAutoresizingMaskIntoConstraints = NO;
    _permChevron.tintColor = UIColor.tertiaryLabelColor;
    [cmdRow addSubview:_permDetail];
    [cmdRow addSubview:_permChevron];
    [NSLayoutConstraint activateConstraints:@[
        [_permDetail.topAnchor constraintEqualToAnchor:cmdRow.topAnchor],
        [_permDetail.bottomAnchor constraintEqualToAnchor:cmdRow.bottomAnchor],
        [_permDetail.leadingAnchor constraintEqualToAnchor:cmdRow.leadingAnchor],
        [_permDetail.trailingAnchor constraintEqualToAnchor:_permChevron.leadingAnchor constant:-10.0],
        [_permChevron.trailingAnchor constraintEqualToAnchor:cmdRow.trailingAnchor],
        [_permChevron.centerYAnchor constraintEqualToAnchor:_permDetail.centerYAnchor],
        [_permChevron.widthAnchor constraintEqualToConstant:14.0],
    ]];

    UIStackView *btns = [[UIStackView alloc] init];
    btns.axis = UILayoutConstraintAxisHorizontal;
    btns.spacing = 10.0;
    btns.distribution = UIStackViewDistributionFillEqually;
    UIButton *onceBtn = [self permButton:@"Allow Once" tag:2 bg:[UIColor.labelColor colorWithAlphaComponent:0.14] fg:UIColor.labelColor];
    onceBtn.accessibilityIdentifier = @"request-allow-once";
    _alwaysAllowBtn = [self permButton:@"Always Allow" tag:1 bg:UIColor.systemBlueColor fg:UIColor.whiteColor];
    _alwaysAllowBtn.accessibilityIdentifier = @"request-always-allow";
    [btns addArrangedSubview:onceBtn];
    [btns addArrangedSubview:_alwaysAllowBtn];

    UIStackView *bar = [[UIStackView alloc] init];
    bar.axis = UILayoutConstraintAxisHorizontal;
    bar.alignment = UIStackViewAlignmentCenter;
    bar.spacing = 10.0;
    _permReasonField = [[UITextField alloc] init];
    _permReasonField.placeholder = @"Tell it what to do instead";
    _permReasonField.font = [UIFont systemFontOfSize:16.0];
    _permReasonField.textColor = UIColor.labelColor;
    _permReasonField.returnKeyType = UIReturnKeySend;
    _permReasonField.accessibilityIdentifier = @"request-reason";
    [_permReasonField addTarget:self action:@selector(tapDenyWithReason) forControlEvents:UIControlEventEditingDidEndOnExit];
    [_permReasonField setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [_permReasonField setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIButton *denyBtn = [self permButton:@"Deny" tag:0 bg:nil fg:nil];
    denyBtn.accessibilityIdentifier = @"request-deny";
    [denyBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [denyBtn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [bar addArrangedSubview:_permReasonField];
    [bar addArrangedSubview:denyBtn];

    [v addArrangedSubview:_permTitle];
    [v addArrangedSubview:cmdRow];
    [v setCustomSpacing:16.0 afterView:cmdRow];
    [v addArrangedSubview:btns];
    [v setCustomSpacing:14.0 afterView:btns];
    [v addArrangedSubview:bar];
    [_permDock.contentView addSubview:v];

    [NSLayoutConstraint activateConstraints:@[
        [_permDock.leadingAnchor constraintEqualToAnchor:_composerGlass.leadingAnchor],
        [_permDock.trailingAnchor constraintEqualToAnchor:_composerGlass.trailingAnchor],
        (_permBottom = [_permDock.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:12.0]),
        [v.topAnchor constraintEqualToAnchor:_permDock.contentView.topAnchor constant:20.0],
        [v.bottomAnchor constraintEqualToAnchor:_permDock.contentView.bottomAnchor constant:-16.0],
        [v.leadingAnchor constraintEqualToAnchor:_permDock.contentView.leadingAnchor constant:18.0],
        [v.trailingAnchor constraintEqualToAnchor:_permDock.contentView.trailingAnchor constant:-18.0],
    ]];
}

- (void)togglePermExpand {
    _permExpanded = !_permExpanded;
    _permDetail.numberOfLines = _permExpanded ? 0 : 2;
    _permChevron.transform = _permExpanded ? CGAffineTransformMakeRotation(M_PI) : CGAffineTransformIdentity;
    [self.view setNeedsLayout];
}

- (void)tapDenyWithReason {
    OCPermission *p = [_store activePermissions].firstObject;
    if (!p) return;
    NSString *reason = [_permReasonField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    _permReasonField.text = @"";
    [_permReasonField resignFirstResponder];
    [_store replyPermission:p.permissionId sessionId:p.sessionId decision:@"reject" message:(reason.length > 0 ? reason : nil)];
}

- (void)refreshFormDock:(nullable OCFormReq *)form {
    if (!form) { _formDock.hidden = YES; return; }
    _formDock.hidden = NO;
    for (UIView *v in [_formStack.arrangedSubviews copy]) {
        [_formStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    OCFormField *f = form.fields.firstObject;
    UIStackView *hdr = [[UIStackView alloc] init];
    hdr.axis = UILayoutConstraintAxisHorizontal;
    hdr.alignment = UIStackViewAlignmentCenter;
    UILabel *t = [[UILabel alloc] init];
    t.text = (f.desc.length > 0 && f.title.length > 0) ? f.title : (form.title.length > 0 ? form.title : @"Question");
    t.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    t.textColor = UIColor.secondaryLabelColor;
    UIButton *dismiss = [UIButton buttonWithType:UIButtonTypeSystem];
    [dismiss setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    dismiss.tintColor = UIColor.secondaryLabelColor;
    dismiss.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.12];
    dismiss.layer.cornerRadius = 14.0;
    dismiss.accessibilityLabel = @"Dismiss question";
    [dismiss.widthAnchor constraintEqualToConstant:28.0].active = YES;
    [dismiss.heightAnchor constraintEqualToConstant:28.0].active = YES;
    [dismiss addTarget:self action:@selector(tapCancelForm) forControlEvents:UIControlEventTouchUpInside];
    [hdr addArrangedSubview:t]; [hdr addArrangedSubview:[UIView new]]; [hdr addArrangedSubview:dismiss];
    [_formStack addArrangedSubview:hdr];
    [_formStack setCustomSpacing:6.0 afterView:hdr];

    UILabel *qLbl = [[UILabel alloc] init];
    qLbl.text = (f.desc.length > 0) ? f.desc : ((f.title.length > 0) ? f.title : (form.title.length > 0 ? form.title : @"Choose an option"));
    qLbl.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
    qLbl.textColor = UIColor.labelColor;
    qLbl.numberOfLines = 3;
    [_formStack addArrangedSubview:qLbl];
    [_formStack setCustomSpacing:10.0 afterView:qLbl];

    if (f.options.count > 0) {
        NSUInteger cap = MIN(f.options.count, (NSUInteger)5);
        for (NSUInteger i = 0; i < cap; i++) {
            OCFormOption *opt = f.options[i];
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.tag = (NSInteger)i;
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
            UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
            c.title = opt.label;
            if (opt.desc.length > 0) c.subtitle = opt.desc;
            c.titlePadding = 2.0;
            c.image = [[UIImage systemImageNamed:@"circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightLight]] imageWithTintColor:UIColor.tertiaryLabelColor renderingMode:UIImageRenderingModeAlwaysOriginal];
            c.imagePadding = 12.0;
            c.baseForegroundColor = UIColor.labelColor;
            c.contentInsets = NSDirectionalEdgeInsetsMake(11, 0, 11, 0);
            c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
                NSMutableDictionary *d = [a mutableCopy];
                d[NSFontAttributeName] = [UIFont systemFontOfSize:16.5 weight:UIFontWeightMedium];
                return d;
            };
            c.subtitleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
                NSMutableDictionary *d = [a mutableCopy];
                d[NSFontAttributeName] = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
                d[NSForegroundColorAttributeName] = UIColor.secondaryLabelColor;
                return d;
            };
            b.configuration = c;
            [b addTarget:self action:@selector(tapFormOption:) forControlEvents:UIControlEventTouchUpInside];
            [_formStack addArrangedSubview:b];

            UIView *sepWrap = [[UIView alloc] init];
            UIView *sep = [[UIView alloc] init];
            sep.translatesAutoresizingMaskIntoConstraints = NO;
            sep.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.28];
            [sepWrap addSubview:sep];
            [NSLayoutConstraint activateConstraints:@[
                [sepWrap.heightAnchor constraintEqualToConstant:0.5],
                [sep.leadingAnchor constraintEqualToAnchor:sepWrap.leadingAnchor constant:32.0],
                [sep.trailingAnchor constraintEqualToAnchor:sepWrap.trailingAnchor],
                [sep.topAnchor constraintEqualToAnchor:sepWrap.topAnchor],
                [sep.bottomAnchor constraintEqualToAnchor:sepWrap.bottomAnchor],
            ]];
            [_formStack addArrangedSubview:sepWrap];
        }
    }
    [_formStack setCustomSpacing:10.0 afterView:_formStack.arrangedSubviews.lastObject];
    UIStackView *customRow = [[UIStackView alloc] init];
    customRow.axis = UILayoutConstraintAxisHorizontal;
    customRow.alignment = UIStackViewAlignmentCenter;
    customRow.spacing = 12.0;
    UIImageView *customRadio = [[UIImageView alloc] initWithImage:[[UIImage systemImageNamed:@"circle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightLight]] imageWithTintColor:UIColor.tertiaryLabelColor renderingMode:UIImageRenderingModeAlwaysOriginal]];
    customRadio.translatesAutoresizingMaskIntoConstraints = NO;
    customRadio.contentMode = UIViewContentModeCenter;
    [customRadio setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [customRadio setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [customRadio.widthAnchor constraintEqualToConstant:20.0].active = YES;
    [customRadio.heightAnchor constraintEqualToConstant:20.0].active = YES;
    [customRow addArrangedSubview:customRadio];
    _formCustomField = [[UITextField alloc] init];
    _formCustomField.placeholder = @"Answer in your own words";
    _formCustomField.font = [UIFont systemFontOfSize:16.0];
    _formCustomField.textColor = UIColor.labelColor;
    _formCustomField.returnKeyType = UIReturnKeySend;
    _formCustomField.accessibilityIdentifier = @"form-custom-input";
    [_formCustomField addTarget:self action:@selector(tapSendCustomForm) forControlEvents:UIControlEventEditingDidEndOnExit];
    UIButton *sendBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [sendBtn setImage:[UIImage systemImageNamed:@"arrow.up" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    sendBtn.tintColor = UIColor.secondaryLabelColor;
    sendBtn.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.12];
    sendBtn.layer.cornerRadius = 17.0;
    sendBtn.accessibilityIdentifier = @"request-send";
    sendBtn.accessibilityLabel = @"Send answer";
    [sendBtn.widthAnchor constraintEqualToConstant:34.0].active = YES;
    [sendBtn.heightAnchor constraintEqualToConstant:34.0].active = YES;
    [sendBtn addTarget:self action:@selector(tapSendCustomForm) forControlEvents:UIControlEventTouchUpInside];
    [customRow addArrangedSubview:_formCustomField];
    [customRow addArrangedSubview:sendBtn];
    [_formStack addArrangedSubview:customRow];
}

- (void)tapFormOption:(UIButton *)btn {
    OCFormReq *form = [_store activeForms].firstObject;
    OCFormField *f = form.fields.firstObject;
    if (!form || !f || btn.tag < 0 || btn.tag >= (NSInteger)f.options.count) return;
    [_store replyForm:form.formId sessionId:form.sessionId fieldKey:f.key value:f.options[(NSUInteger)btn.tag].value];
}

- (void)tapSendCustomForm {
    OCFormReq *form = [_store activeForms].firstObject;
    OCFormField *f = form.fields.firstObject;
    NSString *val = [_formCustomField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!form || !f || val.length == 0) return;
    _formCustomField.text = @"";
    [_formCustomField resignFirstResponder];
    [_store replyForm:form.formId sessionId:form.sessionId fieldKey:f.key value:val];
}

- (void)tapCancelForm {
    OCFormReq *form = [_store activeForms].firstObject;
    if (form) [_store cancelForm:form.formId sessionId:form.sessionId];
}

- (UIButton *)permButton:(NSString *)title tag:(NSInteger)tag bg:(UIColor *)bg fg:(UIColor *)fg {
    (void)fg;
    if (tag == 0) {
        // Deny: exact match to opencode-ios SessionView+ComposerControls.swift (tertiarySystemFill capsule, 34pt tall, 15pt semibold).
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = tag;
        UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
        c.title = title;
        c.baseForegroundColor = UIColor.labelColor;
        c.background.backgroundColor = UIColor.tertiarySystemFillColor;
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        c.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
        c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
            NSMutableDictionary *d = [a mutableCopy];
            d[NSFontAttributeName] = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
            return d;
        };
        b.configuration = c;
        [b.heightAnchor constraintEqualToConstant:34.0].active = YES;
        [b.widthAnchor constraintGreaterThanOrEqualToConstant:64.0].active = YES;
        [b addTarget:self action:@selector(tapPermission:) forControlEvents:UIControlEventTouchUpInside];
        return b;
    }
    // Allow Once / Always Allow: exact match to opencode-ios Glass.swift (.buttonStyle(.glass) / .buttonStyle(.glassProminent), radius 14, 44pt).
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = tag;
    BOOL isPrimary = (tag == 1);
    UIButtonConfiguration *c = isPrimary
        ? [UIButtonConfiguration prominentGlassButtonConfiguration]
        : [UIButtonConfiguration glassButtonConfiguration];
    c.title = title;
    c.buttonSize = UIButtonConfigurationSizeMedium;
    c.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    c.background.cornerRadius = 14.0;
    c.baseForegroundColor = isPrimary ? UIColor.whiteColor : UIColor.labelColor;
    if (isPrimary) {
        c.baseBackgroundColor = bg ?: UIColor.systemBlueColor;
        b.tintColor = bg ?: UIColor.systemBlueColor;
    } else {
        b.tintColor = UIColor.labelColor;
    }
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
        d[NSForegroundColorAttributeName] = isPrimary ? UIColor.whiteColor : UIColor.labelColor;
        return d;
    };
    b.configuration = c;
    [b.heightAnchor constraintEqualToConstant:44.0].active = YES;
    [b addTarget:self action:@selector(tapPermission:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)tapPermission:(UIButton *)btn {
    if (btn.tag == 0) { [self tapDenyWithReason]; return; }
    OCPermission *p = [_store activePermissions].firstObject;
    if (!p) return;
    NSString *dec = (btn.tag == 2) ? @"once" : @"always";
    _permReasonField.text = @"";
    [_permReasonField resignFirstResponder];
    [_store replyPermission:p.permissionId sessionId:p.sessionId decision:dec];
}

@end
