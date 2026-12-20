// Bridge bootstrap, application delegate OpenURL integration, HUD wiring, and safe SDK loading.
#import "ABBridge.h"
#import "ABOverlayHUD.h"
#import "ABProfileStore.h"
#import "ABTweaks.h"
#import <dlfcn.h>

static __weak UIWindow *gameWindow;
static BOOL (*originalOpenURL)(id, SEL, UIApplication *, NSURL *, NSDictionary *);

static BOOL UsableWindow(UIWindow *window) {
    return window && !window.hidden && window.alpha > 0.01 &&
        window.userInteractionEnabled && window.rootViewController &&
        window.windowLevel == UIWindowLevelNormal &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive);
}

UIWindow *ABCurrentWindow(void) {
    UIWindow *previous = gameWindow;
    if (ABLoginBusy() && UsableWindow(previous)) return previous;
    UIApplication *app = UIApplication.sharedApplication;
    UIWindowScene *previousScene = previous.windowScene;
    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] ||
            scene.activationState != UISceneActivationStateForegroundActive) continue;
        if (previousScene && previousScene.activationState == UISceneActivationStateForegroundActive &&
            previousScene != scene) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow && UsableWindow(window)) return window;
        }
    }
    UIWindow *keyWindow = app.keyWindow;
    if (UsableWindow(keyWindow)) return keyWindow;
    return UsableWindow(previous) ? previous : nil;
}

UIViewController *ABTop(void) {
    UIWindow *window = gameWindow;
    UIViewController *controller = window.rootViewController;
    for (NSUInteger depth = 0; controller && depth < 32; ++depth) {
        if (controller.isBeingDismissed || controller.isBeingPresented) return nil;
        UIViewController *next = controller.presentedViewController;
        if (!next && [controller isKindOfClass:UINavigationController.class]) {
            next = ((UINavigationController *)controller).visibleViewController;
        }
        if ((!next || next == controller) && [controller isKindOfClass:UITabBarController.class]) {
            next = ((UITabBarController *)controller).selectedViewController;
        }
        if (!next || next == controller) return controller.viewIfLoaded.window == window ? controller : nil;
        controller = next;
    }
    return nil;
}

static BOOL OpenURL(id receiver, SEL selector, UIApplication *app, NSURL *url, NSDictionary *options) {
    BOOL handledBySDK = NO;
    if (ABUseBili) {
        Class<ABObservedGSSDK> sdkClass = NSClassFromString(@"GSSDK");
        id<ABObservedGSSDK> sdk = [sdkClass respondsToSelector:@selector(sharedGSInterface)] ?
            [sdkClass sharedGSInterface] : nil;
        if ([sdk respondsToSelector:@selector(handleOpenURL:userActivity:)]) {
            handledBySDK = [sdk handleOpenURL:url userActivity:nil];
        }
    }
    BOOL handledByHost = originalOpenURL && originalOpenURL(receiver, selector, app, url, options);
    return handledBySDK || handledByHost;
}

static void InstallOpenURLCallback(void) {
    static BOOL installed = NO;
    if (installed) return;
    Class cls = object_getClass(UIApplication.sharedApplication.delegate);
    if (!cls) return;
    installed = YES;
    SEL selector = @selector(application:openURL:options:);
    Method original = class_getInstanceMethod(cls, selector);
    if (!original) {
        class_addMethod(cls, selector, (IMP)OpenURL, "B40@0:8@16@24@32");
    } else if (method_getNumberOfArguments(original) == 5) {
        originalOpenURL = (BOOL (*)(id, SEL, UIApplication *, NSURL *, NSDictionary *))method_getImplementation(original);
        class_replaceMethod(cls, selector, (IMP)OpenURL, method_getTypeEncoding(original));
    }
}

@interface ABBootstrap : NSObject <ABOverlayHUDDelegate>
@property(nonatomic) BOOL attemptedPreparation;
@property(nonatomic) BOOL prepared;
@property(nonatomic, strong) ABOverlayHUD *hud;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, weak) UIWindow *gameWindow;
@property(nonatomic, copy, nullable) NSString *note;
@end

@implementation ABBootstrap

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _hud = [ABOverlayHUD new];
    _hud.delegate = self;
    return self;
}

- (BOOL)prepare {
    if (self.prepared) return YES;
    NSDictionary *config = [NSDictionary dictionaryWithContentsOfFile:
        [NSBundle.mainBundle pathForResource:@"ABGameConfig" ofType:@"plist"]];
    NSError *error = nil;
    self.attemptedPreparation = YES;
    self.prepared = ABPrepareBLogin(config, &error) && ABEnableBLoginHooks(&error);
    self.note = self.prepared ? nil : (error.localizedDescription ?: @"登录组件正在准备");
    if (self.prepared && !ABIsPureChannelOnlyMode()) {
        // Re-sync Unity optional QoL hooks once bridge hooks are live.
        [[ABTweaks sharedTweaks] applyPreset:[ABProfileStore sharedStore].activePreset];
    }
    return self.prepared;
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIViewController *top = ABTop();
    if (!top || [top isKindOfClass:UIAlertController.class]) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    a.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [top presentViewController:a animated:YES completion:nil];
}

#pragma mark - ABOverlayHUDDelegate

- (BOOL)overlayHUDPrepareBridge {
    return [self prepare];
}

- (nullable NSString *)overlayHUDLastNote {
    return self.note;
}

- (void)overlayHUDSelectChannel:(BOOL)bili {
    NSError *error = nil;
    if ([self prepare] && ABSelectLoginChannel(bili, &error)) {
        [self.hud syncStateNow];
        [self.hud showToast:(bili ? @"已切换为 B服" : @"已切换为 官服")];
        return;
    }
    NSString *msg = error.localizedDescription ?: self.note ?: @"切换未完成，请稍后重试";
    if (self.hud.consoleOpen) {
        [self.hud showToast:msg];
    } else {
        [self showAlertTitle:@"渠道切换" message:msg];
    }
}

- (void)overlayHUDTriggerQuickAccountSwitch {
    NSError *error = nil;
    if ([self prepare] && ABTriggerQuickAccountSwitch(&error)) {
        [self.hud showToast:@"已清除自动登录，点击开始唤醒即可切换账号"];
        return;
    }
    NSString *msg = error.localizedDescription ?: self.note ?: @"当前无法切换账号";
    [self.hud showToast:msg];
}

- (NSString *)overlayHUDBuildSanitizedDiagnostics {
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *ver = info[@"CFBundleShortVersionString"] ?: @"?";
    NSString *bld = info[@"CFBundleVersion"] ?: @"?";
    NSString *rev = info[@"ABPackagingRevision"] ?: @"unknown";
    if (ABIsPureChannelOnlyMode()) {
        return [NSString stringWithFormat:
                @"版本: %@ (build %@)\n"
                @"补丁修订: %@\n"
                @"模式: 纯净切服（零增强钩子） | Bridge: r14\n"
                @"渠道: %@\n"
                @"状态: %@\n"
                @"%@\n"
                @"SDK: %s\n"
                @"%@",
                ver, bld, rev,
                ABUseBili ? @"B服" : @"官服",
                self.note ?: ABLoginState(),
                ABChannelStateDiagnostic(),
                ABSDKLoadDiagnostic(),
                ABRuntimeRouteStatus()];
    }
    ABRuntimePreset *preset = [ABProfileStore sharedStore].activePreset;
    return [NSString stringWithFormat:
            @"版本: %@ (build %@)\n"
            @"补丁修订: %@\n"
            @"渠道: %@ | 配置: %@\n"
            @"状态: %@\n"
            @"%@\n"
            @"%@\n"
            @"SDK: %s\n"
            @"%@",
            ver, bld, rev,
            ABUseBili ? @"B服" : @"官服",
            preset.name ?: @"默认",
            self.note ?: ABLoginState(),
            ABChannelStateDiagnostic(),
            [[ABTweaks sharedTweaks] diagnosticSummary],
            ABSDKLoadDiagnostic(),
            ABRuntimeRouteStatus()];
}

#pragma mark - Heartbeat

- (void)syncUIStateNow {
    [self.hud syncStateNow];
}

- (void)tick {
    if (!NSClassFromString(@"U8SDK_HGN")) return;
    UIWindow *window = ABCurrentWindow();
    if (!window) return;
    if (window != self.gameWindow) {
        self.gameWindow = window;
        gameWindow = window;
        InstallOpenURLCallback();
    }
    if (!self.attemptedPreparation) {
        Class<ABNativeU8> cls = NSClassFromString(@"U8SDK");
        id<ABNativeU8> native = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
        if ([native respondsToSelector:@selector(isInitCompleted)] && [native isInitCompleted]) {
            [self prepare];
        }
    }
    if (self.prepared) {
        ABObserveScene(ABRuntimeScene());
    }
    if (!ABIsPureChannelOnlyMode()) {
        [[ABTweaks sharedTweaks] attachToWindow:window];
    }
    [self.hud attachToWindow:window];
}
@end

static __weak ABBootstrap *activeBootstrap;

static void ABHandleUIStateChanged(void) {
    ABBootstrap *b = activeBootstrap;
    if (!b) return;
    [b syncUIStateNow];
}

static NSString *ABLoadDiagnostic;

// Loads the official Bilibili SDK carrier (`ABSDKCarrier.dylib`) with RTLD_LOCAL so its renamed legacy
// symbols stay isolated while its Objective-C classes register globally for `GSSDK` lookup.
static void LoadSDK(void) {
    if (NSClassFromString(@"GSSDK")) {
        ABLoadDiagnostic = @"SDK already present";
        return;
    }
    Dl_info image = {0};
    if (!dladdr((void *)LoadSDK, &image) || !image.dli_fname) {
        ABLoadDiagnostic = @"cannot resolve bridge image path";
        return;
    }
    NSString *dir = [@(image.dli_fname) stringByDeletingLastPathComponent];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *errors = [NSMutableArray arrayWithCapacity:2];

    for (NSString *name in @[@"ABSDKCarrier.dylib", @"ABSDKRecovered.dylib"]) {
        NSString *path = [dir stringByAppendingPathComponent:name];
        if (![fm fileExistsAtPath:path]) {
            continue;
        }
        void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        if (handle && NSClassFromString(@"GSSDK")) {
            ABLoadDiagnostic = [@"loaded " stringByAppendingString:name];
            return;
        }
        const char *error = handle ? NULL : dlerror();
        [errors addObject:[NSString stringWithFormat:@"%@: %s", name,
                           error ? error : "loaded but GSSDK is missing"]];
    }
    ABLoadDiagnostic = errors.count > 0 ? [errors componentsJoinedByString:@"; "] : @"no SDK dylib found next to bridge";
}

BOOL ABIsPureChannelOnlyMode(void) {
    static BOOL pureOnly = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        id val = [NSBundle.mainBundle objectForInfoDictionaryKey:@"ABPureChannelOnly"];
        pureOnly = ([val respondsToSelector:@selector(boolValue)] && [val boolValue]);
    });
    return pureOnly;
}

__attribute__((visibility("default"))) const char *ABSDKLoadDiagnostic(void) {
    return ABLoadDiagnostic.UTF8String ?: "SDK not loaded yet";
}

__attribute__((constructor)) static void ABInstall(void) {
    @autoreleasepool {
        BOOL pureChannelOnly = ABIsPureChannelOnlyMode();
        if (!pureChannelOnly) {
            // Install pure ObjC swizzles synchronously before main() / didFinishLaunching so Unity's
            // very first CADisplayLink and CAMetalLayer drawables are always captured.
            [[ABTweaks sharedTweaks] installHooksOnce];
        }
        // Defer dlopen & UI bootstrap onto the main queue after dyld finishes initializers.
        dispatch_async(dispatch_get_main_queue(), ^{
            ABLoadSavedChannelPreference();
            if (!pureChannelOnly) {
                [[ABTweaks sharedTweaks] installAndApplyInitialPreset];
            }
            LoadSDK();
            if (!NSClassFromString(@"GSSDK")) {
                NSLog(@"[ABLoginBridge] SDK load failed: %@", ABLoadDiagnostic);
            }
            static ABBootstrap *bootstrap;
            bootstrap = [ABBootstrap new];
            activeBootstrap = bootstrap;
            ABSetUIStateChangeHandler(ABHandleUIStateChanged);
            bootstrap.timer = [NSTimer scheduledTimerWithTimeInterval:0.25
                                                               target:bootstrap
                                                             selector:@selector(tick)
                                                             userInfo:nil
                                                              repeats:YES];
        });
    }
}
