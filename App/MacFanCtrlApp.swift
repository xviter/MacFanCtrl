import SwiftUI
import AppKit

/// 菜单栏常驻应用入口。
///
/// 注意：LSUIElement=true 时使用 SwiftUI 的 `Window`/`WindowGroup` 场景会引发
/// 启动即自动打开窗口、`openWindow` 行为不稳等问题。这里改为：
///   - Scene 仅放一个 `Settings`（在 accessory App 上不显示），避免 SwiftUI 自动建窗
///   - 主窗口由 `AppDelegate` 用 NSHostingController + NSWindow 按需创建
@main
struct MacFanCtrlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
