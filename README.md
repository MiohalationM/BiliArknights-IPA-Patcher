<div align="center">
  <img src="docs/assets/app-icon.png" alt="明日方舟 B 服 iOS 补丁工具图标" width="108" height="108" />
  <h1>明日方舟 B 服 iOS 补丁工具</h1>
  <p><strong>BiliArknights IPA Patcher</strong></p>
  <p>在 iPhone / iPad 上离线给《明日方舟》官服<strong>砸壳 IPA</strong> 打上 B 服登录补丁：十几秒出包、内置完整官方 B 站 SDK、支持官 B 双开共存，装好后独立运行、点开即玩。</p>

  <p>
    <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest">
      <img src="https://img.shields.io/badge/Release-v1.2.3%20(Build%2021)-0369a1?style=flat-square" alt="Release v1.2.3" />
    </a>
    <img src="https://img.shields.io/badge/iOS%20%2F%20iPadOS-16.0%2B-0284c7?style=flat-square" alt="iOS 16.0+" />
    <img src="https://img.shields.io/badge/Arknights-2.8.01%2B%20%E8%87%AA%E5%8A%A8%E9%80%82%E9%85%8D-0f766e?style=flat-square" alt="Arknights 2.8.01+ 自动适配" />
    <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/actions/workflows/ci.yml">
      <img src="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/actions/workflows/ci.yml/badge.svg" alt="CI" />
    </a>
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/License-MPL--2.0-475569?style=flat-square" alt="MPL-2.0 License" />
    </a>
  </p>

  <p>
    <a href="https://miohalationm.github.io/BiliArknights-IPA-Patcher/"><strong>项目主页</strong></a> ·
    <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest"><strong>下载最新 IPA (v1.2.3)</strong></a> ·
    <a href="docs/PROFILE_FORMAT.md">配置结构说明</a> ·
    <a href="https://github.com/lazhire/Arknights-Bilibili-for-IOS">参考项目</a>
  </p>
</div>

---

> [!TIP]
> **没有 TrollStore（巨魔商店）也没有长期签名证书，不想折腾砸壳 IPA 和 7 天自签续签？**
> 推荐直接看看社区的免重签方案：[**Naptila/arknights-ios-bilibili**](https://github.com/Naptila/arknights-ios-bilibili)（搭配 App Store 原版客户端与 Quantumult X / Shadowrocket / Loon / ProxyPin 使用，上手更轻量）。
>
> 本工具面向已有 **TrollStore / 长期签名证书**、希望**官服与 B 服双开共存**，或偏好装好后**离线独立运行**的玩家。

---

## 实机效果预览

<div align="center">
  <img src="docs/assets/screenshot-ingame.jpg" alt="游戏启动页右上角 B 服切服下拉菜单" width="680" />
  <br />
  <sub>游戏启动页实拍：右上角暗色悬浮切换按钮与下拉菜单，进入服务器后自动隐藏</sub>
</div>

<br />

| App 首页与打包设置 | 打包完成与导出（2.84 GB / 12.5 秒） |
| :---: | :---: |
| <img src="docs/assets/screenshot-home.jpg" alt="首页与打包设置" width="290" /> | <img src="docs/assets/screenshot-export.jpg" alt="打包完成与导出" width="290" /> |

---

## 核心优势

- **装好即独立运行，零网络依赖**：补丁直接写入本地游戏包，日常启动与游玩像原生 App 一样点开即进，无需开启代理工具或配置本地证书，不干扰现有网络环境。
- **官服与 B 服双开共存**：打包时可一键切换为「与官服共存」包名（`com.hypergryph.arknights.bili`）或自定义包名，搭配可选的带「B」角标桌面图标，与 App Store 官服并排安装、数据独立；启动页内置暗色悬浮切服菜单，弹出登录窗或进入主界面后自动收起。
- **完整官方 B 站 SDK 登录体验**：采用「开源数据驱动桥接层 + 完整官方 B 站 v4 SDK 载体」架构，在游戏内直接唤起官方登录界面，原生支持账号密码、短信验证码与极验风控校验；客户端内已统一拦截应用内充值入口防止误触。
- **通用本机 IL2CPP 自动适配**：所有官服砸壳 IPA 统一通过本机自动适配流程处理，在手机本地解析 IL2CPP v27–v35 元数据、表步长与全部 12 项 C# 成员字段偏移，并在通过字节级结构体 ABI 与段界校验后安全出包（已通过 `2.8.01 (Build 84)` 真机实测，底层沿用 `r7` 桥接底座）。
- **全程离线、十几秒流式出包**：基于纯 Swift POSIX 流式 ZIP64 引擎，仅重写发生变动的条目并做全包 CRC32 复核，iPhone 真机实测 2.84 GB 砸壳包「打包 + 完整性复核」总耗时约 **12.5 秒**（因机型与存储速度而异）；打包不联网、不上传文件、绝不改动原 IPA（仅在前台独立向 GitHub Releases 检查工具更新）。
- **广泛系统与签名工具兼容**：支持 **iOS / iPadOS 16.0 及以上**，原生适配 iPhone 与 iPad 横竖屏，兼容 TrollStore（巨魔商店）以及 AltStore / SideStore / Sideloadly 等主流自签工具（提供「Sideloadly 兼容」选项）。

---

## 四步快速上手

1. 前往 [Releases](https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest) 下载最新的 `ArknightsPatcher-*-unsigned.ipa`。
2. 使用 **TrollStore（巨魔商店）** 或 **AltStore / SideStore / Sideloadly** 等工具安装到 iPhone / iPad。
3. 准备好已砸壳的《明日方舟》官服 IPA，在 App 首页点击 **「选择砸壳 IPA」**，十几秒后导出生成的 B 服 IPA 并同样安装到设备。
4. 打开游戏，在启动页点击右上角悬浮按钮切换到 **「B服」**，即可使用 B 站账号登录。

「打包设置」默认「保留原包名」，方便已安装 B 服的玩家直接覆盖更新。如需与 App Store 官服共存，可切换为「与官服共存」（`com.hypergryph.arknights.bili`），或「手动填写」自定义包名。更改包名后，文件名会带上包名，过长时使用截短包名和校验值。

用 Sideloadly v0.80 签名后打不开时，可在选择 IPA 前打开「Sideloadly 兼容」，再签名安装新导出的 `-sideloadly-unsigned.ipa`。此选项会在主 `Info.plist` 加一个兼容字段，已在 Apple Silicon Mac 上验证过这种处理方式。

---

## v1.2.3 更新亮点

- **支持打包时修改应用包名**：首页「打包设置」新增「应用包名」选项，默认保留原包名（方便老用户直接覆盖更新）；需要与 App Store 官服共存时，可切换为「与官服共存」（`com.hypergryph.arknights.bili`）或「手动填写」自定义包名，主包及嵌套扩展包名会自动同步修改。
- **新增「Sideloadly 兼容」开关（尝试解决）**：针对 Sideloadly v0.80 签名后偶发无图标、打不开的问题尝试做了兼容处理（默认关闭）；遇到该问题时打开开关重新导出 `-sideloadly-unsigned.ipa` 即可。
- **细节与体验优化**：打包详情新增「输出包名」展示，更新 App 内使用指南，命令行工具同步支持 `--bundle-id` 与 `--sideloadly-compatibility`。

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
