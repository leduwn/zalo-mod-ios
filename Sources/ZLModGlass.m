// language: Objective-C, file: ZLModGlass.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.x, arm64)
// Dual-Engine Apple Liquid Glass Tab Bar:
//   - iOS 26+: Unlocks UIKit's genuine _UITabBarPlatterView + _UILiquidLensView crystal-clear
//     water-droplet refraction & chromatic dispersion (same engine as Build 15), with fixes for:
//       1. Zero top gap on Tab "Cá nhân" (ZSTabMeViewController): strips UIRectEdgeTop and cancels
//          duplicate top safe-area inset when view.frame.origin.y is already below UINavigationBar.
//       2. Zero bottom footer slab across all 5 tabs: cancels bottom safe-area inset on ZInstant
//          containers and sets contentInset.bottom = 96pt.
//       3. Zero white foggy scroll-pocket mist behind the Tab Bar: sets iOS 26 UIScrollView
//          bottomEdgeEffect.hidden = YES and clears UITableView sectionIndexBackgroundColor.
//       4. UXNavigationBar guard: sets UIBarButtonItem.hidesSharedBackground = YES on Zalo headers.
//   - iOS < 26 (iOS 15–18 / compatibility-locked hosts): Uses our floating crystal-clear stadium
//     capsule (ZLModGlassBackdropView + concentric ZLModGlassTabItemViews + spring water-droplet).

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

typedef void (*ZLModV1Bool)(id, SEL, BOOL);
typedef void (*ZLModV0)(id, SEL);
typedef void (*ZLModV1Int)(id, SEL, NSInteger);
typedef void (*ZLModV1UInt)(id, SEL, NSUInteger);
typedef void (*ZLModV2Obj)(id, SEL, id, id);
typedef void (*ZLModV2ObjInt)(id, SEL, id, NSInteger);
typedef void (*ZLModV3ObjObjBool)(id, SEL, id, id, BOOL);
typedef void (*ZLModV3ObjObjInt)(id, SEL, id, id, int);
typedef void (*ZLModV4ObjObjObjUInt)(id, SEL, id, id, id, NSUInteger);
typedef BOOL (*ZLModPointInsideFn)(id, SEL, CGPoint, UIEvent *);

static const NSInteger kZLModGlassBackdropTag = 0x5A4C474C; // 'ZLGL'
static const void *kZLModSavedEdgesAssocKey        = &kZLModSavedEdgesAssocKey;
static const void *kZLModSavedOpaqueAssocKey       = &kZLModSavedOpaqueAssocKey;
static const void *kZLModSavedSafeAddAssocKey      = &kZLModSavedSafeAddAssocKey;
static const void *kZLModSavedInsetAssocKey        = &kZLModSavedInsetAssocKey;
static const void *kZLModSavedEdgeHiddenAssocKey   = &kZLModSavedEdgeHiddenAssocKey;
static const void *kZLModSavedOrigImageKey         = &kZLModSavedOrigImageKey;
static const void *kZLModSavedOrigSelImageKey      = &kZLModSavedOrigSelImageKey;
static const void *kZLModSavedRealBadgeValueKey    = &kZLModSavedRealBadgeValueKey;
static const void *kZLModSavedRealBadgeHasValKey   = &kZLModSavedRealBadgeHasValKey;
static const void *kZLModSavedRealBadgeTypeKey     = &kZLModSavedRealBadgeTypeKey;

static __weak id gTabBarController = nil;
static __weak UITabBar *gStyledBar = nil;

static BOOL gSavedAppearanceValid = NO;
static BOOL gSavedTranslucent = NO;
static BOOL gSavedClipsToBounds = NO;
static UITabBarItemPositioning gSavedItemPositioning = UITabBarItemPositioningAutomatic;
static UIColor *gSavedTintColor = nil;
static UIColor *gSavedUnselectedTintColor = nil;
static UIImage *gSavedBackgroundImage = nil;
static UIImage *gSavedShadowImage = nil;
static UIColor *gSavedBarTintColor = nil;
static UIColor *gSavedBackgroundColor = nil;
static UITabBarAppearance *gSavedStandard = nil;
static UITabBarAppearance *gSavedScrollEdge = nil;

static BOOL ZLModBarSupportsGenuineAppleLiquidGlass(void) {
    if (!NSClassFromString(@"UIGlassEffect")) return NO;
    if (!NSClassFromString(@"_UITabBarPlatterView") &&
        !NSClassFromString(@"_UILiquidLensView")) {
        return NO;
    }
    id compat = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UIDesignRequiresCompatibility"];
    if ([compat respondsToSelector:@selector(boolValue)] && [compat boolValue]) {
        return NO;
    }
    return YES;
}

static BOOL ZLModIsGlassEnabled(void) {
    return [[ZLModPreferences shared] boolForKey:kZLModGlassTabBar];
}

static BOOL ZLModIsGenuineAppleGlassActive(void) {
    return ZLModIsGlassEnabled() && ZLModBarSupportsGenuineAppleLiquidGlass();
}

static UIColor *ZLModResolvedActiveTintColor(UITraitCollection *traits) {
    NSString *customHex = [[ZLModThemeManager shared] customTintHex];
    if (customHex.length == 7 && [customHex hasPrefix:@"#"]) {
        unsigned int rgb = 0;
        NSScanner *sc = [NSScanner scannerWithString:[customHex substringFromIndex:1]];
        if ([sc scanHexInt:&rgb]) {
            return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                                   green:((rgb >> 8) & 0xFF) / 255.0
                                    blue:(rgb & 0xFF) / 255.0
                                   alpha:1.0];
        }
    }
    BOOL isDark = (traits && traits.userInterfaceStyle == UIUserInterfaceStyleDark);
    return isDark
        ? [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0]
        : [UIColor colorWithRed:0.0 green:0.408 blue:1.0 alpha:1.0];
}

NSString *ZLModGlassMaterialDescription(void) {
    if (ZLModBarSupportsGenuineAppleLiquidGlass()) {
        return @"Liquid Glass gốc của Apple (iOS 26+)";
    }
    return @"Thanh viên nang kính nổi (iOS 15–18)";
}

#pragma mark - Navigation Bar Guard (Keeps Zalo's Blue UXNavigationBar Headers Pristine on iOS 26+)

static void ZLModSuppressSharedGlassOnBarItem(UIBarButtonItem *item) {
    if (!item) return;
    SEL getSel = sel_registerName("hidesSharedBackground");
    SEL setSel = sel_registerName("setHidesSharedBackground:");
    if ([item respondsToSelector:setSel] && [item respondsToSelector:getSel]) {
        @try {
            BOOL cur = ((BOOL (*)(id, SEL))objc_msgSend)(item, getSel);
            if (!cur) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(item, setSel, YES);
            }
        } @catch (__unused NSException *e) {}
    }
}

static void ZLModGuardNavigationBarItems(UINavigationBar *navBar) {
    if (![navBar isKindOfClass:[UINavigationBar class]]) return;
    for (UINavigationItem *navItem in navBar.items) {
        for (UIBarButtonItem *b in navItem.leftBarButtonItems) {
            ZLModSuppressSharedGlassOnBarItem(b);
        }
        for (UIBarButtonItem *b in navItem.rightBarButtonItems) {
            ZLModSuppressSharedGlassOnBarItem(b);
        }
        ZLModSuppressSharedGlassOnBarItem(navItem.backBarButtonItem);
    }
}

static void ZLModSyncOpaqueNavigationBarAppearanceIfNeeded(UINavigationBar *navBar) {
    if (![navBar isKindOfClass:[UINavigationBar class]]) return;
    ZLModGuardNavigationBarItems(navBar);
    if (navBar.isTranslucent) return;

    UIImage *bgImg = [navBar backgroundImageForBarMetrics:UIBarMetricsDefault];
    UIColor *barTint = navBar.barTintColor;
    if (!bgImg && !barTint) return;

    UINavigationBarAppearance *std = navBar.standardAppearance;
    if (std && (std.backgroundImage != nil || std.backgroundColor != nil)) {
        return;
    }

    UINavigationBarAppearance *opaqueApp = [[UINavigationBarAppearance alloc] init];
    [opaqueApp configureWithOpaqueBackground];
    if (bgImg) opaqueApp.backgroundImage = bgImg;
    if (barTint) opaqueApp.backgroundColor = barTint;
    opaqueApp.shadowColor = [UIColor clearColor];
    if (navBar.titleTextAttributes.count > 0) {
        opaqueApp.titleTextAttributes = navBar.titleTextAttributes;
    }
    navBar.standardAppearance = opaqueApp;
    if (@available(iOS 15.0, *)) {
        navBar.scrollEdgeAppearance = opaqueApp;
        navBar.compactAppearance = opaqueApp;
    }
}

#pragma mark - Fallback Capsule Engine for iOS < 26 (ZLModGlassTabItemView + ZLModGlassBackdropView)

@interface ZLModGlassTabItemView : UIView
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIImage *normalIcon;
@property (nonatomic, strong) UIImage *selectedIcon;
- (void)applySelected:(BOOL)selected
          activeColor:(UIColor *)activeColor
        inactiveColor:(UIColor *)inactiveColor;
- (void)applyBadgeText:(NSString *)badgeText showDot:(BOOL)showDot;
- (void)playSelectionBounce;
@end

@implementation ZLModGlassTabItemView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_iconView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.adjustsFontSizeToFitWidth = YES;
        _titleLabel.minimumScaleFactor = 0.82;
        [self addSubview:_titleLabel];

        _badgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _badgeLabel.backgroundColor = [UIColor systemRedColor];
        _badgeLabel.textColor = [UIColor whiteColor];
        _badgeLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightBold];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.clipsToBounds = YES;
        _badgeLabel.hidden = YES;
        [self addSubview:_badgeLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat iconSize = 23.0;
    _iconView.frame = CGRectMake(round((w - iconSize) * 0.5), 6.5, iconSize, iconSize);
    _titleLabel.frame = CGRectMake(2.0, 32.5, MAX(0.0, w - 4.0), 14.5);

    if (!_badgeLabel.hidden) {
        if (_badgeLabel.text.length == 0) {
            CGFloat dot = 8.5;
            _badgeLabel.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) - 2.0,
                                           CGRectGetMinY(_iconView.frame) - 1.5,
                                           dot, dot);
            _badgeLabel.layer.cornerRadius = dot * 0.5;
        } else {
            CGSize fit = [_badgeLabel sizeThatFits:CGSizeMake(44.0, 16.0)];
            CGFloat bh = 16.0;
            CGFloat bw = MAX(bh, ceil(fit.width) + 9.0);
            _badgeLabel.frame = CGRectMake(MIN(w - bw - 2.0, CGRectGetMaxX(_iconView.frame) - 6.0),
                                           MAX(2.0, CGRectGetMinY(_iconView.frame) - 4.0),
                                           bw, bh);
            _badgeLabel.layer.cornerRadius = bh * 0.5;
        }
    }
}

- (void)applySelected:(BOOL)selected
          activeColor:(UIColor *)activeColor
        inactiveColor:(UIColor *)inactiveColor {
    UIImage *img = selected ? (self.selectedIcon ?: self.normalIcon) : (self.normalIcon ?: self.selectedIcon);
    _iconView.image = img;
    _iconView.tintColor = selected ? activeColor : inactiveColor;
    _titleLabel.textColor = selected ? activeColor : inactiveColor;
    _titleLabel.font = [UIFont systemFontOfSize:10.5
                                         weight:(selected ? UIFontWeightSemibold : UIFontWeightMedium)];
}

- (void)applyBadgeText:(NSString *)badgeText showDot:(BOOL)showDot {
    if (badgeText.length > 0) {
        _badgeLabel.text = badgeText;
        _badgeLabel.hidden = NO;
    } else if (showDot) {
        _badgeLabel.text = @"";
        _badgeLabel.hidden = NO;
    } else {
        _badgeLabel.text = @"";
        _badgeLabel.hidden = YES;
    }
    [self setNeedsLayout];
}

- (void)playSelectionBounce {
    CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    pop.values = @[@1.0, @1.16, @0.96, @1.02, @1.0];
    pop.keyTimes = @[@0.0, @0.32, @0.65, @0.85, @1.0];
    pop.duration = 0.34;
    pop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [_iconView.layer addAnimation:pop forKey:@"zlmod.icon.pop"];
}

@end

@interface ZLModGlassBackdropView : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *shadowContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *surfaceTintView;
@property (nonatomic, strong) CAGradientLayer *specularRimGradient;
@property (nonatomic, strong) CAShapeLayer *specularRimMask;
@property (nonatomic, strong) UIView *selectionLensView;
@property (nonatomic, strong) UIView *itemsContainerView;
@property (nonatomic, strong) NSMutableArray<ZLModGlassTabItemView *> *itemViews;
@property (nonatomic, strong) UISelectionFeedbackGenerator *feedbackGen;
@property (nonatomic, weak) UITabBar *boundTabBar;
@property (nonatomic, weak) UIViewController *boundTabVC;
@property (nonatomic, assign) BOOL usesNativeUIGlassEffect;
@property (nonatomic, assign) BOOL isInteracting;
@property (nonatomic, assign) NSInteger interactiveIndex;
@property (nonatomic, assign) CGFloat lastTouchX;
@property (nonatomic, assign) CFTimeInterval lastTouchTimestamp;
@property (nonatomic, assign) NSInteger currentSelectedIndex;
@property (nonatomic, assign) NSInteger appliedStyleMode;
@property (nonatomic, readonly) CGRect capsuleFrame;
- (void)syncWithTabBar:(UITabBar *)tabBar tabBarController:(UIViewController *)tabVC animated:(BOOL)animated;
@end

@implementation ZLModGlassBackdropView

+ (UIVisualEffect *)createPreferredGlassOrBlurEffect:(BOOL *)outIsNativeGlass {
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (glassCls) {
        id glass = nil;
        SEL styleSel = sel_registerName("effectWithStyle:");
        if ([glassCls respondsToSelector:styleSel]) {
            @try {
                // UIGlassEffectStyleClear = 1: crystal-clear transparent glass
                glass = ((id (*)(id, SEL, NSInteger))objc_msgSend)(glassCls, styleSel, 1);
            } @catch (__unused NSException *e) {
                glass = nil;
            }
        }
        if (!glass) {
            @try { glass = [[glassCls alloc] init]; } @catch (__unused NSException *e) { glass = nil; }
        }
        if ([glass isKindOfClass:[UIVisualEffect class]]) {
            SEL setInterSel = sel_registerName("setInteractive:");
            if ([glass respondsToSelector:setInterSel]) {
                @try { ((void (*)(id, SEL, BOOL))objc_msgSend)(glass, setInterSel, YES); } @catch (__unused NSException *e) {}
            }
            if (outIsNativeGlass) *outIsNativeGlass = YES;
            return (UIVisualEffect *)glass;
        }
    }
    if (outIsNativeGlass) *outIsNativeGlass = NO;
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _currentSelectedIndex = NSNotFound;
        _interactiveIndex = NSNotFound;
        _appliedStyleMode = -1;
        _itemViews = [NSMutableArray array];

        self.userInteractionEnabled = YES;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.tag = kZLModGlassBackdropTag;

        _shadowContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _shadowContainer.userInteractionEnabled = YES;
        _shadowContainer.backgroundColor = [UIColor clearColor];
        _shadowContainer.layer.shadowColor = [UIColor blackColor].CGColor;
        _shadowContainer.layer.shadowRadius = 16.0f;
        _shadowContainer.layer.shadowOffset = CGSizeMake(0.0, 5.0);
        [self addSubview:_shadowContainer];

        BOOL nativeGlass = NO;
        UIVisualEffect *effect = [[self class] createPreferredGlassOrBlurEffect:&nativeGlass];
        _usesNativeUIGlassEffect = nativeGlass;

        _blurView = [[UIVisualEffectView alloc] initWithEffect:effect];
        _blurView.userInteractionEnabled = YES;
        _blurView.clipsToBounds = YES;
        if (@available(iOS 13.0, *)) {
            _blurView.layer.cornerCurve = kCACornerCurveCircular;
        }
        Class cornerCfgCls = NSClassFromString(@"UICornerConfiguration");
        SEL capCfgSel = sel_registerName("capsuleConfiguration");
        SEL setCornerCfgSel = sel_registerName("setCornerConfiguration:");
        if (cornerCfgCls && [cornerCfgCls respondsToSelector:capCfgSel] && [_blurView respondsToSelector:setCornerCfgSel]) {
            @try {
                id capCfg = ((id (*)(id, SEL))objc_msgSend)(cornerCfgCls, capCfgSel);
                if (capCfg) ((void (*)(id, SEL, id))objc_msgSend)(_blurView, setCornerCfgSel, capCfg);
            } @catch (__unused NSException *e) {}
        }
        [_shadowContainer addSubview:_blurView];

        _surfaceTintView = [[UIView alloc] initWithFrame:CGRectZero];
        _surfaceTintView.userInteractionEnabled = NO;
        _surfaceTintView.backgroundColor = [UIColor clearColor];
        _surfaceTintView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_blurView.contentView addSubview:_surfaceTintView];

        _selectionLensView = [[UIView alloc] initWithFrame:CGRectZero];
        _selectionLensView.userInteractionEnabled = NO;
        if (@available(iOS 13.0, *)) {
            _selectionLensView.layer.cornerCurve = kCACornerCurveCircular;
        }
        [_blurView.contentView addSubview:_selectionLensView];

        _itemsContainerView = [[UIView alloc] initWithFrame:CGRectZero];
        _itemsContainerView.userInteractionEnabled = NO;
        _itemsContainerView.backgroundColor = [UIColor clearColor];
        [_blurView.contentView addSubview:_itemsContainerView];

        _specularRimGradient = [CAGradientLayer layer];
        _specularRimGradient.startPoint = CGPointMake(0.25, 0.0);
        _specularRimGradient.endPoint = CGPointMake(0.75, 1.0);
        _specularRimGradient.locations = @[@0.0, @0.5, @1.0];

        _specularRimMask = [CAShapeLayer layer];
        _specularRimMask.fillColor = [UIColor clearColor].CGColor;
        _specularRimMask.strokeColor = [UIColor whiteColor].CGColor;
        _specularRimMask.lineWidth = 0.9f;
        _specularRimGradient.mask = _specularRimMask;
        [_blurView.contentView.layer addSublayer:_specularRimGradient];

        UILongPressGestureRecognizer *touchGesture =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLiquidTouch:)];
        touchGesture.minimumPressDuration = 0.0;
        touchGesture.allowableMovement = 10000.0;
        touchGesture.cancelsTouchesInView = YES;
        touchGesture.delegate = self;
        [_shadowContainer addGestureRecognizer:touchGesture];

        _feedbackGen = [[UISelectionFeedbackGenerator alloc] init];
        [self updateDynamicPaletteForce:YES];
    }
    return self;
}

- (CGRect)capsuleFrame {
    return _shadowContainer.frame;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(__unused UIEvent *)event {
    return CGRectContainsPoint(_shadowContainer.frame, point);
}

- (UIColor *)inactiveTabColorForDark:(BOOL)isDark {
    return isDark
        ? [UIColor colorWithWhite:0.95 alpha:0.92]
        : [UIColor colorWithWhite:0.10 alpha:0.88];
}

- (void)applyLensAppearanceInteractive:(BOOL)interactive isDark:(BOOL)isDark {
    if (interactive) {
        _selectionLensView.backgroundColor = isDark
            ? [UIColor colorWithWhite:1.0 alpha:0.15]
            : [UIColor colorWithWhite:1.0 alpha:0.20];
        _selectionLensView.layer.borderWidth = 1.0f;
        _selectionLensView.layer.borderColor = (isDark
            ? [UIColor colorWithWhite:1.0 alpha:0.42]
            : [UIColor colorWithWhite:1.0 alpha:0.88]).CGColor;
    } else {
        _selectionLensView.backgroundColor = isDark
            ? [UIColor colorWithWhite:1.0 alpha:0.12]
            : [UIColor colorWithWhite:0.0 alpha:0.055];
        _selectionLensView.layer.borderWidth = 0.6f;
        _selectionLensView.layer.borderColor = (isDark
            ? [UIColor colorWithWhite:1.0 alpha:0.22]
            : [UIColor colorWithWhite:1.0 alpha:0.55]).CGColor;
    }
}

- (void)updateDynamicPaletteForce:(BOOL)force {
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    NSInteger mode = isDark ? 1 : 0;
    if (!force && _appliedStyleMode == mode) return;
    _appliedStyleMode = mode;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    _surfaceTintView.backgroundColor = [UIColor clearColor];
    if (_usesNativeUIGlassEffect) {
        _shadowContainer.layer.shadowOpacity = isDark ? 0.30f : 0.09f;
        _blurView.layer.borderWidth = 0.0f;
        _specularRimGradient.hidden = YES;
    } else if (isDark) {
        _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        _shadowContainer.layer.shadowOpacity = 0.34f;
        _blurView.layer.borderWidth = 0.5f;
        _blurView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        _specularRimGradient.hidden = NO;
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.32].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.22].CGColor,
        ];
    } else {
        _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
        _shadowContainer.layer.shadowOpacity = 0.10f;
        _blurView.layer.borderWidth = 0.5f;
        _blurView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.58].CGColor;
        _specularRimGradient.hidden = NO;
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.88].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.22].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.70].CGColor,
        ];
    }

    [self applyLensAppearanceInteractive:_isInteracting isDark:isDark];
    [CATransaction commit];

    [self refreshItemSelectionColorsForIndex:(_isInteracting && _interactiveIndex != NSNotFound)
                                             ? (NSUInteger)_interactiveIndex
                                             : (NSUInteger)MAX((NSInteger)0, _currentSelectedIndex)];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
            [self updateDynamicPaletteForce:YES];
        }
    }
}

- (void)refreshItemSelectionColorsForIndex:(NSUInteger)activeIdx {
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UIColor *activeColor = ZLModResolvedActiveTintColor(self.traitCollection);
    UIColor *inactiveColor = [self inactiveTabColorForDark:isDark];
    for (NSUInteger i = 0; i < _itemViews.count; i++) {
        [_itemViews[i] applySelected:(i == activeIdx) activeColor:activeColor inactiveColor:inactiveColor];
    }
}

- (CGRect)concentricLensFrameForSlotIndex:(NSUInteger)idx count:(NSUInteger)count {
    CGFloat pillW = _blurView.bounds.size.width;
    CGFloat pillH = _blurView.bounds.size.height;
    CGFloat inset = 4.0;
    CGFloat innerW = MAX(60.0, pillW - inset * 2.0);
    CGFloat slotW = innerW / (CGFloat)MAX((NSUInteger)1, count);
    CGFloat lensH = MAX(32.0, pillH - inset * 2.0);
    return CGRectMake(inset + (CGFloat)idx * slotW, inset, slotW, lensH);
}

- (NSUInteger)slotIndexForPointX:(CGFloat)x count:(NSUInteger)count {
    if (count <= 1) return 0;
    CGFloat inset = 4.0;
    CGFloat innerW = MAX(60.0, _blurView.bounds.size.width - inset * 2.0);
    CGFloat slotW = innerW / (CGFloat)count;
    NSInteger raw = (NSInteger)floor((x - inset) / slotW);
    if (raw < 0) return 0;
    if ((NSUInteger)raw >= count) return count - 1;
    return (NSUInteger)raw;
}

- (void)handleLiquidTouch:(UILongPressGestureRecognizer *)gr {
    NSUInteger count = _itemViews.count;
    if (count == 0) return;

    CGPoint pt = [gr locationInView:_blurView.contentView];
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    CGFloat inset = 4.0;
    CGFloat pillW = _blurView.bounds.size.width;
    CGFloat pillH = _blurView.bounds.size.height;
    CGFloat slotW = MAX(60.0, pillW - inset * 2.0) / (CGFloat)count;
    CGFloat lensH = MAX(32.0, pillH - inset * 2.0);

    if (gr.state == UIGestureRecognizerStateBegan) {
        _isInteracting = YES;
        [_feedbackGen prepare];
        NSUInteger idx = [self slotIndexForPointX:pt.x count:count];
        _interactiveIndex = (NSInteger)idx;
        _lastTouchX = pt.x;
        _lastTouchTimestamp = CACurrentMediaTime();

        if ((NSInteger)idx != _currentSelectedIndex) {
            [_feedbackGen selectionChanged];
        }
        [self refreshItemSelectionColorsForIndex:idx];
        [_blurView.contentView insertSubview:_selectionLensView aboveSubview:_itemsContainerView];

        CGRect targetFrame = [self concentricLensFrameForSlotIndex:idx count:count];
        [UIView animateWithDuration:0.26
                              delay:0.0
             usingSpringWithDamping:0.74
              initialSpringVelocity:0.5
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_shadowContainer.transform = CGAffineTransformMakeScale(1.014, 1.014);
            self->_selectionLensView.transform = CGAffineTransformIdentity;
            self->_selectionLensView.frame = targetFrame;
            self->_selectionLensView.layer.cornerRadius = lensH * 0.5;
            self->_selectionLensView.transform = CGAffineTransformMakeScale(1.07, 1.06);
            [self applyLensAppearanceInteractive:YES isDark:isDark];
        } completion:nil];
        return;
    }

    if (gr.state == UIGestureRecognizerStateChanged) {
        CFTimeInterval now = CACurrentMediaTime();
        CGFloat dt = MAX(0.008, (CGFloat)(now - _lastTouchTimestamp));
        CGFloat vx = fabs(pt.x - _lastTouchX) / dt;
        _lastTouchX = pt.x;
        _lastTouchTimestamp = now;

        NSUInteger idx = [self slotIndexForPointX:pt.x count:count];
        if ((NSInteger)idx != _interactiveIndex) {
            _interactiveIndex = (NSInteger)idx;
            [_feedbackGen selectionChanged];
            [_feedbackGen prepare];
            [self refreshItemSelectionColorsForIndex:idx];
        }

        CGFloat minX = inset;
        CGFloat maxX = MAX(minX, pillW - inset - slotW);
        CGFloat clampedX = MIN(MAX(pt.x - slotW * 0.5, minX), maxX);
        CGFloat stretchX = 1.07 + MIN(0.07, vx / 2600.0);
        CGFloat squashY = 1.06 - MIN(0.04, vx / 3600.0);

        [UIView animateWithDuration:0.12
                              delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_selectionLensView.transform = CGAffineTransformIdentity;
            self->_selectionLensView.frame = CGRectMake(clampedX, inset, slotW, lensH);
            self->_selectionLensView.layer.cornerRadius = lensH * 0.5;
            self->_selectionLensView.transform = CGAffineTransformMakeScale(stretchX, squashY);
        } completion:nil];
        return;
    }

    if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        _isInteracting = NO;
        NSUInteger finalIdx = (gr.state == UIGestureRecognizerStateCancelled && _currentSelectedIndex != NSNotFound)
            ? (NSUInteger)_currentSelectedIndex
            : [self slotIndexForPointX:pt.x count:count];
        _interactiveIndex = NSNotFound;
        _currentSelectedIndex = (NSInteger)finalIdx;

        [_blurView.contentView insertSubview:_selectionLensView belowSubview:_itemsContainerView];
        [self refreshItemSelectionColorsForIndex:finalIdx];
        if (finalIdx < _itemViews.count) {
            [_itemViews[finalIdx] playSelectionBounce];
        }

        CGRect snapFrame = [self concentricLensFrameForSlotIndex:finalIdx count:count];
        [UIView animateWithDuration:0.38
                              delay:0.0
             usingSpringWithDamping:0.76
              initialSpringVelocity:0.55
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_shadowContainer.transform = CGAffineTransformIdentity;
            self->_selectionLensView.transform = CGAffineTransformIdentity;
            self->_selectionLensView.frame = snapFrame;
            self->_selectionLensView.layer.cornerRadius = lensH * 0.5;
            [self applyLensAppearanceInteractive:NO isDark:isDark];
        } completion:nil];

        if (gr.state == UIGestureRecognizerStateEnded) {
            [self activateZaloTabAtIndex:finalIdx];
        }
    }
}

- (void)activateZaloTabAtIndex:(NSUInteger)idx {
    UITabBar *bar = self.boundTabBar;
    UIViewController *tabVC = self.boundTabVC;
    if (!bar || idx >= bar.items.count) return;

    SEL changeSel = sel_registerName("changeSelectedTabIndex:");
    if (tabVC && [tabVC respondsToSelector:changeSel]) {
        @try {
            ((ZLModV1UInt)objc_msgSend)(tabVC, changeSel, idx);
            return;
        } @catch (__unused NSException *e) {}
    }

    if ([tabVC isKindOfClass:[UITabBarController class]]) {
        ((UITabBarController *)tabVC).selectedIndex = idx;
    }
    UITabBarItem *item = bar.items[idx];
    SEL didSelectSel = sel_registerName("tabBar:didSelectItem:");
    if (tabVC && [tabVC respondsToSelector:didSelectSel]) {
        @try { ((ZLModV2Obj)objc_msgSend)(tabVC, didSelectSel, bar, item); } @catch (__unused NSException *e) {}
    }
}

- (NSUInteger)resolvedSelectedIndexForTabBar:(UITabBar *)tabBar
                            tabBarController:(UIViewController *)tabVC
                                   itemCount:(NSUInteger)itemCount {
    if ([tabVC isKindOfClass:[UITabBarController class]]) {
        NSUInteger idx = ((UITabBarController *)tabVC).selectedIndex;
        if (idx < itemCount) return idx;
    }
    if (tabBar.selectedItem && tabBar.items.count > 0) {
        NSUInteger idx = [tabBar.items indexOfObject:tabBar.selectedItem];
        if (idx != NSNotFound && idx < itemCount) return idx;
    }
    return 0;
}

- (void)rebuildOrUpdateTabItemsFromBar:(UITabBar *)tabBar {
    NSArray<UITabBarItem *> *items = tabBar.items;
    NSUInteger count = items.count;
    if (count == 0) return;

    while (_itemViews.count > count) {
        [_itemViews.lastObject removeFromSuperview];
        [_itemViews removeLastObject];
    }
    while (_itemViews.count < count) {
        ZLModGlassTabItemView *v = [[ZLModGlassTabItemView alloc] initWithFrame:CGRectZero];
        [_itemsContainerView addSubview:v];
        [_itemViews addObject:v];
    }

    NSMutableArray<NSString *> *badgeTexts = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<NSNumber *> *badgeDots = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) {
        UITabBarItem *item = items[i];
        NSNumber *hasReal = objc_getAssociatedObject(item, kZLModSavedRealBadgeHasValKey);
        NSString *realVal = objc_getAssociatedObject(item, kZLModSavedRealBadgeValueKey);
        NSNumber *realType = objc_getAssociatedObject(item, kZLModSavedRealBadgeTypeKey);
        if ([hasReal boolValue]) {
            [badgeTexts addObject:(realVal.length > 0) ? realVal : @""];
            BOOL isDot = (realVal != nil && realVal.length == 0 && [realType intValue] > 0);
            [badgeDots addObject:@(isDot)];
        } else {
            NSString *bv = item.badgeValue;
            [badgeTexts addObject:(bv.length > 0) ? bv : @""];
            [badgeDots addObject:@NO];
        }
    }

    CGFloat barW = MAX(1.0, tabBar.bounds.size.width);
    for (UIView *sub in tabBar.subviews) {
        if (sub == self || sub.hidden) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Badge"]) {
            CGFloat cx = CGRectGetMidX(sub.frame);
            NSInteger slot = (NSInteger)floor((cx / barW) * (CGFloat)count);
            if (slot < 0) slot = 0;
            if ((NSUInteger)slot >= count) slot = (NSInteger)count - 1;
            NSString *txt = ZLModSafeStringProperty(sub, sel_registerName("text"));
            if (txt.length > 0) {
                badgeTexts[(NSUInteger)slot] = txt;
            } else if ([badgeTexts[(NSUInteger)slot] length] == 0 &&
                       sub.bounds.size.width > 0.0 && sub.bounds.size.width <= 16.0) {
                badgeDots[(NSUInteger)slot] = @YES;
            }
        }
    }

    CGFloat inset = 4.0;
    CGFloat innerW = MAX(60.0, _blurView.bounds.size.width - inset * 2.0);
    CGFloat slotW = innerW / (CGFloat)count;
    CGFloat slotH = MAX(32.0, _blurView.bounds.size.height - inset * 2.0);

    for (NSUInteger i = 0; i < count; i++) {
        UITabBarItem *item = items[i];
        ZLModGlassTabItemView *view = _itemViews[i];
        view.frame = CGRectMake(inset + (CGFloat)i * slotW, inset, slotW, slotH);
        view.normalIcon = [item.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        view.selectedIcon = [(item.selectedImage ?: item.image) imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        view.titleLabel.text = item.title ?: @"";
        [view applyBadgeText:badgeTexts[i] showDot:[badgeDots[i] boolValue]];
    }
}

- (void)syncWithTabBar:(UITabBar *)tabBar
      tabBarController:(UIViewController *)tabVC
              animated:(BOOL)animated {
    if (!tabBar) return;
    self.boundTabBar = tabBar;
    self.boundTabVC = tabVC;

    CGRect bounds = tabBar.bounds;
    if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) return;
    if (!CGRectEqualToRect(self.frame, bounds)) self.frame = bounds;

    [self updateDynamicPaletteForce:NO];

    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) safe = tabBar.safeAreaInsets;

    CGFloat horizInset = 20.0;
    CGFloat pillHeight = (safe.bottom > 8.0) ? 62.0 : 54.0;
    CGFloat pillTop = (safe.bottom > 8.0) ? 0.0 : -7.0;
    CGFloat pillWidth = MAX(160.0, bounds.size.width - horizInset * 2.0);
    CGRect pillFrame = CGRectMake(horizInset, pillTop, pillWidth, pillHeight);
    CGFloat radius = pillHeight * 0.5;

    if (!CGRectEqualToRect(_shadowContainer.frame, pillFrame) && !_isInteracting) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _shadowContainer.transform = CGAffineTransformIdentity;
        _shadowContainer.frame = pillFrame;
        _blurView.frame = _shadowContainer.bounds;
        _surfaceTintView.frame = _blurView.bounds;
        _itemsContainerView.frame = _blurView.bounds;
        _blurView.layer.cornerRadius = radius;
        _shadowContainer.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_shadowContainer.bounds
                                                                       cornerRadius:radius].CGPath;

        _specularRimGradient.frame = _blurView.bounds;
        CGRect rimRect = CGRectInset(_blurView.bounds, 0.75, 0.75);
        _specularRimMask.frame = _blurView.bounds;
        _specularRimMask.path = [UIBezierPath bezierPathWithRoundedRect:rimRect
                                                           cornerRadius:MAX(0.0, radius - 0.75)].CGPath;
        [CATransaction commit];
    }

    [self rebuildOrUpdateTabItemsFromBar:tabBar];
    NSUInteger count = _itemViews.count;
    if (count == 0) {
        _selectionLensView.hidden = YES;
        return;
    }
    _selectionLensView.hidden = NO;
    if (_isInteracting) return;

    NSUInteger selIdx = [self resolvedSelectedIndexForTabBar:tabBar tabBarController:tabVC itemCount:count];
    [self refreshItemSelectionColorsForIndex:selIdx];

    CGRect targetLensFrame = [self concentricLensFrameForSlotIndex:selIdx count:count];
    CGFloat lensRadius = targetLensFrame.size.height * 0.5;

    BOOL shouldAnimate = animated && (_currentSelectedIndex != NSNotFound) &&
                         (_selectionLensView.frame.size.width > 0.0);
    BOOL indexChanged = (_currentSelectedIndex != (NSInteger)selIdx);
    _currentSelectedIndex = (NSInteger)selIdx;

    if (CGRectEqualToRect(_selectionLensView.frame, targetLensFrame)) return;

    if (shouldAnimate) {
        if (indexChanged && selIdx < _itemViews.count) {
            [_itemViews[selIdx] playSelectionBounce];
        }
        [UIView animateWithDuration:0.36
                              delay:0.0
             usingSpringWithDamping:0.78
              initialSpringVelocity:0.45
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_selectionLensView.transform = CGAffineTransformIdentity;
            self->_selectionLensView.frame = targetLensFrame;
            self->_selectionLensView.layer.cornerRadius = lensRadius;
        } completion:nil];
    } else {
        _selectionLensView.transform = CGAffineTransformIdentity;
        _selectionLensView.frame = targetLensFrame;
        _selectionLensView.layer.cornerRadius = lensRadius;
    }
}

@end

#pragma mark - TabBar Discovery, Genuine Apple Item/Badge Sync & Glitch-Free Underflow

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

static void ZLModSetNativeTabSubviewsSuppressed(UITabBar *bar, BOOL suppressed) {
    if (!bar) return;
    for (UIView *sub in bar.subviews) {
        if (sub.tag == kZLModGlassBackdropTag) continue;
        sub.alpha = suppressed ? 0.0 : 1.0;
        if ([NSStringFromClass([sub class]) containsString:@"TabBarButton"]) {
            sub.userInteractionEnabled = !suppressed;
        }
    }
}

static void ZLModSuppressLegacyZaloBadgeViewsInHierarchy(UIView *view, BOOL suppressed, NSUInteger depth) {
    if (!view || depth > 5) return;
    for (UIView *sub in view.subviews) {
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"TabbarBadgeView"]) {
            CGFloat targetAlpha = suppressed ? 0.0 : 1.0;
            if (fabs(sub.alpha - targetAlpha) > 0.01) {
                sub.alpha = targetAlpha;
            }
            continue;
        }
        ZLModSuppressLegacyZaloBadgeViewsInHierarchy(sub, suppressed, depth + 1);
    }
}

static void ZLModApplyNativeGlassToTabItem(UITabBarItem *item) {
    if (!item) return;

    UIImage *curImg = item.image;
    if (curImg && curImg.renderingMode != UIImageRenderingModeAlwaysTemplate) {
        objc_setAssociatedObject(item, kZLModSavedOrigImageKey, curImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        item.image = [curImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }

    UIImage *curSelImg = item.selectedImage;
    if (curSelImg && curSelImg.renderingMode != UIImageRenderingModeAlwaysTemplate) {
        objc_setAssociatedObject(item, kZLModSavedOrigSelImageKey, curSelImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        item.selectedImage = [curSelImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }

    if ([item titleTextAttributesForState:UIControlStateNormal].count > 0) {
        [item setTitleTextAttributes:nil forState:UIControlStateNormal];
    }
    if ([item titleTextAttributesForState:UIControlStateSelected].count > 0) {
        [item setTitleTextAttributes:nil forState:UIControlStateSelected];
    }

    id maskLayer = ZLModSafeObjectProperty(item, sel_registerName("zMaskBGBadge"));
    if ([maskLayer isKindOfClass:[CALayer class]] && [(CALayer *)maskLayer superlayer] != nil) {
        [(CALayer *)maskLayer removeFromSuperlayer];
    }

    NSNumber *hasSavedBadge = objc_getAssociatedObject(item, kZLModSavedRealBadgeHasValKey);
    if ([hasSavedBadge boolValue]) {
        NSString *realVal = objc_getAssociatedObject(item, kZLModSavedRealBadgeValueKey);
        NSNumber *realType = objc_getAssociatedObject(item, kZLModSavedRealBadgeTypeKey);
        NSString *desired = nil;
        if (realVal != nil) {
            if (realVal.length > 0) {
                desired = realVal;
            } else if ([realType intValue] > 0) {
                desired = @"●";
            }
        }
        NSString *curBv = item.badgeValue;
        BOOL same = (curBv == desired) || (curBv && desired && [curBv isEqualToString:desired]);
        if (!same) {
            item.badgeValue = desired;
        }
    }

    UIColor *sysRed = [UIColor systemRedColor];
    if (!item.badgeColor || CGColorGetAlpha(item.badgeColor.CGColor) < 0.1) {
        item.badgeColor = sysRed;
    }
    NSDictionary *curBadgeAttrs = [item badgeTextAttributesForState:UIControlStateNormal];
    UIColor *curFg = curBadgeAttrs[NSForegroundColorAttributeName];
    if (curFg && CGColorGetAlpha(curFg.CGColor) < 0.1) {
        NSDictionary *whiteAttrs = @{NSForegroundColorAttributeName: [UIColor whiteColor]};
        [item setBadgeTextAttributes:whiteAttrs forState:UIControlStateNormal];
        [item setBadgeTextAttributes:whiteAttrs forState:UIControlStateSelected];
    }
}

static void ZLModRestoreTabItemsFromNativeGlass(UITabBar *bar) {
    if (!bar) return;
    for (UITabBarItem *item in bar.items) {
        UIImage *origImg = objc_getAssociatedObject(item, kZLModSavedOrigImageKey);
        if (origImg) {
            item.image = origImg;
            objc_setAssociatedObject(item, kZLModSavedOrigImageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIImage *origSel = objc_getAssociatedObject(item, kZLModSavedOrigSelImageKey);
        if (origSel) {
            item.selectedImage = origSel;
            objc_setAssociatedObject(item, kZLModSavedOrigSelImageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    ZLModSuppressLegacyZaloBadgeViewsInHierarchy(bar, NO, 0);
}

static void ZLModSyncNativeTabItemsForLiquidGlass(UITabBar *bar) {
    if (!bar) return;
    UIColor *desiredTint = ZLModResolvedActiveTintColor(bar.traitCollection);
    if (!bar.tintColor || ![bar.tintColor isEqual:desiredTint]) {
        bar.tintColor = desiredTint;
    }
    if (bar.unselectedItemTintColor != nil) {
        bar.unselectedItemTintColor = nil;
    }
    if (bar.itemPositioning != UITabBarItemPositioningAutomatic) {
        bar.itemPositioning = UITabBarItemPositioningAutomatic;
    }
    for (UITabBarItem *item in bar.items) {
        ZLModApplyNativeGlassToTabItem(item);
    }
    ZLModSuppressLegacyZaloBadgeViewsInHierarchy(bar, YES, 0);
}

static BOOL ZLModIsZInstantSafeAreaPinnedVC(UIViewController *vc) {
    if (!vc) return NO;
    Class tabMeCls = NSClassFromString(@"ZSTabMeViewController");
    if (tabMeCls && [vc isKindOfClass:tabMeCls]) return YES;
    if ([vc respondsToSelector:sel_registerName("fziContainerView")]) return YES;
    return NO;
}

static BOOL ZLModIsRootTabContentViewController(UIViewController *vc) {
    if (![vc isKindOfClass:[UIViewController class]]) return NO;
    UINavigationController *nav = vc.navigationController;
    if (nav && nav.viewControllers.firstObject == vc) {
        if (nav.tabBarController != nil || nav.parentViewController == gTabBarController) {
            return YES;
        }
    }
    return NO;
}

// Hides iOS 26's white bottom/top UIScrollEdgeEffect mist pocket so the floating glass capsule
// remains 100% crystal-clear without a foggy scrim across the bottom of Tin nhắn / Danh bạ / Cá nhân.
static void ZLModSetScrollEdgePocketHidden(UIScrollView *sv, BOOL hidePocket) {
    SEL bottomEdgeSel = sel_registerName("bottomEdgeEffect");
    SEL topEdgeSel = sel_registerName("topEdgeEffect");
    SEL setHiddenSel = sel_registerName("setHidden:");
    SEL isHiddenSel = sel_registerName("isHidden");

    if ([sv respondsToSelector:bottomEdgeSel]) {
        @try {
            id bottomEdge = ((id (*)(id, SEL))objc_msgSend)(sv, bottomEdgeSel);
            if (bottomEdge && [bottomEdge respondsToSelector:setHiddenSel] && [bottomEdge respondsToSelector:isHiddenSel]) {
                if (hidePocket) {
                    if (!objc_getAssociatedObject(sv, kZLModSavedEdgeHiddenAssocKey)) {
                        BOOL origH = ((BOOL (*)(id, SEL))objc_msgSend)(bottomEdge, isHiddenSel);
                        objc_setAssociatedObject(sv, kZLModSavedEdgeHiddenAssocKey, @(origH), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    if (!((BOOL (*)(id, SEL))objc_msgSend)(bottomEdge, isHiddenSel)) {
                        ((void (*)(id, SEL, BOOL))objc_msgSend)(bottomEdge, setHiddenSel, YES);
                    }
                } else {
                    NSNumber *savedH = objc_getAssociatedObject(sv, kZLModSavedEdgeHiddenAssocKey);
                    if (savedH) {
                        ((void (*)(id, SEL, BOOL))objc_msgSend)(bottomEdge, setHiddenSel, savedH.boolValue);
                        objc_setAssociatedObject(sv, kZLModSavedEdgeHiddenAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                }
            }
            if (hidePocket && [sv respondsToSelector:topEdgeSel]) {
                id topEdge = ((id (*)(id, SEL))objc_msgSend)(sv, topEdgeSel);
                if (topEdge && [topEdge respondsToSelector:setHiddenSel] && [topEdge respondsToSelector:isHiddenSel]) {
                    if (!((BOOL (*)(id, SEL))objc_msgSend)(topEdge, isHiddenSel)) {
                        ((void (*)(id, SEL, BOOL))objc_msgSend)(topEdge, setHiddenSel, YES);
                    }
                }
            }
        } @catch (__unused NSException *e) {}
    }
}

static void ZLModAdjustScrollViewsInRootView(UIView *root, BOOL glassEnabled, NSUInteger depth) {
    if (!root || depth > 8) return;
    if (glassEnabled && root.superview && depth > 0 && depth <= 3) {
        CGFloat parentH = root.superview.bounds.size.height;
        CGFloat curMaxY = CGRectGetMaxY(root.frame);
        if (parentH > 200.0 && root.frame.size.width > 240.0 &&
            curMaxY < parentH - 10.0 && curMaxY > parentH - 130.0) {
            CGRect rf = root.frame;
            rf.size.height = parentH - rf.origin.y;
            root.frame = rf;
        }
    }
    if ([root isKindOfClass:[UIScrollView class]]) {
        UIScrollView *sv = (UIScrollView *)root;
        if (sv.bounds.size.width > 240.0 && sv.bounds.size.height > 180.0) {
            ZLModSetScrollEdgePocketHidden(sv, glassEnabled);
            if (glassEnabled && [sv isKindOfClass:[UITableView class]]) {
                UITableView *tv = (UITableView *)sv;
                if (tv.sectionIndexBackgroundColor == nil) {
                    tv.sectionIndexBackgroundColor = [UIColor clearColor];
                }
            }
            NSNumber *savedBottom = objc_getAssociatedObject(sv, kZLModSavedInsetAssocKey);
            if (glassEnabled) {
                if (!savedBottom) {
                    objc_setAssociatedObject(sv, kZLModSavedInsetAssocKey,
                                             @(sv.contentInset.bottom),
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (sv.contentInset.bottom < 96.0) {
                    UIEdgeInsets ins = sv.contentInset;
                    ins.bottom = 96.0;
                    sv.contentInset = ins;
                }
            } else if (savedBottom) {
                UIEdgeInsets ins = sv.contentInset;
                ins.bottom = savedBottom.doubleValue;
                sv.contentInset = ins;
                objc_setAssociatedObject(sv, kZLModSavedInsetAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
    for (UIView *sub in root.subviews) {
        ZLModAdjustScrollViewsInRootView(sub, glassEnabled, depth + 1);
    }
}

static void ZLModSyncSingleRootTabVCUnderflow(UIViewController *rootVC, BOOL onRootScreen, BOOL enabled) {
    if (!rootVC) return;

    NSNumber *savedEdges = objc_getAssociatedObject(rootVC, kZLModSavedEdgesAssocKey);
    NSNumber *savedOpaque = objc_getAssociatedObject(rootVC, kZLModSavedOpaqueAssocKey);
    NSValue *savedSafeAdd = objc_getAssociatedObject(rootVC, kZLModSavedSafeAddAssocKey);

    if (enabled) {
        if (!savedEdges) {
            objc_setAssociatedObject(rootVC, kZLModSavedEdgesAssocKey,
                                     @(rootVC.edgesForExtendedLayout),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(rootVC, kZLModSavedOpaqueAssocKey,
                                     @(rootVC.extendedLayoutIncludesOpaqueBars),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        // CRITICAL: Strip UIRectEdgeTop so opaque UINavigationBar never double-offsets top layout!
        UIRectEdge baseEdges = savedEdges ? (UIRectEdge)savedEdges.unsignedIntegerValue : rootVC.edgesForExtendedLayout;
        UIRectEdge desiredEdges = (baseEdges & ~UIRectEdgeTop) | UIRectEdgeBottom;
        if (rootVC.edgesForExtendedLayout != desiredEdges) {
            rootVC.edgesForExtendedLayout = desiredEdges;
        }
        if (!rootVC.extendedLayoutIncludesOpaqueBars) {
            rootVC.extendedLayoutIncludesOpaqueBars = YES;
        }

        if (onRootScreen && rootVC.isViewLoaded) {
            if (rootVC.view.superview) {
                CGRect vf = rootVC.view.frame;
                CGFloat targetH = rootVC.view.superview.bounds.size.height - vf.origin.y;
                if (targetH > 120.0 && vf.size.height < targetH - 0.5 && vf.size.height > targetH - 135.0) {
                    vf.size.height = targetH;
                    rootVC.view.frame = vf;
                    [rootVC.view setNeedsLayout];
                }
            }

            if (@available(iOS 11.0, *)) {
                if (ZLModIsZInstantSafeAreaPinnedVC(rootVC)) {
                    if (!savedSafeAdd) {
                        objc_setAssociatedObject(rootVC, kZLModSavedSafeAddAssocKey,
                                                 [NSValue valueWithUIEdgeInsets:rootVC.additionalSafeAreaInsets],
                                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    UIEdgeInsets curAdd = rootVC.additionalSafeAreaInsets;
                    UIEdgeInsets newAdd = curAdd;
                    BOOL changed = NO;

                    // Fix 1 (Top): When UIDesignRequiresCompatibility is removed, iOS 26 can report
                    // safeAreaInsets.top ≈ 92pt even when rootVC.view.frame.origin.y is already
                    // positioned below the opaque 103pt blue header — causing a 92pt gray top gap!
                    CGFloat rawSystemSafeTop = rootVC.view.safeAreaInsets.top - curAdd.top;
                    if (rootVC.view.frame.origin.y > 40.0 && rawSystemSafeTop > 1.0) {
                        CGFloat desiredAddTop = -rawSystemSafeTop;
                        if (fabs(curAdd.top - desiredAddTop) > 0.5) {
                            newAdd.top = desiredAddTop;
                            changed = YES;
                        }
                    }

                    // Fix 2 (Bottom): Zero effective bottom safeAreaInset so ZInstant cards extend
                    // seamlessly behind the transparent glass Tab Bar all the way to screen bottom.
                    CGFloat rawSystemSafeBottom = rootVC.view.safeAreaInsets.bottom - curAdd.bottom;
                    if (rawSystemSafeBottom > 1.0) {
                        CGFloat desiredAddBottom = -rawSystemSafeBottom;
                        if (fabs(curAdd.bottom - desiredAddBottom) > 0.5) {
                            newAdd.bottom = desiredAddBottom;
                            changed = YES;
                        }
                    }

                    if (changed) {
                        rootVC.additionalSafeAreaInsets = newAdd;
                    }
                }
            }

            ZLModAdjustScrollViewsInRootView(rootVC.view, YES, 0);
        }
    } else {
        if (savedEdges) {
            rootVC.edgesForExtendedLayout = (UIRectEdge)savedEdges.unsignedIntegerValue;
            objc_setAssociatedObject(rootVC, kZLModSavedEdgesAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (savedOpaque) {
            rootVC.extendedLayoutIncludesOpaqueBars = savedOpaque.boolValue;
            objc_setAssociatedObject(rootVC, kZLModSavedOpaqueAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (@available(iOS 11.0, *)) {
            if (savedSafeAdd) {
                rootVC.additionalSafeAreaInsets = [savedSafeAdd UIEdgeInsetsValue];
                objc_setAssociatedObject(rootVC, kZLModSavedSafeAddAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        if (rootVC.isViewLoaded) {
            ZLModAdjustScrollViewsInRootView(rootVC.view, NO, 0);
            [rootVC.view setNeedsLayout];
        }
    }
}

static void ZLModExpandContainerViewsToFullHeight(UIView *parent, UIView *skipBar, CGFloat fullHeight, NSUInteger depth) {
    if (!parent || depth > 4 || fullHeight <= 0.0) return;
    for (UIView *sub in parent.subviews) {
        if (sub == skipBar) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"TransitionView"] ||
            [cls containsString:@"WrapperView"] ||
            [cls containsString:@"LayoutContainerView"]) {
            if (sub.frame.origin.y == 0.0 &&
                sub.frame.size.height < fullHeight - 0.5 &&
                sub.frame.size.height > fullHeight - 135.0) {
                CGRect f = sub.frame;
                f.size.height = fullHeight;
                sub.frame = f;
            }
            ZLModExpandContainerViewsToFullHeight(sub, skipBar, fullHeight, depth + 1);
        }
    }
}

static void ZLModExpandTabContentUnderflow(UIViewController *tabVC, UITabBar *bar, BOOL enabled) {
    if (![tabVC isKindOfClass:[UIViewController class]] || !tabVC.isViewLoaded || !bar) return;
    CGRect fullBounds = tabVC.view.bounds;
    if (fullBounds.size.height <= 0.0) return;

    if (enabled) {
        ZLModExpandContainerViewsToFullHeight(tabVC.view, bar, fullBounds.size.height, 0);
    }

    if (![tabVC isKindOfClass:[UITabBarController class]]) return;
    for (UIViewController *child in ((UITabBarController *)tabVC).viewControllers) {
        UIViewController *rootVC = child;
        BOOL onRootScreen = YES;
        if ([child isKindOfClass:[UINavigationController class]]) {
            UINavigationController *nav = (UINavigationController *)child;
            if (enabled && nav.isViewLoaded) {
                if (nav.view.frame.size.height < fullBounds.size.height - 0.5 &&
                    nav.view.frame.size.height > fullBounds.size.height - 135.0) {
                    nav.view.frame = fullBounds;
                }
                ZLModExpandContainerViewsToFullHeight(nav.view, bar, fullBounds.size.height, 0);
            }
            rootVC = nav.viewControllers.firstObject;
            onRootScreen = (nav.viewControllers.count == 1);
        }
        if (!rootVC) continue;
        ZLModSyncSingleRootTabVCUnderflow(rootVC, onRootScreen, enabled);
    }
}

#pragma mark - Apply, Sync & Clean Restore

static BOOL gApplying = NO;

static void ZLModGlassSyncGeometryOnly(BOOL animated) {
    UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
    if (!bar) return;
    UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
        ? (UIViewController *)gTabBarController
        : nil;

    if (ZLModBarSupportsGenuineAppleLiquidGlass()) {
        UIView *staleBackdrop = [bar viewWithTag:kZLModGlassBackdropTag];
        if (staleBackdrop) [staleBackdrop removeFromSuperview];
        ZLModSyncNativeTabItemsForLiquidGlass(bar);
        if (tabVC) ZLModExpandTabContentUnderflow(tabVC, bar, YES);
        return;
    }

    ZLModSetNativeTabSubviewsSuppressed(bar, YES);
    if (tabVC) ZLModExpandTabContentUnderflow(tabVC, bar, YES);
    UIView *existing = [bar viewWithTag:kZLModGlassBackdropTag];
    if ([existing isKindOfClass:[ZLModGlassBackdropView class]]) {
        [(ZLModGlassBackdropView *)existing syncWithTabBar:bar tabBarController:tabVC animated:animated];
        if (bar.subviews.lastObject != existing) {
            [bar bringSubviewToFront:existing];
        }
    }
}

static void ZLModGlassRemove(void) {
    if (gApplying) return;
    gApplying = YES;
    @try {
        UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
        UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
            ? (UIViewController *)gTabBarController
            : nil;
        if (bar) {
            UIView *backdrop = [bar viewWithTag:kZLModGlassBackdropTag];
            if (backdrop) [backdrop removeFromSuperview];
            ZLModSetNativeTabSubviewsSuppressed(bar, NO);
            ZLModRestoreTabItemsFromNativeGlass(bar);
            if (gSavedAppearanceValid) {
                bar.translucent = gSavedTranslucent;
                bar.clipsToBounds = gSavedClipsToBounds;
                bar.itemPositioning = gSavedItemPositioning;
                bar.tintColor = gSavedTintColor;
                bar.unselectedItemTintColor = gSavedUnselectedTintColor;
                bar.backgroundImage = gSavedBackgroundImage;
                bar.shadowImage = gSavedShadowImage;
                bar.barTintColor = gSavedBarTintColor;
                bar.backgroundColor = gSavedBackgroundColor;
                if (gSavedStandard) bar.standardAppearance = gSavedStandard;
                bar.scrollEdgeAppearance = gSavedScrollEdge;
            }
            if (tabVC) {
                ZLModExpandTabContentUnderflow(tabVC, bar, NO);
                SEL frameSel = sel_registerName("updateTabbarFrame");
                if ([tabVC respondsToSelector:frameSel]) {
                    ((ZLModV0)objc_msgSend)(tabVC, frameSel);
                }
                [tabVC.view setNeedsLayout];
            }
            Class procCls = NSClassFromString(@"ZTabbarProcessor");
            SEL sharedSel = sel_registerName("sharedInstance");
            if (procCls && [procCls respondsToSelector:sharedSel]) {
                id proc = ((id (*)(id, SEL))objc_msgSend)(procCls, sharedSel);
                SEL updateSel = sel_registerName("updateThemeTabbar");
                if (proc && [proc respondsToSelector:updateSel]) {
                    ((ZLModV0)objc_msgSend)(proc, updateSel);
                }
                SEL badgeSel = sel_registerName("refreshAllBadgeAllTabbar");
                if (proc && [proc respondsToSelector:badgeSel]) {
                    ((ZLModV0)objc_msgSend)(proc, badgeSel);
                }
            }
            [bar setNeedsLayout];
            ZLMOD_LOG(@"glass appearance restored");
        }
        gSavedStandard = nil;
        gSavedScrollEdge = nil;
        gSavedTintColor = nil;
        gSavedUnselectedTintColor = nil;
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
    if (!ZLModIsGlassEnabled()) return;
    gApplying = YES;
    @try {
        UITabBar *bar = ZLModLocateZaloTabBar();
        if (!bar) return;

        if (gStyledBar != bar || !gSavedAppearanceValid) {
            gSavedTranslucent = bar.isTranslucent;
            gSavedClipsToBounds = bar.clipsToBounds;
            gSavedItemPositioning = bar.itemPositioning;
            gSavedTintColor = bar.tintColor;
            gSavedUnselectedTintColor = bar.unselectedItemTintColor;
            gSavedBackgroundImage = bar.backgroundImage;
            gSavedShadowImage = bar.shadowImage;
            gSavedBarTintColor = bar.barTintColor;
            gSavedBackgroundColor = bar.backgroundColor;
            gSavedStandard = [bar.standardAppearance copy];
            gSavedScrollEdge = [bar.scrollEdgeAppearance copy];
            gSavedAppearanceValid = YES;
            gStyledBar = bar;
        }

        UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
            ? (UIViewController *)gTabBarController
            : nil;

        // Engine 1: Genuine Apple iOS 26+ Liquid Glass UITabBar
        if (ZLModBarSupportsGenuineAppleLiquidGlass()) {
            UIView *staleBackdrop = [bar viewWithTag:kZLModGlassBackdropTag];
            if (staleBackdrop) [staleBackdrop removeFromSuperview];
            ZLModSetNativeTabSubviewsSuppressed(bar, NO);

            bar.translucent = YES;
            bar.clipsToBounds = NO;
            bar.backgroundImage = nil;
            bar.shadowImage = nil;
            bar.barTintColor = nil;
            bar.backgroundColor = nil;
            bar.itemPositioning = UITabBarItemPositioningAutomatic;

            UITabBarAppearance *nativeGlassApp = [[UITabBarAppearance alloc] init];
            [nativeGlassApp configureWithDefaultBackground];
            bar.standardAppearance = nativeGlassApp;
            if (@available(iOS 15.0, *)) {
                bar.scrollEdgeAppearance = nil;
            }

            ZLModSyncNativeTabItemsForLiquidGlass(bar);
            if (tabVC) {
                ZLModExpandTabContentUnderflow(tabVC, bar, YES);
                [tabVC.view setNeedsLayout];
            }
            [bar setNeedsLayout];
            ZLMOD_LOG(@"genuine Apple iOS 26+ UITabBar Liquid Glass applied");
            return;
        }

        // Engine 2: Floating Crystal-Clear Capsule TabBar for iOS < 26 (iOS 15–18)
        UIImage *emptyImg = [[UIImage alloc] init];
        bar.translucent = YES;
        bar.clipsToBounds = NO;
        bar.backgroundImage = emptyImg;
        bar.shadowImage = emptyImg;
        bar.barTintColor = [UIColor clearColor];
        bar.backgroundColor = [UIColor clearColor];

        UITabBarAppearance *transparentApp = [[UITabBarAppearance alloc] init];
        [transparentApp configureWithTransparentBackground];
        transparentApp.backgroundColor = [UIColor clearColor];
        transparentApp.backgroundEffect = nil;
        transparentApp.shadowColor = [UIColor clearColor];
        transparentApp.shadowImage = emptyImg;
        bar.standardAppearance = transparentApp;
        if (@available(iOS 15.0, *)) {
            bar.scrollEdgeAppearance = transparentApp;
        }

        ZLModSetNativeTabSubviewsSuppressed(bar, YES);
        if (tabVC) {
            ZLModExpandTabContentUnderflow(tabVC, bar, YES);
        }

        ZLModGlassBackdropView *backdrop = (ZLModGlassBackdropView *)[bar viewWithTag:kZLModGlassBackdropTag];
        if (![backdrop isKindOfClass:[ZLModGlassBackdropView class]]) {
            [backdrop removeFromSuperview];
            backdrop = [[ZLModGlassBackdropView alloc] initWithFrame:bar.bounds];
            [bar addSubview:backdrop];
        } else {
            [bar bringSubviewToFront:backdrop];
        }
        [backdrop syncWithTabBar:bar tabBarController:tabVC animated:NO];
        ZLMOD_LOG(@"fallback floating glass capsule applied (iOS < 26)");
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
    if (!ZLModIsGlassEnabled()) {
        ZLModGlassRemove();
        return;
    }
    ZLModGlassApply();
}

#pragma mark - Installer

void ZLModGlassInstall(void) {
    Class tabCls = NSClassFromString(@"ZaloTabBarViewController");
    if (!tabCls) {
        ZLModSetModuleStatus(@"Glass", ZLModModuleStatusNotInstalled,
                             @"ZaloTabBarViewController not found");
        ZLMOD_LOG(@"tab bar class not found — glass module idle");
        return;
    }

    NSUInteger hooks = 0;

    // 1. NavigationBar guard for iOS 26+
    Class uxNavBarCls = NSClassFromString(@"UXNavigationBar");
    SEL navLayoutSel = sel_registerName("layoutSubviews");
    if (uxNavBarCls && ZLModClassHasInstanceMethod(uxNavBarCls, navLayoutSel)) {
        IMP origNavLayout = class_getMethodImplementation(uxNavBarCls, navLayoutSel);
        if (ZLModReplaceMethod(uxNavBarCls, navLayoutSel, 0, "v", ^(UINavigationBar *selfBar) {
            if (origNavLayout) ((ZLModV0)origNavLayout)(selfBar, navLayoutSel);
            ZLModGuardNavigationBarItems(selfBar);
        })) {
            hooks++;
        }
    }

    Class globalUICls = NSClassFromString(@"GlobalUI");
    SEL defaultNavColorSel = sel_registerName("setDefaultColorForNavigationBar:viewControllerType:");
    if (globalUICls && ZLModClassHasClassMethod(globalUICls, defaultNavColorSel)) {
        IMP origDefaultNavColor = method_getImplementation(class_getClassMethod(globalUICls, defaultNavColorSel));
        if (ZLModReplaceClassMethod(globalUICls, defaultNavColorSel, 2, "v", ^(id selfCls, UINavigationBar *navBar, NSInteger vcType) {
            if (origDefaultNavColor) ((ZLModV2ObjInt)origDefaultNavColor)(selfCls, defaultNavColorSel, navBar, vcType);
            ZLModSyncOpaqueNavigationBarAppearanceIfNeeded(navBar);
        })) {
            hooks++;
        }
    }

    // 2. ZSTabMeViewController hooks (fixes both top gap & bottom slab on Tab "Cá nhân")
    Class tabMeCls = NSClassFromString(@"ZSTabMeViewController");
    if (tabMeCls) {
        SEL tabMeAppearSel = sel_registerName("viewWillAppear:");
        if (ZLModClassHasInstanceMethod(tabMeCls, tabMeAppearSel)) {
            IMP origTabMeAppear = class_getMethodImplementation(tabMeCls, tabMeAppearSel);
            if (ZLModReplaceMethod(tabMeCls, tabMeAppearSel, 1, "v", ^(UIViewController *selfVC, BOOL animated) {
                if (origTabMeAppear) ((ZLModV1Bool)origTabMeAppear)(selfVC, tabMeAppearSel, animated);
                if (ZLModIsGlassEnabled() && ZLModIsRootTabContentViewController(selfVC)) {
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, YES, YES);
                }
            })) {
                hooks++;
            }
        }

        SEL tabMeLayoutSel = sel_registerName("viewDidLayoutSubviews");
        if (ZLModClassHasInstanceMethod(tabMeCls, tabMeLayoutSel)) {
            IMP origTabMeLayout = class_getMethodImplementation(tabMeCls, tabMeLayoutSel);
            if (ZLModReplaceMethod(tabMeCls, tabMeLayoutSel, 0, "v", ^(UIViewController *selfVC) {
                if (origTabMeLayout) ((ZLModV0)origTabMeLayout)(selfVC, tabMeLayoutSel);
                if (ZLModIsGlassEnabled() && ZLModIsRootTabContentViewController(selfVC)) {
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, YES, YES);
                }
            })) {
                hooks++;
            }
        }
    }

    // 3. UITabBar & UITabBarItem hooks
    SEL ptInsideSel = @selector(pointInside:withEvent:);
    Method ptMethod = class_getInstanceMethod([UITabBar class], ptInsideSel);
    if (ptMethod) {
        IMP origPtInside = method_getImplementation(ptMethod);
        const char *ptEnc = method_getTypeEncoding(ptMethod);
        IMP newPtInside = imp_implementationWithBlock(^BOOL(UITabBar *selfBar, CGPoint point, UIEvent *event) {
            if (selfBar == gStyledBar && ZLModIsGlassEnabled() && !ZLModBarSupportsGenuineAppleLiquidGlass()) {
                UIView *backdrop = [selfBar viewWithTag:kZLModGlassBackdropTag];
                if ([backdrop isKindOfClass:[ZLModGlassBackdropView class]]) {
                    return CGRectContainsPoint(((ZLModGlassBackdropView *)backdrop).capsuleFrame, point);
                }
            }
            return origPtInside ? ((ZLModPointInsideFn)origPtInside)(selfBar, ptInsideSel, point, event) : NO;
        });
        if (newPtInside && ptEnc) {
            class_replaceMethod([UITabBar class], ptInsideSel, newPtInside, ptEnc);
        }
    }

    SEL itemPosSel = @selector(setItemPositioning:);
    Method itemPosMethod = class_getInstanceMethod([UITabBar class], itemPosSel);
    if (itemPosMethod) {
        IMP origItemPos = method_getImplementation(itemPosMethod);
        const char *itemPosEnc = method_getTypeEncoding(itemPosMethod);
        IMP newItemPos = imp_implementationWithBlock(^(UITabBar *selfBar, UITabBarItemPositioning pos) {
            if (selfBar == gStyledBar && ZLModIsGenuineAppleGlassActive()) {
                pos = UITabBarItemPositioningAutomatic;
            }
            if (origItemPos) ((ZLModV1Int)origItemPos)(selfBar, itemPosSel, (NSInteger)pos);
        });
        if (newItemPos && itemPosEnc) {
            class_replaceMethod([UITabBar class], itemPosSel, newItemPos, itemPosEnc);
        }
    }

    SEL applyBgSel = sel_registerName("_applyBackgroundWithImage:applicant:animated:");
    if (ZLModClassHasInstanceMethod([UITabBar class], applyBgSel)) {
        IMP origApplyBg = class_getMethodImplementation([UITabBar class], applyBgSel);
        if (ZLModReplaceMethod([UITabBar class], applyBgSel, 3, "v", ^(UITabBar *selfBar, id img, id applicant, BOOL animated) {
            if (selfBar == gStyledBar && ZLModIsGenuineAppleGlassActive()) {
                return;
            }
            if (origApplyBg) ((ZLModV3ObjObjBool)origApplyBg)(selfBar, applyBgSel, img, applicant, animated);
        })) {
            hooks++;
        }
    }

    SEL hideOldBadgeSel = sel_registerName("hideOldBadgeView");
    if (ZLModClassHasInstanceMethod([UITabBar class], hideOldBadgeSel)) {
        IMP origHideBadge = class_getMethodImplementation([UITabBar class], hideOldBadgeSel);
        if (ZLModReplaceMethod([UITabBar class], hideOldBadgeSel, 0, "v", ^(UITabBar *selfBar) {
            if (selfBar == gStyledBar && ZLModIsGenuineAppleGlassActive()) {
                return;
            }
            if (origHideBadge) ((ZLModV0)origHideBadge)(selfBar, hideOldBadgeSel);
        })) {
            hooks++;
        }
    }

    SEL iphoneBadgeSel = sel_registerName("updateBadgeWithUIInfoOnIphone:withBadgeValue:withType:");
    if (ZLModClassHasInstanceMethod([UITabBarItem class], iphoneBadgeSel)) {
        IMP origIphoneBadge = class_getMethodImplementation([UITabBarItem class], iphoneBadgeSel);
        if (ZLModReplaceMethod([UITabBarItem class], iphoneBadgeSel, 3, "v", ^(UITabBarItem *selfItem, id uiInfo, NSString *badgeValue, int badgeType) {
            objc_setAssociatedObject(selfItem, kZLModSavedRealBadgeHasValKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(selfItem, kZLModSavedRealBadgeValueKey,
                                     [badgeValue isKindOfClass:[NSString class]] ? [badgeValue copy] : nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(selfItem, kZLModSavedRealBadgeTypeKey, @(badgeType), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

            if (ZLModIsGenuineAppleGlassActive()) {
                SEL setTypeSel = sel_registerName("setZBadgeType:");
                if ([selfItem respondsToSelector:setTypeSel]) {
                    ((void (*)(id, SEL, int))objc_msgSend)(selfItem, setTypeSel, badgeType);
                }
                ZLModApplyNativeGlassToTabItem(selfItem);
                return;
            }
            if (origIphoneBadge) ((ZLModV3ObjObjInt)origIphoneBadge)(selfItem, iphoneBadgeSel, uiInfo, badgeValue, badgeType);
        })) {
            hooks++;
        }
    }

    // 4. ZaloTabBarViewController lifecycle & frame hooks
    SEL updateFrameSel = sel_registerName("updateTabbarFrame");
    if (ZLModClassHasInstanceMethod(tabCls, updateFrameSel)) {
        IMP origUpdateFrame = class_getMethodImplementation(tabCls, updateFrameSel);
        if (ZLModReplaceMethod(tabCls, updateFrameSel, 0, "v", ^(id selfObj) {
            gTabBarController = selfObj;
            if (ZLModIsGenuineAppleGlassActive()) {
                return;
            }
            if (origUpdateFrame) ((ZLModV0)origUpdateFrame)(selfObj, updateFrameSel);
        })) {
            hooks++;
        }
    }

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

    // Geometry/item-only sync in viewDidLayoutSubviews — NEVER mutate UITabBarAppearance here.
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

    // 5. ZTabbarProcessor hooks
    Class procCls = NSClassFromString(@"ZTabbarProcessor");
    if (procCls) {
        SEL updateBtnSel = sel_registerName("updateTabbarItemButton:withIconImage:withIconSelImage:atIndex:");
        if (ZLModClassHasInstanceMethod(procCls, updateBtnSel)) {
            IMP origUpdateBtn = class_getMethodImplementation(procCls, updateBtnSel);
            if (ZLModReplaceMethod(procCls, updateBtnSel, 4, "v", ^(id selfObj, id title, id iconImg, id iconSelImg, NSUInteger idx) {
                if (origUpdateBtn) ((ZLModV4ObjObjObjUInt)origUpdateBtn)(selfObj, updateBtnSel, title, iconImg, iconSelImg, idx);
                if (ZLModIsGenuineAppleGlassActive()) {
                    UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
                    if (bar && idx < bar.items.count) {
                        UITabBarItem *item = bar.items[idx];
                        if ([iconImg isKindOfClass:[UIImage class]]) {
                            objc_setAssociatedObject(item, kZLModSavedOrigImageKey, iconImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        }
                        if ([iconSelImg isKindOfClass:[UIImage class]]) {
                            objc_setAssociatedObject(item, kZLModSavedOrigSelImageKey, iconSelImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        }
                        ZLModApplyNativeGlassToTabItem(item);
                    }
                }
            })) {
                hooks++;
            }
        }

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

        SEL badgeSel = sel_registerName("refreshAllBadgeAllTabbar");
        if (ZLModClassHasInstanceMethod(procCls, badgeSel)) {
            IMP badgeOrig = class_getMethodImplementation(procCls, badgeSel);
            if (ZLModReplaceMethod(procCls, badgeSel, 0, "v", ^(id selfObj) {
                if (badgeOrig) ((ZLModV0)badgeOrig)(selfObj, badgeSel);
                if (!gApplying && [[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                    dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassSyncGeometryOnly(NO); });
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

    [[NSNotificationCenter defaultCenter] addObserverForName:ZLModThemeDidChangeNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(__unused NSNotification *note) {
        if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
            ZLModGlassSyncGeometryOnly(NO);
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
