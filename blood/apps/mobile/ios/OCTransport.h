#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN

// UPSTREAM-BLOCKER: IOS-08 — Thin NSURLSession HTTP/SSE + pairing transport until
// pkg/http + pkg/tls support iOS system CA roots & ATS. Every payload goes straight to Blood.

@interface OCPairingPayload : NSObject
@property(nonatomic, copy) NSString *code;
@property(nonatomic, copy) NSArray<NSString *> *urls;
@property(nonatomic, copy, nullable) NSString *name;
@end

@interface OCPairingResult : NSObject
@property(nonatomic, copy) NSString *origin;
@property(nonatomic, copy) NSString *token;
@property(nonatomic, copy, nullable) NSString *name;
@property(nonatomic, copy) NSArray<NSString *> *alternateURLs;
@end

@interface OCTransport : NSObject
@property(nonatomic, copy, nullable) void (^onSSELine)(NSData *lineData);
@property(nonatomic, copy, nullable) void (^onSSEStatus)(BOOL connected, NSString * _Nullable errorMessage);

+ (nullable OCPairingPayload *)parsePairingInput:(NSString *)raw;
+ (nullable NSString *)normalizeOrigin:(NSString *)rawURL;

- (void)redeemPairing:(OCPairingPayload *)payload
           completion:(void (^)(OCPairingResult * _Nullable result, NSString * _Nullable errorMessage))completion;

- (void)performHTTPWithBaseURL:(NSString *)baseURL
                      username:(NSString *)username
                      password:(nullable NSString *)password
                        method:(NSString *)method
                          path:(NSString *)path
                          body:(nullable NSString *)body
                    completion:(void (^)(NSInteger status, NSData *data))completion;

- (void)uploadOctetStreamWithBaseURL:(NSString *)baseURL
                            username:(NSString *)username
                            password:(nullable NSString *)password
                                path:(NSString *)path
                                data:(NSData *)data
                          completion:(void (^)(NSInteger status, NSData *respData))completion;

- (void)connectSSEWithBaseURL:(NSString *)baseURL
                     username:(NSString *)username
                     password:(nullable NSString *)password;
- (void)disconnectSSE;
@end

NS_ASSUME_NONNULL_END