// Reconstructed from ABLoginBridge.dylib, SHA256 5fe8d0c9...37b16ce,
// extended with pre-login/gameplay scene gating and server-entry lock policy.
#ifndef AB_POLICY_H
#define AB_POLICY_H
#include <stdbool.h>
#include <stdint.h>
typedef struct {
    uint64_t generation; // offset 0
    bool pending;        // offset 8
} ABAttemptGate;
typedef struct {
    bool sawHome;
    bool sawLogin;
} ABSceneGate;
uint64_t ABAttemptBegin(ABAttemptGate *gate);
bool ABAttemptFinish(ABAttemptGate *gate, uint64_t generation);
void ABAttemptInvalidate(ABAttemptGate *gate);
bool ABSceneShouldReset(ABSceneGate *gate, bool isHome, bool isLogin,
                        bool isLoggingOut, bool hasPendingAttempt);
bool ABKnownGameHost(const char *host);
bool ABIsPreLoginOrTransitionScene(const char *scene);
bool ABIsInGameScene(const char *scene, bool sawLogin, bool enteringServer);
bool ABShouldExpireEnteringServer(bool enteringServer, bool inGame,
                                  bool isLoginScene, double elapsedSeconds,
                                  double timeoutSeconds);
bool ABShouldHideButtonForState(bool inGame, bool loginBusy, bool enteringServer);

// v2.0 decoupled channel-switch lock & overlay visual state policy.
typedef enum {
    ABOverlayDisplayModeStartupOnly = 0, // Hide after entering game
    ABOverlayDisplayModeEdgeDock    = 1, // Slim pure-white edge handle in-game (default)
    ABOverlayDisplayModeHidden      = 2  // Completely hidden; gesture summon only
} ABOverlayDisplayMode;

typedef enum {
    ABOverlayVisualStateHidden  = 0,
    ABOverlayVisualStateCapsule = 1,
    ABOverlayVisualStateEdgeTab = 2
} ABOverlayVisualState;

typedef enum {
    ABSummonGestureTopCenterTripleTap = 0, // Tap top-center 3x within 1.2s (default)
    ABSummonGestureTopCornersSequence = 1, // Tap top-left then top-right within 1.25s
    ABSummonGestureThreeFingerOnly    = 2  // 3-finger long-press only
} ABSummonGestureMode;

bool ABCanSwitchChannel(bool inGame, bool loginBusy, bool enteringServer);
bool ABCanSummonConsole(bool loginBusy, bool enteringServer);
bool ABCanSummonConsoleWithPureMode(bool inGame, bool loginBusy, bool enteringServer,
                                    bool pureChannelOnly);
ABOverlayVisualState ABResolveOverlayVisualState(ABOverlayDisplayMode mode,
                                                 bool inGame,
                                                 bool loginBusy,
                                                 bool enteringServer);
ABOverlayVisualState ABResolveOverlayVisualStateWithPureMode(ABOverlayDisplayMode mode,
                                                             bool inGame,
                                                             bool loginBusy,
                                                             bool enteringServer,
                                                             bool pureChannelOnly);
bool ABIsTemporarilyHidden(bool hideForSession,
                           double hideUntilMonotonic,
                           double nowMonotonic);
int ABEffectiveTargetFPS(int requestedFPS, int deviceMaxFPS,
                         bool thermalThrottle, int thermalState);
int ABEffectiveTargetFPSWithAFK(int requestedFPS, int deviceMaxFPS,
                                bool thermalThrottle, int thermalState,
                                bool afkMaskActive, bool afkReduceTo30);
#endif
