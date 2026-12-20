import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import IPAPatcherCore
import Zip64Kit

final class PatchApplicatorTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PatchApplicatorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testEndToEndDynamicInjectionCarrierKitAndBaselineUnityParity() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let loadedKits = try engine.loadAndVerifyConfiguredKits()
        let kits = loadedKits.map(\.verifiedKit)
        let manifest = kitCtx.manifest

        let inputIPA = tempDir.appendingPathComponent("arknights-2.8.01-synthetic.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: inputIPA, manifest: manifest)
        let originalInputSHA = try FileHasher.sha256Hex(of: inputIPA)

        let session = try engine.openInputSession(at: inputIPA)
        let host = try engine.inspectHost(session: session)
        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            customProfiles: [kitCtx.runtimeProfile],
            inputSession: session
        )
        guard case .matched(let config) = matchResult else {
            return XCTFail("Synthetic IPA should match synthetic carrier kit")
        }

        let swiftOutDir = tempDir.appendingPathComponent("swift-out", isDirectory: true)
        let result = try engine.applyPatch(
            configuration: config,
            sourceIPAURL: inputIPA,
            workingDirectory: swiftOutDir,
            inputSession: session,
            preloadedKit: loadedKits.first
        )

        // Cached UnityFramework buffer must be released after patching.
        XCTAssertNil(session.cachedUnityFrameworkData(at: "Payload/Arknights.app/Frameworks/UnityFramework.framework/UnityFramework"))

        // Original IPA untouched and zero `.partial` files left behind.
        XCTAssertEqual(try FileHasher.sha256Hex(of: inputIPA), originalInputSHA)
        let swiftDirContents = try FileManager.default.contentsOfDirectory(atPath: swiftOutDir.path)
        XCTAssertEqual(swiftDirContents, [result.suggestedExportFilename])
        XCTAssertTrue(result.zipCRCVerified)
        // Older pending exports carried a whole-IPA digest. Keep them restorable after its removal.
        let resultJSON = try JSONEncoder().encode(result)
        var legacyRecord = try XCTUnwrap(JSONSerialization.jsonObject(with: resultJSON) as? [String: Any])
        XCTAssertNil(legacyRecord["outputSHA256"])
        legacyRecord.removeValue(forKey: "outputBundleID")
        legacyRecord["outputSHA256"] = try FileHasher.sha256Hex(of: result.outputURL)
        let legacyJSON = try JSONSerialization.data(withJSONObject: legacyRecord)
        XCTAssertEqual(try JSONDecoder().decode(PatchExecutionResult.self, from: legacyJSON), result)
        XCTAssertEqual(result.removedEntries.count, 4)
        XCTAssertTrue(result.addedEntries.contains("Payload/Arknights.app/Frameworks/ABLoginBridge.dylib"))
        XCTAssertTrue(result.addedEntries.contains("Payload/Arknights.app/Frameworks/ABSDKCarrier.dylib"))
        XCTAssertTrue(result.addedEntries.contains("Payload/Arknights.app/ABRuntimeProfile.plist"))

        let swiftReader = try Zip64Reader(url: result.outputURL)

        // Verify explicit parent directory entries were emitted for newly added nested bundles.
        XCTAssertNotNil(swiftReader.entry(named: "Payload/Arknights.app/BLImages.bundle/"))
        XCTAssertNotNil(swiftReader.entry(named: "Payload/Arknights.app/GSCSDKResources.bundle/"))

        // Verify both added dylibs have executable Unix permissions `0o100755`.
        for dylib in [
            "Payload/Arknights.app/Frameworks/ABLoginBridge.dylib",
            "Payload/Arknights.app/Frameworks/ABSDKCarrier.dylib"
        ] {
            let entry = try XCTUnwrap(swiftReader.entry(named: dylib))
            XCTAssertEqual(entry.externalFileAttributes >> 16, 0o100755)
        }

        // Verify dynamically merged Info.plist preserved host keys & updated U8SDK to Bilibili.
        let patchedPlistData = try swiftReader.readData(named: "Payload/Arknights.app/Info.plist")
        let plistObj = try PropertyListSerialization.propertyList(from: patchedPlistData, options: [], format: nil)
        let plist = try XCTUnwrap(plistObj as? [String: Any])
        XCTAssertEqual(plist["ABPackagingRevision"] as? String, kitCtx.runtimeProfile.revision)
        XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, "2.8.01")
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, manifest.bundleID)
        let u8 = try XCTUnwrap(plist["U8SDK"] as? [String: Any])
        XCTAssertEqual(u8["Channel"] as? Int, 2)
        XCTAssertEqual(u8["World"] as? Int, 2)
        XCTAssertEqual(u8["ChannelName"] as? String, "HG")

        // Optional parity check against an external baseline `patch.py` when supplied via environment variable.
        if let baselineScript = ProcessInfo.processInfo.environment["ARKNIGHTS_BASELINE_PATCH_PY"],
           FileManager.default.fileExists(atPath: baselineScript),
           let python311 = Self.findPython311Plus() {
            let pyOutIPA = tempDir.appendingPathComponent("python-out.ipa")
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: python311)
            proc.arguments = [baselineScript, "patch", inputIPA.path, "--output", pyOutIPA.path]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe
            try proc.run()
            proc.waitUntilExit()
            if proc.terminationStatus != 0 {
                let msg = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                XCTFail("Baseline patch.py failed: \(msg)")
            }

            let pyReader = try Zip64Reader(url: pyOutIPA)
            let unityPath = "Payload/Arknights.app/Frameworks/UnityFramework.framework/UnityFramework"
            XCTAssertEqual(try swiftReader.readData(named: unityPath), try pyReader.readData(named: unityPath))
        }
    }

    func testExportMetadataOptionsAreIndependentOfHostMatchingAndIconChoice() throws {
        let kit = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kit.engine
        let input = tempDir.appendingPathComponent("input.ipa")
        var inputOptions = SyntheticIPABuilder.Configuration()
        inputOptions.includeEmbeddedExtension = true
        try SyntheticIPABuilder.createSyntheticIPA(at: input, manifest: kit.manifest, config: inputOptions)
        let host = try engine.inspectHost(at: input)
        let match = try engine.matchCompatibility(
            for: host,
            verifiedKits: engine.verifyConfiguredKits(),
            customProfiles: [kit.runtimeProfile],
            sourceIPAURL: input
        )
        guard case .matched(let config) = match else {
            return XCTFail("Synthetic IPA should match the official host Bundle ID")
        }
        let output = tempDir.appendingPathComponent("output", isDirectory: true)
        var filenames = Set<String>()
        for (bundleID, compatibilityEnabled, expectedFilename) in [
            (kit.manifest.bundleID, false, "Arknights-\(host.version)-b\(host.build)-bili.ipa"),
            (PatchOptions.coexistenceBundleID, true, "Arknights-\(host.version)-b\(host.build)-coexist-bili.ipa"),
            ("net.example.arknights-bili", true, "Arknights-\(host.version)-b\(host.build)-net.example.arknights-bili-bili.ipa")
        ] {
            let result = try engine.applyPatch(
                configuration: config,
                sourceIPAURL: input,
                workingDirectory: output,
                options: PatchOptions(
                    applyCustomBiliIcons: false,
                    outputBundleID: bundleID,
                    sideloadlyCompatibility: compatibilityEnabled
                )
            )
            let reader = try Zip64Reader(url: result.outputURL)
            let plistData = try reader.readData(named: kit.manifest.appRoot + "Info.plist")
            let plist = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)
            let metadata = try XCTUnwrap(plist as? [String: Any])
            XCTAssertEqual(metadata["CFBundleIdentifier"] as? String, bundleID)
            XCTAssertEqual(metadata[SideloadlyPlistCompatibility.metadataKey] != nil, compatibilityEnabled)
            XCTAssertEqual(result.suggestedExportFilename, expectedFilename)
            XCTAssertTrue(filenames.insert(result.suggestedExportFilename).inserted)
            let extensionPath = kit.manifest.appRoot + "PlugIns/Example.appex/Info.plist"
            let extensionData = try reader.readData(named: extensionPath)
            let extensionInfo = try PropertyListSerialization.propertyList(from: extensionData, options: [], format: nil)
            XCTAssertEqual((extensionInfo as? [String: Any])?["CFBundleIdentifier"] as? String, bundleID + ".example")
            let frameworkPath = kit.manifest.appRoot + "Frameworks/UnityFramework.framework/Info.plist"
            XCTAssertEqual(try reader.readData(named: frameworkPath), try Zip64Reader(url: input).readData(named: frameworkPath))
            XCTAssertEqual(result.hostProfile.bundleID, kit.manifest.bundleID)
            XCTAssertEqual(result.outputBundleID, bundleID)
            XCTAssertFalse(result.appliedCustomBiliIcons)
            XCTAssertEqual(try JSONDecoder().decode(
                PatchExecutionResult.self, from: JSONEncoder().encode(result)
            ).outputBundleID, bundleID)
        }

        let invalidOutput = tempDir.appendingPathComponent("invalid-output")
        XCTAssertThrowsError(try engine.applyPatch(
            configuration: config,
            sourceIPAURL: input,
            workingDirectory: invalidOutput,
            options: PatchOptions(outputBundleID: "net.example..游戏")
        )) { error in
            guard case PatchError.invalidOutputBundleID = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: invalidOutput.path))
        let legacyOptions = Data(#"{"applyCustomBiliIcons":true,"enableAutoAdaptation":true}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(PatchOptions.self, from: legacyOptions), .default)
    }

    func testSideloadlyCompatibilityAvoids254And256ObjectBoundaries() throws {
        let bundleID = "com.test.game"
        let signedID = bundleID + ".TEAM"
        for count in [252, 253, 254, 255, 256, 257] {
            // Root, array, two keys, original and signed IDs, and the signer's added key.
            let unsigned: [String: Any] = [
                "CFBundleIdentifier": bundleID,
                "Fixture": (0..<(count - 7)).map { "fixture-\($0)" }
            ]
            var signed = unsigned
            signed["ALTBundleIdentifier"] = bundleID
            signed["CFBundleIdentifier"] = signedID
            XCTAssertEqual(SideloadlyPlistCompatibility.objectCount(in: signed), count)

            var oldWorkaround = signed
            oldWorkaround[SideloadlyPlistCompatibility.metadataKey] = "old-marker"
            XCTAssertEqual(SideloadlyPlistCompatibility.objectCount(in: oldWorkaround), count + 2)

            var compatible = unsigned
            SideloadlyPlistCompatibility.addMetadata(to: &compatible, bundleID: bundleID)
            XCTAssertNotEqual(SideloadlyPlistCompatibility.objectCount(in: compatible), 256)
            var signedWithoutAlternateID = compatible
            signedWithoutAlternateID["CFBundleIdentifier"] = signedID
            XCTAssertNotEqual(SideloadlyPlistCompatibility.objectCount(in: signedWithoutAlternateID), 256)
            compatible["ALTBundleIdentifier"] = bundleID
            XCTAssertNotEqual(SideloadlyPlistCompatibility.objectCount(in: compatible), 256)
            compatible["CFBundleIdentifier"] = signedID
            let signedCount = SideloadlyPlistCompatibility.objectCount(in: compatible)
            XCTAssertNotEqual(signedCount, 256, "Signer input had \(count) objects")
            if count == 254 || count == 256 {
                XCTAssertGreaterThan(signedCount, 256)
            }
            let data = try PropertyListSerialization.data(fromPropertyList: compatible, format: .binary, options: 0)
            let decoded = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            XCTAssertEqual((decoded as? [String: Any])?["CFBundleIdentifier"] as? String, signedID)
        }
    }

    func testExportFilenameDistinguishesLongBundleIDsWithTheSamePrefix() {
        let sharedPrefix = "com.example." + String(repeating: "a", count: 90)
        let first = PatchApplicator.makeSafeExportFilename(
            version: "2.8.01", build: "84", applyCustomBiliIcons: true, replacementBundleID: sharedPrefix + ".first"
        )
        let second = PatchApplicator.makeSafeExportFilename(
            version: "2.8.01", build: "84", applyCustomBiliIcons: true, replacementBundleID: sharedPrefix + ".second"
        )
        XCTAssertNotEqual(first, second)
        XCTAssertLessThan(first.utf8.count, 256)
        XCTAssertLessThan(second.utf8.count, 256)
    }

    func testOutputBundleIDValidationEdgeCases() {
        XCTAssertTrue(PatchOptions.isValidOutputBundleID("com.hypergryph.arknights.bili"))
        XCTAssertTrue(PatchOptions.isValidOutputBundleID("net.example.my-app2"))
        XCTAssertTrue(PatchOptions.isValidOutputBundleID("a.b"))

        for invalid in [
            "",
            "arknights",
            ".com.example",
            "com.example.",
            "com..example",
            "com.-example.app",
            "com.example.my_app",
            "com.example.app\n",
            " com.example.app",
            "com.example.中文"
        ] {
            XCTAssertFalse(PatchOptions.isValidOutputBundleID(invalid), "Expected invalid: \(invalid.debugDescription)")
        }
    }

    func testRewriteEmbeddedBundleIDsHandlesWatchKeysCaseInsensitivelyAndSkipsUnrelated() throws {
        let originalID = "com.hypergryph.arknights"
        let outputID = "com.hypergryph.arknights.bili"

        let watchExtensionPlist: [String: Any] = [
            "CFBundleIdentifier": "COM.HYPERGRYPH.ARKNIGHTS.WatchKitApp.WatchKitExtension",
            "WKCompanionAppBundleIdentifier": "COM.HYPERGRYPH.ARKNIGHTS",
            "WKAppBundleIdentifier": "com.hypergryph.arknights.WatchKitApp",
            "NSExtension": [
                "NSExtensionAttributes": [
                    "WKAppBundleIdentifier": "com.hypergryph.arknights.WatchKitApp"
                ]
            ]
        ]
        let watchData = try PropertyListSerialization.data(fromPropertyList: watchExtensionPlist, format: .xml, options: 0)
        let rewrittenData = try XCTUnwrap(
            HostInfoPlistPatcher.rewriteEmbeddedBundleIDs(
                in: watchData,
                originalBundleID: originalID,
                outputBundleID: outputID
            )
        )
        let rewritten = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: rewrittenData, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(rewritten["CFBundleIdentifier"] as? String, outputID + ".WatchKitApp.WatchKitExtension")
        XCTAssertEqual(rewritten["WKCompanionAppBundleIdentifier"] as? String, outputID)
        XCTAssertEqual(rewritten["WKAppBundleIdentifier"] as? String, outputID + ".WatchKitApp")
        let extAttrs = (rewritten["NSExtension"] as? [String: Any])?["NSExtensionAttributes"] as? [String: Any]
        XCTAssertEqual(extAttrs?["WKAppBundleIdentifier"] as? String, outputID + ".WatchKitApp")

        let unrelatedPlist: [String: Any] = [
            "CFBundleIdentifier": "com.thirdparty.extension",
            "WKCompanionAppBundleIdentifier": "com.hypergryph.arknights.otherprefix"
        ]
        let unrelatedData = try PropertyListSerialization.data(fromPropertyList: unrelatedPlist, format: .xml, options: 0)
        let partialRewrite = try XCTUnwrap(
            HostInfoPlistPatcher.rewriteEmbeddedBundleIDs(
                in: unrelatedData,
                originalBundleID: originalID,
                outputBundleID: outputID
            )
        )
        let partialDict = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: partialRewrite, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(partialDict["CFBundleIdentifier"] as? String, "com.thirdparty.extension")
        XCTAssertEqual(partialDict["WKCompanionAppBundleIdentifier"] as? String, outputID + ".otherprefix")

        let completelyUnrelated: [String: Any] = [
            "CFBundleIdentifier": "com.thirdparty.extension"
        ]
        let completelyUnrelatedData = try PropertyListSerialization.data(
            fromPropertyList: completelyUnrelated, format: .xml, options: 0
        )
        XCTAssertNil(
            try HostInfoPlistPatcher.rewriteEmbeddedBundleIDs(
                in: completelyUnrelatedData,
                originalBundleID: originalID,
                outputBundleID: outputID
            )
        )

        XCTAssertThrowsError(
            try HostInfoPlistPatcher.rewriteEmbeddedBundleIDs(
                in: Data("not a valid plist".utf8),
                originalBundleID: originalID,
                outputBundleID: outputID
            )
        ) { error in
            guard case PatchError.invalidPatchedMetadata = error else {
                return XCTFail("Expected PatchError.invalidPatchedMetadata, got \(error)")
            }
        }
    }

    func testRejectsAlreadyInjectedIPABeforeWritingOutput() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        var cfg = SyntheticIPABuilder.Configuration()
        cfg.preInjectBridge = true
        let alreadyPatchedIPA = tempDir.appendingPathComponent("already-injected.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: alreadyPatchedIPA, manifest: manifest, config: cfg)

        let host = try engine.inspectHost(at: alreadyPatchedIPA)
        XCTAssertEqual(host.il2cppProbe?.detectedInjectedBridge, true)

        // Matching without explicit profile must immediately reject pre-injected IPA before auto-adaptation.
        XCTAssertThrowsError(
            try engine.matchCompatibility(for: host, verifiedKits: kits)
        ) { error in
            guard case PatchError.alreadyInjected = error else {
                return XCTFail("Expected alreadyInjected, got \(error)")
            }
        }

        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            customProfiles: [kitCtx.runtimeProfile]
        )
        guard case .matched(let config) = matchResult else {
            return XCTFail("Metadata matches; alreadyInjected check must trigger in Entry 3 preflight")
        }

        let outDir = tempDir.appendingPathComponent("no-output-dir", isDirectory: true)
        XCTAssertThrowsError(
            try engine.applyPatch(configuration: config, sourceIPAURL: alreadyPatchedIPA, workingDirectory: outDir)
        ) { error in
            guard case PatchError.alreadyInjected = error else {
                return XCTFail("Expected alreadyInjected, got \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDir.path))
    }

    func testRejectsNonZeroHeaderGapBeforeWritingOutput() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        var cfg = SyntheticIPABuilder.Configuration()
        cfg.corruptHeaderGap = true
        let badGapIPA = tempDir.appendingPathComponent("dirty-gap.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: badGapIPA, manifest: manifest, config: cfg)

        let host = try engine.inspectHost(at: badGapIPA)
        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            customProfiles: [kitCtx.runtimeProfile]
        )
        guard case .matched(let config) = matchResult else {
            return XCTFail("Metadata matches; header gap check must trigger in Entry 3 preflight")
        }

        let outDir = tempDir.appendingPathComponent("no-output-gap", isDirectory: true)
        XCTAssertThrowsError(
            try engine.applyPatch(configuration: config, sourceIPAURL: badGapIPA, workingDirectory: outDir)
        ) { error in
            guard case PatchError.machOInjectionFailed = error else {
                return XCTFail("Expected machOInjectionFailed, got \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDir.path))
    }

    func testCancellationCleansUpPartialFile() async throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        var cfg = SyntheticIPABuilder.Configuration()
        cfg.extraResourceBytes = 4 * 1024 * 1024
        let inputIPA = tempDir.appendingPathComponent("cancel-input.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: inputIPA, manifest: manifest, config: cfg)

        let host = try engine.inspectHost(at: inputIPA)
        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            customProfiles: [kitCtx.runtimeProfile]
        )
        guard case .matched(let config) = matchResult else {
            return XCTFail("Expected match")
        }

        let outDir = tempDir.appendingPathComponent("cancel-out", isDirectory: true)
        let taskBox = TaskBox()
        let task = Task.detached {
            try engine.applyPatch(configuration: config, sourceIPAURL: inputIPA, workingDirectory: outDir) { progress in
                if progress.stage == .repackaging {
                    taskBox.cancel()
                }
            }
        }
        taskBox.setTask(task)

        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        }

        let leftover = (try? FileManager.default.contentsOfDirectory(atPath: outDir.path)) ?? []
        XCTAssertTrue(leftover.isEmpty, "Expected all partial files cleaned up, found: \(leftover)")
    }

    func testCustomDisplayNameLocalizedStringsIPadMultitaskingAndProMotionUnlock() throws {
        let kit = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let input = tempDir.appendingPathComponent("localized-input.ipa")

        // OpenStep .strings text format for zh-Hans; binary plist for en; unrelated-only for zh-Hant.
        let zhHansStrings = Data("\"CFBundleDisplayName\" = \"明日方舟\";\n\"NSPhotoLibraryUsageDescription\" = \"Save screenshots\";\n".utf8)
        let enPlistDict: [String: Any] = ["CFBundleDisplayName": "Arknights", "CFBundleName": "Arknights"]
        let enStrings = try PropertyListSerialization.data(fromPropertyList: enPlistDict, format: .binary, options: 0)
        let zhHantStrings = Data("\"NSCameraUsageDescription\" = \"Scan QR\";\n".utf8)

        var cfg = SyntheticIPABuilder.Configuration()
        cfg.localizedInfoPlistStrings = [
            "zh-Hans.lproj": zhHansStrings,
            "en.lproj": enStrings,
            "zh-Hant.lproj": zhHantStrings,
        ]
        try SyntheticIPABuilder.createSyntheticIPA(at: input, manifest: kit.manifest, config: cfg)

        let host = try kit.engine.inspectHost(at: input)
        let match = try kit.engine.matchCompatibility(
            for: host,
            verifiedKits: kit.verifiedKits,
            customProfiles: [kit.runtimeProfile],
            options: PatchOptions(enableAutoAdaptation: false),
            sourceIPAURL: input
        )
        guard case .matched(let config) = match else {
            return XCTFail("Expected match")
        }

        // 1. Default options: ProMotion unlocked unconditionally, iPad multitasking untouched.
        let defaultOut = tempDir.appendingPathComponent("default-out", isDirectory: true)
        let defaultResult = try kit.engine.applyPatch(
            configuration: config,
            sourceIPAURL: input,
            workingDirectory: defaultOut,
            options: .default
        )
        let defaultReader = try Zip64Reader(url: defaultResult.outputURL)
        let defaultInfo = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: try defaultReader.readData(named: kit.manifest.appRoot + "Info.plist"),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        XCTAssertEqual(defaultInfo["CADisableMinimumFrameDurationOnPhone"] as? Bool, true)
        XCTAssertNil(defaultInfo["UIRequiresFullScreen"])
        XCTAssertNil(defaultInfo["UISupportedInterfaceOrientations~ipad"])
        XCTAssertEqual(defaultInfo["CFBundleName"] as? String, "明日方舟")
        XCTAssertNil(defaultResult.outputDisplayName)
        XCTAssertFalse(defaultResult.enabledIPadMultitasking)

        // 2. Custom display name + iPad multitasking enabled.
        let customOut = tempDir.appendingPathComponent("custom-out", isDirectory: true)
        let customOptions = PatchOptions(
            applyCustomBiliIcons: true,
            enableAutoAdaptation: false,
            outputBundleID: PatchOptions.coexistenceBundleID,
            customDisplayName: "  方舟B服小号  ",
            enableIPadMultitasking: true
        )
        let customResult = try kit.engine.applyPatch(
            configuration: config,
            sourceIPAURL: input,
            workingDirectory: customOut,
            options: customOptions
        )
        XCTAssertEqual(customResult.outputDisplayName, "方舟B服小号")
        XCTAssertTrue(customResult.enabledIPadMultitasking)

        let customReader = try Zip64Reader(url: customResult.outputURL)
        let customInfo = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: try customReader.readData(named: kit.manifest.appRoot + "Info.plist"),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        XCTAssertEqual(customInfo["CFBundleDisplayName"] as? String, "方舟B服小号")
        XCTAssertEqual(customInfo["CFBundleName"] as? String, "方舟B服小号")
        XCTAssertEqual(customInfo["CADisableMinimumFrameDurationOnPhone"] as? Bool, true)
        XCTAssertEqual(customInfo["UIRequiresFullScreen"] as? Bool, false)
        XCTAssertEqual(
            customInfo["UISupportedInterfaceOrientations~ipad"] as? [String],
            [
                "UIInterfaceOrientationPortrait",
                "UIInterfaceOrientationPortraitUpsideDown",
                "UIInterfaceOrientationLandscapeLeft",
                "UIInterfaceOrientationLandscapeRight"
            ]
        )

        let zhHansOut = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: try customReader.readData(named: kit.manifest.appRoot + "zh-Hans.lproj/InfoPlist.strings"),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        XCTAssertEqual(zhHansOut["CFBundleDisplayName"] as? String, "方舟B服小号")
        XCTAssertEqual(zhHansOut["NSPhotoLibraryUsageDescription"] as? String, "Save screenshots")

        let enOut = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: try customReader.readData(named: kit.manifest.appRoot + "en.lproj/InfoPlist.strings"),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        XCTAssertEqual(enOut["CFBundleDisplayName"] as? String, "方舟B服小号")
        XCTAssertEqual(enOut["CFBundleName"] as? String, "方舟B服小号")

        // zh-Hant had no display name keys and must be preserved byte-for-byte.
        let zhHantOutData = try customReader.readData(named: kit.manifest.appRoot + "zh-Hant.lproj/InfoPlist.strings")
        XCTAssertEqual(zhHantOutData, zhHantStrings)

        // 3. Invalid display name rejected cleanly before writing output.
        for badName in ["bad/name", "bad\\name", "line\nbreak", String(repeating: "舟", count: 65)] {
            XCTAssertFalse(PatchOptions.isValidCustomDisplayName(badName))
        }
        let badOut = tempDir.appendingPathComponent("bad-name-out", isDirectory: true)
        XCTAssertThrowsError(try kit.engine.applyPatch(
            configuration: config,
            sourceIPAURL: input,
            workingDirectory: badOut,
            options: PatchOptions(customDisplayName: "bad/name")
        )) { error in
            guard case PatchError.invalidCustomDisplayName = error else {
                return XCTFail("Expected invalidCustomDisplayName, got \(error)")
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: badOut.path))

        // 4. Direct HostInfoPlistPatcher check: iPad multitasking adds all 4 iPad orientations while leaving iPhone orientations untouched.
        let landscapeOnlyOrientations = [
            "UIInterfaceOrientationLandscapeLeft",
            "UIInterfaceOrientationLandscapeRight"
        ]
        let hostPlist: [String: Any] = [
            "CFBundleIdentifier": "com.hypergryph.arknights",
            "UISupportedInterfaceOrientations": landscapeOnlyOrientations
        ]
        let hostPlistData = try PropertyListSerialization.data(fromPropertyList: hostPlist, format: .binary, options: 0)

        let patchedWithoutMultitaskingData = try HostInfoPlistPatcher.patch(
            hostInfoPlistData: hostPlistData,
            revision: "test-r1",
            expectedBundleID: "com.hypergryph.arknights",
            enableIPadMultitasking: false
        )
        let patchedWithoutMultitasking = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: patchedWithoutMultitaskingData, options: [], format: nil) as? [String: Any]
        )
        XCTAssertNil(patchedWithoutMultitasking["UIRequiresFullScreen"])
        XCTAssertNil(patchedWithoutMultitasking["UISupportedInterfaceOrientations~ipad"])
        XCTAssertEqual(patchedWithoutMultitasking["UISupportedInterfaceOrientations"] as? [String], landscapeOnlyOrientations)

        let patchedWithMultitaskingData = try HostInfoPlistPatcher.patch(
            hostInfoPlistData: hostPlistData,
            revision: "test-r1",
            expectedBundleID: "com.hypergryph.arknights",
            enableIPadMultitasking: true
        )
        let patchedWithMultitasking = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: patchedWithMultitaskingData, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(patchedWithMultitasking["UIRequiresFullScreen"] as? Bool, false)
        XCTAssertEqual(
            patchedWithMultitasking["UISupportedInterfaceOrientations~ipad"] as? [String],
            [
                "UIInterfaceOrientationPortrait",
                "UIInterfaceOrientationPortraitUpsideDown",
                "UIInterfaceOrientationLandscapeLeft",
                "UIInterfaceOrientationLandscapeRight"
            ]
        )
        XCTAssertEqual(patchedWithMultitasking["UISupportedInterfaceOrientations"] as? [String], landscapeOnlyOrientations)
    }

    func testCustomIconGenerationAndEndToEndPatch() throws {
        // Synthesize a 240x160 rectangular PNG (non-square) to verify center-cropping + badge rendering.
        let srcPNG = try Self.makeSyntheticPNG(width: 240, height: 160)

        let plainIcons = try AppIconGenerator.generateIconSet(
            from: srcPNG,
            appRoot: "Payload/Arknights.app/",
            overlayBiliBadge: false
        )
        let badgedIcons = try AppIconGenerator.generateIconSet(
            from: srcPNG,
            appRoot: "Payload/Arknights.app/",
            overlayBiliBadge: true
        )
        XCTAssertEqual(plainIcons.count, AppIconGenerator.requiredIconSpecs.count)
        XCTAssertEqual(badgedIcons.count, AppIconGenerator.requiredIconSpecs.count)

        for spec in AppIconGenerator.requiredIconSpecs {
            let key = "Payload/Arknights.app/" + spec.filename
            let plainData = try XCTUnwrap(plainIcons[key])
            let badgedData = try XCTUnwrap(badgedIcons[key])
            XCTAssertEqual(Array(plainData.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            let imgSource = try XCTUnwrap(CGImageSourceCreateWithData(plainData as CFData, nil))
            let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imgSource, 0, nil))
            XCTAssertEqual(img.width, spec.pixelSize)
            XCTAssertEqual(img.height, spec.pixelSize)
            XCTAssertNotEqual(plainData, badgedData, "Badged icon should differ from plain icon for \(spec.filename)")
        }

        // Preview helper & invalid icon error handling.
        let preview = try AppIconGenerator.generatePreviewPNG(from: srcPNG, pixelSize: 192, overlayBiliBadge: true)
        let previewImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(preview as CFData, nil)), 0, nil))
        XCTAssertEqual(previewImg.width, 192)
        XCTAssertEqual(previewImg.height, 192)

        XCTAssertThrowsError(try AppIconGenerator.validateImageData(Data("not an image".utf8))) { error in
            guard case PatchError.invalidCustomIcon = error else {
                return XCTFail("Expected invalidCustomIcon, got \(error)")
            }
        }
        let tinyPNG = try Self.makeSyntheticPNG(width: 8, height: 8)
        XCTAssertThrowsError(try AppIconGenerator.validateImageData(tinyPNG))

        // End-to-end patch with custom icon + B badge.
        let kit = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let input = tempDir.appendingPathComponent("custom-icon-input.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: input, manifest: kit.manifest)
        let host = try kit.engine.inspectHost(at: input)
        let match = try kit.engine.matchCompatibility(
            for: host,
            verifiedKits: kit.verifiedKits,
            customProfiles: [kit.runtimeProfile],
            options: PatchOptions(enableAutoAdaptation: false),
            sourceIPAURL: input
        )
        guard case .matched(let config) = match else {
            return XCTFail("Expected match")
        }

        let outDir = tempDir.appendingPathComponent("custom-icon-out", isDirectory: true)
        let result = try kit.engine.applyPatch(
            configuration: config,
            sourceIPAURL: input,
            workingDirectory: outDir,
            options: PatchOptions(
                applyCustomBiliIcons: false,
                enableAutoAdaptation: false,
                customIconImageData: srcPNG,
                overlayBiliBadgeOnCustomIcon: true
            )
        )
        XCTAssertEqual(result.iconMode, .customImage)
        XCTAssertTrue(result.appliedCustomBiliIcons)
        XCTAssertEqual(result.suggestedExportFilename, "Arknights-\(host.version)-b\(host.build)-bili.ipa")

        let outReader = try Zip64Reader(url: result.outputURL)
        for spec in AppIconGenerator.requiredIconSpecs {
            let entryPath = kit.manifest.appRoot + spec.filename
            let writtenData = try outReader.readData(named: entryPath)
            XCTAssertEqual(writtenData, badgedIcons[entryPath])
        }
        let outInfo = try XCTUnwrap(
            PropertyListSerialization.propertyList(
                from: try outReader.readData(named: kit.manifest.appRoot + "Info.plist"),
                options: [],
                format: nil
            ) as? [String: Any]
        )
        XCTAssertNotNil(outInfo["CFBundleIcons"])
        XCTAssertNotNil(outInfo["CFBundleIcons~ipad"])
    }

    func testAppIconGeneratorEXIFOrientation6AndLowMemoryThumbnailDownsampling() throws {
        // Build a large 2400x1600 landscape JPEG tagged with EXIF orientation 6 (90° CW):
        // Raw buffer quadrants (CoreGraphics bottom-left coords):
        //   raw top-left  (x < W/2, cgY >= H/2) = RED    -> upright TOP-RIGHT
        //   raw bot-left  (x < W/2, cgY <  H/2) = GREEN  -> upright TOP-LEFT
        //   raw top-right (x >= W/2, cgY >= H/2) = BLUE  -> upright BOTTOM-RIGHT
        //   raw bot-right (x >= W/2, cgY <  H/2) = YELLOW -> upright BOTTOM-LEFT
        let exifJPEG = try Self.makeQuadrantJPEG(width: 2400, height: 1600, exifOrientation: 6)

        // Confirm encoded JPEG header carries raw 2400x1600 dimensions and EXIF orientation 6.
        let src = try XCTUnwrap(CGImageSourceCreateWithData(exifJPEG as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        XCTAssertEqual((props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, 2400)
        XCTAssertEqual((props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, 1600)
        XCTAssertEqual((props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value, 6)

        // Normalized square image must be downsampled (<= 1024px) via low-memory thumbnail path, not full 1600x1600.
        let normalized = try AppIconGenerator.decodeAndNormalizeSquareImage(from: exifJPEG)
        XCTAssertEqual(normalized.width, normalized.height)
        XCTAssertLessThanOrEqual(normalized.width, 1024)
        XCTAssertGreaterThanOrEqual(normalized.width, 1000)

        // Generate preview & full icon set and verify upright square output + exact 90° CW quadrant colors.
        let previewPNG = try AppIconGenerator.generatePreviewPNG(from: exifJPEG, pixelSize: 128, overlayBiliBadge: false)
        let previewSrc = try XCTUnwrap(CGImageSourceCreateWithData(previewPNG as CFData, nil))
        let previewImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(previewSrc, 0, nil))
        XCTAssertEqual(previewImg.width, 128)
        XCTAssertEqual(previewImg.height, 128)

        let topLeft = Self.sampleRGB(in: previewImg, x: 32, y: 32)       // GREEN
        let topRight = Self.sampleRGB(in: previewImg, x: 96, y: 32)      // RED
        let bottomLeft = Self.sampleRGB(in: previewImg, x: 32, y: 96)    // YELLOW
        let bottomRight = Self.sampleRGB(in: previewImg, x: 96, y: 96)   // BLUE

        XCTAssertGreaterThan(topLeft.g, 200)
        XCTAssertLessThan(topLeft.r, 60)
        XCTAssertLessThan(topLeft.b, 60)

        XCTAssertGreaterThan(topRight.r, 200)
        XCTAssertLessThan(topRight.g, 60)
        XCTAssertLessThan(topRight.b, 60)

        XCTAssertGreaterThan(bottomLeft.r, 200)
        XCTAssertGreaterThan(bottomLeft.g, 200)
        XCTAssertLessThan(bottomLeft.b, 60)

        XCTAssertGreaterThan(bottomRight.b, 200)
        XCTAssertLessThan(bottomRight.r, 60)
        XCTAssertLessThan(bottomRight.g, 60)

        let iconSet = try AppIconGenerator.generateIconSet(
            from: exifJPEG,
            appRoot: "Payload/Arknights.app/",
            overlayBiliBadge: false
        )
        XCTAssertEqual(iconSet.count, AppIconGenerator.requiredIconSpecs.count)
        for spec in AppIconGenerator.requiredIconSpecs {
            let iconData = try XCTUnwrap(iconSet["Payload/Arknights.app/" + spec.filename])
            let iconSrc = try XCTUnwrap(CGImageSourceCreateWithData(iconData as CFData, nil))
            let iconImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(iconSrc, 0, nil))
            XCTAssertEqual(iconImg.width, spec.pixelSize)
            XCTAssertEqual(iconImg.height, spec.pixelSize)
        }
    }

    private static func makeQuadrantJPEG(width: Int, height: Int, exifOrientation: UInt32) throws -> Data {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        let halfW = width / 2
        let halfH = height / 2
        // Raw top-left (CG upper-left): RED
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.0, 0.0, 1.0])!)
        ctx.fill(CGRect(x: 0, y: halfH, width: halfW, height: height - halfH))
        // Raw bottom-left (CG lower-left): GREEN
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.0, 1.0, 0.0, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: halfW, height: halfH))
        // Raw top-right (CG upper-right): BLUE
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.0, 0.0, 1.0, 1.0])!)
        ctx.fill(CGRect(x: halfW, y: halfH, width: width - halfW, height: height - halfH))
        // Raw bottom-right (CG lower-right): YELLOW
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 0.0, 1.0])!)
        ctx.fill(CGRect(x: halfW, y: 0, width: width - halfW, height: halfH))

        let img = ctx.makeImage()!
        let buf = NSMutableData()
        let dest = CGImageDestinationCreateWithData(buf, UTType.jpeg.identifier as CFString, 1, nil)!
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: exifOrientation,
            kCGImageDestinationLossyCompressionQuality: 0.95,
        ]
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return buf as Data
    }

    private static func sampleRGB(in image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let offset = (y * width + x) * 4
        return (pixels[offset], pixels[offset + 1], pixels[offset + 2])
    }

    private static func makeSyntheticPNG(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.18, 0.24, 0.36, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.95, 0.72, 0.20, 1.0])!)
        ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        let img = ctx.makeImage()!
        let buf = NSMutableData()
        let dest = CGImageDestinationCreateWithData(buf, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return buf as Data
    }

    func testLosslessSelfRepatchRevertsAllCustomizationsAndPreservesUnityFramework() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        let originalLocalized = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleDisplayName": "明日方舟",
                "CFBundleName": "明日方舟",
            ],
            format: .binary,
            options: 0
        )

        var cfg = SyntheticIPABuilder.Configuration()
        cfg.includeEmbeddedExtension = true
        cfg.localizedInfoPlistStrings = ["zh-Hans.lproj": originalLocalized]
        let cleanIPA = tempDir.appendingPathComponent("clean-host.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: cleanIPA, manifest: manifest, config: cfg)

        // Round 1: Patch with coexist bundle ID, custom name, custom icon, iPad multitasking ON, Sideloadly ON.
        let cleanHost = try engine.inspectHost(at: cleanIPA)
        XCTAssertEqual(cleanHost.patchProvenance, .cleanOfficial)

        let match1 = try engine.matchCompatibility(
            for: cleanHost,
            verifiedKits: kits,
            customProfiles: [kitCtx.runtimeProfile]
        )
        guard case .matched(let config1) = match1 else {
            return XCTFail("Expected Round 1 match")
        }

        let samplePNG = try Self.makeSyntheticPNG(width: 256, height: 192)
        let round1Dir = tempDir.appendingPathComponent("round1", isDirectory: true)
        let round1Result = try engine.applyPatch(
            configuration: config1,
            sourceIPAURL: cleanIPA,
            workingDirectory: round1Dir,
            options: PatchOptions(
                applyCustomBiliIcons: true,
                enableAutoAdaptation: false,
                outputBundleID: PatchOptions.coexistenceBundleID,
                sideloadlyCompatibility: true,
                customDisplayName: "方舟小号",
                customIconImageData: samplePNG,
                overlayBiliBadgeOnCustomIcon: false,
                enableIPadMultitasking: true
            )
        )
        XCTAssertFalse(round1Result.isRepatchOfSelfPatchedIPA)

        let round1Reader = try Zip64Reader(url: round1Result.outputURL)
        let round1Unity = try round1Reader.readData(named: "Payload/Arknights.app/Frameworks/UnityFramework.framework/UnityFramework")
        XCTAssertNotNil(round1Reader.entry(named: "Payload/Arknights.app/ABPatchReceipt.plist"))
        XCTAssertNotNil(round1Reader.entry(named: "Payload/Arknights.app/ABAppIcon60x60@2x.png"))

        // Round 2: Feed the Round 1 patched IPA back into the Patcher to revert ALL customizations cleanly.
        let repatchHost = try engine.inspectHost(at: round1Result.outputURL)
        XCTAssertTrue(repatchHost.patchProvenance.isVerifiedSelfPatched)
        XCTAssertNotNil(repatchHost.patchProvenance.receipt)
        XCTAssertEqual(repatchHost.bundleID, PatchOptions.coexistenceBundleID)
        XCTAssertEqual(repatchHost.canonicalHostBundleID, "com.hypergryph.arknights")

        let match2 = try engine.matchCompatibility(
            for: repatchHost,
            verifiedKits: kits,
            customProfiles: [kitCtx.runtimeProfile]
        )
        guard case .matched(let config2) = match2 else {
            return XCTFail("Expected Round 2 self-repatch match")
        }

        let round2Dir = tempDir.appendingPathComponent("round2", isDirectory: true)
        let round2Result = try engine.applyPatch(
            configuration: config2,
            sourceIPAURL: round1Result.outputURL,
            workingDirectory: round2Dir,
            options: PatchOptions(
                applyCustomBiliIcons: false,
                enableAutoAdaptation: false,
                outputBundleID: nil, // revert back to com.hypergryph.arknights
                sideloadlyCompatibility: false,
                customDisplayName: nil, // revert back to original display name
                customIconImageData: nil,
                overlayBiliBadgeOnCustomIcon: false,
                enableIPadMultitasking: false
            )
        )
        XCTAssertTrue(round2Result.isRepatchOfSelfPatchedIPA)
        XCTAssertEqual(round2Result.outputBundleID, "com.hypergryph.arknights")

        let round2Reader = try Zip64Reader(url: round2Result.outputURL)
        // 1. UnityFramework must be byte-identical (zero duplicate LC_LOAD_DYLIB injection!)
        let round2Unity = try round2Reader.readData(named: "Payload/Arknights.app/Frameworks/UnityFramework.framework/UnityFramework")
        XCTAssertEqual(round2Unity, round1Unity)
        let loaded = try MachODylibInjector.loadedDylibPaths(in: round2Unity, binaryPath: "UnityFramework")
        XCTAssertEqual(loaded.filter { $0.contains("ABLoginBridge.dylib") }.count, 1)

        // 2. Info.plist reverted cleanly + ProMotion key remains enabled
        let info2Data = try round2Reader.readData(named: "Payload/Arknights.app/Info.plist")
        let info2 = try PropertyListSerialization.propertyList(from: info2Data, options: [], format: nil) as! [String: Any]
        XCTAssertEqual(info2["CFBundleIdentifier"] as? String, "com.hypergryph.arknights")
        XCTAssertEqual(info2["CFBundleDisplayName"] as? String, "明日方舟")
        XCTAssertEqual(info2["CADisableMinimumFrameDurationOnPhone"] as? Bool, true)
        XCTAssertNil(info2["CADisableMinimumFrameRateOnPhone"])
        XCTAssertNil(info2["ABSideloadlyCompatibility"])
        XCTAssertNil(info2["UIRequiresFullScreen"])
        XCTAssertNil(info2["UISupportedInterfaceOrientations~ipad"])

        // 3. Stale ABAppIcon*.png stripped and original CFBundleIcons restored (synthetic host had no CFBundleIcons originally)
        XCTAssertFalse(round2Reader.entryNames.contains { $0.contains("ABAppIcon") })
        XCTAssertNil(info2["CFBundleIcons"])
        XCTAssertNil(info2["CFBundleIcons~ipad"])

        // 4. Localized InfoPlist.strings restored byte-for-byte
        let restoredLocalized = try round2Reader.readData(named: "Payload/Arknights.app/zh-Hans.lproj/InfoPlist.strings")
        XCTAssertEqual(restoredLocalized, originalLocalized)

        // 5. Embedded extension Bundle ID reverted back to com.hypergryph.arknights.example
        let ext2Data = try round2Reader.readData(named: "Payload/Arknights.app/PlugIns/Example.appex/Info.plist")
        let ext2 = try PropertyListSerialization.propertyList(from: ext2Data, options: [], format: nil) as! [String: Any]
        XCTAssertEqual(ext2["CFBundleIdentifier"] as? String, "com.hypergryph.arknights.example")
    }

    func testLegacySelfPatchedIPACanBeRepatchedAndUpgradedWithReceipt() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        // First produce a normal patched IPA (with localized InfoPlist.strings), then strip ABPatchReceipt.plist &
        // ABPatchReceiptVersion & inject legacy misspelled ProMotion key to simulate an existing v2.0.0 Build 22 / v1.x IPA.
        let cleanIPA = tempDir.appendingPathComponent("clean-for-legacy.ipa")
        let originalLocalized = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleDisplayName": "明日方舟", "CFBundleName": "明日方舟"],
            format: .binary,
            options: 0
        )
        var cleanCfg = SyntheticIPABuilder.Configuration()
        cleanCfg.localizedInfoPlistStrings = ["zh-Hans.lproj": originalLocalized]
        try SyntheticIPABuilder.createSyntheticIPA(at: cleanIPA, manifest: manifest, config: cleanCfg)
        let cleanHost = try engine.inspectHost(at: cleanIPA)
        guard case .matched(let cfg1) = try engine.matchCompatibility(
            for: cleanHost, verifiedKits: kits, customProfiles: [kitCtx.runtimeProfile]
        ) else { return XCTFail("Match failed") }
        let patched1 = try engine.applyPatch(
            configuration: cfg1,
            sourceIPAURL: cleanIPA,
            workingDirectory: tempDir.appendingPathComponent("legacy-stage", isDirectory: true),
            options: PatchOptions(
                applyCustomBiliIcons: true,
                enableAutoAdaptation: false,
                outputBundleID: PatchOptions.coexistenceBundleID,
                customDisplayName: "明日方舟B"
            )
        )

        let legacyIPA = tempDir.appendingPathComponent("legacy-build22.ipa")
        do {
            let src = try Zip64Reader(url: patched1.outputURL)
            let writer = try Zip64Writer(url: legacyIPA)
            for entry in src.entries {
                if entry.name == "Payload/Arknights.app/ABPatchReceipt.plist" { continue }
                if entry.name == "Payload/Arknights.app/Info.plist" {
                    let raw = try src.readData(for: entry)
                    var plist = try PropertyListSerialization.propertyList(from: raw, options: [], format: nil) as! [String: Any]
                    plist["ABPackagingRevision"] = "7.5-2.7.91-bridge-carrier-r8"
                    plist.removeValue(forKey: "ABPatchReceiptVersion")
                    plist.removeValue(forKey: "CADisableMinimumFrameDurationOnPhone")
                    plist["CADisableMinimumFrameRateOnPhone"] = true
                    let out = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
                    try writer.writeDeflatedEntry(name: entry.name, data: out, externalAttributes: 0o100644 << 16)
                } else {
                    try writer.copyRawEntry(from: src, entry: entry)
                }
            }
            try writer.finish()
        }

        // Inspect legacy IPA -> recognized as `.selfPatchedLegacy`!
        let legacyHost = try engine.inspectHost(at: legacyIPA)
        XCTAssertEqual(legacyHost.patchProvenance, .selfPatchedLegacy(previousRevision: "7.5-2.7.91-bridge-carrier-r8"))
        XCTAssertEqual(legacyHost.canonicalHostBundleID, "com.hypergryph.arknights")

        guard case .matched(let cfg2) = try engine.matchCompatibility(
            for: legacyHost, verifiedKits: kits, customProfiles: [kitCtx.runtimeProfile]
        ) else { return XCTFail("Expected legacy self-patched IPA to match") }

        // Upgrade legacy IPA WITH a new custom display name, then re-patch AGAIN clearing display name
        // to prove localized InfoPlist.strings does NOT get permanently stuck on the custom name!
        let upgradedWithCustomName = try engine.applyPatch(
            configuration: cfg2,
            sourceIPAURL: legacyIPA,
            workingDirectory: tempDir.appendingPathComponent("legacy-upgraded-custom", isDirectory: true),
            options: PatchOptions(
                applyCustomBiliIcons: false,
                enableAutoAdaptation: false,
                outputBundleID: nil,
                customDisplayName: "升级自定名"
            )
        )
        XCTAssertTrue(upgradedWithCustomName.isRepatchOfSelfPatchedIPA)
        XCTAssertEqual(upgradedWithCustomName.previousPackagingRevision, "7.5-2.7.91-bridge-carrier-r8")

        let upgradedHost = try engine.inspectHost(at: upgradedWithCustomName.outputURL)
        guard case .matched(let cfg3) = try engine.matchCompatibility(
            for: upgradedHost, verifiedKits: kits, customProfiles: [kitCtx.runtimeProfile]
        ) else { return XCTFail("Expected upgraded self-patched IPA to match") }
        let reverted = try engine.applyPatch(
            configuration: cfg3,
            sourceIPAURL: upgradedWithCustomName.outputURL,
            workingDirectory: tempDir.appendingPathComponent("legacy-upgraded-reverted", isDirectory: true),
            options: PatchOptions(
                applyCustomBiliIcons: false,
                enableAutoAdaptation: false,
                outputBundleID: nil,
                customDisplayName: nil
            )
        )

        let outReader = try Zip64Reader(url: reverted.outputURL)
        XCTAssertNotNil(outReader.entry(named: "Payload/Arknights.app/ABPatchReceipt.plist"))
        XCTAssertFalse(outReader.entryNames.contains { $0.contains("ABAppIcon") })
        let outInfo = try PropertyListSerialization.propertyList(
            from: try outReader.readData(named: "Payload/Arknights.app/Info.plist"),
            options: [], format: nil
        ) as! [String: Any]
        XCTAssertEqual(outInfo["CFBundleIdentifier"] as? String, "com.hypergryph.arknights")
        XCTAssertEqual(outInfo["CFBundleName"] as? String, "明日方舟")
        XCTAssertEqual(outInfo["CADisableMinimumFrameDurationOnPhone"] as? Bool, true)
        XCTAssertNil(outInfo["CADisableMinimumFrameRateOnPhone"])
        let outLocalizedData = try outReader.readData(named: "Payload/Arknights.app/zh-Hans.lproj/InfoPlist.strings")
        let outLocalized = try PropertyListSerialization.propertyList(from: outLocalizedData, options: [], format: nil) as! [String: Any]
        XCTAssertEqual(outLocalized["CFBundleDisplayName"] as? String, "明日方舟")
    }

    func testRejectsThirdPartyModifiedIPAAndTamperedReceipt() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        let cleanIPA = tempDir.appendingPathComponent("clean-tamper.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: cleanIPA, manifest: manifest)

        // Case A: Foreign `.dylib` dropped into Frameworks/ on an otherwise clean IPA.
        let foreignDylibIPA = tempDir.appendingPathComponent("foreign-dylib.ipa")
        do {
            let src = try Zip64Reader(url: cleanIPA)
            let writer = try Zip64Writer(url: foreignDylibIPA)
            for entry in src.entries { try writer.copyRawEntry(from: src, entry: entry) }
            let dummyDylib = SyntheticIPABuilder.makeThinMachO64(uuidString: "dddddddd-1111-2222-3333-444444444444")
            try writer.writeDeflatedEntry(name: "Payload/Arknights.app/Frameworks/ThirdPartyCheat.dylib", data: dummyDylib, externalAttributes: 0o100755 << 16)
            try writer.finish()
        }
        let foreignHost = try engine.inspectHost(at: foreignDylibIPA)
        XCTAssertTrue(foreignHost.patchProvenance.isForeignModified)
        XCTAssertThrowsError(try engine.matchCompatibility(for: foreignHost, verifiedKits: kits)) { error in
            guard case PatchError.foreignModifiedIPA = error else {
                return XCTFail("Expected foreignModifiedIPA, got \(error)")
            }
        }

        // Case B: Self-patched IPA whose main `Arknights` executable is tampered after receipt generation.
        let cleanHost = try engine.inspectHost(at: cleanIPA)
        guard case .matched(let cfg1) = try engine.matchCompatibility(
            for: cleanHost, verifiedKits: kits, customProfiles: [kitCtx.runtimeProfile]
        ) else { return XCTFail("Match failed") }
        let selfPatched = try engine.applyPatch(
            configuration: cfg1,
            sourceIPAURL: cleanIPA,
            workingDirectory: tempDir.appendingPathComponent("self-patched-ok", isDirectory: true)
        )

        let tamperedIPA = tempDir.appendingPathComponent("tampered-after-patch.ipa")
        do {
            let src = try Zip64Reader(url: selfPatched.outputURL)
            let writer = try Zip64Writer(url: tamperedIPA)
            for entry in src.entries {
                if entry.name == "Payload/Arknights.app/Arknights" {
                    var execData = try src.readData(for: entry)
                    // Flip a byte in trailing padding without breaking Mach-O headers -> hash mismatch!
                    execData[execData.count - 1] ^= 0xFF
                    try writer.writeDeflatedEntry(name: entry.name, data: execData, externalAttributes: 0o100755 << 16)
                } else {
                    try writer.copyRawEntry(from: src, entry: entry)
                }
            }
            try writer.finish()
        }
        let tamperedHost = try engine.inspectHost(at: tamperedIPA)
        XCTAssertTrue(tamperedHost.patchProvenance.isForeignModified)
        XCTAssertThrowsError(
            try engine.matchCompatibility(for: tamperedHost, verifiedKits: kits, customProfiles: [kitCtx.runtimeProfile])
        ) { error in
            guard case PatchError.foreignModifiedIPA = error else {
                return XCTFail("Expected foreignModifiedIPA for tampered receipt, got \(error)")
            }
        }

        // Case C: Foreign `LC_LOAD_DYLIB` injected into the main `Arknights` binary.
        let foreignLoadCmdIPA = tempDir.appendingPathComponent("foreign-loadcmd.ipa")
        do {
            let src = try Zip64Reader(url: cleanIPA)
            let writer = try Zip64Writer(url: foreignLoadCmdIPA)
            for entry in src.entries {
                if entry.name == "Payload/Arknights.app/Arknights" {
                    var execData = try src.readData(for: entry)
                    _ = try MachODylibInjector.injectInPlace(
                        dylibLoadPath: "@executable_path/Frameworks/UnknownTweak.dylib",
                        into: &execData,
                        binaryPath: entry.name
                    )
                    try writer.writeDeflatedEntry(name: entry.name, data: execData, externalAttributes: 0o100755 << 16)
                } else {
                    try writer.copyRawEntry(from: src, entry: entry)
                }
            }
            try writer.finish()
        }
        let foreignCmdHost = try engine.inspectHost(at: foreignLoadCmdIPA)
        XCTAssertTrue(foreignCmdHost.patchProvenance.isForeignModified)
        XCTAssertThrowsError(try engine.matchCompatibility(for: foreignCmdHost, verifiedKits: kits)) { error in
            guard case PatchError.foreignModifiedIPA = error else {
                return XCTFail("Expected foreignModifiedIPA for foreign LC_LOAD_DYLIB, got \(error)")
            }
        }

        // Case D: Stripping ABPatchReceipt.plist from a receipt-bearing IPA must NOT downgrade to `.selfPatchedLegacy`.
        let strippedReceiptIPA = tempDir.appendingPathComponent("stripped-receipt.ipa")
        do {
            let src = try Zip64Reader(url: selfPatched.outputURL)
            let writer = try Zip64Writer(url: strippedReceiptIPA)
            for entry in src.entries where entry.name != "Payload/Arknights.app/ABPatchReceipt.plist" {
                try writer.copyRawEntry(from: src, entry: entry)
            }
            try writer.finish()
        }
        let strippedHost = try engine.inspectHost(at: strippedReceiptIPA)
        XCTAssertTrue(strippedHost.patchProvenance.isForeignModified)

        // Case E: Tampering UnityFramework outside __TEXT.__text (preserving UUID & __text) is caught by unityFrameworkSHA256.
        let tamperedUnityDataIPA = tempDir.appendingPathComponent("tampered-unity-data.ipa")
        do {
            let src = try Zip64Reader(url: selfPatched.outputURL)
            let writer = try Zip64Writer(url: tamperedUnityDataIPA)
            for entry in src.entries {
                if entry.name == "Payload/Arknights.app/Frameworks/UnityFramework.framework/UnityFramework" {
                    var uData = try src.readData(for: entry)
                    uData[uData.count - 1] ^= 0xAA
                    try writer.writeDeflatedEntry(name: entry.name, data: uData, externalAttributes: 0o100755 << 16)
                } else {
                    try writer.copyRawEntry(from: src, entry: entry)
                }
            }
            try writer.finish()
        }
        let tamperedUnityHost = try engine.inspectHost(at: tamperedUnityDataIPA)
        XCTAssertTrue(tamperedUnityHost.patchProvenance.isForeignModified)

        // Case F: Adding an unrecorded `.framework` after patching is caught by originalFrameworkNames.
        let addedFrameworkIPA = tempDir.appendingPathComponent("added-framework.ipa")
        do {
            let src = try Zip64Reader(url: selfPatched.outputURL)
            let writer = try Zip64Writer(url: addedFrameworkIPA)
            for entry in src.entries { try writer.copyRawEntry(from: src, entry: entry) }
            let modBin = SyntheticIPABuilder.makeThinMachO64(uuidString: "eeeeeeee-1111-2222-3333-444444444444")
            try writer.writeDeflatedEntry(
                name: "Payload/Arknights.app/Frameworks/InnocentMod.framework/InnocentMod",
                data: modBin,
                externalAttributes: 0o100755 << 16
            )
            try writer.finish()
        }
        let addedFwHost = try engine.inspectHost(at: addedFrameworkIPA)
        XCTAssertTrue(addedFwHost.patchProvenance.isForeignModified)

        // Case G: Benign official frameworks containing short substrings (Trigger/Flexible/ShadowRenderer/Dispose)
        // must NOT trigger false-positive foreign modification, while exact tweak stems (FLEX/Shadow) DO.
        let benignFwIPA = tempDir.appendingPathComponent("benign-frameworks.ipa")
        do {
            let src = try Zip64Reader(url: cleanIPA)
            let writer = try Zip64Writer(url: benignFwIPA)
            for entry in src.entries { try writer.copyRawEntry(from: src, entry: entry) }
            for fw in ["Trigger", "FlexibleLayout", "ShadowRenderer", "DisposeKit"] {
                let bin = SyntheticIPABuilder.makeThinMachO64(uuidString: "ffffffff-1111-2222-3333-444444444444")
                try writer.writeDeflatedEntry(
                    name: "Payload/Arknights.app/Frameworks/\(fw).framework/\(fw)",
                    data: bin,
                    externalAttributes: 0o100755 << 16
                )
            }
            try writer.finish()
        }
        let benignHost = try engine.inspectHost(at: benignFwIPA)
        XCTAssertEqual(benignHost.patchProvenance, .cleanOfficial)

        let flexFwIPA = tempDir.appendingPathComponent("flex-tweak.ipa")
        do {
            let src = try Zip64Reader(url: cleanIPA)
            let writer = try Zip64Writer(url: flexFwIPA)
            for entry in src.entries { try writer.copyRawEntry(from: src, entry: entry) }
            let bin = SyntheticIPABuilder.makeThinMachO64(uuidString: "12121212-1111-2222-3333-444444444444")
            try writer.writeDeflatedEntry(
                name: "Payload/Arknights.app/Frameworks/FLEX.framework/FLEX",
                data: bin,
                externalAttributes: 0o100755 << 16
            )
            try writer.finish()
        }
        let flexHost = try engine.inspectHost(at: flexFwIPA)
        XCTAssertTrue(flexHost.patchProvenance.isForeignModified)
    }

    func testPureChannelOnlyModeAndBidirectionalLosslessRepatch() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        // Attach non-zero optional QoL offsets to prove pure mode strips them and enhanced mode restores them.
        let baseProfile = kitCtx.runtimeProfile
        let qolOffsets = IL2CPPOffsetSet(
            sdkInterfaceClassSlot: baseProfile.il2cppOffsets.sdkInterfaceClassSlot,
            sdkExternalToolsClassSlot: baseProfile.il2cppOffsets.sdkExternalToolsClassSlot,
            sdkMetaClassSlot: baseProfile.il2cppOffsets.sdkMetaClassSlot,
            networkerTypeSlot: baseProfile.il2cppOffsets.networkerTypeSlot,
            networkerExpectedClass: baseProfile.il2cppOffsets.networkerExpectedClass,
            gameFlowClassSlot: baseProfile.il2cppOffsets.gameFlowClassSlot,
            getNetworkConfigFn: baseProfile.il2cppOffsets.getNetworkConfigFn,
            overrideNetworkOptionsFn: baseProfile.il2cppOffsets.overrideNetworkOptionsFn,
            createStringFn: baseProfile.il2cppOffsets.createStringFn,
            internalSDKMetaFn: baseProfile.il2cppOffsets.internalSDKMetaFn,
            sdkMetaCtorFn: baseProfile.il2cppOffsets.sdkMetaCtorFn,
            clearAuthStatusFn: baseProfile.il2cppOffsets.clearAuthStatusFn,
            clearLoginStatusFn: baseProfile.il2cppOffsets.clearLoginStatusFn,
            getCurrentSceneFn: baseProfile.il2cppOffsets.getCurrentSceneFn,
            setTargetFrameRateFn: baseProfile.il2cppOffsets.getCurrentSceneFn,
            setVSyncCountFn: baseProfile.il2cppOffsets.getCurrentSceneFn,
            setAudioVolumeFn: baseProfile.il2cppOffsets.getCurrentSceneFn,
            setAudioPauseFn: baseProfile.il2cppOffsets.getCurrentSceneFn
        )
        let profileWithQoL = RuntimeOffsetProfile(
            name: baseProfile.name,
            revision: baseProfile.revision,
            bundleID: baseProfile.bundleID,
            version: baseProfile.version,
            build: baseProfile.build,
            unityUUID: baseProfile.unityUUID,
            unityTextSize: baseProfile.unityTextSize,
            unityTextSHA256: baseProfile.unityTextSHA256,
            il2cppOffsets: qolOffsets,
            fieldOffsets: baseProfile.fieldOffsets
        )

        let cleanIPA = tempDir.appendingPathComponent("clean-pure-mode.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: cleanIPA, manifest: manifest)

        // Round 1: Pure Channel-Only mode from clean official IPA.
        let cleanHost = try engine.inspectHost(at: cleanIPA)
        guard case .matched(let cfg1) = try engine.matchCompatibility(
            for: cleanHost, verifiedKits: kits, customProfiles: [profileWithQoL]
        ) else { return XCTFail("Expected Round 1 match") }

        let pureResult = try engine.applyPatch(
            configuration: cfg1,
            sourceIPAURL: cleanIPA,
            workingDirectory: tempDir.appendingPathComponent("round1-pure", isDirectory: true),
            options: PatchOptions(
                applyCustomBiliIcons: true,
                enableAutoAdaptation: false,
                pureChannelOnly: true
            )
        )
        XCTAssertTrue(pureResult.pureChannelOnly)

        let pureReader = try Zip64Reader(url: pureResult.outputURL)
        let pureInfo = try PropertyListSerialization.propertyList(
            from: try pureReader.readData(named: "Payload/Arknights.app/Info.plist"),
            options: [], format: nil
        ) as! [String: Any]
        XCTAssertEqual(pureInfo["ABPureChannelOnly"] as? Bool, true)
        XCTAssertNil(pureInfo["CADisableMinimumFrameDurationOnPhone"])

        let pureRuntime = try RuntimeOffsetProfile.decode(
            from: try pureReader.readData(named: "Payload/Arknights.app/ABRuntimeProfile.plist")
        )
        XCTAssertEqual(pureRuntime.il2cppOffsets.setTargetFrameRateFn, 0)
        XCTAssertEqual(pureRuntime.il2cppOffsets.setVSyncCountFn, 0)
        XCTAssertEqual(pureRuntime.il2cppOffsets.setAudioVolumeFn, 0)
        XCTAssertEqual(pureRuntime.il2cppOffsets.setAudioPauseFn, 0)

        // Round 2: Losslessly re-patch from Pure Channel-Only -> Enhanced Mode.
        let pureHost = try engine.inspectHost(at: pureResult.outputURL)
        XCTAssertTrue(pureHost.patchProvenance.isVerifiedSelfPatched)
        XCTAssertEqual(pureHost.patchProvenance.receipt?.appliedPureChannelOnly, true)
        XCTAssertEqual(pureHost.patchProvenance.receipt?.originalHasProMotionKey, false)

        guard case .matched(let cfg2) = try engine.matchCompatibility(
            for: pureHost, verifiedKits: kits, customProfiles: [profileWithQoL]
        ) else { return XCTFail("Expected Round 2 match") }

        let enhancedResult = try engine.applyPatch(
            configuration: cfg2,
            sourceIPAURL: pureResult.outputURL,
            workingDirectory: tempDir.appendingPathComponent("round2-enhanced", isDirectory: true),
            options: PatchOptions(
                applyCustomBiliIcons: true,
                enableAutoAdaptation: false,
                pureChannelOnly: false
            )
        )
        XCTAssertFalse(enhancedResult.pureChannelOnly)
        XCTAssertTrue(enhancedResult.isRepatchOfSelfPatchedIPA)

        let enhReader = try Zip64Reader(url: enhancedResult.outputURL)
        let enhInfo = try PropertyListSerialization.propertyList(
            from: try enhReader.readData(named: "Payload/Arknights.app/Info.plist"),
            options: [], format: nil
        ) as! [String: Any]
        XCTAssertNil(enhInfo["ABPureChannelOnly"])
        XCTAssertEqual(enhInfo["CADisableMinimumFrameDurationOnPhone"] as? Bool, true)

        let enhRuntime = try RuntimeOffsetProfile.decode(
            from: try enhReader.readData(named: "Payload/Arknights.app/ABRuntimeProfile.plist")
        )
        XCTAssertEqual(enhRuntime.il2cppOffsets.setTargetFrameRateFn, baseProfile.il2cppOffsets.getCurrentSceneFn)
        XCTAssertEqual(enhRuntime.il2cppOffsets.setAudioPauseFn, baseProfile.il2cppOffsets.getCurrentSceneFn)

        // Round 3: Losslessly re-patch from Enhanced Mode -> back to Pure Channel-Only (cleans ProMotion key & QoL offsets).
        let enhHost = try engine.inspectHost(at: enhancedResult.outputURL)
        guard case .matched(let cfg3) = try engine.matchCompatibility(
            for: enhHost, verifiedKits: kits, customProfiles: [profileWithQoL]
        ) else { return XCTFail("Expected Round 3 match") }

        let backToPure = try engine.applyPatch(
            configuration: cfg3,
            sourceIPAURL: enhancedResult.outputURL,
            workingDirectory: tempDir.appendingPathComponent("round3-pure-again", isDirectory: true),
            options: PatchOptions(
                applyCustomBiliIcons: true,
                enableAutoAdaptation: false,
                pureChannelOnly: true
            )
        )
        XCTAssertTrue(backToPure.pureChannelOnly)

        let backReader = try Zip64Reader(url: backToPure.outputURL)
        let backInfo = try PropertyListSerialization.propertyList(
            from: try backReader.readData(named: "Payload/Arknights.app/Info.plist"),
            options: [], format: nil
        ) as! [String: Any]
        XCTAssertEqual(backInfo["ABPureChannelOnly"] as? Bool, true)
        XCTAssertNil(backInfo["CADisableMinimumFrameDurationOnPhone"])

        let backRuntime = try RuntimeOffsetProfile.decode(
            from: try backReader.readData(named: "Payload/Arknights.app/ABRuntimeProfile.plist")
        )
        XCTAssertEqual(backRuntime.il2cppOffsets.setTargetFrameRateFn, 0)
        XCTAssertEqual(backRuntime.il2cppOffsets.setAudioPauseFn, 0)
    }

    private static func findPython311Plus() -> String? {
        let candidates = [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/opt/homebrew/bin/python3.13",
            "/opt/homebrew/bin/python3.12",
            "/opt/homebrew/bin/python3.11",
            "/usr/bin/python3"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = ["-c", "import sys; raise SystemExit(0 if sys.version_info >= (3, 11) else 1)"]
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    return path
                }
            }
        }
        return nil
    }
}

private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<PatchExecutionResult, Error>?

    func setTask(_ t: Task<PatchExecutionResult, Error>) {
        lock.lock()
        task = t
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        task?.cancel()
        lock.unlock()
    }
}
