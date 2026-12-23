#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Metal compute + fragment host for the Resonance onboarding needle field (`ResonanceShaders.metal`).
/// All 156 spring/phase/ripple/wake uniforms are computed every frame in pure Blood (`app/resonance.blood`).
@interface OCResonanceView : UIView
/// 0 = idle, 1 = pairing, 2 = connected, 3 = error.
@property(nonatomic) uint32_t phase;
/// Bottom y (in points) where the onboarding text begins so the needle field clears it.
@property(nonatomic) CGFloat maskBottomPt;

- (void)handleTouchBeganAt:(CGPoint)pt;
- (void)handleTouchMovedTo:(CGPoint)pt;
- (void)handleTouchEndedAt:(CGPoint)pt;
@end

NS_ASSUME_NONNULL_END