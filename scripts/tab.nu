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
#   fleet tab await <label> [--timeout 30sec] [--max 10min] [--json]
#                                        # wait for run.status without a sleep:
#                                        # budgets double from --timeout until
#                                        # --max; exits with the run's own code
#   fleet tab close <label>              # close the tab(s) titled with the label

use ../lib/tab.nu *
use ../lib/file-event.nu *
use ../lib/log.nu [log-step]

# complete's answer: stdout, stderr and the exit code as one concrete row.
type OsascriptRun = record<exit_code: int, stdout: string, stderr: string>
type Flag = bool
type CountText = string
type LogText = string
type StaleRuns = list<path>
type Retention = duration

# Runs older than this leave the way they came: a sweep on every launch.
const RETENTION: Retention = 7day

def usage []: nothing -> nothing {
    print 'fleet tab <label> "<command>"   — run it in its own Ghostty tab'
    print 'fleet tab read <label> [--tail N] [--raw]'
    print 'fleet tab status <label> [--json]'
    print 'fleet tab await <label> [--timeout 30sec] [--max 10min] [--json]'
    print 'fleet tab close <label>'
}

# The run directories past retention, or none when the store does not exist.
def stale-runs []: nothing -> StaleRuns {
    if not ($BASE | path exists) { return [] }
    ls $BASE | where {|{$modified}| ((date now) - $modified) > $RETENTION } | get name
}

# The run edge: validate, never overwrite a live run, record the command, open
# the tab, and prove the runner started before answering.
def run-in-tab [label: LabelText, command: ScriptText, cwd: CwdText]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let p: RunPaths = (paths-for $parsed.value)
    mkdir $p.dir
    let oldpid: Pid = (if ($p.pid | path exists) { try { open --raw $p.pid | str trim | into int } catch { 0 } } else { 0 })
    if ($oldpid > 0) and ((^kill -0 $oldpid | complete | get exit_code) == 0) {
        print -e $"⛔ ($label) is still running, pid ($oldpid) — `fleet tab status ($label)`, or close it first"
        exit 1
    }
    let stale: StaleRuns = (stale-runs)
    if not ($stale | is-empty) { rm --recursive --force ...$stale }
    log-step $"tab ($parsed.value): writing command and env files"
    rm --force $p.status $p.pid $p.started $p.log $p.env
    $command | save --force $p.cmd
    (env-record $env | reduce --fold {} {|pair, acc| $acc | upsert $pair.key $pair.value}) | to json | save --force $p.env
    ^chmod 600 $p.cmd $p.env
    let where: CwdText = (if ($cwd | is-empty) { $env.PWD | into string } else { $cwd | path expand | into string })
    let script: ScriptText = (apple-script $parsed.value $where (input-line $parsed.value))
    let {exit_code: $code, stderr: $err}: OsascriptRun = (^/usr/bin/osascript -e $script | complete)
    if $code != 0 {
        print -e $"⛔ osascript failed: ($err | str trim)"
        exit 1
    }
    if not (await-created $p.started 2sec) {
        print -e $"⛔ no runner started for ($label) — is Ghostty running?"
        exit 1
    }
    print $"tab ($label) — log ($p.log)"
    print $"check: fleet tab status ($label) · fleet tab read ($label)"
}

# The log, control codes stripped by default: ANSI is an injection vector.
def read-log [label: LabelText, tail: TailCount, raw: Flag]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let p: RunPaths = (paths-for $parsed.value)
    if not ($p.log | path exists) { print -e $"⛔ no log for ($label)"; exit 1 }
    let text: LogText = (tail-lines (open --raw $p.log | lines) $tail | str join (char nl))
    if $raw { print $text } else { print (strip-control $text) }
}

# The outcome as one value — status, pid liveness and the started marker folded
# by the pure classifier, shared by `status` and `await`.
def run-state [p: RunPaths]: nothing -> RunState {
    let status: StatusText = (if ($p.status | path exists) { open --raw $p.status } else { '' })
    let pid: Pid = (if ($p.pid | path exists) { try { open --raw $p.pid | str trim | into int } catch { 0 } } else { 0 })
    let alive: AliveFlag = (if ($pid > 0) { (^kill -0 $pid | complete | get exit_code) == 0 } else { false })
    (status-of $status $pid $alive ($p.started | path exists))
}

# The outcome as one line — or the tagged record with --json.
def show-status [label: LabelText, json: Flag]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let s: RunState = (run-state (paths-for $parsed.value))
    if $json { print ($s | to json -r) } else { print (state-line $s) }
}

# Wait for a launched run to finish, with no sleep: the completion event is the
# runner's own run.status file, each attempt is watch + job recv --timeout, and
# the attempt budgets double from --timeout until --max. A lost run fails at
# once instead of spending the budget. Exits with the run's own code.
def "main await" [label: LabelText, --timeout: Budget = 30sec, --max: Budget = 10min, --json]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let p: RunPaths = (paths-for $parsed.value)
    let now: RunState = (run-state $p)
    if $now.state == 'lost' {
        print -e $"⛔ ($label) started and never wrote a status — `fleet tab read ($label)`"
        exit 1
    }
    if $now.state == 'none' {
        print -e $"⛔ no run titled ($label)"
        exit 1
    }
    log-step $"await ($label): base ($timeout), cap ($max)"
    let done: EventFlag = (if $now.state == 'exited' { true } else { await-created-by-backoff $p.status $timeout $max })
    if not $done {
        print -e $"⛔ ($label) did not finish: no run.status after a ($timeout) first budget, ($max) cap — `fleet tab status ($label)`"
        exit 1
    }
    let s: RunState = (run-state $p)
    if $json { print ($s | to json -r) } else { print (state-line $s) }
    if $s.state != 'exited' { exit 1 }
    exit $s.code
}

# Close the tabs titled with the label — never the run files (the evidence stays).
def close-tab [label: LabelText]: nothing -> nothing {
    let parsed: LabelVerdict = (parse-label $label)
    if not $parsed.ok { print -e $"⛔ ($parsed.error)"; exit 1 }
    let {exit_code: $code, stderr: $err, stdout: $stdout}: OsascriptRun = (^/usr/bin/osascript -e (close-script $parsed.value) | complete)
    if $code != 0 {
        print -e $"⛔ osascript failed: ($err | str trim)"
        exit 1
    }
    let n: CountText = ($stdout | str trim)
    print $"closed ($n) tabs titled ($parsed.value)"
}

def main [label?: LabelText, command?: ScriptText, --cwd: CwdText = '']: nothing -> nothing {
    if (($label | is-empty) or ($command | is-empty)) { usage; return }
    run-in-tab $label $command $cwd
}

def "main run" [label: LabelText, command: ScriptText, --cwd: CwdText = '']: nothing -> nothing {
    run-in-tab $label $command $cwd
}

def "main read" [label: LabelText, --tail: TailCount = 80, --raw]: nothing -> nothing {
    read-log $label $tail $raw
}

def "main status" [label: LabelText, --json]: nothing -> nothing {
    show-status $label $json
}

def "main close" [label: LabelText]: nothing -> nothing {
    close-tab $label
}
