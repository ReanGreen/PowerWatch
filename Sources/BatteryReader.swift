import Foundation
import IOKit

/// 一次电源快照。所有字段都可为空：字段名和层级会随 macOS 版本变化，
/// 缺字段时界面显示 "-"，而不是让整个程序失效。
struct PowerSnapshot: Equatable {
    var timestamp: Date = Date()

    // 适配器协商值（合同值，不是实测值）
    var adapterVoltageMV: Int?
    var adapterCurrentMA: Int?
    var adapterRatedWatts: Int?

    // 系统遥测（Apple 自己算的实测值，单位 mW / mV / mA）
    var telemetrySystemLoadMW: Int?
    var telemetrySystemPowerInMW: Int?
    var telemetrySystemVoltageMV: Int?
    var telemetrySystemCurrentMA: Int?
    /// 系统这批遥测数据的生成时刻（Unix 秒）。实测每 60 秒推进一次，且相位固定。
    var telemetryUpdateTime: Int?

    // 电源与电池状态
    var externalConnected: Bool = false
    var isCharging: Bool = false
    var fullyCharged: Bool = false

    // 电池端
    var batteryVoltageMV: Int?
    var batteryCurrentMA: Int?      // 正=充电，负=放电，0=挂空
    var chargePercent: Int?
    var cycleCount: Int?
    var designCapacityMAh: Int?
    var fullCapacityMAh: Int?
    var temperatureC: Double?
    var notChargingReason: Int?
    var slowChargingReason: Int?
    var thermallyLimited: Bool?

    var hasTelemetry: Bool {
        telemetrySystemPowerInMW != nil || telemetrySystemLoadMW != nil
    }

    /// 适配器实际输入功率。
    /// 优先用系统遥测 SystemPowerIn —— AdapterDetails 里的 Current 是 PD 协商出来的
    /// 合同电流，电池停充后实际电流会掉下来而它纹丝不动，用它推算会把负载钉死在合同功率上。
    var adapterWatts: Double? {
        guard externalConnected else { return nil }
        if let mw = telemetrySystemPowerInMW, mw > 0 { return Double(mw) / 1000 }
        guard let v = adapterVoltageMV, let a = adapterCurrentMA, v > 0, a > 0 else { return nil }
        return Double(v) * Double(a) / 1_000_000
    }

    /// 输入端的电压电流：实测优先，退回协商值。
    var adapterInputVoltageMV: Int? { telemetrySystemVoltageMV ?? adapterVoltageMV }
    var adapterInputCurrentMA: Int? { telemetrySystemCurrentMA ?? adapterCurrentMA }

    /// 带方向的电池功率文本。
    /// 充电加 `+`，取电（放电）与挂空不加符号——方向由状态颜色与面板标题给出，
    /// 取电时再写负号是多余的，反而容易被读成「负功率」。
    var batteryPowerText: String {
        guard let w = batteryWatts else { return "-" }
        if abs(w) < 0.05 {
            // 未插电时读数停在 0 附近只可能是系统数据尚未刷新（运行中的机器不可能零功耗），
            // 这时显示 0.0 W 就是错误数值，改为 -。插电挂空才是真正的 0.0 W。
            return externalConnected ? "0.0 W" : "-"
        }
        if w > 0 {
            return String(format: "+%.1f W", w)
        }
        return String(format: "%.1f W", abs(w))
    }

    /// 电池电流文本，与 batteryPowerText 同一套方向规则：
    /// 充电带 `+`，取电（放电）不带负号，0 显示 `0 mA`。
    var batteryCurrentText: String {
        guard let a = batteryCurrentMA else { return "-" }
        if a == 0 { return "0 mA" }
        if a > 0 { return String(format: "+%d mA", a) }
        return String(format: "%d mA", abs(a))
    }

    /// 电池净功率：正=充入，负=放出，0=挂空
    var batteryWatts: Double? {
        guard let v = batteryVoltageMV, let a = batteryCurrentMA else { return nil }
        return Double(v) * Double(a) / 1_000_000
    }

    /// 系统负载。
    /// 1) 插电且有遥测 → 直接用 SystemLoad（实测）；
    /// 2) 插电无遥测 → 输入 − 电池净功率（推算，是上限估算）；
    /// 3) 未插电 → 电池放电功率。
    /// 插电但既无遥测也无适配器读数时返回 nil（显示 "-"），不再靠符号翻转瞎猜。
    var systemWatts: Double? {
        if externalConnected {
            if let mw = telemetrySystemLoadMW, mw > 0 { return Double(mw) / 1000 }
            guard let a = adapterWatts, let b = batteryWatts else { return nil }
            return a - b
        }
        guard let b = batteryWatts, b < 0 else { return nil }
        // 未插电时电池电流可能仍为 0（满电挂空的残留值，系统功率数据 60 秒才刷新一批）。
        // 运行中的机器不可能零功耗，此时读数是陈旧的：直接取负还会得到 IEEE 负零 -0.0，
        // 格式化成「-0.0 W」。与 batteryPowerText 同一阈值，格式化后会是 0.0 W 的读数视为无效，
        // 返回 nil（界面显示 -），而不是给出错误数值。
        let load = -b
        return load >= 0.05 ? load : nil
    }

    /// 菜单栏那个数字是实测还是推算。
    var systemLoadIsMeasured: Bool {
        externalConnected && (telemetrySystemLoadMW ?? 0) > 0
    }

    /// 由系统自报的 UpdateTime 推算下一次数据刷新时刻。
    /// 周期不写死：调用方传入实测到的周期（首轮未知时用 60 秒兜底）。
    func nextUpdateDate(period: TimeInterval) -> Date? {
        guard let t = telemetryUpdateTime, t > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(t) + period)
    }

    /// 人话版的充电状态 / 限充原因。
    /// 依据可观测信号排序判断，而不是硬解 NotChargingReason 位掩码——
    /// 苹果没有公开那张位表，猜出来的映射不如直接看现象可靠。
    var chargingReasonText: String {
        if !externalConnected { return "未接电源" }
        if fullyCharged { return "无，已充满" }

        let current = batteryCurrentMA ?? 0
        if isCharging && current > 30 { return "无，正在充电" }

        if thermallyLimited == true { return "温度保护暂停" }
        if let t = temperatureC, t < 10 { return "低于 10 ℃，低温暂停" }
        if let t = temperatureC, t > 35 { return "高于 35 ℃，高温暂停" }

        // 电源够不够，必须拿「额定功率」和「实测负载」比。
        // 旧判据 s > a - 0.5 代入 s = a - b 后等价于 b < 0.5，与负载无关，是恒真伪判定。
        if let rated = adapterRatedWatts, let load = systemWatts {
            let margin = Double(rated) - load
            if margin < 0 { return "适配器功率不足，电池挂空" }
            if margin < 0.5 { return "适配器余量不足，电池挂空" }
        }

        if let slow = slowChargingReason, slow != 0 { return "慢速充电中" }
        return "系统策略暂停"
    }

    func dump() {
        func s(_ v: Any?) -> String { v.map { "\($0)" } ?? "-" }
        print("时间            \(timestamp)")
        print("外部供电        \(externalConnected ? "是" : "否")")
        print("适配器协商 V    \(s(adapterVoltageMV))  mV")
        print("适配器协商 mA   \(s(adapterCurrentMA))")
        print("适配器额定 W    \(s(adapterRatedWatts))")
        print("实测输入 V      \(s(adapterInputVoltageMV))  mV")
        print("实测输入 mA     \(s(adapterInputCurrentMA))")
        print("输入功率 W      \(adapterWatts.map { String(format: "%.2f", $0) } ?? "-")")
        print("电池电压 mV     \(s(batteryVoltageMV))")
        print("电池电流 mA     \(s(batteryCurrentMA))")
        print("电池功率 W      \(batteryWatts.map { String(format: "%+.2f", $0) } ?? "-")")
        print("系统负载 W      \(systemWatts.map { String(format: "%.2f", $0) } ?? "-")  \(systemLoadIsMeasured ? "(遥测)" : "(推算/上限)")")
        print("遥测 Load mW    \(s(telemetrySystemLoadMW))")
        print("遥测 PowerIn mW \(s(telemetrySystemPowerInMW))")
        if let t = telemetryUpdateTime {
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss"
            print("系统刷新时刻    \(f.string(from: Date(timeIntervalSince1970: TimeInterval(t))))  (\(t))")
        } else {
            print("系统刷新时刻    —")
        }
        print("电量 %          \(s(chargePercent))")
        print("循环次数        \(s(cycleCount))")
        print("设计容量 mAh    \(s(designCapacityMAh))")
        print("满电容量 mAh    \(s(fullCapacityMAh))")
        print("电池温度 C      \(temperatureC.map { String(format: "%.2f", $0) } ?? "-")")
        print("未充电原因码    \(s(notChargingReason))")
        print("慢充原因码      \(s(slowChargingReason))")
        print("温度限充        \(s(thermallyLimited))")
        print("充电状态        \(chargingReasonText)")
    }
}

enum BatteryReader {

    static func read() -> PowerSnapshot? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let root = unmanaged?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        var snap = PowerSnapshot()

        // 电池包节点单独取：Temperature / CycleCount 这些寄存器级字段在这里，
        // 不在 AppleSmartBattery 本身。按类名定位而不是靠遍历顺序，结果才稳定。
        let pack = packDictionary(service)
        let packBattery = pack.flatMap { $0["BatteryData"] as? [String: Any] }

        /// 按显式优先级取第一个存在的路径；最后才到电池包字典里找。
        /// 不用广度递归猜，避免同名键在不同层级给出不同含义时读数每次启动都跳。
        func look(_ paths: [[String]]) -> Any? {
            for path in paths {
                if let v = value(root, path) { return v }
            }
            if let packBattery {
                for path in paths {
                    if let v = value(packBattery, path) { return v }
                }
            }
            // 兜底：未来系统版本若把字段挪到上面没列出的层级，用确定性遍历再找一次。
            // deep() 按 key 排序遍历，同一份输入永远得到同一个值，不会让读数每次启动都跳。
            if let key = paths.first?.last, let v = deep(root, key) { return v }
            return nil
        }

        if let adapter = root["AdapterDetails"] as? [String: Any] {
            snap.adapterVoltageMV = int(adapter["AdapterVoltage"])
            snap.adapterCurrentMA = int(adapter["Current"]) ?? int(adapter["Amperage"])
            snap.adapterRatedWatts = int(adapter["Watts"])
        }

        if let telemetry = root["PowerTelemetryData"] as? [String: Any] {
            snap.telemetrySystemLoadMW = int(telemetry["SystemLoad"])
            snap.telemetrySystemPowerInMW = int(telemetry["SystemPowerIn"])
            snap.telemetrySystemVoltageMV = int(telemetry["SystemVoltageIn"])
            snap.telemetrySystemCurrentMA = int(telemetry["SystemCurrentIn"])
        }

        // 这批遥测的生成时刻。位置在版本间有出入：包节点上、BatteryData 里、
        // 甚至 BatteryData/LifetimeData 里都见过，按优先级依次尝试。
        snap.telemetryUpdateTime = int(pack?["UpdateTime"])
            ?? int(packBattery?["UpdateTime"])
            ?? int((packBattery?["LifetimeData"] as? [String: Any])?["UpdateTime"])
            ?? int(root["UpdateTime"])

        snap.externalConnected = flag(root["ExternalConnected"])
        snap.isCharging = flag(look([["IsCharging"], ["BatteryData", "IsCharging"]]))
        snap.fullyCharged = flag(look([["FullyCharged"], ["BatteryData", "FullyCharged"]]))

        snap.batteryVoltageMV = int(look([["Voltage"], ["BatteryData", "Voltage"], ["AppleRawBatteryVoltage"]]))
        snap.batteryCurrentMA = signed(look([["InstantAmperage"], ["BatteryData", "InstantAmperage"], ["Amperage"]]))
        snap.cycleCount = int(look([["CycleCount"], ["BatteryData", "CycleCount"]]))

        // 健康度类读数：FullChargeCapacity 是稳定值，AppleRawMaxCapacity 是瞬时原始值
        // （实测会在 4576–4601 之间抖 1.7%），所以前者优先。
        snap.designCapacityMAh = int(look([["BatteryData", "DesignCapacity"], ["DesignCapacity"]]))
        snap.fullCapacityMAh = int(look([["BatteryData", "FullChargeCapacity"], ["FullChargeCapacity"],
                                         ["BatteryData", "AppleRawMaxCapacity"], ["AppleRawMaxCapacity"]]))

        // 单位固定是 1/100 ℃，用历史区间（3–39 ℃）与 Stats 的实现双重印证过。
        if let raw = number(look([["BatteryData", "Temperature"], ["Temperature"], ["VirtualTemperature"]])) {
            snap.temperatureC = raw.doubleValue / 100.0
        }

        if let current = int(look([["CurrentCapacity"], ["BatteryData", "CurrentCapacity"]])),
           let maxCap = int(look([["MaxCapacity"], ["BatteryData", "MaxCapacity"]])) {
            // macOS 27 的 MaxCapacity 已是 100（百分比），早期版本是 mAh。
            snap.chargePercent = maxCap > 100
                ? Int((Double(current) / Double(maxCap) * 100).rounded())
                : current
        }

        if let charger = root["ChargerData"] as? [String: Any] {
            snap.notChargingReason = int(charger["NotChargingReason"])
            snap.slowChargingReason = int(charger["SlowChargingReason"])
            if let v = int(charger["TimeChargingThermallyLimited"]) { snap.thermallyLimited = v != 0 }
        }

        return snap
    }

    // MARK: - 取值助手

    /// 按显式路径取嵌套字典里的值，路径不存在返回 nil。
    private static func value(_ root: [String: Any], _ path: [String]) -> Any? {
        var node: Any = root
        for key in path {
            guard let dict = node as? [String: Any], let next = dict[key] else { return nil }
            node = next
        }
        return node
    }

    /// 找子节点里类名为 AppleSmartBatteryPack 的那个条目。
    private static func packDictionary(_ service: io_registry_entry_t) -> [String: Any]? {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var child = IOIteratorNext(iterator)
        while child != 0 {
            var name = [CChar](repeating: 0, count: 128)
            if IOObjectGetClass(child, &name) == KERN_SUCCESS,
               String(cString: name) == "AppleSmartBatteryPack" {
                var unmanaged: Unmanaged<CFMutableDictionary>?
                let ok = IORegistryEntryCreateCFProperties(child, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS
                let dict = ok ? unmanaged?.takeRetainedValue() as? [String: Any] : nil
                IOObjectRelease(child)
                return dict
            }
            IOObjectRelease(child)
            child = IOIteratorNext(iterator)
        }
        return nil
    }

    private static func number(_ any: Any?) -> NSNumber? {
        if let n = any as? NSNumber { return n }
        if let b = any as? Bool { return NSNumber(value: b) }
        return nil
    }

    /// 读无符号存储的整数字段。超过 Int.max 的值视为无效读数量，不当数字用。
    /// 判序很重要：先看存储类型是不是无符号，再看有符号值——反着写会让保护变成死代码。
    private static func int(_ any: Any?) -> Int? {
        guard let n = number(any) else { return nil }
        let type = String(cString: n.objCType)
        if type == "Q" || type == "L" {
            let u = n.uint64Value
            guard u <= UInt64(Int.max) else { return nil }
            return Int(u)
        }
        return Int(n.int64Value)
    }

    /// IORegistry 里的电流是 64 位无符号存储的补码：18446744073709551531 实际是 −85 mA。
    private static func signed(_ any: Any?) -> Int? {
        guard let n = number(any) else { return nil }
        let u = n.uint64Value
        if u > UInt64(Int64.max) { return Int(Int64(bitPattern: u)) }
        return n.intValue
    }

    private static func flag(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        return false
    }

    /// 兜底查找，**只在 look() 的显式路径全部落空时调用**，不是主路径。
    /// 按字典键排序遍历，保证同名键的取值确定，不依赖 Swift 字典的哈希顺序。
    private static func deep(_ root: [String: Any], _ key: String, depth: Int = 3) -> Any? {
        if let v = root[key] { return v }
        guard depth > 0 else { return nil }
        for k in root.keys.sorted() {
            if let child = root[k] as? [String: Any], let found = deep(child, key, depth: depth - 1) {
                return found
            }
        }
        return nil
    }
}
