// language: Objective-C, file: ZLModFeatures.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.x, arm64)
// Feature restoration & media quality defaults verified against Zalo Mach-O binaries:
//   - Profile Music: kProfileMusicSetting / profile_music / features@profile_music / enable_rbt
//   - Google Drive Backup: __basicBackupGDriveSectionZInstantData <-> _basicBackupGDriveSectionZInstantData
//   - More Tab: enable_tabmore
//   - Auto HD Photo Default: +[UXMediaPickerUnities getSavedPickerQuality] -> 1 ('HD') &
//     -[UXChatPickerViewController viewDidLoad] -> changePickerQuality:1 fromEntrypoint:nil

#import "ZLMod.h"

#pragma mark - Generic BOOL getter forcing

static NSUInteger ZyForceBoolGetter(const char *selName, NSString *toggleKey, BOOL (^predicate)(Class)) {
    SEL sel = sel_registerName(selName);
    __block NSUInteger hooked = 0;
    ZLModEnumerateAppClasses(^(Class cls) {
        if (predicate && !predicate(cls)) return;
        if (!ZLModClassHasInstanceMethod(cls, sel)) return;
        IMP original = class_getMethodImplementation(cls, sel);
        if (ZLModReplaceMethod(cls, sel, 0, "Bc", ^BOOL(id self) {
            if ([[ZLModPreferences shared] boolForKey:toggleKey]) return YES;
            return ((BOOL (*)(id, SEL))original)(self, sel);
        })) {
            hooked++;
        }
    });
    return hooked;
}

static BOOL ZLModClassLooksProfileMusic(Class cls) {
    if (ZLModClassHasIvar(cls, "_enableProfileMusic")) return YES;
    if (ZLModClassHasIvar(cls, "_enableProfileMusicRBT")) return YES;
    if (ZLModClassHasIvar(cls, "_enableShareProfileMusic")) return YES;
    NSString *name = [NSString stringWithUTF8String:class_getName(cls)];
    return [name containsString:@"ProfileMusic"];
}

#pragma mark - Profile Music

static NSArray<NSString *> *ZLModProfileMusicExternalKeys(void) {
    return @[@"kProfileMusicSetting", @"profile_music", @"features@profile_music", @"enable_rbt"];
}

static void ZLModApplyProfileMusicState(void) {
    ZLModPreferences *prefs = [ZLModPreferences shared];
    BOOL enabled = [prefs boolForKey:kZLModRestoreProfileMusic];
    for (NSString *key in ZLModProfileMusicExternalKeys()) {
        if (enabled) {
            [prefs writeExternalValue:@YES forKey:key];
        } else {
            [prefs restoreExternalValueForKey:key];
        }
    }
}

static NSUInteger ZLModInstallProfileMusicHooks(void) {
    __block NSUInteger hooked = 0;
    NSArray<NSString *> *getters = @[@"enableProfileMusic",
                                     @"enableProfileMusicRBT",
                                     @"enableShareProfileMusic",
                                     @"newFlagEnableProfileMusic"];
    for (NSString *getter in getters) {
        hooked += ZyForceBoolGetter(getter.UTF8String, kZLModRestoreProfileMusic, ^BOOL(Class cls) {
            return ZLModClassLooksProfileMusic(cls);
        });
    }

    SEL localSetter = sel_registerName("setEnableProfileMusicLocal:");
    ZLModEnumerateAppClasses(^(Class cls) {
        if (!ZLModClassHasInstanceMethod(cls, localSetter)) return;
        IMP original = class_getMethodImplementation(cls, localSetter);
        if (ZLModReplaceMethod(cls, localSetter, 1, "v", ^(id self, BOOL value) {
            BOOL force = [[ZLModPreferences shared] boolForKey:kZLModRestoreProfileMusic];
            ((void (*)(id, SEL, BOOL))original)(self, localSetter, force ? YES : value);
        })) {
            hooked++;
        }
    });
    return hooked;
}

#pragma mark - Google Drive Backup

static NSUInteger ZLModInstallGDriveBridge(void) {
    SEL modern = sel_registerName("__basicBackupGDriveSectionZInstantData");
    SEL legacy = sel_registerName("_basicBackupGDriveSectionZInstantData");
    __block NSUInteger hooked = 0;

    ZLModEnumerateAppClasses(^(Class cls) {
        BOOL hasModern = ZLModClassHasInstanceMethod(cls, modern);
        BOOL hasLegacy = ZLModClassHasInstanceMethod(cls, legacy);
        if (!hasModern && !hasLegacy) return;

        IMP modernOrig = hasModern ? class_getMethodImplementation(cls, modern) : NULL;
        IMP legacyOrig = hasLegacy ? class_getMethodImplementation(cls, legacy) : NULL;

        if (hasModern) {
            if (ZLModReplaceMethod(cls, modern, 0, "@", ^id(id self) {
                id result = ((id (*)(id, SEL))modernOrig)(self, modern);
                if (result) return result;
                if (![[ZLModPreferences shared] boolForKey:kZLModRestoreGDrive]) return nil;
                if (legacyOrig) {
                    id fallback = ((id (*)(id, SEL))legacyOrig)(self, legacy);
                    if (fallback) { ZLMOD_LOG(@"gdrive section restored (legacy path)"); return fallback; }
                }
                return nil;
            })) {
                hooked++;
            }
        }

        if (hasLegacy) {
            if (ZLModReplaceMethod(cls, legacy, 0, "@", ^id(id self) {
                id result = ((id (*)(id, SEL))legacyOrig)(self, legacy);
                if (result) return result;
                if (![[ZLModPreferences shared] boolForKey:kZLModRestoreGDrive]) return nil;
                if (modernOrig) {
                    id fallback = ((id (*)(id, SEL))modernOrig)(self, modern);
                    if (fallback) { ZLMOD_LOG(@"gdrive section restored (modern path)"); return fallback; }
                }
                return nil;
            })) {
                hooked++;
            }
        }
    });
    return hooked;
}

static void ZLModApplyGDriveState(void) {
    ZLModPreferences *prefs = [ZLModPreferences shared];
    if ([prefs boolForKey:kZLModRestoreGDrive]) {
        [prefs writeExternalValue:@YES forKey:@"restore_gdrive_photo_csc"];
    } else {
        [prefs restoreExternalValueForKey:@"restore_gdrive_photo_csc"];
    }
}

#pragma mark - More Tab

static void ZLModApplyMoreTabState(void) {
    ZLModPreferences *prefs = [ZLModPreferences shared];
    if ([prefs boolForKey:kZLModRestoreMoreTab]) {
        [prefs writeExternalValue:@YES forKey:@"enable_tabmore"];
    } else {
        [prefs restoreExternalValueForKey:@"enable_tabmore"];
    }
}

#pragma mark - Auto HD Photo Default

static NSUInteger ZLModInstallAutoHDPhotoHooks(void) {
    NSUInteger hooked = 0;

    // 1. +[UXMediaPickerUnities getSavedPickerQuality] returns NSInteger (0 = Standard, 1 = HD, 2 = Original).
    Class unitiesCls = NSClassFromString(@"UXMediaPickerUnities");
    SEL savedQualSel = sel_registerName("getSavedPickerQuality");
    if (unitiesCls && ZLModClassHasClassMethod(unitiesCls, savedQualSel)) {
        IMP origSavedQual = method_getImplementation(class_getClassMethod(unitiesCls, savedQualSel));
        if (ZLModReplaceClassMethod(unitiesCls, savedQualSel, 0, "qQ", ^NSInteger(id selfCls) {
            NSInteger val = origSavedQual ? ((NSInteger (*)(id, SEL))origSavedQual)(selfCls, savedQualSel) : 0;
            if ([[ZLModPreferences shared] boolForKey:kZLModAutoHDPhoto] && val < 1) {
                return 1; // 1 = 'HD' (verified in PickerQualityButton.updateQuality:)
            }
            return val;
        })) {
            hooked++;
        }
    }

    // 2. -[UXChatPickerViewController viewDidLoad]: pre-select HD button when picker opens.
    Class chatPickerCls = NSClassFromString(@"UXChatPickerViewController");
    SEL vdlSel = sel_registerName("viewDidLoad");
    SEL curQualSel = sel_registerName("pickerQuality");
    SEL changeQualSel = sel_registerName("changePickerQuality:fromEntrypoint:");
    if (chatPickerCls && ZLModClassHasInstanceMethod(chatPickerCls, vdlSel)) {
        IMP origVDL = class_getMethodImplementation(chatPickerCls, vdlSel);
        if (ZLModReplaceMethod(chatPickerCls, vdlSel, 0, "v", ^(UIViewController *selfVC) {
            if (origVDL) ((void (*)(id, SEL))origVDL)(selfVC, vdlSel);
            if (![[ZLModPreferences shared] boolForKey:kZLModAutoHDPhoto]) return;
            __weak UIViewController *weakPicker = selfVC;
            dispatch_async(dispatch_get_main_queue(), ^{
                UIViewController *strongPicker = weakPicker;
                if (!strongPicker) return;
                if ([strongPicker respondsToSelector:curQualSel] &&
                    [strongPicker respondsToSelector:changeQualSel]) {
                    @try {
                        NSInteger q = ((NSInteger (*)(id, SEL))objc_msgSend)(strongPicker, curQualSel);
                        if (q < 1) {
                            ((void (*)(id, SEL, NSInteger, id))objc_msgSend)(strongPicker, changeQualSel, 1, nil);
                        }
                    } @catch (__unused NSException *e) {}
                }
            });
        })) {
            hooked++;
        }
    }

    return hooked;
}

#pragma mark - Install

void ZLModFeaturesInstall(void) {
    NSUInteger pmCount = ZLModInstallProfileMusicHooks();
    NSUInteger gdCount = ZLModInstallGDriveBridge();
    NSUInteger hdCount = ZLModInstallAutoHDPhotoHooks();

    ZLModApplyProfileMusicState();
    ZLModApplyGDriveState();
    ZLModApplyMoreTabState();

    [[NSNotificationCenter defaultCenter] addObserverForName:ZLModPrefsDidChangeNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        NSString *key = note.object;
        if ([key isEqualToString:kZLModRestoreProfileMusic]) ZLModApplyProfileMusicState();
        if ([key isEqualToString:kZLModRestoreGDrive]) ZLModApplyGDriveState();
        if ([key isEqualToString:kZLModRestoreMoreTab]) ZLModApplyMoreTabState();
        if ([key isEqualToString:@"*"]) {
            ZLModApplyProfileMusicState();
            ZLModApplyGDriveState();
            ZLModApplyMoreTabState();
        }
    }];

    ZLModSetModuleStatus(@"Features",
                         (pmCount + gdCount + hdCount) > 0 ? ZLModModuleStatusHookInstalled : ZLModModuleStatusNotInstalled,
                         [NSString stringWithFormat:@"profileMusic=%lu gdrive=%lu autoHD=%lu",
                          (unsigned long)pmCount, (unsigned long)gdCount, (unsigned long)hdCount]);
    ZLMOD_LOG(@"features installed (autoHD=%lu)", (unsigned long)hdCount);
}
