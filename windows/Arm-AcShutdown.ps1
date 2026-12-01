#requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$ValidateOnly, [switch]$Interactive)

. (Join-Path $PSScriptRoot 'Firmware.ps1')
$lock = $null
try {
    $lock = [IO.File]::Open((Join-Path $PSScriptRoot 'Shutdown.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    Assert-Compatible
    $config = Get-Content -Raw -LiteralPath $ConfigPath | ConvertFrom-Json
    $slot = Get-OwnedBootOption $config
    $bootOrder = [TrialEfi]::Read('BootOrder', $GlobalEfi)
    if (!$bootOrder -or $bootOrder.Length % 2 -ne 0) { throw 'Could not read the normal UEFI boot order.' }
    for ($i = 0; $i -lt $bootOrder.Length; $i += 2) {
        if ([BitConverter]::ToUInt16($bootOrder, $i) -eq $slot) { throw 'The helper must stay outside the normal boot order.' }
    }
    if ($null -ne [TrialEfi]::Read('BootNext', $GlobalEfi)) { throw 'A one-time boot is already pending.' }
    if ($null -ne [TrialEfi]::Read('OmenAcWakeArm', $TrialGuid)) { throw 'An AC power-on request is already pending.' }
    Use-SystemEsp {
        param($drive)
        if ((Get-FileHash -LiteralPath "$drive$EfiRelativePath" -Algorithm SHA256).Hash -ne $config.ImageHash) {
            throw 'The installed EFI application did not match its checksum.'
        }
    }
    if ($ValidateOnly) { Write-Output 'Shutdown helper validated.'; exit 0 }
    if ((Get-CimInstance -Namespace root/wmi -ClassName BatteryStatus).PowerOnline -ne $false) {
        throw 'Unplug the charger first. Keep it unplugged until the laptop has shut down.'
    }
    if ($Interactive) {
        $confirm = Read-Host 'Save your work. Enter YES to shut down and wait for AC'
        if ($confirm -cne 'YES') { exit 0 }
    }
    if ((Get-CimInstance -Namespace root/wmi -ClassName BatteryStatus).PowerOnline -ne $false) { throw 'AC is connected.' }
    if ($null -ne [TrialEfi]::Read('BootNext', $GlobalEfi)) { throw 'A one-time boot is already pending.' }

    $marker = [Collections.Generic.List[byte]]::new()
    $marker.AddRange([BitConverter]::GetBytes([uint32]0x38413141))
    $now = Get-Date
    foreach ($stamp in @($now, $now.ToUniversalTime())) {
        for ($i=0; $i -le 3; $i++) { $marker.AddRange([BitConverter]::GetBytes([TrialEfi]::MinuteKey($stamp.AddMinutes($i)))) }
    }
    $arm = $marker.ToArray()
    $slotBytes = [BitConverter]::GetBytes([uint16]$slot)
    try {
        [TrialEfi]::Write('OmenAcWakeArm', $TrialGuid, $arm)
        [TrialEfi]::Write('BootNext', $GlobalEfi, $slotBytes)
        if (![TrialEfi]::Equal([TrialEfi]::Read('BootNext', $GlobalEfi), $slotBytes)) { throw 'Could not verify the one-time boot request.' }
        & shutdown.exe /r /t 0 /d p:0:0 /c 'AC Power Return shutdown'
        if ($LASTEXITCODE -ne 0) { throw "Windows restart returned $LASTEXITCODE." }
    } catch {
        if ([TrialEfi]::Equal([TrialEfi]::Read('BootNext', $GlobalEfi), $slotBytes)) { [TrialEfi]::Write('BootNext', $GlobalEfi, $null) }
        if ([TrialEfi]::Equal([TrialEfi]::Read('OmenAcWakeArm', $TrialGuid), $arm)) { [TrialEfi]::Write('OmenAcWakeArm', $TrialGuid, $null) }
        throw
    }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    if ($Interactive) { $null = Read-Host 'Press Enter to close' }
    exit 1
} finally {
    if ($lock) { $lock.Dispose() }
}
