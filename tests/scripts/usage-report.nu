# usage-report.nu end to end: the real script reads the agent store (one
# readonly sqlite scan) plus the history and palette files, and answers the
# ranked table with its all-time honesty lines. Its contract is the header and
# the two footnotes; an empty store answers exit 1 with the named error, never
# a raw raise.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Lines = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'usage-report.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT } | complete
}

let run: Run = (fire)
let plain: Text = ($run.stdout | ansi strip)
let lines: Lines = ($plain | lines)
if $run.exit_code == 0 {
    assert equal ($lines | first) '== fleet usage — last 14 days (agent), all time (terminal, phone) ==' 'the header names both windows'
    assert ($plain | str contains 'auto = a LaunchAgent already runs it') 'the auto footnote'
    assert ($plain | str contains 'terminal and phone carry NO dates') 'the no-dates footnote'
    assert (($lines | any {|l| $l =~ '│\s+name\s+│'})) 'the ranked table has its name column'
} else {
    assert equal $run.exit_code 1 'an unreadable store is exit 1, not a crash'
    assert ($run.stderr | str contains '✗ usage-report:') 'the failure is named, never raised raw'
}
print $"scripts/usage-report ok — readonly store report, exit ($run.exit_code) with the matching contract"
