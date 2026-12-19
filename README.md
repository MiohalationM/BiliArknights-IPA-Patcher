<div align="center">
  <img src="docs/assets/app-icon.png" alt="Arknights+ IPA Patcher (AKPatcher) 图标" width="108" height="108" />
  <h1>Arknights+ IPA Patcher</h1>
  <p><strong>明日方舟 iOS 本地增强工具 · App 桌面名：<code>AKPatcher</code></strong></p>
  <p>给《明日方舟》iOS 砸壳包本地打增强补丁：<strong>增加 B 服支持</strong>，并解锁 <strong>120Hz 高刷</strong>、局内悬浮控制台、OLED 黑屏挂机、自定义图标与多开共存，支持无损二次修补，装好离线运行。</p>

  <p>
    <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest">
      <img src="https://img.shields.io/badge/Release-v2.0.0%20(Build%2022)-035E91?style=flat-square" alt="Release v2.0.0" />
    </a>
    <img src="https://img.shields.io/badge/iOS%20%2F%20iPadOS-16.0%2B-0284c7?style=flat-square" alt="iOS 16.0+" />
    <img src="https://img.shields.io/badge/Bridge-r12%20%C2%B7%20IL2CPP%20%E8%87%AA%E5%8A%A8%E9%80%82%E9%85%8D-156A43?style=flat-square" alt="Bridge r12 · IL2CPP 自动适配" />
    <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/actions/workflows/ci.yml">
      <img src="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/actions/workflows/ci.yml/badge.svg" alt="CI" />
    </a>
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/License-MPL--2.0-475569?style=flat-square" alt="MPL-2.0 License" />
    </a>
  </p>

  <p>
    <a href="https://miohalationm.github.io/BiliArknights-IPA-Patcher/"><strong>项目主页</strong></a> ·
    <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest"><strong>下载最新 IPA (v2.0.0)</strong></a> ·
    <a href="docs/PROFILE_FORMAT.md">配置结构说明</a> ·
    <a href="https://github.com/lazhire/Arknights-Bilibili-for-IOS">参考项目</a>
  </p>
</div>

---

> [!TIP]
> **没有 TrollStore（巨魔商店）也没有长期签名证书，仅想轻量登 B 服、不想折腾砸壳 IPA 和 7 天自签续签？**
> 推荐直接看看社区的免重签方案：[**Naptila/arknights-ios-bilibili**](https://github.com/Naptila/arknights-ios-bilibili)（搭配 App Store 原版客户端与 Quantumult X / Shadowrocket / Loon / ProxyPin 使用，上手更轻量）。
>
> 本工具（**AKPatcher**）面向已有 **TrollStore / 长期签名证书**或常用自签工具的玩家：无论是想解锁 **120Hz 高刷、悬浮控制台、OLED 黑屏挂机、自定义图标与多开**的**官服玩家**，还是偏好离线独立运行的 **B 服玩家**，均可直接使用。

---

## 实机效果预览

<div align="center">
  <img src="docs/assets/screenshot-ingame.jpg" alt="游戏内悬浮控制台 2.0 真机实拍" width="680" />
  <br />
  <sub>游戏内悬浮控制台 2.0 真机实拍（官服 / B 服通用 · Bridge r12）：情景预设、120Hz ProMotion 高刷、Metal 实时帧率角标、后台混音与 OLED 黑屏挂机遮罩</sub>
</div>

<br />

| AKPatcher v2.0.0 首页与方案定制 | 打包完成、双导出与本机回环直装 |
| :---: | :---: |
| <img src="docs/assets/screenshot-home.jpg" alt="AKPatcher 首页与打包方案定制" width="290" /> | <img src="docs/assets/screenshot-export.jpg" alt="AKPatcher 打包完成与双导出" width="290" /> |

---

## 核心能力

- **官服直用增强，不切服同样可用**：官服玩家装好直接解锁 **ProMotion 自适应 60 / 90 / 120Hz 高刷**（含严重发热自动降频与 Metal 真实帧率角标）、**后台音频混音**、**底部横条自动淡出**、**挂机保持常亮**与 **OLED 纯黑防误触挂机遮罩（双击恢复）**；同时支持自定义图标裁切、桌面改名、官服双开与 iPad 分屏。
- **完整官方 B 站 v4 SDK + 离线独立运行**：开源数据驱动桥接层配合完整官方 B 站 SDK 载体，游戏内直接唤起官方登录界面，原生支持账密、短信验证码与极验风控校验，支持登录页一键清除自动登录换号并统一拦截客户端内购防止误触；装好后点开即进，零网络代理依赖。
- **Arknights+ 悬浮控制台 2.0（Bridge `r12`，免重签热调节）**：
  - 启动登录页显示超薄磨砂标签，可切换 B 服 / 官服与一键清除自动登录换号；进入服务器后自动锁定切服并收起为**紧贴屏幕外侧边缘的极细纯白微条**（不遮挡游戏画面与按钮，静置 3.5 秒淡隐贴边，可上下拖动吸附记忆位置）。
  - 支持在面板一键**临时隐藏 15 分钟 / 1 小时 / 本次启动**，隐藏后可通过**顶部正中连点 3 下**（可切换左上→右上，且始终兼容三指长按 0.75 秒）随时呼出。
  - 内置「日常省电」「高难高刷」「挂机摸鱼」与自定义情景配置，以及带 `Bridge: r12` 标识的一键复制脱敏诊断报告。
- **多开共存 + 桌面图标可视化裁切**：内置可自定义命名的打包方案；支持自定义应用包名（官服双开 / 官 B 双开）、自定义桌面显示名称（同步覆盖本地化 `InfoPlist.strings`）、从相册或文件选图进行**双指缩放/拖动取景裁切**生成全套 iPhone & iPad 图标（自定义图默认不叠加 B 角标，可按需开启），打包前实时预览桌面效果，并支持解锁 **iPad 分屏与台前调度**。
- **无损二次修补 & 防篡改校验**：每次出包写入紧凑的 `ABPatchReceipt.plist` 完整性回执，同一游戏版本下手机只需保留一份修补包，可随时二次重改图标、名称、包名或升级最新补丁底座（`UnityFramework` 原样零拷贝保留，不重复注入）；同时全量校验二进制哈希、原始框架名单与动态库加载命令，自动拦截被第三方篡改或注入外挂的 IPA。
- **通用本机 IL2CPP 自动适配 + 固定命名双导出与直装**：本机解析 IL2CPP v27–v35 元数据与字节级 ABI，2.84 GB 砸壳包约 12.5 秒流式出包；同版本同包名导出文件名固定（`Arknights-<版本>-b<构建号>-bili.ipa`），支持**导出到「文件」（自选位置）**、**一键原地覆盖保存到「我的 iPhone → AKPatcher」（零副本且自动释放暂存）**、系统分享 / 隔空投送（LiveContainer / Sideloadly）以及本机离线回环（`127.0.0.1`）直发 **TrollStore（需已开启 URL Scheme）/ SideStore / AltStore**。

---

## 四步快速上手

1. 前往 [Releases](https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest) 下载最新的 `ArknightsPatcher-*-unsigned.ipa`。
2. 使用 **TrollStore（巨魔商店）** 或 **AltStore / SideStore / Sideloadly** 等工具安装到 iPhone / iPad（桌面显示为 **AKPatcher**）。
3. 在首页选好打包方案后点击 **「选择砸壳 IPA」**（支持官服砸壳包，或同版本下本工具已修补过的 IPA），十几秒后一键覆盖保存到「AKPatcher」目录、自选导出或直接回环发送给安装器。
4. 打开游戏：官服直接登录、B 服在启动登录页点击悬浮标签切换到 **「B服」** 登录；进入游戏后随时轻点侧边纯白微条展开 **Arknights+** 悬浮控制台。

「打包方案与定制」默认「保留原包名」（输出 `Arknights-<版本>-b<构建号>-bili.ipa`），方便覆盖更新；如需多开共存，可切换为「双开共存」（`com.hypergryph.arknights.bili`，输出 `...-coexist-bili.ipa`）或自定义包名。

用 Sideloadly v0.80 签名后若遇打不开的情况，可在选择 IPA 前打开「Sideloadly 兼容」开关重新打包签名安装。

---

## v2.0.0 (Build 22) 更新亮点

- **品牌与定位升级为 Arknights+ IPA Patcher（App 名：`AKPatcher`）**：全面兼顾官服增强与 B 服独立登录，不切服的官服玩家同样可用全套高刷、控制台、图标定制与双开功能（Bundle ID 保持不变，旧版直接覆盖升级）。
- **Arknights+ 悬浮控制台 2.0（底座升级至 `r12`）**：
  - 登录页超薄磨砂标签 + 局内紧贴屏幕外侧边缘的极细纯白微条（不遮挡游戏画面、静置 3.5 秒淡隐、支持 15m/1h/本次启动隐藏与顶部正中三连击 / 角落 / 三指长按呼出）；登录页新增一键清除自动登录换号，进局后严格锁定切服。
  - 内置情景配置管理与全部免重签热调节：ProMotion 自适应 60/90/120Hz 高刷（自动写入 `CADisableMinimumFrameDurationOnPhone`）、温控降频与 Metal 真实帧率角标、底部横条防误触、后台音频混音、游戏独立静音（含前后台/通话中断恢复重挂）、挂机常亮、OLED 黑屏防误触挂机遮罩（双击恢复）及带 `Bridge: r12` 标识的一键脱敏诊断复制。
- **无损二次修补与防篡改回执**：
  - 出包自动写入 `ABPatchReceipt.plist`（记录原始桌面信息、主程序与 `UnityFramework` 完整哈希及框架名单），同游戏版本下可直接用本工具已修补包反复改配置或升级底座，兼容旧版无回执包平滑升级，并自动拒绝第三方篡改或外挂注入包。
- **多方案定制与图标可视化裁切**：
  - 新增多套可命名打包方案与实时桌面预览；支持自定义桌面名称、相册/文件图片双指缩放取景裁切生成全套 iPhone/iPad 图标（自定义图默认不叠 B 角标，可按需开启）以及解锁 iPad 分屏与台前调度。
- **固定版本命名、双导出与本机回环直装**：
  - 同版本同包名导出文件名固定，开启应用文件共享支持一键原地覆盖保存到「我的 iPhone → AKPatcher」并即时释放暂存，同时保留自选位置导出、系统分享/隔空投送与本机离线回环直发 TrollStore / SideStore / AltStore。
  - 命令行工具 `ipa-patcher-cli` 同步支持 `--display-name`、`--custom-icon`、`--custom-icon-badge`、`--ipad-multitasking`、`--sideloadly-compatibility`。

---

## 源码构建与验证

> 开源仓库不包含闭源第三方 SDK 载体 `payload.zip` 和构建好的 `.ipa`（已加入 `.gitignore`），日常使用请直接下载 [Releases](https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest) 里的未签名 IPA。桥接源码与底座打包流程详见 [Bridge/README.md](Bridge/README.md)。

```bash
# 运行核心库测试（Zip64Kit + IPAPatcherCore，无需闭源 payload.zip 即可全量通过）
swift test --package-path Packages/IPAPatcherCore

# 运行桥接层 C / Objective-C 单元测试
./Bridge/tests/run_tests.sh

# 生成 Xcode 工程（需安装 xcodegen）
xcodegen generate
```

---

## 参考与相关项目

- B 服桥接与适配思路参考自：[lazhire/Arknights-Bilibili-for-IOS](https://github.com/lazhire/Arknights-Bilibili-for-IOS)
- 免砸壳、免重签的 MITM 网络代理登录方案（适合普通非巨魔用户）：[Naptila/arknights-ios-bilibili](https://github.com/Naptila/arknights-ios-bilibili)

## 免责声明

- 本项目仅用于技术学习与研究（ZIP64 流式打包、Mach-O 注入与 IL2CPP 分析），不提供任何游戏本体或砸壳 IPA。
- 使用修改或重签名客户端可能违反游戏服务条款，相关账号风险与后果请自行承担。

## 许可证

`App/` 和 `Packages/IPAPatcherCore/` 下由 MiohalationM 授权的项目源码采用 [Mozilla Public License 2.0](LICENSE)。分发二进制时，请告知接收者如何取得受 MPL 覆盖的对应源码。版权 © 2026 MiohalationM。

已发布的 `v1.2.1` 及更早版本适用[原 MIT 许可证](docs/MIT-LICENSE-THROUGH-v1.2.1.txt)。`Bridge/` 源码沿用各自已有的授权。第三方游戏、SDK 载体、图标及其他资源的权利归各自权利人所有。
