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
        refreshStatus(showNotFoundHint: false)
    }

    func apply(_ value: Bool) {
        _ = LoginItem.set(value)
        refreshStatus(showNotFoundHint: true)
    }

    private func refreshStatus(showNotFoundHint: Bool) {
        enabled = LoginItem.isEnabled
        switch LoginItem.state {
        case .enabled:
            hint = nil
            canOpenSettings = false
        case .requiresApproval:
            hint = "已登记，需在系统设置里批准"
            canOpenSettings = true
        case .notFound:
            // 没打算用自启的人，不该一开面板就看到一行橙字。
            // 只有真的点了开关、发现没生效时才提示，并说清真正原因是签名而不是路径。
            hint = showNotFoundHint ? "登录项不可用：ad-hoc 签名未被系统接受" : nil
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
            HStack(spacing: 6) {
                Text("电源")
                    .font(.system(size: 13, weight: .medium))
                Text(stateText)
                    .font(.system(size: 11))
                    .foregroundColor(stateColor)
                Spacer()
                // 倒计时需要每秒走字。TimelineView 只在面板可见时驱动它，关掉即停，不需要额外定时器。
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(countdownText(at: context.date))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.bottom, 10)

            row("适配器", adapterText)
            row("系统负载", watts(snap?.systemWatts), note: systemLoadNote)

            divider

            row("电池功率", snap?.batteryPowerText ?? "-", dot: stateColor)
            row("电流 / 电压", currentText)
            row("电量", snap?.chargePercent.map { "\($0) %" } ?? "-")
            row("电池温度", snap?.temperatureC.map { String(format: "%.1f ℃", $0) } ?? "-")
            row("限充原因", snap?.chargingReasonText ?? "-")
                .help("原始码 NotChargingReason = \(snap?.notChargingReason.map { "\($0)" } ?? "-")")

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

    /// 距离系统下一次刷新还有多少秒。下一次的时刻由 PowerModel 按实测周期给出；
    /// 面板可见时由 TimelineView 每秒重算，不可见时不跑。
    private func countdownText(at now: Date) -> String {
        guard let next = model.nextUpdateAt else { return "等待数据" }
        let remaining = next.timeIntervalSince(now)
        if remaining <= 0 { return "即将更新" }
        return "\(Int(ceil(remaining))) 秒后更新"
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
        guard let s = snap, let v = s.batteryVoltageMV, s.batteryCurrentMA != nil else { return "-" }
        return s.batteryCurrentText + String(format: " · %.2f V", Double(v) / 1000)
    }

    private func watts(_ value: Double?) -> String {
        guard let value else { return "-" }
        return String(format: "%.1f W", value)
    }

    /// 系统负载无有效数值时不带来源标注，避免出现「- 推算」这种自相矛盾的组合。
    private var systemLoadNote: String? {
        guard let s = snap, s.systemWatts != nil else { return nil }
        return s.systemLoadIsMeasured ? "遥测" : "推算"
    }

    /// 三种状态的配色与系统电池图标的语义对齐：充电绿、取电红、挂空灰。
    /// 旧版把「充电」画成 secondary 灰色，读起来和「没在动」没区别，是最主要的误读来源。
    private var stateColor: Color {
        switch model.state {
        case .charging: return Color(nsColor: .systemGreen)
        case .idle: return Color(nsColor: .secondaryLabelColor)
        case .discharging: return Color(nsColor: .systemRed)
        case .unknown: return Color(nsColor: .tertiaryLabelColor)
        }
    }

    private var stateText: String {
        switch model.state {
        case .charging: return "充电中"
        case .idle: return "挂空"
        case .discharging: return "取电中"
        case .unknown: return "-"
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
