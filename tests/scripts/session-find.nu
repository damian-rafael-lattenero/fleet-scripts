# session-find.nu end to end, read-only: the real script opens the task index
# with mode=ro and answers a fragment that cannot match with its exact "no
# sessions" line; --all answers the same refusal widened. Nothing is written.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Args = list<Text>
type IndexPath = string
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'session-find.nu')
const INDEX: IndexPath = '/Users/lattenero/.zcode/v2/tasks-index.sqlite'
const FRAGMENT: Text = 'zz-e2e-no-such-session-4f2a'

def fire [args: Args]: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT ...$args } | complete
}

assert ($INDEX | path exists) 'the task index exists on this machine'
let run: Run = (fire [$FRAGMENT])
assert equal ($run.stderr | str trim) '' $"the read must not error: ($run.stderr)"
assert equal $run.exit_code 0 'a fragment with no match is not an error'
assert equal ($run.stdout | str trim) $"no sessions match '($FRAGMENT)' — --all widens to deleted/archived" 'the refusal names the fragment and the widening flag'
let wide: Run = (fire [$FRAGMENT --all])
assert equal $wide.exit_code 0 '--all answers the same way'
assert equal ($wide.stdout | str trim) $"no sessions match '($FRAGMENT)' — --all widens to deleted/archived" '--all keeps the honest no-match line'
print 'scripts/session-find ok — read-only index, exact no-match line with and without --all'
