#!/opt/homebrew/bin/nu
# tab.nu — a run in its own Ghostty tab, outside ZCode's process tree.
#
# The 2-minute law (owner 2026-12-05): a command that may exceed the Bash
# tool's 120 s budget never runs inside ZCode — a hang or restart kills the
# tool's child tree and the work is lost. `fleet tab` hands the command to a
# Ghostty tab (cwd = the caller's; the command in command.txt) and returns in
# under a second. The tab is titled <label>; results land in
# ~/.fleet/tabs/<label>/ (run.log, run.status, run.pid).
#
# The label is the only string that reaches AppleScript, so it is validated
# once. The run's command never enters the AppleScript: the tab types the
# runner, which reads command.txt.
#
# Usage:
#   fleet tab <label> "<command>"        # run it in a new titled tab
#   fleet tab run <label> "<command>"    # the same, explicit
#   fleet tab read <label> [--tail N]    # the log, control codes stripped
#   fleet tab status <label> [--json]    # exited <code> <secs> | running | lost | none
#   fleet tab close <label>              # close the tab(s) titled with the label
use ../lib/tab.nu *
use ../nushell-fp/mods/wait.nu wait-until

# complete's answer: stdout, stderr and the exit code as one concrete row.
type OsascriptRun = record<exit_code: int, stdout: string, stderr: string>

# Runs older than this leave the way they came: a sweep on every launch.
const RETENTION: duration = 7day

def usage []: nothing -> nothing {
    print 'fleet tab <label> "<command>"   — run it in its own Ghostty tab'
    print 'fleet tab read <label> [--tail N] [--raw]'
    print 'fleet tab status <label> [--json]'
    print 'fleet tab close <label>'
}

# The run directories past retention, or none when the store does not exist.
def stale-runs []: nothing -> list<path> {
    if not ($BASE | path exists) { return [] }
    ls $BASE | where {|d| ((date now) - $d.modified) > $RETENTION } | get name
}

# The run edge: validate, never overwrite a live run, record the command, open
# the tab, and prove the runner started before answering.
def run-in-tab [label: string, command: string, cwd: string]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let p: RunPaths = (paths-for $parsed.value)
    mkdir $p.dir
    let oldpid: int = (if ($p.pid | path exists) { try { open --raw $p.pid | str trim | into int } catch { 0 } } else { 0 })
    if ($oldpid > 0) and ((^kill -0 $oldpid | complete | get exit_code) == 0) {
        print -e $"⛔ ($label) is still running, pid ($oldpid) — `fleet tab status ($label)`, or close it first"
        exit 1
    }
    let stale: list<path> = (stale-runs)
    if not ($stale | is-empty) { rm --recursive --force ...$stale }
    rm --force $p.status $p.pid $p.started $p.log $p.env
    $command | save --force $p.cmd
    (env-record $env | reduce --fold {} {|pair, acc| $acc | upsert $pair.key $pair.value}) | to json | save --force $p.env
    ^chmod 600 $p.cmd $p.env
    let where: string = (if ($cwd | is-empty) { $env.PWD | into string } else { $cwd | path expand | into string })
    let script: string = (apple-script $parsed.value $where (input-line $parsed.value))
    let osa: OsascriptRun = (^/usr/bin/osascript -e $script | complete)
    if $osa.exit_code != 0 {
        print -e $"⛔ osascript failed: ($osa.stderr | str trim)"
        exit 1
    }
    if not (wait-until 2sec {|| $p.started | path exists } --interval 100ms) {
        print -e $"⛔ no runner started for ($label) — is Ghostty running?"
        exit 1
    }
    print $"tab ($label) — log ($p.log)"
    print $"check: fleet tab status ($label) · fleet tab read ($label)"
}

# The log, control codes stripped by default: ANSI is an injection vector.
def read-log [label: string, tail: int, raw: bool]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let p: RunPaths = (paths-for $parsed.value)
    if not ($p.log | path exists) { print -e $"⛔ no log for ($label)"; exit 1 }
    let text: string = (tail-lines (open --raw $p.log | lines) $tail | str join (char nl))
    if $raw { print $text } else { print (strip-control $text) }
}

# The outcome as one line — or the tagged record with --json.
def show-status [label: string, json: bool]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let p: RunPaths = (paths-for $parsed.value)
    let status: string = (if ($p.status | path exists) { open --raw $p.status } else { '' })
    let pid: int = (if ($p.pid | path exists) { try { open --raw $p.pid | str trim | into int } catch { 0 } } else { 0 })
    let alive: bool = (if ($pid > 0) { (^kill -0 $pid | complete | get exit_code) == 0 } else { false })
    let s: RunState = (status-of $status $pid $alive ($p.started | path exists))
    if $json { print ($s | to json -r) } else { print (state-line $s) }
}

# Close the tabs titled with the label — never the run files (the evidence stays).
def close-tab [label: string]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let r: OsascriptRun = (^/usr/bin/osascript -e (close-script $parsed.value) | complete)
    if $r.exit_code != 0 {
        print -e $"⛔ osascript failed: ($r.stderr | str trim)"
        exit 1
    }
    let n: string = ($r.stdout | str trim)
    print $"closed ($n) tabs titled ($parsed.value)"
}

def main [label?: string, command?: string, --cwd: string = '']: nothing -> nothing {
    if (($label | is-empty) or ($command | is-empty)) { usage; return }
    run-in-tab $label $command $cwd
}

def "main run" [label: string, command: string, --cwd: string = '']: nothing -> nothing {
    run-in-tab $label $command $cwd
}

def "main read" [label: string, --tail: int = 80, --raw]: nothing -> nothing {
    read-log $label $tail $raw
}

def "main status" [label: string, --json]: nothing -> nothing {
    show-status $label $json
}

def "main close" [label: string]: nothing -> nothing {
    close-tab $label
}
