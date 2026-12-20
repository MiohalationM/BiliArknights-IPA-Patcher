import Foundation

/// Compact receipt persisted at `Payload/Arknights.app/ABPatchReceipt.plist` inside every IPA
/// patched by this tool so future re-patching can:
/// 1. Cryptographically verify the IPA was patched by us and never tampered with externally;
/// 2. Losslessly revert or re-customize Bundle ID, display name, localized `InfoPlist.strings`,
///    icons, iPad multitasking, and Sideloadly compatibility;
/// 3. Prune obsolete files when upgrading the embedded Bridge/SDK kit revision.
public struct PatchReceipt: Sendable, Hashable, Codable {
    public static let fileName = "ABPatchReceipt.plist"
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let originalBundleID: String
    public let originalDisplayName: String?
    public let originalBundleName: String?
    public let originalBundleIconsPlistData: Data?
    public let originalBundleIconsIPadPlistData: Data?
    public let originalLocalizedInfoPlistStrings: [String: Data]
    public let originalHasUIRequiresFullScreenKey: Bool
    public let originalUIRequiresFullScreen: Bool?
    public let originalIPadOrientations: [String]?
    public let originalHasProMotionKey: Bool?
    public let originalProMotionValue: Bool?

    public let unityUUID: String
    public let unityTextSize: UInt64?
    public let unityTextSHA256: String?
    public let unityFrameworkSHA256: String?
    public let mainExecutableSHA256: String
    public let originalFrameworkNames: [String]?

    public let kitRevision: String
    public let addedOverlayEntries: [String]
    public let appliedIconMode: PatchIconMode
    public let appliedOutputBundleID: String
    public let appliedDisplayName: String?
    public let appliedIPadMultitasking: Bool
    public let appliedSideloadlyCompatibility: Bool
    public let appliedPureChannelOnly: Bool?

    public init(
        schemaVersion: Int = currentSchemaVersion,
        originalBundleID: String,
        originalDisplayName: String?,
        originalBundleName: String?,
        originalBundleIconsPlistData: Data?,
        originalBundleIconsIPadPlistData: Data?,
        originalLocalizedInfoPlistStrings: [String: Data],
        originalHasUIRequiresFullScreenKey: Bool,
        originalUIRequiresFullScreen: Bool?,
        originalIPadOrientations: [String]?,
        originalHasProMotionKey: Bool? = nil,
        originalProMotionValue: Bool? = nil,
        unityUUID: String,
        unityTextSize: UInt64?,
        unityTextSHA256: String?,
        unityFrameworkSHA256: String? = nil,
        mainExecutableSHA256: String,
        originalFrameworkNames: [String]? = nil,
        kitRevision: String,
        addedOverlayEntries: [String],
        appliedIconMode: PatchIconMode,
        appliedOutputBundleID: String,
        appliedDisplayName: String?,
        appliedIPadMultitasking: Bool,
        appliedSideloadlyCompatibility: Bool,
        appliedPureChannelOnly: Bool? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.originalBundleID = originalBundleID
        self.originalDisplayName = originalDisplayName
        self.originalBundleName = originalBundleName
        self.originalBundleIconsPlistData = originalBundleIconsPlistData
        self.originalBundleIconsIPadPlistData = originalBundleIconsIPadPlistData
        self.originalLocalizedInfoPlistStrings = originalLocalizedInfoPlistStrings
        self.originalHasUIRequiresFullScreenKey = originalHasUIRequiresFullScreenKey
        self.originalUIRequiresFullScreen = originalUIRequiresFullScreen
        self.originalIPadOrientations = originalIPadOrientations
        self.originalHasProMotionKey = originalHasProMotionKey
        self.originalProMotionValue = originalProMotionValue
        self.unityUUID = unityUUID
        self.unityTextSize = unityTextSize
        self.unityTextSHA256 = unityTextSHA256
        self.unityFrameworkSHA256 = unityFrameworkSHA256
        self.mainExecutableSHA256 = mainExecutableSHA256
        self.originalFrameworkNames = originalFrameworkNames
        self.kitRevision = kitRevision
        self.addedOverlayEntries = addedOverlayEntries
        self.appliedIconMode = appliedIconMode
        self.appliedOutputBundleID = appliedOutputBundleID
        self.appliedDisplayName = appliedDisplayName
        self.appliedIPadMultitasking = appliedIPadMultitasking
        self.appliedSideloadlyCompatibility = appliedSideloadlyCompatibility
        self.appliedPureChannelOnly = appliedPureChannelOnly
    }

    public func encodeToBinaryPlistData() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            return try encoder.encode(self)
        } catch {
            throw PatchError.invalidPatchedMetadata("生成修补凭证 \(Self.fileName) 失败：\(error.localizedDescription)")
        }
    }

    public static func decode(from data: Data) throws -> PatchReceipt {
        let decoder = PropertyListDecoder()
        return try decoder.decode(PatchReceipt.self, from: data)
    }
}

/// Verified modification provenance of an input IPA discovered during Entry 1 inspection.
public enum HostPatchProvenance: Sendable, Hashable, Codable {
    /// Clean unmodified host IPA (no self-patch receipt or foreign modifications detected).
    case cleanOfficial
    /// Patched by this tool with an integrity-verified `ABPatchReceipt.plist` (lossless re-patching).
    case selfPatchedWithReceipt(previousRevision: String, receipt: PatchReceipt)
    /// Patched by an earlier build of this tool before `ABPatchReceipt.plist` existed (verified via
    /// `ABPackagingRevision`, bundled bridge/config files, and clean Mach-O load-command audit).
    case selfPatchedLegacy(previousRevision: String)
    /// Contains third-party injected dylibs/frameworks or post-patch binary tampering; must be rejected.
    case foreignModified(reason: String, suspiciousItems: [String])

    public var isVerifiedSelfPatched: Bool {
        switch self {
        case .selfPatchedWithReceipt, .selfPatchedLegacy:
            return true
        case .cleanOfficial, .foreignModified:
            return false
        }
    }

    public var isForeignModified: Bool {
        if case .foreignModified = self { return true }
        return false
    }

    public var previousRevision: String? {
        switch self {
        case .selfPatchedWithReceipt(let rev, _), .selfPatchedLegacy(let rev):
            return rev
        case .cleanOfficial, .foreignModified:
            return nil
        }
    }

    public var receipt: PatchReceipt? {
        if case .selfPatchedWithReceipt(_, let receipt) = self {
            return receipt
        }
        return nil
    }

    public var userFacingStatusLabel: String {
        switch self {
        case .cleanOfficial:
            return "原版纯净包"
        case .selfPatchedWithReceipt(let rev, _):
            return "本工具已修补（\(rev) · 支持无损重打）"
        case .selfPatchedLegacy(let rev):
            return "本工具旧版修补（\(rev) · 支持升级重打）"
        case .foreignModified:
            return "检测到第三方修改/注入"
        }
    }
}

/// Strict allowlist/denylist binary & bundle auditor separating clean official IPAs,
/// our own self-patched IPAs, and third-party modified/tampered IPAs.
enum HostProvenanceAuditor {
    static let officialArknightsBundleID = "com.hypergryph.arknights"
    static let expectedBridgeLoadPath = "@executable_path/Frameworks/ABLoginBridge.dylib"

    static let receiptVersionInfoPlistKey = "ABPatchReceiptVersion"

    private static let allowedOwnDylibNames: Set<String> = [
        "ABLoginBridge.dylib",
        "ABSDKCarrier.dylib",
        "ABSDKRecovered.dylib",
    ]

    /// Unambiguous tweak/jailbreak tokens safe for substring matching.
    private static let unambiguousTweakSubstrings: [String] = [
        "cydiasubstrate",
        "mobilesubstrate",
        "ellekit",
        "libhooker",
        "fridagadget",
        "igamegod",
        "dlginject",
        "satella",
        "cephei",
        "alderis",
    ]

    /// Short/generic tweak names matched ONLY against exact file stems or delimiter-bounded components
    /// so benign future official frameworks (e.g. `Trigger`, `Flexible`, `ShadowRenderer`, `Dispose`) are never falsely flagged.
    private static let exactStemTweakNames: Set<String> = [
        "igg",
        "spos",
        "flex",
        "shadow",
        "orion",
        "frida",
        "substrate",
        "substitute",
    ]

    static func matchesForbiddenTweakName(_ rawName: String) -> Bool {
        var stem = rawName.lowercased()
        if stem.hasSuffix(".framework") {
            stem = String(stem.dropLast(".framework".count))
        } else if stem.hasSuffix(".dylib") {
            stem = String(stem.dropLast(".dylib".count))
        }
        guard !stem.isEmpty else { return false }

        if unambiguousTweakSubstrings.contains(where: { stem.contains($0) }) {
            return true
        }
        let noLibStem = stem.hasPrefix("lib") ? String(stem.dropFirst(3)) : stem
        if exactStemTweakNames.contains(stem) || exactStemTweakNames.contains(noLibStem) {
            return true
        }
        let tokens = stem.split { ch in ch == "-" || ch == "_" || ch == "." }
        for tokenSub in tokens {
            let tok = String(tokenSub)
            let noLibTok = tok.hasPrefix("lib") ? String(tok.dropFirst(3)) : tok
            if exactStemTweakNames.contains(tok) || exactStemTweakNames.contains(noLibTok) {
                return true
            }
        }
        return false
    }

    /// Returns sorted top-level `Frameworks/<Name>.framework` directory names inside the app bundle.
    static func embeddedFrameworkNames(entryNames: [String], appRoot: String) -> [String] {
        let prefix = appRoot + "Frameworks/"
        var names: Set<String> = []
        for entry in entryNames where entry.hasPrefix(prefix) {
            let rest = entry.dropFirst(prefix.count)
            if let firstComp = rest.split(separator: "/").first, firstComp.hasSuffix(".framework") {
                names.insert(String(firstComp))
            }
        }
        return names.sorted()
    }

    /// Returns `true` when `ABPackagingRevision` belongs to a bridge-carrier revision (`r10+`) that is
    /// guaranteed to emit `ABPatchReceipt.plist`, preventing silent downgrade to `.selfPatchedLegacy` if deleted.
    static func isRevisionExpectedToCarryReceipt(_ revision: String) -> Bool {
        guard let range = revision.range(of: "-bridge-carrier-r") else {
            return false
        }
        let suffix = revision[range.upperBound...]
        let digits = suffix.prefix(while: \.isNumber)
        if let revNum = Int(digits), revNum >= 10 {
            return true
        }
        return false
    }

    /// Returns any suspicious third-party `.dylib` files or known tweak `.framework` directories in the `.app` bundle.
    static func auditBundleEntries(entryNames: [String], appRoot: String) -> [String] {
        var suspicious: Set<String> = []

        for name in entryNames where name.hasPrefix(appRoot) {
            let rel = String(name.dropFirst(appRoot.count))
            if rel.isEmpty { continue }

            // 1. Audit any `.dylib` file inside the bundle.
            if rel.hasSuffix(".dylib") {
                let fileName = URL(fileURLWithPath: rel).lastPathComponent
                let inFrameworksRoot = (rel == "Frameworks/\(fileName)")
                let isAppleSwiftRuntime = inFrameworksRoot && fileName.hasPrefix("libswift")
                let isAllowedOwn = inFrameworksRoot && allowedOwnDylibNames.contains(fileName)
                if !isAllowedOwn && !isAppleSwiftRuntime {
                    suspicious.insert(rel)
                }
                continue
            }

            // 2. Audit embedded `.framework` directory names against well-known jailbreak/tweak frameworks.
            let components = rel.split(separator: "/")
            for comp in components where comp.hasSuffix(".framework") {
                if matchesForbiddenTweakName(String(comp)) {
                    suspicious.insert(String(comp))
                }
            }
        }

        return suspicious.sorted()
    }

    /// Audits dylib load paths (`LC_LOAD_DYLIB`, `LC_LOAD_WEAK_DYLIB`, `LC_REEXPORT_DYLIB`,
    /// `LC_LAZY_LOAD_DYLIB`, `LC_LOAD_UPWARD_DYLIB`) for any Mach-O binary inside the app bundle.
    /// Returns `(bridgeLoadCount, suspiciousLoadPaths)`.
    static func auditLoadCommands(
        dylibPaths: [String],
        binaryPath: String,
        isUnityFramework: Bool,
        appRoot: String,
        bundleEntrySet: Set<String>
    ) -> (bridgeLoadCount: Int, suspicious: [String]) {
        var bridgeCount = 0
        var suspicious: [String] = []
        let binaryDir = URL(fileURLWithPath: binaryPath).deletingLastPathComponent().path

        for path in dylibPaths {
            if path.hasPrefix("/System/Library/") || path.hasPrefix("/usr/lib/") {
                continue
            }

            if path == expectedBridgeLoadPath {
                if isUnityFramework {
                    bridgeCount += 1
                    if bridgeCount > 1 {
                        suspicious.append("重复注入 \(path)")
                    }
                } else {
                    suspicious.append("非预期位置加载 \(path)")
                }
                continue
            }

            let baseName = URL(fileURLWithPath: path).lastPathComponent
            if baseName == "ABLoginBridge.dylib" {
                suspicious.append("非标准桥接路径 \(path)")
                continue
            }

            let pathComponents = path.split(separator: "/").map(String.init)
            if pathComponents.contains(where: { matchesForbiddenTweakName($0) }) {
                suspicious.append(path)
                continue
            }

            // Allow Apple Swift runtime compatibility dylibs if present.
            if path.hasPrefix("@rpath/libswift") && path.hasSuffix(".dylib") {
                continue
            }

            // Allow legitimate bundled `@rpath/<Name>.framework/...` or `@executable_path/Frameworks/<Name>.framework/...`
            // only when the target binary actually exists inside `Frameworks/` and is not a forbidden tweak framework.
            if path.contains(".framework/") {
                let relativeInFrameworks: String?
                if path.hasPrefix("@rpath/") {
                    relativeInFrameworks = String(path.dropFirst("@rpath/".count))
                } else if path.hasPrefix("@executable_path/Frameworks/") {
                    relativeInFrameworks = String(path.dropFirst("@executable_path/Frameworks/".count))
                } else {
                    relativeInFrameworks = nil
                }
                if let sub = relativeInFrameworks,
                   bundleEntrySet.contains(appRoot + "Frameworks/" + sub) {
                    continue
                }
            }

            // Allow legitimate `@loader_path/` references resolving to a non-dylib bundled framework binary.
            if path.hasPrefix("@loader_path/"), !path.hasSuffix(".dylib") {
                let rel = String(path.dropFirst("@loader_path/".count))
                let resolved = URL(fileURLWithPath: binaryDir).appendingPathComponent(rel).standardizedFileURL.path
                let normalized = resolved.hasPrefix("/") ? String(resolved.dropFirst()) : resolved
                if normalized.hasPrefix(appRoot), bundleEntrySet.contains(normalized) {
                    continue
                }
            }

            // Any other non-system dylib / injected path is treated as foreign modification.
            suspicious.append(path)
        }

        return (bridgeCount, suspicious)
    }
}
