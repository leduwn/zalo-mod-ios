// language: Objective-C, file: ZLModGlass.m, target: iOS 15.1+ (Zalo 26.10.02 & 26.11.01, arm64)
// Native Apple iOS 26 Liquid Glass Floating Tab Bar:
//   1. Adopts real GPU UIGlassEffect + UICornerConfiguration.capsuleConfiguration on iOS 26+
//      (graceful Chrome blur + 1pt specular rim fallback on iOS 15–18).
//   2. Replaces Zalo's rigid full-width UITabBarButtons with precision concentric
//      ZLModGlassTabItemViews inside the floating stadium capsule (0.0pt misalignment)
//      mirroring live icons, titles, and unread badges/dots from ZTabbarProcessor.
//   3. Interactive fluid physics: touch-down bloom, continuous finger drag-scrubbing with
//      velocity stretch & selection haptics, and spring snap + icon bounce on release.
//   4. Eliminates Zalo's 83pt opaque bottom footer slab by unlocking UIRectEdgeBottom on
//      root tab view controllers and passing touches outside the capsule through to content.

#import "ZLMod.h"
#import <QuartzCore/QuartzCore.h>

typedef void (*ZLModV1Bool)(id, SEL, BOOL);
typedef void (*ZLModV0)(id, SEL);
typedef void (*ZLModV1UInt)(id, SEL, NSUInteger);
typedef void (*ZLModV2Obj)(id, SEL, id, id);
typedef BOOL (*ZLModPointInsideFn)(id, SEL, CGPoint, UIEvent *);

static const NSInteger kZLModGlassBackdropTag = 0x5A4C474C; // 'ZLGL'
static const void *kZLModSavedEdgesAssocKey   = &kZLModSavedEdgesAssocKey;
static const void *kZLModSavedOpaqueAssocKey  = &kZLModSavedOpaqueAssocKey;
static const void *kZLModSavedInsetAssocKey   = &kZLModSavedInsetAssocKey;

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
    return @"Hiệu ứng kính mờ nổi chuẩn iOS 26";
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

#pragma mark - Native iOS 26 Liquid Glass Capsule & Interactive Lens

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
                glass = ((id (*)(id, SEL, NSInteger))objc_msgSend)(glassCls, styleSel, 0);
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
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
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
        _shadowContainer.layer.shadowRadius = 18.0f;
        _shadowContainer.layer.shadowOffset = CGSizeMake(0.0, 6.0);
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
        _specularRimGradient.startPoint = CGPointMake(0.3, 0.0);
        _specularRimGradient.endPoint = CGPointMake(0.7, 1.0);
        _specularRimGradient.locations = @[@0.0, @0.5, @1.0];

        _specularRimMask = [CAShapeLayer layer];
        _specularRimMask.fillColor = [UIColor clearColor].CGColor;
        _specularRimMask.strokeColor = [UIColor whiteColor].CGColor;
        _specularRimMask.lineWidth = 1.0f;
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
        ? [UIColor colorWithWhite:0.93 alpha:0.92]
        : [UIColor colorWithWhite:0.12 alpha:0.86];
}

- (UIColor *)restingLensColorForDark:(BOOL)isDark {
    return isDark
        ? [UIColor colorWithWhite:0.0 alpha:0.48]
        : [UIColor colorWithWhite:0.0 alpha:0.075];
}

- (UIColor *)interactiveLensColorForDark:(BOOL)isDark {
    return isDark
        ? [UIColor colorWithWhite:1.0 alpha:0.16]
        : [UIColor colorWithWhite:1.0 alpha:0.78];
}

- (void)updateDynamicPaletteForce:(BOOL)force {
    BOOL isDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    NSInteger mode = isDark ? 1 : 0;
    if (!force && _appliedStyleMode == mode) return;
    _appliedStyleMode = mode;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    if (_usesNativeUIGlassEffect) {
        // Real iOS 26 UIGlassEffect handles refractive backdrop & edge dispersion natively on GPU
        _surfaceTintView.backgroundColor = isDark
            ? [UIColor colorWithWhite:0.06 alpha:0.18]
            : [UIColor clearColor];
        _shadowContainer.layer.shadowOpacity = isDark ? 0.36f : 0.12f;
        _blurView.layer.borderWidth = 0.0f;
        _specularRimGradient.hidden = YES;
    } else if (isDark) {
        _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
        _surfaceTintView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.42];
        _shadowContainer.layer.shadowOpacity = 0.42f;
        _blurView.layer.borderWidth = 0.5f;
        _blurView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
        _specularRimGradient.hidden = NO;
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.24].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.18].CGColor,
        ];
    } else {
        _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialLight];
        _surfaceTintView.backgroundColor = [UIColor colorWithWhite:0.95 alpha:0.36];
        _shadowContainer.layer.shadowOpacity = 0.14f;
        _blurView.layer.borderWidth = 0.5f;
        _blurView.layer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.09].CGColor;
        _specularRimGradient.hidden = NO;
        _specularRimGradient.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.90].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.35].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.76].CGColor,
        ];
    }

    if (!_isInteracting) {
        _selectionLensView.backgroundColor = [self restingLensColorForDark:isDark];
    }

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
            self->_selectionLensView.transform = CGAffineTransformMakeScale(1.06, 1.05);
            self->_selectionLensView.backgroundColor = [self interactiveLensColorForDark:isDark];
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
        CGFloat stretchX = 1.06 + MIN(0.07, vx / 2600.0);
        CGFloat squashY = 1.05 - MIN(0.04, vx / 3600.0);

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
            self->_selectionLensView.backgroundColor = [self restingLensColorForDark:isDark];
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

    // Collect badge text / red-dot status from both UITabBarItem and Zalo's TabbarBadgeView subviews
    NSMutableArray<NSString *> *badgeTexts = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<NSNumber *> *badgeDots = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) {
        NSString *bv = items[i].badgeValue;
        [badgeTexts addObject:(bv.length > 0) ? bv : @""];
        [badgeDots addObject:@NO];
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
            } else if (sub.bounds.size.width > 0.0 && sub.bounds.size.width <= 16.0) {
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

#pragma mark - TabBar Discovery & Full-Screen Underflow (Zero Bottom Footer Slab!)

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

// Hides Zalo's legacy _UIBarBackground, UITabBarButtons, and raw badge views via alpha=0
// (preserving sub.hidden so ZTabbarProcessor's badge visibility flags remain readable).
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

static void ZLModAdjustScrollViewsInRootView(UIView *root, BOOL glassEnabled, NSUInteger depth) {
    if (!root || depth > 3) return;
    if (glassEnabled && root.superview && depth > 0) {
        CGFloat parentH = root.superview.bounds.size.height;
        CGFloat curMaxY = CGRectGetMaxY(root.frame);
        if (parentH > 200.0 && root.frame.size.width > 240.0 &&
            curMaxY < parentH - 10.0 && curMaxY > parentH - 125.0) {
            CGRect rf = root.frame;
            rf.size.height = parentH - rf.origin.y;
            root.frame = rf;
        }
    }
    if ([root isKindOfClass:[UIScrollView class]]) {
        UIScrollView *sv = (UIScrollView *)root;
        // Only adjust vertical full-width main scrollViews/tableViews
        if (sv.bounds.size.width > 240.0 && sv.bounds.size.height > 200.0) {
            NSNumber *savedBottom = objc_getAssociatedObject(sv, kZLModSavedInsetAssocKey);
            if (glassEnabled) {
                if (!savedBottom) {
                    objc_setAssociatedObject(sv, kZLModSavedInsetAssocKey,
                                             @(sv.contentInset.bottom),
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (sv.contentInset.bottom < 86.0) {
                    UIEdgeInsets ins = sv.contentInset;
                    ins.bottom = 86.0;
                    sv.contentInset = ins;
                }
            } else if (savedBottom) {
                UIEdgeInsets ins = sv.contentInset;
                ins.bottom = savedBottom.doubleValue;
                sv.contentInset = ins;
                objc_setAssociatedObject(sv, kZLModSavedInsetAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            return;
        }
    }
    for (UIView *sub in root.subviews) {
        ZLModAdjustScrollViewsInRootView(sub, glassEnabled, depth + 1);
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
                sub.frame.size.height < fullHeight &&
                sub.frame.size.height > fullHeight - 130.0) {
                CGRect f = sub.frame;
                f.size.height = fullHeight;
                sub.frame = f;
            }
            ZLModExpandContainerViewsToFullHeight(sub, skipBar, fullHeight, depth + 1);
        }
    }
}

// Unlocks UIRectEdgeBottom on every root tab ViewController (overriding UXViewController's
// setEdgesForExtendedLayout:0) and stretches wrapper/root views to full screen height so
// Zalo's 83pt opaque bottom footer bar completely disappears behind the floating glass capsule.
static void ZLModExpandTabContentUnderflow(UIViewController *tabVC, UITabBar *bar, BOOL enabled) {
    if (![tabVC isKindOfClass:[UIViewController class]] || !tabVC.isViewLoaded || !bar) return;
    CGRect fullBounds = tabVC.view.bounds;
    if (fullBounds.size.height <= 0.0) return;

    if (enabled) {
        ZLModExpandContainerViewsToFullHeight(tabVC.view, bar, fullBounds.size.height, 0);
    }

    if (![tabVC isKindOfClass:[UITabBarController class]]) return;
    for (UIViewController *child in ((UITabBarController *)tabVC).viewControllers) {
        child.extendedLayoutIncludesOpaqueBars = enabled;
        UIViewController *rootVC = child;
        BOOL onRootScreen = YES;
        if ([child isKindOfClass:[UINavigationController class]]) {
            UINavigationController *nav = (UINavigationController *)child;
            if (enabled && nav.isViewLoaded) {
                if (nav.view.frame.size.height < fullBounds.size.height &&
                    nav.view.frame.size.height > fullBounds.size.height - 130.0) {
                    nav.view.frame = fullBounds;
                }
                ZLModExpandContainerViewsToFullHeight(nav.view, bar, fullBounds.size.height, 0);
            }
            rootVC = nav.viewControllers.firstObject;
            onRootScreen = (nav.viewControllers.count == 1);
        }
        if (!rootVC) continue;

        NSNumber *savedEdges = objc_getAssociatedObject(rootVC, kZLModSavedEdgesAssocKey);
        NSNumber *savedOpaque = objc_getAssociatedObject(rootVC, kZLModSavedOpaqueAssocKey);
        if (enabled) {
            if (!savedEdges) {
                objc_setAssociatedObject(rootVC, kZLModSavedEdgesAssocKey,
                                         @(rootVC.edgesForExtendedLayout),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(rootVC, kZLModSavedOpaqueAssocKey,
                                         @(rootVC.extendedLayoutIncludesOpaqueBars),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            rootVC.edgesForExtendedLayout = (rootVC.edgesForExtendedLayout | UIRectEdgeBottom);
            rootVC.extendedLayoutIncludesOpaqueBars = YES;

            if (onRootScreen && rootVC.isViewLoaded && rootVC.view.superview) {
                CGRect vf = rootVC.view.frame;
                CGFloat targetH = rootVC.view.superview.bounds.size.height - vf.origin.y;
                if (targetH > 120.0 && vf.size.height < targetH && vf.size.height > targetH - 130.0) {
                    vf.size.height = targetH;
                    rootVC.view.frame = vf;
                    [rootVC.view setNeedsLayout];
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
            if (rootVC.isViewLoaded) {
                ZLModAdjustScrollViewsInRootView(rootVC.view, NO, 0);
                [rootVC.view setNeedsLayout];
            }
        }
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
        ZLMOD_LOG(@"glass appearance applied (nativeUIGlass=%d)", backdrop.usesNativeUIGlassEffect);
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
