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

$readme = [IO.File]::ReadAllText((Join-Path $root 'README.md'))
$install = [regex]::Match($readme, '(?m)^& \{ param\([^\r\n]+$').Value
if (!$install) { throw 'The one-line installer is missing.' }
$null = Assert-Parse "$install -BatteryPercent 20" 'README install command'

$watch = [IO.File]::ReadAllText((Join-Path $root 'windows/Watch-Battery.ps1'))
$tree = Assert-Parse $watch 'battery monitor'
$function = $tree.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-ShouldShutDown'}, $false)
$Threshold = 20
. ([scriptblock]::Create($function.Extent.Text))
foreach ($item in @(@(0,0,20,$true),@(0,0,19,$true),@(0,0,21,$false),@(1,0,20,$false),@(255,0,3,$false),@(0,128,0,$false),@(0,255,0,$false),@(0,0,255,$false))) {
    $sample = @{ACLineStatus=$item[0]; BatteryFlag=$item[1]; BatteryLifePercent=$item[2]}
    if ((Test-ShouldShutDown $sample) -ne $item[3]) { throw "Battery rule failed: $item" }
}
Write-Output 'Windows PowerShell syntax and 8 battery rules passed.'
