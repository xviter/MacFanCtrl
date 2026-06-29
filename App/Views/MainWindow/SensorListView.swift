import SwiftUI

/// 传感器分组列表：按 `SensorCategory` 分区，每行显示名称 + 温度 + 彩色徽章。
struct SensorListView: View {
    @ObservedObject var service: SensorService

    /// 当前传感器按类别分组（每组内已按名称排序）。
    private var grouped: [(SensorCategory, [Sensor])] {
        let dict = Dictionary(grouping: service.sensors, by: { $0.category })
        return dict
            .map { ($0.key, $0.value) }
            .sorted { $0.0.order < $1.0.order }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            if service.sensors.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(grouped, id: \.0) { (category, sensors) in
                        Section {
                            ForEach(sensors) { sensor in
                                SensorRow(sensor: sensor)
                            }
                        } header: {
                            Label(category.rawValue, systemImage: category.symbol)
                                .font(.headline)
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "thermometer.medium")
                .foregroundStyle(.tint)
            Text("温度传感器")
                .font(.title3.weight(.semibold))
            Spacer()
            if let date = service.lastUpdate {
                Text("更新于 \(date.formatted(date: .omitted, time: .standard)) · \(service.lastSampleCount) 个")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("正在读取温度传感器…")
                .foregroundStyle(.secondary)
                .font(.callout)
            Text("如果长时间无数据，请确认应用未被沙盒化，且 macOS 版本 ≥ 13。")
                .foregroundStyle(.tertiary)
                .font(.caption)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 单行：[●] 显示名 + 位置副标题 ........ 温度
private struct SensorRow: View {
    let sensor: Sensor

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(sensor.color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(sensor.displayName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(sensor.location)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(formatted(sensor.temperature))
                .font(.body.monospacedDigit())
                .foregroundStyle(sensor.color)
        }
        .help("\(sensor.name)  ·  \(sensor.location)")
    }

    private func formatted(_ value: Double) -> String {
        String(format: "%.1f °C", value)
    }
}

#Preview {
    let svc = SensorService()
    return SensorListView(service: svc)
        .frame(width: 480, height: 480)
}
