#import "OCKeychain.h"
#import <Security/Security.h>

static NSString *const kService = @"ai.opencode.blood-ios.server";

static NSMutableDictionary<NSString *, NSString *> *OCCache(void) {
    static NSMutableDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary dictionary]; });
    return d;
}

@implementation OCKeychain

+ (void)setPassword:(NSString *)password forServer:(NSString *)serverId {
    if (serverId.length == 0) return;
    if (password.length == 0) {
        [self deletePasswordForServer:serverId];
        return;
    }
    @synchronized (OCCache()) { OCCache()[serverId] = [password copy]; }
    NSData *data = [password dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kService,
        (__bridge id)kSecAttrAccount: serverId,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
    NSMutableDictionary *add = [query mutableCopy];
    add[(__bridge id)kSecValueData] = data;
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    OSStatus st = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
    if (st != errSecSuccess) {
        NSLog(@"OCKeychain SecItemAdd status=%d (falling back to in-memory cache)", (int)st);
    }
}

+ (nullable NSString *)passwordForServer:(NSString *)serverId {
    if (serverId.length == 0) return nil;
    @synchronized (OCCache()) {
        NSString *cached = OCCache()[serverId];
        if (cached) return cached;
    }
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kService,
        (__bridge id)kSecAttrAccount: serverId,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus st = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (st != errSecSuccess || !result) return nil;
    NSData *data = (__bridge_transfer NSData *)result;
    NSString *pw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (pw) { @synchronized (OCCache()) { OCCache()[serverId] = pw; } }
    return pw;
}

+ (void)deletePasswordForServer:(NSString *)serverId {
    if (serverId.length == 0) return;
    @synchronized (OCCache()) { [OCCache() removeObjectForKey:serverId]; }
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kService,
        (__bridge id)kSecAttrAccount: serverId,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}
@end