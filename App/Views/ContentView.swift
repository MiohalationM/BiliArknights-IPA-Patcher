import IPAPatcherCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    private static let githubReleasesURL = URL(string: "https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases")!
    private static let githubLatestReleaseURL = URL(string: "https://api.github.com/repos/MiohalationM/BiliArknights-IPA-Patcher/releases/latest")!

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("githubLastUpdateCheck") private var lastUpdateCheck = 0.0
    @AppStorage("githubLatestReleaseTag") private var latestReleaseTag = ""
    @StateObject private var viewModel = PatchPipelineViewModel()
    @State private var isShowingQuickGuide = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let busyNotice = viewModel.incomingBusyNotice {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(.orange)
                                .padding(.top, 1)
                            Text(busyNotice)
                                .font(.caption)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 4)
                            Button {
                                viewModel.dismissIncomingBusyNotice()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(Color.orange.opacity(0.14))
                        )
                    }

                    switch viewModel.state {
                    case .idle:
                        HeroActionCard(
                            builtInKit: viewModel.builtInKit,
                            builtInKitError: viewModel.builtInKitCheckError,
                            isCheckingKit: viewModel.isCheckingBuiltInKit,
                            canStartPatch: viewModel.canStartPatch,
                            activePresetName: viewModel.presetStore.activePreset.name,
                            isPureChannelOnly: viewModel.presetStore.activePreset.pureChannelOnly,
                            onSelectIPA: { viewModel.openFileImporter() }
                        )

                        PatchOptionsCard(
                            presetStore: viewModel.presetStore,
                            customIconErrorNotice: viewModel.customIconErrorNotice,
                            isProcessingCustomIcon: viewModel.isProcessingCustomIcon,
                            onImportIconFromFiles: { viewModel.importCustomIconFromFiles() },
                            onSelectPhotoItem: { viewModel.importCustomIcon(from: $0) },
                            onRecropCustomIcon: { viewModel.reopenIconCropperForCurrentIcon() },
                            onCustomIconError: { viewModel.reportCustomIconError($0) }
                        )

                        StorageStatusCard(
                            cachedBytes: viewModel.cachedStorageBytes,
                            hasPendingExport: viewModel.hasPendingExport,
                            hasExportedPendingOutput: viewModel.hasExportedPendingOutput,
                            notice: viewModel.storageNotice,
                            isDisabled: viewModel.state.isProcessing || viewModel.isClearingCache,
                            onRestorePendingExport: { viewModel.restorePendingExportIfPresent() },
                            onClearCache: { viewModel.clearAllLocalCacheManually() }
                        )

                    case .processing(let fileName, let fileSize, let hostProfile, let progress):
                        PipelineProgressCard(
                            fileName: fileName,
                            fileSize: fileSize,
                            progress: progress,
                            onCancel: { viewModel.cancelProcessing() }
                        )

                        if let hostProfile {
                            HostMetadataCard(profile: hostProfile, isMatched: nil)
                        }

                    case .incompatible(_, let hostProfile, let report):
                        MismatchListCard(
                            report: report,
                            onRetry: { viewModel.openFileImporter() },
                            onReturnHome: { viewModel.returnToHomeKeepingOutput() }
                        )
                        HostMetadataCard(profile: hostProfile, isMatched: false)

                    case .failed(let fileName, let hostProfile, let title, let message, let technicalDetail):
                        FailedSessionCard(
                            fileName: fileName,
                            title: title,
                            message: message,
                            technicalDetail: technicalDetail,
                            onRetry: { viewModel.openFileImporter() },
                            onReturnHome: { viewModel.returnToHomeKeepingOutput() }
                        )
                        if let hostProfile {
                            HostMetadataCard(profile: hostProfile, isMatched: nil)
                        }

                    case .cancelled(let fileName):
                        cancelledCard(fileName: fileName)

                    case .readyToExport(let result, let exportNotice):
                        ExportReadyCard(
                            result: result,
                            exportedFileName: nil,
                            exportNotice: exportNotice,
                            isSavedInAppDocuments: viewModel.isSavedInAppDocuments,
                            savedToAppDocumentsBanner: viewModel.savedToAppDocumentsBanner,
                            existingAppDocumentsFileExists: viewModel.existingAppDocumentsFileExists,
                            isSavingToAppDocuments: viewModel.isSavingToAppDocuments,
                            availableDirectInstallers: viewModel.availableDirectInstallers,
                            directInstallNotice: viewModel.directInstallNotice,
                            isStartingDirectInstall: viewModel.isStartingDirectInstall,
                            onDirectInstall: { viewModel.sendToDirectInstaller($0) },
                            onExport: { viewModel.presentExporter() },
                            onSaveToAppDocuments: { viewModel.saveToAppDocumentsOverwriting() },
                            onShare: { viewModel.presentShareSheet() },
                            onDeleteAndFreeSpace: { viewModel.deleteLocalOutputAndFreeSpace() },
                            onSelectAnother: { viewModel.returnToHomeKeepingOutput() }
                        )
                        HostMetadataCard(profile: result.hostProfile, isMatched: true)

                    case .exported(let result, let exportedFileName):
                        ExportReadyCard(
                            result: result,
                            exportedFileName: exportedFileName,
                            exportNotice: nil,
                            isSavedInAppDocuments: viewModel.isSavedInAppDocuments,
                            savedToAppDocumentsBanner: viewModel.savedToAppDocumentsBanner,
                            existingAppDocumentsFileExists: viewModel.existingAppDocumentsFileExists,
                            isSavingToAppDocuments: viewModel.isSavingToAppDocuments,
                            availableDirectInstallers: viewModel.availableDirectInstallers,
                            directInstallNotice: viewModel.directInstallNotice,
                            isStartingDirectInstall: viewModel.isStartingDirectInstall,
                            onDirectInstall: { viewModel.sendToDirectInstaller($0) },
                            onExport: { viewModel.presentExporter() },
                            onSaveToAppDocuments: { viewModel.saveToAppDocumentsOverwriting() },
                            onShare: { viewModel.presentShareSheet() },
                            onDeleteAndFreeSpace: { viewModel.deleteLocalOutputAndFreeSpace() },
                            onSelectAnother: { viewModel.returnToHomeKeepingOutput() }
                        )
                        HostMetadataCard(profile: result.hostProfile, isMatched: true)
                    }

                    footerNotice
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackgroundView())
            .navigationTitle("AKPatcher")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        isShowingQuickGuide = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "questionmark.circle")
                            Text("指南")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundStyle(AppTheme.brandForeground(for: colorScheme))
                    }
                    .accessibilityLabel("使用指南")
                }
            }
            .sheet(isPresented: $isShowingQuickGuide) {
                QuickGuideSheet()
            }
            .fullScreenCover(item: $viewModel.activeIconCropper) { session in
                IconCropperSheet(
                    session: session,
                    onCancel: { viewModel.cancelIconCropper() },
                    onConfirm: { pngData, sourceData, overlayBadge in
                        viewModel.commitCroppedCustomIcon(
                            pngData: pngData,
                            sourceData: sourceData,
                            overlayBiliBadge: overlayBadge
                        )
                    }
                )
            }
            .onOpenURL { url in
                viewModel.handleIncomingOpenURL(url)
            }
            .task {
                viewModel.performStartupSetup()
            }
            .onChange(of: scenePhase) { newPhase in
                if newPhase == .active {
                    viewModel.refreshAvailableDirectInstallers()
                    viewModel.refreshExistingAppDocumentsStatus()
                }
            }
            .task(id: canCheckForUpdates) {
                if canCheckForUpdates {
                    await checkForUpdates()
                }
            }
        }
    }

    private func cancelledCard(fileName: String) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                IconBadge(systemName: "stop.circle.fill", color: .secondary, size: 42, iconScale: 0.50)
                VStack(alignment: .leading, spacing: 3) {
                    Text("已取消打包")
                        .font(.headline)
                    Text(fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Text("未完成的临时文件已自动清理，你的原游戏包没有受到任何影响。")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(spacing: 10) {
                Button {
                    viewModel.openFileImporter()
                } label: {
                    Label("重新选择砸壳 IPA", systemImage: "doc.badge.plus")
                }
                .buttonStyle(AppPrimaryButtonStyle())

                Button {
                    viewModel.returnToHomeKeepingOutput()
                } label: {
                    Text("返回首页")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            }
        }
        .padding(20)
        .appCard(cornerRadius: 22)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0.2"
    }

    private var appVersionSummary: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "24"
        return "\(appVersion) (Build \(build))"
    }

    private var availableUpdateTag: String? {
        guard let installed = Self.versionComponents(appVersion),
              let latest = Self.versionComponents(latestReleaseTag),
              installed.lexicographicallyPrecedes(latest) else { return nil }
        return latestReleaseTag
    }

    private var canCheckForUpdates: Bool {
        scenePhase == .active && !viewModel.state.isProcessing
    }

    private func checkForUpdates() async {
        let now = Date().timeIntervalSince1970
        guard now < lastUpdateCheck || now - lastUpdateCheck >= 24 * 60 * 60 else { return }

        var request = URLRequest(url: Self.githubLatestReleaseURL, timeoutInterval: 8)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            if (response as? HTTPURLResponse)?.statusCode == 200,
               let release = try? JSONDecoder().decode(GitHubRelease.self, from: data),
               Self.versionComponents(release.tag_name) != nil {
                latestReleaseTag = release.tag_name
            }
        } catch {
            // A failed check leaves the previous result and release link usable.
            guard !Task.isCancelled else { return }
        }
        lastUpdateCheck = now
    }

    private static func versionComponents(_ version: String) -> [Int]? {
        let number = version.hasPrefix("v") ? version.dropFirst() : version[...]
        let parts = number.split(separator: ".", omittingEmptySubsequences: false)
        let values = parts.compactMap { Int($0) }
        guard parts.count == 3, values.count == 3, values.allSatisfy({ $0 >= 0 }) else { return nil }
        return values
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
    }

    private var footerNotice: some View {
        VStack(spacing: 12) {
            if !viewModel.state.isProcessing {
                let updateTag = availableUpdateTag
                let destination = updateTag.map {
                    Self.githubReleasesURL.appendingPathComponent("tag").appendingPathComponent($0)
                } ?? Self.githubReleasesURL
                Link(destination: destination) {
                    HStack(spacing: 12) {
                        IconBadge(systemName: "arrow.down.circle.fill", color: AppTheme.brandCyan, size: 32, iconScale: 0.48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("GitHub 项目与更新")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("当前版本 v\(appVersionSummary)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let updateTag {
                                Text("可更新至 \(updateTag)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.brandCyan)
                            }
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .appCard(cornerRadius: 16)
                }
                .buttonStyle(.plain)
            }

            Text("仅支持砸壳 IPA · 导出后需用巨魔或自签安装 · 打包过程全程离线")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
        .padding(.bottom, 18)
    }
}

private struct FailedSessionCard: View {
    let fileName: String
    let title: String
    let message: String
    let technicalDetail: String
    let onRetry: () -> Void
    let onReturnHome: () -> Void

    @State private var showErrorTechnicalDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(systemName: "xmark.octagon.fill", color: .red, size: 42, iconScale: 0.50)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                    Text(fileName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            DisclosureGroup("查看技术诊断详情", isExpanded: $showErrorTechnicalDetails) {
                Text(technicalDetail)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(.tertiarySystemFill).opacity(0.75))
                    )
                    .padding(.top, 6)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)

            VStack(spacing: 10) {
                Button(action: onRetry) {
                    Label("重新选择砸壳 IPA", systemImage: "doc.badge.plus")
                }
                .buttonStyle(AppPrimaryButtonStyle())

                Button(action: onReturnHome) {
                    Text("返回首页")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            }
        }
        .padding(20)
        .appCard(cornerRadius: 22)
    }
}
