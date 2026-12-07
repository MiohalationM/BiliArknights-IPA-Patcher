import IPAPatcherCore
import SwiftUI

struct PatchOptionsCard: View {
    @Binding var applyCustomBiliIcons: Bool
    @Binding var outputBundleIDMode: OutputBundleIDMode
    @Binding var customOutputBundleID: String
    @Binding var sideloadlyCompatibility: Bool
    let isBundleIDValid: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("打包设置")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 10)

            // Visual App Icon Selector
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    IconBadge(systemName: "app.badge", color: AppTheme.brandCyan, size: 30)
                    Text("桌面图标")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }

                HStack(spacing: 10) {
                    iconChoiceTile(
                        title: "B 服图标",
                        subtitle: "默认推荐",
                        showBiliBadge: true,
                        isSelected: applyCustomBiliIcons
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            applyCustomBiliIcons = true
                        }
                    }

                    iconChoiceTile(
                        title: "保留原版",
                        subtitle: "维持原图标",
                        showBiliBadge: false,
                        isSelected: !applyCustomBiliIcons
                    ) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            applyCustomBiliIcons = false
                        }
                    }
                }

                Text(applyCustomBiliIcons
                     ? "桌面显示带「B」角标的新图标，方便和官服区分"
                     : "保留游戏原本的桌面图标，不做额外修改")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)

            Divider()
                .padding(.horizontal, 18)

            bundleIDSettings
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

            Divider()
                .padding(.horizontal, 18)

            Toggle(isOn: $sideloadlyCompatibility) {
                HStack(alignment: .top, spacing: 10) {
                    IconBadge(systemName: "wrench.and.screwdriver", color: AppTheme.brandCyan, size: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sideloadly 兼容")
                            .font(.subheadline.weight(.semibold))
                        Text("用 Sideloadly v0.80 签名时，遇到安装失败或打不开可开启。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .appCard(cornerRadius: 20)
    }

    private var bundleIDSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IconBadge(systemName: "shippingbox", color: AppTheme.brandCyan, size: 30)
                Text("应用包名")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Picker("应用包名", selection: $outputBundleIDMode) {
                    ForEach(OutputBundleIDMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }

            switch outputBundleIDMode {
            case .original:
                Text("沿用官服原包名（默认），可直接覆盖更新旧版 B 服；如需与官服共存，请切换为「与官服共存」。")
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
                TextField("例如 com.example.arknights.bili", text: $customOutputBundleID)
                    .accessibilityLabel("自定义应用包名")
                    .textFieldStyle(.roundedBorder)
                    .font(.subheadline.monospaced())
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                if !isBundleIDValid {
                    let isEmpty = customOutputBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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

    private func iconChoiceTile(
        title: String,
        subtitle: String,
        showBiliBadge: Bool,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                miniIconPreview(showBiliBadge: showBiliBadge)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 2)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isSelected ? AppTheme.brandCyan : Color(.tertiaryLabel))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        isSelected
                            ? AppTheme.brandCyan.opacity(colorScheme == .dark ? 0.16 : 0.09)
                            : Color(.tertiarySystemFill).opacity(0.65)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(
                                isSelected ? AppTheme.brandCyan.opacity(0.65) : Color.clear,
                                lineWidth: 1.4
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func miniIconPreview(showBiliBadge: Bool) -> some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [AppTheme.brandNavyStart, AppTheme.brandNavyEnd],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 34, height: 34)
                .overlay(
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                )

            if showBiliBadge {
                Text("B")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 15, height: 15)
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(AppTheme.brandCyan)
                    )
                    .offset(x: 3, y: 3)
            }
        }
        .padding(.trailing, showBiliBadge ? 2 : 0)
    }
}
