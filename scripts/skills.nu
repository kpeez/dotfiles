#!/usr/bin/env nu
# Keep the global agent skills that the skills CLI (`npx skills add -g`)
# installs in step with agent-config/skills.json, and link terminal-browser's
# bundled skills through mise's `latest` path when terminal-browser is present.
# The skills CLI lock file holds timestamps and hashes that change on every
# install, so the repository keeps only names and sources.

const root = path self ..
const manifest = path self ../agent-config/skills.json
const private_manifest = path self ../private/agent-config/skills.json
const agents_table = path self ../agent-config/agents.json

def home [] { $env.HOME }

def expand-home [p: string] {
  if ($p | str starts-with "~") { (home) | path join ($p | str substring 2..) } else { $p }
}

def installed [command: string] {
  which $command | where type == external | is-not-empty
}

def link-target [p: string] {
  let r = (^readlink $p | complete)
  if $r.exit_code == 0 { $r.stdout | str trim } else { null }
}

def lock-path [] {
  if ($env.XDG_STATE_HOME? | is-not-empty) {
    $env.XDG_STATE_HOME | path join skills .skill-lock.json
  } else {
    (home) | path join .agents .skill-lock.json
  }
}

def locked [extra: list<path> = []] {
  [(lock-path)] ++ $extra
  | where {|lock| $lock | path exists }
  | each {|lock| open --raw $lock | from json | get skills | transpose name entry }
  | flatten | uniq-by name
}

# Each installed agent that receives skills through the skills CLI.
def skills-agents [] {
  open $agents_table | transpose agent spec
  | where {|a| (installed $a.spec.command) and ("skills_agent" in $a.spec) }
  | each {|a|
    {
      agent: $a.agent
      skills_agent: $a.spec.skills_agent
      skills_dir: (expand-home ($a.spec.skills_dir? | default $"~/.($a.agent)/skills"))
    }
  }
}

def public-listed [] {
  open $manifest | get -o skills | default {}
}

def private-listed [] {
  if ($private_manifest | path exists) {
    open $private_manifest | get -o skills | default {}
  } else {
    {}
  }
}

# A host's private overlay can add skills the public repo must not name.
# Private entries merge on top of the public list and win on conflict.
def listed [] {
  (public-listed) | merge (private-listed) | transpose name source
}

# A tree URL keeps the branch that a lock entry was installed from.
def source-of [entry: record] {
  if $entry.sourceType == github and ($entry.ref? | is-not-empty) {
    [https://github.com $entry.source tree $entry.ref ($entry.skillPath | path dirname)]
    | where {|part| $part != "" } | str join /
  } else {
    $entry.source
  }
}

def unrecorded [extra: list<path> = []] {
  let names = (listed | get name)
  locked $extra | where name not-in $names
}

def skill-missing [name: string, have: list<string>, agents: list<record>] {
  let shared = ((home) | path join ".agents" "skills" $name)
  ($name not-in $have) or (not ($shared | path exists)) or ($agents | any {|a| not (($a.skills_dir | path join $name) | path exists) })
}

# `terminal-browser setup` resolves symlinks via current_exe(), which pins a
# version folder that breaks after `mise upgrade` and `mise prune`. Point each
# client's skill link at `installs/.../latest/skills/...` instead.
def sync-terminal-browser [] {
  let mise_data = ($env.MISE_DATA_DIR? | default ((home) | path join ".local" "share" "mise"))
  let tb_skills = ($mise_data | path join "installs" "github-zenbu-labs-terminal-browser" "latest" "skills")
  let tb_present = ($tb_skills | path exists) and ((installed "terminal-browser") or (($mise_data | path join "shims" "terminal-browser") | path exists))
  let any_agent = (open $agents_table | values | any {|spec| installed $spec.command })
  let rows = [
    {
      link: ((home) | path join ".agents" "skills" "terminal-browser")
      source: ($tb_skills | path join "default" "terminal-browser")
      active: ($tb_present and $any_agent)
    }
    {
      link: ((home) | path join ".claude" "skills" "terminal-browser")
      source: ($tb_skills | path join "default" "terminal-browser")
      active: ($tb_present and (installed "claude"))
    }
    {
      link: ((home) | path join ".codex" "skills" "terminal-browser")
      source: ($tb_skills | path join "codex" "terminal-browser")
      active: ($tb_present and (installed "codex"))
    }
  ]

  for row in $rows {
    let current = (link-target $row.link)
    if $row.active and ($row.source | path exists) {
      if $current == $row.source { continue }
      if (not ($row.link | path exists --no-symlink)) or ($current != null and ($current | str contains "terminal-browser")) {
        mkdir ($row.link | path dirname)
        ^ln -sfn $row.source $row.link
        print $"skills: linked ($row.link)"
      } else {
        print -e $"skills: ($row.link) exists and is not a terminal-browser link; left alone"
      }
    } else if ($current != null and ($current | str contains "github-zenbu-labs-terminal-browser")) {
      rm $row.link
      print $"skills: removed ($row.link)"
    }
  }
}

# Install each listed skill that is missing from the lock or from an installed
# agent's skills folder, then refresh terminal-browser skill links.
def main [] {
  sync-terminal-browser
  let have = (locked | get name)
  let agents = (skills-agents)
  if ($agents | is-empty) { return }
  let agent_flags = ($agents | each {|a| [--agent $a.skills_agent] } | flatten)
  let missing = (listed | where {|s| skill-missing $s.name $have $agents })
  for skill in $missing {
    print $"skills: installing ($skill.name) from ($skill.source)"
    ^npx --yes skills add $skill.source --skill $skill.name --global ...$agent_flags --yes
  }
}

# Merge unrecorded lock entries into the public manifest. Private skills stay
# in private/agent-config/skills.json and are never copied into the public file.
def record-merge [locks: list<path>] {
  let new = (unrecorded $locks | each {|row| { name: $row.name, source: (source-of $row.entry) } })
  if ($new | is-empty) { return $new }
  let doc = (open $manifest)
  let base = (public-listed | transpose name source)
  let skills = ($base ++ $new | sort-by name | reduce --fold {} {|row, acc| $acc | insert $row.name $row.source })
  let updated = ($doc | update skills $skills)
  if ($updated != $doc) {
    $updated | to json --indent 2 | $"($in)\n" | save --force $manifest
  }
  $new
}

# Add each skill in this host's lock, or in the given lock files, that the
# manifest does not list.
def "main record" [...locks: path] {
  let new = (record-merge $locks)
  if ($new | is-empty) { return }
  print $"skills: recorded ($new | length): ($new | get name | str join ', ')"
}

# Record, then commit the manifest locally when a new skill was recorded. The
# push happens on the next `mise run sync`.
def "main record-commit" [...locks: path] {
  let new = (record-merge $locks)
  if ($new | is-empty) { return }
  ^git -C $root add ($root | path join agent-config/skills.json)
  ^git -C $root commit -q -m "chore(agent-config): record agent skills" -- agent-config/skills.json
  print $"skills: committed agent-config/skills.json \(($new | get name | str join ', ')\)"
}

# Fail when the lock holds a skill that neither the public nor private manifest lists.
def "main check" [] {
  let new = (unrecorded | get name)
  if ($new | is-not-empty) {
    error make --unspanned { msg: $"not in agent-config/skills.json \(or private/agent-config/skills.json\): ($new | str join ', ')" }
  }
}
