// language: Objective-C, file: ZLModURIFilter.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.x, arm64)
// In-process URL blocking for telemetry, QoS, and ad endpoints (NSURLProtocol layer).
// Patterns verified against Zalo 26.10.02 & 26.11.x Mach-O binaries:
//   - Tracking: %@/tracking, %@/tracking-v3, https://log.api.zaloapp.com/tracking(-rt)
//   - QoS: https://qos-talk.zaloapp.com, https://zvoip-qos.zaloapp.com,
//          https://qos-talk.123c.vn, /api/qos/*, /zalocloudqos/*
//   - Ads: %@/zpads/*, /get/ads*, /ads_out_stream, /ads_boost, /v1/ads/*, ads.platform.zalo.me
// Blocked requests complete immediately with HTTP 204 (no retry storms).

#import "ZLMod.h"

static BOOL gBlockTracking = NO;
static BOOL gBlockQoS = NO;
static BOOL gBlockAds = NO;

static BOOL ZLModURLIsTracking(NSURL *url) {
    NSString *host = url.host.lowercaseString ?: @"";
    NSString *path = url.path ?: @"";
    if ([host isEqualToString:@"log.api.zaloapp.com"]) return YES;
    if ([path hasPrefix:@"/tracking"]) return YES;
    if ([path containsString:@"/tracking-v3"]) return YES;
    if ([path containsString:@"/tracking-rt"]) return YES;
    return NO;
}

static BOOL ZLModURLIsQoS(NSURL *url) {
    NSString *host = url.host.lowercaseString ?: @"";
    NSString *path = url.path ?: @"";
    if ([host isEqualToString:@"qos-talk.zaloapp.com"]) return YES;
    if ([host isEqualToString:@"zvoip-qos.zaloapp.com"]) return YES;
    if ([host isEqualToString:@"qos-talk.123c.vn"]) return YES;
    if ([path containsString:@"/api/qos/"]) return YES;
    if ([path containsString:@"/zalocloudqos/"]) return YES;
    return NO;
}

static BOOL ZLModURLIsAd(NSURL *url) {
    NSString *host = url.host.lowercaseString ?: @"";
    NSString *path = url.path ?: @"";
    if ([host isEqualToString:@"ads.platform.zalo.me"]) return YES;
    if ([path containsString:@"/zpads/"]) return YES;
    if ([path containsString:@"/get/ads"]) return YES;
    if ([path containsString:@"/ads_out_stream"]) return YES;
    if ([path containsString:@"/ads_boost"]) return YES;
    if ([path containsString:@"/v1/ads/"]) return YES;
    return NO;
}

@interface ZLModBlockURLProtocol : NSURLProtocol
@end

@implementation ZLModBlockURLProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    if (!request.URL) return NO;
    NSString *scheme = request.URL.scheme.lowercaseString;
    if (!([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"])) return NO;
    if ([NSURLProtocol propertyForKey:@"ZLModHandled" inRequest:request]) return NO;
    if (gBlockTracking && ZLModURLIsTracking(request.URL)) return YES;
    if (gBlockQoS && ZLModURLIsQoS(request.URL)) return YES;
    if (gBlockAds && ZLModURLIsAd(request.URL)) return YES;
    return NO;
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSMutableURLRequest *mutableRequest = [self.request mutableCopy];
    if (mutableRequest) {
        [NSURLProtocol setProperty:@YES forKey:@"ZLModHandled" inRequest:mutableRequest];
    }
    NSString *blocked = @"ads";
    if (gBlockTracking && ZLModURLIsTracking(self.request.URL)) {
        blocked = @"tracking";
    } else if (gBlockQoS && ZLModURLIsQoS(self.request.URL)) {
        blocked = @"qos";
    }
    ZLMOD_LOG(@"blocked %@ endpoint: %@%@", blocked, self.request.URL.host, self.request.URL.path);
    NSHTTPURLResponse *response =
        [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                    statusCode:204
                                   HTTPVersion:@"HTTP/1.1"
                                  headerFields:@{}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {
}

@end

static void ZLModURIFilterRefresh(void) {
    gBlockTracking = [[ZLModPreferences shared] boolForKey:kZLModBlockTracking];
    gBlockQoS = [[ZLModPreferences shared] boolForKey:kZLModBlockQoS];
    gBlockAds = [[ZLModPreferences shared] boolForKey:kZLModBlockAdRequests];
}

void ZLModURIFilterInstall(void) {
    ZLModURIFilterRefresh();
    [[NSNotificationCenter defaultCenter] addObserverForName:ZLModPrefsDidChangeNotification
                                                      object:nil
                                                       queue:nil
                                                  usingBlock:^(__unused NSNotification *note) {
        ZLModURIFilterRefresh();
    }];
    BOOL registered = [NSURLProtocol registerClass:[ZLModBlockURLProtocol class]];
    ZLModSetModuleStatus(@"URIFilter",
                         registered ? ZLModModuleStatusHookInstalled : ZLModModuleStatusNotInstalled,
                         registered ? @"NSURLProtocol registered (in-process)" : @"NSURLProtocol registration failed");
    ZLMOD_LOG(@"URL filter installed (tracking=%d qos=%d ads=%d)", gBlockTracking, gBlockQoS, gBlockAds);
}
