<#
.SYNOPSIS
    CI only: downloads the pinned Inno Setup, checks its hash and signature, installs it into a
    temporary folder, and prints the path to ISCC.exe.
#>
[CmdletBinding()]
param([string]$Dir = (Join-Path $env:RUNNER_TEMP 'inno'))
$ErrorActionPreference = 'Stop'

# Pinned release. The hash is the one winget's manifest lists for JRSoftware.InnoSetup 6.7.3.
$INNO_URL = 'https://github.com/jrsoftware/issrc/releases/download/is-6_7_3/innosetup-6.7.3.exe'
$INNO_SHA256 = '9c73c3bae7ed48d44112a0f48e66742c00090bdb5bef71d9d3c056c66e97b732'

$setup = Join-Path ([IO.Path]::GetTempPath()) 'innosetup-6.7.3.exe'
Invoke-WebRequest $INNO_URL -OutFile $setup
$hash = (Get-FileHash $setup -Algorithm SHA256).Hash.ToLowerInvariant()
if ($hash -ne $INNO_SHA256) { throw "Inno Setup hash mismatch: $hash" }
$sig = Get-AuthenticodeSignature $setup
if ($sig.Status -ne 'Valid') { throw "Inno Setup signature is $($sig.Status)" }
Write-Host "Inno Setup signed by: $($sig.SignerCertificate.Subject)"

$p = Start-Process $setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', "/DIR=`"$Dir`"" -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "Inno Setup install failed ($($p.ExitCode))" }
$iscc = Join-Path $Dir 'ISCC.exe'
if (-not (Test-Path -LiteralPath $iscc)) { throw "No ISCC.exe in $Dir" }
$iscc
