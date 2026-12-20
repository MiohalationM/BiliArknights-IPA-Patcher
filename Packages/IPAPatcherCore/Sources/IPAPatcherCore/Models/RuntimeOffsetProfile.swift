import Foundation

/// Unity IL2CPP runtime RVAs required (14 core) plus optional QoL hooks (2 optional) consumed by `ABRuntime.m`.
public struct IL2CPPOffsetSet: Sendable, Hashable, Codable {
    public let sdkInterfaceClassSlot: UInt64
    public let sdkExternalToolsClassSlot: UInt64
    public let sdkMetaClassSlot: UInt64
    public let networkerTypeSlot: UInt64
    public let networkerExpectedClass: UInt64
    public let gameFlowClassSlot: UInt64

    public let getNetworkConfigFn: UInt64
    public let overrideNetworkOptionsFn: UInt64
    public let createStringFn: UInt64
    public let internalSDKMetaFn: UInt64
    public let sdkMetaCtorFn: UInt64
    public let clearAuthStatusFn: UInt64
    public let clearLoginStatusFn: UInt64
    public let getCurrentSceneFn: UInt64

    /// Optional Unity QoL hook: `UnityEngine.Application::set_targetFrameRate(int32)` (0 if unavailable).
    public let setTargetFrameRateFn: UInt64
    /// Optional Unity QoL hook: `UnityEngine.QualitySettings::set_vSyncCount(int32)` (0 if unavailable).
    public let setVSyncCountFn: UInt64
    /// Optional Unity QoL hook: `UnityEngine.AudioListener::set_volume(float)` (0 if unavailable).
    public let setAudioVolumeFn: UInt64
    /// Optional Unity QoL hook: `UnityEngine.AudioListener::set_pause(bool)` (0 if unavailable).
    public let setAudioPauseFn: UInt64

    /// Verified Arknights 2.7.91 / build 76 ground truth offsets.
    public static let builtIn2791 = IL2CPPOffsetSet(
        sdkInterfaceClassSlot: 0x0b9a_5e38,
        sdkExternalToolsClassSlot: 0x0b99_d618,
        sdkMetaClassSlot: 0x0b99_d6c0,
        networkerTypeSlot: 0x0ba1_cc48,
        networkerExpectedClass: 0x0604_9b80,
        gameFlowClassSlot: 0x0b98_f408,
        getNetworkConfigFn: 0x077a_d3ac,
        overrideNetworkOptionsFn: 0x077a_d968,
        createStringFn: 0x07dc_af48,
        internalSDKMetaFn: 0x06c5_aff4,
        sdkMetaCtorFn: 0x06c6_2a84,
        clearAuthStatusFn: 0x06c5_c478,
        clearLoginStatusFn: 0x06c5_c53c,
        getCurrentSceneFn: 0x0181_78d4
    )

    public init(
        sdkInterfaceClassSlot: UInt64,
        sdkExternalToolsClassSlot: UInt64,
        sdkMetaClassSlot: UInt64,
        networkerTypeSlot: UInt64,
        networkerExpectedClass: UInt64,
        gameFlowClassSlot: UInt64,
        getNetworkConfigFn: UInt64,
        overrideNetworkOptionsFn: UInt64,
        createStringFn: UInt64,
        internalSDKMetaFn: UInt64,
        sdkMetaCtorFn: UInt64,
        clearAuthStatusFn: UInt64,
        clearLoginStatusFn: UInt64,
        getCurrentSceneFn: UInt64,
        setTargetFrameRateFn: UInt64 = 0,
        setVSyncCountFn: UInt64 = 0,
        setAudioVolumeFn: UInt64 = 0,
        setAudioPauseFn: UInt64 = 0
    ) {
        self.sdkInterfaceClassSlot = sdkInterfaceClassSlot
        self.sdkExternalToolsClassSlot = sdkExternalToolsClassSlot
        self.sdkMetaClassSlot = sdkMetaClassSlot
        self.networkerTypeSlot = networkerTypeSlot
        self.networkerExpectedClass = networkerExpectedClass
        self.gameFlowClassSlot = gameFlowClassSlot
        self.getNetworkConfigFn = getNetworkConfigFn
        self.overrideNetworkOptionsFn = overrideNetworkOptionsFn
        self.createStringFn = createStringFn
        self.internalSDKMetaFn = internalSDKMetaFn
        self.sdkMetaCtorFn = sdkMetaCtorFn
        self.clearAuthStatusFn = clearAuthStatusFn
        self.clearLoginStatusFn = clearLoginStatusFn
        self.getCurrentSceneFn = getCurrentSceneFn
        self.setTargetFrameRateFn = setTargetFrameRateFn
        self.setVSyncCountFn = setVSyncCountFn
        self.setAudioVolumeFn = setAudioVolumeFn
        self.setAudioPauseFn = setAudioPauseFn
    }

    public func strippingOptionalQoLOffsets() -> IL2CPPOffsetSet {
        IL2CPPOffsetSet(
            sdkInterfaceClassSlot: sdkInterfaceClassSlot,
            sdkExternalToolsClassSlot: sdkExternalToolsClassSlot,
            sdkMetaClassSlot: sdkMetaClassSlot,
            networkerTypeSlot: networkerTypeSlot,
            networkerExpectedClass: networkerExpectedClass,
            gameFlowClassSlot: gameFlowClassSlot,
            getNetworkConfigFn: getNetworkConfigFn,
            overrideNetworkOptionsFn: overrideNetworkOptionsFn,
            createStringFn: createStringFn,
            internalSDKMetaFn: internalSDKMetaFn,
            sdkMetaCtorFn: sdkMetaCtorFn,
            clearAuthStatusFn: clearAuthStatusFn,
            clearLoginStatusFn: clearLoginStatusFn,
            getCurrentSceneFn: getCurrentSceneFn,
            setTargetFrameRateFn: 0,
            setVSyncCountFn: 0,
            setAudioVolumeFn: 0,
            setAudioPauseFn: 0
        )
    }

    enum CodingKeys: String, CodingKey {
        case sdkInterfaceClassSlot
        case sdkExternalToolsClassSlot
        case sdkMetaClassSlot
        case networkerTypeSlot
        case networkerExpectedClass
        case gameFlowClassSlot
        case getNetworkConfigFn
        case overrideNetworkOptionsFn
        case createStringFn
        case internalSDKMetaFn
        case sdkMetaCtorFn
        case clearAuthStatusFn
        case clearLoginStatusFn
        case getCurrentSceneFn
        case setTargetFrameRateFn
        case setVSyncCountFn
        case setAudioVolumeFn
        case setAudioPauseFn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sdkInterfaceClassSlot = try Self.decodeFlexUInt64(c, key: .sdkInterfaceClassSlot)
        self.sdkExternalToolsClassSlot = try Self.decodeFlexUInt64(c, key: .sdkExternalToolsClassSlot)
        self.sdkMetaClassSlot = try Self.decodeFlexUInt64(c, key: .sdkMetaClassSlot)
        self.networkerTypeSlot = try Self.decodeFlexUInt64(c, key: .networkerTypeSlot)
        self.networkerExpectedClass = try Self.decodeFlexUInt64Optional(c, key: .networkerExpectedClass) ?? 0
        self.gameFlowClassSlot = try Self.decodeFlexUInt64(c, key: .gameFlowClassSlot)
        self.getNetworkConfigFn = try Self.decodeFlexUInt64(c, key: .getNetworkConfigFn)
        self.overrideNetworkOptionsFn = try Self.decodeFlexUInt64(c, key: .overrideNetworkOptionsFn)
        self.createStringFn = try Self.decodeFlexUInt64(c, key: .createStringFn)
        self.internalSDKMetaFn = try Self.decodeFlexUInt64(c, key: .internalSDKMetaFn)
        self.sdkMetaCtorFn = try Self.decodeFlexUInt64(c, key: .sdkMetaCtorFn)
        self.clearAuthStatusFn = try Self.decodeFlexUInt64(c, key: .clearAuthStatusFn)
        self.clearLoginStatusFn = try Self.decodeFlexUInt64(c, key: .clearLoginStatusFn)
        self.getCurrentSceneFn = try Self.decodeFlexUInt64(c, key: .getCurrentSceneFn)
        self.setTargetFrameRateFn = try Self.decodeFlexUInt64Optional(c, key: .setTargetFrameRateFn) ?? 0
        self.setVSyncCountFn = try Self.decodeFlexUInt64Optional(c, key: .setVSyncCountFn) ?? 0
        self.setAudioVolumeFn = try Self.decodeFlexUInt64Optional(c, key: .setAudioVolumeFn) ?? 0
        self.setAudioPauseFn = try Self.decodeFlexUInt64Optional(c, key: .setAudioPauseFn) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.hexString(sdkInterfaceClassSlot), forKey: .sdkInterfaceClassSlot)
        try c.encode(Self.hexString(sdkExternalToolsClassSlot), forKey: .sdkExternalToolsClassSlot)
        try c.encode(Self.hexString(sdkMetaClassSlot), forKey: .sdkMetaClassSlot)
        try c.encode(Self.hexString(networkerTypeSlot), forKey: .networkerTypeSlot)
        try c.encode(Self.hexString(networkerExpectedClass), forKey: .networkerExpectedClass)
        try c.encode(Self.hexString(gameFlowClassSlot), forKey: .gameFlowClassSlot)
        try c.encode(Self.hexString(getNetworkConfigFn), forKey: .getNetworkConfigFn)
        try c.encode(Self.hexString(overrideNetworkOptionsFn), forKey: .overrideNetworkOptionsFn)
        try c.encode(Self.hexString(createStringFn), forKey: .createStringFn)
        try c.encode(Self.hexString(internalSDKMetaFn), forKey: .internalSDKMetaFn)
        try c.encode(Self.hexString(sdkMetaCtorFn), forKey: .sdkMetaCtorFn)
        try c.encode(Self.hexString(clearAuthStatusFn), forKey: .clearAuthStatusFn)
        try c.encode(Self.hexString(clearLoginStatusFn), forKey: .clearLoginStatusFn)
        try c.encode(Self.hexString(getCurrentSceneFn), forKey: .getCurrentSceneFn)
        if setTargetFrameRateFn != 0 {
            try c.encode(Self.hexString(setTargetFrameRateFn), forKey: .setTargetFrameRateFn)
        }
        if setVSyncCountFn != 0 {
            try c.encode(Self.hexString(setVSyncCountFn), forKey: .setVSyncCountFn)
        }
        if setAudioVolumeFn != 0 {
            try c.encode(Self.hexString(setAudioVolumeFn), forKey: .setAudioVolumeFn)
        }
        if setAudioPauseFn != 0 {
            try c.encode(Self.hexString(setAudioPauseFn), forKey: .setAudioPauseFn)
        }
    }

    /// All named offset entries (14 core + 2 optional QoL hooks) for diagnostics and UI comparison.
    public var namedEntries: [(key: String, label: String, value: UInt64, optional: Bool)] {
        [
            ("sdkInterfaceClassSlot", "U8SDKInterface TypeInfo 槽位", sdkInterfaceClassSlot, false),
            ("sdkExternalToolsClassSlot", "SDKExternalTools TypeInfo 槽位", sdkExternalToolsClassSlot, false),
            ("sdkMetaClassSlot", "SDKMeta TypeInfo 槽位", sdkMetaClassSlot, false),
            ("networkerTypeSlot", "Networker 单例 MethodInfo 槽位", networkerTypeSlot, false),
            ("networkerExpectedClass", "Networker 单例方法指针校验", networkerExpectedClass, true),
            ("gameFlowClassSlot", "GameFlowController TypeInfo 槽位", gameFlowClassSlot, false),
            ("getNetworkConfigFn", "Networker.get_networkConfig", getNetworkConfigFn, false),
            ("overrideNetworkOptionsFn", "Networker.OverrideNetworkOptions", overrideNetworkOptionsFn, false),
            ("createStringFn", "String.CreateStringForSByteConstructor", createStringFn, false),
            ("internalSDKMetaFn", "U8SDKInterface._InternalSDKMeta", internalSDKMetaFn, false),
            ("sdkMetaCtorFn", "SDKMeta..ctor(string)", sdkMetaCtorFn, false),
            ("clearAuthStatusFn", "U8SDKInterface.ClearAuthStatus", clearAuthStatusFn, false),
            ("clearLoginStatusFn", "U8SDKInterface.ClearLoginStatus", clearLoginStatusFn, false),
            ("getCurrentSceneFn", "GameFlowController.get_currentScene", getCurrentSceneFn, false),
            ("setTargetFrameRateFn", "Application.set_targetFrameRate（可选）", setTargetFrameRateFn, true),
            ("setVSyncCountFn", "QualitySettings.set_vSyncCount（可选）", setVSyncCountFn, true),
            ("setAudioVolumeFn", "AudioListener.set_volume（可选）", setAudioVolumeFn, true),
            ("setAudioPauseFn", "AudioListener.set_pause（可选）", setAudioPauseFn, true),
        ]
    }

    public func validateRequiredNonZero() throws {
        for entry in namedEntries where !entry.optional {
            if entry.value == 0 {
                throw PatchError.invalidCustomProfile("缺少必需的 IL2CPP 偏移字段或值为 0：\(entry.key)")
            }
        }
    }

    public func toPlistDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "sdkInterfaceClassSlot": Self.hexString(sdkInterfaceClassSlot),
            "sdkExternalToolsClassSlot": Self.hexString(sdkExternalToolsClassSlot),
            "sdkMetaClassSlot": Self.hexString(sdkMetaClassSlot),
            "networkerTypeSlot": Self.hexString(networkerTypeSlot),
            "networkerExpectedClass": Self.hexString(networkerExpectedClass),
            "gameFlowClassSlot": Self.hexString(gameFlowClassSlot),
            "getNetworkConfigFn": Self.hexString(getNetworkConfigFn),
            "overrideNetworkOptionsFn": Self.hexString(overrideNetworkOptionsFn),
            "createStringFn": Self.hexString(createStringFn),
            "internalSDKMetaFn": Self.hexString(internalSDKMetaFn),
            "sdkMetaCtorFn": Self.hexString(sdkMetaCtorFn),
            "clearAuthStatusFn": Self.hexString(clearAuthStatusFn),
            "clearLoginStatusFn": Self.hexString(clearLoginStatusFn),
            "getCurrentSceneFn": Self.hexString(getCurrentSceneFn),
        ]
        if setTargetFrameRateFn != 0 {
            dict["setTargetFrameRateFn"] = Self.hexString(setTargetFrameRateFn)
        }
        if setVSyncCountFn != 0 {
            dict["setVSyncCountFn"] = Self.hexString(setVSyncCountFn)
        }
        if setAudioVolumeFn != 0 {
            dict["setAudioVolumeFn"] = Self.hexString(setAudioVolumeFn)
        }
        if setAudioPauseFn != 0 {
            dict["setAudioPauseFn"] = Self.hexString(setAudioPauseFn)
        }
        return dict
    }

    public static func hexString(_ value: UInt64) -> String {
        "0x" + String(value, radix: 16)
    }

    public static func parseFlexibleUInt64(_ raw: Any?) -> UInt64? {
        if let n = raw as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            if CFNumberIsFloatType(n as CFNumber) { return nil }
            if n.compare(NSNumber(value: 0)) == .orderedAscending { return nil }
            return n.uint64Value
        }
        if let s = raw as? String {
            return parseHexOrDecimal(s)
        }
        return nil
    }

    public static func parseHexOrDecimal(_ raw: String) -> UInt64? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
            return UInt64(trimmed.dropFirst(2), radix: 16)
        }
        return UInt64(trimmed, radix: 10)
    }

    private static func decodeFlexUInt64(
        _ container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) throws -> UInt64 {
        if let intVal = try? container.decode(UInt64.self, forKey: key) {
            return intVal
        }
        if let strVal = try? container.decode(String.self, forKey: key),
           let parsed = parseHexOrDecimal(strVal) {
            return parsed
        }
        throw DecodingError.dataCorruptedError(
            forKey: key,
            in: container,
            debugDescription: "期望整数或 0x 十六进制偏移字符串"
        )
    }

    private static func decodeFlexUInt64Optional(
        _ container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) throws -> UInt64? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        return try decodeFlexUInt64(container, key: key)
    }
}

/// Dynamic C# member field byte offsets resolved from IL2CPP metadata & `fieldOffsets` table.
public struct IL2CPPFieldOffsetSet: Sendable, Hashable, Codable {
    public let sdkInterfaceInstance: UInt32
    public let sdkInterfaceIsNativePlugin: UInt32
    public let sdkInterfaceSDKMeta: UInt32
    public let sdkExternalToolsInstance: UInt32
    public let sdkExternalToolsPlugin: UInt32
    public let networkerOverrideConfigs: UInt32
    public let sdkMetaAppID: UInt32
    public let sdkMetaAppKey: UInt32
    public let sdkMetaChannel: UInt32
    public let sdkMetaWorldId: UInt32
    public let sdkMetaExtension: UInt32
    public let sdkMetaAppCode: UInt32

    public static let builtIn2791 = IL2CPPFieldOffsetSet(
        sdkInterfaceInstance: 0x00,
        sdkInterfaceIsNativePlugin: 0xb8,
        sdkInterfaceSDKMeta: 0xc0,
        sdkExternalToolsInstance: 0x10,
        sdkExternalToolsPlugin: 0x18,
        networkerOverrideConfigs: 0x48,
        sdkMetaAppID: 0x10,
        sdkMetaAppKey: 0x18,
        sdkMetaChannel: 0x20,
        sdkMetaWorldId: 0x28,
        sdkMetaExtension: 0x30,
        sdkMetaAppCode: 0x38
    )

    public init(
        sdkInterfaceInstance: UInt32 = builtIn2791.sdkInterfaceInstance,
        sdkInterfaceIsNativePlugin: UInt32 = builtIn2791.sdkInterfaceIsNativePlugin,
        sdkInterfaceSDKMeta: UInt32 = builtIn2791.sdkInterfaceSDKMeta,
        sdkExternalToolsInstance: UInt32 = builtIn2791.sdkExternalToolsInstance,
        sdkExternalToolsPlugin: UInt32 = builtIn2791.sdkExternalToolsPlugin,
        networkerOverrideConfigs: UInt32 = builtIn2791.networkerOverrideConfigs,
        sdkMetaAppID: UInt32 = builtIn2791.sdkMetaAppID,
        sdkMetaAppKey: UInt32 = builtIn2791.sdkMetaAppKey,
        sdkMetaChannel: UInt32 = builtIn2791.sdkMetaChannel,
        sdkMetaWorldId: UInt32 = builtIn2791.sdkMetaWorldId,
        sdkMetaExtension: UInt32 = builtIn2791.sdkMetaExtension,
        sdkMetaAppCode: UInt32 = builtIn2791.sdkMetaAppCode
    ) {
        self.sdkInterfaceInstance = sdkInterfaceInstance
        self.sdkInterfaceIsNativePlugin = sdkInterfaceIsNativePlugin
        self.sdkInterfaceSDKMeta = sdkInterfaceSDKMeta
        self.sdkExternalToolsInstance = sdkExternalToolsInstance
        self.sdkExternalToolsPlugin = sdkExternalToolsPlugin
        self.networkerOverrideConfigs = networkerOverrideConfigs
        self.sdkMetaAppID = sdkMetaAppID
        self.sdkMetaAppKey = sdkMetaAppKey
        self.sdkMetaChannel = sdkMetaChannel
        self.sdkMetaWorldId = sdkMetaWorldId
        self.sdkMetaExtension = sdkMetaExtension
        self.sdkMetaAppCode = sdkMetaAppCode
    }

    enum CodingKeys: String, CodingKey {
        case sdkInterfaceInstance
        case sdkInterfaceIsNativePlugin
        case sdkInterfaceSDKMeta
        case sdkExternalToolsInstance
        case sdkExternalToolsPlugin
        case networkerOverrideConfigs
        case sdkMetaAppID
        case sdkMetaAppKey
        case sdkMetaChannel
        case sdkMetaWorldId
        case sdkMetaExtension
        case sdkMetaAppCode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sdkInterfaceInstance = try Self.decodeOptionalFlexUInt32(c, key: .sdkInterfaceInstance) ?? Self.builtIn2791.sdkInterfaceInstance
        self.sdkInterfaceIsNativePlugin = try Self.decodeOptionalFlexUInt32(c, key: .sdkInterfaceIsNativePlugin) ?? Self.builtIn2791.sdkInterfaceIsNativePlugin
        self.sdkInterfaceSDKMeta = try Self.decodeOptionalFlexUInt32(c, key: .sdkInterfaceSDKMeta) ?? Self.builtIn2791.sdkInterfaceSDKMeta
        self.sdkExternalToolsInstance = try Self.decodeOptionalFlexUInt32(c, key: .sdkExternalToolsInstance) ?? Self.builtIn2791.sdkExternalToolsInstance
        self.sdkExternalToolsPlugin = try Self.decodeOptionalFlexUInt32(c, key: .sdkExternalToolsPlugin) ?? Self.builtIn2791.sdkExternalToolsPlugin
        self.networkerOverrideConfigs = try Self.decodeOptionalFlexUInt32(c, key: .networkerOverrideConfigs) ?? Self.builtIn2791.networkerOverrideConfigs
        self.sdkMetaAppID = try Self.decodeOptionalFlexUInt32(c, key: .sdkMetaAppID) ?? Self.builtIn2791.sdkMetaAppID
        self.sdkMetaAppKey = try Self.decodeOptionalFlexUInt32(c, key: .sdkMetaAppKey) ?? Self.builtIn2791.sdkMetaAppKey
        self.sdkMetaChannel = try Self.decodeOptionalFlexUInt32(c, key: .sdkMetaChannel) ?? Self.builtIn2791.sdkMetaChannel
        self.sdkMetaWorldId = try Self.decodeOptionalFlexUInt32(c, key: .sdkMetaWorldId) ?? Self.builtIn2791.sdkMetaWorldId
        self.sdkMetaExtension = try Self.decodeOptionalFlexUInt32(c, key: .sdkMetaExtension) ?? Self.builtIn2791.sdkMetaExtension
        self.sdkMetaAppCode = try Self.decodeOptionalFlexUInt32(c, key: .sdkMetaAppCode) ?? Self.builtIn2791.sdkMetaAppCode
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkInterfaceInstance)), forKey: .sdkInterfaceInstance)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkInterfaceIsNativePlugin)), forKey: .sdkInterfaceIsNativePlugin)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkInterfaceSDKMeta)), forKey: .sdkInterfaceSDKMeta)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkExternalToolsInstance)), forKey: .sdkExternalToolsInstance)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkExternalToolsPlugin)), forKey: .sdkExternalToolsPlugin)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(networkerOverrideConfigs)), forKey: .networkerOverrideConfigs)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkMetaAppID)), forKey: .sdkMetaAppID)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkMetaAppKey)), forKey: .sdkMetaAppKey)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkMetaChannel)), forKey: .sdkMetaChannel)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkMetaWorldId)), forKey: .sdkMetaWorldId)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkMetaExtension)), forKey: .sdkMetaExtension)
        try c.encode(IL2CPPOffsetSet.hexString(UInt64(sdkMetaAppCode)), forKey: .sdkMetaAppCode)
    }

    public func toPlistDictionary() -> [String: Any] {
        [
            "sdkInterfaceInstance": IL2CPPOffsetSet.hexString(UInt64(sdkInterfaceInstance)),
            "sdkInterfaceIsNativePlugin": IL2CPPOffsetSet.hexString(UInt64(sdkInterfaceIsNativePlugin)),
            "sdkInterfaceSDKMeta": IL2CPPOffsetSet.hexString(UInt64(sdkInterfaceSDKMeta)),
            "sdkExternalToolsInstance": IL2CPPOffsetSet.hexString(UInt64(sdkExternalToolsInstance)),
            "sdkExternalToolsPlugin": IL2CPPOffsetSet.hexString(UInt64(sdkExternalToolsPlugin)),
            "networkerOverrideConfigs": IL2CPPOffsetSet.hexString(UInt64(networkerOverrideConfigs)),
            "sdkMetaAppID": IL2CPPOffsetSet.hexString(UInt64(sdkMetaAppID)),
            "sdkMetaAppKey": IL2CPPOffsetSet.hexString(UInt64(sdkMetaAppKey)),
            "sdkMetaChannel": IL2CPPOffsetSet.hexString(UInt64(sdkMetaChannel)),
            "sdkMetaWorldId": IL2CPPOffsetSet.hexString(UInt64(sdkMetaWorldId)),
            "sdkMetaExtension": IL2CPPOffsetSet.hexString(UInt64(sdkMetaExtension)),
            "sdkMetaAppCode": IL2CPPOffsetSet.hexString(UInt64(sdkMetaAppCode)),
        ]
    }

    public func validate() throws {
        let checks: [(key: String, value: UInt32, minVal: UInt32, align8: Bool)] = [
            ("sdkInterfaceInstance", sdkInterfaceInstance, 0, true),
            ("sdkInterfaceIsNativePlugin", sdkInterfaceIsNativePlugin, 0x10, false),
            ("sdkInterfaceSDKMeta", sdkInterfaceSDKMeta, 0x10, true),
            ("sdkExternalToolsInstance", sdkExternalToolsInstance, 0, true),
            ("sdkExternalToolsPlugin", sdkExternalToolsPlugin, 0, true),
            ("networkerOverrideConfigs", networkerOverrideConfigs, 0x10, true),
            ("sdkMetaAppID", sdkMetaAppID, 0x10, true),
            ("sdkMetaAppKey", sdkMetaAppKey, 0x10, true),
            ("sdkMetaChannel", sdkMetaChannel, 0x10, true),
            ("sdkMetaWorldId", sdkMetaWorldId, 0x10, true),
            ("sdkMetaExtension", sdkMetaExtension, 0x10, true),
            ("sdkMetaAppCode", sdkMetaAppCode, 0x10, true),
        ]
        for check in checks {
            guard check.value >= check.minVal && check.value <= 0x1000 else {
                throw PatchError.invalidCustomProfile("字段偏移 \(check.key) 超出有效范围：0x\(String(check.value, radix: 16))")
            }
            if check.align8 && (check.value & 7) != 0 {
                throw PatchError.invalidCustomProfile("指针字段偏移 \(check.key) 未按 8 字节对齐：0x\(String(check.value, radix: 16))")
            }
        }
        let sdkMetaOffsets = [
            sdkMetaAppID, sdkMetaAppKey, sdkMetaChannel,
            sdkMetaWorldId, sdkMetaExtension, sdkMetaAppCode
        ]
        guard Set(sdkMetaOffsets).count == 6 else {
            throw PatchError.invalidCustomProfile("SDKMeta 的 6 个字段偏移存在重复")
        }
    }

    static func decodeFromPlistDictionary(_ dict: [String: Any]) throws -> IL2CPPFieldOffsetSet {
        func opt(_ key: String, fallback: UInt32) throws -> UInt32 {
            guard let raw = dict[key] else { return fallback }
            guard let u64 = IL2CPPOffsetSet.parseFlexibleUInt64(raw),
                  let u32 = UInt32(exactly: u64) else {
                throw PatchError.invalidCustomProfile("fieldOffsets 字段 \(key) 格式无效")
            }
            return u32
        }
        return IL2CPPFieldOffsetSet(
            sdkInterfaceInstance: try opt("sdkInterfaceInstance", fallback: builtIn2791.sdkInterfaceInstance),
            sdkInterfaceIsNativePlugin: try opt("sdkInterfaceIsNativePlugin", fallback: builtIn2791.sdkInterfaceIsNativePlugin),
            sdkInterfaceSDKMeta: try opt("sdkInterfaceSDKMeta", fallback: builtIn2791.sdkInterfaceSDKMeta),
            sdkExternalToolsInstance: try opt("sdkExternalToolsInstance", fallback: builtIn2791.sdkExternalToolsInstance),
            sdkExternalToolsPlugin: try opt("sdkExternalToolsPlugin", fallback: builtIn2791.sdkExternalToolsPlugin),
            networkerOverrideConfigs: try opt("networkerOverrideConfigs", fallback: builtIn2791.networkerOverrideConfigs),
            sdkMetaAppID: try opt("sdkMetaAppID", fallback: builtIn2791.sdkMetaAppID),
            sdkMetaAppKey: try opt("sdkMetaAppKey", fallback: builtIn2791.sdkMetaAppKey),
            sdkMetaChannel: try opt("sdkMetaChannel", fallback: builtIn2791.sdkMetaChannel),
            sdkMetaWorldId: try opt("sdkMetaWorldId", fallback: builtIn2791.sdkMetaWorldId),
            sdkMetaExtension: try opt("sdkMetaExtension", fallback: builtIn2791.sdkMetaExtension),
            sdkMetaAppCode: try opt("sdkMetaAppCode", fallback: builtIn2791.sdkMetaAppCode)
        )
    }

    private static func decodeOptionalFlexUInt32(
        _ container: KeyedDecodingContainer<CodingKeys>,
        key: CodingKeys
    ) throws -> UInt32? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        if let intVal = try? container.decode(UInt32.self, forKey: key) {
            return intVal
        }
        if let strVal = try? container.decode(String.self, forKey: key),
           let parsed = IL2CPPOffsetSet.parseHexOrDecimal(strVal),
           let exact = UInt32(exactly: parsed) {
            return exact
        }
        throw DecodingError.dataCorruptedError(
            forKey: key,
            in: container,
            debugDescription: "期望非负整数或 0x 十六进制字段偏移字符串"
        )
    }
}

/// A portable, version-specific IL2CPP runtime offset profile that can be either:
/// - manually imported by the user (`.json` or `.plist`) to adapt future game updates without rebuilding the App, or
/// - automatically synthesized on-device by `IL2CPPAutoResolver`.
public struct RuntimeOffsetProfile: Sendable, Hashable, Codable, Identifiable {
    public let schema: Int
    public let id: String
    public let name: String
    public let revision: String
    public let bundleID: String
    public let version: String
    public let build: String
    public let unityUUID: String
    public let unityTextSize: UInt64?
    public let unityTextSHA256: String?
    public let il2cppOffsets: IL2CPPOffsetSet
    public let fieldOffsets: IL2CPPFieldOffsetSet?
    public let notes: String?
    public let importedAt: Date?

    public init(
        schema: Int = 1,
        id: String? = nil,
        name: String,
        revision: String,
        bundleID: String = "com.hypergryph.arknights",
        version: String,
        build: String,
        unityUUID: String,
        unityTextSize: UInt64? = nil,
        unityTextSHA256: String? = nil,
        il2cppOffsets: IL2CPPOffsetSet,
        fieldOffsets: IL2CPPFieldOffsetSet? = nil,
        notes: String? = nil,
        importedAt: Date? = nil
    ) {
        let normalizedUUID = unityUUID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.schema = schema
        self.id = id ?? "\(bundleID)-\(version)-b\(build)-\(normalizedUUID.prefix(8))"
        self.name = name
        self.revision = revision
        self.bundleID = bundleID
        self.version = version
        self.build = build
        self.unityUUID = normalizedUUID
        self.unityTextSize = (unityTextSize ?? 0) > 0 ? unityTextSize : nil
        let cleanedSHA = unityTextSHA256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.unityTextSHA256 = (cleanedSHA?.isEmpty == false) ? cleanedSHA : nil
        self.il2cppOffsets = il2cppOffsets
        self.fieldOffsets = fieldOffsets
        self.notes = notes
        self.importedAt = importedAt
    }

    enum CodingKeys: String, CodingKey {
        case schema
        case id
        case name
        case revision
        case bundleID
        case version
        case build
        case unityUUID
        case unityTextSize
        case unityTextSHA256
        case il2cppOffsets
        case fieldOffsets
        case notes
        case importedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let schemaVal: Int
        if c.contains(.schema), (try? c.decodeNil(forKey: .schema)) != true {
            schemaVal = try c.decode(Int.self, forKey: .schema)
        } else {
            schemaVal = 1
        }

        let bundleIDVal: String
        if c.contains(.bundleID), (try? c.decodeNil(forKey: .bundleID)) != true {
            bundleIDVal = try c.decode(String.self, forKey: .bundleID)
        } else {
            bundleIDVal = "com.hypergryph.arknights"
        }

        let versionVal = try c.decode(String.self, forKey: .version)
        let buildVal: String
        if let strBuild = try? c.decode(String.self, forKey: .build) {
            buildVal = strBuild
        } else if let intBuild = try? c.decode(Int.self, forKey: .build) {
            buildVal = String(intBuild)
        } else {
            throw DecodingError.keyNotFound(CodingKeys.build, .init(codingPath: c.codingPath, debugDescription: "缺少有效的 build 字段"))
        }
        let uuidVal = (try c.decode(String.self, forKey: .unityUUID))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let revVal: String
        if c.contains(.revision), (try? c.decodeNil(forKey: .revision)) != true {
            revVal = try c.decode(String.self, forKey: .revision)
        } else {
            revVal = "manual-\(versionVal)-b\(buildVal)"
        }

        let nameVal: String
        if c.contains(.name), (try? c.decodeNil(forKey: .name)) != true {
            nameVal = try c.decode(String.self, forKey: .name)
        } else {
            nameVal = "明日方舟 \(versionVal) (build \(buildVal))"
        }

        let idVal: String
        if c.contains(.id), (try? c.decodeNil(forKey: .id)) != true {
            idVal = try c.decode(String.self, forKey: .id)
        } else {
            idVal = "\(bundleIDVal)-\(versionVal)-b\(buildVal)-\(uuidVal.prefix(8))"
        }

        var textSizeVal: UInt64?
        if c.contains(.unityTextSize), (try? c.decodeNil(forKey: .unityTextSize)) != true {
            if let u = try? c.decode(UInt64.self, forKey: .unityTextSize) {
                textSizeVal = u
            } else if let s = try? c.decode(String.self, forKey: .unityTextSize) {
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    textSizeVal = nil
                } else if let parsed = IL2CPPOffsetSet.parseHexOrDecimal(trimmed) {
                    textSizeVal = parsed
                } else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .unityTextSize,
                        in: c,
                        debugDescription: "unityTextSize 必须为整数或 0x 十六进制字符串"
                    )
                }
            } else {
                throw DecodingError.typeMismatch(
                    String.self,
                    .init(codingPath: c.codingPath + [CodingKeys.unityTextSize], debugDescription: "unityTextSize 类型无效")
                )
            }
        }

        let textSHAVal: String?
        if c.contains(.unityTextSHA256), (try? c.decodeNil(forKey: .unityTextSHA256)) != true {
            textSHAVal = try c.decode(String.self, forKey: .unityTextSHA256)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        } else {
            textSHAVal = nil
        }

        let offsetsVal = try c.decode(IL2CPPOffsetSet.self, forKey: .il2cppOffsets)
        let fieldOffsetsVal = try c.decodeIfPresent(IL2CPPFieldOffsetSet.self, forKey: .fieldOffsets)
        let notesVal = try c.decodeIfPresent(String.self, forKey: .notes)
        let importedVal = try c.decodeIfPresent(Date.self, forKey: .importedAt)

        self.schema = schemaVal
        self.id = idVal
        self.name = nameVal
        self.revision = revVal
        self.bundleID = bundleIDVal
        self.version = versionVal
        self.build = buildVal
        self.unityUUID = uuidVal
        self.unityTextSize = (textSizeVal ?? 0) > 0 ? textSizeVal : nil
        self.unityTextSHA256 = (textSHAVal?.isEmpty == false) ? textSHAVal : nil
        self.il2cppOffsets = offsetsVal
        self.fieldOffsets = fieldOffsetsVal
        self.notes = notesVal
        self.importedAt = importedVal
    }

    /// Parses either a JSON profile or an XML/binary PropertyList (`ABRuntimeProfile.plist`) profile.
    public static func decode(from data: Data) throws -> RuntimeOffsetProfile {
        let jsonDecoder = JSONDecoder()
        jsonDecoder.dateDecodingStrategy = .iso8601

        let jsonError: Error
        do {
            let parsed = try jsonDecoder.decode(RuntimeOffsetProfile.self, from: data)
            try parsed.validate()
            return parsed
        } catch let patchError as PatchError {
            throw patchError
        } catch {
            jsonError = error
        }

        // Try standard PropertyList (XML or binary `ABRuntimeProfile.plist`).
        if let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
           let dict = plistObj as? [String: Any] {
            let parsed = try decodeFromPlistDictionary(dict)
            try parsed.validate()
            return parsed
        }

        throw PatchError.invalidCustomProfile(formatDecodingError(jsonError))
    }

    private static func formatDecodingError(_ error: Error) -> String {
        guard let decodingError = error as? DecodingError else {
            return "配置文件既不是有效的 JSON 也不是有效的 Plist：\(error.localizedDescription)"
        }
        func pathString(_ path: [CodingKey]) -> String {
            path.map(\.stringValue).joined(separator: ".")
        }
        switch decodingError {
        case .keyNotFound(let key, let ctx):
            let full = pathString(ctx.codingPath + [key])
            return "JSON 缺少必需字段：\(full)"
        case .typeMismatch(_, let ctx):
            let full = pathString(ctx.codingPath)
            return full.isEmpty ? "JSON 顶层结构类型无效" : "JSON 字段「\(full)」类型不匹配：\(ctx.debugDescription)"
        case .valueNotFound(_, let ctx):
            let full = pathString(ctx.codingPath)
            return "JSON 字段「\(full)」不能为空"
        case .dataCorrupted(let ctx):
            let full = pathString(ctx.codingPath)
            return full.isEmpty
                ? "配置文件既不是有效的 JSON 也不是有效的 Plist（\(ctx.debugDescription)）"
                : "JSON 字段「\(full)」格式无效：\(ctx.debugDescription)"
        @unknown default:
            return "配置文件解析失败：\(decodingError.localizedDescription)"
        }
    }

    private static func decodeFromPlistDictionary(_ dict: [String: Any]) throws -> RuntimeOffsetProfile {
        guard let version = (dict["version"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !version.isEmpty else {
            throw PatchError.invalidCustomProfile("Plist 缺少 version 字段")
        }
        let build: String
        if let bStr = dict["build"] as? String, !bStr.isEmpty {
            build = bStr
        } else if let bNum = dict["build"] as? NSNumber {
            build = bNum.stringValue
        } else {
            throw PatchError.invalidCustomProfile("Plist 缺少 build 字段")
        }
        guard let unityUUID = (dict["unityUUID"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !unityUUID.isEmpty else {
            throw PatchError.invalidCustomProfile("Plist 缺少 unityUUID 字段")
        }
        guard let offsetsDict = dict["il2cppOffsets"] as? [String: Any] else {
            throw PatchError.invalidCustomProfile("Plist 缺少 il2cppOffsets 字典")
        }

        func reqOffset(_ key: String) throws -> UInt64 {
            guard let v = IL2CPPOffsetSet.parseFlexibleUInt64(offsetsDict[key]) else {
                throw PatchError.invalidCustomProfile("il2cppOffsets 缺少有效偏移字段：\(key)")
            }
            return v
        }

        let offsets = IL2CPPOffsetSet(
            sdkInterfaceClassSlot: try reqOffset("sdkInterfaceClassSlot"),
            sdkExternalToolsClassSlot: try reqOffset("sdkExternalToolsClassSlot"),
            sdkMetaClassSlot: try reqOffset("sdkMetaClassSlot"),
            networkerTypeSlot: try reqOffset("networkerTypeSlot"),
            networkerExpectedClass: IL2CPPOffsetSet.parseFlexibleUInt64(offsetsDict["networkerExpectedClass"]) ?? 0,
            gameFlowClassSlot: try reqOffset("gameFlowClassSlot"),
            getNetworkConfigFn: try reqOffset("getNetworkConfigFn"),
            overrideNetworkOptionsFn: try reqOffset("overrideNetworkOptionsFn"),
            createStringFn: try reqOffset("createStringFn"),
            internalSDKMetaFn: try reqOffset("internalSDKMetaFn"),
            sdkMetaCtorFn: try reqOffset("sdkMetaCtorFn"),
            clearAuthStatusFn: try reqOffset("clearAuthStatusFn"),
            clearLoginStatusFn: try reqOffset("clearLoginStatusFn"),
            getCurrentSceneFn: try reqOffset("getCurrentSceneFn"),
            setTargetFrameRateFn: IL2CPPOffsetSet.parseFlexibleUInt64(offsetsDict["setTargetFrameRateFn"]) ?? 0,
            setVSyncCountFn: IL2CPPOffsetSet.parseFlexibleUInt64(offsetsDict["setVSyncCountFn"]) ?? 0,
            setAudioVolumeFn: IL2CPPOffsetSet.parseFlexibleUInt64(offsetsDict["setAudioVolumeFn"]) ?? 0,
            setAudioPauseFn: IL2CPPOffsetSet.parseFlexibleUInt64(offsetsDict["setAudioPauseFn"]) ?? 0
        )

        let schema = (dict["schema"] as? NSNumber)?.intValue ?? 1
        let bundleID = (dict["bundleID"] as? String) ?? "com.hypergryph.arknights"
        let revision = (dict["revision"] as? String) ?? "manual-\(version)-b\(build)"
        let name = (dict["name"] as? String) ?? "明日方舟 \(version) (build \(build))"
        let textSize = IL2CPPOffsetSet.parseFlexibleUInt64(dict["unityTextSize"])
        let textSHA = dict["unityTextSHA256"] as? String
        let notes = dict["notes"] as? String
        let fieldOffsets: IL2CPPFieldOffsetSet?
        if let rawFieldOffsets = dict["fieldOffsets"] {
            guard let fieldDict = rawFieldOffsets as? [String: Any] else {
                throw PatchError.invalidCustomProfile("Plist 的 fieldOffsets 必须为字典")
            }
            fieldOffsets = try IL2CPPFieldOffsetSet.decodeFromPlistDictionary(fieldDict)
        } else {
            fieldOffsets = nil
        }

        return RuntimeOffsetProfile(
            schema: schema,
            name: name,
            revision: revision,
            bundleID: bundleID,
            version: version,
            build: build,
            unityUUID: unityUUID,
            unityTextSize: textSize,
            unityTextSHA256: textSHA,
            il2cppOffsets: offsets,
            fieldOffsets: fieldOffsets,
            notes: notes,
            importedAt: Date()
        )
    }

    public func validate() throws {
        guard schema == 1 else {
            throw PatchError.invalidCustomProfile("不支持的配置版本 schema=\(schema)（仅支持 schema=1）")
        }
        guard !bundleID.isEmpty else {
            throw PatchError.invalidCustomProfile("配置缺少 bundleID")
        }
        guard !version.isEmpty, !build.isEmpty else {
            throw PatchError.invalidCustomProfile("配置缺少 version 或 build")
        }
        guard UUID(uuidString: unityUUID) != nil else {
            throw PatchError.invalidCustomProfile("unityUUID 格式无效：\(unityUUID)")
        }
        let hasTextSize = (unityTextSize ?? 0) > 0
        let hasTextSHA = !(unityTextSHA256?.isEmpty ?? true)
        if hasTextSize != hasTextSHA {
            throw PatchError.invalidCustomProfile(
                "unityTextSize 与 unityTextSHA256 必须同时提供，或同时省略/置空（仅校验 Unity UUID）"
            )
        }
        if let sha = unityTextSHA256, !sha.isEmpty {
            let validHex = sha.count == 64 && sha.allSatisfy { $0.isHexDigit }
            guard validHex else {
                throw PatchError.invalidCustomProfile("unityTextSHA256 必须为 64 位十六进制 SHA-256")
            }
        }
        try il2cppOffsets.validateRequiredNonZero()
        try fieldOffsets?.validate()
    }

    /// Encodes a clean human-readable JSON file (with `0x` hex offsets) suitable for sharing and re-importing.
    public func encodeToPrettyJSONData() throws -> Data {
        var root: [String: Any] = [
            "schema": schema,
            "name": name,
            "revision": revision,
            "bundleID": bundleID,
            "version": version,
            "build": build,
            "unityUUID": unityUUID.lowercased(),
            "il2cppOffsets": il2cppOffsets.toPlistDictionary(),
        ]
        if let fieldOffsets {
            root["fieldOffsets"] = fieldOffsets.toPlistDictionary()
        }
        if let size = unityTextSize, let sha = unityTextSHA256, size > 0, !sha.isEmpty {
            root["unityTextSize"] = IL2CPPOffsetSet.hexString(size)
            root["unityTextSHA256"] = sha.lowercased()
        }
        if let notes, !notes.isEmpty {
            root["notes"] = notes
        }
        do {
            return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        } catch {
            throw PatchError.invalidPatchedMetadata("生成 JSON 适配配置失败：\(error.localizedDescription)")
        }
    }

    public func encodeToPrettyJSONString() throws -> String {
        let data = try encodeToPrettyJSONData()
        return String(decoding: data, as: UTF8.self)
    }

    /// Encodes the exact binary `ABRuntimeProfile.plist` format consumed by `ABRuntime.m` & `ABHooks.m`.
    /// Always explicitly writes `unityTextSize` (`0x0` when omitted) and `unityTextSHA256` (`""` when omitted)
    /// so the bridge never inherits built-in 2.7.91 defaults.
    public func encodeToRuntimeProfilePlistData() throws -> Data {
        var root: [String: Any] = [
            "schema": schema,
            "revision": revision,
            "version": version,
            "build": build,
            "unityUUID": unityUUID.lowercased(),
            "unityTextSize": IL2CPPOffsetSet.hexString(unityTextSize ?? 0),
            "unityTextSHA256": (unityTextSHA256 ?? "").lowercased(),
            "il2cppOffsets": il2cppOffsets.toPlistDictionary(),
        ]
        if let fieldOffsets {
            root["fieldOffsets"] = fieldOffsets.toPlistDictionary()
        }
        do {
            return try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        } catch {
            throw PatchError.invalidPatchedMetadata("生成 ABRuntimeProfile.plist 失败：\(error.localizedDescription)")
        }
    }

    /// Returns whether this profile matches the inspected host IPA (`bundleID + version + build + UnityFramework UUID`).
    public func matches(host: HostIPAProfile) -> Bool {
        guard host.canonicalHostBundleID == bundleID,
              host.version == version,
              host.build == build else {
            return false
        }
        let unityPath = host.appRoot + "Frameworks/UnityFramework.framework/UnityFramework"
        guard let unityBinary = host.binary(at: unityPath),
              let actualUUID = unityBinary.primaryUUID else {
            return false
        }
        return actualUUID.lowercased() == unityUUID.lowercased()
    }

    public func strippingOptionalQoLOffsets() -> RuntimeOffsetProfile {
        RuntimeOffsetProfile(
            schema: schema,
            id: id,
            name: name,
            revision: revision,
            bundleID: bundleID,
            version: version,
            build: build,
            unityUUID: unityUUID,
            unityTextSize: unityTextSize,
            unityTextSHA256: unityTextSHA256,
            il2cppOffsets: il2cppOffsets.strippingOptionalQoLOffsets(),
            fieldOffsets: fieldOffsets,
            notes: notes,
            importedAt: importedAt
        )
    }

    public func withImportedTimestamp(_ date: Date) -> RuntimeOffsetProfile {
        RuntimeOffsetProfile(
            schema: schema,
            id: id,
            name: name,
            revision: revision,
            bundleID: bundleID,
            version: version,
            build: build,
            unityUUID: unityUUID,
            unityTextSize: unityTextSize,
            unityTextSHA256: unityTextSHA256,
            il2cppOffsets: il2cppOffsets,
            fieldOffsets: fieldOffsets,
            notes: notes,
            importedAt: date
        )
    }

    public static var sampleJSONTemplate: String {
        """
        {
          "schema": 1,
          "name": "明日方舟 2.8.01 (build 84) 适配示例",
          "revision": "7.5-2.8.01-auto-il2cpp",
          "bundleID": "com.hypergryph.arknights",
          "version": "2.8.01",
          "build": "84",
          "unityUUID": "b1a0ac2c-9e83-3243-ba8d-05642d1993e7",
          "unityTextSize": "0x9b472e4",
          "unityTextSHA256": "22346f9d2c6c327dfc769d472691f75728ac0992c7982fbf8b761a3dcd14c7b0",
          "il2cppOffsets": {
            "sdkInterfaceClassSlot": "0xbb439e0",
            "sdkExternalToolsClassSlot": "0xbb3b100",
            "sdkMetaClassSlot": "0xbb3b1b0",
            "networkerTypeSlot": "0xbbbbe50",
            "networkerExpectedClass": "0x613ab84",
            "gameFlowClassSlot": "0xbb2cc08",
            "getNetworkConfigFn": "0x78d2640",
            "overrideNetworkOptionsFn": "0x78d29fc",
            "createStringFn": "0x7efa608",
            "internalSDKMetaFn": "0x6d639ec",
            "sdkMetaCtorFn": "0x6d6c7ec",
            "clearAuthStatusFn": "0x6d65018",
            "clearLoginStatusFn": "0x6d650e4",
            "getCurrentSceneFn": "0x181d0d0"
          },
          "fieldOffsets": {
            "sdkInterfaceInstance": "0x0",
            "sdkInterfaceIsNativePlugin": "0xb8",
            "sdkInterfaceSDKMeta": "0xc0",
            "sdkExternalToolsInstance": "0x10",
            "sdkExternalToolsPlugin": "0x18",
            "networkerOverrideConfigs": "0x48",
            "sdkMetaAppID": "0x10",
            "sdkMetaAppKey": "0x18",
            "sdkMetaChannel": "0x20",
            "sdkMetaWorldId": "0x28",
            "sdkMetaExtension": "0x30",
            "sdkMetaAppCode": "0x38"
          },
          "notes": "可通过 ipa-patcher-cli self-check 或 --profile 在 macOS 命令行离线使用。"
        }
        """
    }
}

/// How the patch engine resolved the runtime offsets for a given host IPA.
public enum AdaptationMode: String, Sendable, Hashable, Codable {
    case builtInVerified
    case manualCustomProfile
    case autoResolved

    public var badgeTitle: String {
        switch self {
        case .builtInVerified:
            return "内置适配"
        case .manualCustomProfile:
            return "导入配置"
        case .autoResolved:
            return "自动适配"
        }
    }

    public var detailTitle: String {
        switch self {
        case .builtInVerified:
            return "历史内置配置"
        case .manualCustomProfile:
            return "手工导入配置文件"
        case .autoResolved:
            return "本机自动适配"
        }
    }
}

/// Icon replacement strategy for the patched IPA.
public enum PatchIconMode: String, Sendable, Hashable, Codable {
    /// Replace app icons with the kit's built-in B-server icons (`ABAppIcon*.png`).
    case biliBadge
    /// Preserve the host IPA's original icons untouched.
    case original
    /// Generate a complete iPhone/iPad `ABAppIcon*.png` set from user-supplied image data.
    case customImage
}

/// User-facing patch customization options.
public struct PatchOptions: Sendable, Hashable, Codable {
    /// When `true` (default) and `customIconImageData == nil`, replaces App icon with B-server icon (`ABAppIcon*.png` + `CFBundleIcons`).
    /// When `false` and `customIconImageData == nil`, preserves the original host IPA's icon untouched.
    public var applyCustomBiliIcons: Bool

    /// Optional custom image data (PNG/JPEG/HEIC) cropped & scaled into a complete iPhone/iPad `ABAppIcon*.png` set.
    /// When non-nil, overrides `applyCustomBiliIcons`.
    public var customIconImageData: Data?

    /// When `customIconImageData != nil`, overlays a clean corner "B" badge onto the custom icon.
    public var overlayBiliBadgeOnCustomIcon: Bool

    /// Optional custom Home Screen display name (`CFBundleDisplayName` / `CFBundleName` + localized `InfoPlist.strings`).
    /// Nil or whitespace-only preserves the default display name.
    public var customDisplayName: String?

    /// When `true`, sets `UIRequiresFullScreen = false` so iPad Split View and Stage Manager are unlocked.
    public var enableIPadMultitasking: Bool

    /// When `true` (default), automatically runs on-device IL2CPP v29/v31 static resolution
    /// for future Arknights versions not covered by a manual profile or built-in baseline.
    public var enableAutoAdaptation: Bool

    /// A replacement for the main app's Bundle ID. Nil preserves the input Bundle ID.
    public var outputBundleID: String?

    /// Adds a metadata field to work around Sideloadly's binary plist reference-width bug.
    public var sideloadlyCompatibility: Bool

    /// When `true`, enables Pure Channel-Only mode: keeps only pre-login official/Bilibili channel switching
    /// and skips all in-game enhancement swizzles (FPS, Metal, audio, Home Indicator, AFK mask, in-game HUD)
    /// as well as `CADisableMinimumFrameDurationOnPhone` and optional Unity QoL offsets.
    public var pureChannelOnly: Bool

    public static let coexistenceBundleID = "com.hypergryph.arknights.bili"

    public var effectiveIconMode: PatchIconMode {
        if customIconImageData != nil {
            return .customImage
        }
        return applyCustomBiliIcons ? .biliBadge : .original
    }

    public static func isValidOutputBundleID(_ value: String) -> Bool {
        value.range(of: #"\A[A-Za-z0-9][A-Za-z0-9-]*(\.[A-Za-z0-9][A-Za-z0-9-]*)+\z"#,
                    options: .regularExpression) != nil
    }

    public static func normalizedDisplayName(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public static func isValidCustomDisplayName(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64 else { return false }
        for scalar in trimmed.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                return false
            }
            if scalar == "/" || scalar == "\\" {
                return false
            }
        }
        return true
    }

    public static let `default` = PatchOptions(
        applyCustomBiliIcons: true,
        enableAutoAdaptation: true
    )

    public init(
        applyCustomBiliIcons: Bool = true,
        enableAutoAdaptation: Bool = true,
        outputBundleID: String? = nil,
        sideloadlyCompatibility: Bool = false,
        customDisplayName: String? = nil,
        customIconImageData: Data? = nil,
        overlayBiliBadgeOnCustomIcon: Bool = false,
        enableIPadMultitasking: Bool = false,
        pureChannelOnly: Bool = false
    ) {
        self.applyCustomBiliIcons = applyCustomBiliIcons
        self.enableAutoAdaptation = enableAutoAdaptation
        self.outputBundleID = outputBundleID
        self.sideloadlyCompatibility = sideloadlyCompatibility
        self.customDisplayName = customDisplayName
        self.customIconImageData = customIconImageData
        self.overlayBiliBadgeOnCustomIcon = overlayBiliBadgeOnCustomIcon
        self.enableIPadMultitasking = enableIPadMultitasking
        self.pureChannelOnly = pureChannelOnly
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            applyCustomBiliIcons: try container.decode(Bool.self, forKey: .applyCustomBiliIcons),
            enableAutoAdaptation: try container.decode(Bool.self, forKey: .enableAutoAdaptation),
            outputBundleID: try container.decodeIfPresent(String.self, forKey: .outputBundleID),
            sideloadlyCompatibility: try container.decodeIfPresent(Bool.self, forKey: .sideloadlyCompatibility) ?? false,
            customDisplayName: try container.decodeIfPresent(String.self, forKey: .customDisplayName),
            customIconImageData: try container.decodeIfPresent(Data.self, forKey: .customIconImageData),
            overlayBiliBadgeOnCustomIcon: try container.decodeIfPresent(Bool.self, forKey: .overlayBiliBadgeOnCustomIcon) ?? false,
            enableIPadMultitasking: try container.decodeIfPresent(Bool.self, forKey: .enableIPadMultitasking) ?? false,
            pureChannelOnly: try container.decodeIfPresent(Bool.self, forKey: .pureChannelOnly) ?? false
        )
    }
}
