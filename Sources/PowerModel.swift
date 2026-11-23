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

/// 2 秒轮询 + 5 秒滑动窗口。
/// 面板显示瞬时值，状态颜色用窗口内的中位数判定——苹果会主动短时放电
/// （峰值负载、电池校准、优化充电），单次采样拿来变色会让菜单栏疯狂闪烁。
final class PowerModel: ObservableObject {

    /// 采样间隔。面板文案也读这个常量，避免改了间隔而界面还写「2 s」。
    static let refreshInterval: TimeInterval = 2

    @Published private(set) var snapshot: PowerSnapshot?
    @Published private(set) var state: PowerState = .unknown

    /// 每次刷新后回调，供菜单栏重绘。
    var onUpdate: (() -> Void)?

    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var history: [(Date, Double)] = []
    private let window: TimeInterval = 5
    private let threshold = 0.3   // W，低于此视为挂空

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
}
