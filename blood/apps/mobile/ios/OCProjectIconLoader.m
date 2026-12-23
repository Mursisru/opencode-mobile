#import "OCProjectIconLoader.h"
#import <CommonCrypto/CommonDigest.h>
#import <ImageIO/ImageIO.h>
#import "OCTransport.h"

static UIColor *OCHexU(uint32_t h) {
    return [UIColor colorWithRed:((h >> 16) & 0xFF) / 255.0 green:((h >> 8) & 0xFF) / 255.0 blue:(h & 0xFF) / 255.0 alpha:1.0];
}

UIColor *OCProjectPaletteColor(NSString * _Nullable colorKey) {
    if (colorKey.length == 0) return OCHexU(0x5C5C5C);
    NSString *k = [[colorKey stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    if ([k hasPrefix:@"#"] && k.length == 7) {
        unsigned int v = 0;
        if ([[NSScanner scannerWithString:[k substringFromIndex:1]] scanHexInt:&v]) return OCHexU(v);
    }
    if ([k isEqualToString:@"orange"]) return OCHexU(0xD97706);
    if ([k isEqualToString:@"yellow"]) return OCHexU(0xCA8A04);
    if ([k isEqualToString:@"cyan"] || [k isEqualToString:@"mint"]) return OCHexU(0x0891B2);
    if ([k isEqualToString:@"green"] || [k isEqualToString:@"lime"]) return OCHexU(0x16A34A);
    if ([k isEqualToString:@"red"]) return OCHexU(0xDC2626);
    if ([k isEqualToString:@"pink"]) return OCHexU(0xDB2777);
    if ([k isEqualToString:@"blue"]) return OCHexU(0x2563EB);
    if ([k isEqualToString:@"purple"]) return OCHexU(0x7C3AED);
    return OCHexU(0x5C5C5C);
}

NSString *OCProjectInitial(NSString * _Nullable name) {
    NSString *s = [[name ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    if ([s hasPrefix:@"opencode-"] && s.length > 9) s = [s substringFromIndex:9];
    else if ([s hasPrefix:@"anomaly-"] && s.length > 8) s = [s substringFromIndex:8];
    if (s.length == 0) return @"O";
    return [[s substringToIndex:1] uppercaseString];
}

static NSString *OCSHA256Hex(NSString *s) {
    NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes, (CC_LONG)d.length, hash);
    NSMutableString *out = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < 16; i++) [out appendFormat:@"%02x", hash[i]];
    return out;
}

static UIImage *OCDecodeImageData(NSData *data) {
    if (!data || data.length < 8 || data.length > 2 * 1024 * 1024) return nil;
    // Check if SVG — if so, check for embedded raster data URI or OpenCode favicon fallback
    NSString *head = [[NSString alloc] initWithBytes:data.bytes length:MIN((NSUInteger)64, data.length) encoding:NSUTF8StringEncoding];
    if (head && ([head containsString:@"<svg"] || [head containsString:@"<?xml"])) {
        NSString *svg = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (svg) {
            NSRange r = [svg rangeOfString:@"data:image/"];
            if (r.location != NSNotFound) {
                NSRange endQ = [svg rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\"'"]
                                                    options:0 range:NSMakeRange(r.location, svg.length - r.location)];
                if (endQ.location != NSNotFound) {
                    NSString *inner = [svg substringWithRange:NSMakeRange(r.location, endQ.location - r.location)];
                    NSRange b64 = [inner rangeOfString:@";base64,"];
                    if (b64.location != NSNotFound) {
                        NSData *raw = [[NSData alloc] initWithBase64EncodedString:[inner substringFromIndex:NSMaxRange(b64)] options:NSDataBase64DecodingIgnoreUnknownCharacters];
                        if (raw) return [UIImage imageWithData:raw];
                    }
                }
            }
        }
        return nil;
    }
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return [UIImage imageWithData:data];
    NSDictionary *opts = @{
        (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @96,
        (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES,
    };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if (!cg) return [UIImage imageWithData:data];
    UIImage *img = [UIImage imageWithCGImage:cg scale:2.0 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return img;
}

@implementation OCProjectIconLoader {
    NSCache<NSString *, UIImage *> *_mem;
    NSMutableSet<NSString *> *_failed;
    NSMutableDictionary<NSString *, NSMutableArray *> *_inflight;
    NSURLSession *_session;
    NSURL *_diskDir;
    NSString *_baseURL;
    NSString *_username;
    NSString *_password;
}

+ (instancetype)shared {
    static OCProjectIconLoader *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[OCProjectIconLoader alloc] init]; });
    return inst;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _mem = [[NSCache alloc] init];
    _mem.countLimit = 128;
    _failed = [NSMutableSet set];
    _inflight = [NSMutableDictionary dictionary];
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    cfg.timeoutIntervalForRequest = 10.0;
    _session = [NSURLSession sessionWithConfiguration:cfg];
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    _diskDir = [caches URLByAppendingPathComponent:@"project-icons" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:_diskDir withIntermediateDirectories:YES attributes:nil error:nil];
    return self;
}

- (void)setServerBaseURL:(nullable NSString *)baseURL username:(nullable NSString *)username password:(nullable NSString *)password {
    _baseURL = [baseURL copy];
    _username = [username copy];
    _password = [password copy];
}

- (nullable UIImage *)cachedIconForKey:(NSString *)key {
    if (key.length == 0) return nil;
    return [_mem objectForKey:key];
}

- (BOOL)isBuiltInOpenCodeProject:(nullable NSString *)pid {
    if (pid.length == 0) return NO;
    return [pid hasPrefix:@"012780c4"] || [pid hasPrefix:@"476fbfe6"] || [pid hasPrefix:@"4b0ea68d"];
}

- (void)loadIconForProjectId:(nullable NSString *)projectId
                     iconURL:(nullable NSString *)iconURL
                iconOverride:(nullable NSString *)iconOverride
                   iconColor:(nullable NSString *)iconColor
                  completion:(void (^)(UIImage * _Nullable, NSString * _Nullable))completion {
    // Precedence matching ProjectMark.avatarSource:
    // 1) override -> URL, 2) non-empty color -> initial tile, 3) built-in OpenCode IDs, 4) iconURL
    NSString *source = nil;
    if (iconOverride.length > 0) {
        source = iconOverride;
    } else if (iconColor.length > 0) {
        completion(nil, nil);
        return;
    } else if ([self isBuiltInOpenCodeProject:projectId]) {
        source = @"builtin://opencode";
    } else if (iconURL.length > 0) {
        source = iconURL;
    }
    if (source.length == 0) {
        completion(nil, nil);
        return;
    }
    if ([source isEqualToString:@"builtin://opencode"] || [source containsString:@"opencode.ai/favicon"]) {
        UIImage *mark = [UIImage imageNamed:@"OpenCodeAppMark"];
        completion(mark, @"builtin://opencode");
        return;
    }

    NSString *key = OCSHA256Hex(source);
    UIImage *cached = [_mem objectForKey:key];
    if (cached) { completion(cached, key); return; }
    if ([_failed containsObject:key]) { completion(nil, key); return; }

    // Data URI (base64 or UTF-8)
    if ([source hasPrefix:@"data:image/"]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSData *raw = nil;
            NSRange b64 = [source rangeOfString:@";base64,"];
            if (b64.location != NSNotFound) {
                raw = [[NSData alloc] initWithBase64EncodedString:[source substringFromIndex:NSMaxRange(b64)] options:NSDataBase64DecodingIgnoreUnknownCharacters];
            } else {
                NSRange comma = [source rangeOfString:@","];
                if (comma.location != NSNotFound) {
                    NSString *dec = [[source substringFromIndex:comma.location + 1] stringByRemovingPercentEncoding];
                    raw = [dec dataUsingEncoding:NSUTF8StringEncoding];
                }
            }
            UIImage *img = OCDecodeImageData(raw);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (img) [self->_mem setObject:img forKey:key];
                else [self->_failed addObject:key];
                completion(img, key);
            });
        });
        return;
    }

    // Check disk cache
    NSURL *diskFile = [_diskDir URLByAppendingPathComponent:[key stringByAppendingString:@".png"]];
    if ([NSFileManager.defaultManager fileExistsAtPath:diskFile.path]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSData *d = [NSData dataWithContentsOfURL:diskFile];
            UIImage *img = d ? [UIImage imageWithData:d scale:2.0] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (img) [self->_mem setObject:img forKey:key];
                completion(img, key);
            });
        });
        return;
    }

    // Resolve URL (/path -> server origin, http(s) -> direct)
    NSString *resolved = nil;
    BOOL sendAuth = NO;
    if ([source hasPrefix:@"/"] && _baseURL.length > 0) {
        NSString *origin = [OCTransport normalizeOrigin:_baseURL];
        if (origin) { resolved = [origin stringByAppendingString:source]; sendAuth = YES; }
    } else if ([source hasPrefix:@"http://"] || [source hasPrefix:@"https://"]) {
        resolved = source;
        if (_baseURL.length > 0) {
            NSString *o1 = [OCTransport normalizeOrigin:_baseURL];
            NSString *o2 = [OCTransport normalizeOrigin:source];
            sendAuth = (o1 && o2 && [o1 isEqualToString:o2]);
        }
    }
    NSURL *url = resolved ? [NSURL URLWithString:resolved] : nil;
    if (!url) { [_failed addObject:key]; completion(nil, key); return; }

    @synchronized (_inflight) {
        if (_inflight[key]) { [_inflight[key] addObject:[completion copy]]; return; }
        _inflight[key] = [NSMutableArray arrayWithObject:[completion copy]];
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:@"image/png,image/webp,image/jpeg,image/*;q=0.8" forHTTPHeaderField:@"Accept"];
    if (sendAuth && _password.length > 0) {
        NSString *u = _username.length > 0 ? _username : @"opencode";
        NSString *b64 = [[[NSString stringWithFormat:@"%@:%@", u, _password] dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
        [req setValue:[@"Basic " stringByAppendingString:b64] forHTTPHeaderField:@"Authorization"];
    }

    [[_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        (void)err;
        NSInteger st = [resp isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
        UIImage *img = (st >= 200 && st < 300) ? OCDecodeImageData(data) : nil;
        if (img) {
            NSData *png = UIImagePNGRepresentation(img);
            if (png) [png writeToURL:diskFile atomically:YES];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (img) [self->_mem setObject:img forKey:key];
            else if (st >= 400 && st < 500) [self->_failed addObject:key];
            NSArray *cbs = nil;
            @synchronized (self->_inflight) {
                cbs = [self->_inflight[key] copy];
                [self->_inflight removeObjectForKey:key];
            }
            for (void (^cb)(UIImage *, NSString *) in cbs) cb(img, key);
        });
    }] resume];
}
@end