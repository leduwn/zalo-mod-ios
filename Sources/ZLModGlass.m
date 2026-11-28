// language: Objective-C, file: ZLModGlass.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Native Apple iOS 26-style Liquid Glass Tab Bar.
//
// Geometry & neutral achromatic material calibrated directly against Apple's iOS 26 UITabBar:
// - 21pt horizontal screen margin, 60pt stadium capsule (cornerRadius = 30pt, circular curve)
// - Pure neutral smoked/frosted chrome material (zero colored tint gradients)
// - Subtle 1pt neutral specular rim + concentric 4.5pt-inset recessed active tab pill
// - Centered UITabBarButton distribution inside the capsule via UITabBarItemPositioningCentered
// - Full baseline restoration when switched off.

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

typedef void (*ZLModV1Bool)(id, SEL, BOOL);
typedef void (*ZLModV0)(id, SEL);
typedef void (*ZLModV1UInt)(id, SEL, NSUInteger);
typedef void (*ZLModV2Obj)(id, SEL, id, id);

static const NSInteger kZLModGlassBackdropTag = 0x5A4C474C; // 'ZLGL'

static __weak id gTabBarController = nil;
static __weak UITabBar *gStyledBar = nil;

static BOOL gSavedAppearanceValid = NO;
static BOOL gSavedTranslucent = NO;
static BOOL gSavedClipsToBounds = NO;
static UITabBarItemPositioning gSavedItemPositioning = UITabBarItemPositioningAutomatic;
static CGFloat gSavedItemWidth = 0.0;
static CGFloat gSavedItemSpacing = 0.0;
static CGFloat gLastConfiguredBarWidth = 0.0;
static NSUInteger gLastConfiguredItemCount = 0;
static UIImage *gSavedBackgroundImage = nil;
static UIImage *gSavedShadowImage = nil;
static UIColor *gSavedBarTintColor = nil;
static UIColor *gSavedBackgroundColor = nil;
static UITabBarAppearance *gSavedStandard = nil;
static UITabBarAppearance *gSavedScrollEdge = nil;

NSString *ZLModGlassMaterialDescription(void) {
    return @"Apple iOS 26 native Liquid Glass capsule";
}

@interface ZLModGlassBackdropView : UIView
@property (nonatomic, strong) UIView *shadowContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *surfaceTintView;
@property (nonatomic, strong) CAGradientLayer *specularRimGradient;
@property (nonatomic, strong) CAShapeLayer *specularRimMask;
@property (nonatomic, strong) UIView *selectionLensView;
@property (nonatomic, assign) NSInteger currentSelectedIndex;
@property (nonatomic, assign) NSInteger appliedStyleMode; // -1 unset, 0 light, 1 dark
- (void)syncWithTabBar:(UITabBar *)tabBar tabBarController:(UIViewController *)tabVC animated:(BOOL)animated;
@end

@implementation ZLModGlassBackdropView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _currentSelectedIndex = NSNotFound;
        _appliedStyleMode = -1;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.tag = kZLModGlassBackdropTag;

        // 1. Subtle natural Apple floating shadow
        _shadowContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _shadowContainer.userInteractionEnabled = NO;
        _shadowContainer.backgroundColor = [UIColor clearColor];
        _shadowContainer.layer.shadowColor = [UIColor blackColor].CGColor;
        _shadowContainer.layer.shadowRadius = 16.0f;
        _shadowContainer.layer.shadowOffset = CGSizeMake(0.0, 6.0);
        [self addSubview:_shadowContainer];

        // 2. Neutral Apple Chrome Material blur
        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.userInteractionEnabled = NO;
        _blurView.clipsToBounds = YES;
        if (@available(iOS 13.0, *)) {
            _blurView.layer.cornerCurve = kCACornerCurveCircular;
        }
        [_shadowContainer addSubview:_blurView];

        // 3. Pure neutral surface calibrator (zero blue/colored tint)
        _surfaceTintView = [[UIView alloc] initWithFrame:CGRectZero];
        _surfaceTintView.userInteractionEnabled = NO;
        _surfaceTintView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_blurView.contentView addSubview:_surfaceTintView];

        // 4. Concentric borderless neutral recessed selection pill (exact iOS 26 active tab platter)
        _selectionLensView = [[UIView alloc] initWithFrame:CGRectZero];
        _selectionLensView.userInteractionEnabled = NO;
        if (@available(iOS 13.0, *)) {
            _selectionLensView.layer.cornerCurve = kCACornerCurveCircular;
        }
        [_blurView.contentView addSubview:_selectionLensView];

        // 5. Clean 1pt neutral glass rim highlight
        _specularRimGradient = [CAGradientLayer layer];
        _specularRimGradient.startPoint = CGPointMake(0.5, 0.0);
        _specularRimGradient.endPoint = CGPointMake(0.5, 1.0);
        _specularRimGradient.locations = @[@0.0, @0.5, @1.0];

        _specularRimMask = [CAShapeLayer layer];
        _specularRimMask.fillColor = [UIColor clearColor].CGColor;
        _specularRimMask.strokeColor = [UIColor whiteColor].CGColor;
        _specularRimMask.lineWidth = 1.0f;
        _specularRimGradient.mask = _specularRimMask;
        [_blurView.contentView.layer addSublayer:_specularRimGradient];

        [self updateDynamicPaletteForce:YES];
    }
    return self;
}

- (void)updateDynamicPaletteForce:(BOOL)force {
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    NSInteger mode = isDark ? 1 : 0;
    if (!force && _appliedStyleMode == mode) return;
    _appliedStyleMode = mode;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    if (isDark) {
        // Exact neutral dark smoked glass (#222223) & recessed dark platter (#0B0B0C)
        _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        _surfaceTintView.backgroundColor = [UIColor colorWithWhite:0.13 alpha:0.46];
        _shadowContainer.layer.shadowOpacity = 0.44f;
        _blurView.layer.borderWidth = 0.5f;
        _blurView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.22].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.16].CGColor,
        ];
        _selectionLensView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.56];
        _selectionLensView.layer.borderWidth = 0.0f;
        _selectionLensView.layer.shadowOpacity = 0.0f;
    } else {
        // Native iOS 26 Light Mode frosted silver glass (#ECECF0) & crisp elevated white active pill (#FFFFFF)
        // Clearly sculpted even over Zalo's pure #FFFFFF conversation list background.
        _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
        _surfaceTintView.backgroundColor = [UIColor colorWithRed:0.89 green:0.895 blue:0.915 alpha:0.68];
        _shadowContainer.layer.shadowOpacity = 0.16f;
        _blurView.layer.borderWidth = 0.5f;
        _blurView.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.11].CGColor;
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.92].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.42].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.78].CGColor,
        ];
        _selectionLensView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.96];
        _selectionLensView.layer.borderWidth = 0.5f;
        _selectionLensView.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.05].CGColor;
        _selectionLensView.layer.shadowColor = [UIColor blackColor].CGColor;
        _selectionLensView.layer.shadowOpacity = 0.09f;
        _selectionLensView.layer.shadowRadius = 6.0f;
        _selectionLensView.layer.shadowOffset = CGSizeMake(0.0, 2.0);
    }

    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateDynamicPaletteForce:NO];
}

- (NSArray<UIView *> *)orderedTabButtonsInTabBar:(UITabBar *)tabBar {
    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    for (UIView *sub in tabBar.subviews) {
        if (sub == self || sub.hidden || sub.alpha <= 0.01) continue;
        NSString *clsName = NSStringFromClass([sub class]);
        if ([clsName containsString:@"TabBarButton"]) {
            [buttons addObject:sub];
        }
    }
    [buttons sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        if (a.frame.origin.x < b.frame.origin.x) return NSOrderedAscending;
        if (a.frame.origin.x > b.frame.origin.x) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    return buttons;
}

- (NSUInteger)resolvedSelectedIndexForTabBar:(UITabBar *)tabBar
                            tabBarController:(UIViewController *)tabVC
                                 buttonCount:(NSUInteger)buttonCount {
    if ([tabVC isKindOfClass:[UITabBarController class]]) {
        NSUInteger idx = ((UITabBarController *)tabVC).selectedIndex;
        if (idx < buttonCount) return idx;
    }
    if (tabBar.selectedItem && tabBar.items.count > 0) {
        NSUInteger idx = [tabBar.items indexOfObject:tabBar.selectedItem];
        if (idx != NSNotFound && idx < buttonCount) return idx;
    }
    return 0;
}

- (void)syncWithTabBar:(UITabBar *)tabBar
      tabBarController:(UIViewController *)tabVC
              animated:(BOOL)animated {
    if (!tabBar) return;
    CGRect bounds = tabBar.bounds;
    if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) return;

    if (!CGRectEqualToRect(self.frame, bounds)) {
        self.frame = bounds;
    }

    [self updateDynamicPaletteForce:NO];

    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = tabBar.safeAreaInsets;
    }

    NSArray<UIView *> *buttons = [self orderedTabButtonsInTabBar:tabBar];

    // Native Apple iOS 26 stadium capsule proportions:
    // 20pt horizontal margin, 60pt tall stadium capsule centered vertically around UITabBarButtons.
    CGFloat horizInset = 20.0;
    CGFloat pillHeight = (safe.bottom > 8.0) ? 60.0 : 52.0;
    CGFloat buttonsMidY = 25.0;
    if (buttons.count > 0) {
        CGFloat rawMidY = CGRectGetMidY(buttons.firstObject.frame);
        if (rawMidY >= 18.0 && rawMidY <= 34.0) {
            buttonsMidY = rawMidY;
        }
    }
    CGFloat pillTop = round(buttonsMidY - pillHeight * 0.5);
    CGFloat pillWidth = MAX(140.0, bounds.size.width - horizInset * 2.0);
    CGRect pillFrame = CGRectMake(horizInset, pillTop, pillWidth, pillHeight);
    CGFloat radius = pillHeight * 0.5;

    if (!CGRectEqualToRect(_shadowContainer.frame, pillFrame)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _shadowContainer.frame = pillFrame;
        _blurView.frame = _shadowContainer.bounds;
        _surfaceTintView.frame = _blurView.bounds;
        _blurView.layer.cornerRadius = radius;
        _shadowContainer.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_shadowContainer.bounds
                                                                       cornerRadius:radius].CGPath;

        // Inset 1.0pt inside the 0.5pt outer border so inner glass refraction never erases outer contour
        _specularRimGradient.frame = _blurView.bounds;
        CGRect rimRect = CGRectInset(_blurView.bounds, 1.0, 1.0);
        _specularRimMask.frame = _blurView.bounds;
        _specularRimMask.path = [UIBezierPath bezierPathWithRoundedRect:rimRect
                                                           cornerRadius:MAX(0.0, radius - 1.0)].CGPath;
        [CATransaction commit];
    }

    if (buttons.count == 0) {
        _selectionLensView.hidden = YES;
        return;
    }
    _selectionLensView.hidden = NO;

    NSUInteger selIdx = [self resolvedSelectedIndexForTabBar:tabBar tabBarController:tabVC buttonCount:buttons.count];
    UIView *activeBtn = buttons[selIdx];
    CGRect btnInPill = [tabBar convertRect:activeBtn.frame toView:_blurView.contentView];

    // Concentric 4.5pt inset from the 60pt stadium capsule -> 51pt tall pill (radius = 25.5pt)
    CGFloat concentricInset = 4.5;
    CGFloat lensHeight = pillHeight - concentricInset * 2.0;
    CGFloat lensRadius = lensHeight * 0.5;
    CGFloat lensWidth = round(MIN(MAX(pillWidth * 0.245, 76.0), 90.0));

    CGFloat lensX = CGRectGetMidX(btnInPill) - lensWidth * 0.5;
    if (selIdx == 0) {
        lensX = concentricInset;
    } else if (selIdx + 1 == buttons.count) {
        lensX = pillWidth - lensWidth - concentricInset;
    } else {
        lensX = MAX(concentricInset, MIN(lensX, pillWidth - lensWidth - concentricInset));
    }
    CGRect targetLensFrame = CGRectMake(lensX, concentricInset, lensWidth, lensHeight);

    BOOL shouldAnimate = animated && (_currentSelectedIndex != NSNotFound) &&
                         (_selectionLensView.frame.size.width > 0.0);
    _currentSelectedIndex = (NSInteger)selIdx;

    if (CGRectEqualToRect(_selectionLensView.frame, targetLensFrame)) {
        return;
    }

    if (shouldAnimate) {
        [UIView animateWithDuration:0.32
                              delay:0.0
             usingSpringWithDamping:0.84
              initialSpringVelocity:0.4
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_selectionLensView.frame = targetLensFrame;
            self->_selectionLensView.layer.cornerRadius = lensRadius;
            self->_selectionLensView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, lensWidth, lensHeight)
                                                                                   cornerRadius:lensRadius].CGPath;
        } completion:nil];
    } else {
        _selectionLensView.frame = targetLensFrame;
        _selectionLensView.layer.cornerRadius = lensRadius;
        _selectionLensView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, lensWidth, lensHeight)
                                                                         cornerRadius:lensRadius].CGPath;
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
    id cachedVC = gTabBarController;
    if ([cachedVC isKindOfClass:[UITabBarController class]]) {
        UITabBar *b = ((UITabBarController *)cachedVC).tabBar;
        if (b) return b;
    } else if ([cachedVC isKindOfClass:[UIViewController class]] && [(UIViewController *)cachedVC isViewLoaded]) {
        UITabBar *b = ZLModFindUITabBarInView(((UIViewController *)cachedVC).view, 0);
        if (b) return b;
    }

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

static void ZLModSetSystemBarBackgroundHidden(UITabBar *bar, BOOL hiddenGlassMode) {
    if (!bar) return;
    for (UIView *sub in bar.subviews) {
        if (sub.tag == kZLModGlassBackdropTag) continue;
        NSString *clsName = NSStringFromClass([sub class]);
        if ([clsName containsString:@"BarBackground"]) {
            sub.alpha = hiddenGlassMode ? 0.0 : 1.0;
            sub.hidden = hiddenGlassMode;
        }
    }
}

static void ZLModConfigureCapsuleItemPositioning(UITabBar *bar) {
    if (!bar || bar.bounds.size.width <= 0.0) return;
    NSUInteger count = MAX((NSUInteger)1, bar.items.count ?: 5);
    if (bar.itemPositioning == UITabBarItemPositioningCentered &&
        fabs(gLastConfiguredBarWidth - bar.bounds.size.width) <= 0.5 &&
        gLastConfiguredItemCount == count) {
        return;
    }
    gLastConfiguredBarWidth = bar.bounds.size.width;
    gLastConfiguredItemCount = count;

    CGFloat pillWidth = MAX(140.0, bar.bounds.size.width - 40.0);
    CGFloat concentricInset = 4.5;
    CGFloat lensWidth = round(MIN(MAX(pillWidth * 0.245, 76.0), 90.0));
    CGFloat targetItemW = 62.0;
    if (count > 1) {
        CGFloat span = pillWidth - 2.0 * (concentricInset + lensWidth * 0.5);
        CGFloat step = span / (CGFloat)(count - 1);
        targetItemW = floor(MAX(48.0, step - 2.0));
    }
    bar.itemPositioning = UITabBarItemPositioningCentered;
    bar.itemWidth = targetItemW;
    bar.itemSpacing = 2.0;
    [bar setNeedsLayout];
    [bar layoutIfNeeded];
}

static void ZLModExpandTabContentUnderflow(UIViewController *tabVC, UITabBar *bar) {
    if (![tabVC isKindOfClass:[UIViewController class]] || !tabVC.isViewLoaded || !bar) return;
    if ([tabVC isKindOfClass:[UITabBarController class]]) {
        for (UIViewController *child in ((UITabBarController *)tabVC).viewControllers) {
            child.extendedLayoutIncludesOpaqueBars = YES;
        }
    }
    CGRect fullBounds = tabVC.view.bounds;
    if (fullBounds.size.height <= 0.0) return;
    for (UIView *sub in tabVC.view.subviews) {
        if (sub == bar) continue;
        NSString *clsName = NSStringFromClass([sub class]);
        if ([clsName containsString:@"TransitionView"] || [clsName containsString:@"WrapperView"]) {
            if (fabs(sub.frame.size.width - fullBounds.size.width) < 2.0 &&
                sub.frame.size.height < fullBounds.size.height &&
                sub.frame.size.height > fullBounds.size.height - 120.0) {
                sub.frame = fullBounds;
            }
        }
    }
}

static BOOL gApplying = NO;

static void ZLModGlassSyncGeometryOnly(BOOL animated) {
    UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
    if (!bar) return;
    ZLModSetSystemBarBackgroundHidden(bar, YES);
    ZLModConfigureCapsuleItemPositioning(bar);
    UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
        ? (UIViewController *)gTabBarController
        : nil;
    if (tabVC) {
        ZLModExpandTabContentUnderflow(tabVC, bar);
    }
    UIView *existing = [bar viewWithTag:kZLModGlassBackdropTag];
    if ([existing isKindOfClass:[ZLModGlassBackdropView class]]) {
        [(ZLModGlassBackdropView *)existing syncWithTabBar:bar tabBarController:tabVC animated:animated];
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
            ZLModSetSystemBarBackgroundHidden(bar, NO);
            if (gSavedAppearanceValid) {
                bar.translucent = gSavedTranslucent;
                bar.clipsToBounds = gSavedClipsToBounds;
                bar.itemPositioning = gSavedItemPositioning;
                bar.itemWidth = gSavedItemWidth;
                bar.itemSpacing = gSavedItemSpacing;
                bar.backgroundImage = gSavedBackgroundImage;
                bar.shadowImage = gSavedShadowImage;
                bar.barTintColor = gSavedBarTintColor;
                bar.backgroundColor = gSavedBackgroundColor;
                if (gSavedStandard) {
                    bar.standardAppearance = gSavedStandard;
                }
                bar.scrollEdgeAppearance = gSavedScrollEdge;
            }
            Class procCls = NSClassFromString(@"ZTabbarProcessor");
            SEL sharedSel = sel_registerName("sharedInstance");
            SEL updateSel = sel_registerName("updateThemeTabbar");
            if (procCls && [procCls respondsToSelector:sharedSel]) {
                id proc = ((id (*)(id, SEL))objc_msgSend)(procCls, sharedSel);
                if (proc && [proc respondsToSelector:updateSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(proc, updateSel);
                }
            }
            if ([gTabBarController isKindOfClass:[UIViewController class]]) {
                [((UIViewController *)gTabBarController).view setNeedsLayout];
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
        gLastConfiguredBarWidth = 0.0;
        gLastConfiguredItemCount = 0;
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
            gSavedClipsToBounds = bar.clipsToBounds;
            gSavedItemPositioning = bar.itemPositioning;
            gSavedItemWidth = bar.itemWidth;
            gSavedItemSpacing = bar.itemSpacing;
            gSavedBackgroundImage = bar.backgroundImage;
            gSavedShadowImage = bar.shadowImage;
            gSavedBarTintColor = bar.barTintColor;
            gSavedBackgroundColor = bar.backgroundColor;
            gSavedStandard = [bar.standardAppearance copy];
            gSavedScrollEdge = [bar.scrollEdgeAppearance copy];
            gSavedAppearanceValid = YES;
            gStyledBar = bar;
        }

        UIImage *emptyImg = [[UIImage alloc] init];
        bar.translucent = YES;
        bar.clipsToBounds = NO;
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

        ZLModSetSystemBarBackgroundHidden(bar, YES);
        ZLModConfigureCapsuleItemPositioning(bar);

        UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
            ? (UIViewController *)gTabBarController
            : nil;
        if (tabVC) {
            ZLModExpandTabContentUnderflow(tabVC, bar);
        }

        ZLModGlassBackdropView *backdrop = (ZLModGlassBackdropView *)[bar viewWithTag:kZLModGlassBackdropTag];
        if (![backdrop isKindOfClass:[ZLModGlassBackdropView class]]) {
            [backdrop removeFromSuperview];
            backdrop = [[ZLModGlassBackdropView alloc] initWithFrame:bar.bounds];
            [bar insertSubview:backdrop atIndex:0];
        } else {
            [bar sendSubviewToBack:backdrop];
        }
        [backdrop syncWithTabBar:bar tabBarController:tabVC animated:NO];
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

    // Geometry-only sync in viewDidLayoutSubviews — NEVER mutate UITabBarAppearance here.
    SEL layoutSel = sel_registerName("viewDidLayoutSubviews");
    if (ZLModClassHasInstanceMethod(tabCls, layoutSel)) {
        IMP layoutOrig = class_getMethodImplementation(tabCls, layoutSel);
        if (ZLModReplaceMethod(tabCls, layoutSel, 0, "v", ^(id selfObj) {
            if (layoutOrig) ((ZLModV0)layoutOrig)(selfObj, layoutSel);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                ZLModGlassSyncGeometryOnly(NO);
            }
        })) {
            hooks++;
        }
    }

    SEL didSelectSel = sel_registerName("tabBar:didSelectItem:");
    if (ZLModClassHasInstanceMethod(tabCls, didSelectSel)) {
        IMP selectOrig = class_getMethodImplementation(tabCls, didSelectSel);
        if (ZLModReplaceMethod(tabCls, didSelectSel, 2, "v", ^(id selfObj, id tabBar, id item) {
            if (selectOrig) ((ZLModV2Obj)selectOrig)(selfObj, didSelectSel, tabBar, item);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    ZLModGlassSyncGeometryOnly(YES);
                });
            }
        })) {
            hooks++;
        }
    }

    SEL setIdxSel = sel_registerName("setSelectedIndex:");
    if (ZLModClassHasInstanceMethod(tabCls, setIdxSel)) {
        IMP setIdxOrig = class_getMethodImplementation(tabCls, setIdxSel);
        if (ZLModReplaceMethod(tabCls, setIdxSel, 1, "v", ^(id selfObj, NSUInteger idx) {
            if (setIdxOrig) ((ZLModV1UInt)setIdxOrig)(selfObj, setIdxSel, idx);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    ZLModGlassSyncGeometryOnly(YES);
                });
            }
        })) {
            hooks++;
        }
    }

    SEL changeIdxSel = sel_registerName("changeSelectedTabIndex:");
    if (ZLModClassHasInstanceMethod(tabCls, changeIdxSel)) {
        IMP changeIdxOrig = class_getMethodImplementation(tabCls, changeIdxSel);
        if (ZLModReplaceMethod(tabCls, changeIdxSel, 1, "v", ^(id selfObj, NSUInteger idx) {
            if (changeIdxOrig) ((ZLModV1UInt)changeIdxOrig)(selfObj, changeIdxSel, idx);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    ZLModGlassSyncGeometryOnly(YES);
                });
            }
        })) {
            hooks++;
        }
    }

    SEL skinSel = sel_registerName("skinDidChange");
    if (ZLModClassHasInstanceMethod(tabCls, skinSel)) {
        IMP skinOrig = class_getMethodImplementation(tabCls, skinSel);
        if (ZLModReplaceMethod(tabCls, skinSel, 0, "v", ^(id selfObj) {
            if (skinOrig) ((ZLModV0)skinOrig)(selfObj, skinSel);
            gTabBarController = selfObj;
            if (!gApplying && [[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
            }
        })) {
            hooks++;
        }
    }

    SEL reloadAppSel = sel_registerName("_reloadTabBarAppearanceWithNotification:");
    if (ZLModClassHasInstanceMethod(tabCls, reloadAppSel)) {
        IMP reloadOrig = class_getMethodImplementation(tabCls, reloadAppSel);
        if (ZLModReplaceMethod(tabCls, reloadAppSel, 1, "v", ^(id selfObj, id note) {
            if (reloadOrig) ((void (*)(id, SEL, id))reloadOrig)(selfObj, reloadAppSel, note);
            gTabBarController = selfObj;
            if (!gApplying && [[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
            }
        })) {
            hooks++;
        }
    }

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

    if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
        dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
    }

    ZLModSetModuleStatus(@"Glass",
                         (hooks > 0) ? ZLModModuleStatusHookInstalled : ZLModModuleStatusNotInstalled,
                         ZLModGlassMaterialDescription());
    ZLMOD_LOG(@"glass installed (hooks=%lu) — %@", (unsigned long)hooks, ZLModGlassMaterialDescription());
}
