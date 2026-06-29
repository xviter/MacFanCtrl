import Foundation

/// 应用级服务容器：把所有长生命周期的服务汇聚在一处，便于注入到视图层与菜单栏。
///
/// 由 `AppDelegate` 在启动时实例化并持有，通过环境对象传给 SwiftUI。
final class AppServices: ObservableObject {
    let sensors: SensorService
    let fans: FanService
    let helper: HelperConnection
    let installer: HelperInstaller
    let presets: PresetStore
    let launchAtLogin: LaunchAtLogin

    init() {
        self.sensors = SensorService()
        self.fans = FanService()
        self.helper = HelperConnection()
        self.installer = HelperInstaller()
        self.presets = PresetStore()
        self.launchAtLogin = LaunchAtLogin()
        // 把依赖反向注入到 fanService：曲线模式需要读传感器，写入需要 helper
        self.fans.helperConnection = self.helper
        self.fans.sensorService = self.sensors
    }

    /// App 启动后调用，启动所有后台轮询。
    func start() {
        sensors.start()
        fans.start()
        installer.refreshStatus()
        launchAtLogin.refresh()
        // 不管 SMAppService 是否记录已注册（手动 launchctl 加载的情况下也要能用），
        // 都尝试一次 XPC 连接；NSXPCConnection 自身会决定能否真正建链
        helper.connect()
    }

    func stop() {
        sensors.stop()
        fans.stop()
        helper.disconnect()
    }

    /// 用户在 UI 上点击「安装 Helper」后调用。
    func installHelperAndConnect() {
        installer.install()
        if installer.isEnabled {
            helper.connect()
        }
    }

    /// 应用某个预设：根据当前 fans 解析出每个风扇的 FanMode 并下发。
    func applyPreset(_ preset: Preset) {
        presets.setActive(preset.id)
        let modes = presets.resolveModes(for: preset, against: fans.fans)
        for (fanIndex, mode) in modes {
            fans.apply(mode, to: fanIndex)
        }
    }

    /// 把当前所有风扇模式快照保存为新的自定义预设。
    @discardableResult
    func saveCurrentAsCustomPreset(name: String) -> Preset {
        presets.saveCurrentAsCustom(name: name, modes: fans.modes)
    }
}
