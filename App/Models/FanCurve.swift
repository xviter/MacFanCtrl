import Foundation

/// 曲线上的一个控制点：温度 → 目标 RPM。
struct FanCurvePoint: Codable, Hashable, Identifiable {
    var id: UUID
    var temperature: Double   // °C
    var rpm: Double           // RPM

    init(id: UUID = UUID(), temperature: Double, rpm: Double) {
        self.id = id
        self.temperature = temperature
        self.rpm = rpm
    }
}

/// 温度 → RPM 的分段线性曲线（控制点之间线性插值，两端 clamp）。
///
/// 与 Macs Fan Control 一致：曲线绑定到一个温度传感器，引擎每秒
/// 根据该传感器的当前温度计算目标 RPM 并下发到 SMC。
struct FanCurve: Codable, Hashable {
    /// 绑定的传感器 id（== Sensor.id）。
    var sensorID: String
    /// 控制点（保持温度升序，外部修改后调用 normalize()）。
    var points: [FanCurvePoint]
    /// 可选硬截断；默认沿用风扇硬件 min/max。
    var minRPMClamp: Double?
    var maxRPMClamp: Double?

    init(sensorID: String,
         points: [FanCurvePoint],
         minRPMClamp: Double? = nil,
         maxRPMClamp: Double? = nil) {
        self.sensorID = sensorID
        self.points = points
        self.minRPMClamp = minRPMClamp
        self.maxRPMClamp = maxRPMClamp
    }

    /// 重新排序控制点并做基本合法化（合并极近的同温点）。
    mutating func normalize() {
        points.sort { $0.temperature < $1.temperature }
        var i = 0
        while i + 1 < points.count {
            if abs(points[i + 1].temperature - points[i].temperature) < 0.1 {
                points.remove(at: i + 1)
            } else {
                i += 1
            }
        }
    }

    /// 给定温度，返回曲线插值后的 RPM。带 clamp。
    func rpm(at temperature: Double) -> Double {
        guard !points.isEmpty else { return 0 }
        let sorted = points.sorted { $0.temperature < $1.temperature }
        let value: Double
        if temperature <= sorted.first!.temperature {
            value = sorted.first!.rpm
        } else if temperature >= sorted.last!.temperature {
            value = sorted.last!.rpm
        } else {
            // 线性插值
            value = {
                for i in 0 ..< (sorted.count - 1) {
                    let a = sorted[i]
                    let b = sorted[i + 1]
                    if temperature >= a.temperature && temperature <= b.temperature {
                        let span = b.temperature - a.temperature
                        guard span > 0 else { return a.rpm }
                        let t = (temperature - a.temperature) / span
                        return a.rpm + t * (b.rpm - a.rpm)
                    }
                }
                return sorted.last!.rpm
            }()
        }
        var v = value
        if let lo = minRPMClamp { v = max(v, lo) }
        if let hi = maxRPMClamp { v = min(v, hi) }
        return v
    }

    // MARK: - Default curves

    /// 默认曲线：4 个控制点，把传感器温度 35..85°C 平滑映射到 min..max。
    static func defaultCurve(sensorID: String,
                             minRPM: Double = 1500,
                             maxRPM: Double = 4000) -> FanCurve {
        let span = maxRPM - minRPM
        let pts: [FanCurvePoint] = [
            FanCurvePoint(temperature: 35, rpm: minRPM),
            FanCurvePoint(temperature: 55, rpm: minRPM + span * 0.35),
            FanCurvePoint(temperature: 75, rpm: minRPM + span * 0.75),
            FanCurvePoint(temperature: 90, rpm: maxRPM),
        ]
        return FanCurve(sensorID: sensorID, points: pts)
    }
}
