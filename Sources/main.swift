import AppKit

let usage = """
用法: PowerWatch [选项]
  (无选项)        启动菜单栏程序
  --dump          打印一次电源快照后退出
  --login-status  打印登录项登记状态后退出
  --help          显示本帮助
"""

let knownFlags: Set<String> = ["--dump", "--login-status", "--help", "-h"]
if CommandLine.arguments.contains("--help") || CommandLine.arguments.contains("-h") {
    print(usage)
    exit(0)
}
// 参数拼错时不要静默进 GUI：否则终端没输出，人会以为程序没跑起来。
if let bad = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("-") && !knownFlags.contains($0) }) {
    FileHandle.standardError.write(Data("未知选项: \(bad)\n\n".utf8))
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(2)
}

// 诊断入口：查询系统登录项的真实状态。
// SMAppService 的状态只能从 app bundle 内部问，命令行裸二进制问不到。
if CommandLine.arguments.contains("--login-status") {
    print("bundle id   com.reangreen.powerwatch")
    print("当前路径    \(Bundle.main.bundlePath)")
    print("登录项状态  \(LoginItem.state.text)")
    if let err = LoginItem.lastError { print("最近错误    \(err)") }
    exit(0)
}

// 调试入口：不启动界面，只打印一次快照，用来核对数值是否与系统一致。
if CommandLine.arguments.contains("--dump") {
    if let snap = BatteryReader.read() {
        snap.dump()
    } else {
        print("读取 AppleSmartBattery 失败")
        exit(1)
    }
    exit(0)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: PowerModel?
    private var statusController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()

        let model = PowerModel()
        self.model = model
        self.statusController = StatusItemController(model: model)
        model.start()
    }

    /// 装一个最小主菜单：LSUIElement 应用不显示菜单栏，但装了它 ⌘Q 才有效。
    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 PowerWatch",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.stop()      // 释放 beginActivity 的断言，不留悬挂
    }
}

// 单实例：`open -n` 会开出第二个菜单栏项和第二条 2 s 轮询，
// 对一个监控功耗的小工具来说，自己变成耗电来源很讽刺。
let bundleID = Bundle.main.bundleIdentifier ?? "com.reangreen.powerwatch"
if let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .first(where: { $0.processIdentifier != getpid() }) {
    other.activate()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // 不占 Dock、不进 Cmd-Tab
app.run()
