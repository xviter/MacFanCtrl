import SwiftUI

/// 风扇曲线编辑器：在温度 × RPM 二维平面上展示 / 拖拽 / 增删控制点。
///
/// - 横轴：温度（默认 20..100 °C）
/// - 纵轴：RPM（默认 风扇 minRPM..maxRPM，传入时给）
/// - 拖动 ●：移动该控制点
/// - 双击空白：在该位置新建一个控制点
/// - 长按 ●：删除该控制点（至少保留两个）
/// - 红色竖线：当前传感器温度（实时）
struct FanCurveEditor: View {
    @Binding var curve: FanCurve
    /// 当前选中的传感器（用于显示实时温度参考线）。
    let currentSensorTemp: Double?
    /// 曲线 Y 轴范围（一般由风扇硬件 min/max 决定）。
    let rpmRange: ClosedRange<Double>
    /// 曲线 X 轴范围。
    let tempRange: ClosedRange<Double>

    /// 拖拽中的点 id；用于禁用其它点的命中。
    @State private var draggingID: UUID?

    /// 内边距，让控制点圆圈不被裁掉。
    private let inset: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let plot = CGRect(x: inset, y: inset,
                              width: max(0, geo.size.width - inset * 2),
                              height: max(0, geo.size.height - inset * 2))
            ZStack {
                // 背景 + 网格
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.08))
                gridLines(in: plot)
                axisLabels(in: plot, totalSize: geo.size)

                // 曲线线段
                curvePath(in: plot)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineJoin: .round))

                // 当前温度参考线
                if let t = currentSensorTemp, tempRange.contains(t) {
                    let x = mapX(t, in: plot)
                    Path { p in
                        p.move(to: CGPoint(x: x, y: plot.minY))
                        p.addLine(to: CGPoint(x: x, y: plot.maxY))
                    }
                    .stroke(Color.red.opacity(0.6),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    Text("\(String(format: "%.1f", t))°C")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.red)
                        .padding(.horizontal, 4)
                        .background(Color(white: 1).opacity(0.7), in: Capsule())
                        .position(x: x, y: plot.minY + 8)
                }

                // 控制点
                ForEach($curve.points) { pointBinding in
                    handle(for: pointBinding, in: plot)
                }
            }
            // 双击空白添加一个点
            .gesture(
                SpatialTapGesture(count: 2)
                    .onEnded { e in
                        let p = e.location
                        guard plot.contains(p) else { return }
                        let temp = mapXInverse(p.x, in: plot)
                        let rpm = mapYInverse(p.y, in: plot)
                        var newPoints = curve.points
                        newPoints.append(FanCurvePoint(temperature: temp, rpm: rpm))
                        curve.points = newPoints
                        curve.normalize()
                    }
            )
        }
        .frame(height: 240)
    }

    // MARK: - 子层

    private func gridLines(in plot: CGRect) -> some View {
        Path { path in
            // 竖线（每 10°C 一条）
            let tempStep = 10.0
            var t = ceil(tempRange.lowerBound / tempStep) * tempStep
            while t <= tempRange.upperBound {
                let x = mapX(t, in: plot)
                path.move(to: CGPoint(x: x, y: plot.minY))
                path.addLine(to: CGPoint(x: x, y: plot.maxY))
                t += tempStep
            }
            // 横线（4 等分）
            for i in 0...4 {
                let y = plot.minY + plot.height * CGFloat(i) / 4
                path.move(to: CGPoint(x: plot.minX, y: y))
                path.addLine(to: CGPoint(x: plot.maxX, y: y))
            }
        }
        .stroke(Color.secondary.opacity(0.18), lineWidth: 0.5)
    }

    private func axisLabels(in plot: CGRect, totalSize: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            // X 轴起止
            Text("\(Int(tempRange.lowerBound))°C")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .position(x: plot.minX + 14, y: plot.maxY + 6)
            Text("\(Int(tempRange.upperBound))°C")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .position(x: plot.maxX - 14, y: plot.maxY + 6)
            // Y 轴起止
            Text("\(Int(rpmRange.upperBound))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                .position(x: plot.minX - 4, y: plot.minY + 6)
            Text("\(Int(rpmRange.lowerBound))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                .position(x: plot.minX - 4, y: plot.maxY - 6)
        }
    }

    private func curvePath(in plot: CGRect) -> Path {
        Path { path in
            let sorted = curve.points.sorted { $0.temperature < $1.temperature }
            guard !sorted.isEmpty else { return }
            // 左端 clamp
            let firstPt = sorted.first!
            let leftY = mapY(firstPt.rpm, in: plot)
            path.move(to: CGPoint(x: plot.minX, y: leftY))
            for p in sorted {
                let pt = CGPoint(x: mapX(p.temperature, in: plot),
                                 y: mapY(p.rpm, in: plot))
                path.addLine(to: pt)
            }
            // 右端 clamp
            let lastPt = sorted.last!
            let rightY = mapY(lastPt.rpm, in: plot)
            path.addLine(to: CGPoint(x: plot.maxX, y: rightY))
        }
    }

    private func handle(for pointBinding: Binding<FanCurvePoint>, in plot: CGRect) -> some View {
        let point = pointBinding.wrappedValue
        let pos = CGPoint(x: mapX(point.temperature, in: plot),
                          y: mapY(point.rpm, in: plot))
        return Circle()
            .fill(Color.accentColor)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .frame(width: 14, height: 14)
            .shadow(color: .accentColor.opacity(0.5), radius: 4)
            .position(pos)
            .overlay(
                // hover tooltip 显示当前值
                Text(tooltip(point))
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.thinMaterial, in: Capsule())
                    .offset(x: 0, y: -20)
                    .position(pos)
            )
            .gesture(dragGesture(for: pointBinding, in: plot))
            .contextMenu {
                Button(role: .destructive) {
                    if let idx = curve.points.firstIndex(of: point) {
                        if curve.points.count > 2 {
                            curve.points.remove(at: idx)
                            curve.normalize()
                        }
                    }
                } label: {
                    Label("删除此控制点", systemImage: "trash")
                }
            }
    }

    private func dragGesture(for pointBinding: Binding<FanCurvePoint>,
                             in plot: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let p = clamp(value.location, in: plot)
                let newTemp = round(mapXInverse(p.x, in: plot))
                let newRPM  = round(mapYInverse(p.y, in: plot) / 50) * 50
                pointBinding.wrappedValue.temperature = newTemp
                pointBinding.wrappedValue.rpm        = newRPM
                draggingID = pointBinding.wrappedValue.id
            }
            .onEnded { _ in
                draggingID = nil
                curve.normalize()
            }
    }

    private func tooltip(_ p: FanCurvePoint) -> String {
        "\(Int(p.temperature))° / \(Int(p.rpm))"
    }

    // MARK: - 坐标映射

    private func mapX(_ temp: Double, in plot: CGRect) -> CGFloat {
        let span = tempRange.upperBound - tempRange.lowerBound
        let t = (temp - tempRange.lowerBound) / span
        return plot.minX + plot.width * CGFloat(t)
    }

    private func mapY(_ rpm: Double, in plot: CGRect) -> CGFloat {
        let span = rpmRange.upperBound - rpmRange.lowerBound
        let t = (rpm - rpmRange.lowerBound) / span
        // Y 轴反向：高 RPM 在上
        return plot.maxY - plot.height * CGFloat(t)
    }

    private func mapXInverse(_ x: CGFloat, in plot: CGRect) -> Double {
        let t = (x - plot.minX) / max(plot.width, 1)
        let span = tempRange.upperBound - tempRange.lowerBound
        return tempRange.lowerBound + Double(t) * span
    }

    private func mapYInverse(_ y: CGFloat, in plot: CGRect) -> Double {
        let t = (plot.maxY - y) / max(plot.height, 1)
        let span = rpmRange.upperBound - rpmRange.lowerBound
        return rpmRange.lowerBound + Double(t) * span
    }

    private func clamp(_ p: CGPoint, in plot: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(p.x, plot.minX), plot.maxX),
            y: min(max(p.y, plot.minY), plot.maxY)
        )
    }
}

#Preview {
    struct Wrap: View {
        @State var curve = FanCurve.defaultCurve(sensorID: "demo")
        var body: some View {
            FanCurveEditor(curve: $curve,
                           currentSensorTemp: 55,
                           rpmRange: 0...4500,
                           tempRange: 20...100)
                .padding()
                .frame(width: 480, height: 320)
        }
    }
    return Wrap()
}
