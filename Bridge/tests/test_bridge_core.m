#import <Foundation/Foundation.h>
#import "../Sources/ABPolicy.h"
#import "../Sources/ABLoginResult.h"
#import "../Sources/ABProfileStore.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void test_attempt_gate(void) {
    ABAttemptGate gate = {0};
    assert(ABAttemptBegin(&gate) == 1);
    assert(gate.pending == true);
    assert(ABAttemptBegin(&gate) == 0); // re-entrancy blocked
    assert(ABAttemptFinish(&gate, 2) == false); // wrong generation
    assert(ABAttemptFinish(&gate, 1) == true);
    assert(gate.pending == false);
    assert(ABAttemptFinish(&gate, 1) == false); // already finished

    assert(ABAttemptBegin(&gate) == 2);
    ABAttemptInvalidate(&gate);
    assert(gate.pending == false);
    assert(gate.generation == 3);
    assert(ABAttemptFinish(&gate, 2) == false);
}

static void test_scene_gate_and_hosts(void) {
    ABSceneGate scene = {0};
    assert(ABSceneShouldReset(&scene, false, true, false, false) == false);
    assert(ABSceneShouldReset(&scene, true, false, false, false) == false);
    assert(scene.sawHome == true);
    assert(ABSceneShouldReset(&scene, false, true, false, false) == true);
    assert(scene.sawHome == false);
    assert(ABSceneShouldReset(&scene, false, true, true, false) == true);
    assert(ABSceneShouldReset(&scene, false, true, true, true) == false);

    assert(ABKnownGameHost("https://ak-gs-b.hypergryph.com") == true);
    assert(ABKnownGameHost("https://ak-gs-gf.hypergryph.com") == true);
    assert(ABKnownGameHost("https://evil.example.com") == false);
    assert(ABKnownGameHost(NULL) == false);
}

static void test_scene_classification_and_button_visibility(void) {
    // Boot/splash/loading scenes must NEVER be treated as in-game.
    assert(ABIsPreLoginOrTransitionScene(NULL) == true);
    assert(ABIsPreLoginOrTransitionScene("") == true);
    assert(ABIsPreLoginOrTransitionScene("boot") == true);
    assert(ABIsPreLoginOrTransitionScene("splash") == true);
    assert(ABIsPreLoginOrTransitionScene("hotupdate") == true);
    assert(ABIsPreLoginOrTransitionScene("loading") == true);
    assert(ABIsPreLoginOrTransitionScene("loading_next") == true);
    assert(ABIsPreLoginOrTransitionScene("login") == true);
    assert(ABIsPreLoginOrTransitionScene("login_entry") == true);

    // Before login has been seen or server entry started, unknown boot scene names must NOT falsely hide button.
    assert(ABIsInGameScene("custom_boot_logo", false, false) == false);
    assert(ABIsInGameScene("loading", false, false) == false);
    assert(ABIsInGameScene("login", false, false) == false);
    // "home" / "home_*" ALWAYS marks in-game immediately.
    assert(ABIsInGameScene("home", false, false) == true);
    assert(ABIsInGameScene("home_main", false, false) == true);

    // Once login has been seen or server entry started, entering story/battle/stage/building immediately marks in-game,
    // while transition/loading/login scenes do NOT falsely trigger in-game.
    assert(ABIsInGameScene("story", true, false) == true);
    assert(ABIsInGameScene("battle", true, false) == true);
    assert(ABIsInGameScene("stage", false, true) == true);
    assert(ABIsInGameScene("building", true, true) == true);
    assert(ABIsInGameScene("loading", true, true) == false);
    assert(ABIsInGameScene("login", true, true) == false);
    assert(ABIsInGameScene("", true, true) == false);

    // Entering-server watchdog only expires when stuck on login scene past timeout.
    assert(ABShouldExpireEnteringServer(true, false, true, 5.0, 15.0) == false);
    assert(ABShouldExpireEnteringServer(true, false, true, 15.0, 15.0) == true);
    assert(ABShouldExpireEnteringServer(true, true, true, 20.0, 15.0) == false);
    assert(ABShouldExpireEnteringServer(true, false, false, 20.0, 15.0) == false);
    assert(ABShouldExpireEnteringServer(false, false, true, 20.0, 15.0) == false);

    // Button visibility: hidden during login modal, entering-server handoff, or in-game.
    assert(ABShouldHideButtonForState(false, false, false) == false);
    assert(ABShouldHideButtonForState(false, true, false) == true);
    assert(ABShouldHideButtonForState(false, false, true) == true);
    assert(ABShouldHideButtonForState(true, false, false) == true);
    assert(ABShouldHideButtonForState(true, true, true) == true);
}

static void test_login_result(void) {
    NSError *err = nil;
    NSDictionary *ok1 = ABMakeU8LoginResult(@{@"uid": @"123456", @"access_key": @"tok-abc"}, &err);
    assert(ok1 != nil && err == nil);
    assert([ok1[@"uid"] isEqualToString:@"123456"]);
    assert([ok1[@"access_token"] isEqualToString:@"tok-abc"]);
    assert([ok1[@"isSuc"] boolValue] == YES);

    NSDictionary *ok2 = ABMakeU8LoginResult(@{@"uid": @987654321ULL, @"access_key": @"  tok  "}, &err);
    assert(ok2 != nil && err == nil);
    assert([ok2[@"uid"] isEqualToString:@"987654321"]);
    assert([ok2[@"access_token"] isEqualToString:@"  tok  "]);

    // Reject boolean / float / decimal / zero / non-digit UIDs and blank access keys.
    assert(ABMakeU8LoginResult(@{@"uid": @YES, @"access_key": @"tok"}, &err) == nil && err != nil);
    assert(ABMakeU8LoginResult(@{@"uid": @1.5, @"access_key": @"tok"}, &err) == nil && err != nil);
    assert(ABMakeU8LoginResult(@{@"uid": [NSDecimalNumber decimalNumberWithString:@"42"], @"access_key": @"tok"}, &err) == nil && err != nil);
    assert(ABMakeU8LoginResult(@{@"uid": @"0000", @"access_key": @"tok"}, &err) == nil && err != nil);
    assert(ABMakeU8LoginResult(@{@"uid": @"12a4", @"access_key": @"tok"}, &err) == nil && err != nil);
    assert(ABMakeU8LoginResult(@{@"uid": @"123", @"access_key": @"   \n"}, &err) == nil && err != nil);
    assert(ABMakeU8LoginResult(@"not-a-dict", &err) == nil);
}

static void test_v2_overlay_policy_and_fps(void) {
    // Channel switching is ALWAYS strictly locked once in-game, login modal busy, or entering server.
    assert(ABCanSwitchChannel(false, false, false) == true);
    assert(ABCanSwitchChannel(true, false, false) == false);
    assert(ABCanSwitchChannel(false, true, false) == false);
    assert(ABCanSwitchChannel(false, false, true) == false);

    // 3-finger console summon is allowed in-game, but NEVER during login modal or server-entry handoff.
    assert(ABCanSummonConsole(false, false) == true);
    assert(ABCanSummonConsole(true, false) == false);
    assert(ABCanSummonConsole(false, true) == false);

    // StartupOnly (default): Capsule before login, Hidden in-game.
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeStartupOnly, false, false, false) == ABOverlayVisualStateCapsule);
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeStartupOnly, true, false, false) == ABOverlayVisualStateHidden);

    // EdgeDock: Capsule before login, EdgeTab in-game, ALWAYS Hidden during loginBusy / enteringServer.
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeEdgeDock, false, false, false) == ABOverlayVisualStateCapsule);
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeEdgeDock, true, false, false) == ABOverlayVisualStateEdgeTab);
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeEdgeDock, false, true, false) == ABOverlayVisualStateHidden);
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeEdgeDock, false, false, true) == ABOverlayVisualStateHidden);
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeEdgeDock, true, true, false) == ABOverlayVisualStateHidden);

    // Hidden mode: ALWAYS Hidden regardless of inGame.
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeHidden, false, false, false) == ABOverlayVisualStateHidden);
    assert(ABResolveOverlayVisualState(ABOverlayDisplayModeHidden, true, false, false) == ABOverlayVisualStateHidden);

    // Pure Channel-Only mode: pre-login capsule ALWAYS shown regardless of saved displayMode,
    // strictly hidden & non-summonable once in-game, login modal busy, or entering server.
    assert(ABResolveOverlayVisualStateWithPureMode(ABOverlayDisplayModeEdgeDock, false, false, false, true) == ABOverlayVisualStateCapsule);
    assert(ABResolveOverlayVisualStateWithPureMode(ABOverlayDisplayModeHidden, false, false, false, true) == ABOverlayVisualStateCapsule);
    assert(ABResolveOverlayVisualStateWithPureMode(ABOverlayDisplayModeEdgeDock, true, false, false, true) == ABOverlayVisualStateHidden);
    assert(ABResolveOverlayVisualStateWithPureMode(ABOverlayDisplayModeEdgeDock, false, true, false, true) == ABOverlayVisualStateHidden);
    assert(ABResolveOverlayVisualStateWithPureMode(ABOverlayDisplayModeEdgeDock, false, false, true, true) == ABOverlayVisualStateHidden);
    assert(ABCanSummonConsoleWithPureMode(false, false, false, true) == true);
    assert(ABCanSummonConsoleWithPureMode(true, false, false, true) == false);
    assert(ABCanSummonConsoleWithPureMode(false, true, false, true) == false);
    assert(ABCanSummonConsoleWithPureMode(false, false, true, true) == false);
    // Non-pure mode preserves in-game console summon & EdgeDock behavior.
    assert(ABCanSummonConsoleWithPureMode(true, false, false, false) == true);
    assert(ABResolveOverlayVisualStateWithPureMode(ABOverlayDisplayModeEdgeDock, true, false, false, false) == ABOverlayVisualStateEdgeTab);

    // Effective FPS clamping & thermal fallback.
    assert(ABEffectiveTargetFPS(0, 120, true, 3) == 0);      // game default untouched
    assert(ABEffectiveTargetFPS(120, 120, true, 0) == 120);  // ProMotion nominal
    assert(ABEffectiveTargetFPS(120, 60, true, 0) == 60);    // clamped to 60Hz screen
    assert(ABEffectiveTargetFPS(90, 120, true, 1) == 90);    // Fair thermal keeps 90Hz
    assert(ABEffectiveTargetFPS(120, 120, true, 2) == 60);   // Serious thermal drops to 60Hz
    assert(ABEffectiveTargetFPS(90, 120, true, 3) == 60);    // Critical thermal drops to 60Hz
    assert(ABEffectiveTargetFPS(120, 120, false, 3) == 120); // Thermal protection disabled -> stays 120Hz

    // Black-screen AFK 30Hz power-saving override & clean restore
    assert(ABEffectiveTargetFPSWithAFK(120, 120, true, 0, true, true) == 30);
    assert(ABEffectiveTargetFPSWithAFK(0, 120, true, 0, true, true) == 30);     // Even "原版" drops to 30Hz while blacked out
    assert(ABEffectiveTargetFPSWithAFK(60, 60, true, 3, true, true) == 30);
    assert(ABEffectiveTargetFPSWithAFK(120, 120, true, 0, true, false) == 120); // Disabled -> preserves 120Hz
    assert(ABEffectiveTargetFPSWithAFK(0, 120, true, 0, true, false) == 0);     // Disabled -> preserves 原版
    assert(ABEffectiveTargetFPSWithAFK(120, 120, true, 0, false, true) == 120); // Leaving AFK restores 120Hz
    assert(ABEffectiveTargetFPSWithAFK(0, 120, true, 0, false, true) == 0);     // Leaving AFK restores 原版 (0)
}

static void test_profile_store_persistence(void) {
    NSString *suite = [NSString stringWithFormat:@"com.biliarknights.test.%@", NSUUID.UUID.UUIDString];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [defaults removePersistentDomainForName:suite];

    ABProfileStore *store = [[ABProfileStore alloc] initWithUserDefaults:defaults];
    assert(store.presets.count == 3);
    assert([store.activePreset.presetId isEqualToString:@"builtin.daily"]);
    assert(store.displayMode == ABOverlayDisplayModeEdgeDock);
    assert(store.dockOnRight == YES);
    assert(fabs(store.dockYRatio - 0.38) < 1e-6);

    // Create custom presets with auto-naming and custom names.
    ABRuntimePreset *p1 = [store createCustomPresetFromActiveWithName:nil];
    assert([p1.name isEqualToString:@"配置 1"]);
    assert(p1.builtIn == NO);
    assert([store.activePreset.presetId isEqualToString:p1.presetId]);

    [store updateActivePresetWithBlock:^(ABRuntimePreset *preset) {
        preset.targetFPS = 120;
        preset.muteGameAudio = YES;
        preset.keepScreenAwake = YES;
    }];

    ABRuntimePreset *p2 = [store createCustomPresetFromActiveWithName:@"  肉鸽高刷  "];
    assert([p2.name isEqualToString:@"肉鸽高刷"]);
    assert(p2.targetFPS == 120);
    assert(p2.muteGameAudio == YES);

    // Rename & guard built-in deletion.
    assert([store renamePresetWithId:p2.presetId toName:@"合约120帧"] == YES);
    assert([store renamePresetWithId:p2.presetId toName:@"   "] == NO);
    assert([store deletePresetWithId:@"builtin.daily"] == NO);

    // Update display mode & dock position with clamping.
    store.displayMode = ABOverlayDisplayModeStartupOnly;
    [store setDockOnRight:NO yRatio:5.0];
    assert(store.dockOnRight == NO);
    assert(fabs(store.dockYRatio - 0.92) < 1e-6);

    // Reload into a fresh store instance backed by the same suite to confirm persistence.
    ABProfileStore *reloaded = [[ABProfileStore alloc] initWithUserDefaults:defaults];
    assert(reloaded.presets.count == 5);
    assert([reloaded.activePreset.name isEqualToString:@"合约120帧"]);
    assert(reloaded.activePreset.targetFPS == 120);
    assert(reloaded.activePreset.muteGameAudio == YES);
    assert(reloaded.displayMode == ABOverlayDisplayModeStartupOnly);
    assert(reloaded.dockOnRight == NO);
    assert(fabs(reloaded.dockYRatio - 0.92) < 1e-6);

    // Emoji / UTF-16 surrogate pair truncation safety (25 emojis + odd-offset boundary).
    NSMutableString *twentyFiveEmojis = [NSMutableString string];
    for (int i = 0; i < 25; ++i) [twentyFiveEmojis appendString:@"🔥"];
    ABRuntimePreset *pEmoji = [reloaded createCustomPresetFromActiveWithName:twentyFiveEmojis];
    assert(pEmoji.name.length <= 24);
    assert(pEmoji.name.length > 0);
    assert([pEmoji.name dataUsingEncoding:NSUTF8StringEncoding] != nil);
    NSError *jsonErr = nil;
    NSData *json1 = [NSJSONSerialization dataWithJSONObject:[pEmoji toDictionary] options:0 error:&jsonErr];
    assert(json1 != nil && jsonErr == nil);

    // Odd UTF-16 prefix puts index 24 inside a surrogate pair (23..24); must NOT split the pair.
    NSString *oddOffsetEmojis = [@"A" stringByAppendingString:twentyFiveEmojis];
    ABRuntimePreset *pOddEmoji = [reloaded createCustomPresetFromActiveWithName:oddOffsetEmojis];
    assert(pOddEmoji.name.length == 23);
    assert([pOddEmoji.name dataUsingEncoding:NSUTF8StringEncoding] != nil);
    NSData *json2 = [NSJSONSerialization dataWithJSONObject:[pOddEmoji toDictionary] options:0 error:&jsonErr];
    assert(json2 != nil && jsonErr == nil);

    // Verify emoji presets survive full JSON persistence & reload.
    ABProfileStore *reloadedEmoji = [[ABProfileStore alloc] initWithUserDefaults:defaults];
    assert([reloadedEmoji.activePreset.name isEqualToString:pOddEmoji.name]);

    // Delete custom presets falls back to first preset.
    assert([reloadedEmoji deletePresetWithId:pOddEmoji.presetId] == YES);
    assert([reloadedEmoji deletePresetWithId:pEmoji.presetId] == YES);
    assert([reloadedEmoji deletePresetWithId:p2.presetId] == YES);
    assert([reloadedEmoji.activePreset.presetId isEqualToString:@"builtin.daily"]);
    [reloadedEmoji resetDockPosition];
    assert(reloadedEmoji.dockOnRight == YES);

    // Summon gesture & AFK 30Hz power-save persistence + temporary hide policy
    assert(reloadedEmoji.afkReduceFPS == YES);
    reloadedEmoji.afkReduceFPS = NO;
    ABProfileStore *reloadedAFK = [[ABProfileStore alloc] initWithUserDefaults:defaults];
    assert(reloadedAFK.afkReduceFPS == NO);
    reloadedAFK.afkReduceFPS = YES;
    ABProfileStore *reloadedAFKOn = [[ABProfileStore alloc] initWithUserDefaults:defaults];
    assert(reloadedAFKOn.afkReduceFPS == YES);

    assert(reloadedEmoji.summonGestureMode == ABSummonGestureTopCenterTripleTap);
    reloadedEmoji.summonGestureMode = ABSummonGestureTopCornersSequence;
    ABProfileStore *reloadedGesture = [[ABProfileStore alloc] initWithUserDefaults:defaults];
    assert(reloadedGesture.summonGestureMode == ABSummonGestureTopCornersSequence);
    reloadedGesture.summonGestureMode = (ABSummonGestureMode)99;
    assert(reloadedGesture.summonGestureMode == ABSummonGestureTopCenterTripleTap);

    assert(ABIsTemporarilyHidden(false, 0.0, 100.0) == false);
    assert(ABIsTemporarilyHidden(true, 0.0, 100.0) == true);
    assert(ABIsTemporarilyHidden(false, 1000.0, 999.9) == true);
    assert(ABIsTemporarilyHidden(false, 1000.0, 1000.0) == false);
    assert(ABIsTemporarilyHidden(false, 1000.0, 1005.0) == false);

    // One-time migration from pre-r9 StartupOnly (0) + 0.08 dock ratio -> EdgeDock (1) + 0.38,
    // without overriding subsequent explicit user choices.
    NSString *legacySuite = [NSString stringWithFormat:@"com.biliarknights.legacy.%@", NSUUID.UUID.UUIDString];
    NSUserDefaults *legacyDefaults = [[NSUserDefaults alloc] initWithSuiteName:legacySuite];
    [legacyDefaults removePersistentDomainForName:legacySuite];
    [legacyDefaults setInteger:(NSInteger)ABOverlayDisplayModeStartupOnly forKey:@"ABConsoleDisplayModeV2"];
    [legacyDefaults setDouble:0.08 forKey:@"ABConsoleDockYRatioV2"];
    ABProfileStore *migrated = [[ABProfileStore alloc] initWithUserDefaults:legacyDefaults];
    assert(migrated.displayMode == ABOverlayDisplayModeEdgeDock);
    assert(fabs(migrated.dockYRatio - 0.38) < 1e-6);
    migrated.displayMode = ABOverlayDisplayModeStartupOnly;
    ABProfileStore *afterExplicitChoice = [[ABProfileStore alloc] initWithUserDefaults:legacyDefaults];
    assert(afterExplicitChoice.displayMode == ABOverlayDisplayModeStartupOnly);
    [legacyDefaults removePersistentDomainForName:legacySuite];

    [defaults removePersistentDomainForName:suite];
}

int main(void) {
    @autoreleasepool {
        test_attempt_gate();
        test_scene_gate_and_hosts();
        test_scene_classification_and_button_visibility();
        test_login_result();
        test_v2_overlay_policy_and_fps();
        test_profile_store_persistence();
        printf("OK: Bridge core unit tests passed (ABPolicy + ABLoginResult + ABProfileStore)\n");
    }
    return 0;
}
