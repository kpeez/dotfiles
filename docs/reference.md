# Reference

The README covers install and daily use. This page covers how the setup works
and the commands for less common jobs. Upstream docs:
[mise](https://mise.jdx.dev), [bootstrap](https://mise.jdx.dev/bootstrap.html),
[dotfiles](https://mise.jdx.dev/dotfiles.html).

## Config files

| File | Kind | Applies |
| --- | --- | --- |
| `home/.config/mise/config.toml` (linked to `~/.config/mise/config.toml`) | Global | Everywhere: tools, mise settings, the `update` task |
| `~/.config/mise/conf.d/*.toml` | Global fragments | Everywhere: layered `[tools]` and `[skills]` files per OS, per role, or per host |
| `mise.toml` | Project | Only when mise runs in `~/.dotfiles`: dotfiles, bootstrap, the `sync` task, health checks |
| `mise.macos.toml`, `mise.linux.toml` | Project, per OS | Homebrew or apt packages, macOS settings, OS-only dotfiles |
| `mise.<env>.local.toml` | Project, private | Links into the [private overlay](#private-overlay) |

Project configs (`~/.dotfiles/mise*.toml` and `private/mise.*.toml`) handle
provisioning only: `[dotfiles]`, `[bootstrap.*]`, `[doctor.*]`, and tasks.
They must not declare `[tools]`, because mise reads project configs only
inside `~/.dotfiles`. Put global CLI tools in `home/.config/mise/config.toml`
or in fragments under `~/.config/mise/conf.d/*.toml`.

mise asks you to trust a project config before it runs anything from it. Run
`mise trust --all` in `~/.dotfiles` once.

`.miserc.toml` sets `auto_env = true`, so a Mac loads `mise.macos.toml` and a
Linux host loads `mise.linux.toml` with no setting on the host. mise 2027.6.0
turns `auto_env` on by default. `mise doctor project` then says to delete the
file, once every host has that version. A host
adds more environments with `env = ["work"]` in
`~/.config/mise/miserc.local.toml`, or `MISE_ENV=work` in its login
environment. mise finds `mise.<env>.toml` only beside `mise.toml`, so the env
files stay at the repository root. `mise config ls` in `~/.dotfiles` shows
what a host loads.

Run project commands in `~/.dotfiles`, or from any folder with
`mise -C ~/.dotfiles`. Every host needs mise v2026.12.19 or later: the
[MCP server](#mcp-servers) entries use `prune`, which that version added.

## Which machines a file reaches

| You edit | It reaches |
| --- | --- |
| `home/`, `mise.toml`, the global config | Every machine |
| `macos/`, `mise.macos.toml` | Macs only |
| `linux/`, `mise.linux.toml` | Linux machines only |
| `private/mise.unix.toml` | Every machine that has the private overlay |
| `private/mise.<host>.toml`, `private/<host>/` | That host only |

An edit is live at once on the machine where you make it, because the config
files are links into the clone. Other machines get it when they pull `main`,
which `mise run sync` does for them. A change that reaches only the Mac needs
no `sync`; run `mise bootstrap --skip-dirty` on the Mac.

## Dotfiles

`[dotfiles]` in `mise.toml` maps targets under `~` to sources in the repo:

```toml
"~" = { source = "home", mode = "symlink-each", exclude = [".atuin", ".profile", "**/.DS_Store"] }
```

`symlink-each` links every file under `home/` to the same path under `~`. It
creates real folders and links only the files, so programs can still write
their own files into folders such as `~/.config/fish`. The two excluded paths
have their own entries, so a private env file can turn them off. The
`.DS_Store` glob stops a Finder file from blocking the run.
`settings.dotfiles.relative_symlinks = true` keeps the links valid when the
home folder moves.

| Entry | Effect |
| --- | --- |
| `"~/.profile" = "home/.profile"` | Link one file to one source |
| `{ mode = "absent" }` | Delete the target on every host |
| `{ enabled = false }` | Turn off an entry declared in another file |

`macos/` and `linux/` are dotfile groups: folders that mirror `~` for one OS.
`mise.toml` declares the groups and sets `[bootstrap] dotfile_groups = []`.
Each OS file turns on its own group, for example
`dotfile_groups = ["macos"]`.

| Command | Use |
| --- | --- |
| `mise dot diff` | Show what `apply` would change |
| `mise dot apply` | Create and fix every link; remove links whose source you deleted under `home/`, `macos/`, or `linux/` |
| `mise dot status` | Show each entry's state |
| `mise bootstrap --only dotfiles --prune-dotfiles` | Also remove the links of deselected groups and of entries deleted from a group |
| `mise dot unapply <target>` | Remove the link of one `[dotfiles]` entry |
| `mise bootstrap --force-dotfiles` | Replace a file that is in the way of a link |

A file already at a target stops the run. mise never overwrites a file it did
not create unless you pass `--force-dotfiles`.

`sync` passes `--prune-dotfiles` on each host. On the Mac, run the prune
command above after you deselect a group or delete an entry from one. No prune
removes the link of a deleted single `[dotfiles]` entry, such as `~/.profile`.
Run `mise dot unapply <target>` on each host before you delete that entry.

## Bootstrap

`mise bootstrap` applies each part in a fixed order. Each part changes only
what differs, so a second run does nothing. Hooks and the `bootstrap` task run
every time, so they are safe to repeat.

| Part | Config | What it does here |
| --- | --- | --- |
| `files` | `[bootstrap.files]` | Writes `/etc/pam.d/sudo_local` (Touch ID for sudo) on macOS; `/etc/apt/preferences.d/rex` (the Rex pin) on Linux |
| `packages` | `[bootstrap.packages]` | Homebrew formulae and casks on macOS; apt packages on Linux |
| `services` | `[bootstrap.services]` | mise's built-in hourly `tool-update` service on macOS |
| `repos` | `[bootstrap.repos]` | None here; a private overlay may declare repos to clone when missing. Never resets a checkout |
| `dotfiles` | `[dotfiles]` | The links above |
| `macos-defaults` | `[bootstrap.settings.macos.*]` | Dock, Finder, keyboard, trackpad, clock, Stage Manager |
| `macos-launchd-agents` | `[bootstrap.macos.launchd.agents]` | Weekly formula upgrade, then `scripts/plugins.sh` |
| `user` | `[bootstrap.user]` | Sets Fish as the login shell |
| `tools` | Global `[tools]` | Installs every tool |
| hooks | `[bootstrap.hooks]` | After tools: `scripts/atuin-agents.sh`, `scripts/plugins.sh`, `rex skill setup`. `plugins.sh` runs through `mise exec`, so it finds tools that the same run installed |
| `task` | `[tasks.bootstrap]` | Last: installs Zed on a Linux host with a desktop session |

| Command | Use |
| --- | --- |
| `mise bootstrap --dry-run` | Show what a run would do |
| `mise bootstrap -y` | Apply with no prompts |
| `mise bootstrap --only <part>` / `--skip <part>` | Run or skip parts, for example `--skip user` where `chsh` is not allowed |
| `mise bootstrap --skip-dirty` | Skip a declared repo that has local changes, instead of stopping |
| `mise bootstrap status` | Show the state of every part |
| `mise bootstrap macos defaults status` | Show preference drift |
| `mise bootstrap files status` | Show drift in managed system files |

Do not declare `~/.dotfiles` under `[bootstrap.repos]`: you edit it through
the links, so it is often dirty. `mise bootstrap remote` does not work here,
because it applies from a temporary copy that it deletes, so the links would
point at nothing. Use `mise run sync`.

## Packages

### Homebrew without brew

`mise.macos.toml` lists formulae as `"brew:<formula>" = "latest"`. It lists an
app as `"macos-app:<cask>" = { cask = "<cask>", adopt = true }` when the cask
installs an app bundle only. It lists the other apps as
`"brew-cask:<cask>" = "latest"`. mise downloads Homebrew's bottles and casks
itself. It never runs `brew`, so a new Mac does not need Homebrew. `brew:` and
`brew-cask:` installs go into `/opt/homebrew`. `macos-app:` installs go straight
into `/Applications`, and mise records them in its own state directory.

| Command | Use |
| --- | --- |
| `mise bootstrap packages use -e macos brew:<formula>` | Install a formula and add it to `mise.macos.toml` |
| `mise bootstrap packages apply` | Install the listed packages |
| `mise bootstrap packages upgrade --manager brew-cask --dry-run` | Preview upgrades of the `brew-cask` apps |
| `mise bootstrap packages upgrade --manager macos-app --dry-run` | Preview upgrades of the `macos-app` apps |
| `mise bootstrap packages prune --dry-run` | List formulae that nothing listed needs |

- List only the formulae you use, not their libraries. `prune` keeps what a
  listed formula or cask depends on.
- `prune` also keeps anything that any trusted config declares, including an
  old worktree under `~/.dotfiles/.claude/worktrees`. Remove stale worktrees
  first, and always run it with `--dry-run` first.
- mise needs Ruby 3+ to read a third-party tap that has no API metadata. An
  apply installs Ruby itself when it finds none, but a dry run does not, and
  then it cannot plan that formula or cask. `"brew:ruby" = "latest"` in
  `mise.macos.toml` keeps dry runs complete.
- The brew CLI's `brew services` and version pins are not available. Use
  versioned names such as `brew:postgresql@17`.

### Apps

`[bootstrap.brew] adopt = true` makes mise take over a `brew-cask` app already
in `/Applications` instead of installing it again. A `macos-app` entry needs
its own `adopt = true`. mise adopts an app that updates itself as it is, even
if its bundle differs from the download. It adopts any other app only if the
bundle matches the download. If the bundle differs, adoption fails and leaves
the app untouched. Update the app to the cask version first, then run
`mise bootstrap packages apply` again. Or remove the bundle and install it
again. A replaced bundle can lose its privacy permissions.
`macos-app` apps have no `prune` and no `state = "absent"`. Remove the app
bundle by hand.

- `mise run update` does not upgrade apps. Apps update themselves or prompt
  for an update, as Anki does. A cask upgrade replaces the app bundle, and a
  replaced bundle can lose its Privacy & Security permissions.
- Not listed: App Store apps (install them from the App Store's Purchased
  list); some casks with a `.pkg` installer (tailscale-app, zoom, Microsoft
  Office, box-drive, google-drive), which mise can install, but which need
  sudo and which `prune` never removes; deprecated casks (arc, qbittorrent, muse);
  apps with no cask (Sailfish, Factorio, Rex, Ivanti Secure
  Access); and apps older than their cask that do not update themselves,
  because adoption would fail (balenaEtcher, PhotoCraft, PrettyClean,
  WordCraft; add each after you update it).

### Linux

`mise.linux.toml` declares the apt packages every Linux host gets (build
tools, curl, fish, zsh, Nushell, the SSH server, Tailscale, htop, tree,
Docker, Rex) and their apt sources. `/etc/apt/preferences.d/rex` pins Rex to
its own repository, because Debian, Ubuntu, and derivatives ship an unrelated
`rex` at a higher version. It also blocks any other `rex` with priority -1.
The Rex repository keeps only recent snapshots. When the installed snapshot
leaves it, unattended-upgrades would otherwise install another source's `rex`.
The `bootstrap` task installs Zed into `~/.local` on a host with a
desktop session. A host without root sets
`[settings] system_packages.managers = []` and the Rex pin to
`state = "absent"` in its own env file.

## Tools

`home/.config/mise/config.toml` lists the shared CLI tools and runtimes under
`[tools]`. Put extra `[tools]` lists for one OS, one role, or private hosts in
fragments under `~/.config/mise/conf.d/*.toml`:

- Add an OS fragment under `macos/` or `linux/`, such as
  `macos/.config/mise/conf.d/tools.toml`.
- Add a private or per-role fragment in the private overlay and link it into
  `~/.config/mise/conf.d/` through `[dotfiles]` in a private env file.

Do not declare `[tools]` in `~/.dotfiles/mise*.toml` or `private/mise.*.toml`.
Those project configs activate only inside `~/.dotfiles`, so global CLI tools
declared there are missing everywhere else. A separate code project that needs
a toolchain, such as Go or CMake, declares it in its own `mise.toml`.

- `"latest"` or a partial version (`node = "26"`) updates automatically. An
  exact version never moves.
- `tool_update.global_auto = "24h"` checks at most once a day. On the Mac the
  `tool-update` service checks every hour. A release installs 24 to 48 hours
  after it is published (`minimum_release_age`).
- `auto_update = false` holds a tool for manual upgrades. tmux uses it,
  because a new client may refuse an older running server. LaunchAgents that
  invoke `bun` must target `installs/bun/latest` rather than a versioned
  folder so auto-updates do not break them.
- `self_update.auto = true` updates mise itself, and
  `self_update.check_duration = "24h"` makes it check once a day.
  `self_update.minimum_release_age = "0s"` lets a check take a release that was
  just published. `tool_update.self_update_first = true` makes each automatic
  tool update, also one by the `tool-update` service, update mise first when
  that check is due. If the mise update fails, the tools wait for the next
  interval.
- A tool's own `minimum_release_age` option shortens the 24-hour delay for that
  tool.
- `github.credential_command` gives mise the `gh auth login` token, so update
  checks avoid GitHub's anonymous rate limit.

| Command | Use |
| --- | --- |
| `mise use -g <tool>@<version>` | Install a tool and add it to the global config, or to the file that `write_targets.tools` names (`mise settings get write_targets.tools`). A private fragment can set that |
| `mise upgrade` | Upgrade tools within their version requests |
| `mise ls` | List tools and where each request comes from |
| `mise prune` | Remove tool versions that no config uses |
| `mise x <tool>@<version> -- <command>` | Run a tool once |

Shells put tools on PATH with `mise activate`. The POSIX and Zsh login
profiles add the shims folder for programs that start those shells. A slow
host can set `MISE_SKIP_ACTIVATE=1` and use `mise bin-paths` instead.

## Tasks

| Task | Defined in | What it does |
| --- | --- | --- |
| `mise update` | Global config (`scripts/update.sh`) | System packages first (Homebrew formulae on macOS, not apps; every apt package on Linux), then `mise self-update`, `mise upgrade`, and `scripts/plugins.sh --update` |
| `mise run sync <host>...` | `mise.toml` | Pushes local commits, then on each host over SSH: `git pull --ff-only`, `sh scripts/private.sh`, and `mise bootstrap -y --skip user --skip-dirty --prune-dotfiles` |

`mise <task>` runs a task when no built-in command has that name, so do not
name a task `u`, `up`, or `sync` (`mise use`, `mise upgrade`, and a built-in
`sync`). `sync` works only as `mise run sync`.

Notes on `update`:

- The packages step runs first with `raw = true`, so the sudo prompt comes at
  the start and nothing writes over it. A host with
  `system_packages.managers = []` skips it.
- On Linux it upgrades every apt package on the system, not only the ones in
  `mise.linux.toml`. Without a terminal (a script, SSH without `-t`, an
  agent's shell), sudo cannot ask, so it prints `apt: SKIPPED` and the rest
  continues.
- An upgrade of `docker-ce` restarts the Docker daemon and every running
  container. After a kernel upgrade, the step prints `apt: reboot required`.
  It also prints a reboot line when the installed NVIDIA kernel module
  differs from the loaded one. Until the reboot, CUDA fails with "Driver/library
  version mismatch".

Notes on `sync`:

- The commands go to `sh` on the host's standard input, because Fish rejects
  `"$(...)"` as a command.
- `--skip user`: SSH cannot answer the `chsh` password prompt.
- It pushes this repository only. If `private/` has commits, run
  `git -C private push` first, or the hosts get only half of the change.
- It has no preview. To see what a host would do, run
  `mise bootstrap --dry-run --skip-dirty` on that host after a pull.
- A failed host does not stop the others; the task lists them and exits 1.
- The output shows only changes, warnings, and errors. `scripts/sync.sh`
  drops mise phase headers, echoed hook commands, and "already ..." lines.
  For the full output, run `mise bootstrap` on the host.
- A new apt package on a host whose sudo asks for a password cannot install
  over SSH. Run `mise bootstrap --skip-dirty` in a terminal on that host.
- `git pull --ff-only` stops when the host's clone has its own commits or
  edits. Commit and push them, or discard them, then sync again.

`mise doctor project` runs four checks from `mise.toml`:

- `nu-plugins` checks that the Nu plugins `polars` and `query` are
  registered at paths that exist.
- `workarounds` checks that every anchor in
  [`docs/workarounds.toml`](workarounds.toml) exists in its file. It also fails
  when this machine's mise reaches the version that ends a workaround.
- `agent-links` checks that each installed coding agent has its instruction
  links, and no absent agent keeps them.
- `no-project-tools` checks that no `mise*.toml` or `private/mise.*.toml` file
  declares `[tools]`.

A private env file can add its own checks.

## Private overlay

Setup that must stay private, such as a cluster account or a server's backup
jobs, lives in a separate private repo.

1. Put its URL in `~/.dotfiles/.env` (ignored by Git):
   `DOTFILES_PRIVATE_REPO=https://github.com/<you>/<private-repo>.git`.
2. Run `sh scripts/private.sh`. It clones the repo into `private/` (or pulls
   it), links each `private/mise.<env>.toml` to `mise.<env>.local.toml`, and
   deletes links whose target is gone.
3. If the env is not an OS env, turn it on:
   `echo 'env = ["work"]' >> ~/.config/mise/miserc.local.toml`.
4. Run `mise bootstrap --dry-run`, then `mise bootstrap`.

`sync` runs `scripts/private.sh` on each host first. A private env file takes
the same provisioning tables as a public one (`[dotfile_groups.*]`,
`[dotfiles]`, `[bootstrap.*]`, `[doctor.*]`, and tasks), with paths that start
with `private/`. Keep `[tools]` out of `private/mise.<env>.toml`. Put private
or per-role `[tools]` in a fragment file and link it into
`~/.config/mise/conf.d/` through `[dotfiles]` or a private dotfile group:

```toml
[dotfile_groups.work]
root = "private/work"

[bootstrap]
dotfile_groups = ["linux", "work"]   # replaces the OS list, so keep the OS group

[dotfiles]
"~/.profile" = { enabled = false }   # works only for entries with their own line in mise.toml
"~/.config/mise/conf.d/work.toml" = "private/work-tools.toml"
```

`private/mise.unix.toml` holds the entries that several hosts share.
`auto_env` loads the `unix` environment on macOS and Linux, so every host with
the overlay reads this file. Its `[dotfiles]` entries apply to all of them. It
also declares the `workstation` dotfile group, for hosts where a person works:
agent settings, the default Claude Code profile's MCP servers, OpenCode files,
and the shared workstation tools fragment. The
group's root is `private/` with everything excluded, so it deploys only its
listed entries, and their sources start at `private/`. It applies only on a
host whose private env file selects it, for example with
`dotfile_groups = ["linux", "workstation"]`.

## Shells

Fish is the login shell. An interactive Fish session hands off to Nu when Nu
is installed and stdin is a terminal, SSH sessions included. Piped and
noninteractive commands stay in Fish. Typing `fish`, `zsh`, `bash`, or `nu`
in any shell opens that shell, and only Fish hands off. Fish has the same
aliases and environment as Nu. Zsh is a minimal fallback with history,
completion, and the prompt.

- Fish without the handoff: `env FISH_ONLY=1 fish`.
- Broken Fish config: `fish --no-config --interactive`.
- Remote recovery: `ssh -t <host> 'env FISH_ONLY=1 fish'`.

`config.nu` sets the environment, then generates integrations for installed
tools. It rebuilds a generated file only when the tool, Nu's version,
`config.nu`, the oh-my-posh theme, or atuin's `config.toml` changes. Nu then loads `autoload/interactive.nu` for shortcuts,
integrations, and completions, and `autoload/helpers.nu` for small custom
commands: `psg` (find processes by name or command line) and `wt-clean`
(remove all linked worktrees of the current repo). `nu -c` skips user config; use
`nu --execute '…; exit'` to test the full setup.

`scripts/plugins.sh` installs Fisher and syncs `home/.config/fish/fish_plugins`,
installs TPM and the tmux plugins, registers the Nu plugins, links the agent
skills, and installs the agent plugins. tmux saves sessions every 15 minutes and restores them when the
server starts; `prefix Ctrl-S` and `prefix Ctrl-R` save and restore by hand.

### Nu plugins

Every host registers `polars` and `query`. Each must match the host's Nu
version.

- macOS: `brew:nushell` ships `polars` and `query`. Linux with root: the
  distro package puts them in `/usr/libexec/nushell`. Elsewhere:
  `cargo install --locked nu_plugin_polars nu_plugin_query --version <nu version>`.
- `parquet` is not installed. The latest `nu_plugin_parquet` release
  (0.27.0) targets nu-plugin 0.117, and Nu 0.118 rejects it. Revisit when
  upstream ships a build against the host's nu-plugin version; until then,
  use `polars` for Parquet files. A local patched build existed briefly in
  December 2026 and was removed; do not rebuild it by hand.

`nu scripts/nu-plugins.nu` registers each plugin from the first binary found
next to `nu`, in `/usr/libexec/nushell`, `~/.cargo/bin`, `~/.local/bin`, or
PATH. Run it again after a Nu upgrade; `--force` registers again.

## Agents

Claude Code, Codex, Gemini (Antigravity), OpenCode, and Zed read one
instructions file. It is personal, so it lives in the private overlay at
`private/agent-config/AGENTS.md`; without the overlay, no agent gets one.
`agent-config/agents.json` lists each agent with its command and its links
(link path to source; a source that starts with `~` lies outside the repo, and
any other source is relative to the repo root). A link whose source is missing
is skipped. `nu scripts/agents.nu`, which the bootstrap runs
from `scripts/plugins.sh`, links an agent only while its command is on PATH. It
removes the links of an absent agent, and then the folder if that leaves it
empty. It never replaces or deletes anything that is not its own link; it warns
instead. `nu scripts/agents.nu check` names each missing or stale link and backs
the `agent-links` doctor check.

Mise installs OpenCode and Codex on every host whose global mise config
declares them (`home/.config/mise/config.toml` or a `~/.config/mise/conf.d/*.toml`
fragment). Claude Code and Antigravity come from their own installers. Each
agent's tool line is the toggle:

- **On:** uncomment the line, then run `mise bootstrap` (or `mise run sync
  <host>...` for other hosts). Mise installs the CLI, and `agents.nu` links its
  instructions, its skills, and its plugins.
- **Off:** comment the line out again, then run `mise prune --tools && mise
  bootstrap`. Commenting out alone leaves the CLI and its mise shim on PATH, so
  the agent still counts as installed until the prune removes it. The links go;
  the agent's own data, such as `~/.codex`, stays.

To turn an agent on for one host only, put the same line in a `[tools]`
fragment that only that host's private env file links into
`~/.config/mise/conf.d/`.

To add another agent, give it an entry in `agent-config/agents.json` (its
command and its links) and, if mise installs it, a line in that config.

This repo does not
own `~/.claude/settings.json`, `~/.claude.json`, `~/.codex/config.toml`, or
`~/.gemini/config/mcp_config.json`; `scripts/atuin-agents.sh` adds only
atuin's hook and MCP entries to them.
The private
overlay can merge shared keys into a host's Claude settings with a
`merge = true` dotfiles entry, which writes only the keys in its source and
leaves the rest of the file to Claude Code. It adds the [MCP servers](#mcp-servers)
the same way.

The Claude Code status line is `agent-config/claude-statusline.py`, linked to
`~/.claude/statusline.py` on each host that has Claude Code. It needs only the
standard library and runs on Python 3.9. Because `settings.json` is not ours,
this repo ships the script but not the `statusLine` setting that runs it. The
script's header gives that setting.

`~/.local/bin/lint-python` fixes, lints, and formats Python files with ruff:
the nearest `.venv/bin/ruff` above each file, else `uvx ruff`. Give it file paths, or a Claude Code hook event on stdin. Each
host's `~/.claude/settings.json` calls it from a PostToolUse hook, because a
`merge = true` entry would replace the host's whole `PostToolUse` list and drop
the atuin hooks:

```json
{ "matcher": "Edit|Write", "hooks": [{ "type": "command", "command": "\"$HOME/.local/bin/lint-python\"", "timeout": 60 }] }
```

When lint errors remain, it exits 2, so Claude Code shows them to the model.

OpenCode's user configuration and local integrations live in the private
overlay.

`agent-config/skills.toml` lists the global agent skills in mise's `[skills]`
table, which is experimental. The private overlay links it into
`~/.config/mise/conf.d` on hosts where a coding agent runs, and its
`workstation.toml` adds the private skills and the skill that terminal-browser
ships. `mise install` fetches the skills, and `scripts/plugins.sh` runs
`mise skills sync --global --prune` to link them into `~/.agents/skills` and
`~/.claude/skills`. `agents.json` links `~/.gemini/config/skills` to
`~/.agents/skills` for Gemini (Antigravity).

- To add or remove a skill, edit the list, then run
  `mise install && mise skills sync --global --prune`. Do not use
  `npx skills add -g` or `mise skills add --global`: the first leaves a copy that
  mise does not manage, and the second writes to `config.toml`.
- `mise update` moves each skill to its newest commit that is at least a day
  old and links it again. The automatic tool update does not cover skills.
- mise leaves a real folder or a foreign link alone and warns
  `skipped <name>`. Move it to the trash and sync again.
- `usage` and `worktrunk` ship skills too. `skills = false` on the tool leaves
  them out.
- Rex's skill and the agent-toolbox plugin skills are not in the list.

`agent-config/plugins.json` maps each agent plugin to its marketplace and is
installed by the bootstrap. `scripts/agent-plugins.nu`
(run from `scripts/plugins.sh` after the skills step) registers each marketplace
and installs each listed plugin for `claude` (across `~/.claude` and every
profile under `~/.claude-profiles/*`), `codex`, and `agy` when they are
on PATH, skipping ones the agent already has. For `agy`, it resolves each
plugin's directory from the marketplace's `.claude-plugin/marketplace.json` and
runs `agy plugin install https://github.com/<owner>/<repo>/tree/main/<subpath>`.
A failure only warns. The public list covers `swe`, `lab`, `uni` and `rex-agents` from
`agent-toolbox` and `obsidian` from `obsidianmd/obsidian-skills`, which is where
the Obsidian skills ship. A host's
private overlay can add entries the public repo must not name. When
`private/agent-config/plugins.json` exists, its marketplaces and plugins merge
on top. Either file can have a `claude` section with its own `marketplaces` and
`plugins`, which only Claude Code installs, such as the LSP plugins. During
`mise update`, `scripts/plugins.sh --update` runs
`nu scripts/agent-plugins.nu update`, which updates Claude marketplaces and
installed plugins across all Claude profiles, runs
`codex plugin marketplace upgrade`, and reinstalls tracked `agy` plugins.

### MCP servers

`[dotfiles]` merge entries in the private env files write MCP servers into each
client's own config file. The source is the template in
`private/agent-config/mcp/`:

```toml
"~/.claude.json/mcp" = { source = "agent-config/mcp/claude.json.tera", template = "tera", merge = true, prune = true, permissions = "0600" }
```

- The entry for the default Claude Code profile is in the `workstation` group,
  so its source starts at `private/`. The entries for other Claude Code profiles
  are in the private macOS env file.
- To add or remove a server for Claude Code, edit `claude.json.tera`, then run
  `mise dot apply`. It writes the server into each profile, or takes it out.
- Codex, Antigravity, and pi have no template. Their servers come from
  `scripts/atuin-agents.sh`, from plugins, and from what you add by hand.
  OpenCode's servers are in its own config file in the private overlay.
- mise does not discover profiles. Give each Claude Code profile its own
  entry.
- A host whose private env files select no such entry, such as a host with no
  coding agent, gets no MCP servers from here.
- The template writes the Cra server only while the app is in `/Applications`.
- Servers that the source does not list stay, such as atuin's and any that you
  add by hand.
- When a server leaves the source, or its app is gone, the next `mise dot apply`
  removes each of its keys that still has the value mise wrote. A changed value
  stays.
- mise tracks keys from the first apply with `prune = true`. Apply once on each
  host before you remove a server.
- Codex can keep per-tool settings for a removed server. Delete the leftover
  `[mcp_servers.<name>.*]` table from `~/.codex/config.toml` by hand.
- A server that needs OAuth still needs a one-time `/mcp` sign-in on each host.

## Shell history

mise installs atuin on every host. A host whose home folder is on a network
filesystem sets `MISE_DISABLE_TOOLS=atuin`, because the SQLite database must
not live there. A host that runs no agent also lists the agent tools in
`MISE_DISABLE_TOOLS` in its private overlay. Nu, Fish, and zsh give atuin Ctrl-R and Up-arrow. Up-arrow
searches the current directory using prefix match in a compact inline menu.
`~/.atuin/config.toml` is linked; the database and key
stay in `~/.atuin/data`.

- Log in on a new host with `atuin login` in a real terminal. It asks for the
  encryption key, which every host shares; keep it in a password manager.
- Import old history once with `atuin import fish` and `atuin import nu`.
  On macOS, `atuin import nu` reads only
  `~/Library/Application Support/nushell`: run it with a temporary `HOME`
  that holds a copy of `history.txt` there, and `ATUIN_HOME=~/.atuin`.
  Imported history stays local until `atuin history init-store`, so check it
  for secrets first.
- `history_filter` in `~/.atuin/config.toml` drops reflex commands that are
  faster to type than to find. It drops classes of command, not a list of
  names: any bare word (a tool with no arguments, an alias, or a typo such as
  `clwar`), listing and status lookups with flags only (`uv tool list`,
  `rex whoami --json`), help-only commands with `--help` (including nested
  subcommands, `2>&1`, and output pipes), simple `--version` and `-V` checks,
  tool and plugin updates (`brew upgrade`, `claude plugin marketplace update
  x`), one-path `cd`, `ls`, and editor opens (atuin already stores the
  directory), coding-agent launches and resumes, routine `mise` maintenance,
  and `apt` updates. Git reflexes are dropped only in their safe forms:
  read-only subcommands with flags only, `pull` and `fetch`, and bare `push`
  and `stash`. `git push --force origin main`, `git branch -D main`, and
  `git submodule update` stay recorded. Dropping `echo $VAR` also keeps echoed
  secrets out of output capture. The filters are Rust regexes, which have no
  lookahead, so the update rule lists the words that may sit between the tool
  and the verb. A filter applies only to new commands. After you change one,
  run `atuin history prune --dry-run`, then `atuin history prune`. Sync
  carries the deletions to every host.
- `scripts/atuin-agents.sh` installs atuin's hooks and MCP server for Claude
  Code and Codex when each is installed, so agent commands are recorded under the agent's name:
  `atuin search --author '$all-agent'`. Antigravity gets only the MCP server,
  because atuin has no command hooks for it. Atuin captures Antigravity's
  threads without setup. OpenCode is skipped because its config
  and atuin plugin are linked from dotfiles. The private overlay can add agents
  in `private/agent-config/atuin-agents` (`agent:command` pairs). The script
  links `~/.local/bin/atuin` to `installs/atuin/latest`, puts `~/.local/bin`
  ahead of `PATH` before `atuin setup`, and rewrites any `mise/shims/atuin`
  references that `atuin setup` writes back to `~/.local/bin/atuin`, so hooks
  skip mise shim startup and stay valid across atuin upgrades.

## macOS settings

- **Touch ID for sudo:** `/etc/pam.d/sudo_local` survives macOS updates,
  which replace `/etc/pam.d/sudo`. It does not reach tmux or Rex panes.
- **Preferences:** mise has no capture command. After a change by hand, run
  `defaults read <domain> <key>` and copy the value in. Five keys use raw
  `defaults` entries to keep macOS's types. `AppleInterfaceStyle` is left
  out, because automatic dark mode changes it. mise does not restart the Dock
  or Finder; after a real change run `killall Dock Finder SystemUIServer`.

## Local state

| Path | Contents |
| --- | --- |
| `~/.config/secrets.env` | Optional credentials, mode `0600`; source it from the login environment |
| `~/.config/git/config.local` | Git identity (`user.name`, `user.email`) and per-machine Git settings |
| `~/.config/zsh/local.zsh` | Per-machine Zsh settings |
| `~/.config/nushell/generated/` | Generated integrations |
| `~/.config/nushell/plugin.msgpackz` | Nu plugin registrations |
| `~/.local/state/rex-snapshots/` | Rex pane label state and logs |
| `~/.config/rex/local.lua` | Rex config for one host only, such as a plugin installed by hand or one under development; `init.lua` loads it when present |

## Debugging

| Symptom | Check |
| --- | --- |
| A link is missing | `mise dot status`; `mise config ls` (is the env file loaded?) |
| A host loads the wrong env file | `mise config ls`; `echo $MISE_ENV`; `~/.config/mise/miserc.local.toml` |
| A tool is not on PATH | `mise doctor`; `mise which <tool>` |
| Bootstrap stops at a part | `mise bootstrap --only <part> --dry-run` |
| mise refuses the config | `mise trust --all` in `~/.dotfiles` |
