#import <UIKit/UIKit.h>
@class OCModelOption, OCStore;

NS_ASSUME_NONNULL_BEGIN

NSString *OCModelShortName(NSString * _Nullable name, NSString * _Nullable modelId, NSString * _Nullable providerId);
NSString *OCProviderDisplayTitle(NSString * _Nullable providerId);
NSString *OCVariantLabel(NSString * _Nullable variant);
NSArray<NSString *> *OCSortedVariants(NSArray<NSString *> *variants);

/// Compact OnePickerChip shown in the composer controls row:
/// [15pt provider icon] [shortName] [optional level word at 50% alpha]
@interface OCOnePickerChipView : UIControl
- (void)configureWithModelName:(NSString *)shortName
                    providerId:(nullable NSString *)providerId
             canonicalProvider:(nullable NSString *)canonicalProvider
                       variant:(nullable NSString *)variant;
@end

/// OnePicker sheet matching opencode-ios:
/// Favorites (swipe to star), Recent (cap 3), Provider sections, per-row level menu,
/// bottom/top Search Models field, Show All / Show Fewer hidden footer.
@interface OCOnePickerViewController : UIViewController
@property(nonatomic, copy, nullable) void (^onPick)(OCModelOption *model, NSString * _Nullable variant);
@property(nonatomic, copy, nullable) void (^onDismiss)(void);
- (instancetype)initWithStore:(OCStore *)store;
@end

NS_ASSUME_NONNULL_END