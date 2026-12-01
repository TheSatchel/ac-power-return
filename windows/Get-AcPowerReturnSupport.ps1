[CmdletBinding()]
param()

$board = Get-CimInstance Win32_BaseBoard
$firmware = Get-CimInstance Win32_BIOS
$computer = Get-CimInstance Win32_ComputerSystem
$wakeAlarm = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
    Where-Object InstanceId -like 'ACPI\ACPI000E*').Count -gt 0
$secureBoot = $null
try { $secureBoot = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
[pscustomobject]@{
    Manufacturer = $board.Manufacturer
    Model = $computer.Model
    Board = $board.Product
    Bios = $firmware.SMBIOSBIOSVersion
    AcpiWakeAlarm = $wakeAlarm
    SecureBoot = $secureBoot
    KnownWindowsProfile = ($board.Manufacturer -match '^HP\b' -and
        $board.Product -eq '8A1A' -and $firmware.SMBIOSBIOSVersion -eq 'F.19' -and
        $env:PROCESSOR_ARCHITECTURE -eq 'AMD64')
}
