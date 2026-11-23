# 更新日志

## 0.2.1 — 2026-11-23

### 修复

- **程序驻留时阻止系统空闲睡眠**。活动的选项从 `userInitiated` 改为 `userInitiatedAllowingIdleSystemSleep`。
  按 Apple 的定义，`userInitiated` = `userInitiatedAllowingIdleSystemSleep | idleSystemSleepDisabled`，
  它自带「禁止空闲睡眠」，导致合盖/锁屏期间 Mac 仍被钉在清醒状态，`pmset` 里能看到本进程
  持续持有 `PreventUserIdleSystemSleep`，屏幕使用时间也被算成十几个小时。
  修正后只防 App Nap 降频，不再干预系统睡眠。

## 0.2 — 2026-11-23

### 新增

- **退出入口**：右键（或 Control+点击）菜单栏瓦数弹出菜单，含「打开面板」与「退出 PowerWatch」；面板左下角退出按钮改为可见按钮；安装主菜单后支持 ⌘Q。
- **适配器行显示实测值**：优先用 `PowerTelemetryData` 的 `SystemVoltageIn` / `SystemCurrentIn` / `SystemPowerIn`，取不到才退回 PD 协商值。
- **单实例保护**：重复启动时激活已有实例并退出，不再出现两个菜单栏项、两条 2 秒轮询。
- **`--help`**：未知参数打印用法并以退出码 2 结束，不再静默进入 GUI。
- **应用图标**：环形仪表 + 中心 W，由 `tools/make_icon.swift` 用 Core Graphics 生成，含 16–1024 px 十档；小于 48 px 退化为中心字母，避免环线糊成一团。

### 修复

- **系统负载在电池挂空时高估 41%–94%**：`AdapterDetails.Current` 是 PD 协商合同电流而非实测输入，改用系统遥测 `SystemLoad`（实测对照 5.90 W ↔ 5902 mW）。
- **「适配器功率不足」是伪判定**：旧式 `s > a - 0.5` 代入 `s = a - b` 后退化 `b < 0.5`，与电源功率无关。改为「额定瓦数 − 实测负载」，并区分「余量不足」（0–0.5 W）与「功率不足」（< 0）；无额定值时不下判断。
- **取不到适配器数据时显示负瓦数**：改为返回不可得，界面显示 `—`。
- **`int()` 的溢出保护是死代码**：改为先判 `objCType` 是否无符号存储，再看数值。
- **同名键取值不确定**：显式路径优先级表取代广度递归，`deep()` 降为最后兜底并保证遍历顺序确定。
- **满电容量抖动 1.7%**：优先 `FullChargeCapacity`，`AppleRawMaxCapacity` 仅作兜底。
- **构建失败残留 `build/.staging`**：加 `trap` 清理；`codesign` 失败不再被吞。
- **登录项异常无提示**：面板会显示系统真实状态，并在「需批准」时给出跳转入口。

### 变更

- 构建改为「先编译、后就地替换二进制」，编译期间旧版继续运行，便于观察负载；同时避免删掉整个 `.app` 导致登录项记录变成孤儿。
- 菜单栏只显示瓦数，去掉电池图标（系统自带电池图标已表达电量）。

### 已知问题

- **登录自启不可用**：`SMAppService.mainApp` 在 ad-hoc 签名下返回 `.notFound`，放在 `/Applications` 也如此。根因是签名而非路径。可行路径只有手动在系统设置添加，或改用 Developer ID 签名。
- **芯片（SoC）功耗未包含**：macOS 只通过 `powermetrics` 暴露，必须 root。
- 无电池机型、CPU/内存自身开销尚未实测。

## 0.1 — 2026-11-22

- 首个可用版本：菜单栏显示系统负载，点击展开面板查看适配器电压电流、电池功率、电量、电池温度、限充原因。
- 纯 Swift + IOKit 直读，零第三方依赖、零联网、零特权，无后台守护进程。
- 状态颜色按 5 秒滑动窗口中位数判定，避免苹果短时放电导致菜单栏闪烁。
