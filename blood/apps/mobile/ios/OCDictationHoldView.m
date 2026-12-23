#import "OCDictationHoldView.h"
#import "OCGlass.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

static const NSTimeInterval tapDuration = 0.3;
static const CGFloat tapSlop = 10, lockDistance = 56, cancelDistance = 96;
static const CGFloat hysteresis = 9, dominanceMargin = 0.15;
static const CGFloat holdDiameter = 68, targetDiameter = 38;

@implementation OCMicButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return CGRectContainsPoint(CGRectInset(self.bounds, -5, -5), point);
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    return !self.press.enabled && [super beginTrackingWithTouch:touch withEvent:event];
}
@end

@implementation OCMicPressGestureRecognizer {
    UITouch *_touch;
    CGPoint _start;
    CGFloat _maxDistance;
}

- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if (!(self = [super initWithTarget:target action:action])) return nil;
    self.cancelsTouchesInView = NO;
    self.delaysTouchesBegan = self.delaysTouchesEnded = NO;
    return self;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *first = _touch ?: touches.anyObject;
    for (UITouch *touch in touches) if (touch != first) [self ignoreTouch:touch forEvent:event];
    if (_touch || !first) return;
    _touch = first;
    _touchDownTime = first.timestamp;
    _start = [first locationInView:nil];
    _translation = CGPointZero;
    _maxDistance = 0;
    _armed = OCMicArmNone;
    self.state = UIGestureRecognizerStateBegan;
}

- (void)track {
    CGPoint p = [_touch locationInView:nil];
    _translation = CGPointMake(p.x - _start.x, p.y - _start.y);
    _maxDistance = MAX(_maxDistance, hypot(_translation.x, _translation.y));
    CGFloat up = MAX(0, -_translation.y), left = MAX(0, -_translation.x);
    CGFloat lock = up / lockDistance, cancel = left / cancelDistance;
    // Compare normalized progress so a diagonal drag can change its mind.
    if (_armed == OCMicArmLock && up >= lockDistance - hysteresis && lock + dominanceMargin >= cancel) return;
    if (_armed == OCMicArmCancel && left >= cancelDistance - hysteresis && cancel + dominanceMargin >= lock) return;
    if (lock >= 1 && lock > cancel) _armed = OCMicArmLock;
    else if (cancel >= 1 && cancel > lock) _armed = OCMicArmCancel;
    else _armed = OCMicArmNone;
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    [self track];
    self.state = UIGestureRecognizerStateChanged;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    [self track];
    _touchUpTime = _touch.timestamp;
    self.state = UIGestureRecognizerStateEnded;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    _touchUpTime = _touch.timestamp;
    self.state = UIGestureRecognizerStateCancelled;
}

- (BOOL)isTap {
    return !_armed && _touchUpTime - _touchDownTime < tapDuration && _maxDistance < tapSlop;
}

- (void)reset {
    [super reset];
    _touch = nil;
}
@end

static UIImage *symbol(NSString *name, CGFloat size, UIImageSymbolWeight weight) {
    return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
}

@implementation OCDictationHoldOverlay {
    UIView *_circle;
    UIImageView *_mic, *_lock, *_up, *_left;
    UIVisualEffectView *_target;
    OCMicArm _armed;
    BOOL _grown, _leaving;
    CGFloat _level;
    CGPoint _follow;
}

- (instancetype)initAboveMic:(UIView *)mic cancel:(UIView *)cancel inView:(UIView *)parent {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [parent addSubview:self];

    _circle = [[UIView alloc] initWithFrame:CGRectMake(0, 0, holdDiameter, holdDiameter)];
    _circle.layer.cornerRadius = holdDiameter / 2;
    _circle.backgroundColor = UIColor.labelColor;
    _circle.accessibilityIdentifier = @"dictation-hold-circle";
    _mic = [[UIImageView alloc] initWithImage:symbol(@"mic.fill", 17, UIImageSymbolWeightMedium)];
    _mic.tintColor = UIColor.systemBackgroundColor;
    _mic.center = CGPointMake(holdDiameter / 2, holdDiameter / 2);
    _mic.transform = CGAffineTransformMakeScale(2, 2);
    [_circle addSubview:_mic];
    _circle.transform = CGAffineTransformMakeScale(0.5, 0.5);
    [self addSubview:_circle];

    _target = OCMakeGlassCircle(targetDiameter, NO);
    _target.accessibilityIdentifier = @"dictation-lock-target";
    _lock = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, targetDiameter, targetDiameter)];
    _lock.contentMode = UIViewContentModeCenter;
    _lock.layer.cornerRadius = targetDiameter / 2;
    _lock.clipsToBounds = YES;
    [self addSubview:_target];
    // The solid armed face sits above the glass so its material can't
    // blend the fill and the lock symbol into the same shade.
    [self addSubview:_lock];
    _up = [[UIImageView alloc] initWithImage:symbol(@"chevron.up", 12, UIImageSymbolWeightBold)];
    _left = [[UIImageView alloc] initWithImage:symbol(@"chevron.left", 12, UIImageSymbolWeightBold)];
    _up.tintColor = _left.tintColor = UIColor.secondaryLabelColor;
    _lock.alpha = _target.alpha = _up.alpha = _left.alpha = 0;
    [self addSubview:_up];
    [self addSubview:_left];

    // The overlay is outside the clipped glass. Its trailing edge tracks
    // the mic's center even while the composer grows or the keyboard moves.
    [NSLayoutConstraint activateConstraints:@[
        [self.leftAnchor constraintEqualToAnchor:cancel.leftAnchor],
        [self.rightAnchor constraintEqualToAnchor:mic.centerXAnchor],
        [self.centerYAnchor constraintEqualToAnchor:mic.centerYAnchor],
        [self.heightAnchor constraintEqualToConstant:holdDiameter],
        [_target.centerXAnchor constraintEqualToAnchor:self.rightAnchor],
        [_target.centerYAnchor constraintEqualToAnchor:self.topAnchor constant:-30 - targetDiameter / 2],
    ]];
    [self updateTarget];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self showGuides];
    });
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _circle.center = CGPointMake(CGRectGetWidth(self.bounds) + _follow.x, holdDiameter / 2 + _follow.y);
    _lock.center = CGPointMake(CGRectGetWidth(self.bounds), -30 - targetDiameter / 2);
    _up.center = CGPointMake(CGRectGetWidth(self.bounds), -15);
    _left.center = CGPointMake(54, holdDiameter / 2);
}

- (void)showGuides {
    if (_grown || _leaving) return;
    _grown = YES;
    _mic.image = symbol(@"mic.fill", 22, UIImageSymbolWeightSemibold);
    _mic.bounds = (CGRect){CGPointZero, _mic.image.size};
    _mic.center = CGPointMake(holdDiameter / 2, holdDiameter / 2);
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : 0.18 animations:^{
        self->_mic.transform = CGAffineTransformIdentity;
        self->_circle.transform = CGAffineTransformIdentity;
        self->_lock.alpha = self->_target.alpha = self->_up.alpha = self->_left.alpha = 1;
    }];
}

- (void)updateTarget {
    BOOL locked = _armed == OCMicArmLock;
    _lock.image = symbol(locked ? @"lock.fill" : @"lock.open.fill", 15, UIImageSymbolWeightSemibold);
    _lock.tintColor = locked ? UIColor.systemBackgroundColor : UIColor.secondaryLabelColor;
    _lock.backgroundColor = locked ? UIColor.labelColor : UIColor.clearColor;
    _lock.transform = _target.transform = locked && !UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformMakeScale(1.1, 1.1) : CGAffineTransformIdentity;
}

- (void)updatePress:(OCMicPressGestureRecognizer *)press haptics:(BOOL)haptics {
    if (_armed != press.armed) {
        _armed = press.armed;
        if (_armed) [self showGuides];
        if (_armed && haptics) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
        [self updateTarget];
    }
    CGPoint t = press.translation;
    CGFloat up = MAX(0, -t.y), left = MAX(0, -t.x);
    CGFloat blend = MIN(1, MAX(0, (atan2(up, left) * 180 / M_PI - 30) / 30));
    CGFloat weight = up + left > 0 ? blend * blend * (3 - 2 * blend) : 0.5;
    if (_grown) {
        _up.alpha = 1 - 0.6 * MIN(1, up / lockDistance) * weight;
        _left.alpha = 1 - 0.6 * MIN(1, left / cancelDistance) * (1 - weight);
    }
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CGFloat x = MAX(t.x * 0.3, -(cancelDistance * 0.42 + 6));
    CGFloat y = MAX(t.y * 0.3, -(lockDistance * 0.3 + 4));
    _follow = CGPointMake(MIN(4, x < 0 ? x * (1 - weight) : x), MIN(4, y < 0 ? y * weight : y));
    [self setNeedsLayout];
    _up.transform = CGAffineTransformMakeTranslation(0, _follow.y * 0.5);
}

- (void)pushLevel:(CGFloat)level {
    if (!_grown || UIAccessibilityIsReduceMotionEnabled()) return;
    _level += (level - _level) * (level > _level ? 0.45 : 0.16);
    CGFloat scale = 1 + _level * 0.1;
    _circle.transform = CGAffineTransformMakeScale(scale, scale);
}

- (void)dismissSending:(BOOL)sending {
    _leaving = YES;
    [UIView animateWithDuration:0.14 animations:^{
        self.alpha = 0;
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            self->_circle.transform = sending ? CGAffineTransformMake(0.5, 0, 0, 0.5, 0, -36) : CGAffineTransformMakeScale(0.8, 0.8);
        }
    } completion:^(BOOL finished) { [self removeFromSuperview]; }];
}
@end
