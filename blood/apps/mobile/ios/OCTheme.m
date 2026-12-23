#import "OCTheme.h"

static UIColor *OCHex(uint32_t hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

static UIColor *OCDyn(uint32_t light, uint32_t dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? OCHex(dark) : OCHex(light);
    }];
}

static BOOL OCIsLightColor(UIColor *c, UITraitCollection *tc) {
    UIColor *r = [c resolvedColorWithTraitCollection:tc];
    CGFloat red = 0, green = 0, blue = 0, a = 0;
    [r getRed:&red green:&green blue:&blue alpha:&a];
    return (0.299 * red + 0.587 * green + 0.114 * blue) > 0.58;
}

@implementation OCTheme

+ (instancetype)systemTheme {
    OCTheme *t = [[OCTheme alloc] init];
    t->_themeId = @"system";
    t->_title = @"System";
    t->_isSystem = YES;
    t->_canvas = UIColor.systemBackgroundColor;
    t->_canvasWeak = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? UIColor.blackColor
            : [UIColor colorWithRed:0.949 green:0.949 blue:0.953 alpha:1.0];
    }];
    t->_codeBand = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor.whiteColor colorWithAlphaComponent:0.032]
            : [UIColor.blackColor colorWithAlphaComponent:0.028];
    }];
    t->_userBubble = UIColor.secondarySystemBackgroundColor;
    t->_text = UIColor.labelColor;
    t->_bodyText = [UIColor.labelColor colorWithAlphaComponent:0.92];
    t->_textWeak = UIColor.secondaryLabelColor;
    t->_border = [UIColor.separatorColor colorWithAlphaComponent:0.30];
    t->_accent = UIColor.labelColor;
    t->_link = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.46 green:0.68 blue:1.0 alpha:1.0]
            : [UIColor colorWithRed:0.10 green:0.30 blue:0.80 alpha:1.0];
    }];
    t->_sendBg = UIColor.labelColor;
    t->_sendFg = UIColor.systemBackgroundColor;
    return t;
}

+ (instancetype)themeId:(NSString *)tid title:(NSString *)title
                canvasL:(uint32_t)cL canvasD:(uint32_t)cD
                  weakL:(uint32_t)wL   weakD:(uint32_t)wD
                  codeL:(uint32_t)cdL  codeD:(uint32_t)cdD
                bubbleL:(uint32_t)bL bubbleD:(uint32_t)bD
                  textL:(uint32_t)tL   textD:(uint32_t)tD
                  bodyL:(uint32_t)bdL  bodyD:(uint32_t)bdD
                 mutedL:(uint32_t)mL  mutedD:(uint32_t)mD
                borderL:(uint32_t)brL borderD:(uint32_t)brD
                accentL:(uint32_t)aL accentD:(uint32_t)aD
                  linkL:(uint32_t)lL   linkD:(uint32_t)lD {
    OCTheme *t = [[OCTheme alloc] init];
    t->_themeId = tid;
    t->_title = title;
    t->_isSystem = NO;
    t->_canvas = OCDyn(cL, cD);
    t->_canvasWeak = OCDyn(wL, wD);
    t->_codeBand = OCDyn(cdL, cdD);
    t->_userBubble = OCDyn(bL, bD);
    t->_text = OCDyn(tL, tD);
    t->_bodyText = OCDyn(bdL, bdD);
    t->_textWeak = OCDyn(mL, mD);
    t->_border = OCDyn(brL, brD);
    t->_accent = OCDyn(aL, aD);
    t->_link = OCDyn(lL, lD);
    t->_sendBg = t->_accent;
    UIColor *acc = t->_accent;
    t->_sendFg = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return OCIsLightColor(acc, tc) ? UIColor.blackColor : UIColor.whiteColor;
    }];
    return t;
}

+ (NSArray<OCTheme *> *)allThemes {
    static NSArray<OCTheme *> *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        all = @[
            [self systemTheme],
            [self themeId:@"oc-2" title:@"OpenCode"
                  canvasL:0xF8F8F8 canvasD:0x121212 weakL:0xEDEDED weakD:0x191919
                    codeL:0xEDEDED codeD:0x1C1C1C bubbleL:0xE2E2E2 bubbleD:0x282727
                    textL:0x171717 textD:0xEDEDED bodyL:0x262626 bodyD:0xD9D9D9
                   mutedL:0x6F6F6F mutedD:0xA0A0A0 borderL:0xC1C0C0 borderD:0x4D4C4A
                  accentL:0x1C4DC2 accentD:0xFAB283 linkL:0x0040DF linkD:0xCFDFFD],
            [self themeId:@"tokyonight" title:@"Tokyo Night"
                  canvasL:0xE5E6EA canvasD:0x0D0E17 weakL:0xDCDEE3 weakD:0x13141E
                    codeL:0xDADBE1 codeD:0x191A25 bubbleL:0xD1D3D9 bubbleD:0x1F212D
                    textL:0x1F284A textD:0xC4CEFB bodyL:0x2C3556 bodyD:0xB3BCE6
                   mutedL:0x3B4566 mutedD:0xA3ABD2 borderL:0xB7BAC5 borderD:0x3C4052
                  accentL:0x2E7DE9 accentD:0x7AA2F7 linkL:0x0654B3 linkD:0xD0DFFE],
            [self themeId:@"catppuccin" title:@"Catppuccin"
                  canvasL:0xF1F3F6 canvasD:0x0F0F1D weakL:0xE9ECF0 weakD:0x151524
                    codeL:0xE6E8EB codeD:0x1B1C2B bubbleL:0xDEE0E5 bubbleD:0x222332
                    textL:0x3C3E58 textD:0xCDD6F5 bodyL:0x494B64 bodyD:0xBCC4E1
                   mutedL:0x5A5C75 mutedD:0xABB3CE borderL:0xC9CBD4 borderD:0x414456
                  accentL:0x6A7EF3 accentD:0xB4BEFE linkL:0x3A33DE linkD:0xD7DCFC],
            [self themeId:@"dracula" title:@"Dracula"
                  canvasL:0xF9F9F4 canvasD:0x0F1019 weakL:0xEEEFE9 weakD:0x151720
                    codeL:0xECECE9 codeD:0x1E1F27 bubbleL:0xE4E4E1 bubbleD:0x26272E
                    textL:0x1B1B2B textD:0xF8F8F2 bodyL:0x292A39 bodyD:0xE2E3DE
                   mutedL:0x363646 mutedD:0xD4D4CE borderL:0xC4C4C4 borderD:0x4D4D52
                  accentL:0x7C6BF5 accentD:0xBD93F9 linkL:0x5722DB linkD:0xE4D7FC],
            [self themeId:@"rosepine" title:@"Rosé Pine"
                  canvasL:0xFBF5EF canvasD:0x0C0A16 weakL:0xF5EDE7 weakD:0x12101D
                    codeL:0xF0EAE4 codeD:0x1A1824 bubbleL:0xE7E1DF bubbleD:0x211F2C
                    textL:0x454066 textD:0xE0DEF5 bodyL:0x524D71 bodyD:0xCCCAE1
                   mutedL:0x787485 mutedD:0x75718D borderL:0xD3CDD2 borderD:0x444251
                  accentL:0x31748F accentD:0x9CCFD8 linkL:0x31748F linkD:0x9CCFD8],
            [self themeId:@"github" title:@"GitHub"
                  canvasL:0xFFFFFF canvasD:0x05080E weakL:0xF5F5F4 weakD:0x0A0E14
                    codeL:0xF2F3F3 codeD:0x12151B bubbleL:0xEAEAEB bubbleD:0x181C22
                    textL:0x1E2329 textD:0xCCD4DC bodyL:0x2D3237 bodyD:0xB9C1C9
                   mutedL:0x57606A mutedD:0x8B949E borderL:0xCACBCC borderD:0x393D44
                  accentL:0x0969DA accentD:0x58A6FF linkL:0x0969DA linkD:0x58A6FF],
        ];
    });
    return all;
}

static OCTheme *_currentTheme;

+ (OCTheme *)themeWithId:(nullable NSString *)themeId {
    if (themeId.length > 0) {
        for (OCTheme *t in [self allThemes]) {
            if ([t.themeId isEqualToString:themeId]) return t;
        }
    }
    return [self allThemes].firstObject;
}

+ (OCTheme *)current {
    if (!_currentTheme) _currentTheme = [self systemTheme];
    return _currentTheme;
}

+ (void)setCurrentThemeId:(nullable NSString *)themeId {
    _currentTheme = [self themeWithId:themeId];
}
@end