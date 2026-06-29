import SwiftUI

/// 选中风扇的控制面板：模式切换 + RPM 滑块 / 曲线编辑器。
struct FanDetailView: View {
    let fan: Fan
    @ObservedObject var service: FanService
    @ObservedObject var sensors: SensorService

    @State private var draftKind: FanModeKind = .auto
    @State private var draftRPM: Double = 2000
    @State private var draftCurve: FanCurve = FanCurve(sensorID: "", points: [])

    private var hasPendingChange: Bool {
        let current = service.modes[fan.index] ?? .auto
        switch draftKind {
        case .auto:
            return current.kind != .auto
        case .fixed:
            return current.kind != .fixed || abs(current.fixedRPM - draftRPM) > 0.5
        case .curve:
            if current.kind != .curve { return true }
            return current.curve != draftCurve
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            Picker("模式", selection: $draftKind) {
                ForEach(FanModeKind.allCases, id: \.self) { k in
                    Text(k.localizedName).tag(k)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            modeContent

            HStack {
                if let err = service.lastWriteError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.caption)
                        .lineLimit(2)
                }
                Spacer()
                Button("恢复 Auto") {
                    apply(.auto)
                }
                .disabled(draftKind == .auto && !hasPendingChange)

                Button(hasPendingChange ? "应用" : "已应用") {
                    apply(currentDraft())
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!hasPendingChange)
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 10))
        .onAppear { loadDraftFromService() }
        .onChange(of: fan.index) { _ in loadDraftFromService() }
        .onChange(of: draftKind) { newKind in
            // 切换到 curve 但还没有曲线 → 用默认曲线初始化
            if newKind == .curve, draftCurve.points.isEmpty {
                draftCurve = defaultCurveForCurrentFan()
            }
        }
    }

    // MARK: - 子视图

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "fanblades.fill")
                .font(.title2)
                .foregroundStyle(.tint)
            Text(fan.name)
                .font(.title3.bold())
            Spacer()
            if let rpm = fan.currentRPM {
                Label("\(Int(rpm)) RPM", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.body.monospacedDigit())
            }
        }
    }

    @ViewBuilder
    private var modeContent: some View {
        switch draftKind {
        case .auto:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal")
                    .foregroundStyle(.green)
                Text("由 macOS 自动调节，根据系统温度联动。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        case .fixed:
            fixedContent
        case .curve:
            curveContent
        }
    }

    private var fixedContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("目标 RPM")
                Spacer()
                Text("\(Int(draftRPM))")
                    .font(.body.monospacedDigit().weight(.semibold))
            }
            Slider(value: $draftRPM,
                   in: sliderRange,
                   step: 50)
            HStack {
                Text(formatRPM(fan.minRPM, fallback: 0))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(formatRPM(fan.maxRPM, fallback: 6000))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text("提示：拖动滑块后点「应用」下发到 SMC；退出 App 会自动恢复 Auto。")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var curveContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("跟随传感器：")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Picker("传感器", selection: $draftCurve.sensorID) {
                    ForEach(sensors.sensors) { s in
                        Text(s.displayName).tag(s.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer()
                if let currentTemp = currentSensorTemp {
                    Label("\(String(format: "%.1f", currentTemp))°C → \(Int(targetForCurrentTemp())) RPM",
                          systemImage: "arrow.right.circle.fill")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tint)
                }
            }
            FanCurveEditor(curve: $draftCurve,
                           currentSensorTemp: currentSensorTemp,
                           rpmRange: curveYRange,
                           tempRange: 20...100)
            HStack {
                Text("双击空白添加控制点 · 右键删除")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("重置为默认") {
                    draftCurve = defaultCurveForCurrentFan()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
    }

    // MARK: - 计算

    private var sliderRange: ClosedRange<Double> {
        let lo = fan.minRPM ?? 0
        let hi = fan.maxRPM ?? 6000
        return lo < hi ? lo...hi : 0...6000
    }

    private var curveYRange: ClosedRange<Double> {
        let lo = fan.minRPM ?? 0
        let hi = fan.maxRPM ?? 4500
        return lo < hi ? lo...hi : 0...4500
    }

    private var currentSensorTemp: Double? {
        sensors.sensors.first(where: { $0.id == draftCurve.sensorID })?.temperature
    }

    private func targetForCurrentTemp() -> Double {
        guard let t = currentSensorTemp else { return 0 }
        return draftCurve.rpm(at: t)
    }

    private func defaultCurveForCurrentFan() -> FanCurve {
        let defaultSensorID = sensors.sensors.first(where: {
            $0.category == .socDie || $0.category == .socCalibration
        })?.id ?? sensors.sensors.first?.id ?? ""
        return FanCurve.defaultCurve(
            sensorID: defaultSensorID,
            minRPM: fan.minRPM ?? 1500,
            maxRPM: fan.maxRPM ?? 4000
        )
    }

    private func formatRPM(_ value: Double?, fallback: Int) -> String {
        if let v = value { return "\(Int(v)) RPM" }
        return "\(fallback) RPM"
    }

    // MARK: - 行为

    private func currentDraft() -> FanMode {
        switch draftKind {
        case .auto:  return .auto
        case .fixed: return .fixed(rpm: draftRPM)
        case .curve: return .curve(draftCurve)
        }
    }

    private func apply(_ mode: FanMode) {
        draftKind = mode.kind
        if mode.kind == .fixed { draftRPM = mode.fixedRPM }
        if mode.kind == .curve, let c = mode.curve { draftCurve = c }
        service.apply(mode, to: fan.index)
    }

    private func loadDraftFromService() {
        let m = service.modes[fan.index] ?? .auto
        draftKind = m.kind
        switch m.kind {
        case .fixed:
            draftRPM = m.fixedRPM
        case .curve:
            if let c = m.curve { draftCurve = c }
        case .auto:
            if let target = fan.targetRPM, target > 0 {
                draftRPM = target
            } else {
                let lo = fan.minRPM ?? 1500
                let hi = fan.maxRPM ?? 4000
                draftRPM = (lo + hi) / 2
            }
        }
    }
}
