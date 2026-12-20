import Foundation
import IPAPatcherCore
import UIKit

enum OutputBundleIDMode: String, CaseIterable, Codable, Sendable {
    case original
    case coexist
    case custom

    var title: String {
        switch self {
        case .original: "保留原包名"
        case .coexist: "与官服共存"
        case .custom: "手动填写"
        }
    }
}

struct PackagingPreset: Identifiable, Codable, Hashable, Sendable {
    static let builtInOverwriteID = "builtin.overwrite"
    static let builtInCoexistID = "builtin.coexist"

    var id: String
    var name: String
    var isBuiltIn: Bool
    var iconMode: PatchIconMode
    var customIconFileName: String?
    var customIconSourceFileName: String?
    var overlayBiliBadgeOnCustomIcon: Bool
    var customDisplayName: String
    var outputBundleIDMode: OutputBundleIDMode
    var customOutputBundleID: String
    var enableIPadMultitasking: Bool
    var sideloadlyCompatibility: Bool
    var pureChannelOnly: Bool

    init(
        id: String,
        name: String,
        isBuiltIn: Bool,
        iconMode: PatchIconMode,
        customIconFileName: String?,
        customIconSourceFileName: String?,
        overlayBiliBadgeOnCustomIcon: Bool,
        customDisplayName: String,
        outputBundleIDMode: OutputBundleIDMode,
        customOutputBundleID: String,
        enableIPadMultitasking: Bool,
        sideloadlyCompatibility: Bool,
        pureChannelOnly: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.iconMode = iconMode
        self.customIconFileName = customIconFileName
        self.customIconSourceFileName = customIconSourceFileName
        self.overlayBiliBadgeOnCustomIcon = overlayBiliBadgeOnCustomIcon
        self.customDisplayName = customDisplayName
        self.outputBundleIDMode = outputBundleIDMode
        self.customOutputBundleID = customOutputBundleID
        self.enableIPadMultitasking = enableIPadMultitasking
        self.sideloadlyCompatibility = sideloadlyCompatibility
        self.pureChannelOnly = pureChannelOnly
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.isBuiltIn = try c.decode(Bool.self, forKey: .isBuiltIn)
        self.iconMode = try c.decode(PatchIconMode.self, forKey: .iconMode)
        self.customIconFileName = try c.decodeIfPresent(String.self, forKey: .customIconFileName)
        self.customIconSourceFileName = try c.decodeIfPresent(String.self, forKey: .customIconSourceFileName)
        self.overlayBiliBadgeOnCustomIcon = try c.decodeIfPresent(Bool.self, forKey: .overlayBiliBadgeOnCustomIcon) ?? false
        self.customDisplayName = try c.decode(String.self, forKey: .customDisplayName)
        self.outputBundleIDMode = try c.decode(OutputBundleIDMode.self, forKey: .outputBundleIDMode)
        self.customOutputBundleID = try c.decode(String.self, forKey: .customOutputBundleID)
        self.enableIPadMultitasking = try c.decodeIfPresent(Bool.self, forKey: .enableIPadMultitasking) ?? false
        self.sideloadlyCompatibility = try c.decodeIfPresent(Bool.self, forKey: .sideloadlyCompatibility) ?? false
        self.pureChannelOnly = try c.decodeIfPresent(Bool.self, forKey: .pureChannelOnly) ?? false
    }

    var trimmedCustomBundleID: String {
        customOutputBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isBundleIDValid: Bool {
        outputBundleIDMode != .custom || PatchOptions.isValidOutputBundleID(trimmedCustomBundleID)
    }

    var normalizedDisplayName: String? {
        PatchOptions.normalizedDisplayName(customDisplayName)
    }

    var isDisplayNameValid: Bool {
        guard let name = normalizedDisplayName else { return true }
        return PatchOptions.isValidCustomDisplayName(name)
    }

    var effectiveBundleIDDisplay: String {
        switch outputBundleIDMode {
        case .original: return "com.hypergryph.arknights"
        case .coexist: return PatchOptions.coexistenceBundleID
        case .custom: return trimmedCustomBundleID.isEmpty ? "（未填写）" : trimmedCustomBundleID
        }
    }

    var effectiveDisplayNamePreview: String {
        normalizedDisplayName ?? "明日方舟"
    }

    /// Short one-line summary of appearance & compatibility settings for the collapsed disclosure row.
    var customizationSummaryText: String {
        var parts: [String] = []
        switch iconMode {
        case .biliBadge: parts.append("B服图标")
        case .original: parts.append("原版图标")
        case .customImage: parts.append("自定义图标")
        }
        if let name = normalizedDisplayName {
            parts.append("桌面「\(name)」")
        }
        switch outputBundleIDMode {
        case .original: parts.append("原包名")
        case .coexist: parts.append("双开共存")
        case .custom: parts.append("自定义包名")
        }
        if enableIPadMultitasking {
            parts.append("iPad分屏")
        }
        if sideloadlyCompatibility {
            parts.append("Sideloadly")
        }
        return parts.joined(separator: " · ")
    }

    var isModifiedFromBuiltInDefault: Bool {
        guard isBuiltIn,
              let baseline = Self.defaultBuiltInPresets().first(where: { $0.id == id }) else {
            return false
        }
        return self != baseline
    }

    /// Returns the 2 invariant built-in presets (`builtin.overwrite` always `.original`, `builtin.coexist` always `.coexist`).
    static func defaultBuiltInPresets() -> [PackagingPreset] {
        let overwrite = PackagingPreset(
            id: builtInOverwriteID,
            name: "B服覆盖更新",
            isBuiltIn: true,
            iconMode: .biliBadge,
            customIconFileName: nil,
            customIconSourceFileName: nil,
            overlayBiliBadgeOnCustomIcon: false,
            customDisplayName: "",
            outputBundleIDMode: .original,
            customOutputBundleID: "",
            enableIPadMultitasking: false,
            sideloadlyCompatibility: false
        )

        let coexist = PackagingPreset(
            id: builtInCoexistID,
            name: "官B双开共存",
            isBuiltIn: true,
            iconMode: .biliBadge,
            customIconFileName: nil,
            customIconSourceFileName: nil,
            overlayBiliBadgeOnCustomIcon: false,
            customDisplayName: "明日方舟B",
            outputBundleIDMode: .coexist,
            customOutputBundleID: "",
            enableIPadMultitasking: false,
            sideloadlyCompatibility: false
        )

        return [overwrite, coexist]
    }
}

@MainActor
final class PackagingPresetStore: ObservableObject {
    private static let presetsStorageKey = "ArknightsPatcher.packagingPresetsV2"
    private static let activePresetIDKey = "ArknightsPatcher.activePackagingPresetIDV2"
    private static let migratedBadgeDefaultOffKey = "ArknightsPatcher.migratedCustomBadgeDefaultOffV1"

    // Legacy v1.x keys (migrated once on first v2.0 launch while preserving built-in presets cleanly).
    private static let legacyIconPrefKey = "ArknightsPatcher.applyCustomBiliIcons"
    private static let legacyBundleIDModeKey = "ArknightsPatcher.outputBundleIDMode"
    private static let legacyCustomBundleIDKey = "ArknightsPatcher.customOutputBundleID"
    private static let legacySideloadlyKey = "ArknightsPatcher.sideloadlyCompatibility"

    @Published private(set) var presets: [PackagingPreset]
    @Published private(set) var activePresetID: String

    private let defaults: UserDefaults
    private let iconsDirectoryURL: URL
    private var iconDataCache: [String: Data] = [:]
    private var iconImageCache: [String: UIImage] = [:]
    private var missingIconFiles: Set<String> = []

    var activePreset: PackagingPreset {
        presets.first(where: { $0.id == activePresetID }) ?? presets[0]
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.iconsDirectoryURL = appSupport.appendingPathComponent("CustomIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: iconsDirectoryURL, withIntermediateDirectories: true)

        var loaded: [PackagingPreset]
        let resolvedActiveID: String

        if let raw = defaults.data(forKey: Self.presetsStorageKey),
           let decoded = try? JSONDecoder().decode([PackagingPreset].self, from: raw),
           !decoded.isEmpty {
            loaded = decoded
            let savedActive = defaults.string(forKey: Self.activePresetIDKey)
            resolvedActiveID = loaded.contains(where: { $0.id == savedActive })
                ? (savedActive ?? loaded[0].id)
                : loaded[0].id
        } else {
            loaded = PackagingPreset.defaultBuiltInPresets()
            let hasLegacyPrefs = defaults.object(forKey: Self.legacyIconPrefKey) != nil
                || defaults.object(forKey: Self.legacyBundleIDModeKey) != nil
                || defaults.object(forKey: Self.legacyCustomBundleIDKey) != nil
                || defaults.object(forKey: Self.legacySideloadlyKey) != nil

            if !hasLegacyPrefs {
                resolvedActiveID = PackagingPreset.builtInOverwriteID
            } else {
                let legacyIcons = defaults.object(forKey: Self.legacyIconPrefKey) != nil
                    ? defaults.bool(forKey: Self.legacyIconPrefKey)
                    : true
                let legacyMode = defaults.string(forKey: Self.legacyBundleIDModeKey)
                    .flatMap(OutputBundleIDMode.init(rawValue:)) ?? .original
                let legacyCustomID = defaults.string(forKey: Self.legacyCustomBundleIDKey) ?? ""
                let legacySideloadly = defaults.bool(forKey: Self.legacySideloadlyKey)

                if legacyMode == .original && legacyIcons && !legacySideloadly {
                    resolvedActiveID = PackagingPreset.builtInOverwriteID
                } else if legacyMode == .coexist && legacyIcons && !legacySideloadly {
                    resolvedActiveID = PackagingPreset.builtInCoexistID
                } else {
                    let migrated = PackagingPreset(
                        id: "custom.migrated-v1",
                        name: "上次配置",
                        isBuiltIn: false,
                        iconMode: legacyIcons ? .biliBadge : .original,
                        customIconFileName: nil,
                        customIconSourceFileName: nil,
                        overlayBiliBadgeOnCustomIcon: false,
                        customDisplayName: "",
                        outputBundleIDMode: legacyMode,
                        customOutputBundleID: legacyCustomID,
                        enableIPadMultitasking: false,
                        sideloadlyCompatibility: legacySideloadly
                    )
                    loaded.append(migrated)
                    resolvedActiveID = migrated.id
                }
            }
        }

        if !defaults.bool(forKey: Self.migratedBadgeDefaultOffKey) {
            for idx in loaded.indices {
                loaded[idx].overlayBiliBadgeOnCustomIcon = false
            }
            defaults.set(true, forKey: Self.migratedBadgeDefaultOffKey)
        }

        self.presets = loaded
        self.activePresetID = resolvedActiveID
        persist()
    }

    func selectPreset(id: String) {
        guard presets.contains(where: { $0.id == id }) else { return }
        activePresetID = id
        persist()
    }

    func updateActivePreset(_ mutate: (inout PackagingPreset) -> Void) {
        guard let idx = presets.firstIndex(where: { $0.id == activePresetID }) else { return }
        var copy = presets[idx]
        mutate(&copy)
        presets[idx] = copy
        persist()
    }

    func resetBuiltInPresetToDefault(id: String) {
        guard let idx = presets.firstIndex(where: { $0.id == id }),
              presets[idx].isBuiltIn,
              let baseline = PackagingPreset.defaultBuiltInPresets().first(where: { $0.id == id }) else {
            return
        }
        let oldIcon = presets[idx].customIconFileName
        let oldSource = presets[idx].customIconSourceFileName
        presets[idx] = baseline
        persist()
        if let oldIcon { removeIconFileIfUnreferenced(oldIcon) }
        if let oldSource { removeIconFileIfUnreferenced(oldSource) }
    }

    @discardableResult
    func createCustomPresetFromActive(named rawName: String? = nil) -> PackagingPreset {
        var created = activePreset
        created.id = "custom." + UUID().uuidString.lowercased()
        created.isBuiltIn = false
        let trimmed = rawName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        created.name = trimmed.isEmpty ? nextDefaultCustomName() : String(trimmed.prefix(24))

        // Duplicate custom icon & crop source files if present so deleting one preset never breaks another.
        if let srcName = created.customIconFileName,
           let data = customIconData(forFileName: srcName) {
            let clonedName = "icon-\(UUID().uuidString.lowercased()).png"
            let dst = iconsDirectoryURL.appendingPathComponent(clonedName)
            if (try? data.write(to: dst, options: .atomic)) != nil {
                created.customIconFileName = clonedName
                iconDataCache[clonedName] = data
                missingIconFiles.remove(clonedName)
                if let cachedImage = iconImageCache[srcName] ?? UIImage(data: data) {
                    iconImageCache[clonedName] = cachedImage
                }
            }
        }
        if let origName = created.customIconSourceFileName,
           let origData = readStoredFileData(named: origName) {
            let clonedOrig = "src-\(UUID().uuidString.lowercased()).img"
            let dst = iconsDirectoryURL.appendingPathComponent(clonedOrig)
            if (try? origData.write(to: dst, options: .atomic)) != nil {
                created.customIconSourceFileName = clonedOrig
                missingIconFiles.remove(clonedOrig)
            }
        }

        presets.append(created)
        activePresetID = created.id
        persist()
        return created
    }

    @discardableResult
    func renamePreset(id: String, to rawName: String) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = presets.firstIndex(where: { $0.id == id }),
              !presets[idx].isBuiltIn else {
            return false
        }
        presets[idx].name = String(trimmed.prefix(24))
        persist()
        return true
    }

    @discardableResult
    func deletePreset(id: String) -> Bool {
        guard let idx = presets.firstIndex(where: { $0.id == id }),
              !presets[idx].isBuiltIn,
              presets.count > 1 else {
            return false
        }
        let removed = presets.remove(at: idx)
        if let iconFile = removed.customIconFileName {
            removeIconFileIfUnreferenced(iconFile)
        }
        if let sourceFile = removed.customIconSourceFileName {
            removeIconFileIfUnreferenced(sourceFile)
        }
        if activePresetID == id {
            activePresetID = presets[0].id
        }
        persist()
        return true
    }

    /// Normalizes & validates raw user image data into a 1024×1024 opaque PNG off `@MainActor`.
    nonisolated static func normalizeCustomIconPNG(from imageData: Data) throws -> Data {
        try AppIconGenerator.generatePreviewPNG(
            from: imageData,
            pixelSize: 1024,
            overlayBiliBadge: false
        )
    }

    /// Persists an already-cropped custom icon PNG (plus optional uncropped source data for re-cropping),
    /// warms in-memory caches, updates B-badge preference, and selects `.customImage`.
    func saveCroppedCustomIcon(
        pngData: Data,
        sourceData: Data?,
        overlayBiliBadge: Bool
    ) throws {
        try FileManager.default.createDirectory(at: iconsDirectoryURL, withIntermediateDirectories: true)

        let newFileName = "icon-\(UUID().uuidString.lowercased()).png"
        let dstURL = iconsDirectoryURL.appendingPathComponent(newFileName)
        try pngData.write(to: dstURL, options: .atomic)

        iconDataCache[newFileName] = pngData
        missingIconFiles.remove(newFileName)
        if let decodedImage = UIImage(data: pngData) {
            iconImageCache[newFileName] = decodedImage
        }

        let oldFile = activePreset.customIconFileName
        let oldSourceFile = activePreset.customIconSourceFileName
        var nextSourceFile = oldSourceFile

        if let sourceData, !sourceData.isEmpty {
            let newSourceName = "src-\(UUID().uuidString.lowercased()).img"
            let srcURL = iconsDirectoryURL.appendingPathComponent(newSourceName)
            if (try? sourceData.write(to: srcURL, options: .atomic)) != nil {
                missingIconFiles.remove(newSourceName)
                nextSourceFile = newSourceName
            }
        }

        updateActivePreset { preset in
            preset.customIconFileName = newFileName
            preset.customIconSourceFileName = nextSourceFile
            preset.overlayBiliBadgeOnCustomIcon = overlayBiliBadge
            preset.iconMode = .customImage
        }

        if let oldFile, oldFile != newFileName {
            removeIconFileIfUnreferenced(oldFile)
        }
        if let oldSourceFile, oldSourceFile != nextSourceFile {
            removeIconFileIfUnreferenced(oldSourceFile)
        }
    }

    func saveNormalizedCustomIconPNG(_ pngData: Data) throws {
        try saveCroppedCustomIcon(
            pngData: pngData,
            sourceData: nil,
            overlayBiliBadge: activePreset.overlayBiliBadgeOnCustomIcon
        )
    }

    func setCustomIcon(imageData: Data) throws {
        let normalizedPNG = try Self.normalizeCustomIconPNG(from: imageData)
        try saveNormalizedCustomIconPNG(normalizedPNG)
    }

    func clearCustomIcon() {
        let oldFile = activePreset.customIconFileName
        let oldSource = activePreset.customIconSourceFileName
        updateActivePreset { preset in
            preset.customIconFileName = nil
            preset.customIconSourceFileName = nil
            preset.overlayBiliBadgeOnCustomIcon = false
            if preset.iconMode == .customImage {
                preset.iconMode = .biliBadge
            }
        }
        if let oldFile {
            removeIconFileIfUnreferenced(oldFile)
        }
        if let oldSource {
            removeIconFileIfUnreferenced(oldSource)
        }
    }

    /// Returns the uncropped source image data when available for re-cropping, falling back to the saved cropped PNG.
    func customIconCropSourceData(for preset: PackagingPreset) -> Data? {
        if let srcName = preset.customIconSourceFileName,
           let srcData = readStoredFileData(named: srcName) {
            return srcData
        }
        return customIconData(for: preset)
    }

    private func readStoredFileData(named fileName: String) -> Data? {
        if let cached = iconDataCache[fileName] {
            return cached
        }
        if missingIconFiles.contains(fileName) {
            return nil
        }
        guard let data = try? Data(contentsOf: iconsDirectoryURL.appendingPathComponent(fileName)) else {
            missingIconFiles.insert(fileName)
            return nil
        }
        return data
    }

    func customIconData(for preset: PackagingPreset) -> Data? {
        guard let name = preset.customIconFileName else { return nil }
        return customIconData(forFileName: name)
    }

    func customIconImage(for preset: PackagingPreset) -> UIImage? {
        guard let name = preset.customIconFileName else { return nil }
        if let cached = iconImageCache[name] {
            return cached
        }
        guard let data = customIconData(forFileName: name),
              let image = UIImage(data: data) else {
            return nil
        }
        iconImageCache[name] = image
        return image
    }

    func buildPatchOptions(for preset: PackagingPreset) -> PatchOptions {
        let outputBundleID: String?
        switch preset.outputBundleIDMode {
        case .original: outputBundleID = nil
        case .coexist: outputBundleID = PatchOptions.coexistenceBundleID
        case .custom: outputBundleID = preset.trimmedCustomBundleID
        }

        let customIconBytes: Data? = (preset.iconMode == .customImage) ? customIconData(for: preset) : nil

        return PatchOptions(
            applyCustomBiliIcons: preset.iconMode != .original,
            enableAutoAdaptation: true,
            outputBundleID: outputBundleID,
            sideloadlyCompatibility: preset.sideloadlyCompatibility,
            customDisplayName: preset.normalizedDisplayName,
            customIconImageData: customIconBytes,
            overlayBiliBadgeOnCustomIcon: preset.overlayBiliBadgeOnCustomIcon,
            enableIPadMultitasking: preset.enableIPadMultitasking,
            pureChannelOnly: preset.pureChannelOnly
        )
    }

    private func customIconData(forFileName name: String) -> Data? {
        if let cached = iconDataCache[name] {
            return cached
        }
        if missingIconFiles.contains(name) {
            return nil
        }
        guard let data = try? Data(contentsOf: iconsDirectoryURL.appendingPathComponent(name)) else {
            missingIconFiles.insert(name)
            return nil
        }
        iconDataCache[name] = data
        return data
    }

    private func nextDefaultCustomName() -> String {
        let existing = Set(presets.map(\.name))
        for i in 1..<100 {
            let candidate = "配置 \(i)"
            if !existing.contains(candidate) {
                return candidate
            }
        }
        return "自定义配置"
    }

    private func removeIconFileIfUnreferenced(_ fileName: String) {
        let stillReferenced = presets.contains {
            $0.customIconFileName == fileName || $0.customIconSourceFileName == fileName
        }
        guard !stillReferenced else { return }
        iconDataCache.removeValue(forKey: fileName)
        iconImageCache.removeValue(forKey: fileName)
        missingIconFiles.remove(fileName)
        try? FileManager.default.removeItem(at: iconsDirectoryURL.appendingPathComponent(fileName))
    }

    private func persist() {
        if let encoded = try? JSONEncoder().encode(presets) {
            defaults.set(encoded, forKey: Self.presetsStorageKey)
        }
        defaults.set(activePresetID, forKey: Self.activePresetIDKey)
    }
}
