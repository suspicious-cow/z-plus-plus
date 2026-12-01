<#
.SYNOPSIS
    Signs the z++ msixbundle with a throwaway certificate, installs it, checks what Windows set
    up, removes it, and checks it all left.

.DESCRIPTION
    For CI runners only: it trusts a self-signed certificate machine-wide and installs a package,
    so it refuses to run outside CI unless -OnThisMachine is passed. The certificate's subject
    must equal the package's Publisher (build-msix.ps1's default unless -Publisher is given).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Bundle,
    [string]$Publisher = 'CN=Checkbox Labs LLC',
    [string]$IdentityName = 'CheckboxLabs.zpp',
    [switch]$OnThisMachine
)
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -and -not $OnThisMachine) { throw 'This installs z++ for real. Run it on a CI runner, or pass -OnThisMachine.' }
Import-Module Appx -UseWindowsPowerShell -WarningAction SilentlyContinue

$APP_ID = 'zpp'
$script:fails = 0

function Check([string]$Label, [bool]$Ok) {
    if (-not $Ok) { $script:fails++ }
    '{0,-4} {1}' -f $(if ($Ok) { 'ok' } else { 'FAIL' }), $Label
}

function Get-Machine([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    switch ([BitConverter]::ToUInt16($bytes, $pe + 4)) { 0x8664 { 'x64' } 0xAA64 { 'arm64' } default { 'unknown' } }
}

function Find-Signtool {
    $root = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    Get-ChildItem $root -Directory -Filter '10.*' | Sort-Object { [version]$_.Name } -Descending |
        ForEach-Object { Join-Path $_.FullName 'x64\signtool.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
}

# Packaged file types register as AppX ProgIDs under the user's Classes, each naming the app.
function Test-TypeRegistered([string]$Ext, [string]$Aumid) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("Software\Classes\$Ext\OpenWithProgids")
    if (-not $key) { return $false }
    try {
        foreach ($progId in $key.GetValueNames() | Where-Object { $_ -like 'AppX*' }) {
            $app = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("Software\Classes\$progId\Application")
            if ($app -and $app.GetValue('AppUserModelID') -eq $Aumid) { $app.Dispose(); return $true }
        }
        $false
    } finally { $key.Dispose() }
}

$cpu = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
$expected = if ($cpu -eq 'ARM64') { 'arm64' } else { 'x64' }

# Sign a copy with a throwaway certificate this machine trusts.
$work = Join-Path ([IO.Path]::GetTempPath()) "zpp-msix-test-$PID"
New-Item -ItemType Directory -Force $work | Out-Null
$signed = Join-Path $work (Split-Path $Bundle -Leaf)
Copy-Item -LiteralPath $Bundle $signed
$cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $Publisher -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddDays(1)
$pfx = Join-Path $work 'test.pfx'
$password = ConvertTo-SecureString -String ([guid]::NewGuid().ToString()) -AsPlainText -Force
Export-PfxCertificate -Cert $cert -FilePath $pfx -Password $password | Out-Null
Import-PfxCertificate -FilePath $pfx -CertStoreLocation Cert:\LocalMachine\TrustedPeople -Password $password | Out-Null
$plain = [Net.NetworkCredential]::new('', $password).Password
& (Find-Signtool) sign /fd SHA256 /f $pfx /p $plain $signed | Out-Null
Check "bundle signed ($LASTEXITCODE)" ($LASTEXITCODE -eq 0)

Add-AppxPackage -Path $signed
$pkg = Get-AppxPackage -Name $IdentityName
Check 'package installed' ($null -ne $pkg)
Check "the $expected package for this PC ($($pkg.Architecture))" ("$($pkg.Architecture)" -eq $expected)
$exe = Join-Path "$($pkg.InstallLocation)" 'zpp.exe'
Check "the $expected exe ($(if (Test-Path $exe) { Get-Machine $exe }))" ((Test-Path -LiteralPath $exe) -and (Get-Machine $exe) -eq $expected)
Check 'license and notices included' ((Test-Path (Join-Path $pkg.InstallLocation 'LICENSE')) -and (Test-Path (Join-Path $pkg.InstallLocation 'font-licenses\Hack-LICENSE.txt')))
$alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\zpp.exe'
Check 'zpp works from a terminal (alias)' (Test-Path -LiteralPath $alias)
$aumid = "$($pkg.PackageFamilyName)!$APP_ID"
$sample = '.md', '.txt', '.json', '.rs', '.ps1'
foreach ($ext in $sample) { Check "  $ext offers z++ under Open with" (Test-TypeRegistered $ext $aumid) }

# It starts: a test profile keeps it off screen and away from the runner's settings.
$env:ZPP_PROFILE = 'msix-test'; $env:ZPP_TEST = '1'
Start-Process -FilePath $alias
Start-Sleep -Seconds 3
$running = Get-Process zpp -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$($pkg.InstallLocation)*" }
Check 'z++ starts from the package and keeps running' ($null -ne $running)
$running | Stop-Process -Force
Remove-Item Env:ZPP_PROFILE, Env:ZPP_TEST

Remove-AppxPackage -Package $pkg.PackageFullName
Check 'package removed' ($null -eq (Get-AppxPackage -Name $IdentityName))
Check 'alias removed' (-not (Test-Path -LiteralPath $alias))
Check '.md no longer offers z++' (-not (Test-TypeRegistered '.md' $aumid))

Get-ChildItem Cert:\LocalMachine\TrustedPeople, Cert:\CurrentUser\My | Where-Object Thumbprint -eq $cert.Thumbprint | Remove-Item
Remove-Item -Recurse -Force $work
"fails: $($script:fails)"
if ($script:fails -gt 0) { exit 1 }
