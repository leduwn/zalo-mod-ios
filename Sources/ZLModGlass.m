// language: Objective-C, file: ZLModGlass.m, target: iOS 15.1+ (Zalo 26.10.x – 26.12.x, arm64)
// Pure Runtime Plist-Free Apple Liquid Glass Tab Bar (Build 19):
//   - Zero Info.plist modification required: works identically as a standalone injected dylib,
//     .deb tweak, or repackaged IPA while keeping UIDesignRequiresCompatibility = True untouched.
//   - Instant live ON/OFF toggle: turning Liquid Glass OFF in Zalo Mod settings immediately
//     restores 100% of Zalo's original rectangular Tab Bar without restarting the app.
//   - Genuine iOS 26+ UIGlassEffect platter paired with a pure GPU CALayer optical crystal-clear
//     water-droplet lens (ZLModLiquidLensView — zero nested UIVisualEffectView & isolated sibling
//     drop shadow so CABackdropLayer never breaks or turns white during tab drag/transitions!).
//   - Zero top gap & zero bottom footer bar across all 5 tabs (including Tab "Cá nhân"
//     ZSTabMeViewController even after popping back from Settings with hidesBottomBarWhenPushed).

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

typedef void (*ZLModV1Bool)(id, SEL, BOOL);
typedef void (*ZLModV0)(id, SEL);
typedef void (*ZLModV2Obj)(id, SEL, id, id);
typedef void (*ZLModV3ObjObjInt)(id, SEL, id, id, int);
typedef BOOL (*ZLModPointInsideFn)(id, SEL, CGPoint, UIEvent *);

static const NSInteger kZLModGlassBackdropTag = 0x5A4C474C; // 'ZLGL'
static const void *kZLModSavedEdgesAssocKey      = &kZLModSavedEdgesAssocKey;
static const void *kZLModSavedSafeAddAssocKey    = &kZLModSavedSafeAddAssocKey;
static const void *kZLModSavedInsetAssocKey      = &kZLModSavedInsetAssocKey;
static const void *kZLModSavedEdgeHiddenAssocKey = &kZLModSavedEdgeHiddenAssocKey;
static const void *kZLModSavedRealBadgeValueKey  = &kZLModSavedRealBadgeValueKey;
static const void *kZLModSavedRealBadgeHasValKey = &kZLModSavedRealBadgeHasValKey;
static const void *kZLModSavedRealBadgeTypeKey   = &kZLModSavedRealBadgeTypeKey;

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

static BOOL ZLModDeviceSupportsNativeUIGlassEffect(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) return NO;
    return (NSClassFromString(@"UIGlassEffect") != nil);
}

static BOOL ZLModIsGlassEnabled(void) {
    return [[ZLModPreferences shared] boolForKey:kZLModGlassTabBar];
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
    if (NSClassFromString(@"UIGlassEffect") != nil) {
        return @"Liquid Glass gốc iOS 26 (UIGlassEffect + Giọt nước nổi)";
    }
    return @"Thanh viên nang kính nổi (iOS 15–18)";
}

static void ZLModApplyCapsuleCornerConfiguration(UIView *view, CGFloat radius) {
    if (!view) return;
    view.layer.cornerRadius = radius;
    if (@available(iOS 13.0, *)) {
        view.layer.cornerCurve = kCACornerCurveCircular;
    }
    Class cornerCfgCls = NSClassFromString(@"UICornerConfiguration");
    SEL capCfgSel = sel_registerName("capsuleConfiguration");
    SEL setCornerCfgSel = sel_registerName("setCornerConfiguration:");
    if (cornerCfgCls && [cornerCfgCls respondsToSelector:capCfgSel] && [view respondsToSelector:setCornerCfgSel]) {
        @try {
            id capCfg = ((id (*)(id, SEL))objc_msgSend)(cornerCfgCls, capCfgSel);
            if (capCfg) ((void (*)(id, SEL, id))objc_msgSend)(view, setCornerCfgSel, capCfg);
        } @catch (__unused NSException *e) {}
    }
}

static UIVisualEffect *ZLModCreateUIGlassEffectWithStyle(NSInteger style, BOOL interactive) {
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (!glassCls || UIAccessibilityIsReduceTransparencyEnabled()) return nil;
    id glass = nil;
    SEL styleSel = sel_registerName("effectWithStyle:");
    if ([glassCls respondsToSelector:styleSel]) {
        @try {
            glass = ((id (*)(id, SEL, NSInteger))objc_msgSend)(glassCls, styleSel, style);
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
            @try { ((void (*)(id, SEL, BOOL))objc_msgSend)(glass, setInterSel, interactive); } @catch (__unused NSException *e) {}
        }
        return (UIVisualEffect *)glass;
    }
    return nil;
}

#pragma mark - Tab Item View (Crisp Apple Typography, Template Icons & Live Badges)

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
    CGFloat h = self.bounds.size.height;
    CGFloat iconSize = 23.5;
    CGFloat iconTop = (h >= 52.0) ? 6.0 : 4.5;
    CGFloat labelTop = (h >= 52.0) ? 33.0 : 29.5;
    _iconView.frame = CGRectMake(round((w - iconSize) * 0.5), iconTop, iconSize, iconSize);
    _titleLabel.frame = CGRectMake(2.0, labelTop, MAX(0.0, w - 4.0), 14.0);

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
                                           MAX(1.5, CGRectGetMinY(_iconView.frame) - 4.0),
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
    _titleLabel.font = [UIFont systemFontOfSize:10.2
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
    pop.values = @[@1.0, @1.15, @0.96, @1.02, @1.0];
    pop.keyTimes = @[@0.0, @0.32, @0.65, @0.85, @1.0];
    pop.duration = 0.34;
    pop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [_iconView.layer addAnimation:pop forKey:@"zlmod.icon.pop"];
}

@end

#pragma mark - Pure Optical CALayer Crystal Water-Droplet Lens (Zero White-Out During Scrubbing)

@interface ZLModLiquidLensView : UIView
@property (nonatomic, strong) UIView *clipView;
@property (nonatomic, strong) CAGradientLayer *meniscusGradient;
@property (nonatomic, strong) CAGradientLayer *rimGradient;
@property (nonatomic, strong) CAShapeLayer *rimMask;
- (void)applyCrystalPaletteForDark:(BOOL)isDark;
@end

@implementation ZLModLiquidLensView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;

        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowRadius = 10.0f;
        self.layer.shadowOffset = CGSizeMake(0.0, 3.0);

        _clipView = [[UIView alloc] initWithFrame:self.bounds];
        _clipView.userInteractionEnabled = NO;
        _clipView.clipsToBounds = YES;
        [self addSubview:_clipView];

        // Curved top convex water-droplet meniscus reflection
        _meniscusGradient = [CAGradientLayer layer];
        _meniscusGradient.startPoint = CGPointMake(0.5, 0.0);
        _meniscusGradient.endPoint = CGPointMake(0.5, 0.44);
        [_clipView.layer addSublayer:_meniscusGradient];

        // Diagonal optical refractive glass rim (icy cyan-white top-left -> clear -> prism glint bottom-right)
        _rimGradient = [CAGradientLayer layer];
        _rimGradient.startPoint = CGPointMake(0.12, 0.0);
        _rimGradient.endPoint = CGPointMake(0.88, 1.0);
        _rimGradient.locations = @[@0.0, @0.48, @1.0];

        _rimMask = [CAShapeLayer layer];
        _rimMask.fillColor = [UIColor clearColor].CGColor;
        _rimMask.strokeColor = [UIColor whiteColor].CGColor;
        _rimMask.lineWidth = 1.35f;
        _rimGradient.mask = _rimMask;
        [_clipView.layer addSublayer:_rimGradient];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (b.size.width <= 0.0 || b.size.height <= 0.0) return;
    CGFloat radius = b.size.height * 0.5;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _clipView.frame = b;
    ZLModApplyCapsuleCornerConfiguration(_clipView, radius);
    _meniscusGradient.frame = b;
    _rimGradient.frame = b;
    _rimMask.frame = b;
    CGRect rimRect = CGRectInset(b, 0.70, 0.70);
    _rimMask.path = [UIBezierPath bezierPathWithRoundedRect:rimRect
                                               cornerRadius:MAX(0.0, radius - 0.70)].CGPath;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:radius].CGPath;
    [CATransaction commit];
}

- (void)applyCrystalPaletteForDark:(BOOL)isDark {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (isDark) {
        // 92% pure crystal-transparent body — never turns white or muddy!
        _clipView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
        self.layer.shadowOpacity = 0.28f;
        _meniscusGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.22].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _rimGradient.colors = @[
            (id)[UIColor colorWithRed:0.86 green:0.96 blue:1.0 alpha:0.58].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.08].CGColor,
            (id)[UIColor colorWithRed:0.66 green:0.82 blue:1.0 alpha:0.42].CGColor,
        ];
    } else {
        // 95.5% pure crystal-transparent body — icons, text & chat rows stay 100% visible through the droplet!
        _clipView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.045];
        self.layer.shadowOpacity = 0.13f;
        _meniscusGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.34].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _rimGradient.colors = @[
            (id)[UIColor colorWithRed:0.92 green:0.98 blue:1.0 alpha:0.88].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.16].CGColor,
            (id)[UIColor colorWithRed:0.78 green:0.88 blue:1.0 alpha:0.68].CGColor,
        ];
    }
    [CATransaction commit];
}

@end

#pragma mark - Apple Liquid Glass Backdrop & Unclipped Bulging Water-Droplet View

@interface ZLModGlassBackdropView : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *capsuleShadowView;
@property (nonatomic, strong) UIView *shadowContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) CAGradientLayer *specularRimGradient;
@property (nonatomic, strong) CAShapeLayer *specularRimMask;
@property (nonatomic, strong) UIView *selectionLensView;
@property (nonatomic, strong) ZLModLiquidLensView *liftedDropletView;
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

        // Sibling shadow view placed strictly BEHIND _shadowContainer so _blurView's CABackdropLayer
        // NEVER inherits ancestor shadowOpacity or scale transforms (prevents UIVisualEffectView white-out!).
        _capsuleShadowView = [[UIView alloc] initWithFrame:CGRectZero];
        _capsuleShadowView.userInteractionEnabled = NO;
        _capsuleShadowView.backgroundColor = [UIColor clearColor];
        _capsuleShadowView.layer.shadowColor = [UIColor blackColor].CGColor;
        _capsuleShadowView.layer.shadowRadius = 18.0f;
        _capsuleShadowView.layer.shadowOffset = CGSizeMake(0.0, 6.0);
        [self addSubview:_capsuleShadowView];

        // Unclipped floating container (zero shadowOpacity, constant identity transform!)
        _shadowContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _shadowContainer.userInteractionEnabled = YES;
        _shadowContainer.clipsToBounds = NO;
        _shadowContainer.backgroundColor = [UIColor clearColor];
        [self addSubview:_shadowContainer];

        // 1. Base Platter: Genuine Apple UIGlassEffectStyleRegular (0) on iOS 26+, UltraThinMaterial on iOS 15–18
        UIVisualEffect *platterEffect = ZLModCreateUIGlassEffectWithStyle(0, YES);
        _usesNativeUIGlassEffect = (platterEffect != nil);
        if (!platterEffect) {
            platterEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        }

        _blurView = [[UIVisualEffectView alloc] initWithEffect:platterEffect];
        _blurView.userInteractionEnabled = NO;
        _blurView.clipsToBounds = YES;
        [_shadowContainer addSubview:_blurView];

        // 2. Resting Concentric Selection Pill (matches Apple's borderless soft tint capsule)
        _selectionLensView = [[UIView alloc] initWithFrame:CGRectZero];
        _selectionLensView.userInteractionEnabled = NO;
        [_blurView.contentView addSubview:_selectionLensView];

        // Specular rim for iOS 15–18 fallback (hidden on iOS 26+ where UIGlassEffect draws optical rim natively)
        _specularRimGradient = [CAGradientLayer layer];
        _specularRimGradient.startPoint = CGPointMake(0.25, 0.0);
        _specularRimGradient.endPoint = CGPointMake(0.75, 1.0);
        _specularRimGradient.locations = @[@0.0, @0.5, @1.0];

        _specularRimMask = [CAShapeLayer layer];
        _specularRimMask.fillColor = [UIColor clearColor].CGColor;
        _specularRimMask.strokeColor = [UIColor whiteColor].CGColor;
        _specularRimMask.lineWidth = 0.85f;
        _specularRimGradient.mask = _specularRimMask;
        [_blurView.contentView.layer addSublayer:_specularRimGradient];

        // 3. Tab Items Container (placed directly in _shadowContainer above _blurView)
        _itemsContainerView = [[UIView alloc] initWithFrame:CGRectZero];
        _itemsContainerView.userInteractionEnabled = NO;
        _itemsContainerView.clipsToBounds = NO;
        _itemsContainerView.backgroundColor = [UIColor clearColor];
        [_shadowContainer addSubview:_itemsContainerView];

        // 4. Lifted Interactive Crystal Water-Droplet Lens (pure CALayer optics — zero white backdrop bug!)
        _liftedDropletView = [[ZLModLiquidLensView alloc] initWithFrame:CGRectZero];
        _liftedDropletView.alpha = 0.0;
        [_shadowContainer insertSubview:_liftedDropletView aboveSubview:_itemsContainerView];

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
    return CGRectContainsPoint(CGRectInset(_shadowContainer.frame, -6.0, -8.0), point);
}

- (UIColor *)inactiveTabColorForDark:(BOOL)isDark {
    return isDark
        ? [UIColor colorWithWhite:0.96 alpha:0.92]
        : [UIColor colorWithWhite:0.08 alpha:0.90];
}

- (void)applyRestingLensAppearanceForDark:(BOOL)isDark {
    _selectionLensView.backgroundColor = isDark
        ? [UIColor colorWithWhite:1.0 alpha:0.13]
        : [UIColor colorWithWhite:0.0 alpha:0.062];
    _selectionLensView.layer.borderWidth = 0.0f;
    [_liftedDropletView applyCrystalPaletteForDark:isDark];
}

- (void)updateDynamicPaletteForce:(BOOL)force {
    BOOL wantNativeGlass = ZLModDeviceSupportsNativeUIGlassEffect();
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    NSInteger mode = (isDark ? 1 : 0) | (wantNativeGlass ? 2 : 0);
    if (!force && _appliedStyleMode == mode) return;
    _appliedStyleMode = mode;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    if (wantNativeGlass) {
        if (!_usesNativeUIGlassEffect) {
            UIVisualEffect *pe = ZLModCreateUIGlassEffectWithStyle(0, YES);
            if (pe) {
                _blurView.effect = pe;
                _usesNativeUIGlassEffect = YES;
            }
        }
        _capsuleShadowView.layer.shadowOpacity = isDark ? 0.28f : 0.08f;
        _blurView.layer.borderWidth = 0.0f;
        _specularRimGradient.hidden = YES;
    } else {
        _usesNativeUIGlassEffect = NO;
        if (isDark) {
            _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            _capsuleShadowView.layer.shadowOpacity = 0.34f;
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
            _capsuleShadowView.layer.shadowOpacity = 0.11f;
            _blurView.layer.borderWidth = 0.5f;
            _blurView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.62].CGColor;
            _specularRimGradient.hidden = NO;
            _specularRimGradient.colors = @[
                (id)[UIColor colorWithWhite:1.0 alpha:0.90].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.24].CGColor,
                (id)[UIColor colorWithWhite:1.0 alpha:0.72].CGColor,
            ];
        }
    }

    [self applyRestingLensAppearanceForDark:isDark];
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

- (CGRect)liftedDropletFrameForCenterX:(CGFloat)centerX count:(NSUInteger)count {
    CGFloat pillW = _blurView.bounds.size.width;
    CGFloat pillH = _blurView.bounds.size.height;
    CGFloat inset = 4.0;
    CGFloat slotW = MAX(60.0, pillW - inset * 2.0) / (CGFloat)MAX((NSUInteger)1, count);
    CGFloat dropW = slotW + 14.0;
    CGFloat dropH = pillH + 10.0; // Bulges 5pt above & 5pt below the 62pt capsule!
    CGFloat minX = -3.0;
    CGFloat maxX = MAX(minX, pillW - dropW + 3.0);
    CGFloat x = MIN(MAX(centerX - dropW * 0.5, minX), maxX);
    CGFloat y = (pillH - dropH) * 0.5;
    return CGRectMake(x, y, dropW, dropH);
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

    CGPoint pt = [gr locationInView:_shadowContainer];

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

        CGRect restingStart = (_currentSelectedIndex != NSNotFound && (NSUInteger)_currentSelectedIndex < count)
            ? [self concentricLensFrameForSlotIndex:(NSUInteger)_currentSelectedIndex count:count]
            : [self concentricLensFrameForSlotIndex:idx count:count];
        if (_liftedDropletView.alpha < 0.02) {
            _liftedDropletView.transform = CGAffineTransformIdentity;
            _liftedDropletView.frame = restingStart;
            [_liftedDropletView layoutIfNeeded];
        }

        CGRect targetDrop = [self liftedDropletFrameForCenterX:CGRectGetMidX([self concentricLensFrameForSlotIndex:idx count:count])
                                                         count:count];
        [UIView animateWithDuration:0.26
                              delay:0.0
             usingSpringWithDamping:0.74
              initialSpringVelocity:0.55
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_selectionLensView.alpha = 0.0;
            self->_liftedDropletView.alpha = 1.0;
            self->_liftedDropletView.transform = CGAffineTransformIdentity;
            self->_liftedDropletView.frame = targetDrop;
            [self->_liftedDropletView layoutIfNeeded];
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
            _currentSelectedIndex = (NSInteger)idx;
            [_feedbackGen selectionChanged];
            [_feedbackGen prepare];
            [self refreshItemSelectionColorsForIndex:idx];
            // Switch Zalo tab live while scrubbing across the capsule with synchronous suppression (zero white flash!)
            [self activateZaloTabAtIndex:idx];
        }

        CGRect dragDrop = [self liftedDropletFrameForCenterX:pt.x count:count];
        CGFloat stretchX = 1.0 + MIN(0.085, vx / 2400.0);
        CGFloat squashY = 1.0 - MIN(0.045, vx / 3400.0);

        [UIView animateWithDuration:0.10
                              delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_liftedDropletView.transform = CGAffineTransformIdentity;
            self->_liftedDropletView.frame = dragDrop;
            [self->_liftedDropletView layoutIfNeeded];
            self->_liftedDropletView.transform = CGAffineTransformMakeScale(stretchX, squashY);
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

        [self refreshItemSelectionColorsForIndex:finalIdx];
        if (finalIdx < _itemViews.count) {
            [_itemViews[finalIdx] playSelectionBounce];
        }

        CGRect snapFrame = [self concentricLensFrameForSlotIndex:finalIdx count:count];
        CGFloat snapRadius = snapFrame.size.height * 0.5;
        _selectionLensView.frame = snapFrame;
        ZLModApplyCapsuleCornerConfiguration(_selectionLensView, snapRadius);

        [UIView animateWithDuration:0.36
                              delay:0.0
             usingSpringWithDamping:0.78
              initialSpringVelocity:0.50
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_liftedDropletView.transform = CGAffineTransformIdentity;
            self->_liftedDropletView.frame = snapFrame;
            [self->_liftedDropletView layoutIfNeeded];
            self->_liftedDropletView.alpha = 0.0;
            self->_selectionLensView.alpha = 1.0;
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

    if ([tabVC isKindOfClass:[UITabBarController class]] && ((UITabBarController *)tabVC).selectedIndex == idx) {
        return;
    }

    SEL changeSel = sel_registerName("changeSelectedTabIndex:");
    if (tabVC && [tabVC respondsToSelector:changeSel]) {
        @try {
            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(tabVC, changeSel, idx);
            bar.backgroundColor = [UIColor clearColor];
            bar.barTintColor = [UIColor clearColor];
            for (UIView *sub in bar.subviews) {
                if (sub != self) sub.alpha = 0.0;
            }
            if (bar.subviews.lastObject != self) [bar bringSubviewToFront:self];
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
    bar.backgroundColor = [UIColor clearColor];
    bar.barTintColor = [UIColor clearColor];
    for (UIView *sub in bar.subviews) {
        if (sub != self) sub.alpha = 0.0;
    }
    if (bar.subviews.lastObject != self) [bar bringSubviewToFront:self];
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
        if (sub == self) continue;
        NSString *cls = NSStringFromClass([sub class]);
        if ([cls containsString:@"Badge"] && !sub.hidden) {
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

    // Exact Apple iOS 26 UITabBar capsule geometry: 20pt horizontal margin, 62pt tall stadium capsule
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
        _capsuleShadowView.frame = pillFrame;
        _blurView.frame = _shadowContainer.bounds;
        _itemsContainerView.frame = _shadowContainer.bounds;
        ZLModApplyCapsuleCornerConfiguration(_blurView, radius);
        _capsuleShadowView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_capsuleShadowView.bounds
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
            ZLModApplyCapsuleCornerConfiguration(self->_selectionLensView, lensRadius);
        } completion:nil];
    } else {
        _selectionLensView.transform = CGAffineTransformIdentity;
        _selectionLensView.frame = targetLensFrame;
        ZLModApplyCapsuleCornerConfiguration(_selectionLensView, lensRadius);
    }
}

@end

#pragma mark - TabBar Discovery & Glitch-Free Bottom-Only Underflow (Zero Top Gap & Zero Bottom Bar)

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
    if (suppressed) {
        bar.backgroundColor = [UIColor clearColor];
        bar.barTintColor = [UIColor clearColor];
    }
    UIView *backdrop = nil;
    for (UIView *sub in bar.subviews) {
        if (sub.tag == kZLModGlassBackdropTag) {
            backdrop = sub;
            continue;
        }
        sub.alpha = suppressed ? 0.0 : 1.0;
        if ([NSStringFromClass([sub class]) containsString:@"TabBarButton"]) {
            sub.userInteractionEnabled = !suppressed;
        }
    }
    if (suppressed && backdrop && bar.subviews.lastObject != backdrop) {
        [bar bringSubviewToFront:backdrop];
    }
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

static void ZLModSetScrollEdgePocketHidden(UIScrollView *sv, BOOL hidePocket) {
    SEL bottomEdgeSel = sel_registerName("bottomEdgeEffect");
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
        } @catch (__unused NSException *e) {}
    }
}

static void ZLModAdjustScrollViewsInRootView(UIView *root, BOOL glassEnabled, NSUInteger depth) {
    if (!root || depth > 8) return;
    if (glassEnabled && root.superview && depth > 0 && depth <= 4) {
        CGFloat parentH = root.superview.bounds.size.height;
        CGFloat curMaxY = CGRectGetMaxY(root.frame);
        if (parentH > 200.0 && root.frame.size.width > 240.0 &&
            curMaxY < parentH - 8.0 && curMaxY > parentH - 135.0) {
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

static BOOL gInTabMeSafeAreaSync = NO;

static void ZLModSyncSingleRootTabVCUnderflow(UIViewController *rootVC, BOOL enabled) {
    if (!rootVC || gInTabMeSafeAreaSync) return;
    gInTabMeSafeAreaSync = YES;
    @try {
        NSNumber *savedEdges = objc_getAssociatedObject(rootVC, kZLModSavedEdgesAssocKey);
        NSValue *savedSafeAdd = objc_getAssociatedObject(rootVC, kZLModSavedSafeAddAssocKey);

        if (enabled) {
            if (!savedEdges) {
                objc_setAssociatedObject(rootVC, kZLModSavedEdgesAssocKey,
                                         @(rootVC.edgesForExtendedLayout),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }

            // Preserve UIRectEdgeTop & extendedLayoutIncludesOpaqueBars 100% untouched so Zalo's
            // opaque blue UXNavigationBar never shifts or adds any top gap; add ONLY UIRectEdgeBottom!
            UIRectEdge baseEdges = savedEdges ? (UIRectEdge)savedEdges.unsignedIntegerValue : rootVC.edgesForExtendedLayout;
            UIRectEdge desiredEdges = baseEdges | UIRectEdgeBottom;
            if (rootVC.edgesForExtendedLayout != desiredEdges) {
                rootVC.edgesForExtendedLayout = desiredEdges;
            }

            if (rootVC.isViewLoaded) {
                UINavigationController *nav = rootVC.navigationController;
                BOOL isTopOfNav = (!nav || nav.topViewController == rootVC);
                if (isTopOfNav && rootVC.view.superview) {
                    CGRect vf = rootVC.view.frame;
                    CGFloat targetH = rootVC.view.superview.bounds.size.height - vf.origin.y;
                    if (targetH > 120.0 && vf.size.height < targetH - 0.5 && vf.size.height > targetH - 135.0) {
                        vf.size.height = targetH;
                        rootVC.view.frame = vf;
                        [rootVC.view setNeedsLayout];
                    }
                }

                // Tab "Cá nhân" (ZSTabMeViewController): cancel ONLY bottom safeAreaInset (including
                // when safeAreaInsets.bottom jumps from 34pt -> 83pt after popping back from Settings!)
                // so FZIContainerView extends seamlessly all the way to the screen bottom with zero slab.
                if (@available(iOS 11.0, *)) {
                    if (ZLModIsZInstantSafeAreaPinnedVC(rootVC)) {
                        if (!savedSafeAdd) {
                            objc_setAssociatedObject(rootVC, kZLModSavedSafeAddAssocKey,
                                                     [NSValue valueWithUIEdgeInsets:rootVC.additionalSafeAreaInsets],
                                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        }
                        UIEdgeInsets curAdd = rootVC.additionalSafeAreaInsets;
                        CGFloat rawSystemSafeBottom = rootVC.view.safeAreaInsets.bottom - curAdd.bottom;
                        if (rawSystemSafeBottom > 1.0) {
                            CGFloat desiredAddBottom = -rawSystemSafeBottom;
                            if (fabs(curAdd.bottom - desiredAddBottom) > 0.5) {
                                UIEdgeInsets newAdd = curAdd;
                                newAdd.bottom = desiredAddBottom;
                                rootVC.additionalSafeAreaInsets = newAdd;
                            }
                        }
                        id fzi = ZLModSafeObjectProperty(rootVC, sel_registerName("fziContainerView"));
                        if ([fzi isKindOfClass:[UIView class]]) {
                            UIView *fziView = (UIView *)fzi;
                            if (isTopOfNav && !CGRectEqualToRect(fziView.frame, rootVC.view.bounds)) {
                                fziView.frame = rootVC.view.bounds;
                            }
                            [fziView setNeedsLayout];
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
            if (@available(iOS 11.0, *)) {
                if (savedSafeAdd) {
                    rootVC.additionalSafeAreaInsets = [savedSafeAdd UIEdgeInsetsValue];
                    objc_setAssociatedObject(rootVC, kZLModSavedSafeAddAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
            if (rootVC.isViewLoaded) {
                ZLModAdjustScrollViewsInRootView(rootVC.view, NO, 0);
                id fzi = ZLModSafeObjectProperty(rootVC, sel_registerName("fziContainerView"));
                if ([fzi isKindOfClass:[UIView class]]) {
                    [(UIView *)fzi setNeedsLayout];
                }
                [rootVC.view setNeedsLayout];
            }
        }
    } @finally {
        gInTabMeSafeAreaSync = NO;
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
        }
        if (!rootVC) continue;
        ZLModSyncSingleRootTabVCUnderflow(rootVC, enabled);
    }
}

#pragma mark - Apply, Sync & Instant Clean Restore to Stock Zalo TabBar

static BOOL gApplying = NO;

static void ZLModGlassSyncGeometryOnly(BOOL animated) {
    UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
    if (!bar) return;
    UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
        ? (UIViewController *)gTabBarController
        : nil;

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

            BOOL isDark = (bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
            UIColor *stockBarBg = isDark
                ? [UIColor colorWithRed:0.11 green:0.11 blue:0.12 alpha:1.0]
                : [UIColor whiteColor];

            if (gSavedAppearanceValid) {
                bar.translucent = gSavedTranslucent;
                bar.clipsToBounds = gSavedClipsToBounds;
                bar.itemPositioning = gSavedItemPositioning;
                bar.tintColor = gSavedTintColor;
                bar.unselectedItemTintColor = gSavedUnselectedTintColor;
                bar.backgroundImage = gSavedBackgroundImage;
                bar.shadowImage = gSavedShadowImage;
                bar.barTintColor = gSavedBarTintColor ?: stockBarBg;
                bar.backgroundColor = gSavedBackgroundColor ?: stockBarBg;
                if (gSavedStandard && (gSavedStandard.backgroundEffect != nil ||
                                       gSavedStandard.backgroundColor != nil ||
                                       gSavedStandard.backgroundImage != nil)) {
                    bar.standardAppearance = gSavedStandard;
                    if (@available(iOS 15.0, *)) {
                        bar.scrollEdgeAppearance = gSavedScrollEdge ?: gSavedStandard;
                    }
                } else {
                    UITabBarAppearance *opaqueApp = [[UITabBarAppearance alloc] init];
                    [opaqueApp configureWithOpaqueBackground];
                    opaqueApp.backgroundColor = stockBarBg;
                    bar.standardAppearance = opaqueApp;
                    if (@available(iOS 15.0, *)) {
                        bar.scrollEdgeAppearance = opaqueApp;
                    }
                }
            } else {
                bar.translucent = NO;
                bar.backgroundImage = nil;
                bar.shadowImage = nil;
                bar.barTintColor = stockBarBg;
                bar.backgroundColor = stockBarBg;
                UITabBarAppearance *opaqueApp = [[UITabBarAppearance alloc] init];
                [opaqueApp configureWithOpaqueBackground];
                opaqueApp.backgroundColor = stockBarBg;
                bar.standardAppearance = opaqueApp;
                if (@available(iOS 15.0, *)) {
                    bar.scrollEdgeAppearance = opaqueApp;
                }
            }

            Class procCls = NSClassFromString(@"ZTabbarProcessor");
            SEL sharedSel = sel_registerName("sharedInstance");
            if (procCls && [procCls respondsToSelector:sharedSel]) {
                id proc = ((id (*)(id, SEL))objc_msgSend)(procCls, sharedSel);
                SEL defThemeSel = sel_registerName("updateDefaultThemeTabbar");
                if (proc && [proc respondsToSelector:defThemeSel]) {
                    ((ZLModV0)objc_msgSend)(proc, defThemeSel);
                }
                SEL updateSel = sel_registerName("updateThemeTabbar");
                if (proc && [proc respondsToSelector:updateSel]) {
                    ((ZLModV0)objc_msgSend)(proc, updateSel);
                }
                SEL badgeSel = sel_registerName("refreshAllBadgeAllTabbar");
                if (proc && [proc respondsToSelector:badgeSel]) {
                    ((ZLModV0)objc_msgSend)(proc, badgeSel);
                }
            }

            if (tabVC) {
                ZLModExpandTabContentUnderflow(tabVC, bar, NO);
                SEL frameSel = sel_registerName("updateTabbarFrame");
                if ([tabVC respondsToSelector:frameSel]) {
                    ((ZLModV0)objc_msgSend)(tabVC, frameSel);
                }
                [tabVC.view setNeedsLayout];
                [tabVC.view layoutIfNeeded];
            }

            ZLModSetNativeTabSubviewsSuppressed(bar, NO);
            [bar setNeedsLayout];
            [bar layoutIfNeeded];
            ZLMOD_LOG(@"stock Zalo TabBar restored");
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
            [tabVC.view setNeedsLayout];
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
        ZLMOD_LOG(@"Liquid Glass TabBar applied (%@)", ZLModGlassMaterialDescription());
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

    // 1. Complete ZSTabMeViewController lifecycle + safe-area + ZInstant hooks (eliminates Tab "Cá nhân" bar!)
    Class tabMeCls = NSClassFromString(@"ZSTabMeViewController");
    if (tabMeCls) {
        SEL tabMeWillAppearSel = sel_registerName("viewWillAppear:");
        if (ZLModClassHasInstanceMethod(tabMeCls, tabMeWillAppearSel)) {
            IMP origWillAppear = class_getMethodImplementation(tabMeCls, tabMeWillAppearSel);
            if (ZLModReplaceMethod(tabMeCls, tabMeWillAppearSel, 1, "v", ^(UIViewController *selfVC, BOOL animated) {
                if (origWillAppear) ((ZLModV1Bool)origWillAppear)(selfVC, tabMeWillAppearSel, animated);
                if (ZLModIsRootTabContentViewController(selfVC)) {
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, ZLModIsGlassEnabled());
                }
            })) {
                hooks++;
            }
        }

        SEL tabMeDidAppearSel = sel_registerName("viewDidAppear:");
        if (ZLModClassHasInstanceMethod(tabMeCls, tabMeDidAppearSel)) {
            IMP origDidAppear = class_getMethodImplementation(tabMeCls, tabMeDidAppearSel);
            if (ZLModReplaceMethod(tabMeCls, tabMeDidAppearSel, 1, "v", ^(UIViewController *selfVC, BOOL animated) {
                if (origDidAppear) ((ZLModV1Bool)origDidAppear)(selfVC, tabMeDidAppearSel, animated);
                if (ZLModIsRootTabContentViewController(selfVC)) {
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, ZLModIsGlassEnabled());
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
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, YES);
                }
            })) {
                hooks++;
            }
        }

        SEL fziLayoutSel = sel_registerName("fziTabMeContainerView:didLayout:");
        if (ZLModClassHasInstanceMethod(tabMeCls, fziLayoutSel)) {
            IMP origFziLayout = class_getMethodImplementation(tabMeCls, fziLayoutSel);
            if (ZLModReplaceMethod(tabMeCls, fziLayoutSel, 2, "v", ^(UIViewController *selfVC, id container, id info) {
                if (origFziLayout) ((ZLModV2Obj)origFziLayout)(selfVC, fziLayoutSel, container, info);
                if (ZLModIsGlassEnabled() && ZLModIsRootTabContentViewController(selfVC)) {
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, YES);
                }
            })) {
                hooks++;
            }
        }

        // Catch safeAreaInsets.bottom jumping from 34pt -> 83pt right after popping back from Settings!
        SEL safeChangedSel = @selector(viewSafeAreaInsetsDidChange);
        Method safeMethod = class_getInstanceMethod(tabMeCls, safeChangedSel);
        if (safeMethod) {
            IMP origSafe = method_getImplementation(safeMethod);
            const char *safeEnc = method_getTypeEncoding(safeMethod);
            IMP newSafe = imp_implementationWithBlock(^(UIViewController *selfVC) {
                if (origSafe) ((ZLModV0)origSafe)(selfVC, safeChangedSel);
                if (ZLModIsGlassEnabled() && ZLModIsRootTabContentViewController(selfVC)) {
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, YES);
                }
            });
            if (newSafe && safeEnc) {
                if (!class_addMethod(tabMeCls, safeChangedSel, newSafe, safeEnc)) {
                    method_setImplementation(safeMethod, newSafe);
                }
                hooks++;
            }
        }
    }

    // 2. UITabBar hit-testing & UITabBarItem real badge capture
    SEL ptInsideSel = @selector(pointInside:withEvent:);
    Method ptMethod = class_getInstanceMethod([UITabBar class], ptInsideSel);
    if (ptMethod) {
        IMP origPtInside = method_getImplementation(ptMethod);
        const char *ptEnc = method_getTypeEncoding(ptMethod);
        IMP newPtInside = imp_implementationWithBlock(^BOOL(UITabBar *selfBar, CGPoint point, UIEvent *event) {
            if (selfBar == gStyledBar && ZLModIsGlassEnabled()) {
                UIView *backdrop = [selfBar viewWithTag:kZLModGlassBackdropTag];
                if ([backdrop isKindOfClass:[ZLModGlassBackdropView class]]) {
                    return CGRectContainsPoint(CGRectInset(((ZLModGlassBackdropView *)backdrop).capsuleFrame, -6.0, -8.0), point);
                }
            }
            return origPtInside ? ((ZLModPointInsideFn)origPtInside)(selfBar, ptInsideSel, point, event) : NO;
        });
        if (newPtInside && ptEnc) {
            class_replaceMethod([UITabBar class], ptInsideSel, newPtInside, ptEnc);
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
            if (origIphoneBadge) ((ZLModV3ObjObjInt)origIphoneBadge)(selfItem, iphoneBadgeSel, uiInfo, badgeValue, badgeType);
            if (!gApplying && ZLModIsGlassEnabled()) {
                dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassSyncGeometryOnly(NO); });
            }
        })) {
            hooks++;
        }
    }

    // 3. ZaloTabBarViewController lifecycle & geometry hooks
    SEL appearSel = sel_registerName("viewDidAppear:");
    if (ZLModClassHasInstanceMethod(tabCls, appearSel)) {
        IMP appearOrig = class_getMethodImplementation(tabCls, appearSel);
        if (ZLModReplaceMethod(tabCls, appearSel, 1, "v", ^(id selfObj, BOOL animated) {
            if (appearOrig) ((ZLModV1Bool)appearOrig)(selfObj, appearSel, animated);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassApply(); });
            } else if (gStyledBar != nil) {
                dispatch_async(dispatch_get_main_queue(), ^{ ZLModGlassRemove(); });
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
            } else if (gStyledBar != nil) {
                ZLModGlassRemove();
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
                UITabBar *bar = [tabBar isKindOfClass:[UITabBar class]] ? (UITabBar *)tabBar : gStyledBar;
                if (bar) ZLModSetNativeTabSubviewsSuppressed(bar, YES);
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
            if (setIdxOrig) ((void (*)(id, SEL, NSUInteger))setIdxOrig)(selfObj, setIdxSel, idx);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
                if (bar) ZLModSetNativeTabSubviewsSuppressed(bar, YES);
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
            if (changeIdxOrig) ((void (*)(id, SEL, NSUInteger))changeIdxOrig)(selfObj, changeIdxSel, idx);
            gTabBarController = selfObj;
            if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
                UITabBar *bar = gStyledBar ?: ZLModLocateZaloTabBar();
                if (bar) ZLModSetNativeTabSubviewsSuppressed(bar, YES);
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

    // 4. ZTabbarProcessor hooks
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
