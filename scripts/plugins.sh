#!/bin/sh
# Install the shell and tmux plugin managers and sync their plugin lists,
# register the Nu plugins, link each installed agent's instructions, then
# install agent skills, agent plugins, and MCP servers for the installed coding
# agents. Pass `--update` (used by `scripts/update.sh`) to also upgrade
# installed agent plugins across Claude Code profiles, Codex, Antigravity, and
# Hermes. `mise bootstrap` runs this script without `--update` after the tools
# step. Every step is safe to repeat, skips missing tools, and warns on failure.

root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
warn() { echo "plugins: $*" >&2; }
update_plugins=0
if [ "${1:-}" = "--update" ]; then
    update_plugins=1
fi

# fish_plugins lists Fisher itself, so `fisher update` installs or updates it.
# Fisher reads plugin names from stdin when stdin is not a terminal, so stdin
# is /dev/null to make it use fish_plugins. Fisher reinstalls every plugin on
# each run, so its file list says nothing about what changed and is dropped.
if command -v fish >/dev/null 2>&1; then
    fish -c 'type -q fisher; or curl -fsSL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source; and fisher update' </dev/null >/dev/null ||
        warn "fisher update failed"
fi

if command -v tmux >/dev/null 2>&1; then
    tpm="$HOME/.tmux/plugins/tpm"
    [ -d "$tpm" ] || git clone --quiet https://github.com/tmux-plugins/tpm "$tpm" ||
        warn "TPM clone failed"
    [ -x "$tpm/bin/install_plugins" ] && { "$tpm/bin/install_plugins" >/dev/null ||
        warn "tmux plugin install failed"; }
fi

# parquet needs a cargo install that matches the Nu version; see docs/reference.md.
if command -v nu >/dev/null 2>&1; then
    nu "$root/scripts/nu-plugins.nu" || warn "Nu plugin registration incomplete"
fi

# Link the instructions of each installed coding agent and unlink the rest.
if command -v nu >/dev/null 2>&1; then
    nu "$root/scripts/agents.nu" || warn "agent link step incomplete"
fi

# A bootstrap that installs node does not put npx on this hook's PATH, so
# fall back to `mise exec node` when npx is not yet on PATH.
mise=$(command -v mise || echo "$HOME/.local/bin/mise")
has_any_agent=0
for cmd in claude codex agy opencode hermes pi; do
    if command -v "$cmd" >/dev/null 2>&1; then
        has_any_agent=1
        break
    fi
done

if [ "$has_any_agent" -eq 0 ]; then
    : # no agent CLI on PATH
elif ! command -v nu >/dev/null 2>&1; then
    warn "nu not found; agent skills and plugins not installed"
else
    if command -v claude >/dev/null 2>&1 || command -v codex >/dev/null 2>&1 || command -v terminal-browser >/dev/null 2>&1; then
        if command -v npx >/dev/null 2>&1; then
            nu "$root/scripts/skills.nu" </dev/null || warn "agent skill install incomplete"
        elif [ -x "$mise" ]; then
            "$mise" exec node -- nu "$root/scripts/skills.nu" </dev/null ||
                warn "agent skill install incomplete"
        elif command -v terminal-browser >/dev/null 2>&1; then
            nu "$root/scripts/skills.nu" </dev/null || warn "agent skill install incomplete"
        else
            warn "npx not found; agent skills not installed"
        fi
    fi
    nu "$root/scripts/agent-plugins.nu" </dev/null || warn "agent plugin install incomplete"
    if [ "$update_plugins" -eq 1 ]; then
        nu "$root/scripts/agent-plugins.nu" update </dev/null || warn "agent plugin update incomplete"
    fi
    nu "$root/scripts/agent-mcp.nu" </dev/null || warn "agent MCP server step incomplete"
fi
exit 0
