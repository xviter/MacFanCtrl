import AppKit
import SwiftUI

/// 全局 AppDelegate：
/// - 启动菜单栏 NSStatusItem
/// - 创建并持有 AppServices（传感器/风扇等后台服务）
/// - 按需创建/显示主窗口（NSHostingController + NSWindow）
/// - 退出时把所有风扇恢复到 Auto（M5 实现）
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let services = AppServices()
    private var statusItemController: StatusItemController?
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        services.start()

        let controller = StatusItemController()
        controller.services = services
        controller.onOpenMainWindow = { [weak self] in self?.showMainWindow() }
        controller.onQuit = { NSApp.terminate(nil) }
        controller.install()
        self.statusItemController = controller
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 关键：把所有被我们设为 forced 的风扇恢复回 Auto，避免遗留状态
        // 这里 applicationWillTerminate 在主线程被调用，restoreAllAutoSync
        // 内部会 dispatch 到背景线程发 XPC 调用，并 sem.wait 等回到主线程返回
        if services.installer.isEnabled {
            _ = services.helper.restoreAllAutoSync(timeout: 1.5)
        }
        services.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - 主窗口

    private func showMainWindow() {
        if mainWindowController == nil {
            mainWindowController = MainWindowController(services: services)
        }
        mainWindowController?.showWindow()
    }
}
