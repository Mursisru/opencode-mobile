#import "OCDrawerViewController.h"
#import "OCGlass.h"
#import "OCStore.h"
#import "OCTheme.h"
#import "BloodApp.h"

static NSString *OCAgeBucket(uint64_t updatedMs) {
    if (updatedMs == 0) return @"";
    uint64_t nowMs = (uint64_t)(NSDate.date.timeIntervalSince1970 * 1000.0);
    uint8_t buf[32] = {0};
    uint64_t n = blood_app_session_age(nowMs, updatedMs, buf, sizeof(buf));
    if (n == 0 || n > sizeof(buf)) return @"";
    return [[NSString alloc] initWithBytes:buf length:(NSUInteger)n encoding:NSUTF8StringEncoding] ?: @"";
}

static UIColor *OCSidebarBg(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return UIColor.blackColor;
        }
        return [UIColor colorWithRed:0.949 green:0.949 blue:0.953 alpha:1.0];
    }];
}

/// Subtle animated 3x3 dot-matrix busy glyph matching OpenCode Desktop's sidebar (`tab_busy_glyph`).
@interface OCBusyDotsView : UIView
- (void)start;
- (void)stop;
@end

@implementation OCBusyDotsView {
    NSArray<CALayer *> *_dots;
    BOOL _running;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    NSMutableArray *arr = [NSMutableArray array];
    for (int r = 0; r < 3; r++) {
        for (int c = 0; c < 3; c++) {
            CALayer *d = [CALayer layer];
            d.frame = CGRectMake(c * 4.5, r * 4.5, 2.5, 2.5);
            d.cornerRadius = 0.8;
            d.opacity = 0.25;
            [self.layer addSublayer:d];
            [arr addObject:d];
        }
    }
    _dots = arr;
    [NSLayoutConstraint activateConstraints:@[
        [self.widthAnchor constraintEqualToConstant:12.0],
        [self.heightAnchor constraintEqualToConstant:12.0],
    ]];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGColorRef cg = [UIColor.secondaryLabelColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    for (CALayer *d in _dots) d.backgroundColor = cg;
}
- (void)start {
    if (_running) return;
    _running = YES;
    double offsets[9] = {0.0, 0.14, 0.28, 0.22, 0.36, 0.08, 0.42, 0.18, 0.32};
    for (NSUInteger i = 0; i < _dots.count; i++) {
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"opacity"];
        a.fromValue = @0.18; a.toValue = @0.85;
        a.duration = 0.55; a.beginTime = CACurrentMediaTime() + offsets[i];
        a.autoreverses = YES; a.repeatCount = HUGE_VALF;
        a.removedOnCompletion = NO;
        [_dots[i] addAnimation:a forKey:@"p"];
    }
}
- (void)stop {
    if (!_running) return;
    _running = NO;
    for (CALayer *d in _dots) { [d removeAllAnimations]; d.opacity = 0.25; }
}
@end

@interface OCDrawerSection : NSObject
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy, nullable) NSString *projectDir;
@property(nonatomic, copy, nullable) NSString *iconColor;
@property(nonatomic) BOOL isPinned;
@property(nonatomic) BOOL isProject;
@property(nonatomic) BOOL isHidden;
@property(nonatomic) BOOL collapsible;
@property(nonatomic) BOOL collapsed;
@property(nonatomic) BOOL showOptionsButton;
@property(nonatomic, copy) NSArray<OCSession *> *sessions;
@end
@implementation OCDrawerSection @end

@interface OCDrawerRowCell : UITableViewCell
- (void)configure:(OCSession *)s
         selected:(BOOL)selected
         showTile:(BOOL)showTile
      showProject:(BOOL)showProject
         showTime:(BOOL)showTime
          isMuted:(BOOL)isMuted;
@end

@implementation OCDrawerRowCell {
    UIView *_pill;
    OCProjectTileView *_tile;
    UIView *_titleClip;
    UILabel *_titleLbl;
    UILabel *_subLbl;
    UILabel *_subAgeLbl;
    UIView *_dot;
    OCBusyDotsView *_busy;
    UILabel *_slotAgeLbl;
    NSLayoutConstraint *_titleLeadingTile;
    NSLayoutConstraint *_titleLeadingBare;
    NSLayoutConstraint *_titleCenterY;
    NSLayoutConstraint *_titleTopY;
    NSLayoutConstraint *_titleTrailing;
    NSLayoutConstraint *_titleTrailingAge;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.contentView.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    _pill = [[UIView alloc] init];
    _pill.translatesAutoresizingMaskIntoConstraints = NO;
    _pill.layer.cornerRadius = 7.0;
    _pill.layer.cornerCurve = kCACornerCurveContinuous;
    [self.contentView addSubview:_pill];

    _tile = [[OCProjectTileView alloc] init];
    [_pill addSubview:_tile];

    _titleClip = [[UIView alloc] init];
    _titleClip.translatesAutoresizingMaskIntoConstraints = NO;
    _titleClip.clipsToBounds = YES;
    [_pill addSubview:_titleClip];

    _titleLbl = [[UILabel alloc] init];
    _titleLbl.translatesAutoresizingMaskIntoConstraints = NO;
    _titleLbl.numberOfLines = 1;
    _titleLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    [_titleClip addSubview:_titleLbl];

    _subLbl = [[UILabel alloc] init];
    _subLbl.translatesAutoresizingMaskIntoConstraints = NO;
    _subLbl.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
    _subLbl.textColor = UIColor.tertiaryLabelColor;
    _subLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    [_pill addSubview:_subLbl];

    _subAgeLbl = [[UILabel alloc] init];
    _subAgeLbl.translatesAutoresizingMaskIntoConstraints = NO;
    _subAgeLbl.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    _subAgeLbl.textColor = UIColor.tertiaryLabelColor;
    [_subAgeLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_pill addSubview:_subAgeLbl];

    _dot = [[UIView alloc] init];
    _dot.translatesAutoresizingMaskIntoConstraints = NO;
    _dot.layer.cornerRadius = 4.5;
    [_pill addSubview:_dot];

    _busy = [[OCBusyDotsView alloc] init];
    [_pill addSubview:_busy];

    _slotAgeLbl = [[UILabel alloc] init];
    _slotAgeLbl.translatesAutoresizingMaskIntoConstraints = NO;
    _slotAgeLbl.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightRegular];
    _slotAgeLbl.textColor = UIColor.tertiaryLabelColor;
    _slotAgeLbl.textAlignment = NSTextAlignmentRight;
    [_slotAgeLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_slotAgeLbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_pill addSubview:_slotAgeLbl];

    _titleLeadingTile = [_titleClip.leadingAnchor constraintEqualToAnchor:_tile.trailingAnchor constant:9.0];
    _titleLeadingBare = [_titleClip.leadingAnchor constraintEqualToAnchor:_pill.leadingAnchor constant:10.0];
    _titleCenterY = [_titleClip.centerYAnchor constraintEqualToAnchor:_pill.centerYAnchor];
    _titleTopY = [_titleClip.topAnchor constraintEqualToAnchor:_pill.topAnchor constant:7.0];
    _titleTrailingAge = [_titleClip.trailingAnchor constraintEqualToAnchor:_slotAgeLbl.leadingAnchor constant:-10.0];

    [NSLayoutConstraint activateConstraints:@[
        [_pill.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:8.0],
        [_pill.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8.0],
        [_pill.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:1.5],
        [_pill.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-1.5],

        [_tile.leadingAnchor constraintEqualToAnchor:_pill.leadingAnchor constant:8.0],
        [_tile.centerYAnchor constraintEqualToAnchor:_titleClip.centerYAnchor],

        _titleLeadingTile,
        _titleCenterY,
        (_titleTrailing = [_titleClip.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-34.0]),
        [_titleClip.heightAnchor constraintEqualToConstant:20.0],

        [_titleLbl.leadingAnchor constraintEqualToAnchor:_titleClip.leadingAnchor],
        [_titleLbl.trailingAnchor constraintEqualToAnchor:_titleClip.trailingAnchor],
        [_titleLbl.centerYAnchor constraintEqualToAnchor:_titleClip.centerYAnchor],

        [_subLbl.leadingAnchor constraintEqualToAnchor:_titleClip.leadingAnchor],
        [_subLbl.topAnchor constraintEqualToAnchor:_titleClip.bottomAnchor constant:2.0],
        [_subLbl.trailingAnchor constraintLessThanOrEqualToAnchor:_subAgeLbl.leadingAnchor constant:-8.0],

        [_subAgeLbl.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-10.0],
        [_subAgeLbl.centerYAnchor constraintEqualToAnchor:_subLbl.centerYAnchor],

        [_dot.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-10.0],
        [_dot.centerYAnchor constraintEqualToAnchor:_titleClip.centerYAnchor],
        [_dot.widthAnchor constraintEqualToConstant:9.0],
        [_dot.heightAnchor constraintEqualToConstant:9.0],

        [_busy.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-9.0],
        [_busy.centerYAnchor constraintEqualToAnchor:_titleClip.centerYAnchor],

        [_slotAgeLbl.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-9.0],
        [_slotAgeLbl.centerYAnchor constraintEqualToAnchor:_titleClip.centerYAnchor],
    ]];
    return self;
}

- (void)configure:(OCSession *)s selected:(BOOL)selected showTile:(BOOL)showTile showProject:(BOOL)showProject showTime:(BOOL)showTime isMuted:(BOOL)isMuted {
    _pill.backgroundColor = selected ? [UIColor.labelColor colorWithAlphaComponent:0.10] : UIColor.clearColor;
    _tile.hidden = !showTile;
    _titleLeadingTile.active = showTile;
    _titleLeadingBare.active = !showTile;
    if (showTile) {
        [_tile configureWithProjectId:s.projectId name:(s.repoName.length > 0 ? s.repoName : s.title) colorKey:s.iconColor iconURL:s.iconURL iconOverride:s.iconOverride];
    }

    _titleCenterY.active = !showProject;
    _titleTopY.active = showProject;
    _subLbl.hidden = !showProject;
    _subAgeLbl.hidden = !showProject;
    if (showProject) {
        _subLbl.text = s.repoName.length > 0 ? s.repoName : @"No project";
        _subLbl.textColor = selected ? UIColor.secondaryLabelColor : UIColor.tertiaryLabelColor;
        _subAgeLbl.text = showTime ? OCAgeBucket(s.updatedMs) : @"";
    }

    _titleLbl.text = s.title;
    if (isMuted) {
        _titleLbl.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightRegular];
        _titleLbl.textColor = UIColor.tertiaryLabelColor;
    } else if (selected) {
        _titleLbl.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
        _titleLbl.textColor = UIColor.labelColor;
    } else if (s.unread || s.attention) {
        _titleLbl.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
        _titleLbl.textColor = UIColor.labelColor;
    } else {
        _titleLbl.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightRegular];
        _titleLbl.textColor = [UIColor.labelColor colorWithAlphaComponent:0.88];
    }

    // Trailing status slot: Busy > Attention > Unread > Age-in-slot (when showTime && !showProject)
    BOOL hasMark = NO;
    if (s.running) {
        hasMark = YES;
        _busy.hidden = NO; [_busy start];
        _dot.hidden = YES;
    } else {
        _busy.hidden = YES; [_busy stop];
        if (s.attention) {
            hasMark = YES;
            _dot.hidden = NO;
            _dot.backgroundColor = UIColor.systemOrangeColor;
        } else if (s.unread) {
            hasMark = YES;
            _dot.hidden = NO;
            _dot.backgroundColor = UIColor.systemBlueColor;
        } else {
            _dot.hidden = YES;
        }
    }

    BOOL showAge = !hasMark && showTime && !showProject;
    if (showAge) {
        _slotAgeLbl.text = OCAgeBucket(s.updatedMs);
        _slotAgeLbl.hidden = NO;
    } else {
        _slotAgeLbl.hidden = YES;
    }
    if (showAge) {
        _titleTrailing.active = NO;
        _titleTrailingAge.active = YES;
    } else {
        _titleTrailingAge.active = NO;
        _titleTrailing.constant = !_busy.hidden ? -34.0 : (!_dot.hidden ? -28.0 : -10.0);
        _titleTrailing.active = YES;
    }
    [self setNeedsLayout];
}
@end

@interface OCDrawerViewController () <UITableViewDataSource, UITableViewDelegate, UITableViewDragDelegate, UITableViewDropDelegate, UITextFieldDelegate>
@end

@implementation OCDrawerViewController {
    OCStore *_store;
    NSArray<OCDrawerSection *> *_sections;
    NSMutableSet<NSString *> *_collapsedKeys;
    BOOL _hiddenOpened;
    BOOL _searching;
    BOOL _drawerPresented;
    BOOL _pendingReload;
    NSString *_lastDataSig;
    NSString *_lastStructuralKey;
    NSTimer *_searchDebounce;

    UITableView *_tableView;
    UIRefreshControl *_refresh;
    OCMenuButton *_serverBtn;
    UILabel *_statusLbl;
    UIView *_searchWrap;
    UITextField *_searchField;
    NSLayoutConstraint *_searchHeight;
    NSLayoutConstraint *_footerBottom;
    UIVisualEffectView *_footerContainer;
    OCEdgeFadeView *_footerFade;
    CGFloat _windowBottomInset;
    UILabel *_emptyLbl;
}

- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _store = store;
    _sections = @[];
    _collapsedKeys = [NSMutableSet set];
    return self;
}

- (UIButton *)makeNavAction:(NSString *)title icon:(NSString *)sym action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
    c.title = title;
    UIImageSymbolConfiguration *ic = [UIImageSymbolConfiguration configurationWithPointSize:14.5 weight:UIImageSymbolWeightRegular];
    c.image = [UIImage systemImageNamed:sym withConfiguration:ic];
    c.imagePadding = 10.0;
    c.baseForegroundColor = UIColor.secondaryLabelColor;
    c.contentInsets = NSDirectionalEdgeInsetsMake(0, 10, 0, 10);
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
        return d;
    };
    b.configuration = c;
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [b.heightAnchor constraintEqualToConstant:34.0].active = YES;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = OCSidebarBg();

    // Top server bar (fixed above scroll view — never moves during drawer scale animation!)
    UIView *topArea = [[UIView alloc] init];
    topArea.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:topArea];

    _serverBtn = [OCMenuButton buttonWithType:UIButtonTypeSystem];
    _serverBtn.translatesAutoresizingMaskIntoConstraints = NO;
    _serverBtn.showsMenuAsPrimaryAction = YES;
    _serverBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;

    // Compact top-right 40x40 Liquid Glass Search button (matches HomeView+Drawer.swift)
    UIVisualEffectView *searchCircle = OCMakeGlassCircle(40.0, YES);
    UIButton *searchIconBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    searchIconBtn.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageSymbolConfiguration *sCfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    [searchIconBtn setImage:[UIImage systemImageNamed:@"magnifyingglass" withConfiguration:sCfg] forState:UIControlStateNormal];
    searchIconBtn.tintColor = UIColor.labelColor;
    searchIconBtn.accessibilityLabel = @"Search sessions";
    searchIconBtn.accessibilityIdentifier = @"drawer-search-button";
    [searchIconBtn addTarget:self action:@selector(toggleSearch) forControlEvents:UIControlEventTouchUpInside];
    [searchCircle.contentView addSubview:searchIconBtn];
    [NSLayoutConstraint activateConstraints:@[
        [searchIconBtn.topAnchor constraintEqualToAnchor:searchCircle.contentView.topAnchor],
        [searchIconBtn.bottomAnchor constraintEqualToAnchor:searchCircle.contentView.bottomAnchor],
        [searchIconBtn.leadingAnchor constraintEqualToAnchor:searchCircle.contentView.leadingAnchor],
        [searchIconBtn.trailingAnchor constraintEqualToAnchor:searchCircle.contentView.trailingAnchor],
    ]];

    _statusLbl = [[UILabel alloc] init];
    _statusLbl.translatesAutoresizingMaskIntoConstraints = NO;
    _statusLbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    _statusLbl.textColor = UIColor.secondaryLabelColor;
    _statusLbl.hidden = YES;
    _statusLbl.accessibilityIdentifier = @"drawer-status";

    _searchWrap = [[UIView alloc] init];
    _searchWrap.translatesAutoresizingMaskIntoConstraints = NO;
    _searchWrap.clipsToBounds = YES;
    _searchWrap.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.06];
    _searchWrap.layer.cornerRadius = 8.0;
    _searchField = [[UITextField alloc] init];
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    _searchField.placeholder = @"Search sessions…";
    _searchField.accessibilityIdentifier = @"drawer-search";
    _searchField.font = [UIFont systemFontOfSize:14.5];
    _searchField.clearButtonMode = UITextFieldViewModeAlways;
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.delegate = self;
    [_searchField addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
    [_searchWrap addSubview:_searchField];
    _searchHeight = [_searchWrap.heightAnchor constraintEqualToConstant:0.0];

    [topArea addSubview:_serverBtn];
    [topArea addSubview:searchCircle];
    [topArea addSubview:_statusLbl];
    [topArea addSubview:_searchWrap];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.showsVerticalScrollIndicator = NO;
    _tableView.sectionFooterHeight = 10.0;
    _tableView.estimatedRowHeight = 0.0;
    _tableView.estimatedSectionHeaderHeight = 0.0;
    _tableView.estimatedSectionFooterHeight = 0.0;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.dragDelegate = self;
    _tableView.dropDelegate = self;
    _tableView.dragInteractionEnabled = YES;
    [_tableView registerClass:OCDrawerRowCell.class forCellReuseIdentifier:@"row"];
    _tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1, 6)];
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1, 88)];
    _refresh = [[UIRefreshControl alloc] init];
    [_refresh addTarget:self action:@selector(pullRefresh) forControlEvents:UIControlEventValueChanged];
    _tableView.refreshControl = _refresh;
    [self.view addSubview:_tableView];

    _emptyLbl = [[UILabel alloc] init];
    _emptyLbl.translatesAutoresizingMaskIntoConstraints = NO;
    _emptyLbl.font = [UIFont systemFontOfSize:13.5];
    _emptyLbl.textColor = UIColor.tertiaryLabelColor;
    _emptyLbl.hidden = YES;
    [self.view addSubview:_emptyLbl];

    // Bottom-pinned floating Liquid Glass New Session + Settings footer (OC-528: pinned to window bottom safe area, never keyboard!)
    _footerFade = [[OCEdgeFadeView alloc] initWithTopEdge:NO maxAlpha:0.98];
    [self.view addSubview:_footerFade];

    _footerContainer = OCMakeGlassContainer(8.0);
    [self.view addSubview:_footerContainer];
    OCAttachScrollEdge(_footerContainer, _tableView, UIRectEdgeBottom);

    UIVisualEffectView *newGlass = OCMakeGlassCapsule(0.0, YES);
    UIButton *newBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    newBtn.translatesAutoresizingMaskIntoConstraints = NO;
    UIButtonConfiguration *nc = [UIButtonConfiguration plainButtonConfiguration];
    nc.title = @"New Session";
    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightSemibold];
    nc.image = [UIImage systemImageNamed:@"square.and.pencil" withConfiguration:icCfg];
    nc.imagePadding = 8.0;
    nc.baseForegroundColor = UIColor.labelColor;
    nc.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 16);
    nc.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
        return d;
    };
    newBtn.configuration = nc;
    newBtn.accessibilityIdentifier = @"drawer-new-session";
    newBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    [newGlass setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [newBtn addTarget:self action:@selector(tapNewSession) forControlEvents:UIControlEventTouchUpInside];
    [newGlass.contentView addSubview:newBtn];

    UIVisualEffectView *gearGlass = OCMakeGlassCircle(50.0, YES);
    UIButton *gearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    gearBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [gearBtn setImage:[UIImage systemImageNamed:@"gearshape.fill" withConfiguration:icCfg] forState:UIControlStateNormal];
    gearBtn.tintColor = UIColor.labelColor;
    gearBtn.accessibilityLabel = @"Settings";
    [gearBtn addTarget:self action:@selector(tapSettings) forControlEvents:UIControlEventTouchUpInside];
    [gearGlass.contentView addSubview:gearBtn];

    UIView *fc = _footerContainer.contentView;
    [fc addSubview:newGlass];
    [fc addSubview:gearGlass];
    _footerBottom = [_footerContainer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-(MAX(16.0, _windowBottomInset - 8.0))];

    [NSLayoutConstraint activateConstraints:@[
        [topArea.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8.0],
        [topArea.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:8.0],
        [topArea.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8.0],

        [_serverBtn.topAnchor constraintEqualToAnchor:topArea.topAnchor],
        [_serverBtn.leadingAnchor constraintEqualToAnchor:topArea.leadingAnchor constant:10.0],
        [_serverBtn.trailingAnchor constraintLessThanOrEqualToAnchor:searchCircle.leadingAnchor constant:-8.0],
        [_serverBtn.heightAnchor constraintEqualToConstant:40.0],

        [searchCircle.trailingAnchor constraintEqualToAnchor:topArea.trailingAnchor constant:-2.0],
        [searchCircle.centerYAnchor constraintEqualToAnchor:_serverBtn.centerYAnchor],

        [_statusLbl.leadingAnchor constraintEqualToAnchor:_serverBtn.leadingAnchor],
        [_statusLbl.topAnchor constraintEqualToAnchor:_serverBtn.bottomAnchor constant:-2.0],

        [_searchWrap.topAnchor constraintEqualToAnchor:_serverBtn.bottomAnchor constant:14.0],
        [_searchWrap.leadingAnchor constraintEqualToAnchor:topArea.leadingAnchor constant:8.0],
        [_searchWrap.trailingAnchor constraintEqualToAnchor:topArea.trailingAnchor constant:-8.0],
        [_searchWrap.bottomAnchor constraintEqualToAnchor:topArea.bottomAnchor constant:-6.0],
        _searchHeight,

        [_footerContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:10.0],
        [_footerContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-10.0],
        [_footerContainer.heightAnchor constraintEqualToConstant:50.0],
        _footerBottom,
        [_footerFade.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_footerFade.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_footerFade.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_footerFade.topAnchor constraintEqualToAnchor:_footerContainer.topAnchor constant:-28.0],
        [newGlass.leadingAnchor constraintEqualToAnchor:fc.leadingAnchor],
        [newGlass.trailingAnchor constraintLessThanOrEqualToAnchor:gearGlass.leadingAnchor constant:-12.0],
        [newGlass.topAnchor constraintEqualToAnchor:fc.topAnchor],
        [newGlass.bottomAnchor constraintEqualToAnchor:fc.bottomAnchor],
        [newBtn.topAnchor constraintEqualToAnchor:newGlass.contentView.topAnchor],
        [newBtn.bottomAnchor constraintEqualToAnchor:newGlass.contentView.bottomAnchor],
        [newBtn.leadingAnchor constraintEqualToAnchor:newGlass.contentView.leadingAnchor],
        [newBtn.trailingAnchor constraintEqualToAnchor:newGlass.contentView.trailingAnchor],
        [gearGlass.trailingAnchor constraintEqualToAnchor:fc.trailingAnchor],
        [gearGlass.centerYAnchor constraintEqualToAnchor:fc.centerYAnchor],
        [gearBtn.topAnchor constraintEqualToAnchor:gearGlass.contentView.topAnchor],
        [gearBtn.bottomAnchor constraintEqualToAnchor:gearGlass.contentView.bottomAnchor],
        [gearBtn.leadingAnchor constraintEqualToAnchor:gearGlass.contentView.leadingAnchor],
        [gearBtn.trailingAnchor constraintEqualToAnchor:gearGlass.contentView.trailingAnchor],

        [_searchField.leadingAnchor constraintEqualToAnchor:_searchWrap.leadingAnchor constant:10.0],
        [_searchField.trailingAnchor constraintEqualToAnchor:_searchWrap.trailingAnchor constant:-6.0],
        [_searchField.centerYAnchor constraintEqualToAnchor:_searchWrap.centerYAnchor],

        [_tableView.topAnchor constraintEqualToAnchor:topArea.bottomAnchor],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [_emptyLbl.centerXAnchor constraintEqualToAnchor:_tableView.centerXAnchor],
        [_emptyLbl.topAnchor constraintEqualToAnchor:_tableView.topAnchor constant:48.0],
    ]];

    [self reloadFromStore];
}

- (void)dealloc {
    [_searchDebounce invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)toggleSearch {
    _searching = !_searching;
    _searchHeight.constant = _searching ? 34.0 : 0.0;
    if (!_searching) {
        [_searchDebounce invalidate];
        [_searchField resignFirstResponder];
        _searchField.text = @"";
        [_store setSearchQuery:@""];
    }
    [UIView animateWithDuration:0.22 animations:^{ [self.view layoutIfNeeded]; } completion:^(BOOL f) {
        (void)f;
        if (self->_searching) [self->_searchField becomeFirstResponder];
    }];
}

- (void)searchChanged {
    [_searchDebounce invalidate];
    NSString *q = _searchField.text ?: @"";
    __weak typeof(self) ws = self;
    _searchDebounce = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:NO block:^(NSTimer *t) {
        (void)t;
        OCDrawerViewController *ss = ws;
        if (ss) [ss->_store setSearchQuery:q];
    }];
}

- (void)pullRefresh { [_store refreshSessions]; }
- (void)tapNewSession {
    [_store newSession];
    [self.delegate drawerViewControllerDidSelectSession:self];
}
- (void)tapSettings { [self.delegate drawerViewControllerDidRequestSettings:self]; }

- (UIMenu *)buildListOptionsMenu {
    __weak typeof(self) ws = self;
    NSString *gb = _store.groupBy ?: @"status";
    UIAction *gbNone = [UIAction actionWithTitle:@"Don’t group" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store setSidebarPrefs:@{@"group_by": @"none"}];
    }];
    gbNone.state = [gb isEqualToString:@"none"] ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *gbStatus = [UIAction actionWithTitle:@"Status" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store setSidebarPrefs:@{@"group_by": @"status"}];
    }];
    gbStatus.state = [gb isEqualToString:@"status"] ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *gbProject = [UIAction actionWithTitle:@"Project" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store setSidebarPrefs:@{@"group_by": @"project"}];
    }];
    gbProject.state = [gb isEqualToString:@"project"] ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIMenu *groupMenu = [UIMenu menuWithTitle:@"Group by" image:[UIImage systemImageNamed:@"rectangle.3.group"] identifier:nil options:0 children:@[gbNone, gbStatus, gbProject]];

    BOOL st = _store.showTime, sp = _store.showProject, sc = _store.showCount;
    UIAction *tAct = [UIAction actionWithTitle:@"Time" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store setSidebarPrefs:@{@"show_time": @(!st)}];
    }];
    tAct.state = st ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *pAct = [UIAction actionWithTitle:@"Project" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store setSidebarPrefs:@{@"show_project": @(!sp)}];
    }];
    pAct.state = sp ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIAction *cAct = [UIAction actionWithTitle:@"Session count" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store setSidebarPrefs:@{@"show_count": @(!sc)}];
    }];
    cAct.state = sc ? UIMenuElementStateOn : UIMenuElementStateOff;
    UIMenu *showMenu = [UIMenu menuWithTitle:@"Show on row" image:[UIImage systemImageNamed:@"list.bullet"] identifier:nil options:0 children:@[tAct, pAct, cAct]];

    return [UIMenu menuWithTitle:@"" children:@[groupMenu, showMenu]];
}

- (void)rebuildServerMenu {
    OCServer *active = [_store activeServer];
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.title = active ? active.name : @"OpenCode";
    cfg.titleLineBreakMode = NSLineBreakByTruncatingTail;
    cfg.baseForegroundColor = _store.connected ? UIColor.labelColor : UIColor.secondaryLabelColor;
    cfg.contentInsets = NSDirectionalEdgeInsetsZero;
    cfg.imagePlacement = NSDirectionalRectEdgeTrailing;
    cfg.imagePadding = 5.0;
    UIImageSymbolConfiguration *chev = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold];
    cfg.image = [[UIImage systemImageNamed:@"chevron.down" withConfiguration:chev] imageWithTintColor:UIColor.tertiaryLabelColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    cfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:26.0 weight:UIFontWeightBold];
        return d;
    };
    _serverBtn.configuration = cfg;

    __weak typeof(self) ws = self;
    NSMutableArray *items = [NSMutableArray array];
    for (OCServer *srv in _store.servers) {
        UIAction *a = [UIAction actionWithTitle:srv.name image:[UIImage systemImageNamed:(srv.isSecure ? @"lock.fill" : @"server.rack")] identifier:nil handler:^(__kindof UIAction *act) {
            (void)act; OCDrawerViewController *ss = ws; if (ss) [ss->_store selectServer:srv.serverId];
        }];
        if ([srv.serverId isEqualToString:_store.activeServerId]) a.state = UIMenuElementStateOn;
        [items addObject:a];
    }
    if (!_store.connected) {
        [items addObject:[UIAction actionWithTitle:@"Try Again" image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store reconnect];
        }]];
    }
    [items addObject:[UIAction actionWithTitle:@"All Servers" image:[UIImage systemImageNamed:@"plus.circle"] identifier:nil handler:^(__kindof UIAction *a) {
        (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store disconnectServer];
    }]];
    NSMutableString *msig = [NSMutableString stringWithFormat:@"%@|%d|", _store.activeServerId, _store.connected];
    for (OCServer *srv in _store.servers) [msig appendFormat:@"%@:%@|", srv.serverId, srv.name];
    [_serverBtn setMenuSafely:[UIMenu menuWithTitle:@"" children:items] signature:msig];
}

- (void)rebuildSectionsAndReload:(BOOL)force {
    NSMutableString *sig = [NSMutableString stringWithFormat:@"%@|%d|%d|%d|%@|%@|%d|",
        _store.groupBy, _store.showTime, _store.showProject, _store.showCount,
        _store.activeSessionId, _store.connectionStatus, _hiddenOpened];
    for (NSString *ck in [_collapsedKeys.allObjects sortedArrayUsingSelector:@selector(compare:)]) [sig appendFormat:@"c:%@,", ck];
    for (OCSession *s in _store.sessions) {
        [sig appendFormat:@"%@:%@:%d:%d:%d:%d:%d:%@|", s.sessionId, s.title, s.pinned, s.hidden, s.running, s.unread, s.attention, s.repoName];
    }
    if (!force && [_lastDataSig isEqualToString:sig]) return;
    _lastDataSig = sig;

    NSMutableArray<OCSession *> *pinned = [NSMutableArray array];
    NSMutableArray<OCSession *> *visible = [NSMutableArray array];
    NSMutableArray<OCSession *> *hidden = [NSMutableArray array];
    for (OCSession *s in _store.sessions) {
        if (s.hidden) [hidden addObject:s];
        else if (s.pinned) [pinned addObject:s];
        else [visible addObject:s];
    }

    NSMutableArray<OCDrawerSection *> *secs = [NSMutableArray array];
    if (pinned.count > 0) {
        NSArray<NSString *> *order = _store.pinnedIds ?: @[];
        [pinned sortUsingComparator:^NSComparisonResult(OCSession *a, OCSession *b) {
            NSUInteger ia = [order indexOfObject:a.sessionId];
            NSUInteger ib = [order indexOfObject:b.sessionId];
            if (ia != ib) return ia < ib ? NSOrderedAscending : NSOrderedDescending;
            return NSOrderedSame;
        }];
        OCDrawerSection *ps = [[OCDrawerSection alloc] init];
        ps.key = @"pinned"; ps.title = @"Pinned"; ps.isPinned = YES; ps.sessions = pinned;
        [secs addObject:ps];
    }

    NSString *gb = _store.groupBy ?: @"status";
    if ([gb isEqualToString:@"status"]) {
        NSMutableArray *unread = [NSMutableArray array], *running = [NSMutableArray array], *recent = [NSMutableArray array];
        for (OCSession *s in visible) {
            if (s.attention) [unread addObject:s];
            else if (s.running) [running addObject:s];
            else if (s.unread && ![s.sessionId isEqualToString:_store.activeSessionId]) [unread addObject:s];
            else [recent addObject:s];
        }
        BOOL placedOpts = NO;
        if (unread.count > 0) {
            OCDrawerSection *sec = [[OCDrawerSection alloc] init];
            sec.key = @"st_unread"; sec.title = @"Unread"; sec.collapsible = YES; sec.collapsed = [_collapsedKeys containsObject:sec.key];
            sec.showOptionsButton = !placedOpts; placedOpts = YES; sec.sessions = unread;
            [secs addObject:sec];
        }
        if (running.count > 0) {
            OCDrawerSection *sec = [[OCDrawerSection alloc] init];
            sec.key = @"st_running"; sec.title = @"Running"; sec.collapsible = YES; sec.collapsed = [_collapsedKeys containsObject:sec.key];
            sec.showOptionsButton = !placedOpts; placedOpts = YES; sec.sessions = running;
            [secs addObject:sec];
        }
        if (recent.count > 0 || !placedOpts) {
            OCDrawerSection *sec = [[OCDrawerSection alloc] init];
            sec.key = @"st_recent"; sec.title = @"Recent"; sec.collapsible = YES; sec.collapsed = [_collapsedKeys containsObject:sec.key];
            sec.showOptionsButton = !placedOpts; placedOpts = YES; sec.sessions = recent;
            [secs addObject:sec];
        }
    } else if ([gb isEqualToString:@"project"]) {
        // Permanent "Sessions" header row carrying List options
        OCDrawerSection *hdr = [[OCDrawerSection alloc] init];
        hdr.key = @"sessions_hdr"; hdr.title = @"Sessions"; hdr.showOptionsButton = YES; hdr.sessions = @[];
        [secs addObject:hdr];

        NSMutableArray<NSString *> *order = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSMutableArray<OCSession *> *> *buckets = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, OCSession *> *rep = [NSMutableDictionary dictionary];
        for (OCSession *s in visible) {
            NSString *k = s.repoName.length > 0 ? s.repoName : @"No project";
            if (!buckets[k]) { buckets[k] = [NSMutableArray array]; [order addObject:k]; rep[k] = s; }
            [buckets[k] addObject:s];
        }
        for (NSString *k in order) {
            if ([k isEqualToString:@"No project"]) continue;
            OCDrawerSection *ps = [[OCDrawerSection alloc] init];
            ps.key = [@"proj_" stringByAppendingString:k]; ps.title = k; ps.isProject = YES; ps.collapsible = YES;
            ps.collapsed = [_collapsedKeys containsObject:ps.key];
            ps.projectDir = rep[k].directory; ps.iconColor = rep[k].iconColor;
            ps.sessions = buckets[k];
            [secs addObject:ps];
        }
        if (buckets[@"No project"]) {
            OCDrawerSection *ps = [[OCDrawerSection alloc] init];
            ps.key = @"proj_none"; ps.title = @"No project"; ps.isProject = YES; ps.collapsible = YES;
            ps.collapsed = [_collapsedKeys containsObject:ps.key];
            ps.sessions = buckets[@"No project"];
            [secs addObject:ps];
        }
    } else {
        OCDrawerSection *sec = [[OCDrawerSection alloc] init];
        sec.key = @"all_recent"; sec.title = @"Recent"; sec.showOptionsButton = YES; sec.sessions = visible;
        [secs addObject:sec];
    }

    if (hidden.count > 0) {
        OCDrawerSection *hs = [[OCDrawerSection alloc] init];
        hs.key = @"hidden"; hs.title = @"Hidden"; hs.isHidden = YES; hs.collapsible = YES;
        hs.collapsed = !_hiddenOpened;
        hs.sessions = hidden;
        [secs addObject:hs];
    }

    CGPoint savedOffset = _tableView.contentOffset;
    _sections = secs;
    [UIView performWithoutAnimation:^{
        [self->_tableView reloadData];
        [self->_tableView layoutIfNeeded];
        CGFloat maxY = MAX(-self->_tableView.adjustedContentInset.top,
                           self->_tableView.contentSize.height - self->_tableView.bounds.size.height + self->_tableView.adjustedContentInset.bottom);
        CGFloat clampedY = MIN(MAX(savedOffset.y, -self->_tableView.adjustedContentInset.top), maxY);
        self->_tableView.contentOffset = CGPointMake(savedOffset.x, clampedY);
    }];
    _emptyLbl.hidden = _store.sessions.count > 0 || _store.loadingSessions;
    _emptyLbl.text = _store.searchQuery.length > 0 ? @"No matching sessions" : @"No sessions yet";
}

- (void)setWindowBottomInset:(CGFloat)inset {
    if (fabs(_windowBottomInset - inset) < 0.5) return;
    _windowBottomInset = inset;
    if (_footerBottom) _footerBottom.constant = -(MAX(16.0, inset - 8.0));
}

- (void)setDrawerPresented:(BOOL)presented {
    BOOL was = _drawerPresented;
    _drawerPresented = presented;
    if (presented && !was) {
        _pendingReload = NO;
        [self rebuildSectionsAndReload:NO];
    }
}

- (void)reloadFromStore {
    self.view.backgroundColor = OCTheme.current.canvasWeak;
    [_footerFade updateColors];
    if (!_store.loadingSessions && _refresh.refreshing) [_refresh endRefreshing];
    [self rebuildServerMenu];
    // Reconnecting now displays as a centered Liquid Glass pill above the chat composer (matching opencode-ios).
    BOOL isHardOffline = _store.connectionStatus.length > 0 && ![_store.connectionStatus localizedCaseInsensitiveContainsString:@"reconnect"];
    _statusLbl.text = _store.connectionStatus;
    _statusLbl.hidden = !isHardOffline;
    // Freeze section ordering while drawer is open so passive SSE shuffles never jump rows under your finger.
    // Structural changes (prefs, search query, session membership, pin/hide, active server) always rebuild immediately.
    NSMutableString *structKey = [NSMutableString stringWithFormat:@"%@|%@|%d|%d|%d|%lu|%@|%lu|",
        _store.activeServerId ?: @"", _store.groupBy ?: @"", _store.showTime, _store.showProject, _store.showCount,
        (unsigned long)_store.hiddenModels.count, _store.searchQuery ?: @"", (unsigned long)_store.sessions.count];
    for (NSString *pid in _store.pinnedIds ?: @[]) { [structKey appendFormat:@"o:%@,", pid]; }
    for (OCSession *s in _store.sessions) {
        if (s.pinned) [structKey appendFormat:@"p:%@,", s.sessionId];
        if (s.hidden) [structKey appendFormat:@"h:%@,", s.sessionId];
    }
    BOOL structureChanged = ![_lastStructuralKey isEqualToString:structKey];
    _lastStructuralKey = [structKey copy];
    if (_drawerPresented && !_searching && !_refresh.refreshing && !structureChanged) {
        // Keep section ordering frozen while open, but refresh visible cells in place so project icons & busy dots update live.
        NSMutableDictionary<NSString *, OCSession *> *byId = [NSMutableDictionary dictionary];
        for (OCSession *s in _store.sessions) byId[s.sessionId] = s;
        for (NSIndexPath *ip in _tableView.indexPathsForVisibleRows) {
            if (ip.section >= (NSInteger)_sections.count) continue;
            OCDrawerSection *sec = _sections[ip.section];
            if (ip.row >= (NSInteger)sec.sessions.count) continue;
            OCSession *oldS = sec.sessions[ip.row];
            OCSession *fresh = byId[oldS.sessionId];
            if (!fresh) continue;
            OCDrawerRowCell *cell = (OCDrawerRowCell *)[_tableView cellForRowAtIndexPath:ip];
            if (!cell) continue;
            BOOL showProj = _store.showProject && !sec.isProject;
            BOOL showTile = !showProj && !sec.isProject;
            [cell configure:fresh selected:[fresh.sessionId isEqualToString:_store.activeSessionId] showTile:showTile showProject:showProj showTime:_store.showTime isMuted:sec.isHidden];
        }
        _pendingReload = YES;
        return;
    }
    [self rebuildSectionsAndReload:NO];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)sv {
    (void)sv;
    if (_pendingReload) { _pendingReload = NO; [self rebuildSectionsAndReload:NO]; }
}
- (void)scrollViewDidEndDragging:(UIScrollView *)sv willDecelerate:(BOOL)decel {
    (void)sv;
    if (!decel && _pendingReload) { _pendingReload = NO; [self rebuildSectionsAndReload:NO]; }
}

// UITableViewDataSource / Delegate
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { (void)tv; return _sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    (void)tv;
    OCDrawerSection *s = _sections[section];
    return s.collapsed ? 0 : s.sessions.count;
}
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    OCDrawerSection *sec = _sections[ip.section];
    BOOL twoLine = _store.showProject && !sec.isProject;
    return twoLine ? 56.0 : 44.0;
}
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)section { (void)tv; (void)section; return 28.0; }
- (CGFloat)tableView:(UITableView *)tv heightForFooterInSection:(NSInteger)section {
    (void)tv;
    OCDrawerSection *s = _sections[section];
    if ([s.key isEqualToString:@"sessions_hdr"]) return 2.0;
    return s.collapsed ? 4.0 : 12.0;
}

- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)section {
    (void)tv;
    OCDrawerSection *sec = _sections[section];
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = UIColor.clearColor;
    v.tag = section;
    if (sec.collapsible) {
        [v addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapSectionHeader:)]];
    }

    UIStackView *h = [[UIStackView alloc] init];
    h.translatesAutoresizingMaskIntoConstraints = NO;
    h.axis = UILayoutConstraintAxisHorizontal;
    h.alignment = UIStackViewAlignmentCenter;
    h.spacing = 6.0;

    if (sec.isProject) {
        OCProjectTileView *tile = [[OCProjectTileView alloc] init];
        OCSession *firstS = sec.sessions.firstObject;
        [tile configureWithProjectId:firstS.projectId name:sec.title colorKey:sec.iconColor iconURL:firstS.iconURL iconOverride:firstS.iconOverride];
        tile.alpha = 0.8;
        tile.transform = CGAffineTransformMakeScale(0.85, 0.85);
        [h addArrangedSubview:tile];
    }

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = sec.title;
    lbl.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    lbl.textColor = UIColor.secondaryLabelColor;
    [h addArrangedSubview:lbl];

    if (sec.collapsible && (sec.collapsed || sec.isProject || sec.isHidden)) {
        UIImageSymbolConfiguration *ic = [UIImageSymbolConfiguration configurationWithPointSize:9.5 weight:UIImageSymbolWeightSemibold];
        UIImageView *ch = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(sec.collapsed ? @"chevron.right" : @"chevron.down") withConfiguration:ic]];
        ch.tintColor = UIColor.tertiaryLabelColor;
        [h addArrangedSubview:ch];
    }

    if (sec.collapsed && _store.showCount && sec.sessions.count > 0) {
        UILabel *badge = [[UILabel alloc] init];
        badge.text = [NSString stringWithFormat:@" %lu ", (unsigned long)sec.sessions.count];
        badge.font = [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightMedium];
        badge.textColor = UIColor.secondaryLabelColor;
        badge.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.08];
        badge.layer.cornerRadius = 7.0;
        badge.clipsToBounds = YES;
        [badge.heightAnchor constraintEqualToConstant:15.0].active = YES;
        [h addArrangedSubview:badge];
    }

    [h addArrangedSubview:[UIView new]];

    // Rolled-up status dot when collapsed
    if (sec.collapsed) {
        BOOL hasAtt = NO, hasUnr = NO, hasRun = NO;
        for (OCSession *s in sec.sessions) {
            if (s.attention) hasAtt = YES;
            if (s.unread) hasUnr = YES;
            if (s.running) hasRun = YES;
        }
        if (hasRun) {
            OCBusyDotsView *bd = [[OCBusyDotsView alloc] init];
            [bd start];
            [h addArrangedSubview:bd];
        } else if (hasAtt || hasUnr) {
            UIView *d = [[UIView alloc] init];
            d.backgroundColor = hasAtt ? UIColor.systemOrangeColor : UIColor.systemBlueColor;
            d.layer.cornerRadius = 3.0;
            [d.widthAnchor constraintEqualToConstant:6.0].active = YES;
            [d.heightAnchor constraintEqualToConstant:6.0].active = YES;
            [h addArrangedSubview:d];
        }
    }

    if (sec.isProject && sec.projectDir.length > 0) {
        UIButton *plus = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *pc = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightMedium];
        [plus setImage:[UIImage systemImageNamed:@"plus" withConfiguration:pc] forState:UIControlStateNormal];
        plus.tintColor = UIColor.tertiaryLabelColor;
        plus.accessibilityIdentifier = sec.projectDir;
        [plus addTarget:self action:@selector(tapProjectPlus:) forControlEvents:UIControlEventTouchUpInside];
        [plus.widthAnchor constraintEqualToConstant:26.0].active = YES;
        [h addArrangedSubview:plus];
    }

    if (sec.showOptionsButton) {
        OCMenuButton *opts = [OCMenuButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *oc = [UIImageSymbolConfiguration configurationWithPointSize:13.5 weight:UIImageSymbolWeightRegular];
        [opts setImage:[UIImage systemImageNamed:@"slider.horizontal.3" withConfiguration:oc] forState:UIControlStateNormal];
        opts.tintColor = UIColor.secondaryLabelColor;
        opts.accessibilityLabel = @"List options";
        opts.accessibilityIdentifier = @"drawer-list-options";
        opts.showsMenuAsPrimaryAction = YES;
        opts.menu = [self buildListOptionsMenu];
        [opts.widthAnchor constraintEqualToConstant:28.0].active = YES;
        [h addArrangedSubview:opts];
    }

    [v addSubview:h];
    [NSLayoutConstraint activateConstraints:@[
        [h.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:16.0],
        [h.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-12.0],
        [h.centerYAnchor constraintEqualToAnchor:v.centerYAnchor],
    ]];
    return v;
}

- (void)tapSectionHeader:(UITapGestureRecognizer *)gr {
    NSInteger idx = gr.view.tag;
    if (idx < 0 || idx >= (NSInteger)_sections.count) return;
    OCDrawerSection *sec = _sections[idx];
    if (sec.isHidden) _hiddenOpened = !_hiddenOpened;
    else if ([_collapsedKeys containsObject:sec.key]) [_collapsedKeys removeObject:sec.key];
    else [_collapsedKeys addObject:sec.key];
    [self rebuildSectionsAndReload:YES];
}

- (void)tapProjectPlus:(UIButton *)btn {
    [_store newSessionInDirectory:btn.accessibilityIdentifier];
    [self.delegate drawerViewControllerDidSelectSession:self];
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    OCDrawerRowCell *cell = [tv dequeueReusableCellWithIdentifier:@"row" forIndexPath:ip];
    OCDrawerSection *sec = _sections[ip.section];
    OCSession *s = sec.sessions[ip.row];
    BOOL showProj = _store.showProject && !sec.isProject;
    BOOL showTile = !showProj && !sec.isProject;
    [cell configure:s
           selected:[s.sessionId isEqualToString:_store.activeSessionId]
           showTile:showTile
        showProject:showProj
           showTime:_store.showTime
            isMuted:sec.isHidden];
    cell.accessibilityIdentifier = [NSString stringWithFormat:@"drawer-row-%@", s.sessionId];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    OCSession *s = _sections[ip.section].sessions[ip.row];
    [_store selectSession:s.sessionId];
    [self.delegate drawerViewControllerDidSelectSession:self];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    OCSession *s = _sections[ip.section].sessions[ip.row];
    __weak typeof(self) ws = self;
    UIContextualAction *hide = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                       title:(s.hidden ? @"Show" : @"Hide")
                                                                     handler:^(UIContextualAction *a, UIView *sv, void (^done)(BOOL)) {
        (void)a; (void)sv;
        OCDrawerViewController *ss = ws;
        if (ss) [ss->_store toggleHide:s.sessionId];
        done(YES);
    }];
    hide.backgroundColor = UIColor.systemGrayColor;
    return [UISwipeActionsConfiguration configurationWithActions:@[hide]];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tv contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)ip point:(CGPoint)pt {
    (void)tv; (void)pt;
    OCSession *s = _sections[ip.section].sessions[ip.row];
    __weak typeof(self) ws = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *sug) {
        (void)sug;
        UIAction *pin = [UIAction actionWithTitle:(s.pinned ? @"Unpin" : @"Pin")
                                            image:[UIImage systemImageNamed:(s.pinned ? @"pin.slash" : @"pin")]
                                       identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store togglePin:s.sessionId];
        }];
        UIAction *hide = [UIAction actionWithTitle:(s.hidden ? @"Show again" : @"Hide")
                                             image:[UIImage systemImageNamed:(s.hidden ? @"eye" : @"eye.slash")]
                                        identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store toggleHide:s.sessionId];
        }];
        UIAction *archive = [UIAction actionWithTitle:@"Archive"
                                                image:[UIImage systemImageNamed:@"archivebox"]
                                           identifier:nil handler:^(__kindof UIAction *a) {
            (void)a; OCDrawerViewController *ss = ws; if (ss) [ss->_store archiveSession:s.sessionId];
        }];
        UIAction *del = [UIAction actionWithTitle:@"Delete"
                                            image:[UIImage systemImageNamed:@"trash"]
                                       identifier:nil handler:^(__kindof UIAction *a) {
            (void)a;
            OCDrawerViewController *ss = ws;
            if (!ss) return;
            NSString *msg = [NSString stringWithFormat:@"This removes \"%@\" from the server for all clients.", s.title ?: @"this session"];
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Delete Session?" message:msg preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            [ac addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(__kindof UIAlertAction *da) {
                (void)da; [ss->_store deleteSession:s.sessionId];
            }]];
            [ss presentViewController:ac animated:YES completion:nil];
        }];
        del.attributes = UIMenuElementAttributesDestructive;
        return [UIMenu menuWithTitle:@"" children:@[pin, hide, archive, del]];
    }];
}

- (BOOL)tableView:(UITableView *)tv canMoveRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    return ip.section < (NSInteger)_sections.count && _sections[ip.section].isPinned;
}

- (NSIndexPath *)tableView:(UITableView *)tv targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)src toProposedIndexPath:(NSIndexPath *)dst {
    (void)tv;
    if (dst.section != src.section || !_sections[src.section].isPinned) return src;
    return dst;
}

- (void)tableView:(UITableView *)tv moveRowAtIndexPath:(NSIndexPath *)src toIndexPath:(NSIndexPath *)dst {
    (void)tv;
    if (src.section != dst.section || src.row == dst.row || !_sections[src.section].isPinned) return;
    OCSession *s = _sections[src.section].sessions[src.row];
    [_store reorderPinnedSession:s.sessionId toIndex:dst.row];
}

- (NSArray<UIDragItem *> *)tableView:(UITableView *)tv itemsForBeginningSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)ip {
    (void)tv; (void)session;
    if (ip.section >= (NSInteger)_sections.count || !_sections[ip.section].isPinned) return @[];
    OCSession *s = _sections[ip.section].sessions[ip.row];
    UIDragItem *item = [[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] initWithObject:s.sessionId]];
    item.localObject = s.sessionId;
    return @[item];
}

- (UITableViewDropProposal *)tableView:(UITableView *)tv dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(nullable NSIndexPath *)dst {
    (void)tv;
    if (!session.localDragSession || !dst || dst.section >= (NSInteger)_sections.count || !_sections[dst.section].isPinned) {
        return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationCancel];
    }
    return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UITableViewDropIntentInsertAtDestinationIndexPath];
}

- (void)tableView:(UITableView *)tv performDropWithCoordinator:(id<UITableViewDropCoordinator>)coord { (void)tv; (void)coord; }
@end