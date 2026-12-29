# Dotfiles repository

mise links and installs this configuration on macOS and Linux hosts. Read
`README.md` for daily use and `docs/reference.md` for how the setup works.

## Public and private boundaries

This repository is public. Never name a specific host or machine in files,
comments, commit messages, pull requests, or issues. Name the host's role
instead, such as "the Linux workstation" or "a cluster host without root". Put
host-specific setup in `private/`, a separate repository that Git ignores here.

New setups start in `private/`. Put a new script, tool, config, or personal
agent setup in `private/` first, even without a host name. Move it to this
repository only when the user asks. A move from public to private cannot erase
GitHub history, because every pull request stays visible and the owner cannot
delete one.

Shared, publishable manifests and scripts in `agent-config/` (such as
`plugins.json` and `skills.toml`) live here. Personal or host-specific agent
settings, permissions, hooks, MCP servers, private manifest overlays, and
`private/agent-config/AGENTS.md` always stay in `private/`.

## Edits and nested instructions

- mise links files under `home/`, `macos/`, and `linux/` into `~`. An edit to
  `~/.config/...` edits this repository directly.
- `private/agent-config/AGENTS.md` is the user's global instruction file for
  every coding agent on every host. Change it only when the user asks.
- Before editing files under `private/hex/`, read `private/hex/AGENTS.md`,
  because Antigravity does not load nested instruction files automatically. Hex
  generates and replaces that gitignored file, so do not put repo rules in it.
- When a change makes `README.md` or `docs/reference.md` wrong, update them in
  the same change.
- When you add a workaround for a tool bug with a checkable end condition,
  record it in `docs/workarounds.toml`. Delete its entry when you remove the
  workaround.

## mise, preview, and remote sync

- Run project commands inside `~/.dotfiles` or with `mise -C ~/.dotfiles`.
- Put `[tools]` in `home/.config/mise/config.toml` or a fragment linked into
  `~/.config/mise/conf.d/*.toml`. Never put `[tools]` in `mise*.toml` or
  `private/mise.*.toml`, because project configs activate only inside
  `~/.dotfiles`.
- Preview and check local changes with `mise bootstrap --dry-run --skip-dirty`
  and `mise doctor project`. These commands check only this host.
- Run `mise bootstrap packages prune --dry-run` before pruning packages.
  Pruning keeps every package that any trusted config declares, including old
  worktrees under `.claude/worktrees/`.
- `mise dot apply` removes the link of a file deleted from `home/`, `macos/`,
  or `linux/`. After you deselect a dotfile group or delete an entry from one,
  run `mise bootstrap --only dotfiles --prune-dotfiles`. Before you delete a
  single `[dotfiles]` entry, run `mise dot unapply <target>`.
- Changes reach other hosts only after a push to `main` and
  `mise run sync <host>...`. Before running `mise run sync` or any remote host
  command, get explicit user approval and name the target hosts.
- `mise run sync` pushes local commits of this repository, not of `private/`.
  Push `private/` first. On each named host, it runs
  `mise bootstrap -y --skip user --skip-dirty --prune-dotfiles` over SSH with
  no dry-run mode. To preview a remote host first, ask before running
  `mise bootstrap --dry-run --skip-dirty` on that host over SSH.
- To roll back tracked files and links, revert the commit and rerun
  `mise bootstrap` (or `mise run sync` after approval). Reverting does not undo
  installed packages, system defaults, or host-local state.
