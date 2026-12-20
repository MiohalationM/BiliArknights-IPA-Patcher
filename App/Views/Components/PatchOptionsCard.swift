import IPAPatcherCore
import PhotosUI
import SwiftUI
import UIKit

struct PatchOptionsCard: View {
    @ObservedObject var presetStore: PackagingPresetStore
    let customIconErrorNotice: String?
    let isProcessingCustomIcon: Bool
    let onImportIconFromFiles: () -> Void
    let onSelectPhotoItem: (PhotosPickerItem) -> Void
    let onRecropCustomIcon: () -> Void
    let onCustomIconError: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isCustomizationExpanded = false
    @State private var isShowingCreatePresetAlert = false
    @State private var isShowingRenamePresetAlert = false
    @State private var presetNameDraft = ""

    private var preset: PackagingPreset {
        presetStore.activePreset
    }

    private var customIconImage: UIImage? {
        presetStore.customIconImage(for: preset)
    }

    private var hasCustomIcon: Bool {
        customIconImage != nil
    }

    private var hasCustomizationValidationIssue: Bool {
        !preset.isBundleIDValid
            || !preset.isDisplayNameValid
            || (preset.iconMode == .customImage && !hasCustomIcon)
            || customIconErrorNotice != nil
    }

    private var effectiveCustomizationExpanded: Bool {
        isCustomizationExpanded || hasCustomizationValidationIssue
    }

    private var brandTint: Color {
        AppTheme.brandForeground(for: colorScheme)
    }

    private var pureTint: Color {
        AppTheme.pureForeground(for: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header + Preset Strip
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text("打包方案与定制")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !preset.isBuiltIn {
                        HStack(spacing: 12) {
                            Button("重命名") {
                                presetNameDraft = preset.name
                                isShowingRenamePresetAlert = true
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(brandTint)

                            Button("删除") {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    _ = presetStore.deletePreset(id: preset.id)
                                }
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                        }
                    } else if preset.isModifiedFromBuiltInDefault {
                        Button("还原默认") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                presetStore.resetBuiltInPresetToDefault(id: preset.id)
                            }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(brandTint)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presetStore.presets) { item in
                            let isActive = (item.id == presetStore.activePresetID)
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    presetStore.selectPreset(id: item.id)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    if isActive {
                                        Circle()
                                            .fill(brandTint)
                                            .frame(width: 6, height: 6)
                                    }
                                    Text(item.name)
                                        .font(.caption.weight(isActive ? .semibold : .medium))
                                        .foregroundStyle(isActive ? brandTint : .primary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(
                                            isActive
                                                ? AppTheme.brandCyan.opacity(colorScheme == .dark ? 0.20 : 0.11)
                                                : Color(.tertiarySystemFill).opacity(0.8)
                                        )
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(
                                                    isActive ? brandTint.opacity(0.55) : Color.clear,
                                                    lineWidth: 1.1
                                                )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            presetNameDraft = ""
                            isShowingCreatePresetAlert = true
                        } label: {
                            Label("新建", systemImage: "plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(brandTint)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(AppTheme.brandCyan.opacity(colorScheme == .dark ? 0.14 : 0.08))
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(brandTint.opacity(0.32), lineWidth: 1)
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 1)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)

            // Live Home Screen Preview Card
            homeScreenPreviewBanner
                .padding(.horizontal, 18)
                .padding(.bottom, 14)

            // Primary Runtime Mode Switcher (Full Enhanced vs Pure Channel-Only)
            runtimeModeSection
                .padding(.horizontal, 18)
                .padding(.bottom, 14)

            Divider().padding(.horizontal, 18)

            // Progressive Disclosure: Appearance & Advanced Compatibility
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    isCustomizationExpanded.toggle()
                }
            } label: {
                HStack(spacing: 11) {
                    IconBadge(systemName: "slider.horizontal.3", color: AppTheme.brandCyan, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("外观与进阶定制")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            if hasCustomizationValidationIssue {
                                StatusPill(text: "待完善", color: .orange)
                            }
                        }
                        Text(preset.customizationSummaryText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(effectiveCustomizationExpanded ? 180 : 0))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if effectiveCustomizationExpanded {
                Divider().padding(.horizontal, 18)

                VStack(alignment: .leading, spacing: 14) {
                    iconSelectorSection
                    displayNameSection
                    bundleIDSection
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Divider().padding(.horizontal, 18)

                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: binding(\.enableIPadMultitasking)) {
                        HStack(alignment: .top, spacing: 10) {
                            IconBadge(systemName: "rectangle.split.2x1", color: AppTheme.brandCyan, size: 30)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("解锁 iPad 分屏与台前调度")
                                    .font(.subheadline.weight(.semibold))
                                Text("允许 iPad 多任务分屏或自由缩放窗口，边看攻略边抄作业。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Toggle(isOn: binding(\.sideloadlyCompatibility)) {
                        HStack(alignment: .top, spacing: 10) {
                            IconBadge(systemName: "wrench.and.screwdriver", color: AppTheme.brandCyan, size: 30)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Sideloadly 兼容")
                                    .font(.subheadline.weight(.semibold))
                                Text("使用 Sideloadly 签名若遇到安装失败或闪退可开启。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
        }
        .appCard(cornerRadius: 20)
        .onChange(of: selectedPhotoItem) { newItem in
            guard let newItem else { return }
            selectedPhotoItem = nil
            onSelectPhotoItem(newItem)
        }
        .alert("新建打包方案", isPresented: $isShowingCreatePresetAlert) {
            TextField("例如：B服小号 / iPad大屏（留空自动命名）", text: $presetNameDraft)
            Button("取消", role: .cancel) {}
            Button("创建") {
                presetStore.createCustomPresetFromActive(named: presetNameDraft)
            }
        } message: {
            Text("将复制当前设置作为新方案，方便不同账号或设备一键切换。")
        }
        .alert("重命名方案", isPresented: $isShowingRenamePresetAlert) {
            TextField("输入新名称", text: $presetNameDraft)
            Button("取消", role: .cancel) {}
            Button("保存") {
                presetStore.renamePreset(id: preset.id, to: presetNameDraft)
            }
        }
    }

    // MARK: - Runtime Mode Selector (Full Enhanced vs. Pure Channel-Only)

    private var runtimeModeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("运行模式")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                runtimeModeChip(
                    title: "完整增强",
                    subtitle: "高刷 · 30Hz黑屏 · 控制台",
                    icon: "sparkles",
                    isPure: false
                )
                runtimeModeChip(
                    title: "纯净切服",
                    subtitle: "仅登录页切服 · 局内原版体验",
                    icon: "shield.lefthalf.filled",
                    isPure: true
                )
            }

            Text(
                preset.pureChannelOnly
                    ? "进入游戏后彻底隐身，不改动画面、帧率与声音，完全保持原版体验；随时可导回无损切回增强模式。"
                    : "默认解锁 ProMotion 高刷，局内侧边纯白微条可随时调 120Hz、混音、静音与黑屏 30Hz 挂机。"
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
        }
    }

    private func runtimeModeChip(
        title: String,
        subtitle: String,
        icon: String,
        isPure: Bool
    ) -> some View {
        let isSelected = (preset.pureChannelOnly == isPure)
        let activeBase: Color = isPure ? .teal : AppTheme.brandCyan
        let activeFg: Color = isPure ? pureTint : brandTint

        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                presetStore.updateActivePreset { $0.pureChannelOnly = isPure }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? activeFg : .secondary)
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? activeFg : .primary)
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(activeFg)
                    }
                }
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isSelected
                            ? activeBase.opacity(colorScheme == .dark ? 0.18 : 0.10)
                            : Color(.tertiarySystemFill).opacity(0.65)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isSelected ? activeFg.opacity(0.55) : Color.clear,
                                lineWidth: 1.2
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Home Screen Live Preview

    private var homeScreenPreviewBanner: some View {
        HStack(spacing: 14) {
            VStack(spacing: 5) {
                homeScreenIconView(size: 56)
                Text(preset.effectiveDisplayNamePreview)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(maxWidth: 74)
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("桌面效果预览")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    if preset.pureChannelOnly {
                        StatusPill(text: "纯净切服", color: .teal)
                    }
                    if preset.enableIPadMultitasking {
                        StatusPill(text: "iPad分屏", color: .indigo)
                    }
                }

                Text(preset.effectiveBundleIDDisplay)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(iconSummaryText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    colorScheme == .dark
                        ? Color.white.opacity(0.05)
                        : Color(.tertiarySystemFill).opacity(0.60)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05),
                            lineWidth: 0.75
                        )
                )
        )
    }

    private var iconSummaryText: String {
        switch preset.iconMode {
        case .biliBadge:
            return "内置带「B」角标图标 · 一眼区分官服"
        case .original:
            return "保留宿主原版桌面图标"
        case .customImage:
            if isProcessingCustomIcon {
                return "正在处理并裁切自定义图标…"
            }
            if hasCustomIcon {
                return preset.overlayBiliBadgeOnCustomIcon
                    ? "自定义图标（已叠加右下角 B 角标）"
                    : "自定义图标（已可视化裁切生成全套图标）"
            }
            return "请选择一张图片并可视化裁切为桌面图标"
        }
    }

    @ViewBuilder
    private func homeScreenIconView(size: CGFloat) -> some View {
        let radius = size * 0.23
        ZStack(alignment: .bottomTrailing) {
            Group {
                if preset.iconMode == .customImage,
                   let uiImage = customIconImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    LinearGradient(
                        colors: [AppTheme.brandNavyStart, AppTheme.brandNavyEnd],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay(
                        Image(systemName: preset.iconMode == .customImage ? "photo.badge.plus" : "gamecontroller.fill")
                            .font(.system(size: size * 0.38, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                    )
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 6, y: 3)

            let showBadge = (preset.iconMode == .biliBadge) ||
                (preset.iconMode == .customImage && preset.overlayBiliBadgeOnCustomIcon && hasCustomIcon)
            if showBadge {
                let badgeSize = size * 0.34
                Text("B")
                    .font(.system(size: badgeSize * 0.62, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(
                        RoundedRectangle(cornerRadius: badgeSize * 0.28, style: .continuous)
                            .fill(AppTheme.brandCyan)
                            .overlay(
                                RoundedRectangle(cornerRadius: badgeSize * 0.28, style: .continuous)
                                    .strokeBorder(Color(red: 0.055, green: 0.075, blue: 0.11), lineWidth: 1.2)
                            )
                    )
                    .padding(size * 0.06)
            }
        }
    }

    // MARK: - Section 1: Icon Selector

    private var iconSelectorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconBadge(systemName: "app.badge", color: AppTheme.brandCyan, size: 30)
                Text("桌面图标")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if preset.iconMode == .customImage && hasCustomIcon && !isProcessingCustomIcon {
                    HStack(spacing: 12) {
                        Button("调整裁切") {
                            onRecropCustomIcon()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(brandTint)

                        Button("清除图片") {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                presetStore.clearCustomIcon()
                            }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.red)
                    }
                }
            }

            HStack(spacing: 8) {
                iconModeChip(title: "B 服图标", icon: "sparkles", mode: .biliBadge)
                iconModeChip(title: "保留原版", icon: "square", mode: .original)
                iconModeChip(title: "自定义", icon: "photo", mode: .customImage)
            }

            if preset.iconMode == .customImage {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label("从相册选图", systemImage: "photo.on.rectangle")
                        }
                        .buttonStyle(AppSecondaryButtonStyle(tint: AppTheme.brandCyan, compact: true))
                        .disabled(isProcessingCustomIcon)

                        Button(action: onImportIconFromFiles) {
                            Label("从文件选图", systemImage: "folder")
                        }
                        .buttonStyle(AppSecondaryButtonStyle(tint: AppTheme.brandCyan, compact: true))
                        .disabled(isProcessingCustomIcon)
                    }

                    if hasCustomIcon && !isProcessingCustomIcon {
                        Button(action: onRecropCustomIcon) {
                            Label("可视化裁切 / 调整取景框", systemImage: "crop")
                        }
                        .buttonStyle(AppSecondaryButtonStyle(tint: AppTheme.brandCyan, compact: true))
                    }

                    if isProcessingCustomIcon {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在载入图片…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle("在自定义图标右下角叠加「B」角标", isOn: binding(\.overlayBiliBadgeOnCustomIcon))
                        .font(.caption)

                    if let customIconErrorNotice {
                        Text(customIconErrorNotice)
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if !hasCustomIcon && !isProcessingCustomIcon {
                        Text("支持 PNG / JPEG / HEIC，选图后可自由拖动与双指缩放裁切为正方形图标。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(.tertiarySystemFill).opacity(0.65))
                )
            }
        }
    }

    private func iconModeChip(title: String, icon: String, mode: PatchIconMode) -> some View {
        let isSelected = (preset.iconMode == mode)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                presetStore.updateActivePreset { preset in
                    if mode == .customImage && preset.iconMode != .customImage && preset.customIconFileName == nil {
                        preset.overlayBiliBadgeOnCustomIcon = false
                    }
                    preset.iconMode = mode
                }
            }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isSelected ? brandTint : .secondary)
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isSelected
                            ? AppTheme.brandCyan.opacity(colorScheme == .dark ? 0.18 : 0.10)
                            : Color(.tertiarySystemFill).opacity(0.65)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isSelected ? brandTint.opacity(0.55) : Color.clear,
                                lineWidth: 1.3
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Section 2: Display Name

    private var displayNameSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                IconBadge(systemName: "textformat", color: AppTheme.brandCyan, size: 30)
                Text("桌面显示名称")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !preset.customDisplayName.isEmpty {
                    Button("恢复默认") {
                        presetStore.updateActivePreset { $0.customDisplayName = "" }
                    }
                    .font(.caption)
                    .foregroundStyle(brandTint)
                }
            }

            TextField("默认：明日方舟（可填如 明日方舟B / 方舟小号）", text: binding(\.customDisplayName))
                .textFieldStyle(.roundedBorder)
                .font(.subheadline)
                .submitLabel(.done)

            if !preset.isDisplayNameValid {
                Text("名称长度不能超过 64 个字符，且不能包含斜杠（/ 或 \\）或控制字符。")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    // MARK: - Section 3: Bundle ID

    private var bundleIDSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IconBadge(systemName: "shippingbox", color: AppTheme.brandCyan, size: 30)
                Text("应用包名")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Picker("应用包名", selection: binding(\.outputBundleIDMode)) {
                    ForEach(OutputBundleIDMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            switch preset.outputBundleIDMode {
            case .original:
                Text("沿用官服原包名（默认），可直接覆盖更新旧版 B 服；如需与官服双开共存，可切换方案或改为「与官服共存」。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .coexist:
                VStack(alignment: .leading, spacing: 3) {
                    Text(PatchOptions.coexistenceBundleID)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text("使用独立包名，可与 App Store 官服同时安装共存。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .custom:
                TextField("例如 com.example.arknights.bili", text: binding(\.customOutputBundleID))
                    .accessibilityLabel("自定义应用包名")
                    .textFieldStyle(.roundedBorder)
                    .font(.subheadline.monospaced())
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                if !preset.isBundleIDValid {
                    let isEmpty = preset.trimmedCustomBundleID.isEmpty
                    Text(isEmpty
                         ? "请填写至少两段的包名，例如 com.example.arknights.bili。"
                         : "包名格式有误：需类似 com.example.arknights.bili，至少两段，仅支持英文字母、数字、连字符和英文句点。")
                        .font(.caption)
                        .foregroundStyle(isEmpty ? Color.secondary : Color.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<PackagingPreset, T>) -> Binding<T> {
        Binding(
            get: { presetStore.activePreset[keyPath: keyPath] },
            set: { newValue in
                presetStore.updateActivePreset { preset in
                    preset[keyPath: keyPath] = newValue
                }
            }
        )
    }
}
