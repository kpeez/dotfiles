#!/usr/bin/env nu
# Register the marketplaces in agent-config/plugins.json with each agent on
# this host and install the listed plugins. `main` installs missing entries
# idempotently during `mise bootstrap`. `main update` upgrades installed
# plugins across Claude Code (default and `~/.claude-profiles/*`), Codex,
# Antigravity, and Hermes during `mise update`. Failures print warnings only.

const manifest = path self ../agent-config/plugins.json
const private_manifest = path self ../private/agent-config/plugins.json

def home [] { $env.HOME }

def installed [command: string] {
  which $command | where type == external | is-not-empty
}

def merge-lists [base: record, extra: record] {
  {
    marketplaces: ($base.marketplaces? | default {} | merge ($extra.marketplaces? | default {}))
    plugins: ($base.plugins? | default [] | append ($extra.plugins? | default []) | uniq)
  }
}

# A host's private overlay can add marketplaces and plugins the public repo
# must not name. The optional `claude` section lists marketplaces and plugins
# that only Claude Code installs.
def tracked [] {
  let public = open $manifest
  let extra = if ($private_manifest | path exists) { open $private_manifest } else { {} }
  merge-lists $public $extra
  | insert claude (merge-lists ($public.claude? | default {}) ($extra.claude? | default {}))
}

def claude-profiles [] {
  if ($env.CLAUDE_CONFIG_DIR? | is-not-empty) {
    let dir = $env.CLAUDE_CONFIG_DIR
    [{ label: $"claude \(($dir | path basename)\)", env: { CLAUDE_CONFIG_DIR: $dir }, root: $dir }]
  } else {
    let base = [{ label: "claude", env: { CLAUDE_CONFIG_DIR: null }, root: ((home) | path join ".claude") }]
    let profiles_root = ((home) | path join ".claude-profiles")
    let extras = if ($profiles_root | path exists) {
      ls -a $profiles_root
      | where type == dir
      | where {|row| not (($row.name | path basename) | str starts-with ".") }
      | sort-by name
      | each {|row|
        let name = ($row.name | path basename)
          { label: $"claude \(($name)\)", env: { CLAUDE_CONFIG_DIR: $row.name }, root: $row.name }
      }
    } else {
      []
    }
    $base ++ $extras
  }
}

def claude-configured [] {
  try { ^claude plugin marketplace list --json | from json | default [] | get -o name | default [] } catch { [] }
}

def claude-installed [] {
  try {
    ^claude plugin list --json
    | from json
    | default []
    | where {|p| ($p.scope? | default "user") == "user" }
    | get -o id
    | default []
  } catch { [] }
}

def codex-configured [] {
  try { ^codex plugin marketplace list --json err> /dev/null | from json | get -o marketplaces | default [] | get -o name | default [] } catch { [] }
}

def codex-installed [] {
  # stderr holds remote-catalog warnings, such as an expired login. The local
  # installed list on stdout remains complete.
  try { ^codex plugin list --json err> /dev/null | from json | get -o installed | default [] | get -o pluginId | default [] } catch { [] }
}

def agy-installed [] {
  try { ^agy plugin list --json | from json | default [] | get -o name | default [] } catch { [] }
}

# Resolve `<plugin>@<marketplace>` to the plugin directory's GitHub tree URL
# via the local Claude marketplace checkout when present, or the GitHub API.
def agy-url [plugin: string, marketplaces: record] {
  let parts = ($plugin | split row "@")
  let name = ($parts | first)
  let mp = ($parts | last)
  let repo = ($marketplaces | get -o $mp)
  if ($repo | is-empty) {
    error make { msg: $"unknown marketplace ($mp) for ($plugin)" }
  }
  let local_mp = ((home) | path join ".claude" "plugins" "marketplaces" $mp ".claude-plugin" "marketplace.json")
  let manifest_doc = if ($local_mp | path exists) {
    open $local_mp
  } else {
    ^gh api -H "Accept: application/vnd.github.raw+json" $"repos/($repo)/contents/.claude-plugin/marketplace.json"
    | from json
  }
  let entry = ($manifest_doc.plugins | where name == $name | first)
  let subpath = ($entry.source | str replace -r '^\./?' '')
  if ($subpath | is-empty) or ($subpath == ".") {
    $"https://github.com/($repo)/tree/main"
  } else {
    $"https://github.com/($repo)/tree/main/($subpath)"
  }
}

def hermes-profiles [] {
  let hermes_root = ($env.HERMES_HOME? | default ((home) | path join ".hermes"))
  let base = if (($hermes_root | path join "plugins") | path exists) or (($hermes_root | path join "config.yaml") | path exists) {
    [{ label: "hermes", prefix: [], root: $hermes_root }]
  } else {
    []
  }
  let profiles_dir = ($hermes_root | path join "profiles")
  let extras = if ($profiles_dir | path exists) {
    ls -a $profiles_dir
    | where type == dir
    | where {|row| not (($row.name | path basename) | str starts-with ".") }
    | sort-by name
    | each {|row|
      let name = ($row.name | path basename)
      { label: $"hermes \(($name)\)", prefix: ["-p" $name], root: $row.name }
    }
  } else {
    []
  }
  $base ++ $extras
}

def remote-head [repo: string] {
  let r = (^git ls-remote $"https://github.com/($repo).git" HEAD | complete)
  if $r.exit_code != 0 { return null }
  let sha = ($r.stdout | str trim | split row -r '\s+' | first | default "")
  if ($sha =~ '^[0-9a-f]{40}$') { $sha } else { null }
}

def parse-hermes-github-source [source: string] {
  let hits = ($source | parse -r '^https://github\.com/(?<repo>[^/#]+/[^/#]+)(?:#(?<subpath>.+))?$')
  if ($hits | is-empty) { return null }
  let row = ($hits | first)
  {
    repo: ($row.repo | str replace -r '\.git$' '')
    subpath: ($row.subpath? | default "")
  }
}

def --wrapped try-run [...args: string] {
  let result = (^$args.0 ...($args | skip 1) | complete)
  if $result.exit_code != 0 {
    print $"agent-plugins: warning: ($args | str join ' ') failed: ($result.stderr | str trim)"
  }
}

def main [] {
  # Skip Git LFS smudge filters when `agy plugin install` clones repositories
  # whose plugin subdirectory sits beside LFS-tracked files elsewhere in the repo.
  $env.GIT_LFS_SKIP_SMUDGE = "1"
  let lists = (tracked)
  let marketplace_map = $lists.marketplaces
  let marketplaces = ($marketplace_map | transpose name source)
  let plugins = $lists.plugins
  let claude_marketplaces = ($marketplace_map | merge $lists.claude.marketplaces | transpose name source)
  let claude_plugins = ($plugins | append $lists.claude.plugins | uniq)

  if (installed "claude") {
    for profile in (claude-profiles) {
      with-env $profile.env {
        let configured = (claude-configured)
        for m in $claude_marketplaces {
          if $m.name in $configured { continue }
          print $"agent-plugins: adding ($profile.label) marketplace ($m.name) from ($m.source)"
          try-run claude plugin marketplace add $m.source
        }
        let have = (claude-installed)
        for plugin in $claude_plugins {
          if $plugin in $have { continue }
          print $"agent-plugins: installing ($profile.label) plugin ($plugin)"
          try-run claude plugin install $plugin
        }
      }
    }
  }

  if (installed "codex") {
    let configured = (codex-configured)
    for m in $marketplaces {
      if $m.name in $configured { continue }
      print $"agent-plugins: adding codex marketplace ($m.name) from ($m.source)"
      try-run codex plugin marketplace add $m.source
    }
    let have = (codex-installed)
    for plugin in $plugins {
      if $plugin in $have { continue }
      print $"agent-plugins: installing codex plugin ($plugin)"
      try-run codex plugin add $plugin
    }
  }

  if (installed "agy") {
    let have = (agy-installed)
    for plugin in $plugins {
      let name = ($plugin | split row "@" | first)
      if $name in $have { continue }
      print $"agent-plugins: installing agy plugin ($plugin)"
      let url = try {
        agy-url $plugin $marketplace_map
      } catch {|e|
        print $"agent-plugins: warning: resolving ($plugin) failed: ($e.msg)"
        ""
      }
      if ($url | is-not-empty) {
        try-run agy plugin install $url
      }
    }
  }
}

# Upgrade installed plugins across Claude Code profiles, Codex, Antigravity,
# and Hermes. Tracked marketplaces pinned by commit SHA in Hermes advance to
# remote HEAD with `--force`, while unrelated third-party pins stay untouched.
def "main update" [] {
  $env.GIT_LFS_SKIP_SMUDGE = "1"
  let lists = (tracked)
  let marketplace_map = $lists.marketplaces
  let plugins = $lists.plugins
  let tracked_repos = (($marketplace_map | merge $lists.claude.marketplaces) | values | uniq)

  if (installed "claude") {
    for profile in (claude-profiles) {
      with-env $profile.env {
        if ((claude-configured) | is-not-empty) {
          print $"agent-plugins: updating ($profile.label) marketplaces"
          try-run claude plugin marketplace update
        }
        for plugin in (claude-installed) {
          print $"agent-plugins: updating ($profile.label) plugin ($plugin)"
          try-run claude plugin update $plugin
        }
      }
    }
  }

  if (installed "codex") {
    if ((codex-configured) | is-not-empty) {
      print "agent-plugins: upgrading codex marketplaces"
      try-run codex plugin marketplace upgrade
    }
  }

  if (installed "agy") {
    let have = (agy-installed)
    for plugin in $plugins {
      let name = ($plugin | split row "@" | first)
      if $name not-in $have { continue }
      print $"agent-plugins: updating agy plugin ($plugin)"
      let url = try {
        agy-url $plugin $marketplace_map
      } catch {|e|
        print $"agent-plugins: warning: resolving ($plugin) failed: ($e.msg)"
        ""
      }
      if ($url | is-not-empty) {
        try-run agy plugin install $url
      }
    }
  }

  if (installed "hermes") {
    mut head_cache = {}
    for hp in (hermes-profiles) {
      print $"agent-plugins: updating ($hp.label) catalog plugins"
      try-run hermes ...$hp.prefix plugins update --yes --force
      let meta_file = ($hp.root | path join "plugins" ".install-metadata.json")
      if not ($meta_file | path exists) { continue }
      let cfg_file = ($hp.root | path join "config.yaml")
      let disabled = if ($cfg_file | path exists) {
        open $cfg_file | get -o plugins.disabled | default []
      } else {
        []
      }
      let meta = (open --raw $meta_file | from json)
      for item in ($meta | transpose name entry) {
        if ("catalog" in $item.entry) { continue }
        let source = ($item.entry.source? | default "")
        if ($source | is-empty) { continue }
        let parsed = (parse-hermes-github-source $source)
        if $parsed == null { continue }
        if $parsed.repo not-in $tracked_repos { continue }
        let sha = if ($parsed.repo in $head_cache) {
          $head_cache | get $parsed.repo
        } else {
          let resolved = (remote-head $parsed.repo)
          $head_cache = ($head_cache | insert $parsed.repo $resolved)
          $resolved
        }
        if ($sha | is-empty) {
          print $"agent-plugins: warning: could not resolve remote HEAD for ($parsed.repo)"
          continue
        }
        if $sha == ($item.entry.revision? | default "") { continue }
        let id = if ($parsed.subpath | is-not-empty) {
          $"($parsed.repo)/($parsed.subpath)"
        } else {
          $parsed.repo
        }
        let enable_flag = if ($item.name in $disabled) { "--no-enable" } else { "--enable" }
        print $"agent-plugins: updating ($hp.label) plugin ($item.name) to ($sha | str substring 0..<12)"
        try-run hermes ...$hp.prefix plugins install $id --ref $sha --force $enable_flag
      }
    }
  }
}
