$ErrorActionPreference = 'Stop'
$oldAppData = $env:APPDATA
$oldLocalAppData = $env:LOCALAPPDATA
$oldUserProfile = $env:USERPROFILE
$oldWeztermConfigFile = [Environment]::GetEnvironmentVariable('WEZTERM_CONFIG_FILE', 'User')
$root = Join-Path ([System.IO.Path]::GetTempPath()) ([System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $root | Out-Null
$env:APPDATA = Join-Path $root 'appdata'
$env:LOCALAPPDATA = Join-Path $root 'local'
$env:USERPROFILE = Join-Path $root 'user'

try {
    $vscodePath = Join-Path $env:APPDATA 'Code\User\settings.json'
    $terminalPath = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
    $weztermPath = Join-Path $env:USERPROFILE '.wezterm.lua'
    New-Item -ItemType Directory -Force -Path (Split-Path $vscodePath), (Split-Path $terminalPath), $env:USERPROFILE | Out-Null
    '{"editor.fontSize":14,"terminal.integrated.profiles.windows":{"PowerShell":{"source":"PowerShell"}}}' | Set-Content $vscodePath
    '{"profiles":{"defaults":{"font":{"size":12}},"list":[{"guid":"existing","name":"Existing"}]}}' | Set-Content $terminalPath
    'existing wezterm configuration' | Set-Content $weztermPath

    & "$PSScriptRoot\terminal-settings.ps1"
    $vscode = Get-Content -Raw $vscodePath | ConvertFrom-Json
    $terminal = Get-Content -Raw $terminalPath | ConvertFrom-Json
    if ($vscode.'editor.fontSize' -ne 14 -or $vscode.'terminal.integrated.profiles.windows'.PowerShell.source -ne 'PowerShell') {
        throw 'VS Code settings or profiles were lost.'
    }
    if ($vscode.'terminal.integrated.defaultProfile.windows' -ne 'Ubuntu (WSL) - bootstrap') {
        throw 'VS Code default profile was not set.'
    }
    if ($terminal.profiles.defaults.font.size -ne 12 -or @($terminal.profiles.list).Count -ne 2) {
        throw 'Windows Terminal settings or profiles were lost.'
    }
    if ((Get-Content -Raw $weztermPath).Trim() -ne 'existing wezterm configuration') {
        throw 'Existing WezTerm configuration was changed.'
    }
    & "$PSScriptRoot\terminal-settings.ps1"
    $terminal = Get-Content -Raw $terminalPath | ConvertFrom-Json
    if (@($terminal.profiles.list).Count -ne 2) { throw 'Repeated application duplicated the terminal profile.' }

    $jsonc = @'
{
    // comment
    "url": "https://example.test/a//b",
    "text": "quote \" // not a comment, }",
    /* block comment */
    "items": [1, 2,],
}
'@
    Set-Content $vscodePath $jsonc
    Set-Content $terminalPath $jsonc
    & "$PSScriptRoot\terminal-settings.ps1"
    foreach ($path in @($vscodePath, $terminalPath)) {
        $result = Get-Content -Raw $path | ConvertFrom-Json
        if ($result.url -ne 'https://example.test/a//b' -or $result.text -ne 'quote " // not a comment, }' -or $result.items.Count -ne 2) {
            throw 'JSONC handling changed a setting value.'
        }
    }

    $before = Get-Content -Raw $vscodePath
    Set-Content $terminalPath '{ invalid }'
    try {
        & "$PSScriptRoot\terminal-settings.ps1"
        throw 'Invalid settings were unexpectedly accepted.'
    } catch {
        if ($_.Exception.Message -notmatch 'invalid JSON or JSONC') { throw }
    }
    if ((Get-Content -Raw $vscodePath) -ne $before) { throw 'VS Code settings changed despite invalid terminal settings.' }
    Write-Host 'Terminal settings tests passed.'
} finally {
    $env:APPDATA = $oldAppData
    $env:LOCALAPPDATA = $oldLocalAppData
    $env:USERPROFILE = $oldUserProfile
    [Environment]::SetEnvironmentVariable('WEZTERM_CONFIG_FILE', $oldWeztermConfigFile, 'User')
    Remove-Item -Recurse -Force -LiteralPath $root
}
