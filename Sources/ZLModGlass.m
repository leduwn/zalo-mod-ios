// language: Objective-C, file: ZLModGlass.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// iOS 26-inspired Liquid Glass floating capsule tab bar with refractive multi-layer
// specular highlights, translucent underflow, and spring-animated active tab droplet lens.
//
// Zalo opts out of the native iOS 26 redesign (UIDesignRequiresCompatibility=YES) and sets
// an opaque legacy backgroundImage via ZTabbarProcessor -updateThemeTabbar. ZLMod clears the
// opaque bar backdrop, enables full content underflow behind UITabBar, mounts a non-interactive
// optical glass stadium capsule with a sliding selection pill, and restores Zalo's exact native
// appearance when switched off.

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
static UIImage *gSavedBackgroundImage = nil;
static UIImage *gSavedShadowImage = nil;
static UIColor *gSavedBarTintColor = nil;
static UIColor *gSavedBackgroundColor = nil;
static UITabBarAppearance *gSavedStandard = nil;
static UITabBarAppearance *gSavedScrollEdge = nil;

NSString *ZLModGlassMaterialDescription(void) {
    return @"iOS 26 Liquid Glass capsule + sliding lens";
}

@interface ZLModGlassBackdropView : UIView
@property (nonatomic, strong) UIView *shadowContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) CAGradientLayer *bodySheenGradient;
@property (nonatomic, strong) CAGradientLayer *specularRimGradient;
@property (nonatomic, strong) CAShapeLayer *specularRimMask;
@property (nonatomic, strong) UIView *selectionLensView;
@property (nonatomic, strong) CAGradientLayer *selectionLensGradient;
@property (nonatomic, assign) NSInteger currentSelectedIndex;
- (void)syncWithTabBar:(UITabBar *)tabBar tabBarController:(UIViewController *)tabVC animated:(BOOL)animated;
@end

@implementation ZLModGlassBackdropView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _currentSelectedIndex = NSNotFound;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.tag = kZLModGlassBackdropTag;

        // 1. Floating elevation & outer optical contour
        _shadowContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _shadowContainer.userInteractionEnabled = NO;
        _shadowContainer.backgroundColor = [UIColor clearColor];
        _shadowContainer.layer.shadowColor = [UIColor colorWithRed:0.04 green:0.10 blue:0.22 alpha:1.0].CGColor;
        _shadowContainer.layer.shadowRadius = 20.0f;
        _shadowContainer.layer.shadowOffset = CGSizeMake(0.0, 8.0);
        [self addSubview:_shadowContainer];

        // 2. Ultra-thin frosted refraction core
        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.userInteractionEnabled = NO;
        _blurView.clipsToBounds = YES;
        if (@available(iOS 13.0, *)) {
            _blurView.layer.cornerCurve = kCACornerCurveCircular;
        }
        _blurView.layer.borderWidth = 0.6f;
        [_shadowContainer addSubview:_blurView];

        // 3. Refractive icy-glass body sheen (visible even over pure white backgrounds)
        _bodySheenGradient = [CAGradientLayer layer];
        _bodySheenGradient.startPoint = CGPointMake(0.5, 0.0);
        _bodySheenGradient.endPoint = CGPointMake(0.5, 1.0);
        _bodySheenGradient.locations = @[@0.0, @0.32, @0.72, @1.0];
        [_blurView.contentView.layer addSublayer:_bodySheenGradient];

        // 4. Sliding Liquid Selection Droplet Pill behind the active tab item
        _selectionLensView = [[UIView alloc] initWithFrame:CGRectZero];
        _selectionLensView.userInteractionEnabled = NO;
        if (@available(iOS 13.0, *)) {
            _selectionLensView.layer.cornerCurve = kCACornerCurveCircular;
        }
        _selectionLensView.layer.borderWidth = 1.0f;
        _selectionLensView.layer.shadowOffset = CGSizeMake(0.0, 2.0);
        _selectionLensView.layer.shadowRadius = 8.0f;

        _selectionLensGradient = [CAGradientLayer layer];
        _selectionLensGradient.startPoint = CGPointMake(0.2, 0.0);
        _selectionLensGradient.endPoint = CGPointMake(0.8, 1.0);
        [_selectionLensView.layer insertSublayer:_selectionLensGradient atIndex:0];
        [_blurView.contentView addSubview:_selectionLensView];

        // 5. Diagonal 3D specular rim catchlight (iOS 26 Liquid Glass signature)
        _specularRimGradient = [CAGradientLayer layer];
        _specularRimGradient.startPoint = CGPointMake(0.0, 0.0);
        _specularRimGradient.endPoint = CGPointMake(1.0, 1.0);
        _specularRimGradient.locations = @[@0.0, @0.28, @0.55, @0.82, @1.0];

        _specularRimMask = [CAShapeLayer layer];
        _specularRimMask.fillColor = [UIColor clearColor].CGColor;
        _specularRimMask.strokeColor = [UIColor whiteColor].CGColor;
        _specularRimMask.lineWidth = 1.35f;
        _specularRimGradient.mask = _specularRimMask;
        [_blurView.contentView.layer addSublayer:_specularRimGradient];

        [self updateDynamicPalette];
    }
    return self;
}

- (void)updateDynamicPalette {
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    if (isDark) {
        _shadowContainer.layer.shadowOpacity = 0.44f;
        _blurView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
        _bodySheenGradient.colors = @[
            (id)[UIColor colorWithRed:0.88 green:0.93 blue:1.00 alpha:0.16].CGColor,
            (id)[UIColor colorWithRed:0.12 green:0.15 blue:0.22 alpha:0.34].CGColor,
            (id)[UIColor colorWithRed:0.10 green:0.13 blue:0.20 alpha:0.38].CGColor,
            (id)[UIColor colorWithRed:0.45 green:0.68 blue:1.00 alpha:0.16].CGColor,
        ];
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.58].CGColor,
            (id)[UIColor colorWithRed:0.65 green:0.82 blue:1.0 alpha:0.18].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
            (id)[UIColor colorWithRed:0.55 green:0.78 blue:1.0 alpha:0.22].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.46].CGColor,
        ];
        _selectionLensView.layer.borderColor = [UIColor colorWithRed:0.55 green:0.78 blue:1.0 alpha:0.38].CGColor;
        _selectionLensView.layer.shadowColor = [UIColor colorWithRed:0.0 green:0.45 blue:1.0 alpha:1.0].CGColor;
        _selectionLensView.layer.shadowOpacity = 0.25f;
        _selectionLensGradient.colors = @[
            (id)[UIColor colorWithRed:0.38 green:0.66 blue:1.00 alpha:0.28].CGColor,
            (id)[UIColor colorWithRed:0.18 green:0.44 blue:0.95 alpha:0.20].CGColor,
        ];
    } else {
        _shadowContainer.layer.shadowOpacity = 0.16f;
        // Subtle cool-slate optical contour ensures crisp glass definition even on white screens
        _blurView.layer.borderColor = [UIColor colorWithRed:0.08 green:0.18 blue:0.36 alpha:0.13].CGColor;
        _bodySheenGradient.colors = @[
            (id)[UIColor colorWithRed:1.00 green:1.00 blue:1.00 alpha:0.74].CGColor,
            (id)[UIColor colorWithRed:0.91 green:0.95 blue:1.00 alpha:0.48].CGColor,
            (id)[UIColor colorWithRed:0.87 green:0.93 blue:0.99 alpha:0.44].CGColor,
            (id)[UIColor colorWithRed:0.97 green:0.99 blue:1.00 alpha:0.76].CGColor,
        ];
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.98].CGColor,
            (id)[UIColor colorWithRed:0.82 green:0.91 blue:1.0 alpha:0.45].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.20].CGColor,
            (id)[UIColor colorWithRed:0.78 green:0.89 blue:1.0 alpha:0.50].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.92].CGColor,
        ];
        _selectionLensView.layer.borderColor = [UIColor colorWithRed:0.0 green:0.44 blue:1.0 alpha:0.18].CGColor;
        _selectionLensView.layer.shadowColor = [UIColor colorWithRed:0.0 green:0.41 blue:1.0 alpha:1.0].CGColor;
        _selectionLensView.layer.shadowOpacity = 0.13f;
        _selectionLensGradient.colors = @[
            (id)[UIColor colorWithRed:1.00 green:1.00 blue:1.00 alpha:0.88].CGColor,
            (id)[UIColor colorWithRed:0.82 green:0.91 blue:1.00 alpha:0.72].CGColor,
        ];
    }

    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateDynamicPalette];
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

    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = tabBar.safeAreaInsets;
    }

    // Center the 58pt stadium capsule vertically around UIKit's UITabBarButton band (y = 1..49, centerY ~ 25pt)
    // while floating high above the Home Indicator.
    CGFloat horizInset = 16.0;
    CGFloat pillHeight = (safe.bottom > 8.0) ? 58.0 : 52.0;
    CGFloat pillTop = (safe.bottom > 8.0) ? -4.0 : -2.0;
    CGFloat pillWidth = MAX(120.0, bounds.size.width - horizInset * 2.0);
    CGRect pillFrame = CGRectMake(horizInset, pillTop, pillWidth, pillHeight);
    CGFloat radius = pillHeight * 0.5;

    if (!CGRectEqualToRect(_shadowContainer.frame, pillFrame)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _shadowContainer.frame = pillFrame;
        _blurView.frame = _shadowContainer.bounds;
        _blurView.layer.cornerRadius = radius;
        _shadowContainer.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_shadowContainer.bounds
                                                                       cornerRadius:radius].CGPath;

        _bodySheenGradient.frame = _blurView.bounds;
        _specularRimGradient.frame = _blurView.bounds;
        CGRect rimRect = CGRectInset(_blurView.bounds, 0.7, 0.7);
        _specularRimMask.frame = _blurView.bounds;
        _specularRimMask.path = [UIBezierPath bezierPathWithRoundedRect:rimRect
                                                           cornerRadius:MAX(0.0, radius - 0.7)].CGPath;
        [CATransaction commit];
    }

    NSArray<UIView *> *buttons = [self orderedTabButtonsInTabBar:tabBar];
    if (buttons.count == 0) {
        _selectionLensView.hidden = YES;
        return;
    }
    _selectionLensView.hidden = NO;

    NSUInteger selIdx = [self resolvedSelectedIndexForTabBar:tabBar tabBarController:tabVC buttonCount:buttons.count];
    UIView *activeBtn = buttons[selIdx];
    CGRect btnInPill = [tabBar convertRect:activeBtn.frame toView:_blurView.contentView];

    CGFloat lensMarginY = 5.0;
    CGFloat lensHeight = pillHeight - lensMarginY * 2.0;
    CGFloat lensWidth = MIN(MAX(56.0, btnInPill.size.width - 6.0), 86.0);
    CGFloat lensX = CGRectGetMidX(btnInPill) - lensWidth * 0.5;
    // Clamp cleanly inside capsule ends
    lensX = MAX(5.0, MIN(lensX, pillWidth - lensWidth - 5.0));
    CGRect targetLensFrame = CGRectMake(lensX, lensMarginY, lensWidth, lensHeight);
    CGFloat lensRadius = lensHeight * 0.5;

    BOOL shouldAnimate = animated && (_currentSelectedIndex != NSNotFound) &&
                         (_selectionLensView.frame.size.width > 0.0);
    _currentSelectedIndex = (NSInteger)selIdx;

    if (CGRectEqualToRect(_selectionLensView.frame, targetLensFrame)) {
        return;
    }

    void (^applyLensGeometry)(void) = ^{
        self->_selectionLensView.frame = targetLensFrame;
        self->_selectionLensView.layer.cornerRadius = lensRadius;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self->_selectionLensGradient.frame = self->_selectionLensView.bounds;
        self->_selectionLensGradient.cornerRadius = lensRadius;
        [CATransaction commit];
    };

    if (shouldAnimate) {
        [UIView animateWithDuration:0.38
                              delay:0.0
             usingSpringWithDamping:0.75
              initialSpringVelocity:0.55
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            applyLensGeometry();
            self->_selectionLensView.transform = CGAffineTransformMakeScale(1.04, 1.03);
        } completion:^(__unused BOOL finished) {
            [UIView animateWithDuration:0.18 animations:^{
                self->_selectionLensView.transform = CGAffineTransformIdentity;
            }];
        }];
    } else {
        _selectionLensView.transform = CGAffineTransformIdentity;
        applyLensGeometry();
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

    // Animate the Liquid Glass selection droplet smoothly whenever the user switches tabs.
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
