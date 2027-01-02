# oracle-compile.nu — the hook end to end: an off-duty file is silent, a
# broken Haskell file is SPOKEN (additionalContext on stdout plus one ledger
# row), and the cooldown keeps the immediate rerun silent. The Kotlin leg's
# real compile is too slow for a suite; its pure laws live in the hook's own
# selftest and its live receipt was U9's on-device run (ScratchOracle.kt).
# kind: e2e
# kind: unit
use std/assert
# The hook fires for real below; keep its trace out of the owner's live log.
$env.ZCODE_TRACE = '0'
# run-capped is the deadline law itself (29/11), homed in nushell-fp's
# async.nu — the unit pin imports it from there.
use /Users/lattenero/Scripts/nushell-fp/mods/async.nu 'run-capped'
use /Users/lattenero/Scripts/lib/log.nu log-step

type ProcessResult = record<exit_code: int, stdout: string, stderr: string>
type MaybeProcess = oneof<ProcessResult, nothing>
type ScriptPath = string
type LedgerPath = string
type PayloadText = string
type FilePath = string
type Text = string
type Count = int
type OracleOutput = record<additionalContext: string>
type SelfPath = path
type KindText = string
type TaskText = string
type DirPath = string
type OutputText = string
type ErrorLine = string
type ErrorLines = list<ErrorLine>
# boundary: oracle-compile hook stdout is untrusted process output; parsed into OracleAnswer immediately.
type OracleAnswer = record<hookSpecificOutput: OracleOutput>

# The pure half: the extension table, the module task prefix and the two
# compiler-output parsers, sourced from the branch's own hook (the hook carries
# top-level `source`, so it is sourced rather than used as a module).
const SELF: SelfPath = (path self)

def pure-suite []: nothing -> nothing {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'hooks' 'oracle-compile.nu')
    assert equal (file-kind 'a/B.kt') 'kt' 'a Kotlin source is on duty'
    assert equal (file-kind 'a/B.hs') 'hs' 'a Haskell source is on duty'
    assert equal (file-kind 'a/B.nu') 'nu' 'a Nushell source is on duty'
    assert equal (file-kind 'a/B.go') 'go' 'a Go source is on duty'
    assert equal (file-kind 'a/B.KT') 'kt' 'the extension is matched after lowercasing'
    assert equal (file-kind 'a/B.kts') '' 'a gradle script is not a Kotlin source'
    assert equal (file-kind 'a/B.ts') '' 'an unknown extension is off duty'
    assert equal (file-kind 'a/B') '' 'no extension is off duty'

    assert equal (module-of '/r/modules/daemon/src/main/kotlin/A.kt' '/r') ':modules:daemon' 'a module source names its gradle task'
    assert equal (module-of '/r/app/src/A.kt' '/r') '' 'a root project source is the root task'
    assert equal (module-of '/r/x.kt' '/r') '' 'a file at the root has no module'
    assert equal (module-of '/r/other/modules/x.kt' '/r') '' 'modules only counts as the first segment'
    assert equal (module-of '/r/modules/' '/r') '' 'a bare modules directory is not a module source'

    let gradle: OutputText = "e: a.kt:1:1 unresolved reference
w: warn: something
e: b.kt:2:2 type mismatch
plain"
    let errs: ErrorLines = (error-lines $gradle)
    assert equal ($errs | length) 2 'warnings and plain output never become errors'
    assert equal $errs.0 'e: a.kt:1:1 unresolved reference' 'the compiler order is preserved'
    assert equal $errs.1 'e: b.kt:2:2 type mismatch'
    assert equal (error-lines '  e: c.kt:3:3 indented') ['  e: c.kt:3:3 indented'] 'an indented error line still speaks'
    let many: OutputText = (1..8 | each {|i| $"e: f($i):1:1 boom" } | str join (char nl))
    assert equal ((error-lines $many) | length) 6 'the spoken text is capped at six lines'

    let ghc: OutputText = "a.hs:3:1 error: [GHC-87087] x
a.hs:1:1 warning: [GHC-0000] w
b.hs:9:9 error: y"
    let gerrs: ErrorLines = (ghc-lines $ghc)
    assert equal ($gerrs | length) 2 'a warning is not an error'
    assert equal $gerrs.0 'a.hs:3:1 error: [GHC-87087] x' 'the GHC order is preserved'
    assert equal (ghc-lines 'a.hs:1:1 warning: only') [] 'a warnings-only run speaks nothing'
}

pure-suite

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

# 6. THE GO LEG: a broken Go file inside a temp module is spoken with the
#    compiler's own line; the oracle finds go.mod above the file.
let goDir: DirPath = ('/tmp/oracle-go-' + (random uuid))
mkdir $goDir
log-step 'oracle-compile test: write temp Go module'
"module example.com/x\n\ngo 1.27.5\n" | save -f ($goDir | path join 'go.mod')
log-step 'oracle-compile test: write broken Go file'
"package main\n\nfunc main() {\n\tx := undefinedName\n\t_ = x\n}\n" | save -f ($goDir | path join 'main.go')
let goSpoken: ProcessResult = (fire $'{tool_name: "Write", tool_input: {file_path: "($goDir)/main.go"}}')
assert equal $goSpoken.exit_code 0 'the go oracle is advisory: exit 0'
let goAnswer: OracleAnswer = ($goSpoken.stdout | from json)
let goCtx: Text = $goAnswer.hookSpecificOutput.additionalContext
assert ($goCtx | str contains 'oracle-go') 'the advisory names the go leg'
assert ($goCtx | str contains 'does not build or vet clean') 'the go advisory names the failure'
assert ($goCtx | str contains 'undefinedName') 'the compiler diagnostic is carried'
log-step 'oracle-compile test: remove temp Go module'
rm -r $goDir

print 'oracle-compile test: off duty silent, broken spoken, cooldown honored, nu uncooled, go built+vet'
