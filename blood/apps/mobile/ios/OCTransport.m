#import "OCTransport.h"
#import "BloodApp.h"

@implementation OCPairingPayload @end
@implementation OCPairingResult @end

typedef uint64_t (*OCPairingFormatter)(const uint8_t *, size_t, uint8_t *, size_t);

static NSData *OCPairingData(NSString *raw, OCPairingFormatter format) {
    NSData *input = [raw dataUsingEncoding:NSUTF8StringEncoding];
    if (!input.length) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:512];
    uint64_t size = format(input.bytes, input.length, out.mutableBytes, out.length);
    if (size > out.length) {
        out.length = size;
        size = format(input.bytes, input.length, out.mutableBytes, out.length);
    }
    if (!size || size > out.length) return nil;
    out.length = size;
    return out;
}

@interface OCTransport () <NSURLSessionDataDelegate, NSURLSessionTaskDelegate>
@end

@implementation OCTransport {
    NSURLSession *_httpSession;
    NSURLSession *_noRedirectSession;
    NSURLSession *_sseSession;
    NSURLSessionDataTask *_sseTask;
    NSMutableData *_sseBuffer;
    NSString *_sseBaseURL;
    NSString *_sseUser;
    NSString *_ssePass;
    NSString *_lastEventId;
    uint64_t _sseGen;
    NSInteger _sseRetries;
    NSTimer *_watchdog;
    BOOL _sseOpen;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    cfg.timeoutIntervalForRequest = 30.0;
    cfg.timeoutIntervalForResource = 60.0;
    cfg.waitsForConnectivity = NO;
    _httpSession = [NSURLSession sessionWithConfiguration:cfg];

    NSURLSessionConfiguration *nr = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    nr.timeoutIntervalForRequest = 15.0;
    _noRedirectSession = [NSURLSession sessionWithConfiguration:nr delegate:self delegateQueue:nil];

    NSURLSessionConfiguration *sseCfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    sseCfg.timeoutIntervalForRequest = 60.0;
    sseCfg.timeoutIntervalForResource = 60 * 60 * 24;
    sseCfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    _sseSession = [NSURLSession sessionWithConfiguration:sseCfg delegate:self delegateQueue:nil];
    _sseBuffer = [NSMutableData data];
    return self;
}

- (void)dealloc {
    [_watchdog invalidate];
    [_sseTask cancel];
}

+ (nullable NSString *)normalizeOrigin:(NSString *)rawURL {
    NSData *data = OCPairingData(rawURL, blood_app_normalize_origin);
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

+ (nullable OCPairingPayload *)parsePairingInput:(NSString *)raw {
    NSData *data = OCPairingData(raw, blood_app_parse_pairing);
    if (!data) return nil;
    NSDictionary *fields = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (!fields) return nil;
    OCPairingPayload *payload = [[OCPairingPayload alloc] init];
    payload.code = fields[@"code"];
    payload.urls = fields[@"urls"];
    NSString *name = fields[@"name"];
    payload.name = name.length ? name : nil;
    return payload;
}

- (void)applyAuthToRequest:(NSMutableURLRequest *)req username:(NSString *)username password:(nullable NSString *)password {
    if (password.length == 0) return;
    NSString *user = username.length > 0 ? username : @"opencode";
    NSString *pair = [NSString stringWithFormat:@"%@:%@", user, password];
    NSString *b64 = [[pair dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    [req setValue:[@"Basic " stringByAppendingString:b64] forHTTPHeaderField:@"Authorization"];
}

- (void)redeemPairing:(OCPairingPayload *)payload
           completion:(void (^)(OCPairingResult * _Nullable, NSString * _Nullable))completion {
    if (payload.urls.count == 0 || payload.code.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, @"Invalid pairing link."); });
        return;
    }
    __block BOOL settled = NO;
    __block NSInteger remaining = (NSInteger)payload.urls.count;
    __block NSString *lastErr = @"Could not reach server.";
    NSObject *lock = [[NSObject alloc] init];

    NSString *encodedCode = [payload.code stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    for (NSString *origin in payload.urls) {
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/auth/connect/%@", origin, encodedCode]];
        if (!url) continue;
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15.0];
        req.HTTPMethod = @"GET";
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

        [[_noRedirectSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            NSInteger status = [(NSHTTPURLResponse *)resp statusCode];
            @synchronized (lock) {
                if (settled) return;
                if (!err && status >= 200 && status < 300 && data.length > 0) {
                    NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                    NSString *token = [d[@"token"] isKindOfClass:NSString.class] ? d[@"token"] : nil;
                    if (token.length > 0) {
                        settled = YES;
                        OCPairingResult *res = [[OCPairingResult alloc] init];
                        res.origin = origin;
                        res.token = token;
                        NSDictionary *dev = [d[@"device"] isKindOfClass:NSDictionary.class] ? d[@"device"] : nil;
                        res.name = payload.name.length > 0 ? payload.name : ([dev[@"name"] isKindOfClass:NSString.class] ? dev[@"name"] : nil);
                        NSMutableArray *alts = [payload.urls mutableCopy];
                        [alts removeObject:origin];
                        res.alternateURLs = alts;
                        dispatch_async(dispatch_get_main_queue(), ^{ completion(res, nil); });
                        return;
                    }
                }
                if (status == 401) lastErr = @"Pairing code expired or already used.";
                else if (status == 404) lastErr = @"Server does not support pairing.";
                else if (err) lastErr = err.localizedDescription;
                remaining -= 1;
                if (remaining <= 0 && !settled) {
                    settled = YES;
                    NSString *msg = [lastErr copy];
                    dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, msg); });
                }
            }
        }] resume];
    }
}

- (void)performHTTPWithBaseURL:(NSString *)baseURL
                      username:(NSString *)username
                      password:(nullable NSString *)password
                        method:(NSString *)method
                          path:(NSString *)path
                          body:(nullable NSString *)body
                    completion:(void (^)(NSInteger, NSData *))completion {
    NSString *origin = [OCTransport normalizeOrigin:baseURL];
    if (!origin) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(0, [NSData data]); });
        return;
    }
    NSURL *url = [NSURL URLWithString:[origin stringByAppendingString:path]];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(0, [NSData data]); });
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = method;
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"experimental-media-uri" forHTTPHeaderField:@"X-OpenCode-Capabilities"];
    [req setValue:NSUUID.UUID.UUIDString forHTTPHeaderField:@"X-OpenCode-Req"];
    [self applyAuthToRequest:req username:username password:password];
    if (body.length > 0) {
        req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    if ([path isEqualToString:@"/api/info"]) req.timeoutInterval = 4.0;
    else if ([path containsString:@"location%5Bdirectory%5D"]) req.timeoutInterval = 60.0;

    [[_httpSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        (void)err;
        NSInteger status = [resp isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
        NSData *safe = data ?: [NSData data];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(status, safe); });
    }] resume];
}

- (void)uploadOctetStreamWithBaseURL:(NSString *)baseURL
                            username:(NSString *)username
                            password:(nullable NSString *)password
                                path:(NSString *)path
                                data:(NSData *)data
                          completion:(void (^)(NSInteger, NSData *))completion {
    NSString *origin = [OCTransport normalizeOrigin:baseURL];
    NSURL *url = origin ? [NSURL URLWithString:[origin stringByAppendingString:path]] : nil;
    if (!url) { dispatch_async(dispatch_get_main_queue(), ^{ completion(0, [NSData data]); }); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 120.0;
    [req setValue:@"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [self applyAuthToRequest:req username:username password:password];
    // The regular HTTP session has a 60-second total resource limit.
    [[NSURLSession.sharedSession uploadTaskWithRequest:req fromData:data completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err) {
        NSInteger st = !err && [resp isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(st, d ?: [NSData data]); });
    }] resume];
}

// ---------------------------------------------------------------------------
// SSE streaming
// ---------------------------------------------------------------------------
- (void)connectSSEWithBaseURL:(NSString *)baseURL username:(NSString *)username password:(nullable NSString *)password {
    [self disconnectSSE];
    _sseBaseURL = [baseURL copy];
    _sseUser = [username copy];
    _ssePass = [password copy];
    _sseRetries = 0;
    _sseGen += 1;
    [self openSSEForGen:_sseGen];
}

- (void)disconnectSSE {
    _sseGen += 1;
    _sseOpen = NO;
    _sseBaseURL = nil;
    _lastEventId = nil;
    [_watchdog invalidate];
    _watchdog = nil;
    [_sseTask cancel];
    _sseTask = nil;
    @synchronized (_sseBuffer) { [_sseBuffer setLength:0]; }
}

- (void)openSSEForGen:(uint64_t)gen {
    if (gen != _sseGen || !_sseBaseURL) return;
    NSString *origin = [OCTransport normalizeOrigin:_sseBaseURL];
    if (!origin) return;
    NSURL *url = [NSURL URLWithString:[origin stringByAppendingString:@"/api/event"]];
    if (!url) return;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:60.0];
    [req setValue:@"text/event-stream" forHTTPHeaderField:@"Accept"];
    if (_lastEventId.length > 0) [req setValue:_lastEventId forHTTPHeaderField:@"Last-Event-ID"];
    [self applyAuthToRequest:req username:_sseUser password:_ssePass];
    @synchronized (_sseBuffer) { [_sseBuffer setLength:0]; }
    _sseTask = [_sseSession dataTaskWithRequest:req];
    _sseTask.taskDescription = [NSString stringWithFormat:@"%llu", gen];
    [_sseTask resume];
    [self resetWatchdogForGen:gen seconds:12.0];
}

- (void)resetWatchdogForGen:(uint64_t)gen seconds:(NSTimeInterval)secs {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gen != self->_sseGen) return;
        [self->_watchdog invalidate];
        __weak typeof(self) ws = self;
        self->_watchdog = [NSTimer scheduledTimerWithTimeInterval:secs repeats:NO block:^(NSTimer *t) {
            (void)t;
            OCTransport *ss = ws;
            if (!ss || gen != ss->_sseGen) return;
            [ss->_sseTask cancel];
        }];
    });
}

- (void)scheduleReconnectForGen:(uint64_t)gen error:(nullable NSString *)errMsg {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gen != self->_sseGen) return;
        [self->_watchdog invalidate];
        self->_watchdog = nil;
        self->_sseOpen = NO;
        if (self.onSSEStatus) self.onSSEStatus(NO, errMsg);
        NSTimeInterval delay = MIN(15.0, pow(1.8, (double)self->_sseRetries));
        self->_sseRetries += 1;
        __weak typeof(self) ws = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [ws openSSEForGen:gen];
        });
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler {
    (void)session; (void)task; (void)response; (void)request;
    // Never follow redirects on pairing redemption (security contract from opencode-ios).
    completionHandler(nil);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    (void)session;
    uint64_t gen = (uint64_t)dataTask.taskDescription.longLongValue;
    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    if (gen == _sseGen && status >= 200 && status < 300) {
        _sseRetries = 0;
        _sseOpen = YES;
        [self resetWatchdogForGen:gen seconds:45.0];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.onSSEStatus) self.onSSEStatus(YES, nil);
        });
        completionHandler(NSURLSessionResponseAllow);
    } else {
        completionHandler(NSURLSessionResponseCancel);
    }
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    (void)session;
    uint64_t gen = (uint64_t)dataTask.taskDescription.longLongValue;
    if (gen != _sseGen || data.length == 0) return;
    [self resetWatchdogForGen:gen seconds:45.0];

    NSMutableArray<NSData *> *lines = [NSMutableArray array];
    @synchronized (_sseBuffer) {
        if (_sseBuffer.length + data.length > 16 * 1024 * 1024) {
            [_sseBuffer setLength:0];
            [dataTask cancel];
            return;
        }
        [_sseBuffer appendData:data];
        const uint8_t *bytes = _sseBuffer.bytes;
        NSUInteger len = _sseBuffer.length;
        NSUInteger start = 0;
        for (NSUInteger i = 0; i < len; i++) {
            if (bytes[i] == '\n') {
                NSUInteger end = (i > start && bytes[i - 1] == '\r') ? i - 1 : i;
                if (end > start) {
                    NSData *ld = [NSData dataWithBytes:bytes + start length:end - start];
                    if (end - start >= 3 && bytes[start] == 'i' && bytes[start + 1] == 'd' && bytes[start + 2] == ':') {
                        NSString *rawId = [[NSString alloc] initWithBytes:bytes + start + 3 length:(end - start - 3) encoding:NSUTF8StringEncoding];
                        NSString *trimmed = [rawId stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                        if (trimmed.length > 0 && ![trimmed containsString:@"\0"]) _lastEventId = [trimmed copy];
                    }
                    [lines addObject:ld];
                }
                start = i + 1;
            }
        }
        if (start > 0) {
            [_sseBuffer replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
        }
    }
    if (lines.count > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gen != self->_sseGen || !self.onSSELine) return;
            for (NSData *l in lines) self.onSSELine(l);
        });
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(nullable NSError *)error {
    if (session != _sseSession) return;
    uint64_t gen = (uint64_t)task.taskDescription.longLongValue;
    if (gen != _sseGen) return;
    [self scheduleReconnectForGen:gen error:error ? error.localizedDescription : nil];
}
@end