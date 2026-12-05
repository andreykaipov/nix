#!/bin/sh
set -eu

script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
host="$(hostname)"
if [ ! -e "$HOME/gh/nix/.git" ] || [ ! -f "$HOME/gh/nix/hosts/$host/default.nix" ]; then
  echo "Skipping: test requires an existing checkout and host config."
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -f "$tmp/nix" "$tmp/hostname" "$tmp/call"; rmdir "$tmp"' EXIT HUP INT TERM
cat > "$tmp/nix" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" > "$MOCK_OUTPUT"
EOF
chmod +x "$tmp/nix"
export MOCK_OUTPUT="$tmp/call"
export __ETC_PROFILE_NIX_SOURCED=1
PATH="$tmp:$PATH" sh "$script_dir/bootstrap-wsl.sh"
if [ "$(cat "$tmp/call")" != "--extra-experimental-features nix-command flakes run .#switch-home" ]; then
  echo "Unexpected Home Manager invocation." >&2
  exit 1
fi
echo "WSL existing-host test passed."

test_host="nix-bootstrap-test-$$"
if [ -e "$HOME/gh/nix/hosts/$test_host" ]; then
  echo "Refusing to test with an existing host: $test_host" >&2
  exit 1
fi
printf '#!/bin/sh\nprintf "%%s\\n" "$TEST_HOST"\n' > "$tmp/hostname"
chmod +x "$tmp/hostname"
export TEST_HOST="$test_host"
if printf 'n\n' | PATH="$tmp:$PATH" sh "$script_dir/bootstrap-wsl.sh"; then
  echo "Bootstrap unexpectedly accepted a declined host creation." >&2
  exit 1
fi
if [ -e "$HOME/gh/nix/hosts/$test_host" ]; then
  echo "Bootstrap created a host despite declining." >&2
  exit 1
fi
echo "WSL declined-host test passed."
