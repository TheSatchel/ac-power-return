$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

function Assert-Parse($source, $name) {
    $tokens = $null
    $errors = $null
    $tree = [System.Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw "$name syntax errors: $($errors.Message -join '; ')" }
    return $tree
}

foreach ($file in Get-ChildItem (Join-Path $root 'windows') -Filter *.ps1) {
    $source = [IO.File]::ReadAllText($file.FullName).Replace('__PAYLOAD__', '')
    $null = Assert-Parse $source $file.Name
}

$readme = [IO.File]::ReadAllLines((Join-Path $root 'README.md'))
$url = 'https://thesatchel.github.io/ac-power-return/install.ps1'
$install = $readme | Where-Object { $_ -eq "irm $url | iex" }
$battery = $readme | Where-Object { $_.Contains($url) -and $_.EndsWith(' -BatteryPercent 20') }
if (!$install -or !$battery) { throw 'The one-line installer commands are missing.' }
$null = Assert-Parse $install 'README install command'
$null = Assert-Parse $battery 'README 20 percent install command'

$bootstrap = [IO.File]::ReadAllText((Join-Path $root 'docs/install.ps1'))
$null = Assert-Parse $bootstrap 'installation bootstrap'
$fakeInstaller = 'param([int]$BatteryPercent = 0); Write-Output $BatteryPercent'
$sha = [Security.Cryptography.SHA256]::Create()
try { $fakeHash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($fakeInstaller))).Replace('-','') }
finally { $sha.Dispose() }
function Invoke-WebRequest {
    [CmdletBinding()]
    param([string]$Uri, [switch]$UseBasicParsing, [string]$OutFile)
    [IO.File]::WriteAllText($OutFile, $fakeInstaller, [Text.UTF8Encoding]::new($false))
}
function Invoke-RestMethod([string]$Uri) {
    if ($Uri -ne $url) { throw "Unexpected bootstrap URL: $Uri" }
    return $bootstrap
}

try {
    & ([scriptblock]::Create($install))
    throw 'The bootstrap accepted a mismatched installer.'
} catch {
    if ($_.Exception.Message -ne 'Installer SHA-256 mismatch') { throw }
}
$bootstrap = [regex]::Replace($bootstrap, '(?<=\$expected = '')[A-F0-9]{64}', $fakeHash)
if ((& ([scriptblock]::Create($install))) -ne 0) { throw 'Default installer option failed.' }
if ((& ([scriptblock]::Create($battery))) -ne 20) { throw 'BatteryPercent forwarding failed.' }

$watch = [IO.File]::ReadAllText((Join-Path $root 'windows/Watch-Battery.ps1'))
$tree = Assert-Parse $watch 'battery monitor'
$function = $tree.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-ShouldShutDown'}, $false)
$Threshold = 20
. ([scriptblock]::Create($function.Extent.Text))
foreach ($item in @(@(0,0,20,$true),@(0,0,19,$true),@(0,0,21,$false),@(1,0,20,$false),@(255,0,3,$false),@(0,128,0,$false),@(0,255,0,$false),@(0,0,255,$false))) {
    $sample = @{ACLineStatus=$item[0]; BatteryFlag=$item[1]; BatteryLifePercent=$item[2]}
    if ((Test-ShouldShutDown $sample) -ne $item[3]) { throw "Battery rule failed: $item" }
}
Write-Output 'Windows installer, checksum, and 8 battery rules passed.'
