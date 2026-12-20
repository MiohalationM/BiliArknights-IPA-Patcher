import SwiftUI

struct QuickGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Header summary banner
                    HStack(spacing: 14) {
                        RhodesEmblemIcon(size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("四步上手玩 B 服")
                                .font(.headline)
                            Text("全程在手机本地离线完成，不上传文件，也不会改动原游戏包。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .appCard(cornerRadius: 18)

                    // Step-by-step walkthrough
                    VStack(alignment: .leading, spacing: 0) {
                        Text("使用步骤")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                            .padding(.top, 14)
                            .padding(.bottom, 10)

                        stepRow(
                            number: "1",
                            icon: "doc.zipper",
                            color: AppTheme.brandCyan,
                            title: "准备官服「砸壳 IPA」",
                            detail: "提前准备好《明日方舟》国服官方的已砸壳 .ipa 安装包（App Store 直接提取的加密包未砸壳，无法直接打补丁）。"
                        )
                        Divider().padding(.leading, 62)

                        stepRow(
                            number: "2",
                            icon: "sparkles",
                            color: .indigo,
                            title: "在首页选择并等待打包",
                            detail: "点击首页「选择砸壳 IPA」，工具会自动完成检查并打入 B 服登录补丁。2.8 GB 左右的安装包通常十几秒即可完成。"
                        )
                        Divider().padding(.leading, 62)

                        stepRow(
                            number: "3",
                            icon: "square.and.arrow.up",
                            color: .green,
                            title: "导出、分享或本机直装",
                            detail: "打包完成后可保存到「文件」或通过系统分享 / 隔空投送安装（支持 LiveContainer / Sideloadly 等），也可通过本机回环直发 TrollStore（需已开启 URL Scheme）/ SideStore / AltStore。"
                        )
                        Divider().padding(.leading, 62)

                        stepRow(
                            number: "4",
                            icon: "hand.tap.fill",
                            color: .orange,
                            title: "游戏内极简悬浮控制台",
                            detail: "登录页点击悬浮标签可切 B 服 / 官服与一键换号；进入游戏后默认切换为侧边极细白条（静置自动淡隐贴边），点击可免重签调节 120Hz、后台混音、独立静音与黑屏挂机，也支持一键临时隐藏并用顶部正中 3 连点或三指长按呼出。"
                        )
                    }
                    .appCard(cornerRadius: 18)

                    // Common Questions
                    VStack(alignment: .leading, spacing: 0) {
                        Text("常见问题")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                            .padding(.top, 14)
                            .padding(.bottom, 10)

                        faqRow(
                            question: "提示「这个 IPA 还没砸壳」怎么办？",
                            answer: "说明当前文件仍带有苹果加密保护。本工具不负责砸壳，请从可信来源重新获取已砸壳的官服 IPA 后再导入。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "游戏后续更新版本了还能用吗？",
                            answer: "工具内置了新版自动适配引擎，游戏更新后通常可直接导入新版砸壳 IPA 自动完成适配；如遇重大改版导致自动适配未通过，可等待工具发布新版本更新。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "B 服安装包和官服可以同时装在手机上吗？",
                            answer: "可以。在首页「打包方案与定制」直接切换为「官B双开共存」（或新建自定义方案），还可以自由修改桌面显示名称和挑选任意相册图片作为桌面图标（可选叠加右下角 B 角标）。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "手机里只留一份修补好的 IPA，还能改图标或升级补丁吗？",
                            answer: "可以。同游戏版本下可直接选择本工具已修补过的 IPA 进行二次修补，工具会自动验证未被第三方篡改，并无损更新最新补丁底座、图标、桌面名、包名或 iPad 分屏开关。仅当游戏本体大版本更新时才需要新的官服砸壳包。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "只想安静登 B 服，不想要高刷和局内悬浮条怎么办？",
                            answer: "选包前在首页将运行模式切为「纯净切服」即可。该模式仅保留登录页的极简切服与换号弹窗，进入游戏后彻底隐身，不改动画面、帧率与声音，完全保持原版体验；以后想开增强控制台，把已修补包导回重打即可无损切换。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "怎么隐藏局内侧边白条，隐藏后怎么再呼出？",
                            answer: "进入游戏后默认在侧边保留一根极细纯白微条（静置 3.5 秒自动淡隐贴边）。点击控制台右上角眼睛图标可临时隐藏 15 分钟 / 1 小时 / 本次启动，或在「面板诊断」切换入口样式；隐藏后可通过「顶部正中连点 3 下」（可切换为左上→右上，且始终兼容三指长按 0.75 秒）随时呼出。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "用 Sideloadly 签名安装后无图标或打不开怎么办？",
                            answer: "Sideloadly v0.80 在特定 Info.plist 对象数边界下可能导致应用无法打开。请在选择 IPA 前打开首页「打包方案与定制」中的「Sideloadly 兼容」，再签名安装新导出的 IPA。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "怎么导出才最省空间、不会堆出好几个重复 IPA？",
                            answer: "同游戏版本与同包名下导出文件名固定不变。点击「保存到『AKPatcher』目录（省空间）」可直接移入系统文件 App 的「我的 iPhone → AKPatcher」并立即释放暂存，下次二次修补时会自动原地覆盖；如需存到 iCloud 或自定义目录保留多份，点击「导出到「文件」（自选位置）」即可。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "为什么游戏内无法充值？",
                            answer: "为了防止误触官服苹果内购通道导致掉单，补丁版已禁用游戏内充值入口，如需充值请前往 B 站官方渠道或安卓端操作。"
                        )
                        Divider().padding(.leading, 18)

                        faqRow(
                            question: "打包完占用了 2~3 GB 空间怎么清理？",
                            answer: "导出并确认安装成功后，回到本工具点击「清理暂存文件」或首页的「删除缓存」，即可一键释放全部暂存空间，不会影响你已经导出的 IPA。"
                        )
                    }
                    .appCard(cornerRadius: 18)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(AppBackgroundView())
            .navigationTitle("使用指南")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("知道了") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func stepRow(
        number: String,
        icon: String,
        color: Color,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                IconBadge(systemName: icon, color: color, size: 36, iconScale: 0.46)
                Text(number)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(color))
                    .offset(x: 3, y: 3)
            }
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func faqRow(question: String, answer: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(question)
                .font(.subheadline.weight(.semibold))
            Text(answer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}
