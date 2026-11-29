<#
.SYNOPSIS
    Installs z++ with the setup exe, checks everything it added, uninstalls, and checks it all left.

.DESCRIPTION
    For CI runners only: it really installs z++ (per user or for all users) and changes file
    associations, so it refuses to run outside CI unless -OnThisMachine is passed.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Setup,
    [ValidateSet('user', 'all')][string]$Mode = 'user',
    [switch]$OnThisMachine
)
$ErrorActionPreference = 'Stop'
if ($env:CI -ne 'true' -and -not $OnThisMachine) { throw 'This installs z++ for real. Run it on a CI runner, or pass -OnThisMachine.' }

$AppId = '{BC361FD4-1632-48CE-90C8-0E4E48E02EC1}_is1'
$TypeCount = 91
$script:fails = 0

function Check([string]$Label, [bool]$Ok) {
    if (-not $Ok) { $script:fails++ }
    '{0,-4} {1}' -f $(if ($Ok) { 'ok' } else { 'FAIL' }), $Label
}

# Setup runs in 64-bit mode, so it writes the 64-bit registry view whatever this host is.
$hive = if ($Mode -eq 'all') { 'LocalMachine' } else { 'CurrentUser' }
$root = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, 'Registry64')
$dir = if ($Mode -eq 'all') { Join-Path $env:ProgramFiles 'z++' } else { Join-Path $env:LOCALAPPDATA 'Programs\z++' }
$programs = if ($Mode -eq 'all') { [Environment]::GetFolderPath('CommonPrograms') } else { [Environment]::GetFolderPath('Programs') }
$shortcut = Join-Path $programs 'z++.lnk'

function Get-Value([string]$Key, [string]$Name = '') {
    $k = $root.OpenSubKey($Key)
    if (-not $k) { return $null }
    try { $k.GetValue($Name) } finally { $k.Dispose() }
}

function Test-Key([string]$Key) {
    $k = $root.OpenSubKey($Key)
    if ($k) { $k.Dispose(); return $true }
    $false
}

function Get-Machine([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    switch ([BitConverter]::ToUInt16($bytes, $pe + 4)) { 0x8664 { 'x64' } 0xAA64 { 'arm64' } default { 'unknown' } }
}

# Windows on Arm reports ARM64 even to an emulated x64 PowerShell through PROCESSOR_ARCHITEW6432.
$cpu = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
$expected = if ($cpu -eq 'ARM64') { 'arm64' } else { 'x64' }
$uninstallKey = "Software\Microsoft\Windows\CurrentVersion\Uninstall\$AppId"

$log = Join-Path ([IO.Path]::GetTempPath()) "zpp-setup-$Mode.log"
$modeSwitch = if ($Mode -eq 'all') { '/ALLUSERS' } else { '/CURRENTUSER' }
$p = Start-Process -FilePath $Setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', $modeSwitch, '/TASKS="contextmenu,defaults"', "/LOG=`"$log`"" -Wait -PassThru
Check "setup exited 0 ($($p.ExitCode))" ($p.ExitCode -eq 0)

$exe = Join-Path $dir 'zpp.exe'
Check "installed to $dir" (Test-Path -LiteralPath $exe)
Check "the $expected exe for this PC ($(if (Test-Path $exe) { Get-Machine $exe }))" ((Test-Path $exe) -and (Get-Machine $exe) -eq $expected)
Check 'license and notices installed' ((Test-Path (Join-Path $dir 'LICENSE')) -and (Test-Path (Join-Path $dir 'NOTICE')) -and (Test-Path (Join-Path $dir 'font-licenses')))
Check 'Start menu shortcut' (Test-Path -LiteralPath $shortcut)
Check 'listed in Settings > Apps' ((Get-Value $uninstallKey 'DisplayName') -eq 'z++')
Check 'Win+R: zpp' ((Get-Value 'Software\Microsoft\Windows\CurrentVersion\App Paths\zpp.exe') -eq $exe)
Check 'Open with entry' ((Get-Value 'Software\Classes\Applications\zpp.exe\shell\open\command') -eq "`"$exe`" `"%1`"")
Check 'Edit with z++ on the right-click menu' ((Get-Value 'Software\Classes\*\shell\zpp') -eq 'Edit with z++')
Check 'file type zpp.file' ((Get-Value 'Software\Classes\zpp.file\shell\open\command') -eq "`"$exe`" `"%1`"")
Check 'Default apps lists z++' ((Get-Value 'Software\RegisteredApplications' 'z++') -eq 'Software\z++\Capabilities')
$assoc = $root.OpenSubKey('Software\z++\Capabilities\FileAssociations')
$assocCount = if ($assoc) { $assoc.ValueCount } else { 0 }
Check "z++ offered for $assocCount of $TypeCount types" ($assocCount -eq $TypeCount)
$withProgId = $root.OpenSubKey('Software\Classes\.md\OpenWithProgids')
Check '.md lists z++ under Open with' ($withProgId -and $withProgId.GetValueNames() -contains 'zpp.file')
$claimed = "$(Get-Value 'Software\z++\Install' 'ClaimedTypes')".Split(' ', [StringSplitOptions]::RemoveEmptyEntries)
"     z++ became the default for $($claimed.Count) types that had none"
foreach ($ext in $claimed | Select-Object -First 3) { Check "  $ext opens with z++" ((Get-Value "Software\Classes\$ext") -eq 'zpp.file') }

# It starts: a test profile keeps it off screen and away from the runner's settings.
$env:ZPP_PROFILE = 'installer-test'; $env:ZPP_TEST = '1'
$run = Start-Process -FilePath $exe -PassThru
Start-Sleep -Seconds 3
Check 'z++ starts and keeps running' (-not $run.HasExited)
if (-not $run.HasExited) { $run.Kill(); $run.WaitForExit(5000) | Out-Null }
Remove-Item Env:ZPP_PROFILE, Env:ZPP_TEST

# Uninstall. The uninstaller hands off to a temporary copy, so wait for the folder to go.
$uninstaller = Join-Path $dir 'unins000.exe'
Check 'uninstaller present' (Test-Path -LiteralPath $uninstaller)
$u = Start-Process -FilePath $uninstaller -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait -PassThru
Check "uninstaller exited 0 ($($u.ExitCode))" ($u.ExitCode -eq 0)
for ($i = 0; $i -lt 60 -and (Test-Path -LiteralPath $exe); $i++) { Start-Sleep -Seconds 1 }
for ($i = 0; $i -lt 30 -and (Test-Key $uninstallKey); $i++) { Start-Sleep -Seconds 1 }

Check 'program folder removed' (-not (Test-Path -LiteralPath $dir))
Check 'Start menu shortcut removed' (-not (Test-Path -LiteralPath $shortcut))
Check 'gone from Settings > Apps' (-not (Test-Key $uninstallKey))
Check 'Win+R entry removed' (-not (Test-Key 'Software\Microsoft\Windows\CurrentVersion\App Paths\zpp.exe'))
Check 'Open with entry removed' (-not (Test-Key 'Software\Classes\Applications\zpp.exe'))
Check 'right-click entry removed' (-not (Test-Key 'Software\Classes\*\shell\zpp'))
Check 'file type removed' (-not (Test-Key 'Software\Classes\zpp.file'))
Check 'Default apps entry removed' ($null -eq (Get-Value 'Software\RegisteredApplications' 'z++'))
Check 'capabilities and install record removed' (-not (Test-Key 'Software\z++\Capabilities') -and -not (Test-Key 'Software\z++\Install'))
$withProgId = $root.OpenSubKey('Software\Classes\.md\OpenWithProgids')
Check '.md no longer lists z++' (-not $withProgId -or -not ($withProgId.GetValueNames() -contains 'zpp.file'))
foreach ($ext in $claimed) { if ((Get-Value "Software\Classes\$ext") -eq 'zpp.file') { Check "  $ext given back" $false } }

"fails: $($script:fails)"
if ($script:fails -gt 0) {
    if (Test-Path $log) { Get-Content $log -Tail 40 }
    exit 1
}
