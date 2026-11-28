// language: Objective-C, file: ZLModAntiRecall.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Local-only Anti-Recall Ghost Preview with Keychain-backed AES-256-CBC + HMAC-SHA256
// storage, lock-free asynchronous HD photo vault, proactive media rescue before deletion,
// inline photo rendering inside chat bubbles, and zoom/save/share viewer.
// Never mutates Zalo's SQLite database, never touches ZLImageCache semaphores, and never
// blocks the main thread on ImageIO decoding or encryption.

#import "ZLMod.h"
#import <Photos/Photos.h>
#import <QuartzCore/QuartzCore.h>
#import <os/lock.h>
#import <math.h>

NSString *const ZLModAntiRecallNoticePrefix = @"[ZLMod Bản sao cục bộ — tin nhắn gốc đã thu hồi]";

static const NSTimeInterval kZLModAntiRecallTTLSeconds = 14.0 * 86400.0;
static const NSUInteger kZLModMaxPersistedRecalls = 300;
static const NSUInteger kZLModMaxLiveSnapshots = 600;
static const NSUInteger kZLModMaxEncryptedPhotoBytes = 15 * 1024 * 1024; // 15 MB HD vault limit
static const NSInteger kZLModInlinePhotoOverlayTag = 0x5A4C5048; // 'ZLPH'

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
@property (nonatomic, assign) BOOL isFullQualityImage;
@property (nonatomic, copy) NSArray<NSString *> *candidateImageURLs;
@end

@implementation ZLModLiveMessageSnapshot
@end

static void ZLModClearUnhiddenMessages(void);
static BOOL ZLModIsMessageUnhidden(NSString *accountScope, NSString *threadId, int64_t gid, int64_t cid);

static BOOL ZLModTextLooksLikeRecallPlaceholder(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return NO;
    return [text localizedCaseInsensitiveContainsString:@"thu hồi"] ||
           [text localizedCaseInsensitiveContainsString:@"recalled"] ||
           [text hasPrefix:@"↩ Đã thu hồi"] ||
           [text hasPrefix:ZLModAntiRecallNoticePrefix];
}

// Fast O(1) header magic check (JPEG, PNG, GIF, WebP, HEIC/HEIF/AVIF) — zero ImageIO decoding!
static BOOL ZLModLooksLikeEncodedImageData(NSData *data) {
    if (![data isKindOfClass:[NSData class]] ||
        data.length < 32 ||
        data.length > kZLModMaxEncryptedPhotoBytes) {
        return NO;
    }
    const uint8_t *b = (const uint8_t *)data.bytes;
    // JPEG: FF D8 FF
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return YES;
    // PNG: 89 50 4E 47
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return YES;
    // GIF: GIF8
    if (b[0] == 'G' && b[1] == 'I' && b[2] == 'F' && b[3] == '8') return YES;
    // WebP: RIFF....WEBP
    if (b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F' &&
        b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P') {
        return YES;
    }
    // ISO BMFF (HEIC / HEIF / AVIF): ....ftyp
    if (b[4] == 'f' && b[5] == 't' && b[6] == 'y' && b[7] == 'p') return YES;
    return NO;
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

static void ZLModSaveImageToPhotoLibrary(UIImage *image) {
    if (!image) return;
    void (^fallbackWrite)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, NULL);
            ZLModShowToast(@"Đã lưu ảnh vào Thư viện Ảnh");
        });
    };

    if (@available(iOS 14.0, *)) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
            if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
                [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                    [PHAssetCreationRequest creationRequestForAssetFromImage:image];
                } completionHandler:^(BOOL success, NSError *error) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (success && !error) {
                            ZLModShowToast(@"Đã lưu ảnh vào Thư viện Ảnh");
                        } else {
                            fallbackWrite();
                        }
                    });
                }];
            } else {
                [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus rwStatus) {
                    if (rwStatus == PHAuthorizationStatusAuthorized || rwStatus == PHAuthorizationStatusLimited) {
                        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                            [PHAssetCreationRequest creationRequestForAssetFromImage:image];
                        } completionHandler:^(BOOL success, NSError *error) {
                            dispatch_async(dispatch_get_main_queue(), ^{
                                if (success && !error) {
                                    ZLModShowToast(@"Đã lưu ảnh vào Thư viện Ảnh");
                                } else {
                                    ZLModShowToast(@"Không thể lưu ảnh — hãy cấp quyền Ảnh cho Zalo");
                                }
                            });
                        }];
                    } else {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            ZLModShowToast(@"Chưa cấp quyền Thư viện Ảnh trong Cài đặt iOS");
                        });
                    }
                }];
            }
        }];
    } else {
        fallbackWrite();
    }
}

#pragma mark - Encrypted Store & Lock-Free Async HD Media Vault

@interface ZLModAntiRecallStore () {
    os_unfair_lock _lock;
    dispatch_queue_t _ioQueue;
}
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *records;
@property (nonatomic, strong) NSMutableDictionary<NSString *, ZLModLiveMessageSnapshot *> *liveByKey;
@property (nonatomic, strong) NSMutableArray<NSString *> *liveOrder;
@property (nonatomic, strong) NSMutableSet<NSString *> *inFlightPhotoKeys;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *decodedImageCache;
@property (nonatomic, copy) NSString *storagePath;
@property (nonatomic, copy) NSString *mediaDirPath;
@property (nonatomic, strong) NSURLSession *mediaSession;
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
        _ioQueue = dispatch_queue_create("vn.zlmod.antirecall.vault",
                                         dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        _records = [NSMutableDictionary dictionary];
        _liveByKey = [NSMutableDictionary dictionary];
        _liveOrder = [NSMutableArray array];
        _inFlightPhotoKeys = [NSMutableSet set];
        _decodedImageCache = [[NSCache alloc] init];
        _decodedImageCache.countLimit = 24;

        NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *docs = paths.firstObject ?: NSTemporaryDirectory();
        _storagePath = [docs stringByAppendingPathComponent:@"ZLModAntiRecall.plist"];
        _mediaDirPath = [docs stringByAppendingPathComponent:@"ZLModAntiRecallMedia"];
        [[NSFileManager defaultManager] createDirectoryAtPath:_mediaDirPath
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];

        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 10.0;
        cfg.timeoutIntervalForResource = 15.0;
        _mediaSession = [NSURLSession sessionWithConfiguration:cfg];

        [self loadFromDiskLocked];
        [self pruneExpiredLockedAndPersist:YES];

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            [self pruneExpiredEntries];
        }];

        [nc addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            [self.decodedImageCache removeAllObjects];
            [self purgeLiveSnapshots];
        }];

        [nc addObserverForName:UIApplicationWillTerminateNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            [self.decodedImageCache removeAllObjects];
            [self purgeLiveSnapshots];
        }];

        [nc addObserverForName:ZLModAccountDidChangeNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            [self.decodedImageCache removeAllObjects];
            [self purgeLiveSnapshots];
            ZLModClearUnhiddenMessages();
        }];

        [nc addObserverForName:ZLModPrefsDidChangeNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
            if ([note.object isEqualToString:kZLModAntiRecall] || [note.object isEqualToString:@"*"]) {
                if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
                    [self.decodedImageCache removeAllObjects];
                    [self purgeLiveSnapshots];
                    ZLModClearUnhiddenMessages();
                }
            }
        }];
    }
    return self;
}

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

- (NSString *)encryptedMediaFileNameForKey:(NSString *)key {
    NSString *hex = ZLModSha256Hex(key);
    if (hex.length < 24) return nil;
    return [NSString stringWithFormat:@"img_%@.enc", [hex substringToIndex:32]];
}

- (void)removeMediaFileNamed:(NSString *)fileName {
    if (![fileName isKindOfClass:[NSString class]] || fileName.length == 0) return;
    NSString *fullPath = [self.mediaDirPath stringByAppendingPathComponent:fileName.lastPathComponent];
    dispatch_async(_ioQueue, ^{
        [[NSFileManager defaultManager] removeItemAtPath:fullPath error:nil];
    });
}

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

- (BOOL)persistSnapshotDictionary:(NSDictionary *)snapshotDict {
    NSDictionary *root = @{
        @"version": @2,
        @"records": snapshotDict ?: @{}
    };
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:root
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:&error];
    if (!data || error) return NO;
    return [data writeToFile:self.storagePath options:NSDataWritingAtomic error:&error];
}

- (BOOL)persistLocked {
    return [self persistSnapshotDictionary:[self.records copy]];
}

- (void)persistAsyncFromSnapshot:(NSDictionary *)recordsCopy {
    NSString *path = self.storagePath;
    dispatch_async(_ioQueue, ^{
        NSDictionary *root = @{@"version": @2, @"records": recordsCopy ?: @{}};
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:root
                                                                  format:NSPropertyListBinaryFormat_v1_0
                                                                 options:0
                                                                   error:nil];
        if (data) {
            [data writeToFile:path options:NSDataWritingAtomic error:nil];
        }
    });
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
    for (NSString *key in expiredKeys) {
        NSDictionary *rec = self.records[key];
        [self removeMediaFileNamed:rec[@"photoFile"]];
        [self.records removeObjectForKey:key];
        mutated = YES;
    }

    if (self.records.count > kZLModMaxPersistedRecalls) {
        NSArray<NSString *> *sortedKeys = [self.records keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"savedAt"] compare:b[@"savedAt"]];
        }];
        NSUInteger excess = self.records.count - kZLModMaxPersistedRecalls;
        for (NSUInteger i = 0; i < excess && i < sortedKeys.count; i++) {
            NSString *k = sortedKeys[i];
            [self removeMediaFileNamed:self.records[k][@"photoFile"]];
            [self.records removeObjectForKey:k];
        }
        mutated = YES;
    }

    if (mutated && shouldPersist) {
        [self persistAsyncFromSnapshot:[self.records copy]];
    }
}

- (void)pruneExpiredEntries {
    os_unfair_lock_lock(&_lock);
    [self pruneExpiredLockedAndPersist:YES];
    os_unfair_lock_unlock(&_lock);
}

- (void)purgeLiveSnapshots {
    os_unfair_lock_lock(&_lock);
    [self.liveByKey removeAllObjects];
    [self.liveOrder removeAllObjects];
    [self.inFlightPhotoKeys removeAllObjects];
    os_unfair_lock_unlock(&_lock);
}

- (void)cacheLiveSnapshotWithGlobalId:(int64_t)globalId
                             clientId:(int64_t)clientId
                              message:(NSString *)message
                           senderName:(NSString *)senderName
                             senderId:(NSString *)senderId
                             threadId:(NSString *)threadId
                            timestamp:(NSTimeInterval)timestamp
                            imageData:(NSData *)imageData
                        isFullQuality:(BOOL)isFullQuality
                            imageURLs:(NSArray<NSString *> *)imageURLs {
    if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) return;
    if ((![message isKindOfClass:[NSString class]] || message.length == 0) &&
        imageData.length == 0 && imageURLs.count == 0) {
        return;
    }
    if (ZLModTextLooksLikeRecallPlaceholder(message) && imageData.length == 0 && imageURLs.count == 0) {
        return;
    }

    NSString *scope = ZLModCurrentAccountScope();
    NSString *primaryKey = [[self class] primaryKeyForAccountScope:scope globalId:globalId clientId:clientId];
    if (!primaryKey) return;

    os_unfair_lock_lock(&_lock);
    ZLModLiveMessageSnapshot *existing = self.liveByKey[primaryKey];
    ZLModLiveMessageSnapshot *snap = existing ?: [[ZLModLiveMessageSnapshot alloc] init];
    snap.globalId = (globalId > 0) ? globalId : snap.globalId;
    snap.clientId = (clientId > 0) ? clientId : snap.clientId;
    snap.accountScope = scope;
    if (message.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(message)) {
        snap.message = message;
    }
    if (senderName.length > 0) snap.senderName = senderName;
    else if (!snap.senderName) snap.senderName = @"";
    if (senderId.length > 0) snap.senderId = senderId;
    else if (!snap.senderId) snap.senderId = @"";
    if (threadId.length > 0) snap.threadId = threadId;
    else if (!snap.threadId) snap.threadId = @"";
    if (timestamp > 0) snap.timestamp = timestamp;
    else if (snap.timestamp <= 0) snap.timestamp = [[NSDate date] timeIntervalSince1970];

    if (imageData.length > 0 && imageData.length <= kZLModMaxEncryptedPhotoBytes) {
        if (!snap.imageData || isFullQuality || imageData.length > snap.imageData.length) {
            snap.imageData = imageData;
            snap.isFullQualityImage = isFullQuality || snap.isFullQualityImage;
        }
    }
    if (imageURLs.count > 0) {
        snap.candidateImageURLs = imageURLs;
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

    os_unfair_lock_lock(&_lock);
    NSDictionary *prev = self.records[key];
    os_unfair_lock_unlock(&_lock);

    NSTimeInterval effectiveTs = prev[@"msgTimestamp"]
        ? [prev[@"msgTimestamp"] doubleValue]
        : ((timestamp > 0) ? timestamp : [[NSDate date] timeIntervalSince1970]);
    int64_t quantizedTs = (int64_t)llround(effectiveTs);
    NSString *safeThread = ([prev[@"threadId"] isKindOfClass:[NSString class]] && [prev[@"threadId"] length] > 0)
        ? prev[@"threadId"]
        : (threadId ?: @"");
    NSString *safeSender = (senderName.length > 0) ? senderName : @"Người gửi";

    NSString *existingPlainMsg = prev ? [self decryptMessageFromRecord:prev expectedScope:scope] : nil;
    NSString *safeMsg = nil;
    if (message.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(message) &&
        ![message isEqualToString:@"[Hình ảnh]"]) {
        safeMsg = message;
    } else if (existingPlainMsg.length > 0 && ![existingPlainMsg isEqualToString:@"[Hình ảnh]"]) {
        safeMsg = existingPlainMsg;
    } else if (message.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(message)) {
        safeMsg = message;
    } else {
        safeMsg = @"[Hình ảnh]";
    }

    NSString *payloadText = [NSString stringWithFormat:@"%@\n%@", safeSender, safeMsg];
    NSData *metadata = [[self class] metadataForAccountScope:scope
                                                    globalId:globalId
                                                    clientId:clientId
                                                    threadId:safeThread
                                                   timestamp:(NSTimeInterval)quantizedTs];
    NSData *cipher = [[ZLModCryptoBox shared] encryptString:payloadText metadata:metadata];
    if (!cipher) return NO;

    NSString *photoFileName = prev[@"photoFile"];
    BOOL willWriteNewPhoto = (imageData.length > 0 && imageData.length <= kZLModMaxEncryptedPhotoBytes);
    if (willWriteNewPhoto) {
        photoFileName = [self encryptedMediaFileNameForKey:key];
    }

    NSMutableDictionary *record = [@{
        @"accountScope": scope,
        @"globalId": @(globalId),
        @"clientId": @(clientId),
        @"threadId": safeThread,
        @"threadHash": ZLModSafeIdHash(safeThread),
        @"senderHash": prev[@"senderHash"] ?: ZLModSafeIdHash(senderId ?: @""),
        @"msgTimestamp": @(quantizedTs),
        @"savedAt": prev[@"savedAt"] ?: @([[NSDate date] timeIntervalSince1970]),
        @"cipher": cipher
    } mutableCopy];
    if (photoFileName.length > 0) {
        record[@"photoFile"] = photoFileName;
        record[@"hasPhoto"] = @YES;
    } else if (prev[@"photoCipher"]) {
        record[@"photoCipher"] = prev[@"photoCipher"];
        record[@"hasPhoto"] = @YES;
    }

    // Update memory table immediately and perform all heavy photo encryption + disk I/O asynchronously on _ioQueue!
    NSDictionary *recordsSnapshot = nil;
    os_unfair_lock_lock(&_lock);
    self.records[key] = [record copy];
    [self pruneExpiredLockedAndPersist:NO];
    recordsSnapshot = [self.records copy];
    os_unfair_lock_unlock(&_lock);

    if (willWriteNewPhoto && photoFileName.length > 0) {
        [self.decodedImageCache removeObjectForKey:key];
        NSData *rawCopy = [imageData copy];
        NSString *mediaDir = self.mediaDirPath;
        dispatch_async(_ioQueue, ^{
            NSData *encPhoto = [[ZLModCryptoBox shared] encryptData:rawCopy metadata:metadata];
            if (encPhoto.length > 0) {
                [[NSFileManager defaultManager] createDirectoryAtPath:mediaDir
                                          withIntermediateDirectories:YES
                                                           attributes:nil
                                                                error:nil];
                NSString *fullPath = [mediaDir stringByAppendingPathComponent:photoFileName];
                [encPhoto writeToFile:fullPath options:NSDataWritingAtomic error:nil];
            }
            [self persistSnapshotDictionary:recordsSnapshot];
        });
    } else {
        [self persistAsyncFromSnapshot:recordsSnapshot];
    }
    return YES;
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

- (BOOL)hasRecalledImageForGlobalId:(int64_t)globalId clientId:(int64_t)clientId {
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return NO;

    os_unfair_lock_lock(&_lock);
    NSDictionary *rec = [self recordLockedForAccountScope:scope globalId:globalId clientId:clientId];
    BOOL hasInRecord = ([rec[@"hasPhoto"] boolValue] || rec[@"photoFile"] != nil || rec[@"photoCipher"] != nil);
    os_unfair_lock_unlock(&_lock);
    if (hasInRecord) return YES;

    ZLModLiveMessageSnapshot *snap = [self liveSnapshotForAccountScope:scope globalId:globalId clientId:clientId];
    return (snap.imageData.length > 0);
}

- (UIImage *)decryptImageFromRecord:(NSDictionary *)rec expectedScope:(NSString *)scope cacheKey:(NSString *)cacheKey {
    if (!rec || scope.length == 0) return nil;
    if (cacheKey.length > 0) {
        UIImage *cachedImg = [self.decodedImageCache objectForKey:cacheKey];
        if (cachedImg) return cachedImg;
    }

    NSString *recScope = rec[@"accountScope"];
    if (![recScope isKindOfClass:[NSString class]] || ![recScope isEqualToString:scope]) return nil;

    int64_t gid = [rec[@"globalId"] longLongValue];
    int64_t cid = [rec[@"clientId"] longLongValue];
    NSString *tid = [rec[@"threadId"] isKindOfClass:[NSString class]] ? rec[@"threadId"] : @"";
    NSTimeInterval msgTs = [rec[@"msgTimestamp"] doubleValue];
    NSData *meta = [[self class] metadataForAccountScope:scope
                                                globalId:gid
                                                clientId:cid
                                                threadId:tid
                                               timestamp:msgTs];

    NSString *photoFile = rec[@"photoFile"];
    if ([photoFile isKindOfClass:[NSString class]] && photoFile.length > 0) {
        NSString *fullPath = [self.mediaDirPath stringByAppendingPathComponent:photoFile.lastPathComponent];
        NSData *encBytes = [NSData dataWithContentsOfFile:fullPath];
        if (encBytes.length > 0) {
            NSData *rawImg = [[ZLModCryptoBox shared] decryptRawData:encBytes metadata:meta];
            if (rawImg.length > 0) {
                UIImage *img = [UIImage imageWithData:rawImg];
                if (img) {
                    if (cacheKey.length > 0) [self.decodedImageCache setObject:img forKey:cacheKey];
                    return img;
                }
            }
        }
    }

    if ([rec[@"photoCipher"] isKindOfClass:[NSData class]]) {
        NSString *b64 = [[ZLModCryptoBox shared] decryptData:rec[@"photoCipher"] metadata:meta];
        if (b64.length > 0) {
            NSData *raw = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
            if (raw.length > 0) {
                UIImage *img = [UIImage imageWithData:raw];
                if (img) {
                    if (cacheKey.length > 0) [self.decodedImageCache setObject:img forKey:cacheKey];
                    return img;
                }
            }
        }
    }
    return nil;
}

- (UIImage *)recalledImageForGlobalId:(int64_t)globalId clientId:(int64_t)clientId {
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return nil;
    NSString *key = [[self class] primaryKeyForAccountScope:scope globalId:globalId clientId:clientId];
    if (key.length > 0) {
        UIImage *cachedImg = [self.decodedImageCache objectForKey:key];
        if (cachedImg) return cachedImg;
    }

    // Prefer in-memory raw bytes first if available (e.g. while _ioQueue is still writing encrypted file to disk)
    ZLModLiveMessageSnapshot *snap = [self liveSnapshotForAccountScope:scope globalId:globalId clientId:clientId];
    if (snap.imageData.length > 0) {
        UIImage *liveImg = [UIImage imageWithData:snap.imageData];
        if (liveImg) {
            if (key.length > 0) [self.decodedImageCache setObject:liveImg forKey:key];
            return liveImg;
        }
    }

    os_unfair_lock_lock(&_lock);
    NSDictionary *rec = [self recordLockedForAccountScope:scope globalId:globalId clientId:clientId];
    os_unfair_lock_unlock(&_lock);

    return [self decryptImageFromRecord:rec expectedScope:scope cacheKey:key];
}

- (UIImage *)revealImageForEntryKey:(NSString *)entryKey {
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0 || entryKey.length == 0) return nil;
    NSString *prefix = [scope stringByAppendingString:@":"];
    if (![entryKey hasPrefix:prefix]) return nil;

    os_unfair_lock_lock(&_lock);
    NSDictionary *rec = self.records[entryKey];
    os_unfair_lock_unlock(&_lock);
    return [self decryptImageFromRecord:rec expectedScope:scope cacheKey:entryKey];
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
    if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecallCompactBadge]) {
        return [NSString stringWithFormat:@"↩ Đã thu hồi: %@", text];
    }
    return [NSString stringWithFormat:@"%@ %@", ZLModAntiRecallNoticePrefix, text];
}

- (void)schedulePhotoFetchForURLs:(NSArray<NSString *> *)urls
                         globalId:(int64_t)globalId
                         clientId:(int64_t)clientId
                       persistNow:(BOOL)persistNow
                       chatEntity:(id)chatEntity {
    if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall] || urls.count == 0) return;
    NSString *scope = ZLModCurrentAccountScope();
    NSString *key = [[self class] primaryKeyForAccountScope:scope globalId:globalId clientId:clientId];
    if (!key) return;

    os_unfair_lock_lock(&_lock);
    ZLModLiveMessageSnapshot *snap = self.liveByKey[key];
    if (snap.isFullQualityImage && snap.imageData.length > 8192 && !persistNow) {
        os_unfair_lock_unlock(&_lock);
        return;
    }
    if ([self.inFlightPhotoKeys containsObject:key]) {
        os_unfair_lock_unlock(&_lock);
        return;
    }
    [self.inFlightPhotoKeys addObject:key];
    os_unfair_lock_unlock(&_lock);

    __weak id weakChat = chatEntity;
    [self downloadFirstValidImageFromURLs:urls index:0 completion:^(NSData *imgBytes) {
        os_unfair_lock_lock(&self->_lock);
        [self.inFlightPhotoKeys removeObject:key];
        BOOL hasPersistedRecord = (self.records[key] != nil);
        os_unfair_lock_unlock(&self->_lock);

        if (imgBytes.length == 0 || ![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
            return;
        }

        ZLModLiveMessageSnapshot *curSnap = [self liveSnapshotForAccountScope:scope globalId:globalId clientId:clientId];
        [self cacheLiveSnapshotWithGlobalId:globalId
                                   clientId:clientId
                                    message:curSnap.message ?: @"[Hình ảnh]"
                                 senderName:curSnap.senderName
                                   senderId:curSnap.senderId
                                   threadId:curSnap.threadId
                                  timestamp:curSnap.timestamp
                                  imageData:imgBytes
                              isFullQuality:YES
                                  imageURLs:urls];

        if (persistNow || hasPersistedRecord) {
            [self saveSnapshotWithGlobalId:globalId
                                  clientId:clientId
                                   message:curSnap.message ?: @"[Hình ảnh]"
                                senderName:curSnap.senderName
                                  senderId:curSnap.senderId
                                  threadId:curSnap.threadId
                                 timestamp:curSnap.timestamp
                                 imageData:imgBytes];
        }

        id strongChat = weakChat;
        if (strongChat && ZLModIsMessageUnhidden(scope, curSnap.threadId, globalId, clientId)) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SEL reloadSel = sel_registerName("reloadCellIfNeed");
                if ([strongChat respondsToSelector:reloadSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(strongChat, reloadSel);
                }
            });
        }
    }];
}

- (void)downloadFirstValidImageFromURLs:(NSArray<NSString *> *)urls
                                  index:(NSUInteger)idx
                             completion:(void (^)(NSData *data))completion {
    if (idx >= urls.count) {
        if (completion) completion(nil);
        return;
    }
    NSString *urlStr = urls[idx];
    NSURL *url = ([urlStr isKindOfClass:[NSString class]] && urlStr.length > 6) ? [NSURL URLWithString:urlStr] : nil;
    if (!url || (![url.scheme.lowercaseString isEqualToString:@"https"] &&
                 ![url.scheme.lowercaseString isEqualToString:@"http"])) {
        [self downloadFirstValidImageFromURLs:urls index:idx + 1 completion:completion];
        return;
    }

    NSURLSessionDataTask *task = [self.mediaSession dataTaskWithURL:url
                                                  completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = [resp isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)resp).statusCode : 200;
        if (!err && code >= 200 && code < 300 && ZLModLooksLikeEncodedImageData(data)) {
            if (completion) completion(data);
        } else {
            [self downloadFirstValidImageFromURLs:urls index:idx + 1 completion:completion];
        }
    }];
    [task resume];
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
        BOOL hasPhoto = [rec[@"hasPhoto"] boolValue] || (rec[@"photoFile"] != nil) || (rec[@"photoCipher"] != nil);
        [list addObject:@{
            @"key": key,
            @"globalId": rec[@"globalId"] ?: @0,
            @"clientId": rec[@"clientId"] ?: @0,
            @"threadHash": rec[@"threadHash"] ?: @"none",
            @"senderHash": rec[@"senderHash"] ?: @"none",
            @"savedAt": @(savedAt),
            @"msgTimestamp": rec[@"msgTimestamp"] ?: @(savedAt),
            @"hasPhoto": @(hasPhoto)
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
    [self.decodedImageCache removeAllObjects];
    [self purgeLiveSnapshots];
    ZLModClearUnhiddenMessages();
    NSString *scope = ZLModCurrentAccountScope();
    if (scope.length == 0) return;
    NSString *prefix = [scope stringByAppendingString:@":"];

    NSDictionary *snapshot = nil;
    os_unfair_lock_lock(&_lock);
    NSMutableArray<NSString *> *toRemove = [NSMutableArray array];
    for (NSString *k in self.records) {
        if ([k hasPrefix:prefix]) [toRemove addObject:k];
    }
    for (NSString *k in toRemove) {
        [self removeMediaFileNamed:self.records[k][@"photoFile"]];
        [self.records removeObjectForKey:k];
    }
    if (toRemove.count > 0) {
        snapshot = [self.records copy];
    }
    os_unfair_lock_unlock(&_lock);

    if (snapshot) {
        [self persistAsyncFromSnapshot:snapshot];
    }
}

- (void)clearAllHistory {
    [self.decodedImageCache removeAllObjects];
    [self purgeLiveSnapshots];
    ZLModClearUnhiddenMessages();
    os_unfair_lock_lock(&_lock);
    [self.records removeAllObjects];
    os_unfair_lock_unlock(&_lock);

    NSString *sPath = self.storagePath;
    NSString *mDir = self.mediaDirPath;
    dispatch_async(_ioQueue, ^{
        [[NSFileManager defaultManager] removeItemAtPath:sPath error:nil];
        [[NSFileManager defaultManager] removeItemAtPath:mDir error:nil];
        [[NSFileManager defaultManager] createDirectoryAtPath:mDir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    });
    ZLMOD_LOG(@"antirecall: all local history and media vault cleared");
}

@end

#pragma mark - Lock-Free ChatEntity / ChatResourcePath Photo Extraction (Zero ZLImageCache Locks!)

static BOOL ZLModIsPhotoChatEntity(id chatEntity) {
    if (!chatEntity) return NO;
    return ZLModSafeBoolProperty(chatEntity, sel_registerName("isPhotoType"), NO) ||
           ZLModSafeBoolProperty(chatEntity, sel_registerName("isMessagePhoto"), NO) ||
           ZLModSafeBoolProperty(chatEntity, sel_registerName("isPhotoFileType"), NO) ||
           ZLModSafeBoolProperty(chatEntity, sel_registerName("isGifPhotoType"), NO);
}

static NSArray<NSString *> *ZLModCollectPhotoURLsFromChat(id chat) {
    if (!chat) return @[];
    NSMutableOrderedSet<NSString *> *urls = [NSMutableOrderedSet orderedSet];
    void (^addUrl)(NSString *) = ^(NSString *u) {
        if ([u isKindOfClass:[NSString class]] &&
            ([u hasPrefix:@"https://"] || [u hasPrefix:@"http://"])) {
            [urls addObject:u];
        }
    };

    id rich = ZLModSafeObjectProperty(chat, sel_registerName("richMsgNormal"));
    if (rich) {
        for (NSString *sel in @[@"downloadHDPhotoUrl", @"hdLink", @"downloadHref", @"href",
                                @"_serverHref", @"__cloudHref", @"wHref", @"sendingHref",
                                @"choicePhotoUrl", @"downloadThumbUrl", @"thumb", @"chatThumbUrl",
                                @"attachThumbUrl", @"wThumbUrl", @"sendingThumbUrl"]) {
            addUrl(ZLModSafeStringProperty(rich, NSSelectorFromString(sel)));
        }
    }
    addUrl(ZLModSafeStringProperty(chat, sel_registerName("getSrcUrl")));
    addUrl(ZLModSafeStringProperty(chat, sel_registerName("getThumbUrl")));
    addUrl(ZLModSafeStringProperty(chat, sel_registerName("_smallGifUrl")));
    addUrl(ZLModSafeStringProperty(chat, sel_registerName("_largeGifUrl")));
    return [urls array];
}

static NSData *ZLModReadFastImageBytesAtPath(NSString *path) {
    if (![path isKindOfClass:[NSString class]] || path.length == 0) return nil;
    NSData *raw = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (!ZLModLooksLikeEncodedImageData(raw)) return nil;
    // Copy into owned heap buffer so bytes survive if Zalo immediately unlinks `path` on recall.
    return [NSData dataWithData:raw];
}

// Completely lock-free & non-blocking: reads ONLY local file bytes via header magic check
// and inline base64 preview. NEVER calls ZLImageCache (which holds an internal semaphore)
// and NEVER decodes UIImage on the main thread!
static NSData *ZLModExtractPhotoBytesFromChat(id chat, BOOL *outIsFullQuality) {
    if (outIsFullQuality) *outIsFullQuality = NO;
    if (!chat) return nil;

    // 1. Full-resolution local file via ChatResourcePath & ChatEntity
    id resPath = ZLModSafeObjectProperty(chat, sel_registerName("chatResourcePath"));
    if (resPath) {
        for (NSString *sel in @[@"absolutePathIfExisted", @"absolutePath", @"absoluteFallbackPath", @"documentPath"]) {
            NSData *d = ZLModReadFastImageBytesAtPath(ZLModSafeStringProperty(resPath, NSSelectorFromString(sel)));
            if (d) {
                if (outIsFullQuality) *outIsFullQuality = YES;
                return d;
            }
        }
    }

    for (NSString *sel in @[@"getResourceFilePath", @"getFileLocalPath", @"_localFilePath", @"hdLinkLocal", @"_hdLinkLocal"]) {
        NSData *d = ZLModReadFastImageBytesAtPath(ZLModSafeStringProperty(chat, NSSelectorFromString(sel)));
        if (d) {
            if (outIsFullQuality) *outIsFullQuality = YES;
            return d;
        }
    }

    // 2. Local thumbnail files via ChatResourcePath & ChatEntity
    if (resPath) {
        for (NSString *sel in @[@"thumbAbsolutePath", @"thumbDocumentPath"]) {
            NSData *d = ZLModReadFastImageBytesAtPath(ZLModSafeStringProperty(resPath, NSSelectorFromString(sel)));
            if (d) return d;
        }
    }
    for (NSString *sel in @[@"getThumbAbsolutePath", @"getLocalThumbUrl", @"localThumbUrl", @"getPreviewThumb", @"_previewThumb"]) {
        NSData *d = ZLModReadFastImageBytesAtPath(ZLModSafeStringProperty(chat, NSSelectorFromString(sel)));
        if (d) return d;
    }

    // 3. Inline Base64 micro-preview on ChatEntity
    NSString *b64 = ZLModSafeStringProperty(chat, sel_registerName("getPreview64String"));
    if (b64.length > 32) {
        NSRange comma = [b64 rangeOfString:@","];
        NSString *cleanB64 = (comma.location != NSNotFound) ? [b64 substringFromIndex:comma.location + 1] : b64;
        NSData *decoded = [[NSData alloc] initWithBase64EncodedString:cleanB64
                                                              options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (ZLModLooksLikeEncodedImageData(decoded)) {
            return decoded;
        }
    }

    return nil;
}

static NSString *ZLModDescribeMediaTypeFallback(id chatEntity) {
    if (!chatEntity) return nil;
    if (ZLModSafeBoolProperty(chatEntity, sel_registerName("isMessageUndoOrDelete"), NO)) {
        return nil;
    }
    if (ZLModIsPhotoChatEntity(chatEntity)) {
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
                } else {
                    NSString *richDesc = ZLModSafeStringProperty(rich, sel_registerName("desc"));
                    if (richDesc.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(richDesc)) {
                        msg = richDesc;
                    }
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
        *outSenderName = ZLModSafeStringProperty(chatEntity, sel_registerName("displayname"));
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
        if (tid.length == 0) tid = ZLModSafeStringProperty(chatEntity, sel_registerName("threadId"));
        if (tid.length == 0) tid = ZLModSafeStringProperty(chatEntity, sel_registerName("tuid"));
        if (tid.length == 0) tid = fallbackThreadId;
        *outThreadId = tid;
    }

    if (outTimestamp) {
        NSTimeInterval ts = ZLModSafeDoubleProperty(chatEntity, sel_registerName("ts"), 0.0);
        if (ts <= 0.0) ts = ZLModSafeDoubleProperty(chatEntity, sel_registerName("time"), 0.0);
        if (ts > 100000000000.0) ts /= 1000.0;
        *outTimestamp = ts;
    }

    if (outGlobalId) *outGlobalId = gid;
    if (outClientId) *outClientId = cid;
}

static void ZLModEnumerateChatEntities(id container, void (^block)(id entity)) {
    if (!container || !block) return;
    if ([container isKindOfClass:[NSArray class]] || [container isKindOfClass:[NSSet class]]) {
        for (id item in container) block(item);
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
        if (ZLModSafeBoolProperty(entity, sel_registerName("isMessageUndoOrDelete"), NO)) return;

        int64_t gid = 0, cid = 0;
        NSString *msg = nil, *sName = nil, *sId = nil, *tid = nil;
        NSTimeInterval ts = 0;
        ZLModExtractChatEntityFields(entity, fallbackThreadId, &gid, &cid, &msg, &sName, &sId, &tid, &ts);
        if (gid <= 0 && cid <= 0) return;

        BOOL isPhoto = ZLModIsPhotoChatEntity(entity);
        BOOL fullQuality = NO;
        NSData *photoData = isPhoto ? ZLModExtractPhotoBytesFromChat(entity, &fullQuality) : nil;
        NSArray<NSString *> *photoURLs = isPhoto ? ZLModCollectPhotoURLsFromChat(entity) : nil;

        if ((msg.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(msg)) ||
            photoData.length > 0 || photoURLs.count > 0) {
            [[ZLModAntiRecallStore shared] cacheLiveSnapshotWithGlobalId:gid
                                                                clientId:cid
                                                                 message:msg
                                                              senderName:sName
                                                                senderId:sId
                                                                threadId:tid
                                                               timestamp:ts
                                                               imageData:photoData
                                                           isFullQuality:fullQuality
                                                               imageURLs:photoURLs];
            if (isPhoto && !fullQuality && photoURLs.count > 0) {
                [[ZLModAntiRecallStore shared] schedulePhotoFetchForURLs:photoURLs
                                                                globalId:gid
                                                                clientId:cid
                                                              persistNow:NO
                                                              chatEntity:entity];
            }
        }
    });
}

static void ZLModCaptureRecalledEntity(id entity,
                                       int64_t explicitGlobalId,
                                       int64_t explicitClientId,
                                       NSString *fallbackThreadId) {
    if (![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) return;
    if (entity && [[ZLModPreferences shared] boolForKey:kZLModAntiRecallIgnoreSelf]) {
        if (ZLModSafeBoolProperty(entity, sel_registerName("_isRecallDelByMySelf"), NO)) {
            return;
        }
    }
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

    BOOL fullQuality = NO;
    NSData *photoData = entity ? ZLModExtractPhotoBytesFromChat(entity, &fullQuality) : nil;
    NSArray<NSString *> *urls = entity ? ZLModCollectPhotoURLsFromChat(entity) : nil;

    if (cached) {
        if (cached.message.length > 0 && (msg.length == 0 || ZLModTextLooksLikeRecallPlaceholder(msg))) {
            msg = cached.message;
        }
        if (sName.length == 0) sName = cached.senderName;
        if (sId.length == 0) sId = cached.senderId;
        if (tid.length == 0) tid = cached.threadId;
        if (ts <= 0) ts = cached.timestamp;
        if (cached.imageData.length > photoData.length) {
            photoData = cached.imageData;
            fullQuality = fullQuality || cached.isFullQualityImage;
        }
        if (urls.count == 0 && cached.candidateImageURLs.count > 0) {
            urls = cached.candidateImageURLs;
        }
    }

    BOOL validMsg = (msg.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(msg));
    if (validMsg || photoData.length > 0 || urls.count > 0) {
        [store saveSnapshotWithGlobalId:gid
                               clientId:cid
                                message:validMsg ? msg : @"[Hình ảnh]"
                             senderName:sName
                               senderId:sId
                               threadId:tid
                              timestamp:ts
                              imageData:photoData];
        if (!fullQuality && urls.count > 0) {
            [store schedulePhotoFetchForURLs:urls
                                    globalId:gid
                                    clientId:cid
                                  persistNow:YES
                                  chatEntity:entity];
        }
    }
}

#pragma mark - Fullscreen Zoomable Photo Viewer & Inline Bubble Photo View

@interface ZLModPhotoPreviewViewController : UIViewController <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *photo;
@property (nonatomic, copy) NSString *senderName;
@property (nonatomic, copy) NSString *captionText;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *imageView;
@end

@implementation ZLModPhotoPreviewViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    CGFloat topSafe = 48.0;
    CGFloat bottomSafe = 24.0;
    if (@available(iOS 11.0, *)) {
        UIWindow *win = ZLModActiveKeyWindow();
        if (win.safeAreaInsets.top > 0) topSafe = win.safeAreaInsets.top;
        if (win.safeAreaInsets.bottom > 0) bottomSafe = win.safeAreaInsets.bottom;
    }

    CGFloat navH = 52.0;
    CGFloat bottomBarH = 68.0 + bottomSafe;
    CGFloat contentTop = topSafe + navH;
    CGFloat contentH = MAX(120.0, self.view.bounds.size.height - contentTop - bottomBarH);

    _scrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, contentTop, self.view.bounds.size.width, contentH)];
    _scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scrollView.delegate = self;
    _scrollView.minimumZoomScale = 1.0;
    _scrollView.maximumZoomScale = 4.0;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.showsVerticalScrollIndicator = NO;
    [self.view addSubview:_scrollView];

    _imageView = [[UIImageView alloc] initWithFrame:_scrollView.bounds];
    _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    _imageView.image = self.photo;
    _imageView.userInteractionEnabled = YES;
    [_scrollView addSubview:_imageView];

    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    [_imageView addGestureRecognizer:doubleTap];

    UIVisualEffectView *topBar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
    topBar.frame = CGRectMake(0, 0, self.view.bounds.size.width, contentTop);
    topBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [self.view addSubview:topBar];

    UILabel *titleLbl = [[UILabel alloc] initWithFrame:CGRectMake(64, topSafe, self.view.bounds.size.width - 128, navH)];
    titleLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    titleLbl.textAlignment = NSTextAlignmentCenter;
    titleLbl.textColor = [UIColor whiteColor];
    titleLbl.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    titleLbl.text = self.senderName.length ? [NSString stringWithFormat:@"Ảnh thu hồi • %@", self.senderName] : @"Ảnh đã thu hồi";
    [topBar.contentView addSubview:titleLbl];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(self.view.bounds.size.width - 68, topSafe + 6, 56, 40);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
    [closeBtn setTintColor:[UIColor whiteColor]];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [topBar.contentView addSubview:closeBtn];

    if (self.captionText.length > 0 && ![self.captionText isEqualToString:@"[Hình ảnh]"]) {
        UILabel *capLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, self.view.bounds.size.height - bottomBarH - 54, self.view.bounds.size.width - 32, 46)];
        capLbl.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
        capLbl.numberOfLines = 2;
        capLbl.textAlignment = NSTextAlignmentCenter;
        capLbl.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
        capLbl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
        capLbl.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.55];
        capLbl.layer.cornerRadius = 10.0;
        capLbl.clipsToBounds = YES;
        capLbl.text = self.captionText;
        [self.view addSubview:capLbl];
    }

    UIVisualEffectView *bottomBar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
    bottomBar.frame = CGRectMake(0, self.view.bounds.size.height - bottomBarH, self.view.bounds.size.width, bottomBarH);
    bottomBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [self.view addSubview:bottomBar];

    CGFloat btnW = (self.view.bounds.size.width - 48.0) / 3.0;
    NSArray<NSDictionary *> *specs = @[
        @{@"title": @" Lưu Ảnh", @"icon": @"square.and.arrow.down", @"sel": @"saveTapped"},
        @{@"title": @" Sao chép", @"icon": @"doc.on.doc", @"sel": @"copyTapped"},
        @{@"title": @" Chia sẻ", @"icon": @"square.and.arrow.up", @"sel": @"shareTapped:"},
    ];
    for (NSUInteger i = 0; i < specs.count; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.frame = CGRectMake(16.0 + i * (btnW + 8.0), 12.0, btnW, 44.0);
        btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
        btn.layer.cornerRadius = 12.0;
        [btn setTitle:specs[i][@"title"] forState:UIControlStateNormal];
        [btn setImage:[UIImage systemImageNamed:specs[i][@"icon"]] forState:UIControlStateNormal];
        [btn setTintColor:[UIColor whiteColor]];
        btn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        [btn addTarget:self action:NSSelectorFromString(specs[i][@"sel"]) forControlEvents:UIControlEventTouchUpInside];
        [bottomBar.contentView addSubview:btn];
    }
}

- (UIView *)viewForZoomingInScrollView:(__unused UIScrollView *)scrollView {
    return self.imageView;
}

- (void)handleDoubleTap:(UITapGestureRecognizer *)gr {
    if (self.scrollView.zoomScale > 1.05) {
        [self.scrollView setZoomScale:1.0 animated:YES];
    } else {
        CGPoint pt = [gr locationInView:self.imageView];
        CGRect zoomRect = CGRectMake(pt.x - 60, pt.y - 60, 120, 120);
        [self.scrollView zoomToRect:zoomRect animated:YES];
    }
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)saveTapped {
    if (self.photo) {
        ZLModSaveImageToPhotoLibrary(self.photo);
    }
}

- (void)copyTapped {
    if (self.photo) {
        [UIPasteboard generalPasteboard].image = self.photo;
        ZLModShowToast(@"Đã sao chép ảnh vào bộ nhớ tạm");
    }
}

- (void)shareTapped:(UIButton *)sender {
    if (!self.photo) return;
    UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[self.photo]
                                                                      applicationActivities:nil];
    if (avc.popoverPresentationController) {
        avc.popoverPresentationController.sourceView = sender;
        avc.popoverPresentationController.sourceRect = sender.bounds;
    }
    [self presentViewController:avc animated:YES completion:nil];
}

@end

void ZLModPresentPhotoViewer(UIImage *photo,
                             NSString *senderName,
                             NSString *captionText,
                             UIViewController *presenter) {
    if (!photo) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *host = presenter ?: ZLModTopPresenterViewController();
        if (!host) return;
        ZLModPhotoPreviewViewController *pvc = [[ZLModPhotoPreviewViewController alloc] init];
        pvc.photo = photo;
        pvc.senderName = senderName;
        pvc.captionText = captionText;
        pvc.modalPresentationStyle = UIModalPresentationFullScreen;
        [host presentViewController:pvc animated:YES completion:nil];
    });
}

@interface ZLModInlinePhotoOverlayView : UIView
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UIVisualEffectView *badgeView;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, copy) NSString *senderName;
@property (nonatomic, copy) NSString *captionText;
@end

@implementation ZLModInlinePhotoOverlayView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.tag = kZLModInlinePhotoOverlayTag;
        self.clipsToBounds = YES;
        self.layer.cornerRadius = 12.0;
        if (@available(iOS 13.0, *)) {
            self.layer.cornerCurve = kCACornerCurveContinuous;
        }
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.12].CGColor;

        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.clipsToBounds = YES;
        [self addSubview:_imageView];

        _badgeView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        _badgeView.layer.cornerRadius = 10.0;
        _badgeView.clipsToBounds = YES;
        _badgeView.userInteractionEnabled = NO;
        [self addSubview:_badgeView];

        _badgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _badgeLabel.text = @"Chạm để xem / lưu";
        _badgeLabel.textColor = [UIColor whiteColor];
        _badgeLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightMedium];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        [_badgeView.contentView addSubview:_badgeLabel];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(photoTapped)];
        tap.cancelsTouchesInView = NO;
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat bw = 112.0;
    CGFloat bh = 22.0;
    _badgeView.frame = CGRectMake(MAX(6.0, self.bounds.size.width - bw - 6.0),
                                  MAX(6.0, self.bounds.size.height - bh - 6.0),
                                  bw, bh);
    _badgeLabel.frame = _badgeView.bounds;
}

- (void)photoTapped {
    if (self.imageView.image) {
        ZLModPresentPhotoViewer(self.imageView.image, self.senderName, self.captionText, nil);
    }
}

@end

#pragma mark - Chat Bubble "Hiện / Ẩn / Lưu ảnh" In-Place Feature

static const NSInteger kZLModActionUnhideRecall      = 99001;
static const NSInteger kZLModActionHideRecall        = 99002;
static const NSInteger kZLModActionSaveRecalledPhoto = 99003;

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
    NSData *direct = ZLModExtractPhotoBytesFromChat(chat, NULL);
    return direct.length > 0 ? [UIImage imageWithData:direct] : nil;
}

static NSString *ZLModResolveRecalledText(id chat, int64_t gid, int64_t cid) {
    NSString *scope = ZLModCurrentAccountScope();
    ZLModAntiRecallStore *store = [ZLModAntiRecallStore shared];

    NSString *decrypted = [store recalledTextForGlobalId:gid clientId:cid];
    if (decrypted.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(decrypted)) {
        return decrypted;
    }

    ZLModLiveMessageSnapshot *snap = [store liveSnapshotForAccountScope:scope globalId:gid clientId:cid];
    if (snap.message.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(snap.message)) {
        return snap.message;
    }

    if (chat) {
        NSString *origRecall = ZLModSafeStringProperty(chat, sel_registerName("_originTextRecallMsg"));
        if (origRecall.length > 0 && !ZLModTextLooksLikeRecallPlaceholder(origRecall)) {
            return origRecall;
        }
    }
    return nil;
}

static NSString *ZLModBubbleDisplayTextForUnhidden(id chat, int64_t gid, int64_t cid) {
    NSString *rawText = ZLModResolveRecalledText(chat, gid, cid);
    BOOL hasPhoto = [[ZLModAntiRecallStore shared] hasRecalledImageForGlobalId:gid clientId:cid];
    if (!hasPhoto) {
        return rawText;
    }
    NSString *widthBar = @"\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0\u00A0";
    NSString *spacer = [NSString stringWithFormat:@"%@\n\u00A0\n\u00A0\n\u00A0\n\u00A0\n\u00A0\n\u00A0\n\u00A0\n\u00A0", widthBar];
    BOOL hasRealCaption = (rawText.length > 0 && ![rawText isEqualToString:@"[Hình ảnh]"]);
    if (hasRealCaption) {
        return [NSString stringWithFormat:@"%@\n%@", spacer, rawText];
    }
    return spacer;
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

static void ZLModSyncInlinePhotoOnMenuButton(UIView *menuBtnView, id chat) {
    if (![menuBtnView isKindOfClass:[UIView class]]) return;
    ZLModInlinePhotoOverlayView *existing = (ZLModInlinePhotoOverlayView *)[menuBtnView viewWithTag:kZLModInlinePhotoOverlayTag];

    if (!chat || ![[ZLModPreferences shared] boolForKey:kZLModAntiRecall]) {
        [existing removeFromSuperview];
        return;
    }

    int64_t gid = 0, cid = 0;
    NSString *sName = nil, *tid = nil;
    ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, &sName, NULL, &tid, NULL);
    NSString *scope = ZLModCurrentAccountScope();
    if (!ZLModIsMessageUnhidden(scope, tid, gid, cid) ||
        ![[ZLModAntiRecallStore shared] hasRecalledImageForGlobalId:gid clientId:cid]) {
        [existing removeFromSuperview];
        return;
    }

    UIImage *photo = ZLModExtractPhotoFromChat(chat, gid, cid);
    if (!photo) {
        [existing removeFromSuperview];
        return;
    }

    NSString *rawCaption = ZLModResolveRecalledText(chat, gid, cid);
    BOOL hasCaption = (rawCaption.length > 0 && ![rawCaption isEqualToString:@"[Hình ảnh]"]);
    CGFloat pad = 8.0;
    CGFloat bottomReserved = hasCaption ? 52.0 : 28.0;
    CGFloat w = MAX(120.0, menuBtnView.bounds.size.width - pad * 2.0);
    CGFloat h = MAX(120.0, menuBtnView.bounds.size.height - pad - bottomReserved);
    CGRect frame = CGRectMake(pad, pad, w, h);

    if (![existing isKindOfClass:[ZLModInlinePhotoOverlayView class]]) {
        [existing removeFromSuperview];
        existing = [[ZLModInlinePhotoOverlayView alloc] initWithFrame:frame];
        [menuBtnView addSubview:existing];
    } else {
        existing.frame = frame;
    }
    existing.imageView.image = photo;
    existing.senderName = sName;
    existing.captionText = hasCaption ? rawCaption : nil;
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
        if ([menuButton isKindOfClass:[UIView class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ZLModSyncInlinePhotoOnMenuButton((UIView *)menuButton, chat);
            });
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
        if ([[ZLModAntiRecallStore shared] hasRecalledImageForGlobalId:gid clientId:cid] ||
            [[ZLModAntiRecallStore shared] recalledTextForGlobalId:gid clientId:cid].length > 0) {
            return YES;
        }
    }
    return NO;
}

static void ZLModDismissContextMenu(id menuButton, id menuView) {
    SEL dismissSel = sel_registerName("contextMenuViewWillDismiss:");
    if (menuButton && [menuButton respondsToSelector:dismissSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(menuButton, dismissSel, menuView);
    }
    SEL removeMenuSel = sel_registerName("dismiss");
    if (menuView && [menuView respondsToSelector:removeMenuSel]) {
        ((void (*)(id, SEL))objc_msgSend)(menuView, removeMenuSel);
    }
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

    // 2b. UndoChatProcessor & ChatUIManager — capture text & local photo BEFORE Zalo overwrites/deletes them.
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

    // 3. ChatEntity resource-cleanup interception, preview & non-recursive message hooks
    Class chatEntityCls = gChatEntityClass;
    if (chatEntityCls) {
        SEL cleanResSel = sel_registerName("cleanResourceForDeletedChatEntity");
        if (ZLModClassHasInstanceMethod(chatEntityCls, cleanResSel)) {
            IMP orig = class_getMethodImplementation(chatEntityCls, cleanResSel);
            if (ZLModReplaceMethod(chatEntityCls, cleanResSel, 0, "v", ^(id selfObj) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAntiRecall] && selfObj) {
                    ZLModCaptureRecalledEntity(selfObj, 0, 0, nil);
                }
                if (orig) ((void (*)(id, SEL))orig)(selfObj, cleanResSel);
            })) {
                installed++;
            }
        }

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
                            NSString *unhidden = ZLModBubbleDisplayTextForUnhidden(selfObj, gid, cid);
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

    // 3c. MessageTableItem, TalkTableItem & ALChatTableItemCell hooks for inline text & photo bubbles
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
                        NSString *unhidden = ZLModBubbleDisplayTextForUnhidden(chatEntity, gid, cid);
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

    Class alCellCls = NSClassFromString(@"ALChatTableItemCell");
    if (alCellCls) {
        SEL dispCellSel = sel_registerName("displayTalkTableItem:shouldRetryDownload:");
        if (ZLModClassHasInstanceMethod(alCellCls, dispCellSel)) {
            IMP orig = class_getMethodImplementation(alCellCls, dispCellSel);
            if (ZLModReplaceMethod(alCellCls, dispCellSel, 2, "v", ^(id selfObj, id talkItem, BOOL retry) {
                if (orig) ((void (*)(id, SEL, id, BOOL))orig)(selfObj, dispCellSel, talkItem, retry);
                @try {
                    UIView *menuBtn = (UIView *)ZLModSafeObjectProperty(selfObj, sel_registerName("menuButton"));
                    id chat = talkItem ? ZLModSafeObjectProperty(talkItem, sel_registerName("chatEntity")) : nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        ZLModSyncInlinePhotoOnMenuButton(menuBtn, chat);
                    });
                } @catch (__unused NSException *e) {}
            })) {
                installed++;
            }
        }

        SEL prepSel = sel_registerName("prepareForReuse");
        if (ZLModClassHasInstanceMethod(alCellCls, prepSel)) {
            IMP orig = class_getMethodImplementation(alCellCls, prepSel);
            if (ZLModReplaceMethod(alCellCls, prepSel, 0, "v", ^(id selfObj) {
                @try {
                    UIView *menuBtn = (UIView *)ZLModSafeObjectProperty(selfObj, sel_registerName("menuButton"));
                    [[menuBtn viewWithTag:kZLModInlinePhotoOverlayTag] removeFromSuperview];
                } @catch (__unused NSException *e) {}
                if (orig) ((void (*)(id, SEL))orig)(selfObj, prepSel);
            })) {
                installed++;
            }
        }
    }

    // 4. MenuButton context menu ("Hiện" / "Lưu ảnh" / "Ẩn") — O(1) lock-free check on long-press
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
                                    return (mt == kZLModActionUnhideRecall ||
                                            mt == kZLModActionHideRecall ||
                                            mt == kZLModActionSaveRecalledPhoto);
                                }];
                                if (existing.count > 0) {
                                    [mutableItems removeObjectsAtIndexes:existing];
                                }

                                id template = mutableItems.firstObject;
                                BOOL hasPhoto = [[ZLModAntiRecallStore shared] hasRecalledImageForGlobalId:gid clientId:cid];
                                if (isUnhidden) {
                                    id hideItem = ZLModMakeRecallMenuItem(template, @"Ẩn", @"eye.slash", kZLModActionHideRecall);
                                    if (hideItem) [mutableItems insertObject:hideItem atIndex:0];
                                    if (hasPhoto) {
                                        id saveItem = ZLModMakeRecallMenuItem(template, @"Lưu ảnh", @"square.and.arrow.down", kZLModActionSaveRecalledPhoto);
                                        if (saveItem) [mutableItems insertObject:saveItem atIndex:0];
                                    }
                                } else {
                                    id showItem = ZLModMakeRecallMenuItem(template, @"Hiện", @"eye", kZLModActionUnhideRecall);
                                    if (showItem) [mutableItems insertObject:showItem atIndex:0];
                                    if (hasPhoto) {
                                        id saveItem = ZLModMakeRecallMenuItem(template, @"Lưu ảnh", @"square.and.arrow.down", kZLModActionSaveRecalledPhoto);
                                        if (saveItem) [mutableItems insertObject:saveItem atIndex:1];
                                    }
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
                if (itemType == kZLModActionSaveRecalledPhoto) {
                    id item = ZLModSafeObjectProperty(selfObj, sel_registerName("item"));
                    id chat = ZLModSafeObjectProperty(selfObj, sel_registerName("chatEntity"));
                    if (!chat && item) chat = ZLModSafeObjectProperty(item, sel_registerName("chatEntity"));
                    int64_t gid = 0, cid = 0;
                    if (chat) ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, NULL, NULL, NULL, NULL);
                    UIImage *photo = ZLModExtractPhotoFromChat(chat, gid, cid);
                    ZLModDismissContextMenu(selfObj, menuView);
                    if (photo) {
                        ZLModSaveImageToPhotoLibrary(photo);
                    } else {
                        ZLModShowToast(@"Không tìm thấy dữ liệu ảnh thu hồi");
                    }
                    return;
                }

                if (itemType == kZLModActionUnhideRecall) {
                    id item = ZLModSafeObjectProperty(selfObj, sel_registerName("item"));
                    id chat = ZLModSafeObjectProperty(selfObj, sel_registerName("chatEntity"));
                    if (!chat && item) chat = ZLModSafeObjectProperty(item, sel_registerName("chatEntity"));

                    int64_t gid = 0, cid = 0;
                    NSString *sName = nil, *tid = nil;
                    if (chat) {
                        ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, &sName, NULL, &tid, NULL);
                    }

                    NSString *decrypted = ZLModResolveRecalledText(chat, gid, cid);
                    UIImage *photo = ZLModExtractPhotoFromChat(chat, gid, cid);
                    ZLModDismissContextMenu(selfObj, menuView);

                    if (decrypted.length == 0 && !photo) {
                        ZLModShowToast(@"Tin nhắn đã thu hồi trước khi bật Chống thu hồi");
                        return;
                    }

                    NSString *scope = ZLModCurrentAccountScope();
                    ZLModSetMessageUnhidden(scope, tid, gid, cid, YES);

                    NSString *bubbleText = ZLModBubbleDisplayTextForUnhidden(chat, gid, cid);
                    if (bubbleText.length == 0) bubbleText = decrypted ?: @"[Hình ảnh]";

                    ZLModApplyRecallTextInPlace((UIView *)selfObj, bubbleText, YES);
                    ZLModRebuildTalkTableItemAndReloadCell(selfObj, chat, bubbleText);
                    ZLModShowToast(photo ? @"Đã hiện ảnh (chạm vào ảnh để phóng to / lưu)" : @"Đã hiện tin nhắn");
                    return;
                }

                if (itemType == kZLModActionHideRecall) {
                    id item = ZLModSafeObjectProperty(selfObj, sel_registerName("item"));
                    id chat = ZLModSafeObjectProperty(selfObj, sel_registerName("chatEntity"));
                    if (!chat && item) chat = ZLModSafeObjectProperty(item, sel_registerName("chatEntity"));

                    int64_t gid = 0, cid = 0;
                    NSString *tid = nil;
                    if (chat) {
                        ZLModExtractChatEntityFields(chat, nil, &gid, &cid, NULL, NULL, NULL, &tid, NULL);
                    }
                    NSString *scope = ZLModCurrentAccountScope();
                    ZLModSetMessageUnhidden(scope, tid, gid, cid, NO);

                    if ([selfObj isKindOfClass:[UIView class]]) {
                        [[(UIView *)selfObj viewWithTag:kZLModInlinePhotoOverlayTag] removeFromSuperview];
                    }

                    NSString *placeholder = @"Tin nhắn đã được thu hồi";
                    ZLModApplyRecallTextInPlace((UIView *)selfObj, placeholder, NO);
                    ZLModRebuildTalkTableItemAndReloadCell(selfObj, chat, placeholder);
                    ZLModDismissContextMenu(selfObj, menuView);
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
