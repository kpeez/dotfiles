# .dotfiles

My config for macOS and Linux: Nushell, Fish, Neovim, Rex, Ghostty, tmux, and the
settings for Claude Code, OpenCode, and the other coding agents a host has. [mise](https://mise.jdx.dev)
installs all of it and links it into place. There is no Brewfile, symlink
manager, or install script. Global CLI tools live under `~/.config/mise/`
(`config.toml` or `conf.d/*.toml`). Provisioning lives in `mise*.toml`, and
agent manifests live in `agent-config/`.

## Install

```sh
curl https://mise.run | sh
git clone https://github.com/kpeez/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
~/.local/bin/mise trust --all
~/.local/bin/mise bootstrap --dry-run
~/.local/bin/mise bootstrap
```

- Run it in a real terminal. It asks for your password to change the login
  shell and, on macOS, to create `/opt/homebrew`. A new Mac needs nothing
  else first; on Linux, install Git and curl from the package manager. The
  bootstrap installs Fish and Nu.
- On a server whose umask is not `022`, run `umask 022` first, or new folders
  such as `~/.local` become group-writable.
- Then set your Git identity in `~/.config/git/config.local`, and sign in by
  hand: `gh auth login` and `atuin login`.

  ```sh
  git config --file ~/.config/git/config.local user.name "Your Name"
  git config --file ~/.config/git/config.local user.email "you@example.com"
  ```

## How it works

Every file under `home/` is a link at the same path under `~`. Editing
`~/.config/nvim/init.lua` edits this repo, and `git diff` shows the change.
To track a new file, move it into `home/` and run `mise dot apply`.
`macos/` and `linux/` work the same way for one OS, and mise loads
`mise.macos.toml` or `mise.linux.toml` to match the host. Per-host setup that
must stay private lives in a separate repo, the
[private overlay](docs/reference.md#private-overlay).

Fish is the login shell and hands off to Nushell in a terminal. Scripts and
SSH commands stay in Fish. All coding agents read one instructions file,
kept in the private overlay and linked only for the agents a host has
(`agent-config/agents.json`). `agent-config/skills.toml` and
`agent-config/plugins.json` list the skills and plugins each installed agent
gets, including our own agent-toolbox plugins. The private overlay
merges MCP servers into each agent's own config file; see
[MCP servers](docs/reference.md#mcp-servers).
`agent-config/claude-statusline.py`
is the Claude Code status line; its header says how to install it.

## Daily use

Run every command here in `~/.dotfiles`. The config files in this repo say what
a machine should have. A mise command makes the machine match them.

### The commands you need

| Command | What it does | What it does not do |
| --- | --- | --- |
| `mise bootstrap --dry-run --skip-dirty` | Prints what the next command would change | Changes nothing |
| `mise bootstrap --skip-dirty` | Makes **this machine** match the repo: packages, links, system settings, tools, agent skills and plugins. Safe to repeat | Does not pull from GitHub, upgrade what is already installed, or uninstall what you removed from a list |
| `mise update` | Gets **newer versions** on this machine: Homebrew formulae on macOS or every apt package on Linux, then mise, the CLI tools, the agent skills, and the plugins. Linux asks for your password | Does not upgrade apps (they update themselves) or change your config |
| `mise run sync <host>...` | Makes **other machines** match GitHub. It pushes your commits in this repo, then each host pulls and runs `mise bootstrap` | Does not commit your edits, push the [private overlay](docs/reference.md#private-overlay), or have a preview |
| `mise doctor project` | Checks this machine and prints a fix for each failure | Changes nothing |

### Change something

| To | Do this | Then run |
| --- | --- | --- |
| Edit a config file | Edit it in place, for example `~/.config/nvim/init.lua`. It is a link into this repo, so the edit is live at once | Nothing |
| Track a new config file | Move it to the same path under `home/` | `mise dot apply` puts a link in its old place |
| Stop tracking a config file | Delete it from `home/` | `mise dot apply` removes the link. The file is then only in Git history |
| Add a CLI tool | | `mise use -g <tool>@latest` installs it and adds it to a config file. It prints which file |
| Remove a CLI tool | Delete its line from that file | `mise prune --tools` uninstalls it |
| Add a Homebrew formula | | `mise bootstrap packages use -e macos brew:<formula>` installs it and adds it to `mise.macos.toml` |
| Remove a Homebrew formula | Delete its line from `mise.macos.toml` | `mise bootstrap packages prune --dry-run` lists what would go. Run it without `--dry-run` to uninstall |
| Add or remove an agent skill | Edit `agent-config/skills.toml` | `mise install && mise skills sync --global --prune` downloads it and links it for the agents, or removes the links |

To send a change to your other machines, commit it, then sync:

```sh
git add <files>
git commit -m "<what changed>"
mise run sync <host>
```

If you also changed `private/`, commit and push that repo **before** the sync:
`git -C private push`.

### What happens without you

| When | What |
| --- | --- |
| Every hour, on a machine with the `tool-update` service | mise updates itself and the CLI tools when a daily check is due. It takes a release about a day after it is published |
| Monday 09:30, on a Mac | Homebrew formulae are upgraded, and agent plugins and skill links are repaired |
| Never | Pulling config from GitHub, apt upgrades by mise, skill updates, and uninstalling anything you removed from a list |

[Reference](docs/reference.md) covers the config files, bootstrap, packages,
shells, agents, history, and debugging.
