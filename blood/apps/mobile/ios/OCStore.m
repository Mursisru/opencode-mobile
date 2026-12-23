#import "OCStore.h"
#import "BloodApp.h"
#import "OCKeychain.h"
#import "OCProjectIconLoader.h"
#import "OCTheme.h"
#import "OCTransport.h"

NSNotificationName const OCStoreDidChangeNotification = @"OCStoreDidChangeNotification";

static NSString *OCStr(id val) {
    return [val isKindOfClass:NSString.class] ? val : @"";
}

@interface OCServer ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCServer
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _serverId = OCStr(d[@"id"]);
    _name = OCStr(d[@"name"]);
    _url = OCStr(d[@"url"]);
    _username = OCStr(d[@"username"]).length > 0 ? OCStr(d[@"username"]) : @"opencode";
    _defaultDirectory = OCStr(d[@"default_directory"]);
    _version = OCStr(d[@"version"]);
    return self;
}
- (NSString *)displayHost {
    NSURLComponents *c = [NSURLComponents componentsWithString:_url];
    if (!c.host) return _url;
    return c.port ? [NSString stringWithFormat:@"%@:%@", c.host, c.port] : c.host;
}
- (BOOL)isSecure { return [_url.lowercaseString hasPrefix:@"https://"]; }
@end

@interface OCSession ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCSession
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _sessionId = OCStr(d[@"id"]);
    _projectId = OCStr(d[@"project_id"]);
    _title = OCStr(d[@"title"]).length > 0 ? OCStr(d[@"title"]) : @"Untitled session";
    _directory = OCStr(d[@"directory"]);
    _repoName = OCStr(d[@"repo_name"]);
    _updatedMs = [d[@"updated_ms"] unsignedLongLongValue];
    _pinned = [d[@"pinned"] boolValue];
    _hidden = [d[@"hidden"] boolValue];
    _muted = [d[@"muted"] boolValue];
    _running = [d[@"running"] boolValue];
    _unread = [d[@"unread"] boolValue];
    _attention = [d[@"attention"] boolValue];
    _modelProvider = OCStr(d[@"model_provider"]);
    _modelId = OCStr(d[@"model_id"]);
    _modelVariant = OCStr(d[@"model_variant"]);
    _agent = OCStr(d[@"agent"]);
    _revertMessageId = OCStr(d[@"revert_message_id"]);
    _iconColor = OCStr(d[@"icon_color"]);
    _iconURL = OCStr(d[@"icon_url"]);
    _iconOverride = OCStr(d[@"icon_override"]);
    return self;
}
@end

@interface OCToolPart ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCToolPart
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _toolId = OCStr(d[@"id"]);
    _name = OCStr(d[@"name"]);
    _status = OCStr(d[@"status"]);
    _detail = OCStr(d[@"detail"]);
    _filePath = OCStr(d[@"file_path"]);
    _inputJSON = OCStr(d[@"input_json"]);
    _output = OCStr(d[@"output"]);
    _error = OCStr(d[@"error"]);
    _diff = OCStr(d[@"diff"]);
    _additions = [d[@"additions"] unsignedLongLongValue];
    _deletions = [d[@"deletions"] unsignedLongLongValue];
    _hasExit = [d[@"has_exit"] boolValue];
    _exitCode = [d[@"exit_code"] longLongValue];
    _isCreated = [d[@"is_created"] boolValue];
    _childSessionId = OCStr(d[@"child_session_id"]);
    return self;
}
@end

@interface OCMessageAttachment ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCMessageAttachment
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _uri = OCStr(d[@"uri"]);
    _name = OCStr(d[@"name"]);
    _mime = OCStr(d[@"mime"]);
    _dataBase64 = OCStr(d[@"data"]);
    _isImage = [d[@"is_image"] boolValue];
    return self;
}
@end

static NSString *OCEncodeComponent(NSString *value) {
    static NSCharacterSet *unreserved;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        unreserved = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._~-"];
    });
    return [value stringByAddingPercentEncodingWithAllowedCharacters:unreserved];
}

static NSString *OCFileReadPath(NSString *source, NSString *directory) {
    if (!directory.length) return nil;
    NSString *path = source;
    if ([source hasPrefix:@"file://"]) path = [NSURL URLWithString:source].path;
    else if ([source hasPrefix:@"sandbox:"]) path = [source substringFromIndex:@"sandbox:".length];
    NSString *prefix = [directory hasSuffix:@"/"] ? directory : [directory stringByAppendingString:@"/"];
    if ([path hasPrefix:prefix]) path = [path substringFromIndex:prefix.length];
    if (!path.length || [path hasPrefix:@"/"] || [path containsString:@".."] || [path containsString:@"\\"]) return nil;

    NSMutableArray<NSString *> *segments = [NSMutableArray array];
    for (NSString *part in [path componentsSeparatedByString:@"/"]) {
        if ([part isEqualToString:@"."]) continue;
        if (!part.length) return nil;
        [segments addObject:OCEncodeComponent(part)];
    }
    if (!segments.count) return nil;
    return [NSString stringWithFormat:@"/api/fs/read/%@?location%%5Bdirectory%%5D=%@",
            [segments componentsJoinedByString:@"/"], OCEncodeComponent(directory)];
}

static const NSUInteger OCImageByteLimit = 25 * 1024 * 1024;

static UIImage *OCPreparedImage(NSData *data) {
    if (!data.length || data.length > OCImageByteLimit) return nil;
    UIImage *image = [UIImage imageWithData:data];
    return [image imageByPreparingForDisplay] ?: image;
}

static UIImage *OCBase64Image(NSString *source) {
    NSUInteger start = 0;
    if ([source hasPrefix:@"data:image/"]) {
        NSRange comma = [source rangeOfString:@","];
        if (comma.location == NSNotFound || ![[source substringToIndex:comma.location] hasSuffix:@";base64"]) return nil;
        start = NSMaxRange(comma);
    }
    if (source.length - start > (OCImageByteLimit + 2) / 3 * 4) return nil;
    return OCPreparedImage([[NSData alloc] initWithBase64EncodedString:[source substringFromIndex:start] options:0]);
}

static NSCache<NSArray *, UIImage *> *OCAttachmentImageCache(void) {
    static NSCache<NSArray *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 96;
        cache.totalCostLimit = 48 * 1024 * 1024;
    });
    return cache;
}

static NSString *OCAttachmentCacheKey(OCMessageAttachment *att) {
    if (att.uri.length > 0) return att.uri;
    if (att.name.length > 0) return [@"name:" stringByAppendingString:att.name];
    return [NSString stringWithFormat:@"b64:%lu:%lu", (unsigned long)att.dataBase64.length, (unsigned long)att.dataBase64.hash];
}

static void OCCacheImage(UIImage *img, NSArray *key) {
    NSUInteger cost = (NSUInteger)(img.size.width * img.scale * img.size.height * img.scale * 4.0);
    [OCAttachmentImageCache() setObject:img forKey:key cost:MAX((NSUInteger)1, cost)];
}

@interface OCTranscriptItem ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCTranscriptItem
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _itemId = OCStr(d[@"id"]);
    _kind = OCStr(d[@"kind"]);
    _text = OCStr(d[@"text"]);
    NSMutableArray *files = [NSMutableArray array];
    for (id fd in ([d[@"files"] isKindOfClass:NSArray.class] ? d[@"files"] : @[])) {
        if ([fd isKindOfClass:NSDictionary.class]) [files addObject:[[OCMessageAttachment alloc] initWithDict:fd]];
    }
    _files = [files copy];
    _errorMessage = OCStr(d[@"error_message"]);
    _streaming = [d[@"streaming"] boolValue];
    _shellCommand = OCStr(d[@"shell_command"]);
    _shellStatus = OCStr(d[@"shell_status"]);
    _modelId = OCStr(d[@"model_id"]);
    _modelVariant = OCStr(d[@"model_variant"]);
    NSMutableArray *tools = [NSMutableArray array];
    for (id td in ([d[@"tools"] isKindOfClass:NSArray.class] ? d[@"tools"] : @[])) {
        if ([td isKindOfClass:NSDictionary.class]) [tools addObject:[[OCToolPart alloc] initWithDict:td]];
    }
    _tools = [tools copy];
    return self;
}
@end

@interface OCPermission ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCPermission
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _permissionId = OCStr(d[@"id"]);
    _sessionId = OCStr(d[@"session_id"]);
    _action = OCStr(d[@"action"]);
    _message = OCStr(d[@"message"]);
    _resources = [d[@"resources"] isKindOfClass:NSArray.class] ? d[@"resources"] : @[];
    _saveScopes = [d[@"save"] isKindOfClass:NSArray.class] ? d[@"save"] : @[];
    return self;
}
@end

@interface OCModelOption ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCFormOption
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _value = OCStr(d[@"value"]); _label = OCStr(d[@"label"]); _desc = OCStr(d[@"description"]);
    return self;
}
@end
@implementation OCFormField
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _key = OCStr(d[@"key"]); _fieldType = OCStr(d[@"field_type"]); _title = OCStr(d[@"title"]); _desc = OCStr(d[@"description"]);
    NSMutableArray *opts = [NSMutableArray array];
    for (id o in ([d[@"options"] isKindOfClass:NSArray.class] ? d[@"options"] : @[])) {
        if ([o isKindOfClass:NSDictionary.class]) [opts addObject:[[OCFormOption alloc] initWithDict:o]];
    }
    _options = [opts copy];
    return self;
}
@end
@implementation OCFormReq
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _formId = OCStr(d[@"id"]); _sessionId = OCStr(d[@"session_id"]); _title = OCStr(d[@"title"]);
    NSMutableArray *fs = [NSMutableArray array];
    for (id f in ([d[@"fields"] isKindOfClass:NSArray.class] ? d[@"fields"] : @[])) {
        if ([f isKindOfClass:NSDictionary.class]) [fs addObject:[[OCFormField alloc] initWithDict:f]];
    }
    _fields = [fs copy];
    return self;
}
@end

@implementation OCModelOption
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _modelId = OCStr(d[@"id"]);
    _providerId = OCStr(d[@"provider_id"]);
    _canonicalProvider = OCStr(d[@"canonical_provider"]);
    _name = OCStr(d[@"name"]);
    _shortName = OCStr(d[@"short_name"]);
    _providerTitle = OCStr(d[@"provider_title"]);
    _variants = [d[@"variants"] isKindOfClass:NSArray.class] ? d[@"variants"] : @[];
    return self;
}
- (NSString *)fullKey { return [NSString stringWithFormat:@"%@/%@", _providerId, _modelId]; }
@end

@interface OCAgentOption ()
- (instancetype)initWithDict:(NSDictionary *)d;
@end
@implementation OCAgentOption
- (instancetype)initWithDict:(NSDictionary *)d {
    if (!(self = [super init])) return nil;
    _agentId = OCStr(d[@"id"]);
    _name = OCStr(d[@"name"]);
    _desc = OCStr(d[@"description"]);
    _mode = OCStr(d[@"mode"]);
    return self;
}
@end

static __weak OCStore *OCCurrentStore;

@implementation OCStore {
    uint64_t _handle;
    NSURL *_snapshotURL;
    OCTransport *_transport;
    BOOL _notifyScheduled;
    BOOL _sseDirty;
}

+ (nullable instancetype)current { return OCCurrentStore; }

- (instancetype)initWithSnapshotURL:(NSURL *)url {
    if (!(self = [super init])) return nil;
    OCCurrentStore = self;
    _snapshotURL = url;
    _transport = [[OCTransport alloc] init];
    __weak typeof(self) ws = self;
    _transport.onSSELine = ^(NSData *lineData) {
        [ws feedSSELine:lineData];
    };
    _transport.onSSEStatus = ^(BOOL connected, NSString *err) {
        [ws feedSSEStatus:connected error:err];
    };
    NSData *saved = [NSData dataWithContentsOfURL:url];
    _handle = blood_app_open(saved.bytes, saved.length);
    if (!_handle) _handle = blood_app_open(NULL, 0);
    [self reloadState];
    [self drainEffects];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appDidBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)appDidBecomeActive {
    if (_activeServerId.length > 0 && !_sseConnected && !_connecting) {
        [self reconnect];
    }
}

- (void)dealloc {
    [_transport disconnectSSE];
    if (_handle) blood_app_close(_handle);
}

- (NSData *)readBytesWithFn:(uint64_t (*)(uint64_t, uint8_t *, size_t))fn {
    if (!_handle) return nil;
    NSMutableData *buf = [NSMutableData dataWithLength:32768];
    uint64_t n = fn(_handle, buf.mutableBytes, buf.length);
    if (n == 0) return nil;
    if (n > buf.length) {
        buf.length = n;
        n = fn(_handle, buf.mutableBytes, buf.length);
    }
    if (n == 0 || n > buf.length) return nil;
    buf.length = n;
    return buf;
}

- (void)reloadState {
    NSData *data = [self readBytesWithFn:blood_app_state_json];
    if (!data) return;
    NSDictionary *r = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![r isKindOfClass:NSDictionary.class]) return;

    NSMutableArray *srvs = [NSMutableArray array];
    for (id d in ([r[@"servers"] isKindOfClass:NSArray.class] ? r[@"servers"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [srvs addObject:[[OCServer alloc] initWithDict:d]];
    }
    _servers = [srvs copy];
    _activeServerId = OCStr(r[@"active_server_id"]);
    _appearance = (OCAppearance)[r[@"appearance"] integerValue];
    _themeId = OCStr(r[@"theme_id"]).length > 0 ? OCStr(r[@"theme_id"]) : @"system";
    [OCTheme setCurrentThemeId:_themeId];
    _returnSends = r[@"return_sends"] ? [r[@"return_sends"] boolValue] : YES;
    _hapticsEnabled = r[@"haptics_enabled"] ? [r[@"haptics_enabled"] boolValue] : YES;
    _openAtLaunch = OCStr(r[@"open_at_launch"]).length > 0 ? OCStr(r[@"open_at_launch"]) : @"last";
    _defaultAgent = OCStr(r[@"default_agent"]);
    _favoriteModels = [r[@"favorite_models"] isKindOfClass:NSArray.class] ? r[@"favorite_models"] : @[];
    _recentModels = [r[@"recent_models"] isKindOfClass:NSArray.class] ? r[@"recent_models"] : @[];
    _hiddenModels = [r[@"hidden_models"] isKindOfClass:NSArray.class] ? r[@"hidden_models"] : @[];
    _hiddenProviders = [r[@"hidden_providers"] isKindOfClass:NSArray.class] ? r[@"hidden_providers"] : @[];
    _expAgentSelection = r[@"exp_agent_selection"] ? [r[@"exp_agent_selection"] boolValue] : NO;
    _expHideModels = [r[@"exp_hide_models"] boolValue];
    _expSoundEffects = [r[@"exp_sound_effects"] boolValue];
    _connecting = [r[@"connecting"] boolValue];
    _connected = [r[@"connected"] boolValue];
    _sseConnected = [r[@"sse_connected"] boolValue];
    _connectionStatus = OCStr(r[@"connection_status"]);
    _errorBanner = OCStr(r[@"error_banner"]);
    _loadingSessions = [r[@"loading_sessions"] boolValue];
    _loadingMessages = [r[@"loading_messages"] boolValue];
    _loadingArchived = [r[@"loading_archived"] boolValue];
    _pairingBusy = [r[@"pairing_busy"] boolValue];
    _pairingError = OCStr(r[@"pairing_error"]);
    _groupBy = OCStr(r[@"group_by"]).length > 0 ? OCStr(r[@"group_by"]) : @"status";
    _showTime = r[@"show_time"] ? [r[@"show_time"] boolValue] : YES;
    _showProject = [r[@"show_project"] boolValue];
    _showCount = r[@"show_count"] ? [r[@"show_count"] boolValue] : YES;
    _detailLevel = OCStr(r[@"detail_level"]).length > 0 ? OCStr(r[@"detail_level"]) : @"compact";
    _searchQuery = OCStr(r[@"search_query"]);
    _activeSessionId = OCStr(r[@"active_session_id"]);

    NSMutableArray *sess = [NSMutableArray array];
    for (id d in ([r[@"sessions"] isKindOfClass:NSArray.class] ? r[@"sessions"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [sess addObject:[[OCSession alloc] initWithDict:d]];
    }
    _sessions = [sess copy];
    _pinnedIds = [r[@"pinned_ids"] isKindOfClass:NSArray.class] ? r[@"pinned_ids"] : @[];

    NSMutableArray *arch = [NSMutableArray array];
    for (id d in ([r[@"archived_sessions"] isKindOfClass:NSArray.class] ? r[@"archived_sessions"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [arch addObject:[[OCSession alloc] initWithDict:d]];
    }
    _archivedSessions = [arch copy];

    NSMutableArray *msgs = [NSMutableArray array];
    for (id d in ([r[@"messages"] isKindOfClass:NSArray.class] ? r[@"messages"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [msgs addObject:[[OCTranscriptItem alloc] initWithDict:d]];
    }
    _messages = [msgs copy];

    NSMutableArray *mods = [NSMutableArray array];
    for (id d in ([r[@"models"] isKindOfClass:NSArray.class] ? r[@"models"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [mods addObject:[[OCModelOption alloc] initWithDict:d]];
    }
    _models = [mods copy];

    NSMutableArray *ags = [NSMutableArray array];
    for (id d in ([r[@"agents"] isKindOfClass:NSArray.class] ? r[@"agents"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [ags addObject:[[OCAgentOption alloc] initWithDict:d]];
    }
    _agents = [ags copy];

    OCServer *actSrv = [self activeServer];
    if (actSrv) {
        [OCProjectIconLoader.shared setServerBaseURL:actSrv.url username:actSrv.username password:[OCKeychain passwordForServer:actSrv.serverId]];
    }

    NSMutableArray *perms = [NSMutableArray array];
    for (id d in ([r[@"permissions"] isKindOfClass:NSArray.class] ? r[@"permissions"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [perms addObject:[[OCPermission alloc] initWithDict:d]];
    }
    _permissions = [perms copy];

    NSMutableArray *fms = [NSMutableArray array];
    for (id d in ([r[@"forms"] isKindOfClass:NSArray.class] ? r[@"forms"] : @[])) {
        if ([d isKindOfClass:NSDictionary.class]) [fms addObject:[[OCFormReq alloc] initWithDict:d]];
    }
    _forms = [fms copy];
    _serverTmpDir = OCStr(r[@"server_tmp_dir"]);
}

- (void)persistSnapshot {
    NSData *data = [self readBytesWithFn:blood_app_snapshot];
    if (data && _snapshotURL) [data writeToURL:_snapshotURL options:NSDataWritingAtomic error:nil];
}

- (void)notifyNow {
    [self reloadState];
    [self drainEffects];
    [NSNotificationCenter.defaultCenter postNotificationName:OCStoreDidChangeNotification object:self];
}

- (void)scheduleCoalescedNotify {
    if (_notifyScheduled) { _sseDirty = YES; return; }
    _notifyScheduled = YES;
    _sseDirty = NO;
    [self notifyNow];
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.065 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        OCStore *ss = ws;
        if (!ss) return;
        ss->_notifyScheduled = NO;
        if (ss->_sseDirty) {
            ss->_sseDirty = NO;
            [ss notifyNow];
        }
    });
}

- (void)drainEffects {
    NSData *data = [self readBytesWithFn:blood_app_take_effects];
    if (!data) return;
    NSArray *cmds = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![cmds isKindOfClass:NSArray.class]) return;

    for (NSDictionary *cmd in cmds) {
        if (![cmd isKindOfClass:NSDictionary.class]) continue;
        NSString *kind = OCStr(cmd[@"kind"]);
        NSString *serverId = OCStr(cmd[@"server_id"]);
        if ([kind isEqualToString:@"sse_disconnect"]) {
            [_transport disconnectSSE];
            continue;
        }
        OCServer *srv = [self serverWithId:serverId];
        if (!srv) continue;
        NSString *pw = [OCKeychain passwordForServer:srv.serverId];
        if ([kind isEqualToString:@"sse_connect"]) {
            [_transport connectSSEWithBaseURL:srv.url username:srv.username password:pw];
        } else if ([kind isEqualToString:@"http"]) {
            NSString *tag = OCStr(cmd[@"tag"]);
            NSString *method = OCStr(cmd[@"method"]);
            NSString *path = OCStr(cmd[@"path"]);
            NSString *body = OCStr(cmd[@"body"]);
            NSString *sessionId = OCStr(cmd[@"session_id"]);
            NSString *targetId = OCStr(cmd[@"target_id"]);
            __weak typeof(self) ws = self;
            [_transport performHTTPWithBaseURL:srv.url username:srv.username password:pw method:method path:path body:(body.length > 0 ? body : nil) completion:^(NSInteger status, NSData *respData) {
                OCStore *ss = ws;
                if (!ss || !ss->_handle) return;
                if (![ss->_activeServerId isEqualToString:serverId]) return;
                NSData *tD = [tag dataUsingEncoding:NSUTF8StringEncoding];
                NSData *sD = [sessionId dataUsingEncoding:NSUTF8StringEncoding];
                NSData *tgD = [targetId dataUsingEncoding:NSUTF8StringEncoding];
                uint32_t flags = blood_app_http_result(ss->_handle, tD.bytes, tD.length, sD.bytes, sD.length, tgD.bytes, tgD.length, (uint32_t)status, respData.bytes, respData.length);
                if (flags & 1) [ss notifyNow];
                if (flags & 2) [ss persistSnapshot];
            }];
        }
    }
}

- (void)feedSSELine:(NSData *)lineData {
    if (!_handle || lineData.length == 0) return;
    uint32_t flags = blood_app_sse_line(_handle, lineData.bytes, lineData.length);
    if (flags & 1) [self scheduleCoalescedNotify];
}

- (void)feedSSEStatus:(BOOL)connected error:(nullable NSString *)err {
    if (!_handle) return;
    NSData *eD = err.length > 0 ? [err dataUsingEncoding:NSUTF8StringEncoding] : nil;
    uint32_t flags = blood_app_sse_status(_handle, connected, eD.bytes, eD.length);
    if (flags & 1) [self notifyNow];
}

- (void)dispatchAction:(NSString *)kind arg:(nullable NSDictionary *)arg {
    if (!_handle) return;
    NSData *kD = [kind dataUsingEncoding:NSUTF8StringEncoding];
    NSData *aD = arg ? [NSJSONSerialization dataWithJSONObject:arg options:0 error:nil] : nil;
    uint32_t flags = blood_app_action(_handle, kD.bytes, kD.length, aD.bytes, aD.length);
    if (flags & 1) [self notifyNow];
    if (flags & 2) [self persistSnapshot];
}

- (nullable OCServer *)activeServer { return [self serverWithId:_activeServerId]; }
- (nullable OCServer *)serverWithId:(NSString *)serverId {
    for (OCServer *s in _servers) { if ([s.serverId isEqualToString:serverId]) return s; }
    return nil;
}
- (nullable OCSession *)activeSession {
    for (OCSession *s in _sessions) { if ([s.sessionId isEqualToString:_activeSessionId]) return s; }
    return nil;
}
- (NSArray<OCPermission *> *)activePermissions {
    NSMutableArray *out = [NSMutableArray array];
    for (OCPermission *p in _permissions) {
        if ([p.sessionId isEqualToString:_activeSessionId]) [out addObject:p];
    }
    return out;
}
- (NSArray<OCFormReq *> *)activeForms {
    NSMutableArray *out = [NSMutableArray array];
    for (OCFormReq *f in _forms) {
        if ([f.sessionId isEqualToString:_activeSessionId]) [out addObject:f];
    }
    return out;
}
- (BOOL)hasUnreadOrAttention {
    for (OCSession *s in _sessions) { if (s.unread || s.attention) return YES; }
    return NO;
}
- (UIUserInterfaceStyle)userInterfaceStyle {
    switch (_appearance) {
        case OCAppearanceDark: return UIUserInterfaceStyleDark;
        case OCAppearanceLight: return UIUserInterfaceStyleLight;
        default: return UIUserInterfaceStyleUnspecified;
    }
}

- (void)saveAndConnectServerId:(nullable NSString *)serverId name:(NSString *)name url:(NSString *)url username:(NSString *)username password:(nullable NSString *)password {
    NSString *origin = [OCTransport normalizeOrigin:url] ?: url;
    NSString *sid = serverId.length > 0 ? serverId : origin;
    if (password != nil) {
        [OCKeychain setPassword:password forServer:sid];
    }
    NSString *cleanName = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (cleanName.length == 0) {
        NSURLComponents *c = [NSURLComponents componentsWithString:origin];
        NSString *host = c.host ?: origin;
        if ([host hasSuffix:@".ts.net"] || [host hasSuffix:@".local"]) {
            cleanName = [host componentsSeparatedByString:@"."].firstObject ?: host;
        } else {
            cleanName = c.port ? [NSString stringWithFormat:@"%@:%@", host, c.port] : host;
        }
    }
    [self dispatchAction:@"save_and_connect_server" arg:@{
        @"id": sid,
        @"name": cleanName,
        @"url": origin,
        @"username": username.length > 0 ? username : @"opencode",
    }];
}

- (void)selectServer:(NSString *)serverId { [self dispatchAction:@"select_server" arg:@{@"id": serverId ?: @""}]; }
- (void)disconnectServer { [self dispatchAction:@"disconnect_server" arg:nil]; }
- (void)deleteServer:(NSString *)serverId {
    [OCKeychain deletePasswordForServer:serverId];
    [self dispatchAction:@"delete_server" arg:@{@"id": serverId ?: @""}];
}
- (void)reconnect { [self dispatchAction:@"reconnect" arg:nil]; }

- (void)redeemPairingString:(NSString *)rawInput {
    OCPairingPayload *payload = [OCTransport parsePairingInput:rawInput];
    if (!payload) {
        [self dispatchAction:@"set_pairing_state" arg:@{@"busy": @NO, @"error": @"Not a valid OpenCode pairing link."}];
        return;
    }
    [self dispatchAction:@"set_pairing_state" arg:@{@"busy": @YES, @"error": @""}];
    __weak typeof(self) ws = self;
    [_transport redeemPairing:payload completion:^(OCPairingResult *res, NSString *err) {
        OCStore *ss = ws;
        if (!ss) return;
        if (err || !res) {
            [ss dispatchAction:@"set_pairing_state" arg:@{@"busy": @NO, @"error": err ?: @"Pairing failed."}];
            return;
        }
        [ss saveAndConnectServerId:nil name:(res.name ?: @"") url:res.origin username:@"opencode" password:res.token];
    }];
}

- (void)refreshSessions { [self dispatchAction:@"refresh_sessions" arg:nil]; }
- (void)selectSession:(NSString *)sessionId { [self dispatchAction:@"select_session" arg:@{@"id": sessionId ?: @""}]; }
- (void)newSession { [self dispatchAction:@"new_session" arg:nil]; }
- (void)newSessionInDirectory:(nullable NSString *)directory { [self dispatchAction:@"new_session" arg:(directory.length > 0 ? @{@"directory": directory} : nil)]; }
- (void)sendPrompt:(NSString *)text { [self sendPrompt:text fileURIs:nil]; }
- (void)sendPrompt:(NSString *)text fileURIs:(nullable NSArray<NSString *> *)fileURIs {
    NSMutableArray *files = [NSMutableArray arrayWithCapacity:fileURIs.count];
    for (NSString *uri in fileURIs) [files addObject:@{@"uri": uri}];
    [self sendPrompt:text files:files delivery:nil];
}

- (void)sendPrompt:(NSString *)text files:(nullable NSArray<NSDictionary<NSString *, NSString *> *> *)files delivery:(nullable NSString *)delivery {
    uint64_t nowMs = (uint64_t)(NSDate.date.timeIntervalSince1970 * 1000.0);
    NSMutableDictionary *arg = [@{@"text": text ?: @"", @"now_ms": @(nowMs)} mutableCopy];
    if (files.count) arg[@"files"] = files;
    if (delivery.length) arg[@"delivery"] = delivery;
    [self dispatchAction:@"send_prompt" arg:arg];
}

- (void)uploadFileData:(NSData *)data fileName:(NSString *)fileName directory:(NSString *)directory completion:(void (^)(NSString * _Nullable))completion {
    _lastUploadError = nil;
    if (!_serverTmpDir.length) {
        _lastUploadError = @"This server doesn't support file attachments.";
        completion(nil);
        return;
    }
    OCServer *srv = self.activeServer;
    if (!srv || !data.length) { completion(nil); return; }
    NSString *cleanName = fileName.lastPathComponent.length ? fileName.lastPathComponent : @"upload.bin";
    NSString *remotePath = [[_serverTmpDir stringByAppendingPathComponent:@"uploads"]
                            stringByAppendingPathComponent:NSUUID.UUID.UUIDString.lowercaseString];
    remotePath = [remotePath stringByAppendingPathComponent:cleanName];
    NSString *path = [NSString stringWithFormat:@"/api/experimental/fs/write?location%%5Bdirectory%%5D=%@&path=%@",
                      OCEncodeComponent(directory), OCEncodeComponent(remotePath)];
    // Every attempt writes the same bytes to the same server and path.
    [self uploadData:data server:srv path:path attempt:1 completion:^(NSInteger status, NSData *response) {
        self->_lastUploadError = nil;
        if (status < 200 || status >= 300 || ![self.activeServerId isEqualToString:srv.serverId]) {
            completion(nil);
            return;
        }
        id payload = [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL];
        NSDictionary *outer = [payload isKindOfClass:NSDictionary.class] ? payload : nil;
        NSDictionary *inner = [outer[@"data"] isKindOfClass:NSDictionary.class] ? outer[@"data"] : outer;
        NSString *saved = OCStr(inner[@"path"]);
        NSString *uri = [NSURL fileURLWithPath:(saved.length ? saved : remotePath) isDirectory:NO].absoluteString;
        UIImage *image = OCPreparedImage(data);
        if (image) {
            OCCacheImage(image, @[srv.serverId, directory, uri]);
            OCCacheImage(image, @[srv.serverId, directory, [@"name:" stringByAppendingString:cleanName]]);
        }
        completion(uri);
    }];
}

- (void)uploadData:(NSData *)data server:(OCServer *)server path:(NSString *)path attempt:(NSUInteger)attempt
        completion:(void (^)(NSInteger, NSData *))completion {
    if (![self.activeServerId isEqualToString:server.serverId]) { completion(0, NSData.data); return; }
    NSString *pw = [OCKeychain passwordForServer:server.serverId];
    [_transport uploadOctetStreamWithBaseURL:server.url username:server.username password:pw path:path data:data completion:^(NSInteger status, NSData *response) {
        if (attempt < 3 && (status == 0 || status >= 500)) {
            NSTimeInterval delay = attempt == 1 ? 0.5 : 1.5;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self uploadData:data server:server path:path attempt:attempt + 1 completion:completion];
            });
            return;
        }
        completion(status, response);
    }];
}

- (NSString *)imageDirectory {
    NSString *directory = self.activeSession.directory;
    return directory.length ? directory : (self.activeServer.defaultDirectory ?: @"");
}

- (nullable UIImage *)cachedImageForAttachment:(OCMessageAttachment *)att {
    if (!att) return nil;
    NSArray *key = @[_activeServerId, self.imageDirectory, OCAttachmentCacheKey(att)];
    UIImage *hit = [OCAttachmentImageCache() objectForKey:key];
    if (hit) return hit;
    UIImage *image = nil;
    if (att.dataBase64.length) image = OCBase64Image(att.dataBase64);
    else if ([att.uri hasPrefix:@"data:image/"]) image = OCBase64Image(att.uri);
    if (image) OCCacheImage(image, key);
    return image;
}

- (void)loadImageForAttachment:(OCMessageAttachment *)att completion:(void (^)(UIImage * _Nullable))completion {
    UIImage *cached = [self cachedImageForAttachment:att];
    if (cached || !att.uri.length) { completion(cached); return; }
    [self loadImageForSource:att.uri completion:completion];
}

- (void)loadImageForSource:(NSString *)source completion:(void (^)(UIImage * _Nullable))completion {
    if (!source.length) { completion(nil); return; }
    NSString *directory = self.imageDirectory;
    NSArray *key = @[_activeServerId, directory, source];
    UIImage *cached = [OCAttachmentImageCache() objectForKey:key];
    if (cached) { completion(cached); return; }
    void (^finish)(UIImage *) = ^(UIImage *image) {
        if (image) OCCacheImage(image, key);
        completion(image);
    };
    if ([source hasPrefix:@"data:image/"]) {
        finish(OCBase64Image(source));
        return;
    }
    if ([source.lowercaseString hasPrefix:@"http://"] || [source.lowercaseString hasPrefix:@"https://"]) {
        NSURL *url = [NSURL URLWithString:source];
        if (!url) { completion(nil); return; }
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
            UIImage *image = !error && status >= 200 && status < 300 ? OCPreparedImage(data) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ finish(image); });
        }] resume];
        return;
    }

    OCServer *server = self.activeServer;
    if (!server) { completion(nil); return; }
    NSString *path;
    if ([source hasPrefix:@"media:"]) {
        NSString *hash = [source substringFromIndex:@"media:".length];
        NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
        if (hash.length != 64 || [hash rangeOfCharacterFromSet:hex.invertedSet].location != NSNotFound) { completion(nil); return; }
        path = [@"/api/experimental/media/" stringByAppendingString:hash];
    } else {
        path = OCFileReadPath(source, directory);
        if (!path) { completion(nil); return; }
    }
    NSString *pw = [OCKeychain passwordForServer:server.serverId];
    [_transport performHTTPWithBaseURL:server.url username:server.username password:pw method:@"GET" path:path body:nil completion:^(NSInteger status, NSData *data) {
        finish(status >= 200 && status < 300 ? OCPreparedImage(data) : nil);
    }];
}

- (void)interruptActiveSession { [self dispatchAction:@"interrupt" arg:nil]; }
- (void)togglePin:(NSString *)sessionId { [self dispatchAction:@"toggle_pin" arg:@{@"id": sessionId ?: @""}]; }
- (void)reorderPinnedSession:(NSString *)sessionId toIndex:(NSInteger)toIndex {
    [self dispatchAction:@"reorder_pin" arg:@{@"id": sessionId ?: @"", @"to_index": @(toIndex)}];
}
- (void)toggleHide:(NSString *)sessionId { [self dispatchAction:@"toggle_hide" arg:@{@"id": sessionId ?: @""}]; }
- (void)setSidebarPrefs:(NSDictionary *)prefs { [self dispatchAction:@"set_sidebar_prefs" arg:prefs]; }
- (void)renameSession:(NSString *)sessionId title:(NSString *)title { [self dispatchAction:@"rename_session" arg:@{@"id": sessionId ?: @"", @"title": title ?: @""}]; }
- (void)archiveSession:(NSString *)sessionId { [self dispatchAction:@"archive_session" arg:@{@"id": sessionId ?: @""}]; }
- (void)deleteSession:(NSString *)sessionId { [self dispatchAction:@"delete_session" arg:@{@"id": sessionId ?: @""}]; }
- (void)replyPermission:(NSString *)permissionId sessionId:(NSString *)sessionId decision:(NSString *)decision {
    [self replyPermission:permissionId sessionId:sessionId decision:decision message:nil];
}
- (void)replyPermission:(NSString *)permissionId sessionId:(NSString *)sessionId decision:(NSString *)decision message:(nullable NSString *)message {
    NSMutableDictionary *arg = [@{@"permission_id": permissionId ?: @"", @"session_id": sessionId ?: @"", @"decision": decision ?: @"once"} mutableCopy];
    if (message.length > 0) arg[@"message"] = message;
    [self dispatchAction:@"reply_permission" arg:arg];
}
- (void)replyForm:(NSString *)formId sessionId:(NSString *)sessionId fieldKey:(NSString *)fieldKey value:(NSString *)value {
    [self dispatchAction:@"reply_form" arg:@{@"form_id": formId ?: @"", @"session_id": sessionId ?: @"", @"field_key": fieldKey ?: @"", @"value": value ?: @""}];
}
- (void)cancelForm:(NSString *)formId sessionId:(NSString *)sessionId {
    [self dispatchAction:@"cancel_form" arg:@{@"form_id": formId ?: @"", @"session_id": sessionId ?: @""}];
}
- (void)selectModelProvider:(NSString *)providerId modelId:(NSString *)modelId variant:(nullable NSString *)variant {
    [self dispatchAction:@"select_model" arg:@{@"provider_id": providerId ?: @"", @"model_id": modelId ?: @"", @"variant": variant ?: @""}];
}
- (void)selectAgent:(NSString *)agentName { [self dispatchAction:@"select_agent" arg:@{@"agent": agentName ?: @""}]; }
- (void)forkSession:(nullable NSString *)sessionId { [self dispatchAction:@"fork_session" arg:(sessionId.length > 0 ? @{@"id": sessionId} : nil)]; }
- (void)compactSession:(nullable NSString *)sessionId { [self dispatchAction:@"compact_session" arg:(sessionId.length > 0 ? @{@"id": sessionId} : nil)]; }
- (void)stageRevertToMessage:(NSString *)messageId { [self dispatchAction:@"revert_stage" arg:@{@"message_id": messageId ?: @""}]; }
- (void)clearRevert { [self dispatchAction:@"revert_clear" arg:nil]; }
- (void)unarchiveSession:(NSString *)sessionId { [self dispatchAction:@"unarchive_session" arg:@{@"id": sessionId ?: @""}]; }
- (void)loadArchivedSessions { [self dispatchAction:@"load_archived" arg:nil]; }
- (void)toggleMute:(NSString *)sessionId { [self dispatchAction:@"toggle_mute" arg:@{@"id": sessionId ?: @""}]; }
- (void)toggleFavoriteModel:(NSString *)key { [self dispatchAction:@"toggle_favorite_model" arg:@{@"key": key ?: @""}]; }
- (void)toggleHiddenModel:(NSString *)key { [self dispatchAction:@"toggle_hidden_model" arg:@{@"key": key ?: @""}]; }
- (void)toggleHiddenProvider:(NSString *)providerId { [self dispatchAction:@"toggle_hidden_provider" arg:@{@"key": providerId ?: @""}]; }
- (void)setSearchQuery:(NSString *)query { [self dispatchAction:@"set_search" arg:@{@"query": query ?: @""}]; }
- (void)setAppearance:(OCAppearance)appearance { [self dispatchAction:@"set_appearance" arg:@{@"value": @(appearance)}]; }
- (void)clearError { [self dispatchAction:@"clear_error" arg:nil]; }
@end