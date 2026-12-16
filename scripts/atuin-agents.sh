#!/bin/sh
# Connect each installed coding agent to atuin. The hooks record the agent's
# shell commands with its name, and the MCP server lets the agent search
# history. Both installs are safe to repeat. This runs on every
# `mise bootstrap` (a post-tools hook in mise.toml), which picks up an agent
# installed later. Test the commands, not the agents' config folders: a folder
# can outlive its agent. OpenCode is skipped because its config and atuin
# plugin are linked from dotfiles; `atuin setup` would overwrite those symlinks
# with hardcoded paths and an incompatible MCP shape. The private overlay can
# add agents in `private/agent-config/atuin-agents`, as more `agent:command`
# pairs separated by spaces or newlines.

command -v atuin >/dev/null 2>&1 || exit 0

root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
extra=$(cat "$root/private/agent-config/atuin-agents" 2>/dev/null)
hook_installer="$root/private/agent-config/hooks/install-hooks.py"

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
