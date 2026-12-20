import Foundation
import IPAPatcherCore

struct PendingExportRecord: Sendable, Codable, Equatable {
    let sessionID: String
    let ipaFileName: String
    let exportedFileName: String?
    let result: PatchExecutionResult
    let createdAt: Date
}

/// Manages local storage separation:
/// - Transient working files (`tmp/IPAPatcherSessions/` and `tmp/*-Inbox/`): always auto-cleaned on startup/cancel/failure.
/// - Verified finished outputs (`Application Support/PendingExports/`): excluded from iCloud backup, preserved across
///   background kills (e.g. when user leaves to free disk space after a failed export), and explicitly deletable by the user.
enum TempWorkspaceManager {
    private static let transientSessionsFolder = "IPAPatcherSessions"
    private static let pendingExportsFolder = "PendingExports"
    private static let metadataFileName = "pending-export.json"

    static var transientSessionsRootURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(transientSessionsFolder, isDirectory: true)
    }

    static var pendingExportsRootURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(pendingExportsFolder, isDirectory: true)
    }

    static var appDocumentsRootURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    static var documentsInboxRootURL: URL? {
        appDocumentsRootURL?.appendingPathComponent("Inbox", isDirectory: true)
    }

    static func appDocumentsExistingFileURL(named fileName: String) -> URL? {
        guard let docs = appDocumentsRootURL else { return nil }
        let candidate = docs.appendingPathComponent(fileName, isDirectory: false)
        guard candidate.deletingLastPathComponent().standardizedFileURL == docs.standardizedFileURL,
              FileManager.default.fileExists(atPath: candidate.path) else {
            return nil
        }
        return candidate
    }

    // MARK: - Transient Working Sessions (`.partial` & `tmp/*-Inbox`)

    static func createSessionDirectory() throws -> URL {
        let dir = transientSessionsRootURL.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func removeSessionDirectory(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Removes unfinished `.partial` sessions and stale `tmp/*-Inbox` picker copies without touching verified pending exports
    /// or any currently active processing session/input file (prevents cold-start `onOpenURL` races).
    static func cleanupTransientJunk(
        excludingActiveSessionDir: URL? = nil,
        excludingInboxFile: URL? = nil
    ) {
        let fm = FileManager.default
        let activeSessionStd = excludingActiveSessionDir?.standardizedFileURL
        if fm.fileExists(atPath: transientSessionsRootURL.path) {
            if let activeSessionStd,
               let items = try? fm.contentsOfDirectory(at: transientSessionsRootURL, includingPropertiesForKeys: nil) {
                for item in items where item.standardizedFileURL != activeSessionStd {
                    try? fm.removeItem(at: item)
                }
            } else if activeSessionStd == nil {
                try? fm.removeItem(at: transientSessionsRootURL)
            }
        }
        cleanupAllTempInboxDirectories(excludingFile: excludingInboxFile)
        cleanupDocumentsInboxDirectory(excludingFile: excludingInboxFile)
    }

    static func cleanupImportedInboxCopyIfNeeded(_ url: URL) {
        let standardized = url.standardizedFileURL.path
        let tmpRoot = FileManager.default.temporaryDirectory.standardizedFileURL.path
        if standardized.hasPrefix(tmpRoot) && standardized.contains("-Inbox/") {
            try? FileManager.default.removeItem(at: url)
            return
        }
        if let docsInboxPath = documentsInboxRootURL?.standardizedFileURL.path,
           standardized.hasPrefix(docsInboxPath + "/") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func cleanupDocumentsInboxDirectory(excludingFile: URL? = nil) {
        guard let inboxDir = documentsInboxRootURL else { return }
        let fm = FileManager.default
        guard fm.fileExists(atPath: inboxDir.path),
              let children = try? fm.contentsOfDirectory(at: inboxDir, includingPropertiesForKeys: nil) else {
            return
        }
        let excludedPath = excludingFile?.standardizedFileURL.path
        for child in children where child.standardizedFileURL.path != excludedPath {
            try? fm.removeItem(at: child)
        }
    }

    private static func cleanupAllTempInboxDirectories(excludingFile: URL? = nil) {
        let fm = FileManager.default
        let tmpRoot = fm.temporaryDirectory
        let excludedPath = excludingFile?.standardizedFileURL.path
        guard let items = try? fm.contentsOfDirectory(
            at: tmpRoot,
            includingPropertiesForKeys: nil,
            options: []
        ) else { return }

        for item in items where item.lastPathComponent.hasSuffix("-Inbox") {
            let dirPath = item.standardizedFileURL.path
            if let excludedPath, excludedPath.hasPrefix(dirPath + "/") {
                if let children = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) {
                    for child in children where child.standardizedFileURL.path != excludedPath {
                        try? fm.removeItem(at: child)
                    }
                }
            } else {
                try? fm.removeItem(at: item)
            }
        }
    }

    // MARK: - Verified Pending Export Persistence

    /// Atomically promotes a verified finished IPA from transient `tmp/` into `Application Support/PendingExports/`.
    /// Writes the new IPA and its `pending-export.json` record completely BEFORE deleting any previous pending export,
    /// eliminating any data-loss window on mid-write failure or process termination.
    static func promoteVerifiedExport(
        from result: PatchExecutionResult
    ) throws -> PendingExportRecord {
        let fm = FileManager.default
        let root = pendingExportsRootURL
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        excludeFromBackup(root)

        // Snapshot previous session entries BEFORE creating the new session; never remove them until commit succeeds.
        let previousEntries = (try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil,
            options: []
        )) ?? []

        let sessionID = UUID().uuidString
        let sessionDir = root.appendingPathComponent(sessionID, isDirectory: true)
        try fm.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        excludeFromBackup(sessionDir)

        let destinationIPA = sessionDir.appendingPathComponent(result.suggestedExportFilename)
        var movedIPA = false
        do {
            try fm.moveItem(at: result.outputURL, to: destinationIPA)
            movedIPA = true
            excludeFromBackup(destinationIPA)

            let updatedResult = rebindingOutputURL(result, to: destinationIPA)

            let record = PendingExportRecord(
                sessionID: sessionID,
                ipaFileName: result.suggestedExportFilename,
                exportedFileName: nil,
                result: updatedResult,
                createdAt: Date()
            )
            // Commit point: atomic write of `pending-export.json` into the new session directory.
            try writeMetadata(record, in: sessionDir)

            // Only AFTER both the new IPA and recovery record are safely on disk, remove superseded sessions.
            for oldEntry in previousEntries where oldEntry.standardizedFileURL != sessionDir.standardizedFileURL {
                try? fm.removeItem(at: oldEntry)
            }
            return record
        } catch {
            if movedIPA, !fm.fileExists(atPath: result.outputURL.path) {
                try? fm.moveItem(at: destinationIPA, to: result.outputURL)
            }
            try? fm.removeItem(at: sessionDir)
            throw error
        }
    }

    static func markPendingExportSaved(
        _ record: PendingExportRecord,
        exportedFileName: String
    ) -> PendingExportRecord {
        let updated = PendingExportRecord(
            sessionID: record.sessionID,
            ipaFileName: record.ipaFileName,
            exportedFileName: exportedFileName,
            result: record.result,
            createdAt: record.createdAt
        )
        let sessionDir = pendingExportsRootURL.appendingPathComponent(record.sessionID, isDirectory: true)
        if FileManager.default.fileExists(atPath: sessionDir.path) {
            try? writeMetadata(updated, in: sessionDir)
        }
        return updated
    }

    /// Restores the newest valid verified finished IPA if the app was terminated in the background,
    /// and safely garbage-collects any incomplete or superseded sibling session directories.
    static func loadPendingExport() -> PendingExportRecord? {
        let fm = FileManager.default
        let root = pendingExportsRootURL
        guard let subdirs = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var validSessions: [(dir: URL, record: PendingExportRecord)] = []
        var staleOrCorruptDirs: [URL] = []

        for dir in subdirs {
            let metaURL = dir.appendingPathComponent(metadataFileName)
            guard let data = try? Data(contentsOf: metaURL),
                  let decoded = try? JSONDecoder().decode(PendingExportRecord.self, from: data) else {
                staleOrCorruptDirs.append(dir)
                continue
            }
            // Re-resolve the IPA URL relative to the current sandbox container path (container UUID can change across reinstalls).
            let resolvedIPA = dir.appendingPathComponent(decoded.ipaFileName)
            guard fm.fileExists(atPath: resolvedIPA.path) else {
                staleOrCorruptDirs.append(dir)
                continue
            }
            let reboundResult = rebindingOutputURL(decoded.result, to: resolvedIPA)
            let reboundRecord = PendingExportRecord(
                sessionID: decoded.sessionID,
                ipaFileName: decoded.ipaFileName,
                exportedFileName: decoded.exportedFileName,
                result: reboundResult,
                createdAt: decoded.createdAt
            )
            validSessions.append((dir: dir, record: reboundRecord))
        }

        // Remove any incomplete/corrupt directories that never finished committing.
        for badDir in staleOrCorruptDirs {
            try? fm.removeItem(at: badDir)
        }

        guard let newest = validSessions.max(by: { $0.record.createdAt < $1.record.createdAt }) else {
            return nil
        }

        // Clean up any older superseded session if a crash happened right after commit and before cleanup.
        for session in validSessions where session.dir.standardizedFileURL != newest.dir.standardizedFileURL {
            try? fm.removeItem(at: session.dir)
        }

        return newest.record
    }

    /// Atomically moves or replaces the finished IPA into the app's visible `Documents/` folder
    /// (`我的 iPhone → AKPatcher`), excludes it from iCloud backup, and deletes the temporary
    /// `PendingExports` session so zero extra storage is retained.
    static func saveOrOverwriteInAppDocuments(
        result: PatchExecutionResult,
        pendingRecord: PendingExportRecord?
    ) throws -> (savedURL: URL, replacedExisting: Bool, updatedResult: PatchExecutionResult) {
        let fm = FileManager.default
        guard let docsDir = appDocumentsRootURL else {
            throw PatchError.ioFailure("无法定位应用「文件」目录。")
        }
        try fm.createDirectory(at: docsDir, withIntermediateDirectories: true)

        let destination = docsDir.appendingPathComponent(result.suggestedExportFilename, isDirectory: false)
        guard destination.deletingLastPathComponent().standardizedFileURL == docsDir.standardizedFileURL else {
            throw PatchError.ioFailure("输出文件名包含非法路径层级：\(result.suggestedExportFilename)")
        }

        if result.outputURL.standardizedFileURL == destination.standardizedFileURL {
            excludeFromBackup(destination)
            return (destination, false, result)
        }

        let sourceDir = result.outputURL.deletingLastPathComponent()
        let existedBefore = fm.fileExists(atPath: destination.path)
        let finalURL: URL
        if existedBefore {
            finalURL = try fm.replaceItemAt(
                destination,
                withItemAt: result.outputURL,
                backupItemName: nil,
                options: []
            ) ?? destination
        } else {
            try fm.moveItem(at: result.outputURL, to: destination)
            finalURL = destination
        }
        excludeFromBackup(finalURL)

        // Remove the emptied PendingExports session directory immediately to free all transient bookkeeping.
        if let pendingRecord {
            let sessionDir = pendingExportsRootURL.appendingPathComponent(pendingRecord.sessionID, isDirectory: true)
            try? fm.removeItem(at: sessionDir)
        } else if sourceDir.standardizedFileURL.path.hasPrefix(pendingExportsRootURL.standardizedFileURL.path + "/") {
            try? fm.removeItem(at: sourceDir)
        }

        let updatedResult = rebindingOutputURL(result, to: finalURL)
        return (finalURL, existedBefore, updatedResult)
    }

    // MARK: - Explicit Manual Cleanup & Cache Accounting

    static func calculateTotalCacheBytes() -> UInt64 {
        var total: UInt64 = 0
        total &+= directoryAllocatedBytes(at: pendingExportsRootURL)
        total &+= directoryAllocatedBytes(at: transientSessionsRootURL)

        let fm = FileManager.default
        if let tmpItems = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil) {
            for item in tmpItems where item.lastPathComponent.hasSuffix("-Inbox") {
                total &+= directoryAllocatedBytes(at: item)
            }
        }
        if let docsInbox = documentsInboxRootURL {
            total &+= directoryAllocatedBytes(at: docsInbox)
        }
        return total
    }

    /// Manually deletes ALL local cached outputs, transient sessions, and temp/Documents Inbox files,
    /// returning the actual freed bytes (`before - after`) and any remaining bytes if deletion partially failed.
    @discardableResult
    static func deleteAllLocalCache() -> (freed: UInt64, remaining: UInt64) {
        let before = calculateTotalCacheBytes()
        let fm = FileManager.default
        if fm.fileExists(atPath: pendingExportsRootURL.path) {
            try? fm.removeItem(at: pendingExportsRootURL)
        }
        cleanupTransientJunk()
        let remaining = calculateTotalCacheBytes()
        let freed = before > remaining ? (before - remaining) : 0
        return (freed, remaining)
    }

    // MARK: - Helpers

    private static func rebindingOutputURL(
        _ result: PatchExecutionResult,
        to newURL: URL
    ) -> PatchExecutionResult {
        PatchExecutionResult(
            outputURL: newURL,
            suggestedExportFilename: result.suggestedExportFilename,
            hostProfile: result.hostProfile,
            revision: result.revision,
            outputBytes: result.outputBytes,
            preservedSourceFiles: result.preservedSourceFiles,
            modifiedEntries: result.modifiedEntries,
            addedEntries: result.addedEntries,
            removedEntries: result.removedEntries,
            zipCRCVerified: result.zipCRCVerified,
            durationSeconds: result.durationSeconds,
            adaptationMode: result.adaptationMode,
            appliedCustomBiliIcons: result.appliedCustomBiliIcons,
            outputBundleID: result.outputBundleID,
            profileDisplayName: result.profileDisplayName,
            generatedRuntimeProfile: result.generatedRuntimeProfile,
            iconMode: result.iconMode,
            outputDisplayName: result.outputDisplayName,
            enabledIPadMultitasking: result.enabledIPadMultitasking,
            isRepatchOfSelfPatchedIPA: result.isRepatchOfSelfPatchedIPA,
            previousPackagingRevision: result.previousPackagingRevision,
            pureChannelOnly: result.pureChannelOnly
        )
    }

    private static func writeMetadata(_ record: PendingExportRecord, in dir: URL) throws {
        let metaURL = dir.appendingPathComponent(metadataFileName)
        let data = try JSONEncoder().encode(record)
        try data.write(to: metaURL, options: [.atomic])
        excludeFromBackup(metaURL)
    }

    private static func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    private static func directoryAllocatedBytes(at url: URL) -> UInt64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }
        var total: UInt64 = 0
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) else {
            return 0
        }
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize,
                  size > 0 else {
                continue
            }
            total &+= UInt64(size)
        }
        return total
    }
}
