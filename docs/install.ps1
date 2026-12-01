[CmdletBinding()]
param([ValidateRange(0,99)][int]$BatteryPercent = 0)

$installer = [IO.Path]::GetTempFileName()
try {
    $url = 'https://github.com/TheSatchel/ac-power-return/releases/download/v0.1.0/Install-AcPowerReturn.ps1'
    $expected = 'CA29335EB23655C2760B9668D212F3593953968CB78E85AB57D2676C548DFFF3'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $installer -ErrorAction Stop
    if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256 -ErrorAction Stop).Hash -ne $expected) {
        throw 'Installer SHA-256 mismatch'
    }
    & ([scriptblock]::Create([IO.File]::ReadAllText($installer))) -BatteryPercent $BatteryPercent
} finally {
    Remove-Item -LiteralPath $installer
}
