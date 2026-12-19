import Foundation
import XCTest
@testable import IPAPatcherCore
import Zip64Kit

final class IL2CPPAndOptionsTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("IL2CPPAndOptionsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testRuntimeOffsetProfileParsesJSONAndPlistAndEmitsBinaryPlist() throws {
        // 1. Parse human-authored JSON template with 0x hex strings & fieldOffsets.
        let expected2801Offsets = IL2CPPOffsetSet(
            sdkInterfaceClassSlot: 0x0bb4_39e0,
            sdkExternalToolsClassSlot: 0x0bb3_b100,
            sdkMetaClassSlot: 0x0bb3_b1b0,
            networkerTypeSlot: 0x0bbb_be50,
            networkerExpectedClass: 0x0613_ab84,
            gameFlowClassSlot: 0x0bb2_cc08,
            getNetworkConfigFn: 0x078d_2640,
            overrideNetworkOptionsFn: 0x078d_29fc,
            createStringFn: 0x07ef_a608,
            internalSDKMetaFn: 0x06d6_39ec,
            sdkMetaCtorFn: 0x06d6_c7ec,
            clearAuthStatusFn: 0x06d6_5018,
            clearLoginStatusFn: 0x06d6_50e4,
            getCurrentSceneFn: 0x0181_d0d0
        )
        let jsonData = Data(RuntimeOffsetProfile.sampleJSONTemplate.utf8)
        let decodedFromJSON = try RuntimeOffsetProfile.decode(from: jsonData)
        XCTAssertEqual(decodedFromJSON.version, "2.8.01")
        XCTAssertEqual(decodedFromJSON.build, "84")
        XCTAssertEqual(decodedFromJSON.unityUUID, "b1a0ac2c-9e83-3243-ba8d-05642d1993e7")
        XCTAssertEqual(decodedFromJSON.il2cppOffsets, expected2801Offsets)
        XCTAssertEqual(decodedFromJSON.fieldOffsets, IL2CPPFieldOffsetSet.builtIn2791)

        // 2. Emit binary `ABRuntimeProfile.plist` and re-decode from plist directly!
        let plistData = try decodedFromJSON.encodeToRuntimeProfilePlistData()
        let decodedFromPlist = try RuntimeOffsetProfile.decode(from: plistData)
        XCTAssertEqual(decodedFromPlist.version, "2.8.01")
        XCTAssertEqual(decodedFromPlist.build, "84")
        XCTAssertEqual(decodedFromPlist.unityUUID, decodedFromJSON.unityUUID)
        XCTAssertEqual(decodedFromPlist.il2cppOffsets, expected2801Offsets)
        XCTAssertEqual(decodedFromPlist.fieldOffsets, IL2CPPFieldOffsetSet.builtIn2791)
        XCTAssertEqual(decodedFromPlist.unityTextSize, 0x09b4_72e4)

        // 3. Reject invalid UUID or half-specified __text digest.
        let badJSON = Data("""
        {
          "schema": 1,
          "version": "2.8.0",
          "build": "80",
          "unityUUID": "not-a-valid-uuid",
          "il2cppOffsets": {
            "sdkInterfaceClassSlot": "0x1000",
            "sdkExternalToolsClassSlot": "0x1008",
            "sdkMetaClassSlot": "0x1010",
            "networkerTypeSlot": "0x1018",
            "gameFlowClassSlot": "0x1020",
            "getNetworkConfigFn": "0x2000",
            "overrideNetworkOptionsFn": "0x2010",
            "createStringFn": "0x2020",
            "internalSDKMetaFn": "0x2030",
            "sdkMetaCtorFn": "0x2040",
            "clearAuthStatusFn": "0x2050",
            "clearLoginStatusFn": "0x2060",
            "getCurrentSceneFn": "0x2070"
          }
        }
        """.utf8)
        XCTAssertThrowsError(try RuntimeOffsetProfile.decode(from: badJSON))

        let halfDigestProfile = RuntimeOffsetProfile(
            name: "半残指纹",
            revision: "test-half",
            version: "2.8.0",
            build: "80",
            unityUUID: "11223344-5566-7788-99aa-bbccddeeff00",
            unityTextSize: 0x1000,
            unityTextSHA256: nil,
            il2cppOffsets: .builtIn2791
        )
        XCTAssertThrowsError(try halfDigestProfile.validate())

        // Omitting both text digest fields explicitly writes 0x0 and "" into ABRuntimeProfile.plist.
        let uuidOnlyProfile = RuntimeOffsetProfile(
            name: "仅 UUID 校验",
            revision: "test-uuid-only",
            version: "2.8.0",
            build: "80",
            unityUUID: "11223344-5566-7788-99aa-bbccddeeff00",
            unityTextSize: nil,
            unityTextSHA256: nil,
            il2cppOffsets: .builtIn2791
        )
        try uuidOnlyProfile.validate()
        let uuidOnlyPlist = try uuidOnlyProfile.encodeToRuntimeProfilePlistData()
        let rawDict = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: uuidOnlyPlist, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(rawDict["unityTextSize"] as? String, "0x0")
        XCTAssertEqual(rawDict["unityTextSHA256"] as? String, "")
        let roundTripped = try RuntimeOffsetProfile.decode(from: uuidOnlyPlist)
        XCTAssertNil(roundTripped.unityTextSize)
        XCTAssertNil(roundTripped.unityTextSHA256)

        // 4. Pretty JSON export round-trip & strict decoding error messages.
        let prettyJSON = try decodedFromJSON.encodeToPrettyJSONData()
        let decodedFromPretty = try RuntimeOffsetProfile.decode(from: prettyJSON)
        XCTAssertEqual(decodedFromPretty.il2cppOffsets, decodedFromJSON.il2cppOffsets)
        XCTAssertEqual(decodedFromPretty.unityUUID, decodedFromJSON.unityUUID)

        let badSchemaTypeJSON = Data("""
        {
          "schema": "invalid",
          "version": "2.8.0",
          "build": "80",
          "unityUUID": "11223344-5566-7788-99aa-bbccddeeff00",
          "il2cppOffsets": {}
        }
        """.utf8)
        XCTAssertThrowsError(try RuntimeOffsetProfile.decode(from: badSchemaTypeJSON)) { err in
            XCTAssertTrue(err.localizedDescription.contains("schema"), "Expected schema error, got \(err.localizedDescription)")
        }

        let missingOffsetJSON = Data("""
        {
          "schema": 1,
          "version": "2.8.0",
          "build": "80",
          "unityUUID": "11223344-5566-7788-99aa-bbccddeeff00",
          "il2cppOffsets": {
            "sdkInterfaceClassSlot": "0x1000",
            "sdkExternalToolsClassSlot": "0x1008",
            "sdkMetaClassSlot": "0x1010",
            "networkerTypeSlot": "0x1018",
            "gameFlowClassSlot": "0x1020",
            "getNetworkConfigFn": "0x2000",
            "overrideNetworkOptionsFn": "0x2010",
            "createStringFn": "0x2020",
            "internalSDKMetaFn": "0x2030",
            "sdkMetaCtorFn": "0x2040",
            "clearAuthStatusFn": "0x2050",
            "clearLoginStatusFn": "0x2060"
          }
        }
        """.utf8)
        XCTAssertThrowsError(try RuntimeOffsetProfile.decode(from: missingOffsetJSON)) { err in
            XCTAssertTrue(err.localizedDescription.contains("getCurrentSceneFn"), "Expected missing key name, got \(err.localizedDescription)")
        }

        // 5. Reject non-integer / negative / boolean NSNumber values in plist `fieldOffsets` and `il2cppOffsets`.
        let validPlistObj = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any]
        )
        let badFieldNumbers: [Any] = [
            NSNumber(value: 16.9),
            NSNumber(value: -0.5),
            NSNumber(value: -16),
            NSNumber(value: true),
        ]
        for badVal in badFieldNumbers {
            var mutated = validPlistObj
            var fieldDict = (mutated["fieldOffsets"] as? [String: Any]) ?? [:]
            fieldDict["sdkMetaAppID"] = badVal
            mutated["fieldOffsets"] = fieldDict
            let badPlistData = try PropertyListSerialization.data(fromPropertyList: mutated, format: .binary, options: 0)
            XCTAssertThrowsError(
                try RuntimeOffsetProfile.decode(from: badPlistData),
                "Expected decode failure for plist fieldOffset=\(badVal)"
            )
        }
        var intFieldPlist = validPlistObj
        var intFieldDict = (intFieldPlist["fieldOffsets"] as? [String: Any]) ?? [:]
        intFieldDict["sdkMetaAppID"] = NSNumber(value: 16)
        intFieldPlist["fieldOffsets"] = intFieldDict
        let intPlistData = try PropertyListSerialization.data(fromPropertyList: intFieldPlist, format: .binary, options: 0)
        XCTAssertEqual(try RuntimeOffsetProfile.decode(from: intPlistData).fieldOffsets?.sdkMetaAppID, 0x10)
    }

    func testManualProfileMismatchedTextDigestRejectedBeforeWritingOutput() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        let futureUUID = "22334455-6677-8899-aabb-ccddeeff0011"
        var cfg = SyntheticIPABuilder.Configuration()
        cfg.version = "2.9.1"
        cfg.build = "101"
        cfg.overrideUnityUUID = futureUUID
        let futureIPA = tempDir.appendingPathComponent("arknights-2.9.1.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: futureIPA, manifest: manifest, config: cfg)

        let staleDigestProfile = RuntimeOffsetProfile(
            name: "错误代码段指纹配置",
            revision: "7.5-2.9.1-stale-digest",
            version: "2.9.1",
            build: "101",
            unityUUID: futureUUID,
            unityTextSize: 0x099f_7a28,
            unityTextSHA256: "ef43071f7010d6c429f34bd4b9dd3e347941db43dfd3b47913e146fe98f67443",
            il2cppOffsets: .builtIn2791
        )

        let host = try engine.inspectHost(at: futureIPA)
        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            customProfiles: [staleDigestProfile],
            options: PatchOptions(applyCustomBiliIcons: true, enableAutoAdaptation: false),
            sourceIPAURL: futureIPA
        )
        guard case .matched(let config) = matchResult else {
            return XCTFail("Expected manual profile match by version/build/UUID before Entry 3 digest preflight")
        }

        let outDir = tempDir.appendingPathComponent("must-not-exist", isDirectory: true)
        XCTAssertThrowsError(
            try engine.applyPatch(configuration: config, sourceIPAURL: futureIPA, workingDirectory: outDir)
        ) { err in
            guard case PatchError.incompatibleHost(let report) = err else {
                return XCTFail("Expected incompatibleHost for mismatched __text digest, got \(err)")
            }
            XCTAssertTrue(report.mismatches.contains { $0.kind == .binaryTextDigest })
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDir.path))
    }

    func testOriginalIconOptionSkipsBiliIconsAndPreservesHostIconKeys() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        let inputIPA = tempDir.appendingPathComponent("orig-icon-input.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: inputIPA, manifest: manifest)

        let session = try engine.openInputSession(at: inputIPA)
        let host = try engine.inspectHost(session: session)
        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            customProfiles: [kitCtx.runtimeProfile],
            inputSession: session
        )
        guard case .matched(let config) = matchResult else {
            return XCTFail("Expected match")
        }

        let outDir = tempDir.appendingPathComponent("orig-icon-out", isDirectory: true)
        let options = PatchOptions(applyCustomBiliIcons: false, enableAutoAdaptation: true)
        let result = try engine.applyPatch(
            configuration: config,
            sourceIPAURL: inputIPA,
            workingDirectory: outDir,
            options: options,
            inputSession: session
        )

        XCTAssertFalse(result.appliedCustomBiliIcons)
        XCTAssertEqual(result.suggestedExportFilename, "Arknights-\(host.version)-b\(host.build)-bili.ipa")
        XCTAssertFalse(result.addedEntries.contains { $0.contains("ABAppIcon") })

        // Verify unmodified host binaries were NOT re-deflated (only UnityFramework + Info.plist modified!).
        XCTAssertEqual(result.modifiedEntries.count, 2)

        let outReader = try Zip64Reader(url: result.outputURL)
        XCTAssertFalse(outReader.entryNames.contains { $0.contains("ABAppIcon") })

        let patchedPlistData = try outReader.readData(named: "Payload/Arknights.app/Info.plist")
        let plistObj = try PropertyListSerialization.propertyList(from: patchedPlistData, options: [], format: nil)
        let plist = try XCTUnwrap(plistObj as? [String: Any])
        XCTAssertNil(plist["CFBundleIcons"])
        XCTAssertNil(plist["CFBundleIcons~ipad"])
        let u8 = try XCTUnwrap(plist["U8SDK"] as? [String: Any])
        XCTAssertEqual(u8["Channel"] as? Int, 2)
    }

    func testManualCustomProfileMatchesFutureVersionWithoutUpdatingApp() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        let futureUUID = "11223344-5566-7788-99aa-bbccddeeff00"
        var cfg = SyntheticIPABuilder.Configuration()
        cfg.version = "2.9.0"
        cfg.build = "99"
        cfg.overrideUnityUUID = futureUUID
        let futureIPA = tempDir.appendingPathComponent("arknights-2.9.0.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: futureIPA, manifest: manifest, config: cfg)

        let manualOffsets = IL2CPPOffsetSet(
            sdkInterfaceClassSlot: 0x0c10_0008,
            sdkExternalToolsClassSlot: 0x0c10_0010,
            sdkMetaClassSlot: 0x0c10_0018,
            networkerTypeSlot: 0x0c10_0020,
            networkerExpectedClass: 0x0650_1000,
            gameFlowClassSlot: 0x0c10_0028,
            getNetworkConfigFn: 0x0780_1000,
            overrideNetworkOptionsFn: 0x0780_1200,
            createStringFn: 0x07e0_1000,
            internalSDKMetaFn: 0x06d0_1000,
            sdkMetaCtorFn: 0x06d0_2000,
            clearAuthStatusFn: 0x06d0_3000,
            clearLoginStatusFn: 0x06d0_4000,
            getCurrentSceneFn: 0x0190_1000
        )
        let customProfile = RuntimeOffsetProfile(
            name: "明日方舟 2.9.0 (build 99) 手工适配",
            revision: "7.5-2.9.0-manual-r1",
            version: "2.9.0",
            build: "99",
            unityUUID: futureUUID,
            il2cppOffsets: manualOffsets
        )

        let session = try engine.openInputSession(at: futureIPA)
        let host = try engine.inspectHost(session: session)
        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            customProfiles: [customProfile],
            options: PatchOptions(applyCustomBiliIcons: true, enableAutoAdaptation: false),
            sourceIPAURL: futureIPA,
            inputSession: session
        )

        guard case .matched(let config) = matchResult else {
            return XCTFail("Expected manual custom profile match")
        }
        XCTAssertEqual(config.adaptationMode, .manualCustomProfile)

        let outDir = tempDir.appendingPathComponent("future-manual-out", isDirectory: true)
        let result = try engine.applyPatch(
            configuration: config,
            sourceIPAURL: futureIPA,
            workingDirectory: outDir,
            inputSession: session
        )
        XCTAssertEqual(result.adaptationMode, .manualCustomProfile)
        XCTAssertEqual(result.revision, "7.5-2.9.0-manual-r1")
        XCTAssertEqual(result.suggestedExportFilename, "Arknights-2.9.0-b99-bili.ipa")

        // Second run into same outputDir with default `overwriteExistingOutput = false` MUST refuse without deleting first output!
        let firstSHA = try FileHasher.sha256Hex(of: result.outputURL)
        XCTAssertThrowsError(
            try engine.applyPatch(configuration: config, sourceIPAURL: futureIPA, workingDirectory: outDir)
        ) { err in
            guard case PatchError.outputAlreadyExists = err else {
                return XCTFail("Expected outputAlreadyExists, got \(err)")
            }
        }
        XCTAssertEqual(try FileHasher.sha256Hex(of: result.outputURL), firstSHA)

        // Verify injected `ABRuntimeProfile.plist` carries the exact manual offsets.
        let outReader = try Zip64Reader(url: result.outputURL)
        let runtimePlistData = try outReader.readData(named: "Payload/Arknights.app/ABRuntimeProfile.plist")
        let rtProfile = try RuntimeOffsetProfile.decode(from: runtimePlistData)
        XCTAssertEqual(rtProfile.version, "2.9.0")
        XCTAssertEqual(rtProfile.unityUUID, futureUUID)
        XCTAssertEqual(rtProfile.il2cppOffsets, manualOffsets)
    }

    func testSanitizedExportFilenameBlocksPathSeparatorsAndTraversal() {
        let name = PatchApplicator.makeSafeExportFilename(
            version: "../../2.9/evil\\x",
            build: "../99/bad",
            applyCustomBiliIcons: true
        )
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.contains("\\"))
        XCTAssertFalse(name.contains(".."))
        XCTAssertTrue(name.hasPrefix("Arknights-"))
        XCTAssertTrue(name.hasSuffix("-bili.ipa"))
    }

    func testUniversalAutoAdaptationEndToEndAndSelfCheckWithoutLegacyBaseline() throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let manifest = kitCtx.manifest

        // 1. Real-shaped future v29.1 IPA (no external `--profile`) must succeed via universal auto-adaptation & self-check.
        let fixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            sdkInterfaceSizeOverride: 0xe0,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            shiftHostAndSDKMetaFields: true
        )
        var autoCfg = SyntheticIPABuilder.Configuration()
        autoCfg.version = "2.9.01"
        autoCfg.build = "95"
        autoCfg.customUnityFrameworkData = fixture.unityFramework
        autoCfg.customGlobalMetadataData = fixture.globalMetadata
        let autoIPA = tempDir.appendingPathComponent("arknights-2.9.01-auto.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: autoIPA, manifest: manifest, config: autoCfg)

        let (checkedHost, checkReport) = try engine.selfCheckAutoResolver(ipaURL: autoIPA)
        XCTAssertEqual(checkedHost.version, "2.9.01")
        XCTAssertTrue(checkReport.isConfirmedCompatible)
        XCTAssertEqual(checkReport.profile?.il2cppOffsets, fixture.expectedOffsets)
        XCTAssertEqual(checkReport.profile?.fieldOffsets?.sdkInterfaceSDKMeta, 0xd0)

        let session = try engine.openInputSession(at: autoIPA)
        let host = try engine.inspectHost(session: session)
        let matchResult = try engine.matchCompatibility(
            for: host,
            verifiedKits: kits,
            options: PatchOptions(applyCustomBiliIcons: true, enableAutoAdaptation: true),
            sourceIPAURL: autoIPA,
            inputSession: session
        )
        guard case .matched(let config) = matchResult else {
            return XCTFail("Expected universal auto-adaptation match for synthetic 2.9.01 IPA, got: \(matchResult)")
        }
        XCTAssertEqual(config.adaptationMode, .autoResolved)

        let outDir = tempDir.appendingPathComponent("auto-e2e-out", isDirectory: true)
        let result = try engine.applyPatch(
            configuration: config,
            sourceIPAURL: autoIPA,
            workingDirectory: outDir,
            inputSession: session
        )
        XCTAssertEqual(result.adaptationMode, .autoResolved)
        XCTAssertTrue(result.zipCRCVerified)

        let outReader = try Zip64Reader(url: result.outputURL)
        let runtimePlistData = try outReader.readData(named: "Payload/Arknights.app/ABRuntimeProfile.plist")
        let rtProfile = try RuntimeOffsetProfile.decode(from: runtimePlistData)
        XCTAssertEqual(rtProfile.version, "2.9.01")
        XCTAssertEqual(rtProfile.il2cppOffsets, fixture.expectedOffsets)
        XCTAssertEqual(rtProfile.fieldOffsets?.sdkInterfaceSDKMeta, 0xd0)
        XCTAssertEqual(rtProfile.fieldOffsets?.networkerOverrideConfigs, 0x60)

        let patchedPlistData = try outReader.readData(named: "Payload/Arknights.app/Info.plist")
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: patchedPlistData, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(plist["CFBundleShortVersionString"] as? String, "2.9.01")
        let u8 = try XCTUnwrap(plist["U8SDK"] as? [String: Any])
        XCTAssertEqual(u8["Channel"] as? Int, 2)

        // 2. Encrypted IPA must fail prerequisites cleanly without invoking auto-adaptation.
        var encryptedCfg = SyntheticIPABuilder.Configuration()
        encryptedCfg.encryptMainBinary = true
        let encryptedIPA = tempDir.appendingPathComponent("encrypted-host.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: encryptedIPA, manifest: manifest, config: encryptedCfg)

        let encHost = try engine.inspectHost(at: encryptedIPA)
        let encMatch = try engine.matchCompatibility(
            for: encHost,
            verifiedKits: kits,
            options: PatchOptions(applyCustomBiliIcons: true, enableAutoAdaptation: true),
            sourceIPAURL: encryptedIPA
        )
        guard case .incompatible(let encReport) = encMatch else {
            return XCTFail("Encrypted IPA must be rejected as incompatible")
        }
        XCTAssertFalse(encReport.autoAdaptationAttempted)
        XCTAssertTrue(encReport.isEncrypted)

        XCTAssertThrowsError(try engine.selfCheckAutoResolver(ipaURL: encryptedIPA)) { err in
            guard case PatchError.autoResolutionFailed(let msg) = err else {
                return XCTFail("Expected autoResolutionFailed, got \(err)")
            }
            XCTAssertTrue(msg.contains("前置条件"))
        }
    }

    func testIL2CPPAutoResolverWithChainedFixupsByteLevelABIAndAmbiguityGating() throws {
        let host = HostIPAProfile(
            sourceFileName: "Arknights-2.8.0.ipa",
            sourceFileSize: 100_000,
            appRoot: "Payload/Arknights.app/",
            displayName: "明日方舟",
            bundleID: "com.hypergryph.arknights",
            version: "2.8.0",
            build: "80",
            executableName: "Arknights",
            minimumOSVersion: "13.0",
            entryCount: 10,
            binaries: []
        )

        // 1. Valid fixture with Chained Fixups, high-bit UInt64 garbage in __DATA, compiled fieldOffsets & instance sizes.
        let validFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false
        )

        let resolver = IL2CPPAutoResolver()
        let report = try resolver.resolve(
            globalMetadataData: validFixture.globalMetadata,
            unityFrameworkData: validFixture.unityFramework,
            hostProfile: host
        )

        XCTAssertTrue(report.isConfirmedCompatible)
        let profile = try XCTUnwrap(report.profile)
        XCTAssertEqual(report.metadataVersion, 29)
        XCTAssertEqual(profile.unityUUID, validFixture.unityUUID)
        XCTAssertEqual(profile.il2cppOffsets, validFixture.expectedOffsets)
        XCTAssertEqual(report.sdkMetaFieldsVerified.count, 6)
        XCTAssertEqual(report.networkConfigStringFieldCount, 12)
        XCTAssertNotNil(profile.unityTextSHA256)

        let comparisons = IL2CPPAutoResolver.compare(resolved: profile.il2cppOffsets, against: validFixture.expectedOffsets)
        XCTAssertEqual(comparisons.count, 18)
        XCTAssertTrue(comparisons.allSatisfy(\.isMatch))

        let sdkInterfaceItem = try XCTUnwrap(report.items.first { $0.key == "sdkInterfaceClassSlot" })
        XCTAssertTrue(sdkInterfaceItem.strategy.contains("ARM64"))
        XCTAssertEqual(sdkInterfaceItem.candidateCount, 1)

        // 2. Same field types & order, but compiled `NetworkConfig` byte size changed from 104 -> 112 -> MUST REJECT!
        let shiftedSizeFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: 128, // 128 - 16 = 112 != 104
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false
        )
        XCTAssertThrowsError(
            try resolver.resolve(
                globalMetadataData: shiftedSizeFixture.globalMetadata,
                unityFrameworkData: shiftedSizeFixture.unityFramework,
                hostProfile: host
            )
        ) { err in
            guard case PatchError.autoResolutionFailed(let msg) = err else {
                return XCTFail("Expected autoResolutionFailed, got \(err)")
            }
            XCTAssertTrue(msg.contains("104"))
        }

        // 3. Two slots both intersected by helper ARM64 ADRP+LDR -> MUST return `.candidatesUnverified` (never silently pick first!).
        let ambiguousFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: true,
            emitDuplicateNetworkerSlotInDataConst: false
        )
        let ambigReport = try resolver.resolve(
            globalMetadataData: ambiguousFixture.globalMetadata,
            unityFrameworkData: ambiguousFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(ambigReport.isConfirmedCompatible)
        XCTAssertNil(ambigReport.profile)
        XCTAssertFalse(ambigReport.unverifiedReasons.isEmpty)

        // 4. Multiple candidates where ONLY ONE sits in primary `__DATA.__data` (and another in `__DATA_CONST.__const`),
        // without cross-check disambiguation -> MUST return `.candidatesUnverified` (never auto-approve by section alone!).
        let sectionHintOnlyFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: true
        )
        let sectionHintReport = try resolver.resolve(
            globalMetadataData: sectionHintOnlyFixture.globalMetadata,
            unityFrameworkData: sectionHintOnlyFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(sectionHintReport.isConfirmedCompatible)
        XCTAssertNil(sectionHintReport.profile)
        XCTAssertTrue(
            sectionHintReport.unverifiedReasons.contains { $0.contains("networkerTypeSlot") && $0.contains("__DATA.__data") },
            "Expected unverified reason noting __DATA.__data hint for networkerTypeSlot, got: \(sectionHintReport.unverifiedReasons)"
        )
        let networkerItem = try XCTUnwrap(sectionHintReport.items.first { $0.key == "networkerTypeSlot" })
        XCTAssertEqual(networkerItem.candidateCount, 2)
        // 5. Early fast-path RET preceding slow-path ADRP+LDR init must still resolve uniquely!
        let earlyRetFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            prependEarlyRetBeforeSDKInterfaceSlot: true
        )
        let earlyRetReport = try resolver.resolve(
            globalMetadataData: earlyRetFixture.globalMetadata,
            unityFrameworkData: earlyRetFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertTrue(earlyRetReport.isConfirmedCompatible)
        XCTAssertEqual(earlyRetReport.profile?.il2cppOffsets, earlyRetFixture.expectedOffsets)

        // 6. Shrunk U8SDKInterface instance size (< 0xc8) must fail ABI gating cleanly!
        let shrunkSDKFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            sdkInterfaceSizeOverride: 0x40
        )
        let shrunkReport = try resolver.resolve(
            globalMetadataData: shrunkSDKFixture.globalMetadata,
            unityFrameworkData: shrunkSDKFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(shrunkReport.isConfirmedCompatible)
        XCTAssertTrue(shrunkReport.unverifiedReasons.contains { $0.contains("U8SDKInterface") })
    }

    func testCancellationPropagatesUnwrappedFromAutoResolver() async throws {
        let kitCtx = try SyntheticIPABuilder.createSyntheticKitEngine(in: tempDir)
        let engine = kitCtx.engine
        let kits = kitCtx.verifiedKits
        let ipaURL = tempDir.appendingPathComponent("cancel-auto.ipa")
        try SyntheticIPABuilder.createSyntheticIPA(at: ipaURL, manifest: kits[0].manifest)
        let host = try engine.inspectHost(at: ipaURL)

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try IL2CPPAutoResolver().resolve(sourceIPAURL: ipaURL, hostProfile: host)
        }
        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected unwrapped CancellationError!
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }
    }

    func testRuntimeOffsetsSegmentBoundsAndAlignmentPreflight() throws {
        let fixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: false,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false
        )

        // 1. Valid offsets inside __TEXT.__text (4B aligned) and __DATA (8B aligned) must pass cleanly.
        let validMismatches = MachOParser.validateRuntimeOffsets(
            fixture.expectedOffsets,
            againstMachOData: fixture.unityFramework
        )
        XCTAssertTrue(validMismatches.isEmpty, "Unexpected mismatches: \(validMismatches)")

        // 2. Misaligned function RVA, out-of-segment function RVA, and data slot pointing into __TEXT must all be rejected.
        let o = fixture.expectedOffsets
        let badOffsets = IL2CPPOffsetSet(
            sdkInterfaceClassSlot: o.getNetworkConfigFn, // points into __TEXT instead of __DATA
            sdkExternalToolsClassSlot: o.sdkExternalToolsClassSlot + 4, // not 8-byte aligned
            sdkMetaClassSlot: o.sdkMetaClassSlot,
            networkerTypeSlot: o.networkerTypeSlot,
            networkerExpectedClass: 0,
            gameFlowClassSlot: o.gameFlowClassSlot,
            getNetworkConfigFn: o.getNetworkConfigFn + 2, // not 4-byte aligned
            overrideNetworkOptionsFn: 0x0999_0000, // outside all mapped segments
            createStringFn: o.createStringFn,
            internalSDKMetaFn: o.internalSDKMetaFn,
            sdkMetaCtorFn: o.sdkMetaCtorFn,
            clearAuthStatusFn: o.clearAuthStatusFn,
            clearLoginStatusFn: o.clearLoginStatusFn,
            getCurrentSceneFn: o.getCurrentSceneFn
        )
        let badMismatches = MachOParser.validateRuntimeOffsets(
            badOffsets,
            againstMachOData: fixture.unityFramework
        )
        XCTAssertEqual(badMismatches.count, 4, "Expected 4 offset violations, got \(badMismatches)")
        XCTAssertTrue(badMismatches.contains { $0.fieldLabel.contains("sdkInterfaceClassSlot") })
        XCTAssertTrue(badMismatches.contains { $0.fieldLabel.contains("sdkExternalToolsClassSlot") })
        XCTAssertTrue(badMismatches.contains { $0.fieldLabel.contains("getNetworkConfigFn") })
        XCTAssertTrue(badMismatches.contains { $0.fieldLabel.contains("overrideNetworkOptionsFn") })
    }

    func testIL2CPPAutoResolverWith92ByteTypeDefAndSharedGenericSingleton() throws {
        // Mirrors Arknights 2.8.01 (Build 84) IL2CPP v29.1 layout:
        // - 92-byte Il2CppTypeDefinition with +4 shift on methodCount/fieldCount
        // - Shared `Singleton<object>.get_instance` (typeEnum == 0x1c) in GenericMethodTable
        let fixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: false,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            typeDefStride: 92,
            useSharedObjectSingleton: true
        )
        let host = HostIPAProfile(
            sourceFileName: "Arknights-2.8.01-test.ipa",
            sourceFileSize: 123_456,
            appRoot: "Payload/Arknights.app/",
            displayName: "明日方舟",
            bundleID: "com.hypergryph.arknights",
            version: "2.8.01",
            build: "84",
            executableName: "Arknights",
            minimumOSVersion: "13.0",
            entryCount: 10,
            binaries: []
        )
        let resolver = IL2CPPAutoResolver()
        let report = try resolver.resolve(
            globalMetadataData: fixture.globalMetadata,
            unityFrameworkData: fixture.unityFramework,
            hostProfile: host
        )
        XCTAssertTrue(report.isConfirmedCompatible, "Expected 92B v29.1 layout to resolve cleanly, got: \(report.unverifiedReasons)")
        let profile = try XCTUnwrap(report.profile)
        XCTAssertEqual(profile.il2cppOffsets, fixture.expectedOffsets)
        XCTAssertEqual(profile.il2cppOffsets.networkerExpectedClass, fixture.expectedOffsets.networkerExpectedClass)
    }

    func testIL2CPPAutoResolverHandlesShiftedHostAndSDKMetaFieldOffsets() throws {
        let fixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            sdkInterfaceSizeOverride: 0xe0,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            shiftHostAndSDKMetaFields: true
        )
        let host = HostIPAProfile(
            sourceFileName: "Arknights-2.9.01-shifted.ipa",
            sourceFileSize: 123_456,
            appRoot: "Payload/Arknights.app/",
            displayName: "明日方舟",
            bundleID: "com.hypergryph.arknights",
            version: "2.9.01",
            build: "90",
            executableName: "Arknights",
            minimumOSVersion: "13.0",
            entryCount: 10,
            binaries: []
        )
        let resolver = IL2CPPAutoResolver()
        let report = try resolver.resolve(
            globalMetadataData: fixture.globalMetadata,
            unityFrameworkData: fixture.unityFramework,
            hostProfile: host
        )
        XCTAssertTrue(report.isConfirmedCompatible, "Expected shifted field offsets to resolve cleanly, got: \(report.unverifiedReasons)")
        let profile = try XCTUnwrap(report.profile)
        let fo = try XCTUnwrap(profile.fieldOffsets)
        XCTAssertEqual(fo.sdkInterfaceInstance, 0x08)
        XCTAssertEqual(fo.sdkInterfaceIsNativePlugin, 0xc8)
        XCTAssertEqual(fo.sdkInterfaceSDKMeta, 0xd0)
        XCTAssertEqual(fo.sdkExternalToolsInstance, 0x20)
        XCTAssertEqual(fo.sdkExternalToolsPlugin, 0x28)
        XCTAssertEqual(fo.networkerOverrideConfigs, 0x60)
        // SDKMeta with extra `pad` field @ 0x10 and `appCode`/`extension` swapped:
        XCTAssertEqual(fo.sdkMetaAppID, 0x18)
        XCTAssertEqual(fo.sdkMetaAppKey, 0x20)
        XCTAssertEqual(fo.sdkMetaChannel, 0x28)
        XCTAssertEqual(fo.sdkMetaWorldId, 0x30)
        XCTAssertEqual(fo.sdkMetaExtension, 0x40)
        XCTAssertEqual(fo.sdkMetaAppCode, 0x38)

        let plistData = try profile.encodeToRuntimeProfilePlistData()
        let decoded = try RuntimeOffsetProfile.decode(from: plistData)
        XCTAssertEqual(decoded.fieldOffsets, fo)
    }

    func testIL2CPPAutoResolverRejectsMissingHostFields() throws {
        let host = HostIPAProfile(
            sourceFileName: "Arknights-2.9.0-missing-fields.ipa",
            sourceFileSize: 123_456,
            appRoot: "Payload/Arknights.app/",
            displayName: "明日方舟",
            bundleID: "com.hypergryph.arknights",
            version: "2.9.0",
            build: "91",
            executableName: "Arknights",
            minimumOSVersion: "13.0",
            entryCount: 10,
            binaries: []
        )
        let resolver = IL2CPPAutoResolver()

        // 1. Missing all 6 host fields must fail-closed instead of falling back to 2.7.91 offsets.
        let allMissingNames: [String] = [
            "m_instance", "m_isNativePlugin", "m_sdkMeta",
            "s_instance", "s_plugin", "m_overrideNetworkConfigs"
        ]
        let missingAllFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            omitHostFields: Set(allMissingNames)
        )
        let missingAllReport = try resolver.resolve(
            globalMetadataData: missingAllFixture.globalMetadata,
            unityFrameworkData: missingAllFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(missingAllReport.isConfirmedCompatible)
        XCTAssertNil(missingAllReport.profile)
        for name in allMissingNames {
            XCTAssertTrue(
                missingAllReport.unverifiedReasons.contains { $0.contains(name) },
                "Expected missing-field reason for \(name), got: \(missingAllReport.unverifiedReasons)"
            )
        }

        // 2. Missing single required host field (`m_sdkMeta`) must also reject export.
        let missingSingleFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            omitHostFields: ["m_sdkMeta"]
        )
        let missingSingleReport = try resolver.resolve(
            globalMetadataData: missingSingleFixture.globalMetadata,
            unityFrameworkData: missingSingleFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(missingSingleReport.isConfirmedCompatible)
        XCTAssertNil(missingSingleReport.profile)
        XCTAssertTrue(
            missingSingleReport.unverifiedReasons.contains { $0.contains("m_sdkMeta") },
            "Expected missing-field reason for m_sdkMeta, got: \(missingSingleReport.unverifiedReasons)"
        )
    }

    func testIL2CPPAutoResolverRejectsIncompatibleHostFieldTypes() throws {
        let host = HostIPAProfile(
            sourceFileName: "Arknights-2.9.0-bad-types.ipa",
            sourceFileSize: 123_456,
            appRoot: "Payload/Arknights.app/",
            displayName: "明日方舟",
            bundleID: "com.hypergryph.arknights",
            version: "2.9.0",
            build: "92",
            executableName: "Arknights",
            minimumOSVersion: "13.0",
            entryCount: 10,
            binaries: []
        )
        let resolver = IL2CPPAutoResolver()

        // 1. `m_isNativePlugin` changed from System.Nullable<bool> to plain System.Boolean (0x02).
        let plainBoolFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            overrideIsNativePluginTypeIndex: 10
        )
        let plainBoolReport = try resolver.resolve(
            globalMetadataData: plainBoolFixture.globalMetadata,
            unityFrameworkData: plainBoolFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(plainBoolReport.isConfirmedCompatible)
        XCTAssertNil(plainBoolReport.profile)
        XCTAssertTrue(
            plainBoolReport.unverifiedReasons.contains { $0.contains("m_isNativePlugin") },
            "Expected m_isNativePlugin type mismatch reason, got: \(plainBoolReport.unverifiedReasons)"
        )

        // 2. `m_sdkMeta` changed from U8.SDK.SDKMeta to System.String (0x0e).
        let stringMetaFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            overrideSDKMetaFieldTypeIndex: 0
        )
        let stringMetaReport = try resolver.resolve(
            globalMetadataData: stringMetaFixture.globalMetadata,
            unityFrameworkData: stringMetaFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(stringMetaReport.isConfirmedCompatible)
        XCTAssertNil(stringMetaReport.profile)
        XCTAssertTrue(
            stringMetaReport.unverifiedReasons.contains { $0.contains("m_sdkMeta") },
            "Expected m_sdkMeta type mismatch reason, got: \(stringMetaReport.unverifiedReasons)"
        )

        // 3. `m_overrideNetworkConfigs` changed to generic ValueType struct (System.Nullable<bool>) instead of managed reference.
        let valueTypeConfigsFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            overrideNetworkerConfigsTypeIndex: 18
        )
        let valueTypeConfigsReport = try resolver.resolve(
            globalMetadataData: valueTypeConfigsFixture.globalMetadata,
            unityFrameworkData: valueTypeConfigsFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(valueTypeConfigsReport.isConfirmedCompatible)
        XCTAssertNil(valueTypeConfigsReport.profile)
        XCTAssertTrue(
            valueTypeConfigsReport.unverifiedReasons.contains { $0.contains("m_overrideNetworkConfigs") },
            "Expected m_overrideNetworkConfigs type mismatch reason, got: \(valueTypeConfigsReport.unverifiedReasons)"
        )
    }

    func testIL2CPPAutoResolverRejectsMissingSDKMetaInstanceSize() throws {
        let fixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            typeDefStride: 92,
            useSharedObjectSingleton: true,
            omitSDKMetaInstanceSize: true
        )
        let host = HostIPAProfile(
            sourceFileName: "Arknights-2.9.0-missing-sdkmeta-size.ipa",
            sourceFileSize: 123_456,
            appRoot: "Payload/Arknights.app/",
            displayName: "明日方舟",
            bundleID: "com.hypergryph.arknights",
            version: "2.9.0",
            build: "93",
            executableName: "Arknights",
            minimumOSVersion: "13.0",
            entryCount: 10,
            binaries: []
        )
        let report = try IL2CPPAutoResolver().resolve(
            globalMetadataData: fixture.globalMetadata,
            unityFrameworkData: fixture.unityFramework,
            hostProfile: host
        )
        XCTAssertFalse(report.isConfirmedCompatible)
        XCTAssertNil(report.profile)
        XCTAssertTrue(
            report.unverifiedReasons.contains { $0.contains("SDKMeta") && $0.contains("instance_size") },
            "Expected missing SDKMeta instance_size reason, got: \(report.unverifiedReasons)"
        )
    }

    func testOptionalUnityQoLOffsetsResolveRoundTripAndValidate() throws {
        let host = HostIPAProfile(
            sourceFileName: "Arknights-2.9.99-qol.ipa",
            sourceFileSize: 123_456,
            appRoot: "Payload/Arknights.app/",
            displayName: "明日方舟",
            bundleID: "com.hypergryph.arknights",
            version: "2.9.99",
            build: "120",
            executableName: "Arknights",
            minimumOSVersion: "13.0",
            entryCount: 10,
            binaries: []
        )
        let fixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            includeOptionalUnityQoLMethods: true
        )
        let report = try IL2CPPAutoResolver().resolve(
            globalMetadataData: fixture.globalMetadata,
            unityFrameworkData: fixture.unityFramework,
            hostProfile: host
        )
        XCTAssertTrue(report.isConfirmedCompatible)
        let profile = try XCTUnwrap(report.profile)
        XCTAssertEqual(profile.il2cppOffsets.setTargetFrameRateFn, 0x4780)
        XCTAssertEqual(profile.il2cppOffsets.setAudioVolumeFn, 0x4800)

        // JSON & binary ABRuntimeProfile.plist round-trip.
        let jsonData = try profile.encodeToPrettyJSONData()
        let fromJSON = try RuntimeOffsetProfile.decode(from: jsonData)
        XCTAssertEqual(fromJSON.il2cppOffsets.setTargetFrameRateFn, 0x4780)
        XCTAssertEqual(fromJSON.il2cppOffsets.setAudioVolumeFn, 0x4800)

        let plistData = try profile.encodeToRuntimeProfilePlistData()
        let fromPlist = try RuntimeOffsetProfile.decode(from: plistData)
        XCTAssertEqual(fromPlist.il2cppOffsets.setTargetFrameRateFn, 0x4780)
        XCTAssertEqual(fromPlist.il2cppOffsets.setAudioVolumeFn, 0x4800)

        // Mach-O validator accepts valid optional RVAs and rejects misaligned/out-of-bounds optional RVAs.
        XCTAssertTrue(MachOParser.validateRuntimeOffsets(profile.il2cppOffsets, againstMachOData: fixture.unityFramework).isEmpty)

        let badOptionalOffsets = IL2CPPOffsetSet(
            sdkInterfaceClassSlot: profile.il2cppOffsets.sdkInterfaceClassSlot,
            sdkExternalToolsClassSlot: profile.il2cppOffsets.sdkExternalToolsClassSlot,
            sdkMetaClassSlot: profile.il2cppOffsets.sdkMetaClassSlot,
            networkerTypeSlot: profile.il2cppOffsets.networkerTypeSlot,
            networkerExpectedClass: profile.il2cppOffsets.networkerExpectedClass,
            gameFlowClassSlot: profile.il2cppOffsets.gameFlowClassSlot,
            getNetworkConfigFn: profile.il2cppOffsets.getNetworkConfigFn,
            overrideNetworkOptionsFn: profile.il2cppOffsets.overrideNetworkOptionsFn,
            createStringFn: profile.il2cppOffsets.createStringFn,
            internalSDKMetaFn: profile.il2cppOffsets.internalSDKMetaFn,
            sdkMetaCtorFn: profile.il2cppOffsets.sdkMetaCtorFn,
            clearAuthStatusFn: profile.il2cppOffsets.clearAuthStatusFn,
            clearLoginStatusFn: profile.il2cppOffsets.clearLoginStatusFn,
            getCurrentSceneFn: profile.il2cppOffsets.getCurrentSceneFn,
            setTargetFrameRateFn: 0x4782, // unaligned!
            setAudioVolumeFn: 0x9000      // outside __TEXT.__text!
        )
        let mismatches = MachOParser.validateRuntimeOffsets(badOptionalOffsets, againstMachOData: fixture.unityFramework)
        XCTAssertEqual(mismatches.count, 2)

        // Non-static methods with matching names/signatures MUST be skipped (never bound as static C function pointers).
        let nonStaticFixture = try SyntheticIL2CPPFixture.build(
            useChainedFixups: true,
            networkConfigStringFields: 12,
            networkConfigDevOffsetOverride: nil,
            networkConfigSizeOverride: nil,
            emitAmbiguousDoubleIntersect: false,
            emitDuplicateNetworkerSlotInDataConst: false,
            includeOptionalUnityQoLMethods: true,
            optionalUnityQoLMethodsStatic: false
        )
        let nonStaticReport = try IL2CPPAutoResolver().resolve(
            globalMetadataData: nonStaticFixture.globalMetadata,
            unityFrameworkData: nonStaticFixture.unityFramework,
            hostProfile: host
        )
        XCTAssertTrue(nonStaticReport.isConfirmedCompatible)
        let nonStaticProfile = try XCTUnwrap(nonStaticReport.profile)
        XCTAssertEqual(nonStaticProfile.il2cppOffsets.setTargetFrameRateFn, 0)
        XCTAssertEqual(nonStaticProfile.il2cppOffsets.setAudioVolumeFn, 0)
    }
}

// MARK: - Synthetic IL2CPP v29 + ARM64 Mach-O Fixture Builder (with Parameters, FieldOffsets & TypeDefinitionSizes)

private struct SyntheticIL2CPPFixture {
    let unityUUID: String
    let globalMetadata: Data
    let unityFramework: Data
    let expectedOffsets: IL2CPPOffsetSet

    static func build(
        useChainedFixups: Bool,
        networkConfigStringFields: Int,
        networkConfigDevOffsetOverride: Int32?,
        networkConfigSizeOverride: UInt32?,
        emitAmbiguousDoubleIntersect: Bool,
        emitDuplicateNetworkerSlotInDataConst: Bool,
        prependEarlyRetBeforeSDKInterfaceSlot: Bool = false,
        sdkInterfaceSizeOverride: UInt32? = nil,
        typeDefStride: Int = 88,
        useSharedObjectSingleton: Bool = false,
        shiftHostAndSDKMetaFields: Bool = false,
        omitHostFields: Set<String> = [],
        overrideIsNativePluginTypeIndex: Int32? = nil,
        overrideSDKMetaFieldTypeIndex: Int32? = nil,
        overrideNetworkerConfigsTypeIndex: Int32? = nil,
        omitSDKMetaInstanceSize: Bool = false,
        includeOptionalUnityQoLMethods: Bool = false,
        optionalUnityQoLMethodsStatic: Bool = true
    ) throws -> SyntheticIL2CPPFixture {
        var strBytes = Data([0])
        var strMap: [String: UInt32] = ["": 0]
        func addStr(_ s: String) -> UInt32 {
            if let existing = strMap[s] { return existing }
            let idx = UInt32(strBytes.count)
            strBytes.append(contentsOf: s.utf8)
            strBytes.append(0)
            strMap[s] = idx
            return idx
        }

        // Types:
        // 0: System.String (mscorlib.dll)
        // 1: Torappu.Singleton`1 (Assembly-CSharp.dll)
        // 2: Torappu.Network.NetworkConfig (Assembly-CSharp.dll) -> ValueType (104B)
        // 3: Torappu.Network.Networker (Assembly-CSharp.dll) -> parentIndex = 9 (GENERICINST Singleton<Networker>)
        // 4: U8.SDK.U8SDKInterface (Assembly-CSharp.dll)
        // 5: U8.SDK.SDKExternalTools (Assembly-CSharp.dll)
        // 6: U8.SDK.SDKMeta (Assembly-CSharp.dll)
        // 7: Torappu.GameFlowController (Assembly-CSharp.dll)
        // 8: Torappu.Network.NetworkOverride (Assembly-CSharp.dll) -> ValueType (112B: bool @ 0, NetworkConfig @ 8)
        // 9: System.Nullable`1 (Assembly-CSharp.dll) -> ValueType (bool hasValue, VAR value)
        //
        // Il2CppType table indices (types[]):
        // 0: STRING (0x0e)
        // 1: CLASS Singleton`1
        // 2: VALUETYPE NetworkConfig
        // 3: CLASS Networker
        // 4: CLASS U8SDKInterface
        // 5: CLASS SDKExternalTools
        // 6: CLASS SDKMeta
        // 7: CLASS GameFlowController
        // 8: VALUETYPE NetworkOverride
        // 9: GENERICINST Singleton<Networker>
        // 10: BOOLEAN (0x02)
        // 11: VOID (0x01)
        // 12: PTR (0x0f) (sbyte*)
        // 13: I4 (0x08) (int32)
        // 14: OBJECT (0x1c)
        // 15: STATIC CLASS U8SDKInterface
        // 16: VAR (0x13)
        // 17: VALUETYPE Nullable`1
        // 18: GENERICINST Nullable<bool>
        // 19: STATIC CLASS SDKExternalTools
        // 20: STATIC OBJECT (0x1c)

        var fields: [(nameIdx: UInt32, typeIdx: Int32, token: UInt32)] = []
        let netCfgFieldStart = Int32(fields.count)
        for i in 0..<networkConfigStringFields {
            fields.append((addStr("url\(i)"), 0, UInt32(0x0400_0001 + i)))
        }
        fields.append((addStr("dev"), 10, UInt32(0x0400_0099)))
        let netCfgFieldCount = UInt16(fields.count) - UInt16(netCfgFieldStart)

        let sdkMetaFieldStart = Int32(fields.count)
        let metaNames: [String] = shiftHostAndSDKMetaFields
            ? ["pad", "appID", "appKey", "channel", "worldId", "appCode", "extension"]
            : ["appID", "appKey", "channel", "worldId", "extension", "appCode"]
        for (i, n) in metaNames.enumerated() {
            fields.append((addStr(n), 0, UInt32(0x0400_0101 + i)))
        }
        let sdkMetaFieldCount = UInt16(metaNames.count)

        let netOverrideFieldStart = Int32(fields.count)
        fields.append((addStr("enabled"), 10, 0x0400_0201)) // BOOLEAN
        fields.append((addStr("config"), 2, 0x0400_0202))   // VALUETYPE NetworkConfig
        let netOverrideFieldCount: UInt16 = 2

        struct HostFieldSpec {
            let name: String
            let typeIdx: Int32
            let token: UInt32
            let offset: Int32
        }

        let networkerSpecs: [HostFieldSpec] = [
            .init(
                name: "m_overrideNetworkConfigs",
                typeIdx: overrideNetworkerConfigsTypeIndex ?? 9,
                token: 0x0400_0301,
                offset: shiftHostAndSDKMetaFields ? 0x60 : Int32(IL2CPPFieldOffsetSet.builtIn2791.networkerOverrideConfigs)
            ),
        ].filter { !omitHostFields.contains($0.name) }
        let networkerFieldStart = networkerSpecs.isEmpty ? 0 : Int32(fields.count)
        for f in networkerSpecs { fields.append((addStr(f.name), f.typeIdx, f.token)) }
        let networkerFieldCount = UInt16(networkerSpecs.count)

        let sdkInterfaceSpecs: [HostFieldSpec] = [
            .init(
                name: "m_instance",
                typeIdx: 15,
                token: 0x0400_0302,
                offset: shiftHostAndSDKMetaFields ? 0x08 : Int32(IL2CPPFieldOffsetSet.builtIn2791.sdkInterfaceInstance)
            ),
            .init(
                name: "m_isNativePlugin",
                typeIdx: overrideIsNativePluginTypeIndex ?? 18,
                token: 0x0400_0303,
                offset: shiftHostAndSDKMetaFields ? 0xc8 : Int32(IL2CPPFieldOffsetSet.builtIn2791.sdkInterfaceIsNativePlugin)
            ),
            .init(
                name: "m_sdkMeta",
                typeIdx: overrideSDKMetaFieldTypeIndex ?? 6,
                token: 0x0400_0304,
                offset: shiftHostAndSDKMetaFields ? 0xd0 : Int32(IL2CPPFieldOffsetSet.builtIn2791.sdkInterfaceSDKMeta)
            ),
        ].filter { !omitHostFields.contains($0.name) }
        let actualSDKInterfaceFieldStart = sdkInterfaceSpecs.isEmpty ? 0 : Int32(fields.count)
        for f in sdkInterfaceSpecs { fields.append((addStr(f.name), f.typeIdx, f.token)) }
        let sdkInterfaceFieldCount = UInt16(sdkInterfaceSpecs.count)

        let sdkExternalSpecs: [HostFieldSpec] = [
            .init(
                name: "s_instance",
                typeIdx: 19,
                token: 0x0400_0305,
                offset: shiftHostAndSDKMetaFields ? 0x20 : Int32(IL2CPPFieldOffsetSet.builtIn2791.sdkExternalToolsInstance)
            ),
            .init(
                name: "s_plugin",
                typeIdx: 20,
                token: 0x0400_0306,
                offset: shiftHostAndSDKMetaFields ? 0x28 : Int32(IL2CPPFieldOffsetSet.builtIn2791.sdkExternalToolsPlugin)
            ),
        ].filter { !omitHostFields.contains($0.name) }
        let actualSDKExternalFieldStart = sdkExternalSpecs.isEmpty ? 0 : Int32(fields.count)
        for f in sdkExternalSpecs { fields.append((addStr(f.name), f.typeIdx, f.token)) }
        let sdkExternalFieldCount = UInt16(sdkExternalSpecs.count)

        let nullableFieldStart = Int32(fields.count)
        fields.append((addStr("hasValue"), 10, 0x0400_0401)) // BOOLEAN
        fields.append((addStr("value"), 16, 0x0400_0402))    // VAR T
        let nullableFieldCount: UInt16 = 2

        // Parameter definitions table
        var params: [(nameIdx: UInt32, token: UInt32, typeIdx: Int32)] = []
        func addParams(_ typeIndices: [Int32]) -> Int32 {
            let start = Int32(params.count)
            for (i, ti) in typeIndices.enumerated() {
                params.append((addStr("p\(i)"), UInt32(0x0800_0001 + params.count), ti))
            }
            return start
        }

        let pCreateString = addParams([12, 13])       // (sbyte*, int32)
        let pOverrideNet = addParams([8, 13])         // (NetworkOverride, int32)
        let pSDKMetaCtorStr = addParams([0])          // (string)
        let pSDKMetaCtorInt = addParams([13])         // decoy 1-param overload (int32) to prove typed signature match!
        let pInt32 = addParams([13])                  // (int32) for Application.set_targetFrameRate
        let pFloat = addParams([21])                  // (float / R4) for AudioListener.set_volume

        struct MethodSpecIn {
            let name: String
            let declaringType: Int32
            let returnType: Int32
            let paramStart: Int32
            let token: UInt32
            let flags: UInt16
            let paramCount: UInt16

            init(
                name: String,
                declaringType: Int32,
                returnType: Int32,
                paramStart: Int32,
                token: UInt32,
                flags: UInt16 = 0,
                paramCount: UInt16
            ) {
                self.name = name
                self.declaringType = declaringType
                self.returnType = returnType
                self.paramStart = paramStart
                self.token = token
                self.flags = flags
                self.paramCount = paramCount
            }
        }
        var methodsIn: [MethodSpecIn] = [
            // mscorlib.dll
            .init(name: "CreateStringForSByteConstructor", declaringType: 0, returnType: 0, paramStart: pCreateString, token: 0x0600_0001, paramCount: 2),
            // Assembly-CSharp.dll
            .init(name: "get_instance", declaringType: 1, returnType: 11, paramStart: 0, token: 0x0600_0001, paramCount: 0),
            .init(name: "get_networkConfig", declaringType: 3, returnType: 2, paramStart: 0, token: 0x0600_0002, paramCount: 0),
            .init(name: "OverrideNetworkOptions", declaringType: 3, returnType: 11, paramStart: pOverrideNet, token: 0x0600_0003, paramCount: 2),
            .init(name: "get_Instance", declaringType: 4, returnType: 4, paramStart: 0, token: 0x0600_0004, paramCount: 0),
            .init(name: "_InternalSDKMeta", declaringType: 4, returnType: 6, paramStart: 0, token: 0x0600_0005, paramCount: 0),
            .init(name: "ClearAuthStatus", declaringType: 4, returnType: 11, paramStart: 0, token: 0x0600_0006, paramCount: 0),
            .init(name: "ClearLoginStatus", declaringType: 4, returnType: 11, paramStart: 0, token: 0x0600_0007, paramCount: 0),
            .init(name: "GetInstance", declaringType: 5, returnType: 5, paramStart: 0, token: 0x0600_0008, paramCount: 0),
            .init(name: ".ctor", declaringType: 6, returnType: 11, paramStart: pSDKMetaCtorInt, token: 0x0600_0009, paramCount: 1), // decoy int overload!
            .init(name: ".ctor", declaringType: 6, returnType: 11, paramStart: pSDKMetaCtorStr, token: 0x0600_000A, paramCount: 1), // real string overload!
            .init(name: "get_currentScene", declaringType: 7, returnType: 0, paramStart: 0, token: 0x0600_000B, paramCount: 0),
        ]
        if includeOptionalUnityQoLMethods {
            let qolFlags: UInt16 = optionalUnityQoLMethodsStatic ? 0x0010 : 0x0000
            methodsIn.append(.init(name: "set_targetFrameRate", declaringType: 10, returnType: 11, paramStart: pInt32, token: 0x0600_000C, flags: qolFlags, paramCount: 1))
            methodsIn.append(.init(name: "set_volume", declaringType: 11, returnType: 11, paramStart: pFloat, token: 0x0600_000D, flags: qolFlags, paramCount: 1))
        }

        struct TypeDefIn {
            let ns: String
            let name: String
            let byvalTypeIdx: Int32
            let parentIdx: Int32
            let fieldStart: Int32
            let fieldCount: UInt16
            let methodStart: Int32
            let methodCount: UInt16
        }
        var typeDefsIn: [TypeDefIn] = [
            .init(ns: "System", name: "String", byvalTypeIdx: 0, parentIdx: -1, fieldStart: 0, fieldCount: 0, methodStart: 0, methodCount: 1),
            .init(ns: "Torappu", name: "Singleton`1", byvalTypeIdx: 1, parentIdx: -1, fieldStart: 0, fieldCount: 0, methodStart: 1, methodCount: 1),
            .init(ns: "Torappu.Network", name: "NetworkConfig", byvalTypeIdx: 2, parentIdx: -1, fieldStart: netCfgFieldStart, fieldCount: netCfgFieldCount, methodStart: 0, methodCount: 0),
            .init(ns: "Torappu.Network", name: "Networker", byvalTypeIdx: 3, parentIdx: 9, fieldStart: networkerFieldStart, fieldCount: networkerFieldCount, methodStart: 2, methodCount: 2),
            .init(ns: "U8.SDK", name: "U8SDKInterface", byvalTypeIdx: 4, parentIdx: -1, fieldStart: actualSDKInterfaceFieldStart, fieldCount: sdkInterfaceFieldCount, methodStart: 4, methodCount: 4),
            .init(ns: "U8.SDK", name: "SDKExternalTools", byvalTypeIdx: 5, parentIdx: -1, fieldStart: actualSDKExternalFieldStart, fieldCount: sdkExternalFieldCount, methodStart: 8, methodCount: 1),
            .init(ns: "U8.SDK", name: "SDKMeta", byvalTypeIdx: 6, parentIdx: -1, fieldStart: sdkMetaFieldStart, fieldCount: sdkMetaFieldCount, methodStart: 9, methodCount: 2),
            .init(ns: "Torappu", name: "GameFlowController", byvalTypeIdx: 7, parentIdx: -1, fieldStart: 0, fieldCount: 0, methodStart: 11, methodCount: 1),
            .init(ns: "Torappu.Network", name: "NetworkOverride", byvalTypeIdx: 8, parentIdx: -1, fieldStart: netOverrideFieldStart, fieldCount: netOverrideFieldCount, methodStart: 0, methodCount: 0),
            .init(ns: "System", name: "Nullable`1", byvalTypeIdx: 17, parentIdx: -1, fieldStart: nullableFieldStart, fieldCount: nullableFieldCount, methodStart: 0, methodCount: 0),
        ]
        if includeOptionalUnityQoLMethods {
            typeDefsIn.append(.init(ns: "UnityEngine", name: "Application", byvalTypeIdx: 22, parentIdx: -1, fieldStart: 0, fieldCount: 0, methodStart: 12, methodCount: 1))
            typeDefsIn.append(.init(ns: "UnityEngine", name: "AudioListener", byvalTypeIdx: 23, parentIdx: -1, fieldStart: 0, fieldCount: 0, methodStart: 13, methodCount: 1))
        }

        let imgMscorlibNameIdx = addStr("mscorlib.dll")
        let imgCSharpNameIdx = addStr("Assembly-CSharp.dll")
        let methodNameIndices = methodsIn.map { addStr($0.name) }
        let typeNameIndices = typeDefsIn.map { (addStr($0.name), addStr($0.ns)) }

        var meta = Data(count: 0x100)
        func putU32(_ buf: inout Data, at off: Int, _ val: UInt32) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { buf.replaceSubrange(off..<(off + 4), with: $0) }
        }
        func putI32(_ buf: inout Data, at off: Int, _ val: Int32) {
            putU32(&buf, at: off, UInt32(bitPattern: val))
        }
        func putU16(_ buf: inout Data, at off: Int, _ val: UInt16) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { buf.replaceSubrange(off..<(off + 2), with: $0) }
        }
        func putU64(_ buf: inout Data, at off: Int, _ val: UInt64) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { buf.replaceSubrange(off..<(off + 8), with: $0) }
        }

        putU32(&meta, at: 0x00, 0xFAB1_1BAF)
        putI32(&meta, at: 0x04, 29)

        let finalStrOff = UInt32(meta.count)
        meta.append(strBytes)
        putU32(&meta, at: 0x18, finalStrOff)
        putI32(&meta, at: 0x1C, Int32(strBytes.count))

        let finalMethodsOff = UInt32(meta.count)
        for (i, m) in methodsIn.enumerated() {
            var rec = Data(count: 32)
            putU32(&rec, at: 0x00, methodNameIndices[i])
            putI32(&rec, at: 0x04, m.declaringType)
            putI32(&rec, at: 0x08, m.returnType)
            putI32(&rec, at: 0x0C, m.paramStart)
            putU32(&rec, at: 0x14, m.token)
            putU16(&rec, at: 0x18, m.flags)
            putU16(&rec, at: 0x1E, m.paramCount)
            meta.append(rec)
        }
        putU32(&meta, at: 0x30, finalMethodsOff)
        putI32(&meta, at: 0x34, Int32(methodsIn.count * 32))

        let finalParamsOff = UInt32(meta.count)
        for p in params {
            var rec = Data(count: 12)
            putU32(&rec, at: 0x00, p.nameIdx)
            putU32(&rec, at: 0x04, p.token)
            putI32(&rec, at: 0x08, p.typeIdx)
            meta.append(rec)
        }
        putU32(&meta, at: 0x58, finalParamsOff)
        putI32(&meta, at: 0x5C, Int32(params.count * 12))

        let finalFieldsOff = UInt32(meta.count)
        for f in fields {
            var rec = Data(count: 12)
            putU32(&rec, at: 0x00, f.nameIdx)
            putI32(&rec, at: 0x04, f.typeIdx)
            putU32(&rec, at: 0x08, f.token)
            meta.append(rec)
        }
        putU32(&meta, at: 0x60, finalFieldsOff)
        putI32(&meta, at: 0x64, Int32(fields.count * 12))

        let finalTypesOff = UInt32(meta.count)
        let countShift = typeDefStride - 88
        for (i, td) in typeDefsIn.enumerated() {
            var rec = Data(count: typeDefStride)
            putU32(&rec, at: 0x00, typeNameIndices[i].0)
            putU32(&rec, at: 0x04, typeNameIndices[i].1)
            putI32(&rec, at: 0x08, td.byvalTypeIdx)
            putI32(&rec, at: 0x0C, -1)
            putI32(&rec, at: 0x10, td.parentIdx)
            putI32(&rec, at: 0x20, td.fieldStart)
            putI32(&rec, at: 0x24, td.methodStart)
            putU16(&rec, at: 0x40 + countShift, td.methodCount)
            putU16(&rec, at: 0x44 + countShift, td.fieldCount)
            putU32(&rec, at: typeDefStride - 4, 0x0200_0001 + UInt32(i))
            meta.append(rec)
        }
        putU32(&meta, at: 0xA0, finalTypesOff)
        putI32(&meta, at: 0xA4, Int32(typeDefsIn.count * typeDefStride))

        let finalImagesOff = UInt32(meta.count)
        var img0 = Data(count: 40)
        putU32(&img0, at: 0x00, imgMscorlibNameIdx)
        putI32(&img0, at: 0x08, 0)
        putU32(&img0, at: 0x0C, 1)
        var img1 = Data(count: 40)
        putU32(&img1, at: 0x00, imgCSharpNameIdx)
        putI32(&img1, at: 0x08, 1)
        putU32(&img1, at: 0x0C, UInt32(typeDefsIn.count - 1))
        meta.append(img0)
        meta.append(img1)
        putU32(&meta, at: 0xA8, finalImagesOff)
        putI32(&meta, at: 0xAC, 80)

        // Build 64-bit arm64 Mach-O `UnityFramework` (0x0000 ..< 0xE000):
        //   0x0000 ..< 0x8000 : __TEXT (__text + __cstring)
        //   0x8000 ..< 0xC000 : __DATA (__data)
        //   0xC000 ..< 0xD000 : __DATA_CONST (__const)
        //   0xD000 ..< 0xE000 : __LINKEDIT (LC_DYLD_CHAINED_FIXUPS)
        var macho = Data(count: 0xE000)
        let uuidStr = "aabbccdd-1122-3344-5566-77889900aabb"
        let u = UUID(uuidString: uuidStr)!.uuid
        let uuidBytes: [UInt8] = [u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7, u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15]

        func encodePtr(_ rva: UInt64) -> UInt64 {
            useChainedFixups ? ((rva & 0x0000_000F_FFFF_FFFF) | (UInt64(2) << 51)) : rva
        }

        // Plant high-bit UInt64 garbage + false typeDefCount pair in __DATA to prove safe UInt64 -> Int conversion never crashes!
        putU64(&macho, at: 0x8080, UInt64.max)
        putU64(&macho, at: 0x8088, 0x8000_0000_0000_1234)
        putU64(&macho, at: 0x80C0, UInt64(typeDefsIn.count))
        putU64(&macho, at: 0x80D0, UInt64(typeDefsIn.count))

        let rvaCreateString: UInt64 = 0x4100
        let rvaSingletonGetInst: UInt64 = 0x4180
        let rvaGetNetConfig: UInt64 = 0x4200
        let rvaOverrideNet: UInt64 = 0x4280
        let rvaSDKInterfaceGetInst: UInt64 = 0x4300
        let rvaInternalSDKMeta: UInt64 = 0x4380
        let rvaClearAuth: UInt64 = 0x4400
        let rvaClearLogin: UInt64 = 0x4480
        let rvaSDKExternalGetInst: UInt64 = 0x4500
        let rvaSDKMetaCtorDecoy: UInt64 = 0x4580
        let rvaSDKMetaCtorReal: UInt64 = 0x4600
        let rvaGetCurrentScene: UInt64 = 0x4680
        let rvaGenericSingletonGetInst: UInt64 = 0x4700
        let rvaSetTargetFrameRate: UInt64 = 0x4780
        let rvaSetAudioVolume: UInt64 = 0x4800

        let slotSDKInterface: UInt64 = 0x8010
        let slotSDKExternal: UInt64 = 0x8020
        let slotSDKMeta: UInt64 = 0x8030
        let slotGameFlow: UInt64 = 0x8040
        let slotNetworkerRef: UInt64 = 0x8050
        let slotSDKInterfaceDup: UInt64 = 0x8060

        func emitADRPAndLDR(at methodRVA: UInt64, targetSlotRVAs: [UInt64], prependEarlyRet: Bool = false) {
            var pc = methodRVA
            if prependEarlyRet {
                putU32(&macho, at: Int(pc), 0xD65F_03C0) // early fast-path RET before slow-path ADRP+LDR
                pc += 4
            }
            for targetSlotRVA in targetSlotRVAs {
                let deltaPages = Int64((targetSlotRVA & ~0xFFF) - (pc & ~0xFFF)) >> 12
                let imm21 = UInt32(bitPattern: Int32(deltaPages)) & 0x1F_FFFF
                let immlo = imm21 & 0x3
                let immhi = (imm21 >> 2) & 0x7_FFFF
                let adrp: UInt32 = 0x9000_0000 | (immlo << 29) | (immhi << 5) | 8
                let imm12 = UInt32((targetSlotRVA & 0xFFF) / 8)
                let ldr: UInt32 = 0xF940_0000 | (imm12 << 10) | (8 << 5) | 0
                putU32(&macho, at: Int(pc), adrp)
                putU32(&macho, at: Int(pc) + 4, ldr)
                pc += 8
            }
            putU32(&macho, at: Int(pc), 0xD65F_03C0) // RET
        }
        emitADRPAndLDR(
            at: rvaSDKInterfaceGetInst,
            targetSlotRVAs: emitAmbiguousDoubleIntersect ? [slotSDKInterface, slotSDKInterfaceDup] : [slotSDKInterface],
            prependEarlyRet: prependEarlyRetBeforeSDKInterfaceSlot
        )
        emitADRPAndLDR(at: rvaSDKExternalGetInst, targetSlotRVAs: [slotSDKExternal])
        emitADRPAndLDR(at: rvaInternalSDKMeta, targetSlotRVAs: [slotSDKMeta])
        emitADRPAndLDR(at: rvaGetCurrentScene, targetSlotRVAs: [slotGameFlow])

        let strMscorlibRVA: UInt64 = 0x7000
        let strCSharpRVA: UInt64 = 0x7020
        macho.replaceSubrange(Int(strMscorlibRVA)..<(Int(strMscorlibRVA) + 13), with: Data("mscorlib.dll\0".utf8))
        macho.replaceSubrange(Int(strCSharpRVA)..<(Int(strCSharpRVA) + 20), with: Data("Assembly-CSharp.dll\0".utf8))

        putU64(&macho, at: Int(slotSDKInterface), IL2CPPAutoResolver.encodeMetadataUsage(usage: 1, index: 4))
        putU64(&macho, at: Int(slotSDKExternal), IL2CPPAutoResolver.encodeMetadataUsage(usage: 1, index: 5))
        putU64(&macho, at: Int(slotSDKMeta), IL2CPPAutoResolver.encodeMetadataUsage(usage: 1, index: 6))
        putU64(&macho, at: Int(slotGameFlow), IL2CPPAutoResolver.encodeMetadataUsage(usage: 1, index: 7))
        putU64(&macho, at: Int(slotNetworkerRef), IL2CPPAutoResolver.encodeMetadataUsage(usage: 6, index: 0))
        if emitDuplicateNetworkerSlotInDataConst {
            // Second hit sits in `__DATA_CONST.__const` (0xC010), while `slotNetworkerRef` is the only hit in `__DATA.__data`.
            putU64(&macho, at: 0xC010, IL2CPPAutoResolver.encodeMetadataUsage(usage: 6, index: 0))
        }
        putU64(&macho, at: Int(slotSDKInterfaceDup), IL2CPPAutoResolver.encodeMetadataUsage(usage: 1, index: 4))

        let mscorlibPtrsRVA: UInt64 = 0x8100
        putU64(&macho, at: Int(mscorlibPtrsRVA), encodePtr(rvaCreateString))

        let csharpPtrsRVA: UInt64 = 0x8120
        var csharpRVAs: [UInt64] = [
            rvaSingletonGetInst, rvaGetNetConfig, rvaOverrideNet,
            rvaSDKInterfaceGetInst, rvaInternalSDKMeta, rvaClearAuth, rvaClearLogin,
            rvaSDKExternalGetInst, rvaSDKMetaCtorDecoy, rvaSDKMetaCtorReal, rvaGetCurrentScene,
        ]
        if includeOptionalUnityQoLMethods {
            csharpRVAs.append(rvaSetTargetFrameRate)
            csharpRVAs.append(rvaSetAudioVolume)
        }
        for (i, fn) in csharpRVAs.enumerated() {
            putU64(&macho, at: Int(csharpPtrsRVA) + i * 8, encodePtr(fn))
        }

        let modMscorlibRVA: UInt64 = 0x8200
        putU64(&macho, at: Int(modMscorlibRVA) + 0, encodePtr(strMscorlibRVA))
        putU64(&macho, at: Int(modMscorlibRVA) + 8, 1)
        putU64(&macho, at: Int(modMscorlibRVA) + 16, encodePtr(mscorlibPtrsRVA))

        let modCSharpRVA: UInt64 = 0x8240
        putU64(&macho, at: Int(modCSharpRVA) + 0, encodePtr(strCSharpRVA))
        putU64(&macho, at: Int(modCSharpRVA) + 8, UInt64(csharpRVAs.count))
        putU64(&macho, at: Int(modCSharpRVA) + 16, encodePtr(csharpPtrsRVA))

        let codeGenArrayRVA: UInt64 = 0x8280
        putU64(&macho, at: Int(codeGenArrayRVA) + 0, encodePtr(modMscorlibRVA))
        putU64(&macho, at: Int(codeGenArrayRVA) + 8, encodePtr(modCSharpRVA))

        let genMethodPtrsRVA: UInt64 = 0x82A0
        putU64(&macho, at: Int(genMethodPtrsRVA), encodePtr(rvaGenericSingletonGetInst))

        let codeRegRVA: UInt64 = 0x8300
        putU64(&macho, at: Int(codeRegRVA) + 2 * 8, 1)
        putU64(&macho, at: Int(codeRegRVA) + 3 * 8, encodePtr(genMethodPtrsRVA))
        putU64(&macho, at: Int(codeRegRVA) + 13 * 8, 2)
        putU64(&macho, at: Int(codeRegRVA) + 14 * 8, encodePtr(codeGenArrayRVA))

        let typesStructBase: UInt64 = 0x9000
        let genericClassRVA: UInt64 = 0x8600
        let nullableBoolGenericClassRVA: UInt64 = 0x9A00
        let nullableBoolArgvRVA: UInt64 = 0x9A20
        let nullableBoolInstRVA: UInt64 = 0x9A30
        let typeConfigs: [(data: UInt64, typeEnum: UInt8, attrs: UInt16, isPtr: Bool)] = [
            (0, 0x0e, 0, false),                       // 0: STRING
            (1, 0x12, 0, false),                       // 1: CLASS Singleton`1
            (2, 0x11, 0, false),                       // 2: VALUETYPE NetworkConfig
            (3, 0x12, 0, false),                       // 3: CLASS Networker
            (4, 0x12, 0, false),                       // 4: CLASS U8SDKInterface
            (5, 0x12, 0, false),                       // 5: CLASS SDKExternalTools
            (6, 0x12, 0, false),                       // 6: CLASS SDKMeta
            (7, 0x12, 0, false),                       // 7: CLASS GameFlowController
            (8, 0x11, 0, false),                       // 8: VALUETYPE NetworkOverride
            (genericClassRVA, 0x15, 0, true),          // 9: GENERICINST Singleton<Networker>
            (0, 0x02, 0, false),                       // 10: BOOLEAN
            (0, 0x01, 0, false),                       // 11: VOID
            (0, 0x0f, 0, false),                       // 12: PTR
            (0, 0x08, 0, false),                       // 13: I4
            (0, 0x1c, 0, false),                       // 14: OBJECT (for shared Singleton<object>)
            (4, 0x12, 0x0010, false),                  // 15: STATIC CLASS U8SDKInterface
            (0, 0x13, 0, false),                       // 16: VAR T
            (9, 0x11, 0, false),                       // 17: VALUETYPE System.Nullable`1
            (nullableBoolGenericClassRVA, 0x15, 0, true), // 18: GENERICINST System.Nullable<bool>
            (5, 0x12, 0x0010, false),                  // 19: STATIC CLASS SDKExternalTools
            (0, 0x1c, 0x0010, false),                  // 20: STATIC OBJECT (managed reference)
            (0, 0x0c, 0, false),                       // 21: R4 (float)
            (10, 0x12, 0, false),                      // 22: CLASS UnityEngine.Application
            (11, 0x12, 0, false),                      // 23: CLASS UnityEngine.AudioListener
        ]
        let typesPtrArrayRVA: UInt64 = 0x9800
        for (i, tc) in typeConfigs.enumerated() {
            let tRVA = typesStructBase + UInt64(i * 16)
            putU64(&macho, at: Int(tRVA), tc.isPtr ? encodePtr(tc.data) : tc.data)
            putU32(&macho, at: Int(tRVA) + 8, (UInt32(tc.typeEnum) << 16) | UInt32(tc.attrs))
            putU64(&macho, at: Int(typesPtrArrayRVA) + i * 8, encodePtr(tRVA))
        }

        putU64(&macho, at: Int(nullableBoolGenericClassRVA), encodePtr(typesStructBase + 17 * 16))
        putU64(&macho, at: Int(nullableBoolGenericClassRVA) + 8, encodePtr(nullableBoolInstRVA))
        putU64(&macho, at: Int(nullableBoolArgvRVA), encodePtr(typesStructBase + 10 * 16))
        putU64(&macho, at: Int(nullableBoolInstRVA) + 0, 1)
        putU64(&macho, at: Int(nullableBoolInstRVA) + 8, encodePtr(nullableBoolArgvRVA))

        putU64(&macho, at: Int(genericClassRVA), encodePtr(typesStructBase + 1 * 16))

        let argvRVA: UInt64 = 0x8640
        putU64(&macho, at: Int(argvRVA), encodePtr(typesStructBase + 3 * 16))
        let argvObjRVA: UInt64 = 0x8648
        putU64(&macho, at: Int(argvObjRVA), encodePtr(typesStructBase + 14 * 16))
        let genInst0RVA: UInt64 = 0x8660
        putU64(&macho, at: Int(genInst0RVA) + 0, 1)
        putU64(&macho, at: Int(genInst0RVA) + 8, encodePtr(argvRVA))
        let genInst1RVA: UInt64 = 0x8670
        putU64(&macho, at: Int(genInst1RVA) + 0, 1)
        putU64(&macho, at: Int(genInst1RVA) + 8, encodePtr(argvObjRVA))
        let genInstsPtrArrayRVA: UInt64 = 0x8680
        putU64(&macho, at: Int(genInstsPtrArrayRVA) + 0, encodePtr(genInst0RVA))
        putU64(&macho, at: Int(genInstsPtrArrayRVA) + 8, encodePtr(genInst1RVA))

        let methodSpecsRVA: UInt64 = 0x86A0
        // spec 0: Singleton<Networker>.get_instance
        putI32(&macho, at: Int(methodSpecsRVA) + 0, 1)
        putI32(&macho, at: Int(methodSpecsRVA) + 4, 0)
        putI32(&macho, at: Int(methodSpecsRVA) + 8, -1)
        // spec 1: Singleton<object>.get_instance (shared generic body)
        putI32(&macho, at: Int(methodSpecsRVA) + 12, 1)
        putI32(&macho, at: Int(methodSpecsRVA) + 16, 1)
        putI32(&macho, at: Int(methodSpecsRVA) + 20, -1)

        let genMethodTableRVA: UInt64 = 0x86C0
        putI32(&macho, at: Int(genMethodTableRVA) + 0, useSharedObjectSingleton ? 1 : 0)
        putI32(&macho, at: Int(genMethodTableRVA) + 4, 0)
        putI32(&macho, at: Int(genMethodTableRVA) + 8, 0)
        putI32(&macho, at: Int(genMethodTableRVA) + 12, -1)

        // Compiled `fieldOffsets` per TypeDef (0x8900 ptr array -> 0x8A00.. offset arrays).
        let fieldOffsetsPtrArrayRVA: UInt64 = 0x8900
        let netCfgOffsetsRVA: UInt64 = 0x8A00
        for i in 0..<networkConfigStringFields {
            putI32(&macho, at: Int(netCfgOffsetsRVA) + i * 4, Int32(16 + i * 8)) // ValueType includes 16B header
        }
        putI32(&macho, at: Int(netCfgOffsetsRVA) + networkConfigStringFields * 4, networkConfigDevOffsetOverride ?? Int32(16 + 96))

        let sdkMetaOffsetsRVA: UInt64 = 0x8A80
        for i in 0..<metaNames.count {
            putI32(&macho, at: Int(sdkMetaOffsetsRVA) + i * 4, Int32(0x10 + i * 8))
        }

        let netOverrideOffsetsRVA: UInt64 = 0x8AC0
        putI32(&macho, at: Int(netOverrideOffsetsRVA) + 0, Int32(16 + 0)) // enabled @ 0
        putI32(&macho, at: Int(netOverrideOffsetsRVA) + 4, Int32(16 + 8)) // config @ 8

        putU64(&macho, at: Int(fieldOffsetsPtrArrayRVA) + 2 * 8, encodePtr(netCfgOffsetsRVA))
        putU64(&macho, at: Int(fieldOffsetsPtrArrayRVA) + 6 * 8, encodePtr(sdkMetaOffsetsRVA))
        putU64(&macho, at: Int(fieldOffsetsPtrArrayRVA) + 8 * 8, encodePtr(netOverrideOffsetsRVA))

        if !networkerSpecs.isEmpty {
            let networkerOffsetsRVA: UInt64 = 0x8AD0
            for (i, f) in networkerSpecs.enumerated() {
                putI32(&macho, at: Int(networkerOffsetsRVA) + i * 4, f.offset)
            }
            putU64(&macho, at: Int(fieldOffsetsPtrArrayRVA) + 3 * 8, encodePtr(networkerOffsetsRVA))
        }
        if !sdkInterfaceSpecs.isEmpty {
            let sdkInterfaceOffsetsRVA: UInt64 = 0x8AE0
            for (i, f) in sdkInterfaceSpecs.enumerated() {
                putI32(&macho, at: Int(sdkInterfaceOffsetsRVA) + i * 4, f.offset)
            }
            putU64(&macho, at: Int(fieldOffsetsPtrArrayRVA) + 4 * 8, encodePtr(sdkInterfaceOffsetsRVA))
        }
        if !sdkExternalSpecs.isEmpty {
            let sdkExternalOffsetsRVA: UInt64 = 0x8AF0
            for (i, f) in sdkExternalSpecs.enumerated() {
                putI32(&macho, at: Int(sdkExternalOffsetsRVA) + i * 4, f.offset)
            }
            putU64(&macho, at: Int(fieldOffsetsPtrArrayRVA) + 5 * 8, encodePtr(sdkExternalOffsetsRVA))
        }

        // Compiled `typeDefinitionsSizes` per TypeDef (0x8B00 ptr array -> 0x8C00.. Il2CppTypeDefinitionSizes[16B]).
        let typeSizesPtrArrayRVA: UInt64 = 0x8B00
        let netCfgSizeStructRVA: UInt64 = 0x8C00
        putU32(&macho, at: Int(netCfgSizeStructRVA), networkConfigSizeOverride ?? UInt32(16 + 104))
        let netOverrideSizeStructRVA: UInt64 = 0x8C20
        putU32(&macho, at: Int(netOverrideSizeStructRVA), UInt32(16 + 112))
        let sdkMetaSizeStructRVA: UInt64 = 0x8C40
        putU32(&macho, at: Int(sdkMetaSizeStructRVA), UInt32(0x10 + metaNames.count * 8))
        let sdkInterfaceSizeStructRVA: UInt64 = 0x8C60
        putU32(&macho, at: Int(sdkInterfaceSizeStructRVA), sdkInterfaceSizeOverride ?? UInt32(0x100))
        let networkerSizeStructRVA: UInt64 = 0x8C80
        putU32(&macho, at: Int(networkerSizeStructRVA), UInt32(0x80))

        putU64(&macho, at: Int(typeSizesPtrArrayRVA) + 2 * 8, encodePtr(netCfgSizeStructRVA))
        putU64(&macho, at: Int(typeSizesPtrArrayRVA) + 3 * 8, encodePtr(networkerSizeStructRVA))
        putU64(&macho, at: Int(typeSizesPtrArrayRVA) + 4 * 8, encodePtr(sdkInterfaceSizeStructRVA))
        if !omitSDKMetaInstanceSize {
            putU64(&macho, at: Int(typeSizesPtrArrayRVA) + 6 * 8, encodePtr(sdkMetaSizeStructRVA))
        }
        putU64(&macho, at: Int(typeSizesPtrArrayRVA) + 8 * 8, encodePtr(netOverrideSizeStructRVA))

        // Il2CppMetadataRegistration at 0x8800
        let metaRegRVA: UInt64 = 0x8800
        putU64(&macho, at: Int(metaRegRVA) + 2 * 8, useSharedObjectSingleton ? 2 : 1)
        putU64(&macho, at: Int(metaRegRVA) + 3 * 8, encodePtr(genInstsPtrArrayRVA))
        putU64(&macho, at: Int(metaRegRVA) + 4 * 8, 1)
        putU64(&macho, at: Int(metaRegRVA) + 5 * 8, encodePtr(genMethodTableRVA))
        putU64(&macho, at: Int(metaRegRVA) + 6 * 8, UInt64(typeConfigs.count))
        putU64(&macho, at: Int(metaRegRVA) + 7 * 8, encodePtr(typesPtrArrayRVA))
        putU64(&macho, at: Int(metaRegRVA) + 8 * 8, useSharedObjectSingleton ? 2 : 1)
        putU64(&macho, at: Int(metaRegRVA) + 9 * 8, encodePtr(methodSpecsRVA))
        putU64(&macho, at: Int(metaRegRVA) + 10 * 8, UInt64(typeDefsIn.count))
        putU64(&macho, at: Int(metaRegRVA) + 11 * 8, encodePtr(fieldOffsetsPtrArrayRVA))
        putU64(&macho, at: Int(metaRegRVA) + 12 * 8, UInt64(typeDefsIn.count))
        putU64(&macho, at: Int(metaRegRVA) + 13 * 8, encodePtr(typeSizesPtrArrayRVA))

        func makeSegment(name: String, vmAddr: UInt64, vmSize: UInt64, fileOff: UInt64, fileSize: UInt64, sections: [(String, String, UInt64, UInt64, UInt32, UInt32)]) -> Data {
            let cmdSize = 72 + sections.count * 80
            var seg = Data(count: cmdSize)
            putU32(&seg, at: 0, 0x19)
            putU32(&seg, at: 4, UInt32(cmdSize))
            seg.replaceSubrange(8..<(8 + name.utf8.count), with: Data(name.utf8))
            putU64(&seg, at: 24, vmAddr)
            putU64(&seg, at: 32, vmSize)
            putU64(&seg, at: 40, fileOff)
            putU64(&seg, at: 48, fileSize)
            putU32(&seg, at: 64, UInt32(sections.count))
            for (i, s) in sections.enumerated() {
                let b = 72 + i * 80
                seg.replaceSubrange(b..<(b + s.0.utf8.count), with: Data(s.0.utf8))
                seg.replaceSubrange((b + 16)..<(b + 16 + s.1.utf8.count), with: Data(s.1.utf8))
                putU64(&seg, at: b + 32, s.2)
                putU64(&seg, at: b + 40, s.3)
                putU32(&seg, at: b + 48, s.4)
                putU32(&seg, at: b + 64, s.5)
            }
            return seg
        }

        let segText = makeSegment(
            name: "__TEXT", vmAddr: 0x0, vmSize: 0x8000, fileOff: 0x0, fileSize: 0x8000,
            sections: [
                ("__text", "__TEXT", 0x4000, 0x3000, 0x4000, 0x8000_0400),
                ("__cstring", "__TEXT", 0x7000, 0x1000, 0x7000, 0x0000_0002),
            ]
        )
        let segData = makeSegment(
            name: "__DATA", vmAddr: 0x8000, vmSize: 0x4000, fileOff: 0x8000, fileSize: 0x4000,
            sections: [
                ("__data", "__DATA", 0x8000, 0x4000, 0x8000, 0x0),
            ]
        )
        let segDataConst = makeSegment(
            name: "__DATA_CONST", vmAddr: 0xC000, vmSize: 0x1000, fileOff: 0xC000, fileSize: 0x1000,
            sections: [
                ("__const", "__DATA_CONST", 0xC000, 0x1000, 0xC000, 0x0),
            ]
        )
        var lcUUID = Data(count: 24)
        putU32(&lcUUID, at: 0, 0x1b)
        putU32(&lcUUID, at: 4, 24)
        lcUUID.replaceSubrange(8..<24, with: uuidBytes)

        var cmds = Data()
        cmds.append(segText)
        cmds.append(segData)
        cmds.append(segDataConst)
        cmds.append(lcUUID)
        var ncmds: UInt32 = 4

        if useChainedFixups {
            let fixOff = 0xD000
            putU32(&macho, at: fixOff + 0, 0)
            putU32(&macho, at: fixOff + 4, 0x20)
            let startsImg = fixOff + 0x20
            putU32(&macho, at: startsImg + 0, 3)
            putU32(&macho, at: startsImg + 4, 0)
            putU32(&macho, at: startsImg + 8, 0x14)
            putU32(&macho, at: startsImg + 12, 0)
            let segInfo = startsImg + 0x14
            putU32(&macho, at: segInfo + 0, 24)
            putU16(&macho, at: segInfo + 4, 0x4000)
            putU16(&macho, at: segInfo + 6, 6)
            putU64(&macho, at: segInfo + 8, 0x8000)

            var lcChained = Data(count: 16)
            putU32(&lcChained, at: 0, 0x8000_0034)
            putU32(&lcChained, at: 4, 16)
            putU32(&lcChained, at: 8, UInt32(fixOff))
            putU32(&lcChained, at: 12, 0x100)
            cmds.append(lcChained)
            ncmds += 1
        }

        putU32(&macho, at: 0, 0xfeed_facf)
        putU32(&macho, at: 4, MachOSliceInfo.cpuTypeARM64)
        putU32(&macho, at: 8, 0)
        putU32(&macho, at: 12, 6)
        putU32(&macho, at: 16, ncmds)
        putU32(&macho, at: 20, UInt32(cmds.count))
        macho.replaceSubrange(32..<(32 + cmds.count), with: cmds)

        let expected = IL2CPPOffsetSet(
            sdkInterfaceClassSlot: slotSDKInterface,
            sdkExternalToolsClassSlot: slotSDKExternal,
            sdkMetaClassSlot: slotSDKMeta,
            networkerTypeSlot: slotNetworkerRef,
            networkerExpectedClass: rvaGenericSingletonGetInst,
            gameFlowClassSlot: slotGameFlow,
            getNetworkConfigFn: rvaGetNetConfig,
            overrideNetworkOptionsFn: rvaOverrideNet,
            createStringFn: rvaCreateString,
            internalSDKMetaFn: rvaInternalSDKMeta,
            sdkMetaCtorFn: rvaSDKMetaCtorReal,
            clearAuthStatusFn: rvaClearAuth,
            clearLoginStatusFn: rvaClearLogin,
            getCurrentSceneFn: rvaGetCurrentScene,
            setTargetFrameRateFn: (includeOptionalUnityQoLMethods && optionalUnityQoLMethodsStatic) ? rvaSetTargetFrameRate : 0,
            setAudioVolumeFn: (includeOptionalUnityQoLMethods && optionalUnityQoLMethodsStatic) ? rvaSetAudioVolume : 0
        )

        return SyntheticIL2CPPFixture(
            unityUUID: uuidStr,
            globalMetadata: meta,
            unityFramework: macho,
            expectedOffsets: expected
        )
    }
}
