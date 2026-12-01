<#
.SYNOPSIS
    Builds the z++ MSIX packages (x64 and Arm64) and the msixbundle the Microsoft Store takes.

.DESCRIPTION
    Fills in packaging\msix\AppxManifest.xml, draws the logos from assets\zpp-256.png, builds
    resources.pri, and packs target\msix\zpp-<version>-x64.msix, zpp-<version>-arm64.msix and
    zpp-<version>.msixbundle.
    The Store signs what it publishes, so Store uploads stay unsigned. -IdentityName and
    -Publisher must then be the values Partner Center shows under Product identity; the defaults
    are stand-ins until the Store account exists.
    -CertPfx signs the packages for a test install; the certificate's subject must equal -Publisher.

.EXAMPLE
    pwsh -File scripts\build-msix.ps1 -ExeX64 x64\zpp.exe -ExeArm64 arm64\zpp.exe
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ExeX64,
    [Parameter(Mandatory)][string]$ExeArm64,
    [string]$Version,
    [string]$IdentityName = 'CheckboxLabs.zpp',
    [string]$Publisher = 'CN=Checkbox Labs LLC',
    [string]$PublisherDisplayName = 'Checkbox Labs LLC',
    [string]$CertPfx,
    [string]$CertPassword,
    [string]$SdkBin
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$outDir = Join-Path $repo 'target\msix'
$LOGO_SOURCE = Join-Path $repo 'assets\zpp-256.png'
# Square sizes the manifest names, plus the Start, taskbar and Explorer sizes Windows picks from.
$LOGOS = @{
    'StoreLogo.png' = 50; 'Square150x150Logo.png' = 150; 'Square44x44Logo.png' = 44
}
$TARGET_SIZES = @(16, 24, 32, 48, 256)
# makeappx refuses these: "Applications can't register for the ... file type association."
$PACKAGE_FORBIDDEN_TYPES = @('.bat', '.cmd', '.hta')

function Get-CargoVersion {
    $line = Get-Content (Join-Path $repo 'Cargo.toml') | Where-Object { $_ -match '^version\s*=\s*"([^"]+)"' } | Select-Object -First 1
    if (-not $line) { throw 'No version in Cargo.toml' }
    [regex]::Match($line, '"([^"]+)"').Groups[1].Value
}

# The Store wants four parts with the last one 0.
function ConvertTo-PackageVersion([string]$SemVer) {
    $core = ($SemVer -split '[-+]')[0]
    $parts = @($core -split '\.')
    while ($parts.Count -lt 3) { $parts += '0' }
    ($parts[0..2] + '0') -join '.'
}

function Find-SdkBin {
    $root = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    $hostArch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    $found = Get-ChildItem $root -Directory -Filter '10.*' | Sort-Object { [version]$_.Name } -Descending |
        ForEach-Object { Join-Path $_.FullName $hostArch } |
        Where-Object { Test-Path (Join-Path $_ 'makeappx.exe') } | Select-Object -First 1
    if (-not $found) { throw 'makeappx.exe not found. Install the Windows SDK or pass -SdkBin.' }
    $found
}

# The file types come from install.ps1 so the setup, the script, and the package claim the same list.
function Get-TextTypes {
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'install.ps1'), [ref]$null, [ref]$null)
    $names = 'NotepadTypes', 'NotepadPlusPlusTypes', 'ExtraTypes'
    $all = foreach ($name in $names) {
        $assign = $ast.Find({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq "`$$name" }, $true)
        if (-not $assign) { throw "install.ps1 has no `$$name" }
        $assign.Right.FindAll({ param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] }, $true).Value
    }
    @($all | ForEach-Object { $_.ToLowerInvariant() } | Where-Object { $_ -notin $PACKAGE_FORBIDDEN_TYPES } | Sort-Object -Unique)
}

function Get-Machine([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    switch ([BitConverter]::ToUInt16($bytes, $pe + 4)) {
        0x8664 { 'x64' }
        0xAA64 { 'arm64' }
        default { 'unknown' }
    }
}

function Save-Logo([Drawing.Image]$Source, [string]$Path, [int]$Width, [int]$Height) {
    $bmp = [Drawing.Bitmap]::new($Width, $Height)
    $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $side = [Math]::Min($Width, $Height)
        $g.DrawImage($Source, [int](($Width - $side) / 2), [int](($Height - $side) / 2), $side, $side)
        $bmp.Save($Path, [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $g.Dispose(); $bmp.Dispose()
    }
}

function New-Logos([string]$AssetsDir) {
    Add-Type -AssemblyName System.Drawing
    New-Item -ItemType Directory -Force $AssetsDir | Out-Null
    $source = [Drawing.Image]::FromFile($LOGO_SOURCE)
    try {
        foreach ($name in $LOGOS.Keys) { Save-Logo $source (Join-Path $AssetsDir $name) $LOGOS[$name] $LOGOS[$name] }
        Save-Logo $source (Join-Path $AssetsDir 'Wide310x150Logo.png') 310 150
        foreach ($size in $TARGET_SIZES) {
            foreach ($suffix in "targetsize-$size", "targetsize-${size}_altform-unplated") {
                Save-Logo $source (Join-Path $AssetsDir "Square44x44Logo.$suffix.png") $size $size
            }
        }
    } finally {
        $source.Dispose()
    }
}

function Invoke-Tool([string]$Exe, [string[]]$ToolArgs) {
    $output = & $Exe @ToolArgs 2>&1
    if ($LASTEXITCODE -ne 0) { $output | Write-Host; throw "$(Split-Path $Exe -Leaf) failed ($LASTEXITCODE)" }
}

function Write-Manifest([string]$Dir, [string]$Arch, [string[]]$Types) {
    $fileTypes = ($Types | ForEach-Object { "              <uap:FileType>$_</uap:FileType>" }) -join "`r`n"
    $values = @{
        IdentityName = $IdentityName; Publisher = $Publisher; Version = $packageVersion; Arch = $Arch
        PublisherDisplayName = $PublisherDisplayName; FileTypes = $fileTypes
    }
    $text = Get-Content -Raw (Join-Path $repo 'packaging\msix\AppxManifest.xml')
    foreach ($key in $values.Keys) {
        $value = if ($key -eq 'FileTypes') { $values[$key] } else { [Security.SecurityElement]::Escape($values[$key]) }
        $text = $text.Replace("{{$key}}", $value)
    }
    if ($text -match '\{\{\w+\}\}') { throw "Unfilled value in the manifest: $($Matches[0])" }
    [IO.File]::WriteAllText((Join-Path $Dir 'AppxManifest.xml'), $text, [Text.UTF8Encoding]::new($false))
}

function Copy-AppFiles([string]$Dir, [string]$Exe) {
    Copy-Item -LiteralPath $Exe (Join-Path $Dir 'zpp.exe')
    foreach ($name in 'LICENSE', 'NOTICE', 'README.md') { Copy-Item -LiteralPath (Join-Path $repo $name) $Dir }
    $licenses = New-Item -ItemType Directory -Force (Join-Path $Dir 'font-licenses')
    Copy-Item (Join-Path $repo 'fonts\licenses\*') $licenses
}

function New-Package([string]$Arch, [string]$Exe, [string[]]$Types) {
    $stage = Join-Path $outDir "stage-$Arch"
    if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
    New-Item -ItemType Directory -Force $stage | Out-Null
    Copy-AppFiles $stage $Exe
    New-Logos (Join-Path $stage 'Assets')
    Write-Manifest $stage $Arch $Types
    $priConfig = Join-Path $outDir "priconfig-$Arch.xml"
    Invoke-Tool $makepri @('createconfig', '/cf', $priConfig, '/dq', 'en-US', '/pv', '10.0.0', '/o')
    Invoke-Tool $makepri @('new', '/pr', $stage, '/cf', $priConfig, '/of', (Join-Path $stage 'resources.pri'), '/o')
    $msix = Join-Path $outDir "zpp-$Version-$Arch.msix"
    Invoke-Tool $makeappx @('pack', '/d', $stage, '/p', $msix, '/o')
    $msix
}

function Invoke-Sign([string]$Path) {
    $signArgs = @('sign', '/fd', 'SHA256', '/f', $CertPfx)
    if ($CertPassword) { $signArgs += '/p', $CertPassword }
    Invoke-Tool $signtool ($signArgs + $Path)
}

if (-not $Version) { $Version = Get-CargoVersion }
$packageVersion = ConvertTo-PackageVersion $Version
if (-not $SdkBin) { $SdkBin = Find-SdkBin }
$makeappx = Join-Path $SdkBin 'makeappx.exe'
$makepri = Join-Path $SdkBin 'makepri.exe'
$signtool = Join-Path $SdkBin 'signtool.exe'
$ExeX64 = (Resolve-Path -LiteralPath $ExeX64).Path
$ExeArm64 = (Resolve-Path -LiteralPath $ExeArm64).Path
if ((Get-Machine $ExeX64) -ne 'x64') { throw "$ExeX64 is not an x64 exe" }
if ((Get-Machine $ExeArm64) -ne 'arm64') { throw "$ExeArm64 is not an Arm64 exe" }

New-Item -ItemType Directory -Force $outDir | Out-Null
$types = Get-TextTypes
$packages = @((New-Package 'x64' $ExeX64 $types), (New-Package 'arm64' $ExeArm64 $types))
if ($CertPfx) { $packages | ForEach-Object { Invoke-Sign $_ } }

$bundleDir = Join-Path $outDir 'bundle'
if (Test-Path $bundleDir) { Remove-Item -Recurse -Force $bundleDir }
New-Item -ItemType Directory -Force $bundleDir | Out-Null
$packages | ForEach-Object { Copy-Item -LiteralPath $_ $bundleDir }
$bundle = Join-Path $outDir "zpp-$Version.msixbundle"
Invoke-Tool $makeappx @('bundle', '/d', $bundleDir, '/p', $bundle, '/bv', $packageVersion, '/o')
if ($CertPfx) { Invoke-Sign $bundle }

$packages + $bundle
