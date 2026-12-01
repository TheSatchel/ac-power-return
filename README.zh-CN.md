# AC Power Return · 笔记本来电自动开机

保留电池，让已经完全关机的笔记本在恢复交流供电时自动冷启动。这个工具在 HP OMEN 暗影精灵 17 上实现了从 S5 关机来电开机，适合有定时断电的使用环境。

[English](README.md) · [GitHub 发布页](https://github.com/TheSatchel/ac-power-return/releases/tag/v0.1.0)

## Windows 一行安装

以管理员身份打开 **64 位 Windows PowerShell**，运行：

```powershell
& { param([int]$BatteryPercent=0); $p=[IO.Path]::GetTempFileName(); try { Invoke-WebRequest -UseBasicParsing 'https://github.com/TheSatchel/ac-power-return/releases/download/v0.1.0/Install-AcPowerReturn.ps1' -OutFile $p; if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne 'CA29335EB23655C2760B9668D212F3593953968CB78E85AB57D2676C548DFFF3') { throw 'Installer SHA-256 mismatch' }; & ([scriptblock]::Create([IO.File]::ReadAllText($p))) -BatteryPercent $BatteryPercent } finally { Remove-Item -LiteralPath $p } }
```

命令下载固定版本的发行安装器，核对 SHA-256 后运行。如果需要在电池降到 20% 时自动关机并等待来电，在命令末尾追加 `-BatteryPercent 20`。请提前保存工作。默认只安装手动关机入口。

手动使用时，先拔掉充电器并保存工作，双击 **AC Power Return - Shut Down**，输入 `YES`。等待电脑完全关机后，再接回充电器。普通 Windows 关机不会设置下一次来电启动。

## 支持范围

- **有实机冷启动记录**：HP OMEN 17-ck1007TX，主板 8A1A，BIOS F.19，Windows 10 x64。
- **待实机验证**：同板同 BIOS 的 Windows 11 x64，以及 GitHub 发布版的一行安装端到端流程。
- **Windows 其他机型**：提供[只读兼容性检测](windows/Get-AcPowerReturnSupport.ps1)，发行版不向其他机型写入硬件配置。
- **Linux 实验支持**：先用 `bash linux/ac-power-return.sh probe` 检查固件是否支持 AC/DC 双计时器及 S5 交流唤醒。详见 [Linux 文档](README.md#linux-experimental)。

Windows 版本通过 UEFI 的一次性启动设置交流电唤醒计时器。它不会刷写原厂 BIOS 或 EC 固件。它要求现有固件策略允许加载该应用，安装器不会替你更改 Secure Boot 或磁盘加密状态。

卸载时，以管理员身份运行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "$env:ProgramData\AcPowerReturn\Uninstall.ps1"
```
