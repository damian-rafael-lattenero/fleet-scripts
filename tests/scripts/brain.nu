# brain.nu's two safe doors, end to end and without any service call: bare it
# classifies to the usage mode and speaks the one reference line; --save with
# an invalid kind is refused by the cover BEFORE the CLI is reached. Both exit
# 0 with their exact contract line, so the ergonomics layer answers even when
# the brain is not consulted.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type Text = string
type Count = int
type Lines = list<Text>
type Args = list<Text>
type Run = record<exit_code: Count, stdout: Text, stderr: Text>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'brain.nu')

def fire [args: Args]: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT ...$args } | complete
}

let bare: Run = (fire [])
assert equal ($bare.stderr | str trim) '' $"usage mode must not error: ($bare.stderr)"
assert equal $bare.exit_code 0 'the usage mode exits 0'
let usage: Text = 'corpus reference lookups: brain "how does X work" · event/conversation lookups: brain --search "what happened" (memories are ENGLISH — query in English) · --save t --kind K · --recent'
assert equal ($bare.stdout | str trim) $usage 'bare brain speaks the two-sided reference line'

let bad: Run = (fire [--save x --kind nope])
assert equal ($bad.stderr | str trim) '' $"an invalid kind is answered, not raised: ($bad.stderr)"
assert equal $bad.exit_code 0 'the kind refusal exits 0'
assert equal ($bad.stdout | str trim) "invalid kind 'nope' — valid: fact, decision, preference, summary" 'the refusal names every valid kind'
print 'scripts/brain ok — usage classification and kind cover answered without a service call'
