# index-brain.nu --check end to end: the READ-ONLY ladder. The real script
# probes every layer, skips the index legs, runs the three smokes and answers
# one verdict — and it never repairs and never indexes: those lines are absent
# by contract, whatever the ladder's outcome. Exit 0 is a green ladder, exit 1
# is a blocked or failing one, and the printed verdict matches the code.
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
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'index-brain.nu')

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --check } | complete
}

let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"--check must answer, never error: ($run.stderr)"
let lines: Lines = ($run.stdout | lines)
assert (($lines | first) | str starts-with '== index-brain ') 'the header names the verb'
assert (($lines | first) | str contains 'mode CHECK (read-only) ==') '--check pins the read-only mode'
assert (not ($run.stdout | str contains 'repairing:')) 'a check never repairs'
assert (not ($run.stdout | str contains '📚 indexing')) 'a check never indexes'
assert (($run.exit_code in [0 1])) 'the check answers 0 (green) or 1 (blocked/failed)'
if $run.exit_code == 0 {
    assert ($run.stdout | str contains '⏭️  index legs skipped in --check mode') 'the index legs are named as skipped'
    assert ($run.stdout | str contains '✅ brain rebuilt — ladder green, index fresh, smokes green') 'a green check prints the verdict'
} else {
    assert ((($run.stdout | str contains '🛑 ladder blocked at') or ($run.stdout | str contains '🛑 FAIL —'))) 'a failed check names the block or the failing leg'
}
print $"scripts/index-brain ok — read-only ladder walked, verdict matches exit ($run.exit_code), no repair and no indexing"
