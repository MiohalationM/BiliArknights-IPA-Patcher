import Foundation

/// Dynamically merges the minimal B-server SDK delta into the host IPA's own `Info.plist`,
/// preserving the host game's version, build, scene manifest, plugins, and system keys across updates.
public enum HostInfoPlistPatcher {
    public static let biliURLScheme = "bili2c270e4f601f424f"
    public static let requiredQuerySchemes = ["bilibili", "bilibili.following"]
    public static let defaultTrackingUsage = "B站游戏SDK请求使用设备广告标识符进行广告归因与效果统计。你可以选择不允许跟踪。"
    public static let iPadMultitaskingOrientations = [
        "UIInterfaceOrientationPortrait",
        "UIInterfaceOrientationPortraitUpsideDown",
        "UIInterfaceOrientationLandscapeLeft",
        "UIInterfaceOrientationLandscapeRight"
    ]

    static func rewriteEmbeddedBundleIDs(
        in plistData: Data,
        originalBundleID: String,
        outputBundleID: String
    ) throws -> Data? {
        let value: Any
        do {
            value = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)
        } catch {
            throw PatchError.invalidPatchedMetadata("解析嵌套应用或扩展 Info.plist 失败：\(error.localizedDescription)")
        }
        guard var plist = value as? [String: Any] else {
            throw PatchError.invalidPatchedMetadata("嵌套应用或扩展的 Info.plist 顶层不是字典")
        }

        func replacement(for value: Any?) -> String? {
            guard let identifier = value as? String else { return nil }
            if identifier.caseInsensitiveCompare(originalBundleID) == .orderedSame {
                return outputBundleID
            }
            guard let prefixRange = identifier.range(
                of: originalBundleID + ".",
                options: [.anchored, .caseInsensitive]
            ) else {
                return nil
            }
            return outputBundleID + "." + identifier[prefixRange.upperBound...]
        }

        var changed = false
        for key in ["CFBundleIdentifier", "WKCompanionAppBundleIdentifier", "WKAppBundleIdentifier"] {
            if let identifier = replacement(for: plist[key]) {
                plist[key] = identifier
                changed = true
            }
        }
        if var extensionInfo = plist["NSExtension"] as? [String: Any],
           var attributes = extensionInfo["NSExtensionAttributes"] as? [String: Any],
           let watchAppID = replacement(for: attributes["WKAppBundleIdentifier"]) {
            attributes["WKAppBundleIdentifier"] = watchAppID
            extensionInfo["NSExtensionAttributes"] = attributes
            plist["NSExtension"] = extensionInfo
            changed = true
        }

        guard changed else { return nil }
        do {
            return try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        } catch {
            throw PatchError.invalidPatchedMetadata("序列化嵌套应用或扩展 Info.plist 失败：\(error.localizedDescription)")
        }
    }

    /// Rewrites `CFBundleDisplayName` and `CFBundleName` inside a localized `*.lproj/InfoPlist.strings`
    /// file (binary plist, XML plist, or OpenStep `.strings` text format) so iOS SpringBoard displays the
    /// custom name regardless of device language. Returns `nil` if the file defines neither key.
    public static func rewriteLocalizedDisplayName(
        in stringsData: Data,
        displayName: String
    ) throws -> Data? {
        guard PatchOptions.isValidCustomDisplayName(displayName) else {
            throw PatchError.invalidCustomDisplayName
        }
        let parsed: Any
        do {
            parsed = try PropertyListSerialization.propertyList(from: stringsData, options: [], format: nil)
        } catch {
            // Skip non-standard or empty localized strings files gracefully without breaking packaging.
            return nil
        }
        guard var dict = parsed as? [String: Any] else {
            return nil
        }
        var changed = false
        if dict["CFBundleDisplayName"] != nil {
            dict["CFBundleDisplayName"] = displayName
            changed = true
        }
        if dict["CFBundleName"] != nil {
            dict["CFBundleName"] = displayName
            changed = true
        }
        guard changed else { return nil }
        do {
            return try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        } catch {
            throw PatchError.invalidPatchedMetadata("序列化本地化 InfoPlist.strings 失败：\(error.localizedDescription)")
        }
    }

    public static func patch(
        hostInfoPlistData: Data,
        revision: String,
        expectedBundleID: String,
        sourceBundleID: String? = nil,
        applyCustomBiliIcons: Bool = true,
        customDisplayName: String? = nil,
        enableIPadMultitasking: Bool = false,
        pureChannelOnly: Bool = false,
        previousReceipt: PatchReceipt? = nil,
        isLegacySelfRepatch: Bool = false
    ) throws -> Data {
        let obj: Any
        do {
            obj = try PropertyListSerialization.propertyList(from: hostInfoPlistData, options: [], format: nil)
        } catch {
            throw PatchError.invalidInfoPlist("解析宿主 Info.plist 失败：\(error.localizedDescription)")
        }
        guard var dict = obj as? [String: Any] else {
            throw PatchError.invalidInfoPlist("宿主 Info.plist 顶层不是字典")
        }
        let expectedSourceID = sourceBundleID ?? expectedBundleID
        guard (dict["CFBundleIdentifier"] as? String) == expectedSourceID else {
            throw PatchError.invalidPatchedMetadata("宿主 Info.plist 包名与配置不符")
        }

        // Normalize back to canonical host Bundle ID first; PatchApplicator applies any new outputBundleID next.
        dict["CFBundleIdentifier"] = expectedBundleID

        // Remove stale Sideloadly marker & legacy misspelled ProMotion key before applying current options.
        dict.removeValue(forKey: SideloadlyPlistCompatibility.metadataKey)
        dict.removeValue(forKey: "CADisableMinimumFrameRateOnPhone")

        // 1. Mark packaging revision, receipt schema version & display name (restoring original host name when cleared on re-patch).
        dict["ABPackagingRevision"] = revision
        dict[HostProvenanceAuditor.receiptVersionInfoPlistKey] = PatchReceipt.currentSchemaVersion
        if let displayName = PatchOptions.normalizedDisplayName(customDisplayName) {
            guard PatchOptions.isValidCustomDisplayName(displayName) else {
                throw PatchError.invalidCustomDisplayName
            }
            dict["CFBundleDisplayName"] = displayName
            dict["CFBundleName"] = displayName
        } else if let previousReceipt {
            if let origDisplay = previousReceipt.originalDisplayName {
                dict["CFBundleDisplayName"] = origDisplay
            } else {
                dict.removeValue(forKey: "CFBundleDisplayName")
            }
            dict["CFBundleName"] = previousReceipt.originalBundleName ?? "明日方舟"
        } else if isLegacySelfRepatch {
            dict.removeValue(forKey: "CFBundleDisplayName")
            dict["CFBundleName"] = "明日方舟"
        } else {
            dict["CFBundleName"] = "明日方舟"
        }

        // 1b. Pure Channel-Only vs. Enhanced Mode:
        // - Enhanced mode unlocks ProMotion (`CADisableMinimumFrameDurationOnPhone = true`) for in-game FPS switching.
        // - Pure mode sets `ABPureChannelOnly = true` and preserves/restores original host ProMotion plist state.
        if pureChannelOnly {
            dict["ABPureChannelOnly"] = true
            if let previousReceipt {
                if previousReceipt.originalHasProMotionKey == true {
                    dict["CADisableMinimumFrameDurationOnPhone"] = previousReceipt.originalProMotionValue ?? true
                } else {
                    dict.removeValue(forKey: "CADisableMinimumFrameDurationOnPhone")
                }
            } else if isLegacySelfRepatch {
                dict.removeValue(forKey: "CADisableMinimumFrameDurationOnPhone")
            }
        } else {
            dict.removeValue(forKey: "ABPureChannelOnly")
            dict["CADisableMinimumFrameDurationOnPhone"] = true
        }

        // 1c. Optional iPad Split View, Slide Over & Stage Manager multitasking unlock.
        // iPadOS requires both UIRequiresFullScreen = false and all 4 orientations in
        // UISupportedInterfaceOrientations~ipad; iPhone UISupportedInterfaceOrientations stays untouched.
        if enableIPadMultitasking {
            dict["UIRequiresFullScreen"] = false
            dict["UISupportedInterfaceOrientations~ipad"] = iPadMultitaskingOrientations
        } else if let previousReceipt {
            if previousReceipt.originalHasUIRequiresFullScreenKey {
                dict["UIRequiresFullScreen"] = previousReceipt.originalUIRequiresFullScreen
            } else {
                dict.removeValue(forKey: "UIRequiresFullScreen")
            }
            if let origOrientations = previousReceipt.originalIPadOrientations {
                dict["UISupportedInterfaceOrientations~ipad"] = origOrientations
            } else {
                dict.removeValue(forKey: "UISupportedInterfaceOrientations~ipad")
            }
        } else if isLegacySelfRepatch {
            if (dict["UIRequiresFullScreen"] as? Bool) == false {
                dict["UIRequiresFullScreen"] = true
            }
            if let currentIPad = dict["UISupportedInterfaceOrientations~ipad"] as? [String],
               currentIPad == iPadMultitaskingOrientations {
                dict.removeValue(forKey: "UISupportedInterfaceOrientations~ipad")
            }
        }

        // 2. Ensure ATT usage description exists for Bilibili SDK's tracking request.
        if (dict["NSUserTrackingUsageDescription"] as? String)?.isEmpty ?? true {
            dict["NSUserTrackingUsageDescription"] = defaultTrackingUsage
        }

        // 3. Apply B-server/custom icon references, or cleanly restore original host icon keys on `.original`.
        if applyCustomBiliIcons {
            dict["CFBundleIcons"] = [
                "CFBundlePrimaryIcon": [
                    "CFBundleIconFiles": [
                        "ABAppIcon60x60",
                        "ABAppIcon40x40",
                        "ABAppIcon29x29"
                    ]
                ]
            ]
            dict["CFBundleIcons~ipad"] = [
                "CFBundlePrimaryIcon": [
                    "CFBundleIconFiles": [
                        "ABAppIcon60x60",
                        "ABAppIcon76x76",
                        "ABAppIcon83.5x83.5",
                        "ABAppIcon40x40",
                        "ABAppIcon29x29"
                    ]
                ]
            ]
        } else if let previousReceipt {
            if let iconsData = previousReceipt.originalBundleIconsPlistData,
               let restored = try? PropertyListSerialization.propertyList(from: iconsData, options: [], format: nil) {
                dict["CFBundleIcons"] = restored
            } else {
                dict.removeValue(forKey: "CFBundleIcons")
            }
            if let iconsIPadData = previousReceipt.originalBundleIconsIPadPlistData,
               let restoredIPad = try? PropertyListSerialization.propertyList(from: iconsIPadData, options: [], format: nil) {
                dict["CFBundleIcons~ipad"] = restoredIPad
            } else {
                dict.removeValue(forKey: "CFBundleIcons~ipad")
            }
        } else if isLegacySelfRepatch {
            // Legacy pre-receipt IPA had ABAppIcon* written into CFBundleIcons; restore standard asset catalog icon.
            if Self.iconDictReferencesABAppIcon(dict["CFBundleIcons"]) {
                dict["CFBundleIcons"] = [
                    "CFBundlePrimaryIcon": [
                        "CFBundleIconName": "AppIcon",
                        "CFBundleIconFiles": ["AppIcon60x60"]
                    ]
                ]
            }
            if Self.iconDictReferencesABAppIcon(dict["CFBundleIcons~ipad"]) {
                dict["CFBundleIcons~ipad"] = [
                    "CFBundlePrimaryIcon": [
                        "CFBundleIconName": "AppIcon",
                        "CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"]
                    ]
                ]
            }
        }

        // 4. Patch only the 3 B-server channel fields inside `U8SDK`, preserving all Plugins & host keys.
        var u8sdk = (dict["U8SDK"] as? [String: Any]) ?? [:]
        u8sdk["AppId"] = 1
        u8sdk["AppKey"] = "ea3e65c0259e6ae1a6eabca899fcb6b0"
        u8sdk["Channel"] = 2
        u8sdk["World"] = 2
        dict["U8SDK"] = u8sdk

        // 5. Ensure Bilibili OAuth URL scheme is registered in CFBundleURLTypes.
        var urlTypes = (dict["CFBundleURLTypes"] as? [[String: Any]]) ?? []
        let hasBiliScheme = urlTypes.contains { item in
            let schemes = item["CFBundleURLSchemes"] as? [String] ?? []
            return schemes.contains(biliURLScheme)
        }
        if !hasBiliScheme {
            urlTypes.append([
                "CFBundleTypeRole": "Editor",
                "CFBundleURLSchemes": [biliURLScheme]
            ])
            dict["CFBundleURLTypes"] = urlTypes
        }

        // 6. Ensure Bilibili app query schemes are present in LSApplicationQueriesSchemes.
        var querySchemes = (dict["LSApplicationQueriesSchemes"] as? [String]) ?? []
        for scheme in requiredQuerySchemes where !querySchemes.contains(scheme) {
            querySchemes.append(scheme)
        }
        dict["LSApplicationQueriesSchemes"] = querySchemes

        do {
            return try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        } catch {
            throw PatchError.invalidPatchedMetadata("序列化补丁后 Info.plist 失败：\(error.localizedDescription)")
        }
    }

    static func iconDictReferencesABAppIcon(_ value: Any?) -> Bool {
        guard let dict = value as? [String: Any],
              let primary = dict["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String] else {
            return false
        }
        return files.contains { $0.hasPrefix("ABAppIcon") }
    }
}
