$ErrorActionPreference = 'Stop'
$global:testStage = ''
$global:testCalls = @()
$oldAppData = $env:APPDATA
$oldLocalAppData = $env:LOCALAPPDATA
$oldUserProfile = $env:USERPROFILE
$root = Join-Path ([System.IO.Path]::GetTempPath()) ([System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $root | Out-Null
$env:APPDATA = Join-Path $root 'appdata'
$env:LOCALAPPDATA = Join-Path $root 'local'
$env:USERPROFILE = Join-Path $root 'user'
New-Item -ItemType Directory -Path $env:USERPROFILE | Out-Null

function global:winget.exe {
    $global:testCalls += 'winget'
    $global:LASTEXITCODE = 0
}

function global:Invoke-WebRequest {
    param([string]$Uri, [string]$OutFile)
    $global:testCalls += 'download'
    Set-Content -LiteralPath $OutFile -Value "mock $Uri"
}

function global:wsl.exe {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq '--list') {
        if ($global:testStage -eq 'no-wsl') {
            $global:LASTEXITCODE = 1
        } elseif ($global:testStage -eq 'no-ubuntu') {
            'Debian'
        } else {
            'Ubuntu'
        }
    } elseif ($args[0] -eq '--install') {
        $global:testCalls += 'install'
    } elseif ($args[3] -eq 'id') {
        if ($global:testStage -eq 'root') { '0' } else { '1000' }
    } elseif ($args[3] -eq 'wslpath') {
        if ($args[4] -eq '-w') {
            '\\wsl.localhost\Ubuntu\home\andrey\gh\nix'
        } else {
            '/mock/bootstrap-wsl.sh'
        }
    } elseif ($args[3] -eq 'sh') {
        if ($args[4] -eq '-lc') {
            '/home/andrey'
        } else {
            $global:testCalls += 'wsl-bootstrap'
        }
    } else {
        throw "Unexpected wsl arguments: $args"
    }
}

function global:Read-Host { 'y' }

try {
    foreach ($stage in @('no-wsl', 'no-ubuntu')) {
        $global:testStage = $stage
        $global:testCalls = @()
        & "$PSScriptRoot\bootstrap.ps1"
        if ($global:testCalls -notcontains 'install' -or $global:testCalls -contains 'wsl-bootstrap') {
            throw "Incorrect install-stage behavior for $stage."
        }
    }
    $global:testStage = 'root'
    try {
        & "$PSScriptRoot\bootstrap.ps1"
        throw 'Root user was unexpectedly accepted.'
    } catch {
        if ($_.Exception.Message -notmatch 'using root') { throw }
    }
    $global:testStage = 'ready'
    $global:testCalls = @()
    & "$PSScriptRoot\bootstrap.ps1"
    if ($global:testCalls -notcontains 'wsl-bootstrap') { throw 'WSL bootstrap was not invoked.' }
    $global:testCalls = @()
    & "$PSScriptRoot\bootstrap.ps1" -Standalone
    if ($global:testCalls -notcontains 'download') { throw 'Standalone mode did not download bootstrap files.' }
    if ($global:testCalls -notcontains 'wsl-bootstrap') { throw 'Standalone mode did not invoke WSL bootstrap.' }
    Write-Host 'Bootstrap stage tests passed.'
} finally {
    $env:APPDATA = $oldAppData
    $env:LOCALAPPDATA = $oldLocalAppData
    $env:USERPROFILE = $oldUserProfile
    Remove-Item function:\winget.exe, function:\wsl.exe, function:\Read-Host -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force -LiteralPath $root
}
