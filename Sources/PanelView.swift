import SwiftUI

/// 登录项开关的状态壳。
/// 不用 @State：macOS 27 SDK 里 @State 是宏实现，宏插件只随完整 Xcode 提供，
/// 而本项目刻意只依赖 Command Line Tools。
final class LoginModel: ObservableObject {
    @Published var enabled: Bool = LoginItem.isEnabled
    /// 系统真实状态与勾选框不一致时的说明，避免"勾了但没生效"却看不出来。
    @Published var hint: String?
    @Published var canOpenSettings: Bool = false

    init() {
        refreshStatus()
    }

    func apply(_ value: Bool) {
        _ = LoginItem.set(value)
        refreshStatus()
    }

    private func refreshStatus() {
        enabled = LoginItem.isEnabled
        switch LoginItem.state {
        case .enabled:
            hint = nil
            canOpenSettings = false
        case .requiresApproval:
            hint = "已登记，需在系统设置里批准"
            canOpenSettings = true
        case .notFound:
            hint = "系统未识别此 app 的位置，建议移到 ~/Applications"
            canOpenSettings = false
        case .disabled:
            hint = LoginItem.lastError.map { "设置失败：\($0)" }
            canOpenSettings = false
        }
    }
}

struct PanelView: View {

    @ObservedObject var model: PowerModel
    @ObservedObject var login: LoginModel

    private var snap: PowerSnapshot? { model.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("电源")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Text(headerText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .padding(.bottom, 10)

            row("适配器", adapterText)
            row("系统负载", watts(snap?.systemWatts), note: snap?.systemLoadIsMeasured == true ? "遥测" : "推算")

            divider

            row("电池功率", watts(snap?.batteryWatts), dot: stateColor)
            row("电流 / 电压", currentText)
            row("电量", snap?.chargePercent.map { "\($0) %" } ?? "—")
            row("电池温度", snap?.temperatureC.map { String(format: "%.1f ℃", $0) } ?? "—")
            row("限充原因", snap?.chargingReasonText ?? "—")
                .help("原始码 NotChargingReason = \(snap?.notChargingReason.map { "\($0)" } ?? "—")")

            divider

            HStack(alignment: .center) {
                Button("退出") { NSApp.terminate(nil) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(size: 11))
                Spacer()
                Toggle("登录时启动", isOn: Binding(
                    get: { login.enabled },
                    set: { login.apply($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            }
            .padding(.top, 2)

            if let hint = login.hint {
                HStack(spacing: 6) {
                    Text(hint)
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    if login.canOpenSettings {
                        Button("打开设置") { LoginItem.openSystemSettings() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10))
                            .foregroundColor(.accentColor)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(14)
        .frame(width: 330)
    }

    // MARK: - 文案

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// 带秒级时间戳，用来直接看出刷新是否活着——数字不变不等于没刷新。
    private var headerText: String {
        let interval = Int(PowerModel.refreshInterval)
        guard let ts = snap?.timestamp else { return "\(interval) s" }
        return "\(interval) s · " + Self.clock.string(from: ts)
    }

    private var adapterText: String {
        guard let s = snap, s.externalConnected else { return "未接电源" }
        guard let v = s.adapterInputVoltageMV, let a = s.adapterInputCurrentMA else {
            return s.adapterWatts.map { String(format: "%.1f W", $0) } ?? "已接电源"
        }
        let w = s.adapterWatts.map { String(format: " · %.1f W", $0) } ?? ""
        return String(format: "%.2f V · %.2f A", Double(v) / 1000, Double(a) / 1000) + w
    }

    private var currentText: String {
        guard let s = snap, let v = s.batteryVoltageMV, let a = s.batteryCurrentMA else { return "—" }
        return String(format: "%d mA · %.2f V", a, Double(v) / 1000)
    }

    private func watts(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f W", value)
    }

    private var stateColor: Color {
        switch model.state {
        case .charging: return .secondary
        case .idle: return Color(nsColor: .tertiaryLabelColor)
        case .discharging: return .red
        case .unknown: return Color(nsColor: .tertiaryLabelColor)
        }
    }

    // MARK: - 组件

    private var divider: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(height: 0.5)
            .padding(.vertical, 6)
    }

    private func row(_ label: String, _ value: String, note: String? = nil, dot: Color? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let dot {
                Circle()
                    .fill(dot)
                    .frame(width: 6, height: 6)
                    .offset(y: -1)
            }
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
            if let note {
                Text(note)
                    .font(.system(size: 10))
                    .foregroundColor(Color(nsColor: .tertiaryLabelColor))
            }
        }
        .padding(.vertical, 5)
    }
}
