import SwiftUI

/// 菜单栏弹出面板：紧凑展示关键温度、风扇状态、模式控制入口。
struct MenuPopoverView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var sensors: SensorService
    @EnvironmentObject private var fans: FanService

    var onOpenMainWindow: () -> Void
    var onQuit: () -> Void

    private var stats: MenuBarStats {
        MenuBarStats.compute(sensors: sensors.sensors,
                             fans: fans.fans,
                             modes: fans.modes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            keyMetrics
            if !fans.fans.isEmpty {
                Divider()
                fanRows
            }
            Divider()
            actions
        }
        .padding(16)
        .frame(width: 320)
    }

    // MARK: - 子视图

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "fanblades.fill")
                .foregroundStyle(.tint)
            Text("MacFanCtrl")
                .font(.headline)
            Spacer()
            Text("v0.1.0")
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
        }
    }

    private var keyMetrics: some View {
        HStack(spacing: 16) {
            MetricCard(title: "温度",
                       value: stats.headlineTemp.map { String(format: "%.0f°C", $0) } ?? "--",
                       subtitle: stats.headlineTempName,
                       color: tempColor(stats.headlineTemp))
            MetricCard(title: "平均 RPM",
                       value: stats.averageRPM.map { "\(Int($0))" } ?? "--",
                       subtitle: stats.anyManualFan ? "手动控制中" : "自动模式",
                       color: stats.anyManualFan ? .orange : .green)
        }
    }

    @ViewBuilder
    private var fanRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("风扇")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(fans.fans) { fan in
                FanCompactRow(fan: fan, mode: fans.modes[fan.index])
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if stats.anyManualFan {
                Button {
                    fans.restoreAllAuto()
                } label: {
                    Label("全部恢复 Auto", systemImage: "arrow.uturn.backward.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Spacer()
            Button {
                onOpenMainWindow()
            } label: {
                Label("打开主窗口", systemImage: "macwindow")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button {
                onQuit()
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("退出 MacFanCtrl")
        }
    }

    private func tempColor(_ value: Double?) -> Color {
        guard let v = value else { return .secondary }
        switch v {
        case ..<40:  return .green
        case ..<60:  return .yellow
        case ..<80:  return .orange
        default:     return .red
        }
    }
}

// MARK: - 子组件

private struct MetricCard: View {
    let title: String
    let value: String
    let subtitle: String?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.monospacedDigit().weight(.semibold))
                .foregroundStyle(color)
            if let s = subtitle, !s.isEmpty {
                Text(s)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.secondary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct FanCompactRow: View {
    let fan: Fan
    let mode: FanMode?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "fan")
                .foregroundStyle(.tint)
                .imageScale(.small)
            Text(fan.name)
                .font(.callout)
            Spacer()
            if let rpm = fan.currentRPM {
                Text("\(Int(rpm)) RPM")
                    .font(.callout.monospacedDigit())
            } else {
                Text("--")
                    .foregroundStyle(.tertiary)
                    .font(.callout.monospacedDigit())
            }
            badge
        }
    }

    @ViewBuilder
    private var badge: some View {
        switch mode?.kind {
        case .fixed:
            Text("固定")
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Color.orange.opacity(0.18), in: Capsule())
                .foregroundStyle(.orange)
        case .curve:
            Text("曲线")
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Color.purple.opacity(0.18), in: Capsule())
                .foregroundStyle(.purple)
        case .auto, .none:
            Text("自动")
                .font(.caption2)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(Color.green.opacity(0.15), in: Capsule())
                .foregroundStyle(.green)
        }
    }
}
