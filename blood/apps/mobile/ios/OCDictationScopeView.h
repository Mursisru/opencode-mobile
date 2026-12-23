#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Warm-pearl LED dot-matrix oscilloscope matching opencode-ios DictationScopeBar / DotScopeView.
/// Pauses its CADisplayLink automatically when hidden, detached, backgrounded, or under Reduce Motion.
@interface OCDictationScopeView : UIView
@property(nonatomic) BOOL holding;
- (void)pushLevel:(CGFloat)level;
- (void)reset;
@end

NS_ASSUME_NONNULL_END
