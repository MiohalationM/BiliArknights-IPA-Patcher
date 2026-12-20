import CryptoKit
import Foundation
import Zip64Kit

/// Entry 3: Complete Preflight Verification, Unified Single-Pass Streaming Repackaging, and Output Verification.
public struct PatchApplicator: Sendable {
    public init() {}

    /// Strips original store/signature metadata that should not remain in an unsigned output IPA.
    public static func shouldStripEntry(_ name: String) -> Bool {
        if !name.hasPrefix("Payload/") {
            return true
        }
        let parts = name.split(separator: "/")
        if parts.contains("SC_Info") || parts.contains("_CodeSignature") {
            return true
        }
        if name.hasSuffix("/embedded.mobileprovision") {
            return true
        }
        return false
    }

    /// Sanitizes an untrusted IPA `version` or `build` string into a safe single-component filename token,
    /// rejecting path separators (`/` / `\`), `..` traversal, and control characters.
    public static func sanitizeFilenameToken(_ raw: String, fallback: String) -> String {
        let filtered = raw.unicodeScalars.map { scalar -> Character in
            let v = scalar.value
            let isAlnum = (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
            let isSafePunct = (v == 0x2E || v == 0x2D || v == 0x5F) // . - _
            return (isAlnum || isSafePunct) ? Character(scalar) : "_"
        }
        var token = String(filtered)
        while token.contains("..") {
            token = token.replacingOccurrences(of: "..", with: "_")
        }
        token = token.trimmingCharacters(in: CharacterSet(charactersIn: "._"))
        if token.isEmpty {
            return fallback
        }
        return String(token.prefix(32))
    }

    public static func makeSafeExportFilename(
        version: String,
        build: String,
        applyCustomBiliIcons: Bool,
        sideloadlyCompatibility: Bool = false,
        replacementBundleID: String? = nil,
        iconMode: PatchIconMode? = nil
    ) -> String {
        _ = (applyCustomBiliIcons, sideloadlyCompatibility, iconMode)
        let safeVer = sanitizeFilenameToken(version, fallback: "unknown")
        let safeBuild = sanitizeFilenameToken(build, fallback: "0")
        let bundleTag = replacementBundleID.map { bundleID in
            let normalizedID = bundleID.lowercased()
            if normalizedID == PatchOptions.coexistenceBundleID.lowercased() {
                return "-coexist"
            }
            if PatchOptions.isValidOutputBundleID(normalizedID), normalizedID.utf8.count <= 80 {
                return "-\(normalizedID)"
            }
            let prefix = sanitizeFilenameToken(normalizedID, fallback: "bundle")
            let digest = SHA256.hash(data: Data(normalizedID.utf8)).hexString.prefix(12)
            return "-\(prefix)-\(digest)"
        } ?? ""
        let candidate = "Arknights-\(safeVer)-b\(safeBuild)\(bundleTag)-bili.ipa"
        // Extra defense: enforce single path component.
        assert(!candidate.contains("/") && !candidate.contains("\\") && !candidate.contains(".."))
        return candidate
    }

    public func apply(
        configuration: MatchedPatchConfiguration,
        sourceIPAURL: URL,
        workingDirectory: URL,
        options: PatchOptions = .default,
        inputSession: PatchInputSession? = nil,
        preloadedKit: LoadedVerifiedKit? = nil,
        overwriteExistingOutput: Bool = false,
        onProgress: (@Sendable (PatchProgress) -> Void)? = nil
    ) throws -> PatchExecutionResult {
        let startTime = Date()
        try Task.checkCancellation()
        if let outputBundleID = options.outputBundleID, !PatchOptions.isValidOutputBundleID(outputBundleID) {
            throw PatchError.invalidOutputBundleID
        }
        let normalizedDisplayName = PatchOptions.normalizedDisplayName(options.customDisplayName)
        if let displayName = normalizedDisplayName, !PatchOptions.isValidCustomDisplayName(displayName) {
            throw PatchError.invalidCustomDisplayName
        }

        // Step A: Reuse pre-verified kit overlay when supplied by the same pipeline invocation,
        // avoiding redundant decompression & SHA-256 hashing of all 200+ payload entries.
        let loadedKit: LoadedVerifiedKit
        if let preloadedKit,
           preloadedKit.verifiedKit.profile == configuration.profile,
           preloadedKit.verifiedKit.manifestSHA256 == configuration.verifiedKit.manifestSHA256 {
            onProgress?(
                PatchProgress(
                    stage: .preflightValidating,
                    fractionCompleted: 0.05,
                    detailMessage: "正在准备补丁组件…"
                )
            )
            loadedKit = preloadedKit
        } else {
            onProgress?(
                PatchProgress(
                    stage: .preflightValidating,
                    fractionCompleted: 0.05,
                    detailMessage: "正在校验并加载补丁组件…"
                )
            )
            let verifier = KitIntegrityVerifier()
            loadedKit = try verifier.loadAndVerifyOverlay(profile: configuration.profile)
        }
        let manifest = loadedKit.verifiedKit.manifest

        // Step B: Reuse scoped read-only session (single FD & cached UnityFramework) or open read-only once.
        onProgress?(
            PatchProgress(
                stage: .preflightValidating,
                fractionCompleted: 0.20,
                detailMessage: "正在检查安装包版本与砸壳状态…"
            )
        )
        let session: PatchInputSession
        if let provided = inputSession,
           provided.sourceURL.standardizedFileURL == sourceIPAURL.standardizedFileURL {
            session = provided
        } else {
            session = try PatchInputSession(ipaURL: sourceIPAURL)
        }
        let sourceReader = session.reader

        let freshHostProfile: HostIPAProfile
        if let cachedProfile = session.hostProfile {
            freshHostProfile = cachedProfile
        } else {
            freshHostProfile = try HostInspector().inspect(session: session, options: .default)
        }

        if case .foreignModified(let reason, let items) = freshHostProfile.patchProvenance {
            throw PatchError.foreignModifiedIPA(reason: reason, items: items)
        }
        let isSelfRepatch = freshHostProfile.patchProvenance.isVerifiedSelfPatched
        let previousReceipt = freshHostProfile.patchProvenance.receipt
        let isLegacySelfRepatch = isSelfRepatch && (previousReceipt == nil)
        let previousRevision = freshHostProfile.patchProvenance.previousRevision

        let matcher = CompatibilityMatcher()
        let preflightMismatches: [CompatibilityMismatch]
        switch configuration.adaptationMode {
        case .builtInVerified:
            throw PatchError.invalidCustomProfile("已停用旧版静态基准模式，请使用自动适配或显式偏移配置")
        case .manualCustomProfile, .autoResolved:
            guard let rtProfile = configuration.runtimeOffsetProfile else {
                throw PatchError.invalidCustomProfile("缺少对应的运行时偏移配置文件")
            }
            try rtProfile.validate()
            if configuration.adaptationMode == .autoResolved,
               let report = configuration.autoResolutionReport,
               !report.isConfirmedCompatible {
                throw PatchError.autoResolutionFailed("自动定位尚未确认 ABI 兼容，已禁止写入输出")
            }
            preflightMismatches = matcher.evaluateRuntimeProfileMismatches(
                host: freshHostProfile,
                profile: rtProfile,
                expectedAppRoot: manifest.appRoot
            )
        }

        if !preflightMismatches.isEmpty {
            if freshHostProfile.isEncrypted {
                throw PatchError.encryptedHostIPA(binaries: freshHostProfile.encryptedBinaryPaths)
            }
            throw PatchError.incompatibleHost(
                IncompatibilityReport(
                    actualBundleID: freshHostProfile.bundleID,
                    actualVersion: freshHostProfile.version,
                    actualBuild: freshHostProfile.build,
                    actualAppRoot: freshHostProfile.appRoot,
                    isEncrypted: freshHostProfile.isEncrypted,
                    targetRevision: configuration.effectiveRevision,
                    targetVersion: configuration.runtimeOffsetProfile?.version ?? manifest.version,
                    targetBuild: configuration.runtimeOffsetProfile?.build ?? manifest.build,
                    mismatches: preflightMismatches
                )
            )
        }

        // Step C: Unified binary modification pipeline across built-in, manual, and auto modes.
        // Only read & modify host binaries that ACTUALLY require patching or dynamic injection;
        // unmodified host binaries remain zero-copy streaming passthrough!
        onProgress?(
            PatchProgress(
                stage: .preflightValidating,
                fractionCompleted: 0.50,
                detailMessage: "正在写入 B 服桥接组件…"
            )
        )
        var overlay = loadedKit.payloadOverlay
        let iconMode = options.effectiveIconMode

        switch iconMode {
        case .biliBadge:
            break
        case .original:
            let iconPrefix = manifest.appRoot + "ABAppIcon"
            for key in Array(overlay.keys) where key.hasPrefix(iconPrefix) && key.hasSuffix(".png") {
                overlay.removeValue(forKey: key)
            }
        case .customImage:
            let iconPrefix = manifest.appRoot + "ABAppIcon"
            for key in Array(overlay.keys) where key.hasPrefix(iconPrefix) && key.hasSuffix(".png") {
                overlay.removeValue(forKey: key)
            }
            guard let customIconData = options.customIconImageData else {
                throw PatchError.invalidCustomIcon("缺少自定义图标图片数据")
            }
            let generatedIcons = try AppIconGenerator.generateIconSet(
                from: customIconData,
                appRoot: manifest.appRoot,
                overlayBiliBadge: options.overlayBiliBadgeOnCustomIcon
            )
            for (iconPath, iconBytes) in generatedIcons {
                overlay[iconPath] = iconBytes
            }
        }

        if let rtProfile = configuration.runtimeOffsetProfile {
            let runtimePlistPath = manifest.appRoot + "ABRuntimeProfile.plist"
            let profileToBundle = options.pureChannelOnly ? rtProfile.strippingOptionalQoLOffsets() : rtProfile
            overlay[runtimePlistPath] = try profileToBundle.encodeToRuntimeProfilePlistData()
        }

        guard let dynSpec = manifest.dynamicDylibInjection else {
            throw PatchError.unsupportedManifestProfile("当前补丁底座不支持动态 Mach-O 注入")
        }

        let unityRelPath = manifest.appRoot + "Frameworks/UnityFramework.framework/UnityFramework"
        let binaryPath = dynSpec.targetBinary
        var hostModifiedPaths = Set<String>()
        var capturedUnityUUID: String = freshHostProfile.binary(at: unityRelPath)?.primaryUUID ?? ""
        var capturedUnityTextDigest: (size: UInt64, sha256: String)? = nil
        var capturedUnityFrameworkSHA256: String? = previousReceipt?.unityFrameworkSHA256

        do {
            try Task.checkCancellation()
            var raw: Data
            if binaryPath == unityRelPath {
                // Take unique ownership out of session cache to avoid ~200 MB CoW duplication during injection.
                raw = try session.takeUnityFrameworkData(at: binaryPath)
            } else {
                do {
                    raw = try sourceReader.readData(named: binaryPath)
                } catch is CancellationError {
                    throw CancellationError()
                } catch let zipError as ZipError {
                    throw PatchError.zipFailure(zipError)
                }
            }

            // Preflight-verify runtime offset alignment & Mach-O segment bounds for custom/auto profiles BEFORE writing output.
            if binaryPath == unityRelPath,
               let rtProfile = configuration.runtimeOffsetProfile {
                if capturedUnityUUID.isEmpty {
                    capturedUnityUUID = rtProfile.unityUUID
                }
                let offsetMismatches = MachOParser.validateRuntimeOffsets(rtProfile.il2cppOffsets, againstMachOData: raw)
                if !offsetMismatches.isEmpty {
                    throw PatchError.incompatibleHost(
                        IncompatibilityReport(
                            actualBundleID: freshHostProfile.bundleID,
                            actualVersion: freshHostProfile.version,
                            actualBuild: freshHostProfile.build,
                            actualAppRoot: freshHostProfile.appRoot,
                            isEncrypted: freshHostProfile.isEncrypted,
                            targetRevision: rtProfile.revision,
                            targetVersion: rtProfile.version,
                            targetBuild: rtProfile.build,
                            mismatches: offsetMismatches
                        )
                    )
                }
            }

            if binaryPath == unityRelPath {
                if let prev = previousReceipt, let prevSize = prev.unityTextSize, let prevSHA = prev.unityTextSHA256 {
                    capturedUnityTextDigest = (prevSize, prevSHA)
                } else {
                    capturedUnityTextDigest = MachOParser.extractPrimaryTextDigest(data: raw)
                }
            }

            // Preflight-verify optional `__TEXT.__text` digest for custom/auto profiles BEFORE injecting or writing output.
            if binaryPath == unityRelPath,
               let rtProfile = configuration.runtimeOffsetProfile,
               let expectedTextSize = rtProfile.unityTextSize,
               let expectedTextSHA = rtProfile.unityTextSHA256 {
                let actualDigest = capturedUnityTextDigest ?? MachOParser.extractPrimaryTextDigest(data: raw)
                let sizeOK = actualDigest?.size == expectedTextSize
                let shaOK = actualDigest?.sha256 == expectedTextSHA.lowercased()
                if !sizeOK || !shaOK {
                    let expectedDesc = "\(IL2CPPOffsetSet.hexString(expectedTextSize)) / \(expectedTextSHA.prefix(16))…"
                    let actualDesc: String = {
                        if let actualDigest {
                            return "\(IL2CPPOffsetSet.hexString(actualDigest.size)) / \(actualDigest.sha256.prefix(16))…"
                        }
                        return "未找到有效的 __TEXT.__text 代码段"
                    }()
                    let mismatch = CompatibilityMismatch(
                        kind: .binaryTextDigest,
                        fieldLabel: "代码段指纹 · UnityFramework __text",
                        expected: expectedDesc,
                        actual: actualDesc,
                        detail: "配置文件中声明的 unityTextSize / unityTextSHA256 与宿主 UnityFramework 实际代码段不一致，继续导出会在启动游戏时被桥接安全检查拒绝。请更新配置文件的代码段指纹，或同时省略这两项以仅按 UUID 校验。"
                    )
                    throw PatchError.incompatibleHost(
                        IncompatibilityReport(
                            actualBundleID: freshHostProfile.bundleID,
                            actualVersion: freshHostProfile.version,
                            actualBuild: freshHostProfile.build,
                            actualAppRoot: freshHostProfile.appRoot,
                            isEncrypted: freshHostProfile.isEncrypted,
                            targetRevision: rtProfile.revision,
                            targetVersion: rtProfile.version,
                            targetBuild: rtProfile.build,
                            mismatches: [mismatch]
                        )
                    )
                }
            }

            if isSelfRepatch {
                // Verified self-patched IPA already has `@executable_path/Frameworks/ABLoginBridge.dylib`
                // injected once into UnityFramework; preserve it as zero-copy ZIP passthrough without re-injecting.
                let loadedPaths = try MachODylibInjector.loadedDylibPaths(in: raw, binaryPath: binaryPath)
                let bridgeMatches = loadedPaths.filter { $0 == dynSpec.dylibLoadPath }
                guard bridgeMatches.count == 1 else {
                    throw PatchError.foreignModifiedIPA(
                        reason: "二次修补校验失败：UnityFramework 中桥接加载命令数量异常",
                        items: bridgeMatches
                    )
                }
            } else {
                _ = try MachODylibInjector.injectInPlace(
                    dylibLoadPath: dynSpec.dylibLoadPath,
                    into: &raw,
                    binaryPath: binaryPath
                )
                overlay[binaryPath] = raw
                hostModifiedPaths.insert(binaryPath)
            }
            if binaryPath == unityRelPath, capturedUnityFrameworkSHA256 == nil {
                capturedUnityFrameworkSHA256 = SHA256.hash(data: raw).hexString
            }
        }

        // Compute/reuse main executable SHA-256 for receipt tamper verification.
        let mainExecutableSHA256: String
        if let prev = previousReceipt {
            mainExecutableSHA256 = prev.mainExecutableSHA256
        } else {
            let mainExecData: Data
            do {
                mainExecData = try sourceReader.readData(named: freshHostProfile.mainExecutablePath)
            } catch is CancellationError {
                throw CancellationError()
            } catch let zipError as ZipError {
                throw PatchError.zipFailure(zipError)
            }
            mainExecutableSHA256 = SHA256.hash(data: mainExecData).hexString
        }

        // Ensure session cache is released before repackaging.
        session.releaseUnityCache()

        // Step D: Dynamically merge B-server delta into host Info.plist & verify metadata.
        onProgress?(
            PatchProgress(
                stage: .preflightValidating,
                fractionCompleted: 0.80,
                detailMessage: "正在更新游戏配置、包名与桌面图标…"
            )
        )
        let effectiveRevision = configuration.effectiveRevision
        let patchedInfoPath = manifest.appRoot + "Info.plist"
        let hostInfoData: Data
        do {
            hostInfoData = try sourceReader.readData(named: patchedInfoPath)
        } catch is CancellationError {
            throw CancellationError()
        } catch let zipError as ZipError {
            throw PatchError.zipFailure(zipError)
        }
        let originalHostInfoDict = (try? PropertyListSerialization.propertyList(
            from: hostInfoData, options: [], format: nil
        )) as? [String: Any] ?? [:]

        if overlay[patchedInfoPath] == nil {
            overlay[patchedInfoPath] = try HostInfoPlistPatcher.patch(
                hostInfoPlistData: hostInfoData,
                revision: effectiveRevision,
                expectedBundleID: manifest.bundleID,
                sourceBundleID: freshHostProfile.bundleID,
                applyCustomBiliIcons: iconMode != .original,
                customDisplayName: normalizedDisplayName,
                enableIPadMultitasking: options.enableIPadMultitasking,
                pureChannelOnly: options.pureChannelOnly,
                previousReceipt: previousReceipt,
                isLegacySelfRepatch: isLegacySelfRepatch
            )
        }

        // Capture/rewrite/restore localized `*.lproj/InfoPlist.strings`.
        var capturedOriginalLocalizedStrings = previousReceipt?.originalLocalizedInfoPlistStrings ?? [:]
        for path in sourceReader.entryNames where path.hasPrefix(manifest.appRoot) && !Self.shouldStripEntry(path) {
            let rel = String(path.dropFirst(manifest.appRoot.count))
            let parts = rel.split(separator: "/")
            guard parts.count == 2,
                  parts[0].hasSuffix(".lproj"),
                  parts[1] == "InfoPlist.strings" else {
                continue
            }
            try Task.checkCancellation()
            let stringsData: Data
            do {
                stringsData = try overlay[path] ?? sourceReader.readData(named: path)
            } catch is CancellationError {
                throw CancellationError()
            } catch let zipError as ZipError {
                throw PatchError.zipFailure(zipError)
            }
            if previousReceipt == nil {
                if isLegacySelfRepatch {
                    capturedOriginalLocalizedStrings[rel] = (try HostInfoPlistPatcher.rewriteLocalizedDisplayName(
                        in: stringsData,
                        displayName: "明日方舟"
                    )) ?? stringsData
                } else {
                    capturedOriginalLocalizedStrings[rel] = stringsData
                }
            }
            if let displayName = normalizedDisplayName {
                if let rewritten = try HostInfoPlistPatcher.rewriteLocalizedDisplayName(
                    in: stringsData,
                    displayName: displayName
                ) {
                    overlay[path] = rewritten
                }
            } else if let originalBytes = previousReceipt?.originalLocalizedInfoPlistStrings[rel] {
                overlay[path] = originalBytes
            } else if isSelfRepatch {
                if let restored = try HostInfoPlistPatcher.rewriteLocalizedDisplayName(
                    in: stringsData,
                    displayName: "明日方舟"
                ) {
                    overlay[path] = restored
                }
            }
        }

        guard let patchedInfoData = overlay[patchedInfoPath] else {
            throw PatchError.invalidPatchedMetadata("缺少补丁后的 \(patchedInfoPath)")
        }
        let patchedPlistObj = try PropertyListSerialization.propertyList(from: patchedInfoData, options: [], format: nil)
        guard var patchedInfo = patchedPlistObj as? [String: Any],
              (patchedInfo["CFBundleIdentifier"] as? String) == manifest.bundleID,
              patchedInfo["ABPackagingRevision"] != nil else {
            throw PatchError.invalidPatchedMetadata("补丁后 Info.plist 缺少 ABPackagingRevision 或包名不匹配")
        }
        let outputBundleID = options.outputBundleID ?? manifest.bundleID
        let changesBundleID = outputBundleID != manifest.bundleID
        let sourceBundleIDDiffersFromOutput = freshHostProfile.bundleID != outputBundleID
        if changesBundleID {
            patchedInfo["CFBundleIdentifier"] = outputBundleID
        }
        if sourceBundleIDDiffersFromOutput {
            for path in sourceReader.entryNames where path.hasPrefix(manifest.appRoot) && path != patchedInfoPath && !Self.shouldStripEntry(path) {
                guard path.hasSuffix(".appex/Info.plist") || path.hasSuffix(".app/Info.plist") else { continue }
                try Task.checkCancellation()
                let nestedData: Data
                do {
                    nestedData = try overlay[path] ?? sourceReader.readData(named: path)
                } catch let zipError as ZipError {
                    throw PatchError.zipFailure(zipError)
                }
                if let rewritten = try HostInfoPlistPatcher.rewriteEmbeddedBundleIDs(
                    in: nestedData, originalBundleID: freshHostProfile.bundleID, outputBundleID: outputBundleID
                ) {
                    overlay[path] = rewritten
                }
            }
        }
        if options.sideloadlyCompatibility {
            SideloadlyPlistCompatibility.addMetadata(to: &patchedInfo, bundleID: outputBundleID)
        }
        if changesBundleID || options.sideloadlyCompatibility {
            do {
                overlay[patchedInfoPath] = try PropertyListSerialization.data(
                    fromPropertyList: patchedInfo, format: .binary, options: 0
                )
            } catch {
                throw PatchError.invalidPatchedMetadata("序列化补丁后 Info.plist 失败：\(error.localizedDescription)")
            }
        }

        // Persist compact `ABPatchReceipt.plist` so future re-patching is 100% lossless and tamper-checked.
        let receiptPath = manifest.appRoot + PatchReceipt.fileName
        let patchOwnedOverlayEntries = overlay.keys.filter { key in
            key != patchedInfoPath
                && key != unityRelPath
                && !key.hasSuffix("/InfoPlist.strings")
                && !key.hasSuffix(".appex/Info.plist")
                && !key.hasSuffix(".app/Info.plist")
        }.sorted() + [receiptPath]

        let capturedFrameworkNames = previousReceipt?.originalFrameworkNames
            ?? HostProvenanceAuditor.embeddedFrameworkNames(
                entryNames: sourceReader.entryNames,
                appRoot: manifest.appRoot
            )

        let newReceipt: PatchReceipt
        if let prev = previousReceipt {
            newReceipt = PatchReceipt(
                originalBundleID: prev.originalBundleID,
                originalDisplayName: prev.originalDisplayName,
                originalBundleName: prev.originalBundleName,
                originalBundleIconsPlistData: prev.originalBundleIconsPlistData,
                originalBundleIconsIPadPlistData: prev.originalBundleIconsIPadPlistData,
                originalLocalizedInfoPlistStrings: prev.originalLocalizedInfoPlistStrings,
                originalHasUIRequiresFullScreenKey: prev.originalHasUIRequiresFullScreenKey,
                originalUIRequiresFullScreen: prev.originalUIRequiresFullScreen,
                originalIPadOrientations: prev.originalIPadOrientations,
                originalHasProMotionKey: prev.originalHasProMotionKey,
                originalProMotionValue: prev.originalProMotionValue,
                unityUUID: prev.unityUUID,
                unityTextSize: prev.unityTextSize,
                unityTextSHA256: prev.unityTextSHA256,
                unityFrameworkSHA256: capturedUnityFrameworkSHA256,
                mainExecutableSHA256: prev.mainExecutableSHA256,
                originalFrameworkNames: capturedFrameworkNames,
                kitRevision: effectiveRevision,
                addedOverlayEntries: Array(Set(patchOwnedOverlayEntries)).sorted(),
                appliedIconMode: iconMode,
                appliedOutputBundleID: outputBundleID,
                appliedDisplayName: normalizedDisplayName,
                appliedIPadMultitasking: options.enableIPadMultitasking,
                appliedSideloadlyCompatibility: options.sideloadlyCompatibility,
                appliedPureChannelOnly: options.pureChannelOnly
            )
        } else {
            let fallbackOrigIcons: [String: Any] = [
                "CFBundlePrimaryIcon": [
                    "CFBundleIconName": "AppIcon",
                    "CFBundleIconFiles": ["AppIcon60x60"],
                ]
            ]
            let fallbackOrigIconsIPad: [String: Any] = [
                "CFBundlePrimaryIcon": [
                    "CFBundleIconName": "AppIcon",
                    "CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"],
                ]
            ]
            let origIconsObj: Any? = {
                if let existing = originalHostInfoDict["CFBundleIcons"] {
                    if isLegacySelfRepatch && HostInfoPlistPatcher.iconDictReferencesABAppIcon(existing) {
                        return fallbackOrigIcons
                    }
                    return existing
                }
                return isLegacySelfRepatch ? fallbackOrigIcons : nil
            }()
            let origIconsIPadObj: Any? = {
                if let existing = originalHostInfoDict["CFBundleIcons~ipad"] {
                    if isLegacySelfRepatch && HostInfoPlistPatcher.iconDictReferencesABAppIcon(existing) {
                        return fallbackOrigIconsIPad
                    }
                    return existing
                }
                return isLegacySelfRepatch ? fallbackOrigIconsIPad : nil
            }()
            let origIconsData: Data? = origIconsObj.flatMap {
                try? PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0)
            }
            let origIconsIPadData: Data? = origIconsIPadObj.flatMap {
                try? PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0)
            }
            let origHasFullScreen = isLegacySelfRepatch ? true : (originalHostInfoDict["UIRequiresFullScreen"] != nil)
            let origFullScreen: Bool? = isLegacySelfRepatch ? true : (origHasFullScreen ? (originalHostInfoDict["UIRequiresFullScreen"] as? Bool) : nil)
            let origIPadOrients = !isLegacySelfRepatch ? (originalHostInfoDict["UISupportedInterfaceOrientations~ipad"] as? [String]) : nil
            let origHasProMotion = !isLegacySelfRepatch && (originalHostInfoDict["CADisableMinimumFrameDurationOnPhone"] != nil)
            let origProMotionVal: Bool? = origHasProMotion ? (originalHostInfoDict["CADisableMinimumFrameDurationOnPhone"] as? Bool) : nil
            newReceipt = PatchReceipt(
                originalBundleID: manifest.bundleID,
                originalDisplayName: isLegacySelfRepatch ? nil : (originalHostInfoDict["CFBundleDisplayName"] as? String),
                originalBundleName: isLegacySelfRepatch ? "明日方舟" : (originalHostInfoDict["CFBundleName"] as? String),
                originalBundleIconsPlistData: origIconsData,
                originalBundleIconsIPadPlistData: origIconsIPadData,
                originalLocalizedInfoPlistStrings: capturedOriginalLocalizedStrings,
                originalHasUIRequiresFullScreenKey: origHasFullScreen,
                originalUIRequiresFullScreen: origFullScreen,
                originalIPadOrientations: origIPadOrients,
                originalHasProMotionKey: origHasProMotion,
                originalProMotionValue: origProMotionVal,
                unityUUID: capturedUnityUUID,
                unityTextSize: capturedUnityTextDigest?.size,
                unityTextSHA256: capturedUnityTextDigest?.sha256,
                unityFrameworkSHA256: capturedUnityFrameworkSHA256,
                mainExecutableSHA256: mainExecutableSHA256,
                originalFrameworkNames: capturedFrameworkNames,
                kitRevision: effectiveRevision,
                addedOverlayEntries: Array(Set(patchOwnedOverlayEntries)).sorted(),
                appliedIconMode: iconMode,
                appliedOutputBundleID: outputBundleID,
                appliedDisplayName: normalizedDisplayName,
                appliedIPadMultitasking: options.enableIPadMultitasking,
                appliedSideloadlyCompatibility: options.sideloadlyCompatibility,
                appliedPureChannelOnly: options.pureChannelOnly
            )
        }
        overlay[receiptPath] = try newReceipt.encodeToBinaryPlistData()

        // When re-patching our own IPA, prune obsolete files from the prior patch that are not in the new overlay.
        var entriesToStripForRepatch = Set<String>()
        if isSelfRepatch {
            let iconPrefix = manifest.appRoot + "ABAppIcon"
            let legacyCarrierPath = manifest.appRoot + "Frameworks/ABSDKRecovered.dylib"
            let previousAddedSet = Set(previousReceipt?.addedOverlayEntries ?? [])
            for name in sourceReader.entryNames where overlay[name] == nil {
                if (name.hasPrefix(iconPrefix) && name.hasSuffix(".png"))
                    || name == legacyCarrierPath
                    || previousAddedSet.contains(name) {
                    entriesToStripForRepatch.insert(name)
                }
            }
        }

        for (path, raw) in overlay where hostModifiedPaths.contains(path) || path.hasSuffix(".dylib") {
            try Task.checkCancellation()
            let slices = try MachOParser.parseSlices(data: raw, binaryPath: path, includeSHA256: false)
            if slices.contains(where: \.isEncrypted) {
                throw PatchError.encryptedOutputBinary(path)
            }
        }

        var overlayExpectedSHA256: [String: String] = [:]
        overlayExpectedSHA256.reserveCapacity(overlay.count)
        for (path, data) in overlay {
            overlayExpectedSHA256[path] = SHA256.hash(data: data).hexString
        }

        // Step E: Prepare safe single-component final filename & isolated fixed temp `.partial` path.
        // Never overwrite an existing final output unless `overwriteExistingOutput == true` (and even then,
        // only atomically replace AFTER full output verification succeeds!).
        let suggestedFilename = Self.makeSafeExportFilename(
            version: freshHostProfile.version,
            build: freshHostProfile.build,
            applyCustomBiliIcons: iconMode != .original,
            sideloadlyCompatibility: options.sideloadlyCompatibility,
            replacementBundleID: changesBundleID ? outputBundleID : nil,
            iconMode: iconMode
        )
        let finalURL = workingDirectory.appendingPathComponent(suggestedFilename, isDirectory: false)
        guard finalURL.deletingLastPathComponent().standardizedFileURL == workingDirectory.standardizedFileURL else {
            throw PatchError.ioFailure("输出文件名包含非法路径层级：\(suggestedFilename)")
        }

        if FileManager.default.fileExists(atPath: finalURL.path) && !overwriteExistingOutput {
            throw PatchError.outputAlreadyExists(finalURL.path)
        }

        let partialURL = workingDirectory.appendingPathComponent(
            ".arknights-patch-\(UUID().uuidString).partial",
            isDirectory: false
        )
        guard sourceIPAURL.standardizedFileURL != finalURL.standardizedFileURL,
              sourceIPAURL.standardizedFileURL != partialURL.standardizedFileURL else {
            throw PatchError.ioFailure("输出路径不能与源 IPA 相同")
        }

        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)

        onProgress?(
            PatchProgress(
                stage: .preflightValidating,
                fractionCompleted: 1.0,
                detailMessage: "检查全部通过，即将开始打包…"
            )
        )

        // Step F: Single-pass streaming ZIP64 repackage into `.partial`.
        let writer: Zip64Writer
        do {
            writer = try Zip64Writer(url: partialURL)
        } catch let zipError as ZipError {
            throw PatchError.zipFailure(zipError)
        }

        var removedEntries: [String] = []
        var modifiedEntries: [String] = []
        var addedEntries: [String] = []
        var writtenNames = Set<String>()
        var unchangedFingerprints: [String: (crc32: UInt32, size: UInt64)] = [:]

        do {
            let sourceEntries = sourceReader.entries
            let totalBytesToCopy: UInt64 = sourceEntries.reduce(UInt64(0)) { acc, entry in
                if Self.shouldStripEntry(entry.name) || entriesToStripForRepatch.contains(entry.name) { return acc }
                if let overlayData = overlay[entry.name] { return acc &+ UInt64(overlayData.count) }
                return acc &+ entry.compressedSize
            } &+ overlay.reduce(UInt64(0)) { acc, kv in
                sourceReader.entry(named: kv.key) == nil ? acc &+ UInt64(kv.value.count) : acc
            }

            let totalSteps = sourceEntries.count + overlay.count
            var processedBytes: UInt64 = 0
            var processedCount = 0

            for original in sourceEntries {
                try Task.checkCancellation()
                let name = original.name

                if Self.shouldStripEntry(name) || entriesToStripForRepatch.contains(name) {
                    removedEntries.append(name)
                    processedCount += 1
                    continue
                }

                if let overlayData = overlay.removeValue(forKey: name) {
                    let written = try writer.writeDeflatedEntry(
                        name: name,
                        data: overlayData,
                        versionMadeBy: original.versionMadeBy,
                        externalAttributes: original.externalFileAttributes,
                        dosTime: original.dosTime,
                        dosDate: original.dosDate
                    )
                    if original.crc32 != written.crc32 || original.uncompressedSize != written.uncompressedSize {
                        modifiedEntries.append(name)
                    }
                    processedBytes &+= UInt64(overlayData.count)
                } else if original.isDirectory {
                    try writer.writeDirectoryEntry(
                        name: name,
                        versionMadeBy: original.versionMadeBy,
                        externalAttributes: original.externalFileAttributes,
                        dosTime: original.dosTime,
                        dosDate: original.dosDate
                    )
                } else {
                    try writer.copyRawEntry(from: sourceReader, entry: original) { delta in
                        processedBytes &+= delta
                        let frac = totalBytesToCopy > 0 ? min(0.99, Double(processedBytes) / Double(totalBytesToCopy)) : 0
                        onProgress?(
                            PatchProgress(
                                stage: .repackaging,
                                fractionCompleted: frac,
                                completedEntries: processedCount,
                                totalEntries: totalSteps,
                                processedBytes: processedBytes,
                                totalBytes: totalBytesToCopy,
                                detailMessage: "正在写入游戏资源：\(URL(fileURLWithPath: name).lastPathComponent)"
                            )
                        )
                    }
                    unchangedFingerprints[name] = (original.crc32, original.uncompressedSize)
                }

                writtenNames.insert(name)
                processedCount += 1

                if processedCount % 16 == 0 || processedCount == sourceEntries.count {
                    let frac = totalBytesToCopy > 0 ? min(0.95, Double(processedBytes) / Double(totalBytesToCopy)) : 0.5
                    onProgress?(
                        PatchProgress(
                            stage: .repackaging,
                            fractionCompleted: frac,
                            completedEntries: processedCount,
                            totalEntries: totalSteps,
                            processedBytes: processedBytes,
                            totalBytes: totalBytesToCopy,
                            detailMessage: "正在打包游戏文件（\(processedCount)/\(sourceEntries.count)）…"
                        )
                    )
                }
            }

            let newEntryNames = Set(overlay.keys).subtracting(writtenNames).sorted()
            // Emit explicit parent directory entries for newly added nested bundles/folders if not yet present.
            var missingParentDirs = Set<String>()
            for name in newEntryNames {
                let parts = name.split(separator: "/")
                if parts.count > 1 {
                    var prefix = ""
                    for component in parts.dropLast() {
                        prefix += component + "/"
                        if !writtenNames.contains(prefix) {
                            missingParentDirs.insert(prefix)
                        }
                    }
                }
            }
            for dirName in missingParentDirs.sorted() {
                try Task.checkCancellation()
                try writer.writeDirectoryEntry(name: dirName)
                writtenNames.insert(dirName)
            }

            for name in newEntryNames {
                try Task.checkCancellation()
                guard let data = overlay.removeValue(forKey: name) else { continue }
                let posixMode: UInt32 = name.hasSuffix(".dylib") ? 0o100755 : 0o100644
                try writer.writeDeflatedEntry(
                    name: name,
                    data: data,
                    versionMadeBy: ZipConstants.unixCreatorSystem | 45,
                    externalAttributes: posixMode << 16
                )
                addedEntries.append(name)
                writtenNames.insert(name)
                processedBytes &+= UInt64(data.count)
                processedCount += 1
            }

            // Release all remaining overlay buffers before full output verification.
            overlay.removeAll(keepingCapacity: false)

            onProgress?(
                PatchProgress(
                    stage: .repackaging,
                    fractionCompleted: 0.99,
                    completedEntries: writtenNames.count,
                    totalEntries: writtenNames.count,
                    processedBytes: processedBytes,
                    totalBytes: max(totalBytesToCopy, processedBytes),
                    detailMessage: "正在完成安装包封装…"
                )
            )
            try writer.finish()

            // Step G: Mandatory full output verification BEFORE exposing final file.
            // Scoped so `outReader` closes its file descriptor before atomic `moveItem`/`replaceItemAt`.
            onProgress?(
                PatchProgress(
                    stage: .verifyingOutput,
                    fractionCompleted: 0.02,
                    detailMessage: "正在核对成品安装包完整性…"
                )
            )
            let outputBytes: UInt64
            let totalVerifyEntries: Int
            var verifiedBytes: UInt64 = 0
            let totalVerifyBytes: UInt64

            do {
                let outReader = try Zip64Reader(url: partialURL)
                let expectedInventory = writtenNames.union(Set(overlayExpectedSHA256.keys))
                let actualInventory = Set(outReader.entryNames)
                guard actualInventory == expectedInventory else {
                    throw PatchError.outputVerificationFailed(
                        "输出条目清单不一致（期望 \(expectedInventory.count) 项，实际 \(actualInventory.count) 项）"
                    )
                }

                totalVerifyEntries = outReader.entries.count
                totalVerifyBytes = outReader.entries.reduce(UInt64(0)) { $0 &+ $1.uncompressedSize }

                for (idx, entry) in outReader.entries.enumerated() {
                    try Task.checkCancellation()

                    if let expectedHash = overlayExpectedSHA256[entry.name] {
                        var hasher = SHA256()
                        try outReader.streamDecompressedBuffer(entry: entry) { buffer in
                            hasher.update(bufferPointer: buffer)
                            verifiedBytes &+= UInt64(buffer.count)
                        }
                        let actualHash = hasher.finalize().hexString
                        guard actualHash == expectedHash else {
                            throw PatchError.outputVerificationFailed("补丁输出哈希不一致：\(entry.name)")
                        }
                    } else {
                        try outReader.streamDecompressedBuffer(entry: entry) { buffer in
                            verifiedBytes &+= UInt64(buffer.count)
                        }
                        if let expectedFP = unchangedFingerprints[entry.name] {
                            guard entry.crc32 == expectedFP.crc32 && entry.uncompressedSize == expectedFP.size else {
                                throw PatchError.outputVerificationFailed("保留资源发生意外变更：\(entry.name)")
                            }
                        }
                    }

                    if (idx + 1) % 16 == 0 || (idx + 1) == totalVerifyEntries {
                        let frac = totalVerifyBytes > 0
                            ? min(0.92, Double(verifiedBytes) / Double(totalVerifyBytes) * 0.92)
                            : (Double(idx + 1) / Double(max(1, totalVerifyEntries)) * 0.92)
                        onProgress?(
                            PatchProgress(
                                stage: .verifyingOutput,
                                fractionCompleted: frac,
                                completedEntries: idx + 1,
                                totalEntries: totalVerifyEntries,
                                processedBytes: verifiedBytes,
                                totalBytes: totalVerifyBytes,
                                detailMessage: "正在校验文件完整性（\(idx + 1)/\(totalVerifyEntries)）…"
                            )
                        )
                    }
                }

                outputBytes = outReader.fileSize
            }

            // Atomic commit `.partial` -> `finalURL` ONLY after 100% verification succeeds.
            try Task.checkCancellation()
            if FileManager.default.fileExists(atPath: finalURL.path) {
                if overwriteExistingOutput {
                    _ = try FileManager.default.replaceItemAt(finalURL, withItemAt: partialURL)
                } else {
                    throw PatchError.outputAlreadyExists(finalURL.path)
                }
            } else {
                try FileManager.default.moveItem(at: partialURL, to: finalURL)
            }

            onProgress?(
                PatchProgress(
                    stage: .verifyingOutput,
                    fractionCompleted: 1.0,
                    completedEntries: totalVerifyEntries,
                    totalEntries: totalVerifyEntries,
                    processedBytes: verifiedBytes,
                    totalBytes: totalVerifyBytes,
                    detailMessage: "全部校验通过，已可安全导出"
                )
            )

            return PatchExecutionResult(
                outputURL: finalURL,
                suggestedExportFilename: suggestedFilename,
                hostProfile: freshHostProfile,
                revision: effectiveRevision,
                outputBytes: outputBytes,
                preservedSourceFiles: unchangedFingerprints.count,
                modifiedEntries: modifiedEntries,
                addedEntries: addedEntries,
                removedEntries: removedEntries,
                zipCRCVerified: true,
                durationSeconds: Date().timeIntervalSince(startTime),
                adaptationMode: configuration.adaptationMode,
                appliedCustomBiliIcons: iconMode != .original,
                outputBundleID: outputBundleID,
                profileDisplayName: configuration.runtimeOffsetProfile?.name,
                generatedRuntimeProfile: configuration.adaptationMode == .autoResolved ? configuration.runtimeOffsetProfile : nil,
                iconMode: iconMode,
                outputDisplayName: normalizedDisplayName,
                enabledIPadMultitasking: options.enableIPadMultitasking,
                isRepatchOfSelfPatchedIPA: isSelfRepatch,
                previousPackagingRevision: previousRevision,
                pureChannelOnly: options.pureChannelOnly
            )
        } catch is CancellationError {
            writer.abortAndRemove()
            try? FileManager.default.removeItem(at: partialURL)
            throw CancellationError()
        } catch let zipError as ZipError {
            writer.abortAndRemove()
            try? FileManager.default.removeItem(at: partialURL)
            throw PatchError.zipFailure(zipError)
        } catch {
            writer.abortAndRemove()
            try? FileManager.default.removeItem(at: partialURL)
            throw error
        }
    }
}
