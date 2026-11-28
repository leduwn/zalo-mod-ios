// language: Objective-C, file: ZLModAntiRecall.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Local-only Anti-Recall Ghost Preview with Keychain-backed AES-256-CBC + HMAC-SHA256
// storage, 14-day TTL pruning, account-scope isolation, and explicit local-copy labeling.
// Never mutates Zalo's SQLite database or ChatEntity.message property.

#import "ZLMod.h"
#import <os/lock.h>
#import <math.h>

NSString *const ZLModAntiRecallNoticePrefix = @"[ZLMod Bản sao cục bộ — tin nhắn gốc đã thu hồi]";

static const NSTimeInterval kZLModAntiRecallTTLSeconds = 14.0 * 86400.0;
static const NSUInteger kZLModMaxPersistedRecalls = 300;
static const NSUInteger kZLModMaxLiveSnapshots = 600;
static const NSUInteger kZLModMaxEncryptedPhotoBytes = 512 * 1024;

static Class gChatEntityClass = Nil;
static IMP gOrigChatEntityMessageIMP = NULL;
static __thread BOOL gInChatEntityMessageHook = NO;

@interface ZLModLiveMessageSnapshot : NSObject
@property (nonatomic, assign) int64_t globalId;
@property (nonatomic, assign) int64_t clientId;
@property (nonatomic, copy) NSString *accountScope;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, copy) NSString *senderName;
@property (nonatomic, copy) NSString *senderId;
@property (nonatomic, copy) NSString *threadId;
@property (nonatomic, assign) NSTimeInterval timestamp;
@property (nonatomic, strong) NSData *imageData;
@end

@implementation ZLModLiveMessageSnapshot
@end

static void ZLModClearUnhiddenMessages(void);

static BOOL ZLModTextLooksLikeRecallPlaceholder(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return NO;
    return [text localizedCaseInsensitiveContainsString:@"thu hồi"] ||
           [text localizedCaseInsensitiveContainsString:@"recalled"] ||
           [text hasPrefix:ZLModAntiRecallNoticePrefix];
}

static NSString *ZLModRawChatMessage(id chatEntity) {
    if (!chatEntity) return nil;
    SEL msgSel = sel_registerName("message");
    if (gOrigChatEntityMessageIMP != NULL && gChatEntityClass != Nil &&
        [chatEntity isKindOfClass:gChatEntityClass]) {
        @try {
            id val = ((id (*)(id, SEL))gOrigChatEntityMessageIMP)(chatEntity, msgSel);
            return [val isKindOfClass:[NSString class]] ? (NSString *)val : nil;
        } @catch (__unused NSException *e) {
            return nil;
        }
    }
    if (gInChatEntityMessageHook) return nil;
    return ZLModSafeStringProperty(chatEntity, msgSel);
}

@interface ZLModAntiRecallStore () {
    os_unfair_lock _lock;
}
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *records;
@property (nonatomic, strong) NSMutableDictionary<NSString *, ZLModLiveMessageSnapshot *> *liveByKey;
@property (nonatomic, strong) NSMutableArray<NSString *> *liveOrder;
@property (nonatomic, copy) NSString *storagePath;
@end

@implementation ZLModAntiRecallStore

+ (instancetype)shared {
    static ZLModAntiRecallStore *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZLModAntiRecallStore alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = OS_UNFAIR_LOCK_INIT;
        _records = [NSMutableDictionary dictionary];
        _liveByKey = [NSMutableDictionary dictionary];
        _liveOrder = [NSMutableArray array];

        NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *docs = paths.firstObject ?: NSTemporaryDirectory();
        _storagePath = [docs stringByAppendingPathComponent:@"ZLModAntiRecall.plist"];

        [self loadFromDiskLocked];
        [self pruneExpiredLockedAndPersist:YES];

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            // Keep bounded live snapshots across brief app switches so offline/socket
            // recalls arriving on resume still resolve pre-recall content.
            [self pruneExpiredEntries];
        }];

        [nc addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            [self purgeLiveSnapshots];
        }];

        [nc addObserverForName:UIApplicationWillTerminateNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            [self purgeLiveSnapshots];
        }];

        [nc addObserverForName:ZLModAccountDidChangeNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            [self purgeLiveSnapshots];
            ZLModClearUnhiddenMessages();
        }];

        [nc addObserverForName:ZLModPrefsDidChangeNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
            if ([note.object isEqualToString:kZLModAntiRecall] || [note.object isEqualToString:@"*"]) {
                if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
                    [self purgeLiveSnapshots];
                    ZLModClearUnhiddenMessages();
                }
            }
        }];
    }
    return self;
}

#pragma mark - Keys & metadata binding

+ (NSString *)primaryKeyForAccountScope:(NSString *)scope globalId:(int64_t)globalId clientId:(int64_t)clientId {
    if (scope.length == 0) return nil;
    if (globalId > 0) {
        return [NSString stringWithFormat:@"%@:g_%lld", scope, (long long)globalId];
    }
    if (clientId > 0) {
        return [NSString stringWithFormat:@"%@:c_%lld", scope, (long long)clientId];
    }
    return nil;
}

+ (NSData *)metadataForAccountScope:(NSString *)scope
                           globalId:(int64_t)globalId
                           clientId:(int64_t)clientId
                           threadId:(NSString *)threadId
                          timestamp:(NSTimeInterval)timestamp {
    NSMutableData *meta = [NSMutableData data];
    NSData *scopeData = [(scope ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    if (scopeData) [meta appendData:scopeData];

    uint64_t gidBE = CFSwapInt64HostToBig((uint64_t)globalId);
    uint64_t cidBE = CFSwapInt64HostToBig((uint64_t)clientId);
    int64_t quantizedTs = (int64_t)llround(timestamp);
    uint64_t tsBE = CFSwapInt64HostToBig((uint64_t)quantizedTs);

    [meta appendBytes:&gidBE length:sizeof(gidBE)];
    [meta appendBytes:&cidBE length:sizeof(cidBE)];
    [meta appendBytes:&tsBE length:sizeof(tsBE)];

    NSData *tidData = [(threadId ?: @"") dataUsingEncoding:NSUTF8StringEncoding];
    if (tidData) [meta appendData:tidData];
    return [meta copy];
}

#pragma mark - Disk persistence

- (void)loadFromDiskLocked {
    if (![[NSFileManager defaultManager] fileExistsAtPath:self.storagePath]) return;
    @try {
        NSData *data = [NSData dataWithContentsOfFile:self.storagePath];
        if (!data) return;
        id plist = [NSPropertyListSerialization propertyListWithData:data
                                                             options:NSPropertyListImmutable
                                                              format:NULL
                                                               error:nil];
        if (![plist isKindOfClass:[NSDictionary class]]) return;
        NSNumber *ver = plist[@"version"];
        NSDictionary *stored = plist[@"records"];
        if (![ver isKindOfClass:[NSNumber class]] || ver.integerValue != 2 ||
            ![stored isKindOfClass:[NSDictionary class]]) {
            return;
        }
        [stored enumerateKeysAndObjectsUsingBlock:^(id key, id obj, __unused BOOL *stop) {
            if ([key isKindOfClass:[NSString class]] && [obj isKindOfClass:[NSDictionary class]]) {
                self.records[(NSString *)key] = (NSDictionary *)obj;
            }
        }];
    } @catch (__unused NSException *e) {
        ZLMOD_LOG(@"antirecall: exception loading plist");
    }
}

- (BOOL)persistLocked {
    NSDictionary *root = @{
        @"version": @2,
        @"records": [self.records copy]
    };
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:root
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:&error];
    if (!data || error) return NO;
    return [data writeToFile:self.storagePath options:NSDataWritingAtomic error:&error];
}

- (void)pruneExpiredLockedAndPersist:(BOOL)shouldPersist {
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSMutableArray<NSString *> *expiredKeys = [NSMutableArray array];

    [self.records enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSDictionary *entry, __unused BOOL *stop) {
        NSTimeInterval savedAt = [entry[@"savedAt"] doubleValue];
        if (savedAt <= 0 || (now - savedAt) > kZLModAntiRecallTTLSeconds) {
            [expiredKeys addObject:key];
        }
    }];

    BOOL mutated = NO;
    if (expiredKeys.count > 0) {
        [self.records removeObjectsForKeys:expiredKeys];
        mutated = YES;
    }

    if (self.records.count > kZLModMaxPersistedRecalls) {
        NSArray<NSString *> *sortedKeys = [self.records keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"savedAt"] compare:b[@"savedAt"]];
        }];
        NSUInteger excess = self.records.count - kZLModMaxPersistedRecalls;
        for (NSUInteger i = 0; i < excess && i < sortedKeys.count; i++) {
            [self.records removeObjectForKey:sortedKeys[i]];
        }
        mutated = YES;
    }

    if (mutated && shouldPersist) {
        [self persistLocked];
    }
}

- (void)pruneExpiredEntries {
    os_unfair_lock_lock(&_lock);
    [self pruneExpiredLockedAndPersist:YES];
    os_unfair_lock_unlock(&_lock);
}

#pragma mark - Live in-memory snapshot cache (bounded, purged on disable/logout)

- (void)purgeLiveSnapshots {
    os_unfair_lock_lock(&_lock);
    [self.liveByKey removeAllObjects];
    [self.liveOrder removeAllObjects];
    os_unfair_lock_unlock(&_lock);
}

- (void)cacheLiveSnapshotWithGlobalId:(int64_t)globalId
                             clientId:(int64_t)clientId
                              message:(NSString *)message
                           senderName:(NSString *)senderName
                             senderId:(NSString *)senderId
                             threadId:(NSString *)threadId
                            timestamp:(NSTimeInterval)timestamp
                            imageData:(NSData *)imageData {
    if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) return;
    if ((![message isKindOfClass:[NSString class]] || message.length == 0) && imageData.length == 0) return;
    if (ZLModTextLooksLikeRecallPlaceholder(message)) return;

    NSString *scope = ZLModCurrentAccountScope();
    NSString *primaryKey = [[self class] primaryKeyForAccountScope:scope globalId:globalId clientId:clientId];
    if (!primaryKey) return;

    os_unfair_lock_lock(&_lock);
    ZLModLiveMessageSnapshot *existing = self.liveByKey[primaryKey];
    ZLModLiveMessageSnapshot *snap = existing ?: [[ZLModLiveMessageSnapshot alloc] init];
    snap.globalId = (globalId > 0) ? globalId : snap.globalId;
    snap.clientId = (clientId > 0) ? clientId : snap.clientId;
    snap.accountScope = scope;
    if (message.length > 0) snap.message = message;
    if (senderName.length > 0) snap.senderName = senderName;
    else if (!snap.senderName) snap.senderName = @"";
    if (senderId.length > 0) snap.senderId = senderId;
    else if (!snap.senderId) snap.senderId = @"";
    if (threadId.length > 0) snap.threadId = threadId;
    else if (!snap.threadId) snap.threadId = @"";
    if (timestamp > 0) snap.timestamp = timestamp;
    else if (snap.timestamp <= 0) snap.timestamp = [[NSDate date] timeIntervalSince1970];
    if (imageData.length > 0 && imageData.length <= kZLModMaxEncryptedPhotoBytes) {
        snap.imageData = imageData;
    }

    if (!existing) {
        [self.liveOrder addObject:primaryKey];
    }
    self.liveByKey[primaryKey] = snap;
    if (globalId > 0 && clientId > 0) {
        NSString *altKey = [NSString stringWithFormat:@"%@:c_%lld", scope, (long long)clientId];
        self.liveByKey[altKey] = snap;
    }
    while (self.liveOrder.count > kZLModMaxLiveSnapshots) {
        NSString *oldest = self.liveOrder.firstObject;
        [self.liveOrder removeObjectAtIndex:0];
        if (oldest) [self.liveByKey removeObjectForKey:oldest];
    }
    os_unfair_lock_unlock(&_lock);
}

- (void)cacheLiveSnapshotWithGlobalId:(int64_t)globalId
                             clientId:(int64_t)clientId
                              message:(NSString *)message
                           senderName:(NSString *)senderName
                             senderId:(NSString *)senderId
                             threadId:(NSString *)threadId
                            timestamp:(NSTimeInterval)timestamp {
    [self cacheLiveSnapshotWithGlobalId:globalId
                               clientId:clientId
                                message:message
                             senderName:senderName
                               senderId:senderId
                               threadId:threadId
                              timestamp:timestamp
                              imageData:nil];
}

- (ZLModLiveMessageSnapshot *)liveSnapshotForAccountScope:(NSString *)scope
                                                 globalId:(int64_t)globalId
                                                 clientId:(int64_t)clientId {
    if (scope.length == 0) return nil;
    os_unfair_lock_lock(&_lock);
    ZLModLiveMessageSnapshot *snap = nil;
    if (globalId > 0) {
        snap = self.liveByKey[[NSString stringWithFormat:@"%@:g_%lld", scope, (long long)globalId]];
    }
    if (!snap && clientId > 0) {
        snap = self.liveByKey[[NSString stringWithFormat:@"%@:c_%lld", scope, (long long)clientId]];
    }
    os_unfair_lock_unlock(&_lock);
    return snap;
}

#pragma mark - Encrypted recalled record persistence & lookup

- (BOOL)saveSnapshotWithGlobalId:(int64_t)globalId
                        clientId:(int64_t)clientId
                         message:(NSString *)message
                      senderName:(NSString *)senderName
                        senderId:(NSString *)senderId
                        threadId:(NSString *)threadId
                       timestamp:(NSTimeInterval)timestamp
                       imageData:(NSData *)imageData {
    if ((![message isKindOfClass:[NSString class]] || message.length == 0) && imageData.length == 0) return NO;
    if (ZLModTextLooksLikeRecallPlaceholder(message) && imageData.length == 0) return NO;

    NSString *scope = ZLModCurrentAccountScope();
    NSString *key = [[self class] primaryKeyForAccountScope:scope globalId:globalId clientId:clientId];
    if (!key) return NO;

    NSTimeInterval effectiveTs = (timestamp > 0) ? timestamp : [[NSDate date] timeIntervalSince1970];
    int64_t quantizedTs = (int64_t)llround(effectiveTs);
    NSString *safeThread = threadId ?: @"";
    NSString *safeSender = (senderName.length > 0) ? senderName : @"Người gửi";
    NSString *safeMsg = (message.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(message))
        ? message
        : @"[Hình ảnh]";

    NSString *payloadText = [NSString stringWithFormat:@"%@\n%@", safeSender, safeMsg];
    NSData *metadata = [[self class] metadataForAccountScope:scope
                                                    globalId:globalId
                                                    clientId:clientId
                                                    threadId:safeThread
                                                   timestamp:(NSTimeInterval)quantizedTs];
    NSData *cipher = [[ZLModCryptoBox shared] encryptString:payloadText metadata:metadata];
    if (!cipher) return NO;

    NSData *photoCipher = nil;
    if (imageData.length > 0 && imageData.length <= kZLModMaxEncryptedPhotoBytes) {
        NSString *b64 = [imageData base64EncodedStringWithOptions:0];
        if (b64.length > 0) {
            photoCipher = [[ZLModCryptoBox shared] encryptString:b64 metadata:metadata];
        }
    }

    NSMutableDictionary *record = [@{
        @"accountScope": scope,
        @"globalId": @(globalId),
        @"clientId": @(clientId),
        @"threadId": safeThread,
        @"threadHash": ZLModSafeIdHash(safeThread),
        @"senderHash": ZLModSafeIdHash(senderId ?: @""),
        @"msgTimestamp": @(quantizedTs),
        @"savedAt": @([[NSDate date] timeIntervalSince1970]),
        @"cipher": cipher
    } mutableCopy];
    if (photoCipher) {
        record[@"photoCipher"] = photoCipher;
    }

    BOOL saved = NO;
    os_unfair_lock_lock(&_lock);
    NSDictionary *prev = self.records[key];
    // Preserve previously captured photoCipher if a duplicate recall callback arrives without imageData.
    if (!record[@"photoCipher"] && prev[@"photoCipher"]) {
        record[@"photoCipher"] = prev[@"photoCipher"];
    }
    self.records[key] = [record copy];
    [self pruneExpiredLockedAndPersist:NO];
    saved = [self persistLocked];
    if (!saved) {
        if (prev) {
            self.records[key] = prev;
        } else {
            [self.records removeObjectForKey:key];
        }
    }
    os_unfair_lock_unlock(&_lock);
    return saved;
}

- (BOOL)saveSnapshotWithGlobalId:(int64_t)globalId
                        clientId:(int64_t)clientId
                         message:(NSString *)message
                      senderName:(NSString *)senderName
                        senderId:(NSString *)senderId
                        threadId:(NSString *)threadId
                       timestamp:(NSTimeInterval)timestamp {
    return [self saveSnapshotWithGlobalId:globalId
                                 clientId:clientId
                                  message:message
                               senderName:senderName
                                 senderId:senderId
                                 threadId:threadId
                                timestamp:timestamp
                                imageData:nil];
}

- (NSDictionary *)recordLockedForAccountScope:(NSString *)scope
                                     globalId:(int64_t)globalId
                                     clientId:(int64_t)clientId {
    if (scope.length == 0) return nil;
    if (globalId > 0) {
        NSString *gKey = [NSString stringWithFormat:@"%@:g_%lld", scope, (long long)globalId];
        if (self.records[gKey]) return self.records[gKey];
    }
    if (clientId > 0) {
        NSString *cKey = [NSString stringWithFormat:@"%@:c_%lld", scope, (long long)clientId];
        if (self.records[cKey]) return self.records[cKey];
    }
    if (globalId > 0 || clientId > 0) {
        NSString *prefix = [scope stringByAppendingString:@":"];
        for (NSString *k in self.records) {
            if (![k hasPrefix:prefix]) continue;
            NSDictionary *rec = self.records[k];
            int64_t rGid = [rec[@"globalId"] longLongValue];
            int64_t rCid = [rec[@"clientId"] longLongValue];
            if ((globalId > 0 && rGid == globalId) || (clientId > 0 && rCid == clientId)) {
                return rec;
            }
        }
    }
    return nil;
}

- (NSString *)decryptMessageFromRecord:(NSDictionary *)record expectedScope:(NSString *)scope {
    if (!record || scope.length == 0) return nil;
    NSString *recScope = record[@"accountScope"];
    if (![recScope isKindOfClass:[NSString class]] || ![recScope isEqualToString:scope]) return nil;

    NSTimeInterval savedAt = [record[@"savedAt"] doubleValue];
    if (savedAt <= 0 || ([[NSDate date] timeIntervalSince1970] - savedAt) > kZLModAntiRecallTTLSeconds) {
        return nil;
    }

    NSData *cipher = record[@"cipher"];
    if (![cipher isKindOfClass:[NSData class]]) return nil;

    int64_t gid = [record[@"globalId"] longLongValue];
    int64_t cid = [record[@"clientId"] longLongValue];
    NSString *tid = [record[@"threadId"] isKindOfClass:[NSString class]] ? record[@"threadId"] : @"";
    NSTimeInterval msgTs = [record[@"msgTimestamp"] doubleValue];

    NSData *meta = [[self class] metadataForAccountScope:scope
                                                globalId:gid
                                                clientId:cid
                                                threadId:tid
                                               timestamp:msgTs];
    NSString *plain = [[ZLModCryptoBox shared] decryptData:cipher metadata:meta];
    if (!plain || plain.length == 0) return nil;

    NSRange nl = [plain rangeOfString:@"\n"];
    if (nl.location == NSNotFound) return plain;
    return [plain substringFromIndex:nl.location + 1];
}

- (UIImage *)recalledImageForGlobalId:(int64_t)globalId clientId:(int64_t)clientId {
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return nil;

    os_unfair_lock_lock(&_lock);
    NSDictionary *rec = [self recordLockedForAccountScope:scope globalId:globalId clientId:clientId];
    os_unfair_lock_unlock(&_lock);

    if (rec && [rec[@"photoCipher"] isKindOfClass:[NSData class]]) {
        int64_t gid = [rec[@"globalId"] longLongValue];
        int64_t cid = [rec[@"clientId"] longLongValue];
        NSString *tid = [rec[@"threadId"] isKindOfClass:[NSString class]] ? rec[@"threadId"] : @"";
        NSTimeInterval msgTs = [rec[@"msgTimestamp"] doubleValue];
        NSData *meta = [[self class] metadataForAccountScope:scope
                                                    globalId:gid
                                                    clientId:cid
                                                    threadId:tid
                                                   timestamp:msgTs];
        NSString *b64 = [[ZLModCryptoBox shared] decryptData:rec[@"photoCipher"] metadata:meta];
        if (b64.length > 0) {
            NSData *raw = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
            if (raw.length > 0) {
                UIImage *img = [UIImage imageWithData:raw];
                if (img) return img;
            }
        }
    }

    ZLModLiveMessageSnapshot *snap = [self liveSnapshotForAccountScope:scope globalId:globalId clientId:clientId];
    if (snap.imageData.length > 0) {
        return [UIImage imageWithData:snap.imageData];
    }
    return nil;
}

- (NSString *)recalledTextForGlobalId:(int64_t)globalId clientId:(int64_t)clientId {
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return nil;

    os_unfair_lock_lock(&_lock);
    NSDictionary *rec = [self recordLockedForAccountScope:scope globalId:globalId clientId:clientId];
    os_unfair_lock_unlock(&_lock);

    return [self decryptMessageFromRecord:rec expectedScope:scope];
}

- (NSString *)formattedNoticeForGlobalId:(int64_t)globalId clientId:(int64_t)clientId {
    NSString *text = [self recalledTextForGlobalId:globalId clientId:clientId];
    if (text.length == 0) return nil;
    return [NSString stringWithFormat:@"%@ %@", ZLModAntiRecallNoticePrefix, text];
}

#pragma mark - History inspection & clearing

- (NSArray<NSDictionary<NSString *, id> *> *)entriesForCurrentAccount {
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return @[];
    NSString *prefix = [scope stringByAppendingString:@":"];
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];

    NSMutableArray<NSDictionary<NSString *, id> *> *list = [NSMutableArray array];
    os_unfair_lock_lock(&_lock);
    [self.records enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSDictionary *rec, __unused BOOL *stop) {
        if (![key hasPrefix:prefix]) return;
        NSTimeInterval savedAt = [rec[@"savedAt"] doubleValue];
        if (savedAt <= 0 || (now - savedAt) > kZLModAntiRecallTTLSeconds) return;
        [list addObject:@{
            @"key": key,
            @"globalId": rec[@"globalId"] ?: @0,
            @"clientId": rec[@"clientId"] ?: @0,
            @"threadHash": rec[@"threadHash"] ?: @"none",
            @"senderHash": rec[@"senderHash"] ?: @"none",
            @"savedAt": @(savedAt),
            @"msgTimestamp": rec[@"msgTimestamp"] ?: @(savedAt)
        }];
    }];
    os_unfair_lock_unlock(&_lock);

    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"savedAt"] compare:a[@"savedAt"]];
    }];
    return [list copy];
}

- (NSString *)revealTextForEntryKey:(NSString *)entryKey {
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0 || entryKey.length == 0) return nil;
    NSString *prefix = [scope stringByAppendingString:@":"];
    if (![entryKey hasPrefix:prefix]) return nil;

    os_unfair_lock_lock(&_lock);
    NSDictionary *rec = self.records[entryKey];
    os_unfair_lock_unlock(&_lock);
    if (!rec) return nil;

    int64_t gid = [rec[@"globalId"] longLongValue];
    int64_t cid = [rec[@"clientId"] longLongValue];
    NSString *tid = [rec[@"threadId"] isKindOfClass:[NSString class]] ? rec[@"threadId"] : @"";
    NSTimeInterval msgTs = [rec[@"msgTimestamp"] doubleValue];
    NSData *cipher = rec[@"cipher"];
    if (![cipher isKindOfClass:[NSData class]]) return nil;

    NSData *meta = [[self class] metadataForAccountScope:scope
                                                globalId:gid
                                                clientId:cid
                                                threadId:tid
                                               timestamp:msgTs];
    NSString *plain = [[ZLModCryptoBox shared] decryptData:cipher metadata:meta];
    if (!plain || plain.length == 0) return nil;

    NSRange nl = [plain rangeOfString:@"\n"];
    if (nl.location == NSNotFound) {
        return [NSString stringWithFormat:@"%@\n%@", ZLModAntiRecallNoticePrefix, plain];
    }
    NSString *sender = [plain substringToIndex:nl.location];
    NSString *body = [plain substringFromIndex:nl.location + 1];
    return [NSString stringWithFormat:@"%@\nNgười gửi: %@\nNội dung: %@",
            ZLModAntiRecallNoticePrefix, sender, body];
}

- (NSUInteger)preservedCountForCurrentAccount {
    return [self entriesForCurrentAccount].count;
}

- (void)clearCurrentAccountHistory {
    [self purgeLiveSnapshots];
    ZLModClearUnhiddenMessages();
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return;
    NSString *prefix = [scope stringByAppendingString:@":"];

    os_unfair_lock_lock(&_lock);
    NSMutableArray<NSString *> *toRemove = [NSMutableArray array];
    for (NSString *k in self.records) {
        if ([k hasPrefix:prefix]) [toRemove addObject:k];
    }
    if (toRemove.count > 0) {
        [self.records removeObjectsForKeys:toRemove];
        [self persistLocked];
    }
    os_unfair_lock_unlock(&_lock);
}

- (void)clearAllHistory {
    [self purgeLiveSnapshots];
    ZLModClearUnhiddenMessages();
    os_unfair_lock_lock(&_lock);
    [self.records removeAllObjects];
    [[NSFileManager defaultManager] removeItemAtPath:self.storagePath error:nil];
    os_unfair_lock_unlock(&_lock);
    ZLMOD_LOG(@"antirecall: all local history cleared");
}

@end

#pragma mark - ChatEntity inspection & media helpers

static UIImage *ZLModExtractDirectPhotoFromChat(id chat) {
    if (!chat) return nil;
    for (NSString *selName in @[@"originalImage", @"thumbImage", @"photo", @"image"]) {
        id img = ZLModSafeObjectProperty(chat, NSSelectorFromString(selName));
        if ([img isKindOfClass:[UIImage class]]) return (UIImage *)img;
    }
    NSArray<NSString *> *pathSelectors = @[
        @"_localFilePath", @"_hdLinkLocal", @"hdLocalFilePath",
        @"chatlocalpath", @"backupFilePathAbs", @"dataFilePath",
        @"filePathStr", @"getPreviewThumb", @"_previewThumb"
    ];
    for (NSString *selName in pathSelectors) {
        NSString *path = ZLModSafeStringProperty(chat, NSSelectorFromString(selName));
        if (path.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
            UIImage *img = [UIImage imageWithContentsOfFile:path];
            if (img) return img;
        }
    }
    return nil;
}

static NSData *ZLModExtractCompressedPhotoData(id chat) {
    UIImage *img = ZLModExtractDirectPhotoFromChat(chat);
    if (!img) return nil;
    for (NSNumber *q in @[@0.72, @0.5, @0.3]) {
        NSData *jpeg = UIImageJPEGRepresentation(img, (CGFloat)q.doubleValue);
        if (jpeg.length > 0 && jpeg.length <= kZLModMaxEncryptedPhotoBytes) {
            return jpeg;
        }
    }
    return nil;
}

static NSString *ZLModDescribeMediaTypeFallback(id chatEntity) {
    if (!chatEntity) return nil;
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isMessageUndoOrDelete"), NO)) {
        return nil;
    }
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isPhotoType"), NO) ||
        ZLModSafeBoolProperty(chatEntity, sel_registerName("isMessagePhoto"), NO) ||
        ZLModSafeBoolProperty(chatEntity, sel_registerName("isPhotoFileType"), NO)) {
        return @"[Hình ảnh]";
    }
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isStickerMessage"), NO) ||
        ZLModSafeBoolProperty(chatEntity, sel_registerName("isPhotoStickerMessage"), NO) ||
        ZLModSafeBoolProperty(chatEntity, sel_registerName("isAIStickerMessage"), NO)) {
        return @"[Sticker]";
    }
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isVideoType"), NO) ||
        ZLModSafeBoolProperty(chatEntity, sel_registerName("isMessageVideo"), NO) ||
        ZLModSafeBoolProperty(chatEntity, sel_registerName("isVideoFileType"), NO)) {
        return @"[Video]";
    }
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isVoiceType"), NO)) {
        return @"[Tin nhắn thoại]";
    }
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isFileType"), NO)) {
        NSString *title = nil;
        id rich = ZLModSafeObjectProperty(chatEntity, sel_registerName("richMsgNormal"));
        if (rich) title = ZLModSafeStringProperty(rich, sel_registerName("title"));
        return title.length > 0 ? [NSString stringWithFormat:@"[Tệp] %@", title] : @"[Tệp đính kèm]";
    }
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isLocationType"), NO)) {
        return @"[Vị trí]";
    }
    return nil;
}

static void ZLModExtractChatEntityFields(id chatEntity,
                                         NSString *fallbackThreadId,
                                         int64_t *outGlobalId,
                                         int64_t *outClientId,
                                         NSString **outMessage,
                                         NSString **outSenderName,
                                         NSString **outSenderId,
                                         NSString **outThreadId,
                                         NSTimeInterval *outTimestamp) {
    if (!chatEntity) {
        if (outGlobalId) *outGlobalId = 0;
        if (outClientId) *outClientId = 0;
        if (outMessage) *outMessage = nil;
        if (outSenderName) *outSenderName = nil;
        if (outSenderId) *outSenderId = nil;
        if (outThreadId) *outThreadId = fallbackThreadId;
        if (outTimestamp) *outTimestamp = 0;
        return;
    }

    int64_t gid = ZLModSafeInt64Property(chatEntity, sel_registerName("globalId"), 0);
    if (gid <= 0) {
        gid = ZLModSafeInt64Property(chatEntity, sel_registerName("getGlobalMsgId"), 0);
    }

    int64_t cid = ZLModSafeInt64Property(chatEntity, sel_registerName("clientId"), 0);
    if (cid <= 0) {
        cid = ZLModSafeInt64Property(chatEntity, sel_registerName("getClientMsgId"), 0);
    }

    // CRITICAL: Only inspect message properties when outMessage != NULL, and ALWAYS use
    // ZLModRawChatMessage (original IMP) so hooking -[ChatEntity message] can NEVER recurse.
    if (outMessage) {
        NSString *msg = nil;
        NSString *origRecall = ZLModSafeStringProperty(chatEntity, sel_registerName("_originTextRecallMsg"));
        if (origRecall.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(origRecall)) {
            msg = origRecall;
        }
        if (msg.length == 0) {
            NSString *raw = ZLModRawChatMessage(chatEntity);
            if (raw.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(raw)) {
                msg = raw;
            }
        }
        if (msg.length == 0) {
            id rich = ZLModSafeObjectProperty(chatEntity, sel_registerName("richMsgNormal"));
            if (rich) {
                NSString *richTitle = ZLModSafeStringProperty(rich, sel_registerName("title"));
                if (richTitle.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(richTitle)) {
                    msg = richTitle;
                }
            }
        }
        if (msg.length == 0) {
            msg = ZLModDescribeMediaTypeFallback(chatEntity);
        }
        if (msg.length == 0) {
            msg = ZLModRawChatMessage(chatEntity);
        }
        *outMessage = msg;
    }

    if (outSenderName) {
        NSString *senderName = ZLModSafeStringProperty(chatEntity, sel_registerName("displayname"));
        *outSenderName = senderName;
    }

    if (outSenderId) {
        NSString *senderId = ZLModSafeStringProperty(chatEntity, sel_registerName("fuid"));
        if (senderId.length == 0) {
            senderId = ZLModSafeStringProperty(chatEntity, sel_registerName("getFuid"));
        }
        *outSenderId = senderId;
    }

    if (outThreadId) {
        NSString *tid = ZLModSafeStringProperty(chatEntity, sel_registerName("getThreadId"));
        if (tid.length == 0) {
            tid = ZLModSafeStringProperty(chatEntity, sel_registerName("threadId"));
        }
        if (tid.length == 0) {
            tid = ZLModSafeStringProperty(chatEntity, sel_registerName("tuid"));
        }
        if (tid.length == 0) {
            tid = fallbackThreadId;
        }
        *outThreadId = tid;
    }

    if (outTimestamp) {
        NSTimeInterval ts = ZLModSafeDoubleProperty(chatEntity, sel_registerName("ts"), 0.0);
        if (ts <= 0.0) {
            ts = ZLModSafeDoubleProperty(chatEntity, sel_registerName("time"), 0.0);
        }
        if (ts > 100000000000.0) {
            ts /= 1000.0; // normalize ms to seconds if needed
        }
        *outTimestamp = ts;
    }

    if (outGlobalId) *outGlobalId = gid;
    if (outClientId) *outClientId = cid;
}

static void ZLModEnumerateChatEntities(id container, void (^block)(id entity)) {
    if (!container || !block) return;
    if ([container isKindOfClass:[NSArray class]] || [container isKindOfClass:[NSSet class]]) {
        for (id item in container) {
            block(item);
        }
        return;
    }
    if ([container isKindOfClass:[NSDictionary class]]) {
        [(NSDictionary *)container enumerateKeysAndObjectsUsingBlock:^(__unused id key, id obj, __unused BOOL *stop) {
            if ([obj isKindOfClass:[NSArray class]]) {
                for (id sub in (NSArray *)obj) block(sub);
            } else {
                block(obj);
            }
        }];
        return;
    }
    block(container);
}

static void ZLModSnapshotEntities(id container, NSString *fallbackThreadId) {
    if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall] || !container) return;
    ZLModEnumerateChatEntities(container, ^(id entity) {
        if (!entity) return;
        // If someone loaded a chat containing already-recalled bubbles, skip caching placeholder text.
        if (ZLModSafeBoolProperty(entity, sel_registerName("isMessageUndoOrDelete"), NO)) return;

        int64_t gid = 0, cid = 0;
        NSString *msg = nil, *sName = nil, *sId = nil, *tid = nil;
        NSTimeInterval ts = 0;
        ZLModExtractChatEntityFields(entity, fallbackThreadId, &gid, &cid, &msg, &sName, &sId, &tid, &ts);
        if (gid <= 0 && cid <= 0) return;

        NSData *photoData = nil;
        if (ZLModSafeBoolProperty(entity, sel_registerName("isPhotoType"), NO) ||
            ZLModSafeBoolProperty(entity, sel_registerName("isMessagePhoto"), NO)) {
            photoData = ZLModExtractCompressedPhotoData(entity);
        }

        if ((msg.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(msg)) || photoData.length > 0) {
            [[ZLModAntiRecallStore shared] cacheLiveSnapshotWithGlobalId:gid
                                                                clientId:cid
                                                                 message:msg
                                                              senderName:sName
                                                                senderId:sId
                                                                threadId:tid
                                                               timestamp:ts
                                                               imageData:photoData];
        }
    });
}

static void ZLModCaptureRecalledEntity(id entity,
                                       int64_t explicitGlobalId,
                                       int64_t explicitClientId,
                                       NSString *fallbackThreadId) {
    if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) return;
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return;

    int64_t gid = 0, cid = 0;
    NSString *msg = nil, *sName = nil, *sId = nil, *tid = nil;
    NSTimeInterval ts = 0;
    if (entity) {
        ZLModExtractChatEntityFields(entity, fallbackThreadId, &gid, &cid, &msg, &sName, &sId, &tid, &ts);
    }
    if (explicitGlobalId > 0) gid = explicitGlobalId;
    if (explicitClientId > 0) cid = explicitClientId;
    if (gid <= 0 && cid <= 0) return;

    ZLModAntiRecallStore *store = [ZLModAntiRecallStore shared];
    ZLModLiveMessageSnapshot *cached = [store liveSnapshotForAccountScope:scope globalId:gid clientId:cid];

    NSData *photoData = entity ? ZLModExtractCompressedPhotoData(entity) : nil;
    if (cached) {
        if (cached.message.length > 0 && (msg.length == 0 || ZLModTextLooksLikeRecallPlaceholder(msg))) {
            msg = cached.message;
        }
        if (sName.length == 0) sName = cached.senderName;
        if (sId.length == 0) sId = cached.senderId;
        if (tid.length == 0) tid = cached.threadId;
        if (ts <= 0) ts = cached.timestamp;
        if (photoData.length == 0) photoData = cached.imageData;
    }

    BOOL validMsg = (msg.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(msg));
    if (validMsg || photoData.length > 0) {
        [store saveSnapshotWithGlobalId:gid
                               clientId:cid
                                message:validMsg ? msg : @"[Hình ảnh]"
                             senderName:sName
                               senderId:sId
                               threadId:tid
                              timestamp:ts
                              imageData:photoData];
    }
}

#pragma mark - Chat Bubble "Hiện / Ẩn" (In-Place Unhide Recalled Message) feature

static const NSInteger kZLModActionUnhideRecall = 99001;
static const NSInteger kZLModActionHideRecall   = 99002;

static os_unfair_lock gUnhiddenLock = OS_UNFAIR_LOCK_INIT;
static NSMutableSet<NSString *> *gUnhiddenMessageKeys = nil;
static const char * const kZLModOrigRecallTextKey = "ZLModOrigRecallText";

static NSString *ZLModUnhiddenKey(NSString *accountScope, NSString *threadId, int64_t gid, int64_t cid) {
    NSString *scope = accountScope.length ? accountScope : (ZLModCurrentAccountScope() ?: @"anon");
    NSString *tid = threadId.length ? threadId : @"*";
    if (gid > 0) return [NSString stringWithFormat:@"%@:%@:g_%lld", scope, tid, (long long)gid];
    if (cid > 0) return [NSString stringWithFormat:@"%@:%@:c_%lld", scope, tid, (long long)cid];
    return nil;
}

static void ZLModClearUnhiddenMessages(void) {
    os_unfair_lock_lock(&gUnhiddenLock);
    [gUnhiddenMessageKeys removeAllObjects];
    os_unfair_lock_unlock(&gUnhiddenLock);
}

static BOOL ZLModIsMessageUnhidden(NSString *accountScope, NSString *threadId, int64_t gid, int64_t cid) {
    NSString *key = ZLModUnhiddenKey(accountScope, threadId, gid, cid);
    if (key.length == 0) return NO;
    os_unfair_lock_lock(&gUnhiddenLock);
    BOOL exists = [gUnhiddenMessageKeys containsObject:key];
    if (!exists && threadId.length > 0) {
        NSString *wildcardKey = ZLModUnhiddenKey(accountScope, @"*", gid, cid);
        if (wildcardKey) exists = [gUnhiddenMessageKeys containsObject:wildcardKey];
    }
    os_unfair_lock_unlock(&gUnhiddenLock);
    return exists;
}

static void ZLModSetMessageUnhidden(NSString *accountScope, NSString *threadId, int64_t gid, int64_t cid, BOOL unhidden) {
    NSString *key = ZLModUnhiddenKey(accountScope, threadId, gid, cid);
    if (key.length == 0) return;
    os_unfair_lock_lock(&gUnhiddenLock);
    if (!gUnhiddenMessageKeys) {
        gUnhiddenMessageKeys = [NSMutableSet set];
    }
    if (unhidden) {
        [gUnhiddenMessageKeys addObject:key];
    } else {
        [gUnhiddenMessageKeys removeObject:key];
        NSString *wildcardKey = ZLModUnhiddenKey(accountScope, @"*", gid, cid);
        if (wildcardKey) [gUnhiddenMessageKeys removeObject:wildcardKey];
    }
    os_unfair_lock_unlock(&gUnhiddenLock);
}

static UIImage *ZLModExtractPhotoFromChat(id chat, int64_t gid, int64_t cid) {
    UIImage *stored = [[ZLModAntiRecallStore shared] recalledImageForGlobalId:gid clientId:cid];
    if (stored) return stored;
    return ZLModExtractDirectPhotoFromChat(chat);
}

static NSString *ZLModResolveRecalledText(id chat, int64_t gid, int64_t cid) {
    NSString *scope = ZLModCurrentAccountScope();
    ZLModAntiRecallStore *store = [ZLModAntiRecallStore shared];

    // 1. Persistent decrypted store
    NSString *decrypted = [store recalledTextForGlobalId:gid clientId:cid];
    if (decrypted.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(decrypted)) {
        return decrypted;
    }

    // 2. Live snapshot
    ZLModLiveMessageSnapshot *snap = [store liveSnapshotForAccountScope:scope globalId:gid clientId:cid];
    if (snap.message.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(snap.message)) {
        return snap.message;
    }

    // 3. ChatEntity pre-recall ivar (_originTextRecallMsg)
    if (chat) {
        NSString *origRecall = ZLModSafeStringProperty(chat, sel_registerName("_originTextRecallMsg"));
        if (origRecall.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(origRecall)) {
            return origRecall;
        }
    }

    return nil;
}

static UILabel *ZLModFindRecallLabel(UIView *view, BOOL isUnhiding) {
    if (!view) return nil;
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        if (isUnhiding) {
            NSString *curText = lbl.text;
            if (curText.length > 0) {
                BOOL looksLikeRecalled = [curText localizedCaseInsensitiveContainsString:@"thu hồi"] ||
                                         [curText localizedCaseInsensitiveContainsString:@"recalled"];
                if (looksLikeRecalled) {
                    return lbl;
                }
            }
        } else {
            NSString *orig = objc_getAssociatedObject(lbl, kZLModOrigRecallTextKey);
            if (orig.length > 0) {
                return lbl;
            }
        }
    }
    for (UIView *sub in view.subviews) {
        UILabel *found = ZLModFindRecallLabel(sub, isUnhiding);
        if (found) return found;
    }
    return nil;
}

static BOOL ZLModUpdateTextInViewHierarchy(UIView *view, NSString *newText, BOOL isUnhiding) {
    UILabel *targetLabel = ZLModFindRecallLabel(view, isUnhiding);
    if (!targetLabel) return NO;

    if (isUnhiding) {
        NSString *curText = targetLabel.text;
        objc_setAssociatedObject(targetLabel, kZLModOrigRecallTextKey, curText, OBJC_ASSOCIATION_COPY_NONATOMIC);
        targetLabel.text = newText;
        targetLabel.numberOfLines = 0;
        [targetLabel sizeToFit];
        return YES;
    } else {
        NSString *orig = objc_getAssociatedObject(targetLabel, kZLModOrigRecallTextKey);
        if (orig.length > 0) {
            targetLabel.text = orig;
            objc_setAssociatedObject(targetLabel, kZLModOrigRecallTextKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            [targetLabel sizeToFit];
            return YES;
        }
        return NO;
    }
}

static UIView *ZLModFindContainingCellOrRoot(UIView *view) {
    UIView *p = view;
    UIView *root = view;
    while (p) {
        root = p;
        if ([p isKindOfClass:[UITableViewCell class]] || [p isKindOfClass:[UICollectionViewCell class]]) {
            return p;
        }
        p = p.superview;
    }
    return root;
}

static void ZLModApplyRecallTextInPlace(UIView *menuButton, NSString *text, BOOL isUnhiding) {
    if (!menuButton) return;
    UIView *container = ZLModFindContainingCellOrRoot(menuButton);
    ZLModUpdateTextInViewHierarchy(container, text, isUnhiding);
    [container setNeedsLayout];
    [container layoutIfNeeded];
}

static void ZLModRebuildTalkTableItemAndReloadCell(id menuButton, id chat, NSString *targetText) {
    if (!targetText) return;
    @try {
        id item = menuButton ? ZLModSafeObjectProperty(menuButton, sel_registerName("item")) : nil;
        if (item) {
            SEL setHtmlSel = sel_registerName("setHtmlMessage:");
            if ([item respondsToSelector:setHtmlSel]) {
                ((void (*)(id, SEL, id))objc_msgSend)(item, setHtmlSel, targetText);
            }
            SEL createParserSel = sel_registerName("createParserForMessageItemWithText:allowParseAll:");
            if ([item respondsToSelector:createParserSel]) {
                ((void (*)(id, SEL, id, BOOL))objc_msgSend)(item, createParserSel, targetText, YES);
            }
            SEL parseFontSel = sel_registerName("parseMessageFontIfNeed");
            if ([item respondsToSelector:parseFontSel]) {
                ((void (*)(id, SEL))objc_msgSend)(item, parseFontSel);
            }
            SEL setItemSizeSel = sel_registerName("setItemSize:");
            if ([item respondsToSelector:setItemSizeSel]) {
                ((void (*)(id, SEL, CGSize))objc_msgSend)(item, setItemSizeSel, CGSizeZero);
            }
            SEL setCellHeightSel = sel_registerName("setCellHeight:");
            if ([item respondsToSelector:setCellHeightSel]) {
                ((void (*)(id, SEL, CGFloat))objc_msgSend)(item, setCellHeightSel, 0.0);
            }
            SEL setLayoutInfoSel = sel_registerName("setLayoutInfo:");
            if ([item respondsToSelector:setLayoutInfoSel]) {
                ((void (*)(id, SEL, id))objc_msgSend)(item, setLayoutInfoSel, nil);
            }
            SEL setNeedRecalcSel = sel_registerName("setNeedRecalculateCellHeight:");
            if ([item respondsToSelector:setNeedRecalcSel]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(item, setNeedRecalcSel, YES);
            }

            if ([menuButton isKindOfClass:[UIView class]]) {
                UIView *cell = ZLModFindContainingCellOrRoot((UIView *)menuButton);
                id niLbl = ZLModSafeObjectProperty(cell, sel_registerName("niAttributedLabel"));
                id parser = ZLModSafeObjectProperty(item, sel_registerName("htmlParser"));
                if (niLbl && parser) {
                    SEL setParserSel = sel_registerName("setHtmlParser:");
                    SEL applyConfigSel = sel_registerName("applyHtmlParserConfig");
                    if ([niLbl respondsToSelector:setParserSel]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(niLbl, setParserSel, parser);
                    }
                    if ([niLbl respondsToSelector:applyConfigSel]) {
                        ((void (*)(id, SEL))objc_msgSend)(niLbl, applyConfigSel);
                    }
                }
            }
        }

        if (chat) {
            SEL reloadSel = sel_registerName("reloadCellIfNeed");
            if ([chat respondsToSelector:reloadSel]) {
                ((void (*)(id, SEL))objc_msgSend)(chat, reloadSel);
            }
        }
    } @catch (__unused NSException *e) {}
}

static id ZLModMakeRecallMenuItem(id template, NSString *title, NSString *symbolName, NSInteger actionId) {
    Class vmClass = NSClassFromString(@"ContextMenuViewModel");
    if (!vmClass) return nil;
    id vm = [[vmClass alloc] init];
    if (!vm) return nil;

    if (template && [template isKindOfClass:vmClass]) {
        static NSArray<NSArray<NSString *> *> *pairs;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            pairs = @[
                @[@"textColor", @"setTextColor:"],
                @[@"iconColor", @"setIconColor:"],
                @[@"disabledTextColor", @"setDisabledTextColor:"],
                @[@"disabledIconColor", @"setDisabledIconColor:"],
            ];
        });
        for (NSArray<NSString *> *pair in pairs) {
            SEL getter = NSSelectorFromString(pair[0]);
            SEL setter = NSSelectorFromString(pair[1]);
            if (![template respondsToSelector:getter] || ![vm respondsToSelector:setter]) continue;
            id value = ZLModSafeObjectProperty(template, getter);
            if (value) ((void (*)(id, SEL, id))objc_msgSend)(vm, setter, value);
        }
    }

    SEL setTextSel = sel_registerName("setText:");
    if ([vm respondsToSelector:setTextSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(vm, setTextSel, title ?: @"");
    }
    SEL setMenuTypeSel = sel_registerName("setMenuType:");
    if ([vm respondsToSelector:setMenuTypeSel]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(vm, setMenuTypeSel, actionId);
    }
    UIImage *icon = symbolName.length > 0 ? [UIImage systemImageNamed:symbolName] : nil;
    if (!icon) icon = [UIImage systemImageNamed:@"eye"];
    if (icon) {
        icon = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        SEL setIconSel = sel_registerName("setIconImage:");
        if ([vm respondsToSelector:setIconSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(vm, setIconSel, icon);
        }
    }
    return vm;
}

@interface ZLModPhotoPreviewViewController : UIViewController
@property (nonatomic, strong) UIImage *photo;
@property (nonatomic, copy) NSString *senderName;
@end

@implementation ZLModPhotoPreviewViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    CGFloat navH = 56.0;
    CGFloat topSafe = 44.0;
    if (@available(iOS 11.0, *)) {
        topSafe = self.view.safeAreaInsets.top > 0 ? self.view.safeAreaInsets.top : 44.0;
    }

    UINavigationBar *navBar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, topSafe, self.view.bounds.size.width, navH)];
    navBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    navBar.barStyle = UIBarStyleBlack;
    navBar.translucent = YES;

    NSString *navTitle = self.senderName.length ? [NSString stringWithFormat:@"Ảnh từ %@", self.senderName] : @"Ảnh đã thu hồi";
    UINavigationItem *navItem = [[UINavigationItem alloc] initWithTitle:navTitle];
    UIBarButtonItem *closeBtn = [[UIBarButtonItem alloc] initWithTitle:@"Đóng" style:UIBarButtonItemStyleDone target:self action:@selector(closeTapped)];
    closeBtn.tintColor = [UIColor whiteColor];
    navItem.rightBarButtonItem = closeBtn;
    [navBar pushNavigationItem:navItem animated:NO];
    [self.view addSubview:navBar];

    CGFloat bottomBarH = 70.0;
    CGFloat bottomSafe = 20.0;
    if (@available(iOS 11.0, *)) {
        bottomSafe = self.view.safeAreaInsets.bottom > 0 ? self.view.safeAreaInsets.bottom : 20.0;
    }
    CGFloat totalBottomH = bottomBarH + bottomSafe;
    CGFloat imgTop = topSafe + navH;
    CGFloat imgH = self.view.bounds.size.height - imgTop - totalBottomH;

    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(0, imgTop, self.view.bounds.size.width, imgH)];
    iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.image = self.photo;
    iv.userInteractionEnabled = YES;
    [self.view addSubview:iv];

    UIView *bottomBar = [[UIView alloc] initWithFrame:CGRectMake(0, self.view.bounds.size.height - totalBottomH, self.view.bounds.size.width, totalBottomH)];
    bottomBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    bottomBar.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.8];
    [self.view addSubview:bottomBar];

    UIButton *saveBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    saveBtn.frame = CGRectMake(20, 10, 140, 44);
    [saveBtn setTitle:@" Lưu vào Ảnh" forState:UIControlStateNormal];
    [saveBtn setImage:[UIImage systemImageNamed:@"square.and.arrow.down"] forState:UIControlStateNormal];
    [saveBtn setTintColor:[UIColor whiteColor]];
    saveBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [saveBtn addTarget:self action:@selector(saveTapped) forControlEvents:UIControlEventTouchUpInside];
    [bottomBar addSubview:saveBtn];

    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    copyBtn.frame = CGRectMake(self.view.bounds.size.width - 160, 10, 140, 44);
    copyBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    copyBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [copyBtn setTitle:@" Sao chép ảnh" forState:UIControlStateNormal];
    [copyBtn setImage:[UIImage systemImageNamed:@"doc.on.doc"] forState:UIControlStateNormal];
    [copyBtn setTintColor:[UIColor whiteColor]];
    [copyBtn addTarget:self action:@selector(copyTapped) forControlEvents:UIControlEventTouchUpInside];
    [bottomBar addSubview:copyBtn];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)saveTapped {
    if (self.photo) {
        UIImageWriteToSavedPhotosAlbum(self.photo, self, @selector(image:didFinishSavingWithError:contextInfo:), nil);
    }
}

- (void)image:(__unused UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(__unused void *)contextInfo {
    if (error) {
        ZLModShowToast(@"Lỗi khi lưu ảnh vào Thư viện");
    } else {
        ZLModShowToast(@"Đã lưu ảnh vào Thư viện Ảnh");
    }
}

- (void)copyTapped {
    if (self.photo) {
        [UIPasteboard generalPasteboard].image = self.photo;
        ZLModShowToast(@"Đã sao chép ảnh vào bộ nhớ tạm");
    }
}

@end

static BOOL ZLModIsChatRecalled(id chat, id item) {
    if (chat) {
        if (ZLModSafeBoolProperty(chat, sel_registerName("isMessageUndoOrDelete"), NO)) {
            return YES;
        }
        if (ZLModSafeBoolProperty(chat, sel_registerName("_isRecallDelByMySelf"), NO)) {
            return YES;
        }
        NSString *origText = ZLModSafeStringProperty(chat, sel_registerName("_originTextRecallMsg"));
        if (origText.length > 0) return YES;

        NSString *rawMsg = ZLModRawChatMessage(chat);
        if (ZLModTextLooksLikeRecallPlaceholder(rawMsg)) {
            return YES;
        }
    }
    if (item && ZLModSafeBoolProperty(item, sel_registerName("isMessageUndoOrDelete"), NO)) {
        return YES;
    }
    if (chat) {
        int64_t gid = 0, cid = 0;
        ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, NULL, NULL, NULL, NULL);
        if ([[ZLModAntiRecallStore shared] recalledTextForGlobalId:gid clientId:cid].length > 0) {
            return YES;
        }
    }
    return NO;
}

void ZLModAntiRecallInstall(void) {
    NSUInteger installed = 0;
    gChatEntityClass = NSClassFromString(@"ChatEntity");

    // 1. ConversationModel incoming / loaded / DB recall entry points
    Class convModelCls = NSClassFromString(@"ConversationModel");
    if (convModelCls) {
        SEL didLoadSel = sel_registerName("didLoadChats:config:");
        if (ZLModClassHasInstanceMethod(convModelCls, didLoadSel)) {
            IMP orig = class_getMethodImplementation(convModelCls, didLoadSel);
            if (ZLModReplaceMethod(convModelCls, didLoadSel, 2, "v", ^(id selfObj, id chats, id config) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && chats) {
                    NSString *convTid = ZLModSafeStringProperty(selfObj, sel_registerName("threadId"));
                    ZLModSnapshotEntities(chats, convTid);
                }
                if (orig) ((void (*)(id, SEL, id, id))orig)(selfObj, didLoadSel, chats, config);
            })) {
                installed++;
            }
        }

        SEL insertIncomingSel = sel_registerName("insertIncomingMsg:completion:");
        if (ZLModClassHasInstanceMethod(convModelCls, insertIncomingSel)) {
            IMP orig = class_getMethodImplementation(convModelCls, insertIncomingSel);
            if (ZLModReplaceMethod(convModelCls, insertIncomingSel, 2, "v", ^(id selfObj, id chats, id completion) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && chats) {
                    NSString *convTid = ZLModSafeStringProperty(selfObj, sel_registerName("threadId"));
                    ZLModSnapshotEntities(chats, convTid);
                }
                if (orig) ((void (*)(id, SEL, id, id))orig)(selfObj, insertIncomingSel, chats, completion);
            })) {
                installed++;
            }
        }

        SEL offlineSel = sel_registerName("processInsertOfflineMsgs:");
        if (ZLModClassHasInstanceMethod(convModelCls, offlineSel)) {
            IMP orig = class_getMethodImplementation(convModelCls, offlineSel);
            if (ZLModReplaceMethod(convModelCls, offlineSel, 1, "@", ^id(id selfObj, id msgs) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && msgs) {
                    NSString *convTid = ZLModSafeStringProperty(selfObj, sel_registerName("threadId"));
                    ZLModSnapshotEntities(msgs, convTid);
                }
                return orig ? ((id (*)(id, SEL, id))orig)(selfObj, offlineSel, msgs) : nil;
            })) {
                installed++;
            }
        }

        SEL recallSel = sel_registerName("updateDBWhenRecalledChats:completion:");
        if (ZLModClassHasInstanceMethod(convModelCls, recallSel)) {
            IMP orig = class_getMethodImplementation(convModelCls, recallSel);
            if (ZLModReplaceMethod(convModelCls, recallSel, 2, "v", ^(id selfObj, id recalledChats, id completion) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && recalledChats) {
                    NSString *convTid = ZLModSafeStringProperty(selfObj, sel_registerName("threadId"));
                    ZLModEnumerateChatEntities(recalledChats, ^(id entity) {
                        ZLModCaptureRecalledEntity(entity, 0, 0, convTid);
                    });
                }
                if (orig) ((void (*)(id, SEL, id, id))orig)(selfObj, recallSel, recalledChats, completion);
            })) {
                installed++;
            }
        }
    }

    // 2. ChatDataManager live incoming-message entry points
    Class chatMgrCls = NSClassFromString(@"ChatDataManager");
    if (chatMgrCls) {
        SEL addChatsSel = sel_registerName("addChats:byUserId:willAlert:fromSrc:");
        if (ZLModClassHasInstanceMethod(chatMgrCls, addChatsSel)) {
            IMP orig = class_getMethodImplementation(chatMgrCls, addChatsSel);
            if (ZLModReplaceMethod(chatMgrCls, addChatsSel, 4, "v",
                                   ^(id selfObj, id chats, id userId, BOOL willAlert, NSInteger src) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && chats) {
                    ZLModSnapshotEntities(chats, nil);
                }
                if (orig) ((void (*)(id, SEL, id, id, BOOL, NSInteger))orig)(selfObj, addChatsSel, chats, userId, willAlert, src);
            })) {
                installed++;
            }
        }

        SEL addChatSel = sel_registerName("addChat:byUserId:willAlert:fromSrc:");
        if (ZLModClassHasInstanceMethod(chatMgrCls, addChatSel)) {
            IMP orig = class_getMethodImplementation(chatMgrCls, addChatSel);
            if (ZLModReplaceMethod(chatMgrCls, addChatSel, 4, "v",
                                   ^(id selfObj, id chat, id userId, BOOL willAlert, NSInteger src) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && chat) {
                    ZLModSnapshotEntities(chat, nil);
                }
                if (orig) ((void (*)(id, SEL, id, id, BOOL, NSInteger))orig)(selfObj, addChatSel, chat, userId, willAlert, src);
            })) {
                installed++;
            }
        }

        SEL addChatFullSel = sel_registerName("addChat:byUserId:willAlert:fromSrc:insertDBsuccess:insertDBFailure:");
        if (ZLModClassHasInstanceMethod(chatMgrCls, addChatFullSel)) {
            IMP orig = class_getMethodImplementation(chatMgrCls, addChatFullSel);
            if (ZLModReplaceMethod(chatMgrCls, addChatFullSel, 6, "v",
                                   ^(id selfObj, id chat, id userId, BOOL willAlert, NSInteger src, id onSuccess, id onFailure) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && chat) {
                    ZLModSnapshotEntities(chat, nil);
                }
                if (orig) {
                    ((void (*)(id, SEL, id, id, BOOL, NSInteger, id, id))orig)(
                        selfObj, addChatFullSel, chat, userId, willAlert, src, onSuccess, onFailure);
                }
            })) {
                installed++;
            }
        }
    }

    // 2b. UndoChatProcessor & ChatUIManager — Zalo's authoritative recall ("Undo") pipeline.
    // +[UndoChatProcessor updateUndoMessageContent:] runs BEFORE Zalo overwrites chat.mediatype
    // and chat.message with "Tin nhắn đã được thu hồi".
    Class undoProcCls = NSClassFromString(@"UndoChatProcessor");
    if (undoProcCls) {
        SEL updateContentSel = sel_registerName("updateUndoMessageContent:");
        if (ZLModClassHasClassMethod(undoProcCls, updateContentSel)) {
            IMP orig = method_getImplementation(class_getClassMethod(undoProcCls, updateContentSel));
            if (ZLModReplaceClassMethod(undoProcCls, updateContentSel, 1, "v", ^(id clsObj, id chatEntity) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && chatEntity) {
                    ZLModCaptureRecalledEntity(chatEntity, 0, 0, nil);
                }
                if (orig) ((void (*)(id, SEL, id))orig)(clsObj, updateContentSel, chatEntity);
            })) {
                installed++;
            }
        }

        SEL updateDBSingleSel = sel_registerName("updateDBUndoWithChatEntity:undoGlobalId:undoClientId:fromSrc:completion:");
        if (ZLModClassHasClassMethod(undoProcCls, updateDBSingleSel)) {
            IMP orig = method_getImplementation(class_getClassMethod(undoProcCls, updateDBSingleSel));
            if (ZLModReplaceClassMethod(undoProcCls, updateDBSingleSel, 5, "v",
                                        ^(id clsObj, id chatEntity, int64_t undoGid, int64_t undoCid, NSInteger src, id completion) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
                    ZLModCaptureRecalledEntity(chatEntity, undoGid, undoCid, nil);
                }
                if (orig) {
                    ((void (*)(id, SEL, id, int64_t, int64_t, NSInteger, id))orig)(
                        clsObj, updateDBSingleSel, chatEntity, undoGid, undoCid, src, completion);
                }
            })) {
                installed++;
            }
        }

        SEL updateDBMultiSel = sel_registerName("updateDBUndoWithChatEntities:completion:");
        if (ZLModClassHasClassMethod(undoProcCls, updateDBMultiSel)) {
            IMP orig = method_getImplementation(class_getClassMethod(undoProcCls, updateDBMultiSel));
            if (ZLModReplaceClassMethod(undoProcCls, updateDBMultiSel, 2, "v", ^(id clsObj, id entities, id completion) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && entities) {
                    ZLModEnumerateChatEntities(entities, ^(id entity) {
                        ZLModCaptureRecalledEntity(entity, 0, 0, nil);
                    });
                }
                if (orig) ((void (*)(id, SEL, id, id))orig)(clsObj, updateDBMultiSel, entities, completion);
            })) {
                installed++;
            }
        }
    }

    Class chatUIMgrCls = NSClassFromString(@"ChatUIManager");
    if (chatUIMgrCls) {
        SEL sockUndoSel = sel_registerName("processUndoWithSocketChatEntity:");
        if (ZLModClassHasClassMethod(chatUIMgrCls, sockUndoSel)) {
            IMP orig = method_getImplementation(class_getClassMethod(chatUIMgrCls, sockUndoSel));
            if (ZLModReplaceClassMethod(chatUIMgrCls, sockUndoSel, 1, "v", ^(id clsObj, id sockChat) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && sockChat) {
                    ZLModCaptureRecalledEntity(sockChat, 0, 0, nil);
                }
                if (orig) ((void (*)(id, SEL, id))orig)(clsObj, sockUndoSel, sockChat);
            })) {
                installed++;
            }
        }
    }

    // 3. ChatEntity preview & non-recursive message hooks
    Class chatEntityCls = gChatEntityClass;
    if (chatEntityCls) {
        SEL previewSel = sel_registerName("_getRecalledMsgPreviewFromSource:");
        if (ZLModClassHasInstanceMethod(chatEntityCls, previewSel)) {
            IMP orig = class_getMethodImplementation(chatEntityCls, previewSel);
            if (ZLModReplaceMethod(chatEntityCls, previewSel, 1, "@", ^id(id selfObj, NSInteger source) {
                id origPreview = orig ? ((id (*)(id, SEL, NSInteger))orig)(selfObj, previewSel, source) : nil;
                if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
                    return origPreview;
                }
                int64_t gid = 0, cid = 0;
                NSString *tid = nil;
                ZLModExtractChatEntityFields(selfObj, nil, &gid, &cid, NULL, NULL, NULL, &tid, NULL);
                if (gid <= 0 && cid <= 0) return origPreview;

                NSString *scope = ZLModCurrentAccountScope();
                if (ZLModIsMessageUnhidden(scope, tid, gid, cid)) {
                    NSString *unhiddenText = ZLModResolveRecalledText(selfObj, gid, cid);
                    if (unhiddenText.length > 0) return unhiddenText;
                }

                NSString *notice = [[ZLModAntiRecallStore shared] formattedNoticeForGlobalId:gid clientId:cid];
                return (notice.length > 0) ? notice : origPreview;
            })) {
                installed++;
            }
        }

        SEL messageSel = sel_registerName("message");
        if (ZLModClassHasInstanceMethod(chatEntityCls, messageSel)) {
            IMP orig = class_getMethodImplementation(chatEntityCls, messageSel);
            gOrigChatEntityMessageIMP = orig;
            if (ZLModReplaceMethod(chatEntityCls, messageSel, 0, "@", ^id(id selfObj) {
                id origMsg = orig ? ((id (*)(id, SEL))orig)(selfObj, messageSel) : nil;
                if (gInChatEntityMessageHook || ![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
                    return origMsg;
                }
                gInChatEntityMessageHook = YES;
                @try {
                    int64_t gid = 0, cid = 0;
                    NSString *tid = nil;
                    ZLModExtractChatEntityFields(selfObj, nil, &gid, &cid, NULL, NULL, NULL, &tid, NULL);
                    if (gid > 0 || cid > 0) {
                        NSString *scope = ZLModCurrentAccountScope();
                        if (ZLModIsMessageUnhidden(scope, tid, gid, cid)) {
                            NSString *unhidden = ZLModResolveRecalledText(selfObj, gid, cid);
                            if (unhidden.length > 0) return unhidden;
                        }
                    }
                } @catch (__unused NSException *e) {
                } @finally {
                    gInChatEntityMessageHook = NO;
                }
                return origMsg;
            })) {
                installed++;
            } else {
                gOrigChatEntityMessageIMP = NULL;
            }
        }
    }

    // 3c. MessageTableItem & TalkTableItem hooks so unhidden recalled bubbles render with
    // exact pre-recall text and normal primary text color inside BaseChatTVC.
    Class msgTableItemCls = NSClassFromString(@"MessageTableItem");
    if (msgTableItemCls) {
        SEL dispMsgSel = sel_registerName("displayMessageForChatEntity:");
        if (ZLModClassHasClassMethod(msgTableItemCls, dispMsgSel)) {
            IMP orig = method_getImplementation(class_getClassMethod(msgTableItemCls, dispMsgSel));
            if (ZLModReplaceClassMethod(msgTableItemCls, dispMsgSel, 1, "@", ^id(id clsObj, id chatEntity) {
                id origText = orig ? ((id (*)(id, SEL, id))orig)(clsObj, dispMsgSel, chatEntity) : nil;
                if (!chatEntity || ![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
                    return origText;
                }
                int64_t gid = 0, cid = 0;
                NSString *tid = nil;
                ZLModExtractChatEntityFields(chatEntity, nil, &gid, &cid, NULL, NULL, NULL, &tid, NULL);
                if (gid > 0 || cid > 0) {
                    NSString *scope = ZLModCurrentAccountScope();
                    if (ZLModIsMessageUnhidden(scope, tid, gid, cid)) {
                        NSString *unhidden = ZLModResolveRecalledText(chatEntity, gid, cid);
                        if (unhidden.length > 0) return unhidden;
                    }
                }
                return origText;
            })) {
                installed++;
            }
        }
    }

    Class talkItemCls = NSClassFromString(@"TalkTableItem");
    if (talkItemCls) {
        SEL parserSel = sel_registerName("createParserForMessageItemWithText:allowParseAll:");
        if (ZLModClassHasInstanceMethod(talkItemCls, parserSel)) {
            IMP orig = class_getMethodImplementation(talkItemCls, parserSel);
            if (ZLModReplaceMethod(talkItemCls, parserSel, 2, "v", ^(id selfObj, id text, BOOL allowParseAll) {
                if (orig) ((void (*)(id, SEL, id, BOOL))orig)(selfObj, parserSel, text, allowParseAll);
                if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) return;
                @try {
                    id chat = ZLModSafeObjectProperty(selfObj, sel_registerName("chatEntity"));
                    if (!chat) return;
                    int64_t gid = 0, cid = 0;
                    NSString *tid = nil;
                    ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, NULL, NULL, &tid, NULL);
                    NSString *scope = ZLModCurrentAccountScope();
                    if (ZLModIsMessageUnhidden(scope, tid, gid, cid)) {
                        id parser = ZLModSafeObjectProperty(selfObj, sel_registerName("htmlParser"));
                        id style = parser ? ZLModSafeObjectProperty(parser, sel_registerName("style")) : nil;
                        Class azColorCls = NSClassFromString(@"AZColor");
                        SEL primarySel = sel_registerName("CSCPrimaryText");
                        SEL setAzColorSel = sel_registerName("setAz_textColor:");
                        SEL setZdsColorSel = sel_registerName("setZds_textColor:");
                        if (style && [style respondsToSelector:setZdsColorSel]) {
                            ((void (*)(id, SEL, id))objc_msgSend)(style, setZdsColorSel, nil);
                        }
                        if (style && azColorCls && [azColorCls respondsToSelector:primarySel] &&
                            [style respondsToSelector:setAzColorSel]) {
                            id primary = ((id (*)(id, SEL))objc_msgSend)(azColorCls, primarySel);
                            if (primary) {
                                ((void (*)(id, SEL, id))objc_msgSend)(style, setAzColorSel, primary);
                            }
                        }
                    }
                } @catch (__unused NSException *e) {}
            })) {
                installed++;
            }
        }
    }

    // 4. MenuButton hooks for Chat Bubble "Hiện / Ẩn" in-place feature
    Class menuBtnCls = NSClassFromString(@"MenuButton");
    if (menuBtnCls) {
        SEL showMenuSel = sel_registerName("showContextMenuViewWithMenuItemArray:hasReaction:");
        if (ZLModClassHasInstanceMethod(menuBtnCls, showMenuSel)) {
            IMP orig = class_getMethodImplementation(menuBtnCls, showMenuSel);
            if (ZLModReplaceMethod(menuBtnCls, showMenuSel, 2, "v", ^(id selfObj, id itemArray, BOOL hasReaction) {
                NSArray *finalArray = itemArray;
                @try {
                    if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
                        id item = ZLModSafeObjectProperty(selfObj, sel_registerName("item"));
                        id chat = ZLModSafeObjectProperty(selfObj, sel_registerName("chatEntity"));
                        if (!chat && item) {
                            chat = ZLModSafeObjectProperty(item, sel_registerName("chatEntity"));
                        }
                        if (chat || item) {
                            int64_t gid = 0, cid = 0;
                            NSString *tid = nil;
                            if (chat) {
                                ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, NULL, NULL, &tid, NULL);
                            }
                            NSString *scope = ZLModCurrentAccountScope();
                            BOOL isRecalled = ZLModIsChatRecalled(chat, item);
                            BOOL isUnhidden = (gid > 0 || cid > 0) && ZLModIsMessageUnhidden(scope, tid, gid, cid);

                            if (isRecalled || isUnhidden) {
                                NSMutableArray *mutableItems = [itemArray isKindOfClass:[NSArray class]]
                                    ? [itemArray mutableCopy]
                                    : [NSMutableArray array];

                                NSIndexSet *existing = [mutableItems indexesOfObjectsPassingTest:^BOOL(id obj, __unused NSUInteger idx, __unused BOOL *stop) {
                                    NSInteger mt = (NSInteger)ZLModSafeInt64Property(obj, sel_registerName("menuType"), 0);
                                    return (mt == kZLModActionUnhideRecall || mt == kZLModActionHideRecall);
                                }];
                                if (existing.count > 0) {
                                    [mutableItems removeObjectsAtIndexes:existing];
                                }

                                id template = mutableItems.firstObject;
                                id menuItem = isUnhidden
                                    ? ZLModMakeRecallMenuItem(template, @"Ẩn", @"eye.slash", kZLModActionHideRecall)
                                    : ZLModMakeRecallMenuItem(template, @"Hiện", @"eye", kZLModActionUnhideRecall);
                                if (menuItem) {
                                    [mutableItems insertObject:menuItem atIndex:0];
                                }
                                finalArray = mutableItems;
                            }
                        }
                    }
                } @catch (__unused NSException *e) {}

                if (orig) {
                    ((void (*)(id, SEL, id, BOOL))orig)(selfObj, showMenuSel, finalArray, hasReaction);
                }
            })) {
                installed++;
            }
        }

        SEL tapSel = sel_registerName("contextMenuView:didTapAtItemType:");
        if (ZLModClassHasInstanceMethod(menuBtnCls, tapSel)) {
            IMP orig = class_getMethodImplementation(menuBtnCls, tapSel);
            if (ZLModReplaceMethod(menuBtnCls, tapSel, 2, "v", ^(id selfObj, id menuView, NSInteger itemType) {
                if (itemType == kZLModActionUnhideRecall) {
                    id item = ZLModSafeObjectProperty(selfObj, sel_registerName("item"));
                    id chat = ZLModSafeObjectProperty(selfObj, sel_registerName("chatEntity"));
                    if (!chat && item) {
                        chat = ZLModSafeObjectProperty(item, sel_registerName("chatEntity"));
                    }

                    int64_t gid = 0, cid = 0;
                    NSString *sName = nil, *tid = nil;
                    if (chat) {
                        ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, &sName, NULL, &tid, NULL);
                    }

                    NSString *decrypted = ZLModResolveRecalledText(chat, gid, cid);
                    UIImage *photo = ZLModExtractPhotoFromChat(chat, gid, cid);

                    SEL dismissSel = sel_registerName("contextMenuViewWillDismiss:");
                    if ([selfObj respondsToSelector:dismissSel]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(selfObj, dismissSel, menuView);
                    }
                    SEL removeMenuSel = sel_registerName("dismiss");
                    if (menuView && [menuView respondsToSelector:removeMenuSel]) {
                        ((void (*)(id, SEL))objc_msgSend)(menuView, removeMenuSel);
                    }

                    if (decrypted.length == 0 && !photo) {
                        ZLModShowToast(@"Tin nhắn đã thu hồi trước khi bật Chống thu hồi");
                        return;
                    }

                    NSString *scope = ZLModCurrentAccountScope();
                    NSString *displayText = decrypted.length > 0 ? decrypted : @"[Hình ảnh đã thu hồi]";
                    ZLModSetMessageUnhidden(scope, tid, gid, cid, YES);

                    ZLModApplyRecallTextInPlace((UIView *)selfObj, displayText, YES);
                    ZLModRebuildTalkTableItemAndReloadCell(selfObj, chat, displayText);

                    if (photo) {
                        NSString *senderTitle = sName.length > 0 ? sName : nil;
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            UIViewController *top = ZLModTopPresenterViewController();
                            if (top) {
                                ZLModPhotoPreviewViewController *pvc = [[ZLModPhotoPreviewViewController alloc] init];
                                pvc.photo = photo;
                                pvc.senderName = senderTitle;
                                pvc.modalPresentationStyle = UIModalPresentationFullScreen;
                                [top presentViewController:pvc animated:YES completion:nil];
                            }
                        });
                    }

                    ZLModShowToast(@"Đã hiện tin nhắn");
                    return;
                }

                if (itemType == kZLModActionHideRecall) {
                    id item = ZLModSafeObjectProperty(selfObj, sel_registerName("item"));
                    id chat = ZLModSafeObjectProperty(selfObj, sel_registerName("chatEntity"));
                    if (!chat && item) {
                        chat = ZLModSafeObjectProperty(item, sel_registerName("chatEntity"));
                    }

                    int64_t gid = 0, cid = 0;
                    NSString *tid = nil;
                    if (chat) {
                        ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, NULL, NULL, &tid, NULL);
                    }
                    NSString *scope = ZLModCurrentAccountScope();
                    ZLModSetMessageUnhidden(scope, tid, gid, cid, NO);

                    NSString *placeholder = @"Tin nhắn đã được thu hồi";
                    ZLModApplyRecallTextInPlace((UIView *)selfObj, placeholder, NO);
                    ZLModRebuildTalkTableItemAndReloadCell(selfObj, chat, placeholder);

                    SEL dismissSel = sel_registerName("contextMenuViewWillDismiss:");
                    if ([selfObj respondsToSelector:dismissSel]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(selfObj, dismissSel, menuView);
                    }
                    SEL removeMenuSel = sel_registerName("dismiss");
                    if (menuView && [menuView respondsToSelector:removeMenuSel]) {
                        ((void (*)(id, SEL))objc_msgSend)(menuView, removeMenuSel);
                    }
                    ZLModShowToast(@"Đã ẩn tin nhắn");
                    return;
                }

                if (orig) {
                    ((void (*)(id, SEL, id, NSInteger))orig)(selfObj, tapSel, menuView, itemType);
                }
            })) {
                installed++;
            }
        }
    }

    ZLModSetModuleStatus(@"AntiRecall",
                         (installed >= 2) ? ZLModModuleStatusHookInstalled : ZLModModuleStatusNotInstalled,
                         [NSString stringWithFormat:@"hooks=%lu", (unsigned long)installed]);
    ZLMOD_LOG(@"anti-recall installed (hooks=%lu)", (unsigned long)installed);
}
