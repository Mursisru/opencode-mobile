#import <UIKit/UIKit.h>
@class OCStore;

NS_ASSUME_NONNULL_BEGIN

@protocol OCSessionViewControllerDelegate <NSObject>
- (void)sessionViewControllerDidTapMenu:(UIViewController *)vc;
- (void)sessionViewControllerDidRequestSettings:(UIViewController *)vc;
@end

@interface OCSessionViewController : UIViewController
@property(nonatomic, weak, nullable) id<OCSessionViewControllerDelegate> delegate;
- (instancetype)initWithStore:(OCStore *)store;
- (void)reloadFromStore;
@end

NS_ASSUME_NONNULL_END