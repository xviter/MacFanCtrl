import AppKit
import SwiftUI

/// 主窗口的 AppKit 容器：在 LSUIElement 应用里精确控制窗口生命周期。
final class MainWindowController: NSObject, NSWindowDelegate {
    private let services: AppServices
    private var window: NSWindow?

    init(services: AppServices) {
        self.services = services
        super.init()
    }

    func showWindow() {
        if window == nil {
            window = makeWindow()
        }
        // 临时进 Dock，让用户可 Cmd+Tab；关闭后退回 accessory
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let root = MainView()
            .environmentObject(services)
            .environmentObject(services.sensors)
            .environmentObject(services.fans)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Mac 风扇控制"
        window.setContentSize(NSSize(width: 920, height: 600))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        window.setFrameAutosaveName("MacFanCtrl.MainWindow")
        return window
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
