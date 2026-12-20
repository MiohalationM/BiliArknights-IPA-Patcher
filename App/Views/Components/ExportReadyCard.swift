import IPAPatcherCore
import SwiftUI

struct ExportReadyCard: View {
    let result: PatchExecutionResult
    let exportedFileName: String?
    let exportNotice: String?
    let isSavedInAppDocuments: Bool
    let savedToAppDocumentsBanner: String?
    let existingAppDocumentsFileExists: Bool
    let isSavingToAppDocuments: Bool
    let availableDirectInstallers: [DirectInstallerTarget]
    let directInstallNotice: String?
    let isStartingDirectInstall: Bool
    let onDirectInstall: (DirectInstallerTarget) -> Void
    let onExport: () -> Void
    let onSaveToAppDocuments: () -> Void
    let onShare: () -> Void
    let onDeleteAndFreeSpace: () -> Void
    let onSelectAnother: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var showDeleteConfirmation = false
    @State private var showTechnicalSummary = false

    private var allDirectInstallers: [DirectInstallerTarget] {
        availableDirectInstallers + [.trollStore]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Success header
            HStack(alignment: .center, spacing: 12) {
                IconBadge(
                    systemName: exportedFileName != nil ? "checkmark.circle.fill" : "checkmark.seal.fill",
                    color: .green,
                    size: 44,
                    iconScale: 0.52
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(exportedFileName != nil ? "已保存到「文件」" : "打包完成")
                            .font(.headline)
                        adaptationBadge
                        if result.pureChannelOnly {
                            StatusPill(text: "纯净切服", color: .teal)
                        }
                        if result.isRepatchOfSelfPatchedIPA {
                            StatusPill(text: "二次修补", color: AppTheme.brandCyan)
                        }
                    }
                    Text(
                        isSavedInAppDocuments
                            ? "已移入「我的 iPhone → AKPatcher」目录，本地暂存空间已释放。"
                            : (result.isRepatchOfSelfPatchedIPA
                               ? "已基于本工具修补包完成无损更新与完整性校验，可直接覆盖安装。"
                               : "安装包已通过完整性校验，安全暂存在本机。")
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }

            // Exported confirmation / direct install notice / warning notice
            if let directInstallNotice {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .foregroundStyle(AppTheme.brandCyan)
                        .padding(.top, 1)
                    Text(directInstallNotice)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.brandCyan.opacity(0.12))
                )
            }

            if let savedToAppDocumentsBanner {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .padding(.top, 1)
                    Text(savedToAppDocumentsBanner)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.green)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.green.opacity(0.12))
                )
            } else if let exportedFileName {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("已保存为：\(exportedFileName)")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.green)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.green.opacity(0.12))
                )
            } else if let exportNotice {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.orange)
                    Text(exportNotice)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.orange.opacity(0.12))
                )
            }

            // Scannable 2-line player next-step callout
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: result.pureChannelOnly ? "shield.lefthalf.filled" : "hand.tap.fill")
                    .font(.subheadline)
                    .foregroundStyle(
                        result.pureChannelOnly
                            ? AppTheme.pureForeground(for: colorScheme)
                            : AppTheme.brandForeground(for: colorScheme)
                    )
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text(result.pureChannelOnly ? "纯净切服模式已生效" : "安装后如何使用？")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(
                        result.pureChannelOnly
                            ? "• 仅在登录页显示极简切服标签，进入游戏后彻底隐身。\n• 局内无悬浮条、不改动画面与声音；需要控制台时随时导回无损切换。"
                            : "• 登录页轻点悬浮标签可切 B 服 / 官服与一键换号。\n• 进游戏后收起为侧边纯白微条，随时调 120Hz、静音与黑屏 30Hz 挂机。"
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        (result.pureChannelOnly ? Color.teal : AppTheme.brandCyan)
                            .opacity(colorScheme == .dark ? 0.14 : 0.08)
                    )
            )

            // Clean 2x2 Key Metrics Grid
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                statTile(icon: "internaldrive", title: "安装包大小", value: formattedBytes(result.outputBytes))
                statTile(icon: "clock", title: "处理耗时", value: String(format: "%.1f 秒", result.durationSeconds))
                statTile(icon: "tag", title: "游戏版本", value: result.hostProfile.version)
                statTile(icon: "app.badge", title: "桌面图标", value: iconModeLabel)
            }

            // Collapsible technical packaging details
            DisclosureGroup("查看打包详情", isExpanded: $showTechnicalSummary) {
                VStack(spacing: 8) {
                    metricRow("输出文件名", value: result.suggestedExportFilename, monospaced: true)
                    metricRow("输出包名", value: result.outputBundleID, monospaced: true)
                    metricRow("运行模式", value: result.pureChannelOnly ? "纯净切服（仅登录切服，局内原版体验）" : "完整增强（控制台 + 高刷/挂机）")
                    if let displayName = result.outputDisplayName {
                        metricRow("桌面名称", value: displayName)
                    }
                    if result.enabledIPadMultitasking {
                        metricRow("iPad 多任务", value: "已解锁分屏与台前调度")
                    }
                    metricRow("完整版本", value: "\(result.hostProfile.version) (Build \(result.hostProfile.build))", monospaced: true)
                    if result.isRepatchOfSelfPatchedIPA {
                        metricRow("修补模式", value: "本工具修补包二次更新（原版本 \(result.previousPackagingRevision ?? "未知")）")
                    }
                    metricRow("适配方式", value: result.adaptationMode.detailTitle)
                    metricRow("补丁版本", value: result.revision, monospaced: true)
                    metricRow(
                        "文件改动",
                        value: "保留 \(result.preservedSourceFiles) · 更新 \(result.modifiedEntries.count) · 新增 \(result.addedEntries.count)"
                    )
                }
                .padding(.top, 8)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)

            // Clear 1-Primary + Compact Secondary Export & Direct Install Hierarchy
            VStack(spacing: 10) {
                if !isSavedInAppDocuments {
                    Button(action: onSaveToAppDocuments) {
                        HStack(spacing: 8) {
                            if isSavingToAppDocuments {
                                ProgressView().controlSize(.mini).tint(.white)
                            } else {
                                Image(systemName: existingAppDocumentsFileExists
                                      ? "arrow.triangle.2.circlepath.doc.on.clipboard"
                                      : "folder.badge.plus")
                            }
                            Text(
                                existingAppDocumentsFileExists
                                    ? "覆盖保存到『AKPatcher』目录"
                                    : "保存到『AKPatcher』目录（省空间）"
                            )
                        }
                    }
                    .buttonStyle(AppPrimaryButtonStyle())
                    .disabled(isSavingToAppDocuments)

                    Text(
                        existingAppDocumentsFileExists
                            ? "将原地覆盖「我的 iPhone → AKPatcher」中的同名包并自动释放暂存。"
                            : "直接移入「我的 iPhone → AKPatcher」并清空暂存，不留重复副本。"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 10) {
                        Button(action: onExport) {
                            Label(
                                exportedFileName != nil ? "再次另存" : "另存到「文件」",
                                systemImage: "square.and.arrow.up"
                            )
                        }
                        .buttonStyle(AppSecondaryButtonStyle(tint: AppTheme.brandCyan, compact: true))
                        .disabled(isSavingToAppDocuments)

                        Button(action: onShare) {
                            Label("分享 / 隔空投送", systemImage: "paperplane")
                        }
                        .buttonStyle(AppSecondaryButtonStyle(tint: AppTheme.brandCyan, compact: true))
                        .disabled(isSavingToAppDocuments)
                    }
                } else {
                    Button(action: onExport) {
                        Label("另存副本到「文件」（自选位置）", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(AppPrimaryButtonStyle())
                    .disabled(isSavingToAppDocuments)

                    Button(action: onShare) {
                        Label("分享 / 隔空投送（LiveContainer / Sideloadly）", systemImage: "paperplane")
                    }
                    .buttonStyle(AppSecondaryButtonStyle(tint: AppTheme.brandCyan, compact: true))
                    .disabled(isSavingToAppDocuments)
                }

                // Compact local loopback direct installers (SideStore / AltStore / TrollStore)
                VStack(alignment: .leading, spacing: 7) {
                    Text("本机离线直装")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)

                    if allDirectInstallers.count == 2 {
                        HStack(spacing: 10) {
                            ForEach(allDirectInstallers) { target in
                                directInstallButton(for: target)
                            }
                        }
                    } else {
                        ForEach(allDirectInstallers) { target in
                            directInstallButton(for: target)
                        }
                    }

                    Text("使用 TrollStore 直装需先在其设置中开启 URL Scheme。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Divider().padding(.top, 2)

                // Quiet bottom utility row (cache cleanup + return home)
                HStack(spacing: 12) {
                    if !isSavedInAppDocuments {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("清理暂存（\(formattedBytes(result.outputBytes))）", systemImage: "trash")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.red)
                                .padding(.vertical, 6)
                        }
                        .disabled(isSavingToAppDocuments)

                        Spacer(minLength: 8)
                    } else {
                        Spacer(minLength: 0)
                    }

                    Button(action: onSelectAnother) {
                        Text("返回首页")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    }
                    .disabled(isSavingToAppDocuments)

                    if isSavedInAppDocuments {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(20)
        .appCard(cornerRadius: 22)
        .alert(
            "清理本地暂存文件？",
            isPresented: $showDeleteConfirmation
        ) {
            Button("确认清理（释放 \(formattedBytes(result.outputBytes))）", role: .destructive) {
                onDeleteAndFreeSpace()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(exportedFileName != nil
                ? "你已将安装包保存到「文件」。清理本地暂存不会影响已导出的文件，也不会改动原游戏包。"
                : "请确认已安装完成或已导出备份。如果现在清理，下次需要重新打包。")
        }
    }

    private func directInstallButton(for target: DirectInstallerTarget) -> some View {
        Button {
            onDirectInstall(target)
        } label: {
            HStack(spacing: 6) {
                if isStartingDirectInstall {
                    ProgressView().controlSize(.mini).tint(AppTheme.brandForeground(for: colorScheme))
                } else {
                    Image(systemName: target.systemImage)
                }
                Text(target.actionTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .buttonStyle(AppSecondaryButtonStyle(tint: AppTheme.brandCyan, compact: true))
        .disabled(isStartingDirectInstall || isSavingToAppDocuments)
    }

    private var iconModeLabel: String {
        switch result.iconMode {
        case .biliBadge: return "B 服图标"
        case .original: return "保留原版"
        case .customImage: return "自定义"
        }
    }

    private var adaptationBadge: some View {
        let color: Color = {
            switch result.adaptationMode {
            case .builtInVerified: return .green
            case .manualCustomProfile: return AppTheme.brandCyan
            case .autoResolved: return .indigo
            }
        }()
        return StatusPill(text: result.adaptationMode.badgeTitle, color: color)
    }

    private func statTile(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemFill).opacity(0.75))
        )
    }

    private func metricRow(_ label: String, value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            Text(value)
                .font(monospaced ? .caption.monospaced() : .caption.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private func formattedBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(bytes, UInt64(Int64.max))), countStyle: .file)
    }
}
