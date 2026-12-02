import Foundation

/// High-level facade exposing the three core entries of `IPAPatcherCore`:
/// 1. `inspectHost(at:)` / `inspectHost(session:)` — Host IPA identification
/// 2. `matchCompatibility(for:...)` — 2-tier compatibility matching (explicit `--profile` > universal on-device IL2CPP auto-adaptation)
/// 3. `applyPatch(configuration:...)` — Unified preflight, streaming repackage & output verification
public struct IPAPatcherEngine: Sendable {
    public let profiles: [TrustedPatchProfile]
    public let inspector: HostInspector
    public let kitVerifier: KitIntegrityVerifier
    public let matcher: CompatibilityMatcher
    public let applicator: PatchApplicator

    public init(
        profiles: [TrustedPatchProfile],
        inspector: HostInspector = HostInspector(),
        kitVerifier: KitIntegrityVerifier = KitIntegrityVerifier(),
        matcher: CompatibilityMatcher = CompatibilityMatcher(),
        applicator: PatchApplicator = PatchApplicator()
    ) {
        self.profiles = profiles
        self.inspector = inspector
        self.kitVerifier = kitVerifier
        self.matcher = matcher
        self.applicator = applicator
    }

    public static func builtInDefault() throws -> IPAPatcherEngine {
        let profiles = try BuiltInKitRepository.allBuiltInProfiles()
        return IPAPatcherEngine(profiles: profiles)
    }

    /// Opens a shared read-only input session so `UnityFramework` is decompressed at most once across all pipeline stages.
    public func openInputSession(at ipaURL: URL) throws -> PatchInputSession {
        try PatchInputSession(ipaURL: ipaURL)
    }

    /// Verifies all configured patch kits (manifest SHA-256 + payload.zip SHA-256 + all entry hashes).
    public func verifyConfiguredKits(
        onProgress: (@Sendable (PatchProgress) -> Void)? = nil
    ) throws -> [VerifiedPatchKit] {
        try Task.checkCancellation()
        onProgress?(
            PatchProgress(
                stage: .verifyingKit,
                fractionCompleted: 0.2,
                detailMessage: "正在检查内置补丁组件完整性…"
            )
        )
        var verified: [VerifiedPatchKit] = []
        for profile in profiles {
            try Task.checkCancellation()
            verified.append(try kitVerifier.verifyKit(profile: profile, verifyPayloadEntries: true))
        }
        onProgress?(
            PatchProgress(
                stage: .verifyingKit,
                fractionCompleted: 1.0,
                detailMessage: "内置补丁组件校验通过"
            )
        )
        return verified
    }

    /// Verifies all configured patch kits AND retains the verified overlay in memory so a subsequent
    /// `applyPatch(..., preloadedKit:)` call avoids decompressing and hashing `payload.zip` a second time.
    public func loadAndVerifyConfiguredKits(
        onProgress: (@Sendable (PatchProgress) -> Void)? = nil
    ) throws -> [LoadedVerifiedKit] {
        try Task.checkCancellation()
        onProgress?(
            PatchProgress(
                stage: .verifyingKit,
                fractionCompleted: 0.2,
                detailMessage: "正在准备并校验内置补丁组件…"
            )
        )
        var loaded: [LoadedVerifiedKit] = []
        for profile in profiles {
            try Task.checkCancellation()
            loaded.append(try kitVerifier.loadAndVerifyOverlay(profile: profile))
        }
        onProgress?(
            PatchProgress(
                stage: .verifyingKit,
                fractionCompleted: 1.0,
                detailMessage: "内置补丁组件已就绪"
            )
        )
        return loaded
    }

    /// Entry 1: Host Identification (standalone URL).
    public func inspectHost(
        at ipaURL: URL,
        options: HostInspectionOptions = .default,
        onProgress: (@Sendable (PatchProgress) -> Void)? = nil
    ) throws -> HostIPAProfile {
        try inspector.inspect(ipaURL: ipaURL, options: options, onProgress: onProgress)
    }

    /// Entry 1: Host Identification (shared read-only session).
    public func inspectHost(
        session: PatchInputSession,
        options: HostInspectionOptions = .default,
        onProgress: (@Sendable (PatchProgress) -> Void)? = nil
    ) throws -> HostIPAProfile {
        try inspector.inspect(session: session, options: options, onProgress: onProgress)
    }

    /// Entry 2: 2-Tier Compatibility Matching.
    public func matchCompatibility(
        for host: HostIPAProfile,
        verifiedKits: [VerifiedPatchKit],
        customProfiles: [RuntimeOffsetProfile] = [],
        options: PatchOptions = .default,
        sourceIPAURL: URL? = nil,
        inputSession: PatchInputSession? = nil,
        onProgress: (@Sendable (PatchProgress) -> Void)? = nil
    ) throws -> CompatibilityMatchResult {
        try Task.checkCancellation()
        onProgress?(
            PatchProgress(
                stage: .matchingCompatibility,
                fractionCompleted: 0.25,
                detailMessage: "正在匹配最合适的补丁方案…"
            )
        )
        let result = try matcher.match(
            host: host,
            against: verifiedKits,
            customProfiles: customProfiles,
            options: options,
            sourceIPAURL: sourceIPAURL,
            inputSession: inputSession
        ) { statusText in
            onProgress?(
                PatchProgress(
                    stage: .matchingCompatibility,
                    fractionCompleted: 0.65,
                    detailMessage: statusText
                )
            )
        }
        onProgress?(
            PatchProgress(
                stage: .matchingCompatibility,
                fractionCompleted: 1.0,
                detailMessage: {
                    switch result {
                    case .matched(let config):
                        return "匹配成功（\(config.adaptationMode.badgeTitle)）：\(config.effectiveRevision)"
                    case .incompatible:
                        return "未匹配到确认兼容的配置"
                    }
                }()
            )
        )
        return result
    }

    /// Entry 3: Verification & Application.
    public func applyPatch(
        configuration: MatchedPatchConfiguration,
        sourceIPAURL: URL,
        workingDirectory: URL,
        options: PatchOptions = .default,
        inputSession: PatchInputSession? = nil,
        preloadedKit: LoadedVerifiedKit? = nil,
        overwriteExistingOutput: Bool = false,
        onProgress: (@Sendable (PatchProgress) -> Void)? = nil
    ) throws -> PatchExecutionResult {
        try applicator.apply(
            configuration: configuration,
            sourceIPAURL: sourceIPAURL,
            workingDirectory: workingDirectory,
            options: options,
            inputSession: inputSession,
            preloadedKit: preloadedKit,
            overwriteExistingOutput: overwriteExistingOutput,
            onProgress: onProgress
        )
    }

    /// Runs `IL2CPPAutoResolver` against any unencrypted official Arknights IPA
    /// and returns the host profile alongside the full auto-resolution & ABI verification report.
    public func selfCheckAutoResolver(
        ipaURL: URL,
        onStatus: (@Sendable (String) -> Void)? = nil
    ) throws -> (host: HostIPAProfile, report: IL2CPPAutoResolutionReport) {
        let verifiedKits = try verifyConfiguredKits()
        guard let baseKit = verifiedKits.first else {
            throw PatchError.missingBuiltInKit("缺少内置补丁载体组件")
        }

        onStatus?("正在识别 IPA 并检查自动适配前置条件…")
        let session = try openInputSession(at: ipaURL)
        let host = try inspector.inspect(session: session, options: .default)

        let prereqMismatches = matcher.evaluateHostPrerequisites(
            host: host,
            expectedBundleID: baseKit.manifest.bundleID,
            expectedAppRoot: baseKit.manifest.appRoot
        )
        if !prereqMismatches.isEmpty {
            let reason = prereqMismatches.first.map { "\($0.fieldLabel)：期望 \($0.expected)，实际 \($0.actual)" }
                ?? "未满足自动适配前置条件"
            throw PatchError.autoResolutionFailed(
                "所选 IPA 不满足自动适配前置条件（\(reason)）"
            )
        }

        let resolver = IL2CPPAutoResolver()
        let report = try resolver.resolve(session: session, hostProfile: host, onProgress: onStatus)
        return (host, report)
    }
}
