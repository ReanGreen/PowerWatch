import AppKit
import SwiftUI

final class StatusItemController: NSObject {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let model: PowerModel
    private let login = LoginModel()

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

        model.onUpdate = { [weak self] in self?.refresh() }
        refresh()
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
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        NSApp.activate(ignoringOtherApps: true)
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
