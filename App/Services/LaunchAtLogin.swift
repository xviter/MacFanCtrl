import Foundation
import ServiceManagement
import os.log

/// 「登录时启动」开关，基于 SMAppService.mainApp（macOS 13+）。
///
/// 与 Helper daemon 是两件事：mainApp 控制是否让用户登录时自动打开本 App，
/// daemon 控制是否安装那个 root 助手。
final class LaunchAtLogin: ObservableObject {
    static let log = OSLog(subsystem: "com.zhujun.macfanctrl", category: "launch")

    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var lastError: String?

    private let service = SMAppService.mainApp

    init() {
        refresh()
    }

    func refresh() {
        isEnabled = (service.status == .enabled)
    }

    /// 打开 / 关闭"登录时启动"。
    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
            } else {
                if service.status == .enabled {
                    try service.unregister()
                }
            }
            lastError = nil
        } catch {
            let ns = error as NSError
            lastError = "\(ns.localizedDescription) (\(ns.domain) \(ns.code))"
            os_log("LaunchAtLogin toggle failed: %{public}@",
                   log: Self.log, type: .error, ns.description)
        }
        refresh()
    }
}
