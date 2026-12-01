#requires -RunAsAdministrator
[CmdletBinding()]
param([ValidateRange(1,99)][int]$Threshold = 20, [switch]$ValidateOnly)

$ErrorActionPreference = 'Stop'
$helper = Join-Path $PSScriptRoot 'Arm-AcShutdown.ps1'
$statusFile = Join-Path $PSScriptRoot 'BatteryShutdownStatus.json'
$engine = Join-Path $PSHOME 'powershell.exe'

Add-Type @'
using System.Runtime.InteropServices;
public static class OmenBattery {
    [StructLayout(LayoutKind.Sequential)]
    public struct Status {
        public byte ACLineStatus;
        public byte BatteryFlag;
        public byte BatteryLifePercent;
        public byte SystemStatusFlag;
        public uint BatteryLifeTime;
        public uint BatteryFullLifeTime;
    }
    [DllImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool GetSystemPowerStatus(out Status status);
}
'@

function Read-PowerStatus {
    $power = New-Object 'OmenBattery+Status'
    if ([OmenBattery]::GetSystemPowerStatus([ref]$power)) { return $power }
}

function Test-ShouldShutDown($power) {
    return ($null -ne $power -and $power.ACLineStatus -eq 0 -and
        $power.BatteryFlag -ne 255 -and ($power.BatteryFlag -band 128) -eq 0 -and
        $power.BatteryLifePercent -le $threshold)
}

function Write-MonitorStatus($phase, $power, $detail) {
    [pscustomobject]@{
        LastCheck = [DateTime]::Now.ToString('s')
        Phase = $phase
        Threshold = $threshold
        ACLineStatus = $power.ACLineStatus
        Battery = $power.BatteryLifePercent
        Account = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        Detail = $detail
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath $statusFile -Encoding UTF8
}

$power = Read-PowerStatus
if ($ValidateOnly) {
    $cases = @(
        @{ACLineStatus=0;BatteryFlag=2;BatteryLifePercent=$Threshold;Expected=$true},
        @{ACLineStatus=0;BatteryFlag=2;BatteryLifePercent=($Threshold-1);Expected=$true},
        @{ACLineStatus=0;BatteryFlag=2;BatteryLifePercent=($Threshold+1);Expected=$false},
        @{ACLineStatus=1;BatteryFlag=8;BatteryLifePercent=20;Expected=$false},
        @{ACLineStatus=255;BatteryFlag=0;BatteryLifePercent=5;Expected=$false},
        @{ACLineStatus=0;BatteryFlag=128;BatteryLifePercent=0;Expected=$false},
        @{ACLineStatus=0;BatteryFlag=255;BatteryLifePercent=20;Expected=$false},
        @{ACLineStatus=0;BatteryFlag=0;BatteryLifePercent=255;Expected=$false}
    )
    foreach ($case in $cases) {
        if ((Test-ShouldShutDown $case) -ne $case.Expected) { throw 'Battery decision check failed.' }
    }
    [pscustomobject]@{
        Cases = $cases.Count
        Threshold = $threshold
        ActualBattery = $power.BatteryLifePercent
        ActualACLineStatus = $power.ACLineStatus
        ActualWouldShutDown = (Test-ShouldShutDown $power)
    } | ConvertTo-Json -Compress
    exit 0
}

$validation = & $engine -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File $helper -ValidateOnly
if ($LASTEXITCODE -ne 0) {
    Write-MonitorStatus 'Unavailable' $power 'The AC-wake shutdown helper did not pass its current-machine checks.'
    exit 1
}

$retryAfter = [DateTime]::MinValue
$lastStatus = ''
$lastWrite = [DateTime]::MinValue
while ($true) {
    $power = Read-PowerStatus
    $now = [DateTime]::UtcNow
    $phase = 'Waiting'
    $detail = $null
    if (Test-ShouldShutDown $power) {
        $phase = 'Battery threshold reached'
        if ($now -ge $retryAfter) {
            Write-MonitorStatus 'Requesting AC-wake shutdown' $power $null
            try {
                & $engine -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File $helper | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Shutdown helper exit code: $LASTEXITCODE." }
                $phase = 'Shutdown requested'
            } catch {
                $phase = 'Shutdown attempt failed'
                $detail = $_.Exception.Message
            }
            $retryAfter = [DateTime]::UtcNow.AddMinutes(1)
        }
    } elseif ($null -ne $power -and $power.ACLineStatus -eq 1) {
        $phase = 'On AC power'
        $retryAfter = [DateTime]::MinValue
    }

    $key = "$phase/$($power.ACLineStatus)"
    if ($key -ne $lastStatus -or ($now - $lastWrite).TotalMinutes -ge 1) {
        Write-MonitorStatus $phase $power $detail
        $lastStatus = $key
        $lastWrite = $now
    }
    Start-Sleep -Seconds 10
}
