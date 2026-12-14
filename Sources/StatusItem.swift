import AppKit
import SwiftUI

final class StatusItemController: NSObject, NSPopoverDelegate {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model: PowerModel
    private let login = LoginModel()
    private var outsideClickMonitor: Any?
    private var keyMonitor: Any?
    private var screenObserver: NSObjectProtocol?

    /// 右键菜单：面板里找退出太隐晦，这里给一个明确的入口。
    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        let open = NSMenuItem(title: "打开面板", action: #selector(showPopover), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 PowerWatch", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }()

    init(model: PowerModel) {
        self.model = model
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleClick)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let hosting = NSHostingController(rootView: PanelView(model: model, login: login))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        // 必须是 applicationDefined：transient 的关闭由 AppKit 判定，它不知道「屏幕」这回事，
        // 判定权放在我们手里，才能做到「点别的屏不关、点同一块屏才关」。
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.delegate = self

        // 多屏：面板打开期间，只有落在「面板所在屏」的点击才关闭它；
        // 其它屏上的任何点击都保留面板。这里没有常驻进程，监听只在打开期间存在。
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // 面板所在屏被拔掉/合并时，窗口会失去所属屏幕，留在原地没有意义。
            guard let self, self.popover.isShown else { return }
            if self.panelWindow?.screen == nil { self.popover.performClose(nil) }
        }

        model.onUpdate = { [weak self] in self?.refresh() }
        refresh()
    }

    // MARK: - 面板关闭

    private var panelWindow: NSWindow? {
        popover.contentViewController?.view.window
    }

    private func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    private func screenContaining(_ point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
    }

    /// 点击是否应该关闭面板：仅当它落在面板所在的那块屏上。
    /// 拿不到屏幕信息时按「该关」处理——宁可多关，也不要留一个关不掉的面板。
    private func shouldDismiss(forClickAt point: NSPoint) -> Bool {
        guard let panelScreen = panelWindow?.screen,
              let clickScreen = screenContaining(point) else { return true }
        return displayID(of: panelScreen) == displayID(of: clickScreen)
    }

    private func startOutsideClickMonitor() {
        stopOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.popover.isShown else { return }
                if self.shouldDismiss(forClickAt: NSEvent.mouseLocation) {
                    self.popover.performClose(nil)
                }
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    /// Esc 关闭。全局点击监听收不到我们应用内部的按键，所以用本地监听。
    private func startKeyMonitor() {
        stopKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown else { return event }
            if event.keyCode == 53 {          // Esc
                self.popover.performClose(nil)
                return nil
            }
            return event
        }
    }

    private func stopKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        stopOutsideClickMonitor()
        stopKeyMonitor()
    }

    private func refresh() {
        guard let button = statusItem.button else { return }

        let text: String
        if let load = model.snapshot?.systemWatts {
            text = String(format: "%.1f W", load)
        } else {
            text = "— W"
        }

        // 与面板同一套语义（充电绿、取电红、挂空灰），但**大幅降饱和**：
        // 菜单栏是常驻元素，系统级的高饱和绿/红会一直抢占注意力。
        // 面板是用户主动打开的，那边继续用 systemGreen / systemRed。
        let isDark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let color = Self.menuBarColor(for: model.state, isDark: isDark)

        // 只显示瓦数：系统自带的电池图标已经给出电量，再放一个等于重复。
        button.attributedTitle = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: color
            ]
        )
    }

    // MARK: - 菜单栏配色

    /// 低饱和版本。浅色菜单栏用更深的色值保证可读，深色菜单栏用更亮的色值，
    /// 免得暗绿糊在深色背景里。取的是 button 的实际外观，切换深浅色后 2 秒内跟上。
    private static func menuBarColor(for state: PowerState, isDark: Bool) -> NSColor {
        switch state {
        case .charging:
            return isDark
                ? NSColor(srgbRed: 0.47, green: 0.66, blue: 0.51, alpha: 1)
                : NSColor(srgbRed: 0.29, green: 0.45, blue: 0.33, alpha: 1)
        case .discharging:
            return isDark
                ? NSColor(srgbRed: 0.78, green: 0.49, blue: 0.49, alpha: 1)
                : NSColor(srgbRed: 0.62, green: 0.35, blue: 0.35, alpha: 1)
        case .idle:
            return .secondaryLabelColor
        case .unknown:
            return .tertiaryLabelColor
        }
    }

    @objc private func handleClick() {
        guard let button = statusItem.button else { return }
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true

        if isSecondary {
            // 临时挂上 menu 再触发点击，让 AppKit 弹出原生菜单；弹完立即摘掉，
            // 否则左键也会变成弹菜单、面板就再也打不开了。
            statusItem.menu = contextMenu
            button.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePopover()
        }
    }

    @objc private func showPopover() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            startOutsideClickMonitor()
            startKeyMonitor()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }
}
