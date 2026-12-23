#import "OCSettingsViewController.h"
#import "OCConnectionScopeView.h"
#import "OCGlass.h"
#import "OCModelPicker.h"
#import "OCServerFormViewController.h"
#import "OCStore.h"
#import "OCTheme.h"

static UIImage *OCSettingsBadgeIcon(NSString *symbol, UIColor *bg) {
    CGSize sz = CGSizeMake(28, 28);
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:sz];
    return [[r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 28, 28) cornerRadius:6.5];
        [bg setFill];
        [p fill];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:14.5 weight:UIImageSymbolWeightMedium];
        UIImage *img = [[UIImage systemImageNamed:symbol withConfiguration:cfg] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        CGSize is = img.size;
        [img drawInRect:CGRectMake((28 - is.width) / 2, (28 - is.height) / 2, is.width, is.height)];
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

// --- Appearance (Mode + 7 Themes) ---
@interface OCAppearanceSettingsVC : UITableViewController
- (instancetype)initWithStore:(OCStore *)store;
@end
@implementation OCAppearanceSettingsVC { OCStore *_store; UISegmentedControl *_mode; }
- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _store = store; self.title = @"Appearance"; return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _mode = [[UISegmentedControl alloc] initWithItems:@[@"System", @"Dark", @"Light"]];
    _mode.selectedSegmentIndex = _store.appearance;
    [_mode addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
}
- (void)modeChanged {
    [_store setAppearance:(OCAppearance)_mode.selectedSegmentIndex];
    self.navigationController.overrideUserInterfaceStyle = [_store userInterfaceStyle];
    self.view.window.overrideUserInterfaceStyle = [_store userInterfaceStyle];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { (void)tv; return 2; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { (void)tv; return s == 0 ? 1 : OCTheme.allThemes.count; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { (void)tv; return s == 0 ? @"Mode" : @"Theme"; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == 0) {
        UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"mode"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"mode"];
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        if (_mode.superview != c.contentView) {
            _mode.translatesAutoresizingMaskIntoConstraints = NO;
            [c.contentView addSubview:_mode];
            [NSLayoutConstraint activateConstraints:@[
                [_mode.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:12],
                [_mode.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-12],
                [_mode.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:8],
                [_mode.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-8],
            ]];
        }
        return c;
    }
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"th"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"th"];
    OCTheme *t = OCTheme.allThemes[ip.row];
    c.textLabel.text = t.title;
    CGSize sz = CGSizeMake(24, 24);
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:sz];
    UITraitCollection *tc = self.traitCollection;
    c.imageView.image = [[r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 22, 22)];
        [[t.canvas resolvedColorWithTraitCollection:tc] setFill]; [circle fill];
        [[t.border resolvedColorWithTraitCollection:tc] setStroke]; circle.lineWidth = 1.0; [circle stroke];
        UIBezierPath *dot = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(7, 7, 10, 10)];
        [[t.accent resolvedColorWithTraitCollection:tc] setFill]; [dot fill];
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    c.accessoryType = [_store.themeId isEqualToString:t.themeId] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 1) return;
    OCTheme *t = OCTheme.allThemes[ip.row];
    [_store setSidebarPrefs:@{@"theme_id": t.themeId}];
    [tv reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
}
@end

// --- Archived Sessions ---
@interface OCArchivedSessionsVC : UITableViewController
- (instancetype)initWithStore:(OCStore *)store;
@end
@implementation OCArchivedSessionsVC { OCStore *_store; }
- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _store = store; self.title = @"Archived Sessions"; return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:OCStoreDidChangeNotification object:_store];
    [_store loadArchivedSessions];
}
- (void)reload { [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { (void)tv; (void)s; return MAX(1, (NSInteger)_store.archivedSessions.count); }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"ar"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"ar"];
    if (_store.archivedSessions.count == 0) {
        c.textLabel.text = _store.loadingArchived ? @"Loading…" : @"No archived sessions";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        c.detailTextLabel.text = nil;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    OCSession *s = _store.archivedSessions[ip.row];
    c.textLabel.text = s.title;
    c.textLabel.textColor = UIColor.labelColor;
    c.detailTextLabel.text = s.repoName;
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.selectionStyle = UITableViewCellSelectionStyleDefault;
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (_store.archivedSessions.count == 0) return;
    OCSession *s = _store.archivedSessions[ip.row];
    [_store unarchiveSession:s.sessionId];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    if (_store.archivedSessions.count == 0) return nil;
    OCSession *s = _store.archivedSessions[ip.row];
    __weak typeof(self) ws = self;
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *a, UIView *v, void (^d)(BOOL)) {
        (void)a; (void)v; OCArchivedSessionsVC *ss = ws; if (ss) [ss->_store deleteSession:s.sessionId]; d(YES);
    }];
    UIContextualAction *un = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Unarchive" handler:^(UIContextualAction *a, UIView *v, void (^d)(BOOL)) {
        (void)a; (void)v; OCArchivedSessionsVC *ss = ws; if (ss) [ss->_store unarchiveSession:s.sessionId]; d(YES);
    }];
    un.backgroundColor = UIColor.systemGrayColor;
    return [UISwipeActionsConfiguration configurationWithActions:@[del, un]];
}
@end

// --- Model Visibility ---
@interface OCModelVisibilityVC : UITableViewController
- (instancetype)initWithStore:(OCStore *)store;
@end
@implementation OCModelVisibilityVC { OCStore *_store; }
- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _store = store; self.title = @"Models"; return self;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { (void)tv; return 2; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { (void)tv; return s == 0 ? 1 : (NSInteger)_store.models.count; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { (void)tv; return s == 0 ? @"Visibility" : @"Connected Models"; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == 0) {
        UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"hide_gate"];
        if (!c) {
            c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"hide_gate"];
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            c.textLabel.text = @"Hide Unused Models";
            UISwitch *sw = [[UISwitch alloc] init];
            [sw addTarget:self action:@selector(toggleGate:) forControlEvents:UIControlEventValueChanged];
            c.accessoryView = sw;
        }
        ((UISwitch *)c.accessoryView).on = _store.expHideModels;
        return c;
    }
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"mv"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"mv"];
    OCModelOption *m = _store.models[ip.row];
    BOOL hidden = [_store.hiddenModels containsObject:m.fullKey];
    c.textLabel.text = OCModelShortName(m.name, m.modelId, m.providerId);
    c.textLabel.textColor = hidden ? UIColor.tertiaryLabelColor : UIColor.labelColor;
    c.detailTextLabel.text = OCProviderDisplayTitle(m.providerId);
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.imageView.image = OCProviderIcon(m.providerId, m.canonicalProvider);
    c.imageView.tintColor = hidden ? UIColor.tertiaryLabelColor : UIColor.labelColor;
    c.accessoryType = hidden ? UITableViewCellAccessoryNone : UITableViewCellAccessoryCheckmark;
    return c;
}
- (void)toggleGate:(UISwitch *)sw { [_store setSidebarPrefs:@{@"exp_hide_models": @(sw.on)}]; }
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 1) return;
    OCModelOption *m = _store.models[ip.row];
    [_store toggleHiddenModel:m.fullKey];
    if (!_store.expHideModels) [_store setSidebarPrefs:@{@"exp_hide_models": @YES}];
    [tv reloadData];
}
@end

// --- Generic toggle sub-page (Sessions, Sidebar, Sounds, Experimental) ---
@interface OCTogglePageVC : UITableViewController
- (instancetype)initWithStore:(OCStore *)store page:(NSString *)page title:(NSString *)title;
@end
@implementation OCTogglePageVC { OCStore *_store; NSString *_page; }
- (instancetype)initWithStore:(OCStore *)store page:(NSString *)page title:(NSString *)title {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _store = store; _page = page; self.title = title; return self;
}
- (UISwitch *)sw:(BOOL)on key:(NSString *)key {
    UISwitch *s = [[UISwitch alloc] init];
    s.on = on;
    s.accessibilityIdentifier = key;
    [s addTarget:self action:@selector(flipped:) forControlEvents:UIControlEventValueChanged];
    return s;
}
- (void)flipped:(UISwitch *)s {
    if (s.accessibilityIdentifier.length > 0) [_store setSidebarPrefs:@{s.accessibilityIdentifier: @(s.on)}];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {
    (void)tv;
    if ([_page isEqualToString:@"sidebar"]) return 2;
    if ([_page isEqualToString:@"sessions"]) return 2;
    return 1;
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    (void)tv;
    if ([_page isEqualToString:@"sidebar"]) return s == 0 ? 3 : 3;
    if ([_page isEqualToString:@"sessions"]) return s == 0 ? 3 : 1;
    if ([_page isEqualToString:@"sounds"]) return 2;
    if ([_page isEqualToString:@"exp"]) return 2;
    return 0;
}
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    (void)tv;
    if ([_page isEqualToString:@"sidebar"]) return s == 0 ? @"Group By" : @"Show on Row";
    if ([_page isEqualToString:@"sessions"]) return s == 0 ? @"Composer & Launch" : @"History";
    if ([_page isEqualToString:@"exp"]) return @"Unfinished Features";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"sub"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"sub"];
    c.textLabel.text = nil;
    c.detailTextLabel.text = nil;
    c.imageView.image = nil;
    c.accessoryView = nil;
    c.accessoryType = UITableViewCellAccessoryNone;
    c.selectionStyle = UITableViewCellSelectionStyleDefault;
    if ([_page isEqualToString:@"sidebar"]) {
        if (ip.section == 0) {
            NSArray *keys = @[@"status", @"project", @"none"];
            NSArray *names = @[@"Status", @"Project", @"Don’t group"];
            c.textLabel.text = names[ip.row];
            c.accessoryType = [_store.groupBy isEqualToString:keys[ip.row]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        } else {
            NSArray *names = @[@"Time", @"Project", @"Session count"];
            NSArray *keys = @[@"show_time", @"show_project", @"show_count"];
            BOOL vals[3] = { _store.showTime, _store.showProject, _store.showCount };
            c.textLabel.text = names[ip.row];
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            c.accessoryView = [self sw:vals[ip.row] key:keys[ip.row]];
        }
    } else if ([_page isEqualToString:@"sessions"]) {
        if (ip.section == 0) {
            if (ip.row == 0) {
                c.textLabel.text = @"Return Key Sends";
                c.selectionStyle = UITableViewCellSelectionStyleNone;
                c.accessoryView = [self sw:_store.returnSends key:@"return_sends"];
            } else if (ip.row == 1) {
                c.textLabel.text = @"Open at Launch";
                c.detailTextLabel.text = [_store.openAtLaunch isEqualToString:@"new"] ? @"New Session" : @"Last Session";
            } else {
                c.textLabel.text = @"Default Agent";
                c.detailTextLabel.text = _store.defaultAgent.length > 0 ? _store.defaultAgent.capitalizedString : @"Server Default";
                c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            }
        } else {
            c.textLabel.text = @"Archived Sessions";
            c.imageView.image = [UIImage systemImageNamed:@"archivebox"];
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    } else if ([_page isEqualToString:@"sounds"]) {
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        if (ip.row == 0) { c.textLabel.text = @"Haptics"; c.accessoryView = [self sw:_store.hapticsEnabled key:@"haptics_enabled"]; }
        else { c.textLabel.text = @"Sound Effects"; c.accessoryView = [self sw:_store.expSoundEffects key:@"exp_sound_effects"]; }
    } else if ([_page isEqualToString:@"exp"]) {
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        if (ip.row == 0) { c.textLabel.text = @"Hide Unused Models"; c.accessoryView = [self sw:_store.expHideModels key:@"exp_hide_models"]; }
        else { c.textLabel.text = @"Sound Effects"; c.accessoryView = [self sw:_store.expSoundEffects key:@"exp_sound_effects"]; }
    }
    return c;
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if ([_page isEqualToString:@"sidebar"] && ip.section == 0) {
        NSArray *keys = @[@"status", @"project", @"none"];
        [_store setSidebarPrefs:@{@"group_by": keys[ip.row]}];
        [tv reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    } else if ([_page isEqualToString:@"sessions"]) {
        if (ip.section == 0 && ip.row == 1) {
            NSString *next = [_store.openAtLaunch isEqualToString:@"new"] ? @"last" : @"new";
            [_store setSidebarPrefs:@{@"open_at_launch": next}];
            [tv reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
        } else if (ip.section == 0 && ip.row == 2) {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Default Agent" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            [ac addAction:[UIAlertAction actionWithTitle:@"Server Default" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                (void)a; [self->_store setSidebarPrefs:@{@"default_agent": @""}]; [tv reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
            }]];
            for (OCAgentOption *ag in _store.agents) {
                [ac addAction:[UIAlertAction actionWithTitle:ag.name.capitalizedString style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    (void)a; [self->_store setSidebarPrefs:@{@"default_agent": ag.name}]; [tv reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
                }]];
            }
            [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:ac animated:YES completion:nil];
        } else if (ip.section == 1) {
            [self.navigationController pushViewController:[[OCArchivedSessionsVC alloc] initWithStore:_store] animated:YES];
        }
    }
}
@end

// --- Root Settings ---
static NSString *OCConnectionKind(OCServer * _Nullable srv) {
    if (!srv) return @"";
    NSString *h = srv.displayHost.lowercaseString;
    if ([h hasPrefix:@"127."] || [h hasPrefix:@"localhost"] || [h hasPrefix:@"::1"]) return @"Loopback";
    if ([h containsString:@".ts.net"] || [h hasPrefix:@"100."]) return @"Tailscale";
    return srv.isSecure ? @"HTTPS" : @"LAN";
}

@implementation OCSettingsViewController {
    OCStore *_store;
    NSInteger _pingMs;
    NSTimer *_pingTimer;
    NSURLSessionDataTask *_pingTask;
    UITableViewCell *_scopeCell;
    OCConnectionScopeView *_scopeView;
    UILabel *_scopeName;
    UILabel *_scopeSub;
    UILabel *_scopeRight;
}

- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _store = store;
    _pingMs = -1;
    self.title = @"Settings";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIImage *backImg = [UIImage systemImageNamed:@"chevron.left" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]];
    UIBarButtonItem *back = [[UIBarButtonItem alloc] initWithImage:backImg style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    back.tintColor = UIColor.labelColor;
    back.accessibilityLabel = @"Back";
    back.accessibilityIdentifier = @"settings-back";
    self.navigationItem.leftBarButtonItem = back;
    self.navigationController.navigationBar.tintColor = UIColor.labelColor;
    self.tableView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? UIColor.blackColor : UIColor.systemGroupedBackgroundColor;
    }];
    self.view.backgroundColor = self.tableView.backgroundColor;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:OCStoreDidChangeNotification object:_store];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self measurePing];
    [_pingTimer invalidate];
    __weak typeof(self) ws = self;
    _pingTimer = [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES block:^(NSTimer *t) { (void)t; [ws measurePing]; }];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_pingTimer invalidate];
    _pingTimer = nil;
    [_pingTask cancel];
    _pingTask = nil;
}
- (void)dealloc {
    [_pingTimer invalidate];
    [_pingTask cancel];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)measurePing {
    [_pingTask cancel];
    _pingTask = nil;
    OCServer *srv = [_store activeServer];
    if (!srv || srv.url.length == 0) { _pingMs = -1; [self refreshScopeCell]; return; }
    NSURL *u = [NSURL URLWithString:[srv.url stringByAppendingString:@"/api/info"]];
    if (!u) return;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:3.0];
    req.HTTPMethod = @"GET";
    CFTimeInterval t0 = CACurrentMediaTime();
    __weak typeof(self) ws = self;
    _pingTask = [NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        (void)d;
        if (e.code == NSURLErrorCancelled) return;
        NSInteger ms = (!e && [r isKindOfClass:NSHTTPURLResponse.class]) ? MAX(1, (NSInteger)llround((CACurrentMediaTime() - t0) * 1000.0)) : -1;
        dispatch_async(dispatch_get_main_queue(), ^{
            OCSettingsViewController *ss = ws;
            if (!ss || ss->_pingMs == ms) return;
            ss->_pingMs = ms;
            [ss refreshScopeCell];
        });
    }];
    [_pingTask resume];
}
- (void)refreshScopeCell {
    if (!_scopeCell) return;
    OCServer *srv = [_store activeServer];
    BOOL isConn = (_store.connected && _store.sseConnected);
    _scopeView.mode = isConn ? 0 : (_store.connecting || _store.connectionStatus.length > 0 ? 1 : 2);
    _scopeName.text = srv ? srv.name : @"Not connected";
    NSString *st = isConn ? @"Connected" : (_store.connectionStatus.length > 0 ? _store.connectionStatus : @"Offline");
    NSString *kind = OCConnectionKind(srv);
    _scopeSub.text = srv ? [NSString stringWithFormat:@"%@ · %@", srv.displayHost, (kind.length > 0 ? kind : st)] : st;
    _scopeRight.text = (isConn && _pingMs >= 0) ? [NSString stringWithFormat:@"%ld ms", (long)_pingMs] : st;
    _scopeRight.accessibilityLabel = (isConn && _pingMs >= 0) ? [NSString stringWithFormat:@"Connected, %ld ms", (long)_pingMs] : st;
}
- (void)reload {
    [self refreshScopeCell];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 2)] withRowAnimation:UITableViewRowAnimationNone];
}
- (void)tableView:(UITableView *)tv willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv; (void)ip;
    cell.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { (void)tv; return 3; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    (void)tv;
    if (s == 0) return 1;
    if (s == 1) return 6;
    return 2;
}
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    (void)tv;
    (void)s;
    return nil;
}
- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    return ip.section == 0 ? 156.0 : UITableViewAutomaticDimension;
}
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    (void)tv;
    if (s == 2) {
        NSString *ver = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0.3.0";
        NSString *bld = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"3";
        return [NSString stringWithFormat:@"OpenCode for iOS (Blood) · %@ (%@)", ver, bld];
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    (void)tv;
    if (ip.section == 0) {
        if (!_scopeCell) {
            _scopeCell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"scope"];
            _scopeCell.selectionStyle = UITableViewCellSelectionStyleNone;
            _scopeView = [[OCConnectionScopeView alloc] initWithFrame:CGRectZero];
            _scopeView.translatesAutoresizingMaskIntoConstraints = NO;
            [_scopeCell.contentView addSubview:_scopeView];
            _scopeName = [[UILabel alloc] init];
            _scopeName.translatesAutoresizingMaskIntoConstraints = NO;
            _scopeName.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
            _scopeSub = [[UILabel alloc] init];
            _scopeSub.translatesAutoresizingMaskIntoConstraints = NO;
            _scopeSub.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
            _scopeSub.textColor = UIColor.secondaryLabelColor;
            UIImageView *wf = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"waveform.path.ecg" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightMedium]]];
            wf.translatesAutoresizingMaskIntoConstraints = NO;
            wf.tintColor = UIColor.secondaryLabelColor;
            _scopeRight = [[UILabel alloc] init];
            _scopeRight.translatesAutoresizingMaskIntoConstraints = NO;
            _scopeRight.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
            _scopeRight.textColor = UIColor.secondaryLabelColor;
            [_scopeCell.contentView addSubview:_scopeName];
            [_scopeCell.contentView addSubview:_scopeSub];
            [_scopeCell.contentView addSubview:wf];
            [_scopeCell.contentView addSubview:_scopeRight];
            [NSLayoutConstraint activateConstraints:@[
                [_scopeView.topAnchor constraintEqualToAnchor:_scopeCell.contentView.topAnchor constant:8.0],
                [_scopeView.leadingAnchor constraintEqualToAnchor:_scopeCell.contentView.leadingAnchor constant:8.0],
                [_scopeView.trailingAnchor constraintEqualToAnchor:_scopeCell.contentView.trailingAnchor constant:-8.0],
                [_scopeView.heightAnchor constraintEqualToConstant:88.0],
                [_scopeName.topAnchor constraintEqualToAnchor:_scopeView.bottomAnchor constant:12.0],
                [_scopeName.leadingAnchor constraintEqualToAnchor:_scopeCell.contentView.leadingAnchor constant:16.0],
                [_scopeSub.topAnchor constraintEqualToAnchor:_scopeName.bottomAnchor constant:2.0],
                [_scopeSub.leadingAnchor constraintEqualToAnchor:_scopeName.leadingAnchor],
                [_scopeRight.centerYAnchor constraintEqualToAnchor:_scopeName.centerYAnchor],
                [_scopeRight.trailingAnchor constraintEqualToAnchor:_scopeCell.contentView.trailingAnchor constant:-16.0],
                [wf.centerYAnchor constraintEqualToAnchor:_scopeName.centerYAnchor],
                [wf.trailingAnchor constraintEqualToAnchor:_scopeRight.leadingAnchor constant:-5.0],
            ]];
        }
        [self refreshScopeCell];
        return _scopeCell;
    }

    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"row"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"row"];
    c.textLabel.text = nil;
    c.detailTextLabel.text = nil;
    c.imageView.image = nil;
    c.accessoryView = nil;
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (ip.section == 1) {
        if (ip.row == 0) {
            c.textLabel.text = @"Appearance";
            c.detailTextLabel.text = [OCTheme themeWithId:_store.themeId].title;
            c.imageView.image = OCSettingsBadgeIcon(@"paintpalette.fill", UIColor.systemPurpleColor);
        } else if (ip.row == 1) {
            c.textLabel.text = @"Sessions";
            c.imageView.image = OCSettingsBadgeIcon(@"bubble.left.fill", UIColor.systemBlueColor);
        } else if (ip.row == 2) {
            c.textLabel.text = @"Sidebar";
            c.detailTextLabel.text = _store.groupBy.capitalizedString;
            c.imageView.image = OCSettingsBadgeIcon(@"sidebar.left", UIColor.systemIndigoColor);
        } else if (ip.row == 3) {
            c.textLabel.text = @"Models";
            c.detailTextLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)_store.models.count];
            c.imageView.image = OCSettingsBadgeIcon(@"cpu", UIColor.systemTealColor);
        } else if (ip.row == 4) {
            c.textLabel.text = @"Sound & Haptics";
            c.imageView.image = OCSettingsBadgeIcon(@"speaker.wave.2.fill", UIColor.systemPinkColor);
        } else {
            c.textLabel.text = @"Notifications";
            c.detailTextLabel.text = @"iOS Settings";
            c.imageView.image = OCSettingsBadgeIcon(@"bell.badge.fill", UIColor.systemRedColor);
        }
        return c;
    }
    if (ip.row == 0) {
        NSInteger on = (_store.expHideModels ? 1 : 0) + (_store.expSoundEffects ? 1 : 0);
        c.textLabel.text = @"Experimental";
        c.detailTextLabel.text = [NSString stringWithFormat:@"%ld On", (long)on];
        c.imageView.image = OCSettingsBadgeIcon(@"flask.fill", UIColor.systemGrayColor);
    } else {
        c.textLabel.text = @"About";
        c.detailTextLabel.text = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0.3.0";
        c.imageView.image = OCSettingsBadgeIcon(@"info.circle.fill", UIColor.systemGrayColor);
    }
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) {
        OCServer *srv = [_store activeServer];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:(srv ? srv.name : @"Server") message:srv.displayHost preferredStyle:UIAlertControllerStyleActionSheet];
        if (srv) {
            [ac addAction:[UIAlertAction actionWithTitle:@"Edit Server" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                (void)a;
                UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:
                    [[OCServerFormViewController alloc] initWithStore:self->_store editingServer:srv]];
                nav.navigationBar.tintColor = UIColor.labelColor;
                [self presentViewController:nav animated:YES completion:nil];
            }]];
        }
        [ac addAction:[UIAlertAction actionWithTitle:@"Retry Connection" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { (void)a; [self->_store reconnect]; }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Manage Servers…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            (void)a; [self dismissViewControllerAnimated:YES completion:^{ [self->_store disconnectServer]; }];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    if (ip.section == 1) {
        if (ip.row == 0) [self.navigationController pushViewController:[[OCAppearanceSettingsVC alloc] initWithStore:_store] animated:YES];
        else if (ip.row == 1) [self.navigationController pushViewController:[[OCTogglePageVC alloc] initWithStore:_store page:@"sessions" title:@"Sessions"] animated:YES];
        else if (ip.row == 2) [self.navigationController pushViewController:[[OCTogglePageVC alloc] initWithStore:_store page:@"sidebar" title:@"Sidebar"] animated:YES];
        else if (ip.row == 3) [self.navigationController pushViewController:[[OCModelVisibilityVC alloc] initWithStore:_store] animated:YES];
        else if (ip.row == 4) [self.navigationController pushViewController:[[OCTogglePageVC alloc] initWithStore:_store page:@"sounds" title:@"Sound & Haptics"] animated:YES];
        else {
            NSURL *u = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
            if (u) [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
        }
        return;
    }
    if (ip.row == 0) {
        [self.navigationController pushViewController:[[OCTogglePageVC alloc] initWithStore:_store page:@"exp" title:@"Experimental"] animated:YES];
    } else {
        OCServer *srv = [_store activeServer];
        NSString *info = [NSString stringWithFormat:@"OpenCode iOS (Blood)\nServer: %@ (%@)\nSessions: %lu · Models: %lu · Agents: %lu\nCore: Blood 0.0.19 staticlib (ios-arm64)",
            srv.name ?: @"None", srv.version ?: @"unknown", (unsigned long)_store.sessions.count, (unsigned long)_store.models.count, (unsigned long)_store.agents.count];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"About OpenCode" message:info preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"Copy Diagnostics" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            (void)a; UIPasteboard.generalPasteboard.string = info;
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}
@end