# 配置结构说明（`RuntimeOffsetProfile`）

从 `v1.1.1` 起，iOS App 已内置 `2.7.91` 已验证基准，并对新版官服砸壳 IPA 默认开启本机 IL2CPP 自动适配，因此 App 界面内不再提供手工配置文件导入入口。

若需在 macOS 上通过命令行工具 `ipa-patcher-cli` 显式传入外部 `.json` 或 `.plist` 配置（例如离线验证或调试特殊构建），可参考下方的 `RuntimeOffsetProfile`（`schema = 1`）格式说明。

> CLI 匹配优先级：**① `--profile` 显式配置** → **② 内置已验证基准（2.7.91）** → **③ 本机自动定位（IL2CPP）**（可传 `--no-auto` 关闭自动定位）。

---

## 一、CLI 使用方式

```bash
# 查看 CLI 兼容性匹配结果（使用外部配置）
swift run --package-path Packages/IPAPatcherCore ipa-patcher-cli match <input.ipa> --profile <profile.json>

# 使用外部配置执行修补打包
swift run --package-path Packages/IPAPatcherCore ipa-patcher-cli patch <input.ipa> <output-dir> --profile <profile.json>
```

---

## 二、JSON 配置文件格式（`schema = 1`）

数值偏移字段同时兼容 **十六进制字符串（推荐，如 `"0xb9a5e38"`）** 与 **非负十进制整数**。

```json
{
  "schema": 1,
  "name": "明日方舟 2.7.91 (build 76) 基准示例",
  "revision": "7.5-2.7.91-manual-sample",
  "bundleID": "com.hypergryph.arknights",
  "version": "2.7.91",
  "build": "76",
  "unityUUID": "386e1e29-f538-38c5-84d3-40427d3e6eb1",
  "unityTextSize": "0x99f7a28",
  "unityTextSHA256": "ef43071f7010d6c429f34bd4b9dd3e347941db43dfd3b47913e146fe98f67443",
  "il2cppOffsets": {
    "sdkInterfaceClassSlot": "0xb9a5e38",
    "sdkExternalToolsClassSlot": "0xb99d618",
    "sdkMetaClassSlot": "0xb99d6c0",
    "networkerTypeSlot": "0xba1cc48",
    "networkerExpectedClass": "0x6049b80",
    "gameFlowClassSlot": "0xb98f408",
    "getNetworkConfigFn": "0x77ad3ac",
    "overrideNetworkOptionsFn": "0x77ad968",
    "createStringFn": "0x7dcaf48",
    "internalSDKMetaFn": "0x6c5aff4",
    "sdkMetaCtorFn": "0x6c62a84",
    "clearAuthStatusFn": "0x6c5c478",
    "clearLoginStatusFn": "0x6c5c53c",
    "getCurrentSceneFn": "0x18178d4"
  },
  "fieldOffsets": {
    "sdkInterfaceInstance": "0x0",
    "sdkInterfaceIsNativePlugin": "0xb8",
    "sdkInterfaceSDKMeta": "0xc0",
    "sdkExternalToolsInstance": "0x10",
    "sdkExternalToolsPlugin": "0x18",
    "networkerOverrideConfigs": "0x48",
    "sdkMetaAppID": "0x10",
    "sdkMetaAppKey": "0x18",
    "sdkMetaChannel": "0x20",
    "sdkMetaWorldId": "0x28",
    "sdkMetaExtension": "0x30",
    "sdkMetaAppCode": "0x38"
  },
  "notes": "可选备注信息"
}
```

> 也支持直接传入与运行时一致的 XML / Binary 格式 `ABRuntimeProfile.plist` 文件（顶级键与上方 JSON 同名；若省略 `schema` / `bundleID` / `name` / `revision`，解析器会自动补全默认值）。

---

## 三、顶层字段说明

| 字段 | 必需 | 说明 |
| --- | --- | --- |
| `schema` | 否（默认 `1`） | 仅支持 `1` |
| `name` | 否 | 配置名称 |
| `revision` | 否 | 写入修补后 `Info.plist` 的 `ABPackagingRevision` 与 `ABRuntimeProfile.plist` |
| `bundleID` | 否（默认 `com.hypergryph.arknights`） | 目标应用 Bundle ID |
| `version` | **是** | 宿主 `CFBundleShortVersionString`（如 `"2.8.01"`） |
| `build` | **是** | 宿主 `CFBundleVersion`（如 `"84"`，字符串或整数均可） |
| `unityUUID` | **是** | 目标 `UnityFramework` 的 Mach-O `LC_UUID`（标准 UUID 字符串，不区分大小写） |
| `unityTextSize` | 否（需与 `unityTextSHA256` 成对） | `UnityFramework` `__TEXT.__text` 节大小。与 `unityTextSHA256` 必须 **同时提供** 或 **同时省略/置空**；同时提供时，导出前即会执行预检（不匹配直接拦截），同时省略时仅按 `unityUUID` 校验 |
| `unityTextSHA256` | 否（需与 `unityTextSize` 成对） | `UnityFramework` `__TEXT.__text` 节 64 位小写 SHA-256；必须与 `unityTextSize` 成对提供或同时省略 |
| `il2cppOffsets` | **是** | 包含下方全部 14 项相对 `UnityFramework` 镜像基址的 RVA 偏移 |
| `fieldOffsets` | 否（自动适配时必现） | 包含下方 12 项 C# 成员字段字节偏移；手工 JSON 省略时沿用 `2.7.91` 默认值，本机 IL2CPP 自动适配会自动解析全部 12 项并写入产物 `ABRuntimeProfile.plist` |
| `notes` | 否 | 可选备注 |

---

## 四、14 项 `il2cppOffsets` 偏移定义

所有偏移均为相对于 `UnityFramework` 镜像加载基址（`__TEXT.vmaddr`）的 RVA。

### A. 6 项全局槽位 / 指针校验

| 键名 | 必需 | 含义 | 2.7.91/76 真值 |
| --- | --- | --- | --- |
| `sdkInterfaceClassSlot` | **是** | `U8.SDK.U8SDKInterface` 的全局 `Il2CppClass*`（`TypeInfo`）槽位 | `0xb9a5e38` |
| `sdkExternalToolsClassSlot` | **是** | `U8.SDK.SDKExternalTools` 的全局 `Il2CppClass*`（`TypeInfo`）槽位 | `0xb99d618` |
| `sdkMetaClassSlot` | **是** | `U8.SDK.SDKMeta` 的全局 `Il2CppClass*`（`TypeInfo`）槽位 | `0xb99d6c0` |
| `networkerTypeSlot` | **是** | `Singleton<Torappu.Network.Networker>.get_instance()` 的全局 `MethodInfo*` 槽位（`MethodRef`） | `0xba1cc48` |
| `networkerExpectedClass` | 可选（可填 `0`） | 上述 `MethodInfo->methodPointer` 的期望 RVA（填 `0` 时跳过次级指针核对） | `0x6049b80` |
| `gameFlowClassSlot` | **是** | `Torappu.GameFlowController` 的全局 `Il2CppClass*`（`TypeInfo`）槽位 | `0xb98f408` |

### B. 8 项托管方法入口 RVA

| 键名 | 必需 | 对应 C# 方法签名 | 2.7.91/76 真值 |
| --- | --- | --- | --- |
| `getNetworkConfigFn` | **是** | `Torappu.Network.Networker.get_networkConfig()` | `0x77ad3ac` |
| `overrideNetworkOptionsFn` | **是** | `Torappu.Network.Networker.OverrideNetworkOptions(...)` | `0x77ad968` |
| `createStringFn` | **是** | `System.String.CreateStringForSByteConstructor(sbyte*, int)` | `0x7dcaf48` |
| `internalSDKMetaFn` | **是** | `U8.SDK.U8SDKInterface._InternalSDKMeta()` | `0x6c5aff4` |
| `sdkMetaCtorFn` | **是** | `U8.SDK.SDKMeta..ctor(string)`（单参数重载） | `0x6c62a84` |
| `clearAuthStatusFn` | **是** | `U8.SDK.U8SDKInterface.ClearAuthStatus()` | `0x6c5c478` |
| `clearLoginStatusFn` | **是** | `U8.SDK.U8SDKInterface.ClearLoginStatus()` | `0x6c5c53c` |
| `getCurrentSceneFn` | **是** | `Torappu.GameFlowController.get_currentScene()` | `0x18178d4` |

---

## 五、12 项 `fieldOffsets` 字段偏移定义（`r7` 动态偏移）

`fieldOffsets` 描述桥接层直接通过 `vm_read_overwrite` 访问的 C# 成员字段字节偏移；所有实例指针字段偏移均要求位于 `[0x10, 0x1000]` 且按 **8 字节对齐**，静态字段偏移位于 `[0x0, 0x1000]` 且按 **8 字节对齐**。

| 键名 | 所属类型 / 字段 | 约束与预期类型 | 2.7.91 真值 |
| --- | --- | --- | --- |
| `sdkInterfaceInstance` | `U8.SDK.U8SDKInterface.m_instance` | 静态字段（相对 `static_fields`），类型须为 `U8.SDK.U8SDKInterface` | `0x0` |
| `sdkInterfaceIsNativePlugin` | `U8.SDK.U8SDKInterface.m_isNativePlugin` | 实例字段（可非 8 字节对齐），类型须为 `System.Nullable<bool>`（2 字节 `{ hasValue, value }`） | `0xb8` |
| `sdkInterfaceSDKMeta` | `U8.SDK.U8SDKInterface.m_sdkMeta` | 实例字段，类型须为 `U8.SDK.SDKMeta` | `0xc0` |
| `sdkExternalToolsInstance` | `U8.SDK.SDKExternalTools.s_instance` | 静态字段（相对 `static_fields`），类型须为 `U8.SDK.SDKExternalTools` | `0x10` |
| `sdkExternalToolsPlugin` | `U8.SDK.SDKExternalTools.s_plugin` | 静态字段（相对 `static_fields`），类型须为托管引用类型 | `0x18` |
| `networkerOverrideConfigs` | `Torappu.Network.Networker.m_overrideNetworkConfigs` | 实例字段，类型须为托管引用类型 | `0x48` |
| `sdkMetaAppID` | `U8.SDK.SDKMeta.appID` | 实例字段，类型须为 `System.String` | `0x10` |
| `sdkMetaAppKey` | `U8.SDK.SDKMeta.appKey` | 实例字段，类型须为 `System.String` | `0x18` |
| `sdkMetaChannel` | `U8.SDK.SDKMeta.channel` | 实例字段，类型须为 `System.String` | `0x20` |
| `sdkMetaWorldId` | `U8.SDK.SDKMeta.worldId` | 实例字段，类型须为 `System.String` | `0x28` |
| `sdkMetaExtension` | `U8.SDK.SDKMeta.extension` | 实例字段，类型须为 `System.String` | `0x30` |
| `sdkMetaAppCode` | `U8.SDK.SDKMeta.appCode` | 实例字段，类型须为 `System.String` | `0x38` |

---

## 六、运行时 ABI 约束

以下内存布局由 `Bridge/Sources/ABRuntime.m` 中的 `_Static_assert` 约束，同时会被 `IL2CPPAutoResolver` 在出包前自动核验；若未来游戏大版本改动了以下任一结构体或字段语义，工具将拒绝出包，需要同步更新桥接库：

1. `U8.SDK.SDKMeta`：包含 `appID`、`appKey`、`channel`、`worldId`、`extension`、`appCode` 6 个实例字段（全部为 `System.String`，不区分大小写匹配，字节偏移通过 `fieldOffsets` 动态解析并写入 `ABRuntimeProfile.plist`）。
2. `NetworkConfig`（`get_networkConfig` 返回值结构体）：值类型，共 **104 字节**（12 个连续 `System.String` 指针 + 1 个 `bool` 开发服标记位于 `+0x60`）。
3. `NetworkOverride`（`OverrideNetworkOptions` 覆盖参数）：共 **112 字节**（`enabled` 标志 + 7 字节对齐 + 嵌套 `NetworkConfig` 位于 `+0x08`）。
4. Unity IL2CPP 对象与类头偏移：`Il2CppString.length` (`+0x10`)、`chars` (`+0x14`)；`Il2CppClass.static_fields` (`+0xb8`)、`rgctx_data` (`+0xc0`)、`cctor_finished_or_no_cctor` (`+0xe0`)、`initialized_and_no_error` (`+0x136`)；`MethodInfo.methodPointer` (`+0x00`)、`klass` (`+0x20`)。
5. 宿主必需字段与类型校验：`IL2CPPAutoResolver` 要求上述全部 12 项字段在 `global-metadata.dat` 与编译期 `fieldOffsets` / `typeDefinitionsSizes` 中均存在、未越出对象实例大小、且字段类型符合预期（包括 `m_isNativePlugin` 仍为 2 字节 `System.Nullable<bool>`）；任一项缺失或类型变化都会阻断导出，不再静默回退到 `2.7.91` 偏移。
6. 严格缺键保护：当应用包内存在显式 `ABRuntimeProfile.plist` 时，桥接层要求除可选的 `networkerExpectedClass` 外其余 13 项 `il2cppOffsets` 均显式提供且非零；`fieldOffsets` 在自动适配与完整配置中均显式提供以覆盖 `r7` 宿主与 `SDKMeta` 字段读取。
