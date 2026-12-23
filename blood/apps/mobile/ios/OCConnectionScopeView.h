#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Metal LED-dot oscilloscope for Settings server card (`ConnectionScopeShaders.metal`).
@interface OCConnectionScopeView : UIView
/// 0 = connected (green ECG pulse), 1 = reconnecting (amber flat), 2 = offline (red flat).
@property(nonatomic) NSInteger mode;
@end

NS_ASSUME_NONNULL_END