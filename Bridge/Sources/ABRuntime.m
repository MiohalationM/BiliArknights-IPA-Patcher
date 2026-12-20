// Data-driven Unity IL2CPP runtime route & channel configuration.
// Reads host-specific offsets from `ABRuntimeProfile.plist` when bundled,
// falling back to verified 2.7.91 / build 76 defaults.
#import "ABBridge.h"
#import <dlfcn.h>
#import <mach/mach.h>
#import <stddef.h>

typedef struct ABManagedObject ABManagedObject;
typedef struct ABManagedMethodInfo ABManagedMethodInfo;
typedef struct {
    uintptr_t klass;
    uintptr_t monitor;
    int32_t length;
    unichar characters[];
} ABManagedStringLayout;

_Static_assert(offsetof(ABManagedStringLayout, length) == 0x10, "IL2CPP string length");
_Static_assert(offsetof(ABManagedStringLayout, characters) == 0x14, "IL2CPP UTF-16 data");

typedef uintptr_t (*ABNewStringFn)(const void *utf8, size_t length, const ABManagedMethodInfo *method);
typedef uintptr_t (*ABGetMetaFn)(ABManagedObject *sdk, const ABManagedMethodInfo *method);
typedef void (*ABSetMetaFn)(ABManagedObject *meta, uintptr_t json, const ABManagedMethodInfo *method);
typedef void (*ABClearStatusFn)(ABManagedObject *sdk, const ABManagedMethodInfo *method);
typedef uintptr_t (*ABGetSceneFn)(const ABManagedMethodInfo *method);
typedef void (*ABSetTargetFrameRateFn)(int32_t value, const ABManagedMethodInfo *method);
typedef void (*ABSetVSyncCountFn)(int32_t value, const ABManagedMethodInfo *method);
typedef void (*ABSetAudioVolumeFn)(float value, const ABManagedMethodInfo *method);
typedef void (*ABSetAudioPauseFn)(uint8_t value, const ABManagedMethodInfo *method);

// Exact observed aggregate sizes: getter returns 104 bytes through ARM64 x8;
// override argument is 112 bytes, with the config starting at offset 8.
typedef struct { uintptr_t strings[12]; uint8_t dev; uint8_t padding[7]; } ABNetworkConfig;
typedef struct { uint8_t enabled; uint8_t padding[7]; ABNetworkConfig config; } ABNetworkOverride;
_Static_assert(sizeof(ABNetworkConfig) == 104, "getter ABI");
_Static_assert(sizeof(ABNetworkOverride) == 112, "override ABI");
_Static_assert(offsetof(ABNetworkConfig, dev) == 96, "network development flag");
_Static_assert(offsetof(ABNetworkOverride, config) == 8, "nested configuration");

typedef ABNetworkConfig (*ABGetConfigFn)(ABManagedObject *, const ABManagedMethodInfo *);
typedef void (*ABOverrideFn)(ABManagedObject *, ABNetworkOverride *, int32_t, const ABManagedMethodInfo *);

uintptr_t ABBase;
static NSString *routeStatus, *previousHost;
static bool routeApplied;
static ABRuntimeOffsetProfile runtimeProfile;
static NSString *expectedVersion = @"2.7.91";
static NSString *expectedBuild = @"76";

static BOOL ParseUUIDBytes(NSString *uuidString, uint8_t outBytes[16]) {
    if (![uuidString isKindOfClass:NSString.class]) return NO;
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:uuidString];
    if (!uuid) return NO;
    [uuid getUUIDBytes:outBytes];
    return YES;
}

static uint64_t ReadU64(NSDictionary *dict, NSString *key, uint64_t fallback) {
    id val = dict[key];
    if ([val isKindOfClass:NSNumber.class]) return [(NSNumber *)val unsignedLongLongValue];
    if ([val isKindOfClass:NSString.class]) {
        unsigned long long parsed = 0;
        NSScanner *scanner = [NSScanner scannerWithString:(NSString *)val];
        if ([(NSString *)val hasPrefix:@"0x"] || [(NSString *)val hasPrefix:@"0X"]) {
            if ([scanner scanHexLongLong:&parsed]) return (uint64_t)parsed;
        } else if ([scanner scanUnsignedLongLong:&parsed]) {
            return (uint64_t)parsed;
        }
    }
    return fallback;
}

static BOOL ReadRequiredU64(NSDictionary *dict, NSString *key, uint64_t *outVal) {
    uint64_t parsed = ReadU64(dict, key, 0);
    if (parsed == 0) return NO;
    *outVal = parsed;
    return YES;
}

static BOOL ReadOptionalFieldOffset(NSDictionary *dict, NSString *key, uint32_t minVal, uint32_t maxVal, BOOL align8, uint32_t *outVal) {
    id val = dict[key];
    if (!val) return YES;
    uint64_t parsed = 0;
    if ([val isKindOfClass:NSNumber.class]) {
        if ([(NSNumber *)val longLongValue] < 0) return NO;
        parsed = [(NSNumber *)val unsignedLongLongValue];
    } else if ([val isKindOfClass:NSString.class]) {
        NSString *trimmed = [(NSString *)val stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!trimmed.length) return NO;
        unsigned long long tmp = 0;
        NSScanner *scanner = [NSScanner scannerWithString:trimmed];
        scanner.charactersToBeSkipped = nil;
        if ([trimmed hasPrefix:@"0x"] || [trimmed hasPrefix:@"0X"]) {
            if (![scanner scanHexLongLong:&tmp] || !scanner.isAtEnd) return NO;
        } else if (![scanner scanUnsignedLongLong:&tmp] || !scanner.isAtEnd) {
            return NO;
        }
        parsed = (uint64_t)tmp;
    } else {
        return NO;
    }
    if (parsed < (uint64_t)minVal || parsed > (uint64_t)maxVal) return NO;
    if (align8 && (parsed & 7ULL) != 0) return NO;
    *outVal = (uint32_t)parsed;
    return YES;
}

static void EnsureProfileLoaded(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Built-in verified defaults for Arknights 2.7.91 / build 76 (used only when no ABRuntimeProfile.plist is bundled).
        static const uint8_t kDefaultUUID[16] = {
            0x38, 0x6e, 0x1e, 0x29, 0xf5, 0x38, 0x38, 0xc5,
            0x84, 0xd3, 0x40, 0x42, 0x7d, 0x3e, 0x6e, 0xb1
        };
        memcpy(runtimeProfile.unityUUID, kDefaultUUID, 16);
        runtimeProfile.hasUnityUUID = YES;
        runtimeProfile.valid = YES;
        runtimeProfile.unityTextSize = 0x99f7a28ULL;
        strlcpy(runtimeProfile.unityTextSHA256,
                "ef43071f7010d6c429f34bd4b9dd3e347941db43dfd3b47913e146fe98f67443",
                sizeof(runtimeProfile.unityTextSHA256));

        runtimeProfile.sdkInterfaceClassSlot = 0xb9a5e38ULL;
        runtimeProfile.sdkExternalToolsClassSlot = 0xb99d618ULL;
        runtimeProfile.sdkMetaClassSlot = 0xb99d6c0ULL;
        runtimeProfile.networkerTypeSlot = 0xba1cc48ULL;
        runtimeProfile.networkerExpectedClass = 0x6049b80ULL;
        runtimeProfile.gameFlowClassSlot = 0xb98f408ULL;

        runtimeProfile.getNetworkConfigFn = 0x77ad3acULL;
        runtimeProfile.overrideNetworkOptionsFn = 0x77ad968ULL;
        runtimeProfile.createStringFn = 0x7dcaf48ULL;
        runtimeProfile.internalSDKMetaFn = 0x6c5aff4ULL;
        runtimeProfile.sdkMetaCtorFn = 0x6c62a84ULL;
        runtimeProfile.clearAuthStatusFn = 0x6c5c478ULL;
        runtimeProfile.clearLoginStatusFn = 0x6c5c53cULL;
        runtimeProfile.getCurrentSceneFn = 0x18178d4ULL;
        runtimeProfile.setTargetFrameRateFn = 0ULL;
        runtimeProfile.setVSyncCountFn = 0ULL;
        runtimeProfile.setAudioVolumeFn = 0ULL;
        runtimeProfile.setAudioPauseFn = 0ULL;

        runtimeProfile.sdkInterfaceInstanceFieldOffset = 0x00U;
        runtimeProfile.sdkInterfaceIsNativePluginFieldOffset = 0xb8U;
        runtimeProfile.sdkInterfaceSDKMetaFieldOffset = 0xc0U;
        runtimeProfile.sdkExternalToolsInstanceFieldOffset = 0x10U;
        runtimeProfile.sdkExternalToolsPluginFieldOffset = 0x18U;
        runtimeProfile.networkerOverrideConfigsFieldOffset = 0x48U;
        const uint32_t defaultSDKMetaOffsets[6] = {0x10U, 0x18U, 0x20U, 0x28U, 0x30U, 0x38U};
        memcpy(runtimeProfile.sdkMetaFieldOffsets, defaultSDKMetaOffsets, sizeof(defaultSDKMetaOffsets));

        NSString *plistPath = [NSBundle.mainBundle pathForResource:@"ABRuntimeProfile" ofType:@"plist"];
        if (plistPath) {
            // When an explicit ABRuntimeProfile.plist is bundled, NEVER silently fall back to 2.7.91 offsets.
            // Every required field must parse strictly and be non-zero, otherwise refuse hook installation.
            NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:plistPath];
            NSDictionary *offsets = [plist isKindOfClass:NSDictionary.class] && [plist[@"il2cppOffsets"] isKindOfClass:NSDictionary.class]
                ? plist[@"il2cppOffsets"] : nil;
            uint8_t parsedUUID[16];
            BOOL ok = [plist isKindOfClass:NSDictionary.class]
                && offsets != nil
                && [plist[@"version"] isKindOfClass:NSString.class] && [plist[@"version"] length] > 0
                && plist[@"build"] != nil
                && ParseUUIDBytes(plist[@"unityUUID"], parsedUUID);

            if (ok) {
                expectedVersion = [plist[@"version"] copy];
                expectedBuild = [[plist[@"build"] description] copy];
                memcpy(runtimeProfile.unityUUID, parsedUUID, 16);
                runtimeProfile.hasUnityUUID = YES;

                runtimeProfile.unityTextSize = ReadU64(plist, @"unityTextSize", 0);
                runtimeProfile.unityTextSHA256[0] = '\0';
                if ([plist[@"unityTextSHA256"] isKindOfClass:NSString.class]) {
                    strlcpy(runtimeProfile.unityTextSHA256,
                            [(NSString *)plist[@"unityTextSHA256"] UTF8String],
                            sizeof(runtimeProfile.unityTextSHA256));
                }

                ok &= ReadRequiredU64(offsets, @"sdkInterfaceClassSlot", &runtimeProfile.sdkInterfaceClassSlot);
                ok &= ReadRequiredU64(offsets, @"sdkExternalToolsClassSlot", &runtimeProfile.sdkExternalToolsClassSlot);
                ok &= ReadRequiredU64(offsets, @"sdkMetaClassSlot", &runtimeProfile.sdkMetaClassSlot);
                ok &= ReadRequiredU64(offsets, @"networkerTypeSlot", &runtimeProfile.networkerTypeSlot);
                // Optional secondary pointer check defaults to 0 (skip) instead of inheriting 2.7.91's address.
                runtimeProfile.networkerExpectedClass = ReadU64(offsets, @"networkerExpectedClass", 0);
                ok &= ReadRequiredU64(offsets, @"gameFlowClassSlot", &runtimeProfile.gameFlowClassSlot);

                ok &= ReadRequiredU64(offsets, @"getNetworkConfigFn", &runtimeProfile.getNetworkConfigFn);
                ok &= ReadRequiredU64(offsets, @"overrideNetworkOptionsFn", &runtimeProfile.overrideNetworkOptionsFn);
                ok &= ReadRequiredU64(offsets, @"createStringFn", &runtimeProfile.createStringFn);
                ok &= ReadRequiredU64(offsets, @"internalSDKMetaFn", &runtimeProfile.internalSDKMetaFn);
                ok &= ReadRequiredU64(offsets, @"sdkMetaCtorFn", &runtimeProfile.sdkMetaCtorFn);
                ok &= ReadRequiredU64(offsets, @"clearAuthStatusFn", &runtimeProfile.clearAuthStatusFn);
                ok &= ReadRequiredU64(offsets, @"clearLoginStatusFn", &runtimeProfile.clearLoginStatusFn);
                ok &= ReadRequiredU64(offsets, @"getCurrentSceneFn", &runtimeProfile.getCurrentSceneFn);
                if (ABIsPureChannelOnlyMode()) {
                    runtimeProfile.setTargetFrameRateFn = 0;
                    runtimeProfile.setVSyncCountFn = 0;
                    runtimeProfile.setAudioVolumeFn = 0;
                    runtimeProfile.setAudioPauseFn = 0;
                } else {
                    runtimeProfile.setTargetFrameRateFn = ReadU64(offsets, @"setTargetFrameRateFn", 0);
                    runtimeProfile.setVSyncCountFn = ReadU64(offsets, @"setVSyncCountFn", 0);
                    runtimeProfile.setAudioVolumeFn = ReadU64(offsets, @"setAudioVolumeFn", 0);
                    runtimeProfile.setAudioPauseFn = ReadU64(offsets, @"setAudioPauseFn", 0);
                }

                id rawFieldOffsets = plist[@"fieldOffsets"];
                if (rawFieldOffsets != nil) {
                    NSDictionary *fieldOffsets = [rawFieldOffsets isKindOfClass:NSDictionary.class]
                        ? (NSDictionary *)rawFieldOffsets : nil;
                    ok &= (fieldOffsets != nil);
                    if (fieldOffsets) {
                        ok &= ReadOptionalFieldOffset(fieldOffsets, @"sdkInterfaceInstance", 0U, 0x1000U, YES,
                                                      &runtimeProfile.sdkInterfaceInstanceFieldOffset);
                        ok &= ReadOptionalFieldOffset(fieldOffsets, @"sdkInterfaceIsNativePlugin", 0x10U, 0x1000U, NO,
                                                      &runtimeProfile.sdkInterfaceIsNativePluginFieldOffset);
                        ok &= ReadOptionalFieldOffset(fieldOffsets, @"sdkInterfaceSDKMeta", 0x10U, 0x1000U, YES,
                                                      &runtimeProfile.sdkInterfaceSDKMetaFieldOffset);
                        ok &= ReadOptionalFieldOffset(fieldOffsets, @"sdkExternalToolsInstance", 0U, 0x1000U, YES,
                                                      &runtimeProfile.sdkExternalToolsInstanceFieldOffset);
                        ok &= ReadOptionalFieldOffset(fieldOffsets, @"sdkExternalToolsPlugin", 0U, 0x1000U, YES,
                                                      &runtimeProfile.sdkExternalToolsPluginFieldOffset);
                        ok &= ReadOptionalFieldOffset(fieldOffsets, @"networkerOverrideConfigs", 0x10U, 0x1000U, YES,
                                                      &runtimeProfile.networkerOverrideConfigsFieldOffset);
                        NSArray<NSString *> *metaKeys = @[
                            @"sdkMetaAppID", @"sdkMetaAppKey", @"sdkMetaChannel",
                            @"sdkMetaWorldId", @"sdkMetaExtension", @"sdkMetaAppCode"
                        ];
                        for (NSUInteger i = 0; i < 6; i++) {
                            ok &= ReadOptionalFieldOffset(fieldOffsets, metaKeys[i], 0x10U, 0x1000U, YES,
                                                          &runtimeProfile.sdkMetaFieldOffsets[i]);
                        }
                    }
                }
            }
            runtimeProfile.valid = ok;
        }

        runtimeProfile.loaded = YES;
    });
}

const ABRuntimeOffsetProfile *ABActiveRuntimeProfile(void) {
    EnsureProfileLoaded();
    return &runtimeProfile;
}

BOOL ABRuntimeProfileIsValid(void) {
    EnsureProfileLoaded();
    return runtimeProfile.valid;
}

NSString *ABExpectedHostVersion(void) {
    EnsureProfileLoaded();
    return expectedVersion;
}

NSString *ABExpectedHostBuild(void) {
    EnsureProfileLoaded();
    return expectedBuild;
}

NSString *ABIL2CPPExportDiagnostic(void) {
    void *domainGet = dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    void *classFromName = dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
    void *stringNew = dlsym(RTLD_DEFAULT, "il2cpp_string_new_len");
    return [NSString stringWithFormat:@"il2cpp符号: domain=%@ class=%@ str=%@",
            domainGet ? @"有" : @"无",
            classFromName ? @"有" : @"无",
            stringNew ? @"有" : @"无"];
}

static BOOL Read(uintptr_t p, void *out, size_t size) {
    if (p < 0x100000000ULL || size > 8192 || p > UINTPTR_MAX - size) return NO;
    vm_size_t read = 0;
    return vm_read_overwrite(mach_task_self(), p, size, (vm_address_t)out, &read) == KERN_SUCCESS && read == size;
}
static uintptr_t Pointer(uintptr_t p) { uintptr_t v = 0; return Read(p, &v, 8) ? v : 0; }
static BOOL Initialized(uintptr_t p) { uint16_t v = 0; return p && Read(p + 0x136, &v, 2) && (v & 1); }

static NSString *ManagedString(uintptr_t p) {
    int32_t length = 0;
    unichar chars[2048];
    if (!p || !Read(p + offsetof(ABManagedStringLayout, length), &length, sizeof(length)) ||
        length < 0 || length > 2048) return nil;
    if (!length) return @"";
    if (!Read(p + offsetof(ABManagedStringLayout, characters), chars, (size_t)length * sizeof(*chars))) return nil;
    return [[NSString alloc] initWithCharacters:chars length:(NSUInteger)length];
}

static uintptr_t ExistingSDK(void) {
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    uintptr_t k = Pointer(ABBase + (uintptr_t)p->sdkInterfaceClassSlot);
    return Initialized(k) ? Pointer(Pointer(k + 0xb8) + (uintptr_t)p->sdkInterfaceInstanceFieldOffset) : 0;
}

static uintptr_t ExistingNetworker(void) {
    if (!ABBase) return 0;
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    uintptr_t type = Pointer(ABBase + (uintptr_t)p->networkerTypeSlot);
    if (p->networkerExpectedClass != 0 && Pointer(type) != ABBase + (uintptr_t)p->networkerExpectedClass) return 0;
    uintptr_t k = Pointer(type + 0x20);
    if (!Initialized(k)) return 0;
    k = Pointer(Pointer(k + 0xc0));
    if (!Initialized(k)) return 0;
    uintptr_t obj = Pointer(Pointer(k + 0xb8));
    if (!Pointer(obj) || !Pointer(obj + 0x10) || !Pointer(obj + (uintptr_t)p->networkerOverrideConfigsFieldOffset)) return 0;
    return obj;
}

BOOL ABConfigureRuntimeRoute(uintptr_t base) {
    if (!NSThread.isMainThread || !base) return NO;
    EnsureProfileLoaded();
    ABBase = base;
    routeStatus = @"等待游戏加载原版 iOS 配置";
    return YES;
}

BOOL ABManagedChannelReady(void) {
    if (!NSThread.isMainThread || !ABBase) return NO;
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    uintptr_t sdk = ExistingSDK();
    uintptr_t k = Pointer(ABBase + (uintptr_t)p->sdkExternalToolsClassSlot);
    if (!sdk || !Initialized(k)) return NO;
    uintptr_t staticFields = Pointer(k + 0xb8);
    uintptr_t extInst = Pointer(staticFields + (uintptr_t)p->sdkExternalToolsInstanceFieldOffset);
    if (!extInst || !Pointer(extInst)) return NO;

    // 2.7.91 caches U8SDKInterface.m_sdkMeta (+0xc0) prior to login; 2.8.01+ populates it lazily
    // inside _InternalSDKMeta() -> PublicLoadSDKMeta(). Only report ready for lazy load once
    // SDKExternalTools.s_plugin (+0x18) is registered (or m_isNativePlugin at +0xb8 is explicitly false),
    // ensuring _InternalSDKMeta() cannot throw during cold boot.
    uintptr_t cachedMeta = Pointer(sdk + (uintptr_t)p->sdkInterfaceSDKMetaFieldOffset);
    if (cachedMeta && Pointer(cachedMeta)) return YES;
    uintptr_t extPlugin = Pointer(staticFields + (uintptr_t)p->sdkExternalToolsPluginFieldOffset);
    if (extPlugin && Pointer(extPlugin)) return YES;
    uint8_t nativeFlag[2] = {0, 0};
    return Read(sdk + (uintptr_t)p->sdkInterfaceIsNativePluginFieldOffset, nativeFlag, sizeof(nativeFlag))
        && nativeFlag[0] == 1 && nativeFlag[1] == 0;
}

static ABNetworkConfig GetConfig(uintptr_t object) {
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    return ((ABGetConfigFn)(ABBase + (uintptr_t)p->getNetworkConfigFn))((ABManagedObject *)object, NULL);
}

// Pure memory-read readiness probe (uses vm_read_overwrite only; invokes ZERO IL2CPP functions).
BOOL ABChannelPreconditionsReady(void) {
    if (!NSThread.isMainThread || !ABBase) return NO;
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    if (!p->valid || !ABManagedChannelReady()) return NO;
    if (!ExistingNetworker()) return NO;
    Class<ABNativeU8> nativeClass = NSClassFromString(@"U8SDK");
    id<ABNativeU8> native = [nativeClass respondsToSelector:@selector(sharedInstance)] ? [nativeClass sharedInstance] : nil;
    if (![native respondsToSelector:@selector(sdkParams)] ||
        ![[native sdkParams] isKindOfClass:NSDictionary.class]) {
        return NO;
    }
    return YES;
}

static void Override(uintptr_t object, ABNetworkOverride *value) {
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    ((ABOverrideFn)(ABBase + (uintptr_t)p->overrideNetworkOptionsFn))((ABManagedObject *)object, value, 3, NULL);
}

static uintptr_t NewString(const void *bytes, size_t length) {
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    return ((ABNewStringFn)(ABBase + (uintptr_t)p->createStringFn))(bytes, length, NULL);
}

static BOOL Fail(NSError **error, NSString *message) {
    routeStatus = message;
    if (error) *error = [NSError errorWithDomain:@"ABRuntimeRoute" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
    return NO;
}

BOOL ABApplyGameRoute(BOOL bili, NSError **error) {
    if (error) *error = nil;
    if (!NSThread.isMainThread || !ABBase) return Fail(error, @"路由未就绪：版本检查未完成");
    uintptr_t obj = ExistingNetworker();
    if (!obj) return Fail(error, @"路由未就绪：未找到已初始化的 Networker；请等原版配置加载完成");
    ABNetworkConfig before = GetConfig(obj);
    NSString *host = ManagedString(before.strings[0]);
    if (!ABKnownGameHost(host.UTF8String)) return Fail(error, @"已停止：当前游戏服不属于已验证的官服/B服地址");
    for (unsigned i = 0; i < 12; i++) if (before.strings[i] && !ManagedString(before.strings[i]))
        return Fail(error, @"已停止：网络配置字符串布局不兼容");
    for (unsigned i = 2; i <= 4; i++) if (![ManagedString(before.strings[i]) hasPrefix:@"https://"])
        return Fail(error, @"已停止：鉴权或资源配置尚未就绪");
    if (before.dev) return Fail(error, @"已停止：检测到开发服配置");
    NSString *target = bili ? @"https://ak-gs-b.hypergryph.com" : @"https://ak-gs-gf.hypergryph.com";
    previousHost = host;
    if ([host isEqualToString:target]) { routeApplied = true; routeStatus = @"游戏服地址已匹配所选渠道"; return YES; }
    ABNetworkOverride value = {.enabled = 1, .config = before};
    const char *targetBytes = target.UTF8String;
    value.config.strings[0] = NewString(targetBytes, strlen(targetBytes));
    if (![ManagedString(value.config.strings[0]) isEqualToString:target]) return Fail(error, @"已停止：托管目标地址创建失败");
    Override(obj, &value);
    ABNetworkConfig after = GetConfig(obj);
    BOOL ok = after.dev == before.dev;
    for (unsigned i = 1; i < 12; i++) ok &= after.strings[i] == before.strings[i];
    ok &= [ManagedString(after.strings[0]) isEqualToString:target];
    if (!ok) {
        ABNetworkOverride clear = {0};
        Override(obj, &clear);
        return Fail(error, @"已停止：配置回读不符；已请求移除本次路由覆盖，请重启");
    }
    routeApplied = true;
    routeStatus = @"渠道地址回读通过；其他地址未变";
    return YES;
}

BOOL ABApplyChannel(BOOL bili, BOOL clearAuth, NSError **error) {
    if (error) *error = nil;
    if (!NSThread.isMainThread || !ABBase) return Fail(error, @"请等待登录组件加载完成");
    if (!ABManagedChannelReady()) return Fail(error, @"游戏登录组件尚未就绪，请等到登录页后重试");
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    uintptr_t sdk = ExistingSDK();
    if (!sdk) return Fail(error, @"请等待登录组件初始化完成");
    uintptr_t meta = ((ABGetMetaFn)(ABBase + (uintptr_t)p->internalSDKMetaFn))((ABManagedObject *)sdk, NULL);
    uintptr_t expectedClass = Pointer(ABBase + (uintptr_t)p->sdkMetaClassSlot);
    if (!expectedClass || !meta || Pointer(meta) != expectedClass) return Fail(error, @"渠道参数布局不匹配");

    NSArray *keys = @[@"appID", @"appKey", @"channel", @"worldId", @"extension", @"appCode"];
    NSMutableDictionary *previous = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < keys.count; i++) {
        NSString *s = ManagedString(Pointer(meta + (uintptr_t)p->sdkMetaFieldOffsets[i]));
        if (!s) return Fail(error, @"渠道参数未完整加载");
        previous[keys[i]] = s;
    }

    NSDictionary *profiles = [NSDictionary dictionaryWithContentsOfFile:
        [NSBundle.mainBundle pathForResource:@"ABChannelProfiles" ofType:@"plist"]];
    NSDictionary *selected = profiles[bili ? @"bilibili" : @"official"];
    if (![selected isKindOfClass:NSDictionary.class] || ![selected[@"AppKey"] isKindOfClass:NSString.class] ||
        [selected[@"Channel"] intValue] != (bili ? 2 : 1) || [selected[@"World"] intValue] != (bili ? 2 : 1)) {
        return Fail(error, @"所选渠道配置缺失");
    }

    NSMutableDictionary *data = [previous mutableCopy];
    data[@"appKey"] = selected[@"AppKey"];
    data[@"channel"] = [selected[@"Channel"] stringValue];
    data[@"worldId"] = [selected[@"World"] stringValue];
    NSData *json = [NSJSONSerialization dataWithJSONObject:data options:0 error:nil];
    if (!json || json.length > 0x2000) return Fail(error, @"渠道参数无法序列化");
    uintptr_t managed = NewString(json.bytes, json.length);
    if (!managed) return Fail(error, @"渠道参数创建失败");
    if (!ABApplyGameRoute(bili, error)) return NO;

    id<ABNativeU8> native = [(Class<ABNativeU8>)NSClassFromString(@"U8SDK") sharedInstance];
    NSDictionary *old = [native sdkParams];
    if (![old isKindOfClass:NSDictionary.class]) return Fail(error, @"原生渠道配置不可用");
    NSMutableDictionary *updated = [old mutableCopy];
    for (NSString *k in @[@"Channel", @"World", @"AppKey"]) updated[k] = selected[k];
    if (![updated isEqualToDictionary:old]) [native setSdkParams:updated];
    if ([native respondsToSelector:@selector(onechannelGlobal)] &&
        [native respondsToSelector:@selector(setOnechannelGlobal:)]) {
        NSDictionary *oldOC = [native onechannelGlobal];
        if ([oldOC isKindOfClass:NSDictionary.class]) {
            NSMutableDictionary *updatedOC = [oldOC mutableCopy];
            updatedOC[@"appKey"] = selected[@"AppKey"];
            updatedOC[@"channel"] = [oldOC[@"channel"] isKindOfClass:NSNumber.class]
                ? selected[@"Channel"] : [selected[@"Channel"] stringValue];
            updatedOC[@"worldId"] = [oldOC[@"worldId"] isKindOfClass:NSNumber.class]
                ? selected[@"World"] : [selected[@"World"] stringValue];
            if (![updatedOC isEqualToDictionary:oldOC]) {
                [native setOnechannelGlobal:updatedOC];
            }
        }
    }

    if (![data isEqualToDictionary:previous]) {
        ((ABSetMetaFn)(ABBase + (uintptr_t)p->sdkMetaCtorFn))((ABManagedObject *)meta, managed, NULL);
    }
    for (NSUInteger i = 0; i < keys.count; i++) {
        uintptr_t field = meta + (uintptr_t)p->sdkMetaFieldOffsets[i];
        if (![ManagedString(Pointer(field)) isEqualToString:data[keys[i]]]) {
            return Fail(error, @"渠道参数回读失败，已停止登录");
        }
    }
    if (clearAuth) {
        ((ABClearStatusFn)(ABBase + (uintptr_t)p->clearAuthStatusFn))((ABManagedObject *)sdk, NULL);
        ((ABClearStatusFn)(ABBase + (uintptr_t)p->clearLoginStatusFn))((ABManagedObject *)sdk, NULL);
    }
    return YES;
}

BOOL ABApplyRuntimeRoute(NSError **error) {
    return ABApplyChannel(YES, NO, error);
}

NSString *ABRuntimeScene(void) {
    if (!NSThread.isMainThread || !ABBase) return @"";
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    uintptr_t k = Pointer(ABBase + (uintptr_t)p->gameFlowClassSlot);
    int32_t state = 0;
    if (!Initialized(k) || !Read(k + 0xe0, &state, 4) || !state) return @"";
    uintptr_t s = ((ABGetSceneFn)(ABBase + (uintptr_t)p->getCurrentSceneFn))(NULL);
    NSString *scene = ManagedString(s);
    return scene.length <= 80 ? (scene.lowercaseString ?: @"") : @"";
}

NSString *ABRuntimeRouteStatus(void) {
    if (!NSThread.isMainThread) return @"请在主线程查看路由状态";
    NSString *current = @"尚未切换";
    if (routeApplied) {
        uintptr_t object = ExistingNetworker();
        NSString *host = object ? ManagedString(GetConfig(object).strings[0]) : nil;
        current = object ? (ABKnownGameHost(host.UTF8String) ? host : @"未知地址（未显示原值）") : @"运行时对象不可读";
    }
    return [NSString stringWithFormat:@"%@\n切换前：%@\n当前游戏服：%@",
            routeStatus ?: @"尚未准备路由", previousHost ?: @"尚未读取", current];
}

static BOOL ABIsUnityIL2CPPReady(void) {
    if (!NSThread.isMainThread || !ABBase || !ABCurrent || !ABCurrent.hooksEnabled) return NO;
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    if (!p->valid || !p->gameFlowClassSlot) return NO;
    uintptr_t k = Pointer(ABBase + (uintptr_t)p->gameFlowClassSlot);
    int32_t state = 0;
    return Initialized(k) && Read(k + 0xe0, &state, 4) && state != 0;
}

BOOL ABHasUnityTargetFPSHook(void) {
    EnsureProfileLoaded();
    return ABBase != 0 && runtimeProfile.valid &&
           runtimeProfile.setTargetFrameRateFn != 0 &&
           (runtimeProfile.setTargetFrameRateFn & 3ULL) == 0;
}

BOOL ABHasUnityAudioMuteHook(void) {
    EnsureProfileLoaded();
    if (ABBase == 0 || !runtimeProfile.valid) return NO;
    BOOL hasVol = (runtimeProfile.setAudioVolumeFn != 0 && (runtimeProfile.setAudioVolumeFn & 3ULL) == 0);
    BOOL hasPause = (runtimeProfile.setAudioPauseFn != 0 && (runtimeProfile.setAudioPauseFn & 3ULL) == 0);
    return hasVol || hasPause;
}

BOOL ABApplyUnityTargetFPS(int32_t fps) {
    if (!ABHasUnityTargetFPSHook()) return NO;
    if (!ABIsUnityIL2CPPReady()) return NO;
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    if (fps > 0 && p->setVSyncCountFn != 0 && (p->setVSyncCountFn & 3ULL) == 0) {
        ((ABSetVSyncCountFn)(ABBase + (uintptr_t)p->setVSyncCountFn))(0, NULL);
    }
    ((ABSetTargetFrameRateFn)(ABBase + (uintptr_t)p->setTargetFrameRateFn))(fps, NULL);
    return YES;
}

BOOL ABApplyUnityAudioMuted(BOOL muted) {
    if (!ABHasUnityAudioMuteHook()) return NO;
    if (!ABIsUnityIL2CPPReady()) return NO;
    const ABRuntimeOffsetProfile *p = ABActiveRuntimeProfile();
    BOOL applied = NO;
    if (p->setAudioVolumeFn != 0 && (p->setAudioVolumeFn & 3ULL) == 0) {
        ((ABSetAudioVolumeFn)(ABBase + (uintptr_t)p->setAudioVolumeFn))(muted ? 0.0f : 1.0f, NULL);
        applied = YES;
    }
    if (p->setAudioPauseFn != 0 && (p->setAudioPauseFn & 3ULL) == 0) {
        ((ABSetAudioPauseFn)(ABBase + (uintptr_t)p->setAudioPauseFn))(muted ? 1 : 0, NULL);
        applied = YES;
    }
    return applied;
}
