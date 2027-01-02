# Builds the Windows release and the Inno Setup installer.
# Usage: powershell -ExecutionPolicy Bypass -File tool\build_installer.ps1 [-SkipAppBuild]

param(
    [switch]$SkipAppBuild
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

$pubspec = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root 'pubspec.yaml')
$versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*(\d+\.\d+\.\d+)(?:\+(\d+))?')
if (-not $versionMatch.Success) {
    throw 'Could not read a numeric version (x.y.z) from pubspec.yaml.'
}
$version = $versionMatch.Groups[1].Value
$build = if ($versionMatch.Groups[2].Success) { $versionMatch.Groups[2].Value } else { '0' }
$versionQuad = "$version.$build"

if (-not $SkipAppBuild) {
    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        throw 'flutter was not found in PATH.'
    }
    & flutter build windows --release
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows failed with exit code $LASTEXITCODE."
    }
}

$releaseDir = Join-Path $root 'build\windows\x64\runner\Release'
if (-not (Test-Path -LiteralPath (Join-Path $releaseDir 'mycadence.exe') -PathType Leaf)) {
    throw "The Windows release was not found in $releaseDir. Run without -SkipAppBuild first."
}

$candidates = @()
if ($env:ISCC) { $candidates += $env:ISCC }
$isccCommand = Get-Command 'iscc.exe' -ErrorAction SilentlyContinue
if ($isccCommand) { $candidates += $isccCommand.Source }
if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe') }
if ($env:ProgramFiles) { $candidates += (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe') }
if ($env:LOCALAPPDATA) { $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe') }
$iscc = $null
foreach ($candidate in $candidates) {
    if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        $iscc = $candidate
        break
    }
}
if (-not $iscc) {
    throw 'Inno Setup 6 was not found. Install it from https://jrsoftware.org/isdl.php or set the ISCC environment variable to ISCC.exe.'
}

New-Item -ItemType Directory -Force -Path (Join-Path $root 'build\dist') | Out-Null
& $iscc "/DMyAppVersion=$version" "/DMyAppBuild=$build" "/DMyAppVersionQuad=$versionQuad" (Join-Path $root 'installer\mycadence.iss')
if ($LASTEXITCODE -ne 0) {
    throw "Inno Setup failed with exit code $LASTEXITCODE."
}

$setup = Join-Path $root "build\dist\MyCadence-$version-windows-x64-setup.exe"
if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) {
    throw "The setup was not created: $setup"
}
Write-Host "Setup: $setup"
