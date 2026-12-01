# AC Power Return

**Cold boot a powered-off laptop when AC power returns, with the battery still attached.** AC Power Return uses an ACPI wake alarm that waits for the return of mains power. The Windows helper was developed for the HP OMEN 17, where the existing Restore on AC Power Loss / State After G3 setting did not start the laptop after a normal shutdown with the battery connected.

[Windows installation](#windows-one-line-install) · [Hardware compatibility](#compatibility) · [Linux](#linux-experimental) · [简体中文](README.zh-CN.md) · [Project site](https://thesatchel.github.io/ac-power-return/)

## Windows one-line install

Open **64-bit Windows PowerShell as Administrator** and run:

```powershell
& { param([int]$BatteryPercent=0); $p=[IO.Path]::GetTempFileName(); try { Invoke-WebRequest -UseBasicParsing 'https://github.com/TheSatchel/ac-power-return/releases/download/v0.1.0/Install-AcPowerReturn.ps1' -OutFile $p; if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne 'CA29335EB23655C2760B9668D212F3593953968CB78E85AB57D2676C548DFFF3') { throw 'Installer SHA-256 mismatch' }; & ([scriptblock]::Create([IO.File]::ReadAllText($p))) -BatteryPercent $BatteryPercent } finally { Remove-Item -LiteralPath $p } }
```

The command downloads the versioned release installer and checks its SHA-256 before executing it. You can also [download and inspect the installer](https://github.com/TheSatchel/ac-power-return/releases/tag/v0.1.0) first. For automatic shutdown at 20% on battery, append `-BatteryPercent 20` to the installation command. The monitor is opt-in and starts with Windows. Save your work when running on battery if you enable it.

To arm the next cold boot manually:

1. Save your work and unplug the charger.
2. Open **AC Power Return - Shut Down** on the desktop and enter `YES`.
3. Wait for the laptop to finish shutting down. Leave it unplugged until you want it to start.
4. Reconnect the charger. Allow about 15 seconds after shutdown for the alarm to become eligible before testing.

Use the shortcut whenever you want to arm the next AC power-on. A regular Windows shutdown does not arm it. When a low-battery threshold is enabled, the monitor uses the same startup helper automatically while running on battery.

## Compatibility

| System | Status |
| --- | --- |
| HP OMEN 17‑ck1007TX, board `8A1A`, BIOS `F.19`, Windows 10 x64 | Core cold-boot method verified on hardware. The public installer is a separate package. |
| Same board and firmware, Windows 11 x64 | Planned compatibility. Windows 11 and the packaged installer have not been tested together on hardware. |
| Other Windows PCs, other BIOS revisions, ARM64, and legacy BIOS | No firmware-writing profile. The [read-only Windows probe](windows/Get-AcPowerReturnSupport.ps1) can collect compatibility information. |
| Linux with ACPI Time and Alarm and separately advertised AC/DC timers plus S5-on-AC support | Experimental. Uses the kernel's ACPI Time and Alarm interface. Requires validation on the target device. |

The Windows UEFI application is unsigned. The installer only supports the tested firmware profile and checks the existing boot policy and system volume encryption. It does not change Secure Boot or BitLocker settings. The known HP profile is board- and revision-specific because it programs the Intel PCH using that board's ACPI tables.

### Linux (experimental)

Run `bash linux/ac-power-return.sh probe` to check the kernel-reported capability. Only use the arm command on a machine that reports `AC-and-DC-timers=1` and `S5-on-AC=1`.

```bash
sudo ./linux/ac-power-return.sh arm && sudo systemctl poweroff
```

Run it on battery after saving your work. Reconnect AC only after shutdown. If you decide to stay in the current Linux session, `sudo ./linux/ac-power-return.sh cancel` disarms the timer. Firmware or the OS shutdown path can clear the alarm, so a positive probe is not a guarantee of a successful cold boot.

## How it works

On Windows, the helper puts a one-time `BootNext` request in UEFI and restarts. The x64 UEFI application checks the board and ACPI tables, sets the AC alarm and the expired-timer policy, and enters ACPI S5. If the alarm expires on battery, the chipset waits for AC. When power returns, the expired-timer policy raises the wake event. The next boot follows the original boot order.

The helper is stored on the EFI System Partition. It does not replace the manufacturer's BIOS or the embedded controller firmware. The battery has to maintain the wake circuitry until power returns.

- [UEFI Boot Manager and BootNext](https://uefi.org/specs/UEFI/2.10_A/03_Boot_Manager.html)
- [ACPI Time and Alarm Device and expired-timer wake policy](https://uefi.org/specs/ACPI/6.5/09_ACPI_Defined_Devices_and_Device_Specific_Objects.html#time-and-alarm-device)
- [Linux kernel ACPI TAD interface](https://www.kernel.org/doc/html/latest/admin-guide/abi-testing.html#abi-sys-bus-platform-devices-acpi000e-00-caps)

## Build or uninstall

Build the release installer and EFI image locally with `python3 tools/build_release.py`. The build needs Python 3.9+ and Zig. The Windows source is in [windows/](windows/) and the UEFI source is in [firmware/](firmware/).

To uninstall, run the following in Administrator Windows PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "$env:ProgramData\AcPowerReturn\Uninstall.ps1"
```

To report a result, open a [GitHub issue](https://github.com/TheSatchel/ac-power-return/issues/new) with the model, board ID, BIOS revision, operating system, and whether the machine cold-booted when AC returned. Include only the output fields from the compatibility probe.

[MIT License](LICENSE)
