import IPAPatcherCore
import SwiftUI

struct HeroActionCard: View {
    let builtInKit: VerifiedPatchKit?
    let builtInKitError: String?
    let isCheckingKit: Bool
    let canStartPatch: Bool
    let activePresetName: String
    let isPureChannelOnly: Bool
    let onSelectIPA: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Brand header
            HStack(alignment: .center, spacing: 14) {
                RhodesEmblemIcon(size: 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Arknights+ 增强补丁")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                    Text("官服高刷与 B 服通用 · 全程离线不改原包")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }

            // Readiness status pill
            HStack(spacing: 8) {
                if isCheckingKit {
                    ProgressView()
                        .controlSize(.mini)
                    Text("正在准备内置补丁组件…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                } else if builtInKit != nil {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 7, height: 7)
                    Text("补丁就绪 · 支持原版砸壳包或已修补包无损二次更新")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                } else if let err = builtInKitError {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text("补丁组件异常：\(err)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color.white.opacity(0.06)
                            : AppTheme.brandCyan.opacity(0.07)
                    )
            )

            // Primary CTA + active preset/mode context confirmation
            VStack(spacing: 10) {
                Button(action: onSelectIPA) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.badge.plus")
                            .font(.body.weight(.semibold))
                        Text("选择砸壳 IPA")
                    }
                }
                .buttonStyle(AppPrimaryButtonStyle())
                .disabled(builtInKitError != nil || !canStartPatch)

                HStack(spacing: 6) {
                    Text("当前生效")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(activePresetName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    StatusPill(
                        text: isPureChannelOnly ? "纯净切服" : "完整增强",
                        color: isPureChannelOnly ? .teal : AppTheme.brandCyan
                    )
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(18)
        .appCard(cornerRadius: 22)
    }
}
