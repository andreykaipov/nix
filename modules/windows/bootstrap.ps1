param(
    [switch]$Standalone
)
$ErrorActionPreference = 'Stop'
$distro = 'Ubuntu'
$configuration = Join-Path $PSScriptRoot 'configuration.dsc.yaml'
$wslBootstrap = Join-Path $PSScriptRoot 'bootstrap-wsl.sh'

if ($Standalone -or -not (Test-Path -LiteralPath $configuration)) {
    $downloadRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([System.IO.Path]::GetRandomFileName())
    New-Item -ItemType Directory -Force -Path $downloadRoot | Out-Null
    $configuration = Join-Path $downloadRoot 'configuration.dsc.yaml'
    $wslBootstrap = Join-Path $downloadRoot 'bootstrap-wsl.sh'
    Invoke-WebRequest `
        -Uri 'https://raw.githubusercontent.com/andreykaipov/nix/main/modules/windows/configuration.dsc.yaml' `
        -OutFile $configuration
    Invoke-WebRequest `
        -Uri 'https://raw.githubusercontent.com/andreykaipov/nix/main/modules/windows/bootstrap-wsl.sh' `
        -OutFile $wslBootstrap
}

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Program failed with exit code $LASTEXITCODE."
    }
}

if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
    throw 'WinGet is required. Install or update App Installer from the Microsoft Store.'
}
Invoke-Checked winget.exe @('configure', '--file', $configuration)

if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    throw "wsl.exe is unavailable. Install WSL using Microsoft's Windows installation instructions."
}
$ErrorActionPreference = 'Continue'
$distros = @(& wsl.exe --list --quiet 2>&1)
$listExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($listExit -ne 0) {
    Write-Host ($distros -join "`n")
    $answer = Read-Host 'WSL is unavailable or has no distributions. Install WSL and Ubuntu? This may require administrator rights. [y/N]'
    if ($answer -notmatch '^(y|yes)$') {
        throw 'WSL was not installed. Resolve the error and rerun bootstrap.'
    }
    Invoke-Checked wsl.exe @('--install', '-d', $distro, '--no-launch')
    Write-Host 'If Windows requests a restart, restart first. Then launch Ubuntu from the Start menu, create your Linux user, and rerun this script.'
    return
}

$distros = @($distros | ForEach-Object { ($_ -replace "`0", '').Trim() })
if ($distros -notcontains $distro) {
    Invoke-Checked wsl.exe @('--install', '-d', $distro, '--no-launch')
    Write-Host 'Launch Ubuntu from the Start menu and create your Linux user, then exit Ubuntu and rerun this script.'
    Write-Host 'If Windows requests a restart, restart first.'
    return
}

$ErrorActionPreference = 'Continue'
$uid = @(& wsl.exe -d $distro --exec id -u 2>&1)
$uidExit = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($uidExit -ne 0) {
    throw "Could not start Ubuntu. Launch Ubuntu from the Start menu, finish setup, and rerun this script.`n$($uid -join "`n")"
}
if (($uid -join '' -replace "`0", '').Trim() -eq '0') {
    throw 'Ubuntu is using root. Launch Ubuntu from the Start menu, finish creating your Linux user, then rerun this script.'
}

$wslScript = @(& wsl.exe -d $distro --exec wslpath -u $wslBootstrap)
if ($LASTEXITCODE -ne 0 -or $wslScript.Count -ne 1) {
    throw 'Could not translate the WSL bootstrap script path.'
}
Invoke-Checked wsl.exe @('-d', $distro, '--exec', 'sh', $wslScript[0])

$wslHome = @(& wsl.exe -d $distro --exec sh -lc 'printf "%s" "$HOME"')
if ($LASTEXITCODE -ne 0 -or $wslHome.Count -ne 1) {
    throw 'Could not determine the Ubuntu home directory.'
}
$canonicalRepo = @(& wsl.exe -d $distro --exec wslpath -w "$($wslHome[0])/gh/nix")
if ($LASTEXITCODE -ne 0 -or $canonicalRepo.Count -ne 1) {
    throw 'Could not determine the Windows path for the Ubuntu repository.'
}

$terminalSettings = Join-Path $canonicalRepo[0] 'modules\windows\terminal-settings.ps1'
& $terminalSettings -WeztermSource (Join-Path $canonicalRepo[0] 'modules\home\wezterm\wezterm.lua')
Write-Host 'Windows and Ubuntu setup complete.'
