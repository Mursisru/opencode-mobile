#import <UIKit/UIKit.h>
@class OCServer, OCStore;

NS_ASSUME_NONNULL_BEGIN
@interface OCServerFormViewController : UIViewController
- (instancetype)initWithStore:(OCStore *)store editingServer:(nullable OCServer *)server;
@end
NS_ASSUME_NONNULL_END