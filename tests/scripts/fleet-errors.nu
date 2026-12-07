# fleet-errors.nu end to end, read-only: the real script tails the fleet logs,
# prints its header, and answers one of the three honest outcomes — no errors
# at all, errors but none fresh (exit 0), or fresh errors (exit 1). The window
# is pinned to 1min/20 lines so the contract is exact.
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
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'fleet-errors.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --since 1min --tail 20 } | complete
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the triage must not error: ($run.stderr)"
let plain: Text = ($run.stdout | ansi strip)
let lines: Lines = ($plain | lines)
assert equal ($lines | first) '== fleet errors — last 20 lines per log, fresh = within 1min ==' 'the header names the window and the tail'
assert ($run.exit_code in [0 1]) 'the triage exits 0 (quiet) or 1 (fresh errors)'
if $run.exit_code == 0 {
    assert ((($plain | str contains 'no errors found in any fleet log') or ($plain | str contains 'fresh errors in the window: 0'))) 'a quiet run says no errors or zero fresh'
} else {
    assert (($plain | str contains 'fresh errors in the window: ')) 'a convicting run prints the fresh count'
    let line: Text = ($lines | where {|l| $l | str starts-with 'fresh errors in the window: '} | first)
    let fresh: Count = ($line | str replace 'fresh errors in the window: ' '' | into int)
    assert ($fresh > 0) 'exit 1 means at least one fresh error'
}
print $"scripts/fleet-errors ok — header pinned, exit ($run.exit_code) matches the fresh-error verdict"
