#!/opt/homebrew/bin/nu
# close-inactive.nu — reset the front Ghostty window: close every tab whose
# shell is parked at its prompt (the current one included) and open one fresh
# clean tab at home. The verdict is the foreground process Ghostty reports: a
# shell carrying the shell-integration marker is idle; a command, a TUI or a
# script runner is work and stays open.
#
#   fleet close-inactive            # reset: idle tabs close, one clean tab opens
#   fleet close-inactive --dry-run  # print the verdicts, touch nothing
#
# aliases: strict
use ../lib/close-inactive.nu *

export type OsascriptRun = record<exit_code: int, stdout: string, stderr: string>
export type Count = int
export type Csv = string
export type ClosedText = string
# boundary: osascript's JSON is untrusted text, read once here before the pure classifiers re-check it.
export type RawSnapshot = any

# The front window's snapshot over the scripting edge; no window answers an
# empty snapshot. A scripting failure is reported and exits.
def snapshot []: nothing -> Snapshot {
    let r: OsascriptRun = (^/usr/bin/osascript -l JavaScript -e (enum-script) | complete)
    if $r.exit_code != 0 {
        print -e $"⛔ Ghostty scripting failed: ($r.stderr | str trim)"
        exit 1
    }
    let raw: RawSnapshot = (try { $r.stdout | from json } catch { {window: '', tabs: []} })
    let snap: Snapshot = {window: ($raw.window | default ''), tabs: ($raw.tabs | default [])}
    $snap
}

# The foreground command line of every terminal in the snapshot: one ps call
# for all pids, typed rows out.
def procs-of [snap: Snapshot]: nothing -> Procs {
    let pids: Pids = (
        $snap.tabs
        | each {|tab| $tab.terminals | each {|t| $t.pid} }
        | flatten
        | where {|p| $p > 0}
        | uniq
    )
    if ($pids | is-empty) { return [] }
    let csv: Csv = ($pids | each {|p| $p | into string} | str join ',')
    let r: OsascriptRun = (^/bin/ps -ww -p $csv -o 'pid=,args=' | complete)
    if $r.exit_code != 0 {
        print -e $"⛔ ps failed: ($r.stderr | str trim)"
        exit 1
    }
    parse-procs $r.stdout
}

# Reset the front window: close every idle tab and open one fresh clean tab;
# --dry-run prints the verdicts and touches nothing.
def main [--dry-run]: nothing -> nothing {
    let snap: Snapshot = (snapshot)
    if ($snap.tabs | is-empty) {
        print 'no Ghostty window or tabs'
        return
    }
    if not (safe-id? $snap.window) {
        print -e '⛔ the window id cannot enter the AppleScript'
        exit 1
    }
    let procs: Procs = (procs-of $snap)
    let verdicts: TabVerdicts = (classify-tabs $snap.tabs $procs)
    let idle: TabIds = (idle-ids $verdicts)
    let n: Count = ($idle | length)
    let running: Count = ($verdicts | where {|v| $v.state == 'busy'} | length)
    if $dry_run {
        $env.config.table.mode = 'thin'
        print ($verdicts | select index name state | table)
        print $"dry run: ($n) idle to close · ($running) running kept · one clean tab will open"
        return
    }
    if $n == 0 {
        print $"no inactive tabs — ($running) running kept · nothing done"
        return
    }
    let home: CwdText = ($env.HOME? | default $nu.home-dir)
    let script: ScriptText = (reset-script $snap.window $idle $home)
    let r: OsascriptRun = (^/usr/bin/osascript -e $script | complete)
    if $r.exit_code != 0 {
        print -e $"⛔ reset failed: ($r.stderr | str trim)"
        exit 1
    }
    let closed: ClosedText = ($r.stdout | str trim)
    print $"opened one clean tab and closed ($closed) idle tabs — ($running) running kept"
}
