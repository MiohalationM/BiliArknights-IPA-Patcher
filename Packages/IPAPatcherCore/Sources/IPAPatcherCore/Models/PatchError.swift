import Foundation
import Zip64Kit

public enum PatchError: Error, LocalizedError, Sendable {
    case zipFailure(ZipError)
    case missingAppBundle(foundCount: Int)
    case invalidInfoPlist(String)
    case missingExecutable(String)
    case invalidMachO(binaryPath: String, reason: String)
    case missingBuiltInKit(String)
    case lockedManifestHashMismatch(expected: String, actual: String)
    case unsupportedManifestProfile(String)
    case payloadZipHashMismatch(expected: String, actual: String)
    case payloadEntryMismatch(String)
    case patchPathOutsideAppRoot(String)
    case encryptedHostIPA(binaries: [String])
    case incompatibleHost(IncompatibilityReport)
    case alreadyInjected(binaryPath: String, dylibPath: String)
    case foreignModifiedIPA(reason: String, items: [String])
    case machOInjectionFailed(binaryPath: String, reason: String)
    case invalidCustomProfile(String)
    case autoResolutionFailed(String)
    case invalidPatchedMetadata(String)
    case invalidOutputBundleID
    case invalidCustomDisplayName
    case invalidCustomIcon(String)
    case encryptedOutputBinary(String)
    case outputVerificationFailed(String)
    case insufficientDiskSpace(requiredBytes: UInt64, availableBytes: UInt64)
    case outputAlreadyExists(String)
    case fileAccessDenied(String)
    case ioFailure(String)

    public var userTitle: String {
        switch self {
        case .zipFailure:
            return "IPA 压缩包格式异常"
        case .missingAppBundle:
            return "未识别到有效的 App 目录"
        case .invalidInfoPlist:
            return "Info.plist 解析失败"
        case .missingExecutable:
            return "缺少必需的可执行文件"
        case .invalidMachO:
            return "二进制文件结构异常"
        case .missingBuiltInKit, .lockedManifestHashMismatch, .unsupportedManifestProfile,
             .payloadZipHashMismatch, .payloadEntryMismatch, .patchPathOutsideAppRoot:
            return "内置补丁包校验失败"
        case .encryptedHostIPA:
            return "这个 IPA 还没砸壳"
        case .incompatibleHost:
            return "当前游戏版本暂不兼容"
        case .alreadyInjected:
            return "这个 IPA 已经打过补丁了"
        case .foreignModifiedIPA:
            return "检测到第三方修改，已拒绝二次修补"
        case .machOInjectionFailed:
            return "补丁注入预检未通过"
        case .invalidCustomProfile:
            return "配置文件格式有误"
        case .autoResolutionFailed:
            return "新版本自动适配未通过"
        case .invalidPatchedMetadata, .encryptedOutputBinary:
            return "补丁元数据校验失败"
        case .invalidOutputBundleID:
            return "应用包名格式有误"
        case .invalidCustomDisplayName:
            return "桌面显示名称格式有误"
        case .invalidCustomIcon:
            return "自定义桌面图标无效"
        case .outputVerificationFailed:
            return "输出复核未通过"
        case .insufficientDiskSpace:
            return "设备可用存储空间不足"
        case .outputAlreadyExists:
            return "目标输出文件已存在"
        case .fileAccessDenied:
            return "无法访问所选文件"
        case .ioFailure:
            return "文件读写失败"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .zipFailure(let err):
            return err.localizedDescription
        case .missingAppBundle(let count):
            return "IPA 顶层 Payload/ 下应仅包含 1 个 .app/Info.plist，实际检测到 \(count) 个。"
        case .invalidInfoPlist(let detail):
            return "无法读取应用 Info.plist：\(detail)"
        case .missingExecutable(let path):
            return "IPA 中缺少可执行文件：\(path)"
        case .invalidMachO(let path, let reason):
            return "解析 Mach-O 失败（\(path)）：\(reason)"
        case .missingBuiltInKit(let detail):
            return "内置补丁资源缺失：\(detail)"
        case .lockedManifestHashMismatch(let expected, let actual):
            return "内置 manifest.json 哈希校验未通过（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…）。"
        case .unsupportedManifestProfile(let detail):
            return "内置补丁配置不受支持：\(detail)"
        case .payloadZipHashMismatch(let expected, let actual):
            return "内置 payload.zip 哈希校验未通过（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…）。"
        case .payloadEntryMismatch(let detail):
            return "内置补丁条目指纹不匹配：\(detail)"
        case .patchPathOutsideAppRoot(let path):
            return "补丁条目超出主应用目录范围：\(path)"
        case .encryptedHostIPA(let binaries):
            let list = binaries.prefix(3).joined(separator: "、")
            return "该 IPA 包含未砸壳（已加密）的程序文件（\(list)）。本工具仅支持已砸壳 IPA，请更换砸壳后的官服 IPA 重试。"
        case .incompatibleHost(let report):
            return report.summaryText
        case .alreadyInjected(let binaryPath, let dylibPath):
            let binName = URL(fileURLWithPath: binaryPath).lastPathComponent
            return "检测到 \(binName) 中已包含 B 服补丁（\(dylibPath)），但缺少本工具修补标记，无法确认来源安全性。请选择未修改过的原版砸壳 IPA 或本工具导出的 IPA。"
        case .foreignModifiedIPA(let reason, let items):
            let detail = items.isEmpty ? "" : "（检测到：\(items.prefix(3).joined(separator: "、"))）"
            return "\(reason)\(detail)。为避免多补丁冲突或闪退，仅支持原版官服砸壳 IPA 或本工具未遭外部篡改的修补包。"
        case .machOInjectionFailed(let binaryPath, let reason):
            let binName = URL(fileURLWithPath: binaryPath).lastPathComponent
            return "无法向 \(binName) 自动注入桥接库：\(reason)"
        case .invalidCustomProfile(let detail):
            return "手工适配配置校验失败：\(detail)"
        case .autoResolutionFailed(let detail):
            return "本机自动定位 IL2CPP 偏移失败：\(detail)"
        case .invalidPatchedMetadata(let detail):
            return "补丁应用后的 Info.plist 校验失败：\(detail)"
        case .invalidOutputBundleID:
            return "请输入类似 com.example.arknights.bili 的包名，只能使用英文字母、数字、连字符和英文句点。"
        case .invalidCustomDisplayName:
            return "桌面显示名称不能为空，长度不能超过 64 个字符，且不能包含斜杠或控制字符。"
        case .invalidCustomIcon(let detail):
            return "处理自定义桌面图标失败：\(detail)"
        case .encryptedOutputBinary(let path):
            return "输出二进制仍带加密标记：\(path)"
        case .outputVerificationFailed(let detail):
            return "重打包后的输出复核未通过：\(detail)"
        case .insufficientDiskSpace(let required, let available):
            let reqStr = ByteCountFormatter.string(fromByteCount: Int64(min(required, UInt64(Int64.max))), countStyle: .file)
            let availStr = ByteCountFormatter.string(fromByteCount: Int64(min(available, UInt64(Int64.max))), countStyle: .file)
            return "预计需要至少 \(reqStr) 可用空间，当前仅剩 \(availStr)，请清理空间后重试。"
        case .outputAlreadyExists(let path):
            return "目标位置已存在同名成品文件：\(URL(fileURLWithPath: path).lastPathComponent)。为防止覆盖已有结果，本次已停止；如需覆盖请清理旧文件或显式允许覆盖。"
        case .fileAccessDenied(let detail):
            return "无法获取所选文件的访问权限：\(detail)"
        case .ioFailure(let detail):
            return "文件操作失败：\(detail)"
        }
    }
}
