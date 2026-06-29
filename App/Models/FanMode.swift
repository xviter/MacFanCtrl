import Foundation

/// 风扇控制模式。
enum FanModeKind: String, Codable, Hashable, CaseIterable {
    case auto    // 完全由 macOS 自动控制
    case fixed   // 固定 RPM
    case curve   // 根据某个温度传感器按曲线联动

    var localizedName: String {
        switch self {
        case .auto:  return "自动"
        case .fixed: return "固定 RPM"
        case .curve: return "曲线联动"
        }
    }
}

/// 风扇控制配置（用户在 UI 上设置的目标态）。
struct FanMode: Codable, Hashable {
    var kind: FanModeKind
    /// .fixed 时的目标 RPM；其他模式忽略。
    var fixedRPM: Double = 0
    /// .curve 时使用的曲线；其他模式忽略。
    var curve: FanCurve? = nil

    static var auto: FanMode { FanMode(kind: .auto) }
    static func fixed(rpm: Double) -> FanMode { FanMode(kind: .fixed, fixedRPM: rpm) }
    static func curve(_ curve: FanCurve) -> FanMode {
        FanMode(kind: .curve, curve: curve)
    }
}
