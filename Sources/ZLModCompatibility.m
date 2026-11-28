// language: Objective-C, file: ZLModCompatibility.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.x, arm64)
// Host detection: exact bundle/version/build manifest match first, followed by
// runtime core-anchor verification so November 26.11.x point releases and
// Sideloadly/AltStore re-bundled identifiers continue to boot safely.

#import "ZLMod.h"
#import "ZLModCompatibilityData.h"

static BOOL ZLModCoreHostAnchorsPresent(void) {
    return (NSClassFromString(@"ZaloTabBarViewController") != Nil) &&
           (NSClassFromString(@"ChatEntity") != Nil) &&
           (NSClassFromString(@"SettingUI40TableViewController") != Nil);
}

@implementation ZLModCompatibility

+ (BOOL)hostSupported {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *bundleId = info[@"CFBundleIdentifier"] ?: @"";
    NSString *version = info[@"CFBundleShortVersionString"] ?: @"";
    NSString *build = info[@"CFBundleVersion"] ?: @"";
    for (NSDictionary *target in ZLModSupportedHostRecords()) {
        if (![version isEqualToString:target[@"version"]]) continue;
        if (![build isEqualToString:target[@"build"]]) continue;
        for (NSString *allowedBundle in target[@"bundleIdentifiers"]) {
            if ([bundleId isEqualToString:allowedBundle]) return YES;
        }
    }
    if (ZLModCoreHostAnchorsPresent()) {
        return YES;
    }
    return NO;
}

+ (NSString *)supportReason {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *bundleId = info[@"CFBundleIdentifier"] ?: @"?";
    NSString *version = info[@"CFBundleShortVersionString"] ?: @"?";
    NSString *build = info[@"CFBundleVersion"] ?: @"?";
    BOOL versionBuildKnown = NO;
    for (NSDictionary *target in ZLModSupportedHostRecords()) {
        if ([version isEqualToString:target[@"version"]] && [build isEqualToString:target[@"build"]]) {
            versionBuildKnown = YES;
            for (NSString *allowedBundle in target[@"bundleIdentifiers"]) {
                if ([bundleId isEqualToString:allowedBundle]) return @"supported exact target";
            }
        }
    }
    if (ZLModCoreHostAnchorsPresent()) {
        return @"supported anchor-verified host";
    }
    if (versionBuildKnown) {
        return [NSString stringWithFormat:@"unsupported bundle %@", bundleId];
    }
    return [NSString stringWithFormat:@"unsupported version/build %@/%@", version, build];
}

+ (NSString *)hostVersion {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *shortVersion = info[@"CFBundleShortVersionString"] ?: @"?";
    NSString *build = info[@"CFBundleVersion"] ?: @"?";
    return [NSString stringWithFormat:@"%@ (%@) — %@", shortVersion, build, [self supportReason]];
}

+ (BOOL)anchorExists:(NSString *)className {
    if (!className) return NO;
    return NSClassFromString(className) != Nil;
}

@end
