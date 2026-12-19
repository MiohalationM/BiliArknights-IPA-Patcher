import Foundation

public struct CompatibilityMismatch: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable {
        case encryptedBinary
        case bundleID
        case version
        case build
        case appRoot
        case missingBinary
        case binaryArchitecture
        case binaryUUID
        case binaryTextDigest
        case autoResolution
    }

    public let id: String
    public let kind: Kind
    public let fieldLabel: String
    public let expected: String
    public let actual: String
    public let detail: String

    public init(
        kind: Kind,
        fieldLabel: String,
        expected: String,
        actual: String,
        detail: String
    ) {
        self.id = "\(kind.rawValue):\(fieldLabel):\(expected):\(actual):\(detail)"
        self.kind = kind
        self.fieldLabel = fieldLabel
        self.expected = expected
        self.actual = actual
        self.detail = detail
    }
}

public struct IncompatibilityReport: Sendable, Hashable {
    public let actualBundleID: String
    public let actualVersion: String
    public let actualBuild: String
    public let actualAppRoot: String
    public let isEncrypted: Bool
    public let targetRevision: String
    public let targetVersion: String
    public let targetBuild: String
    public let autoAdaptationAttempted: Bool
    public let autoAdaptationFailureReason: String?
    public let mismatches: [CompatibilityMismatch]

    public var summaryText: String {
        if isEncrypted {
            return "检测到未砸壳（已加密）IPA（版本 \(actualVersion) / Build \(actualBuild)），请导入已砸壳的官服 IPA。"
        }
        if let autoReason = autoAdaptationFailureReason {
            return "当前游戏版本为 \(actualVersion)（Build \(actualBuild)），自动适配未通过：\(autoReason)"
        }
        if autoAdaptationAttempted {
            return "当前游戏版本为 \(actualVersion)（Build \(actualBuild)），暂未能完成自动适配。"
        }
        return "当前安装包（\(actualVersion) / Build \(actualBuild)）不符合适配条件（共 \(mismatches.count) 项）。"
    }

    public init(
        actualBundleID: String,
        actualVersion: String,
        actualBuild: String,
        actualAppRoot: String,
        isEncrypted: Bool,
        targetRevision: String,
        targetVersion: String,
        targetBuild: String,
        autoAdaptationAttempted: Bool = false,
        autoAdaptationFailureReason: String? = nil,
        mismatches: [CompatibilityMismatch]
    ) {
        self.actualBundleID = actualBundleID
        self.actualVersion = actualVersion
        self.actualBuild = actualBuild
        self.actualAppRoot = actualAppRoot
        self.isEncrypted = isEncrypted
        self.targetRevision = targetRevision
        self.targetVersion = targetVersion
        self.targetBuild = targetBuild
        self.autoAdaptationAttempted = autoAdaptationAttempted
        self.autoAdaptationFailureReason = autoAdaptationFailureReason
        self.mismatches = mismatches
    }
}

public struct MatchedPatchConfiguration: Sendable, Hashable {
    public let hostProfile: HostIPAProfile
    public let verifiedKit: VerifiedPatchKit
    public let adaptationMode: AdaptationMode
    public let runtimeOffsetProfile: RuntimeOffsetProfile?
    public let autoResolutionReport: IL2CPPAutoResolutionReport?

    public var manifest: PatchKitManifest { verifiedKit.manifest }
    public var profile: TrustedPatchProfile { verifiedKit.profile }

    public var effectiveRevision: String {
        runtimeOffsetProfile?.revision ?? verifiedKit.manifest.revision
    }

    public init(
        hostProfile: HostIPAProfile,
        verifiedKit: VerifiedPatchKit,
        adaptationMode: AdaptationMode = .builtInVerified,
        runtimeOffsetProfile: RuntimeOffsetProfile? = nil,
        autoResolutionReport: IL2CPPAutoResolutionReport? = nil
    ) {
        self.hostProfile = hostProfile
        self.verifiedKit = verifiedKit
        self.adaptationMode = adaptationMode
        self.runtimeOffsetProfile = runtimeOffsetProfile
        self.autoResolutionReport = autoResolutionReport
    }
}

public enum CompatibilityMatchResult: Sendable, Hashable {
    case matched(MatchedPatchConfiguration)
    case incompatible(IncompatibilityReport)
}

/// Entry 2: 2-Tier Compatibility Matching.
/// Priority:
/// 1. Explicit `RuntimeOffsetProfile` (CLI `--profile`) matching `bundleID + version + build + UnityFramework UUID`
/// 2. Universal on-device single-IPA IL2CPP auto-adaptation (`status == .confirmedCompatible`)
public struct CompatibilityMatcher: Sendable {
    public init() {}

    public func match(
        host: HostIPAProfile,
        against verifiedKits: [VerifiedPatchKit],
        customProfiles: [RuntimeOffsetProfile] = [],
        options: PatchOptions = .default,
        sourceIPAURL: URL? = nil,
        inputSession: PatchInputSession? = nil,
        onStatus: (@Sendable (String) -> Void)? = nil
    ) throws -> CompatibilityMatchResult {
        guard let baseKit = verifiedKits.first else {
            throw PatchError.missingBuiltInKit("没有可用的受信补丁配置")
        }

        if case .foreignModified(let reason, let items) = host.patchProvenance {
            throw PatchError.foreignModifiedIPA(reason: reason, items: items)
        }

        let prereqMismatches = evaluateHostPrerequisites(
            host: host,
            expectedBundleID: baseKit.manifest.bundleID,
            expectedAppRoot: baseKit.manifest.appRoot
        )
        if !prereqMismatches.isEmpty {
            return .incompatible(
                IncompatibilityReport(
                    actualBundleID: host.bundleID,
                    actualVersion: host.version,
                    actualBuild: host.build,
                    actualAppRoot: host.appRoot,
                    isEncrypted: host.isEncrypted,
                    targetRevision: baseKit.manifest.revision,
                    targetVersion: host.version,
                    targetBuild: host.build,
                    mismatches: prereqMismatches
                )
            )
        }

        // Tier 1: Explicit external adaptation profiles (CLI `--profile`).
        for custom in customProfiles where custom.matches(host: host) {
            try custom.validate()
            onStatus?("命中外部适配配置：\(custom.name)")
            return .matched(
                MatchedPatchConfiguration(
                    hostProfile: host,
                    verifiedKit: baseKit,
                    adaptationMode: .manualCustomProfile,
                    runtimeOffsetProfile: custom
                )
            )
        }

        let unityPath = baseKit.manifest.appRoot + "Frameworks/UnityFramework.framework/UnityFramework"
        if host.il2cppProbe?.detectedInjectedBridge == true && !host.patchProvenance.isVerifiedSelfPatched {
            let dylibPath = baseKit.manifest.dynamicDylibInjection?.dylibLoadPath ?? "@executable_path/Frameworks/ABLoginBridge.dylib"
            throw PatchError.alreadyInjected(binaryPath: unityPath, dylibPath: dylibPath)
        }

        // Tier 2: Universal on-device single-IPA IL2CPP auto-resolver for all official Arknights versions.
        let hasReadableInput = (inputSession != nil || sourceIPAURL != nil)
        if options.enableAutoAdaptation && hasReadableInput {
            do {
                onStatus?("正在本机分析游戏版本并自动适配…")
                let resolver = IL2CPPAutoResolver()
                let resolution: IL2CPPAutoResolutionReport
                if let session = inputSession {
                    resolution = try resolver.resolve(session: session, hostProfile: host, onProgress: onStatus)
                } else if let ipaURL = sourceIPAURL {
                    resolution = try resolver.resolve(sourceIPAURL: ipaURL, hostProfile: host, onProgress: onStatus)
                } else {
                    return .incompatible(
                        IncompatibilityReport(
                            actualBundleID: host.bundleID,
                            actualVersion: host.version,
                            actualBuild: host.build,
                            actualAppRoot: host.appRoot,
                            isEncrypted: host.isEncrypted,
                            targetRevision: baseKit.manifest.revision,
                            targetVersion: host.version,
                            targetBuild: host.build,
                            mismatches: []
                        )
                    )
                }

                if resolution.isConfirmedCompatible, let confirmedProfile = resolution.profile {
                    return .matched(
                        MatchedPatchConfiguration(
                            hostProfile: host,
                            verifiedKit: baseKit,
                            adaptationMode: .autoResolved,
                            runtimeOffsetProfile: confirmedProfile,
                            autoResolutionReport: resolution
                        )
                    )
                }

                // Fail-closed gate: candidates found, but lacked sufficient ABI / uniqueness proof -> DO NOT allow export.
                let reasons = resolution.unverifiedReasons
                let summaryReason = reasons.first ?? "缺少足够的结构体 ABI 或候选唯一性证据"
                let mismatches = reasons.map { reason in
                    CompatibilityMismatch(
                        kind: .autoResolution,
                        fieldLabel: "自动适配诊断（未确认兼容）",
                        expected: "唯一候选 + 完整字节级 ABI 校验通过",
                        actual: "证据不足，已阻止导出",
                        detail: reason
                    )
                }
                return .incompatible(
                    IncompatibilityReport(
                        actualBundleID: host.bundleID,
                        actualVersion: host.version,
                        actualBuild: host.build,
                        actualAppRoot: host.appRoot,
                        isEncrypted: host.isEncrypted,
                        targetRevision: baseKit.manifest.revision,
                        targetVersion: host.version,
                        targetBuild: host.build,
                        autoAdaptationAttempted: true,
                        autoAdaptationFailureReason: summaryReason,
                        mismatches: mismatches
                    )
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch let patchError as PatchError {
                if case .zipFailure = patchError {
                    throw patchError
                }
                let reason = patchError.localizedDescription
                let mismatch = CompatibilityMismatch(
                    kind: .autoResolution,
                    fieldLabel: "自动适配 (IL2CPP)",
                    expected: "唯一候选 + 完整字节级 ABI 校验通过",
                    actual: "未通过",
                    detail: reason
                )
                return .incompatible(
                    IncompatibilityReport(
                        actualBundleID: host.bundleID,
                        actualVersion: host.version,
                        actualBuild: host.build,
                        actualAppRoot: host.appRoot,
                        isEncrypted: host.isEncrypted,
                        targetRevision: baseKit.manifest.revision,
                        targetVersion: host.version,
                        targetBuild: host.build,
                        autoAdaptationAttempted: true,
                        autoAdaptationFailureReason: reason,
                        mismatches: [mismatch]
                    )
                )
            } catch {
                let reason = error.localizedDescription
                let mismatch = CompatibilityMismatch(
                    kind: .autoResolution,
                    fieldLabel: "自动适配 (IL2CPP)",
                    expected: "唯一候选 + 完整字节级 ABI 校验通过",
                    actual: "未通过",
                    detail: reason
                )
                return .incompatible(
                    IncompatibilityReport(
                        actualBundleID: host.bundleID,
                        actualVersion: host.version,
                        actualBuild: host.build,
                        actualAppRoot: host.appRoot,
                        isEncrypted: host.isEncrypted,
                        targetRevision: baseKit.manifest.revision,
                        targetVersion: host.version,
                        targetBuild: host.build,
                        autoAdaptationAttempted: true,
                        autoAdaptationFailureReason: reason,
                        mismatches: [mismatch]
                    )
                )
            }
        }

        let noAutoReason = options.enableAutoAdaptation
            ? "缺少可读的 IPA 输入流，无法执行自动适配"
            : "已关闭自动适配且未提供匹配的外部配置文件"
        return .incompatible(
            IncompatibilityReport(
                actualBundleID: host.bundleID,
                actualVersion: host.version,
                actualBuild: host.build,
                actualAppRoot: host.appRoot,
                isEncrypted: host.isEncrypted,
                targetRevision: baseKit.manifest.revision,
                targetVersion: host.version,
                targetBuild: host.build,
                autoAdaptationAttempted: false,
                autoAdaptationFailureReason: noAutoReason,
                mismatches: [
                    CompatibilityMismatch(
                        kind: .autoResolution,
                        fieldLabel: "自动适配 (IL2CPP)",
                        expected: "启用本机自动适配或传入匹配的 --profile",
                        actual: options.enableAutoAdaptation ? "缺少输入流" : "已禁用",
                        detail: noAutoReason
                    )
                ]
            )
        )
    }

    public func evaluateHostPrerequisites(
        host: HostIPAProfile,
        expectedBundleID: String,
        expectedAppRoot: String
    ) -> [CompatibilityMismatch] {
        var mismatches: [CompatibilityMismatch] = []

        if host.isEncrypted {
            let encryptedNames = host.encryptedBinaryPaths.map { URL(fileURLWithPath: $0).lastPathComponent }
            mismatches.append(
                CompatibilityMismatch(
                    kind: .encryptedBinary,
                    fieldLabel: "砸壳状态",
                    expected: "已砸壳（cryptid = 0）",
                    actual: "未砸壳加密（\(encryptedNames.joined(separator: ", "))）",
                    detail: "本工具不负责砸壳，请导入已砸壳的官服 IPA。"
                )
            )
        }

        if host.canonicalHostBundleID != expectedBundleID {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .bundleID,
                    fieldLabel: "包名 (Bundle ID)",
                    expected: expectedBundleID,
                    actual: host.bundleID.isEmpty ? "（空）" : host.bundleID,
                    detail: "当前 IPA 不是目标应用包名。"
                )
            )
        }

        if host.appRoot != expectedAppRoot {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .appRoot,
                    fieldLabel: "应用目录",
                    expected: expectedAppRoot,
                    actual: host.appRoot,
                    detail: "主 .app 目录名与补丁底座不一致。"
                )
            )
        }

        let unityPath = expectedAppRoot + "Frameworks/UnityFramework.framework/UnityFramework"
        guard let unityBinary = host.binary(at: unityPath) else {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .missingBinary,
                    fieldLabel: "必需二进制 · UnityFramework",
                    expected: "存在单架构已砸壳 arm64",
                    actual: "缺失",
                    detail: "缺少路径 \(unityPath)。"
                )
            )
            return mismatches
        }

        if unityBinary.slices.count != 1 || unityBinary.slices[0].cpuType != MachOSliceInfo.cpuTypeARM64 {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .binaryArchitecture,
                    fieldLabel: "架构 · UnityFramework",
                    expected: "单架构 arm64",
                    actual: "\(unityBinary.slices.count) 个切片（\(unityBinary.architectureSummary)）",
                    detail: "\(unityPath) 的 Mach-O 架构与补丁要求不符。"
                )
            )
            return mismatches
        }

        let slice = unityBinary.slices[0]
        if slice.isEncrypted && !host.isEncrypted {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .encryptedBinary,
                    fieldLabel: "加密状态 · UnityFramework",
                    expected: "cryptid = 0",
                    actual: "cryptid = \(slice.cryptids)",
                    detail: "\(unityPath) 仍处于加密状态。"
                )
            )
        }

        return mismatches
    }

    public func evaluateRuntimeProfileMismatches(
        host: HostIPAProfile,
        profile: RuntimeOffsetProfile,
        expectedAppRoot: String
    ) -> [CompatibilityMismatch] {
        var mismatches: [CompatibilityMismatch] = []
        if host.isEncrypted {
            let encryptedNames = host.encryptedBinaryPaths.map { URL(fileURLWithPath: $0).lastPathComponent }
            mismatches.append(
                CompatibilityMismatch(
                    kind: .encryptedBinary,
                    fieldLabel: "砸壳状态",
                    expected: "已砸壳（cryptid = 0）",
                    actual: "未砸壳加密（\(encryptedNames.joined(separator: ", "))）",
                    detail: "本工具不负责砸壳，请导入已砸壳的官服 IPA。"
                )
            )
        }
        if host.canonicalHostBundleID != profile.bundleID {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .bundleID,
                    fieldLabel: "包名 (Bundle ID)",
                    expected: profile.bundleID,
                    actual: host.bundleID,
                    detail: "宿主包名与所选适配配置不一致。"
                )
            )
        }
        if host.version != profile.version {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .version,
                    fieldLabel: "版本号",
                    expected: profile.version,
                    actual: host.version,
                    detail: "宿主版本号与所选适配配置不一致。"
                )
            )
        }
        if host.build != profile.build {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .build,
                    fieldLabel: "构建号 (Build)",
                    expected: profile.build,
                    actual: host.build,
                    detail: "宿主构建号与所选适配配置不一致。"
                )
            )
        }
        if host.appRoot != expectedAppRoot {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .appRoot,
                    fieldLabel: "应用目录",
                    expected: expectedAppRoot,
                    actual: host.appRoot,
                    detail: "主 .app 目录名与补丁底座不一致。"
                )
            )
        }

        let unityPath = expectedAppRoot + "Frameworks/UnityFramework.framework/UnityFramework"
        guard let unityBinary = host.binary(at: unityPath) else {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .missingBinary,
                    fieldLabel: "必需二进制 · UnityFramework",
                    expected: "存在（arm64 / \(profile.unityUUID)）",
                    actual: "缺失",
                    detail: "缺少路径 \(unityPath)。"
                )
            )
            return mismatches
        }
        if !isSingleSliceUnencryptedARM64(unityBinary) {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .binaryArchitecture,
                    fieldLabel: "架构 · UnityFramework",
                    expected: "单架构已砸壳 arm64",
                    actual: "\(unityBinary.slices.count) 个切片（\(unityBinary.architectureSummary)）",
                    detail: "UnityFramework 必须为单架构已砸壳 arm64。"
                )
            )
        } else if unityBinary.primaryUUID?.lowercased() != profile.unityUUID.lowercased() {
            mismatches.append(
                CompatibilityMismatch(
                    kind: .binaryUUID,
                    fieldLabel: "UUID · UnityFramework",
                    expected: profile.unityUUID,
                    actual: unityBinary.primaryUUID ?? "（无 LC_UUID）",
                    detail: "UnityFramework UUID 与适配配置不匹配。"
                )
            )
        }
        return mismatches
    }

    private func isSingleSliceUnencryptedARM64(_ binary: HostBinaryInfo?) -> Bool {
        guard let binary,
              binary.slices.count == 1,
              binary.slices[0].cpuType == MachOSliceInfo.cpuTypeARM64,
              !binary.slices[0].isEncrypted else {
            return false
        }
        return true
    }
}
