import AppKit
import SwiftUI

final class StatusItemController: NSObject, NSPopoverDelegate {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model: PowerModel
    private let login = LoginModel()
    private var outsideClickMonitor: Any?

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
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self

        // .transient 的「点外面就关」只在应用内部可靠。菜单栏 app 把自己激活成前台后，
        // 点击 Safari 这类跨应用切换经常收不到关闭事件，面板就挂在那儿挡视线。
        // 这里再加两道路径，任一生效即可关闭：
        //   1) 本应用失活（切到别的 app）——不需要任何系统权限；
        //   2) 全局鼠标按下（点到桌面、别的窗口）——兜底，防止失活通知漏发。
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidResignActive),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )

        model.onUpdate = { [weak self] in self?.refresh() }
        refresh()
    }

    // MARK: - 面板关闭

    @objc private func applicationDidResignActive() {
        if popover.isShown { popover.performClose(nil) }
    }

    private func startOutsideClickMonitor() {
        stopOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.popover.isShown else { return }
                self.popover.performClose(nil)
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        stopOutsideClickMonitor()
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
