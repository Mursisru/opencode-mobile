#import "OCServerFormViewController.h"
#import "OCKeychain.h"
#import "OCStore.h"

@implementation OCServerFormViewController {
    OCStore *_store;
    OCServer *_editing;
    UITextField *_nameField;
    UITextField *_urlField;
    UITextField *_userField;
    UITextField *_passField;
    UIButton *_revealBtn;
}

- (instancetype)initWithStore:(OCStore *)store editingServer:(nullable OCServer *)server {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _store = store;
    _editing = server;
    self.title = server ? @"Edit Server" : @"New Server";
    return self;
}

- (UIView *)labeledField:(NSString *)title field:(UITextField *)field {
    UIStackView *v = [[UIStackView alloc] init];
    v.axis = UILayoutConstraintAxisVertical;
    v.spacing = 6.0;
    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    lbl.textColor = UIColor.secondaryLabelColor;
    [v addArrangedSubview:lbl];

    UIView *box = [[UIView alloc] init];
    box.backgroundColor = UIColor.secondarySystemBackgroundColor;
    box.layer.cornerRadius = 12.0;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    field.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:field];
    [NSLayoutConstraint activateConstraints:@[
        [field.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14.0],
        [field.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14.0],
        [field.topAnchor constraintEqualToAnchor:box.topAnchor constant:12.0],
        [field.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-12.0],
    ]];
    [v addArrangedSubview:box];
    return v;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    UIBarButtonItem *cancel = [[UIBarButtonItem alloc] initWithTitle:@"Cancel" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    cancel.tintColor = UIColor.labelColor;
    self.navigationItem.leftBarButtonItem = cancel;
    self.navigationController.navigationBar.tintColor = UIColor.labelColor;

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 18.0;
    [scroll addSubview:stack];

    _nameField = [[UITextField alloc] init];
    _nameField.placeholder = @"Mac Studio (optional)";
    _nameField.text = _editing.name;
    _nameField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _nameField.autocapitalizationType = UITextAutocapitalizationTypeWords;

    _urlField = [[UITextField alloc] init];
    _urlField.placeholder = @"http://192.168.1.20:4096";
    _urlField.text = _editing.url;
    _urlField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _urlField.keyboardType = UIKeyboardTypeURL;
    _urlField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _urlField.autocorrectionType = UITextAutocorrectionTypeNo;

    _userField = [[UITextField alloc] init];
    _userField.placeholder = @"opencode";
    _userField.text = _editing ? _editing.username : @"opencode";
    _userField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _userField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _userField.autocorrectionType = UITextAutocorrectionTypeNo;

    _passField = [[UITextField alloc] init];
    _passField.placeholder = @"Password or pairing token";
    _passField.text = _editing ? [OCKeychain passwordForServer:_editing.serverId] : @"";
    _passField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _passField.secureTextEntry = YES;
    _passField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _passField.autocorrectionType = UITextAutocorrectionTypeNo;

    _revealBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_revealBtn setImage:[UIImage systemImageNamed:@"eye"] forState:UIControlStateNormal];
    _revealBtn.tintColor = UIColor.secondaryLabelColor;
    _revealBtn.frame = CGRectMake(0, 0, 32, 32);
    [_revealBtn addTarget:self action:@selector(toggleReveal) forControlEvents:UIControlEventTouchUpInside];
    _passField.rightView = _revealBtn;
    _passField.rightViewMode = UITextFieldViewModeAlways;

    [stack addArrangedSubview:[self labeledField:@"NAME" field:_nameField]];
    [stack addArrangedSubview:[self labeledField:@"SERVER ADDRESS" field:_urlField]];
    [stack addArrangedSubview:[self labeledField:@"USERNAME" field:_userField]];
    [stack addArrangedSubview:[self labeledField:@"PASSWORD" field:_passField]];

    UIButton *connectBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
    cfg.title = @"Connect";
    cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    cfg.baseBackgroundColor = UIColor.labelColor;
    cfg.baseForegroundColor = UIColor.systemBackgroundColor;
    cfg.buttonSize = UIButtonConfigurationSizeLarge;
    cfg.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *d = [a mutableCopy];
        d[NSFontAttributeName] = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
        return d;
    };
    connectBtn.configuration = cfg;
    [connectBtn addTarget:self action:@selector(connect) forControlEvents:UIControlEventTouchUpInside];
    [stack setCustomSpacing:26.0 afterView:stack.arrangedSubviews.lastObject];
    [stack addArrangedSubview:connectBtn];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20.0],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24.0],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:20.0],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-20.0],
        [connectBtn.heightAnchor constraintEqualToConstant:52.0],
    ]];
}

- (void)toggleReveal {
    _passField.secureTextEntry = !_passField.secureTextEntry;
    [_revealBtn setImage:[UIImage systemImageNamed:(_passField.secureTextEntry ? @"eye" : @"eye.slash")] forState:UIControlStateNormal];
}

- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)connect {
    NSString *url = [_urlField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (url.length == 0) {
        [_urlField becomeFirstResponder];
        return;
    }
    [_store saveAndConnectServerId:_editing.serverId
                              name:(_nameField.text ?: @"")
                               url:url
                          username:(_userField.text ?: @"opencode")
                          password:(_passField.text ?: @"")];
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end