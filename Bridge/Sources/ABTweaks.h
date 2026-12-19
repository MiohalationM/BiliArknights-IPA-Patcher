// Runtime gameplay QoL tweaks (high FPS, thermal guard, FPS pill, home indicator,
// audio mix, independent game mute, keep awake, and OLED black-screen AFK overlay).
#import <UIKit/UIKit.h>
#import "ABProfileStore.h"

NS_ASSUME_NONNULL_BEGIN

@interface ABTweaks : NSObject
+ (instancetype)sharedTweaks;

@property(nonatomic, readonly) NSInteger deviceMaxFPS;
@property(nonatomic, readonly) NSInteger effectiveTargetFPS;
@property(nonatomic, readonly) BOOL thermalThrottledNow;
@property(nonatomic, readonly) double measuredFPS;
@property(nonatomic, readonly) BOOL afkMaskActive;

/// Installs pure Objective-C method swizzles (safe before UIApplicationMain; does not touch UIKit screens/windows).
- (void)installHooksOnce;

/// Installs idempotent runtime hooks once and applies the currently selected preset.
- (void)installAndApplyInitialPreset;

/// Re-applies all active preset settings immediately (safe to call on main thread at any time).
- (void)applyPreset:(ABRuntimePreset *)preset;

/// Ensures the host window's root VC is hooked for home-indicator / edge deferral and mounts the FPS badge if enabled.
- (void)attachToWindow:(UIWindow *)window;

/// Activates or deactivates the OLED black-screen anti-touch AFK overlay.
- (void)setAFKMaskActive:(BOOL)active inWindow:(nullable UIWindow *)window;

/// Human-readable status summary for the diagnostics tab (no personal/account tokens).
- (NSString *)diagnosticSummary;
@end

NS_ASSUME_NONNULL_END
