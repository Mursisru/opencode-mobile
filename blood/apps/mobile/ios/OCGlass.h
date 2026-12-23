#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// UPSTREAM-MIGRATE: COMPILER-OBJC-01/02/03
UIVisualEffectView *OCMakeGlassCircle(CGFloat size, BOOL interactive);
UIVisualEffectView *OCMakeGlassCapsule(CGFloat maxRadius, BOOL interactive);
UIVisualEffectView *OCMakeGlassRect(CGFloat radius, BOOL interactive);
UIVisualEffectView *OCMakeGlassContainer(CGFloat spacing);
void OCAttachScrollEdge(UIView *container, UIScrollView *scrollView, UIRectEdge edge);
UIColor *OCColorFromHexString(NSString * _Nullable hex, UIColor *fallback);
UIColor *OCCodeBandColor(void);
UIImage *OCProviderIcon(NSString * _Nullable providerId, NSString * _Nullable canonicalProvider);

@interface OCEdgeFadeView : UIView
- (instancetype)initWithTopEdge:(BOOL)isTop maxAlpha:(CGFloat)maxAlpha;
- (void)updateColors;
@end

/// UIButton subclass that tracks when its UIMenu is displayed so SSE updates never reset/clear an open menu.
@interface OCMenuButton : UIButton
@property(nonatomic, readonly) BOOL menuVisible;
@property(nonatomic, copy, nullable) void (^onWillOpenMenu)(void);
- (void)setMenuSafely:(UIMenu *)menu signature:(NSString *)sig;
@end

/// Exact 20x20 lit-glass project tile from opencode-ios DrawerListCellParts.swift.
/// Default palette: muted monochrome #5C5C5C with 0.5pt bevel edge + subtle contact shadow.
@interface OCProjectTileView : UIView
- (void)configureWithName:(NSString *)name colorHex:(nullable NSString *)colorHex;
- (void)configureWithProjectId:(nullable NSString *)projectId
                          name:(NSString *)name
                      colorKey:(nullable NSString *)colorKey
                       iconURL:(nullable NSString *)iconURL
                  iconOverride:(nullable NSString *)iconOverride;
@end

NS_ASSUME_NONNULL_END