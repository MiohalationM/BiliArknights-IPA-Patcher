import CryptoKit
import Foundation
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
        for (bundleID, compatibilityEnabled) in [
            (kit.manifest.bundleID, false),
            (PatchOptions.coexistenceBundleID, true),
            ("net.example.arknights-bili", true)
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
            XCTAssertEqual(result.suggestedExportFilename.contains("-sideloadly-"), compatibilityEnabled)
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
