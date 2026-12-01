# AC Power Return · 笔记本来电自动开机

保留电池，让已经完全关机的笔记本在恢复交流供电时自动冷启动。这个工具在 HP OMEN 暗影精灵 17 上实现了从 S5 关机来电开机，适合有定时断电的使用环境。

[English](README.md) · [中文项目官网](https://thesatchel.github.io/ac-power-return/zh-cn/) · [来电不开机排查](https://thesatchel.github.io/ac-power-return/zh-cn/guide/) · [GitHub 发布页](https://github.com/TheSatchel/ac-power-return/releases/tag/v0.1.0)

## Windows 一行安装

以管理员身份打开 **64 位 Windows PowerShell**，运行：

```powershell
irm https://thesatchel.github.io/ac-power-return/install.ps1 | iex
```

[引导脚本](https://thesatchel.github.io/ac-power-return/install.ps1)会下载固定版本的安装器，核对 SHA-256 后运行。默认只安装手动关机入口。

需要电池降到 20% 时自动关机并等待来电，改用下面这行。请提前保存工作。

```powershell
& ([scriptblock]::Create((irm https://thesatchel.github.io/ac-power-return/install.ps1))) -BatteryPercent 20
```

手动使用时，先拔掉充电器并保存工作，双击 **AC Power Return - Shut Down**，输入 `YES`。等待电脑完全关机后，再接回充电器。普通 Windows 关机不会设置下一次来电启动。

## Linux 一行安装（实验支持）

在 Linux 终端用普通用户运行。安装器核对 SHA-256 后，会把命令装到 `~/.local/bin`。

```bash
curl -fsSL https://thesatchel.github.io/ac-power-return/install.sh | bash
```

先检测固件是不是声明支持 **S5 完全关机后由交流供电唤醒**。

```bash
~/.local/bin/ac-power-return probe
```

如果输出同时包含 `AC-and-DC-timers=1` 和 `S5-on-AC=1`，先保存工作并拔下充电器，再运行：

```bash
sudo ~/.local/bin/ac-power-return arm && sudo systemctl poweroff
```

等完全关机后再接电，观察能否自动冷启动。关机前想取消，用 `sudo ~/.local/bin/ac-power-return cancel`。探测结果只是固件声明，Linux 的实际冷启动仍需在目标机器上验证。

## 支持范围

[HP OMEN 17 来电启动实测与复现步骤](https://thesatchel.github.io/ac-power-return/zh-cn/compatibility/)

- **有实机冷启动记录**：HP OMEN 17-ck1007TX，主板 8A1A，BIOS F.19，Windows 10 x64。
- **待实机验证**：同板同 BIOS 的 Windows 11 x64，以及 GitHub 发布版的一行安装端到端流程。
- **Windows 其他机型**：提供[只读兼容性检测](windows/Get-AcPowerReturnSupport.ps1)，发行版不向其他机型写入硬件配置。
- **Linux 实验支持**：需要 ACPI Time and Alarm 设备、独立的 AC/DC 计时器和 S5 交流唤醒能力。

Windows 版本通过 UEFI 的一次性启动设置交流电唤醒计时器。它不会刷写原厂 BIOS 或 EC 固件。它要求现有固件策略允许加载该应用，安装器不会替你更改 Secure Boot 或磁盘加密状态。

卸载时，以管理员身份运行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "$env:ProgramData\AcPowerReturn\Uninstall.ps1"
```
