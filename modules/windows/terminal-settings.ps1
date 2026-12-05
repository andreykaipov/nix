param(
    [string]$WeztermSource
)
$ErrorActionPreference = 'Stop'

function Get-Settings([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{}
    }
    try {
        $text = Get-Content -Raw -LiteralPath $Path
        $text = [regex]::Replace($text, '(?<string>"(?:\\.|[^"\\])*")|(?<comment>//[^\r\n]*|/\*[\s\S]*?\*/)', {
            param($match)
            if ($match.Groups['string'].Success) { return $match.Value }
            return ' '
        })
        $text = [regex]::Replace($text, '(?<string>"(?:\\.|[^"\\])*")|(?<trailing>,(?=\s*[}\]]))', {
            param($match)
            if ($match.Groups['string'].Success) { return $match.Value }
            return ''
        })
        $data = $text | ConvertFrom-Json
    } catch {
        throw "Cannot update ${Path}: invalid JSON or JSONC. $_"
    }
    if ($null -eq $data -or $data -is [array] -or $data -isnot [pscustomobject]) {
        throw "Cannot update ${Path}: expected a JSON object."
    }
    return $data
}

function Set-Property($Object, [string]$Name, $Value) {
    $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

function Save-Settings([string]$Path, $Settings) {
    $parent = Split-Path -Parent $Path
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $json = ConvertTo-Json -InputObject $Settings -Depth 100
    if ((Test-Path -LiteralPath $Path) -and (Get-Content -Raw -LiteralPath $Path).Trim() -eq $json.Trim()) {
        return
    }
    if (Test-Path -LiteralPath $Path) {
        $backup = "$Path.before-nix"
        if (-not (Test-Path -LiteralPath $backup)) {
            Copy-Item -LiteralPath $Path -Destination $backup
        }
    }
    Set-Content -LiteralPath $Path -Value $json -Encoding UTF8
    Write-Host "Updated $Path"
}

$command = 'BOOTSTRAP=1 exec "$HOME/.config/wezterm/bootstrap.sh"'
$vscodePath = Join-Path $env:APPDATA 'Code\User\settings.json'
$terminalPath = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
$vscode = Get-Settings $vscodePath
$terminal = Get-Settings $terminalPath
$profilesKey = 'terminal.integrated.profiles.windows'
$profiles = $vscode.$profilesKey
if ($null -eq $profiles) { $profiles = [pscustomobject]@{} }
if ($profiles -isnot [pscustomobject]) { throw "Invalid VS Code terminal profiles in $vscodePath." }
Set-Property $profiles 'Ubuntu (WSL) - bootstrap' ([pscustomobject]@{
    path = '${env:windir}\System32\wsl.exe'
    args = @('-d', 'Ubuntu', 'sh', '-c', $command)
})
Set-Property $profiles 'Ubuntu (WSL)' ([pscustomobject]@{
    path = '${env:windir}\System32\wsl.exe'
    args = @('-d', 'Ubuntu')
})
Set-Property $vscode $profilesKey $profiles
Set-Property $vscode 'terminal.integrated.defaultProfile.windows' 'Ubuntu (WSL) - bootstrap'

$terminalProfiles = $terminal.profiles
if ($null -eq $terminalProfiles) { $terminalProfiles = [pscustomobject]@{} }
if ($terminalProfiles -isnot [pscustomobject]) { throw "Invalid Windows Terminal profiles in $terminalPath." }
$guid = '{c92b8c17-eeca-4c46-9e25-b77d455cd9ef}'
$list = @($terminalProfiles.list | Where-Object { $_.guid -ne $guid })
$list += [pscustomobject]@{
    guid = $guid
    name = 'Ubuntu (bootstrap)'
    commandline = 'wsl.exe -d Ubuntu -- sh -c "BOOTSTRAP=1 exec \"$HOME/.config/wezterm/bootstrap.sh\""'
}
Set-Property $terminalProfiles 'list' $list
Set-Property $terminal 'profiles' $terminalProfiles
Set-Property $terminal 'defaultProfile' $guid
Save-Settings $vscodePath $vscode
Save-Settings $terminalPath $terminal

if ([string]::IsNullOrWhiteSpace($WeztermSource)) {
    $WeztermSource = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\home\wezterm\wezterm.lua'))
}
[Environment]::SetEnvironmentVariable(
    'WEZTERM_CONFIG_FILE',
    $weztermSource,
    'User'
)
$env:WEZTERM_CONFIG_FILE = $weztermSource
