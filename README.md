<div align="center">

<img src="docs/assets/app-icon.png" width="88" height="88" alt="AKPatcher 图标" />

# Arknights+ IPA Patcher

**不折腾电脑，在手机上离线增强《明日方舟》。**

给《明日方舟》iOS 砸壳包本地打增强补丁——增加 B 服支持，并解锁 120Hz 高刷、局内悬浮控制台、黑屏挂机与图标多开，装好离线运行。

<sub>App 桌面名 <code>AKPatcher</code> · 官服不切服也能用 · 手机十几秒本地打包 · 同版本支持无损重打</sub>

<p>
  <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest">
    <img src="https://img.shields.io/badge/release-v2.0.2-035E91" alt="Release v2.0.2" />
  </a>
  <a href="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/actions/workflows/ci.yml">
    <img src="https://github.com/MiohalationM/BiliArknights-IPA-Patcher/actions/workflows/ci.yml/badge.svg" alt="CI" />
  </a>
  <img src="https://img.shields.io/badge/iOS%20%2F%20iPadOS-16.0%2B-0284c7" alt="iOS 16.0+" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-MPL--2.0-475569" alt="License MPL-2.0" />
  </a>
</p>

<p>
  <a href="#核心能力">核心能力</a> ·
  <a href="#界面一览">界面一览</a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="#常见场景">常见场景</a> ·
  <a href="https://miohalationm.github.io/BiliArknights-IPA-Patcher/">项目主页</a> ·
  <a href="#技术与声明">技术与声明</a>
</p>

<br />

<a href="docs/assets/screenshot-ingame.jpg">
  <img src="docs/assets/screenshot-ingame.jpg" alt="Arknights+ 游戏内悬浮控制台真机实拍" width="100%" />
</a>

</div>

---

## 核心能力

> 不改你的日常玩法，只在《明日方舟》iOS 客户端上叠加一层可随时开关的本地增强——官服玩家直接享高刷和挂机工具，B 服玩家同时获得离线独立登录。

全程在 iPhone / iPad 本机离线完成打包，无需电脑、不上传任何游戏文件；内置自动适配能力，通常在游戏更新后无需等待工具发版即可直接打新包。

- **🎮 增加 B 服支持，支持纯净切服模式**：内嵌完整官方 B 站登录流程，支持账密、短信与极验校验；登录页可一键切换官服 / B 服或清除自动登录换号。如果只想安静登 B 服、不想要悬浮条和其它改动，打包前可一键切为 **「纯净切服」模式**（进游戏彻底隐身，局内完全保持原版体验），随时导回可无损切回增强模式。
- **⚡ 120Hz 高刷与 OLED 黑屏挂机（官服直用）**：无需切换 B 服也能直接使用——支持 ProMotion 自适应 60 / 90 / 120Hz、严重发热自动降频、实时帧率角标、后台听歌混音、自动淡出底部横条、挂机常亮，以及双击即可恢复的纯黑省电遮罩（开启黑屏时默认自动降帧至 30Hz 省电，退出瞬间恢复原帧率）。
- **🎛️ 局内悬浮控制台，随时一键调节**：进入游戏后自动收起为紧贴屏幕外侧边缘的极细纯白微条，不挡画面与按钮、静置自动淡隐；内置「日常省电 / 高难高刷 / 挂机摸鱼」与自定义预设，不想要时可隐藏 15 分钟 / 1 小时 / 本次启动，顶部三连击或三指长按随时呼出。
- **🎨 图标裁切、多开共存与无损重打**：支持多套命名方案与桌面实时预览，可从相册或文件双指取景裁切桌面图标、改桌面名称、官服 / B 服双开共存与解锁 iPad 分屏；同一游戏版本下手机只需留一份修补包，随时导回即可无损改图标、改包名或升级补丁底座，并自动拦截第三方改包。

---

## 界面一览

在手机上打开 **AKPatcher**，选好打包方案并导入砸壳 IPA，十几秒即可打包完成并导出或直发安装器。

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <a href="docs/assets/screenshot-home.jpg">
        <img src="docs/assets/screenshot-home.jpg" alt="AKPatcher 首页与打包方案定制" width="290" />
      </a>
      <br />
      <b>首页 · 选方案与运行模式</b>
      <br />
      <sub>预设切换、桌面实时预览、完整增强 / 纯净切服与外观定制</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <a href="docs/assets/screenshot-export.jpg">
        <img src="docs/assets/screenshot-export.jpg" alt="AKPatcher 打包完成与导出直装" width="290" />
      </a>
      <br />
      <b>完成 · 覆盖省空间或本机直装</b>
      <br />
      <sub>同版本固定命名，可原地覆盖保存或直发安装器</sub>
    </td>
  </tr>
</table>

---

## 快速上手

全程在 iPhone / iPad 上离线完成，大约 **1 分钟**。

### 1. 安装 AKPatcher

前往 [GitHub Releases](https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest) 下载最新的 `ArknightsPatcher-*-unsigned.ipa`，使用 **TrollStore（巨魔商店）**、**AltStore / SideStore / Sideloadly** 或常用自签工具安装（桌面显示为 **AKPatcher**）。

### 2. 选好方案并导入砸壳包

打开 **AKPatcher**，在「打包方案与定制」按需选好 **覆盖更新** / **双开共存**（或自定义桌面图标、名称与 iPad 分屏），然后点击 **「选择砸壳 IPA」** 导入官服砸壳包（或同版本下本工具已修补过的 IPA）。

### 3. 导出安装，进游戏开玩

十几秒打包完成后，可按需选择：
- **保存到「AKPatcher」目录（推荐）**：同版本原地覆盖，手机里只占一份空间，并自动清理临时缓存；
- **导出到「文件」 / 隔空投送**：自选目录保存，或直接发送给 LiveContainer / Sideloadly；
- **本机直发安装器**：离线一键唤起 **TrollStore（需开启 URL Scheme）/ SideStore / AltStore** 安装。

打开游戏后：官服玩家直接进入即可；B 服玩家在登录页点击顶部磨砂标签切到 **「B服」** 登录。进入局内随时轻点屏幕侧边纯白微条展开 **Arknights+** 控制台。

---

## 常见场景

| 常见场景 | 操作方式 |
| :--- | :--- |
| **只玩官服，想要 120Hz 和黑屏挂机** | 正常打包安装，启动登录页保持「官服」直接进服即可，局内高刷、混音、黑屏挂机和控制台全部生效 |
| **想换图标、改名或升级新补丁** | 不用重新找原版砸壳包，直接把手机里同版本的已修补 IPA 重新导入 AKPatcher 即可无损重打 |
| **想和 App Store 官服同时装两个** | 打包前把方案切换为 **「双开共存」**（或自定义应用包名），即可与原版官服并存 |
| **游戏大版本更新后怎么升级** | 导入新版官服砸壳包重新打包；只要应用包名和之前一致，直接覆盖安装即可保留本地数据 |
| **只想安静登 B 服，不想要高刷和悬浮条** | 打包前将运行模式切为 **「纯净切服」**，仅保留登录页极简切服弹窗，进游戏后彻底隐身、不改动画面与声音；日后随时可导回无损切回增强模式 |
| **打高难时不想看到侧边纯白微条** | 打开控制台点击隐藏按钮（15 分钟 / 1 小时 / 本次启动）；需要时在 **顶部正中连点 3 下**（可切角落）或 **三指长按** 即可呼出 |
| **用 Sideloadly 签完打开闪退或无图标** | 在首页选包前先打开 **「Sideloadly 兼容」** 开关，重新打包后再签名安装 |

---

<details>
<summary><b>查看 v2.0.2 (Build 24) 更新内容</b></summary>

<br />

- **新增「纯净切服模式」（底座升级至 `r14`）**：在首页运行模式中可一键切换为「纯净切服」——仅保留登录页极简切服与换号弹窗，进入游戏后彻底隐身，不改动画面、帧率与声音，完全保持原版体验；依托无损二次修补，随时可将已有修补包导回在「完整增强 ↔ 纯净切服」之间十几秒互切。
- **App 首页与导出页界面体验优化**：首页精简为一屏直达（「方案预设 + 桌面预览 + 完整增强 / 纯净切服」分段直接呈现，外观与进阶项按需折叠展开），主按钮旁实时提示当前生效方案；内置预设支持一键「还原默认」；导出完成页重构为「保存到『AKPatcher』目录」单主按钮 + 并排另存/分享 + 紧凑直装入口，彻底告别按钮堆叠。
- **v2.0.1 / v2.0.0 基础能力**：黑屏挂机默认自动降帧至 30Hz 省电、局内悬浮控制台 2.0、无损二次修补与防篡改校验、图标可视化裁切、固定版本命名与本机直发安装器。

</details>

<details>
<summary><b>开发者与进阶指南：命令行工具、技术原理与源码构建</b></summary>

<br />

- **核心原理**：纯 Swift 流式 ZIP64 打包（不解压重压游戏主资源，2.84 GB 砸壳包真机约 12.5 秒完成并做全量 CRC 复核）；本机自动解析 IL2CPP v27–v35 元数据与字节级 ABI 定位挂钩点；出包写入 `ABPatchReceipt.plist` 记录原始主程序与 `UnityFramework` 哈希用于二次无损重打与防篡改校验。
- **开源边界**：仓库不包含闭源第三方 B 站 SDK 载体 `payload.zip` 与构建好的 `.ipa`（已 `.gitignore`），日常使用请直接下载 [Releases](https://github.com/MiohalationM/BiliArknights-IPA-Patcher/releases/latest) 中的未签名 IPA。桥接源码与底座打包详见 [`Bridge/README.md`](Bridge/README.md)，配置结构详见 [`docs/PROFILE_FORMAT.md`](docs/PROFILE_FORMAT.md)。
- **命令行工具 `ipa-patcher-cli`**：支持 `--bundle-id`、`--display-name`、`--custom-icon`、`--custom-icon-badge`、`--pure-channel-only`、`--ipad-multitasking`、`--sideloadly-compatibility` 等参数。

```bash
# 运行核心库测试（Zip64Kit + IPAPatcherCore，无需 payload.zip 即可全量通过）
swift test --package-path Packages/IPAPatcherCore

# 运行桥接层 C / Objective-C 单元测试
./Bridge/tests/run_tests.sh

# 构建命令行工具
swift build --package-path Packages/IPAPatcherCore --product ipa-patcher-cli

# 生成 Xcode 工程（需安装 xcodegen）
xcodegen generate
```

</details>

---

## 技术与声明

### 参考与相关项目

- B 服桥接与适配思路参考自：[lazhire/Arknights-Bilibili-for-IOS](https://github.com/lazhire/Arknights-Bilibili-for-IOS)
- 免砸壳、免重签的代理登录方案（适合非巨魔用户）：[Naptila/arknights-ios-bilibili](https://github.com/Naptila/arknights-ios-bilibili)

### 免责声明与许可证

- 本项目仅用于技术学习与研究，不提供任何游戏本体或砸壳 IPA；使用修改或重签名客户端可能违反游戏服务条款，相关账号风险请自行承担。
- `App/` 和 `Packages/IPAPatcherCore/` 下由 MiohalationM 授权的源码采用 [Mozilla Public License 2.0](LICENSE)（分发二进制时请告知接收者对应源码获取方式）。`v1.2.1` 及更早版本适用[原 MIT 许可证](docs/MIT-LICENSE-THROUGH-v1.2.1.txt)；`Bridge/` 沿用各自已有授权；第三方游戏与资源权利归各自权利人所有。
