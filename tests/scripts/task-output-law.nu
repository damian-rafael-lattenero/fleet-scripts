# tests/scripts/task-output-law.nu — the fetch gate's verdict table and the
# real hook fired on stdin: a blocking fetch (block=true, and the schema
# default when the field is absent) is denied with the reactive next action;
# one non-blocking read and any other tool pass untouched; an unwritable
# ledger never lifts the deny. The hooks run for real, the ledger redirected
# with --log — nothing touches ~/.zcode except the trace switch.
# kind: unit
# kind: e2e
use std/assert
use /Users/lattenero/Scripts/lib/log.nu [log-step]
use /Users/lattenero/Scripts/scripts/hooks/task-output-law.nu [watched, waits, reason]

type Text = string
type HookPath = path
type TmpDir = path
type LogPath = path
type HubPath = path
type SidText = string
type TaskText = string
type BlockArg = oneof<bool, string>
type Lines = list<Text>
type Fields = list<Text>
type SelfPath = path
type ShellRun = record<exit_code: int, stdout: string, stderr: string>
type Fired = record<exit_code: int, stdout: string, stderr: string>

# boundary: hook stdin payloads are JSON built by this test and parsed by the hook.
type Payload = any

const SELF: SelfPath = (path self)
const SID: SidText = 'ses_task_output_test'
const TASK: TaskText = 'exec_task_output_test'

# The hook fires for real below; keep its trace out of the owner's live log.
$env.ZCODE_TRACE = '0'

let HUB: HubPath = ($SELF | path expand | path dirname | path dirname | path dirname)

# ── the verdict table ────────────────────────────────────────────────────
assert (watched 'TaskOutput') 'the canonical name is watched'
assert (watched 'BashOutput') 'the legacy alias is watched'
assert (not (watched 'Bash')) 'the Bash tool is not this gate business'

assert (waits true) 'block=true is a wait'
assert (waits 'true') 'the string true is a wait'
assert (not (waits false)) 'block=false is a one-shot read'
assert (not (waits 'false')) 'the string false is a read'
assert (waits null) 'an absent block is the schema default: wait'

let said: Text = (reason)
assert ($said | str contains 'prompt line') 'the reason names the line that must stay free'
assert ($said | str contains 'task-notification') 'the reason names the completion event'
assert ($said | str contains 'block=false') 'the reason names the one-shot read'
assert ($said | str contains 'fleet tab') 'the reason names the declared-long path'

# ── the hook, fired for real ─────────────────────────────────────────────
def payload [block: BlockArg]: nothing -> Payload {
    {tool_name: 'TaskOutput', session_id: $SID, tool_input: {task_id: $TASK, block: $block}}
}

def payload-default []: nothing -> Payload {
    {tool_name: 'TaskOutput', session_id: $SID, tool_input: {task_id: $TASK}}
}

def payload-other []: nothing -> Payload {
    {tool_name: 'Bash', session_id: $SID, tool_input: {command: 'print hi'}}
}

def fire [hook: HookPath, input: Payload, log: LogPath]: nothing -> Fired {
    let res: ShellRun = (do { $input | to json -r | ^$nu.current-exe --stdin $hook --log $log } | complete)
    {exit_code: $res.exit_code, stdout: $res.stdout, stderr: $res.stderr}
}

def fire-raw [hook: HookPath, raw: Text, log: LogPath]: nothing -> Fired {
    let res: ShellRun = (do { $raw | ^$nu.current-exe --stdin $hook --log $log } | complete)
    {exit_code: $res.exit_code, stdout: $res.stdout, stderr: $res.stderr}
}

def ledger-lines [log: LogPath]: nothing -> Lines {
    if ($log | path exists) {
        open --raw $log | lines | where {|l| not ($l | is-empty) }
    } else {
        []
    }
}

def last-fields [log: LogPath]: nothing -> Fields {
    ledger-lines $log | last | split column "\t" | first | values
}

let tmp: TmpDir = (mktemp -d)
let log: LogPath = ($tmp | path join 'denials.tsv')
let hook: HookPath = ($HUB | path join 'scripts' 'hooks' 'task-output-law.nu')

# blocking: denied, one ledger row, the reason teaches the event
let blocked: Fired = (fire $hook (payload true) $log)
assert equal $blocked.exit_code 2 'a blocking fetch must be denied'
assert ($blocked.stderr | str contains 'Blocking fetch is forbidden') 'the deny says what is forbidden'
assert ($blocked.stderr | str contains 'task-notification') 'the deny names the waiting event'
assert equal ((ledger-lines $log | length)) 1 'exactly ONE ledger line per deny'

let fields: Fields = (last-fields $log)
assert equal ($fields | length) 6 'ts, session, hook, rule, language, target'
assert equal ($fields | get 1) $SID 'the session id rides the payload'
assert equal ($fields | get 2) 'task-output-law' 'the hook name'
assert equal ($fields | get 3) 'blocking-fetch' 'the rule name'
assert equal ($fields | get 4) 'tool' 'the language bucket'
assert equal ($fields | get 5) $TASK 'the target is the task id'

# the schema default: block absent means wait, so it denies too
let defaulted: Fired = (fire $hook (payload-default) $log)
assert equal $defaulted.exit_code 2 'an absent block is the schema default: deny'
assert equal ((ledger-lines $log | length)) 2 'the defaulted deny is logged too'

# one non-blocking read: allowed, no ledger row
let read: Fired = (fire $hook (payload 'false') $log)
assert equal $read.exit_code 0 'a non-blocking read must pass'
assert equal ($read.stderr | str trim) '' 'an allow is silent'
assert equal ((ledger-lines $log | length)) 2 'an allow writes no ledger line'

# another tool: out of this gate's jurisdiction
let other: Fired = (fire $hook (payload-other) $log)
assert equal $other.exit_code 0 'the Bash tool is not denied here'
assert equal ((ledger-lines $log | length)) 2 'another tool writes no row'

# fail-open: an unreadable payload exits 0
let junk: Fired = (fire-raw $hook 'not json' $log)
assert equal $junk.exit_code 0 'an unreadable payload must fail open'

# the deny never depends on the ledger
log-step 'task-output-law test: planting a file where the ledger directory should be'
'not a directory' | save -f ($tmp | path join 'blocked')
let blockedLedger: LogPath = ($tmp | path join 'blocked' 'denials.tsv')
let blockedRun: Fired = (fire $hook (payload true) $blockedLedger)
assert equal $blockedRun.exit_code 2 'an unwritable ledger must not lift the deny'
assert ($blockedRun.stderr | str contains 'Blocking fetch is forbidden') 'an unwritable ledger must not change the reason'

log-step 'task-output-law test: removing the fixture directory'
rm -rf $tmp
print 'task-output-law ok — blocking fetch denied, non-blocking read allowed, defaults and ledger hold'
