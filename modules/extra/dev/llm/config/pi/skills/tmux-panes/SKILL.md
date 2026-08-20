---
name: tmux-panes
description: Drive commands into a specific tmux pane owned by the user and read output back, for scenarios where an interactive shell (gh shell, kubectl exec, ssh session, REPL) needs to be scripted from the agent side. Use when the user has an open interactive session with authenticated state (vault, FIDO, kubelogin, jump host, etc.) that can't be reproduced in a subprocess.
---

# tmux-panes

Same-user tmux sockets are shareable. If the user has an open tmux session with a live authenticated shell inside it, drive that shell via `send-keys` and read output back via `capture-pane`. No SSH, no reverse tunnels, no PTY faking.

## When to use this vs. `bash`

- **`bash`** — first choice. Runs in the agent's own subprocess. Use unless the task needs state you can't reproduce (interactive auth, sticky kubeconfig, running REPL, etc.).
- **tmux pane driving** — when the user has already paid the interactive-auth cost (vault-login + FIDO tap, kubelogin config, gh shell into a k8s cluster, SSH into a jump host, running python REPL with expensive imports). Reuse it instead of re-doing it.

## Target syntax

`send-keys` and `capture-pane` accept `-t <target>`. Targets, from least to most stable:

| Target | Stability | Example |
|---|---|---|
| `session:window.pane` | Breaks on rename | `-t popup:0.1` |
| `%pane_id` | Stable across renames, splits, session moves | `-t %24` |

Prefer `%pane_id`. Get it via:

```bash
tmux list-panes -a -F '#{session_name}:#{window_index}.#{pane_index}  %#{pane_id}  #{pane_current_command}  #{?pane_active,ACTIVE,}'
```

## Basic pattern

```bash
tmux send-keys -t %24 "kubectl get ds -A" Enter
sleep 3
tmux capture-pane -t %24 -p -S -30       # last 30 lines
```

`-p` prints to stdout. `-S -N` scrolls back N lines (negative). `-S -` for full scrollback.

## Waiting for a command to finish (poll for sentinel)

Don't `sleep` a fixed amount and hope. Append `&& echo DONE-TOKEN` to the command, then poll for it:

```bash
tmux send-keys -t %24 'long_cmd && echo XYZ-DONE' Enter
for i in $(seq 1 20); do
  sleep 5
  tmux capture-pane -t %24 -p -S -3 | grep -qE '^XYZ-DONE' && break
done
tmux capture-pane -t %24 -p -S -60
```

**Two gotchas** learned the hard way:

1. **The sent command echoes into the pane before it runs**, so `grep DONE` matches the echo instantly. Anchor with `^` (start-of-line) or use a rare enough sentinel that the echo won't false-trigger a substring match. `grep -qE '^XYZ-DONE'` is safest.
2. **Fixed-sleep loops with tmux polling can be aborted** by outer command-timeout wrappers if total time exceeds budget. Prefer one long `sleep N && capture-pane` over 10 short poll iterations.

## Do NOT step on active state

If a pane is mid-prompt (password entry, FIDO, `read`-blocked script), **any** `send-keys` will land inside that prompt, not as a fresh command. Consequences seen in practice:

- Sending `. vault-login && kubelogin config` while the pane is already at `Password:` types the whole command as the password, then Ctrl-C nukes the running vault-login, invalidating the token the user just tapped FIDO for.
- Sending `Enter` alone can accept a partial confirmation prompt with defaults you don't want.

**Before** driving a pane, always `capture-pane -p -S -5` first. If the last line isn't a shell prompt (ends in `$`, `❯`, `#`, `>`), stop and ask the user. Cost of asking: 15 seconds. Cost of trashing a FIDO-authenticated session: many minutes and user annoyance.

## Sending multi-line / complex commands

Two safe patterns:

```bash
# Single line with && chain
tmux send-keys -t %24 'cd /tmp && ls -la | head' Enter

# Heredoc-style: send-keys is literal, feed one line at a time
tmux send-keys -t %24 'cat > /tmp/foo.sh <<EOF' Enter
tmux send-keys -t %24 'echo hello' Enter
tmux send-keys -t %24 'EOF' Enter
tmux send-keys -t %24 'bash /tmp/foo.sh' Enter
```

Special keys: `Enter`, `Space`, `Tab`, `C-c`, `C-d`, `Escape`, `Up`, `Down`.

## Reading output cleanly

`capture-pane -p` includes the sent command's echo. To get just the output between two markers:

```bash
tmux send-keys -t %24 'echo ===BEGIN===; my_cmd; echo ===END===' Enter
sleep <N>
tmux capture-pane -t %24 -p -S - | awk '/===BEGIN===/{f=1;next} /===END===/{f=0} f'
```

## User conventions

- Main tmux session is always named `local`. Agent panes usually run there. Other sessions (e.g. `popup`) are ad-hoc for specific tasks.
- Ordinals like "the third pane" refer to the pane index shown by `prefix + q` (`display-panes`), typically in the same window the agent is running in. If the user has multiple windows and it's ambiguous, they'll specify (e.g. "third pane in window 2"). When unsure, `list-panes` + confirm.

## Discovery workflow

When user says "interact with the third pane" or similar:

1. `tmux list-panes -a` with the format string above.
2. `capture-pane -p -S -5` on each candidate to figure out which pane is which (agent pane vs. user's shell vs. other agents).
3. Confirm target with user if ambiguous — never guess when destructive commands are queued.

## Cleanup

The tmux pane is the user's. Don't kill panes, close sessions, or send `exit` unless explicitly asked. When done, leave the pane in a clean prompt state (no half-typed commands, no orphaned background jobs the user didn't ask for).
