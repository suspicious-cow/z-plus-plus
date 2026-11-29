<#
.SYNOPSIS
    Builds the z++ setup exe (one installer for x64 and Arm64) with Inno Setup.

.DESCRIPTION
    Takes the two release exes, signs them first when -SignCommand is given, and compiles
    installer\zpp.iss. The setup exe lands in target\installer\zpp-<version>-setup.exe.
    -SignCommand is a signtool command line with $f where the file goes, for example:
        signtool sign /fd SHA256 /tr http://timestamp.example /td SHA256 /a $f
    Inno Setup signs the setup exe and its uninstaller with the same command.

.EXAMPLE
    pwsh -File scripts\build-installer.ps1 -ExeX64 x64\zpp.exe -ExeArm64 arm64\zpp.exe
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ExeX64,
    [Parameter(Mandatory)][string]$ExeArm64,
    [string]$Version,
    [string]$Publisher,
    [string]$SignCommand,
    [string]$Iscc
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent

function Get-CargoVersion {
    $line = Get-Content (Join-Path $repo 'Cargo.toml') | Where-Object { $_ -match '^version\s*=\s*"([^"]+)"' } | Select-Object -First 1
    if (-not $line) { throw 'No version in Cargo.toml' }
    [regex]::Match($line, '"([^"]+)"').Groups[1].Value
}

function Find-Iscc {
    $candidates = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'))
    $found = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    if (-not $found) { throw 'ISCC.exe not found. Install Inno Setup 6 or pass -Iscc.' }
    $found
}

# The PE header's machine field says which CPU an exe is for.
function Get-Machine([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    switch ([BitConverter]::ToUInt16($bytes, $pe + 4)) {
        0x8664 { 'x64' }
        0xAA64 { 'arm64' }
        default { 'unknown' }
    }
}

function Invoke-Sign([string]$Path) {
    $cmd = $SignCommand.Replace('$f', "`"$Path`"")
    & cmd.exe /c $cmd
    if ($LASTEXITCODE -ne 0) { throw "Signing failed ($LASTEXITCODE): $Path" }
}

if (-not $Version) { $Version = Get-CargoVersion }
if (-not $Iscc) { $Iscc = Find-Iscc }
$ExeX64 = (Resolve-Path -LiteralPath $ExeX64).Path
$ExeArm64 = (Resolve-Path -LiteralPath $ExeArm64).Path
if ((Get-Machine $ExeX64) -ne 'x64') { throw "$ExeX64 is not an x64 exe" }
if ((Get-Machine $ExeArm64) -ne 'arm64') { throw "$ExeArm64 is not an Arm64 exe" }

$isccArgs = @("/DAppVersion=$Version", "/DExeX64=$ExeX64", "/DExeArm64=$ExeArm64")
if ($Publisher) { $isccArgs += "/DPublisher=$Publisher" }
if ($SignCommand) {
    Invoke-Sign $ExeX64
    Invoke-Sign $ExeArm64
    $isccArgs += '/DSign', "/Szppsign=$SignCommand"
}
$isccArgs += (Join-Path $repo 'installer\zpp.iss')

& $Iscc @isccArgs
if ($LASTEXITCODE -ne 0) { throw "ISCC failed ($LASTEXITCODE)" }
$setup = Join-Path $repo "target\installer\zpp-$Version-setup.exe"
if (-not (Test-Path -LiteralPath $setup)) { throw "No setup exe at $setup" }
$setup
