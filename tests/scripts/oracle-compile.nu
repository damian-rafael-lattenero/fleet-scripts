# oracle-compile.nu — the hook end to end: an off-duty file is silent, a
# broken Haskell file is SPOKEN (additionalContext on stdout plus one ledger
# row), and the cooldown keeps the immediate rerun silent. The Kotlin leg's
# real compile is too slow for a suite; its pure laws live in the hook's own
# selftest and its live receipt was U9's on-device run (ScratchOracle.kt).
# kind: e2e
use std/assert
# The hook fires for real below; keep its trace out of the owner's live log.
$env.ZCODE_TRACE = '0'
# run-capped is the deadline law itself (29/11), homed in nushell-fp's
# async.nu — the unit pin imports it from there.
use /Users/lattenero/Scripts/nushell-fp/mods/async.nu 'run-capped'

type ProcessResult = record<exit_code: int, stdout: string, stderr: string>
type MaybeProcess = oneof<ProcessResult, nothing>
type ScriptPath = string
type LedgerPath = string
type PayloadText = string
type FilePath = string
type Text = string
type Count = int
type OracleOutput = record<additionalContext: string>
# boundary: oracle-compile hook stdout is untrusted process output; parsed into OracleAnswer immediately.
type OracleAnswer = record<hookSpecificOutput: OracleOutput>

# The repo copy, found from this test's own directory (tests/scripts →
# scripts/hooks): the suite always judges what the branch ships.
let SCRIPT: ScriptPath = ($env.FILE_PWD | path dirname | path dirname | path join 'scripts' 'hooks' 'oracle-compile.nu')
const LEDGER: LedgerPath = '/Users/lattenero/.zcode/hooks/state/oracles.tsv'

# The payload rides the child's stdin (the KB's verified shape: nu --stdin +
# a pipe; without --stdin, $in is nothing inside main).
def fire [payload: PayloadText]: nothing -> ProcessResult {
    let file: FilePath = ('/tmp/oracle-in-' + (random uuid) + '.json')
    $payload | save -f $file
    let raw: PayloadText = (open --raw $file)
    rm $file
    let run: ProcessResult = (do { $raw | ^nu --stdin $SCRIPT } | complete)
    $run
}

def ledger-count []: nothing -> Count {
    if not ($LEDGER | path exists) { return 0 }
    open --raw $LEDGER | lines | length
}

# 1. OFF DUTY: a .ts file exits 0 in silence and touches no ledger row.
let before: Count = (ledger-count)
let off: ProcessResult = (fire '{tool_name: "Write", tool_input: {file_path: "/tmp/whatever.ts"}}')
assert equal $off.exit_code 0 'an off-duty extension is silent'
assert equal ($off.stdout | str trim) '' 'an off-duty run prints nothing'
assert equal (ledger-count) $before 'an off-duty run writes no ledger row'

# 2. SPOKEN: a broken Haskell file, written fresh each run.
let broken: FilePath = ('/tmp/oracle-broken-' + (random uuid) + '.hs')
'module Broken where
x :: Int
x = "not an int"' | save -f $broken
let spoken: ProcessResult = (fire $'{tool_name: "Write", tool_input: {file_path: "($broken)"}}')
assert equal $spoken.exit_code 0 'the oracle is advisory: it always exits 0'
let spokenAnswer: OracleAnswer = ($spoken.stdout | from json)
let ctx: Text = $spokenAnswer.hookSpecificOutput.additionalContext
assert ($ctx | str contains 'does not compile') 'the advisory names the failure'
assert ($ctx | str contains 'oracle-hs') 'the advisory names the leg'
assert ((ledger-count) > $before) 'a spoken run lands a ledger row'

# 3. COOLDOWN: the immediate rerun of the same file stays silent and adds no
# ledger row — one judgment per file per cooldown.
let afterSpoken: Count = (ledger-count)
let again: ProcessResult = (fire $'{tool_name: "Write", tool_input: {file_path: "($broken)"}}')
assert equal ($again.stdout | str trim) '' 'the cooldown keeps the rerun silent'
assert equal (ledger-count) $afterSpoken 'the rerun adds no ledger row'
rm $broken

# 4. THE NU LEG: a broken .nu file is spoken with located errors — and the
#    immediate rerun SPEAKS AGAIN: the nu leg has no cooldown, a fix-edit
#    changed the content and must be re-judged every time.
let brokenNu: FilePath = ('/tmp/oracle-broken-' + (random uuid) + '.nu')
('print (1 ' + '+ )' + "\n" + 'open --z' + 'zz') | save -f $brokenNu
let nuSpoken: ProcessResult = (fire $'{tool_name: "Write", tool_input: {file_path: "($brokenNu)"}}')
assert equal $nuSpoken.exit_code 0 'the nu oracle is advisory too: exit 0'
let nuSpokenAnswer: OracleAnswer = ($nuSpoken.stdout | from json)
let nuCtx: Text = $nuSpokenAnswer.hookSpecificOutput.additionalContext
assert ($nuCtx | str contains 'oracle-nu') 'the advisory names the leg'
assert ($nuCtx | str contains 'does not parse') 'the nu advisory names the parse failure'
assert ($nuCtx | str contains 'line 1') 'the errors carry locations'
let afterNu: Count = (ledger-count)
let nuAgain: ProcessResult = (fire $'{tool_name: "Write", tool_input: {file_path: "($brokenNu)"}}')
let nuAgainAnswer: OracleAnswer = ($nuAgain.stdout | from json)
let nuCtx2: Text = $nuAgainAnswer.hookSpecificOutput.additionalContext
assert ($nuCtx2 | str contains 'does not parse') 'the nu leg judges every write: no cooldown'
assert equal ((ledger-count) - $afterNu) 1 'the rerun still lands exactly one row'
rm $brokenNu

# 5. THE DEADLINE IS REAL: run-capped kills a leg that overruns its budget —
#    nothing is mailed and the caller's null IS the timeout; a leg inside the
#    budget mails its value (the old shape relabeled a slow failure only
#    AFTER complete had blocked past any bound — measured 29/11).
let slow: MaybeProcess = (run-capped 200ms {|| sleep 1sec; {exit_code: 0, stdout: 'late', stderr: ''}})
assert equal $slow null 'an overrun leg answers nothing: the deadline is real'
let fast: ProcessResult = (run-capped 30sec {|| {exit_code: 0, stdout: 'in time', stderr: ''}})
assert equal $fast.stdout 'in time' 'a leg inside the budget mails its process record'

print 'oracle-compile test: off duty silent, broken spoken, cooldown honored, nu uncooled'
