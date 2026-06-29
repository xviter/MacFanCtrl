import Foundation

/// 单个风扇的快照。
struct Fan: Identifiable, Hashable {
    /// 风扇索引（SMC 中的 0,1,...）
    let index: Int
    /// 显示用名称（"系统风扇 1" 之类）
    let name: String
    /// 当前 RPM；未取得读权限时为 nil。
    var currentRPM: Double?
    /// 厂商定义的最小 RPM；未知时为 nil。
    var minRPM: Double?
    /// 厂商定义的最大 RPM；未知时为 nil。
    var maxRPM: Double?
    /// 目标 RPM（用户/系统设定值），未知时为 nil。
    var targetRPM: Double?

    var id: Int { index }

    /// 当前转速归一化到 [0, 1]；缺少 min/max 时返回 nil。
    var loadFraction: Double? {
        guard let cur = currentRPM, let lo = minRPM, let hi = maxRPM, hi > lo else { return nil }
        return min(1.0, max(0.0, (cur - lo) / (hi - lo)))
    }
}

/// 当前 SMC 读取能力。
enum FanReadCapability {
    case unavailable          // 无 SMC 连接 / 这台 Mac 没暴露任何风扇键
    case metadataOnly         // 风扇槽存在但当前进程拿不到数值（典型：macOS 26 普通用户态）
    case fullyReadable        // 可以读到数值
}
