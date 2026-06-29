import Foundation
import ServiceManagement
import os.log

/// 封装 SMAppService 对 Helper 守护进程的安装 / 卸载 / 状态查询。
///
/// macOS 13+ 提供的 `SMAppService.daemon(plistName:)` API：
/// - 注册时由 macOS 弹窗或者要求用户去「设置 → 通用 → 登录项与扩展」批准
/// - 卸载即彻底删除 launchd plist
final class HelperInstaller: ObservableObject {
    static let log = OSLog(subsystem: "com.zhujun.macfanctrl", category: "installer")

    /// 当前安装状态。
    @Published private(set) var status: SMAppService.Status = .notRegistered
    /// 最近一次操作返回的错误（用于显示在 UI）。
    @Published private(set) var lastError: String?

    private let service = SMAppService.daemon(plistName: HelperConstants.daemonPlistName)

    init() {
        refreshStatus()
    }

    /// 刷新 status；任何注册/反注册操作之后都应该调用。
    func refreshStatus() {
        let newStatus = service.status
        if newStatus != status {
            os_log("Helper status: %{public}@",
                   log: Self.log, type: .info, String(describing: newStatus))
        }
        status = newStatus
    }

    /// 尝试注册 daemon。系统会要求用户批准。
    /// 注：register 是同步的，但是是否真正"已批准"需要等 status 更新。
    func install() {
        do {
            try service.register()
            lastError = nil
            os_log("SMAppService.register succeeded", log: Self.log, type: .info)
        } catch {
            let ns = error as NSError
            lastError = "\(ns.domain) \(ns.code): \(ns.localizedDescription)"
            os_log("SMAppService.register failed: %{public}@",
                   log: Self.log, type: .error, ns.description)
        }
        refreshStatus()
    }

    /// 反注册。
    func uninstall() {
        do {
            try service.unregister()
            lastError = nil
        } catch {
            let ns = error as NSError
            lastError = "\(ns.domain) \(ns.code): \(ns.localizedDescription)"
        }
        refreshStatus()
    }

    /// 打开「设置 → 登录项与扩展」面板，让用户手动批准。
    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// 是否进入"可用"状态（已启用，可建立 XPC 连接）。
    var isEnabled: Bool {
        status == .enabled
    }

    /// 给 UI 用的中文状态描述。
    var statusDescription: String {
        switch status {
        case .notRegistered:           return "未注册"
        case .enabled:                 return "已启用"
        case .requiresApproval:        return "等待用户批准"
        case .notFound:                return "未找到"
        @unknown default:              return "未知"
        }
    }
}
