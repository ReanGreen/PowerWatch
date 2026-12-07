import Foundation
import ServiceManagement

/// 登录项走 SMAppService.mainApp，这是苹果给 app 自注册自启的唯一受支持接口。
///
/// 曾经尝试用 ~/Library/LaunchAgents 里的 plist 替代，被系统拦下：
/// 一旦 launchd 加载了该 agent，登记它的 app 再删这个文件会得到 EPERM
/// （同一文件用终端 rm 却能删）。那是系统对后台项的防篡改保护，不应绕。
enum LoginItem {

    enum State {
        case enabled
        case disabled
        case requiresApproval
        case notFound

        var isOn: Bool { self == .enabled }

        var text: String {
            switch self {
            case .enabled:          return "已登记，登录时自动启动"
            case .disabled:         return "未登记"
            case .requiresApproval: return "已登记，需在系统设置中批准"
            case .notFound:         return "不可用（ad-hoc 签名未被系统接受）"
            }
        }
    }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled:          return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered:    return .disabled
        case .notFound:         return .notFound
        @unknown default:       return .disabled
        }
    }

    static var isEnabled: Bool { state.isOn }

    private(set) static var lastError: String?

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        lastError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            lastError = error.localizedDescription
            NSLog("PowerWatch: 登录项设置失败 \(error.localizedDescription)")
            return false
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
