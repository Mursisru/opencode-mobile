#import <UIKit/UIKit.h>
@class OCStore;

NS_ASSUME_NONNULL_BEGIN
@interface OCDrawerContainerViewController : UIViewController
- (instancetype)initWithStore:(OCStore *)store;
- (void)setDrawerOpen:(BOOL)open animated:(BOOL)animated;
@end
NS_ASSUME_NONNULL_END