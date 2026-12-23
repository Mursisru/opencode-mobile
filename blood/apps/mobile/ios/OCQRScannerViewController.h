#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface OCQRScannerViewController : UIViewController
@property(nonatomic, copy, nullable) void (^onScan)(NSString *code);
@end
NS_ASSUME_NONNULL_END