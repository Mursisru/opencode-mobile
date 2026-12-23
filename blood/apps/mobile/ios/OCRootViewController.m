#import "OCRootViewController.h"
#import "OCConnectionViewController.h"
#import "OCDrawerContainerViewController.h"
#import "OCStore.h"
#import "OCTheme.h"

@implementation OCRootViewController {
    OCStore *_store;
    UIViewController *_current;
    BOOL _showingHome;
}

- (instancetype)initWithStore:(OCStore *)store {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _store = store;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sync) name:OCStoreDidChangeNotification object:_store];
    [self sync];
}

- (void)sync {
    self.overrideUserInterfaceStyle = [_store userInterfaceStyle];
    self.view.window.overrideUserInterfaceStyle = [_store userInterfaceStyle];
    self.view.window.tintColor = OCTheme.current.accent;

    BOOL wantHome = _store.activeServerId.length > 0;
    if (_current && wantHome == _showingHome) {
        if (!wantHome && [_current isKindOfClass:OCConnectionViewController.class]) {
            [(OCConnectionViewController *)_current reloadFromStore];
        }
        return;
    }
    _showingHome = wantHome;
    UIViewController *next = wantHome
        ? [[OCDrawerContainerViewController alloc] initWithStore:_store]
        : [[OCConnectionViewController alloc] initWithStore:_store];
    if (wantHome && [NSProcessInfo.processInfo.arguments containsObject:@"-openDrawer"]) {
        OCDrawerContainerViewController *dc = (OCDrawerContainerViewController *)next;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [dc setDrawerOpen:YES animated:NO];
        });
    }

    UIViewController *old = _current;
    _current = next;
    [self addChildViewController:next];
    next.view.frame = self.view.bounds;
    next.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:next.view];
    [next didMoveToParentViewController:self];

    if (old) {
        next.view.alpha = 0.0;
        [UIView animateWithDuration:0.22 animations:^{
            next.view.alpha = 1.0;
        } completion:^(BOOL finished) {
            (void)finished;
            [old willMoveToParentViewController:nil];
            [old.view removeFromSuperview];
            [old removeFromParentViewController];
        }];
    }
}
@end