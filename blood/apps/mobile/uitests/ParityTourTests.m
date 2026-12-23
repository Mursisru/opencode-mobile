#import <XCTest/XCTest.h>

@interface ParityTourTests : XCTestCase
@end

@implementation ParityTourTests

- (void)snap:(NSString *)dir name:(NSString *)name {
    if (!dir.length) return;
    XCUIScreenshot *shot = XCUIScreen.mainScreen.screenshot;
    NSString *path = [dir stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    [shot.PNGRepresentation writeToFile:path atomically:YES];
}

- (void)act:(NSString *)port json:(NSString *)json {
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%@/lab/act", port]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [json dataUsingEncoding:NSUTF8StringEncoding];
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        (void)d; (void)r; (void)e;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
}

- (void)tapEl:(XCUIElement *)el fallback:(XCUIApplication *)app x:(CGFloat)fx y:(CGFloat)fy {
    if ([el waitForExistenceWithTimeout:5]) {
        if (el.isHittable) [el tap];
        else [[el coordinateWithNormalizedOffset:CGVectorMake(0.5, 0.5)] tap];
    } else {
        [[app coordinateWithNormalizedOffset:CGVectorMake(fx, fy)] tap];
    }
}

- (void)driveApp:(BOOL)isBlood gPort:(NSString *)gPort pPort:(NSString *)pPort outDir:(NSString *)outDir {
    NSString *bundleId = isBlood ? @"ai.opencode.blood" : @"ai.opencode.mobilecode";
    XCUIApplication *app = [[XCUIApplication alloc] initWithBundleIdentifier:bundleId];

    [self act:gPort json:@"{\"action\":\"reset\"}"];
    [self act:gPort json:@"{\"action\":\"tour-start\",\"sessionID\":\"ses_gauntlet_09\"}"];
    [self act:gPort json:@"{\"action\":\"tour-finish\",\"sessionID\":\"ses_gauntlet_09\"}"];

    [app terminate];
    if (isBlood) {
        NSString *link = [NSString stringWithFormat:@"opencode-ios://pair?code=v&url=http://127.0.0.1:%@&name=Mac%%20Studio", pPort];
        app.launchArguments = @[@"-resetState", @"-dark", @"-pairLink", link];
        app.launchEnvironment = @{};
    } else {
        app.launchArguments = @[@"-lab-interface-style", @"dark"];
        app.launchEnvironment = @{
            @"OPENCODE_PASSWORD": @"",
            @"OPENCODE_LAB_SERVER_URL": [NSString stringWithFormat:@"http://127.0.0.1:%@", gPort],
            @"OPENCODE_LAB_SERVER_NAME": @"Mac Studio",
        };
    }
    [app launch];
    [NSThread sleepForTimeInterval:4.0];

    XCUIElement *menu = isBlood ? app.buttons[@"open-sessions"].firstMatch : app.buttons[@"Open sessions"].firstMatch;
    [self tapEl:menu fallback:app x:0.085 y:0.105];
    [NSThread sleepForTimeInterval:1.5];

    XCUIElement *target = isBlood
        ? app.cells[@"drawer-row-ses_gauntlet_09"].firstMatch
        : app.buttons[@"drawer-session-row-ses_gauntlet_09"].firstMatch;
    if (![target waitForExistenceWithTimeout:6]) {
        target = app.staticTexts[@"Polish the native feature tour"].firstMatch;
    }
    [self tapEl:target fallback:app x:0.35 y:0.28];
    [NSThread sleepForTimeInterval:2.5];

    // 01: Chat (ses_gauntlet_09)
    [self snap:outDir name:@"01-chat"];

    // 02: Permission dock
    [self act:gPort json:@"{\"action\":\"ask\",\"sessionID\":\"ses_gauntlet_09\"}"];
    [NSThread sleepForTimeInterval:2.0];
    [self snap:outDir name:@"02-permission"];

    XCUIElement *allowOnce = app.buttons[@"Allow Once"].firstMatch;
    if ([allowOnce waitForExistenceWithTimeout:3]) {
        [self tapEl:allowOnce fallback:app x:0.28 y:0.86];
        [NSThread sleepForTimeInterval:1.2];
    }

    // 03: Question dock
    [self act:gPort json:@"{\"action\":\"question\",\"sessionID\":\"ses_gauntlet_09\"}"];
    [NSThread sleepForTimeInterval:2.0];
    [self snap:outDir name:@"03-question"];

    XCUIElement *dismiss = isBlood ? app.buttons[@"Dismiss question"].firstMatch : app.buttons[@"Close"].firstMatch;
    if ([dismiss waitForExistenceWithTimeout:2]) {
        [dismiss tap];
        [NSThread sleepForTimeInterval:1.0];
    } else {
        XCUIElement *opt = app.buttons[@"Session drawer"].firstMatch;
        if (opt.exists) { [opt tap]; [NSThread sleepForTimeInterval:1.0]; }
    }

    // 04: Drawer
    [self tapEl:menu fallback:app x:0.085 y:0.105];
    [NSThread sleepForTimeInterval:1.2];
    [self snap:outDir name:@"04-drawer"];

    // 05: Settings
    XCUIElement *settings = app.buttons[@"Settings"].firstMatch;
    [self tapEl:settings fallback:app x:0.65 y:0.93];
    [NSThread sleepForTimeInterval:1.2];
    [self snap:outDir name:@"05-settings"];

    XCUIElement *back = isBlood ? app.buttons[@"settings-back"].firstMatch : [app.navigationBars.buttons elementBoundByIndex:0];
    [self tapEl:back fallback:app x:0.09 y:0.095];
    [NSThread sleepForTimeInterval:1.0];

    // 06: New Session
    XCUIElement *newSess = isBlood ? app.buttons[@"drawer-new-session"].firstMatch : app.buttons[@"New Session"].firstMatch;
    [self tapEl:newSess fallback:app x:0.25 y:0.93];
    [NSThread sleepForTimeInterval:1.5];
    [self snap:outDir name:@"06-new-session"];

    // 07: Picker
    XCUIElement *modelBtn = isBlood ? app.buttons[@"composer-model"].firstMatch : app.buttons[@"gauntlet-model"].firstMatch;
    if (!modelBtn.exists && !isBlood) modelBtn = app.buttons[@"model"].firstMatch;
    if (!modelBtn.exists && !isBlood) modelBtn = app.buttons[@"Model"].firstMatch;
    if ([modelBtn waitForExistenceWithTimeout:2]) {
        [modelBtn tap];
        [NSThread sleepForTimeInterval:1.2];
        [self snap:outDir name:@"07-picker"];
    }

    [app terminate];
}

- (void)testParityTour {
    NSDictionary<NSString *, NSString *> *env = NSProcessInfo.processInfo.environment;
    if (![env[@"PARITY_TOUR"] isEqualToString:@"1"]) {
        XCTSkip(@"Set PARITY_TOUR=1 (via scripts/parity-tour.sh)");
    }
    self.continueAfterFailure = YES;
    NSString *gPort = env[@"GAUNTLET_PORT"] ?: @"4131";
    NSString *pPort = env[@"PROXY_PORT"] ?: @"4132";
    NSString *base = env[@"PARITY_OUT"] ?: @"/tmp/parity-tour";
    NSString *which = env[@"PARITY_WHICH"] ?: @"both";
    if ([which isEqualToString:@"real"] || [which isEqualToString:@"both"]) {
        [self driveApp:NO gPort:gPort pPort:pPort outDir:[base stringByAppendingPathComponent:@"real"]];
    }
    if ([which isEqualToString:@"blood"] || [which isEqualToString:@"both"]) {
        [self driveApp:YES gPort:gPort pPort:pPort outDir:[base stringByAppendingPathComponent:@"blood"]];
    }
}
@end