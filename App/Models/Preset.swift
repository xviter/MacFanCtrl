import Foundation

/// 预设种类。
enum PresetKind: String, Codable, Hashable {
    case allAuto    // 内置：全部风扇 .auto
    case silent     // 内置：全部风扇固定在最小 RPM 附近
    case full       // 内置：全部风扇固定在最大 RPM
    case custom     // 用户自定义（fans 字段生效）

    var localizedName: String {
        switch self {
        case .allAuto: return "全部自动"
        case .silent:  return "静音"
        case .full:    return "全速"
        case .custom:  return "自定义"
        }
    }
}

/// 单条 (fanIndex → mode) 映射。
/// 为了 JSON 编码方便，用数组替代 [Int: FanMode]。
struct PresetFanEntry: Codable, Hashable {
    var fanIndex: Int
    var mode: FanMode
}

/// 风扇模式预设。
///
/// 内置预设 (allAuto / silent / full) 不存储具体 fans 项，
/// 应用时由 PresetStore 根据当前每个风扇的 min/max 实时生成对应 FanMode。
struct Preset: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var kind: PresetKind
    var fans: [PresetFanEntry]   // 仅 .custom 用到

    init(id: UUID = UUID(),
         name: String,
         kind: PresetKind,
         fans: [PresetFanEntry] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.fans = fans
    }

    var isBuiltIn: Bool { kind != .custom }
}
