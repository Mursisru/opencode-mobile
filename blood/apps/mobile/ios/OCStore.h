#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, OCAppearance) {
    OCAppearanceSystem = 0,
    OCAppearanceDark = 1,
    OCAppearanceLight = 2,
};

@interface OCServer : NSObject
@property(nonatomic, copy, readonly) NSString *serverId;
@property(nonatomic, copy, readonly) NSString *name;
@property(nonatomic, copy, readonly) NSString *url;
@property(nonatomic, copy, readonly) NSString *username;
@property(nonatomic, copy, readonly) NSString *defaultDirectory;
@property(nonatomic, copy, readonly) NSString *version;
- (NSString *)displayHost;
- (BOOL)isSecure;
@end

@interface OCSession : NSObject
@property(nonatomic, copy, readonly) NSString *sessionId;
@property(nonatomic, copy, readonly) NSString *projectId;
@property(nonatomic, copy, readonly) NSString *title;
@property(nonatomic, copy, readonly) NSString *directory;
@property(nonatomic, copy, readonly) NSString *repoName;
@property(nonatomic, readonly) uint64_t updatedMs;
@property(nonatomic, readonly) BOOL pinned;
@property(nonatomic, readonly) BOOL hidden;
@property(nonatomic, readonly) BOOL muted;
@property(nonatomic, readonly) BOOL running;
@property(nonatomic, readonly) BOOL unread;
@property(nonatomic, readonly) BOOL attention;
@property(nonatomic, copy, readonly) NSString *modelProvider;
@property(nonatomic, copy, readonly) NSString *modelId;
@property(nonatomic, copy, readonly) NSString *modelVariant;
@property(nonatomic, copy, readonly) NSString *agent;
@property(nonatomic, copy, readonly) NSString *revertMessageId;
@property(nonatomic, copy, readonly) NSString *iconColor;
@property(nonatomic, copy, readonly) NSString *iconURL;
@property(nonatomic, copy, readonly) NSString *iconOverride;
@end

@interface OCToolPart : NSObject
@property(nonatomic, copy, readonly) NSString *toolId;
@property(nonatomic, copy, readonly) NSString *name;
@property(nonatomic, copy, readonly) NSString *status;
@property(nonatomic, copy, readonly) NSString *detail;
@property(nonatomic, copy, readonly) NSString *filePath;
@property(nonatomic, copy, readonly) NSString *inputJSON;
@property(nonatomic, copy, readonly) NSString *output;
@property(nonatomic, copy, readonly) NSString *error;
@property(nonatomic, copy, readonly) NSString *diff;
@property(nonatomic, readonly) uint64_t additions;
@property(nonatomic, readonly) uint64_t deletions;
@property(nonatomic, readonly) BOOL hasExit;
@property(nonatomic, readonly) int64_t exitCode;
@property(nonatomic, readonly) BOOL isCreated;
@property(nonatomic, copy, readonly) NSString *childSessionId;
@end

@interface OCMessageAttachment : NSObject
@property(nonatomic, copy, readonly) NSString *uri;
@property(nonatomic, copy, readonly) NSString *name;
@property(nonatomic, copy, readonly) NSString *mime;
@property(nonatomic, copy, readonly) NSString *dataBase64;
@property(nonatomic, readonly) BOOL isImage;
@end

@interface OCTranscriptItem : NSObject
@property(nonatomic, copy, readonly) NSString *itemId;
@property(nonatomic, copy, readonly) NSString *kind;
@property(nonatomic, copy, readonly) NSString *text;
@property(nonatomic, copy, readonly) NSArray<OCMessageAttachment *> *files;
@property(nonatomic, copy, readonly) NSArray<OCToolPart *> *tools;
@property(nonatomic, copy, readonly) NSString *errorMessage;
@property(nonatomic, readonly) BOOL streaming;
@property(nonatomic, copy, readonly) NSString *shellCommand;
@property(nonatomic, copy, readonly) NSString *shellStatus;
@property(nonatomic, copy, readonly) NSString *modelId;
@property(nonatomic, copy, readonly) NSString *modelVariant;
@end

@interface OCPermission : NSObject
@property(nonatomic, copy, readonly) NSString *permissionId;
@property(nonatomic, copy, readonly) NSString *sessionId;
@property(nonatomic, copy, readonly) NSString *action;
@property(nonatomic, copy, readonly) NSArray<NSString *> *resources;
@property(nonatomic, copy, readonly) NSArray<NSString *> *saveScopes;
@property(nonatomic, copy, readonly) NSString *message;
@end

@interface OCFormOption : NSObject
@property(nonatomic, copy, readonly) NSString *value;
@property(nonatomic, copy, readonly) NSString *label;
@property(nonatomic, copy, readonly) NSString *desc;
@end

@interface OCFormField : NSObject
@property(nonatomic, copy, readonly) NSString *key;
@property(nonatomic, copy, readonly) NSString *fieldType;
@property(nonatomic, copy, readonly) NSString *title;
@property(nonatomic, copy, readonly) NSString *desc;
@property(nonatomic, copy, readonly) NSArray<OCFormOption *> *options;
@end

@interface OCFormReq : NSObject
@property(nonatomic, copy, readonly) NSString *formId;
@property(nonatomic, copy, readonly) NSString *sessionId;
@property(nonatomic, copy, readonly) NSString *title;
@property(nonatomic, copy, readonly) NSArray<OCFormField *> *fields;
@end

@interface OCModelOption : NSObject
@property(nonatomic, copy, readonly) NSString *modelId;
@property(nonatomic, copy, readonly) NSString *providerId;
@property(nonatomic, copy, readonly) NSString *canonicalProvider;
@property(nonatomic, copy, readonly) NSString *name;
@property(nonatomic, copy, readonly) NSString *shortName;
@property(nonatomic, copy, readonly) NSString *providerTitle;
@property(nonatomic, copy, readonly) NSArray<NSString *> *variants;
- (NSString *)fullKey;
@end

@interface OCAgentOption : NSObject
@property(nonatomic, copy, readonly) NSString *agentId;
@property(nonatomic, copy, readonly) NSString *name;
@property(nonatomic, copy, readonly) NSString *desc;
@property(nonatomic, copy, readonly) NSString *mode;
@end

extern NSNotificationName const OCStoreDidChangeNotification;

@interface OCStore : NSObject
@property(nonatomic, copy, readonly) NSArray<OCServer *> *servers;
@property(nonatomic, copy, readonly) NSString *activeServerId;
@property(nonatomic, readonly) OCAppearance appearance;
@property(nonatomic, copy, readonly) NSString *themeId;
@property(nonatomic, readonly) BOOL returnSends;
@property(nonatomic, readonly) BOOL hapticsEnabled;
@property(nonatomic, copy, readonly) NSString *openAtLaunch;
@property(nonatomic, copy, readonly) NSString *defaultAgent;
@property(nonatomic, copy, readonly) NSArray<NSString *> *favoriteModels;
@property(nonatomic, copy, readonly) NSArray<NSString *> *recentModels;
@property(nonatomic, copy, readonly) NSArray<NSString *> *hiddenModels;
@property(nonatomic, copy, readonly) NSArray<NSString *> *hiddenProviders;
@property(nonatomic, readonly) BOOL expAgentSelection;
@property(nonatomic, readonly) BOOL expHideModels;
@property(nonatomic, readonly) BOOL expSoundEffects;
@property(nonatomic, readonly) BOOL connecting;
@property(nonatomic, readonly) BOOL connected;
@property(nonatomic, readonly) BOOL sseConnected;
@property(nonatomic, copy, readonly) NSString *connectionStatus;
@property(nonatomic, copy, readonly) NSString *errorBanner;
@property(nonatomic, readonly) BOOL loadingSessions;
@property(nonatomic, readonly) BOOL loadingMessages;
@property(nonatomic, readonly) BOOL loadingArchived;
@property(nonatomic, readonly) BOOL pairingBusy;
@property(nonatomic, copy, readonly) NSString *pairingError;
@property(nonatomic, copy, readonly) NSString *groupBy;
@property(nonatomic, readonly) BOOL showTime;
@property(nonatomic, readonly) BOOL showProject;
@property(nonatomic, readonly) BOOL showCount;
@property(nonatomic, copy, readonly) NSString *detailLevel;
@property(nonatomic, copy, readonly) NSString *searchQuery;
@property(nonatomic, copy, readonly) NSString *activeSessionId;
@property(nonatomic, copy, readonly) NSArray<OCSession *> *sessions;
@property(nonatomic, copy, readonly) NSArray<NSString *> *pinnedIds;
@property(nonatomic, copy, readonly) NSArray<OCSession *> *archivedSessions;
@property(nonatomic, copy, readonly) NSArray<OCTranscriptItem *> *messages;
@property(nonatomic, copy, readonly) NSArray<OCModelOption *> *models;
@property(nonatomic, copy, readonly) NSArray<OCAgentOption *> *agents;
@property(nonatomic, copy, readonly) NSArray<OCPermission *> *permissions;
@property(nonatomic, copy, readonly) NSArray<OCFormReq *> *forms;
@property(nonatomic, copy, readonly) NSString *serverTmpDir;
@property(nonatomic, copy, readonly, nullable) NSString *lastUploadError;

+ (nullable instancetype)current;

- (instancetype)initWithSnapshotURL:(NSURL *)url;
- (nullable OCServer *)activeServer;
- (nullable OCServer *)serverWithId:(NSString *)serverId;
- (nullable OCSession *)activeSession;
- (NSArray<OCPermission *> *)activePermissions;
- (NSArray<OCFormReq *> *)activeForms;
- (BOOL)hasUnreadOrAttention;
- (UIUserInterfaceStyle)userInterfaceStyle;

// Server & pairing
- (void)saveAndConnectServerId:(nullable NSString *)serverId
                          name:(NSString *)name
                           url:(NSString *)url
                      username:(NSString *)username
                      password:(nullable NSString *)password;
- (void)selectServer:(NSString *)serverId;
- (void)disconnectServer;
- (void)deleteServer:(NSString *)serverId;
- (void)reconnect;
- (void)redeemPairingString:(NSString *)rawInput;

// Sessions & chat
- (void)refreshSessions;
- (void)selectSession:(NSString *)sessionId;
- (void)newSession;
- (void)newSessionInDirectory:(nullable NSString *)directory;
- (void)sendPrompt:(NSString *)text;
- (void)sendPrompt:(NSString *)text fileURIs:(nullable NSArray<NSString *> *)fileURIs;
- (void)sendPrompt:(NSString *)text files:(nullable NSArray<NSDictionary<NSString *, NSString *> *> *)files delivery:(nullable NSString *)delivery;
- (void)uploadFileData:(NSData *)data fileName:(NSString *)fileName directory:(NSString *)directory completion:(void (^)(NSString * _Nullable uri))completion;
- (nullable UIImage *)cachedImageForAttachment:(OCMessageAttachment *)att;
- (void)loadImageForSource:(NSString *)source completion:(void (^)(UIImage * _Nullable image))completion;
- (void)loadImageForAttachment:(OCMessageAttachment *)att completion:(void (^)(UIImage * _Nullable image))completion;
- (void)interruptActiveSession;
- (void)togglePin:(NSString *)sessionId;
- (void)reorderPinnedSession:(NSString *)sessionId toIndex:(NSInteger)toIndex;
- (void)toggleHide:(NSString *)sessionId;
- (void)setSidebarPrefs:(NSDictionary *)prefs;
- (void)renameSession:(NSString *)sessionId title:(NSString *)title;
- (void)archiveSession:(NSString *)sessionId;
- (void)deleteSession:(NSString *)sessionId;
- (void)replyPermission:(NSString *)permissionId sessionId:(NSString *)sessionId decision:(NSString *)decision;
- (void)replyPermission:(NSString *)permissionId sessionId:(NSString *)sessionId decision:(NSString *)decision message:(nullable NSString *)message;
- (void)replyForm:(NSString *)formId sessionId:(NSString *)sessionId fieldKey:(NSString *)fieldKey value:(NSString *)value;
- (void)cancelForm:(NSString *)formId sessionId:(NSString *)sessionId;
- (void)selectModelProvider:(NSString *)providerId modelId:(NSString *)modelId variant:(nullable NSString *)variant;
- (void)selectAgent:(NSString *)agentName;
- (void)forkSession:(nullable NSString *)sessionId;
- (void)compactSession:(nullable NSString *)sessionId;
- (void)stageRevertToMessage:(NSString *)messageId;
- (void)clearRevert;
- (void)unarchiveSession:(NSString *)sessionId;
- (void)loadArchivedSessions;
- (void)toggleMute:(NSString *)sessionId;
- (void)toggleFavoriteModel:(NSString *)key;
- (void)toggleHiddenModel:(NSString *)key;
- (void)toggleHiddenProvider:(NSString *)providerId;
- (void)setSearchQuery:(NSString *)query;
- (void)setAppearance:(OCAppearance)appearance;
- (void)clearError;
@end

NS_ASSUME_NONNULL_END