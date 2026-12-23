#import <UIKit/UIKit.h>
@class OCStore;
NS_ASSUME_NONNULL_BEGIN
@interface OCConnectionViewController : UIViewController
- (instancetype)initWithStore:(OCStore *)store;
- (void)reloadFromStore;
@end
NS_ASSUME_NONNULL_END