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

        // 与面板同一套语义：充电绿、取电红、挂空灰。
        // 旧版充电时用 labelColor，和普通文字同色，等于没有状态信号。
        let color: NSColor
        switch model.state {
        case .discharging: color = .systemRed
        case .charging:    color = .systemGreen
        case .idle:        color = .secondaryLabelColor
        case .unknown:     color = .tertiaryLabelColor
        }

        // 只显示瓦数：系统自带的电池图标已经给出电量，再放一个等于重复。
        button.attributedTitle = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                .foregroundColor: color
            ]
        )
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
