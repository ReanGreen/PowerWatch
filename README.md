# PowerWatch 0.2.5

macOS 菜单栏电源监控：看**系统负载**、**是否正在从电池取电**、适配器电压电流、电池温度与限充原因。

零第三方依赖、零联网、零特权。数据全部来自本机 IORegistry，不安装任何后台守护进程。

## 构建

```bash
./build.sh
```

产物：`build/PowerWatch.app`。只依赖 Command Line Tools（`swiftc`），不需要完整 Xcode。

`build.sh` 先编译到暂存目录，成功后才替换 `build/PowerWatch.app` 里的二进制——
编译期间旧版仍在菜单栏运行，可以直接观察编译带来的负载上涨。
替换是**就地覆盖**，不删整个 `.app`：删掉重建会让系统登录项记录指向已消失的 bundle，
在「系统设置 → 登录项」里留下清不掉的孤儿条目。

图标已内置在 `Resources/AppIcon.icns`（环形仪表 + 中心 W，16–1024 px 十档，小于 48 px 退化为中心字母）。
生成它的 Core Graphics 脚本保留在本地，未随仓库分发——构建不需要它。

本仓库只包含应用源码与构建脚本。QA 资产（测试用例、缺陷报告、真机读数记录）和图标生成器
出于隐私与体积考虑不入库，仅保留在开发机上。

当前产物在 `build/PowerWatch.app`（本轮未安装到应用程序目录）。需要安装时：

```bash
ditto build/PowerWatch.app /Applications/PowerWatch.app      # 系统级，所有用户可见
# 或 ditto build/PowerWatch.app ~/Applications/PowerWatch.app # 仅当前用户
```

## 退出

程序没有 Dock 图标，退出入口有三个，任选：

| 方式 | 操作 |
|---|---|
| 右键菜单 | 右键（或按住 Control 点击）菜单栏瓦数 → 「退出 PowerWatch」 |
| 面板按钮 | 左键点开面板 → 左下角「退出」 |
| 快捷键 | 点开面板后按 ⌘Q |

终端强制结束：`pkill -f "PowerWatch.app/Contents/MacOS/PowerWatch"`。

## 运行

```bash
open build/PowerWatch.app      # 菜单栏出现瓦数，点击展开面板
```

**放在哪里都能跑。** `.app` 在 macOS 里其实是一个目录包（bundle），不是单个可执行文件，
Finder 只是把它显示成一个图标。所以放在 `build/`、桌面、U 盘里都能双击运行；
要长期用就按上一节的 `ditto` 装到应用程序目录。

注意：面板提示「系统未识别此 app 的位置」**换目录也解决不了**，那是 ad-hoc 签名导致的，见「已知边界」。

命令行核对数值（不启动界面）：

```bash
./build/PowerWatch.app/Contents/MacOS/PowerWatch --dump
./build/PowerWatch.app/Contents/MacOS/PowerWatch --login-status   # 查登录项登记状态
./build/PowerWatch.app/Contents/MacOS/PowerWatch --help
```

参数拼错会打印用法并以退出码 2 结束，不会静默启动 GUI。

## 界面含义

| 显示 | 含义 |
|---|---|
| 菜单栏 `8.5 W` | 系统负载。绿 = 充电中、红 = 取电、灰 = 挂空，三者均为**低饱和**色，避免常驻元素抢注意力。只有数字，没有图标 |
| 面板标题 | 直接写出状态：`充电中` / `挂空` / `取电中`，颜色同上 |
| 适配器 | 实测输入电压、电流与功率（`PowerTelemetryData/SystemVoltageIn`、`SystemCurrentIn`、`SystemPowerIn`）。实测不可得时才退回 PD 协商值 |
| 系统负载 | 优先取 `PowerTelemetryData/SystemLoad`（**实测**）；无遥测时按「输入 − 电池净功率」推算，行尾会标 `推算` |
| 电池功率 | **带方向**：`+` 充入，`-` 放出，`0.0 W` 挂空。无符号数字极易与放电混淆，所以符号必须保留 |
| 电流 / 电压 | 电池端原始读数，电流带符号 |
| 限充原因 | 正在充电 / 已充满 / 温度保护暂停 / 低温或高温暂停 / 适配器功率不足 / **适配器余量不足** / 慢速充电中 / 系统策略暂停。悬停可看原始码 |
| 顶部 `下次更新 12:37:21` | 系统下一次刷新数据的时刻。来自系统自报的 `UpdateTime` + 实测周期（见下） |

「功率不足」现在真的在比：`AdapterDetails` 的额定瓦数 vs 实测负载。余量小于 0.5 W 报「余量不足」，
小于 0 报「功率不足」，没有额定瓦数就**不下判断**——宁可说「系统策略暂停」，也不诱导你去换电源。

状态颜色用的是 5 秒滑动窗口的中位数，避免苹果短时放电（峰值负载、电池校准）导致菜单栏闪烁。

### 数据多久变一次

**系统电源遥测每 60 秒才刷新一次**，而且相位固定（实测落在整分的同一秒，如 :21、:47）。
苹果没有公开这个周期，所以程序不写死：它从 `AppleSmartBatteryPack/BatteryData/UpdateTime`
的相邻差值里**学习真实周期**，并把一次读取对齐到该时刻之后 0.5 秒，
让界面跟着系统走，而不是自己每 2 秒读一遍旧数据。

这就解释了为什么有时盯着一分钟数字都不动——那不是程序卡了，是系统还没产出下一批。

> 采样间隔固定 2 秒的那只定时器仍然保留，但它的职责是**及时发现插拔等电源事件**，不决定数据新鲜度。
> 程序声明的是 `userInitiatedAllowingIdleSystemSleep` 活动——只防 App Nap 降频，不阻止系统空闲睡眠。
同一时间只允许一个实例（`open -n` 会被挡下）。

## 卸载

1. 面板里关掉「登录时启动」；
2. 把 `PowerWatch.app` 拖进废纸篓。

没有安装器、没有 launchd 守护进程、不写系统目录，配置文件只有登录项一条记录。

## 已知边界

- **芯片（SoC）功耗不在本程序内**：macOS 只通过 `powermetrics` 暴露，必须 root。需要时手动执行
  `sudo powermetrics --samplers cpu_power -n 1 -i 1000`。
- **系统负载在 Apple Silicon 上是实测值**（`PowerTelemetryData/SystemLoad`），与墙插功率计仍有差异，
  因为后者含适配器转换损耗、屏幕等外围。没有该遥测字段的机型会退回推算，行尾标 `推算`。
- **拿不到适配器数据时不猜**：插电但既无遥测也无 `AdapterDetails` 时，负载显示 `—`，而不是负值。
- **登录自启当前不可用（实测结论）**：`SMAppService.mainApp` 在 ad-hoc 签名下返回 `.notFound`，
  放在 `/Applications` 与 `~/Applications` 都一样。位置不是原因，**签名才是**——ad-hoc 签名不构成系统认可的信任锚。
  需要自启时的可行路径只有两条：手动在「系统设置 → 通用 → 登录项与扩展 → 登录时打开」里添加，
  或改用带 Developer ID 签名的构建。面板里的开关会如实显示异常状态并给出提示，不会假装成功。
- 菜单栏 app（`LSUIElement`）在「系统设置 → 登录项与扩展」里出现在**「后台 App 活动」**而不是
  「登录时打开」——实测如此，绿开关表示已登记生效。「登录时打开」只对应有 Dock 图标的 app。
