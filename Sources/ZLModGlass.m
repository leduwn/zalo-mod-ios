// language: Objective-C, file: ZLModGlass.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Self-Contained Crystal-Clear Liquid Glass Floating Tab Bar (100% standalone dylib — zero IPA plist edits):
//   1. Adopts real iOS 26+ GPU UIGlassEffect with UIGlassEffectStyleClear (style = 1) +
//      UICornerConfiguration.capsuleConfiguration for crystal-clear see-through refraction
//      (graceful UltraThinMaterial fallback on iOS 15–18), with zero milky/opaque fill.
//   2. Replaces Zalo's rigid full-width UITabBarButtons with precision concentric
//      ZLModGlassTabItemViews inside the floating stadium capsule (0.0pt misalignment),
//      mirroring live icons, titles, and real unread counts/dots from ZTabbarProcessor.
//   3. Translucent refractive glass selection droplet: smooth touch-down bloom, continuous
//      finger drag-scrubbing with velocity stretch & selection haptics, and spring snap.
//   4. Eliminates Zalo's 83pt bottom footer slab across ALL 5 tabs (including ZSTabMeViewController
//      ZInstant cards via bottom-only additionalSafeAreaInsets compensation, never touching top edge).

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

typedef void (*ZLModV1Bool)(id, SEL, BOOL);
typedef void (*ZLModV0)(id, SEL);
typedef void (*ZLModV1UInt)(id, SEL, NSUInteger);
typedef void (*ZLModV2Obj)(id, SEL, id, id);
typedef void (*ZLModV3ObjObjInt)(id, SEL, id, id, int);
typedef BOOL (*ZLModPointInsideFn)(id, SEL, CGPoint, UIEvent *);

static const NSInteger kZLModGlassBackdropTag = 0x5A4C474C; // 'ZLGL'
static const void *kZLModSavedEdgesAssocKey        = &kZLModSavedEdgesAssocKey;
static const void *kZLModSavedOpaqueAssocKey       = &kZLModSavedOpaqueAssocKey;
static const void *kZLModSavedSafeAddAssocKey      = &kZLModSavedSafeAddAssocKey;
static const void *kZLModSavedInsetAssocKey        = &kZLModSavedInsetAssocKey;
static const void *kZLModSavedRealBadgeValueKey    = &kZLModSavedRealBadgeValueKey;
static const void *kZLModSavedRealBadgeHasValKey   = &kZLModSavedRealBadgeHasValKey;
static const void *kZLModSavedRealBadgeTypeKey     = &kZLModSavedRealBadgeTypeKey;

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
    return @"Kính trong suốt Liquid Glass chuẩn iOS 26";
}

#pragma mark - Precision Concentric Tab Slot View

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
        _badgeLabel.backgroundColor = [UIColor colorWithRed:1.0 green:0.231 blue:0.188 alpha:1.0];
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

#pragma mark - Crystal-Clear Liquid Glass Capsule & Translucent Droplet Lens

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
                // UIGlassEffectStyleClear = 1: crystal-clear see-through Liquid Glass
                // (avoids the milky frosted opacity of UIGlassEffectStyleRegular = 0).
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

- (UIColor *)activeTabColorForDark:(BOOL)isDark {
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
    return isDark
        ? [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0]
        : [UIColor colorWithRed:0.0 green:0.408 blue:1.0 alpha:1.0];
}

- (UIColor *)inactiveTabColorForDark:(BOOL)isDark {
    return isDark
        ? [UIColor colorWithWhite:0.95 alpha:0.92]
        : [UIColor colorWithWhite:0.10 alpha:0.88];
}

- (void)applyLensAppearanceInteractive:(BOOL)interactive isDark:(BOOL)isDark {
    if (interactive) {
        // Crystal-clear lifted water-droplet sheen (transparent interior + crisp refractive rim)
        _selectionLensView.backgroundColor = isDark
            ? [UIColor colorWithWhite:1.0 alpha:0.15]
            : [UIColor colorWithWhite:1.0 alpha:0.20];
        _selectionLensView.layer.borderWidth = 1.0f;
        _selectionLensView.layer.borderColor = (isDark
            ? [UIColor colorWithWhite:1.0 alpha:0.42]
            : [UIColor colorWithWhite:1.0 alpha:0.88]).CGColor;
    } else {
        // Subtle see-through glass well at rest (never opaque white or heavy gray)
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

    // Zero milky fill: keep surfaceTintView 100% clear so background photos & text shine through.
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
    UIColor *activeColor = [self activeTabColorForDark:isDark];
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

#pragma mark - Fluid Touch, Drag-Scrubbing & Haptic Selection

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

        // Lift translucent water-droplet lens above icons while finger is down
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

#pragma mark - Live Item, Badge & Geometry Sync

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

    if (!CGRectEqualToRect(self.frame, bounds)) {
        self.frame = bounds;
    }

    [self updateDynamicPaletteForce:NO];

    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = tabBar.safeAreaInsets;
    }

    // Native Apple iOS 26 UITabBar capsule geometry:
    // 20pt horizontal screen margin, 62pt tall stadium capsule sitting ~8pt above Home Indicator.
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

    if (_isInteracting) {
        return;
    }

    NSUInteger selIdx = [self resolvedSelectedIndexForTabBar:tabBar tabBarController:tabVC itemCount:count];
    [self refreshItemSelectionColorsForIndex:selIdx];

    CGRect targetLensFrame = [self concentricLensFrameForSlotIndex:selIdx count:count];
    CGFloat lensRadius = targetLensFrame.size.height * 0.5;

    BOOL shouldAnimate = animated && (_currentSelectedIndex != NSNotFound) &&
                         (_selectionLensView.frame.size.width > 0.0);
    BOOL indexChanged = (_currentSelectedIndex != (NSInteger)selIdx);
    _currentSelectedIndex = (NSInteger)selIdx;

    if (CGRectEqualToRect(_selectionLensView.frame, targetLensFrame)) {
        return;
    }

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

#pragma mark - TabBar Discovery & Full-Screen Bottom-Only Underflow (Zero Bottom Footer Slab!)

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
            NSNumber *savedBottom = objc_getAssociatedObject(sv, kZLModSavedInsetAssocKey);
            if (glassEnabled) {
                if (!savedBottom) {
                    objc_setAssociatedObject(sv, kZLModSavedInsetAssocKey,
                                             @(sv.contentInset.bottom),
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (sv.contentInset.bottom < 94.0) {
                    UIEdgeInsets ins = sv.contentInset;
                    ins.bottom = 94.0;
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

        // CRITICAL: Extend ONLY UIRectEdgeBottom — NEVER enable UIRectEdgeTop over Zalo's opaque
        // blue navigation bar, preventing any top gap on ZSTabMeViewController or other tabs!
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

            // Tab "Cá nhân" (ZSTabMeViewController) embeds _TtC5TabMe16FZIContainerView whose
            // internal ZInstant scrollView is pinned to safeAreaLayoutGuide.bottomAnchor (inset 83pt
            // by UITabBarController). Compensate ONLY bottom safeAreaInset (never top!) so white
            // cards extend seamlessly behind the transparent glass Tab Bar to the screen bottom.
            if (@available(iOS 11.0, *)) {
                if (ZLModIsZInstantSafeAreaPinnedVC(rootVC)) {
                    if (!savedSafeAdd) {
                        objc_setAssociatedObject(rootVC, kZLModSavedSafeAddAssocKey,
                                                 [NSValue valueWithUIEdgeInsets:rootVC.additionalSafeAreaInsets],
                                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    CGFloat rawSystemSafeBottom = rootVC.view.safeAreaInsets.bottom - rootVC.additionalSafeAreaInsets.bottom;
                    if (rawSystemSafeBottom > 1.0) {
                        CGFloat desiredAddBottom = -rawSystemSafeBottom;
                        if (fabs(rootVC.additionalSafeAreaInsets.bottom - desiredAddBottom) > 0.5) {
                            UIEdgeInsets add = rootVC.additionalSafeAreaInsets;
                            add.bottom = desiredAddBottom;
                            rootVC.additionalSafeAreaInsets = add;
                        }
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
        if (child.extendedLayoutIncludesOpaqueBars != enabled) {
            child.extendedLayoutIncludesOpaqueBars = enabled;
        }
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
    ZLModSetNativeTabSubviewsSuppressed(bar, YES);
    UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
        ? (UIViewController *)gTabBarController
        : nil;
    if (tabVC) {
        ZLModExpandTabContentUnderflow(tabVC, bar, YES);
    }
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
            if (backdrop) {
                [backdrop removeFromSuperview];
            }
            ZLModSetNativeTabSubviewsSuppressed(bar, NO);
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
            if (tabVC) {
                ZLModExpandTabContentUnderflow(tabVC, bar, NO);
                [tabVC.view setNeedsLayout];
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

        UIViewController *tabVC = [gTabBarController isKindOfClass:[UIViewController class]]
            ? (UIViewController *)gTabBarController
            : nil;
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
        ZLMOD_LOG(@"clear liquid glass applied (nativeUIGlass=%d)", backdrop.usesNativeUIGlassEffect);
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

    // Pass touches outside the floating capsule through to the scrolling list underneath
    SEL ptInsideSel = @selector(pointInside:withEvent:);
    Method ptMethod = class_getInstanceMethod([UITabBar class], ptInsideSel);
    if (ptMethod) {
        IMP origPtInside = method_getImplementation(ptMethod);
        const char *ptEnc = method_getTypeEncoding(ptMethod);
        IMP newPtInside = imp_implementationWithBlock(^BOOL(UITabBar *selfBar, CGPoint point, UIEvent *event) {
            if (selfBar == gStyledBar && [[ZLModPreferences shared] boolForKey:kZLModGlassTabBar]) {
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

    // Record real unread counts/dots before Zalo clears UITabBarItem.badgeValue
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
        })) {
            hooks++;
        }
    }

    // Ensure Tab "Cá nhân" (ZSTabMeViewController) expands bottom ZInstant cards cleanly on lazy load
    Class tabMeCls = NSClassFromString(@"ZSTabMeViewController");
    if (tabMeCls) {
        SEL tabMeAppearSel = sel_registerName("viewWillAppear:");
        if (ZLModClassHasInstanceMethod(tabMeCls, tabMeAppearSel)) {
            IMP origTabMeAppear = class_getMethodImplementation(tabMeCls, tabMeAppearSel);
            if (ZLModReplaceMethod(tabMeCls, tabMeAppearSel, 1, "v", ^(UIViewController *selfVC, BOOL animated) {
                if (origTabMeAppear) ((ZLModV1Bool)origTabMeAppear)(selfVC, tabMeAppearSel, animated);
                if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar] && ZLModIsRootTabContentViewController(selfVC)) {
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
                if ([[ZLModPreferences shared] boolForKey:kZLModGlassTabBar] && ZLModIsRootTabContentViewController(selfVC)) {
                    ZLModSyncSingleRootTabVCUnderflow(selfVC, YES, YES);
                }
            })) {
                hooks++;
            }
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
