#import "OCGlass.h"
#import "OCProjectIconLoader.h"
#import "OCTheme.h"

UIVisualEffectView *OCMakeGlassCircle(CGFloat size, BOOL interactive) {
    UIGlassEffect *glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
    glass.interactive = interactive;
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:glass];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    view.cornerConfiguration = [UICornerConfiguration capsuleConfiguration];
    [NSLayoutConstraint activateConstraints:@[
        [view.widthAnchor constraintEqualToConstant:size],
        [view.heightAnchor constraintEqualToConstant:size],
    ]];
    return view;
}

UIVisualEffectView *OCMakeGlassCapsule(CGFloat maxRadius, BOOL interactive) {
    UIGlassEffect *glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
    glass.interactive = interactive;
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:glass];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    view.cornerConfiguration = maxRadius > 0.0
        ? [UICornerConfiguration capsuleConfigurationWithMaximumRadius:maxRadius]
        : [UICornerConfiguration capsuleConfiguration];
    return view;
}

UIVisualEffectView *OCMakeGlassRect(CGFloat radius, BOOL interactive) {
    UIGlassEffect *glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
    glass.interactive = interactive;
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:glass];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    view.cornerConfiguration = [UICornerConfiguration configurationWithRadius:[UICornerRadius fixedRadius:radius]];
    return view;
}

UIVisualEffectView *OCMakeGlassContainer(CGFloat spacing) {
    UIGlassContainerEffect *container = [[UIGlassContainerEffect alloc] init];
    container.spacing = spacing;
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:container];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    return view;
}

void OCAttachScrollEdge(UIView *container, UIScrollView *scrollView, UIRectEdge edge) {
    UIScrollEdgeElementContainerInteraction *interaction = [[UIScrollEdgeElementContainerInteraction alloc] init];
    interaction.scrollView = scrollView;
    interaction.edge = edge;
    [container addInteraction:interaction];
}

UIColor *OCColorFromHexString(NSString * _Nullable hex, UIColor *fallback) {
    if (hex.length == 0) return fallback;
    NSString *s = [hex hasPrefix:@"#"] ? [hex substringFromIndex:1] : hex;
    if (s.length != 6) return fallback;
    unsigned int val = 0;
    if (![[NSScanner scannerWithString:s] scanHexInt:&val]) return fallback;
    return [UIColor colorWithRed:((val >> 16) & 0xFF) / 255.0
                           green:((val >> 8) & 0xFF) / 255.0
                            blue:(val & 0xFF) / 255.0
                           alpha:1.0];
}

UIColor *OCCodeBandColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor.whiteColor colorWithAlphaComponent:0.035];
        }
        return [UIColor.blackColor colorWithAlphaComponent:0.025];
    }];
}

static NSString *OCProviderAlias(NSString *k) {
    if ([k isEqualToString:@"ollama"]) return @"ollama-cloud";
    if ([k isEqualToString:@"bedrock"]) return @"amazon-bedrock";
    if ([k isEqualToString:@"vertex"]) return @"google-vertex";
    if ([k isEqualToString:@"copilot"]) return @"github-copilot";
    if ([k isEqualToString:@"moonshot"]) return @"moonshotai";
    if ([k isEqualToString:@"zhipu"]) return @"zhipuai";
    if ([k isEqualToString:@"siliconflow"]) return @"siliconflow-cn";
    if ([k isEqualToString:@"minimax"]) return @"minimax-cn";
    return k;
}

UIImage *OCProviderIcon(NSString * _Nullable providerId, NSString * _Nullable canonicalProvider) {
    NSMutableArray<NSString *> *cands = [NSMutableArray array];
    for (NSString *raw in @[(providerId ?: @""), (canonicalProvider ?: @"")]) {
        NSString *k = raw.lowercaseString;
        if (k.length == 0) continue;
        [cands addObject:k];
        if ([k hasPrefix:@"console-"]) [cands addObject:[k substringFromIndex:8]];
        if ([k hasPrefix:@"google-ai"]) [cands addObject:@"google"];
        if ([k hasPrefix:@"claude-agent"]) [cands addObject:@"anthropic"];
    }
    for (NSString *c in cands) {
        if ([c isEqualToString:@"synthetic"]) continue;
        NSString *mapped = OCProviderAlias(c);
        UIImage *img = [UIImage imageNamed:[@"provider-" stringByAppendingString:mapped]];
        if (img) return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        if (![mapped isEqualToString:c]) {
            img = [UIImage imageNamed:[@"provider-" stringByAppendingString:c]];
            if (img) return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
    }
    // Crisp template monogram fallback
    NSString *base = providerId.length > 0 ? providerId : (canonicalProvider.length > 0 ? canonicalProvider : @"M");
    NSString *letter = [[base substringToIndex:1] uppercaseString];
    CGSize sz = CGSizeMake(20, 20);
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:sz];
    UIImage *drawn = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1, 1, 18, 18) cornerRadius:4.5];
        [UIColor.blackColor setFill];
        [p fill];
        CGContextSetBlendMode(ctx.CGContext, kCGBlendModeClear);
        NSDictionary *a = @{ NSFontAttributeName: [UIFont systemFontOfSize:11.5 weight:UIFontWeightBold] };
        CGSize ts = [letter sizeWithAttributes:a];
        [letter drawAtPoint:CGPointMake((20 - ts.width) / 2, (20 - ts.height) / 2) withAttributes:a];
    }];
    return [drawn imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@implementation OCEdgeFadeView {
    CGFloat _maxAlpha;
    CAGradientLayer *_gradient;
}

- (instancetype)initWithTopEdge:(BOOL)isTop maxAlpha:(CGFloat)maxAlpha {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _maxAlpha = maxAlpha;
    self.userInteractionEnabled = NO;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _gradient = [CAGradientLayer layer];
    _gradient.startPoint = CGPointMake(0.5, isTop ? 0.0 : 1.0);
    _gradient.endPoint = CGPointMake(0.5, isTop ? 1.0 : 0.0);
    _gradient.locations = @[@0.0, @0.62, @1.0];
    [self.layer addSublayer:_gradient];
    [self updateColors];
    __weak typeof(self) ws = self;
    [self registerForTraitChanges:@[UITraitUserInterfaceStyle.class] withHandler:^(__kindof id<UITraitEnvironment> env, UITraitCollection *prev) {
        (void)env; (void)prev;
        [ws updateColors];
    }];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _gradient.frame = self.bounds;
}

- (void)updateColors {
    UIColor *bg = [OCTheme.current.canvas resolvedColorWithTraitCollection:self.traitCollection];
    _gradient.colors = @[
        (id)[bg colorWithAlphaComponent:_maxAlpha].CGColor,
        (id)[bg colorWithAlphaComponent:_maxAlpha * 0.88].CGColor,
        (id)[bg colorWithAlphaComponent:0.0].CGColor,
    ];
}
@end

@implementation OCMenuButton {
    NSString *_lastSig;
    UIMenu *_pendingMenu;
    NSString *_pendingSig;
}
- (void)setMenuSafely:(UIMenu *)menu signature:(NSString *)sig {
    if ([_lastSig isEqualToString:sig]) return;
    if (_menuVisible) {
        _pendingMenu = menu;
        _pendingSig = [sig copy];
        return;
    }
    _lastSig = [sig copy];
    self.menu = menu;
}
- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willDisplayMenuForConfiguration:(UIContextMenuConfiguration *)configuration animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willDisplayMenuForConfiguration:configuration animator:animator];
    _menuVisible = YES;
    if (self.onWillOpenMenu) self.onWillOpenMenu();
}
- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willEndForConfiguration:(UIContextMenuConfiguration *)configuration animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willEndForConfiguration:configuration animator:animator];
    _menuVisible = NO;
    if (_pendingMenu) {
        UIMenu *m = _pendingMenu;
        NSString *s = _pendingSig;
        _pendingMenu = nil;
        _pendingSig = nil;
        _lastSig = s;
        self.menu = m;
    }
}
@end

@implementation OCProjectTileView {
    UIView *_fill;
    CAGradientLayer *_sheen;
    UIImageView *_imageView;
    UILabel *_initial;
    NSString *_activeToken;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.25;
    self.layer.shadowOffset = CGSizeMake(0, 0.75);
    self.layer.shadowRadius = 1.25;

    _fill = [[UIView alloc] initWithFrame:CGRectZero];
    _fill.translatesAutoresizingMaskIntoConstraints = NO;
    _fill.layer.cornerRadius = 5.5;
    _fill.layer.cornerCurve = kCACornerCurveContinuous;
    _fill.layer.borderWidth = 0.5;
    _fill.clipsToBounds = YES;
    [self addSubview:_fill];

    _sheen = [CAGradientLayer layer];
    _sheen.colors = @[
        (id)[UIColor.whiteColor colorWithAlphaComponent:0.22].CGColor,
        (id)[UIColor.whiteColor colorWithAlphaComponent:0.0].CGColor,
    ];
    [_fill.layer addSublayer:_sheen];

    _initial = [[UILabel alloc] init];
    _initial.translatesAutoresizingMaskIntoConstraints = NO;
    _initial.font = [UIFont monospacedDigitSystemFontOfSize:11.0 weight:UIFontWeightSemibold];
    _initial.textColor = UIColor.whiteColor;
    _initial.textAlignment = NSTextAlignmentCenter;
    [_fill addSubview:_initial];

    _imageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _imageView.translatesAutoresizingMaskIntoConstraints = NO;
    _imageView.contentMode = UIViewContentModeScaleAspectFill;
    _imageView.clipsToBounds = YES;
    _imageView.hidden = YES;
    [_fill addSubview:_imageView];

    [NSLayoutConstraint activateConstraints:@[
        [_imageView.topAnchor constraintEqualToAnchor:_fill.topAnchor],
        [_imageView.bottomAnchor constraintEqualToAnchor:_fill.bottomAnchor],
        [_imageView.leadingAnchor constraintEqualToAnchor:_fill.leadingAnchor],
        [_imageView.trailingAnchor constraintEqualToAnchor:_fill.trailingAnchor],
        [self.widthAnchor constraintEqualToConstant:20.0],
        [self.heightAnchor constraintEqualToConstant:20.0],
        [_fill.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_fill.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_fill.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_fill.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_initial.centerXAnchor constraintEqualToAnchor:_fill.centerXAnchor],
        [_initial.centerYAnchor constraintEqualToAnchor:_fill.centerYAnchor],
    ]];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _sheen.frame = _fill.bounds;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    _fill.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:(dark ? 0.24 : 0.35)].CGColor;
}

- (void)configureWithName:(NSString *)name colorHex:(nullable NSString *)colorHex {
    [self configureWithProjectId:nil name:name colorKey:colorHex iconURL:nil iconOverride:nil];
}

- (void)configureWithProjectId:(nullable NSString *)projectId
                          name:(NSString *)name
                      colorKey:(nullable NSString *)colorKey
                       iconURL:(nullable NSString *)iconURL
                  iconOverride:(nullable NSString *)iconOverride {
    _fill.backgroundColor = OCProjectPaletteColor(colorKey);
    _initial.text = OCProjectInitial(name);
    _initial.hidden = NO;
    _imageView.image = nil;
    _imageView.hidden = YES;

    NSString *tok = [NSString stringWithFormat:@"%@|%@|%@|%@", projectId ?: @"", iconOverride ?: @"", colorKey ?: @"", iconURL ?: @""];
    _activeToken = tok;
    if (iconOverride.length == 0 && iconURL.length == 0 && projectId.length == 0) return;

    __weak typeof(self) ws = self;
    [OCProjectIconLoader.shared loadIconForProjectId:projectId iconURL:iconURL iconOverride:iconOverride iconColor:colorKey completion:^(UIImage *img, NSString *ck) {
        (void)ck;
        OCProjectTileView *ss = ws;
        if (!ss || ![ss->_activeToken isEqualToString:tok] || !img) return;
        ss->_imageView.image = img;
        ss->_imageView.hidden = NO;
        ss->_initial.hidden = YES;
    }];
}
@end