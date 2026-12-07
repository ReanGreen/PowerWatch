import Foundation
import Combine

enum PowerState {
    case charging      // 有电流流入电池
    case idle          // 插着电，但电池既不充也不放
    case discharging   // 正在从电池取电
    case unknown

    var label: String {
        switch self {
        case .charging: return "充电"
        case .idle: return "挂空"
        case .discharging: return "取电"
        case .unknown: return "未知"
        }
    }
}

/// 轮询 + 5 秒滑动窗口。
///
/// 关键事实（实测，非文档）：`PowerTelemetryData` 由系统**每 60 秒聚合刷新一次**，
/// 相位固定在每分钟的同一秒（如 :47），`UpdateTime` 每次正好 +60。
/// 所以「面板数字不动」不等于程序没刷新——多数时候是系统还没产出新数据。
/// 这里从 `UpdateTime` 的差值学习真实周期，并把一次读取对齐到该时刻之后，
/// 让界面跟系统同步，而不是各走各的 2 秒。
final class PowerModel: ObservableObject {

    /// 快速轮询间隔：用于电源事件（插拔）与状态判定的响应性，不决定数据新鲜度。
    static let refreshInterval: TimeInterval = 2

    /// 系统刷新周期的兜底值；首次观测到两次 UpdateTime 后会被实测值覆盖。
    static let defaultSystemPeriod: TimeInterval = 60

    @Published private(set) var snapshot: PowerSnapshot?
    @Published private(set) var state: PowerState = .unknown
    /// 系统下一次刷新这批数据的时刻。
    @Published private(set) var nextUpdateAt: Date?

    /// 每次刷新后回调，供菜单栏重绘。
    var onUpdate: (() -> Void)?

    private var timer: Timer?
    private var alignTimer: Timer?
    private var activity: NSObjectProtocol?
    private var history: [(Date, Double)] = []
    private let window: TimeInterval = 5
    private let threshold = 0.3   // W，低于此视为挂空

    private var lastSystemUpdate: Int?
    private var systemPeriod: TimeInterval = PowerModel.defaultSystemPeriod

    func start() {
        // 菜单栏 app 没有窗口，系统会把它判为“不可见”从而降频定时器（App Nap），
        // 表现就是数字十几秒才动一次。声明活动可避免被节流。
        //
        // 这里必须用 userInitiatedAllowingIdleSystemSleep，不能用 userInitiated：
        // 后者的定义是 `userInitiatedAllowingIdleSystemSleep | idleSystemSleepDisabled`，
        // 会连带禁止系统空闲睡眠——一个看功耗的工具把整机钉醒，是彻底的自我否定。
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "菜单栏刷新（不阻止系统睡眠）"
            )
        }

        tick()
        // 必须加到 common mode，否则菜单栏弹出、拖动滑块时定时器会被挂起。
        let t = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        alignTimer?.invalidate()
        alignTimer = nil
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    func tick() {
        guard let snap = BatteryReader.read() else {
            state = .unknown
            onUpdate?()
            return
        }
        snapshot = snap
        updateSystemSchedule(snap)

        if let watts = snap.batteryWatts {
            history.append((snap.timestamp, watts))
            history.removeAll { snap.timestamp.timeIntervalSince($0.0) > window }
            let sorted = history.map { $0.1 }.sorted()
            let median = sorted[sorted.count / 2]
            if median > threshold {
                state = .charging
            } else if median < -threshold {
                state = .discharging
            } else {
                state = .idle
            }
        } else {
            state = .unknown
        }

        onUpdate?()
    }

    // MARK: - 与系统刷新节奏对齐

    /// 从 `UpdateTime` 学习系统周期，并安排在系统刷新之后立刻读一次。
    private func updateSystemSchedule(_ snap: PowerSnapshot) {
        guard let epochs = snap.telemetryUpdateTime, epochs > 0 else { return }

        if let last = lastSystemUpdate, epochs > last {
            let delta = TimeInterval(epochs - last)
            // 只接受合理范围，防止时钟跳变或异常值把周期带偏。
            if delta >= 5 && delta <= 300 { systemPeriod = delta }
        }

        // 只在系统真的推进过之后才重排，避免每 2 秒无谓重建定时器。
        guard epochs != lastSystemUpdate else { return }
        lastSystemUpdate = epochs

        guard let next = snap.nextUpdateDate(period: systemPeriod) else { return }
        nextUpdateAt = next
        scheduleAlignedRead(at: next)
    }

    private func scheduleAlignedRead(at date: Date) {
        alignTimer?.invalidate()
        // +0.5 秒：给系统一点把新数据写进 Registry 的时间；太急会读到上一批。
        let delay = date.timeIntervalSinceNow + 0.5
        guard delay > 0.2, delay < 90 else { return }

        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.tick() }
        t.tolerance = 0
        RunLoop.main.add(t, forMode: .common)
        alignTimer = t
    }
}
