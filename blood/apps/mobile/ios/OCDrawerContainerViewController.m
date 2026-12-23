#import "OCDrawerContainerViewController.h"
#import "OCDrawerViewController.h"
#import "OCSettingsViewController.h"
#import "OCSessionViewController.h"
#import "OCStore.h"
#import "OCTheme.h"

static CGFloat OCDisplayCornerRadius(CGSize size) {
    CGFloat h = MAX(size.width, size.height);
    if (h >= 870.0) return 62.0; // iPhone 16/17/18 Pro, Pro Max
    if (h >= 840.0) return 55.0; // iPhone 15/16/17 standard
    return 39.0;
}

@interface OCDrawerContainerViewController () <OCSessionViewControllerDelegate, OCDrawerViewControllerDelegate, UIGestureRecognizerDelegate>
@end

@implementation OCDrawerContainerViewController {
    OCStore *_store;
    OCDrawerViewController *_drawerVC;
    OCSessionViewController *_sessionVC;
    UIView *_drawerDim;
    UIView *_cardContainer;
    UIView *_cardScrim;
    CGFloat _progress;
    CGFloat _panStartProgress;
    BOOL _isOpen;
    CGSize _lastLaidOutSize;
    UIImpactFeedbackGenerator *_haptic;
}

- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _store = store;
    _haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
    return self;
}

- (CGFloat)drawerWidth {
    return MIN(self.view.bounds.size.width * 0.74, 300.0);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    _drawerVC = [[OCDrawerViewController alloc] initWithStore:_store];
    _drawerVC.delegate = self;
    [self addChildViewController:_drawerVC];
    [self.view addSubview:_drawerVC.view];
    [_drawerVC didMoveToParentViewController:self];

    _drawerDim = [[UIView alloc] init];
    _drawerDim.backgroundColor = UIColor.blackColor;
    _drawerDim.userInteractionEnabled = NO;
    [self.view addSubview:_drawerDim];

    _cardContainer = [[UIView alloc] init];
    _cardContainer.layer.cornerCurve = kCACornerCurveContinuous;
    _cardContainer.clipsToBounds = YES;
    [self.view addSubview:_cardContainer];

    _sessionVC = [[OCSessionViewController alloc] initWithStore:_store];
    _sessionVC.delegate = self;
    [self addChildViewController:_sessionVC];
    [_cardContainer addSubview:_sessionVC.view];
    [_sessionVC didMoveToParentViewController:self];

    _cardScrim = [[UIView alloc] init];
    _cardScrim.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithWhite:0.24 alpha:0.55];
        }
        return [UIColor colorWithWhite:0.0 alpha:0.30];
    }];
    _cardScrim.alpha = 0.0;
    _cardScrim.userInteractionEnabled = NO;
    [_cardScrim addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapScrim)]];
    [_cardContainer addSubview:_cardScrim];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.delegate = self;
    [self.view addGestureRecognizer:pan];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(storeDidChange) name:OCStoreDidChangeNotification object:_store];
    [self applyAppearance];
    [self applyProgress:0.0 settled:YES];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    // Pass the window's unscaled bottom safe area to the drawer (never keyboard's, OC-528).
    CGFloat winBottom = self.view.window.safeAreaInsets.bottom;
    if (winBottom <= 0) winBottom = self.view.safeAreaInsets.bottom;
    [_drawerVC setWindowBottomInset:winBottom];
    // Never reset transforms during animations or store updates — only on actual bounds size change!
    if (CGSizeEqualToSize(_lastLaidOutSize, b.size)) return;
    _lastLaidOutSize = b.size;
    CGFloat dw = [self drawerWidth];
    _drawerVC.view.transform = CGAffineTransformIdentity;
    _drawerVC.view.frame = CGRectMake(0, 0, dw, b.size.height);
    _drawerDim.frame = _drawerVC.view.frame;

    _cardContainer.transform = CGAffineTransformIdentity;
    _cardContainer.frame = b;
    _sessionVC.view.frame = _cardContainer.bounds;
    _cardScrim.frame = _cardContainer.bounds;
    [self applyProgress:_progress settled:YES];
}

- (void)applyProgress:(CGFloat)p settled:(BOOL)settled {
    p = MAX(0.0, MIN(1.0, p));
    _progress = p;
    CGFloat dw = [self drawerWidth];
    _cardContainer.transform = CGAffineTransformMakeTranslation(dw * p, 0.0);
    _cardContainer.layer.cornerRadius = (p <= 0.001 && settled) ? 0.0 : OCDisplayCornerRadius(self.view.bounds.size);

    CGFloat scale = 0.96 + 0.04 * p;
    _drawerVC.view.transform = CGAffineTransformMakeScale(scale, scale);
    CGFloat dimMax = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) ? 0.70 : 0.60;
    _drawerDim.alpha = dimMax * pow(1.0 - p, 1.3);

    _cardScrim.alpha = p;
    _cardScrim.userInteractionEnabled = p > 0.05;
    _drawerVC.view.userInteractionEnabled = p > 0.5;
}

- (void)setDrawerOpen:(BOOL)open animated:(BOOL)animated {
    _isOpen = open;
    CGFloat target = open ? 1.0 : 0.0;
    if (!animated) {
        [self applyProgress:target settled:YES];
        [_drawerVC setDrawerPresented:open];
        return;
    }
    if (!open && _progress > 0.0) {
        _cardContainer.layer.cornerRadius = OCDisplayCornerRadius(self.view.bounds.size);
    }
    UIViewPropertyAnimator *anim = [[UIViewPropertyAnimator alloc] initWithDuration:0.32 dampingRatio:1.0 animations:^{
        [self applyProgress:target settled:NO];
    }];
    [anim addCompletion:^(UIViewAnimatingPosition pos) {
        (void)pos;
        if (target <= 0.001) self->_cardContainer.layer.cornerRadius = 0.0;
        [self->_drawerVC setDrawerPresented:open];
    }];
    [anim startAnimation];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    CGFloat dw = MAX(1.0, [self drawerWidth]);
    CGPoint tx = [pan translationInView:self.view];
    CGPoint vel = [pan velocityInView:self.view];
    if (pan.state == UIGestureRecognizerStateBegan) {
        _panStartProgress = _progress;
        [_haptic prepare];
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        [self applyProgress:_panStartProgress + tx.x / dw settled:NO];
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        BOOL open = _isOpen;
        if (vel.x > 360.0) open = YES;
        else if (vel.x < -360.0) open = NO;
        else open = _progress > 0.42;
        if (open != _isOpen) [_haptic impactOccurredWithIntensity:0.55];
        [self setDrawerOpen:open animated:YES];
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
    if (![gr isKindOfClass:UIPanGestureRecognizer.class]) return YES;
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gr;
    CGPoint v = [pan velocityInView:self.view];
    if (fabs(v.x) <= fabs(v.y) * 1.15) return NO;
    if (!_isOpen && v.x < 0) return NO;
    return YES;
}

- (void)tapScrim { [self setDrawerOpen:NO animated:YES]; }

- (void)applyAppearance {
    self.view.window.overrideUserInterfaceStyle = [_store userInterfaceStyle];
    self.overrideUserInterfaceStyle = [_store userInterfaceStyle];
    self.view.backgroundColor = OCTheme.current.canvasWeak;
    self.view.window.tintColor = OCTheme.current.accent;
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)storeDidChange {
    [self applyAppearance];
    [_sessionVC reloadFromStore];
    [_drawerVC reloadFromStore];
}

- (void)sessionViewControllerDidTapMenu:(UIViewController *)vc {
    (void)vc;
    [_haptic impactOccurredWithIntensity:0.5];
    [self setDrawerOpen:YES animated:YES];
}

- (void)sessionViewControllerDidRequestSettings:(UIViewController *)vc {
    (void)vc;
    OCSettingsViewController *sheet = [[OCSettingsViewController alloc] initWithStore:_store];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
    nav.overrideUserInterfaceStyle = [_store userInterfaceStyle];
    nav.navigationBar.tintColor = UIColor.labelColor;
    nav.view.tintColor = OCTheme.current.accent;
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)drawerViewControllerDidSelectSession:(UIViewController *)vc {
    (void)vc;
    [self setDrawerOpen:NO animated:YES];
}

- (void)drawerViewControllerDidRequestSettings:(UIViewController *)vc {
    [self sessionViewControllerDidRequestSettings:vc];
}
@end