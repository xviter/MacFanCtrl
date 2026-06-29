import Foundation

/// Helper 与主 App 间共享的常量。
public enum HelperConstants {
    /// XPC Mach 服务名（在 launchd plist 的 `MachServices` 中也用同名）。
    public static let machServiceName = "com.zhujun.macfanctrl.helper"
    /// Helper 的 LaunchDaemon plist 文件名（位于主 App `Contents/Library/LaunchDaemons/`）。
    public static let daemonPlistName = "com.zhujun.macfanctrl.helper.plist"
    /// Helper bundle id（Info.plist 中嵌入的 CFBundleIdentifier）。
    public static let bundleIdentifier = "com.zhujun.macfanctrl.helper"
    /// Helper 协议版本号；不兼容升级时递增。
    public static let protocolVersion: Int = 1
}

/// 主 App 通过 XPC 调用 Helper 的接口。
///
/// 注意事项：
/// - 所有方法必须满足 `@objc` + 全部参数是 Foundation 可桥接类型，否则 NSXPC 不支持。
/// - reply block 可以在任意线程被调用；调用方需要切回主线程更新 UI。
/// - 所有写入操作 reply 的第二个参数是 nil（成功）或错误描述字符串（失败）。
@objc public protocol HelperProtocol {
    /// 心跳。返回 helper 的版本字符串。
    func ping(reply: @escaping (_ version: String, _ pid: Int32, _ uid: UInt32) -> Void)

    /// 读取所有风扇当前快照。
    ///
    /// 返回的每个 NSDictionary 含以下键（值可能为 NSNumber 或 NSNull）：
    ///   - "index"      (Int)
    ///   - "currentRPM" (Double | NSNull)
    ///   - "minRPM"     (Double | NSNull)
    ///   - "maxRPM"     (Double | NSNull)
    ///   - "targetRPM"  (Double | NSNull)
    func readFanReadings(reply: @escaping (_ fans: [NSDictionary]) -> Void)

    /// 设置某个风扇的目标 RPM（写 F{i}Tg）。
    /// 仅修改 Tg 不会自动进入强制模式；要让风扇真的跑在目标 RPM 上，还需要调用 `setFanForced`。
    func setFanTarget(_ fanIndex: Int,
                      rpm: Double,
                      reply: @escaping (_ success: Bool, _ error: String?) -> Void)

    /// 切换风扇的"是否强制 (Forced)"模式。
    ///   - true  → 该风扇按用户给的 Tg 跑（不再由 OS 自动控制）
    ///   - false → 交回 macOS 自动控制 (Auto)
    /// 内部优先写 F{i}Md；若该键不存在，则改写 FS! 位掩码。
    func setFanForced(_ fanIndex: Int,
                      forced: Bool,
                      reply: @escaping (_ success: Bool, _ error: String?) -> Void)

    /// 把所有风扇恢复为 Auto 模式。
    /// App 退出时务必调用，避免 helper 长期把风扇钉在用户设定值。
    func restoreAllAuto(reply: @escaping (_ success: Bool, _ error: String?) -> Void)
}

/// XPC 调用结果在 Swift 侧的强类型表达。
public struct FanReading {
    public let index: Int
    public let currentRPM: Double?
    public let minRPM: Double?
    public let maxRPM: Double?
    public let targetRPM: Double?

    public init(index: Int,
                currentRPM: Double? = nil,
                minRPM: Double? = nil,
                maxRPM: Double? = nil,
                targetRPM: Double? = nil) {
        self.index = index
        self.currentRPM = currentRPM
        self.minRPM = minRPM
        self.maxRPM = maxRPM
        self.targetRPM = targetRPM
    }

    /// 从 Helper 通过 XPC 回传的 NSDictionary 中构造。
    public init?(dict: NSDictionary) {
        guard let index = (dict["index"] as? NSNumber)?.intValue else { return nil }
        self.index = index
        self.currentRPM = (dict["currentRPM"] as? NSNumber)?.doubleValue
        self.minRPM     = (dict["minRPM"]     as? NSNumber)?.doubleValue
        self.maxRPM     = (dict["maxRPM"]     as? NSNumber)?.doubleValue
        self.targetRPM  = (dict["targetRPM"]  as? NSNumber)?.doubleValue
    }

    /// 转回 NSDictionary（Helper 侧使用）。
    public func toDictionary() -> NSDictionary {
        let dict = NSMutableDictionary()
        dict["index"] = NSNumber(value: index)
        if let v = currentRPM { dict["currentRPM"] = NSNumber(value: v) }
        if let v = minRPM     { dict["minRPM"]     = NSNumber(value: v) }
        if let v = maxRPM     { dict["maxRPM"]     = NSNumber(value: v) }
        if let v = targetRPM  { dict["targetRPM"]  = NSNumber(value: v) }
        return dict
    }
}
