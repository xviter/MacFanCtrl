import Foundation

/// 用于菜单栏标题与弹出面板的「概要指标」。
/// 在 SensorService / FanService 数据更新后计算。
struct MenuBarStats {
    /// 头部温度：取 CPU / GPU / 电源管理 类别的最大值；都没有时退回所有传感器最大值。
    let headlineTemp: Double?
    /// 头部温度对应的传感器名（可选，用于 tooltip）。
    let headlineTempName: String?
    /// 平均风扇 RPM；nil 表示没有可用读数。
    let averageRPM: Double?
    /// 风扇模式概览：是否有任意风扇处在用户控制模式（固定 / 曲线）。
    let anyManualFan: Bool

    static func empty() -> MenuBarStats {
        MenuBarStats(headlineTemp: nil, headlineTempName: nil,
                     averageRPM: nil, anyManualFan: false)
    }

    static func compute(sensors: [Sensor],
                        fans: [Fan],
                        modes: [Int: FanMode]) -> MenuBarStats {
        // 1. 找头部温度：优先 SoC 主芯片
        let preferred: [SensorCategory] = [
            .socDie, .socCalibration, .power
        ]
        let preferredSensors = sensors.filter { preferred.contains($0.category) }
        let pool = preferredSensors.isEmpty ? sensors : preferredSensors
        let hot = pool.max(by: { $0.temperature < $1.temperature })

        // 2. 平均 RPM（只统计有真实读数的风扇）
        let validRPMs = fans.compactMap { $0.currentRPM }.filter { $0 > 0 }
        let avg: Double? = validRPMs.isEmpty
            ? nil
            : validRPMs.reduce(0, +) / Double(validRPMs.count)

        // 3. 是否有手动模式
        let manual = modes.values.contains { $0.kind != .auto }

        return MenuBarStats(
            headlineTemp: hot?.temperature,
            headlineTempName: hot?.displayName,
            averageRPM: avg,
            anyManualFan: manual
        )
    }

    /// 给菜单栏标题用的简短字符串。
    var titleString: String {
        let t = headlineTemp.map { "\(Int($0.rounded()))°" } ?? "--°"
        if let r = averageRPM {
            return "\(t)  \(Int(r))"
        }
        return t
    }
}
