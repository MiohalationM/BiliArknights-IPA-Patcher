#import "ABTweaks.h"
#import "ABBridge.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>
#import <stdatomic.h>

// Tracked runtime state for Objective-C method swizzles (atomic for cross-thread Unity/audio callbacks).
static _Atomic(int32_t) gEffectiveTargetFPS = 0;
static _Atomic(int32_t) gInsideUnityFPSApply = 0;
static _Atomic(int32_t) gUnityFPSNeedsReapply = 0;
static _Atomic(int32_t) gHideHomeIndicator = 0;
static _Atomic(int32_t) gMixBackgroundAudio = 0;
static _Atomic(int32_t) gMuteGameAudio = 0;
static _Atomic(int32_t) gKeepScreenAwake = 0;
static _Atomic(int32_t) gAFKMaskActive = 0;
static _Atomic(uintptr_t) gFPSMeterDisplayLinkPtr = 0;
static _Atomic(uint32_t) gMetalPresentedFrames = 0;

static NSHashTable<CADisplayLink *> *gTrackedDisplayLinks = nil;
static NSHashTable<AVPlayer *> *gTrackedAVPlayers = nil;
static NSMutableSet<NSString *> *gHookedVCClasses = nil;
static NSMutableSet<NSNumber *> *gOurHookIMPs = nil;

// Original IMPs
static void (*gOrigDisplayLinkSetFPS)(id, SEL, NSInteger) = NULL;
static void (*gOrigDisplayLinkSetRange)(id, SEL, CAFrameRateRange) API_AVAILABLE(ios(15.0)) = NULL;
static void (*gOrigDisplayLinkSetFrameInterval)(id, SEL, NSInteger) = NULL;
static void (*gOrigDisplayLinkAddToRunLoop)(id, SEL, NSRunLoop *, NSRunLoopMode) = NULL;
static id (*gOrigMetalNextDrawable)(id, SEL) = NULL;
static BOOL (*gOrigAudioSetCat)(id, SEL, AVAudioSessionCategory, NSError **) = NULL;
static BOOL (*gOrigAudioSetCatOpts)(id, SEL, AVAudioSessionCategory, AVAudioSessionCategoryOptions, NSError **) = NULL;
static BOOL (*gOrigAudioSetCatModeOpts)(id, SEL, AVAudioSessionCategory, AVAudioSessionMode, AVAudioSessionCategoryOptions, NSError **) = NULL;
static BOOL (*gOrigAudioSetCatModePolicyOpts)(id, SEL, AVAudioSessionCategory, AVAudioSessionMode, AVAudioSessionRouteSharingPolicy, AVAudioSessionCategoryOptions, NSError **) = NULL;
static void (*gOrigAVPlayerSetMuted)(id, SEL, BOOL) = NULL;
static void (*gOrigAVPlayerSetVolume)(id, SEL, float) = NULL;
static void (*gOrigAVPlayerPlay)(id, SEL) = NULL;
static void (*gOrigAVPlayerSetRate)(id, SEL, float) = NULL;
static void (*gOrigAVAudioPlayerSetVolume)(id, SEL, float) = NULL;
static BOOL (*gOrigAVAudioPlayerPlay)(id, SEL) = NULL;
static void (*gOrigAppSetIdleTimer)(id, SEL, BOOL) = NULL;
static NSHashTable<AVAudioPlayer *> *gTrackedAVAudioPlayers = nil;

static BOOL ABIsFPSMeterDisplayLink(CADisplayLink *link) {
    if (!link) return NO;
    uintptr_t meterPtr = atomic_load(&gFPSMeterDisplayLinkPtr);
    return meterPtr != 0 && (uintptr_t)(__bridge void *)link == meterPtr;
}

static void ABTrackDisplayLink(CADisplayLink *link) {
    if (!link || ABIsFPSMeterDisplayLink(link)) return;
    @synchronized(gTrackedDisplayLinks) {
        [gTrackedDisplayLinks addObject:link];
    }
}

static void ABTrackAVPlayer(AVPlayer *player) {
    if (!player) return;
    @synchronized(gTrackedAVPlayers) {
        [gTrackedAVPlayers addObject:player];
    }
}

static void ABEnforceAVPlayerMuteIfNeeded(AVPlayer *player) {
    if (!player || !atomic_load(&gMuteGameAudio)) return;
    if (gOrigAVPlayerSetMuted) {
        gOrigAVPlayerSetMuted(player, @selector(setMuted:), YES);
    }
    if (gOrigAVPlayerSetVolume) {
        gOrigAVPlayerSetVolume(player, @selector(setVolume:), 0.0f);
    }
}

static void ABTrackAVAudioPlayer(AVAudioPlayer *player) {
    if (!player || !gTrackedAVAudioPlayers) return;
    @synchronized(gTrackedAVAudioPlayers) {
        [gTrackedAVAudioPlayers addObject:player];
    }
}

static void ABSwizzledAVAudioPlayerSetVolume(AVAudioPlayer *self, SEL _cmd, float volume) {
    ABTrackAVAudioPlayer(self);
    float eff = atomic_load(&gMuteGameAudio) ? 0.0f : volume;
    if (gOrigAVAudioPlayerSetVolume) {
        gOrigAVAudioPlayerSetVolume(self, _cmd, eff);
    }
}

static BOOL ABSwizzledAVAudioPlayerPlay(AVAudioPlayer *self, SEL _cmd) {
    ABTrackAVAudioPlayer(self);
    if (atomic_load(&gMuteGameAudio) && gOrigAVAudioPlayerSetVolume) {
        gOrigAVAudioPlayerSetVolume(self, @selector(setVolume:), 0.0f);
    }
    return gOrigAVAudioPlayerPlay ? gOrigAVAudioPlayerPlay(self, _cmd) : NO;
}

API_AVAILABLE(ios(15.0))
static CAFrameRateRange ABFrameRateRangeForTargetFPS(int32_t target) {
    float f = (float)target;
    if (target >= 120) {
        return CAFrameRateRangeMake(60.0f, f, f);
    }
    if (target >= 90) {
        return CAFrameRateRangeMake(60.0f, f, f);
    }
    if (target >= 60) {
        return CAFrameRateRangeMake(30.0f, f, f);
    }
    return CAFrameRateRangeMake(f, f, f);
}

static void ABApplyTargetFPSToDisplayLink(CADisplayLink *link, int32_t target) {
    if (!link || ABIsFPSMeterDisplayLink(link)) return;
    if (@available(iOS 15.0, *)) {
        if (gOrigDisplayLinkSetRange) {
            CAFrameRateRange range = (target > 0) ? ABFrameRateRangeForTargetFPS(target) : CAFrameRateRangeDefault;
            gOrigDisplayLinkSetRange(link, @selector(setPreferredFrameRateRange:), range);
            return;
        }
    }
    if (gOrigDisplayLinkSetFPS) {
        gOrigDisplayLinkSetFPS(link, @selector(setPreferredFramesPerSecond:), target > 0 ? (NSInteger)target : 0);
    }
}

static void ABSwizzledSetPreferredFPS(CADisplayLink *self, SEL _cmd, NSInteger fps) {
    if (!ABIsFPSMeterDisplayLink(self)) {
        ABTrackDisplayLink(self);
        int32_t target = atomic_load(&gEffectiveTargetFPS);
        if (target > 0) {
            if (fps != (NSInteger)target && !atomic_load(&gInsideUnityFPSApply)) {
                atomic_store(&gUnityFPSNeedsReapply, 1);
            }
            if (@available(iOS 15.0, *)) {
                if (gOrigDisplayLinkSetRange) {
                    gOrigDisplayLinkSetRange(self, @selector(setPreferredFrameRateRange:),
                                             ABFrameRateRangeForTargetFPS(target));
                    return;
                }
            }
            fps = (NSInteger)target;
        }
    }
    if (gOrigDisplayLinkSetFPS) {
        gOrigDisplayLinkSetFPS(self, _cmd, fps);
    }
}

API_AVAILABLE(ios(15.0))
static void ABSwizzledSetPreferredFrameRateRange(CADisplayLink *self, SEL _cmd, CAFrameRateRange range) {
    if (!ABIsFPSMeterDisplayLink(self)) {
        ABTrackDisplayLink(self);
        int32_t target = atomic_load(&gEffectiveTargetFPS);
        if (target > 0) {
            if ((int32_t)llroundf(range.preferred) != target && !atomic_load(&gInsideUnityFPSApply)) {
                atomic_store(&gUnityFPSNeedsReapply, 1);
            }
            range = ABFrameRateRangeForTargetFPS(target);
        }
    }
    if (gOrigDisplayLinkSetRange) {
        gOrigDisplayLinkSetRange(self, _cmd, range);
    }
}

static void ABSwizzledSetFrameInterval(CADisplayLink *self, SEL _cmd, NSInteger interval) {
    if (!ABIsFPSMeterDisplayLink(self)) {
        ABTrackDisplayLink(self);
        int32_t target = atomic_load(&gEffectiveTargetFPS);
        if (target > 0) {
            if (!atomic_load(&gInsideUnityFPSApply)) {
                atomic_store(&gUnityFPSNeedsReapply, 1);
            }
            ABApplyTargetFPSToDisplayLink(self, target);
            return;
        }
    }
    if (gOrigDisplayLinkSetFrameInterval) {
        gOrigDisplayLinkSetFrameInterval(self, _cmd, interval);
    }
}

static void ABSwizzledDisplayLinkAddToRunLoop(CADisplayLink *self, SEL _cmd, NSRunLoop *runloop, NSRunLoopMode mode) {
    if (gOrigDisplayLinkAddToRunLoop) {
        gOrigDisplayLinkAddToRunLoop(self, _cmd, runloop, mode);
    }
    if (!ABIsFPSMeterDisplayLink(self)) {
        ABTrackDisplayLink(self);
        int32_t target = atomic_load(&gEffectiveTargetFPS);
        if (target > 0) {
            ABApplyTargetFPSToDisplayLink(self, target);
        }
    }
}

static id ABSwizzledMetalNextDrawable(id self, SEL _cmd) {
    id drawable = gOrigMetalNextDrawable ? gOrigMetalNextDrawable(self, _cmd) : nil;
    if (drawable) {
        atomic_fetch_add_explicit(&gMetalPresentedFrames, 1, memory_order_relaxed);
    }
    return drawable;
}

static AVAudioSessionCategory ABAdjustedAudioCategory(AVAudioSessionCategory category) {
    if (!atomic_load(&gMixBackgroundAudio)) return category;
    if ([category isEqualToString:AVAudioSessionCategorySoloAmbient]) {
        return AVAudioSessionCategoryAmbient;
    }
    return category;
}

static AVAudioSessionCategoryOptions ABAdjustedAudioOptions(AVAudioSessionCategory category,
                                                            AVAudioSessionCategoryOptions options) {
    if (!atomic_load(&gMixBackgroundAudio)) return options;
    if ([category isEqualToString:AVAudioSessionCategoryAmbient]) {
        // AVAudioSessionCategoryAmbient mixes automatically; MixWithOthers is invalid (-50 BadParam).
        return 0;
    }
    if ([category isEqualToString:AVAudioSessionCategoryPlayback] ||
        [category isEqualToString:AVAudioSessionCategoryPlayAndRecord]) {
        return options | AVAudioSessionCategoryOptionMixWithOthers;
    }
    return options;
}

static BOOL ABSwizzledAudioSetCat(AVAudioSession *self, SEL _cmd, AVAudioSessionCategory cat, NSError **outError) {
    if (atomic_load(&gMixBackgroundAudio) && gOrigAudioSetCatOpts) {
        AVAudioSessionCategory adj = ABAdjustedAudioCategory(cat);
        AVAudioSessionCategoryOptions opts = ABAdjustedAudioOptions(adj, 0);
        return gOrigAudioSetCatOpts(self, @selector(setCategory:withOptions:error:), adj, opts, outError);
    }
    return gOrigAudioSetCat ? gOrigAudioSetCat(self, _cmd, cat, outError) : NO;
}

static BOOL ABSwizzledAudioSetCatOpts(AVAudioSession *self, SEL _cmd, AVAudioSessionCategory cat,
                                      AVAudioSessionCategoryOptions opts, NSError **outError) {
    AVAudioSessionCategory adj = ABAdjustedAudioCategory(cat);
    AVAudioSessionCategoryOptions adjOpts = ABAdjustedAudioOptions(adj, opts);
    return gOrigAudioSetCatOpts ? gOrigAudioSetCatOpts(self, _cmd, adj, adjOpts, outError) : NO;
}

static BOOL ABSwizzledAudioSetCatModeOpts(AVAudioSession *self, SEL _cmd, AVAudioSessionCategory cat,
                                          AVAudioSessionMode mode, AVAudioSessionCategoryOptions opts,
                                          NSError **outError) {
    AVAudioSessionCategory adj = ABAdjustedAudioCategory(cat);
    AVAudioSessionCategoryOptions adjOpts = ABAdjustedAudioOptions(adj, opts);
    return gOrigAudioSetCatModeOpts ? gOrigAudioSetCatModeOpts(self, _cmd, adj, mode, adjOpts, outError) : NO;
}

static BOOL ABSwizzledAudioSetCatModePolicyOpts(AVAudioSession *self, SEL _cmd, AVAudioSessionCategory cat,
                                                AVAudioSessionMode mode, AVAudioSessionRouteSharingPolicy policy,
                                                AVAudioSessionCategoryOptions opts, NSError **outError) {
    AVAudioSessionCategory adj = ABAdjustedAudioCategory(cat);
    AVAudioSessionCategoryOptions adjOpts = ABAdjustedAudioOptions(adj, opts);
    if (atomic_load(&gMixBackgroundAudio) &&
        ([adj isEqualToString:AVAudioSessionCategoryAmbient] ||
         (adjOpts & AVAudioSessionCategoryOptionMixWithOthers) != 0)) {
        policy = AVAudioSessionRouteSharingPolicyDefault;
    }
    return gOrigAudioSetCatModePolicyOpts
        ? gOrigAudioSetCatModePolicyOpts(self, _cmd, adj, mode, policy, adjOpts, outError)
        : NO;
}

static void ABSwizzledAVPlayerSetMuted(AVPlayer *self, SEL _cmd, BOOL muted) {
    ABTrackAVPlayer(self);
    BOOL effectiveMuted = atomic_load(&gMuteGameAudio) ? YES : muted;
    if (gOrigAVPlayerSetMuted) {
        gOrigAVPlayerSetMuted(self, _cmd, effectiveMuted);
    }
}

static void ABSwizzledAVPlayerSetVolume(AVPlayer *self, SEL _cmd, float volume) {
    ABTrackAVPlayer(self);
    float effectiveVolume = atomic_load(&gMuteGameAudio) ? 0.0f : volume;
    if (gOrigAVPlayerSetVolume) {
        gOrigAVPlayerSetVolume(self, _cmd, effectiveVolume);
    }
}

static void ABSwizzledAVPlayerPlay(AVPlayer *self, SEL _cmd) {
    ABTrackAVPlayer(self);
    ABEnforceAVPlayerMuteIfNeeded(self);
    if (gOrigAVPlayerPlay) {
        gOrigAVPlayerPlay(self, _cmd);
    }
}

static void ABSwizzledAVPlayerSetRate(AVPlayer *self, SEL _cmd, float rate) {
    ABTrackAVPlayer(self);
    ABEnforceAVPlayerMuteIfNeeded(self);
    if (gOrigAVPlayerSetRate) {
        gOrigAVPlayerSetRate(self, _cmd, rate);
    }
}

static void ABSwizzledAppSetIdleTimer(UIApplication *self, SEL _cmd, BOOL disabled) {
    BOOL effective = (atomic_load(&gKeepScreenAwake) || atomic_load(&gAFKMaskActive)) ? YES : disabled;
    if (gOrigAppSetIdleTimer) {
        gOrigAppSetIdleTimer(self, _cmd, effective);
    }
}

// Per-class home indicator / edge deferral swizzling for host root view controller.
// Uses per-class block IMPs capturing each class's own original IMP directly so subclass
// `[super ...]` chains and KVO `NSKVONotifying_*` dynamic subclasses never recurse.
static Class ABDefiningClassForSelector(Class cls, SEL sel) {
    Method target = class_getInstanceMethod(cls, sel);
    if (!target) return Nil;
    for (Class cur = cls; cur != Nil; cur = class_getSuperclass(cur)) {
        Class sup = class_getSuperclass(cur);
        Method superM = sup ? class_getInstanceMethod(sup, sel) : NULL;
        if (target != superM) {
            return cur;
        }
    }
    return cls;
}

static void ABHookRootVCClassIfNeeded(Class cls) {
    if (!cls || !gHookedVCClasses || !gOurHookIMPs) return;
    NSString *clsName = NSStringFromClass(cls);
    if (!clsName.length || [gHookedVCClasses containsObject:clsName]) return;
    [gHookedVCClasses addObject:clsName];

    SEL selHome = @selector(prefersHomeIndicatorAutoHidden);
    Method mHome = class_getInstanceMethod(cls, selHome);
    if (mHome) {
        Class owner = ABDefiningClassForSelector(cls, selHome);
        NSString *ownerName = owner ? NSStringFromClass(owner) : nil;
        BOOL inheritedFromHookedSuper = (owner != cls && ownerName.length && [gHookedVCClasses containsObject:ownerName]);
        IMP origImp = method_getImplementation(mHome);
        NSNumber *origKey = @((uintptr_t)origImp);
        if (!inheritedFromHookedSuper && origImp && ![gOurHookIMPs containsObject:origKey]) {
            BOOL (*origFn)(id, SEL) = (BOOL (*)(id, SEL))origImp;
            IMP hookImp = imp_implementationWithBlock(^BOOL(UIViewController *vc) {
                if (atomic_load(&gHideHomeIndicator)) return YES;
                return origFn(vc, selHome);
            });
            if (hookImp) {
                [gOurHookIMPs addObject:@((uintptr_t)hookImp)];
                if (!class_addMethod(cls, selHome, hookImp, method_getTypeEncoding(mHome))) {
                    method_setImplementation(mHome, hookImp);
                }
            }
        }
    }

    SEL selEdges = @selector(preferredScreenEdgesDeferringSystemGestures);
    Method mEdges = class_getInstanceMethod(cls, selEdges);
    if (mEdges) {
        Class owner = ABDefiningClassForSelector(cls, selEdges);
        NSString *ownerName = owner ? NSStringFromClass(owner) : nil;
        BOOL inheritedFromHookedSuper = (owner != cls && ownerName.length && [gHookedVCClasses containsObject:ownerName]);
        IMP origImp = method_getImplementation(mEdges);
        NSNumber *origKey = @((uintptr_t)origImp);
        if (!inheritedFromHookedSuper && origImp && ![gOurHookIMPs containsObject:origKey]) {
            UIRectEdge (*origFn)(id, SEL) = (UIRectEdge (*)(id, SEL))origImp;
            IMP hookImp = imp_implementationWithBlock(^UIRectEdge(UIViewController *vc) {
                UIRectEdge base = origFn(vc, selEdges);
                return atomic_load(&gHideHomeIndicator) ? (base | UIRectEdgeBottom) : base;
            });
            if (hookImp) {
                [gOurHookIMPs addObject:@((uintptr_t)hookImp)];
                if (!class_addMethod(cls, selEdges, hookImp, method_getTypeEncoding(mEdges))) {
                    method_setImplementation(mEdges, hookImp);
                }
            }
        }
    }
}

@interface ABTweaks ()
@property(nonatomic) BOOL installed;
@property(nonatomic) BOOL notificationsRegistered;
@property(nonatomic, readwrite) NSInteger deviceMaxFPS;
@property(nonatomic, readwrite) NSInteger effectiveTargetFPS;
@property(nonatomic, readwrite) BOOL thermalThrottledNow;
@property(nonatomic, readwrite) double measuredFPS;
@property(nonatomic, readwrite) BOOL afkMaskActive;

@property(nonatomic, strong) ABRuntimePreset *currentPreset;
@property(nonatomic, weak) UIWindow *attachedWindow;
@property(nonatomic) NSInteger previousEffectiveTargetFPS;
@property(nonatomic) NSInteger previousAppliedUnityFPS;
@property(nonatomic) CFTimeInterval lastUnityFPSApplyTime;
@property(nonatomic) NSInteger previousAppliedUnityMuted;

// Lightweight live FPS badge (real Metal presented frames with non-Metal DisplayLink fallback)
@property(nonatomic, strong, nullable) UIView *fpsBadgeView;
@property(nonatomic, strong, nullable) UIView *fpsStatusDot;
@property(nonatomic, strong, nullable) UILabel *fpsBadgeLabel;
@property(nonatomic, strong, nullable) CADisplayLink *fpsMeterLink;
@property(nonatomic, strong, nullable) NSTimer *fpsSampleTimer;
@property(nonatomic) CFTimeInterval fpsWindowStart;
@property(nonatomic) NSUInteger fpsFrameCount;
@property(nonatomic) CFTimeInterval fpsSampleLastTime;
@property(nonatomic) uint32_t fpsSampleLastMetalFrames;
@property(nonatomic) BOOL usingMetalFPSCounter;

// OLED black-screen AFK mask
@property(nonatomic, strong, nullable) UIView *afkOverlayView;
@property(nonatomic, strong, nullable) UIView *afkHintContainer;
@property(nonatomic, strong, nullable) UILabel *afkClockLabel;
@property(nonatomic, strong, nullable) UILabel *afkHintLabel;
@property(nonatomic, strong, nullable) NSDate *afkStartedAt;
@property(nonatomic, strong, nullable) NSTimer *afkDriftTimer;
@property(nonatomic, weak, nullable) UIScreen *savedBrightnessScreen;
@property(nonatomic) CGFloat savedBrightness;
@property(nonatomic) BOOL hasSavedBrightness;
@end

@implementation ABTweaks

+ (instancetype)sharedTweaks {
    static ABTweaks *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [ABTweaks new];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        gTrackedDisplayLinks = [NSHashTable weakObjectsHashTable];
        gTrackedAVPlayers = [NSHashTable weakObjectsHashTable];
        gTrackedAVAudioPlayers = [NSHashTable weakObjectsHashTable];
        gHookedVCClasses = [NSMutableSet set];
        gOurHookIMPs = [NSMutableSet set];
    });
    _deviceMaxFPS = 60;
    _previousAppliedUnityMuted = -1;
    _savedBrightness = 0.5;
    return self;
}

- (UIScreen *)preferredScreenForWindow:(nullable UIWindow *)window {
    UIWindow *target = window ?: self.attachedWindow ?: ABCurrentWindow();
    return target.windowScene.screen ?: UIScreen.mainScreen;
}

- (void)installHooksOnce {
    if (self.installed) return;
    self.installed = YES;

    // Synchronously prime pure-Foundation audio flags from saved preset before main()
    // so Unity's very early didFinishLaunching AVAudioSession activation respects MixWithOthers & mute.
    ABRuntimePreset *initialPreset = [ABProfileStore sharedStore].activePreset;
    if (initialPreset) {
        atomic_store(&gMixBackgroundAudio, initialPreset.mixBackgroundAudio ? 1 : 0);
        atomic_store(&gMuteGameAudio, initialPreset.muteGameAudio ? 1 : 0);
    }

    // 1. CADisplayLink & CAMetalLayer swizzles
    Method mFPS = class_getInstanceMethod(CADisplayLink.class, @selector(setPreferredFramesPerSecond:));
    if (mFPS) {
        gOrigDisplayLinkSetFPS = (void (*)(id, SEL, NSInteger))method_getImplementation(mFPS);
        method_setImplementation(mFPS, (IMP)ABSwizzledSetPreferredFPS);
    }
    if (@available(iOS 15.0, *)) {
        Method mRange = class_getInstanceMethod(CADisplayLink.class, @selector(setPreferredFrameRateRange:));
        if (mRange) {
            gOrigDisplayLinkSetRange = (void (*)(id, SEL, CAFrameRateRange))method_getImplementation(mRange);
            method_setImplementation(mRange, (IMP)ABSwizzledSetPreferredFrameRateRange);
        }
    }
    Method mInterval = class_getInstanceMethod(CADisplayLink.class, NSSelectorFromString(@"setFrameInterval:"));
    if (mInterval) {
        gOrigDisplayLinkSetFrameInterval = (void (*)(id, SEL, NSInteger))method_getImplementation(mInterval);
        method_setImplementation(mInterval, (IMP)ABSwizzledSetFrameInterval);
    }
    Method mAddRunLoop = class_getInstanceMethod(CADisplayLink.class, @selector(addToRunLoop:forMode:));
    if (mAddRunLoop) {
        gOrigDisplayLinkAddToRunLoop = (void (*)(id, SEL, NSRunLoop *, NSRunLoopMode))method_getImplementation(mAddRunLoop);
        method_setImplementation(mAddRunLoop, (IMP)ABSwizzledDisplayLinkAddToRunLoop);
    }
    Class metalLayerClass = NSClassFromString(@"CAMetalLayer");
    Method mNextDrawable = metalLayerClass ? class_getInstanceMethod(metalLayerClass, NSSelectorFromString(@"nextDrawable")) : NULL;
    if (mNextDrawable) {
        gOrigMetalNextDrawable = (id (*)(id, SEL))method_getImplementation(mNextDrawable);
        method_setImplementation(mNextDrawable, (IMP)ABSwizzledMetalNextDrawable);
    }

    // 2. AVAudioSession MixWithOthers swizzles
    Method mCat = class_getInstanceMethod(AVAudioSession.class, @selector(setCategory:error:));
    if (mCat) {
        gOrigAudioSetCat = (BOOL (*)(id, SEL, AVAudioSessionCategory, NSError **))method_getImplementation(mCat);
        method_setImplementation(mCat, (IMP)ABSwizzledAudioSetCat);
    }
    Method mCatOpts = class_getInstanceMethod(AVAudioSession.class, @selector(setCategory:withOptions:error:));
    if (mCatOpts) {
        gOrigAudioSetCatOpts = (BOOL (*)(id, SEL, AVAudioSessionCategory, AVAudioSessionCategoryOptions, NSError **))method_getImplementation(mCatOpts);
        method_setImplementation(mCatOpts, (IMP)ABSwizzledAudioSetCatOpts);
    }
    Method mCatMode = class_getInstanceMethod(AVAudioSession.class, @selector(setCategory:mode:options:error:));
    if (mCatMode) {
        gOrigAudioSetCatModeOpts = (BOOL (*)(id, SEL, AVAudioSessionCategory, AVAudioSessionMode, AVAudioSessionCategoryOptions, NSError **))method_getImplementation(mCatMode);
        method_setImplementation(mCatMode, (IMP)ABSwizzledAudioSetCatModeOpts);
    }
    Method mCatModePolicy = class_getInstanceMethod(AVAudioSession.class, @selector(setCategory:mode:routeSharingPolicy:options:error:));
    if (mCatModePolicy) {
        gOrigAudioSetCatModePolicyOpts = (BOOL (*)(id, SEL, AVAudioSessionCategory, AVAudioSessionMode, AVAudioSessionRouteSharingPolicy, AVAudioSessionCategoryOptions, NSError **))method_getImplementation(mCatModePolicy);
        method_setImplementation(mCatModePolicy, (IMP)ABSwizzledAudioSetCatModePolicyOpts);
    }

    // 3. AVPlayer mute/volume/playback swizzles (covers cutscene videos alongside Unity AudioListener)
    Method mMuted = class_getInstanceMethod(AVPlayer.class, @selector(setMuted:));
    if (mMuted) {
        gOrigAVPlayerSetMuted = (void (*)(id, SEL, BOOL))method_getImplementation(mMuted);
        method_setImplementation(mMuted, (IMP)ABSwizzledAVPlayerSetMuted);
    }
    Method mVol = class_getInstanceMethod(AVPlayer.class, @selector(setVolume:));
    if (mVol) {
        gOrigAVPlayerSetVolume = (void (*)(id, SEL, float))method_getImplementation(mVol);
        method_setImplementation(mVol, (IMP)ABSwizzledAVPlayerSetVolume);
    }
    Method mPlay = class_getInstanceMethod(AVPlayer.class, @selector(play));
    if (mPlay) {
        gOrigAVPlayerPlay = (void (*)(id, SEL))method_getImplementation(mPlay);
        method_setImplementation(mPlay, (IMP)ABSwizzledAVPlayerPlay);
    }
    Method mRate = class_getInstanceMethod(AVPlayer.class, @selector(setRate:));
    if (mRate) {
        gOrigAVPlayerSetRate = (void (*)(id, SEL, float))method_getImplementation(mRate);
        method_setImplementation(mRate, (IMP)ABSwizzledAVPlayerSetRate);
    }
    Method mAPVol = class_getInstanceMethod(AVAudioPlayer.class, @selector(setVolume:));
    if (mAPVol) {
        gOrigAVAudioPlayerSetVolume = (void (*)(id, SEL, float))method_getImplementation(mAPVol);
        method_setImplementation(mAPVol, (IMP)ABSwizzledAVAudioPlayerSetVolume);
    }
    Method mAPPlay = class_getInstanceMethod(AVAudioPlayer.class, @selector(play));
    if (mAPPlay) {
        gOrigAVAudioPlayerPlay = (BOOL (*)(id, SEL))method_getImplementation(mAPPlay);
        method_setImplementation(mAPPlay, (IMP)ABSwizzledAVAudioPlayerPlay);
    }

    // 4. UIApplication idleTimerDisabled guard
    Method mIdle = class_getInstanceMethod(UIApplication.class, @selector(setIdleTimerDisabled:));
    if (mIdle) {
        gOrigAppSetIdleTimer = (void (*)(id, SEL, BOOL))method_getImplementation(mIdle);
        method_setImplementation(mIdle, (IMP)ABSwizzledAppSetIdleTimer);
    }
}

- (void)registerLifecycleObserversOnce {
    if (self.notificationsRegistered) return;
    self.notificationsRegistered = YES;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self
           selector:@selector(onThermalStateChanged)
               name:NSProcessInfoThermalStateDidChangeNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onAppWillResignActive)
               name:UIApplicationWillResignActiveNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onAppDidEnterBackground)
               name:UIApplicationDidEnterBackgroundNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onAppDidBecomeActive)
               name:UIApplicationDidBecomeActiveNotification
             object:nil];
    [nc addObserver:self
           selector:@selector(onAudioSessionInterruption:)
               name:AVAudioSessionInterruptionNotification
             object:nil];
}

- (void)installAndApplyInitialPreset {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self installAndApplyInitialPreset]; });
        return;
    }
    [self installHooksOnce];
    [self registerLifecycleObserversOnce];
    NSInteger maxFps = (NSInteger)[self preferredScreenForWindow:self.attachedWindow].maximumFramesPerSecond;
    if (maxFps >= 60) self.deviceMaxFPS = maxFps;
    [self applyPreset:[ABProfileStore sharedStore].activePreset];
}

- (void)onThermalStateChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.currentPreset) {
            [self applyFrameRateSettingsForPreset:self.currentPreset];
            ABNotifyUIStateChanged();
        }
    });
}

- (void)onAppWillResignActive {
    if (self.afkMaskActive) {
        [self setAFKMaskActive:NO inWindow:self.attachedWindow animated:NO];
    }
}

- (void)onAppDidEnterBackground {
    if (self.afkMaskActive) {
        [self setAFKMaskActive:NO inWindow:self.attachedWindow animated:NO];
    }
}

- (void)onAppDidBecomeActive {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.currentPreset) return;
        if (self.currentPreset.muteGameAudio) {
            // Unity's OnApplicationPause(false) can reset AudioListener.pause/volume on foreground resume.
            self.previousAppliedUnityMuted = -1;
        }
        [self applyAudioSettingsForPreset:self.currentPreset];
        if (self.effectiveTargetFPS > 0) {
            atomic_store(&gUnityFPSNeedsReapply, 1);
            [self applyFrameRateSettingsForPreset:self.currentPreset];
        }
    });
}

- (void)onAudioSessionInterruption:(NSNotification *)note {
    NSNumber *typeNum = note.userInfo[AVAudioSessionInterruptionTypeKey];
    if (![typeNum isKindOfClass:NSNumber.class]) return;
    if (typeNum.unsignedIntegerValue != AVAudioSessionInterruptionTypeEnded) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.currentPreset) return;
        if (self.currentPreset.muteGameAudio) {
            self.previousAppliedUnityMuted = -1;
        }
        [self applyAudioSettingsForPreset:self.currentPreset];
    });
}

- (BOOL)applyUnityTargetFPSIfReady:(int32_t)fps {
    atomic_store(&gInsideUnityFPSApply, 1);
    BOOL ok = ABApplyUnityTargetFPS(fps);
    atomic_store(&gInsideUnityFPSApply, 0);
    if (ok) {
        self.lastUnityFPSApplyTime = CACurrentMediaTime();
        atomic_store(&gUnityFPSNeedsReapply, 0);
    }
    return ok;
}

- (void)applyFrameRateSettingsForPreset:(ABRuntimePreset *)preset {
    NSInteger maxFps = (NSInteger)[self preferredScreenForWindow:self.attachedWindow].maximumFramesPerSecond;
    if (maxFps >= 60) self.deviceMaxFPS = maxFps;

    int thermal = (int)NSProcessInfo.processInfo.thermalState;
    BOOL afkReduceEnabled = [ABProfileStore sharedStore].afkReduceFPS;
    BOOL afkReducingNow = self.afkMaskActive && afkReduceEnabled;
    int eff = ABEffectiveTargetFPSWithAFK((int)preset.targetFPS, (int)self.deviceMaxFPS,
                                          preset.thermalThrottle ? true : false, thermal,
                                          self.afkMaskActive ? true : false,
                                          afkReduceEnabled ? true : false);
    int unthrottled = ABEffectiveTargetFPS((int)preset.targetFPS, (int)self.deviceMaxFPS, false, 0);

    BOOL shouldUpdateDisplayLinks = (eff > 0 || self.previousEffectiveTargetFPS > 0);
    self.effectiveTargetFPS = eff;
    self.previousEffectiveTargetFPS = eff;
    self.thermalThrottledNow = (!afkReducingNow && unthrottled > eff && eff > 0);
    atomic_store(&gEffectiveTargetFPS, (int32_t)eff);

    // Only push updated FPS to tracked CADisplayLinks when actively overriding or stepping down
    // from a prior override so toggling unrelated switches in "原版" mode never clobbers 30 FPS.
    if (shouldUpdateDisplayLinks) {
        NSArray<CADisplayLink *> *links = nil;
        @synchronized(gTrackedDisplayLinks) {
            links = gTrackedDisplayLinks.allObjects;
        }
        for (CADisplayLink *link in links) {
            ABApplyTargetFPSToDisplayLink(link, (int32_t)eff);
        }
    }

    // Also invoke optional IL2CPP UnityEngine.Application.set_targetFrameRate when ready.
    if (eff > 0) {
        if ([self applyUnityTargetFPSIfReady:(int32_t)eff]) {
            self.previousAppliedUnityFPS = eff;
        }
    } else if (self.previousAppliedUnityFPS > 0) {
        // Restore Unity platform default (-1) when returning from custom high FPS back to "原版".
        if ([self applyUnityTargetFPSIfReady:-1]) {
            self.previousAppliedUnityFPS = 0;
        }
    }
}

- (void)applyAudioSettingsForPreset:(ABRuntimePreset *)preset {
    BOOL prevMix = atomic_load(&gMixBackgroundAudio) != 0;
    BOOL prevMute = atomic_load(&gMuteGameAudio) != 0;
    atomic_store(&gMixBackgroundAudio, preset.mixBackgroundAudio ? 1 : 0);
    atomic_store(&gMuteGameAudio, preset.muteGameAudio ? 1 : 0);

    if (prevMix != preset.mixBackgroundAudio || preset.mixBackgroundAudio) {
        AVAudioSession *session = AVAudioSession.sharedInstance;
        AVAudioSessionCategory cat = ABAdjustedAudioCategory(session.category ?: AVAudioSessionCategoryAmbient);
        AVAudioSessionCategoryOptions opts = session.categoryOptions;
        if ([cat isEqualToString:AVAudioSessionCategoryAmbient] ||
            [cat isEqualToString:AVAudioSessionCategorySoloAmbient]) {
            opts = 0;
        } else if (preset.mixBackgroundAudio) {
            opts = ABAdjustedAudioOptions(cat, opts);
        } else {
            opts &= ~AVAudioSessionCategoryOptionMixWithOthers;
        }
        if (gOrigAudioSetCatModeOpts) {
            NSError *err = nil;
            gOrigAudioSetCatModeOpts(session, @selector(setCategory:mode:options:error:),
                                     cat, session.mode ?: AVAudioSessionModeDefault, opts, &err);
        }
    }

    // Apply Unity AudioListener mute only when state changes (no-op if optional RVA unavailable or Unity not ready yet).
    NSInteger desiredMuted = preset.muteGameAudio ? 1 : 0;
    if (self.previousAppliedUnityMuted != desiredMuted &&
        (desiredMuted == 1 || self.previousAppliedUnityMuted == 1)) {
        if (ABApplyUnityAudioMuted(preset.muteGameAudio)) {
            self.previousAppliedUnityMuted = desiredMuted;
        }
    }

    // Apply to live AVPlayers / AVAudioPlayers only when actively muting or transitioning out of mute
    // so toggling unrelated switches never unmutes intentionally silent videos or overrides custom volumes.
    if (preset.muteGameAudio || prevMute) {
        NSArray<AVPlayer *> *players = nil;
        @synchronized(gTrackedAVPlayers) {
            players = gTrackedAVPlayers.allObjects;
        }
        for (AVPlayer *player in players) {
            if (gOrigAVPlayerSetMuted) {
                gOrigAVPlayerSetMuted(player, @selector(setMuted:), preset.muteGameAudio);
            }
            if (gOrigAVPlayerSetVolume) {
                gOrigAVPlayerSetVolume(player, @selector(setVolume:), preset.muteGameAudio ? 0.0f : 1.0f);
            }
        }
        NSArray<AVAudioPlayer *> *audioPlayers = nil;
        @synchronized(gTrackedAVAudioPlayers) {
            audioPlayers = gTrackedAVAudioPlayers.allObjects;
        }
        for (AVAudioPlayer *ap in audioPlayers) {
            if (gOrigAVAudioPlayerSetVolume) {
                gOrigAVAudioPlayerSetVolume(ap, @selector(setVolume:), preset.muteGameAudio ? 0.0f : 1.0f);
            }
        }
    }
}

- (void)applyHomeIndicatorSettingsForPreset:(ABRuntimePreset *)preset {
    atomic_store(&gHideHomeIndicator, preset.hideHomeIndicator ? 1 : 0);
    UIViewController *rootVC = self.attachedWindow.rootViewController;
    if (rootVC) {
        ABHookRootVCClassIfNeeded(object_getClass(rootVC));
        [rootVC setNeedsUpdateOfHomeIndicatorAutoHidden];
        [rootVC setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
    }
}

- (void)applyKeepAwakeForPreset:(ABRuntimePreset *)preset {
    atomic_store(&gKeepScreenAwake, preset.keepScreenAwake ? 1 : 0);
    BOOL effectiveAwake = preset.keepScreenAwake || (atomic_load(&gAFKMaskActive) != 0);
    if (gOrigAppSetIdleTimer) {
        gOrigAppSetIdleTimer(UIApplication.sharedApplication, @selector(setIdleTimerDisabled:), effectiveAwake);
    } else {
        UIApplication.sharedApplication.idleTimerDisabled = effectiveAwake;
    }
}

- (void)applyPreset:(ABRuntimePreset *)preset {
    if (!preset) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self applyPreset:preset]; });
        return;
    }
    [self installHooksOnce];
    self.currentPreset = [preset copy];

    [self applyFrameRateSettingsForPreset:self.currentPreset];
    [self applyAudioSettingsForPreset:self.currentPreset];
    [self applyHomeIndicatorSettingsForPreset:self.currentPreset];
    [self applyKeepAwakeForPreset:self.currentPreset];
    [self syncFPSBadgeVisibility];
}

- (void)attachToWindow:(UIWindow *)window {
    if (!window) return;
    self.attachedWindow = window;
    NSInteger screenMax = (NSInteger)[self preferredScreenForWindow:window].maximumFramesPerSecond;
    if (screenMax >= 60 && screenMax != self.deviceMaxFPS) {
        self.deviceMaxFPS = screenMax;
        if (self.currentPreset) {
            [self applyFrameRateSettingsForPreset:self.currentPreset];
        }
    }
    if (window.rootViewController) {
        ABHookRootVCClassIfNeeded(object_getClass(window.rootViewController));
        if (atomic_load(&gHideHomeIndicator)) {
            [window.rootViewController setNeedsUpdateOfHomeIndicatorAutoHidden];
            [window.rootViewController setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
        }
    }
    // Re-sync Unity optional hooks once Unity IL2CPP becomes ready, and re-assert target FPS
    // whenever Arknights C# scripts clamp Application.targetFrameRate back down on scene loads.
    if (self.currentPreset) {
        if (self.effectiveTargetFPS > 0) {
            BOOL needsReapply = (self.previousAppliedUnityFPS != self.effectiveTargetFPS) ||
                                (atomic_exchange(&gUnityFPSNeedsReapply, 0) != 0) ||
                                (CACurrentMediaTime() - self.lastUnityFPSApplyTime >= 1.5);
            if (needsReapply && [self applyUnityTargetFPSIfReady:(int32_t)self.effectiveTargetFPS]) {
                self.previousAppliedUnityFPS = self.effectiveTargetFPS;
            }
        } else if (self.previousAppliedUnityFPS > 0) {
            if ([self applyUnityTargetFPSIfReady:-1]) {
                self.previousAppliedUnityFPS = 0;
            }
        }
        NSInteger desiredMuted = self.currentPreset.muteGameAudio ? 1 : 0;
        if (self.previousAppliedUnityMuted != desiredMuted &&
            (desiredMuted == 1 || self.previousAppliedUnityMuted == 1)) {
            if (ABApplyUnityAudioMuted(self.currentPreset.muteGameAudio)) {
                self.previousAppliedUnityMuted = desiredMuted;
            }
        }
    }
    [self layoutFPSBadgeInWindow:window];
    if (self.afkMaskActive && self.afkOverlayView) {
        if (self.afkOverlayView.superview != window) {
            [window addSubview:self.afkOverlayView];
        }
        self.afkOverlayView.frame = window.bounds;
        [window bringSubviewToFront:self.afkOverlayView];
    }
}

#pragma mark - Live FPS Pill

- (void)stopFPSMeterSamplers {
    [self.fpsSampleTimer invalidate];
    self.fpsSampleTimer = nil;
    atomic_store(&gFPSMeterDisplayLinkPtr, (uintptr_t)0);
    [self.fpsMeterLink invalidate];
    self.fpsMeterLink = nil;
}

- (void)startFPSMeterSamplersIfNeeded {
    if (self.afkMaskActive || !self.currentPreset.showFPSBadge) return;
    if (!self.fpsSampleTimer) {
        self.fpsSampleLastTime = CACurrentMediaTime();
        self.fpsSampleLastMetalFrames = atomic_load_explicit(&gMetalPresentedFrames, memory_order_relaxed);
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.5
                                                 target:self
                                               selector:@selector(onFPSSampleTimerTick)
                                               userInfo:nil
                                                repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        self.fpsSampleTimer = timer;
    }
    if (!self.usingMetalFPSCounter && !self.fpsMeterLink) {
        self.fpsWindowStart = 0;
        self.fpsFrameCount = 0;
        CADisplayLink *link = [CADisplayLink displayLinkWithTarget:self selector:@selector(onFPSMeterTick:)];
        atomic_store(&gFPSMeterDisplayLinkPtr, (uintptr_t)(__bridge void *)link);
        [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        self.fpsMeterLink = link;
    }
}

- (void)updateFPSBadgeWithValue:(double)fps {
    self.measuredFPS = fps;
    if (!self.fpsBadgeLabel) return;
    NSInteger rounded = (NSInteger)llround(fps);
    BOOL throttled = self.thermalThrottledNow;
    self.fpsBadgeLabel.text = throttled
        ? [NSString stringWithFormat:@"%ld 温控", (long)rounded]
        : [NSString stringWithFormat:@"%ld FPS", (long)rounded];
    self.fpsBadgeLabel.textColor = throttled
        ? [UIColor colorWithRed:0.960 green:0.745 blue:0.300 alpha:0.95]
        : [UIColor colorWithWhite:1.0 alpha:0.86];
}

- (void)syncFPSBadgeVisibility {
    BOOL show = self.currentPreset.showFPSBadge;
    if (!show) {
        [self stopFPSMeterSamplers];
        [self.fpsBadgeView removeFromSuperview];
        self.fpsBadgeView = nil;
        self.fpsStatusDot = nil;
        self.fpsBadgeLabel = nil;
        self.measuredFPS = 0;
        return;
    }

    if (!self.fpsBadgeView) {
        UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(12.0, 12.0, 58.0, 20.0)];
        pill.clipsToBounds = YES;
        pill.layer.cornerRadius = 10.0;
        pill.layer.cornerCurve = kCACornerCurveContinuous;
        pill.layer.borderWidth = 0.5;
        pill.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
        pill.userInteractionEnabled = NO;

        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
            [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
        blur.frame = pill.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [pill addSubview:blur];

        UIView *tint = [[UIView alloc] initWithFrame:pill.bounds];
        tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        tint.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.14];
        [pill addSubview:tint];

        UILabel *label = [[UILabel alloc] initWithFrame:pill.bounds];
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        label.font = [UIFont monospacedDigitSystemFontOfSize:10.0 weight:UIFontWeightMedium];
        label.textColor = [UIColor colorWithWhite:1.0 alpha:0.86];
        label.textAlignment = NSTextAlignmentCenter;
        label.userInteractionEnabled = NO;
        label.text = @"-- FPS";
        [pill addSubview:label];

        self.fpsBadgeView = pill;
        self.fpsStatusDot = nil;
        self.fpsBadgeLabel = label;
    }

    if (self.afkMaskActive) {
        [self stopFPSMeterSamplers];
    } else {
        [self startFPSMeterSamplersIfNeeded];
    }
    self.fpsBadgeView.hidden = self.afkMaskActive;

    if (self.attachedWindow) {
        [self layoutFPSBadgeInWindow:self.attachedWindow];
    }
}

- (void)layoutFPSBadgeInWindow:(UIWindow *)window {
    if (!self.fpsBadgeView || !window) return;
    if (self.fpsBadgeView.superview != window) {
        [window addSubview:self.fpsBadgeView];
    }
    self.fpsBadgeView.hidden = self.afkMaskActive;
    UIEdgeInsets inset = window.safeAreaInsets;
    CGRect f = CGRectMake(floor(inset.left + 12.0), floor(inset.top + 10.0), 58.0, 20.0);
    if (!CGRectEqualToRect(self.fpsBadgeView.frame, f)) {
        self.fpsBadgeView.frame = f;
    }
}

- (void)onFPSSampleTimerTick {
    CFTimeInterval now = CACurrentMediaTime();
    CFTimeInterval dt = now - self.fpsSampleLastTime;
    if (dt < 0.2) return;
    uint32_t currentMetal = atomic_load_explicit(&gMetalPresentedFrames, memory_order_relaxed);
    uint32_t metalDelta = currentMetal - self.fpsSampleLastMetalFrames;
    self.fpsSampleLastTime = now;
    self.fpsSampleLastMetalFrames = currentMetal;

    if (metalDelta > 0) {
        if (!self.usingMetalFPSCounter) {
            self.usingMetalFPSCounter = YES;
            atomic_store(&gFPSMeterDisplayLinkPtr, (uintptr_t)0);
            [self.fpsMeterLink invalidate];
            self.fpsMeterLink = nil;
        }
        [self updateFPSBadgeWithValue:((double)metalDelta / dt)];
    } else if (self.usingMetalFPSCounter) {
        [self updateFPSBadgeWithValue:0.0];
    }
}

- (void)onFPSMeterTick:(CADisplayLink *)link {
    if (self.usingMetalFPSCounter) return;
    CFTimeInterval now = link.timestamp;
    if (self.fpsWindowStart == 0) {
        self.fpsWindowStart = now;
        self.fpsFrameCount = 0;
        return;
    }
    self.fpsFrameCount += 1;
    CFTimeInterval dt = now - self.fpsWindowStart;
    if (dt >= 0.5) {
        double fps = (double)self.fpsFrameCount / dt;
        self.fpsWindowStart = now;
        self.fpsFrameCount = 0;
        [self updateFPSBadgeWithValue:fps];
    }
}

#pragma mark - OLED Black-Screen AFK Mask

- (NSString *)formattedAFKClockText {
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fmt = [NSDateFormatter new];
        fmt.dateFormat = @"HH:mm";
    });
    NSString *nowStr = [fmt stringFromDate:[NSDate date]] ?: @"--:--";
    NSTimeInterval elapsed = self.afkStartedAt ? MAX(0.0, [[NSDate date] timeIntervalSinceDate:self.afkStartedAt]) : 0.0;
    NSInteger totalMin = (NSInteger)(elapsed / 60.0);
    NSInteger hrs = totalMin / 60;
    NSInteger mins = totalMin % 60;
    if (hrs > 0) {
        return [NSString stringWithFormat:@"%@  ·  已挂机 %ldh %02ldm", nowStr, (long)hrs, (long)mins];
    }
    return [NSString stringWithFormat:@"%@  ·  已挂机 %ld 分钟", nowStr, (long)mins];
}

- (void)setAFKMaskActive:(BOOL)active inWindow:(nullable UIWindow *)window {
    [self setAFKMaskActive:active inWindow:window animated:YES];
}

- (void)setAFKMaskActive:(BOOL)active inWindow:(nullable UIWindow *)window animated:(BOOL)animated {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self setAFKMaskActive:active inWindow:window animated:animated];
        });
        return;
    }
    UIWindow *targetWindow = window ?: self.attachedWindow ?: ABCurrentWindow();
    if (active) {
        if (self.afkMaskActive || !targetWindow) return;
        self.afkMaskActive = YES;
        self.afkStartedAt = [NSDate date];
        atomic_store(&gAFKMaskActive, 1);

        // Pause FPS meter samplers & hide badge while OLED AFK mask is up to save battery/prevent burn-in.
        [self stopFPSMeterSamplers];
        self.fpsBadgeView.hidden = YES;

        // Drop render loop to 30Hz during OLED blackout when power-saving drop is enabled.
        ABRuntimePreset *activePreset = self.currentPreset ?: [ABProfileStore sharedStore].activePreset;
        if (activePreset) {
            [self applyFrameRateSettingsForPreset:activePreset];
        }

        UIScreen *screen = [self preferredScreenForWindow:targetWindow];
        self.savedBrightness = screen.brightness;
        self.savedBrightnessScreen = screen;
        self.hasSavedBrightness = YES;
        screen.brightness = 0.01;
        // Keep screen awake while AFK mask is up so auto-battle never disconnects.
        if (gOrigAppSetIdleTimer) {
            gOrigAppSetIdleTimer(UIApplication.sharedApplication, @selector(setIdleTimerDisabled:), YES);
        } else {
            UIApplication.sharedApplication.idleTimerDisabled = YES;
        }

        // True #000000 OLED black so pixels physically power off.
        UIView *mask = [[UIView alloc] initWithFrame:targetWindow.bounds];
        mask.backgroundColor = UIColor.blackColor;
        mask.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        mask.userInteractionEnabled = YES;

        UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 300.0, 76.0)];
        box.center = CGPointMake(CGRectGetMidX(mask.bounds), CGRectGetMidY(mask.bounds));
        box.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                               UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        box.alpha = 0.55;
        box.userInteractionEnabled = NO;
        [mask addSubview:box];

        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightRegular];
        UIImageView *moon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"moon.fill" withConfiguration:symCfg]];
        moon.tintColor = [UIColor colorWithWhite:1.0 alpha:0.46];
        moon.contentMode = UIViewContentModeScaleAspectFit;
        moon.frame = CGRectMake(141.0, 0.0, 18.0, 18.0);
        [box addSubview:moon];

        UILabel *clockLbl = [[UILabel alloc] initWithFrame:CGRectMake(0.0, 24.0, 300.0, 22.0)];
        clockLbl.text = [self formattedAFKClockText];
        clockLbl.textAlignment = NSTextAlignmentCenter;
        clockLbl.font = [UIFont monospacedDigitSystemFontOfSize:14.0 weight:UIFontWeightMedium];
        clockLbl.textColor = [UIColor colorWithWhite:1.0 alpha:0.54];
        [box addSubview:clockLbl];

        UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(0.0, 50.0, 300.0, 18.0)];
        hint.text = [ABProfileStore sharedStore].afkReduceFPS
            ? @"OLED 黑屏 · 30Hz 省电中 · 双击屏幕恢复"
            : @"OLED 黑屏防误触 · 双击屏幕恢复";
        hint.textAlignment = NSTextAlignmentCenter;
        hint.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        hint.textColor = [UIColor colorWithWhite:1.0 alpha:0.38];
        [box addSubview:hint];

        UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onAFKMaskDoubleTap)];
        doubleTap.numberOfTapsRequired = 2;
        [mask addGestureRecognizer:doubleTap];

        UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onAFKMaskSingleTap)];
        singleTap.numberOfTapsRequired = 1;
        [singleTap requireGestureRecognizerToFail:doubleTap];
        [mask addGestureRecognizer:singleTap];

        mask.alpha = animated ? 0.0 : 1.0;
        [targetWindow addSubview:mask];
        self.afkOverlayView = mask;
        self.afkHintContainer = box;
        self.afkClockLabel = clockLbl;
        self.afkHintLabel = hint;

        if (animated) {
            [UIView animateWithDuration:0.20 animations:^{
                mask.alpha = 1.0;
            }];
        }

        [self.afkDriftTimer invalidate];
        self.afkDriftTimer = [NSTimer scheduledTimerWithTimeInterval:20.0
                                                              target:self
                                                            selector:@selector(onAFKHintDriftTick)
                                                            userInfo:nil
                                                             repeats:YES];
        ABNotifyUIStateChanged();
    } else {
        if (!self.afkMaskActive && !self.afkOverlayView) return;
        self.afkMaskActive = NO;
        self.afkStartedAt = nil;
        atomic_store(&gAFKMaskActive, 0);
        [self.afkDriftTimer invalidate];
        self.afkDriftTimer = nil;

        // Immediately restore user's preset FPS target (or system default) on leaving OLED blackout.
        ABRuntimePreset *activePreset = self.currentPreset ?: [ABProfileStore sharedStore].activePreset;
        if (activePreset) {
            [self applyFrameRateSettingsForPreset:activePreset];
        }

        // Resume FPS meter cleanly if enabled in active preset
        [self startFPSMeterSamplersIfNeeded];
        self.fpsBadgeView.hidden = NO;

        if (self.hasSavedBrightness) {
            UIScreen *screen = self.savedBrightnessScreen ?: [self preferredScreenForWindow:targetWindow];
            screen.brightness = self.savedBrightness;
            self.savedBrightnessScreen = nil;
            self.hasSavedBrightness = NO;
        }
        // Restore preset's idleTimerDisabled preference.
        BOOL keepAwake = self.currentPreset ? self.currentPreset.keepScreenAwake : NO;
        if (gOrigAppSetIdleTimer) {
            gOrigAppSetIdleTimer(UIApplication.sharedApplication, @selector(setIdleTimerDisabled:), keepAwake);
        } else {
            UIApplication.sharedApplication.idleTimerDisabled = keepAwake;
        }

        UIView *mask = self.afkOverlayView;
        self.afkOverlayView = nil;
        self.afkHintContainer = nil;
        self.afkClockLabel = nil;
        self.afkHintLabel = nil;
        if (mask) {
            if (!animated) {
                [mask removeFromSuperview];
            } else {
                [UIView animateWithDuration:0.16 animations:^{
                    mask.alpha = 0.0;
                } completion:^(__unused BOOL finished) {
                    [mask removeFromSuperview];
                }];
            }
        }
        ABNotifyUIStateChanged();
    }
}

- (void)onAFKMaskSingleTap {
    UIView *box = self.afkHintContainer;
    if (!box) return;
    self.afkClockLabel.text = [self formattedAFKClockText];
    [UIView animateWithDuration:0.16 animations:^{
        box.alpha = 1.0;
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.65 delay:0.35 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            box.alpha = 0.55;
        } completion:nil];
    }];
}

- (void)onAFKMaskDoubleTap {
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [gen impactOccurred];
    [self setAFKMaskActive:NO inWindow:self.attachedWindow];
}

- (void)onAFKHintDriftTick {
    if (!self.afkOverlayView || !self.afkHintContainer) return;
    self.afkClockLabel.text = [self formattedAFKClockText];
    static NSInteger step = 0;
    step = (step + 1) % 4;
    CGFloat dx = (step == 1) ? 18.0 : ((step == 3) ? -18.0 : 0.0);
    CGFloat dy = (step == 2) ? 14.0 : ((step == 0) ? -14.0 : 0.0);
    CGPoint base = CGPointMake(CGRectGetMidX(self.afkOverlayView.bounds), CGRectGetMidY(self.afkOverlayView.bounds));
    [UIView animateWithDuration:0.6 animations:^{
        self.afkHintContainer.center = CGPointMake(base.x + dx, base.y + dy);
    }];
}

- (NSString *)diagnosticSummary {
    NSString *fpsDesc = self.effectiveTargetFPS > 0
        ? [NSString stringWithFormat:@"%ldHz%@", (long)self.effectiveTargetFPS,
           self.thermalThrottledNow ? @"（温控降频中）" : @""]
        : @"原版默认";
    NSString *thermalDesc = @"正常";
    switch (NSProcessInfo.processInfo.thermalState) {
        case NSProcessInfoThermalStateFair: thermalDesc = @"轻微发热"; break;
        case NSProcessInfoThermalStateSerious: thermalDesc = @"严重发热"; break;
        case NSProcessInfoThermalStateCritical: thermalDesc = @"过热保护"; break;
        default: break;
    }
    NSUInteger trackedDLCount = 0;
    @synchronized(gTrackedDisplayLinks) {
        trackedDLCount = gTrackedDisplayLinks.allObjects.count;
    }
    BOOL proMotionKeyOK = [[NSBundle.mainBundle objectForInfoDictionaryKey:@"CADisableMinimumFrameDurationOnPhone"] boolValue];
    BOOL afkReduce = [ABProfileStore sharedStore].afkReduceFPS;
    return [NSString stringWithFormat:@"Bridge: r13 | 屏幕上限: %ldHz | 高刷键: %@ | 目标: %@ | 温控: %@\n黑屏降帧: %@ | 追踪DL: %lu | 帧率源: %@ | IL2CPP: FPS=%@ / 静音=%@",
            (long)self.deviceMaxFPS,
            proMotionKeyOK ? @"已启用" : @"缺失",
            fpsDesc,
            thermalDesc,
            afkReduce ? @"30Hz" : @"关闭",
            (unsigned long)trackedDLCount,
            self.usingMetalFPSCounter ? @"Metal真实帧" : @"DisplayLink",
            ABHasUnityTargetFPSHook() ? @"已挂钩" : @"仅DisplayLink",
            ABHasUnityAudioMuteHook() ? @"已挂钩" : @"仅媒体层"];
}

@end
