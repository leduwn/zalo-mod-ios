// language: Objective-C, file: ZLModGlass.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Liquid Glass-style floating translucent tab bar material.
//
// Zalo opts out of the iOS 26 redesign (UIDesignRequiresCompatibility=YES) and applies an
// opaque legacy backgroundImage via ZTabbarProcessor -updateThemeTabbar / setAz_backgroundImage:.
// ZLMod dynamically locates the live ZaloTabBarViewController (via ZTabbarProcessor or active
// window hierarchy), makes UITabBar's legacy background transparent, attaches a non-interactive
// floating capsule UIVisualEffectView backdrop behind tab bar items, updates geometry without
// triggering appearance layout loops, and restores Zalo's exact theme when switched off.

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

typedef void (*ZLModV1Bool)(id, SEL, BOOL);
typedef void (*ZLModV0)(id, SEL);

static const NSInteger kZLModGlassBackdropTag = 0x5A4C474C; // 'ZLGL'

static __weak id gTabBarController = nil;
static __weak UITabBar *gStyledBar = nil;

static BOOL gSavedAppearanceValid = NO;
static BOOL gSavedTranslucent = NO;
static UIImage *gSavedBackgroundImage = nil;
static UIImage *gSavedShadowImage = nil;
static UIColor *gSavedBarTintColor = nil;
static UIColor *gSavedBackgroundColor = nil;
static UITabBarAppearance *gSavedStandard = nil;
static UITabBarAppearance *gSavedScrollEdge = nil;

NSString *ZLModGlassMaterialDescription(void) {
    return @"Floating translucent blur capsule (UIBlurEffect)";
}

@interface ZLModGlassBackdropView : UIView
@property (nonatomic, strong) UIView *shadowContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *tintSheenView;
- (void)syncWithTabBar:(UITabBar *)tabBar;
@end

@implementation ZLModGlassBackdropView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.tag = kZLModGlassBackdropTag;

        _shadowContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _shadowContainer.userInteractionEnabled = NO;
        _shadowContainer.backgroundColor = [UIColor clearColor];
        _shadowContainer.layer.shadowColor = [UIColor blackColor].CGColor;
        _shadowContainer.layer.shadowOpacity = 0.14f;
        _shadowContainer.layer.shadowRadius = 14.0f;
        _shadowContainer.layer.shadowOffset = CGSizeMake(0.0, 4.0);
        [self addSubview:_shadowContainer];

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.userInteractionEnabled = NO;
        _blurView.clipsToBounds = YES;
        if (@available(iOS 13.0, *)) {
            _blurView.layer.cornerCurve = kCACornerCurveContinuous;
        }
        _blurView.layer.borderWidth = 0.8f;
        [self updateDynamicColors];
        [_shadowContainer addSubview:_blurView];

        _tintSheenView = [[UIView alloc] initWithFrame:CGRectZero];
        _tintSheenView.userInteractionEnabled = NO;
        _tintSheenView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _tintSheenView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
                return [UIColor colorWithRed:0.14 green:0.16 blue:0.22 alpha:0.32];
            }
            return [UIColor colorWithRed:1.0 green:1.0 blue:1.0 alpha:0.24];
        }];
        [_blurView.contentView addSubview:_tintSheenView];
    }
    return self;
}

- (void)updateDynamicColors {
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UIColor *rim = isDark
        ? [UIColor colorWithWhite:1.0 alpha:0.22]
        : [UIColor colorWithWhite:1.0 alpha:0.65];
    _blurView.layer.borderColor = rim.CGColor;
    _shadowContainer.layer.shadowOpacity = isDark ? 0.32f : 0.14f;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateDynamicColors];
}

- (void)syncWithTabBar:(UITabBar *)tabBar {
    if (!tabBar) return;
    CGRect bounds = tabBar.bounds;
    if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) return;

    if (!CGRectEqualToRect(self.frame, bounds)) {
        self.frame = bounds;
    }

    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = tabBar.safeAreaInsets;
    }
    CGFloat horizInset = 10.0;
    CGFloat topInset = 3.0;
    CGFloat bottomInset = (safe.bottom > 8.0) ? MAX(6.0, safe.bottom - 10.0) : 5.0;
    CGFloat pillHeight = MAX(44.0, bounds.size.height - topInset - bottomInset);
    CGFloat pillWidth = MAX(100.0, bounds.size.width - horizInset * 2.0);
    CGRect pillFrame = CGRectMake(horizInset, topInset, pillWidth, pillHeight);
    CGFloat radius = MIN(24.0, pillHeight * 0.5);

    if (!CGRectEqualToRect(_shadowContainer.frame, pillFrame)) {
        _shadowContainer.frame = pillFrame;
        _blurView.frame = _shadowContainer.bounds;
        _tintSheenView.frame = _blurView.bounds;
        _blurView.layer.cornerRadius = radius;
        _shadowContainer.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_shadowContainer.bounds
                                                                       cornerRadius:radius].CGPath;
    }
}

@end

static UITabBar *ZLModFindUITabBarInView(UIView *root, NSUInteger depth) {
    if (!root || depth > 7) return nil;
    if ([root isKindOfClass:[UITabBar class]]) return (UITabBar *)root;
    for (UIView *sub in root.subviews) {
        UITabBar *found = ZLModFindUITabBarInView(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static UIViewController *ZLModFindTabBarVCInController(UIViewController *vc, NSUInteger depth) {
    if (!vc || depth > 8) return nil;
    Class zaloTabCls = NSClassFromString(@"ZaloTabBarViewController");
    if ((zaloTabCls && [vc isKindOfClass:zaloTabCls]) || [vc isKindOfClass:[UITabBarController class]]) {
        return vc;
    }
    if ([vc isKindOfClass:[UINavigationController class]]) {
        for (UIViewController *child in ((UINavigationController *)vc).viewControllers) {
            UIViewController *found = ZLModFindTabBarVCInController(child, depth + 1);
            if (found) return found;
        }
    }
    for (UIViewController *child in vc.childViewControllers) {
        UIViewController *found = ZLModFindTabBarVCInController(child, depth + 1);
        if (found) return found;
    }
    if (vc.presentedViewController) {
        return ZLModFindTabBarVCInController(vc.presentedViewController, depth + 1);
    }
    return nil;
}

static UITabBar *ZLModLocateZaloTabBar(void) {
    // 1. Cached weak controller
    id cachedVC = gTabBarController;
    if ([cachedVC isKindOfClass:[UITabBarController class]]) {
        UITabBar *b = ((UITabBarController *)cachedVC).tabBar;
        if (b) return b;
    } else if ([cachedVC isKindOfClass:[UIViewController class]] && [(UIViewController *)cachedVC isViewLoaded]) {
        UITabBar *b = ZLModFindUITabBarInView(((UIViewController *)cachedVC).view, 0);
        if (b) return b;
    }

    // 2. ZTabbarProcessor +sharedInstance -> -tabbar
    Class procCls = NSClassFromString(@"ZTabbarProcessor");
    SEL sharedSel = sel_registerName("sharedInstance");
    if (procCls && [procCls respondsToSelector:sharedSel]) {
        @try {
            id proc = ((id (*)(id, SEL))objc_msgSend)(procCls, sharedSel);
            id tabVC = proc ? ZLModSafeObjectProperty(proc, sel_registerName("tabbar")) : nil;
            if ([tabVC isKindOfClass:[UIViewController class]]) {
                gTabBarController = tabVC;
                if ([tabVC isKindOfClass:[UITabBarController class]]) {
                    UITabBar *b = ((UITabBarController *)tabVC).tabBar;
                    if (b) return b;
                }
                if ([(UIViewController *)tabVC isViewLoaded]) {
                    UITabBar *b = ZLModFindUITabBarInView(((UIViewController *)tabVC).view, 0);
                    if (b) return b;
                }
            } else if ([tabVC isKindOfClass:[UITabBar class]]) {
                return (UITabBar *)tabVC;
            }
        } @catch (__unused NSException *e) {}
    }

    // 3. Active window scenes scan
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *win in ((UIWindowScene *)scene).windows) {
            if (win.hidden) continue;
            UIViewController *foundVC = ZLModFindTabBarVCInController(win.rootViewController, 0);
            if (foundVC) {
                gTabBarController = foundVC;
                if ([foundVC isKindOfClass:[UITabBarController class]] && ((UITabBarController *)foundVC).tabBar) {
                    return ((UITabBarController *)foundVC).tabBar;
                }
                if (foundVC.isViewLoaded) {
                    UITabBar *b = ZLModFindUITabBarInView(foundVC.view, 0);
                    if (b) return b;
                }
            }
            UITabBar *b = ZLModFindUITabBarInView(win, 0);
            if (b) return b;
        }
    }
    return gStyledBar;
}

static BOOL gApplying = NO;

static void ZLModGlassSyncGeometryOnly(void) {
    UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
    if (!bar) return;
    UIView *existing = [bar viewWithTag:kZLModGlassBackdropTag];
    if ([existing isKindOfClass:[ZLModGlassBackdropView class]]) {
        [(ZLModGlassBackdropView *)existing syncWithTabBar:bar];
        if (bar.subviews.firstObject != existing) {
            [bar sendSubviewToBack:existing];
        }
    }
}

static void ZLModGlassRemove(void) {
    if (gApplying) return;
    gApplying = YES;
    @try {
        UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
        if (bar) {
            UIView *backdrop = [bar viewWithTag:kZLModGlassBackdropTag];
            if (backdrop) {
                [backdrop removeFromSuperview];
            }
            if (gSavedAppearanceValid) {
                bar.translucent = gSavedTranslucent;
                bar.backgroundImage = gSavedBackgroundImage;
                bar.shadowImage = gSavedShadowImage;
                bar.barTintColor = gSavedBarTintColor;
                bar.backgroundColor = gSavedBackgroundColor;
                if (gSavedStandard) {
                    bar.standardAppearance = gSavedStandard;
                }
                bar.scrollEdgeAppearance = gSavedScrollEdge;
            }
            // Ask Zalo's own ZTabbarProcessor to re-apply its native skin appliers cleanly.
            Class procCls = NSClassFromString(@"ZTabbarProcessor");
            SEL sharedSel = sel_registerName("sharedInstance");
            SEL updateSel = sel_registerName("updateThemeTabbar");
            if (procCls && [procCls respondsToSelector:sharedSel]) {
                id proc = ((id (*)(id, SEL))objc_msgSend)(procCls, sharedSel);
                if (proc && [proc respondsToSelector:updateSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(proc, updateSel);
                }
            }
            [bar setNeedsLayout];
            ZLMOD_LOG(@"glass appearance restored");
        }
        gSavedStandard = nil;
        gSavedScrollEdge = nil;
        gSavedBackgroundImage = nil;
        gSavedShadowImage = nil;
        gSavedBarTintColor = nil;
        gSavedBackgroundColor = nil;
        gSavedAppearanceValid = NO;
        gStyledBar = nil;
    } @catch (__unused NSException *e) {
    } @finally {
        gApplying = NO;
    }
}

static void ZLModGlassApply(void) {
    if (gApplying) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
        return;
    }
    if (![[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) return;
    gApplying = YES;
    @try {
        UITabBar *bar = ZLModLocateZaloTabBar();
        if (!bar) return;

        if (gStyledBar != bar || !gSavedAppearanceValid) {
            gSavedTranslucent = bar.isTranslucent;
            gSavedBackgroundImage = bar.backgroundImage;
            gSavedShadowImage = bar.shadowImage;
            gSavedBarTintColor = bar.barTintColor;
            gSavedBackgroundColor = bar.backgroundColor;
            gSavedStandard = [bar.standardAppearance copy];
            gSavedScrollEdge = [bar.scrollEdgeAppearance copy];
            gSavedAppearanceValid = YES;
            gStyledBar = bar;
        }

        // Clear Zalo's opaque legacy backgroundImage/shadowImage so the frosted capsule shows through.
        UIImage *emptyImg = [[UIImage alloc] init];
        bar.translucent = YES;
        bar.backgroundImage = emptyImg;
        bar.shadowImage = emptyImg;
        bar.barTintColor = [UIColor clearColor];
        bar.backgroundColor = [UIColor clearColor];

        UITabBarAppearance *transparentApp = [gSavedStandard copy] ?: [[UITabBarAppearance alloc] init];
        [transparentApp configureWithTransparentBackground];
        transparentApp.backgroundColor = [UIColor clearColor];
        transparentApp.backgroundEffect = nil;
        transparentApp.shadowColor = [UIColor clearColor];
        transparentApp.shadowImage = emptyImg;
        bar.standardAppearance = transparentApp;
        if (@available(iOS 15.0, *)) {
            bar.scrollEdgeAppearance = transparentApp;
        }

        ZLModGlassBackdropView *backdrop = (ZLModGlassBackdropView *)[bar viewWithTag:kZLModGlassBackdropTag];
        if (![backdrop isKindOfClass:[ZLModGlassBackdropView class]]) {
            [backdrop removeFromSuperview];
            backdrop = [[ZLModGlassBackdropView alloc] initWithFrame:bar.bounds];
            [bar insertSubview:backdrop atIndex:0];
        } else {
            [bar sendSubviewToBack:backdrop];
        }
        [backdrop syncWithTabBar:bar];
        ZLMOD_LOG(@"glass appearance applied — %@", ZLModGlassMaterialDescription());
    } @catch (__unused NSException *e) {
    } @finally {
        gApplying = NO;
    }
}

static void ZLModGlassRefreshForCurrentUI(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassRefreshForCurrentUI(); });
        return;
    }
    if (![[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
        ZLModGlassRemove();
        return;
    }
    ZLModGlassApply();
}

void ZLModGlassInstall(void) {
    Class tabCls = NSClassFromString(@"ZaloTabBarViewController");
    if (!tabCls) {
        ZLModSetModuleStatus(@"Glass", ZLModModuleStatusNotInstalled,
                             @"ZaloTabBarViewController not found");
        ZLMOD_LOG(@"tab bar class not found — glass module idle");
        return;
    }

    NSUInteger hooks = 0;

    SEL appearSel = sel_registerName("viewDidAppear:");
    if (ZLModClassHasInstanceMethod(tabCls, appearSel)) {
        IMP appearOrig = class_getMethodImplementation(tabCls, appearSel);
        if (ZLModReplaceMethod(tabCls, appearSel, 1, "v", ^(id selfObj, BOOL animated) {
            if (appearOrig) ((ZLModV1Bool)appearOrig)(selfObj, appearSel, animated);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
            }
        })) {
            hooks++;
        }
    }

    // Geometry-only sync in viewDidLayoutSubviews — NEVER mutate UITabBarAppearance here,
    // preventing infinite layout feedback loops on iOS 26.
    SEL layoutSel = sel_registerName("viewDidLayoutSubviews");
    if (ZLModClassHasInstanceMethod(tabCls, layoutSel)) {
        IMP layoutOrig = class_getMethodImplementation(tabCls, layoutSel);
        if (ZLModReplaceMethod(tabCls, layoutSel, 0, "v", ^(id selfObj) {
            if (layoutOrig) ((ZLModV0)layoutOrig)(selfObj, layoutSel);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                ZLModGlassSyncGeometryOnly();
            }
        })) {
            hooks++;
        }
    }

    // Re-apply glass after Zalo's ZTabbarProcessor -updateThemeTabbar overwrites backgroundImage.
    Class procCls = NSClassFromString(@"ZTabbarProcessor");
    if (procCls) {
        SEL themeSel = sel_registerName("updateThemeTabbar");
        if (ZLModClassHasInstanceMethod(procCls, themeSel)) {
            IMP themeOrig = class_getMethodImplementation(procCls, themeSel);
            if (ZLModReplaceMethod(procCls, themeSel, 0, "v", ^(id selfObj) {
                if (themeOrig) ((ZLModV0)themeOrig)(selfObj, themeSel);
                if (!gApplying && [[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                    dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
                }
            })) {
                hooks++;
            }
        }
    }

    [[NSNotificationCenter defaultCenter] addObserverForName:ZLModPrefsDidChangeNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if ([note.object isEqualToString:kZLModGlassTabBar] ||
            [note.object isEqualToString:@"*"]) {
            ZLModGlassRefreshForCurrentUI();
        }
    }];

    // If kZLModGlassTabBar was persisted ON from a previous launch, apply once main UI settles.
    if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
        dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
    }

    ZLModSetModuleStatus(@"Glass",
                         (hooks > 0) ? ZLModModuleStatusHookInstalled : ZLModModuleStatusNotInstalled,
                         ZLModGlassMaterialDescription());
    ZLMOD_LOG(@"glass installed (hooks=%lu) — %@", (unsigned long)hooks, ZLModGlassMaterialDescription());
}
