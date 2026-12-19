import Combine
import Foundation
import IPAPatcherCore
import PhotosUI
import SwiftUI
import UIKit

enum SystemExportResult: Sendable {
    case saved([URL])
    case cancelled
    case failed(String)
}

@MainActor
final class PatchPipelineViewModel: ObservableObject {
    @Published var state: PatchSessionState = .idle

    let presetStore: PackagingPresetStore
    private var presetStoreCancellable: AnyCancellable?

    @Published var customIconErrorNotice: String?
    @Published private(set) var isProcessingCustomIcon: Bool = false
    @Published var activeIconCropper: IconCropperSession?

    var activePreset: PackagingPreset {
        presetStore.activePreset
    }

    var canStartPatch: Bool {
        let preset = activePreset
        guard preset.isBundleIDValid, preset.isDisplayNameValid else { return false }
        if preset.iconMode == .customImage && (isProcessingCustomIcon || presetStore.customIconData(for: preset) == nil) {
            return false
        }
        return true
    }

    var currentPatchOptions: PatchOptions {
        presetStore.buildPatchOptions(for: activePreset)
    }

    // Built-in base kit state
    @Published private(set) var builtInKit: VerifiedPatchKit?
    @Published private(set) var builtInKitCheckError: String?
    @Published private(set) var isCheckingBuiltInKit: Bool = false

    // Local cache & pending export state (all published so SwiftUI always updates reliably)
    @Published private(set) var cachedStorageBytes: UInt64 = 0
    @Published private(set) var storageNotice: String?
    @Published private(set) var incomingBusyNotice: String?
    @Published private(set) var isClearingCache: Bool = false
    @Published private var activePendingRecord: PendingExportRecord?

    // Direct installer handoff & App Documents overwrite export state
    @Published private(set) var availableDirectInstallers: [DirectInstallerTarget] = []
    @Published private(set) var directInstallNotice: String?
    @Published private(set) var isStartingDirectInstall: Bool = false
    @Published private(set) var isSavedInAppDocuments: Bool = false
    @Published private(set) var savedToAppDocumentsBanner: String?
    @Published private(set) var existingAppDocumentsFileExists: Bool = false
    @Published private(set) var isSavingToAppDocuments: Bool = false

    private let documentPickerPresenter = SystemDocumentPickerPresenter()
    private let localInstallServer = LocalInstallServer()
    private var hasPerformedStartup: Bool = false
    private var isShowingInvalidPresetNotice: Bool = false
    private var startupCleanupTask: Task<Void, Never>?
    private var activeTask: Task<Void, Never>?
    private var customIconTask: Task<Void, Never>?
    private var customIconRequestID: UInt64 = 0
    private var lastObservedPresetID: String
    private var lastObservedIconMode: PatchIconMode
    private var currentTransientDirectory: URL?
    private var activeSourceURL: URL?
    private var activeBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var directInstallBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    init(presetStore: PackagingPresetStore? = nil) {
        let resolvedStore = presetStore ?? PackagingPresetStore()
        self.presetStore = resolvedStore
        self.lastObservedPresetID = resolvedStore.activePresetID
        self.lastObservedIconMode = resolvedStore.activePreset.iconMode

        self.localInstallServer.onStop = { [weak self] in
            Task { @MainActor [weak self] in
                self?.endDirectInstallBackgroundTask()
            }
        }

        self.presetStoreCancellable = resolvedStore.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
            Task { @MainActor [weak self] in
                self?.handlePresetStoreDidChange()
            }
        }
    }

    var hasPendingExport: Bool {
        activePendingRecord != nil
    }

    var hasExportedPendingOutput: Bool {
        activePendingRecord?.exportedFileName != nil
    }

    func performStartupSetup() {
        guard !hasPerformedStartup else { return }
        hasPerformedStartup = true

        // Never delete an active session or inbox copy if cold-start `onOpenURL` already started processing.
        let excludedSession = currentTransientDirectory
        let excludedInbox = activeSourceURL
        let isCurrentlyIdle = (state == .idle)

        if let restored = TempWorkspaceManager.loadPendingExport() {
            activePendingRecord = restored
            isSavedInAppDocuments = false
            savedToAppDocumentsBanner = nil
            existingAppDocumentsFileExists = TempWorkspaceManager.appDocumentsExistingFileURL(
                named: restored.result.suggestedExportFilename
            ) != nil
            if isCurrentlyIdle {
                if let exportedName = restored.exportedFileName {
                    state = .exported(result: restored.result, exportedFileName: exportedName)
                } else {
                    state = .readyToExport(
                        result: restored.result,
                        exportNotice: "已恢复上次打包好的成品，可直接点击导出；确认安装完成后可随时清理释放空间。"
                    )
                }
            }
        }

        startupCleanupTask = Task.detached(priority: .utility) { [weak viewModel = self] in
            guard !Task.isCancelled else { return }
            TempWorkspaceManager.cleanupTransientJunk(
                excludingActiveSessionDir: excludedSession,
                excludingInboxFile: excludedInbox
            )
            let bytes = TempWorkspaceManager.calculateTotalCacheBytes()
            await MainActor.run { [weak viewModel] in
                viewModel?.cachedStorageBytes = bytes
                viewModel?.startupCleanupTask = nil
            }
        }
        verifyBuiltInKitInBackground()
        refreshAvailableDirectInstallers()
    }

    func refreshAvailableDirectInstallers() {
        availableDirectInstallers = DirectInstallerTarget.detectedNonSystemTargets()
    }

    func refreshExistingAppDocumentsStatus() {
        guard !isSavedInAppDocuments, let result = state.exportableResult else { return }
        existingAppDocumentsFileExists = TempWorkspaceManager.appDocumentsExistingFileURL(
            named: result.suggestedExportFilename
        ) != nil
    }

    func reportCustomIconError(_ message: String) {
        customIconErrorNotice = message
    }

    func importCustomIcon(from photoItem: PhotosPickerItem) {
        guard !state.isProcessing else { return }
        customIconTask?.cancel()
        customIconRequestID &+= 1
        let requestID = customIconRequestID
        let targetPresetID = activePreset.id
        let initialBadge = activePreset.overlayBiliBadgeOnCustomIcon
        customIconErrorNotice = nil
        isProcessingCustomIcon = true

        customIconTask = Task { [weak viewModel = self] in
            do {
                guard let data = try await photoItem.loadTransferable(type: Data.self) else {
                    await MainActor.run { [weak viewModel] in
                        guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                        viewModel.isProcessingCustomIcon = false
                        viewModel.customIconTask = nil
                        viewModel.customIconErrorNotice = "未能读取所选相册图片的数据，请换一张图片或改用「从文件选图」。"
                    }
                    return
                }
                try Task.checkCancellation()
                let decoded = try await Task.detached(priority: .userInitiated) {
                    let uprightImage = try IconCropImageProcessor.decodeUprightImage(from: data, maxPixelSize: 4096)
                    try Task.checkCancellation()
                    let preservedSourceData = IconCropImageProcessor.encodePreservedSource(from: uprightImage)
                    return (uprightImage, preservedSourceData)
                }.value
                await MainActor.run { [weak viewModel] in
                    guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                    viewModel.isProcessingCustomIcon = false
                    viewModel.customIconTask = nil
                    guard !viewModel.state.isProcessing,
                          viewModel.presetStore.activePresetID == targetPresetID,
                          viewModel.presetStore.activePreset.iconMode == .customImage else { return }
                    viewModel.activeIconCropper = IconCropperSession(
                        image: decoded.0,
                        sourceData: decoded.1,
                        initialOverlayBiliBadge: initialBadge
                    )
                }
            } catch is CancellationError {
                await MainActor.run { [weak viewModel] in
                    guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                    viewModel.isProcessingCustomIcon = false
                    viewModel.customIconTask = nil
                }
            } catch {
                await MainActor.run { [weak viewModel] in
                    guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                    viewModel.isProcessingCustomIcon = false
                    viewModel.customIconTask = nil
                    viewModel.customIconErrorNotice = "读取相册图片失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func presentIconCropper(for data: Data, keepExistingSource: Bool = false) {
        guard !state.isProcessing else { return }
        customIconTask?.cancel()
        customIconRequestID &+= 1
        let requestID = customIconRequestID
        let targetPresetID = activePreset.id
        let initialBadge = activePreset.overlayBiliBadgeOnCustomIcon
        customIconErrorNotice = nil
        isProcessingCustomIcon = true

        customIconTask = Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            do {
                let uprightImage = try IconCropImageProcessor.decodeUprightImage(from: data, maxPixelSize: 4096)
                try Task.checkCancellation()
                let preservedSourceData: Data? = keepExistingSource
                    ? nil
                    : IconCropImageProcessor.encodePreservedSource(from: uprightImage)
                await MainActor.run { [weak viewModel] in
                    guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                    viewModel.isProcessingCustomIcon = false
                    viewModel.customIconTask = nil
                    guard !viewModel.state.isProcessing,
                          viewModel.presetStore.activePresetID == targetPresetID,
                          viewModel.presetStore.activePreset.iconMode == .customImage else { return }
                    viewModel.activeIconCropper = IconCropperSession(
                        image: uprightImage,
                        sourceData: preservedSourceData,
                        initialOverlayBiliBadge: initialBadge
                    )
                }
            } catch is CancellationError {
                await MainActor.run { [weak viewModel] in
                    guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                    viewModel.isProcessingCustomIcon = false
                    viewModel.customIconTask = nil
                }
            } catch {
                await MainActor.run { [weak viewModel] in
                    guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                    viewModel.isProcessingCustomIcon = false
                    viewModel.customIconTask = nil
                    viewModel.customIconErrorNotice = error.localizedDescription
                }
            }
        }
    }

    func reopenIconCropperForCurrentIcon() {
        guard let data = presetStore.customIconCropSourceData(for: activePreset) else {
            customIconErrorNotice = "未找到可裁切的源图片，请重新选择图片。"
            return
        }
        presentIconCropper(for: data, keepExistingSource: true)
    }

    func commitCroppedCustomIcon(pngData: Data, sourceData: Data?, overlayBiliBadge: Bool) {
        activeIconCropper = nil
        do {
            try presetStore.saveCroppedCustomIcon(
                pngData: pngData,
                sourceData: sourceData,
                overlayBiliBadge: overlayBiliBadge
            )
            customIconErrorNotice = nil
        } catch {
            customIconErrorNotice = error.localizedDescription
        }
    }

    func cancelIconCropper() {
        activeIconCropper = nil
    }

    func importCustomIconFromFiles() {
        guard !state.isProcessing else { return }
        customIconErrorNotice = nil
        documentPickerPresenter.presentImageImporter(
            onPick: { [weak self] url in
                guard let self else { return }
                self.customIconTask?.cancel()
                self.customIconRequestID &+= 1
                let requestID = self.customIconRequestID
                let targetPresetID = self.activePreset.id
                let initialBadge = self.activePreset.overlayBiliBadgeOnCustomIcon
                self.customIconErrorNotice = nil
                self.isProcessingCustomIcon = true

                self.customIconTask = Task.detached(priority: .userInitiated) { [weak viewModel = self] in
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer {
                        if accessed { url.stopAccessingSecurityScopedResource() }
                        TempWorkspaceManager.cleanupImportedInboxCopyIfNeeded(url)
                    }
                    do {
                        let data: Data = try Self.withCoordinatedRead(at: url) { readableURL in
                            try Data(contentsOf: readableURL)
                        }
                        try Task.checkCancellation()
                        let uprightImage = try IconCropImageProcessor.decodeUprightImage(from: data, maxPixelSize: 4096)
                        try Task.checkCancellation()
                        let preservedSourceData = IconCropImageProcessor.encodePreservedSource(from: uprightImage)
                        await MainActor.run { [weak viewModel] in
                            guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                            viewModel.isProcessingCustomIcon = false
                            viewModel.customIconTask = nil
                            guard !viewModel.state.isProcessing,
                                  viewModel.presetStore.activePresetID == targetPresetID,
                                  viewModel.presetStore.activePreset.iconMode == .customImage else { return }
                            viewModel.activeIconCropper = IconCropperSession(
                                image: uprightImage,
                                sourceData: preservedSourceData,
                                initialOverlayBiliBadge: initialBadge
                            )
                        }
                    } catch is CancellationError {
                        await MainActor.run { [weak viewModel] in
                            guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                            viewModel.isProcessingCustomIcon = false
                            viewModel.customIconTask = nil
                        }
                    } catch {
                        await MainActor.run { [weak viewModel] in
                            guard let viewModel, viewModel.customIconRequestID == requestID else { return }
                            viewModel.isProcessingCustomIcon = false
                            viewModel.customIconTask = nil
                            viewModel.customIconErrorNotice = "无法读取所选图片：\(error.localizedDescription)"
                        }
                    }
                }
            },
            onCancel: {},
            onPresentationFailure: { [weak self] reason in
                self?.customIconErrorNotice = reason
            }
        )
    }

    func refreshCacheSize() {
        Task.detached(priority: .utility) { [weak viewModel = self] in
            let bytes = TempWorkspaceManager.calculateTotalCacheBytes()
            await MainActor.run { [weak viewModel] in
                viewModel?.cachedStorageBytes = bytes
            }
        }
    }

    func verifyBuiltInKitInBackground() {
        guard !isCheckingBuiltInKit else { return }
        isCheckingBuiltInKit = true
        builtInKitCheckError = nil

        Task.detached(priority: .utility) { [weak viewModel = self] in
            do {
                let engine = try IPAPatcherEngine.builtInDefault()
                let verified = try engine.verifyConfiguredKits()
                await MainActor.run { [weak viewModel] in
                    viewModel?.builtInKit = verified.first
                    viewModel?.builtInKitCheckError = nil
                    viewModel?.isCheckingBuiltInKit = false
                }
            } catch {
                await MainActor.run { [weak viewModel] in
                    viewModel?.builtInKit = nil
                    viewModel?.builtInKitCheckError = error.localizedDescription
                    viewModel?.isCheckingBuiltInKit = false
                }
            }
        }
    }

    func openFileImporter() {
        guard !state.isProcessing, !isSavingToAppDocuments, canStartPatch else { return }
        storageNotice = nil
        incomingBusyNotice = nil
        isShowingInvalidPresetNotice = false
        documentPickerPresenter.presentImporter(
            onPick: { [weak self] url in
                self?.startProcessing(sourceURL: url)
            },
            onCancel: {},
            onPresentationFailure: { [weak self] reason in
                self?.state = .failed(
                    fileName: "未选择文件",
                    hostProfile: nil,
                    title: "无法打开文件选择器",
                    message: reason,
                    technicalDetail: reason
                )
            }
        )
    }

    func handleIncomingOpenURL(_ url: URL) {
        if state.isProcessing || isSavingToAppDocuments {
            TempWorkspaceManager.cleanupImportedInboxCopyIfNeeded(url)
            isShowingInvalidPresetNotice = false
            incomingBusyNotice = "当前正在处理或保存文件，已忽略外部打开的「\(url.lastPathComponent)」，请等待完成后重试。"
            refreshCacheSize()
            return
        }
        incomingBusyNotice = nil
        isShowingInvalidPresetNotice = false
        storageNotice = nil
        startProcessing(sourceURL: url)
    }

    func dismissIncomingBusyNotice() {
        incomingBusyNotice = nil
        isShowingInvalidPresetNotice = false
    }

    private func handlePresetStoreDidChange() {
        let current = presetStore.activePreset
        let switchedPreset = (current.id != lastObservedPresetID)
        let leftCustomIconMode = (lastObservedIconMode == .customImage && current.iconMode != .customImage)
        lastObservedPresetID = current.id
        lastObservedIconMode = current.iconMode

        if switchedPreset || leftCustomIconMode {
            customIconErrorNotice = nil
            if isProcessingCustomIcon {
                customIconTask?.cancel()
                customIconTask = nil
                customIconRequestID &+= 1
                isProcessingCustomIcon = false
            }
        }
        clearInvalidPresetNoticeIfResolved()
    }

    private func clearInvalidPresetNoticeIfResolved() {
        guard canStartPatch, isShowingInvalidPresetNotice else { return }
        incomingBusyNotice = nil
        isShowingInvalidPresetNotice = false
    }

    func startProcessing(sourceURL: URL) {
        guard !isSavingToAppDocuments else {
            TempWorkspaceManager.cleanupImportedInboxCopyIfNeeded(sourceURL)
            return
        }
        guard canStartPatch else {
            TempWorkspaceManager.cleanupImportedInboxCopyIfNeeded(sourceURL)
            isShowingInvalidPresetNotice = true
            let reason: String
            if !activePreset.isBundleIDValid {
                reason = PatchError.invalidOutputBundleID.errorDescription ?? "应用包名格式有误"
            } else if !activePreset.isDisplayNameValid {
                reason = PatchError.invalidCustomDisplayName.errorDescription ?? "桌面显示名称格式有误"
            } else if isProcessingCustomIcon {
                reason = "自定义图标仍在处理中，请稍候片刻后再试。"
            } else {
                reason = "当前选择了自定义图标但尚未挑选图片，请先选择一张图片或切回默认图标。"
            }
            if state == .idle {
                incomingBusyNotice = reason
            } else {
                incomingBusyNotice = "已忽略外部打开的「\(sourceURL.lastPathComponent)」，请先返回首页修正「打包配置」：\(reason)"
            }
            refreshCacheSize()
            return
        }
        stopDirectInstallServer()
        customIconTask?.cancel()
        customIconTask = nil
        customIconRequestID &+= 1
        isProcessingCustomIcon = false
        activeIconCropper = nil
        activeTask?.cancel()
        TempWorkspaceManager.removeSessionDirectory(currentTransientDirectory)
        currentTransientDirectory = nil
        activeSourceURL = sourceURL
        storageNotice = nil
        incomingBusyNotice = nil
        isShowingInvalidPresetNotice = false
        isSavedInAppDocuments = false
        savedToAppDocumentsBanner = nil
        existingAppDocumentsFileExists = false
        isSavingToAppDocuments = false

        let fileName = sourceURL.lastPathComponent
        if sourceURL.pathExtension.lowercased() != "ipa" {
            activeSourceURL = nil
            TempWorkspaceManager.cleanupImportedInboxCopyIfNeeded(sourceURL)
            refreshCacheSize()
            state = .failed(
                fileName: fileName,
                hostProfile: nil,
                title: "请选择 .ipa 安装包",
                message: "你选择的「\(fileName)」不是 .ipa 文件，请重新选择已砸壳的《明日方舟》官服 IPA。",
                technicalDetail: "Unexpected file extension: .\(sourceURL.pathExtension)"
            )
            return
        }

        let optionsSnapshot = currentPatchOptions

        let initialProgress = PatchProgress(
            stage: .verifyingKit,
            fractionCompleted: 0,
            detailMessage: "正在准备本地打包环境与内置补丁组件…"
        )
        state = .processing(
            fileName: fileName,
            fileSize: nil,
            hostProfile: nil,
            progress: initialProgress
        )
        UIApplication.shared.isIdleTimerDisabled = true
        endActiveBackgroundTask()
        activeBackgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "ArknightsIPAPatch") { [weak self] in
            Task { @MainActor [weak self] in
                self?.activeTask?.cancel()
                self?.endActiveBackgroundTask()
            }
        }

        let throttler = ProgressThrottler()
        let pendingStartupCleanup = startupCleanupTask
        startupCleanupTask?.cancel()

        activeTask = Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            await pendingStartupCleanup?.value
            let accessed = sourceURL.startAccessingSecurityScopedResource()
            var transientDir: URL?
            var identifiedHost: HostIPAProfile?

            defer {
                if accessed {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
                TempWorkspaceManager.cleanupImportedInboxCopyIfNeeded(sourceURL)
                Task { @MainActor [weak viewModel] in
                    guard let viewModel else { return }
                    viewModel.activeSourceURL = nil
                    UIApplication.shared.isIdleTimerDisabled = false
                    viewModel.endActiveBackgroundTask()
                    viewModel.refreshCacheSize()
                }
            }

            let publishProgress: @Sendable (PatchProgress, HostIPAProfile?, UInt64?) -> Void = { [weak viewModel] progress, host, fileSize in
                guard throttler.shouldEmit(stage: progress.stage, fraction: progress.fractionCompleted) else {
                    return
                }
                Task { @MainActor [weak viewModel] in
                    guard let viewModel, viewModel.state.isProcessing else { return }
                    viewModel.state = .processing(
                        fileName: fileName,
                        fileSize: fileSize,
                        hostProfile: host,
                        progress: progress
                    )
                }
            }

            enum PipelineOutcome {
                case incompatible(HostIPAProfile, IncompatibilityReport)
                case ready(PendingExportRecord)
            }

            do {
                try Task.checkCancellation()

                let outcome: PipelineOutcome = try Self.withCoordinatedRead(at: sourceURL) { readableSourceURL in
                    guard FileManager.default.isReadableFile(atPath: readableSourceURL.path) else {
                        throw PatchError.fileAccessDenied("无法读取 \(fileName)，请确认文件已下载到本机或具有读取权限。")
                    }

                    let resourceValues = try? readableSourceURL.resourceValues(forKeys: [.fileSizeKey])
                    let initialFileSize: UInt64? = {
                        if let sizeInt = resourceValues?.fileSize, sizeInt > 0 {
                            return UInt64(sizeInt)
                        }
                        return nil
                    }()

                    // 0. Verify & load built-in carrier kit ONCE for this entire patch run.
                    let engine = try IPAPatcherEngine.builtInDefault()
                    let loadedKits = try engine.loadAndVerifyConfiguredKits { progress in
                        publishProgress(progress, nil, initialFileSize)
                    }
                    let verifiedKits = loadedKits.map(\.verifiedKit)
                    if let firstKit = verifiedKits.first {
                        Task { @MainActor [weak viewModel] in
                            viewModel?.builtInKit = firstKit
                            viewModel?.builtInKitCheckError = nil
                        }
                    }

                    // Open a single read-only session so `UnityFramework` is decompressed at most once across all stages.
                    let inputSession = try engine.openInputSession(at: readableSourceURL)

                    // 1. Entry 1: Host Identification.
                    let host = try engine.inspectHost(session: inputSession, options: .default) { progress in
                        publishProgress(progress, nil, initialFileSize)
                    }
                    identifiedHost = host

                    publishProgress(
                        PatchProgress(
                            stage: .matchingCompatibility,
                            fractionCompleted: 0.1,
                            detailMessage: "已识别 \(host.displayName) \(host.version) (Build \(host.build))，正在匹配补丁方案…"
                        ),
                        host,
                        host.sourceFileSize
                    )

                    // 2. Entry 2: Compatibility Matching (Built-in > Confirmed Auto IL2CPP).
                    let matchResult = try engine.matchCompatibility(
                        for: host,
                        verifiedKits: verifiedKits,
                        customProfiles: [],
                        options: optionsSnapshot,
                        sourceIPAURL: readableSourceURL,
                        inputSession: inputSession
                    ) { progress in
                        publishProgress(progress, host, host.sourceFileSize)
                    }

                    switch matchResult {
                    case .incompatible(let report):
                        inputSession.releaseUnityCache()
                        return .incompatible(host, report)

                    case .matched(let config):
                        try Self.ensureSufficientDiskSpace(forSourceBytes: host.sourceFileSize)

                        let createdDir = try TempWorkspaceManager.createSessionDirectory()
                        transientDir = createdDir
                        Task { @MainActor [weak viewModel] in
                            viewModel?.currentTransientDirectory = createdDir
                        }

                        // 3. Entry 3: Unified Preflight, Streaming Repackaging, Output Verification (reusing verified kit).
                        let matchedPreloaded = loadedKits.first { $0.verifiedKit.profile == config.profile }
                        let executionResult = try engine.applyPatch(
                            configuration: config,
                            sourceIPAURL: readableSourceURL,
                            workingDirectory: createdDir,
                            options: optionsSnapshot,
                            inputSession: inputSession,
                            preloadedKit: matchedPreloaded,
                            overwriteExistingOutput: false
                        ) { progress in
                            publishProgress(progress, host, host.sourceFileSize)
                        }

                        try Task.checkCancellation()

                        let pendingRecord = try TempWorkspaceManager.promoteVerifiedExport(from: executionResult)
                        TempWorkspaceManager.removeSessionDirectory(createdDir)
                        transientDir = nil
                        return .ready(pendingRecord)
                    }
                }

                switch outcome {
                case .incompatible(let host, let report):
                    await MainActor.run { [weak viewModel] in
                        viewModel?.state = .incompatible(fileName: fileName, hostProfile: host, report: report)
                    }
                case .ready(let pendingRecord):
                    await MainActor.run { [weak viewModel] in
                        guard let viewModel else { return }
                        viewModel.currentTransientDirectory = nil
                        viewModel.activePendingRecord = pendingRecord
                        viewModel.refreshAvailableDirectInstallers()
                        viewModel.directInstallNotice = nil
                        viewModel.isSavedInAppDocuments = false
                        viewModel.savedToAppDocumentsBanner = nil
                        viewModel.existingAppDocumentsFileExists = TempWorkspaceManager.appDocumentsExistingFileURL(
                            named: pendingRecord.result.suggestedExportFilename
                        ) != nil
                        viewModel.state = .readyToExport(result: pendingRecord.result, exportNotice: nil)
                    }
                }
            } catch is CancellationError {
                TempWorkspaceManager.removeSessionDirectory(transientDir)
                await MainActor.run { [weak viewModel] in
                    guard let viewModel else { return }
                    viewModel.currentTransientDirectory = nil
                    viewModel.state = .cancelled(fileName: fileName)
                }
            } catch let patchError as PatchError {
                TempWorkspaceManager.removeSessionDirectory(transientDir)
                let hostSnapshot = identifiedHost
                await MainActor.run { [weak viewModel] in
                    guard let viewModel else { return }
                    viewModel.currentTransientDirectory = nil
                    if case .incompatibleHost(let report) = patchError, let hostSnapshot {
                        viewModel.state = .incompatible(fileName: fileName, hostProfile: hostSnapshot, report: report)
                    } else {
                        viewModel.state = .failed(
                            fileName: fileName,
                            hostProfile: hostSnapshot,
                            title: patchError.userTitle,
                            message: patchError.localizedDescription,
                            technicalDetail: String(describing: patchError)
                        )
                    }
                }
            } catch {
                TempWorkspaceManager.removeSessionDirectory(transientDir)
                let hostSnapshot = identifiedHost
                await MainActor.run { [weak viewModel] in
                    guard let viewModel else { return }
                    viewModel.currentTransientDirectory = nil
                    viewModel.state = .failed(
                        fileName: fileName,
                        hostProfile: hostSnapshot,
                        title: "处理过程中发生错误",
                        message: error.localizedDescription,
                        technicalDetail: String(describing: error)
                    )
                }
            }
        }
    }

    func cancelProcessing() {
        activeTask?.cancel()
    }

    func presentExporter() {
        guard !isSavingToAppDocuments, let result = state.exportableResult else { return }
        documentPickerPresenter.presentExporter(fileURL: result.outputURL) { [weak self] exportResult in
            self?.handleExportResult(exportResult)
        }
    }

    func saveToAppDocumentsOverwriting() {
        guard let currentResult = state.exportableResult,
              !isSavedInAppDocuments,
              !isSavingToAppDocuments,
              !isClearingCache else { return }
        stopDirectInstallServer()
        isSavingToAppDocuments = true
        directInstallNotice = nil

        let pendingSnapshot = activePendingRecord
        let expectedSourceURL = currentResult.outputURL
        Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            do {
                let outcome = try TempWorkspaceManager.saveOrOverwriteInAppDocuments(
                    result: currentResult,
                    pendingRecord: pendingSnapshot
                )
                let bytes = TempWorkspaceManager.calculateTotalCacheBytes()
                await MainActor.run { [weak viewModel] in
                    guard let viewModel else { return }
                    viewModel.isSavingToAppDocuments = false
                    viewModel.activePendingRecord = nil
                    viewModel.cachedStorageBytes = bytes
                    guard viewModel.state.exportableResult?.outputURL == expectedSourceURL else {
                        return
                    }
                    viewModel.isSavedInAppDocuments = true
                    viewModel.existingAppDocumentsFileExists = true
                    let actionLabel = outcome.replacedExisting ? "已覆盖保存到" : "已保存到"
                    viewModel.savedToAppDocumentsBanner = "\(actionLabel)「我的 iPhone → AKPatcher」：\(outcome.savedURL.lastPathComponent)（已自动释放本地暂存）"
                    viewModel.state = .exported(
                        result: outcome.updatedResult,
                        exportedFileName: outcome.savedURL.lastPathComponent
                    )
                }
            } catch {
                await MainActor.run { [weak viewModel] in
                    guard let viewModel else { return }
                    viewModel.isSavingToAppDocuments = false
                    guard viewModel.state.exportableResult?.outputURL == expectedSourceURL else {
                        return
                    }
                    viewModel.directInstallNotice = "保存到「AKPatcher」目录失败：\(error.localizedDescription)。暂存成品未丢失，可改用上方「导出到「文件」」。"
                }
            }
        }
    }

    func presentShareSheet() {
        guard !isSavingToAppDocuments, let result = state.exportableResult else { return }
        documentPickerPresenter.presentShareSheet(fileURL: result.outputURL) { [weak self] failure in
            self?.directInstallNotice = failure
        }
    }

    func sendToDirectInstaller(_ target: DirectInstallerTarget) {
        guard !isSavingToAppDocuments, let result = state.exportableResult, !isStartingDirectInstall else { return }
        isStartingDirectInstall = true
        directInstallNotice = nil

        let fileURL = result.outputURL
        let fileName = result.suggestedExportFilename
        let sizeText = ByteCountFormatter.string(
            fromByteCount: Int64(min(result.outputBytes, UInt64(Int64.max))),
            countStyle: .file
        )
        let savedInDocuments = isSavedInAppDocuments

        endDirectInstallBackgroundTask()
        directInstallBackgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "LocalIPADirectInstall") { [weak self] in
            Task { @MainActor [weak self] in
                self?.stopDirectInstallServer()
            }
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                let loopbackURL = try await self.localInstallServer.startServing(
                    fileURL: fileURL,
                    suggestedFilename: fileName
                )
                guard let schemeURL = target.installURL(forLoopbackIPAURL: loopbackURL) else {
                    self.isStartingDirectInstall = false
                    self.stopDirectInstallServer()
                    self.directInstallNotice = "无法构造 \(target.displayName) 安装链接，请改用下方「导出到文件」。"
                    return
                }
                let opened = await UIApplication.shared.open(schemeURL)
                self.isStartingDirectInstall = false
                if opened {
                    let cleanupTip = savedInDocuments
                        ? "安装包已保存在「我的 iPhone → AKPatcher」，本地无额外暂存占用。"
                        : "安装完成后回到本工具点击「清理暂存文件」即可释放约 \(sizeText) 空间。"
                    if target == .trollStore {
                        self.directInstallNotice = "已通过本机回环向 TrollStore 发起传输，请尽快在弹出的界面中确认安装（iOS 后台传输窗口约 25 秒；若打开了系统「放大器」，说明未开启 TrollStore 的 URL Scheme，请改用「导出到文件」）。\(cleanupTip)"
                    } else {
                        self.directInstallNotice = "已通过本机回环向 \(target.displayName) 发起传输，请尽快确认安装（iOS 后台传输窗口约 25 秒）。\(cleanupTip)"
                    }
                } else {
                    self.stopDirectInstallServer()
                    self.directInstallNotice = "未能拉起 \(target.displayName)，请改用上方「导出到文件」或下方「分享 / 隔空投送」。"
                }
            } catch {
                self.isStartingDirectInstall = false
                self.stopDirectInstallServer()
                self.directInstallNotice = error.localizedDescription
            }
        }
    }

    func stopDirectInstallServer() {
        localInstallServer.stop()
        endDirectInstallBackgroundTask()
    }

    func handleExportResult(_ exportResult: SystemExportResult) {
        guard let currentResult = state.exportableResult else { return }

        switch exportResult {
        case .saved(let urls):
            let savedName = urls.first?.lastPathComponent ?? currentResult.suggestedExportFilename
            if let existing = activePendingRecord {
                activePendingRecord = TempWorkspaceManager.markPendingExportSaved(existing, exportedFileName: savedName)
            }
            if isSavedInAppDocuments {
                directInstallNotice = "已另存一份到所选位置：\(savedName)（原「AKPatcher」目录内的文件也已保留）。"
            }
            state = .exported(result: currentResult, exportedFileName: savedName)
        case .cancelled:
            if isSavedInAppDocuments || activePendingRecord?.exportedFileName != nil {
                return
            }
            state = .readyToExport(
                result: currentResult,
                exportNotice: "已取消本次导出，打包好的成品仍保留在本机（切出去清理空间也不会丢失），随时可以再次导出。"
            )
        case .failed(let message):
            if isSavedInAppDocuments {
                directInstallNotice = "另存到其他位置未完成：\(message)。成品仍安全保存在「我的 iPhone → AKPatcher」中。"
                return
            }
            if activePendingRecord?.exportedFileName != nil {
                directInstallNotice = "再次导出未完成：\(message)。此前已保存的副本不受影响，暂存成品也仍保留。"
                return
            }
            state = .readyToExport(
                result: currentResult,
                exportNotice: "导出未完成：\(message)。成品已保留，清理存储空间后可再次尝试导出。"
            )
        }
    }

    func deleteLocalOutputAndFreeSpace() {
        guard !state.isProcessing, !isClearingCache, !isSavingToAppDocuments else { return }
        stopDirectInstallServer()
        directInstallNotice = nil
        activeTask?.cancel()
        activeTask = nil
        currentTransientDirectory = nil
        activePendingRecord = nil
        isSavedInAppDocuments = false
        savedToAppDocumentsBanner = nil
        existingAppDocumentsFileExists = false
        isClearingCache = true
        state = .idle

        Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            let outcome = TempWorkspaceManager.deleteAllLocalCache()
            await MainActor.run { [weak viewModel] in
                guard let viewModel else { return }
                viewModel.isClearingCache = false
                viewModel.cachedStorageBytes = outcome.remaining
                if outcome.freed > 0 && outcome.remaining == 0 {
                    let formatted = ByteCountFormatter.string(fromByteCount: Int64(min(outcome.freed, UInt64(Int64.max))), countStyle: .file)
                    viewModel.storageNotice = "已清理暂存成品与缓存，释放 \(formatted)。"
                } else if outcome.remaining > 0 {
                    let remStr = ByteCountFormatter.string(fromByteCount: Int64(min(outcome.remaining, UInt64(Int64.max))), countStyle: .file)
                    viewModel.storageNotice = "部分文件正被占用未能删除，当前仍剩余 \(remStr)。"
                } else {
                    viewModel.storageNotice = "本地暂无缓存文件，当前不占用额外空间。"
                }
            }
        }
    }

    func clearAllLocalCacheManually() {
        guard !state.isProcessing, !isClearingCache, !isSavingToAppDocuments else { return }
        stopDirectInstallServer()
        directInstallNotice = nil
        activePendingRecord = nil
        isSavedInAppDocuments = false
        savedToAppDocumentsBanner = nil
        existingAppDocumentsFileExists = false
        isClearingCache = true
        if state.exportableResult != nil {
            state = .idle
        }

        Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            let outcome = TempWorkspaceManager.deleteAllLocalCache()
            await MainActor.run { [weak viewModel] in
                guard let viewModel else { return }
                viewModel.isClearingCache = false
                viewModel.cachedStorageBytes = outcome.remaining
                if outcome.freed > 0 && outcome.remaining == 0 {
                    let formatted = ByteCountFormatter.string(fromByteCount: Int64(min(outcome.freed, UInt64(Int64.max))), countStyle: .file)
                    viewModel.storageNotice = "已清理本地缓存，释放 \(formatted)。"
                } else if outcome.remaining > 0 {
                    let remStr = ByteCountFormatter.string(fromByteCount: Int64(min(outcome.remaining, UInt64(Int64.max))), countStyle: .file)
                    viewModel.storageNotice = "部分文件正被占用未能删除，当前仍剩余 \(remStr)。"
                } else {
                    viewModel.storageNotice = "本地暂无缓存文件，当前不占用额外空间。"
                }
            }
        }
    }

    func returnToHomeKeepingOutput() {
        guard !state.isProcessing, !isSavingToAppDocuments else { return }
        stopDirectInstallServer()
        directInstallNotice = nil
        isSavedInAppDocuments = false
        savedToAppDocumentsBanner = nil
        existingAppDocumentsFileExists = false
        state = .idle
        refreshCacheSize()
    }

    func restorePendingExportIfPresent() {
        guard !state.isProcessing, let record = activePendingRecord ?? TempWorkspaceManager.loadPendingExport() else {
            return
        }
        activePendingRecord = record
        isSavedInAppDocuments = false
        savedToAppDocumentsBanner = nil
        existingAppDocumentsFileExists = TempWorkspaceManager.appDocumentsExistingFileURL(
            named: record.result.suggestedExportFilename
        ) != nil
        refreshAvailableDirectInstallers()
        if let exportedName = record.exportedFileName {
            state = .exported(result: record.result, exportedFileName: exportedName)
        } else {
            state = .readyToExport(result: record.result, exportNotice: nil)
        }
    }

    private func endActiveBackgroundTask() {
        if activeBackgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(activeBackgroundTaskID)
            activeBackgroundTaskID = .invalid
        }
    }

    private func endDirectInstallBackgroundTask() {
        if directInstallBackgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(directInstallBackgroundTaskID)
            directInstallBackgroundTaskID = .invalid
        }
    }

    /// Runs `body` directly if `url` is locally readable; otherwise holds an `NSFileCoordinator` read scope
    /// for the entire duration of `body` so iCloud/FileProvider downloads stay pinned while reading.
    nonisolated private static func withCoordinatedRead<T>(
        at url: URL,
        body: (URL) throws -> T
    ) throws -> T {
        if FileManager.default.isReadableFile(atPath: url.path) {
            return try body(url)
        }
        var coordError: NSError?
        var innerResult: Result<T, Error>?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordError) { resolvedURL in
            innerResult = Result { try body(resolvedURL) }
        }
        if let coordError {
            throw PatchError.fileAccessDenied(coordError.localizedDescription)
        }
        guard let innerResult else {
            throw PatchError.fileAccessDenied("无法协调读取 \(url.lastPathComponent)，请确认文件已下载到本机。")
        }
        return try innerResult.get()
    }

    nonisolated private static func ensureSufficientDiskSpace(forSourceBytes sourceBytes: UInt64) throws {
        let tempDir = FileManager.default.temporaryDirectory
        let values = try? tempDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let available: UInt64?
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            available = UInt64(important)
        } else if let regular = values?.volumeAvailableCapacity, regular > 0 {
            available = UInt64(regular)
        } else {
            available = nil
        }

        guard let availableBytes = available else { return }
        let margin: UInt64 = max(128 * 1024 * 1024, sourceBytes / 10)
        let requiredBytes = sourceBytes &+ margin
        if availableBytes < requiredBytes {
            throw PatchError.insufficientDiskSpace(requiredBytes: requiredBytes, availableBytes: availableBytes)
        }
    }
}

private final class ProgressThrottler: @unchecked Sendable {
    private let lock = NSLock()
    private var lastStage: PatchPipelineStage?
    private var lastEmitTime: TimeInterval = 0

    func shouldEmit(stage: PatchPipelineStage, fraction: Double?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = Date().timeIntervalSinceReferenceDate
        let isStageChange = (stage != lastStage)
        let isTerminal = (fraction ?? 0) >= 0.999
        if isStageChange || isTerminal || (now - lastEmitTime) >= 0.06 {
            lastStage = stage
            lastEmitTime = now
            return true
        }
        return false
    }
}
