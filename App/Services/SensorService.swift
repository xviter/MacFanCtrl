import Foundation
import Combine

/// 1Hz 轮询的温度传感器服务。
///
/// 设计要点：
/// - HID 桥接在专属串行队列上调用，避免阻塞主线程
/// - `@Published` 属性只在主线程更新，可直接驱动 SwiftUI
/// - `start()` / `stop()` 应在主线程调用（生命周期由视图持有）
final class SensorService: ObservableObject {
    /// 当前一轮温度采样结果，按类别 + 名称稳定排序。
    @Published private(set) var sensors: [Sensor] = []
    /// 上一次成功采样的时间。
    @Published private(set) var lastUpdate: Date?
    /// 上一次采样发现的传感器总数，用于诊断。
    @Published private(set) var lastSampleCount: Int = 0

    private let bridge = HIDSensors()
    private let queue = DispatchQueue(label: "MacFanCtrl.SensorService", qos: .utility)
    private var timer: DispatchSourceTimer?

    /// 启动 1Hz 轮询；幂等。
    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        stop()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        timer.resume()
        self.timer = timer
    }

    /// 停止轮询；幂等。
    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        timer?.cancel()
        timer = nil
    }

    // MARK: - Polling (on `queue`)

    private func poll() {
        let readings = bridge.readAll()
        // 同名传感器（如多颗 PMU tdie5）需要去重 id，否则 SwiftUI ForEach 会报错。
        var nameCount: [String: Int] = [:]
        let mapped = readings.map { reading -> Sensor in
            let raw = reading.name
            let n = nameCount[raw, default: 0]
            nameCount[raw] = n + 1
            let uniqueId = n == 0 ? raw : "\(raw)#\(n + 1)"
            let classification = SensorClassifier.classify(raw)
            // 多实例同名时给 displayName 加 #N
            let displayName = n == 0
                ? classification.displayName
                : "\(classification.displayName) #\(n + 1)"
            return Sensor(
                id: uniqueId,
                name: raw,
                displayName: displayName,
                location: classification.location,
                category: classification.category,
                temperature: reading.temperature
            )
        }
        // 排序：先按类别 order，再按名称
        let sorted = mapped.sorted {
            if $0.category.order != $1.category.order {
                return $0.category.order < $1.category.order
            }
            return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.sensors = sorted
            self.lastSampleCount = sorted.count
            self.lastUpdate = Date()
        }
    }
}
