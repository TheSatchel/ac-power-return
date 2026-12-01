#requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Firmware.ps1')
$config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($task -and [int]$config.BatteryPercent -gt 0) {
    Stop-ScheduledTask -TaskName $TaskName
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}
$lockPath = Join-Path $PSScriptRoot 'Shutdown.lock'
$lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $slot = Get-OwnedBootOption $config
    $next = [TrialEfi]::Read('BootNext', $GlobalEfi)
    if ($next.Length -eq 2 -and [BitConverter]::ToUInt16($next,0) -eq $slot) {
        [TrialEfi]::Write('BootNext', $GlobalEfi, $null)
        if ($null -ne [TrialEfi]::Read('OmenAcWakeArm', $TrialGuid)) { [TrialEfi]::Write('OmenAcWakeArm', $TrialGuid, $null) }
    }
    $order = [TrialEfi]::Read('BootOrder', $GlobalEfi)
    if (!$order -or $order.Length % 2 -ne 0) { throw 'Could not verify the normal UEFI boot order.' }
    for ($i=0; $i -lt $order.Length; $i+=2) {
        if ([BitConverter]::ToUInt16($order,$i) -eq $slot) { throw 'Remove the helper from the normal UEFI boot order first.' }
    }
    Use-SystemEsp {
        param($drive)
        $path = "$drive$EfiRelativePath"
        if (Test-Path -LiteralPath $path) {
            if ((Get-FileHash -LiteralPath $path).Hash -ne $config.ImageHash) { throw 'The EFI file changed after installation.' }
            Remove-Item -LiteralPath $path
        }
        $dir = Split-Path -Parent $path
        if ((Test-Path $dir) -and !(Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir }
    }
    [TrialEfi]::Write($config.BootEntry, $GlobalEfi, $null)
    $expectedShortcut = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'AC Power Return - Shut Down.lnk'
    if ($config.Shortcut -eq $expectedShortcut -and (Test-Path -LiteralPath $expectedShortcut)) {
        Remove-Item -LiteralPath $expectedShortcut
    }
} finally {
    $lock.Dispose()
}
foreach ($name in 'BatteryShutdownStatus.json','Shutdown.lock','Arm-AcShutdown.ps1','Watch-Battery.ps1','Firmware.ps1','install.json','Uninstall.ps1') {
    $file = Join-Path $InstallRoot $name
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
}
if (!(Get-ChildItem -LiteralPath $InstallRoot -Force)) { Remove-Item -LiteralPath $InstallRoot }
Write-Output 'AC Power Return uninstalled.'
