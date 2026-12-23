#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface OCTheme : NSObject
@property(nonatomic, copy, readonly) NSString *themeId;
@property(nonatomic, copy, readonly) NSString *title;
@property(nonatomic, readonly) BOOL isSystem;
@property(nonatomic, strong, readonly) UIColor *canvas;
@property(nonatomic, strong, readonly) UIColor *canvasWeak;
@property(nonatomic, strong, readonly) UIColor *codeBand;
@property(nonatomic, strong, readonly) UIColor *userBubble;
@property(nonatomic, strong, readonly) UIColor *text;
@property(nonatomic, strong, readonly) UIColor *bodyText;
@property(nonatomic, strong, readonly) UIColor *textWeak;
@property(nonatomic, strong, readonly) UIColor *border;
@property(nonatomic, strong, readonly) UIColor *accent;
@property(nonatomic, strong, readonly) UIColor *link;
@property(nonatomic, strong, readonly) UIColor *sendBg;
@property(nonatomic, strong, readonly) UIColor *sendFg;

+ (NSArray<OCTheme *> *)allThemes;
+ (OCTheme *)themeWithId:(nullable NSString *)themeId;
+ (OCTheme *)current;
+ (void)setCurrentThemeId:(nullable NSString *)themeId;
@end

NS_ASSUME_NONNULL_END