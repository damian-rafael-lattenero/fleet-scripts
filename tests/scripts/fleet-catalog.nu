# fleet-catalog.nu test — the prompt-time deterministic matcher hook: a prompt
# naming verbs gets the hint block (JSON hook contract), a neutral prompt is
# silent, a non-prompt event is ignored, and every failure is swallowed (exit
# 0 always). E2e structural claim comes from machine-scripts' hooks glob.
# kind: unit
# covers: /Users/lattenero/Scripts/scripts/hooks/fleet-catalog.nu
use std/assert

# The hook fires for real below; keep its trace quiet.
$env.ZCODE_TRACE = '0'

type SelfPath = path
type HubDir = path
type HookPath = string
type Payload = record<hook_event_name: string, session_id: string, prompt: string>
type Run = record<exit_code: int, stdout: string, stderr: string>
type HookOut = record<hookEventName: string, additionalContext: string>
type Answer = record<hookSpecificOutput: HookOut>

const SELF: SelfPath = (path self)
let HUB: HubDir = ($SELF | path expand | path dirname | path dirname | path dirname)
let HOOK: HookPath = ($HUB | path join 'scripts' 'hooks' 'fleet-catalog.nu' | into string)

def fire [hook: HookPath, payload: Payload]: nothing -> Run {
    let res: Run = (do { $payload | to json -r | ^$nu.current-exe --stdin $hook } | complete)
    $res
}

let hitPayload: Payload = {hook_event_name: 'UserPromptSubmit', session_id: 'fleet-catalog-test', prompt: 'deploy the bot now'}
let hit: Run = (fire $HOOK $hitPayload)
assert equal $hit.exit_code 0 'the hook always exits 0'
let answer: Answer = ($hit.stdout | from json)
assert equal $answer.hookSpecificOutput.hookEventName 'UserPromptSubmit' 'the event name rides the contract'
assert ($answer.hookSpecificOutput.additionalContext | str contains 'deploy-bot') 'the hint names the matching verb'
assert ($answer.hookSpecificOutput.additionalContext | str contains 'fleet <verb> --help') 'the hint teaches the help verb'

let healthPayload: Payload = {hook_event_name: 'UserPromptSubmit', session_id: 'fleet-catalog-test', prompt: 'Run a health check'}
let healthRun: Run = (fire $HOOK $healthPayload)
assert equal $healthRun.exit_code 0 'the health prompt exits 0'
let healthAnswer: Answer = ($healthRun.stdout | from json)
assert ($healthAnswer.hookSpecificOutput.additionalContext | str contains 'healthcheck') 'a name-substring match hints the healthcheck verb'

let quietPayload: Payload = {hook_event_name: 'UserPromptSubmit', session_id: 'fleet-catalog-test', prompt: 'hello there friend'}
let quiet: Run = (fire $HOOK $quietPayload)
assert equal $quiet.exit_code 0 'a neutral prompt exits 0'
assert equal ($quiet.stdout | str trim) '' 'a neutral prompt stays silent'

let otherPayload: Payload = {hook_event_name: 'SessionStart', session_id: 'fleet-catalog-test', prompt: 'deploy the bot now'}
let other: Run = (fire $HOOK $otherPayload)
assert equal $other.exit_code 0 'another event exits 0'
assert equal ($other.stdout | str trim) '' 'another event is ignored'

let emptyPayload: Payload = {hook_event_name: 'UserPromptSubmit', session_id: 'fleet-catalog-test', prompt: '   '}
let blank: Run = (fire $HOOK $emptyPayload)
assert equal $blank.exit_code 0 'a blank prompt exits 0'
assert equal ($blank.stdout | str trim) '' 'a blank prompt stays silent'

print 'scripts/fleet-catalog ok — hint, silence, event filter and exit 0 hold'
