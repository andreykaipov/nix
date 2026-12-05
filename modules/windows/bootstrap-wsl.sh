#!/bin/sh
set -eu

if [ "$(id -u)" -eq 0 ]; then
  echo "Ubuntu is running as root. Complete Ubuntu's first-run user setup and rerun bootstrap." >&2
  exit 1
fi

user="$(id -un)"
host="$(hostname)"
if [ "$(uname -m)" != x86_64 ]; then
  echo "This repository currently provides WSL apps only for x86_64." >&2
  exit 1
fi
case "$user" in *[!a-zA-Z0-9_-]*|'') echo "Unsupported Ubuntu username: $user" >&2; exit 1;; esac
case "$host" in *[!a-zA-Z0-9_-]*|'') echo "Unsupported hostname: $host" >&2; exit 1;; esac
if [ "$HOME" != "/home/$user" ]; then
  echo "Home Manager expects /home/$user; found $HOME." >&2
  exit 1
fi

if ! command -v git >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
  echo "Installing git and curl in Ubuntu (sudo may prompt for your password)..."
  sudo apt-get update
  sudo apt-get install -y git curl
fi

repo="$HOME/gh/nix"
if [ ! -e "$repo" ]; then
  mkdir -p "$HOME/gh"
  GIT_CONFIG_GLOBAL=/dev/null git clone https://github.com/andreykaipov/nix.git "$repo"
elif ! [ -e "$repo/.git" ]; then
  echo "$repo exists but is not a Git repository; refusing to overwrite it." >&2
  exit 1
fi
cd "$repo"

if [ -r /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi
if ! command -v nix >/dev/null 2>&1; then
  if [ "$(ps -p 1 -o comm= | tr -d ' ')" != systemd ]; then
    echo "Ubuntu must be running systemd before installing Nix. Enable systemd in /etc/wsl.conf, restart WSL, and rerun bootstrap." >&2
    exit 1
  fi
  installer="$(mktemp)"
  trap 'rm -f "$installer"' EXIT HUP INT TERM
  curl -fsSL https://install.determinate.systems/nix -o "$installer"
  sh "$installer" install
  rm -f "$installer"
  trap - EXIT HUP INT TERM
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

host_file="hosts/$host/default.nix"
if [ ! -f "$host_file" ]; then
  printf "Create %s for Ubuntu user %s? [y/N] " "$host_file" "$user"
  read -r answer
  case "$answer" in
    y|Y|yes|YES) ;;
    *) echo "Create the host configuration and rerun bootstrap."; exit 1 ;;
  esac
  mkdir -p "hosts/$host"
  cat > "$host_file" <<EOF
{ lib, ... }:
{
  system = "x86_64-linux";
  username = "$user";
}
EOF
  # Git flakes do not include untracked files.
  git add -N "$host_file"
  echo "Created $host_file. Review and commit it when ready."
fi

echo "Applying Home Manager for $host..."
exec nix --extra-experimental-features 'nix-command flakes' run .#switch-home
