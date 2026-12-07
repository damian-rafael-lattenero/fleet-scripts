# ram-clean.nu --trend end to end: the READ-ONLY mode reads the leak ledger,
# prints the time series (or the honest "not enough rows" line) and exits
# BEFORE any plan, clean or snapshot write. The ledger's hash survives.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type HashText = string
type Count = int
type LedgerPath = string
type Lines = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'ram-clean.nu')
const LEDGER: LedgerPath = '/Users/lattenero/Library/Logs/ram-snapshots.jsonl'

def fire []: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT --trend } | complete
}

let before: HashText = (if ($LEDGER | path exists) { open --raw $LEDGER | hash sha256 } else { 'absent' })
let run: Run = (fire)
assert equal ($run.stderr | str trim) '' $"the trend must not error: ($run.stderr)"
assert equal $run.exit_code 0 'a read-only trend exits 0'
let lines: Lines = ($run.stdout | lines)
assert (($lines | first) | str starts-with '== ram-clean ') 'the header names the verb'
assert (($lines | first) | str contains 'clean=false trend=true ==') 'trend mode never asks for a clean'
assert ((($run.stdout | str contains 'not enough ledger rows yet') or ($run.stdout | str contains '== trend — last'))) 'a ledger read answers trend rows or the honest empty line'
assert (not ($run.stdout | str contains '== top 10 memory citizens')) 'the trend exits before the plan'
assert (not ($run.stdout | str contains 'plan only')) 'the trend exits before the plan'
let after: HashText = (if ($LEDGER | path exists) { open --raw $LEDGER | hash sha256 } else { 'absent' })
assert equal $after $before '--trend writes no snapshot: the ledger hash survives'
print 'scripts/ram-clean ok — trend read-only, no snapshot written, exits before the plan'
