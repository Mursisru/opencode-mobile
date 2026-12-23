#import <UIKit/UIKit.h>
#import "OCRootViewController.h"
#import "OCStore.h"

@interface OpenCodeScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic) UIWindow *window;
@property(nonatomic) OCStore *store;
@end

@implementation OpenCodeScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    (void)session;
    _window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *url = [docs URLByAppendingPathComponent:@"opencode-ios-state-v3.json"];

    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    if ([args containsObject:@"-resetState"]) {
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    }

    _store = [[OCStore alloc] initWithSnapshotURL:url];
    if ([args containsObject:@"-dark"]) [_store setAppearance:OCAppearanceDark];
    if ([args containsObject:@"-light"]) [_store setAppearance:OCAppearanceLight];

    OCRootViewController *root = [[OCRootViewController alloc] initWithStore:_store];
    _window.tintColor = UIColor.labelColor;
    _window.overrideUserInterfaceStyle = [_store userInterfaceStyle];
    _window.rootViewController = root;
    [_window makeKeyAndVisible];

    NSUInteger pIdx = [args indexOfObject:@"-pairLink"];
    if (pIdx != NSNotFound && pIdx + 1 < args.count) {
        [_store redeemPairingString:args[pIdx + 1]];
    }
    for (UIOpenURLContext *ctx in options.URLContexts) {
        [self handleURL:ctx.URL];
    }
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts {
    (void)scene;
    for (UIOpenURLContext *ctx in URLContexts) {
        [self handleURL:ctx.URL];
    }
}

- (void)handleURL:(NSURL *)url {
    if (!url.absoluteString.length) return;
    [_store redeemPairingString:url.absoluteString];
}
@end

@interface OpenCodeAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation OpenCodeAppDelegate
- (UISceneConfiguration *)application:(UIApplication *)app configurationForConnectingSceneSession:(UISceneSession *)session
                              options:(UISceneConnectionOptions *)options {
    (void)app; (void)options;
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:nil sessionRole:session.role];
    config.delegateClass = OpenCodeScene.class;
    return config;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(OpenCodeAppDelegate.class));
    }
}