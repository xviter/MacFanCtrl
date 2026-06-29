import AppKit
import SwiftUI
import Combine

/// 菜单栏 NSStatusItem 控制器。
///
/// M1：占位文字 + 简易菜单
/// M7：实时刷新温度/RPM 标题 + 左键点击弹出 NSPopover（SwiftUI 内容）
final class StatusItemController: NSObject, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables: Set<AnyCancellable> = []
    private var refreshTimer: Timer?

    /// 由 AppDelegate 注入。
    var services: AppServices?

    /// 用户点击「打开主窗口」时的回调。
    var onOpenMainWindow: (() -> Void)?
    /// 用户点击「退出」时的回调。
    var onQuit: (() -> Void)?

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            configureButtonAppearance(button)
            button.target = self
            button.action = #selector(handleButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        startObservingStats()
        rebuildContextMenu() // 右键菜单（备用，不显示在左键时）
    }

    private func configureButtonAppearance(_ button: NSStatusBarButton) {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        button.image = NSImage(systemSymbolName: "fanblades", accessibilityDescription: "MacFanCtrl")?
            .withSymbolConfiguration(config)
        button.imagePosition = .imageLeft
        button.imageHugsTitle = true
        button.title = " --"
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.toolTip = "MacFanCtrl"
    }

    // MARK: - 标题刷新

    private func startObservingStats() {
        guard let services else { return }
        // Combine：监听 sensors / fans / modes 任一变化 → 刷新标题
        let sensorsP = services.sensors.$sensors.map { _ in () }.eraseToAnyPublisher()
        let fansP    = services.fans.$fans.map    { _ in () }.eraseToAnyPublisher()
        let modesP   = services.fans.$modes.map   { _ in () }.eraseToAnyPublisher()

        Publishers.Merge3(sensorsP, fansP, modesP)
            .throttle(for: .milliseconds(500), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in self?.refreshTitle() }
            .store(in: &cancellables)

        // 兜底定时器（万一发布流没启动也至少 2s 一次）
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refreshTitle()
        }
        refreshTitle()
    }

    private func refreshTitle() {
        guard let services, let button = statusItem?.button else { return }
        let stats = MenuBarStats.compute(sensors: services.sensors.sensors,
                                         fans: services.fans.fans,
                                         modes: services.fans.modes)
        button.title = " " + stats.titleString
        button.toolTip = composeToolTip(stats)

        // 手动模式时图标变暖色提示
        let config = NSImage.SymbolConfiguration(pointSize: 13,
                                                 weight: stats.anyManualFan ? .semibold : .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors:
                stats.anyManualFan ? [.systemOrange] : [.labelColor]))
        button.image = NSImage(systemSymbolName: "fanblades", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    private func composeToolTip(_ stats: MenuBarStats) -> String {
        var lines: [String] = ["MacFanCtrl"]
        if let t = stats.headlineTemp, let n = stats.headlineTempName {
            lines.append("\(n): \(String(format: "%.1f", t))°C")
        }
        if let r = stats.averageRPM {
            lines.append("平均风扇: \(Int(r)) RPM")
        }
        if stats.anyManualFan {
            lines.append("⚠️ 部分风扇处于手动控制")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - 点击 → 弹出 Popover / 右键菜单

    @objc private func handleButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(sender)
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        if let pop = popover, pop.isShown {
            pop.performClose(nil)
            return
        }
        let pop = popover ?? makePopover()
        pop.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        // 确保 popover 内的 SwiftUI 拿到焦点（点击空白处会自动关闭）
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makePopover() -> NSPopover {
        guard let services else { fatalError("services not injected") }
        let pop = NSPopover()
        pop.behavior = .transient   // 点外部自动关闭
        pop.animates = true
        pop.delegate = self

        let root = MenuPopoverView(
            onOpenMainWindow: { [weak self] in
                self?.popover?.performClose(nil)
                self?.onOpenMainWindow?()
            },
            onQuit: { [weak self] in
                self?.popover?.performClose(nil)
                self?.onQuit?()
            }
        )
        .environmentObject(services)
        .environmentObject(services.sensors)
        .environmentObject(services.fans)

        pop.contentViewController = NSHostingController(rootView: root)
        popover = pop
        return pop
    }

    private func rebuildContextMenu() {
        let menu = NSMenu()
        let openItem = NSMenuItem(title: "打开主窗口", action: #selector(handleOpenFromContextMenu),
                                  keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 MacFanCtrl", action: #selector(handleQuitFromContextMenu),
                                  keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        // 不直接设置 statusItem.menu（那样会"吃掉"左键），需要时弹一次
        contextMenu = menu
    }
    private var contextMenu: NSMenu?

    private func showContextMenu(_ sender: NSStatusBarButton) {
        guard let menu = contextMenu else { return }
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        // 立即清掉，避免下次左键也弹菜单
        DispatchQueue.main.async { [weak self] in
            self?.statusItem?.menu = nil
        }
    }

    @objc private func handleOpenFromContextMenu() { onOpenMainWindow?() }
    @objc private func handleQuitFromContextMenu() { onQuit?() }
}
