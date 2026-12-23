#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, OCMicArm) { OCMicArmNone, OCMicArmLock, OCMicArmCancel };

@interface OCMicPressGestureRecognizer : UIGestureRecognizer
@property(nonatomic, readonly) NSTimeInterval touchDownTime, touchUpTime;
@property(nonatomic, readonly) CGPoint translation;
@property(nonatomic, readonly) OCMicArm armed;
@property(nonatomic, readonly) BOOL isTap;
@end

/// Touches belong to the recognizer until locked; accessibility can always activate the button.
@interface OCMicButton : UIButton
@property(nonatomic) OCMicPressGestureRecognizer *press;
@end

@interface OCDictationHoldOverlay : UIView
- (instancetype)initAboveMic:(UIView *)mic cancel:(UIView *)cancel inView:(UIView *)parent;
- (void)updatePress:(OCMicPressGestureRecognizer *)press haptics:(BOOL)haptics;
- (void)pushLevel:(CGFloat)level;
- (void)dismissSending:(BOOL)sending;
@end
