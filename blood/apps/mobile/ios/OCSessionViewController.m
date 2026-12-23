#import "OCSessionViewController+Internal.h"
#import "OCDictationController.h"
#import "OCDictationHoldView.h"
#import "OCDictationScopeView.h"
#import "OCGlass.h"
#import "OCModelPicker.h"
#import "OCSessionCells.h"
#import "OCStore.h"
#import "OCTheme.h"

// ---------------------------------------------------------------------------
// OCSessionViewController
// ---------------------------------------------------------------------------
@implementation OCSessionViewController {
    NSArray<OCTranscriptItem *> *_items;
    NSMutableSet<NSString *> *_expandedGroups;
    NSMutableSet<NSString *> *_expandedTools;
    UICollectionView *_cv;
    UIStackView *_emptyView;
    NSLayoutConstraint *_emptyViewBottom;
    UIActivityIndicatorView *_loadingSpinner;
    UIButton *_errorBanner;

    OCEdgeFadeView *_topFade;
    UIVisualEffectView *_headerContainer;
    UIView *_unreadDot;
    UILabel *_titleLabel;
    UILabel *_subtitleLabel;
    UIVisualEffectView *_moreGlass;
    OCMenuButton *_menuButton;

    UIVisualEffectView *_reconnPill;
    UILabel *_reconnLbl;
    UIActivityIndicatorView *_reconnSpin;
    UIVisualEffectView *_scrollLatestGlass;
    NSLayoutConstraint *_scrollLatestBottom;

    NSArray<NSDictionary<NSString *, NSString *> *> *_recentProjects;

    UIView *_controlsRow;
    OCOnePickerChipView *_modelChip;
    UIView *_revertBar;
    OCEdgeFadeView *_bottomFade;
    NSLayoutConstraint *_bottomFadeTop;
    UITextView *_composerInput;
    UILabel *_placeholderLabel;
    OCMenuButton *_plusButton;
    OCMicButton *_micButton;
    OCDictationHoldOverlay *_hold;
    BOOL _pendingSend;
    NSString *_dictationSession, *_dictationServer;
    UIButton *_sendButton;
    OCDictationController *_dictation;
    OCDictationScopeView *_dictationScope;
    BOOL _dictating;
    BOOL _dictationFinishing;
    NSString *_dictationBaseText;
    NSLayoutConstraint *_composerLeading;
    NSLayoutConstraint *_composerTrailing;
    NSLayoutConstraint *_composerBottom;
    NSLayoutConstraint *_inputHeight;
    NSArray<NSLayoutConstraint *> *_collapsedConstraints;
    NSArray<NSLayoutConstraint *> *_expandedConstraints;
    BOOL _composerExpanded;
    BOOL _pickerOpen;
    CGFloat _keyboardHeight;
    NSString *_lastTranscriptSig;
}

- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _store = store;
    _items = @[];
    _expandedGroups = [NSMutableSet set];
    _expandedTools = [NSMutableSet set];
    _attachments = [NSMutableArray array];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    [self buildTranscript];
    [self buildHeader];
    [self buildErrorBanner];
    [self buildComposer];
    [self buildEmptyState];
    [self buildReconnectingPill];
    [self buildPermissionDock];
    [self buildFormAndAttachmentViews];
    [self buildScrollLatestButton];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissKeyboard)];
    tap.cancelsTouchesInView = NO;
    [_cv addGestureRecognizer:tap];

    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(keyboardWillChange:) name:UIKeyboardWillShowNotification object:nil];
    [nc addObserver:self selector:@selector(keyboardWillChange:) name:UIKeyboardWillHideNotification object:nil];

    __weak typeof(self) ws = self;
    [self registerForTraitChanges:@[UITraitUserInterfaceStyle.class] withHandler:^(__kindof id<UITraitEnvironment> e, UITraitCollection *p) {
        (void)e; (void)p;
        [ws updateComposerState];
    }];

    [self reloadFromStore];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self interruptDictation];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat top = self.view.safeAreaInsets.top + 8.0 + 44.0 + (_errorBanner.hidden ? 22.0 : 62.0);
    CGFloat activeH = 56.0;
    if (!_permDock.hidden) activeH = MAX(180.0, _permDock.bounds.size.height);
    else if (!_formDock.hidden) activeH = MAX(180.0, _formDock.bounds.size.height);
    else activeH = _composerGlass.bounds.size.height > 40.0 ? _composerGlass.bounds.size.height : (_composerExpanded ? 104.0 : 56.0);
    CGFloat chromeH = activeH + 18.0;
    if (_scrollLatestBottom) _scrollLatestBottom.constant = -(activeH + 14.0);
    CGFloat baseBottom = _keyboardHeight > 0 ? _keyboardHeight : self.view.safeAreaInsets.bottom;
    CGFloat bot = baseBottom + chromeH;
    if (fabs(_cv.contentInset.top - top) > 0.5 || fabs(_cv.contentInset.bottom - bot) > 0.5) {
        _cv.contentInset = UIEdgeInsetsMake(top, 0, bot, 0);
        _cv.verticalScrollIndicatorInsets = UIEdgeInsetsMake(top - 8, 0, bot - 28, 0);
    }
}

- (void)buildTranscript {
    NSCollectionLayoutSize *sz = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1.0]
                                                                heightDimension:[NSCollectionLayoutDimension estimatedDimension:64.0]];
    NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:sz];
    NSCollectionLayoutGroup *group = [NSCollectionLayoutGroup verticalGroupWithLayoutSize:sz subitems:@[item]];
    NSCollectionLayoutSection *sec = [NSCollectionLayoutSection sectionWithGroup:group];
    sec.interGroupSpacing = 18.0;

    _cv = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:[[UICollectionViewCompositionalLayout alloc] initWithSection:sec]];
    _cv.translatesAutoresizingMaskIntoConstraints = NO;
    _cv.backgroundColor = UIColor.clearColor;
    _cv.accessibilityIdentifier = @"transcript-list";
    _cv.alwaysBounceVertical = YES;
    _cv.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _cv.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _cv.dataSource = self;
    _cv.delegate = self;
    [_cv registerClass:OCUserCell.class forCellWithReuseIdentifier:@"user"];
    [_cv registerClass:OCTimelineCell.class forCellWithReuseIdentifier:@"timeline"];
    [self.view addSubview:_cv];
    [NSLayoutConstraint activateConstraints:@[
        [_cv.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_cv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_cv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_cv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    ]];
}

- (void)buildEmptyState {
    // Matches opencode-ios DraftProjects: empty canvas with recent folders + All Projects anchored right above composer.
    _emptyView = [[UIStackView alloc] init];
    _emptyView.translatesAutoresizingMaskIntoConstraints = NO;
    _emptyView.axis = UILayoutConstraintAxisVertical;
    _emptyView.alignment = UIStackViewAlignmentFill;
    _emptyView.spacing = 4.0;
    _emptyView.accessibilityIdentifier = @"empty-projects";
    [self.view addSubview:_emptyView];

    _loadingSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _loadingSpinner.translatesAutoresizingMaskIntoConstraints = NO;
    _loadingSpinner.hidesWhenStopped = YES;
    [self.view addSubview:_loadingSpinner];

    _emptyViewBottom = [_emptyView.bottomAnchor constraintEqualToAnchor:_composerGlass.topAnchor constant:-8.0];
    [NSLayoutConstraint activateConstraints:@[
        [_emptyView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18.0],
        [_emptyView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18.0],
        _emptyViewBottom,
        [_loadingSpinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_loadingSpinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-24.0],
    ]];
}

- (void)refreshEmptyProjects {
    for (UIView *v in [_emptyView.arrangedSubviews copy]) {
        [_emptyView removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    OCSession *active = [_store activeSession];
    NSString *curDir = active.directory.length > 0 ? active.directory : ([_store activeServer].defaultDirectory ?: @"");
    NSMutableOrderedSet<NSString *> *seen = [NSMutableOrderedSet orderedSet];
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *projs = [NSMutableArray array];
    if (curDir.length > 0) {
        [seen addObject:curDir];
        NSString *nm = active.repoName.length > 0 ? active.repoName : curDir.lastPathComponent;
        [projs addObject:@{@"dir": curDir, @"name": nm.length > 0 ? nm : curDir}];
    }
    for (OCSession *s in _store.sessions ?: @[]) {
        if (s.directory.length == 0 || [seen containsObject:s.directory]) continue;
        [seen addObject:s.directory];
        NSString *nm = s.repoName.length > 0 ? s.repoName : s.directory.lastPathComponent;
        [projs addObject:@{@"dir": s.directory, @"name": nm.length > 0 ? nm : s.directory}];
    }
    _recentProjects = [projs copy];
    NSUInteger cap = MIN(projs.count, (NSUInteger)3);
    for (NSUInteger i = 0; i < cap; i++) {
        NSDictionary *pr = projs[i];
        BOOL isCur = [pr[@"dir"] isEqualToString:curDir];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = (NSInteger)i;
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        UIButtonConfiguration *c = isCur ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration plainButtonConfiguration];
        c.title = pr[@"name"];
        UIImageSymbolConfiguration *ic = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
        UIImage *img = [UIImage systemImageNamed:(isCur ? @"folder.fill" : @"folder") withConfiguration:ic];
        if (isCur) img = [img imageWithTintColor:UIColor.systemBlueColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        c.image = img;
        c.imagePadding = 12.0;
        c.baseForegroundColor = isCur ? UIColor.labelColor : UIColor.secondaryLabelColor;
        if (isCur) {
            c.baseBackgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.08];
            c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        }
        c.contentInsets = NSDirectionalEdgeInsetsMake(11, 14, 11, 14);
        c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
            NSMutableDictionary *d = [a mutableCopy];
            d[NSFontAttributeName] = [UIFont systemFontOfSize:17.0 weight:(isCur ? UIFontWeightSemibold : UIFontWeightRegular)];
            return d;
        };
        b.configuration = c;
        [b addTarget:self action:@selector(tapRecentProject:) forControlEvents:UIControlEventTouchUpInside];
        [_emptyView addArrangedSubview:b];
    }
    UIButton *allBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    allBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    UIButtonConfiguration *ac = [UIButtonConfiguration plainButtonConfiguration];
    ac.title = projs.count > 0 ? @"All Projects" : @"Choose Folder…";
    ac.image = [UIImage systemImageNamed:(projs.count > 0 ? @"magnifyingglass" : @"folder.badge.plus") withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium]];
    ac.imagePadding = 13.0;
    ac.baseForegroundColor = UIColor.secondaryLabelColor;
    ac.contentInsets = NSDirectionalEdgeInsetsMake(10, 15, 10, 15);
    ac.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
        return d;
    };
    allBtn.configuration = ac;
    [allBtn addTarget:self action:@selector(tapAllProjects) forControlEvents:UIControlEventTouchUpInside];
    [_emptyView addArrangedSubview:allBtn];
}

- (void)tapRecentProject:(UIButton *)btn {
    if (btn.tag < 0 || btn.tag >= (NSInteger)_recentProjects.count) return;
    NSString *dir = _recentProjects[(NSUInteger)btn.tag][@"dir"];
    if (dir.length > 0) [_store newSessionInDirectory:dir];
}

- (void)tapAllProjects {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Projects" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *pr in _recentProjects ?: @[]) {
        NSString *dir = pr[@"dir"];
        [ac addAction:[UIAlertAction actionWithTitle:pr[@"name"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            (void)a; [self->_store newSessionInDirectory:dir];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)buildHeader {
    // Clean soft backdrop fade so scrolled text never clashes with the status bar or glass header
    _topFade = [[OCEdgeFadeView alloc] initWithTopEdge:YES maxAlpha:0.99];
    [self.view addSubview:_topFade];
    [NSLayoutConstraint activateConstraints:@[
        [_topFade.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_topFade.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_topFade.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_topFade.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:88.0],
    ]];

    _headerContainer = OCMakeGlassContainer(10.0);
    [self.view addSubview:_headerContainer];
    OCAttachScrollEdge(_headerContainer, _cv, UIRectEdgeTop);
    [NSLayoutConstraint activateConstraints:@[
        [_headerContainer.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8.0],
        [_headerContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12.0],
        [_headerContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12.0],
        [_headerContainer.heightAnchor constraintEqualToConstant:44.0],
    ]];

    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.5 weight:UIImageSymbolWeightSemibold];

    UIVisualEffectView *drawerGlass = OCMakeGlassCircle(44.0, YES);
    UIButton *drawerBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    drawerBtn.translatesAutoresizingMaskIntoConstraints = NO;
    UIGraphicsImageRenderer *mr = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(18, 12)];
    UIImage *twoBar = [[mr imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.blackColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 1.5, 17.5, 2.3) cornerRadius:1.15] fill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 8.2, 11.0, 2.3) cornerRadius:1.15] fill];
        (void)ctx;
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [drawerBtn setImage:twoBar forState:UIControlStateNormal];
    drawerBtn.tintColor = UIColor.labelColor;
    drawerBtn.accessibilityLabel = @"Open sessions";
    drawerBtn.accessibilityIdentifier = @"open-sessions";
    [drawerBtn addTarget:self action:@selector(tapMenu) forControlEvents:UIControlEventTouchUpInside];
    [drawerGlass.contentView addSubview:drawerBtn];

    _unreadDot = [[UIView alloc] init];
    _unreadDot.translatesAutoresizingMaskIntoConstraints = NO;
    _unreadDot.backgroundColor = UIColor.systemBlueColor;
    _unreadDot.layer.cornerRadius = 4.25;
    _unreadDot.userInteractionEnabled = NO;
    [drawerGlass.contentView addSubview:_unreadDot];

    UIVisualEffectView *titleGlass = OCMakeGlassCapsule(0.0, YES);
    [titleGlass setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [titleGlass setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *ts = [[UIStackView alloc] init];
    ts.translatesAutoresizingMaskIntoConstraints = NO;
    ts.axis = UILayoutConstraintAxisVertical;
    ts.alignment = UIStackViewAlignmentCenter;
    ts.spacing = 0.0;
    ts.userInteractionEnabled = NO;
    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    _titleLabel.textColor = UIColor.labelColor;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _subtitleLabel = [[UILabel alloc] init];
    _subtitleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
    _subtitleLabel.textColor = [UIColor.labelColor colorWithAlphaComponent:0.75];
    _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [ts addArrangedSubview:_titleLabel];
    [ts addArrangedSubview:_subtitleLabel];
    [titleGlass.contentView addSubview:ts];
    [titleGlass addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapSettings)]];

    _moreGlass = OCMakeGlassCircle(44.0, YES);
    _menuButton = [OCMenuButton buttonWithType:UIButtonTypeSystem];
    __weak typeof(self) wsMenu = self;
    _menuButton.onWillOpenMenu = ^{ [wsMenu dismissKeyboard]; };
    _menuButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_menuButton setImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:icCfg] forState:UIControlStateNormal];
    _menuButton.tintColor = UIColor.labelColor;
    _menuButton.accessibilityLabel = @"Session options";
    _menuButton.accessibilityIdentifier = @"session-options";
    _menuButton.showsMenuAsPrimaryAction = YES;
    [_moreGlass.contentView addSubview:_menuButton];

    UIView *hc = _headerContainer.contentView;
    [hc addSubview:drawerGlass];
    [hc addSubview:titleGlass];
    [hc addSubview:_moreGlass];

    [NSLayoutConstraint activateConstraints:@[
        [drawerGlass.leadingAnchor constraintEqualToAnchor:hc.leadingAnchor],
        [drawerGlass.centerYAnchor constraintEqualToAnchor:hc.centerYAnchor],
        [drawerBtn.topAnchor constraintEqualToAnchor:drawerGlass.contentView.topAnchor],
        [drawerBtn.bottomAnchor constraintEqualToAnchor:drawerGlass.contentView.bottomAnchor],
        [drawerBtn.leadingAnchor constraintEqualToAnchor:drawerGlass.contentView.leadingAnchor],
        [drawerBtn.trailingAnchor constraintEqualToAnchor:drawerGlass.contentView.trailingAnchor],
        [_unreadDot.widthAnchor constraintEqualToConstant:8.5],
        [_unreadDot.heightAnchor constraintEqualToConstant:8.5],
        [_unreadDot.topAnchor constraintEqualToAnchor:drawerGlass.contentView.topAnchor constant:2.5],
        [_unreadDot.trailingAnchor constraintEqualToAnchor:drawerGlass.contentView.trailingAnchor constant:-2.5],

        [_moreGlass.trailingAnchor constraintEqualToAnchor:hc.trailingAnchor],
        [_moreGlass.centerYAnchor constraintEqualToAnchor:hc.centerYAnchor],
        [_menuButton.topAnchor constraintEqualToAnchor:_moreGlass.contentView.topAnchor],
        [_menuButton.bottomAnchor constraintEqualToAnchor:_moreGlass.contentView.bottomAnchor],
        [_menuButton.leadingAnchor constraintEqualToAnchor:_moreGlass.contentView.leadingAnchor],
        [_menuButton.trailingAnchor constraintEqualToAnchor:_moreGlass.contentView.trailingAnchor],

        [titleGlass.centerXAnchor constraintEqualToAnchor:hc.centerXAnchor],
        [titleGlass.centerYAnchor constraintEqualToAnchor:hc.centerYAnchor],
        [titleGlass.heightAnchor constraintEqualToConstant:44.0],
        [titleGlass.leadingAnchor constraintGreaterThanOrEqualToAnchor:drawerGlass.trailingAnchor constant:10.0],
        [titleGlass.trailingAnchor constraintLessThanOrEqualToAnchor:_moreGlass.leadingAnchor constant:-10.0],
        [ts.centerYAnchor constraintEqualToAnchor:titleGlass.contentView.centerYAnchor],
        [ts.leadingAnchor constraintEqualToAnchor:titleGlass.contentView.leadingAnchor constant:18.0],
        [ts.trailingAnchor constraintEqualToAnchor:titleGlass.contentView.trailingAnchor constant:-18.0],
    ]];
}

- (void)buildErrorBanner {
    _errorBanner = [UIButton buttonWithType:UIButtonTypeSystem];
    _errorBanner.translatesAutoresizingMaskIntoConstraints = NO;
    _errorBanner.hidden = YES;
    UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
    cfg.baseBackgroundColor = [UIColor.systemRedColor colorWithAlphaComponent:0.15];
    cfg.baseForegroundColor = UIColor.systemRedColor;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.contentInsets = NSDirectionalEdgeInsetsMake(8, 14, 8, 14);
    cfg.titleLineBreakMode = NSLineBreakByTruncatingTail;
    _errorBanner.configuration = cfg;
    [_errorBanner addTarget:self action:@selector(tapRetry) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_errorBanner];
    [NSLayoutConstraint activateConstraints:@[
        [_errorBanner.topAnchor constraintEqualToAnchor:_headerContainer.bottomAnchor constant:8.0],
        [_errorBanner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_errorBanner.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:16.0],
        [_errorBanner.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-16.0],
    ]];
}

- (void)buildComposer {
    _bottomFade = [[OCEdgeFadeView alloc] initWithTopEdge:NO maxAlpha:0.98];
    [self.view addSubview:_bottomFade];
    _bottomFadeTop = [_bottomFade.topAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-88.0];
    [NSLayoutConstraint activateConstraints:@[
        [_bottomFade.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_bottomFade.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_bottomFade.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        _bottomFadeTop,
    ]];

    // Single Liquid Glass composer capsule (matches opencode-ios SessionView+Composer.swift):
    // Collapsed = 56pt capsule [+  Message  mic  send].
    // Expanded (focused / draft / empty session / picker open) = rounded-28 rect with text on top
    // and [+  Agent  Model  mic  send] inside the bottom row of the SAME glass surface.
    _composerGlass = OCMakeGlassCapsule(28.0, YES);
    [self.view addSubview:_composerGlass];
    OCAttachScrollEdge(_composerGlass, _cv, UIRectEdgeBottom);

    _composerLeading = [_composerGlass.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20.0];
    _composerTrailing = [_composerGlass.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20.0];
    [NSLayoutConstraint activateConstraints:@[
        _composerLeading, _composerTrailing,
        [_composerGlass.heightAnchor constraintGreaterThanOrEqualToConstant:56.0],
        (_composerBottom = [_composerGlass.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:12.0]),
    ]];

    UIView *cc = _composerGlass.contentView;
    _controlsRow = [[UIView alloc] init];
    _controlsRow.translatesAutoresizingMaskIntoConstraints = NO;
    [cc addSubview:_controlsRow];

    _plusButton = [OCMenuButton buttonWithType:UIButtonTypeSystem];
    _plusButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_plusButton setImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]] forState:UIControlStateNormal];
    _plusButton.tintColor = UIColor.labelColor;
    _plusButton.accessibilityLabel = @"Attach";
    _plusButton.accessibilityIdentifier = @"composer-attach";
    _plusButton.showsMenuAsPrimaryAction = YES;
    [_plusButton addTarget:self action:@selector(tapPlusButton) forControlEvents:UIControlEventTouchUpInside];
    [self rebuildPlusMenuForSession:nil];

    _modelChip = [[OCOnePickerChipView alloc] init];
    _modelChip.hidden = YES;
    _modelChip.accessibilityIdentifier = @"composer-model";
    [_modelChip addTarget:self action:@selector(openModelPicker) forControlEvents:UIControlEventTouchUpInside];

    _dictationScope = [[OCDictationScopeView alloc] init];
    _dictationScope.translatesAutoresizingMaskIntoConstraints = NO;
    _dictationScope.hidden = YES;

    _micButton = [OCMicButton new];
    _micButton.press = [[OCMicPressGestureRecognizer alloc] initWithTarget:self action:@selector(micPress:)];
    [_micButton addGestureRecognizer:_micButton.press];
    _micButton.translatesAutoresizingMaskIntoConstraints = NO;
    _micButton.layer.cornerRadius = 17.0;
    _micButton.clipsToBounds = YES;
    _micButton.accessibilityHint = @"Tap to record hands-free, or hold and release to send.";
    _micButton.accessibilityIdentifier = @"composer-mic";
    _micButton.accessibilityLabel = @"Dictate message";
    [_micButton setImage:[UIImage systemImageNamed:@"mic" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium]] forState:UIControlStateNormal];
    _micButton.tintColor = UIColor.secondaryLabelColor;
    [_micButton addTarget:self action:@selector(tapMicButton) forControlEvents:UIControlEventTouchUpInside];

    _sendButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _sendButton.accessibilityIdentifier = @"composer-send";
    _sendButton.translatesAutoresizingMaskIntoConstraints = NO;
    _sendButton.layer.cornerRadius = 17.0;
    [_sendButton addTarget:self action:@selector(tapSendOrStop) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *chips = [[UIStackView alloc] initWithArrangedSubviews:@[_modelChip]];
    chips.translatesAutoresizingMaskIntoConstraints = NO;
    chips.axis = UILayoutConstraintAxisHorizontal;
    chips.alignment = UIStackViewAlignmentCenter;
    chips.spacing = 8.0;

    [_controlsRow addSubview:_plusButton];
    [_controlsRow addSubview:chips];
    [_controlsRow addSubview:_dictationScope];
    [_controlsRow addSubview:_micButton];
    [_controlsRow addSubview:_sendButton];

    _composerInput = [[UITextView alloc] init];
    _composerInput.translatesAutoresizingMaskIntoConstraints = NO;
    _composerInput.backgroundColor = UIColor.clearColor;
    _composerInput.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
    _composerInput.textColor = UIColor.labelColor;
    _composerInput.textContainerInset = UIEdgeInsetsZero;
    _composerInput.textContainer.lineFragmentPadding = 0.0;
    _composerInput.scrollEnabled = NO;
    _composerInput.returnKeyType = UIReturnKeySend;
    _composerInput.accessibilityLabel = @"Message";
    _composerInput.accessibilityIdentifier = @"composer-input";
    _composerInput.delegate = self;

    _placeholderLabel = [[UILabel alloc] init];
    _placeholderLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _placeholderLabel.text = @"Message";
    _placeholderLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightRegular];
    _placeholderLabel.textColor = UIColor.placeholderTextColor;
    _placeholderLabel.userInteractionEnabled = NO;

    [cc addSubview:_placeholderLabel];
    [cc addSubview:_composerInput];

    _inputHeight = [_composerInput.heightAnchor constraintEqualToConstant:22.0];
    [NSLayoutConstraint activateConstraints:@[
        [_controlsRow.leadingAnchor constraintEqualToAnchor:cc.leadingAnchor constant:6.0],
        [_controlsRow.trailingAnchor constraintEqualToAnchor:cc.trailingAnchor constant:-11.0],
        [_controlsRow.bottomAnchor constraintEqualToAnchor:cc.bottomAnchor constant:-6.0],
        [_controlsRow.heightAnchor constraintEqualToConstant:44.0],

        [_plusButton.leadingAnchor constraintEqualToAnchor:_controlsRow.leadingAnchor],
        [_plusButton.centerYAnchor constraintEqualToAnchor:_controlsRow.centerYAnchor],
        [_plusButton.widthAnchor constraintEqualToConstant:44.0],
        [_plusButton.heightAnchor constraintEqualToConstant:44.0],

        [_sendButton.trailingAnchor constraintEqualToAnchor:_controlsRow.trailingAnchor],
        [_sendButton.centerYAnchor constraintEqualToAnchor:_controlsRow.centerYAnchor],
        [_sendButton.widthAnchor constraintEqualToConstant:34.0],
        [_sendButton.heightAnchor constraintEqualToConstant:34.0],

        [_micButton.trailingAnchor constraintEqualToAnchor:_sendButton.leadingAnchor constant:-4.0],
        [_micButton.centerYAnchor constraintEqualToAnchor:_controlsRow.centerYAnchor],
        [_micButton.widthAnchor constraintEqualToConstant:34.0],
        [_micButton.heightAnchor constraintEqualToConstant:34.0],

        [chips.leadingAnchor constraintEqualToAnchor:_plusButton.trailingAnchor constant:4.0],
        [chips.trailingAnchor constraintLessThanOrEqualToAnchor:_micButton.leadingAnchor constant:-4.0],
        [chips.centerYAnchor constraintEqualToAnchor:_controlsRow.centerYAnchor],

        [_dictationScope.leadingAnchor constraintEqualToAnchor:_controlsRow.leadingAnchor constant:-6.0],
        [_dictationScope.trailingAnchor constraintEqualToAnchor:_controlsRow.trailingAnchor constant:11.0],
        [_dictationScope.centerYAnchor constraintEqualToAnchor:_controlsRow.centerYAnchor],
        [_dictationScope.heightAnchor constraintEqualToConstant:56.0],

        _inputHeight,
        [_placeholderLabel.leadingAnchor constraintEqualToAnchor:_composerInput.leadingAnchor],
        [_placeholderLabel.centerYAnchor constraintEqualToAnchor:_composerInput.centerYAnchor],
    ]];

    _collapsedConstraints = @[
        [_composerInput.leadingAnchor constraintEqualToAnchor:_plusButton.trailingAnchor constant:4.0],
        [_composerInput.trailingAnchor constraintEqualToAnchor:_micButton.leadingAnchor constant:-4.0],
        [_composerInput.topAnchor constraintEqualToAnchor:cc.topAnchor constant:17.0],
        [_composerInput.bottomAnchor constraintEqualToAnchor:cc.bottomAnchor constant:-17.0],
    ];
    _expandedConstraints = @[
        [_composerInput.leadingAnchor constraintEqualToAnchor:cc.leadingAnchor constant:18.0],
        [_composerInput.trailingAnchor constraintEqualToAnchor:cc.trailingAnchor constant:-18.0],
        [_composerInput.topAnchor constraintEqualToAnchor:cc.topAnchor constant:17.0],
        [_composerInput.bottomAnchor constraintEqualToAnchor:_controlsRow.topAnchor constant:-12.0],
    ];
    _composerExpanded = NO;
    [NSLayoutConstraint activateConstraints:_collapsedConstraints];

    // Revert-staged bar (only visible when activeSession.revertMessageId is non-empty)
    _revertBar = [[UIView alloc] init];
    _revertBar.translatesAutoresizingMaskIntoConstraints = NO;
    _revertBar.hidden = YES;
    _revertBar.backgroundColor = [UIColor.systemOrangeColor colorWithAlphaComponent:0.15];
    _revertBar.layer.cornerRadius = 14.0;
    UIStackView *rh = [[UIStackView alloc] init];
    rh.translatesAutoresizingMaskIntoConstraints = NO;
    rh.axis = UILayoutConstraintAxisHorizontal;
    rh.alignment = UIStackViewAlignmentCenter;
    rh.spacing = 8.0;
    UILabel *rl = [[UILabel alloc] init];
    rl.text = @"Revert staged — next prompt restarts here";
    rl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    rl.textColor = UIColor.systemOrangeColor;
    UIButton *rc = [UIButton buttonWithType:UIButtonTypeSystem];
    [rc setTitle:@"Clear" forState:UIControlStateNormal];
    rc.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    rc.tintColor = UIColor.systemOrangeColor;
    [rc addTarget:self action:@selector(tapClearRevert) forControlEvents:UIControlEventTouchUpInside];
    [rh addArrangedSubview:rl]; [rh addArrangedSubview:[UIView new]]; [rh addArrangedSubview:rc];
    [_revertBar addSubview:rh];
    [self.view addSubview:_revertBar];
    [NSLayoutConstraint activateConstraints:@[
        [_revertBar.leadingAnchor constraintEqualToAnchor:_composerGlass.leadingAnchor],
        [_revertBar.trailingAnchor constraintEqualToAnchor:_composerGlass.trailingAnchor],
        [_revertBar.bottomAnchor constraintEqualToAnchor:_composerGlass.topAnchor constant:-6.0],
        [rh.topAnchor constraintEqualToAnchor:_revertBar.topAnchor constant:6.0],
        [rh.bottomAnchor constraintEqualToAnchor:_revertBar.bottomAnchor constant:-6.0],
        [rh.leadingAnchor constraintEqualToAnchor:_revertBar.leadingAnchor constant:12.0],
        [rh.trailingAnchor constraintEqualToAnchor:_revertBar.trailingAnchor constant:-12.0],
    ]];

    [self updateComposerState];
}

- (void)buildReconnectingPill {
    _reconnPill = OCMakeGlassCapsule(0.0, YES);
    _reconnPill.hidden = YES;
    _reconnPill.accessibilityIdentifier = @"reconnecting-pill";
    [self.view addSubview:_reconnPill];
    _reconnSpin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _reconnSpin.transform = CGAffineTransformMakeScale(0.75, 0.75);
    _reconnLbl = [[UILabel alloc] init];
    _reconnLbl.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
    _reconnLbl.textColor = UIColor.labelColor;
    UIStackView *h = [[UIStackView alloc] initWithArrangedSubviews:@[_reconnSpin, _reconnLbl]];
    h.translatesAutoresizingMaskIntoConstraints = NO;
    h.axis = UILayoutConstraintAxisHorizontal;
    h.alignment = UIStackViewAlignmentCenter;
    h.spacing = 8.0;
    [_reconnPill.contentView addSubview:h];
    [_reconnPill addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapReconnect)]];
    [NSLayoutConstraint activateConstraints:@[
        [_reconnPill.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_reconnPill.bottomAnchor constraintEqualToAnchor:_composerGlass.topAnchor constant:-10.0],
        [_reconnPill.heightAnchor constraintEqualToConstant:38.0],
        [h.leadingAnchor constraintEqualToAnchor:_reconnPill.contentView.leadingAnchor constant:14.0],
        [h.trailingAnchor constraintEqualToAnchor:_reconnPill.contentView.trailingAnchor constant:-16.0],
        [h.centerYAnchor constraintEqualToAnchor:_reconnPill.contentView.centerYAnchor],
    ]];
}

- (void)tapReconnect { [_store reconnect]; }

- (void)buildScrollLatestButton {
    _scrollLatestGlass = OCMakeGlassCircle(36.0, YES);
    _scrollLatestGlass.hidden = YES;
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b setImage:[UIImage systemImageNamed:@"arrow.down" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    b.tintColor = UIColor.labelColor;
    b.accessibilityLabel = @"Scroll to latest";
    [b addTarget:self action:@selector(tapScrollLatest) forControlEvents:UIControlEventTouchUpInside];
    [_scrollLatestGlass.contentView addSubview:b];
    [self.view addSubview:_scrollLatestGlass];
    _scrollLatestBottom = [_scrollLatestGlass.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-72.0];
    [NSLayoutConstraint activateConstraints:@[
        [_scrollLatestGlass.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18.0],
        _scrollLatestBottom,
        [b.topAnchor constraintEqualToAnchor:_scrollLatestGlass.contentView.topAnchor],
        [b.bottomAnchor constraintEqualToAnchor:_scrollLatestGlass.contentView.bottomAnchor],
        [b.leadingAnchor constraintEqualToAnchor:_scrollLatestGlass.contentView.leadingAnchor],
        [b.trailingAnchor constraintEqualToAnchor:_scrollLatestGlass.contentView.trailingAnchor],
    ]];
}

- (void)tapScrollLatest {
    if (_items.count == 0) return;
    NSIndexPath *last = [NSIndexPath indexPathForItem:_items.count - 1 inSection:0];
    [_cv scrollToItemAtIndexPath:last atScrollPosition:UICollectionViewScrollPositionBottom animated:YES];
}

- (void)scrollViewDidScroll:(UIScrollView *)sv {
    if (sv != _cv) return;
    CGFloat dist = sv.contentSize.height + sv.contentInset.bottom - sv.bounds.size.height - sv.contentOffset.y;
    _scrollLatestGlass.hidden = (_items.count == 0 || dist < 160.0);
}

- (void)rebuildMenu {
    OCSession *active = [_store activeSession];
    __weak typeof(self) ws = self;
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
    [items addObject:[UIAction actionWithTitle:@"New Session" image:[UIImage systemImageNamed:@"square.and.pencil"] identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store newSession];
    }]];
    if (active) {
        [items addObject:[UIAction actionWithTitle:(active.pinned ? @"Unpin" : @"Pin")
                                             image:[UIImage systemImageNamed:(active.pinned ? @"pin.slash" : @"pin")]
                                        identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store togglePin:active.sessionId];
        }]];
        [items addObject:[UIAction actionWithTitle:@"Rename" image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; [ws promptRenameSession:active];
        }]];
        [items addObject:[UIAction actionWithTitle:@"Copy Session ID" image:[UIImage systemImageNamed:@"square.on.square"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; UIPasteboard.generalPasteboard.string = active.sessionId;
        }]];
        [items addObject:[UIAction actionWithTitle:(active.muted ? @"Unmute" : @"Mute")
                                             image:[UIImage systemImageNamed:(active.muted ? @"bell" : @"bell.slash")]
                                        identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store toggleMute:active.sessionId];
        }]];
        [items addObject:[UIAction actionWithTitle:@"Compact" image:[UIImage systemImageNamed:@"rectangle.compress.vertical"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store compactSession:active.sessionId];
        }]];
        [items addObject:[UIAction actionWithTitle:@"Fork" image:[UIImage systemImageNamed:@"arrow.triangle.branch"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store forkSession:active.sessionId];
        }]];
        [items addObject:[UIAction actionWithTitle:@"Export Markdown" image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; [ws exportMarkdown];
        }]];
    }
    // Timeline detail level submenu (desktop 5-stop scale)
    NSArray<NSArray<NSString *> *> *levels = @[
        @[@"messages", @"Messages only"],
        @[@"quiet", @"Quiet"],
        @[@"compact", @"Compact"],
        @[@"detailed", @"Detailed"],
        @[@"everything", @"Everything"],
    ];
    NSMutableArray *dActs = [NSMutableArray array];
    NSString *curD = _store.detailLevel ?: @"compact";
    for (NSArray<NSString *> *pair in levels) {
        UIAction *da = [UIAction actionWithTitle:pair[1] image:nil identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store setSidebarPrefs:@{@"detail_level": pair[0]}];
        }];
        if ([curD isEqualToString:pair[0]]) da.state = UIMenuElementStateOn;
        [dActs addObject:da];
    }
    [items addObject:[UIMenu menuWithTitle:@"Timeline Detail" image:[UIImage systemImageNamed:@"line.3.horizontal.decrease"] identifier:nil options:0 children:dActs]];

    if (active) {
        [items addObject:[UIAction actionWithTitle:@"Choose Model" image:[UIImage systemImageNamed:@"cpu"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; [ws openModelPicker];
        }]];
        UIMenu *agMenu = [self agentMenuForSession:active];
        if (agMenu) [items addObject:agMenu];
    }
    NSArray *apTitles = @[@"System", @"Dark", @"Light"];
    NSMutableArray *apActs = [NSMutableArray array];
    for (NSInteger i = 0; i < 3; i++) {
        UIAction *aa = [UIAction actionWithTitle:apTitles[i] image:nil identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store setAppearance:(OCAppearance)i];
        }];
        if (_store.appearance == i) aa.state = UIMenuElementStateOn;
        [apActs addObject:aa];
    }
    [items addObject:[UIMenu menuWithTitle:@"Appearance" image:[UIImage systemImageNamed:@"circle.lefthalf.filled"] identifier:nil options:0 children:apActs]];
    [items addObject:[UIAction actionWithTitle:@"Settings" image:[UIImage systemImageNamed:@"gearshape"] identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; [ws tapSettings];
    }]];
    if (active) {
        UIAction *arch = [UIAction actionWithTitle:@"Archive" image:[UIImage systemImageNamed:@"archivebox"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss) [ss->_store archiveSession:active.sessionId];
        }];
        UIAction *del = [UIAction actionWithTitle:@"Delete Session" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; [ws confirmDeleteSession:active];
        }];
        del.attributes = UIMenuElementAttributesDestructive;
        [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[arch, del]]];
    }
    NSString *msig = [NSString stringWithFormat:@"%@|%d|%d|%@|%ld|%lu|%@|%lu", active.sessionId ?: @"", active.pinned, active.muted, curD, (long)_store.appearance, (unsigned long)_store.models.count, active.agent ?: @"", (unsigned long)_store.agents.count];
    [_menuButton setMenuSafely:[UIMenu menuWithTitle:@"" children:items] signature:msig];
}

- (void)reloadFromStore {
    self.view.backgroundColor = OCTheme.current.canvas;
    [_topFade updateColors];
    [_bottomFade updateColors];
    OCSession *active = [_store activeSession];
    _titleLabel.text = active ? active.title : @"New Session";
    _revertBar.hidden = !(active && active.revertMessageId.length > 0);
    [self updateMetaChipsForSession:active];
    NSString *repo = (active && active.repoName.length > 0) ? active.repoName : @"";
    _subtitleLabel.text = repo;
    _subtitleLabel.hidden = (repo.length == 0);
    BOOL anyAtt = NO, anyUnr = NO;
    for (OCSession *s in _store.sessions ?: @[]) { if (s.attention) anyAtt = YES; if (s.unread) anyUnr = YES; }
    _unreadDot.hidden = !(anyAtt || anyUnr);
    _unreadDot.backgroundColor = anyAtt ? UIColor.systemOrangeColor : UIColor.systemBlueColor;
    [self rebuildMenu];

    if (_store.errorBanner.length > 0) {
        UIButtonConfiguration *c = _errorBanner.configuration;
        c.title = [NSString stringWithFormat:@"%@  Tap to retry", _store.errorBanner];
        _errorBanner.configuration = c;
        _errorBanner.hidden = NO;
    } else {
        _errorBanner.hidden = YES;
    }

    OCPermission *perm = [_store activePermissions].firstObject;
    OCFormReq *form = perm ? nil : [_store activeForms].firstObject;
    if (perm) {
        NSString *act = perm.action.length > 0 ? perm.action.capitalizedString : @"Permission";
        _permTitle.text = act;
        _permDetail.text = perm.resources.count > 0 ? [perm.resources componentsJoinedByString:@"\n"] : (perm.message.length > 0 ? perm.message : @"Allow this action?");
        _alwaysAllowBtn.hidden = (perm.saveScopes.count == 0);
        _permDock.hidden = NO;
    } else {
        _permDock.hidden = YES;
        _permExpanded = NO;
        _permDetail.numberOfLines = 2;
        _permChevron.transform = CGAffineTransformIdentity;
    }
    [self refreshFormDock:form];
    // Request dock replaces the composer textbox (matching opencode-ios RequestDockView).
    BOOL hasDock = (perm != nil || form != nil);
    if ((_dictating || _dictationFinishing) && (hasDock || ![self sameDictationSession])) [self interruptDictation];
    _composerGlass.hidden = hasDock;
    BOOL showReconn = !hasDock && _store.activeServerId.length > 0 && _store.connectionStatus.length > 0;
    _reconnPill.hidden = !showReconn;
    if (_emptyViewBottom) _emptyViewBottom.constant = showReconn ? -54.0 : -8.0;
    if (showReconn) {
        NSString *srvName = [_store activeServer].name ?: @"server";
        _reconnLbl.text = [NSString stringWithFormat:@"Reconnecting to %@…", srvName];
        [_reconnSpin startAnimating];
    } else {
        [_reconnSpin stopAnimating];
    }

    BOOL appendNeedsInput = (perm != nil || form != nil);
    BOOL appendWorking = active.running && !appendNeedsInput;

    // Transcript tool-step coalescing now runs inside unified Blood core (app/logic.blood).
    NSMutableArray<OCTranscriptItem *> *next = [(_store.messages ?: @[]) mutableCopy];
    if (appendWorking) {
        OCTranscriptItem *wk = [[OCTranscriptItem alloc] init];
        [wk setValue:@"__working__" forKey:@"itemId"];
        [wk setValue:@"working" forKey:@"kind"];
        [wk setValue:@"" forKey:@"text"];
        [wk setValue:@[] forKey:@"tools"];
        [wk setValue:@"" forKey:@"errorMessage"];
        [wk setValue:@YES forKey:@"streaming"];
        [wk setValue:@"" forKey:@"shellCommand"];
        [wk setValue:@"" forKey:@"shellStatus"];
        [wk setValue:@"" forKey:@"modelId"];
        [wk setValue:@"" forKey:@"modelVariant"];
        [next addObject:wk];
    } else if (appendNeedsInput) {
        OCTranscriptItem *ni = [[OCTranscriptItem alloc] init];
        [ni setValue:@"__needs_input__" forKey:@"itemId"];
        [ni setValue:@"needs_input" forKey:@"kind"];
        [ni setValue:@"" forKey:@"text"];
        [ni setValue:@[] forKey:@"tools"];
        [ni setValue:@"" forKey:@"errorMessage"];
        [ni setValue:@NO forKey:@"streaming"];
        [ni setValue:@"" forKey:@"shellCommand"];
        [ni setValue:@"" forKey:@"shellStatus"];
        [ni setValue:@"" forKey:@"modelId"];
        [ni setValue:@"" forKey:@"modelVariant"];
        [next addObject:ni];
    }

    NSMutableString *tsig = [NSMutableString stringWithFormat:@"%@|%@|%@|", active.sessionId ?: @"", _store.detailLevel ?: @"", _store.themeId ?: @""];
    for (OCTranscriptItem *it in next) {
        [tsig appendFormat:@"%@:%lu:%lu:%d:%lu:%lu|", it.itemId, (unsigned long)it.text.length, (unsigned long)it.text.hash, it.streaming, (unsigned long)it.tools.count, (unsigned long)it.files.count];
    }
    BOOL wasEmpty = _items.count == 0;
    BOOL transcriptChanged = ![_lastTranscriptSig isEqualToString:tsig];
    BOOL grew = !wasEmpty && next.count > _items.count;
    CGFloat distFromBottom = _cv.contentSize.height + _cv.contentInset.bottom - _cv.bounds.size.height - _cv.contentOffset.y;
    BOOL nearBottom = wasEmpty || distFromBottom < 140.0;
    _items = next;

    BOOL loading = (_store.loadingMessages || _store.loadingSessions) && _items.count == 0;
    if (loading) [_loadingSpinner startAnimating]; else [_loadingSpinner stopAnimating];
    BOOL isEmptyDraft = !loading && _items.count == 0;
    _emptyView.hidden = !isEmptyDraft;
    if (isEmptyDraft) [self refreshEmptyProjects];
    _moreGlass.hidden = isEmptyDraft;

    if (transcriptChanged) {
        _lastTranscriptSig = tsig;
        [_cv reloadData];
        if (nearBottom && (grew || (wasEmpty && _items.count > 0)) && _items.count > 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_items.count == 0) return;
                NSIndexPath *last = [NSIndexPath indexPathForItem:self->_items.count - 1 inSection:0];
                [self->_cv scrollToItemAtIndexPath:last atScrollPosition:UICollectionViewScrollPositionBottom animated:!wasEmpty];
            });
        }
    }
    [self updateComposerState];
    [self syncComposerExpansionAnimated:NO];
    [self.view setNeedsLayout];
}

- (void)updateComposerState {
    NSString *trimmed = [_composerInput.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL hasText = trimmed.length > 0 || (_attachments.count > 0 && _uploadingCount == 0);
    BOOL inBar = _dictating || _dictationFinishing;
    BOOL running = !inBar && [_store activeSession].running;
    _placeholderLabel.text = _dictating ? @"Listening…" : @"Message";
    _placeholderLabel.hidden = _composerInput.text.length > 0;

    // Resolve concrete icon/background colors explicitly so the arrow/stop glyph never vanishes
    UIColor *bg = [OCTheme.current.sendBg resolvedColorWithTraitCollection:self.traitCollection];
    UIColor *fg = [OCTheme.current.sendFg resolvedColorWithTraitCollection:self.traitCollection];
    _sendButton.backgroundColor = bg;

    NSString *sym = (running && !hasText) ? @"stop.fill" : @"arrow.up";
    CGFloat pt = (running && !hasText) ? 12.0 : 15.0;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightBold];
    UIImage *icon = [[UIImage systemImageNamed:sym withConfiguration:cfg] imageWithTintColor:fg renderingMode:UIImageRenderingModeAlwaysOriginal];
    [_sendButton setImage:icon forState:UIControlStateNormal];
    [_sendButton setImage:icon forState:UIControlStateDisabled];

    BOOL enabled = inBar ? (_dictating && !_hold) : hasText || running;
    _sendButton.hidden = _hold != nil;
    _sendButton.enabled = enabled;
    _sendButton.alpha = enabled ? 1.0 : 0.30;
    _sendButton.accessibilityLabel = (running && !hasText) ? @"Stop generating" : @"Send message";

    CGFloat maxH = ceil(_composerInput.font.lineHeight * 6.0);
    CGFloat fit = [_composerInput sizeThatFits:CGSizeMake(_composerInput.bounds.size.width > 0 ? _composerInput.bounds.size.width : 200.0, CGFLOAT_MAX)].height;
    CGFloat clamped = MAX(22.0, MIN(maxH, ceil(fit)));
    _composerInput.scrollEnabled = fit > maxH;
    if (fabs(_inputHeight.constant - clamped) > 0.5) {
        _inputHeight.constant = clamped;
        [UIView animateWithDuration:0.2 animations:^{ [self.view layoutIfNeeded]; }];
    }
}

- (void)keyboardWillChange:(NSNotification *)note {
    BOOL showing = [note.name isEqualToString:UIKeyboardWillShowNotification];
    CGRect kbEnd = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect local = [self.view convertRect:kbEnd fromView:nil];
    CGFloat newKb = showing ? MAX(0.0, self.view.bounds.size.height - local.origin.y) : 0.0;
    CGFloat oldKb = _keyboardHeight;
    _keyboardHeight = newKb;

    CGFloat margin = showing ? 8.0 : 20.0;
    _composerLeading.constant = margin;
    _composerTrailing.constant = -margin;
    _composerBottom.constant = showing ? -6.0 : 12.0;
    if (_permBottom) _permBottom.constant = showing ? -6.0 : 12.0;
    if (_formBottom) _formBottom.constant = showing ? -6.0 : 10.0;
    double dur = [note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    CGFloat distFromBottom = _cv.contentSize.height + _cv.contentInset.bottom - _cv.bounds.size.height - _cv.contentOffset.y;
    BOOL wasNearBottom = distFromBottom < 140.0;

    [self.view setNeedsLayout];
    [UIView animateWithDuration:(dur > 0 ? dur : 0.25) animations:^{
        [self.view layoutIfNeeded];
        if (wasNearBottom && fabs(newKb - oldKb) > 1.0 && self->_cv.contentSize.height > 0) {
            CGFloat targetY = MAX(-self->_cv.contentInset.top,
                                  self->_cv.contentSize.height + self->_cv.contentInset.bottom - self->_cv.bounds.size.height);
            self->_cv.contentOffset = CGPointMake(0, targetY);
        }
    }];
}

- (void)dismissKeyboard { [_composerInput resignFirstResponder]; }
- (void)tapMenu { [self interruptDictation]; [self dismissKeyboard]; [self.delegate sessionViewControllerDidTapMenu:self]; }
- (void)tapSettings { [self interruptDictation]; [self.delegate sessionViewControllerDidRequestSettings:self]; }
- (void)tapRetry { [_store reconnect]; }
- (void)tapClearRevert { [_store clearRevert]; }

- (nullable UIMenu *)agentMenuForSession:(nullable OCSession *)active {
    if (!active || _store.agents.count == 0) return nil;
    NSString *curAg = active.agent.length > 0 ? active.agent : (_store.agents.firstObject.name ?: @"");
    __weak typeof(self) ws = self;
    NSMutableArray<UIAction *> *acts = [NSMutableArray array];
    for (OCAgentOption *ag in _store.agents) {
        UIAction *a = [UIAction actionWithTitle:ag.name.capitalizedString image:nil identifier:nil handler:^(__kindof UIAction *act) {
            (void)act; OCSessionViewController *ss = ws; if (ss) [ss->_store selectAgent:ag.name];
        }];
        if (ag.desc.length > 0) a.subtitle = ag.desc;
        if ([ag.name.lowercaseString isEqualToString:curAg.lowercaseString]) a.state = UIMenuElementStateOn;
        [acts addObject:a];
    }
    UIMenu *m = [UIMenu menuWithTitle:@"Agent" image:[UIImage systemImageNamed:@"person.crop.circle"] identifier:nil options:0 children:acts];
    if (curAg.length > 0) m.subtitle = curAg.capitalizedString;
    return m;
}

- (void)rebuildPlusMenuForSession:(nullable OCSession *)active {
    __weak typeof(self) wsPlus = self;
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray arrayWithArray:@[
        [UIAction actionWithTitle:@"Photo Library" image:[UIImage systemImageNamed:@"photo.on.rectangle"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; [wsPlus openPhotoPicker];
        }],
        [UIAction actionWithTitle:@"Take Photo" image:[UIImage systemImageNamed:@"camera"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; [wsPlus openCameraPicker];
        }],
        [UIAction actionWithTitle:@"Choose File" image:[UIImage systemImageNamed:@"doc"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; [wsPlus openFilePicker];
        }],
    ]];
    UIMenu *agMenu = [self agentMenuForSession:active];
    if (agMenu) {
        [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[agMenu]]];
    }
    NSString *sig = [NSString stringWithFormat:@"%@|%@|%lu", active.sessionId ?: @"", active.agent ?: @"", (unsigned long)_store.agents.count];
    [_plusButton setMenuSafely:[UIMenu menuWithTitle:@"" children:items] signature:sig];
}

- (void)updateMetaChipsForSession:(nullable OCSession *)active {
    [self rebuildPlusMenuForSession:active];

    // OnePicker model chip (visible ONLY inside expanded composer, hidden under DictationScopeBar!)
    if (!_composerExpanded || _dictating || _dictationFinishing) { _modelChip.hidden = YES; return; }
    NSString *mid = active ? active.modelId : @"";
    NSString *pid = active ? active.modelProvider : @"";
    NSString *canon = nil;
    NSString *mname = nil;
    for (OCModelOption *m in _store.models) {
        if ([m.modelId isEqualToString:mid] && (pid.length == 0 || [m.providerId isEqualToString:pid])) {
            mname = m.shortName.length > 0 ? m.shortName : m.name; canon = m.canonicalProvider; pid = m.providerId; break;
        }
    }
    NSString *shortName = mid.length > 0 ? OCModelShortName(mname, mid, pid) : @"Model";
    _modelChip.hidden = NO;
    [_modelChip configureWithModelName:shortName providerId:pid canonicalProvider:canon variant:(active ? active.modelVariant : nil)];
}

- (void)syncComposerExpansionAnimated:(BOOL)animated {
    BOOL hasRealItems = NO;
    for (OCTranscriptItem *it in _items) { if (![it.kind isEqualToString:@"working"]) { hasRealItems = YES; break; } }
    BOOL isDraft = !hasRealItems && !_store.loadingMessages && !_store.loadingSessions;
    BOOL want = _composerInput.isFirstResponder || _composerInput.text.length > 0 || isDraft || _pickerOpen || _dictating || _dictationFinishing;
    if (want == _composerExpanded) {
        [self updateMetaChipsForSession:[_store activeSession]];
        return;
    }
    _composerExpanded = want;
    if (want) {
        [NSLayoutConstraint deactivateConstraints:_collapsedConstraints];
        [NSLayoutConstraint activateConstraints:_expandedConstraints];
        _bottomFadeTop.constant = -128.0;
    } else {
        [NSLayoutConstraint deactivateConstraints:_expandedConstraints];
        [NSLayoutConstraint activateConstraints:_collapsedConstraints];
        _bottomFadeTop.constant = -86.0;
    }
    [self updateMetaChipsForSession:[_store activeSession]];
    [self.view setNeedsLayout];
    if (animated) {
        [UIView animateWithDuration:0.26 delay:0 usingSpringWithDamping:0.95 initialSpringVelocity:0 options:0 animations:^{
            [self.view layoutIfNeeded];
        } completion:nil];
    } else {
        [self.view layoutIfNeeded];
    }
}

- (void)openModelPicker {
    _pickerOpen = YES;
    [self syncComposerExpansionAnimated:NO];
    [self dismissKeyboard];
    OCOnePickerViewController *picker = [[OCOnePickerViewController alloc] initWithStore:_store];
    __weak typeof(self) ws = self;
    picker.onPick = ^(OCModelOption *m, NSString * _Nullable variant) {
        OCSessionViewController *ss = ws;
        if (ss) [ss->_store selectModelProvider:m.providerId modelId:m.modelId variant:variant];
    };
    picker.onDismiss = ^{
        OCSessionViewController *ss = ws;
        if (ss) { ss->_pickerOpen = NO; [ss syncComposerExpansionAnimated:YES]; }
    };
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)promptRenameSession:(OCSession *)s {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Rename Session" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = s.title;
        tf.placeholder = @"Session title";
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        (void)a;
        OCSessionViewController *ss = ws;
        NSString *t = ac.textFields.firstObject.text ?: @"";
        if (ss && t.length > 0) [ss->_store renameSession:s.sessionId title:t];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmDeleteSession:(OCSession *)s {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Delete Session?" message:s.title preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) ws = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        (void)a;
        OCSessionViewController *ss = ws;
        if (ss) [ss->_store deleteSession:s.sessionId];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)exportMarkdown {
    OCSession *s = [_store activeSession];
    NSMutableString *md = [NSMutableString stringWithFormat:@"# %@\n\n", s.title ?: @"Session"];
    for (OCTranscriptItem *it in _items) {
        if ([it.kind isEqualToString:@"user"]) [md appendFormat:@"**You:**\n%@\n\n", it.text];
        else if ([it.kind isEqualToString:@"assistant"] && it.text.length > 0) [md appendFormat:@"%@\n\n", it.text];
    }
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[md] applicationActivities:nil];
    [self presentViewController:av animated:YES completion:nil];
}

- (void)fireLightHaptic {
    if (!_store.hapticsEnabled) return;
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [g impactOccurred];
}

- (void)tapPlusButton {
    if (!_dictating && !_dictationFinishing) return;
    [self fireLightHaptic];
    [_dictation cancel];
    _composerInput.text = _dictationBaseText;
    [self clearDictation];
}

- (void)micPress:(OCMicPressGestureRecognizer *)press {
    if (press.state == UIGestureRecognizerStateBegan) {
        if (_dictating || _dictationFinishing) return;
        _hold = [[OCDictationHoldOverlay alloc] initAboveMic:_micButton cancel:_plusButton inView:self.view];
        [self beginDictation];
    } else if (_hold && press.state == UIGestureRecognizerStateChanged) {
        [_hold updatePress:press haptics:_store.hapticsEnabled];
        _plusButton.tintColor = press.armed == OCMicArmCancel ? UIColor.systemRedColor : UIColor.labelColor;
        _dictationScope.alpha = press.armed == OCMicArmCancel ? 0.28 : 1;
    } else if (_hold && press.state == UIGestureRecognizerStateEnded) {
        if (press.armed == OCMicArmCancel) {
            [self tapPlusButton];
        } else if (press.isTap || press.armed == OCMicArmLock) {
            [_hold dismissSending:NO];
            _hold = nil;
            [self syncDictationChrome];
        } else {
            [self finishDictationSending:YES];
        }
    } else if (_hold) {
        [self interruptDictation];
    }
}

// Hands-free Stop, or an accessibility activation from idle.
- (void)tapMicButton {
    if (_dictationFinishing || _hold) return;
    if (_dictating) [self finishDictationSending:NO];
    else [self beginDictation];
}

- (void)prepareDictation {
    if (_dictation) return;
    _dictation = [OCDictationController new];
    __weak typeof(self) ws = self;
    _dictation.onTranscript = ^(NSString *spoken) {
        OCSessionViewController *self = ws;
        if (!self) return;
        NSString *base = self->_dictationBaseText;
        NSString *words = [spoken stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        BOOL space = base.length && words.length &&
            ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[base characterAtIndex:base.length - 1]];
        self->_composerInput.text = [NSString stringWithFormat:@"%@%@%@", base, space ? @" " : @"", words];
        [self updateComposerState];
    };
    _dictation.onLevel = ^(CGFloat level) {
        OCSessionViewController *self = ws;
        if (!self || !self->_dictating) return;
        [self->_dictationScope pushLevel:level];
        [self->_hold pushLevel:level];
    };
    _dictation.onInterrupted = ^{ [ws clearDictation]; };
    _dictation.onFinish = ^{
        OCSessionViewController *self = ws;
        if (!self) return;
        // Silence must never send a pre-existing draft or stop a running session.
        BOOL send = self->_pendingSend && [self sameDictationSession] && self.view.window &&
            ![self->_composerInput.text isEqualToString:self->_dictationBaseText];
        [self clearDictation];
        if (send) [self tapSendOrStop];
    };
    _dictation.onError = ^(NSString *message, BOOL needsSettings) {
        OCSessionViewController *self = ws;
        [self clearDictation];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Voice Dictation" message:message preferredStyle:UIAlertControllerStyleAlert];
        if (needsSettings) {
            [ac addAction:[UIAlertAction actionWithTitle:@"Open Settings" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                NSURL *u = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
                [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
            }]];
        }
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    };
    [_dictation prepare];
}

- (BOOL)sameDictationSession {
    return [_dictationSession isEqualToString:_store.activeSessionId ?: @""] &&
           [_dictationServer isEqualToString:_store.activeServerId ?: @""];
}

- (void)beginDictation {
    [self fireLightHaptic];
    [self prepareDictation];
    _dictationBaseText = [_composerInput.text copy] ?: @"";
    _dictationSession = [_store.activeSessionId copy] ?: @"";
    _dictationServer = [_store.activeServerId copy] ?: @"";
    _dictating = YES;
    [_dictation start];
    [_dictationScope reset];
    [self syncDictationChrome];
}

- (void)finishDictationSending:(BOOL)send {
    if (!_dictating) return;
    [self fireLightHaptic];
    _pendingSend = send;
    _dictating = NO;
    _dictationFinishing = YES;
    [_hold dismissSending:send];
    _hold = nil;
    [self syncDictationChrome];
    [_dictation stopAndKeepWarm:send ? 5 : 15];
}

- (void)interruptDictation {
    [_dictation releaseAudioSession];
    [self clearDictation];
}

- (void)clearDictation {
    if (!_dictating && !_dictationFinishing) return;
    _dictating = _dictationFinishing = _pendingSend = NO;
    [_hold dismissSending:NO];
    _hold = nil;
    _dictationBaseText = _dictationSession = _dictationServer = nil;
    [self syncDictationChrome];
}

- (void)syncDictationChrome {
    UIImageSymbolConfiguration *plusCfg = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium];
    BOOL inBar = _dictating || _dictationFinishing;
    _dictationScope.holding = _hold != nil;
    _dictationScope.hidden = !inBar;
    _dictationScope.alpha = 1;
    _micButton.press.enabled = !inBar || _hold != nil;
    _micButton.accessibilityHint = inBar ? @"Keep the words in your draft." : @"Tap to record hands-free, or hold and release to send.";
    if (inBar) {
        _plusButton.showsMenuAsPrimaryAction = NO;
        [_plusButton setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:plusCfg] forState:UIControlStateNormal];
        _plusButton.tintColor = UIColor.labelColor;
        _plusButton.accessibilityLabel = @"Cancel dictation";
        // Exact opencode-ios DictationScopeBar stop button: stop.fill (.primary) inside tertiarySystemFill circle.
        UIImageSymbolConfiguration *stopCfg = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold];
        [_micButton setImage:[UIImage systemImageNamed:@"stop.fill" withConfiguration:stopCfg] forState:UIControlStateNormal];
        _micButton.tintColor = UIColor.labelColor;
        _micButton.backgroundColor = [UIColor.tertiarySystemFillColor resolvedColorWithTraitCollection:self.traitCollection];
        _micButton.enabled = !_dictationFinishing;
        _micButton.alpha = _dictationFinishing ? 0.45 : 1.0;
        if (_hold) {
            [_micButton setImage:nil forState:UIControlStateNormal];
            _micButton.backgroundColor = UIColor.clearColor;
        }
        _micButton.accessibilityLabel = _dictationFinishing ? @"Finishing dictation" : @"Stop recording";
    } else {
        _plusButton.showsMenuAsPrimaryAction = YES;
        [_plusButton setImage:[UIImage systemImageNamed:@"plus" withConfiguration:plusCfg] forState:UIControlStateNormal];
        _plusButton.tintColor = UIColor.labelColor;
        _plusButton.accessibilityLabel = @"Attach";
        UIImageSymbolConfiguration *micCfg = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium];
        [_micButton setImage:[UIImage systemImageNamed:@"mic" withConfiguration:micCfg] forState:UIControlStateNormal];
        _micButton.tintColor = UIColor.secondaryLabelColor;
        _micButton.backgroundColor = UIColor.clearColor;
        _micButton.enabled = YES;
        _micButton.alpha = 1.0;
        _micButton.accessibilityLabel = @"Dictate message";
    }
    [self updateComposerState];
    [self syncComposerExpansionAnimated:YES];
}

- (void)tapSendOrStop {
    if (_dictating || _dictationFinishing) {
        if (!_hold) [self finishDictationSending:YES];
        return;
    }
    NSString *text = _composerInput.text;
    BOOL hasText = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0;
    if (hasText || _attachments.count > 0) {
        NSMutableArray<NSDictionary<NSString *, NSString *> *> *files = [NSMutableArray array];
        for (OCStagedAttachment *att in _attachments) [files addObject:@{@"uri": att.uri, @"name": att.name}];
        [_attachments removeAllObjects];
        [self refreshAttachmentChips];
        _composerInput.text = @"";
        [self updateComposerState];
        OCSession *active = [_store activeSession];
        [_store sendPrompt:(hasText ? text : @"See attached files.") files:files delivery:(active.running ? @"steer" : nil)];
    } else if ([_store activeSession].running) {
        [_store interruptActiveSession];
    }
}

- (void)textViewDidBeginEditing:(UITextView *)tv { (void)tv; [self syncComposerExpansionAnimated:YES]; }
- (void)textViewDidEndEditing:(UITextView *)tv { (void)tv; [self syncComposerExpansionAnimated:YES]; }
- (void)textViewDidChange:(UITextView *)tv { (void)tv; [self updateComposerState]; [self syncComposerExpansionAnimated:YES]; }
- (BOOL)textView:(UITextView *)tv shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
    (void)tv; (void)range;
    if (_store.returnSends && [text isEqualToString:@"\n"]) { [self tapSendOrStop]; return NO; }
    return !_dictating && !_dictationFinishing;
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)section {
    (void)cv; (void)section;
    return _items.count;
}
- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    OCTranscriptItem *item = _items[ip.item];
    if ([item.kind isEqualToString:@"user"]) {
        OCUserCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"user" forIndexPath:ip];
        BOOL jt = (ip.item > 0 && [_items[ip.item - 1].kind isEqualToString:@"user"]);
        BOOL jb = (ip.item + 1 < (NSInteger)_items.count && [_items[ip.item + 1].kind isEqualToString:@"user"]);
        [c configure:item store:_store joinedTop:jt joinedBottom:jb];
        return c;
    }
    OCTimelineCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"timeline" forIndexPath:ip];
    BOOL isLastInTurn = (ip.item + 1 == (NSInteger)_items.count || [_items[ip.item + 1].kind isEqualToString:@"user"]);
    [c configure:item
     detailLevel:(_store.detailLevel ?: @"compact")
   groupExpanded:[_expandedGroups containsObject:item.itemId]
 expandedToolIds:_expandedTools
      showFooter:isLastInTurn];
    __weak typeof(self) ws = self;
    NSString *iid = [item.itemId copy];
    c.onToggleGroup = ^{
        OCSessionViewController *ss = ws;
        if (!ss) return;
        if ([ss->_expandedGroups containsObject:iid]) [ss->_expandedGroups removeObject:iid];
        else [ss->_expandedGroups addObject:iid];
        [ss->_cv reloadData];
    };
    c.onToggleTool = ^(NSString *tid) {
        OCSessionViewController *ss = ws;
        if (!ss) return;
        if ([ss->_expandedTools containsObject:tid]) [ss->_expandedTools removeObject:tid];
        else [ss->_expandedTools addObject:tid];
        [ss->_cv reloadData];
    };
    return c;
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)cv contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)ip point:(CGPoint)pt {
    (void)cv; (void)pt;
    OCTranscriptItem *it = _items[ip.item];
    if (![it.kind isEqualToString:@"user"] || it.text.length == 0) return nil;
    __weak typeof(self) ws = self;
    NSString *mid = [it.itemId copy];
    NSString *txt = [it.text copy];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *sug) {
        (void)sug;
        UIAction *cp = [UIAction actionWithTitle:@"Copy" image:[UIImage systemImageNamed:@"square.on.square"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; UIPasteboard.generalPasteboard.string = txt;
        }];
        UIAction *rv = [UIAction actionWithTitle:@"Revert to Here" image:[UIImage systemImageNamed:@"arrow.uturn.backward"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCSessionViewController *ss = ws; if (ss && mid.length > 0) [ss->_store stageRevertToMessage:mid];
        }];
        return [UIMenu menuWithTitle:@"" children:@[cp, rv]];
    }];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self prepareDictation];
    static BOOL didAuto = NO;
    if (didAuto) return;
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    if ([args containsObject:@"-openPicker"]) {
        didAuto = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self openModelPicker]; });
    } else if ([args containsObject:@"-openSettings"]) {
        didAuto = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self tapSettings]; });
    } else if ([args containsObject:@"-focusComposer"]) {
        didAuto = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self->_composerInput becomeFirstResponder]; });
    } else if ([args containsObject:@"-emptySession"]) {
        didAuto = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self->_store newSession]; });
    }
}
@end