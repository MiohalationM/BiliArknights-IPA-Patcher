import Foundation
import IPAPatcherCore

enum CLICommand {
    static func run() -> Int32 {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let subcommand = args.first else {
            printUsage()
            return 2
        }

        do {
            switch subcommand {
            case "verify-kit":
                let engine = try IPAPatcherEngine.builtInDefault()
                let kits = try engine.verifyConfiguredKits()
                for kit in kits {
                    print("OK: \(kit.manifest.revision) | manifest=\(kit.manifestSHA256) | payload=\(kit.payloadZipSHA256) | entries=\(kit.payloadEntryCount)")
                }
                return 0

            case "inspect":
                guard args.count >= 2 else {
                    fputs("Usage: ipa-patcher-cli inspect <ipa-path>\n", stderr)
                    return 2
                }
                let url = URL(fileURLWithPath: args[1])
                let profile = try HostInspector().inspect(ipaURL: url, options: .default)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(profile)
                print(String(decoding: data, as: UTF8.self))
                return 0

            case "self-check":
                guard args.count >= 2 else {
                    fputs("Usage: ipa-patcher-cli self-check <ipa-path>\n", stderr)
                    return 2
                }
                let engine = try IPAPatcherEngine.builtInDefault()
                let url = URL(fileURLWithPath: args[1])
                let (host, report) = try engine.selfCheckAutoResolver(ipaURL: url)
                let statusStr = report.isConfirmedCompatible ? "CONFIRMED" : "UNVERIFIED"
                print("SELF-CHECK [\(statusStr)]: \(host.version) (build \(host.build)) | IL2CPP v\(report.metadataVersion) (\(String(format: "%.2fs", report.durationSeconds)))")
                for reason in report.unverifiedReasons {
                    print("  [UNVERIFIED] \(reason)")
                }
                for item in report.items {
                    let mark = item.rva > 0 ? "OK" : "MISS"
                    print("  [\(mark)] \(item.key) = \(IL2CPPOffsetSet.hexString(item.rva)) (\(item.strategy))")
                }
                if let profile = report.profile {
                    print("  unityUUID = \(profile.unityUUID)")
                    if let textSize = profile.unityTextSize, let textSHA = profile.unityTextSHA256 {
                        print("  unityTextSize = \(IL2CPPOffsetSet.hexString(textSize))")
                        print("  unityTextSHA256 = \(textSHA)")
                    }
                    if let fo = profile.fieldOffsets {
                        print("  fieldOffsets:")
                        print("    sdkInterfaceInstance = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkInterfaceInstance)))")
                        print("    sdkInterfaceIsNativePlugin = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkInterfaceIsNativePlugin)))")
                        print("    sdkInterfaceSDKMeta = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkInterfaceSDKMeta)))")
                        print("    sdkExternalToolsInstance = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkExternalToolsInstance)))")
                        print("    sdkExternalToolsPlugin = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkExternalToolsPlugin)))")
                        print("    networkerOverrideConfigs = \(IL2CPPOffsetSet.hexString(UInt64(fo.networkerOverrideConfigs)))")
                        print("    sdkMetaAppID = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkMetaAppID)))")
                        print("    sdkMetaAppKey = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkMetaAppKey)))")
                        print("    sdkMetaChannel = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkMetaChannel)))")
                        print("    sdkMetaWorldId = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkMetaWorldId)))")
                        print("    sdkMetaExtension = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkMetaExtension)))")
                        print("    sdkMetaAppCode = \(IL2CPPOffsetSet.hexString(UInt64(fo.sdkMetaAppCode)))")
                    }
                }
                return report.isConfirmedCompatible ? 0 : 1

            case "match":
                guard args.count >= 2 else {
                    fputs("Usage: ipa-patcher-cli match <ipa-path> [--profile <path>] [--no-auto]\n", stderr)
                    return 2
                }
                let engine = try IPAPatcherEngine.builtInDefault()
                let url = URL(fileURLWithPath: args[1])
                let parsed = try parseFlags(Array(args.dropFirst(2)))
                let kits = try engine.verifyConfiguredKits()
                let session = try engine.openInputSession(at: url)
                let profile = try engine.inspectHost(session: session)
                let result = try engine.matchCompatibility(
                    for: profile,
                    verifiedKits: kits,
                    customProfiles: parsed.customProfiles,
                    options: parsed.options,
                    sourceIPAURL: url,
                    inputSession: session
                )
                switch result {
                case .matched(let config):
                    print("MATCHED [\(config.adaptationMode.rawValue)]: \(config.effectiveRevision) for \(profile.bundleID) \(profile.version) (build \(profile.build))")
                    return 0
                case .incompatible(let report):
                    fputs("INCOMPATIBLE: \(report.summaryText)\n", stderr)
                    for item in report.mismatches {
                        fputs("  - [\(item.fieldLabel)] expected=\(item.expected) actual=\(item.actual) (\(item.detail))\n", stderr)
                    }
                    return 1
                }

            case "patch":
                guard args.count >= 3 else {
                    fputs("Usage: ipa-patcher-cli patch <input-ipa> <output-dir> [--bundle-id <id>] [--display-name <name>] [--original-icon | --custom-icon <image-path> [--custom-icon-badge]] [--pure-channel-only] [--ipad-multitasking] [--sideloadly-compatibility] [--profile <path>] [--no-auto] [--force]\n", stderr)
                    return 2
                }
                let engine = try IPAPatcherEngine.builtInDefault()
                let inputURL = URL(fileURLWithPath: args[1])
                let outputDir = URL(fileURLWithPath: args[2])
                let parsed = try parseFlags(Array(args.dropFirst(3)))
                let loadedKits = try engine.loadAndVerifyConfiguredKits()
                let kits = loadedKits.map(\.verifiedKit)
                let session = try engine.openInputSession(at: inputURL)
                let profile = try engine.inspectHost(session: session)
                let match = try engine.matchCompatibility(
                    for: profile,
                    verifiedKits: kits,
                    customProfiles: parsed.customProfiles,
                    options: parsed.options,
                    sourceIPAURL: inputURL,
                    inputSession: session
                )
                guard case .matched(let config) = match else {
                    if case .incompatible(let report) = match {
                        fputs("STOP: \(report.summaryText)\n", stderr)
                    }
                    return 1
                }
                let matchedPreloaded = loadedKits.first { $0.verifiedKit.profile == config.profile }
                let result = try engine.applyPatch(
                    configuration: config,
                    sourceIPAURL: inputURL,
                    workingDirectory: outputDir,
                    options: parsed.options,
                    inputSession: session,
                    preloadedKit: matchedPreloaded,
                    overwriteExistingOutput: parsed.overwriteExisting
                )
                print("SUCCESS [\(result.adaptationMode.rawValue) | icon=\(result.iconMode.rawValue)]: \(result.outputURL.path)")
                print("Size: \(result.outputBytes) bytes")
                print("Bundle ID: \(result.outputBundleID)")
                if let displayName = result.outputDisplayName {
                    print("Display Name: \(displayName)")
                }
                if result.enabledIPadMultitasking {
                    print("iPad Multitasking: enabled")
                }
                if result.pureChannelOnly {
                    print("Mode: pure-channel-only (zero enhancement hooks)")
                }
                print("Preserved: \(result.preservedSourceFiles), Modified: \(result.modifiedEntries.count), Added: \(result.addedEntries.count), Removed: \(result.removedEntries.count)")
                return 0

            default:
                printUsage()
                return 2
            }
        } catch {
            fputs("ERROR: \(error.localizedDescription)\n", stderr)
            return 2
        }
    }

    private struct ParsedFlags {
        var customProfiles: [RuntimeOffsetProfile] = []
        var options = PatchOptions.default
        var overwriteExisting = false
    }

    private static func parseFlags(_ flags: [String]) throws -> ParsedFlags {
        var parsed = ParsedFlags()
        var idx = 0
        while idx < flags.count {
            let f = flags[idx]
            if f == "--original-icon" {
                parsed.options.applyCustomBiliIcons = false
                parsed.options.customIconImageData = nil
            } else if f == "--custom-icon" {
                guard idx + 1 < flags.count else {
                    throw PatchError.invalidCustomIcon("参数 --custom-icon 缺少图片路径")
                }
                let imgData = try Data(contentsOf: URL(fileURLWithPath: flags[idx + 1]))
                try AppIconGenerator.validateImageData(imgData)
                parsed.options.customIconImageData = imgData
                idx += 1
            } else if f == "--custom-icon-badge" {
                parsed.options.overlayBiliBadgeOnCustomIcon = true
            } else if f == "--display-name" {
                guard idx + 1 < flags.count, PatchOptions.isValidCustomDisplayName(flags[idx + 1]) else {
                    throw PatchError.invalidCustomDisplayName
                }
                idx += 1
                parsed.options.customDisplayName = flags[idx]
            } else if f == "--pure-channel-only" {
                parsed.options.pureChannelOnly = true
            } else if f == "--ipad-multitasking" {
                parsed.options.enableIPadMultitasking = true
            } else if f == "--sideloadly-compatibility" {
                parsed.options.sideloadlyCompatibility = true
            } else if f == "--bundle-id" {
                guard idx + 1 < flags.count, PatchOptions.isValidOutputBundleID(flags[idx + 1]) else {
                    throw PatchError.invalidOutputBundleID
                }
                idx += 1
                parsed.options.outputBundleID = flags[idx]
            } else if f == "--no-auto" {
                parsed.options.enableAutoAdaptation = false
            } else if f == "--force" {
                parsed.overwriteExisting = true
            } else if f == "--profile" {
                guard idx + 1 < flags.count else {
                    throw PatchError.invalidCustomProfile("参数 --profile 缺少文件路径")
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: flags[idx + 1]))
                parsed.customProfiles.append(try RuntimeOffsetProfile.decode(from: data))
                idx += 1
            } else {
                throw PatchError.invalidCustomProfile("未知命令行参数：\(f)")
            }
            idx += 1
        }
        return parsed
    }

    private static func printUsage() {
        fputs(
            """
            Usage:
              ipa-patcher-cli verify-kit
              ipa-patcher-cli inspect <ipa-path>
              ipa-patcher-cli self-check <ipa-path>
              ipa-patcher-cli match <ipa-path> [--profile <json/plist>] [--no-auto]
              ipa-patcher-cli patch <input-ipa> <output-dir> [--bundle-id <id>] [--display-name <name>] [--original-icon | --custom-icon <image-path> [--custom-icon-badge]] [--pure-channel-only] [--ipad-multitasking] [--sideloadly-compatibility] [--profile <json/plist>] [--no-auto] [--force]
            """,
            stderr
        )
    }
}

exit(CLICommand.run())
