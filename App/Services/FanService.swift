import Foundation

/// 风扇监控服务。
///
/// 数据来源（按优先级）：
///   1. Helper（XPC，root 特权）—— 能拿到真实 RPM
///   2. 主 App 自身的 SMC（仅元数据）—— 至少能列出风扇槽位
///
/// 工作流程：
///   每秒一次 tick →
///       若 helperConnection.isAlive：通过 XPC 取 readings →
///       否则用主 App 的 SMC 探测槽位 + 显示空值
final class FanService: ObservableObject {
    /// 当前一轮风扇快照（按 index 升序）。
    @Published private(set) var fans: [Fan] = []
    /// 读取能力状态。
    @Published private(set) var capability: FanReadCapability = .unavailable
    /// 最近一次错误（用于诊断面板）。
    @Published private(set) var lastError: String?
    /// 最近一次刷新时间。
    @Published private(set) var lastUpdate: Date?

    /// 每个风扇当前生效的模式（用户在 UI 上设置的目标态）。
    /// 默认 .auto。M8 起会从 PresetStore 中持久化恢复。
    @Published private(set) var modes: [Int: FanMode] = [:]
    /// 最近一次对 Helper 的写入是否失败（用于 UI Toast）。
    @Published private(set) var lastWriteError: String?

    /// 由 AppServices 注入。
    weak var helperConnection: HelperConnection?
    /// 由 AppServices 注入：用于曲线模式读取传感器温度。
    weak var sensorService: SensorService?

    /// 曲线模式下，每个风扇上一轮已下发的目标 RPM；用于做"差值大于阈值才下发"。
    private var lastCurveTarget: [Int: Double] = [:]
    /// 曲线模式下，每个风扇上一轮的低通滤波态。
    private var smoothedCurveTarget: [Int: Double] = [:]
    /// 曲线评估的低通滤波系数（0..1，越大跟得越紧）。
    private let curveSmoothingAlpha: Double = 0.4
    /// 下发阈值：与上次下发差 < 此值则跳过，避免风扇频繁颤动。
    private let curveDispatchThresholdRPM: Double = 50

    private let queue = DispatchQueue(label: "MacFanCtrl.FanService", qos: .utility)
    private var timer: DispatchSourceTimer?

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        stop()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        timer?.cancel()
        timer = nil
    }

    // MARK: - Polling

    /// 在工作队列上调用。
    private func poll() {
        // 优先走 Helper（如果存活）
        // 用 dispatch.sync 切到 main 取状态快照
        var helperAlive = false
        DispatchQueue.main.sync {
            helperAlive = self.helperConnection?.isAlive ?? false
        }

        if helperAlive, let helper = onMain({ self.helperConnection }) {
            // 异步：Helper 返回后再发布
            DispatchQueue.main.async {
                helper.readFanReadings { [weak self] readings in
                    self?.applyHelperReadings(readings)
                }
            }
            return
        }

        // 退化路径：主 App 自身 SMC 读取（cmd=5 现在能拿到真值，不需要 Helper 也能监控）
        let smc = SMC.shared()
        let openResult = smc.open()
        if openResult != 0 {
            publish(fans: [], cap: .unavailable,
                    err: "SMC 连接失败 (kr=0x\(String(openResult, radix: 16)))")
            return
        }

        // 1. 风扇数
        var fanCount = 0
        if let v = try? smc.readKey("FNum") {
            let n = Int(v.asDouble())
            if v.data.count > 0, n > 0, n < 16 { fanCount = n }
        }
        if fanCount == 0 {
            for i in 0..<8 {
                if (try? smc.keyInfo("F\(i)Ac")) != nil { fanCount = i + 1 } else { break }
            }
        }
        if fanCount == 0 {
            publish(fans: [], cap: .unavailable, err: nil)
            return
        }

        // 2. 读每个风扇槽位
        var snapshots: [Fan] = []
        var anyValue = false
        for i in 0..<fanCount {
            var fan = Fan(index: i, name: "风扇 \(i + 1)",
                          currentRPM: nil, minRPM: nil, maxRPM: nil, targetRPM: nil)
            fan.currentRPM = readDouble(smc, "F\(i)Ac")
            fan.minRPM     = readDouble(smc, "F\(i)Mn")
            fan.maxRPM     = readDouble(smc, "F\(i)Mx")
            fan.targetRPM  = readDouble(smc, "F\(i)Tg")
            if fan.currentRPM != nil || fan.minRPM != nil { anyValue = true }
            snapshots.append(fan)
        }
        let cap: FanReadCapability = anyValue ? .fullyReadable : .metadataOnly
        publish(fans: snapshots, cap: cap, err: nil)
    }

    /// 直接从 SMC 读一个 key 的 Double 值；nil 表示读不到或值全零。
    private func readDouble(_ smc: SMC, _ key: String) -> Double? {
        guard let v = try? smc.readKey(key), v.data.count > 0 else { return nil }
        if v.data.allSatisfy({ $0 == 0 }) { return nil }
        let d = v.asDouble()
        return d.isNaN ? nil : d
    }

    /// 把 Helper 返回的强类型 readings 应用到 @Published fans 上。
    private func applyHelperReadings(_ readings: [FanReading]) {
        let fans: [Fan] = readings.map { r in
            Fan(index: r.index,
                name: "风扇 \(r.index + 1)",
                currentRPM: r.currentRPM,
                minRPM: r.minRPM,
                maxRPM: r.maxRPM,
                targetRPM: r.targetRPM)
        }
        // 若 reading 全为 nil 则视为未获得数值
        let anyValueReadable = fans.contains { $0.currentRPM != nil }
        let cap: FanReadCapability = fans.isEmpty
            ? .unavailable
            : (anyValueReadable ? .fullyReadable : .metadataOnly)
        publish(fans: fans, cap: cap, err: nil)

        // 在主线程跑曲线评估：依赖 modes / sensorService
        DispatchQueue.main.async { [weak self] in
            self?.evaluateCurves(for: fans)
        }
    }

    private func publish(fans: [Fan], cap: FanReadCapability, err: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.fans = fans
            self.capability = cap
            self.lastError = err
            self.lastUpdate = Date()
        }
    }

    /// 同步在 main 上取值并返回。
    private func onMain<T>(_ block: () -> T?) -> T? {
        var v: T?
        DispatchQueue.main.sync { v = block() }
        return v
    }

    // MARK: - Control (main thread)

    /// 把某个风扇切换到指定模式，并同步下发到 Helper。
    /// completion 在主线程被调用，error 非 nil 表示失败。
    func apply(_ mode: FanMode, to fanIndex: Int,
               completion: ((Error?) -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let helper = helperConnection else {
            completion?(NSError(domain: "MacFanCtrl.FanService", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Helper 未连接，无法控制风扇"]))
            return
        }
        modes[fanIndex] = mode
        lastCurveTarget.removeValue(forKey: fanIndex)
        smoothedCurveTarget.removeValue(forKey: fanIndex)

        switch mode.kind {
        case .auto:
            helper.setFanForced(fanIndex, forced: false) { [weak self] result in
                self?.handleWriteResult(result, completion: completion)
            }
        case .fixed:
            // 先写 Tg，再切到 Forced
            helper.setFanTarget(fanIndex, rpm: mode.fixedRPM) { [weak self] tgResult in
                if case .failure(let err) = tgResult {
                    self?.handleWriteResult(.failure(err), completion: completion)
                    return
                }
                helper.setFanForced(fanIndex, forced: true) { [weak self] mdResult in
                    self?.handleWriteResult(mdResult, completion: completion)
                }
            }
        case .curve:
            // 切到 forced；目标 RPM 由 evaluateCurves 每 tick 计算下发
            helper.setFanForced(fanIndex, forced: true) { [weak self] result in
                self?.handleWriteResult(result, completion: completion)
            }
        }
    }

    /// 仅更新固定 RPM（不切换模式）。用于"滑块拖动时"实时下发。
    func setFixedRPM(_ rpm: Double, for fanIndex: Int,
                     completion: ((Error?) -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let helper = helperConnection else { completion?(nil); return }
        modes[fanIndex] = .fixed(rpm: rpm)
        helper.setFanTarget(fanIndex, rpm: rpm) { [weak self] result in
            self?.handleWriteResult(result, completion: completion)
        }
    }

    /// 切换到曲线模式。会立刻强制该风扇进入 forced 模式，但目标 RPM 由
    /// 每秒 tick 在 `evaluateCurves` 中计算下发。
    func applyCurve(_ curve: FanCurve, to fanIndex: Int,
                    completion: ((Error?) -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        modes[fanIndex] = .curve(curve)
        lastCurveTarget.removeValue(forKey: fanIndex)
        smoothedCurveTarget.removeValue(forKey: fanIndex)
        guard let helper = helperConnection else { completion?(nil); return }
        helper.setFanForced(fanIndex, forced: true) { [weak self] result in
            self?.handleWriteResult(result, completion: completion)
        }
    }

    /// 应用退出 / 用户操作时把所有风扇恢复 Auto。
    func restoreAllAuto(completion: ((Error?) -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        for k in modes.keys { modes[k] = .auto }
        lastCurveTarget.removeAll()
        smoothedCurveTarget.removeAll()
        guard let helper = helperConnection else { completion?(nil); return }
        helper.restoreAllAuto { [weak self] result in
            self?.handleWriteResult(result, completion: completion)
        }
    }

    // MARK: - Curve evaluation (main thread)

    /// 在每次拿到 helper readings 后调用：
    /// 对每个 .curve 模式的风扇，按当前传感器温度计算目标 RPM 并下发（含低通+阈值）。
    private func evaluateCurves(for fans: [Fan]) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let helper = helperConnection, helper.isAlive else { return }
        guard let sensorService else { return }

        for fan in fans {
            guard let mode = modes[fan.index], mode.kind == .curve,
                  let curve = mode.curve else { continue }

            // 查传感器当前温度
            guard let sensor = sensorService.sensors.first(where: { $0.id == curve.sensorID }) else {
                continue
            }
            let rawTarget = curve.rpm(at: sensor.temperature)

            // 低通滤波
            let prev = smoothedCurveTarget[fan.index] ?? rawTarget
            let smoothed = prev + curveSmoothingAlpha * (rawTarget - prev)
            smoothedCurveTarget[fan.index] = smoothed

            // 与上次下发比较，差距过小则跳过
            let lastSent = lastCurveTarget[fan.index]
            if let lastSent, abs(smoothed - lastSent) < curveDispatchThresholdRPM {
                continue
            }
            lastCurveTarget[fan.index] = smoothed

            helper.setFanTarget(fan.index, rpm: smoothed) { [weak self] result in
                if case .failure(let err) = result {
                    self?.lastWriteError = err.localizedDescription
                }
            }
        }
    }

    private func handleWriteResult(_ result: Result<Void, Error>,
                                   completion: ((Error?) -> Void)?) {
        switch result {
        case .success:
            lastWriteError = nil
            completion?(nil)
        case .failure(let err):
            lastWriteError = err.localizedDescription
            completion?(err)
        }
    }
}
