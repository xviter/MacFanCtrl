import SwiftUI

/// 主窗口根视图。
struct MainView: View {
    @EnvironmentObject private var services: AppServices
    @EnvironmentObject private var sensors: SensorService
    @EnvironmentObject private var fans: FanService

    @State private var selectedFanIndex: Int?

    var body: some View {
        NavigationSplitView {
            FanListView(service: fans, selection: $selectedFanIndex)
                .navigationSplitViewColumnWidth(min: 260, ideal: 320)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PresetBar(store: services.presets,
                              launchAtLogin: services.launchAtLogin)

                    HelperBanner(installer: services.installer,
                                 connection: services.helper) {
                        services.installHelperAndConnect()
                    }

                    if let idx = selectedFanIndex,
                       let fan = fans.fans.first(where: { $0.index == idx }) {
                        FanDetailView(fan: fan, service: fans, sensors: sensors)
                    } else {
                        FanDetailPlaceholder()
                    }

                    SensorListView(service: sensors)
                        .frame(minHeight: 240)
                }
                .padding(20)
            }
        }
        .onAppear {
            // 默认选中第一个风扇
            if selectedFanIndex == nil {
                selectedFanIndex = fans.fans.first?.index
            }
        }
        .onChange(of: fans.fans) { newValue in
            // 风扇列表首次出现 / 重排时，确保有选中项
            if selectedFanIndex == nil {
                selectedFanIndex = newValue.first?.index
            } else if !newValue.contains(where: { $0.index == selectedFanIndex }) {
                selectedFanIndex = newValue.first?.index
            }
        }
    }
}

/// 没有选中风扇时的占位卡。
private struct FanDetailPlaceholder: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.point.left")
                .font(.title)
                .foregroundStyle(.secondary)
            Text("从左侧选择一个风扇查看与控制")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(14)
        .background(Color.secondary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 10))
    }
}

#Preview {
    let services = AppServices()
    return MainView()
        .environmentObject(services)
        .environmentObject(services.sensors)
        .environmentObject(services.fans)
        .frame(width: 980, height: 700)
}
