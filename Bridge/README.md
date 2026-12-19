# 桥接源码与内置底座构建说明（`Bridge/`）

本目录维护 **数据驱动的开源桥接层 `ABLoginBridge.dylib`**，配合 **完整官方 B 站 SDK 载体 `ABSDKCarrier.dylib`**，通过 `build_kit.py` 打包为 `IPAPatcherCore` 内置底座（`Resources/Kits/carrier-2.7.91/`）。

---

## 为什么采用「源码桥接 + 官方 SDK 载体」

- **桥接层（源码构建，编译产物约 263 KB）**：负责拦截游戏登录入口、切换游戏服路由（`ak-gs-gf` ↔ `ak-gs-b`）、改写 `U8.SDK.SDKMeta` 与托管/原生渠道参数、管理可拖动悬浮控制台 2.0 与免重签运行体验增强（帧率、音频混音、独立静音、黑屏挂机遮罩、底部横条防误触）。全部逻辑仅链接苹果公开系统框架，兼容 TrollStore 与各类自签工具。
- **官方 B 站 SDK（`ABSDKCarrier.dylib`，约 9.2 MB）**：包含 B 站 v4 完整登录界面、风控/极验验证码（`GSRiskControlModuel` / `GSGeetestView`）、弹窗管理（`GSPopupVCManager`）与协议服务（`GSCAgreementService`）。直接使用上游提取的完整官方 SDK，仅剥离原捆绑桥接符号，既稳定又无需反向维护闭源 SDK。

---

## 源码清单（`Bridge/Sources/`）

| 文件 | 职责 |
| --- | --- |
| `ABBridge.h` | 桥接内部头文件，定义 `ABRuntimeOffsetProfile`（14 项核心偏移 + 2 项可选 Unity QoL 偏移 + UUID/代码段指纹）与公共函数声明 |
| `ABPolicy.h` / `ABPolicy.c` | 纯 C 渠道锁定策略、悬浮窗三维显示状态机、温控帧率计算与合法域名白名单校验 |
| `ABLoginResult.h` / `ABLoginResult.m` | B 站 SDK 登录结果向 U8SDK 格式转换 |
| `ABRecoveredInterfaces.h` | 与 `GSSDK` / `U8SDK` 运行时交互的 Objective-C 协议声明（零链接期依赖） |
| `ABChannelControl.m` | 渠道状态持久化、登录前快速换号与场景切换控制 |
| `ABLoginCallbacks.m` | B 服/官服登录回调去重、超时保护与转发 |
| `ABRuntime.m` | 数据驱动 IL2CPP 运行时路由与可选 `Application.set_targetFrameRate` / `AudioListener.set_volume` 安全调用 |
| `ABHooks.m` | 动态 Objective-C 方法签名与 selector 检查（**无硬编码 ObjC IMP 偏移**），核验 `UnityFramework` UUID 与可选 `__text` 哈希后安装 6 个 Hook |
| `ABProfileStore.h` / `ABProfileStore.m` | 纯 Foundation 情景配置与悬浮窗偏好持久化（内置 3 套预设 + 自定义配置增删改查，纳入 macOS 单元测试） |
| `ABTweaks.h` / `ABTweaks.m` | 运行时体验增强引擎：`CADisplayLink` 高刷与温控降频、实时 FPS 角标、`prefersHomeIndicatorAutoHidden`、后台混音、游戏独立静音、常亮守护与 OLED 黑屏挂机遮罩 |
| `ABOverlayHUD.h` / `ABOverlayHUD.m` | 登录页极简磨砂微标签、局内系统级纯白极细边条（静置自动淡隐）、定时/本次隐藏、顶中 3 连点 / 左上→右上 / 三指长按被动呼出与原生毛玻璃横屏双栏控制台 UI |
| `ABBootstrap.m` | 延迟到主队列加载 `ABSDKCarrier.dylib`、初始化 `ABTweaks` 与 `ABOverlayHUD`，处理 OpenURL 回调与窗口重挂载 |

---

## 构建与更新底座

```sh
# 运行桥接核心单元测试（ABPolicy + ABLoginResult + ABProfileStore）
./Bridge/tests/run_tests.sh

# 构建并打包确定性底座（可通过 --upstream-kit 指定上游 kit 目录）
python3 Bridge/build_kit.py [--upstream-kit <path>]
```

脚本执行以下 4 步：
1. 调用 `xcrun --sdk iphoneos clang` 以 `arm64`（`-target arm64-apple-ios13.0`）编译 `Bridge/Sources/`，输出 `Bridge/build/ABLoginBridge.dylib`。
2. 从本地参考载体生成 `Bridge/build/ABSDKCarrier.dylib`（将原入口构造函数 `0xeb90` 置为 `ret`，并将冲突类名 `ABLoginCoordinator`/`ABBootstrap` 重命名为 `ZB*`）。
3. 生成默认基准 `ABRuntimeProfile.plist`，连同桥接库、官方 SDK 载体、B 站 SDK 资源与 B 服图标一起打包为 `payload.zip` 与 `manifest.json`，写入：
   `Packages/IPAPatcherCore/Sources/IPAPatcherCore/Resources/Kits/carrier-2.7.91/`。
4. 打印新的 `manifest.json` 与 `payload.zip` SHA-256。

> **注意**：若修改了 `Bridge/Sources/` 并重新运行了 `build_kit.py`，请同步更新 [PatchKitModels.swift](../Packages/IPAPatcherCore/Sources/IPAPatcherCore/Models/PatchKitModels.swift) 中的 `BuiltInKitRepository.lockedManifestSHA256`，然后运行 `swift test` 与 `swift run ipa-patcher-cli verify-kit` 确认全部通过。
