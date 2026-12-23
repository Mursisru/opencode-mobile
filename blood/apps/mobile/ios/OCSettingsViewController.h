#import <UIKit/UIKit.h>
@class OCStore;
NS_ASSUME_NONNULL_BEGIN
@interface OCSettingsViewController : UITableViewController
- (instancetype)initWithStore:(OCStore *)store;
@end
NS_ASSUME_NONNULL_END