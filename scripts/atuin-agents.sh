#!/bin/sh
# Connect each installed coding agent to atuin. The hooks record the agent's
# shell commands with its name, and the MCP server lets the agent search
# history. Both installs are safe to repeat. `mise bootstrap` runs this script
# as a post-tools hook in `mise.toml` so an agent installed later gets wired
# automatically. Test commands on PATH rather than config folders because a
# folder can outlive its agent. Skip OpenCode because dotfiles links its config
# and atuin plugin. The private overlay can add `agent:command` pairs separated
# by spaces or newlines in `private/agent-config/atuin-agents`.
#
# Point `~/.local/bin/atuin` at mise's `installs/atuin/latest` binary and put
# `~/.local/bin` ahead of PATH before `atuin setup`. Each hook call then runs
# the binary directly instead of paying mise shim startup on every shell tool
# call, and `latest` moves automatically when mise upgrades atuin.

mise_bin=$(command -v mise 2>/dev/null || printf '%s\n' "$HOME/.local/bin/mise")
atuin_bin=""
if [ -x "$mise_bin" ]; then
  atuin_bin=$("$mise_bin" which atuin 2>/dev/null || true)
fi
case $atuin_bin in
  */installs/atuin/*)
    prefix=${atuin_bin%%/installs/atuin/*}
    rest=${atuin_bin#*/installs/atuin/}
    subpath=${rest#*/}
    latest_bin="$prefix/installs/atuin/latest/$subpath"
    if [ -x "$latest_bin" ]; then
      atuin_bin=$latest_bin
    fi
    ;;
esac
if [ -n "$atuin_bin" ] && [ -x "$atuin_bin" ]; then
  mkdir -p "$HOME/.local/bin"
  if [ ! -e "$HOME/.local/bin/atuin" ] || [ -L "$HOME/.local/bin/atuin" ]; then
    ln -sfn "$atuin_bin" "$HOME/.local/bin/atuin"
  fi
  PATH="$HOME/.local/bin:$PATH"
  export PATH
fi

command -v atuin >/dev/null 2>&1 || exit 0

root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
extra=$(cat "$root/private/agent-config/atuin-agents" 2>/dev/null)
hook_installer="$root/private/agent-config/hooks/install-hooks.py"

# shellcheck disable=SC2086
for pair in claude-code:claude codex:codex antigravity:agy $extra; do
  case $pair in *:*) ;; *) continue ;; esac
  agent=${pair%%:*}
  command -v "${pair#*:}" >/dev/null 2>&1 || continue
  if ! atuin setup --only --agent-history --mcp --agents "$agent" >/dev/null 2>&1; then
    echo "atuin: setup $agent failed" >&2
  elif [ "$agent" = codex ] && [ -x "$hook_installer" ]; then
    "$hook_installer" --name-codex-atuin-only >/dev/null ||
      echo "atuin: could not label Codex hooks" >&2
  fi
done
exit 0
