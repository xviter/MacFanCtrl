import Foundation
import SwiftUI

/// 温度传感器物理位置/分类。
enum SensorCategory: String, CaseIterable, Codable {
    case socDie        = "主芯片 (SoC)"
    case socCalibration = "SoC 校准"
    case ssd           = "存储 (SSD)"
    case battery       = "电池"
    case memory        = "内存"
    case ambient       = "外壳/环境"
    case power         = "电源管理"
    case other         = "其它"

    /// 在分组列表中的排序权重（值越小越靠前）。
    var order: Int {
        switch self {
        case .socDie:         return 0
        case .socCalibration: return 1
        case .memory:         return 2
        case .ssd:            return 3
        case .battery:        return 4
        case .power:          return 5
        case .ambient:        return 6
        case .other:          return 99
        }
    }

    /// 该类别的代表性 SF Symbol。
    var symbol: String {
        switch self {
        case .socDie:         return "cpu.fill"
        case .socCalibration: return "thermometer.medium"
        case .memory:         return "memorychip"
        case .ssd:            return "internaldrive"
        case .battery:        return "battery.100"
        case .power:          return "bolt.fill"
        case .ambient:        return "thermometer.sun"
        case .other:          return "sensor"
        }
    }
}

/// 单个温度传感器。
struct Sensor: Identifiable, Hashable {
    let id: String                  // 去重后的 ID
    let name: String                // 原始 HID 名（如 "PMU tdie5"）
    let displayName: String         // 中文友好名（如 "SoC 性能核区 #1"）
    let location: String            // 物理位置描述（如 "主芯片表面 die 1"）
    let category: SensorCategory
    var temperature: Double         // 摄氏度

    /// 显示用着色：温度越高越红。
    var color: Color {
        switch temperature {
        case ..<40:  return .green
        case ..<60:  return .yellow
        case ..<80:  return .orange
        default:     return .red
        }
    }
}

/// 把 HID 返回的原始 sensor 名称映射到中文友好名 + 物理位置 + 分类。
///
/// 这个映射表基于以下来源：
/// - Apple Silicon SoC die 布局的公开技术资料
/// - 真机枚举（M5 / Mac17,9 实测共 52 个传感器，分 4 大物理位置）
///
/// 注意：Apple 没有公开 PMU 各 die 编号对应 SoC 哪个区域。下面的映射是**保守**估计，
/// 把所有 PMU tdie 都归入 .socDie，区分编号但不强行声称"这是 P-core/E-core"。
enum SensorClassifier {

    /// 已知精确映射：原始名 → (友好名, 物理位置, 分类)。
    /// 编号 (PMU tdie N) 中的 N 不在 key 里，由 routine 处理。
    private static let exactMap: [String: (displayName: String, location: String, category: SensorCategory)] = [
        "PMU tcal":            ("PMU 校准温度",         "PMU 内部温度参考点", .socCalibration),
        "NAND CH0 temp":       ("SSD 主控 (NAND CH0)",  "SSD 控制器",       .ssd),
        "NAND CH1 temp":       ("SSD 主控 (NAND CH1)",  "SSD 控制器",       .ssd),
        "NAND CH2 temp":       ("SSD 主控 (NAND CH2)",  "SSD 控制器",       .ssd),
        "NAND CH3 temp":       ("SSD 主控 (NAND CH3)",  "SSD 控制器",       .ssd),
        "gas gauge battery":   ("电池温度",             "电池组",           .battery),
    ]

    /// 前缀映射：当 raw name 以某个前缀开头时套用。
    private static let prefixMap: [(prefix: String, displayName: String, location: String, category: SensorCategory)] = [
        // Apple Silicon PMU 14 颗 die，按编号区分但不臆测对应哪个 IP block
        ("PMU tdie",   "SoC die",        "主芯片 SoC 表面 thermistor",  .socDie),
        // 老式命名（可能存在的 SoC / GPU / 内存等键，留作兼容兜底）
        ("Tp",         "P-Core",         "CPU 性能核",                  .socDie),
        ("Te",         "E-Core",         "CPU 能效核",                  .socDie),
        ("Tg",         "GPU",            "GPU 集群",                    .socDie),
        ("Tm",         "内存",            "内存控制器",                  .memory),
        ("DRAM",       "内存",            "DRAM 颗粒",                   .memory),
        ("ANE",        "神经网络引擎",     "ANE (Apple Neural Engine)",   .socDie),
        ("ISP",        "图像信号处理",     "ISP",                         .socDie),
        ("SOC",        "SoC 综合",        "SoC 综合温度",                .socDie),
        ("Trackpad",   "触控板",          "C 面键盘下方",                .ambient),
        ("Airport",    "Wi-Fi 模块",      "无线模块",                    .ambient),
        ("Front",      "外壳前部",        "屏轴附近",                    .ambient),
        ("Back",       "外壳底部",        "底板",                        .ambient),
        ("Display",    "显示屏",          "显示总成",                    .ambient),
    ]

    /// 输入原始 HID 名，输出 (友好名, 物理位置, 分类)。
    static func classify(_ rawName: String) -> (displayName: String, location: String, category: SensorCategory) {
        if let exact = exactMap[rawName] {
            return exact
        }
        for entry in prefixMap {
            if rawName.hasPrefix(entry.prefix) {
                let suffix = rawName.dropFirst(entry.prefix.count)
                let trimmed = suffix.trimmingCharacters(in: .whitespaces)
                let displayName = trimmed.isEmpty
                    ? entry.displayName
                    : "\(entry.displayName) \(trimmed)"
                return (displayName, entry.location, entry.category)
            }
        }
        // 兜底：用包含关键词做粗分类
        let lower = rawName.lowercased()
        if lower.contains("battery") || lower.contains("gas gauge") {
            return ("电池组件", "电池", .battery)
        }
        if lower.contains("nand") || lower.contains("ssd") || lower.contains("storage") {
            return ("存储相关", "SSD", .ssd)
        }
        if lower.contains("pmu") || lower.contains("pmgr") {
            return (rawName, "电源管理", .power)
        }
        return (rawName, "未分类传感器", .other)
    }
}
