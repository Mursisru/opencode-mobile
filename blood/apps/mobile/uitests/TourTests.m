#import <XCTest/XCTest.h>

@interface TourTests : XCTestCase
@property(nonatomic) XCUIApplication *app;
@property(nonatomic, copy) NSString *baseURL;
@property(nonatomic, copy) NSString *shotDir;
@end

@implementation TourTests

- (void)setUp {
    [super setUp];
    self.continueAfterFailure = NO;
    NSDictionary<NSString *, NSString *> *env = NSProcessInfo.processInfo.environment;
    NSString *port = env[@"TOUR_PORT"] ?: @"49995";
    self.baseURL = [NSString stringWithFormat:@"http://127.0.0.1:%@", port];
    self.shotDir = env[@"TOUR_SHOT_DIR"] ?: @"";
    self.app = [[XCUIApplication alloc] init];
}

- (void)tearDown {
    if (self.testRun.failureCount > 0) [self snap:@"99-failure"];
    [super tearDown];
}

- (void)beat:(NSTimeInterval)sec {
    [NSThread sleepForTimeInterval:sec];
}

- (void)snap:(NSString *)name {
    XCUIScreenshot *shot = XCUIScreen.mainScreen.screenshot;
    XCTAttachment *att = [XCTAttachment attachmentWithScreenshot:shot];
    att.name = name;
    att.lifetime = XCTAttachmentLifetimeKeepAlways;
    [self addAttachment:att];
    if (self.shotDir.length > 0) {
        NSString *path = [self.shotDir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.png", name]];
        [shot.PNGRepresentation writeToFile:path atomically:YES];
    }
}

- (void)fixturePost:(NSString *)path {
    NSURL *url = [NSURL URLWithString:[self.baseURL stringByAppendingString:path]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSError *reqErr = nil;
    __block NSInteger status = 0;
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        (void)d;
        reqErr = e;
        if ([r isKindOfClass:NSHTTPURLResponse.class]) status = ((NSHTTPURLResponse *)r).statusCode;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
    XCTAssertNil(reqErr, @"Fixture POST %@ failed: %@", path, reqErr);
    XCTAssertTrue(status >= 200 && status < 300, @"Fixture POST %@ HTTP %ld", path, (long)status);
}

- (BOOL)waitFor:(XCUIElement *)el timeout:(NSTimeInterval)t {
    return [el waitForExistenceWithTimeout:t];
}

- (XCUIElement *)anyTextContaining:(NSString *)sub {
    NSPredicate *pred = [NSPredicate predicateWithFormat:@"label CONTAINS[c] %@ OR (value != nil AND value CONTAINS[c] %@)", sub, sub];
    return [[self.app descendantsMatchingType:XCUIElementTypeAny] matchingPredicate:pred].firstMatch;
}

- (BOOL)waitGone:(XCUIElement *)el timeout:(NSTimeInterval)t {
    NSPredicate *pred = [NSPredicate predicateWithFormat:@"exists == NO || hittable == NO"];
    XCTNSPredicateExpectation *exp = [[XCTNSPredicateExpectation alloc] initWithPredicate:pred object:el];
    return [XCTWaiter waitForExpectations:@[exp] timeout:t] == XCTWaiterResultCompleted;
}

- (void)tapSafe:(XCUIElement *)el name:(NSString *)name {
    XCTAssertTrue([self waitFor:el timeout:8], @"Missing element: %@", name);
    if (el.isHittable) {
        [el tap];
    } else {
        [[el coordinateWithNormalizedOffset:CGVectorMake(0.5, 0.5)] tap];
    }
}

- (void)testFullFeatureTour {
    NSDictionary<NSString *, NSString *> *env = NSProcessInfo.processInfo.environment;
    if (![env[@"TOUR"] isEqualToString:@"1"]) {
        XCTSkip(@"Set TOUR=1 (via scripts/tour.sh) to run the live-fixture feature tour.");
    }
    BOOL isLight = [env[@"TOUR_LIGHT"] isEqualToString:@"1"];
    NSString *modeFlag = isLight ? @"-light" : @"-dark";

    [self fixturePost:@"/__tour/reset"];

    // -----------------------------------------------------------------
    // 1. Onboarding (Resonance needle field + Desktop/CLI + Manual form)
    // -----------------------------------------------------------------
    self.app.launchArguments = @[@"-resetState", modeFlag];
    [self.app launch];

    XCTAssertTrue([self waitFor:self.app.staticTexts[@"Pair with your computer"] timeout:10], @"Onboarding title missing");
    XCTAssertTrue(self.app.buttons[@"onboarding-scan"].exists, @"Scan Code missing");
    XCTAssertTrue(self.app.buttons[@"onboarding-manual"].exists, @"Add Server Manually missing");
    XCTAssertTrue(self.app.buttons[@"onboarding-paste"].exists, @"Paste Link missing");

    // Drag across the Resonance needle field to verify touch ripples/combing don't crash
    XCUICoordinate *p1 = [self.app coordinateWithNormalizedOffset:CGVectorMake(0.28, 0.30)];
    XCUICoordinate *p2 = [self.app coordinateWithNormalizedOffset:CGVectorMake(0.72, 0.34)];
    [p1 pressForDuration:0.05 thenDragToCoordinate:p2];
    [self beat:0.5];
    [self snap:@"01-onboarding-desktop"];

    // Toggle Desktop -> CLI and verify copyable command
    XCUIElement *cliSeg = self.app.segmentedControls[@"onboarding-mode"].buttons[@"CLI"];
    [self tapSafe:cliSeg name:@"CLI segment"];
    XCUIElement *copyBtn = self.app.buttons[@"onboarding-copy-cli"];
    XCTAssertTrue([self waitFor:copyBtn timeout:5], @"CLI copy button missing");
    [self tapSafe:copyBtn name:@"Copy CLI command"];
    [self beat:0.4];
    [self snap:@"02-onboarding-cli"];

    // Toggle back to Desktop
    [self tapSafe:self.app.segmentedControls[@"onboarding-mode"].buttons[@"Desktop"] name:@"Desktop segment"];

    // Open Add Server Manually sheet, verify fields, cancel
    [self tapSafe:self.app.buttons[@"onboarding-manual"] name:@"Add Server Manually"];
    XCTAssertTrue([self waitFor:self.app.navigationBars[@"New Server"] timeout:5], @"New Server sheet missing");
    [self beat:0.3];
    [self snap:@"03-manual-server"];
    [self tapSafe:self.app.navigationBars[@"New Server"].buttons[@"Cancel"] name:@"Cancel New Server"];

    // -----------------------------------------------------------------
    // 2. Pair via deep link & verify live SSE-connected transcript
    // -----------------------------------------------------------------
    [self.app terminate];
    NSString *pairLink = [NSString stringWithFormat:@"opencode-ios://pair?code=v&url=%@&name=Mac%%20Studio", self.baseURL];
    self.app.launchArguments = @[@"-resetState", modeFlag, @"-pairLink", pairLink];
    [self.app launch];

    XCUIElement *openDrawerBtn = self.app.buttons[@"open-sessions"];
    XCTAssertTrue([self waitFor:openDrawerBtn timeout:10], @"Home transcript did not load after pairing");
    XCUIElement *userMsg = [self anyTextContaining:@"Check #8085 status"];
    XCTAssertTrue([self waitFor:userMsg timeout:10], @"Initial user message missing");
    [self beat:1.0];
    [self snap:@"04-chat-collapsed"];

    // -----------------------------------------------------------------
    // 3. Expand & collapse tool group
    // -----------------------------------------------------------------
    XCUIElement *toolHeader = self.app.buttons[@"tool-group-header"].firstMatch;
    if ([self waitFor:toolHeader timeout:5]) {
        [self tapSafe:toolHeader name:@"Tool group header"];
        [self beat:0.6];
        [self snap:@"05-tools-expanded"];
        [self tapSafe:self.app.buttons[@"tool-group-header"].firstMatch name:@"Collapse tool group"];
        [self beat:0.4];
    }

    // -----------------------------------------------------------------
    // 4. Stop running session, then test Permission Dock & Form Dock
    // -----------------------------------------------------------------
    XCUIElement *sendBtn = self.app.buttons[@"composer-send"];
    if ([sendBtn.label isEqualToString:@"Stop generating"]) {
        [self tapSafe:sendBtn name:@"Stop generating"];
        [self beat:0.8];
    }

    [self fixturePost:@"/__tour/ask"];
    XCUIElement *allowBtn = self.app.buttons[@"Allow Once"];
    XCTAssertTrue([self waitFor:allowBtn timeout:8], @"Permission dock Allow Once did not appear");
    XCTAssertTrue(self.app.buttons[@"Always Allow"].exists, @"Permission dock Always Allow missing");
    XCTAssertTrue(self.app.buttons[@"Deny"].exists, @"Permission dock Deny missing");
    XCTAssertTrue(self.app.textFields[@"request-reason"].exists, @"Permission dock reason field missing");
    XCTAssertFalse(self.app.textViews[@"composer-input"].isHittable, @"Composer must be replaced by permission dock");
    [self beat:0.4];
    [self snap:@"06-permission-dock"];
    [self tapSafe:allowBtn name:@"Allow Once"];
    [self beat:0.7];

    [self fixturePost:@"/__tour/question"];
    XCUIElement *optBtn = self.app.buttons[@"Session drawer"];
    XCTAssertTrue([self waitFor:optBtn timeout:8], @"Form dock option did not appear");
    XCTAssertTrue(self.app.textFields[@"form-custom-input"].exists, @"Form dock custom answer field missing");
    XCTAssertFalse(self.app.textViews[@"composer-input"].isHittable, @"Composer must be replaced by form dock");
    [self beat:0.4];
    [self snap:@"07-form-dock"];
    [self tapSafe:optBtn name:@"Form option"];
    [self beat:0.7];

    // -----------------------------------------------------------------
    // 5. Expanded composer: send message & verify live streamed SSE reply
    // -----------------------------------------------------------------
    XCUIElement *input = self.app.textViews[@"composer-input"];
    [self tapSafe:input name:@"Composer input"];
    [self beat:0.5];
    [input typeText:@"Show me the send flow"];
    [self beat:0.4];
    [self snap:@"08-composer-expanded"];
    [self tapSafe:self.app.buttons[@"composer-send"] name:@"Send message"];

    XCUIElement *replyText = [self anyTextContaining:@"Streamed live over SSE"];
    XCTAssertTrue([self waitFor:replyText timeout:10], @"Streamed SSE reply did not appear");
    [self beat:0.6];
    [self snap:@"09-streamed-reply"];

    // -----------------------------------------------------------------
    // 6. OnePicker model sheet: open, search, switch model
    // -----------------------------------------------------------------
    if (!self.app.buttons[@"composer-model"].isHittable) {
        [self tapSafe:input name:@"Refocus composer for model chip"];
        [self beat:0.4];
    }
    XCUIElement *modelChip = self.app.buttons[@"composer-model"];
    [self tapSafe:modelChip name:@"Model chip"];
    XCUIElement *modelSearch = self.app.textFields[@"model-search"];
    XCTAssertTrue([self waitFor:modelSearch timeout:6], @"OnePicker search field missing");
    [self beat:0.5];
    [self snap:@"10-model-picker"];

    [self tapSafe:modelSearch name:@"Model search"];
    [modelSearch typeText:@"Opus\n"];
    [self beat:0.4];
    XCUIElement *opusRow = self.app.staticTexts[@"Opus 4.5"].firstMatch;
    XCTAssertTrue([self waitFor:opusRow timeout:5], @"Opus 4.5 filter result missing");
    [self tapSafe:opusRow name:@"Select Opus 4.5"];
    [self beat:0.6];

    // -----------------------------------------------------------------
    // 7. Session overflow menu
    // -----------------------------------------------------------------
    [self tapSafe:self.app.buttons[@"session-options"] name:@"Session options"];
    XCTAssertTrue([self waitFor:self.app.buttons[@"Rename"] timeout:5], @"Session menu Rename missing");
    XCTAssertTrue(self.app.buttons[@"Fork"].exists, @"Session menu Fork missing");
    XCTAssertTrue(self.app.buttons[@"Compact"].exists, @"Session menu Compact missing");
    [self beat:0.3];
    [self snap:@"11-session-menu"];
    // Dismiss menu by tapping safe center-left area
    [[self.app coordinateWithNormalizedOffset:CGVectorMake(0.2, 0.5)] tap];
    [self beat:0.4];

    // -----------------------------------------------------------------
    // 8. Drawer: verify connected (no Reconnecting!), search, pin, delete confirm, group-by
    // -----------------------------------------------------------------
    [self tapSafe:openDrawerBtn name:@"Open sessions drawer"];
    XCUIElement *newSessBtn = self.app.buttons[@"drawer-new-session"];
    XCTAssertTrue([self waitFor:newSessBtn timeout:6], @"Drawer New Session button missing");
    [self beat:0.6];
    XCUIElement *statusLbl = self.app.staticTexts[@"drawer-status"];
    XCTAssertFalse(statusLbl.exists && [statusLbl.label containsString:@"Reconnecting"],
                   @"Drawer should be connected over live SSE, got status: %@", statusLbl.label);
    [self snap:@"12-drawer-connected"];

    // Search
    [self tapSafe:self.app.buttons[@"drawer-search-button"] name:@"Drawer search button"];
    XCUIElement *dSearch = self.app.textFields[@"drawer-search"];
    XCTAssertTrue([self waitFor:dSearch timeout:5], @"Drawer search field missing");
    [self tapSafe:dSearch name:@"Drawer search field"];
    [dSearch typeText:@"Manager"];
    [self beat:0.8];
    XCTAssertTrue([self waitFor:self.app.cells[@"drawer-row-ses_2"] timeout:5], @"Filtered Manager row missing");
    [self snap:@"13-drawer-search"];
    // Close search
    [self tapSafe:self.app.buttons[@"drawer-search-button"] name:@"Toggle drawer search off"];
    [self beat:0.8];

    // Long-press Pin on ses_3
    XCUIElement *row3 = self.app.cells[@"drawer-row-ses_3"];
    XCTAssertTrue([self waitFor:row3 timeout:6], @"drawer-row-ses_3 missing");
    [row3 pressForDuration:0.8];
    [self tapSafe:self.app.buttons[@"Pin"] name:@"Pin context action"];
    [self beat:0.6];
    XCTAssertTrue([self waitFor:self.app.staticTexts[@"Pinned"] timeout:5], @"Pinned section missing");

    // Long-press Delete on ses_2 -> verify confirmation alert!
    XCUIElement *row2 = self.app.cells[@"drawer-row-ses_2"];
    XCTAssertTrue([self waitFor:row2 timeout:6], @"drawer-row-ses_2 missing");
    [row2 pressForDuration:0.8];
    [self tapSafe:self.app.buttons[@"Delete"] name:@"Delete context action"];
    XCUIElement *delAlert = self.app.alerts[@"Delete Session?"];
    XCTAssertTrue([self waitFor:delAlert timeout:5], @"Delete confirmation alert missing");
    [self beat:0.3];
    [self snap:@"14-delete-confirm"];
    [self tapSafe:delAlert.buttons[@"Delete"] name:@"Confirm Delete"];
    [self beat:0.8];
    XCTAssertFalse(self.app.cells[@"drawer-row-ses_2"].exists, @"Deleted session row still exists");

    // Group by Project (via Group by submenu) then back to Status
    [self tapSafe:self.app.buttons[@"drawer-list-options"].firstMatch name:@"List options"];
    if ([self waitFor:self.app.buttons[@"Group by"].firstMatch timeout:4]) {
        [self tapSafe:self.app.buttons[@"Group by"].firstMatch name:@"Group by submenu"];
        [self tapSafe:self.app.buttons[@"Project"].firstMatch name:@"Group by Project"];
        [self beat:0.5];
        [self snap:@"15-drawer-by-project"];
        [self tapSafe:self.app.buttons[@"drawer-list-options"].firstMatch name:@"List options"];
        [self tapSafe:self.app.buttons[@"Group by"].firstMatch name:@"Group by submenu"];
        [self tapSafe:self.app.buttons[@"Status"].firstMatch name:@"Group by Status"];
        [self beat:0.4];
    } else {
        [[self.app coordinateWithNormalizedOffset:CGVectorMake(0.85, 0.5)] tap];
    }

    // -----------------------------------------------------------------
    // 9. Settings & every sub-screen
    // -----------------------------------------------------------------
    [self tapSafe:self.app.buttons[@"Settings"] name:@"Settings button"];
    XCTAssertTrue([self waitFor:self.app.navigationBars[@"Settings"] timeout:6], @"Settings sheet missing");
    XCTAssertTrue([self waitFor:[self anyTextContaining:@"Connected"] timeout:5],
                  @"Settings should show Connected over live SSE");
    [self beat:0.4];
    [self snap:@"16-settings"];

    NSArray<NSString *> *subPages = @[@"Appearance", @"Sessions", @"Sidebar", @"Models", @"Sound & Haptics", @"Experimental"];
    for (NSString *page in subPages) {
        XCUIElement *row = self.app.tables.cells.staticTexts[page].firstMatch;
        if (!row.isHittable) [self.app.tables.firstMatch swipeUp];
        [self tapSafe:row name:page];
        [self beat:0.35];
        if ([page isEqualToString:@"Appearance"]) [self snap:@"17-settings-appearance"];
        if ([page isEqualToString:@"Sidebar"]) [self snap:@"18-settings-sidebar"];
        XCUIElement *back = [self.app.navigationBars.buttons elementBoundByIndex:0];
        [self tapSafe:back name:[NSString stringWithFormat:@"Back from %@", page]];
        [self beat:0.3];
    }

    // About alert
    XCUIElement *aboutRow = self.app.tables.cells.staticTexts[@"About"].firstMatch;
    if (!aboutRow.isHittable) [self.app.tables.firstMatch swipeUp];
    [self tapSafe:aboutRow name:@"About"];
    XCUIElement *aboutAlert = self.app.alerts[@"About OpenCode"];
    XCTAssertTrue([self waitFor:aboutAlert timeout:5], @"About alert missing");
    [self tapSafe:aboutAlert.buttons[@"OK"] name:@"Dismiss About"];
    [self beat:0.25];
    [self tapSafe:self.app.navigationBars[@"Settings"].buttons[@"settings-back"] name:@"Back from Settings"];
    [self beat:0.5];

    // -----------------------------------------------------------------
    // 10. New Session -> empty draft state
    // -----------------------------------------------------------------
    [self tapSafe:self.app.buttons[@"drawer-new-session"] name:@"New Session"];
    XCTAssertTrue([self waitFor:self.app.buttons[@"All Projects"] timeout:8], @"Empty new session All Projects missing");
    XCTAssertFalse(self.app.buttons[@"session-options"].isHittable, @"Empty new session should hide overflow button");
    [self beat:0.5];
    [self snap:@"19-new-session-empty"];
}

@end