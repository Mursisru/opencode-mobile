#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

UIColor *OCProjectPaletteColor(NSString * _Nullable colorKey);
NSString *OCProjectInitial(NSString * _Nullable name);

@interface OCProjectIconLoader : NSObject
+ (instancetype)shared;
- (void)setServerBaseURL:(nullable NSString *)baseURL username:(nullable NSString *)username password:(nullable NSString *)password;
- (nullable UIImage *)cachedIconForKey:(NSString *)key;
- (void)loadIconForProjectId:(nullable NSString *)projectId
                     iconURL:(nullable NSString *)iconURL
                iconOverride:(nullable NSString *)iconOverride
                   iconColor:(nullable NSString *)iconColor
                  completion:(void (^)(UIImage * _Nullable image, NSString * _Nullable cacheKey))completion;
@end

NS_ASSUME_NONNULL_END