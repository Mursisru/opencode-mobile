#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// UPSTREAM-BLOCKER: IOS-07 — Replace with upstream CredentialHost when available.
@interface OCKeychain : NSObject
+ (void)setPassword:(NSString *)password forServer:(NSString *)serverId;
+ (nullable NSString *)passwordForServer:(NSString *)serverId;
+ (void)deletePasswordForServer:(NSString *)serverId;
@end
NS_ASSUME_NONNULL_END