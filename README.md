# nix

Nix configuration for my macOS systems and home environment.

## Architecture

The configuration is split into two independent layers:

| Layer | Purpose | Command |
|---|---|---|
| **nix-darwin** | macOS system config (defaults, homebrew, dock) | `nix run .#switch-darwin` |
| **home-manager** | User environment (shell, git, tmux, neovim, packages) | `nix run .#switch-home` |

These are fully independent — changing your shell config doesn't require a
darwin rebuild, and vice versa.

## Bootstrapping a New Machine

### TL;DR

```sh
# 1. Install Nix
curl -fsSL https://install.determinate.systems/nix | sh -s -- install

# 2. Bootstrap (blocking, expects input from you)
nix run --refresh github:andreykaipov/nix#bootstrap -- <host>

# 3. Build and switch everything
cd ~/gh/nix && nix run .#switch

# Subsequent rebuilds (from anywhere)
switch [darwin|home]
```

### Prerequisites

- macOS on Apple Silicon (aarch64-darwin)

### Step-by-step

#### 1. Install Determinate Nix

```sh
curl -fsSL https://install.determinate.systems/nix | sh -s -- install
```

[Determinate Nix](https://docs.determinate.systems/ds-nix/how-to/install/)
comes with flakes enabled by default and manages the Nix daemon itself. Because
of this, `nix.enable = false` is set in the nix-darwin config — nix-darwin
won't try to manage the daemon, settings, or garbage collection.

#### 2. Bootstrap

Sets the hostname, generates a per-host SSH key, and uploads it to GitHub — all
in one command:

```sh
nix run .#bootstrap <host>
```

Give the host a distinguishable name, like `airfryer`, or `toaster`, or `goonermania`.
The hostname determines which host config under [`hosts/`](./hosts) is used. If the host's
config doesn't exist yet, the script creates one automatically.

The bootstrap script will:

1. Set the machine hostname
2. Generate a new host under `hosts`
3. Generate a per-host SSH key at `~/.ssh/<host>.pem`
4. Upload the public key to GitHub (the `gh` CLI will prompt you)
5. Commit these changes back up to `~/gh/nix`

#### 3a. Build and switch nix-darwin

```sh
nix run .#switch-darwin
```

This will prompt for your `sudo` password. On the first run, `darwin-rebuild`
isn't in your PATH yet, so the script bootstraps it via
`nix run nix-darwin -- switch`. After the first run, `darwin-rebuild` is
available directly.

This:

- Configures macOS system defaults (keyboard, Finder, trackpad, security)
- Installs homebrew and all casks/brews (GUI apps go into `/Applications/`)
- Sets up the Dock layout
- Launches Rectangle (and any other apps that need a first run to register
  their login items)

> **Note:** GUI apps are installed via homebrew casks, not nix packages.
> Home-manager app linking into `/Applications/` is disabled.

#### 3b. Build and switch home-manager

```sh
nix run .#switch-home
```

On the first run, `home-manager` isn't in your PATH yet, so the script
bootstraps it via `nix run home-manager`. After the first run,
`home-manager switch --flake .#<hostname>` is available directly.

This
sets up:

- zsh with powerlevel10k
- git config
- SSH config and keys
- tmux
- neovim (with auto-installed plugins via MiniDeps)
- direnv + nix-direnv
- User packages (dev tools, LSPs, etc.)
- User scripts in `~/bin`
- WezTerm terminal config

Or run both steps at once:

```sh
nix run .#switch
```

## Secret Environment Variables

You can store secret environment variables that get sourced by zsh on
shell startup. Create a file named `zshenv.<name>` under
`modules/home/shell/config/` — for example:

```sh
# modules/home/shell/config/zshenv.work
export CORP_API_TOKEN=sk-abc123
export WORK_NPM_TOKEN=npm_xyz789
```

These plaintext files are gitignored. They live only on the machine where
you create them. On shell startup, zsh sources all `zshenv*` files from
the config directory.

## Adding a New Host

The bootstrap script will create a host config for you automatically,
but if you want to do it yourself, you can.
 
1. Create a directory under `hosts/` matching the machine's hostname:

```sh
mkdir -p hosts/my-machine
```

2. Using an existing host as inspiration, add a `default.nix` with at
   least the `system` and `username`.

3. Set the machine's hostname to match, then run `nix run .#switch`.

## Directory Structure

```
.
├── flake.nix          # Flake entrypoint
├── lib/               # Helper functions (mkConfig, mkApp, discoverModules)
├── hosts/             # Per-host config (system, username, publicKey, extraModules)
├── modules/
│   ├── darwin/        # Core nix-darwin modules (system defaults, homebrew, dock, etc.)
│   ├── home/          # Core home-manager modules (shell, git, ssh, tmux, nvim, etc.)
│   └── extra/         # Opt-in modules, picked per-host via extraModules
│       └── dev/       # Development tools (go, lua, nix, terraform, cloud, docker, etc.)
└── apps/
    └── aarch64-darwin/ # App scripts (switch, switch-darwin, switch-home, bootstrap, etc.)
```

Core modules under `modules/home/` and `modules/darwin/` are auto-discovered
and applied to every host. Extra modules under `modules/extra/` are opt-in —
each host chooses what it needs via `extraModules`.

To add a new extra module, create a directory under `modules/extra/` with a
`home.nix` and/or `darwin.nix`. It will be auto-discovered as `lib.extras.<name>`.
Nested directories are supported (e.g., `modules/extra/dev/go/home.nix` becomes
`lib.extras.dev.go`). Parent directories aggregate their children, so
`lib.extras.dev` includes all dev sub-modules at once.

## Day-to-Day Usage

### Colorscheme

By default neovim uses mini.hues' `randomhue` — a random palette that stays
consistent across all sessions until the next `nix run .#switch-home` (the seed
is written at switch time). To re-roll the colorscheme without switching:

```sh
colorscheme        # from the shell — writes a new seed + updates tmux/wezterm
```

Or press `<leader>cc` inside neovim to re-roll interactively (reloads the colorscheme if not using randomhue).

To pin a specific colorscheme instead of randomhue, set `theme.colorscheme.name`
in your host config (`hosts/<name>/default.nix`) and run `nix run .#switch-home`.
Run `colorschemes` to list all available names.

Colorscheme options under `theme.colorscheme`:

| Option         | Default      | Description                                          |
| -------------- | ------------ | ---------------------------------------------------- |
| `name`         | `randomhue`  | Colorscheme name (or `randomhue` for random palette) |
| `lighterShade` | `30`         | Percent to lighten bg for inactive panes/splits       |
| `blackBg`      | `false`      | Force black background on Normal/SignColumn/LineNr    |

These are written to `~/.config/nvim/theme.lua` on nix switch and can be
edited live without rebuilding.

`theme.lua` is nvim-focused: it controls nvim colorscheme inputs and tmux
background mode used by nvim's OSC11 sync. tmux is the source of truth for
that mode (`@host_status_bg`) in `~/.config/tmux/styles/host.conf`.

Tmux theme options under `theme.tmux`:

| Option   | Values              | Description                          |
| -------- | ------------------- | ------------------------------------ |
| `pane`   | `subtle` / `chunky` | Pane border style                    |
| `border` | `all` / `none`      | Border visibility                    |
| `bg`     | `inactive` / `active` | Terminal bg source (dimmed or Normal) |

These are written to `~/.config/tmux/styles/host.conf` on nix switch and can
be edited live without rebuilding. Changes take effect on tmux config reload
(`prefix r`). See [color sync order](#color-sync-order) for how they flow
through the stack.

#### Color sync order

nvim is the color source — it generates the colorscheme (e.g. randomhue) and
propagates colors to tmux and wezterm. The full chain involves all four layers
(nix, nvim, tmux, wezterm) interacting at different times:

**On nix switch:**
1. Activation script writes `~/.config/nvim/theme.lua` (colorscheme inputs)
2. Activation script writes `~/.config/tmux/styles/host.conf` (pane style, border style, status bg)
3. nvim runs headless (`nvim --headless +qa`) which triggers the colorscheme sync plugin — this writes `~/.config/tmux/styles/nvim-colors.conf` with the generated color values

**On tmux startup (or config reload):**
1. `core.conf` sources `styles/host.conf` — sets `@host_pane_style`, `@host_pane_border_style`, `@host_status_bg`
2. `core.conf` sources `styles/main.conf` — reads `styles/nvim-colors.conf` to set `@nvim_color_*` options, then applies all tmux styles using those values

**On nvim startup (or colorscheme change):**
1. `tmux-colorscheme-sync` plugin repaints pane bg in `setup()` (prevents black flash)
2. Plugin reads nvim highlight groups → sets `@nvim_color_*` tmux options → writes `styles/nvim-colors.conf` → re-sources `styles/main.conf` (if colors changed)
3. `sync_terminal_bg` sends OSC 11 to set wezterm's terminal background color

**On wezterm startup:**
1. Reads `~/.config/tmux/styles/nvim-colors.conf` to set initial background color (before nvim starts)

**On transparency toggle (Cmd+U):**
1. Wezterm sets `@transparent` tmux option and re-sources `styles/main.conf`
2. `styles/main.conf` applies transparent or opaque styles based on `@transparent`
3. nvim transparency is toggled independently via `<leader>u`

### Rebuild after config changes

```sh
# System changes (macOS defaults, homebrew, dock, etc.)
nix run .#switch-darwin

# Home environment changes (shell, packages, dotfiles, etc.)
nix run .#switch-home

# Both at once
nix run .#switch
```

### Adding a Homebrew cask

In any darwin module, but most likely would go in `modules/darwin/homebrew/default.nix`:

```nix
homebrew.casks = [
  "docker-desktop"
  "wezterm"
  "my-new-app"  # add here
];
```

Then `nix run .#switch-darwin`.

### Adding a user package

In any home module, but most likely would go in `modules/home/packages/default.nix`:

```nix
home.packages = with pkgs; [
  ripgrep
  my-new-tool  # add here
];
```

Then `nix run .#switch-home`.

### Symlinking dotfiles for live editing

Home-manager modules can symlink their `~/.config/<name>` directory back into
the repo so edits take effect immediately without rebuilding:

```nix
{ host, ... }:
{
  xdg.configFile."nvim" = host.symlinkTo ./.;
}
```

This creates `~/.config/nvim → ~/gh/nix/modules/home/nvim`. The directory name
is derived from the path you pass in (`./.` resolves to the current module's
directory). See `hosts/extend.nix` for implementation details.

### Flake management

The `flake.lock` pins every input to a specific revision. Inputs share
`nixpkgs` via `follows` so there's only one copy in the closure — but the
pinned revision can go stale. Update regularly:

```sh
# Update everything (nixpkgs, home-manager, neovim-nightly, etc.)
nix flake update

# Update just nixpkgs (e.g. to pick up a new package version)
nix flake update nixpkgs

# Update a single input
nix flake update home-manager
```

After updating, rebuild with `nix run .#switch` to activate the new versions.
Commit the updated `flake.lock` so other machines get the same pins.

> **Tip:** If a build fails after updating nixpkgs, check whether a transitive
> dependency (like `llm-agents`) needs a package that only exists in a newer
> nixpkgs. Updating nixpkgs to the latest unstable usually fixes it.

### Garbage collection

```sh
nix run .#clean   # removes generations older than 30 days
```

### Rolling back nix-darwin

```sh
nix run .#rollback   # lists generations, prompts for which to restore
```

## Windows and WSL

On Windows, review the scripts under [`modules/windows`](modules/windows),
then run the bootstrap directly from PowerShell. It downloads the companion
files temporarily and creates the only persistent repository checkout inside
Ubuntu/WSL:

```powershell
$bootstrap = Join-Path $env:TEMP 'nix-bootstrap.ps1'
Invoke-WebRequest `
  -Uri 'https://raw.githubusercontent.com/andreykaipov/nix/main/modules/windows/bootstrap.ps1' `
  -OutFile $bootstrap
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $bootstrap
```

To simulate a fresh-machine download even while running from this repository,
add `-Standalone`:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $bootstrap -Standalone
```

This bootstrap is really a personal setup script for this repository and my
machine assumptions, not a general Windows installer or security-reviewed
distribution. Downloading and running it from elevated PowerShell is less safe
than reviewing and running a checked-out copy: it can enable Windows features,
install applications, and modify user configuration. Anyone else should review
it and adapt it before use; do not treat it as a trusted ready-made bootstrap.

The script applies the WinGet package list in
[`configuration.dsc.yaml`](modules/windows/configuration.dsc.yaml), sets up
Ubuntu in WSL, installs Nix, and applies Home Manager. It prompts before
creating a host config for the WSL hostname, using the Ubuntu username.
Creating the Linux user, granting elevation or sudo, and accepting installer
prompts remain interactive. If WSL needs a Windows restart, restart manually
and rerun the script; it checks what is already installed. Ubuntu must use
systemd and an x86_64 architecture. If systemd is disabled, enable it in
`/etc/wsl.conf`, restart WSL, and rerun the script.

The Windows bootstrap merges its VS Code and Windows Terminal profiles into
existing settings, backs up changed settings as `settings.json.before-nix`, and
sets the bootstrapped Ubuntu profile as default. Comments and trailing commas
are removed when a settings file is rewritten. It sets
`WEZTERM_CONFIG_FILE` to the shared
[`wezterm.lua`](modules/home/wezterm/wezterm.lua), so Windows WezTerm uses the
same visual and key configuration as Linux/macOS with platform-specific startup
and font handling. Existing local WezTerm config files are not copied or
modified. All three profiles attach to the same `local` tmux session.

WinGet configuration installs the listed apps but does not uninstall apps
removed from the file. The Ubuntu checkout is created at `~/gh/nix` if absent;
an existing checkout is never replaced or updated automatically. Review and
commit any newly created host config.
