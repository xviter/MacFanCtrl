import SwiftUI

/// 主窗口左侧风扇栏：列出 SMC 探测到的风扇槽位，支持选中（驱动右侧详情）。
struct FanListView: View {
    @ObservedObject var service: FanService
    @Binding var selection: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Divider()

            if service.fans.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(service.fans, selection: $selection) { fan in
                    FanRow(fan: fan,
                           capability: service.capability,
                           mode: service.modes[fan.index])
                        .tag(fan.index as Int?)
                }
                .listStyle(.sidebar)
            }

            capabilityBanner
        }
        .padding(.vertical, 8)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "fan")
                .foregroundStyle(.tint)
            Text("风扇")
                .font(.title3.weight(.semibold))
            Spacer()
            if let date = service.lastUpdate {
                Text(date.formatted(date: .omitted, time: .standard))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "fan.slash")
                .font(.title)
                .foregroundStyle(.tertiary)
            Text(service.lastError ?? "未检测到风扇")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("MacBook Air 等无风扇机型属正常情况。")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var capabilityBanner: some View {
        switch service.capability {
        case .fullyReadable, .unavailable:
            EmptyView()
        case .metadataOnly:
            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("风扇转速暂时不可读")
                        .font(.callout.weight(.medium))
                    Text("需要先安装并启用 Helper。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(10)
            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12)
        }
    }
}

/// 单行：[图标] 名称 + RPM + 模式徽章。
private struct FanRow: View {
    let fan: Fan
    let capability: FanReadCapability
    let mode: FanMode?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "fanblades")
                    .foregroundStyle(.tint)
                Text(fan.name)
                    .font(.body.weight(.semibold))
                Spacer()
                modeBadge
            }
            HStack(spacing: 8) {
                if let rpm = fan.currentRPM {
                    Text("\(Int(rpm)) RPM")
                        .font(.body.monospacedDigit())
                } else {
                    Text("--")
                        .foregroundStyle(.tertiary)
                        .font(.body.monospacedDigit())
                }
                if let frac = fan.loadFraction {
                    ProgressView(value: frac)
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                        .frame(maxWidth: .infinity)
                } else if capability == .metadataOnly {
                    ProgressView(value: 0)
                        .progressViewStyle(.linear)
                        .tint(.gray)
                        .opacity(0.4)
                        .frame(maxWidth: .infinity)
                }
            }
            if let mn = fan.minRPM, let mx = fan.maxRPM {
                Text("范围 \(Int(mn))–\(Int(mx))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var modeBadge: some View {
        switch mode?.kind {
        case .fixed:
            Label("固定", systemImage: "scope")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.orange.opacity(0.18),
                            in: Capsule())
                .foregroundStyle(.orange)
        case .curve:
            Label("曲线", systemImage: "chart.xyaxis.line")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.purple.opacity(0.18),
                            in: Capsule())
                .foregroundStyle(.purple)
        case .auto, .none:
            Label("自动", systemImage: "wand.and.stars")
                .font(.caption)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.green.opacity(0.15),
                            in: Capsule())
                .foregroundStyle(.green)
        }
    }
}
