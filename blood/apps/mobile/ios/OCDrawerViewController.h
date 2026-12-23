#import <UIKit/UIKit.h>
@class OCStore;

NS_ASSUME_NONNULL_BEGIN

@protocol OCDrawerViewControllerDelegate <NSObject>
- (void)drawerViewControllerDidSelectSession:(UIViewController *)vc;
- (void)drawerViewControllerDidRequestSettings:(UIViewController *)vc;
@end

@interface OCDrawerViewController : UIViewController
@property(nonatomic, weak, nullable) id<OCDrawerViewControllerDelegate> delegate;
- (instancetype)initWithStore:(OCStore *)store;
- (void)reloadFromStore;
/// Window's bottom safe area, never the keyboard's (OC-528).
- (void)setWindowBottomInset:(CGFloat)inset;
- (void)setDrawerPresented:(BOOL)presented;
@end

NS_ASSUME_NONNULL_END