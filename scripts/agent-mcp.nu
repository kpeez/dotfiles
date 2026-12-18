#!/usr/bin/env nu
# Sync shared user-scope MCP servers into Claude Code (default and
# `~/.claude-profiles/*`), and dynamically register or prune Crest's MCP server
# across installed coding agents depending on whether Crest is installed on this
# host. Unlisted servers stay untouched. Idempotent; failures only warn.

const manifest = path self ../agent-config/mcp.json
const private_manifest = path self ../private/agent-config/mcp.json

def home [] { $env.HOME }

def installed [command: string] {
  which $command | where type == external | is-not-empty
}

def link-target [p: string] {
  let r = (^readlink $p | complete)
  if $r.exit_code == 0 { $r.stdout | str trim } else { null }
}

# A host's private overlay can add servers the public repo must not name.
# Private entries merge on top of the public list and win on conflict.
def tracked [] {
  let public = open $manifest
  if ($private_manifest | path exists) {
    $public | merge (open $private_manifest)
  } else {
    $public
  }
}

def crest-binary [] {
  let on_path = (which crest-browser | where type == external | get -o 0.path)
  if ($on_path | is-not-empty) {
    $on_path
  } else {
    let app_bin = ($env.CREST_APP_BIN? | default "/Applications/Crest.app/Contents/Helpers/crest-browser")
    if ($app_bin | path exists) { $app_bin } else { null }
  }
}

def claude-targets [] {
  if ($env.CLAUDE_CONFIG_DIR? | is-not-empty) {
    let dir = $env.CLAUDE_CONFIG_DIR
    [{ label: $"claude \(($dir | path basename)\)", env: { CLAUDE_CONFIG_DIR: $dir }, file: ($dir | path join ".claude.json") }]
  } else {
    let base = [{ label: "claude", env: { CLAUDE_CONFIG_DIR: null }, file: ((home) | path join ".claude.json") }]
    let profiles_root = ((home) | path join ".claude-profiles")
    let extras = if ($profiles_root | path exists) {
      ls -a $profiles_root
      | where type == dir
      | where {|row| not (($row.name | path basename) | str starts-with ".") }
      | sort-by name
      | each {|row|
        let name = ($row.name | path basename)
        { label: $"claude \(($name)\)", env: { CLAUDE_CONFIG_DIR: $row.name }, file: ($row.name | path join ".claude.json") }
      }
    } else {
      []
    }
    $base ++ $extras
  }
}

def normalize-claude-entry [entry: any] {
  if ($entry != null) and (($entry.type? | default "") == "stdio") and ("env" not-in $entry) {
    $entry | insert env {}
  } else {
    $entry
  }
}

def --wrapped try-run [...args: string] {
  let result = (^$args.0 ...($args | skip 1) | complete)
  if $result.exit_code != 0 {
    print $"agent-mcp: warning: ($args | str join ' ') failed: ($result.stderr | str trim)"
  }
}

def save-json [file: string, doc: record] {
  mkdir ($file | path dirname)
  $doc | to json --indent 2 | $"($in)\n" | save --force $file
}

def sync-claude [crest_bin: any] {
  if not (installed "claude") { return }
  let desired = if ($crest_bin != null) {
    (tracked) | upsert crest { type: "stdio", command: $crest_bin, args: ["mcp"], env: {} }
  } else {
    (tracked)
  }
  for target in (claude-targets) {
    let have = if ($target.file | path exists) {
      open $target.file | get -o mcpServers | default {}
    } else {
      {}
    }
    with-env $target.env {
      for server in ($desired | transpose name entry) {
        let existing = (normalize-claude-entry ($have | get -o $server.name))
        let wanted = (normalize-claude-entry $server.entry)
        if $existing == $wanted { continue }
        if $existing != null {
          print $"agent-mcp: replacing ($target.label) mcp server ($server.name)"
          try-run claude mcp remove -s user $server.name
        } else {
          print $"agent-mcp: adding ($target.label) mcp server ($server.name)"
        }
        try-run claude mcp add-json -s user $server.name ($wanted | to json -r)
      }
      if ($crest_bin == null) and ("crest" in $have) {
        print $"agent-mcp: removing ($target.label) mcp server crest"
        try-run claude mcp remove -s user crest
      }
    }
  }
}

def sync-mcp-servers-json [label: string, cmd: string, file: string, entry: any] {
  let exists = ($file | path exists)
  if (not (installed $cmd)) and (not $exists) { return }
  if (link-target $file) != null { return }
  if ($entry == null) and (not $exists) { return }
  let doc = if $exists { open $file } else { { mcpServers: {} } }
  let servers = ($doc.mcpServers? | default {})
  if $entry != null {
    if ($servers | get -o crest) == $entry { return }
    print $"agent-mcp: upserting ($label) mcp server crest"
    save-json $file ($doc | upsert mcpServers ($servers | upsert crest $entry))
  } else if ("crest" in $servers) {
    print $"agent-mcp: removing ($label) mcp server crest"
    save-json $file ($doc | upsert mcpServers ($servers | reject crest))
  }
}

def sync-opencode [crest_bin: any] {
  let file = ((home) | path join ".config" "opencode" "opencode.json")
  # Never write through a symlink into a tracked dotfiles overlay.
  if (link-target $file) != null { return }
  let exists = ($file | path exists)
  if (not (installed "opencode")) and (not $exists) { return }
  if ($crest_bin == null) and (not $exists) { return }
  let doc = if $exists {
    open $file
  } else {
    { "$schema": "https://opencode.ai/config.json", mcp: { servers: {} } }
  }
  let mcp_obj = ($doc.mcp? | default {})
  let servers = ($mcp_obj.servers? | default {})
  if $crest_bin != null {
    let entry = { command: [$crest_bin, "mcp"], type: "local" }
    if ($servers | get -o crest) == $entry { return }
    print "agent-mcp: upserting opencode mcp server crest"
    save-json $file ($doc | upsert mcp ($mcp_obj | upsert servers ($servers | upsert crest $entry)))
  } else if ("crest" in $servers) {
    print "agent-mcp: removing opencode mcp server crest"
    save-json $file ($doc | upsert mcp ($mcp_obj | upsert servers ($servers | reject crest)))
  }
}

# Remove any `[mcp_servers.crest]` or `[mcp_servers.crest.*]` table from TOML
# lines while keeping comments, blank lines, and ordering in all other tables.
def strip-toml-crest [lines: list<string>] {
  mut out = []
  mut skipping = false
  for line in $lines {
    if ($line =~ '^\s*\[mcp_servers\.crest(?:\.[^\]]+)?\]\s*(?:#.*)?$') {
      $skipping = true
      continue
    }
    if $skipping and ($line =~ '^\s*\[[^\]]+\]\s*(?:#.*)?$') {
      $skipping = false
    }
    if not $skipping {
      $out = ($out | append $line)
    }
  }
  $out
}

def upsert-toml-crest [raw: string, crest_bin: any] {
  let clean_lines = (strip-toml-crest ($raw | lines))
  if $crest_bin == null {
    let joined = ($clean_lines | str join "\n" | str trim --right)
    if ($joined | is-empty) { "" } else { $"($joined)\n" }
  } else {
    let body = ({ command: $crest_bin, args: ["mcp"] } | to toml | str trim)
    let block = ["[mcp_servers.crest]" $body]
    mut last_mcp_header = -1
    mut idx = 0
    for line in $clean_lines {
      if ($line =~ '^\s*\[mcp_servers\.[^\]]+\]\s*(?:#.*)?$') {
        $last_mcp_header = $idx
      }
      $idx = $idx + 1
    }
    let merged = if $last_mcp_header >= 0 {
      mut insert_at = ($clean_lines | length)
      mut scan = ($last_mcp_header + 1)
      while $scan < ($clean_lines | length) {
        if (($clean_lines | get $scan) =~ '^\s*\[[^\]]+\]\s*(?:#.*)?$') {
          $insert_at = $scan
          break
        }
        $scan = $scan + 1
      }
      let before = ($clean_lines | first $insert_at)
      let after = ($clean_lines | skip $insert_at)
      let sep_before = if ($before | is-not-empty) and ((($before | last) | str trim) != "") { [""] } else { [] }
      let sep_after = if ($after | is-not-empty) and ((($after | first) | str trim) != "") { [""] } else { [] }
      $before ++ $sep_before ++ $block ++ $sep_after ++ $after
    } else {
      let sep = if ($clean_lines | is-not-empty) and ((($clean_lines | last) | str trim) != "") { [""] } else { [] }
      $clean_lines ++ $sep ++ $block
    }
    $"($merged | str join "\n" | str trim --right)\n"
  }
}

def sync-codex [crest_bin: any] {
  let file = ((home) | path join ".codex" "config.toml")
  let exists = ($file | path exists)
  if (not (installed "codex")) and (not $exists) { return }
  if (link-target $file) != null { return }
  if ($crest_bin == null) and (not $exists) { return }
  let doc = if $exists { open $file } else { {} }
  let current = ($doc | get -o mcp_servers.crest)
  let desired = if ($crest_bin != null) { { command: $crest_bin, args: ["mcp"] } } else { null }
  if $current == $desired { return }
  let raw = if $exists { open --raw $file } else { "" }
  let next_raw = (upsert-toml-crest $raw $crest_bin)
  let parsed_crest = (if ($next_raw | str trim | is-empty) { {} } else { $next_raw | from toml } | get -o mcp_servers.crest)
  if $parsed_crest != $desired {
    print "agent-mcp: warning: codex config.toml validation failed for crest"
    return
  }
  print (if ($crest_bin != null) { "agent-mcp: upserting codex mcp server crest" } else { "agent-mcp: removing codex mcp server crest" })
  mkdir ($file | path dirname)
  $next_raw | save --force $file
}

def hermes-crest-record [crest_bin: string] {
  {
    command: $crest_bin
    args: ["mcp"]
    enabled: true
    trust: "untrusted"
    tools: {
      resources: false
      prompts: false
      exclude: ["delete_history"]
    }
  }
}

def hermes-crest-yaml [crest_bin: string] {
  let cmd_scalar = if ($crest_bin =~ '^[A-Za-z0-9_./-]+$') { $crest_bin } else { $crest_bin | to json }
  [
    "  crest:"
    $"    command: ($cmd_scalar)"
    "    args:"
    "      - mcp"
    "    enabled: true"
    "    trust: untrusted"
    "    tools:"
    "      resources: false"
    "      prompts: false"
    "      exclude:"
    "        - delete_history"
  ]
}

def upsert-yaml-crest [raw: string, crest_bin: any] {
  let lines = ($raw | lines)
  mut out = []
  mut in_mcp = false
  mut skipping_crest = false
  mut saw_mcp = false
  mut inserted = false

  for line in $lines {
    if ($line =~ '^mcp_servers:\s*\{\s*\}\s*$') {
      $saw_mcp = true
      if $crest_bin != null {
        $out = ($out | append "mcp_servers:" | append (hermes-crest-yaml $crest_bin))
        $inserted = true
      } else {
        $out = ($out | append "mcp_servers: {}")
      }
      continue
    }
    if ($line =~ '^mcp_servers:\s*$') {
      $saw_mcp = true
      $in_mcp = true
      $skipping_crest = false
      $out = ($out | append $line)
      continue
    }
    if $in_mcp {
      if ($line =~ '^\S') {
        if ($crest_bin != null) and (not $inserted) {
          $out = ($out | append (hermes-crest-yaml $crest_bin))
          $inserted = true
        }
        $in_mcp = false
        $skipping_crest = false
        $out = ($out | append $line)
        continue
      }
      if ($line =~ '^  crest:\s*$') {
        $skipping_crest = true
        continue
      }
      if $skipping_crest {
        if ($line =~ '^  [A-Za-z0-9_-]+:') {
          $skipping_crest = false
          $out = ($out | append $line)
        }
        continue
      }
    }
    $out = ($out | append $line)
  }

  if $in_mcp and ($crest_bin != null) and (not $inserted) {
    $out = ($out | append (hermes-crest-yaml $crest_bin))
    $inserted = true
  }
  if (not $saw_mcp) and ($crest_bin != null) {
    $out = ($out | append "mcp_servers:" | append (hermes-crest-yaml $crest_bin))
  }
  $"($out | str join "\n" | str trim --right)\n"
}

def hermes-config-files [] {
  let hermes_root = ($env.HERMES_HOME? | default ((home) | path join ".hermes"))
  let main_cfg = ($hermes_root | path join "config.yaml")
  let base = if ($main_cfg | path exists) or ((installed "hermes") and ($hermes_root | path exists)) {
    [{ label: "hermes", file: $main_cfg }]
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
      let cfg = ($row.name | path join "config.yaml")
      if ($cfg | path exists) {
        { label: $"hermes \(($row.name | path basename)\)", file: $cfg }
      } else {
        null
      }
    }
    | compact
  } else {
    []
  }
  $base ++ $extras
}

def sync-hermes [crest_bin: any] {
  for target in (hermes-config-files) {
    let exists = ($target.file | path exists)
    if (link-target $target.file) != null { continue }
    if ($crest_bin == null) and (not $exists) { continue }
    let doc = if $exists { open $target.file | default {} } else { {} }
    let current = ($doc | get -o mcp_servers.crest)
    let desired = if ($crest_bin != null) { hermes-crest-record $crest_bin } else { null }
    if $current == $desired { continue }
    let raw = if $exists { open --raw $target.file } else { "" }
    let next_raw = (upsert-yaml-crest $raw $crest_bin)
    let parsed_crest = (if ($next_raw | str trim | is-empty) { {} } else { $next_raw | from yaml | default {} } | get -o mcp_servers.crest)
    if $parsed_crest != $desired {
      print $"agent-mcp: warning: ($target.label) config.yaml validation failed for crest"
      continue
    }
    print (if ($crest_bin != null) { $"agent-mcp: upserting ($target.label) mcp server crest" } else { $"agent-mcp: removing ($target.label) mcp server crest" })
    mkdir ($target.file | path dirname)
    $next_raw | save --force $target.file
  }
}

def main [] {
  let crest_bin = (crest-binary)
  sync-claude $crest_bin
  sync-codex $crest_bin
  let agy_entry = if ($crest_bin != null) { { args: ["mcp"], command: $crest_bin, disabled: false } } else { null }
  sync-mcp-servers-json "antigravity" "agy" ((home) | path join ".gemini" "config" "mcp_config.json") $agy_entry
  sync-opencode $crest_bin
  sync-hermes $crest_bin
  let pi_entry = if ($crest_bin != null) { { command: $crest_bin, args: ["mcp"] } } else { null }
  sync-mcp-servers-json "pi" "pi" ((home) | path join ".pi" "agent" "mcp.json") $pi_entry
}
