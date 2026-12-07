# PowerWatch

macOS 菜单栏电源监控：系统负载、适配器输入功率、电池充放电状态、温度与限充原因。

数据全部来自本机 IORegistry，无第三方依赖、无联网、无特权。

当前版本 **0.2.6**，版本历史见 [CHANGELOG.md](CHANGELOG.md)。

## 下载与安装

从 [Releases](https://github.com/ReanGreen/PowerWatch/releases) 下载 `PowerWatch-0.2.5-macos-arm64.zip`，解压后把 `PowerWatch.app` 拖进「应用程序」。

- **要求**：Apple Silicon（arm64），macOS 13 或更高
- **未签名（ad-hoc）**：首次打开会被 Gatekeeper 拦下，右键点图标选「打开」，确认一次即可

## 构建

```bash
./build.sh
```

产物 `build/PowerWatch.app`。只依赖 Command Line Tools（`swiftc`），不需要完整 Xcode。

构建先编译到暂存目录，成功后才替换 `build/PowerWatch.app` 里的二进制；替换是就地覆盖，不删除整个 `.app`。

## 退出

- 右键（或 Control+点击）菜单栏瓦数 → 「退出 PowerWatch」
- 左键打开面板 → 左下角「退出」
- 打开面板后按 `⌘Q`

## 界面含义

| 项 | 含义 |
|---|---|
| 菜单栏 `8.5 W` | 系统负载。绿 = 充电中、红 = 取电、灰 = 挂空，均为低饱和配色 |
| 面板标题 | 直接显示状态：`充电中` / `挂空` / `取电中` |
| 适配器 | 实测输入电压、电流与功率，取不到实测值时才退回 PD 协商值 |
| 系统负载 | 优先取系统遥测 `SystemLoad`；无该字段时按「输入 − 电池净功率」推算，行尾标 `推算` |
| 电池功率 | 带方向：`+` 充入，`-` 放出，`0.0 W` 挂空 |
| 电流 / 电压 | 电池端原始读数，电流带符号 |
| 电池温度 | 取自电池包寄存器，单位 1/100 ℃ |
| 限充原因 | 正在充电 / 已充满 / 温度暂停 / 适配器功率不足 / 余量不足 / 系统策略暂停等 |
| 顶部 `下次更新 HH:mm:ss` | 系统下一次刷新这批数据的时刻 |

## 刷新节奏

系统电源遥测每 60 秒刷新一次，相位固定在整分的同一秒；`AppleSmartBatteryPack/BatteryData/UpdateTime`
记录这批数据的生成时刻。程序从相邻两次 `UpdateTime` 的差值学习实际周期（首轮未知时按 60 秒处理），
并在刷新后 0.5 秒读取一次。

2 秒定时器仅用于及时发现插拔等电源事件，不决定数据新鲜度。

## 已知限制

- **登录自启不可用**：`SMAppService` 在 ad-hoc 签名下返回 `.notFound`，与 app 存放位置无关。
  需要自启时请在「系统设置 → 通用 → 登录项与扩展」手动添加。
- **芯片（SoC）功耗不在本程序内**：macOS 只通过 `powermetrics` 暴露，必须 root。
- **缺少遥测字段的机型**：系统负载退化为「输入 − 电池净功率」推算，含 5–15% 转换损耗。
- **取不到适配器数据时**，负载显示 `—`，不返回负值。

## 许可证

[MIT](LICENSE) © 2026 ReanGreen

允许自由使用、修改、分发与商用，保留版权与许可声明即可；软件按「现状」提供，不承担担保责任。

许可证全文随安装包分发，位于 `PowerWatch.app/Contents/Resources/LICENSE`。

## 卸载

先在面板关闭「登录时启动」，再把 `PowerWatch.app` 拖进废纸篓。
无安装器、无 launchd 守护进程、不写系统目录。
