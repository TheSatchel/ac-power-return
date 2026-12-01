[CmdletBinding()]
param([ValidateRange(0,99)][int]$BatteryPercent = 0)

$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if (!([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Open 64-bit Windows PowerShell as Administrator before installing.'
}

$payload = @{
__PAYLOAD__
}
$encoding = [Text.UTF8Encoding]::new($false)
. ([scriptblock]::Create($encoding.GetString([Convert]::FromBase64String($payload['Firmware.ps1']))))
Assert-Compatible

if (Test-Path $InstallRoot) { throw "An installation already exists at $InstallRoot. Run its Uninstall.ps1 first." }
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($task) { throw "A scheduled task already uses the name $TaskName." }
if ($null -ne [TrialEfi]::Read('BootNext', $GlobalEfi) -or
    $null -ne [TrialEfi]::Read('OmenAcWakeArm', $TrialGuid)) {
    throw 'A one-time firmware boot or AC power-on request is already pending.'
}

$esp = @(Get-Partition | Where-Object { $_.IsSystem -and $_.GptType -eq '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' })
if ($esp.Count -ne 1 -or !$esp[0].Guid) { throw 'Could not identify one GPT EFI System Partition.' }
$esp = $esp[0]
$disk = Get-Disk -Number $esp.DiskNumber
$originalOrder = [TrialEfi]::Read('BootOrder', $GlobalEfi)
if (!$originalOrder -or $originalOrder.Length % 2 -ne 0) { throw 'Could not read the normal UEFI boot order.' }

$entry = $null
foreach ($slot in 32416..32431) {
    $name = 'Boot{0:X4}' -f $slot
    $listed = $false
    for ($i=0; $i -lt $originalOrder.Length; $i+=2) {
        if ([BitConverter]::ToUInt16($originalOrder,$i) -eq $slot) { $listed=$true; break }
    }
    if (!$listed -and $null -eq [TrialEfi]::Read($name, $GlobalEfi)) { $entry=$name; break }
}
if (!$entry) { throw 'No available boot slot outside the normal boot order.' }
$efi = [Convert]::FromBase64String($payload['omen_ac_wake.efi'])

$devicePath = [Collections.Generic.List[byte]]::new()
$devicePath.AddRange([byte[]](4,1,42,0))
$devicePath.AddRange([BitConverter]::GetBytes([uint32]$esp.PartitionNumber))
$devicePath.AddRange([BitConverter]::GetBytes([uint64]($esp.Offset / $disk.LogicalSectorSize)))
$devicePath.AddRange([BitConverter]::GetBytes([uint64]($esp.Size / $disk.LogicalSectorSize)))
$devicePath.AddRange(([Guid]$esp.Guid).ToByteArray())
$devicePath.AddRange([byte[]](2,2))
$pathText = [Text.Encoding]::Unicode.GetBytes($EfiRelativePath + [char]0)
$devicePath.AddRange([byte[]](4,4))
$devicePath.AddRange([BitConverter]::GetBytes([uint16]($pathText.Length + 4)))
$devicePath.AddRange($pathText)
$devicePath.AddRange([byte[]](127,255,4,0))

$bootOption = [Collections.Generic.List[byte]]::new()
$bootOption.AddRange([BitConverter]::GetBytes([uint32]1))
$bootOption.AddRange([BitConverter]::GetBytes([uint16]$devicePath.Count))
$bootOption.AddRange([Text.Encoding]::Unicode.GetBytes('AC Power Return one-time helper' + [char]0))
$bootOption.AddRange($devicePath.ToArray())
$bootBytes = $bootOption.ToArray()

$engine = Join-Path $PSHOME 'powershell.exe'
$shortcutPath = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'AC Power Return - Shut Down.lnk'
if (Test-Path $shortcutPath) { throw 'The desktop shortcut already exists.' }
$createdRoot = $false
$created = @{Esp=$false}
$createdTask = $false
$createdLink = $false

try {
    New-Item -ItemType Directory -Path $InstallRoot | Out-Null
    $createdRoot = $true
    $acl = Get-Acl -LiteralPath $InstallRoot
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in 'S-1-5-18', 'S-1-5-32-544') {
        $sid = [Security.Principal.SecurityIdentifier]::new($principal)
        $rule = [Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $InstallRoot -AclObject $acl
    foreach ($file in 'Firmware.ps1','Arm-AcShutdown.ps1','Watch-Battery.ps1','Uninstall.ps1') {
        [IO.File]::WriteAllBytes((Join-Path $InstallRoot $file), [Convert]::FromBase64String($payload[$file]))
    }

    $imageHash = Use-SystemEsp {
        param($drive)
        $dir = "$drive\EFI\AcPowerReturn"
        if (Test-Path $dir) { throw 'The EFI installation directory already exists.' }
        New-Item -ItemType Directory -Path $dir | Out-Null
        $created.Esp = $true
        [IO.File]::WriteAllBytes("$drive$EfiRelativePath", $efi)
        if (![TrialEfi]::Equal($efi,[IO.File]::ReadAllBytes("$drive$EfiRelativePath"))) { throw 'EFI copy failed readback.' }
        (Get-FileHash -LiteralPath "$drive$EfiRelativePath" -Algorithm SHA256).Hash
    }
    [TrialEfi]::Write($entry, $GlobalEfi, $bootBytes)
    if (![TrialEfi]::Equal($originalOrder,[TrialEfi]::Read('BootOrder',$GlobalEfi))) { throw 'The normal boot order changed unexpectedly.' }

    [pscustomobject]@{BootEntry=$entry; BootOption=[Convert]::ToBase64String($bootBytes); ImageHash=$imageHash; BatteryPercent=$BatteryPercent; Shortcut=$shortcutPath} |
        ConvertTo-Json | Set-Content -LiteralPath $ConfigPath -Encoding UTF8

    $armScript = Join-Path $InstallRoot 'Arm-AcShutdown.ps1'
    & $engine -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File $armScript -ValidateOnly
    if ($LASTEXITCODE -ne 0) { throw 'The installed shutdown helper did not pass its preflight.' }
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $engine
    $shortcut.Arguments = '-NoProfile -Command "Start-Process -FilePath ''' + $engine + ''' -Verb RunAs -ArgumentList @(''-NoProfile'',''-ExecutionPolicy'',''RemoteSigned'',''-File'',''' + $armScript + ''',''-Interactive'')"'
    $shortcut.Description = 'Shut down on battery and cold boot when AC returns.'
    $createdLink = $true
    $shortcut.Save()

    if ($BatteryPercent) {
        $watch = Join-Path $InstallRoot 'Watch-Battery.ps1'
        & $engine -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File $watch -Threshold $BatteryPercent -ValidateOnly
        if ($LASTEXITCODE -ne 0) { throw 'Battery monitor preflight failed.' }
        $action = New-ScheduledTaskAction -Execute $engine -Argument ('-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "{0}" -Threshold {1}' -f $watch,$BatteryPercent)
        $trigger = New-ScheduledTaskTrigger -AtStartup
        $principal = New-ScheduledTaskPrincipal -UserId SYSTEM -LogonType ServiceAccount -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -StartWhenAvailable -RestartCount 3 -RestartInterval ([TimeSpan]::FromMinutes(1))
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings | Out-Null
        $createdTask = $true
        $battery = Get-CimInstance Win32_Battery
        $ac = (Get-CimInstance -Namespace root/wmi -ClassName BatteryStatus).PowerOnline
        if ($ac -eq $true -or $battery.EstimatedChargeRemaining -gt $BatteryPercent) {
            Start-ScheduledTask -TaskName $TaskName
        } else {
            Write-Output 'The monitor will start on the next Windows boot. Plug in AC before starting it manually.'
        }
    }

    Write-Output "Installed. Use the desktop shortcut: $shortcutPath"
} catch {
    if ($createdTask) {
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    }
    if ($createdLink -and (Test-Path $shortcutPath)) { Remove-Item -LiteralPath $shortcutPath }
    if ([TrialEfi]::Equal([TrialEfi]::Read($entry,$GlobalEfi),$bootBytes)) { [TrialEfi]::Write($entry,$GlobalEfi,$null) }
    if ($created.Esp) {
        Use-SystemEsp {
            param($drive)
            if (Test-Path "$drive$EfiRelativePath") { Remove-Item -LiteralPath "$drive$EfiRelativePath" }
            Remove-Item -LiteralPath "$drive\EFI\AcPowerReturn"
        }
    }
    if ($createdRoot) { Remove-Item -LiteralPath $InstallRoot -Recurse }
    throw
}
