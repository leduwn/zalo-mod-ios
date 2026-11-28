// language: Objective-C, file: ZLModSettings.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Native Settings integration — injects "Zalo Mod" directly at the top of Zalo's
// SettingUI40TableViewController via -getArrangedTableContent + BasicSettingCellV2Object
// + UXAction -attachToObject:navigationBlock:, with a secondary selection hook on
// BasicSettingTableViewAction -tableView:didSelectRowAtIndexPath:.

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

static const void *kZLModIsSettingsEntryAssocKey = &kZLModIsSettingsEntryAssocKey;
static CFTimeInterval gLastDashboardPushTime = 0.0;

static void ZLModPushDashboardOnceFrom(UIViewController *vc) {
    CFTimeInterval now = CACurrentMediaTime();
    if ((now - gLastDashboardPushTime) < 0.45) {
        return;
    }
    gLastDashboardPushTime = now;
    UIViewController *host = vc ?: ZLModTopPresenterViewController();
    if (host) {
        [ZLModSettingsViewController pushFrom:host];
    }
}

static id ZLModBuildNativeSettingsEntryObject(id settingsVC) {
    Class cellObjCls = NSClassFromString(@"BasicSettingCellV2Object");
    if (!cellObjCls) return nil;

    id donor = ZLModSafeObjectProperty(settingsVC, sel_registerName("themeObject"));
    if (!donor) {
        donor = ZLModSafeObjectProperty(settingsVC, sel_registerName("accountAndSecurityObject"));
    }

    id donorIcon = donor ? ZLModSafeObjectProperty(donor, sel_registerName("icon")) : nil;
    id donorTitleColor = donor ? ZLModSafeObjectProperty(donor, sel_registerName("titleColor")) : nil;
    id donorSubColor = donor ? ZLModSafeObjectProperty(donor, sel_registerName("subTitleColor")) : nil;
    id donorBgColor = donor ? ZLModSafeObjectProperty(donor, sel_registerName("backgroundColor")) : nil;

    id row = nil;
    SEL factorySel = sel_registerName("createBasicObjectWithTitle:icon:color:description:");
    if ([cellObjCls respondsToSelector:factorySel]) {
        @try {
            row = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)(
                cellObjCls, factorySel, @"Zalo Mod", donorIcon, donorTitleColor, nil);
        } @catch (__unused NSException *e) {
            row = nil;
        }
    }

    if (!row) {
        @try {
            row = [[cellObjCls alloc] init];
        } @catch (__unused NSException *e) {
            return nil;
        }
        if (!row) return nil;

        SEL setTitleSel = sel_registerName("setTitle:");
        if ([row respondsToSelector:setTitleSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(row, setTitleSel, @"Zalo Mod");
        }
        SEL setIconSel = sel_registerName("setIcon:");
        if (donorIcon && [row respondsToSelector:setIconSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(row, setIconSel, donorIcon);
        }
        SEL setTitleColorSel = sel_registerName("setTitleColor:");
        if (donorTitleColor && [row respondsToSelector:setTitleColorSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(row, setTitleColorSel, donorTitleColor);
        }
    }

    SEL setSubColorSel = sel_registerName("setSubTitleColor:");
    if (donorSubColor && [row respondsToSelector:setSubColorSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(row, setSubColorSel, donorSubColor);
    }
    SEL setBgColorSel = sel_registerName("setBackgroundColor:");
    if (donorBgColor && [row respondsToSelector:setBgColorSel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(row, setBgColorSel, donorBgColor);
    }
    if (donor) {
        SEL getPadSel = sel_registerName("seperatorLeftPadding");
        SEL setPadSel = sel_registerName("setSeperatorLeftPadding:");
        if ([donor respondsToSelector:getPadSel] && [row respondsToSelector:setPadSel]) {
            @try {
                float pad = ((float (*)(id, SEL))objc_msgSend)(donor, getPadSel);
                if (pad > 0.0f) {
                    ((void (*)(id, SEL, float))objc_msgSend)(row, setPadSel, pad);
                }
            } @catch (__unused NSException *e) {}
        }
    }
    SEL setOffSepSel = sel_registerName("setIsOffSeperator:");
    if ([row respondsToSelector:setOffSepSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(row, setOffSepSel, NO);
    }

    objc_setAssociatedObject(row, kZLModIsSettingsEntryAssocKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    id actions = ZLModSafeObjectProperty(settingsVC, sel_registerName("actions"));
    SEL attachNavSel = sel_registerName("attachToObject:navigationBlock:");
    if (actions && [actions respondsToSelector:attachNavSel]) {
        __weak UIViewController *weakVC = [settingsVC isKindOfClass:[UIViewController class]]
            ? (UIViewController *)settingsVC
            : nil;
        BOOL (^navBlock)(id, id, NSIndexPath *) = ^BOOL(__unused id obj, __unused id target, __unused NSIndexPath *indexPath) {
            dispatch_async(dispatch_get_main_queue(), ^{
                ZLModPushDashboardOnceFrom(weakVC);
            });
            return YES;
        };
        @try {
            id attached = ((id (*)(id, SEL, id, id))objc_msgSend)(actions, attachNavSel, row, [navBlock copy]);
            if (attached) {
                objc_setAssociatedObject(attached, kZLModIsSettingsEntryAssocKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                return attached;
            }
        } @catch (__unused NSException *e) {}
    }

    return row;
}

static BOOL ZLModArrayContainsSettingsEntry(NSArray *items) {
    for (id elem in items) {
        if ([objc_getAssociatedObject(elem, kZLModIsSettingsEntryAssocKey) boolValue]) {
            return YES;
        }
        if ([elem isKindOfClass:[NSArray class]] && ZLModArrayContainsSettingsEntry((NSArray *)elem)) {
            return YES;
        }
    }
    return NO;
}

void ZLModSettingsInstall(void) {
    Class settingsCls = NSClassFromString(@"SettingUI40TableViewController");
    if (!settingsCls) {
        ZLModSetModuleStatus(@"Settings", ZLModModuleStatusNotInstalled,
                             @"SettingUI40TableViewController not found");
        ZLMOD_LOG(@"settings hub class not found — settings integration idle");
        return;
    }

    NSUInteger hooks = 0;

    // 1. Primary hook: inject native "Zalo Mod" row right at the top of Cài đặt
    SEL arrangedSel = sel_registerName("getArrangedTableContent");
    if (ZLModClassHasInstanceMethod(settingsCls, arrangedSel)) {
        IMP origArranged = class_getMethodImplementation(settingsCls, arrangedSel);
        if (ZLModReplaceMethod(settingsCls, arrangedSel, 0, "@", ^id(id selfObj) {
            id raw = origArranged ? ((id (*)(id, SEL))origArranged)(selfObj, arrangedSel) : nil;
            if (![raw isKindOfClass:[NSArray class]]) return raw;

            NSArray *origArray = (NSArray *)raw;
            if (ZLModArrayContainsSettingsEntry(origArray)) {
                return raw;
            }

            id modEntry = ZLModBuildNativeSettingsEntryObject(selfObj);
            if (!modEntry) return raw;

            NSMutableArray *mutable = [origArray mutableCopy];
            if (mutable.count > 0 && [mutable.firstObject isKindOfClass:[NSString class]]) {
                // UXTableViewDataSource sectioned flat list starts with @"" section marker
                [mutable insertObject:modEntry atIndex:1];
            } else if (mutable.count > 0 && [mutable.firstObject isKindOfClass:[NSArray class]]) {
                NSMutableArray *firstSec = [mutable.firstObject mutableCopy];
                [firstSec insertObject:modEntry atIndex:0];
                mutable[0] = firstSec;
            } else {
                [mutable insertObject:modEntry atIndex:0];
            }
            ZLMOD_LOG(@"settings: injected 'Zalo Mod' entry into getArrangedTableContent");
            return mutable;
        })) {
            hooks++;
        }
    }

    // 2. Secondary safety net on BasicSettingTableViewAction selection delegate
    Class actionCls = NSClassFromString(@"BasicSettingTableViewAction");
    SEL didSelectSel = sel_registerName("tableView:didSelectRowAtIndexPath:");
    if (actionCls && ZLModClassHasInstanceMethod(actionCls, didSelectSel)) {
        IMP origSelect = class_getMethodImplementation(actionCls, didSelectSel);
        if (ZLModReplaceMethod(actionCls, didSelectSel, 2, "v", ^(id selfObj, UITableView *tv, NSIndexPath *indexPath) {
            @try {
                id ds = tv.dataSource;
                SEL objAtIdxSel = sel_registerName("objectAtIndexPath:");
                if (ds && indexPath && [ds respondsToSelector:objAtIdxSel]) {
                    id rowObj = ((id (*)(id, SEL, id))objc_msgSend)(ds, objAtIdxSel, indexPath);
                    if (rowObj && [objc_getAssociatedObject(rowObj, kZLModIsSettingsEntryAssocKey) boolValue]) {
                        [tv deselectRowAtIndexPath:indexPath animated:YES];
                        id targetVC = ZLModSafeObjectProperty(selfObj, sel_registerName("target"));
                        UIViewController *host = [targetVC isKindOfClass:[UIViewController class]]
                            ? (UIViewController *)targetVC
                            : nil;
                        ZLModPushDashboardOnceFrom(host);
                        return;
                    }
                }
            } @catch (__unused NSException *e) {}

            if (origSelect) {
                ((void (*)(id, SEL, id, id))origSelect)(selfObj, didSelectSel, tv, indexPath);
            }
        })) {
            hooks++;
        }
    }

    // 3. Late-install refresh if SettingUI40TableViewController is already visible on screen
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = ZLModActiveKeyWindow();
        UIViewController *root = window.rootViewController;
        if (!root) return;
        NSMutableArray<UIViewController *> *stack = [NSMutableArray arrayWithObject:root];
        while (stack.count > 0) {
            UIViewController *cursor = stack.firstObject;
            [stack removeObjectAtIndex:0];
            if ([cursor isKindOfClass:settingsCls]) {
                SEL setupDSSel = sel_registerName("setupDataSource");
                if ([cursor respondsToSelector:setupDSSel]) {
                    @try { ((void (*)(id, SEL))objc_msgSend)(cursor, setupDSSel); } @catch (__unused NSException *e) {}
                }
                break;
            }
            [stack addObjectsFromArray:cursor.childViewControllers];
            if (cursor.presentedViewController) [stack addObject:cursor.presentedViewController];
            if ([cursor isKindOfClass:[UINavigationController class]]) {
                [stack addObjectsFromArray:[(UINavigationController *)cursor viewControllers]];
            }
        }
    });

    ZLModSetModuleStatus(@"Settings",
                         (hooks > 0) ? ZLModModuleStatusHookInstalled : ZLModModuleStatusNotInstalled,
                         [NSString stringWithFormat:@"hooks=%lu", (unsigned long)hooks]);
    ZLMOD_LOG(@"settings integration installed (hooks=%lu)", (unsigned long)hooks);
}
