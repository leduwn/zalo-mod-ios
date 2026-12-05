// language: Objective-C, file: ZLModFeatures.m, target: iOS 15.1+ (Zalo 26.10.x – 26.12.x, arm64)
// Feature restoration, Original Photo / HD Video quality & E2EE unlocks verified against Zalo Mach-O:
//   - Profile Music: kProfileMusicSetting / profile_music / features@profile_music / enable_rbt
//   - Google Drive Backup: __basicBackupGDriveSectionZInstantData <-> _basicBackupGDriveSectionZInstantData
//   - More Tab: enable_tabmore
//   - Auto Original Photo (pickerQuality = 2) & Auto HD Photo (pickerQuality = 1):
//     ZCFPickerConfig (+enableOriginalPicker, +canSendOriginal, +canUploadOriginalQuality, +originalQuality),
//     CloudFeatureSetting (-enableShowOriginalPhoto), UXMediaPickerUnities (+getSavedPickerQuality,
//     +getCurrentChatPickerQuality), UXChatPickerViewController & UXChatPickerFullViewController
//   - Auto HD Video: WorkFeatureSetting (-enableVideoHD) & UXChatPickerViewController (-pickerHDVideo)
//   - Raise Upload Limit: ZCFPickerConfig (+limitOriginalPhotoSize, +limitOriginalPhotoDimension) &
//     ZAAssetsItem (-getMaxSendingDuration:isHighQuality:)
//   - E2EE Unlock: E2EEChatFlowManager (-isEnableE2ee, -isEnableE2eeSingle, -isEnableE2eeGroup)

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

#pragma mark - Original Photo, Auto HD Photo, HD Video & Upload Limits

static NSInteger ZLModPreferredPickerQuality(void) {
    ZLModPreferences *prefs = [ZLModPreferences shared];
    if ([prefs boolForKey:kZLModAutoOriginalPhoto]) {
        return 2; // 2 = 'Original' (verified in PickerQualityButton -updateQuality:)
    }
    if ([prefs boolForKey:kZLModAutoHDPhoto]) {
        return 1; // 1 = 'HD'
    }
    return 0;
}

static NSUInteger ZLModInstallMediaQualityHooks(void) {
    NSUInteger hooked = 0;

    // 1. ZCFPickerConfig class gates for Original Photo (pickerQuality = 2) & Upload Size/Dimension limits
    Class pickerCfgCls = NSClassFromString(@"ZCFPickerConfig");
    if (pickerCfgCls) {
        SEL enableOrigSel = sel_registerName("enableOriginalPicker");
        if (ZLModClassHasClassMethod(pickerCfgCls, enableOrigSel)) {
            IMP origImp = method_getImplementation(class_getClassMethod(pickerCfgCls, enableOrigSel));
            if (ZLModReplaceClassMethod(pickerCfgCls, enableOrigSel, 0, "Bc", ^BOOL(id selfCls) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAutoOriginalPhoto]) return YES;
                return origImp ? ((BOOL (*)(id, SEL))origImp)(selfCls, enableOrigSel) : NO;
            })) {
                hooked++;
            }
        }

        SEL canSendOrigSel = sel_registerName("canSendOriginal");
        if (ZLModClassHasClassMethod(pickerCfgCls, canSendOrigSel)) {
            IMP origImp = method_getImplementation(class_getClassMethod(pickerCfgCls, canSendOrigSel));
            if (ZLModReplaceClassMethod(pickerCfgCls, canSendOrigSel, 0, "Bc", ^BOOL(id selfCls) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAutoOriginalPhoto]) return YES;
                return origImp ? ((BOOL (*)(id, SEL))origImp)(selfCls, canSendOrigSel) : NO;
            })) {
                hooked++;
            }
        }

        SEL canUploadOrigSel = sel_registerName("canUploadOriginalQuality");
        if (ZLModClassHasClassMethod(pickerCfgCls, canUploadOrigSel)) {
            IMP origImp = method_getImplementation(class_getClassMethod(pickerCfgCls, canUploadOrigSel));
            if (ZLModReplaceClassMethod(pickerCfgCls, canUploadOrigSel, 0, "Bc", ^BOOL(id selfCls) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAutoOriginalPhoto]) return YES;
                return origImp ? ((BOOL (*)(id, SEL))origImp)(selfCls, canUploadOrigSel) : NO;
            })) {
                hooked++;
            }
        }

        SEL origQualitySel = sel_registerName("originalQuality");
        if (ZLModClassHasClassMethod(pickerCfgCls, origQualitySel)) {
            IMP origImp = method_getImplementation(class_getClassMethod(pickerCfgCls, origQualitySel));
            if (ZLModReplaceClassMethod(pickerCfgCls, origQualitySel, 0, "d", ^double(id selfCls) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAutoOriginalPhoto]) return 1.0;
                return origImp ? ((double (*)(id, SEL))origImp)(selfCls, origQualitySel) : 0.92;
            })) {
                hooked++;
            }
        }

        SEL limitSizeSel = sel_registerName("limitOriginalPhotoSize");
        if (ZLModClassHasClassMethod(pickerCfgCls, limitSizeSel)) {
            IMP origImp = method_getImplementation(class_getClassMethod(pickerCfgCls, limitSizeSel));
            if (ZLModReplaceClassMethod(pickerCfgCls, limitSizeSel, 0, "d", ^double(id selfCls) {
                double baseVal = origImp ? ((double (*)(id, SEL))origImp)(selfCls, limitSizeSel) : 104857600.0;
                ZLModPreferences *prefs = [ZLModPreferences shared];
                if ([prefs boolForKey:kZLModRaiseUploadLimit] || [prefs boolForKey:kZLModAutoOriginalPhoto]) {
                    return (baseVal < 1073741824.0) ? 1073741824.0 : baseVal; // 1 GB
                }
                return baseVal;
            })) {
                hooked++;
            }
        }

        SEL limitDimSel = sel_registerName("limitOriginalPhotoDimension");
        if (ZLModClassHasClassMethod(pickerCfgCls, limitDimSel)) {
            IMP origImp = method_getImplementation(class_getClassMethod(pickerCfgCls, limitDimSel));
            if (ZLModReplaceClassMethod(pickerCfgCls, limitDimSel, 0, "d", ^double(id selfCls) {
                double baseVal = origImp ? ((double (*)(id, SEL))origImp)(selfCls, limitDimSel) : 8192.0;
                ZLModPreferences *prefs = [ZLModPreferences shared];
                if ([prefs boolForKey:kZLModRaiseUploadLimit] || [prefs boolForKey:kZLModAutoOriginalPhoto]) {
                    return (baseVal < 16384.0) ? 16384.0 : baseVal;
                }
                return baseVal;
            })) {
                hooked++;
            }
        }
    }

    // 2. CloudFeatureSetting -enableShowOriginalPhoto (shows 'Original' option in quality picker sheet)
    Class cloudFeatCls = NSClassFromString(@"CloudFeatureSetting");
    SEL showOrigSel = sel_registerName("enableShowOriginalPhoto");
    if (cloudFeatCls && ZLModClassHasInstanceMethod(cloudFeatCls, showOrigSel)) {
        IMP origShow = class_getMethodImplementation(cloudFeatCls, showOrigSel);
        if (ZLModReplaceMethod(cloudFeatCls, showOrigSel, 0, "Bc", ^BOOL(id selfObj) {
            if ([[ZLModPreferences shared] boolForKey:kZLModAutoOriginalPhoto]) return YES;
            return origShow ? ((BOOL (*)(id, SEL))origShow)(selfObj, showOrigSel) : NO;
        })) {
            hooked++;
        }
    }

    // 3. WorkFeatureSetting -enableVideoHD (enables high-definition video sending in chat picker)
    Class workFeatCls = NSClassFromString(@"WorkFeatureSetting");
    SEL videoHDSel = sel_registerName("enableVideoHD");
    if (workFeatCls && ZLModClassHasInstanceMethod(workFeatCls, videoHDSel)) {
        IMP origVideoHD = class_getMethodImplementation(workFeatCls, videoHDSel);
        if (ZLModReplaceMethod(workFeatCls, videoHDSel, 0, "Bc", ^BOOL(id selfObj) {
            if ([[ZLModPreferences shared] boolForKey:kZLModAutoHDVideo]) return YES;
            return origVideoHD ? ((BOOL (*)(id, SEL))origVideoHD)(selfObj, videoHDSel) : NO;
        })) {
            hooked++;
        }
    }

    // 4. UXMediaPickerUnities +getSavedPickerQuality & +getCurrentChatPickerQuality (0=Std, 1=HD, 2=Original)
    Class unitiesCls = NSClassFromString(@"UXMediaPickerUnities");
    if (unitiesCls) {
        SEL savedQualSel = sel_registerName("getSavedPickerQuality");
        if (ZLModClassHasClassMethod(unitiesCls, savedQualSel)) {
            IMP origSavedQual = method_getImplementation(class_getClassMethod(unitiesCls, savedQualSel));
            if (ZLModReplaceClassMethod(unitiesCls, savedQualSel, 0, "qQ", ^NSInteger(id selfCls) {
                NSInteger val = origSavedQual ? ((NSInteger (*)(id, SEL))origSavedQual)(selfCls, savedQualSel) : 0;
                NSInteger pref = ZLModPreferredPickerQuality();
                return (pref > val) ? pref : val;
            })) {
                hooked++;
            }
        }

        SEL curChatQualSel = sel_registerName("getCurrentChatPickerQuality");
        if (ZLModClassHasClassMethod(unitiesCls, curChatQualSel)) {
            IMP origCurQual = method_getImplementation(class_getClassMethod(unitiesCls, curChatQualSel));
            if (ZLModReplaceClassMethod(unitiesCls, curChatQualSel, 0, "qQ", ^NSInteger(id selfCls) {
                NSInteger val = origCurQual ? ((NSInteger (*)(id, SEL))origCurQual)(selfCls, curChatQualSel) : 0;
                NSInteger pref = ZLModPreferredPickerQuality();
                return (pref > val) ? pref : val;
            })) {
                hooked++;
            }
        }
    }

    // 5. UXChatPickerViewController -viewDidLoad & -pickerHDVideo
    Class chatPickerCls = NSClassFromString(@"UXChatPickerViewController");
    SEL vdlSel = sel_registerName("viewDidLoad");
    SEL curQualSel = sel_registerName("pickerQuality");
    SEL changeQualSel = sel_registerName("changePickerQuality:fromEntrypoint:");
    if (chatPickerCls && ZLModClassHasInstanceMethod(chatPickerCls, vdlSel)) {
        IMP origVDL = class_getMethodImplementation(chatPickerCls, vdlSel);
        if (ZLModReplaceMethod(chatPickerCls, vdlSel, 0, "v", ^(UIViewController *selfVC) {
            if (origVDL) ((void (*)(id, SEL))origVDL)(selfVC, vdlSel);
            NSInteger pref = ZLModPreferredPickerQuality();
            if (pref <= 0) return;
            __weak UIViewController *weakPicker = selfVC;
            dispatch_async(dispatch_get_main_queue(), ^{
                UIViewController *strongPicker = weakPicker;
                if (!strongPicker) return;
                if ([strongPicker respondsToSelector:curQualSel] &&
                    [strongPicker respondsToSelector:changeQualSel]) {
                    @try {
                        NSInteger q = ((NSInteger (*)(id, SEL))objc_msgSend)(strongPicker, curQualSel);
                        if (q < pref) {
                            ((void (*)(id, SEL, NSInteger, id))objc_msgSend)(strongPicker, changeQualSel, pref, nil);
                        }
                    } @catch (__unused NSException *e) {}
                }
            });
        })) {
            hooked++;
        }
    }

    SEL pickerHDVideoSel = sel_registerName("pickerHDVideo");
    if (chatPickerCls && ZLModClassHasInstanceMethod(chatPickerCls, pickerHDVideoSel)) {
        IMP origPickerHDV = class_getMethodImplementation(chatPickerCls, pickerHDVideoSel);
        if (ZLModReplaceMethod(chatPickerCls, pickerHDVideoSel, 0, "Bc", ^BOOL(id selfVC) {
            if ([[ZLModPreferences shared] boolForKey:kZLModAutoHDVideo]) return YES;
            return origPickerHDV ? ((BOOL (*)(id, SEL))origPickerHDV)(selfVC, pickerHDVideoSel) : NO;
        })) {
            hooked++;
        }
    }

    // 6. UXChatPickerFullViewController -viewDidLoad & -mediaPickerPageView:isHighQualityForItem:
    Class fullPickerCls = NSClassFromString(@"UXChatPickerFullViewController");
    if (fullPickerCls) {
        if (ZLModClassHasInstanceMethod(fullPickerCls, vdlSel)) {
            IMP origFullVDL = class_getMethodImplementation(fullPickerCls, vdlSel);
            SEL setQualSel = sel_registerName("setPickerQuality:");
            SEL qualBtnSel = sel_registerName("qualityButton");
            SEL updateQualSel = sel_registerName("updateQuality:");
            if (ZLModReplaceMethod(fullPickerCls, vdlSel, 0, "v", ^(UIViewController *selfVC) {
                if (origFullVDL) ((void (*)(id, SEL))origFullVDL)(selfVC, vdlSel);
                NSInteger pref = ZLModPreferredPickerQuality();
                if (pref <= 0) return;
                __weak UIViewController *weakFull = selfVC;
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIViewController *strongFull = weakFull;
                    if (!strongFull) return;
                    @try {
                        if ([strongFull respondsToSelector:curQualSel] &&
                            [strongFull respondsToSelector:setQualSel]) {
                            NSInteger q = ((NSInteger (*)(id, SEL))objc_msgSend)(strongFull, curQualSel);
                            if (q < pref) {
                                ((void (*)(id, SEL, NSInteger))objc_msgSend)(strongFull, setQualSel, pref);
                                id qb = [strongFull respondsToSelector:qualBtnSel]
                                    ? ((id (*)(id, SEL))objc_msgSend)(strongFull, qualBtnSel)
                                    : nil;
                                if (qb && [qb respondsToSelector:updateQualSel]) {
                                    ((void (*)(id, SEL, NSInteger))objc_msgSend)(qb, updateQualSel, pref);
                                }
                            }
                        }
                    } @catch (__unused NSException *e) {}
                });
            })) {
                hooked++;
            }
        }

        SEL pageHQSel = sel_registerName("mediaPickerPageView:isHighQualityForItem:");
        if (ZLModClassHasInstanceMethod(fullPickerCls, pageHQSel)) {
            IMP origPageHQ = class_getMethodImplementation(fullPickerCls, pageHQSel);
            if (ZLModReplaceMethod(fullPickerCls, pageHQSel, 2, "Bc", ^BOOL(id selfVC, id pageView, id item) {
                if ([[ZLModPreferences shared] boolForKey:kZLModAutoHDVideo]) return YES;
                return origPageHQ ? ((BOOL (*)(id, SEL, id, id))origPageHQ)(selfVC, pageHQSel, pageView, item) : NO;
            })) {
                hooked++;
            }
        }
    }

    // 7. ZAAssetsItem -getMaxSendingDuration:isHighQuality: (raises video duration cap when enabled)
    Class assetsItemCls = NSClassFromString(@"ZAAssetsItem");
    SEL maxDurSel = sel_registerName("getMaxSendingDuration:isHighQuality:");
    if (assetsItemCls && ZLModClassHasInstanceMethod(assetsItemCls, maxDurSel)) {
        IMP origMaxDur = class_getMethodImplementation(assetsItemCls, maxDurSel);
        if (ZLModReplaceMethod(assetsItemCls, maxDurSel, 2, "iI", ^int(id selfItem, NSUInteger pickerType, BOOL isHQ) {
            int baseSec = origMaxDur ? ((int (*)(id, SEL, NSUInteger, BOOL))origMaxDur)(selfItem, maxDurSel, pickerType, isHQ) : 300;
            if ([[ZLModPreferences shared] boolForKey:kZLModRaiseUploadLimit]) {
                return (baseSec < 3600) ? 3600 : baseSec;
            }
            return baseSec;
        })) {
            hooked++;
        }
    }

    return hooked;
}

#pragma mark - End-to-End Encryption (E2EE) Unlock

static NSUInteger ZLModInstallE2EEUnlockHooks(void) {
    NSUInteger hooked = 0;
    Class e2eeCls = NSClassFromString(@"E2EEChatFlowManager");
    if (!e2eeCls) return 0;

    NSArray<NSString *> *selectors = @[
        @"isEnableE2ee",
        @"isEnableE2eeSingle",
        @"isEnableE2eeGroup",
    ];
    for (NSString *selStr in selectors) {
        SEL sel = sel_registerName(selStr.UTF8String);
        if (!ZLModClassHasInstanceMethod(e2eeCls, sel)) continue;
        IMP origImp = class_getMethodImplementation(e2eeCls, sel);
        if (ZLModReplaceMethod(e2eeCls, sel, 0, "Bc", ^BOOL(id selfObj) {
            if ([[ZLModPreferences shared] boolForKey:kZLModUnlockE2EE]) return YES;
            return origImp ? ((BOOL (*)(id, SEL))origImp)(selfObj, sel) : NO;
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
    NSUInteger mediaCount = ZLModInstallMediaQualityHooks();
    NSUInteger e2eeCount = ZLModInstallE2EEUnlockHooks();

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
                         (pmCount + gdCount + mediaCount + e2eeCount) > 0 ? ZLModModuleStatusHookInstalled : ZLModModuleStatusNotInstalled,
                         [NSString stringWithFormat:@"profileMusic=%lu gdrive=%lu media=%lu e2ee=%lu",
                          (unsigned long)pmCount, (unsigned long)gdCount, (unsigned long)mediaCount, (unsigned long)e2eeCount]);
    ZLMOD_LOG(@"features installed (media=%lu e2ee=%lu)", (unsigned long)mediaCount, (unsigned long)e2eeCount);
}
