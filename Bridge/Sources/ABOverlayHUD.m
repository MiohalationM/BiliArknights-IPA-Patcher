// Ultra-light Apple-native minimal login tag, system-style pure-white micro edge handle,
// temporary snooze/hide, passive summon gestures, and frosted Control Center console UI.
#import "ABOverlayHUD.h"
#import "ABBridge.h"
#import "ABProfileStore.h"
#import "ABTweaks.h"
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <math.h>

#pragma mark - Apple-Native Neutral Glass Palette & Icon Helpers

static UIColor *ABColorGlassVeil(CGFloat alpha) {
    return [UIColor colorWithRed:0.085 green:0.092 blue:0.108 alpha:alpha];
}
static UIColor *ABColorCardSurface(CGFloat alpha) {
    return [UIColor colorWithWhite:1.0 alpha:alpha];
}
static UIColor *ABColorRecessed(CGFloat alpha) {
    return [UIColor colorWithWhite:0.0 alpha:alpha];
}
static UIColor *ABColorSelectedFill(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.17];
}
static UIColor *ABColorSoftBlue(CGFloat alpha) {
    // Restrained iOS system sky/blue — no neon glow or harsh saturated outlines.
    return [UIColor colorWithRed:0.320 green:0.720 blue:0.955 alpha:alpha];
}
static UIColor *ABColorOfficialDot(CGFloat alpha) {
    return [UIColor colorWithWhite:0.94 alpha:alpha];
}
static UIColor *ABColorAmber(CGFloat alpha) {
    return [UIColor colorWithRed:0.960 green:0.745 blue:0.300 alpha:alpha];
}
static UIColor *ABColorDanger(CGFloat alpha) {
    return [UIColor colorWithRed:0.950 green:0.380 blue:0.380 alpha:alpha];
}
static UIColor *ABColorTextPrimary(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.96];
}
static UIColor *ABColorTextSecondary(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.60];
}
static UIColor *ABColorTextMuted(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.40];
}

static UIImage *ABSymbolImage(NSString *name, CGFloat ptSize, UIImageSymbolWeight weight) {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:ptSize weight:weight];
    return [UIImage systemImageNamed:name withConfiguration:cfg];
}

static void ABApplyContinuousCorners(CALayer *layer, CGFloat radius) {
    layer.cornerRadius = radius;
    layer.cornerCurve = kCACornerCurveContinuous;
}

static void ABHapticSelection(void) {
    UISelectionFeedbackGenerator *gen = [UISelectionFeedbackGenerator new];
    [gen selectionChanged];
}

static void ABHapticImpact(UIImpactFeedbackStyle style) {
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
    [gen impactOccurred];
}

static NSString *ABSummonGestureShortHint(ABSummonGestureMode mode) {
    switch (mode) {
        case ABSummonGestureTopCenterTripleTap:
            return @"顶部正中连点 3 下呼出";
        case ABSummonGestureTopCornersSequence:
            return @"先点左上角再点右上角呼出";
        case ABSummonGestureThreeFingerOnly:
            return @"三指长按 0.75 秒呼出";
    }
    return @"顶部正中连点 3 下呼出";
}

#pragma mark - Tactile HUD Button (with expanded hit area for micro edge bar)

@interface ABHUDButton : UIButton
@property(nonatomic) BOOL pressScaleEnabled;
@property(nonatomic) UIEdgeInsets hitOutsets;
@end

@implementation ABHUDButton

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _pressScaleEnabled = YES;
    _hitOutsets = UIEdgeInsetsZero;
    return self;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (UIEdgeInsetsEqualToEdgeInsets(self.hitOutsets, UIEdgeInsetsZero)) {
        return [super pointInside:point withEvent:event];
    }
    CGRect expanded = UIEdgeInsetsInsetRect(self.bounds, self.hitOutsets);
    return CGRectContainsPoint(expanded, point);
}

- (void)setHighlighted:(BOOL)highlighted {
    BOOL changed = (self.isHighlighted != highlighted);
    [super setHighlighted:highlighted];
    if (!changed || !self.pressScaleEnabled) return;
    [UIView animateWithDuration:(highlighted ? 0.08 : 0.16)
                          delay:0.0
                        options:(UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState)
                     animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.965, 0.965) : CGAffineTransformIdentity;
        self.alpha = highlighted ? 0.78 : (self.enabled ? 1.0 : 0.34);
    } completion:nil];
}

@end

#pragma mark - Passive Window Tap Observer (NEVER cancels or delays Unity touches)

@interface ABPassiveSummonObserver : UIGestureRecognizer
@property(nonatomic, copy, nullable) void (^onQuickTap)(CGPoint locationInWindow, CFTimeInterval timestamp);
@property(nonatomic) BOOL trackingSingleTouch;
@property(nonatomic) CGPoint touchStartPoint;
@property(nonatomic) CFTimeInterval touchStartTime;
@end

@implementation ABPassiveSummonObserver

- (instancetype)initWithTarget:(id)target action:(SEL)action {
    self = [super initWithTarget:target action:action];
    if (!self) return nil;
    self.cancelsTouchesInView = NO;
    self.delaysTouchesBegan = NO;
    self.delaysTouchesEnded = NO;
    return self;
}

- (void)reset {
    [super reset];
    self.trackingSingleTouch = NO;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (touches.count != 1 || event.allTouches.count != 1) {
        self.trackingSingleTouch = NO;
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    UITouch *t = touches.anyObject;
    self.trackingSingleTouch = YES;
    self.touchStartPoint = [t locationInView:self.view];
    self.touchStartTime = CACurrentMediaTime();
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    if (!self.trackingSingleTouch) return;
    UITouch *t = touches.anyObject;
    CGPoint p = [t locationInView:self.view];
    if (hypot(p.x - self.touchStartPoint.x, p.y - self.touchStartPoint.y) > 24.0) {
        self.trackingSingleTouch = NO;
        self.state = UIGestureRecognizerStateFailed;
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    if (self.trackingSingleTouch && touches.count == 1) {
        UITouch *t = touches.anyObject;
        CGPoint endPt = [t locationInView:self.view];
        CFTimeInterval now = CACurrentMediaTime();
        BOOL shortTap = (now - self.touchStartTime) <= 0.36;
        BOOL smallMove = hypot(endPt.x - self.touchStartPoint.x, endPt.y - self.touchStartPoint.y) <= 24.0;
        if (shortTap && smallMove && self.onQuickTap) {
            self.onQuickTap(endPt, now);
        }
    }
    self.trackingSingleTouch = NO;
    self.state = UIGestureRecognizerStateFailed;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    self.trackingSingleTouch = NO;
    self.state = UIGestureRecognizerStateFailed;
}

@end

typedef NS_ENUM(NSInteger, ABControlTag) {
    ABTagSwitchThermal = 1001,
    ABTagSwitchFPSBadge = 1002,
    ABTagSwitchHomeIndicator = 1003,
    ABTagSwitchAudioMix = 1004,
    ABTagSwitchMuteGame = 1005,
    ABTagSwitchKeepAwake = 1006,
    ABTagSwitchAFKReduceFPS = 1007,
    ABTagFPSBase = 2000,
    ABTagDisplayModeBase = 3000,
    ABTagPresetBase = 4000,
    ABTagSummonGestureBase = 5000,
    ABTagSnoozeBase = 6000,
};

@interface ABOverlayHUD () <UIGestureRecognizerDelegate>
@property(nonatomic, weak, nullable) UIWindow *window;

// Minimal floating entry:
// - Pre-login: ultra-thin frosted mini tag (66x26, zero neon)
// - In-game EdgeDock: pure-white system micro edge handle (3.5x40, zero box/border)
@property(nonatomic, strong, nullable) ABHUDButton *triggerButton;
@property(nonatomic, strong, nullable) UIView *tagSurface;
@property(nonatomic, strong, nullable) UIView *tagDot;
@property(nonatomic, strong, nullable) UILabel *tagTitle;
@property(nonatomic, strong, nullable) UIImageView *tagChevron;
@property(nonatomic, strong, nullable) UIView *edgeHandleBar;
@property(nonatomic, strong, nullable) UILongPressGestureRecognizer *triggerLongPress;
@property(nonatomic, strong, nullable) UILongPressGestureRecognizer *threeFingerSummon;
@property(nonatomic, strong, nullable) ABPassiveSummonObserver *passiveTapObserver;
@property(nonatomic) NSUInteger idleDimSequence;
@property(nonatomic) BOOL triggerIdleDimmed;

// Temporary hide / snooze (memory-only; never locks user out across restarts)
@property(nonatomic) BOOL tempHideForSession;
@property(nonatomic) double tempHideUntilMonotonic;
@property(nonatomic) BOOL lastRenderedTempHidden;

// Passive summon tap tracking
@property(nonatomic, strong) NSMutableArray<NSNumber *> *topCenterTapTimes;
@property(nonatomic) CFTimeInterval cornerStep1Time;

// Visual hotspot guide overlay
@property(nonatomic, strong, nullable) UIView *summonGuideOverlay;
@property(nonatomic) NSUInteger summonGuideSequence;

// Console modal (Apple Control Center thin frosted glass)
@property(nonatomic, strong, nullable) UIControl *backdropView;
@property(nonatomic, strong, nullable) UIView *consolePanel;
@property(nonatomic, strong, nullable) UIView *consoleSurface;
@property(nonatomic, strong, nullable) UIVisualEffectView *consoleBlur;
@property(nonatomic, strong, nullable) UIView *contentContainer;
@property(nonatomic, weak, nullable) UIScrollView *activeScrollView;
@property(nonatomic, strong, nullable) UIControl *snoozePopoverBackdrop;
@property(nonatomic, strong, nullable) UIView *snoozePopoverCard;
@property(nonatomic, strong, nullable) UILabel *toastLabel;

@property(nonatomic, readwrite) BOOL consoleOpen;
@property(nonatomic) NSInteger selectedTab;
@property(nonatomic) CGFloat savedScrollYTab0;
@property(nonatomic) CGFloat savedScrollYTab1;
@property(nonatomic) BOOL isDragging;
@property(nonatomic) CGPoint dragStartOrigin;
@property(nonatomic) BOOL suppressNextTap;

@property(nonatomic) ABOverlayVisualState lastVisualState;
@property(nonatomic) BOOL lastRenderedBili;
@property(nonatomic) BOOL lastRenderedCanSwitch;
@property(nonatomic) BOOL lastRenderedDockRight;
@property(nonatomic) BOOL hasRenderedTrigger;
@property(nonatomic) CGRect lastWindowBounds;
@property(nonatomic) UIEdgeInsets lastSafeInsets;
@property(nonatomic) NSUInteger toastSequence;
@end

@implementation ABOverlayHUD

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _lastVisualState = ABOverlayVisualStateHidden;
    _topCenterTapTimes = [NSMutableArray array];
    return self;
}

#pragma mark - Temporary Hide Helpers

- (BOOL)isTemporarilyHiddenNow {
    return ABIsTemporarilyHidden(self.tempHideForSession ? true : false,
                                 self.tempHideUntilMonotonic,
                                 CACurrentMediaTime()) ? YES : NO;
}

- (NSString *)temporaryHideStatusBadgeText {
    if (self.tempHideForSession) {
        return @"本次已隐藏";
    }
    double rem = self.tempHideUntilMonotonic - CACurrentMediaTime();
    if (rem > 0.0) {
        NSInteger mins = (NSInteger)ceil(rem / 60.0);
        return [NSString stringWithFormat:@"已隐藏 %ldm", (long)MAX(1, mins)];
    }
    return @"";
}

#pragma mark - Window Mounting & Geometry

- (void)attachToWindow:(UIWindow *)window {
    if (!window) return;
    if (self.window != window) {
        [self closeConsoleAnimated:NO];
        if (self.threeFingerSummon && self.window) {
            [self.window removeGestureRecognizer:self.threeFingerSummon];
        }
        if (self.passiveTapObserver && self.window) {
            [self.window removeGestureRecognizer:self.passiveTapObserver];
        }
        [self.summonGuideOverlay removeFromSuperview];
        self.summonGuideOverlay = nil;

        self.window = window;
        [self buildTriggerIfNeeded];
        if (!ABIsPureChannelOnlyMode()) {
            [self installWindowSummonRecognizersOnWindow:window];
        }
        [window addSubview:self.triggerButton];
        self.lastWindowBounds = CGRectZero;
        [self bumpTriggerActivityAndScheduleIdleDim];
    }
    if (self.triggerButton && self.triggerButton.superview != window) {
        [window addSubview:self.triggerButton];
    }

    BOOL layoutChanged = !CGRectEqualToRect(self.lastWindowBounds, window.bounds) ||
                         !UIEdgeInsetsEqualToEdgeInsets(self.lastSafeInsets, window.safeAreaInsets);
    if (layoutChanged) {
        self.lastWindowBounds = window.bounds;
        self.lastSafeInsets = window.safeAreaInsets;
        if (!self.isDragging) {
            [self applyTriggerFrameAnimated:NO];
        }
        if (self.consoleOpen && self.consolePanel) {
            [self dismissSnoozePopoverAnimated:NO];
            self.backdropView.frame = window.bounds;
            CGRect pf = [self targetConsoleFrameInWindow:window];
            self.consolePanel.frame = pf;
            self.consolePanel.layer.shadowPath =
                [UIBezierPath bezierPathWithRoundedRect:self.consolePanel.bounds cornerRadius:20.0].CGPath;
            self.consoleSurface.frame = self.consolePanel.bounds;
            self.consoleBlur.frame = self.consoleSurface.bounds;
            self.contentContainer.frame = self.consoleSurface.bounds;
            [self rebuildConsoleContents];
        }
    }
    [self syncStateNow];
}

- (void)installWindowSummonRecognizersOnWindow:(UIWindow *)window {
    UILongPressGestureRecognizer *rec = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                      action:@selector(onThreeFingerSummon:)];
    rec.numberOfTouchesRequired = 3;
    rec.minimumPressDuration = 0.75;
    rec.allowableMovement = 28.0;
    rec.cancelsTouchesInView = NO;
    rec.delaysTouchesBegan = NO;
    rec.delaysTouchesEnded = NO;
    rec.delegate = self;
    [window addGestureRecognizer:rec];
    self.threeFingerSummon = rec;

    ABPassiveSummonObserver *tapObs = [[ABPassiveSummonObserver alloc] initWithTarget:nil action:NULL];
    tapObs.delegate = self;
    __weak typeof(self) weakSelf = self;
    tapObs.onQuickTap = ^(CGPoint loc, CFTimeInterval ts) {
        [weakSelf handlePassiveTapAtPoint:loc timestamp:ts];
    };
    [window addGestureRecognizer:tapObs];
    self.passiveTapObserver = tapObs;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    if (gestureRecognizer == self.threeFingerSummon || otherGestureRecognizer == self.threeFingerSummon ||
        gestureRecognizer == self.passiveTapObserver || otherGestureRecognizer == self.passiveTapObserver ||
        gestureRecognizer == self.triggerLongPress || otherGestureRecognizer == self.triggerLongPress) {
        return YES;
    }
    return NO;
}

#pragma mark - Passive Summon Zone Detection

- (CGRect)topCenterSummonRectInWindow:(UIWindow *)window {
    UIEdgeInsets inset = window.safeAreaInsets;
    CGFloat winW = CGRectGetWidth(window.bounds);
    CGFloat zoneW = MIN(MAX(winW * 0.34, 150.0), 260.0);
    CGFloat zoneH = MAX(inset.top + 46.0, 56.0);
    return CGRectMake(floor((winW - zoneW) * 0.5), 0.0, floor(zoneW), floor(zoneH));
}

- (CGRect)topLeftSummonRectInWindow:(UIWindow *)window {
    UIEdgeInsets inset = window.safeAreaInsets;
    CGFloat zoneW = MAX(inset.left + 76.0, 92.0);
    CGFloat zoneH = MAX(inset.top + 66.0, 76.0);
    return CGRectMake(0.0, 0.0, floor(zoneW), floor(zoneH));
}

- (CGRect)topRightSummonRectInWindow:(UIWindow *)window {
    UIEdgeInsets inset = window.safeAreaInsets;
    CGFloat winW = CGRectGetWidth(window.bounds);
    CGFloat zoneW = MAX(inset.right + 76.0, 92.0);
    CGFloat zoneH = MAX(inset.top + 66.0, 76.0);
    return CGRectMake(floor(winW - zoneW), 0.0, floor(zoneW), floor(zoneH));
}

- (void)handlePassiveTapAtPoint:(CGPoint)pt timestamp:(CFTimeInterval)now {
    if (ABIsPureChannelOnlyMode()) return;
    UIWindow *window = self.window;
    if (!window || self.consoleOpen || [ABTweaks sharedTweaks].afkMaskActive) return;
    if (!ABCanSummonConsoleNow() || ABWindowHasPresentedModal(window)) return;

    ABSummonGestureMode mode = [ABProfileStore sharedStore].summonGestureMode;
    if (mode == ABSummonGestureThreeFingerOnly) return;

    if (mode == ABSummonGestureTopCenterTripleTap) {
        CGRect zone = [self topCenterSummonRectInWindow:window];
        if (!CGRectContainsPoint(zone, pt)) {
            [self.topCenterTapTimes removeAllObjects];
            return;
        }
        NSMutableArray<NSNumber *> *recent = [NSMutableArray array];
        for (NSNumber *n in self.topCenterTapTimes) {
            if ((now - n.doubleValue) <= 1.2) {
                [recent addObject:n];
            }
        }
        [recent addObject:@(now)];
        self.topCenterTapTimes = recent;
        if (recent.count >= 3) {
            [self.topCenterTapTimes removeAllObjects];
            ABHapticImpact(UIImpactFeedbackStyleMedium);
            [self openConsole];
        }
        return;
    }

    if (mode == ABSummonGestureTopCornersSequence) {
        CGRect leftZone = [self topLeftSummonRectInWindow:window];
        CGRect rightZone = [self topRightSummonRectInWindow:window];
        if (CGRectContainsPoint(leftZone, pt)) {
            self.cornerStep1Time = now;
            return;
        }
        if (CGRectContainsPoint(rightZone, pt) &&
            self.cornerStep1Time > 0.0 &&
            (now - self.cornerStep1Time) <= 1.25) {
            self.cornerStep1Time = 0.0;
            ABHapticImpact(UIImpactFeedbackStyleMedium);
            [self openConsole];
            return;
        }
        self.cornerStep1Time = 0.0;
    }
}

#pragma mark - Visual Summon Hotspot Guide (Refined Frosted Glass Pills)

- (UIView *)makeFrostedGuidePillWithFrame:(CGRect)frame text:(NSString *)text {
    UIView *pill = [[UIView alloc] initWithFrame:frame];
    pill.clipsToBounds = YES;
    ABApplyContinuousCorners(pill.layer, floor(CGRectGetHeight(frame) * 0.5));
    pill.layer.borderWidth = 0.75;
    pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.28].CGColor;

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    blur.frame = pill.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [pill addSubview:blur];

    UIView *veil = [[UIView alloc] initWithFrame:pill.bounds];
    veil.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    veil.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.42];
    [pill addSubview:veil];

    UILabel *lbl = [[UILabel alloc] initWithFrame:pill.bounds];
    lbl.text = text;
    lbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    lbl.textColor = ABColorTextPrimary();
    lbl.textAlignment = NSTextAlignmentCenter;
    [pill addSubview:lbl];
    return pill;
}

- (void)showSummonGuideOverlayWithBanner:(nullable NSString *)banner {
    UIWindow *window = self.window;
    if (!window) return;

    [self.summonGuideOverlay removeFromSuperview];
    NSUInteger seq = ++self.summonGuideSequence;

    UIView *overlay = [[UIView alloc] initWithFrame:window.bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    overlay.userInteractionEnabled = NO;
    overlay.alpha = 0.0;

    ABSummonGestureMode mode = [ABProfileStore sharedStore].summonGestureMode;
    UIEdgeInsets inset = window.safeAreaInsets;
    CGFloat winW = CGRectGetWidth(window.bounds);
    CGFloat winH = CGRectGetHeight(window.bounds);

    if (mode == ABSummonGestureTopCenterTripleTap) {
        CGFloat pillW = 196.0;
        CGFloat pillH = 30.0;
        CGFloat pillY = MAX(inset.top + 8.0, 10.0);
        UIView *zonePill = [self makeFrostedGuidePillWithFrame:CGRectMake(floor((winW - pillW) * 0.5), pillY, pillW, pillH)
                                                          text:@"顶部正中 · 连点 3 下呼出"];
        [overlay addSubview:zonePill];
    } else if (mode == ABSummonGestureTopCornersSequence) {
        CGFloat topY = MAX(inset.top + 10.0, 12.0);
        CGFloat lx = MAX(inset.left + 10.0, 16.0);
        CGFloat rx = winW - MAX(inset.right + 10.0, 16.0) - 88.0;
        [overlay addSubview:[self makeFrostedGuidePillWithFrame:CGRectMake(lx, topY, 88.0, 30.0) text:@"① 先点这里"]];
        [overlay addSubview:[self makeFrostedGuidePillWithFrame:CGRectMake(rx, topY, 88.0, 30.0) text:@"② 再点这里"]];
    } else {
        CGFloat pillW = 196.0;
        UIView *hint = [self makeFrostedGuidePillWithFrame:CGRectMake(floor((winW - pillW) * 0.5), MAX(inset.top + 10.0, 12.0), pillW, 30.0)
                                                      text:@"三指长按 0.75 秒呼出"];
        [overlay addSubview:hint];
    }

    if (banner.length > 0) {
        UILabel *measure = [[UILabel alloc] initWithFrame:CGRectZero];
        measure.text = banner;
        measure.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
        CGSize fit = [measure sizeThatFits:CGSizeMake(winW - 48.0, 30.0)];
        CGFloat bw = MIN(winW - 36.0, ceil(fit.width) + 28.0);
        CGRect bf = CGRectMake(floor((winW - bw) * 0.5),
                               floor(winH - MAX(inset.bottom + 20.0, 28.0) - 32.0),
                               floor(bw),
                               32.0);
        [overlay addSubview:[self makeFrostedGuidePillWithFrame:bf text:banner]];
    }

    [window addSubview:overlay];
    [window bringSubviewToFront:overlay];
    self.summonGuideOverlay = overlay;

    [UIView animateWithDuration:0.20 animations:^{
        overlay.alpha = 1.0;
    }];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || s.summonGuideSequence != seq) return;
        UIView *old = s.summonGuideOverlay;
        [UIView animateWithDuration:0.35 animations:^{
            old.alpha = 0.0;
        } completion:^(__unused BOOL finished) {
            if (s.summonGuideOverlay == old) {
                s.summonGuideOverlay = nil;
            }
            [old removeFromSuperview];
        }];
    });
}

#pragma mark - Minimal Login Tag & System Pure-White Edge Handle

- (void)buildTriggerIfNeeded {
    if (self.triggerButton) return;

    ABHUDButton *btn = [[ABHUDButton alloc] initWithFrame:CGRectMake(0.0, 0.0, 66.0, 26.0)];
    btn.backgroundColor = UIColor.clearColor;
    btn.clipsToBounds = NO;
    // Explicit tap/pan/hide animations manage trigger alpha & transform; disable generic press-highlight fighting them.
    btn.pressScaleEnabled = NO;

    // 1. Pre-login ultra-thin frosted tag (66x26, zero neon, light as a system status pill)
    UIView *tagSurface = [[UIView alloc] initWithFrame:btn.bounds];
    tagSurface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tagSurface.userInteractionEnabled = NO;
    tagSurface.clipsToBounds = YES;
    tagSurface.layer.borderWidth = 0.5;
    tagSurface.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    ABApplyContinuousCorners(tagSurface.layer, 13.0);
    [btn addSubview:tagSurface];

    UIVisualEffectView *tagBlur = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    tagBlur.frame = tagSurface.bounds;
    tagBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tagBlur.userInteractionEnabled = NO;
    [tagSurface addSubview:tagBlur];

    UIView *tagVeil = [[UIView alloc] initWithFrame:tagSurface.bounds];
    tagVeil.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tagVeil.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.14];
    tagVeil.userInteractionEnabled = NO;
    [tagSurface addSubview:tagVeil];

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(10.0, 10.75, 4.5, 4.5)];
    dot.layer.cornerRadius = 2.25;
    dot.userInteractionEnabled = NO;
    [tagSurface addSubview:dot];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(17.5, 0.0, 30.0, 26.0)];
    title.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    title.textColor = [UIColor colorWithWhite:1.0 alpha:0.92];
    title.textAlignment = NSTextAlignmentCenter;
    title.userInteractionEnabled = NO;
    [tagSurface addSubview:title];

    UIImageView *chev = [[UIImageView alloc] initWithFrame:CGRectMake(49.0, 8.5, 9.0, 9.0)];
    chev.image = ABSymbolImage(@"chevron.down", 8.5, UIImageSymbolWeightMedium);
    chev.tintColor = [UIColor colorWithWhite:1.0 alpha:0.52];
    chev.contentMode = UIViewContentModeScaleAspectFit;
    chev.userInteractionEnabled = NO;
    [tagSurface addSubview:chev];

    // 2. In-game pure-white micro edge handle (like a vertical iOS Home Indicator — NO box, NO neon)
    UIView *edgeBar = [[UIView alloc] initWithFrame:CGRectMake(15.0, 6.0, 4.0, 44.0)];
    edgeBar.backgroundColor = UIColor.whiteColor;
    edgeBar.layer.cornerRadius = 2.0;
    edgeBar.layer.shadowColor = UIColor.blackColor.CGColor;
    edgeBar.layer.shadowOpacity = 0.50;
    edgeBar.layer.shadowRadius = 2.5;
    edgeBar.layer.shadowOffset = CGSizeZero;
    edgeBar.userInteractionEnabled = NO;
    edgeBar.hidden = YES;
    [btn addSubview:edgeBar];

    [btn addTarget:self action:@selector(onTriggerTouchDown) forControlEvents:UIControlEventTouchDown];
    [btn addTarget:self action:@selector(onTriggerTap) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onTriggerPan:)];
    pan.maximumNumberOfTouches = 1;
    [btn addGestureRecognizer:pan];

    UILongPressGestureRecognizer *lp = nil;
    if (!ABIsPureChannelOnlyMode()) {
        lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                           action:@selector(onTriggerLongPress:)];
        lp.minimumPressDuration = 0.55;
        lp.allowableMovement = 10.0;
        lp.delegate = self;
        [btn addGestureRecognizer:lp];
    }

    self.triggerButton = btn;
    self.tagSurface = tagSurface;
    self.tagDot = dot;
    self.tagTitle = title;
    self.tagChevron = chev;
    self.edgeHandleBar = edgeBar;
    self.triggerLongPress = lp;
}

- (CGRect)targetTriggerFrameForState:(ABOverlayVisualState)state inWindow:(UIWindow *)window {
    ABProfileStore *store = [ABProfileStore sharedStore];
    UIEdgeInsets inset = window.safeAreaInsets;
    CGFloat winW = CGRectGetWidth(window.bounds);
    CGFloat winH = CGRectGetHeight(window.bounds);

    if (state == ABOverlayVisualStateEdgeTab) {
        // Transparent 24x56 touch host flush against the physical screen edge (never pushed 59pt inward
        // over gameplay buttons; visible white bar sits 3–5pt from the physical bezel outside cutout/UI).
        CGFloat w = 24.0;
        CGFloat h = 56.0;
        CGFloat minY = MAX(inset.top + 32.0, 52.0);
        CGFloat maxY = MAX(minY, winH - MAX(inset.bottom + 32.0, 52.0) - h);
        CGFloat y = minY + (maxY - minY) * (CGFloat)store.dockYRatio;
        CGFloat x = store.dockOnRight ? (winW - w) : 0.0;
        return CGRectMake(floor(x), floor(y), w, h);
    }

    // Minimal pre-login frosted tag (66x26)
    CGFloat w = 66.0;
    CGFloat h = 26.0;
    CGFloat leftMargin = inset.left + 12.0;
    CGFloat rightSafe = (store.dockYRatio < 0.22 && inset.right < 56.0) ? 56.0 : inset.right;
    CGFloat rightX = MAX(leftMargin, winW - rightSafe - w - 12.0);
    CGFloat minY = inset.top + 10.0;
    CGFloat maxY = MAX(minY, winH - inset.bottom - h - 10.0);
    CGFloat y = minY + (maxY - minY) * (CGFloat)store.dockYRatio;
    CGFloat x = store.dockOnRight ? rightX : leftMargin;
    return CGRectMake(floor(x), floor(y), w, h);
}

- (CGRect)targetEdgeHandleFrameWhenTucked:(BOOL)tucked dragging:(BOOL)dragging {
    BOOL dockRight = [ABProfileStore sharedStore].dockOnRight;
    CGFloat hostW = 24.0;
    CGFloat hostH = 56.0;
    if (dragging) {
        CGFloat bw = 4.5, bh = 44.0;
        return CGRectMake(floor((hostW - bw) * 0.5), floor((hostH - bh) * 0.5), bw, bh);
    }
    CGFloat bw = tucked ? 3.5 : 4.0;
    CGFloat bh = tucked ? 38.0 : 44.0;
    CGFloat edgeInset = tucked ? 3.0 : 5.0;
    CGFloat bx = dockRight ? (hostW - edgeInset - bw) : edgeInset;
    return CGRectMake(bx, floor((hostH - bh) * 0.5), bw, bh);
}

- (void)applyTriggerFrameAnimated:(BOOL)animated {
    UIWindow *window = self.window;
    if (!window || !self.triggerButton) return;
    ABOverlayVisualState state = ABCurrentOverlayVisualState([ABProfileStore sharedStore].displayMode);
    if (state == ABOverlayVisualStateHidden) return;

    BOOL tucked = (state == ABOverlayVisualStateEdgeTab) && self.triggerIdleDimmed && !self.isDragging && !self.consoleOpen;
    CGRect target = [self targetTriggerFrameForState:state inWindow:window];
    CGRect barTarget = [self targetEdgeHandleFrameWhenTucked:tucked dragging:self.isDragging];

    if (CGRectEqualToRect(self.triggerButton.frame, target) &&
        CGRectEqualToRect(self.edgeHandleBar.frame, barTarget)) {
        return;
    }

    void (^updateBlock)(void) = ^{
        self.triggerButton.frame = target;
        self.edgeHandleBar.frame = barTarget;
        self.edgeHandleBar.layer.cornerRadius = CGRectGetWidth(barTarget) * 0.5;
        if (state == ABOverlayVisualStateCapsule) {
            self.triggerButton.layer.shadowColor = UIColor.blackColor.CGColor;
            self.triggerButton.layer.shadowOpacity = 0.20;
            self.triggerButton.layer.shadowRadius = 6.0;
            self.triggerButton.layer.shadowOffset = CGSizeMake(0.0, 2.0);
            self.triggerButton.layer.shadowPath =
                [UIBezierPath bezierPathWithRoundedRect:self.triggerButton.bounds cornerRadius:13.0].CGPath;
        } else {
            self.triggerButton.layer.shadowOpacity = 0.0;
            self.triggerButton.layer.shadowPath = NULL;
        }
    };

    if (!animated) {
        updateBlock();
        return;
    }
    [UIView animateWithDuration:0.30
                          delay:0.0
         usingSpringWithDamping:0.84
          initialSpringVelocity:0.35
                        options:(UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState)
                     animations:updateBlock
                     completion:nil];
}

- (BOOL)shouldUseWideLandscapeLayoutForWidth:(CGFloat)width {
    return width >= 540.0;
}

- (CGRect)targetConsoleFrameInWindow:(UIWindow *)window {
    UIEdgeInsets inset = window.safeAreaInsets;
    CGFloat availW = MAX(260.0, CGRectGetWidth(window.bounds) - inset.left - inset.right - 20.0);
    CGFloat availH = MAX(220.0, CGRectGetHeight(window.bounds) - inset.top - inset.bottom - 16.0);

    CGFloat panelW;
    CGFloat panelH;
    if (ABIsPureChannelOnlyMode()) {
        panelW = MIN(296.0, availW);
        panelH = MIN(214.0, availH);
    } else if ([self shouldUseWideLandscapeLayoutForWidth:availW]) {
        panelW = MIN(604.0, availW);
        panelH = MIN(352.0, availH);
    } else {
        panelW = MIN(344.0, availW);
        panelH = MIN(464.0, availH);
    }

    CGFloat x = inset.left + (CGRectGetWidth(window.bounds) - inset.left - inset.right - panelW) * 0.5;
    CGFloat y = inset.top + (CGRectGetHeight(window.bounds) - inset.top - inset.bottom - panelH) * 0.5;
    return CGRectMake(floor(x), floor(y), floor(panelW), floor(panelH));
}

static BOOL ABWindowHasPresentedModal(UIWindow *window) {
    UIViewController *root = window.rootViewController;
    if (!root) return NO;
    if (root.presentedViewController != nil || root.isBeingPresented || root.isBeingDismissed) {
        return YES;
    }
    UIViewController *top = ABTop();
    if (!top && root.viewIfLoaded.window == window) {
        return YES;
    }
    if (top && ([top isKindOfClass:UIAlertController.class] || top.presentingViewController != nil)) {
        return YES;
    }
    return NO;
}

#pragma mark - Idle Auto-Dim, Edge Tuck & Trigger State Sync

- (CGFloat)restingAlphaForVisualState:(ABOverlayVisualState)state {
    if (self.consoleOpen) return 0.0;
    if (state == ABOverlayVisualStateEdgeTab) {
        return self.triggerIdleDimmed ? 0.42 : 0.88;
    }
    return self.triggerIdleDimmed ? 0.44 : 0.94;
}

- (void)enterIdleDimAndEdgePeekAnimated:(BOOL)animated {
    if (self.consoleOpen || self.isDragging || !self.triggerButton) return;
    ABOverlayVisualState st = ABCurrentOverlayVisualState([ABProfileStore sharedStore].displayMode);
    if (st == ABOverlayVisualStateHidden) return;
    self.triggerIdleDimmed = YES;
    if (!animated) {
        [self applyTriggerFrameAnimated:NO];
        self.triggerButton.alpha = [self restingAlphaForVisualState:st];
        return;
    }
    [self applyTriggerFrameAnimated:YES];
    [UIView animateWithDuration:0.35 delay:0.0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        if (!self.consoleOpen && !self.isDragging) {
            self.triggerButton.alpha = [self restingAlphaForVisualState:st];
        }
    } completion:nil];
}

- (void)bumpTriggerActivityAndScheduleIdleDim {
    self.triggerIdleDimmed = NO;
    NSUInteger seq = ++self.idleDimSequence;
    if (!self.consoleOpen && !self.isDragging && self.triggerButton) {
        ABOverlayVisualState st = ABCurrentOverlayVisualState([ABProfileStore sharedStore].displayMode);
        [self applyTriggerFrameAnimated:YES];
        self.triggerButton.alpha = [self restingAlphaForVisualState:st];
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || s.idleDimSequence != seq || s.consoleOpen || s.isDragging) return;
        [s enterIdleDimAndEdgePeekAnimated:YES];
    });
}

- (void)syncStateNow {
    [self syncStateWithAnimatedTriggerFrame:NO];
}

- (void)syncStateWithAnimatedTriggerFrame:(BOOL)animated {
    UIWindow *window = self.window;
    if (!window || !self.triggerButton) return;

    if (!self.tempHideForSession && self.tempHideUntilMonotonic > 0.0 &&
        CACurrentMediaTime() >= self.tempHideUntilMonotonic) {
        self.tempHideUntilMonotonic = 0.0;
        [self bumpTriggerActivityAndScheduleIdleDim];
    }

    ABProfileStore *store = [ABProfileStore sharedStore];
    ABOverlayVisualState visualState = ABCurrentOverlayVisualState(store.displayMode);
    BOOL canSwitch = ABCanSwitchChannelNow();
    BOOL canSummon = ABCanSummonConsoleNow();
    BOOL isBili = ABUseBili ? YES : NO;
    BOOL tempHidden = [self isTemporarilyHiddenNow];
    BOOL biliChanged = (self.lastRenderedBili != isBili);
    BOOL tempHiddenChanged = (self.lastRenderedTempHidden != tempHidden);

    BOOL pureMode = ABIsPureChannelOnlyMode();
    BOOL afkActive = pureMode ? NO : [ABTweaks sharedTweaks].afkMaskActive;

    if (!canSummon && self.consoleOpen) {
        [self closeConsoleAnimated:NO];
    }

    BOOL shouldHideTrigger = (visualState == ABOverlayVisualStateHidden) ||
                             (!pureMode && tempHidden) ||
                             afkActive;
    if (self.triggerButton.hidden != shouldHideTrigger) {
        self.triggerButton.hidden = shouldHideTrigger;
    }

    BOOL visualStateChanged = (self.lastVisualState != visualState);
    BOOL styleDirty = !self.hasRenderedTrigger ||
                      visualStateChanged ||
                      biliChanged ||
                      self.lastRenderedDockRight != store.dockOnRight;
    if (styleDirty && visualState != ABOverlayVisualStateHidden) {
        self.hasRenderedTrigger = YES;
        self.lastVisualState = visualState;
        self.lastRenderedBili = isBili;
        self.lastRenderedDockRight = store.dockOnRight;

        if (visualState == ABOverlayVisualStateEdgeTab) {
            self.tagSurface.hidden = YES;
            self.edgeHandleBar.hidden = NO;
            // Generous invisible touch area around the slim pure-white handle.
            self.triggerButton.hitOutsets = UIEdgeInsetsMake(-12.0, -16.0, -12.0, -16.0);
        } else {
            self.tagSurface.hidden = NO;
            self.edgeHandleBar.hidden = YES;
            self.tagDot.backgroundColor = isBili ? ABColorSoftBlue(0.95) : ABColorOfficialDot(0.88);
            self.tagTitle.text = isBili ? @"B服" : @"官服";
            self.triggerButton.hitOutsets = UIEdgeInsetsMake(-8.0, -8.0, -8.0, -8.0);
        }
        if (!self.isDragging) {
            [self applyTriggerFrameAnimated:animated];
        }
        if (biliChanged || visualStateChanged) {
            [self bumpTriggerActivityAndScheduleIdleDim];
        }
    }

    if (!self.isDragging) {
        CGFloat targetAlpha = [self restingAlphaForVisualState:visualState];
        self.triggerButton.userInteractionEnabled = !self.consoleOpen;
        if (fabs(self.triggerButton.alpha - targetAlpha) > 0.02) {
            self.triggerButton.alpha = targetAlpha;
        }
    }

    if (self.consoleOpen && (self.lastRenderedCanSwitch != canSwitch || biliChanged || tempHiddenChanged)) {
        self.lastRenderedCanSwitch = canSwitch;
        self.lastRenderedBili = isBili;
        self.lastRenderedTempHidden = tempHidden;
        [self rebuildConsoleContents];
    } else {
        self.lastRenderedTempHidden = tempHidden;
    }

    if (!afkActive && !ABWindowHasPresentedModal(window)) {
        if (self.consoleOpen && self.backdropView && self.consolePanel) {
            [window bringSubviewToFront:self.backdropView];
            [window bringSubviewToFront:self.consolePanel];
        } else if (!self.triggerButton.hidden && window.subviews.lastObject != self.triggerButton) {
            [window bringSubviewToFront:self.triggerButton];
        }
        if (self.summonGuideOverlay && self.summonGuideOverlay.superview == window) {
            [window bringSubviewToFront:self.summonGuideOverlay];
        }
    }
}

#pragma mark - Gestures & Trigger Actions

- (void)onTriggerTouchDown {
    if (self.consoleOpen) return;
    [self bumpTriggerActivityAndScheduleIdleDim];
}

- (void)onTriggerPan:(UIPanGestureRecognizer *)pan {
    UIWindow *window = self.window;
    if (!window || !self.triggerButton || self.consoleOpen) return;

    if (pan.state == UIGestureRecognizerStateBegan) {
        self.isDragging = YES;
        self.suppressNextTap = YES;
        self.triggerIdleDimmed = NO;
        self.dragStartOrigin = self.triggerButton.frame.origin;
        ABOverlayVisualState st = ABCurrentOverlayVisualState([ABProfileStore sharedStore].displayMode);
        [UIView animateWithDuration:0.14 animations:^{
            self.triggerButton.alpha = (st == ABOverlayVisualStateEdgeTab) ? 0.90 : 0.98;
            if (st == ABOverlayVisualStateEdgeTab) {
                CGRect bf = [self targetEdgeHandleFrameWhenTucked:NO dragging:YES];
                self.edgeHandleBar.frame = bf;
                self.edgeHandleBar.layer.cornerRadius = CGRectGetWidth(bf) * 0.5;
            } else {
                self.triggerButton.transform = CGAffineTransformMakeScale(1.05, 1.05);
            }
        }];
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint delta = [pan translationInView:window];
        UIEdgeInsets inset = window.safeAreaInsets;
        ABOverlayVisualState st = ABCurrentOverlayVisualState([ABProfileStore sharedStore].displayMode);
        CGFloat w = CGRectGetWidth(self.triggerButton.bounds);
        CGFloat h = CGRectGetHeight(self.triggerButton.bounds);
        CGFloat minX = (st == ABOverlayVisualStateEdgeTab) ? 0.0 : (inset.left + 2.0);
        CGFloat maxX = (st == ABOverlayVisualStateEdgeTab)
            ? MAX(0.0, CGRectGetWidth(window.bounds) - w)
            : MAX(minX, CGRectGetWidth(window.bounds) - inset.right - w - 2.0);
        CGFloat minY = inset.top + 8.0;
        CGFloat maxY = MAX(minY, CGRectGetHeight(window.bounds) - inset.bottom - h - 8.0);
        CGFloat nx = MIN(MAX(self.dragStartOrigin.x + delta.x, minX), maxX);
        CGFloat ny = MIN(MAX(self.dragStartOrigin.y + delta.y, minY), maxY);
        self.triggerButton.center = CGPointMake(nx + w * 0.5, ny + h * 0.5);
    } else if (pan.state == UIGestureRecognizerStateEnded ||
               pan.state == UIGestureRecognizerStateCancelled ||
               pan.state == UIGestureRecognizerStateFailed) {
        self.isDragging = NO;
        [UIView animateWithDuration:0.18 animations:^{
            self.triggerButton.transform = CGAffineTransformIdentity;
        }];
        UIEdgeInsets inset = window.safeAreaInsets;
        CGFloat h = CGRectGetHeight(self.triggerButton.bounds);
        ABOverlayVisualState st = ABCurrentOverlayVisualState([ABProfileStore sharedStore].displayMode);
        CGFloat minY = (st == ABOverlayVisualStateEdgeTab) ? MAX(inset.top + 32.0, 52.0) : (inset.top + 10.0);
        CGFloat maxY = MAX(minY + 1.0, CGRectGetHeight(window.bounds) -
                           ((st == ABOverlayVisualStateEdgeTab) ? MAX(inset.bottom + 32.0, 52.0) : (inset.bottom + 10.0)) - h);
        CGFloat curTop = CGRectGetMinY(self.triggerButton.frame);
        double ratio = (double)((curTop - minY) / (maxY - minY));
        BOOL dockRight = CGRectGetMidX(self.triggerButton.frame) >= CGRectGetWidth(window.bounds) * 0.5;
        [[ABProfileStore sharedStore] setDockOnRight:dockRight yRatio:ratio];
        self.hasRenderedTrigger = NO;
        ABHapticImpact(UIImpactFeedbackStyleLight);
        [self syncStateWithAnimatedTriggerFrame:YES];
        [self bumpTriggerActivityAndScheduleIdleDim];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 140 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            self.suppressNextTap = NO;
        });
    }
}

- (void)onTriggerLongPress:(UILongPressGestureRecognizer *)gesture {
    if (ABIsPureChannelOnlyMode()) return;
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    if (self.isDragging || self.consoleOpen || !ABCanSummonConsoleNow()) return;
    if ([ABTweaks sharedTweaks].afkMaskActive) return;

    self.suppressNextTap = YES;
    ABHapticImpact(UIImpactFeedbackStyleMedium);
    [[ABTweaks sharedTweaks] setAFKMaskActive:YES inWindow:self.window];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self.suppressNextTap = NO;
    });
}

- (void)onTriggerTap {
    if (self.suppressNextTap) return;
    if (!ABCanSummonConsoleNow()) return;
    ABHapticImpact(UIImpactFeedbackStyleLight);
    if (self.consoleOpen) {
        [self closeConsoleAnimated:YES];
    } else {
        [self openConsole];
    }
}

- (void)onThreeFingerSummon:(UILongPressGestureRecognizer *)gesture {
    if (ABIsPureChannelOnlyMode()) return;
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    if ([ABTweaks sharedTweaks].afkMaskActive) {
        ABHapticImpact(UIImpactFeedbackStyleLight);
        [[ABTweaks sharedTweaks] setAFKMaskActive:NO inWindow:self.window];
        return;
    }
    if (!ABCanSummonConsoleNow()) return;
    ABHapticImpact(UIImpactFeedbackStyleMedium);
    if (self.consoleOpen) {
        [self closeConsoleAnimated:YES];
    } else {
        [self openConsole];
    }
}

#pragma mark - Console Lifecycle (Apple Control Center Translucent Glass)

- (void)openConsole {
    UIWindow *window = self.window;
    if (!window || !ABCanSummonConsoleNow()) return;
    [self.delegate overlayHUDPrepareBridge];

    [self dismissSnoozePopoverAnimated:NO];
    [self.backdropView removeFromSuperview];
    [self.consolePanel removeFromSuperview];

    UIControl *backdrop = [[UIControl alloc] initWithFrame:window.bounds];
    backdrop.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.32];
    backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [backdrop addTarget:self action:@selector(onBackdropTapped) forControlEvents:UIControlEventTouchDown];

    CGRect panelFrame = [self targetConsoleFrameInWindow:window];
    UIView *panel = [[UIView alloc] initWithFrame:panelFrame];
    panel.backgroundColor = UIColor.clearColor;
    panel.clipsToBounds = NO;
    panel.layer.shadowColor = UIColor.blackColor.CGColor;
    panel.layer.shadowOpacity = 0.44;
    panel.layer.shadowRadius = 26.0;
    panel.layer.shadowOffset = CGSizeMake(0.0, 12.0);
    panel.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:panel.bounds cornerRadius:20.0].CGPath;

    UIView *surface = [[UIView alloc] initWithFrame:panel.bounds];
    surface.clipsToBounds = YES;
    surface.backgroundColor = UIColor.clearColor;
    ABApplyContinuousCorners(surface.layer, 20.0);
    surface.layer.borderWidth = 0.75;
    surface.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.17].CGColor;
    [panel addSubview:surface];

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    blur.frame = surface.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [surface addSubview:blur];

    // Airy neutral veil — keeps translucent glass feel without heavy muddy black fill.
    UIView *glassVeil = [[UIView alloc] initWithFrame:surface.bounds];
    glassVeil.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    glassVeil.backgroundColor = ABColorGlassVeil(0.36);
    glassVeil.userInteractionEnabled = NO;
    [surface addSubview:glassVeil];

    UIView *topSheen = [[UIView alloc] initWithFrame:CGRectMake(20.0, 0.5, CGRectGetWidth(surface.bounds) - 40.0, 0.5)];
    topSheen.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    topSheen.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.20];
    topSheen.userInteractionEnabled = NO;
    [surface addSubview:topSheen];

    UIView *content = [[UIView alloc] initWithFrame:surface.bounds];
    content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [surface addSubview:content];

    UILabel *toast = [[UILabel alloc] initWithFrame:CGRectZero];
    toast.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    toast.textColor = ABColorTextPrimary();
    toast.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.90];
    toast.textAlignment = NSTextAlignmentCenter;
    ABApplyContinuousCorners(toast.layer, 14.0);
    toast.layer.borderWidth = 0.5;
    toast.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    toast.clipsToBounds = YES;
    toast.alpha = 0.0;
    toast.userInteractionEnabled = NO;
    [surface addSubview:toast];

    [window addSubview:backdrop];
    [window addSubview:panel];

    self.backdropView = backdrop;
    self.consolePanel = panel;
    self.consoleSurface = surface;
    self.consoleBlur = blur;
    self.contentContainer = content;
    self.toastLabel = toast;
    self.consoleOpen = YES;
    self.lastRenderedCanSwitch = ABCanSwitchChannelNow();
    self.lastRenderedBili = ABUseBili ? YES : NO;
    self.lastRenderedTempHidden = [self isTemporarilyHiddenNow];
    self.hasRenderedTrigger = NO;

    [self rebuildConsoleContents];
    [self syncStateNow];

    backdrop.alpha = 0.0;
    panel.alpha = 0.0;
    panel.transform = CGAffineTransformMakeScale(0.95, 0.95);
    [UIView animateWithDuration:0.20
                          delay:0.0
         usingSpringWithDamping:0.86
          initialSpringVelocity:0.35
                        options:(UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState)
                     animations:^{
        backdrop.alpha = 1.0;
        panel.alpha = 1.0;
        panel.transform = CGAffineTransformIdentity;
        self.triggerButton.alpha = 0.0;
    } completion:nil];
}

- (void)closeConsoleAnimated:(BOOL)animated {
    if (!self.consoleOpen && !self.consolePanel && !self.backdropView) return;
    [self dismissSnoozePopoverAnimated:NO];
    [self captureActiveScrollOffset];
    self.consoleOpen = NO;
    UIControl *backdrop = self.backdropView;
    UIView *panel = self.consolePanel;
    self.backdropView = nil;
    self.consolePanel = nil;
    self.consoleSurface = nil;
    self.consoleBlur = nil;
    self.contentContainer = nil;
    self.activeScrollView = nil;
    self.toastLabel = nil;
    self.hasRenderedTrigger = NO;
    [self syncStateNow];
    if (![self isTemporarilyHiddenNow]) {
        [self bumpTriggerActivityAndScheduleIdleDim];
    }

    if (!animated) {
        [backdrop removeFromSuperview];
        [panel removeFromSuperview];
        return;
    }
    backdrop.userInteractionEnabled = NO;
    panel.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.14
                          delay:0.0
                        options:(UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionBeginFromCurrentState)
                     animations:^{
        backdrop.alpha = 0.0;
        panel.alpha = 0.0;
        panel.transform = CGAffineTransformMakeScale(0.96, 0.96);
    } completion:^(__unused BOOL finished) {
        [backdrop removeFromSuperview];
        [panel removeFromSuperview];
    }];
}

- (void)onBackdropTapped {
    [self closeConsoleAnimated:YES];
}

- (void)captureActiveScrollOffset {
    if (!self.activeScrollView) return;
    CGFloat y = MAX(0.0, self.activeScrollView.contentOffset.y);
    if (self.selectedTab == 0) {
        self.savedScrollYTab0 = y;
    } else {
        self.savedScrollYTab1 = y;
    }
}

- (void)showToast:(NSString *)text {
    if (!text.length || !self.consoleSurface || !self.toastLabel) return;
    NSUInteger seq = ++self.toastSequence;
    CGFloat panelW = CGRectGetWidth(self.consoleSurface.bounds);
    CGFloat panelH = CGRectGetHeight(self.consoleSurface.bounds);
    self.toastLabel.text = text;
    CGSize fit = [self.toastLabel sizeThatFits:CGSizeMake(panelW - 48.0, 28.0)];
    CGFloat toastW = MIN(panelW - 28.0, MAX(124.0, ceil(fit.width) + 28.0));
    self.toastLabel.frame = CGRectMake(floor((panelW - toastW) * 0.5),
                                       floor(panelH - 42.0),
                                       floor(toastW),
                                       28.0);
    [self.consoleSurface bringSubviewToFront:self.toastLabel];
    self.toastLabel.transform = CGAffineTransformMakeTranslation(0.0, 6.0);
    [UIView animateWithDuration:0.18
                          delay:0.0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        self.toastLabel.alpha = 1.0;
        self.toastLabel.transform = CGAffineTransformIdentity;
    } completion:nil];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1800 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.toastSequence != seq) return;
        [UIView animateWithDuration:0.22 animations:^{
            strongSelf.toastLabel.alpha = 0.0;
        }];
    });
}

#pragma mark - Quick Hide / Snooze Popover

- (void)presentSnoozePopover {
    if (!self.consoleSurface) return;
    if (self.snoozePopoverCard) {
        [self dismissSnoozePopoverAnimated:YES];
        return;
    }

    UIControl *dim = [[UIControl alloc] initWithFrame:self.consoleSurface.bounds];
    dim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.32];
    [dim addTarget:self action:@selector(onDismissSnoozePopover) forControlEvents:UIControlEventTouchDown];
    [self.consoleSurface addSubview:dim];

    CGFloat surfW = CGRectGetWidth(self.consoleSurface.bounds);
    CGFloat popW = MIN(252.0, surfW - 28.0);
    CGFloat popH = 204.0;
    CGFloat popX = surfW - popW - 14.0;
    CGFloat popY = 50.0;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(floor(popX), popY, floor(popW), popH)];
    card.clipsToBounds = YES;
    ABApplyContinuousCorners(card.layer, 15.0);
    card.layer.borderWidth = 0.75;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    [self.consoleSurface addSubview:card];

    UIVisualEffectView *pBlur = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
    pBlur.frame = card.bounds;
    pBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [card addSubview:pBlur];

    UIView *pVeil = [[UIView alloc] initWithFrame:card.bounds];
    pVeil.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    pVeil.backgroundColor = ABColorGlassVeil(0.45);
    pVeil.userInteractionEnabled = NO;
    [card addSubview:pVeil];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14.0, 11.0, popW - 28.0, 18.0)];
    title.text = @"暂时隐藏悬浮入口";
    title.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    title.textColor = ABColorTextPrimary();
    [card addSubview:title];

    NSArray<NSDictionary *> *opts = @[
        @{@"t": @"隐藏 15 分钟", @"s": @"到期自动恢复显示", @"sym": @"clock", @"tag": @(ABTagSnoozeBase + 15)},
        @{@"t": @"隐藏 1 小时", @"s": @"刷图挂机期间不打扰", @"sym": @"hourglass", @"tag": @(ABTagSnoozeBase + 60)},
        @{@"t": @"本次启动关闭入口", @"s": @"下次重启游戏自动恢复", @"sym": @"eye.slash", @"tag": @(ABTagSnoozeBase + 999)},
    ];

    CGFloat rowY = 36.0;
    CGFloat rowH = 44.0;
    for (NSUInteger i = 0; i < opts.count; ++i) {
        NSDictionary *o = opts[i];
        ABHUDButton *rb = [[ABHUDButton alloc] initWithFrame:CGRectMake(8.0, rowY, popW - 16.0, rowH)];
        rb.tag = [o[@"tag"] integerValue];
        ABApplyContinuousCorners(rb.layer, 10.0);
        rb.backgroundColor = (i == 2) ? [UIColor colorWithWhite:1.0 alpha:0.13] : [UIColor colorWithWhite:1.0 alpha:0.06];
        [rb addTarget:self action:@selector(onSelectSnoozeOption:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:rb];

        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(11.0, 13.0, 16.0, 16.0)];
        iv.image = ABSymbolImage(o[@"sym"], 13.5, UIImageSymbolWeightMedium);
        iv.tintColor = (i == 2) ? ABColorTextPrimary() : ABColorTextSecondary();
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.userInteractionEnabled = NO;
        [rb addSubview:iv];

        UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(34.0, 6.0, popW - 58.0, 16.0)];
        tl.text = o[@"t"];
        tl.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
        tl.textColor = ABColorTextPrimary();
        tl.userInteractionEnabled = NO;
        [rb addSubview:tl];

        UILabel *sl = [[UILabel alloc] initWithFrame:CGRectMake(34.0, 23.0, popW - 58.0, 13.0)];
        sl.text = o[@"s"];
        sl.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightRegular];
        sl.textColor = ABColorTextSecondary();
        sl.userInteractionEnabled = NO;
        [rb addSubview:sl];

        rowY += rowH + 6.0;
    }

    ABSummonGestureMode gm = [ABProfileStore sharedStore].summonGestureMode;
    UILabel *foot = [[UILabel alloc] initWithFrame:CGRectMake(12.0, popH - 22.0, popW - 24.0, 14.0)];
    foot.text = [NSString stringWithFormat:@"呼出：%@", ABSummonGestureShortHint(gm)];
    foot.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightMedium];
    foot.textColor = ABColorTextSecondary();
    foot.textAlignment = NSTextAlignmentCenter;
    [card addSubview:foot];

    self.snoozePopoverBackdrop = dim;
    self.snoozePopoverCard = card;

    dim.alpha = 0.0;
    card.alpha = 0.0;
    card.transform = CGAffineTransformMakeScale(0.95, 0.95);
    [UIView animateWithDuration:0.16 delay:0.0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        dim.alpha = 1.0;
        card.alpha = 1.0;
        card.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)dismissSnoozePopoverAnimated:(BOOL)animated {
    UIControl *dim = self.snoozePopoverBackdrop;
    UIView *card = self.snoozePopoverCard;
    self.snoozePopoverBackdrop = nil;
    self.snoozePopoverCard = nil;
    if (!dim && !card) return;
    if (!animated) {
        [dim removeFromSuperview];
        [card removeFromSuperview];
        return;
    }
    [UIView animateWithDuration:0.12 animations:^{
        dim.alpha = 0.0;
        card.alpha = 0.0;
        card.transform = CGAffineTransformMakeScale(0.95, 0.95);
    } completion:^(__unused BOOL finished) {
        [dim removeFromSuperview];
        [card removeFromSuperview];
    }];
}

- (void)onDismissSnoozePopover {
    [self dismissSnoozePopoverAnimated:YES];
}

#pragma mark - Shared Apple-Native Component Builders (Zero Neon Outlines)

- (UIView *)makeCardWithFrame:(CGRect)frame {
    UIView *card = [[UIView alloc] initWithFrame:frame];
    card.backgroundColor = ABColorCardSurface(0.075);
    ABApplyContinuousCorners(card.layer, 13.0);
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.09].CGColor;
    return card;
}

- (UIView *)makeRecessedTrackWithFrame:(CGRect)frame cornerRadius:(CGFloat)radius {
    UIView *track = [[UIView alloc] initWithFrame:frame];
    track.backgroundColor = ABColorRecessed(0.24);
    ABApplyContinuousCorners(track.layer, radius);
    track.layer.borderWidth = 0.5;
    track.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.07].CGColor;
    return track;
}

- (ABHUDButton *)makeSegmentButtonWithFrame:(CGRect)frame
                                      title:(NSString *)title
                                 symbolName:(nullable NSString *)symbol
                                   selected:(BOOL)selected
                                     accent:(UIColor *)accent {
    (void)accent;
    ABHUDButton *btn = [[ABHUDButton alloc] initWithFrame:frame];
    ABApplyContinuousCorners(btn.layer, 7.5);
    btn.backgroundColor = selected ? ABColorSelectedFill() : UIColor.clearColor;
    btn.layer.borderWidth = selected ? 0.5 : 0.0;
    btn.layer.borderColor = selected ? [UIColor colorWithWhite:1.0 alpha:0.18].CGColor : UIColor.clearColor.CGColor;

    UIColor *fg = selected ? ABColorTextPrimary() : ABColorTextSecondary();
    if (symbol.length > 0) {
        CGFloat iconSz = 11.5;
        UIImageView *iv = [[UIImageView alloc] initWithImage:ABSymbolImage(symbol, iconSz,
                                                                           selected ? UIImageSymbolWeightSemibold : UIImageSymbolWeightRegular)];
        iv.tintColor = fg;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.userInteractionEnabled = NO;

        UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectZero];
        lbl.text = title;
        lbl.font = [UIFont systemFontOfSize:11.0 weight:(selected ? UIFontWeightSemibold : UIFontWeightMedium)];
        lbl.textColor = fg;
        lbl.userInteractionEnabled = NO;
        [lbl sizeToFit];

        CGFloat gap = 4.0;
        CGFloat totalW = iconSz + gap + CGRectGetWidth(lbl.bounds);
        CGFloat sx = floor((CGRectGetWidth(frame) - totalW) * 0.5);
        CGFloat h = CGRectGetHeight(frame);
        iv.frame = CGRectMake(sx, floor((h - iconSz) * 0.5), iconSz, iconSz);
        lbl.frame = CGRectMake(sx + iconSz + gap, floor((h - CGRectGetHeight(lbl.bounds)) * 0.5),
                               ceil(CGRectGetWidth(lbl.bounds)), ceil(CGRectGetHeight(lbl.bounds)));
        [btn addSubview:iv];
        [btn addSubview:lbl];
    } else {
        [btn setTitle:title forState:UIControlStateNormal];
        [btn setTitleColor:fg forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:11.0 weight:(selected ? UIFontWeightSemibold : UIFontWeightMedium)];
    }
    return btn;
}

- (ABHUDButton *)makePillButtonWithFrame:(CGRect)frame
                                   title:(NSString *)title
                              symbolName:(nullable NSString *)symbol
                                selected:(BOOL)selected
                                  accent:(UIColor *)accent {
    ABHUDButton *btn = [[ABHUDButton alloc] initWithFrame:frame];
    ABApplyContinuousCorners(btn.layer, 9.0);
    btn.layer.borderWidth = 0.5;
    btn.layer.borderColor = (selected ? [UIColor colorWithWhite:1.0 alpha:0.24]
                                      : [UIColor colorWithWhite:1.0 alpha:0.10]).CGColor;
    btn.backgroundColor = selected ? ABColorSelectedFill() : [UIColor colorWithWhite:1.0 alpha:0.06];

    UIColor *fg = selected ? ABColorTextPrimary() : [UIColor colorWithWhite:1.0 alpha:0.84];
    if (symbol.length > 0 && title.length > 0) {
        CGFloat iconSz = 11.5;
        UIImageView *iv = [[UIImageView alloc] initWithImage:ABSymbolImage(symbol, iconSz, UIImageSymbolWeightMedium)];
        iv.tintColor = selected ? accent : fg;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.userInteractionEnabled = NO;

        UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectZero];
        lbl.text = title;
        lbl.font = [UIFont systemFontOfSize:11.5 weight:(selected ? UIFontWeightSemibold : UIFontWeightMedium)];
        lbl.textColor = fg;
        lbl.userInteractionEnabled = NO;
        [lbl sizeToFit];

        CGFloat gap = 5.0;
        CGFloat totalW = iconSz + gap + CGRectGetWidth(lbl.bounds);
        CGFloat sx = floor((CGRectGetWidth(frame) - totalW) * 0.5);
        CGFloat h = CGRectGetHeight(frame);
        iv.frame = CGRectMake(sx, floor((h - iconSz) * 0.5), iconSz, iconSz);
        lbl.frame = CGRectMake(sx + iconSz + gap, floor((h - CGRectGetHeight(lbl.bounds)) * 0.5),
                               ceil(CGRectGetWidth(lbl.bounds)), ceil(CGRectGetHeight(lbl.bounds)));
        [btn addSubview:iv];
        [btn addSubview:lbl];
    } else if (symbol.length > 0) {
        UIImageView *iv = [[UIImageView alloc] initWithImage:ABSymbolImage(symbol, 12.5, UIImageSymbolWeightMedium)];
        iv.tintColor = accent;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.frame = CGRectMake(floor((CGRectGetWidth(frame) - 14.0) * 0.5),
                              floor((CGRectGetHeight(frame) - 14.0) * 0.5), 14.0, 14.0);
        iv.userInteractionEnabled = NO;
        [btn addSubview:iv];
    } else {
        [btn setTitle:title forState:UIControlStateNormal];
        [btn setTitleColor:fg forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:(selected ? UIFontWeightSemibold : UIFontWeightMedium)];
    }
    return btn;
}

#pragma mark - Console Rendering

- (void)rebuildConsoleContents {
    UIView *container = self.contentContainer;
    if (!container) return;
    [self captureActiveScrollOffset];
    for (UIView *sub in container.subviews) {
        [sub removeFromSuperview];
    }

    CGFloat W = CGRectGetWidth(container.bounds);
    CGFloat H = CGRectGetHeight(container.bounds);
    BOOL isWide = [self shouldUseWideLandscapeLayoutForWidth:W];
    BOOL isBili = ABUseBili ? YES : NO;
    BOOL canSwitch = ABCanSwitchChannelNow();

    if (ABIsPureChannelOnlyMode()) {
        self.activeScrollView = nil;
        [self buildPureChannelModalInContainer:container width:W height:H isBili:isBili canSwitch:canSwitch];
        return;
    }

    CGFloat contentTopY = 0.0;
    if (isWide) {
        contentTopY = [self buildWideHeaderInContainer:container width:W isBili:isBili canSwitch:canSwitch];
    } else {
        contentTopY = [self buildCompactHeaderInContainer:container width:W isBili:isBili canSwitch:canSwitch];
    }

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0.0, contentTopY, W, H - contentTopY)];
    scroll.alwaysBounceVertical = !isWide;
    scroll.showsHorizontalScrollIndicator = NO;
    scroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    [container addSubview:scroll];
    self.activeScrollView = scroll;

    if (self.selectedTab == 0) {
        if (isWide) {
            [self populateWidePresetsTabInScrollView:scroll width:W];
        } else {
            [self populateCompactPresetsTabInScrollView:scroll width:W];
        }
    } else {
        if (isWide) {
            [self populateWideSettingsTabInScrollView:scroll width:W];
        } else {
            [self populateCompactSettingsTabInScrollView:scroll width:W];
        }
    }

    CGFloat savedY = (self.selectedTab == 0) ? self.savedScrollYTab0 : self.savedScrollYTab1;
    CGFloat maxOffset = MAX(0.0, scroll.contentSize.height - CGRectGetHeight(scroll.bounds));
    if (savedY > 0.0 && maxOffset > 0.0) {
        scroll.contentOffset = CGPointMake(0.0, MIN(savedY, maxOffset));
    }
}

- (void)buildPureChannelModalInContainer:(UIView *)container
                                   width:(CGFloat)W
                                  height:(CGFloat)H
                                  isBili:(BOOL)isBili
                               canSwitch:(BOOL)canSwitch {
    CGFloat pad = 14.0;
    CGFloat innerW = W - pad * 2.0;

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(pad, 20.5, 7.0, 7.0)];
    dot.layer.cornerRadius = 3.5;
    dot.backgroundColor = isBili ? ABColorSoftBlue(0.95) : ABColorOfficialDot(0.90);
    [container addSubview:dot];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(pad + 13.0, 0.0, innerW - 50.0, 48.0)];
    title.text = @"纯净切服";
    title.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
    title.textColor = ABColorTextPrimary();
    [container addSubview:title];

    ABHUDButton *closeBtn = [self makePillButtonWithFrame:CGRectMake(W - pad - 28.0, 10.0, 28.0, 28.0)
                                                    title:@""
                                               symbolName:@"xmark"
                                                 selected:NO
                                                   accent:ABColorTextSecondary()];
    ABApplyContinuousCorners(closeBtn.layer, 14.0);
    [closeBtn addTarget:self action:@selector(onBackdropTapped) forControlEvents:UIControlEventTouchUpInside];
    [container addSubview:closeBtn];

    UIView *divider = [[UIView alloc] initWithFrame:CGRectMake(pad, 48.0, innerW, 0.5)];
    divider.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [container addSubview:divider];

    CGFloat y = 59.0;
    if (canSwitch) {
        UIView *chanTrack = [self makeRecessedTrackWithFrame:CGRectMake(pad, y, innerW, 34.0) cornerRadius:10.0];
        [container addSubview:chanTrack];

        CGFloat segW = floor((innerW - 6.0) * 0.5);
        ABHUDButton *biliBtn = [self makeSegmentButtonWithFrame:CGRectMake(2.0, 2.0, segW, 30.0)
                                                          title:@"B服"
                                                     symbolName:nil
                                                       selected:isBili
                                                         accent:ABColorTextPrimary()];
        [biliBtn addTarget:self action:@selector(onSelectBiliChannel) forControlEvents:UIControlEventTouchUpInside];
        [chanTrack addSubview:biliBtn];

        ABHUDButton *offBtn = [self makeSegmentButtonWithFrame:CGRectMake(4.0 + segW, 2.0, innerW - 6.0 - segW, 30.0)
                                                         title:@"官服"
                                                    symbolName:nil
                                                      selected:!isBili
                                                        accent:ABColorTextPrimary()];
        [offBtn addTarget:self action:@selector(onSelectOfficialChannel) forControlEvents:UIControlEventTouchUpInside];
        [chanTrack addSubview:offBtn];
    } else {
        ABHUDButton *lockPill = [self makePillButtonWithFrame:CGRectMake(pad, y, innerW, 34.0)
                                                        title:(isBili ? @"当前 B服 · 登录中已锁定" : @"当前 官服 · 登录中已锁定")
                                                   symbolName:@"lock.fill"
                                                     selected:NO
                                                       accent:ABColorTextSecondary()];
        [lockPill addTarget:self action:@selector(onLockedChannelTapped) forControlEvents:UIControlEventTouchUpInside];
        [container addSubview:lockPill];
    }

    y += 44.0;
    ABHUDButton *acctBtn = [self makePillButtonWithFrame:CGRectMake(pad, y, innerW, 34.0)
                                                   title:@"切换账号（清除自动登录）"
                                              symbolName:@"arrow.left.arrow.right"
                                                selected:NO
                                                  accent:ABColorTextSecondary()];
    acctBtn.enabled = canSwitch;
    acctBtn.alpha = canSwitch ? 1.0 : 0.45;
    [acctBtn addTarget:self action:@selector(onQuickAccountSwitch) forControlEvents:UIControlEventTouchUpInside];
    [container addSubview:acctBtn];

    y += 42.0;
    ABHUDButton *copyBtn = [self makePillButtonWithFrame:CGRectMake(pad, y, innerW, 32.0)
                                                   title:@"复制脱敏诊断报告"
                                              symbolName:@"doc.on.doc"
                                                selected:NO
                                                  accent:ABColorTextSecondary()];
    [copyBtn addTarget:self action:@selector(onCopyDiagnostics) forControlEvents:UIControlEventTouchUpInside];
    [container addSubview:copyBtn];

    CGFloat footY = MIN(H - 22.0, y + 40.0);
    UILabel *foot = [[UILabel alloc] initWithFrame:CGRectMake(pad, footY, innerW, 14.0)];
    foot.text = @"进游戏后自动隐身 · 未挂载任何增强钩子";
    foot.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightRegular];
    foot.textColor = ABColorTextMuted();
    foot.textAlignment = NSTextAlignmentCenter;
    [container addSubview:foot];
}

- (CGFloat)buildWideHeaderInContainer:(UIView *)container width:(CGFloat)W isBili:(BOOL)isBili canSwitch:(BOOL)canSwitch {
    CGFloat headerH = 52.0;
    CGFloat pad = 14.0;
    BOOL tempHidden = [self isTemporarilyHiddenNow];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, W, headerH)];
    [container addSubview:header];

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(pad, 22.5, 7.0, 7.0)];
    dot.layer.cornerRadius = 3.5;
    dot.backgroundColor = isBili ? ABColorSoftBlue(0.95) : ABColorOfficialDot(0.90);
    [header addSubview:dot];

    UILabel *brand = [[UILabel alloc] initWithFrame:CGRectMake(pad + 13.0, 0.0, 96.0, headerH)];
    brand.text = @"Arknights+";
    brand.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    brand.textColor = ABColorTextPrimary();
    [header addSubview:brand];

    CGFloat cx = pad + 112.0;
    if (canSwitch) {
        UIView *chanTrack = [self makeRecessedTrackWithFrame:CGRectMake(cx, 11.0, 100.0, 30.0) cornerRadius:9.5];
        [header addSubview:chanTrack];

        ABHUDButton *biliBtn = [self makeSegmentButtonWithFrame:CGRectMake(2.0, 2.0, 47.0, 26.0)
                                                          title:@"B服"
                                                     symbolName:nil
                                                       selected:isBili
                                                         accent:ABColorTextPrimary()];
        [biliBtn addTarget:self action:@selector(onSelectBiliChannel) forControlEvents:UIControlEventTouchUpInside];
        [chanTrack addSubview:biliBtn];

        ABHUDButton *offBtn = [self makeSegmentButtonWithFrame:CGRectMake(51.0, 2.0, 47.0, 26.0)
                                                         title:@"官服"
                                                    symbolName:nil
                                                      selected:!isBili
                                                        accent:ABColorTextPrimary()];
        [offBtn addTarget:self action:@selector(onSelectOfficialChannel) forControlEvents:UIControlEventTouchUpInside];
        [chanTrack addSubview:offBtn];

        ABHUDButton *acctBtn = [self makePillButtonWithFrame:CGRectMake(cx + 106.0, 11.0, 64.0, 30.0)
                                                       title:@"切号"
                                                  symbolName:@"arrow.left.arrow.right"
                                                    selected:NO
                                                      accent:ABColorTextSecondary()];
        [acctBtn addTarget:self action:@selector(onQuickAccountSwitch) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:acctBtn];
    } else {
        NSString *lockTitle = isBili ? @"B服 · 局内" : @"官服 · 局内";
        ABHUDButton *lockPill = [self makePillButtonWithFrame:CGRectMake(cx, 12.0, 96.0, 28.0)
                                                        title:lockTitle
                                                   symbolName:@"lock.fill"
                                                     selected:NO
                                                       accent:ABColorTextSecondary()];
        [lockPill addTarget:self action:@selector(onLockedChannelTapped) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:lockPill];
    }

    ABHUDButton *closeBtn = [self makePillButtonWithFrame:CGRectMake(W - pad - 30.0, 11.0, 30.0, 30.0)
                                                    title:@""
                                               symbolName:@"xmark"
                                                 selected:NO
                                                   accent:ABColorTextSecondary()];
    ABApplyContinuousCorners(closeBtn.layer, 15.0);
    [closeBtn addTarget:self action:@selector(onBackdropTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:closeBtn];

    ABHUDButton *hideBtn = [self makePillButtonWithFrame:CGRectMake(W - pad - 30.0 - 8.0 - 30.0, 11.0, 30.0, 30.0)
                                                   title:@""
                                              symbolName:(tempHidden ? @"eye" : @"eye.slash")
                                                selected:tempHidden
                                                  accent:(tempHidden ? ABColorSoftBlue(1.0) : ABColorTextSecondary())];
    ABApplyContinuousCorners(hideBtn.layer, 15.0);
    [hideBtn addTarget:self action:@selector(onHeaderHideButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:hideBtn];

    CGFloat tabTrackW = 172.0;
    UIView *tabTrack = [self makeRecessedTrackWithFrame:CGRectMake(CGRectGetMinX(hideBtn.frame) - 8.0 - tabTrackW, 11.0, tabTrackW, 30.0)
                                           cornerRadius:9.5];
    [header addSubview:tabTrack];

    NSArray<NSString *> *tabTitles = @[@"情景配置", @"面板诊断"];
    NSArray<NSString *> *tabIcons = @[@"slider.horizontal.3", @"waveform.path.ecg"];
    CGFloat segW = (tabTrackW - 6.0) * 0.5;
    for (NSInteger i = 0; i < 2; ++i) {
        BOOL active = (self.selectedTab == i);
        ABHUDButton *tb = [self makeSegmentButtonWithFrame:CGRectMake(2.0 + (CGFloat)i * (segW + 2.0), 2.0, segW, 26.0)
                                                     title:tabTitles[(NSUInteger)i]
                                                symbolName:tabIcons[(NSUInteger)i]
                                                  selected:active
                                                    accent:ABColorTextPrimary()];
        tb.tag = i;
        [tb addTarget:self action:@selector(onTabSelected:) forControlEvents:UIControlEventTouchUpInside];
        [tabTrack addSubview:tb];
    }

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0.0, headerH - 0.5, W, 0.5)];
    sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [header addSubview:sep];
    return headerH;
}

- (CGFloat)buildCompactHeaderInContainer:(UIView *)container width:(CGFloat)W isBili:(BOOL)isBili canSwitch:(BOOL)canSwitch {
    CGFloat pad = 12.0;
    CGFloat y = 0.0;
    BOOL tempHidden = [self isTemporarilyHiddenNow];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, y, W, 44.0)];
    [container addSubview:header];

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(pad, 18.5, 7.0, 7.0)];
    dot.layer.cornerRadius = 3.5;
    dot.backgroundColor = isBili ? ABColorSoftBlue(0.95) : ABColorOfficialDot(0.90);
    [header addSubview:dot];

    UILabel *brand = [[UILabel alloc] initWithFrame:CGRectMake(pad + 13.0, 0.0, 96.0, 44.0)];
    brand.text = @"Arknights+";
    brand.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    brand.textColor = ABColorTextPrimary();
    [header addSubview:brand];

    if (!canSwitch) {
        ABHUDButton *lockPill = [self makePillButtonWithFrame:CGRectMake(pad + 108.0, 9.0, 92.0, 26.0)
                                                        title:(isBili ? @"B服 · 局内" : @"官服 · 局内")
                                                   symbolName:@"lock.fill"
                                                     selected:NO
                                                       accent:ABColorTextSecondary()];
        [lockPill addTarget:self action:@selector(onLockedChannelTapped) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:lockPill];
    }

    ABHUDButton *closeBtn = [self makePillButtonWithFrame:CGRectMake(W - pad - 28.0, 8.0, 28.0, 28.0)
                                                    title:@""
                                               symbolName:@"xmark"
                                                 selected:NO
                                                   accent:ABColorTextSecondary()];
    ABApplyContinuousCorners(closeBtn.layer, 14.0);
    [closeBtn addTarget:self action:@selector(onBackdropTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:closeBtn];

    ABHUDButton *hideBtn = [self makePillButtonWithFrame:CGRectMake(W - pad - 28.0 - 7.0 - 28.0, 8.0, 28.0, 28.0)
                                                   title:@""
                                              symbolName:(tempHidden ? @"eye" : @"eye.slash")
                                                selected:tempHidden
                                                  accent:(tempHidden ? ABColorSoftBlue(1.0) : ABColorTextSecondary())];
    ABApplyContinuousCorners(hideBtn.layer, 14.0);
    [hideBtn addTarget:self action:@selector(onHeaderHideButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:hideBtn];
    y += 44.0;

    if (canSwitch) {
        UIView *chanRow = [[UIView alloc] initWithFrame:CGRectMake(0.0, y, W, 38.0)];
        [container addSubview:chanRow];

        CGFloat innerW = W - pad * 2.0;
        CGFloat segTrackW = floor(innerW * 0.58);
        UIView *chanTrack = [self makeRecessedTrackWithFrame:CGRectMake(pad, 4.0, segTrackW, 30.0) cornerRadius:9.5];
        [chanRow addSubview:chanTrack];

        CGFloat sw = (segTrackW - 6.0) * 0.5;
        ABHUDButton *biliBtn = [self makeSegmentButtonWithFrame:CGRectMake(2.0, 2.0, sw, 26.0)
                                                          title:@"B服"
                                                     symbolName:nil
                                                       selected:isBili
                                                         accent:ABColorTextPrimary()];
        [biliBtn addTarget:self action:@selector(onSelectBiliChannel) forControlEvents:UIControlEventTouchUpInside];
        [chanTrack addSubview:biliBtn];

        ABHUDButton *offBtn = [self makeSegmentButtonWithFrame:CGRectMake(4.0 + sw, 2.0, sw, 26.0)
                                                         title:@"官服"
                                                    symbolName:nil
                                                      selected:!isBili
                                                        accent:ABColorTextPrimary()];
        [offBtn addTarget:self action:@selector(onSelectOfficialChannel) forControlEvents:UIControlEventTouchUpInside];
        [chanTrack addSubview:offBtn];

        CGFloat acctX = pad + segTrackW + 8.0;
        ABHUDButton *acctBtn = [self makePillButtonWithFrame:CGRectMake(acctX, 4.0, W - pad - acctX, 30.0)
                                                       title:@"切换账号"
                                                  symbolName:@"arrow.left.arrow.right"
                                                    selected:NO
                                                      accent:ABColorTextSecondary()];
        [acctBtn addTarget:self action:@selector(onQuickAccountSwitch) forControlEvents:UIControlEventTouchUpInside];
        [chanRow addSubview:acctBtn];
        y += 38.0;
    }

    UIView *tabRow = [[UIView alloc] initWithFrame:CGRectMake(0.0, y, W, 38.0)];
    [container addSubview:tabRow];

    UIView *tabTrack = [self makeRecessedTrackWithFrame:CGRectMake(pad, 3.0, W - pad * 2.0, 30.0) cornerRadius:9.5];
    [tabRow addSubview:tabTrack];

    CGFloat tw = (CGRectGetWidth(tabTrack.bounds) - 6.0) * 0.5;
    NSArray<NSString *> *titles = @[@"情景配置", @"面板诊断"];
    NSArray<NSString *> *icons = @[@"slider.horizontal.3", @"waveform.path.ecg"];
    for (NSInteger i = 0; i < 2; ++i) {
        BOOL active = (self.selectedTab == i);
        ABHUDButton *tb = [self makeSegmentButtonWithFrame:CGRectMake(2.0 + (CGFloat)i * (tw + 2.0), 2.0, tw, 26.0)
                                                     title:titles[(NSUInteger)i]
                                                symbolName:icons[(NSUInteger)i]
                                                  selected:active
                                                    accent:ABColorTextPrimary()];
        tb.tag = i;
        [tb addTarget:self action:@selector(onTabSelected:) forControlEvents:UIControlEventTouchUpInside];
        [tabTrack addSubview:tb];
    }

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0.0, 37.5, W, 0.5)];
    sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [tabRow addSubview:sep];
    return y + 38.0;
}

#pragma mark - Card Builders

- (UIView *)buildPresetsCardWithWidth:(CGFloat)W {
    ABProfileStore *store = [ABProfileStore sharedStore];
    ABRuntimePreset *active = store.activePreset;

    UIView *card = [self makeCardWithFrame:CGRectMake(0.0, 0.0, W, 78.0)];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 9.0, 90.0, 18.0)];
    hdr.text = @"情景预设";
    hdr.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    hdr.textColor = ABColorTextSecondary();
    [card addSubview:hdr];

    CGFloat rx = W - 10.0;
    ABHUDButton *addBtn = [self makePillButtonWithFrame:CGRectMake(rx - 58.0, 7.0, 58.0, 22.0)
                                                  title:@"新建"
                                             symbolName:@"plus"
                                               selected:NO
                                                 accent:ABColorTextPrimary()];
    ABApplyContinuousCorners(addBtn.layer, 6.5);
    [addBtn addTarget:self action:@selector(onCreateCustomPreset) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:addBtn];
    rx -= 64.0;

    if (!active.builtIn) {
        ABHUDButton *delBtn = [self makePillButtonWithFrame:CGRectMake(rx - 24.0, 7.0, 24.0, 22.0)
                                                      title:@""
                                                 symbolName:@"trash"
                                                   selected:NO
                                                     accent:ABColorDanger(0.95)];
        ABApplyContinuousCorners(delBtn.layer, 6.5);
        [delBtn addTarget:self action:@selector(onDeleteActivePreset) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:delBtn];
        rx -= 29.0;

        ABHUDButton *renBtn = [self makePillButtonWithFrame:CGRectMake(rx - 24.0, 7.0, 24.0, 22.0)
                                                      title:@""
                                                 symbolName:@"pencil"
                                                   selected:NO
                                                     accent:ABColorTextSecondary()];
        ABApplyContinuousCorners(renBtn.layer, 6.5);
        [renBtn addTarget:self action:@selector(onRenameActivePreset) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:renBtn];
    }

    UIScrollView *strip = [[UIScrollView alloc] initWithFrame:CGRectMake(10.0, 36.0, W - 20.0, 32.0)];
    strip.showsHorizontalScrollIndicator = NO;
    [card addSubview:strip];

    CGFloat sx = 0.0;
    CGRect selectedChipFrame = CGRectZero;
    NSArray<ABRuntimePreset *> *presets = store.presets;
    for (NSUInteger i = 0; i < presets.count; ++i) {
        ABRuntimePreset *p = presets[i];
        BOOL isSel = [p.presetId isEqualToString:active.presetId];
        CGSize textSize = [p.name sizeWithAttributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:11.5 weight:(isSel ? UIFontWeightSemibold : UIFontWeightMedium)]
        }];
        CGFloat btnW = MAX(66.0, ceil(textSize.width) + 22.0);
        CGRect chipFrame = CGRectMake(sx, 1.0, btnW, 28.0);
        ABHUDButton *btn = [self makePillButtonWithFrame:chipFrame
                                                   title:p.name
                                              symbolName:nil
                                                selected:isSel
                                                  accent:ABColorTextPrimary()];
        btn.tag = ABTagPresetBase + (NSInteger)i;
        [btn addTarget:self action:@selector(onPresetChipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [strip addSubview:btn];
        if (isSel) {
            selectedChipFrame = chipFrame;
        }
        sx += btnW + 6.0;
    }
    CGFloat contentW = MAX(sx - 6.0, 0.0);
    strip.contentSize = CGSizeMake(contentW, 32.0);
    CGFloat stripW = CGRectGetWidth(strip.bounds);
    if (!CGRectIsEmpty(selectedChipFrame) && contentW > stripW) {
        CGFloat desiredX = CGRectGetMidX(selectedChipFrame) - stripW * 0.5;
        CGFloat clampedX = MIN(MAX(0.0, desiredX), contentW - stripW);
        strip.contentOffset = CGPointMake(floor(clampedX), 0.0);
    }
    return card;
}

- (UIView *)buildFPSCardWithWidth:(CGFloat)W {
    ABRuntimePreset *active = [ABProfileStore sharedStore].activePreset;
    ABTweaks *tweaks = [ABTweaks sharedTweaks];

    UIView *card = [self makeCardWithFrame:CGRectMake(0.0, 0.0, W, 76.0)];

    UILabel *fpsTitle = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 9.0, 120.0, 18.0)];
    fpsTitle.text = @"目标帧率";
    fpsTitle.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    fpsTitle.textColor = ABColorTextSecondary();
    [card addSubview:fpsTitle];

    UILabel *fpsCapLbl = [[UILabel alloc] initWithFrame:CGRectMake(120.0, 9.0, W - 132.0, 18.0)];
    fpsCapLbl.text = tweaks.thermalThrottledNow
        ? @"温控降频 → 60Hz"
        : [NSString stringWithFormat:@"屏幕上限 %ldHz", (long)tweaks.deviceMaxFPS];
    fpsCapLbl.font = [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightMedium];
    fpsCapLbl.textAlignment = NSTextAlignmentRight;
    fpsCapLbl.textColor = tweaks.thermalThrottledNow ? ABColorAmber(0.96) : ABColorTextMuted();
    [card addSubview:fpsCapLbl];

    UIView *track = [self makeRecessedTrackWithFrame:CGRectMake(10.0, 34.0, W - 20.0, 32.0) cornerRadius:9.5];
    [card addSubview:track];

    NSArray<NSNumber *> *fpsValues = @[@0, @60, @90, @120];
    NSArray<NSString *> *fpsTitles = @[@"原版", @"60Hz", @"90Hz", @"120Hz"];
    CGFloat innerTrackW = CGRectGetWidth(track.bounds) - 4.0;
    CGFloat segGap = 2.0;
    CGFloat segW = (innerTrackW - segGap * 3.0) / 4.0;
    for (NSUInteger i = 0; i < fpsValues.count; ++i) {
        NSInteger val = fpsValues[i].integerValue;
        BOOL supported = (val == 0 || val <= tweaks.deviceMaxFPS);
        BOOL sel = (active.targetFPS == val);
        ABHUDButton *fb = [self makeSegmentButtonWithFrame:CGRectMake(2.0 + (CGFloat)i * (segW + segGap), 2.0, segW, 28.0)
                                                     title:fpsTitles[i]
                                                symbolName:nil
                                                  selected:sel
                                                    accent:ABColorTextPrimary()];
        fb.tag = ABTagFPSBase + val;
        fb.enabled = supported;
        fb.alpha = supported ? 1.0 : 0.32;
        [fb addTarget:self action:@selector(onSelectFPSOption:) forControlEvents:UIControlEventTouchUpInside];
        [track addSubview:fb];
    }
    return card;
}

- (UIView *)buildAFKHeroButtonWithWidth:(CGFloat)W height:(CGFloat)H {
    BOOL afkReduce = [ABProfileStore sharedStore].afkReduceFPS;
    CGFloat toggleH = 36.0;
    CGFloat cardH = MAX(H, 92.0);
    CGFloat heroH = cardH - toggleH;

    UIView *card = [self makeCardWithFrame:CGRectMake(0.0, 0.0, W, cardH)];
    card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.095];
    card.clipsToBounds = YES;

    ABHUDButton *btn = [[ABHUDButton alloc] initWithFrame:CGRectMake(0.0, 0.0, W, heroH)];
    btn.pressScaleEnabled = NO;
    btn.backgroundColor = UIColor.clearColor;
    [btn addTarget:self action:@selector(onEnableAFKMask) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:btn];

    CGFloat badgeSz = 34.0;
    UIView *iconWrap = [[UIView alloc] initWithFrame:CGRectMake(12.0, floor((heroH - badgeSz) * 0.5), badgeSz, badgeSz)];
    iconWrap.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    ABApplyContinuousCorners(iconWrap.layer, 17.0);
    iconWrap.userInteractionEnabled = NO;
    [btn addSubview:iconWrap];

    UIImageView *moon = [[UIImageView alloc] initWithFrame:CGRectMake(8.5, 8.5, 17.0, 17.0)];
    moon.image = ABSymbolImage(@"moon.fill", 15.0, UIImageSymbolWeightMedium);
    moon.tintColor = ABColorTextPrimary();
    moon.contentMode = UIViewContentModeScaleAspectFit;
    moon.userInteractionEnabled = NO;
    [iconWrap addSubview:moon];

    CGFloat tx = 56.0;
    CGFloat tw = W - tx - 12.0;
    CGFloat topY = floor((heroH - 35.0) * 0.5);

    UILabel *tLbl = [[UILabel alloc] initWithFrame:CGRectMake(tx, topY, tw, 18.0)];
    tLbl.text = @"黑屏挂机遮罩";
    tLbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    tLbl.textColor = ABColorTextPrimary();
    tLbl.userInteractionEnabled = NO;
    [btn addSubview:tLbl];

    UILabel *sLbl = [[UILabel alloc] initWithFrame:CGRectMake(tx, topY + 20.0, tw, 15.0)];
    sLbl.text = afkReduce ? @"OLED 纯黑 · 30Hz 省电 · 双击恢复" : @"OLED 纯黑省电 · 双击屏幕恢复";
    sLbl.font = [UIFont systemFontOfSize:10.2 weight:UIFontWeightRegular];
    sLbl.textColor = ABColorTextSecondary();
    sLbl.userInteractionEnabled = NO;
    [btn addSubview:sLbl];

    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(12.0, heroH, W - 24.0, 0.5)];
    sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
    [card addSubview:sep];

    UILabel *reduceLbl = [[UILabel alloc] initWithFrame:CGRectMake(12.0, heroH + 9.0, W - 70.0, 18.0)];
    reduceLbl.text = @"黑屏自动降帧 30Hz";
    reduceLbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    reduceLbl.textColor = afkReduce ? ABColorTextPrimary() : ABColorTextSecondary();
    [card addSubview:reduceLbl];

    UISwitch *reduceSw = [[UISwitch alloc] initWithFrame:CGRectZero];
    reduceSw.on = afkReduce;
    reduceSw.onTintColor = ABColorSoftBlue(1.0);
    reduceSw.tag = ABTagSwitchAFKReduceFPS;
    reduceSw.transform = CGAffineTransformMakeScale(0.70, 0.70);
    reduceSw.center = CGPointMake(W - 30.0, heroH + toggleH * 0.5);
    [reduceSw addTarget:self action:@selector(onToggleChanged:) forControlEvents:UIControlEventValueChanged];
    [card addSubview:reduceSw];

    return card;
}

- (UIView *)buildTogglesCardWithWidth:(CGFloat)W rowHeight:(CGFloat)rowH {
    ABRuntimePreset *active = [ABProfileStore sharedStore].activePreset;
    NSString *muteSub = ABHasUnityAudioMuteHook()
        ? @"静音游戏声音，不压低后台音乐"
        : @"仅静音媒体/过场（当前未命中 Unity 音频）";
    NSArray<NSDictionary *> *rows = @[
        @{@"t": @"温控降频保护", @"s": @"机身过热自动回落 60Hz 防烫", @"on": @(active.thermalThrottle), @"tag": @(ABTagSwitchThermal)},
        @{@"t": @"实时帧率角标", @"s": @"左上角极简显示当前渲染帧率", @"on": @(active.showFPSBadge), @"tag": @(ABTagSwitchFPSBadge)},
        @{@"t": @"隐藏底部横条", @"s": @"自动淡出小白条，防误划退出", @"on": @(active.hideHomeIndicator), @"tag": @(ABTagSwitchHomeIndicator)},
        @{@"t": @"后台音频混音", @"s": @"不打断音乐、播客或画中画", @"on": @(active.mixBackgroundAudio), @"tag": @(ABTagSwitchAudioMix)},
        @{@"t": @"游戏独立静音", @"s": muteSub, @"on": @(active.muteGameAudio), @"tag": @(ABTagSwitchMuteGame)},
        @{@"t": @"挂机保持常亮", @"s": @"连刷代理作战时阻止自动锁屏", @"on": @(active.keepScreenAwake), @"tag": @(ABTagSwitchKeepAwake)},
    ];

    UIView *card = [self makeCardWithFrame:CGRectMake(0.0, 0.0, W, rowH * (CGFloat)rows.count)];
    for (NSUInteger i = 0; i < rows.count; ++i) {
        NSDictionary *item = rows[i];
        CGFloat ry = rowH * (CGFloat)i;

        UILabel *tLbl = [[UILabel alloc] initWithFrame:CGRectMake(12.0, ry + 6.5, W - 74.0, 17.0)];
        tLbl.text = item[@"t"];
        tLbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
        tLbl.textColor = ABColorTextPrimary();
        [card addSubview:tLbl];

        UILabel *sLbl = [[UILabel alloc] initWithFrame:CGRectMake(12.0, ry + 24.0, W - 74.0, 14.0)];
        sLbl.text = item[@"s"];
        sLbl.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightRegular];
        sLbl.textColor = ABColorTextSecondary();
        [card addSubview:sLbl];

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
        sw.on = [item[@"on"] boolValue];
        sw.onTintColor = ABColorSoftBlue(1.0);
        sw.tag = [item[@"tag"] integerValue];
        sw.transform = CGAffineTransformMakeScale(0.76, 0.76);
        sw.center = CGPointMake(W - 31.0, ry + rowH * 0.5);
        [sw addTarget:self action:@selector(onToggleChanged:) forControlEvents:UIControlEventValueChanged];
        [card addSubview:sw];

        if (i + 1 < rows.count) {
            UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(12.0, ry + rowH - 0.5, W - 24.0, 0.5)];
            sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
            [card addSubview:sep];
        }
    }
    return card;
}

- (UIView *)buildDisplayModeCardWithWidth:(CGFloat)W rowHeight:(CGFloat)rowH {
    ABProfileStore *store = [ABProfileStore sharedStore];
    NSArray<NSDictionary *> *modes = @[
        @{@"mode": @(ABOverlayDisplayModeEdgeDock), @"t": @"局内极细白边条（默认）", @"s": @"侧边保留一根纯白微条，静置自动淡隐贴边"},
        @{@"mode": @(ABOverlayDisplayModeStartupOnly), @"t": @"仅登录页显示", @"s": @"进入游戏自动隐藏，可用呼出手势随时唤起"},
        @{@"mode": @(ABOverlayDisplayModeHidden), @"t": @"始终隐藏入口", @"s": @"全程不显示入口，仅通过下方手势呼出"},
    ];

    UIView *card = [self makeCardWithFrame:CGRectMake(0.0, 0.0, W, rowH * (CGFloat)modes.count)];
    card.clipsToBounds = YES;
    for (NSUInteger i = 0; i < modes.count; ++i) {
        NSDictionary *m = modes[i];
        NSInteger modeVal = [m[@"mode"] integerValue];
        BOOL sel = ((NSInteger)store.displayMode == modeVal);

        ABHUDButton *rowBtn = [[ABHUDButton alloc] initWithFrame:CGRectMake(0.0, rowH * (CGFloat)i, W, rowH)];
        rowBtn.pressScaleEnabled = NO;
        rowBtn.tag = ABTagDisplayModeBase + modeVal;
        rowBtn.backgroundColor = sel ? [UIColor colorWithWhite:1.0 alpha:0.09] : UIColor.clearColor;
        [rowBtn addTarget:self action:@selector(onSelectDisplayMode:) forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:rowBtn];

        UIImageView *radio = [[UIImageView alloc] initWithFrame:CGRectMake(11.0, floor((rowH - 15.0) * 0.5), 15.0, 15.0)];
        radio.image = ABSymbolImage(sel ? @"checkmark.circle.fill" : @"circle", 14.0,
                                    sel ? UIImageSymbolWeightSemibold : UIImageSymbolWeightRegular);
        radio.tintColor = sel ? ABColorTextPrimary() : ABColorTextMuted();
        radio.contentMode = UIViewContentModeScaleAspectFit;
        radio.userInteractionEnabled = NO;
        [rowBtn addSubview:radio];

        CGFloat ty = floor((rowH - 30.0) * 0.5);
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(33.0, ty, W - 42.0, 16.0)];
        t.text = m[@"t"];
        t.font = [UIFont systemFontOfSize:12.0 weight:(sel ? UIFontWeightSemibold : UIFontWeightMedium)];
        t.textColor = sel ? ABColorTextPrimary() : [UIColor colorWithWhite:1.0 alpha:0.84];
        t.userInteractionEnabled = NO;
        [rowBtn addSubview:t];

        UILabel *s = [[UILabel alloc] initWithFrame:CGRectMake(33.0, ty + 16.5, W - 42.0, 13.0)];
        s.text = m[@"s"];
        s.font = [UIFont systemFontOfSize:9.8 weight:UIFontWeightRegular];
        s.textColor = ABColorTextSecondary();
        s.userInteractionEnabled = NO;
        [rowBtn addSubview:s];

        if (i + 1 < modes.count) {
            UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(33.0, rowH - 0.5, W - 44.0, 0.5)];
            sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
            sep.userInteractionEnabled = NO;
            [rowBtn addSubview:sep];
        }
    }
    return card;
}

- (UIView *)buildSummonGestureCardWithWidth:(CGFloat)W {
    ABSummonGestureMode cur = [ABProfileStore sharedStore].summonGestureMode;
    UIView *card = [self makeCardWithFrame:CGRectMake(0.0, 0.0, W, 82.0)];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(11.0, 8.0, W - 92.0, 16.0)];
    hdr.text = @"隐藏后快捷呼出";
    hdr.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    hdr.textColor = ABColorTextSecondary();
    [card addSubview:hdr];

    ABHUDButton *previewBtn = [self makePillButtonWithFrame:CGRectMake(W - 76.0, 6.0, 66.0, 20.0)
                                                      title:@"看热区"
                                                 symbolName:@"hand.tap"
                                                   selected:NO
                                                     accent:ABColorTextSecondary()];
    ABApplyContinuousCorners(previewBtn.layer, 6.0);
    [previewBtn addTarget:self action:@selector(onPreviewSummonZone) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:previewBtn];

    UIView *track = [self makeRecessedTrackWithFrame:CGRectMake(9.0, 30.0, W - 18.0, 28.0) cornerRadius:8.5];
    [card addSubview:track];

    NSArray<NSString *> *titles = @[@"顶中3连点", @"左上→右上", @"仅三指"];
    CGFloat innerW = CGRectGetWidth(track.bounds) - 4.0;
    CGFloat gap = 2.0;
    CGFloat segW = (innerW - gap * 2.0) / 3.0;
    for (NSInteger i = 0; i < 3; ++i) {
        BOOL sel = ((NSInteger)cur == i);
        ABHUDButton *sb = [self makeSegmentButtonWithFrame:CGRectMake(2.0 + (CGFloat)i * (segW + gap), 2.0, segW, 24.0)
                                                     title:titles[(NSUInteger)i]
                                                symbolName:nil
                                                  selected:sel
                                                    accent:ABColorTextPrimary()];
        sb.tag = ABTagSummonGestureBase + i;
        [sb addTarget:self action:@selector(onSelectSummonGesture:) forControlEvents:UIControlEventTouchUpInside];
        [track addSubview:sb];
    }

    UILabel *desc = [[UILabel alloc] initWithFrame:CGRectMake(11.0, 62.0, W - 22.0, 14.0)];
    desc.text = [NSString stringWithFormat:@"%@（兼容三指长按）", ABSummonGestureShortHint(cur)];
    desc.font = [UIFont systemFontOfSize:9.8 weight:UIFontWeightRegular];
    desc.textColor = ABColorTextMuted();
    [card addSubview:desc];

    return card;
}

#pragma mark - Wide Landscape Tabs

- (void)populateWidePresetsTabInScrollView:(UIScrollView *)scroll width:(CGFloat)W {
    CGFloat pad = 12.0;
    CGFloat colGap = 10.0;
    CGFloat leftW = floor((W - pad * 2.0 - colGap) * 0.455);
    CGFloat rightW = W - pad * 2.0 - colGap - leftW;
    CGFloat rightX = pad + leftW + colGap;

    UIView *togglesCard = [self buildTogglesCardWithWidth:rightW rowHeight:45.0];
    CGRect tf = togglesCard.frame;
    tf.origin = CGPointMake(rightX, pad);
    togglesCard.frame = tf;
    [scroll addSubview:togglesCard];

    CGFloat ly = pad;
    UIView *presetsCard = [self buildPresetsCardWithWidth:leftW];
    CGRect pf = presetsCard.frame;
    pf.origin = CGPointMake(pad, ly);
    presetsCard.frame = pf;
    [scroll addSubview:presetsCard];
    ly += CGRectGetHeight(pf) + 10.0;

    UIView *fpsCard = [self buildFPSCardWithWidth:leftW];
    CGRect ff = fpsCard.frame;
    ff.origin = CGPointMake(pad, ly);
    fpsCard.frame = ff;
    [scroll addSubview:fpsCard];
    ly += CGRectGetHeight(ff) + 10.0;

    CGFloat afkH = MAX(76.0, CGRectGetMaxY(tf) - ly);
    UIView *afkHero = [self buildAFKHeroButtonWithWidth:leftW height:afkH];
    CGRect af = afkHero.frame;
    af.origin = CGPointMake(pad, ly);
    afkHero.frame = af;
    [scroll addSubview:afkHero];

    CGFloat totalH = MAX(CGRectGetMaxY(tf), CGRectGetMaxY(af)) + pad;
    scroll.contentSize = CGSizeMake(W, totalH);
}

- (void)populateWideSettingsTabInScrollView:(UIScrollView *)scroll width:(CGFloat)W {
    CGFloat pad = 10.0;
    CGFloat colGap = 10.0;
    CGFloat leftW = floor((W - pad * 2.0 - colGap) * 0.50);
    CGFloat rightW = W - pad * 2.0 - colGap - leftW;
    CGFloat rightX = pad + leftW + colGap;

    UILabel *modeHdr = [[UILabel alloc] initWithFrame:CGRectMake(pad + 2.0, pad, leftW - 4.0, 15.0)];
    modeHdr.text = @"悬浮入口显示策略";
    modeHdr.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    modeHdr.textColor = ABColorTextSecondary();
    [scroll addSubview:modeHdr];

    UIView *modeCard = [self buildDisplayModeCardWithWidth:leftW rowHeight:43.0];
    CGRect mf = modeCard.frame;
    mf.origin = CGPointMake(pad, pad + 19.0);
    modeCard.frame = mf;
    [scroll addSubview:modeCard];

    UIView *gestureCard = [self buildSummonGestureCardWithWidth:leftW];
    CGRect gf = gestureCard.frame;
    gf.origin = CGPointMake(pad, CGRectGetMaxY(mf) + 8.0);
    gestureCard.frame = gf;
    [scroll addSubview:gestureCard];

    BOOL tempHidden = [self isTemporarilyHiddenNow];
    CGFloat btnY = CGRectGetMaxY(gf) + 8.0;
    CGFloat halfW = floor((leftW - 8.0) * 0.5);
    NSString *hideBtnTitle = tempHidden
        ? [NSString stringWithFormat:@"恢复（%@）", [self temporaryHideStatusBadgeText]]
        : @"暂时隐藏";
    ABHUDButton *snoozeBtn = [self makePillButtonWithFrame:CGRectMake(pad, btnY, halfW, 34.0)
                                                     title:hideBtnTitle
                                                symbolName:(tempHidden ? @"eye" : @"eye.slash")
                                                  selected:tempHidden
                                                    accent:(tempHidden ? ABColorSoftBlue(1.0) : ABColorTextSecondary())];
    [snoozeBtn addTarget:self action:@selector(onHeaderHideButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:snoozeBtn];

    ABHUDButton *resetPosBtn = [self makePillButtonWithFrame:CGRectMake(pad + halfW + 8.0, btnY, leftW - halfW - 8.0, 34.0)
                                                       title:@"重置位置"
                                                  symbolName:@"arrow.counterclockwise"
                                                    selected:NO
                                                      accent:ABColorTextSecondary()];
    [resetPosBtn addTarget:self action:@selector(onResetDockPosition) forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:resetPosBtn];

    UILabel *diagHdr = [[UILabel alloc] initWithFrame:CGRectMake(rightX + 2.0, pad, rightW - 56.0, 15.0)];
    diagHdr.text = @"实时运行诊断";
    diagHdr.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    diagHdr.textColor = ABColorTextSecondary();
    [scroll addSubview:diagHdr];

    UILabel *safeTag = [[UILabel alloc] initWithFrame:CGRectMake(rightX + rightW - 50.0, pad, 48.0, 15.0)];
    safeTag.text = @"已脱敏";
    safeTag.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightMedium];
    safeTag.textAlignment = NSTextAlignmentRight;
    safeTag.textColor = ABColorTextMuted();
    [scroll addSubview:safeTag];

    CGFloat diagTop = pad + 19.0;
    CGFloat diagCardH = MAX(140.0, btnY - 8.0 - diagTop);
    UIView *diagCard = [self makeRecessedTrackWithFrame:CGRectMake(rightX, diagTop, rightW, diagCardH) cornerRadius:12.0];
    [scroll addSubview:diagCard];

    UIScrollView *diagScroll = [[UIScrollView alloc] initWithFrame:CGRectInset(diagCard.bounds, 10.0, 8.0)];
    diagScroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    [diagCard addSubview:diagScroll];

    NSString *diagText = [self formattedDiagnosticsReport];
    UILabel *diagLbl = [[UILabel alloc] initWithFrame:CGRectMake(0.0, 0.0, CGRectGetWidth(diagScroll.bounds), 10.0)];
    diagLbl.text = diagText;
    diagLbl.numberOfLines = 0;
    diagLbl.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    diagLbl.textColor = [UIColor colorWithWhite:1.0 alpha:0.84];
    CGSize fit = [diagLbl sizeThatFits:CGSizeMake(CGRectGetWidth(diagScroll.bounds), CGFLOAT_MAX)];
    diagLbl.frame = CGRectMake(0.0, 0.0, CGRectGetWidth(diagScroll.bounds), ceil(fit.height));
    [diagScroll addSubview:diagLbl];
    diagScroll.contentSize = CGSizeMake(CGRectGetWidth(diagScroll.bounds), ceil(fit.height) + 4.0);

    ABHUDButton *copyBtn = [self makePillButtonWithFrame:CGRectMake(rightX, btnY, rightW, 34.0)
                                                   title:@"复制脱敏诊断报告"
                                              symbolName:@"doc.on.doc"
                                                selected:YES
                                                  accent:ABColorTextPrimary()];
    [copyBtn addTarget:self action:@selector(onCopyDiagnostics) forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:copyBtn];

    CGFloat totalH = MAX(CGRectGetMaxY(resetPosBtn.frame), CGRectGetMaxY(copyBtn.frame)) + pad;
    scroll.contentSize = CGSizeMake(W, totalH);
}

#pragma mark - Compact Portrait / Split-View Tabs

- (void)populateCompactPresetsTabInScrollView:(UIScrollView *)scroll width:(CGFloat)W {
    CGFloat pad = 12.0;
    CGFloat innerW = W - pad * 2.0;
    CGFloat y = 10.0;

    UIView *presetsCard = [self buildPresetsCardWithWidth:innerW];
    CGRect pf = presetsCard.frame;
    pf.origin = CGPointMake(pad, y);
    presetsCard.frame = pf;
    [scroll addSubview:presetsCard];
    y += CGRectGetHeight(pf) + 10.0;

    UIView *fpsCard = [self buildFPSCardWithWidth:innerW];
    CGRect ff = fpsCard.frame;
    ff.origin = CGPointMake(pad, y);
    fpsCard.frame = ff;
    [scroll addSubview:fpsCard];
    y += CGRectGetHeight(ff) + 10.0;

    UIView *afkHero = [self buildAFKHeroButtonWithWidth:innerW height:92.0];
    CGRect af = afkHero.frame;
    af.origin = CGPointMake(pad, y);
    afkHero.frame = af;
    [scroll addSubview:afkHero];
    y += CGRectGetHeight(af) + 10.0;

    UIView *togglesCard = [self buildTogglesCardWithWidth:innerW rowHeight:45.0];
    CGRect tf = togglesCard.frame;
    tf.origin = CGPointMake(pad, y);
    togglesCard.frame = tf;
    [scroll addSubview:togglesCard];
    y += CGRectGetHeight(tf) + 14.0;

    scroll.contentSize = CGSizeMake(W, y);
}

- (void)populateCompactSettingsTabInScrollView:(UIScrollView *)scroll width:(CGFloat)W {
    CGFloat pad = 12.0;
    CGFloat innerW = W - pad * 2.0;
    CGFloat y = 10.0;

    UILabel *modeHdr = [[UILabel alloc] initWithFrame:CGRectMake(pad + 2.0, y, innerW - 4.0, 16.0)];
    modeHdr.text = @"悬浮入口显示策略";
    modeHdr.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    modeHdr.textColor = ABColorTextSecondary();
    [scroll addSubview:modeHdr];
    y += 20.0;

    UIView *modeCard = [self buildDisplayModeCardWithWidth:innerW rowHeight:48.0];
    CGRect mf = modeCard.frame;
    mf.origin = CGPointMake(pad, y);
    modeCard.frame = mf;
    [scroll addSubview:modeCard];
    y += CGRectGetHeight(mf) + 10.0;

    UIView *gestureCard = [self buildSummonGestureCardWithWidth:innerW];
    CGRect gf = gestureCard.frame;
    gf.origin = CGPointMake(pad, y);
    gestureCard.frame = gf;
    [scroll addSubview:gestureCard];
    y += CGRectGetHeight(gf) + 10.0;

    BOOL tempHidden = [self isTemporarilyHiddenNow];
    CGFloat halfW = floor((innerW - 8.0) * 0.5);
    ABHUDButton *snoozeBtn = [self makePillButtonWithFrame:CGRectMake(pad, y, halfW, 36.0)
                                                     title:(tempHidden ? @"恢复显示" : @"暂时隐藏")
                                                symbolName:(tempHidden ? @"eye" : @"eye.slash")
                                                  selected:tempHidden
                                                    accent:(tempHidden ? ABColorSoftBlue(1.0) : ABColorTextSecondary())];
    [snoozeBtn addTarget:self action:@selector(onHeaderHideButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:snoozeBtn];

    ABHUDButton *resetPosBtn = [self makePillButtonWithFrame:CGRectMake(pad + halfW + 8.0, y, innerW - halfW - 8.0, 36.0)
                                                       title:@"重置位置"
                                                  symbolName:@"arrow.counterclockwise"
                                                    selected:NO
                                                      accent:ABColorTextSecondary()];
    [resetPosBtn addTarget:self action:@selector(onResetDockPosition) forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:resetPosBtn];
    y += 46.0;

    UILabel *diagHdr = [[UILabel alloc] initWithFrame:CGRectMake(pad + 2.0, y, innerW - 4.0, 16.0)];
    diagHdr.text = @"实时运行诊断（已脱敏，不含账号凭据）";
    diagHdr.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    diagHdr.textColor = ABColorTextSecondary();
    [scroll addSubview:diagHdr];
    y += 22.0;

    NSString *diagText = [self formattedDiagnosticsReport];
    UILabel *diagLbl = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 9.0, innerW - 20.0, 10.0)];
    diagLbl.text = diagText;
    diagLbl.numberOfLines = 0;
    diagLbl.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    diagLbl.textColor = [UIColor colorWithWhite:1.0 alpha:0.84];
    CGSize fit = [diagLbl sizeThatFits:CGSizeMake(innerW - 20.0, CGFLOAT_MAX)];
    diagLbl.frame = CGRectMake(10.0, 9.0, innerW - 20.0, ceil(fit.height));

    UIView *diagCard = [self makeRecessedTrackWithFrame:CGRectMake(pad, y, innerW, CGRectGetHeight(diagLbl.frame) + 18.0)
                                           cornerRadius:11.0];
    [diagCard addSubview:diagLbl];
    [scroll addSubview:diagCard];
    y += CGRectGetHeight(diagCard.frame) + 10.0;

    ABHUDButton *copyBtn = [self makePillButtonWithFrame:CGRectMake(pad, y, innerW, 36.0)
                                                   title:@"复制脱敏诊断报告"
                                              symbolName:@"doc.on.doc"
                                                selected:YES
                                                  accent:ABColorTextPrimary()];
    [copyBtn addTarget:self action:@selector(onCopyDiagnostics) forControlEvents:UIControlEventTouchUpInside];
    [scroll addSubview:copyBtn];
    y += 48.0;

    scroll.contentSize = CGSizeMake(W, y);
}

#pragma mark - Control Handlers

- (void)onHeaderHideButtonTapped {
    ABHapticSelection();
    if ([self isTemporarilyHiddenNow]) {
        self.tempHideForSession = NO;
        self.tempHideUntilMonotonic = 0.0;
        self.hasRenderedTrigger = NO;
        [self syncStateNow];
        [self rebuildConsoleContents];
        [self showToast:@"已恢复悬浮入口显示"];
        return;
    }
    [self presentSnoozePopover];
}

- (void)onSelectSnoozeOption:(UIButton *)sender {
    NSInteger code = sender.tag - ABTagSnoozeBase;
    ABHapticImpact(UIImpactFeedbackStyleMedium);
    NSString *banner = nil;
    if (code == 999) {
        self.tempHideForSession = YES;
        self.tempHideUntilMonotonic = 0.0;
        banner = @"本次已关闭悬浮入口 · 重启游戏后自动恢复";
    } else {
        NSInteger mins = (code > 0) ? code : 15;
        self.tempHideForSession = NO;
        self.tempHideUntilMonotonic = CACurrentMediaTime() + (double)mins * 60.0;
        banner = [NSString stringWithFormat:@"悬浮入口已隐藏 %ld 分钟 · 到期自动恢复", (long)mins];
    }
    [self dismissSnoozePopoverAnimated:NO];
    [self closeConsoleAnimated:YES];
    [self syncStateNow];
    [self showSummonGuideOverlayWithBanner:banner];
}

- (void)onSelectSummonGesture:(UIButton *)sender {
    NSInteger val = sender.tag - ABTagSummonGestureBase;
    ABHapticSelection();
    [ABProfileStore sharedStore].summonGestureMode = (ABSummonGestureMode)val;
    [self.topCenterTapTimes removeAllObjects];
    self.cornerStep1Time = 0.0;
    [self rebuildConsoleContents];
    [self showSummonGuideOverlayWithBanner:nil];
    [self showToast:[NSString stringWithFormat:@"呼出方式：%@", ABSummonGestureShortHint((ABSummonGestureMode)val)]];
}

- (void)onPreviewSummonZone {
    ABHapticSelection();
    [self showSummonGuideOverlayWithBanner:nil];
}

- (void)onTabSelected:(UIButton *)sender {
    if (self.selectedTab == sender.tag) return;
    ABHapticSelection();
    [self dismissSnoozePopoverAnimated:NO];
    [self captureActiveScrollOffset];
    self.selectedTab = sender.tag;
    [self rebuildConsoleContents];
}

- (void)onSelectBiliChannel {
    ABHapticSelection();
    [self.delegate overlayHUDSelectChannel:YES];
    [self rebuildConsoleContents];
}

- (void)onSelectOfficialChannel {
    ABHapticSelection();
    [self.delegate overlayHUDSelectChannel:NO];
    [self rebuildConsoleContents];
}

- (void)onLockedChannelTapped {
    ABHapticSelection();
    [self showToast:@"已进入游戏，换服请先在游戏内退出登录"];
}

- (void)onQuickAccountSwitch {
    ABHapticSelection();
    [self.delegate overlayHUDTriggerQuickAccountSwitch];
}

- (void)onPresetChipTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - ABTagPresetBase;
    NSArray<ABRuntimePreset *> *presets = [ABProfileStore sharedStore].presets;
    if (idx < 0 || (NSUInteger)idx >= presets.count) return;
    ABRuntimePreset *chosen = presets[(NSUInteger)idx];
    ABHapticSelection();
    [[ABProfileStore sharedStore] selectPresetWithId:chosen.presetId];
    [[ABTweaks sharedTweaks] applyPreset:chosen];
    [self rebuildConsoleContents];
    [self showToast:[NSString stringWithFormat:@"已切换至「%@」", chosen.name]];
}

- (void)onCreateCustomPreset {
    ABHapticSelection();
    UIViewController *top = ABTop();
    if (!top || [top isKindOfClass:UIAlertController.class]) {
        ABRuntimePreset *created = [[ABProfileStore sharedStore] createCustomPresetFromActiveWithName:nil];
        [[ABTweaks sharedTweaks] applyPreset:created];
        [self rebuildConsoleContents];
        [self showToast:[NSString stringWithFormat:@"已新建「%@」", created.name]];
        return;
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"新建情景配置"
                                                                   message:@"基于当前参数创建独立配置，留空自动命名为「配置 N」"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"例如：肉鸽高刷 / 睡前挂机";
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"创建" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *act) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        __strong UIAlertController *strongAlert = weakAlert;
        if (!strongSelf || !strongAlert) return;
        NSString *name = strongAlert.textFields.firstObject.text;
        ABRuntimePreset *created = [[ABProfileStore sharedStore] createCustomPresetFromActiveWithName:name];
        [[ABTweaks sharedTweaks] applyPreset:created];
        [strongSelf rebuildConsoleContents];
        [strongSelf showToast:[NSString stringWithFormat:@"已创建「%@」", created.name]];
    }]];
    [top presentViewController:alert animated:YES completion:nil];
}

- (void)onRenameActivePreset {
    ABRuntimePreset *active = [ABProfileStore sharedStore].activePreset;
    if (!active || active.builtIn) return;
    ABHapticSelection();
    UIViewController *top = ABTop();
    if (!top || [top isKindOfClass:UIAlertController.class]) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重命名配置"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = active.name;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *act) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        __strong UIAlertController *strongAlert = weakAlert;
        if (!strongSelf || !strongAlert) return;
        NSString *newName = strongAlert.textFields.firstObject.text ?: @"";
        if ([[ABProfileStore sharedStore] renamePresetWithId:active.presetId toName:newName]) {
            [strongSelf rebuildConsoleContents];
            [strongSelf showToast:@"已重命名配置"];
        }
    }]];
    [top presentViewController:alert animated:YES completion:nil];
}

- (void)onDeleteActivePreset {
    ABRuntimePreset *active = [ABProfileStore sharedStore].activePreset;
    if (!active || active.builtIn) return;
    ABHapticImpact(UIImpactFeedbackStyleMedium);
    if ([[ABProfileStore sharedStore] deletePresetWithId:active.presetId]) {
        [[ABTweaks sharedTweaks] applyPreset:[ABProfileStore sharedStore].activePreset];
        [self rebuildConsoleContents];
        [self showToast:[NSString stringWithFormat:@"已删除「%@」", active.name]];
    }
}

- (void)onSelectFPSOption:(UIButton *)sender {
    NSInteger fps = sender.tag - ABTagFPSBase;
    ABHapticSelection();
    [[ABProfileStore sharedStore] updateActivePresetWithBlock:^(ABRuntimePreset *preset) {
        preset.targetFPS = fps;
    }];
    [[ABTweaks sharedTweaks] applyPreset:[ABProfileStore sharedStore].activePreset];
    [self rebuildConsoleContents];
    [self showToast:(fps > 0 ? [NSString stringWithFormat:@"目标帧率已设为 %ldHz", (long)fps] : @"已恢复游戏原版帧率")];
}

- (void)onToggleChanged:(UISwitch *)sw {
    BOOL on = sw.isOn;
    NSInteger tag = sw.tag;
    ABHapticSelection();
    if (tag == ABTagSwitchAFKReduceFPS) {
        [ABProfileStore sharedStore].afkReduceFPS = on;
        [[ABTweaks sharedTweaks] applyPreset:[ABProfileStore sharedStore].activePreset];
        [self rebuildConsoleContents];
        return;
    }
    [[ABProfileStore sharedStore] updateActivePresetWithBlock:^(ABRuntimePreset *preset) {
        switch (tag) {
            case ABTagSwitchThermal: preset.thermalThrottle = on; break;
            case ABTagSwitchFPSBadge: preset.showFPSBadge = on; break;
            case ABTagSwitchHomeIndicator: preset.hideHomeIndicator = on; break;
            case ABTagSwitchAudioMix: preset.mixBackgroundAudio = on; break;
            case ABTagSwitchMuteGame: preset.muteGameAudio = on; break;
            case ABTagSwitchKeepAwake: preset.keepScreenAwake = on; break;
            default: break;
        }
    }];
    [[ABTweaks sharedTweaks] applyPreset:[ABProfileStore sharedStore].activePreset];
    if (tag == ABTagSwitchThermal) {
        [self rebuildConsoleContents];
    }
}

- (void)onEnableAFKMask {
    UIWindow *win = self.window;
    ABHapticImpact(UIImpactFeedbackStyleMedium);
    [self closeConsoleAnimated:YES];
    [[ABTweaks sharedTweaks] setAFKMaskActive:YES inWindow:win];
}

- (void)onSelectDisplayMode:(UIButton *)sender {
    NSInteger modeVal = sender.tag - ABTagDisplayModeBase;
    ABHapticSelection();
    [ABProfileStore sharedStore].displayMode = (ABOverlayDisplayMode)modeVal;
    self.hasRenderedTrigger = NO;
    [self syncStateNow];
    [self rebuildConsoleContents];
    [self showToast:@"显示策略已更新"];
}

- (void)onResetDockPosition {
    ABHapticImpact(UIImpactFeedbackStyleLight);
    [[ABProfileStore sharedStore] resetDockPosition];
    self.hasRenderedTrigger = NO;
    [self syncStateWithAnimatedTriggerFrame:YES];
    [self showToast:@"已重置到默认位置"];
}

- (NSString *)formattedDiagnosticsReport {
    NSString *baseDiag = [self.delegate overlayHUDBuildSanitizedDiagnostics] ?: @"诊断信息不可用";
    if (ABIsPureChannelOnlyMode()) {
        return baseDiag;
    }
    ABSummonGestureMode gm = [ABProfileStore sharedStore].summonGestureMode;
    BOOL tempHidden = [self isTemporarilyHiddenNow];
    return [NSString stringWithFormat:@"%@\n呼出热区: %@%@",
            baseDiag,
            ABSummonGestureShortHint(gm),
            tempHidden ? [NSString stringWithFormat:@"（%@）", [self temporaryHideStatusBadgeText]] : @""];
}

- (void)onCopyDiagnostics {
    ABHapticSelection();
    NSString *diag = [self formattedDiagnosticsReport];
    if (diag.length > 0) {
        UIPasteboard.generalPasteboard.string = diag;
        [self showToast:@"已复制脱敏诊断报告"];
    }
}

@end
