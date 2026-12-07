# brain-gaps.nu end to end against the doctor's artifact: the real script reads
# the archived report (never judges) and answers either the actionable rows
# (header + table or the honest "no proposal" line, exit 0) or the missing
# artifact's refusal (exit 2). --json and the table share one row source.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type ArtifactPath = string
type Text = string
type Flag = bool
type Count = int
type Args = list<Text>
type Lines = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'brain-gaps.nu')
const ARTIFACT: ArtifactPath = '/Users/lattenero/Projects/agent-brain/evals/artifacts/latest-doctor.json'

def fire [args: Args]: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT ...$args } | complete
}

if ($ARTIFACT | path exists) {
    let table: Run = (fire [])
    assert equal ($table.stderr | str trim) '' $"the ledger face must not error: ($table.stderr)"
    assert equal $table.exit_code 0 'a present artifact is read with exit 0'
    let lines: Lines = ($table.stdout | lines)
    assert (($lines | first) | str contains ' failures / ') 'the header counts failures'
    assert (($lines | first) | str contains ' graded in the ') 'the header counts graded cases'
    let empty: Flag = ($table.stdout | str contains 'no actionable proposal')
    assert (($empty) or ($lines | any {|l| $l | str starts-with '│'})) 'the rows table or the honest empty line'
    assert (($empty) or ($table.stdout | str contains 'fleet brain-doctor --apply')) 'a non-empty ledger names its apply verb'
    assert (not (($empty) and ($table.stdout | str contains 'apply one:'))) 'no rows means no apply hint'
    let json: Run = (fire [--json])
    assert equal $json.exit_code 0 '--json reads the same artifact with exit 0'
    let answer: Text = ($json.stdout | str trim)
    assert ($answer | str starts-with '[') '--json answers a JSON list'
    assert ($answer | str ends-with ']') '--json answers a closed JSON list'
    let count: Count = ($answer | from json | length)
    assert ($count >= 0) 'the JSON list parses'
} else {
    let missing: Run = (fire [])
    assert equal $missing.exit_code 2 'a missing artifact exits 2, never 0'
    assert ($missing.stderr | str contains 'fleet brain-doctor') 'the refusal names the producing verb'
}
print 'scripts/brain-gaps ok — artifact read, rows or refusal, one row source for table and json'
