#import "OCModelPicker.h"
#import "OCGlass.h"
#import "OCStore.h"

#import "BloodApp.h"

static NSString *OCBloodStr(uint64_t (^fn)(uint8_t * _Nullable, uint64_t)) {
    uint64_t need = fn(NULL, 0);
    if (need == 0) return @"";
    NSMutableData *buf = [NSMutableData dataWithLength:(NSUInteger)need];
    uint64_t got = fn((uint8_t *)buf.mutableBytes, need);
    return [[NSString alloc] initWithBytes:buf.bytes length:(NSUInteger)MIN(got, need) encoding:NSUTF8StringEncoding] ?: @"";
}

static NSData *OCUtf8(NSString * _Nullable s) {
    return [(s ?: @"") dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
}

NSString *OCProviderDisplayTitle(NSString * _Nullable providerId) {
    NSData *p = OCUtf8(providerId);
    return OCBloodStr(^uint64_t(uint8_t *o, uint64_t n) { return blood_app_provider_title(p.bytes, p.length, o, n); });
}

NSString *OCModelShortName(NSString * _Nullable name, NSString * _Nullable modelId, NSString * _Nullable providerId) {
    NSData *nm = OCUtf8(name), *mi = OCUtf8(modelId), *pi = OCUtf8(providerId);
    return OCBloodStr(^uint64_t(uint8_t *o, uint64_t n) { return blood_app_model_short_name(nm.bytes, nm.length, mi.bytes, mi.length, pi.bytes, pi.length, o, n); });
}

NSArray<NSString *> *OCSortedVariants(NSArray<NSString *> *variants) {
    return [(variants ?: @[]) sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSData *da = OCUtf8(a), *db = OCUtf8(b);
        uint64_t ra = blood_app_variant_rank(da.bytes, da.length);
        uint64_t rb = blood_app_variant_rank(db.bytes, db.length);
        if (ra != rb) return ra < rb ? NSOrderedAscending : NSOrderedDescending;
        return [a caseInsensitiveCompare:b];
    }];
}

NSString *OCVariantLabel(NSString * _Nullable variant) {
    NSData *v = OCUtf8(variant);
    return OCBloodStr(^uint64_t(uint8_t *o, uint64_t n) { return blood_app_variant_label(v.bytes, v.length, o, n); });
}

// ---------------------------------------------------------------------------
// OCOnePickerChipView
// ---------------------------------------------------------------------------
@implementation OCOnePickerChipView {
    UIImageView *_icon;
    UILabel *_name;
    UILabel *_level;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *h = [[UIStackView alloc] init];
    h.translatesAutoresizingMaskIntoConstraints = NO;
    h.axis = UILayoutConstraintAxisHorizontal;
    h.alignment = UIStackViewAlignmentCenter;
    h.spacing = 4.0;
    h.userInteractionEnabled = NO;

    _icon = [[UIImageView alloc] init];
    _icon.translatesAutoresizingMaskIntoConstraints = NO;
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _icon.tintColor = UIColor.secondaryLabelColor;
    [NSLayoutConstraint activateConstraints:@[
        [_icon.widthAnchor constraintEqualToConstant:15.0],
        [_icon.heightAnchor constraintEqualToConstant:15.0],
    ]];

    _name = [[UILabel alloc] init];
    _name.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    _name.textColor = UIColor.labelColor;
    _name.lineBreakMode = NSLineBreakByTruncatingTail;
    [_name setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _level = [[UILabel alloc] init];
    _level.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    _level.textColor = [UIColor.labelColor colorWithAlphaComponent:0.50];
    [_level setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_level setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    [h addArrangedSubview:_icon];
    [h addArrangedSubview:_name];
    [h addArrangedSubview:_level];
    [self addSubview:h];
    [NSLayoutConstraint activateConstraints:@[
        [self.heightAnchor constraintEqualToConstant:36.0],
        [h.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:2.0],
        [h.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-2.0],
        [h.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
    return self;
}

- (void)configureWithModelName:(NSString *)shortName providerId:(nullable NSString *)providerId canonicalProvider:(nullable NSString *)canonicalProvider variant:(nullable NSString *)variant {
    BOOL hasProv = providerId.length > 0;
    _icon.hidden = !hasProv;
    _icon.image = hasProv ? OCProviderIcon(providerId, canonicalProvider) : nil;
    _name.text = shortName.length > 0 ? shortName : @"Model";
    BOOL hasVar = variant.length > 0 && ![variant.lowercaseString isEqualToString:@"default"];
    _level.text = hasVar ? OCVariantLabel(variant) : @"";
    _level.hidden = !hasVar;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = hasVar ? [NSString stringWithFormat:@"%@, %@", _name.text, _level.text] : _name.text;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}
@end

// ---------------------------------------------------------------------------
// OCOnePickerViewController
// ---------------------------------------------------------------------------
@interface OCPickerSection : NSObject
@property(nonatomic, copy) NSString *title;
@property(nonatomic) BOOL mixedProviders;
@property(nonatomic, copy) NSArray<OCModelOption *> *models;
@end
@implementation OCPickerSection @end

@interface OCPickerRowCell : UITableViewCell
- (void)configure:(OCModelOption *)m
        isCurrent:(BOOL)isCurrent
       isFavorite:(BOOL)isFavorite
        showStar:(BOOL)showStar
     showProvider:(BOOL)showProvider
   currentVariant:(nullable NSString *)variant
    onPickVariant:(void (^)(NSString * _Nullable v))onPickVariant;
@end

@implementation OCPickerRowCell {
    UIView *_pill;
    UIImageView *_icon;
    UILabel *_title;
    UILabel *_sub;
    UIImageView *_star;
    UIButton *_levelBtn;
    NSLayoutConstraint *_titleCenterY;
    NSLayoutConstraint *_titleTopY;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.contentView.backgroundColor = UIColor.clearColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    _pill = [[UIView alloc] init];
    _pill.translatesAutoresizingMaskIntoConstraints = NO;
    _pill.layer.cornerRadius = 14.0;
    _pill.layer.cornerCurve = kCACornerCurveContinuous;
    [self.contentView addSubview:_pill];

    _icon = [[UIImageView alloc] init];
    _icon.translatesAutoresizingMaskIntoConstraints = NO;
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _icon.tintColor = UIColor.labelColor;
    [_pill addSubview:_icon];

    _title = [[UILabel alloc] init];
    _title.translatesAutoresizingMaskIntoConstraints = NO;
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    [_pill addSubview:_title];

    _sub = [[UILabel alloc] init];
    _sub.translatesAutoresizingMaskIntoConstraints = NO;
    _sub.font = [UIFont systemFontOfSize:12.0];
    _sub.textColor = UIColor.secondaryLabelColor;
    [_pill addSubview:_sub];

    _star = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"star.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightRegular]]];
    _star.translatesAutoresizingMaskIntoConstraints = NO;
    _star.tintColor = UIColor.tertiaryLabelColor;
    [_pill addSubview:_star];

    _levelBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _levelBtn.translatesAutoresizingMaskIntoConstraints = NO;
    _levelBtn.showsMenuAsPrimaryAction = YES;
    [_levelBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_pill addSubview:_levelBtn];

    _titleCenterY = [_title.centerYAnchor constraintEqualToAnchor:_pill.centerYAnchor];
    _titleTopY = [_title.topAnchor constraintEqualToAnchor:_pill.topAnchor constant:8.0];

    [NSLayoutConstraint activateConstraints:@[
        [_pill.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12.0],
        [_pill.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12.0],
        [_pill.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:1.0],
        [_pill.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-1.0],

        [_icon.leadingAnchor constraintEqualToAnchor:_pill.leadingAnchor constant:12.0],
        [_icon.centerYAnchor constraintEqualToAnchor:_pill.centerYAnchor],
        [_icon.widthAnchor constraintEqualToConstant:20.0],
        [_icon.heightAnchor constraintEqualToConstant:20.0],

        [_title.leadingAnchor constraintEqualToAnchor:_icon.trailingAnchor constant:12.0],
        [_title.trailingAnchor constraintLessThanOrEqualToAnchor:_levelBtn.leadingAnchor constant:-6.0],
        _titleCenterY,

        [_sub.leadingAnchor constraintEqualToAnchor:_title.leadingAnchor],
        [_sub.topAnchor constraintEqualToAnchor:_title.bottomAnchor constant:1.0],
        [_sub.trailingAnchor constraintLessThanOrEqualToAnchor:_levelBtn.leadingAnchor constant:-6.0],

        [_star.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-12.0],
        [_star.centerYAnchor constraintEqualToAnchor:_pill.centerYAnchor],

        [_levelBtn.trailingAnchor constraintEqualToAnchor:_pill.trailingAnchor constant:-8.0],
        [_levelBtn.centerYAnchor constraintEqualToAnchor:_pill.centerYAnchor],
    ]];
    return self;
}

- (void)configure:(OCModelOption *)m isCurrent:(BOOL)isCurrent isFavorite:(BOOL)isFavorite showStar:(BOOL)showStar showProvider:(BOOL)showProvider currentVariant:(nullable NSString *)variant onPickVariant:(void (^)(NSString * _Nullable))onPickVariant {
    _pill.backgroundColor = isCurrent ? [UIColor.labelColor colorWithAlphaComponent:0.09] : UIColor.clearColor;
    _icon.image = OCProviderIcon(m.providerId, m.canonicalProvider);
    _title.text = m.shortName.length > 0 ? m.shortName : OCModelShortName(m.name, m.modelId, m.providerId);
    _title.font = [UIFont systemFontOfSize:16.5 weight:(isCurrent ? UIFontWeightSemibold : UIFontWeightRegular)];
    _title.textColor = UIColor.labelColor;

    _sub.hidden = !showProvider;
    _sub.text = showProvider ? OCProviderDisplayTitle(m.providerTitle.length > 0 ? m.providerTitle : m.providerId) : @"";
    _titleCenterY.active = !showProvider;
    _titleTopY.active = showProvider;

    NSArray<NSString *> *vars = OCSortedVariants(m.variants);
    BOOL hasLevels = vars.count > 0;
    _levelBtn.hidden = !hasLevels;
    _star.hidden = !(isFavorite && showStar && !hasLevels);

    if (hasLevels) {
        UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
        c.title = OCVariantLabel(variant);
        c.baseForegroundColor = [UIColor.labelColor colorWithAlphaComponent:(variant.length > 0 ? 0.85 : 0.45)];
        c.contentInsets = NSDirectionalEdgeInsetsMake(6, 10, 6, 10);
        c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
            NSMutableDictionary *d = [a mutableCopy];
            d[NSFontAttributeName] = [UIFont systemFontOfSize:14.0 weight:(isCurrent ? UIFontWeightMedium : UIFontWeightRegular)];
            return d;
        };
        _levelBtn.configuration = c;
        NSMutableArray *acts = [NSMutableArray array];
        // Highest -> lowest + Default
        for (NSString *v in vars.reverseObjectEnumerator) {
            UIAction *a = [UIAction actionWithTitle:OCVariantLabel(v) image:nil identifier:nil handler:^(__kindof UIAction *act) {
                (void)act; if (onPickVariant) onPickVariant(v);
            }];
            if (isCurrent && [variant isEqualToString:v]) a.state = UIMenuElementStateOn;
            [acts addObject:a];
        }
        UIAction *def = [UIAction actionWithTitle:@"Default" image:nil identifier:nil handler:^(__kindof UIAction *act) {
            (void)act; if (onPickVariant) onPickVariant(nil);
        }];
        if (isCurrent && variant.length == 0) def.state = UIMenuElementStateOn;
        [acts addObject:def];
        _levelBtn.menu = [UIMenu menuWithTitle:@"Reasoning" children:acts];
    }
}
@end

@interface OCOnePickerViewController () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@end

@implementation OCOnePickerViewController {
    OCStore *_store;
    NSArray<OCPickerSection *> *_sections;
    NSInteger _hiddenCount;
    BOOL _showAll;
    NSString *_query;
    UITableView *_tv;
    UITextField *_searchField;
    NSLayoutConstraint *_searchBottom;
    UIButton *_footerBtn;
}

- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _store = store;
    _sections = @[];
    _query = @"";
    self.modalPresentationStyle = UIModalPresentationPageSheet;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.105 green:0.105 blue:0.112 alpha:1.0]
            : UIColor.systemBackgroundColor;
    }];
    self.overrideUserInterfaceStyle = [_store userInterfaceStyle];

    UISheetPresentationController *sheet = self.sheetPresentationController;
    sheet.detents = @[
        [UISheetPresentationControllerDetent customDetentWithIdentifier:@"compact" resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> ctx) {
            (void)ctx; return 448.0;
        }],
        UISheetPresentationControllerDetent.largeDetent,
    ];
    sheet.prefersGrabberVisible = YES;
    sheet.preferredCornerRadius = 32.0;

    _tv = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
    _tv.translatesAutoresizingMaskIntoConstraints = NO;
    _tv.backgroundColor = UIColor.clearColor;
    _tv.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tv.rowHeight = 50.0;
    _tv.sectionFooterHeight = 4.0;
    _tv.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _tv.dataSource = self;
    _tv.delegate = self;
    [_tv registerClass:OCPickerRowCell.class forCellReuseIdentifier:@"m"];
    _tv.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1, 14)];
    [self.view addSubview:_tv];

    // Bottom "Search Models" capsule (matches OnePickerPanelContent!)
    UIView *searchBar = [[UIView alloc] init];
    searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    searchBar.backgroundColor = UIColor.tertiarySystemFillColor;
    searchBar.layer.cornerRadius = 22.0;
    searchBar.layer.cornerCurve = kCACornerCurveContinuous;

    UIImageView *mag = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightMedium]]];
    mag.translatesAutoresizingMaskIntoConstraints = NO;
    mag.tintColor = UIColor.secondaryLabelColor;

    _searchField = [[UITextField alloc] init];
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    _searchField.placeholder = @"Search Models";
    _searchField.accessibilityIdentifier = @"model-search";
    _searchField.font = [UIFont systemFontOfSize:16.5];
    _searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.returnKeyType = UIReturnKeyDone;
    _searchField.delegate = self;
    [_searchField addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];

    [searchBar addSubview:mag];
    [searchBar addSubview:_searchField];
    [self.view addSubview:searchBar];

    [NSLayoutConstraint activateConstraints:@[
        [_tv.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:16.0],
        [_tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tv.bottomAnchor constraintEqualToAnchor:searchBar.topAnchor constant:-8.0],

        [searchBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14.0],
        [searchBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14.0],
        [searchBar.heightAnchor constraintEqualToConstant:44.0],
        (_searchBottom = [searchBar.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:12.0]),

        [mag.leadingAnchor constraintEqualToAnchor:searchBar.leadingAnchor constant:14.0],
        [mag.centerYAnchor constraintEqualToAnchor:searchBar.centerYAnchor],
        [mag.widthAnchor constraintEqualToConstant:20.0],

        [_searchField.leadingAnchor constraintEqualToAnchor:mag.trailingAnchor constant:8.0],
        [_searchField.trailingAnchor constraintEqualToAnchor:searchBar.trailingAnchor constant:-10.0],
        [_searchField.centerYAnchor constraintEqualToAnchor:searchBar.centerYAnchor],
    ]];

    [self rebuild];
}

- (void)searchChanged {
    _query = [_searchField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    [self rebuild];
}

- (void)textFieldDidBeginEditing:(UITextField *)tf {
    (void)tf;
    if (_searchBottom) _searchBottom.constant = -6.0;
    UISheetPresentationController *sheet = self.sheetPresentationController;
    if (sheet && ![sheet.selectedDetentIdentifier isEqualToString:UISheetPresentationControllerDetentIdentifierLarge]) {
        [sheet animateChanges:^{
            sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge;
        }];
    }
}

- (void)textFieldDidEndEditing:(UITextField *)tf {
    (void)tf;
    if (_searchBottom) _searchBottom.constant = 12.0;
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf {
    [tf resignFirstResponder];
    return YES;
}

- (void)rebuild {
    OCSession *active = [_store activeSession];
    NSString *curKey = active ? [NSString stringWithFormat:@"%@/%@", active.modelProvider, active.modelId] : @"";
    NSSet *favs = [NSSet setWithArray:_store.favoriteModels ?: @[]];
    NSSet *hidM = _store.expHideModels ? [NSSet setWithArray:_store.hiddenModels ?: @[]] : [NSSet set];
    NSSet *hidP = _store.expHideModels ? [NSSet setWithArray:_store.hiddenProviders ?: @[]] : [NSSet set];

    NSMutableArray<OCModelOption *> *visible = [NSMutableArray array];
    NSInteger hidden = 0;
    for (OCModelOption *m in _store.models ?: @[]) {
        NSString *k = m.fullKey;
        BOOL isHid = ([hidM containsObject:k] || [hidP containsObject:m.providerId]) && ![k isEqualToString:curKey];
        if (isHid) hidden++;
        if (_showAll || !isHid || _query.length > 0) [visible addObject:m];
    }
    _hiddenCount = hidden;

    NSMutableArray<OCPickerSection *> *secs = [NSMutableArray array];
    if (_query.length > 0) {
        NSMutableArray *hits = [NSMutableArray array];
        for (OCModelOption *m in visible) {
            NSString *sn = OCModelShortName(m.name, m.modelId, m.providerId);
            NSString *pt = OCProviderDisplayTitle(m.providerTitle.length > 0 ? m.providerTitle : m.providerId);
            if ([sn rangeOfString:_query options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [m.name rangeOfString:_query options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [m.modelId rangeOfString:_query options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [pt rangeOfString:_query options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [hits addObject:m];
            }
        }
        OCPickerSection *s = [[OCPickerSection alloc] init];
        s.title = @""; s.mixedProviders = YES; s.models = hits;
        [secs addObject:s];
    } else {
        // Favorites
        NSMutableArray *favModels = [NSMutableArray array];
        NSMutableSet *favKeys = [NSMutableSet set];
        for (OCModelOption *m in visible) {
            if ([favs containsObject:m.fullKey]) { [favModels addObject:m]; [favKeys addObject:m.fullKey]; }
        }
        if (favModels.count > 0) {
            OCPickerSection *fs = [[OCPickerSection alloc] init];
            fs.title = @"Favorites"; fs.mixedProviders = YES; fs.models = favModels;
            [secs addObject:fs];
        }
        // Recent (cap 3, excluding favorites, current at 0)
        NSMutableArray *recModels = [NSMutableArray array];
        NSMutableSet *recKeys = [NSMutableSet set];
        NSMutableArray *orderKeys = [NSMutableArray array];
        if (curKey.length > 1) [orderKeys addObject:curKey];
        [orderKeys addObjectsFromArray:_store.recentModels ?: @[]];
        for (NSString *rk in orderKeys) {
            if ([favKeys containsObject:rk] || [recKeys containsObject:rk]) continue;
            for (OCModelOption *m in visible) {
                if ([m.fullKey isEqualToString:rk]) { [recModels addObject:m]; [recKeys addObject:rk]; break; }
            }
            if (recModels.count >= 3) break;
        }
        if (recModels.count > 0) {
            OCPickerSection *rs = [[OCPickerSection alloc] init];
            rs.title = @"Recent"; rs.mixedProviders = YES; rs.models = recModels;
            [secs addObject:rs];
        }
        // Provider sections
        NSMutableArray<NSString *> *pOrder = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSMutableArray<OCModelOption *> *> *pMap = [NSMutableDictionary dictionary];
        for (OCModelOption *m in visible) {
            NSString *pt = OCProviderDisplayTitle(m.providerTitle.length > 0 ? m.providerTitle : m.providerId);
            if (!pMap[pt]) { pMap[pt] = [NSMutableArray array]; [pOrder addObject:pt]; }
            [pMap[pt] addObject:m];
        }
        for (NSString *pt in pOrder) {
            OCPickerSection *ps = [[OCPickerSection alloc] init];
            ps.title = pt; ps.mixedProviders = NO; ps.models = pMap[pt];
            [secs addObject:ps];
        }
    }
    _sections = secs;

    if (_hiddenCount > 0 && _query.length == 0) {
        UIButton *fb = [UIButton buttonWithType:UIButtonTypeSystem];
        fb.frame = CGRectMake(0, 0, self.view.bounds.size.width, 44);
        UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
        c.title = _showAll ? @"Show Fewer Models" : [NSString stringWithFormat:@"Show All Models (%ld hidden)", (long)_hiddenCount];
        c.baseForegroundColor = UIColor.secondaryLabelColor;
        fb.configuration = c;
        [fb addTarget:self action:@selector(toggleShowAll) forControlEvents:UIControlEventTouchUpInside];
        _tv.tableFooterView = fb;
    } else {
        _tv.tableFooterView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1, 12)];
    }
    [_tv reloadData];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed && self.onDismiss) self.onDismiss();
}
- (void)toggleShowAll { _showAll = !_showAll; [self rebuild]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { (void)tv; return _sections.count; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { (void)tv; return _sections[s].models.count; }
- (CGFloat)tableView:(UITableView *)tv heightForHeaderInSection:(NSInteger)s {
    (void)tv; return _sections[s].title.length > 0 ? 28.0 : 4.0;
}
- (UIView *)tableView:(UITableView *)tv viewForHeaderInSection:(NSInteger)s {
    (void)tv;
    NSString *t = _sections[s].title;
    UIView *v = [[UIView alloc] init];
    if (t.length == 0) return v;
    UILabel *l = [[UILabel alloc] init];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    l.text = t;
    l.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    l.textColor = UIColor.secondaryLabelColor;
    [v addSubview:l];
    [NSLayoutConstraint activateConstraints:@[
        [l.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:22.0],
        [l.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-4.0],
    ]];
    return v;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    OCPickerRowCell *cell = [tv dequeueReusableCellWithIdentifier:@"m" forIndexPath:ip];
    OCPickerSection *sec = _sections[ip.section];
    OCModelOption *m = sec.models[ip.row];
    OCSession *active = [_store activeSession];
    BOOL matchesCur = active && [active.modelId isEqualToString:m.modelId] && [active.modelProvider isEqualToString:m.providerId];
    BOOL isCur = matchesCur;
    if (matchesCur && ip.section > 0) {
        for (NSInteger prev = 0; prev < ip.section; prev++) {
            for (OCModelOption *pm in _sections[prev].models) {
                if ([pm.fullKey isEqualToString:m.fullKey]) { isCur = NO; break; }
            }
            if (!isCur) break;
        }
    }
    BOOL isFav = [_store.favoriteModels containsObject:m.fullKey];
    __weak typeof(self) ws = self;
    [cell configure:m isCurrent:isCur isFavorite:isFav showStar:![sec.title isEqualToString:@"Favorites"] showProvider:sec.mixedProviders currentVariant:(matchesCur ? active.modelVariant : nil) onPickVariant:^(NSString * _Nullable v) {
        OCOnePickerViewController *ss = ws;
        if (!ss) return;
        if (ss.onPick) ss.onPick(m, v);
        [ss dismissViewControllerAnimated:YES completion:nil];
    }];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    OCModelOption *m = _sections[ip.section].models[ip.row];
    OCSession *active = [_store activeSession];
    NSString *keepVar = ([active.modelId isEqualToString:m.modelId]) ? active.modelVariant : nil;
    if (self.onPick) self.onPick(m, keepVar);
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    OCModelOption *m = _sections[ip.section].models[ip.row];
    BOOL isFav = [_store.favoriteModels containsObject:m.fullKey];
    __weak typeof(self) ws = self;
    UIContextualAction *star = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:nil handler:^(UIContextualAction *a, UIView *sv, void (^done)(BOOL)) {
        (void)a; (void)sv;
        OCOnePickerViewController *ss = ws;
        if (ss) { [ss->_store toggleFavoriteModel:m.fullKey]; [ss rebuild]; }
        done(YES);
    }];
    star.image = [UIImage systemImageNamed:(isFav ? @"star.slash.fill" : @"star.fill")];
    star.backgroundColor = [UIColor colorWithRed:0.92 green:0.68 blue:0.10 alpha:1.0];
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[star]];
    cfg.performsFirstActionWithFullSwipe = YES;
    return cfg;
}
@end