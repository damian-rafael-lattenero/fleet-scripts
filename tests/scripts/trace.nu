# trace unit: the opt-in switch, prompt correlation, one file per event, and
# the reader's list/show/session/prune contract — all against a temp root, so
# the live trace is never touched by the test.
# covers: /Users/lattenero/Scripts/lib/hook-trace.nu
# covers: /Users/lattenero/Scripts/scripts/trace.nu
# kind: e2e
use std/assert

type SelfPath = path
type TracePath = path
type RootPath = string
type Text = string
type Args = list<string>
type Count = int
type EventPath = string
type EventPaths = list<EventPath>
# boundary: trace event files are untrusted JSON written by the hooks; parsed into these rows immediately.
type PromptEvent = record<promptId: string, kind: string, text: string>
type DenialEvent = record<promptId: string, ok: bool, sid: string>
# boundary: trace --json stdout is untrusted process output; inspected as trace rows.
type TraceRows = list<any>

const SELF: SelfPath = (path self)
const TRACE: TracePath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'trace.nu')

source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

type Fired = record<exit_code: int, stdout: string, stderr: string>

# The reader under the test root, trace FORCED on.
def run-trace [root: RootPath, args: Args]: nothing -> Fired {
    let captured: Fired = (with-env {ZCODE_TRACE_ROOT: $root, ZCODE_TRACE: '1'} {
        do { ^$nu.current-exe $TRACE ...$args } | complete
    })
    {exit_code: $captured.exit_code, stdout: $captured.stdout, stderr: $captured.stderr}
}

# The reader under the test root with NO forced switch: an empty value lets
# the sentinel decide (a parent ZCODE_TRACE=0 must not leak into this leg).
def run-plain [root: RootPath, args: Args]: nothing -> Fired {
    let captured: Fired = (with-env {ZCODE_TRACE_ROOT: $root, ZCODE_TRACE: ''} {
        do { ^$nu.current-exe $TRACE ...$args } | complete
    })
    {exit_code: $captured.exit_code, stdout: $captured.stdout, stderr: $captured.stderr}
}

def event-count [root: RootPath]: nothing -> Count {
    glob ($root | path join 'sessions' '**' '*.json') | length
}

def prompt-count [root: RootPath]: nothing -> Count {
    if not ($root | path exists) { return 0 }
    glob ($root | path join 'sessions' '*' '*')
    | where {|entry| ($entry | path type) == 'dir' }
    | length
}

def main []: nothing -> nothing {
    let root: RootPath = (mktemp -d)

    # 1. the prompt anchor is reusable by every hook of the same turn.
    let firstId: Text = (with-env {ZCODE_TRACE_ROOT: $root, ZCODE_TRACE: '1'} {
        let started: Text = (trace-start 'sess_test' 'first prompt about the law')
        let again: Text = (trace-start 'sess_test' 'first prompt about the law')
        assert equal $started $again 'a second hook of the same turn reuses the prompt id'
        trace-event 'sess_test' 'memory-recall' 'inject' 'prompt' --chars 703 --hits 3 --latency 12 --text 'Memory context: the law'
        trace-event 'sess_test' 'nushell-typing' 'deny' '/tmp/x.nu' --failed --latency 4 --text 'Typing law — missing signature'
        trace-stop 'sess_test' true 900 'the reply that became memory'
        $started
    })
    assert equal (event-count $root) 4 'prompt + inject + deny + stop = four event files'
    assert equal (prompt-count $root) 1 'one prompt directory'

    # 2. the event file carries the full flat shape and the prompt correlation.
    let promptFile: EventPath = (glob ($root | path join '**' '*.json') | where {|f| $f | str contains '-prompt-' } | first)
    let head: PromptEvent = (open --raw $promptFile | from json)
    assert equal $head.promptId $firstId
    assert equal $head.kind 'prompt'
    assert equal $head.text 'first prompt about the law'
    let denyFile: EventPath = (glob ($root | path join '**' '*.json') | where {|f| $f | str contains '-deny-' } | first)
    let denial: DenialEvent = (open --raw $denyFile | from json)
    assert equal $denial.promptId $firstId 'a later hook lands under the same prompt'
    assert equal $denial.ok false
    assert equal $denial.sid 'sess_test'

    # 3. off means off: the forced switch writes nothing and answers ''.
    let offId: Text = (with-env {ZCODE_TRACE_ROOT: $root, ZCODE_TRACE: '0'} {
        trace-start 'sess_test' 'this prompt must not be traced'
    })
    assert equal $offId ''
    assert equal (event-count $root) 4 'off writes no fifth event'

    # 4. a second session gets its own prompt; list and session filters divide.
    let secondId: Text = (with-env {ZCODE_TRACE_ROOT: $root, ZCODE_TRACE: '1'} {
        trace-start 'sess_two' 'second prompt on hooks'
    })
    let listed: Fired = (run-trace $root ['list' '--json'])
    assert equal $listed.exit_code 0
    let rows: TraceRows = ($listed.stdout | from json)
    assert equal ($rows | length) 2 'both prompts are listed'
    assert equal (($rows | where {|r| $r.promptId == $firstId}).injects.0) 1
    assert equal (($rows | where {|r| $r.promptId == $firstId}).denials.0) 1
    let twoOnly: Fired = (run-trace $root ['list' '--session' 'sess_two' '--json'])
    let twoRows: TraceRows = ($twoOnly.stdout | from json)
    assert equal ($twoRows | length) 1
    assert equal $twoRows.0.promptId $secondId

    # 5. show resolves by exact id and prints the ordered timeline.
    let shown: Fired = (run-trace $root ['show' $firstId '--json'])
    assert equal $shown.exit_code 0
    let timeline: TraceRows = ($shown.stdout | from json)
    assert equal ($timeline | length) 4
    assert equal $timeline.0.kind 'prompt' 'the prompt event opens the timeline'
    assert equal (($timeline | where {|e| $e.kind == 'stop'}).0.ok) true
    let bySession: Fired = (run-trace $root ['show' '--session' 'sess_two' '--json'])
    let sessionEvents: TraceRows = ($bySession.stdout | from json)
    assert equal ($sessionEvents | length) 1
    assert equal $sessionEvents.0.promptId $secondId

    # 6. prune keeps the newest N by prompt id (time-ordered) and deletes the rest.
    let pruned: Fired = (run-trace $root ['prune' '--keep' '1'])
    assert equal $pruned.exit_code 0
    assert equal (prompt-count $root) 1

    # 7. the sentinel is the real switch; on/off/status flip it.
    let toggleRoot: RootPath = (mktemp -d)
    let on: Fired = (run-plain $toggleRoot ['on'])
    assert equal $on.exit_code 0
    assert (($toggleRoot | path join 'ENABLED') | path exists) 'on writes the sentinel'
    let status: Fired = (run-plain $toggleRoot ['status'])
    assert ($status.stdout | str contains 'trace ON')
    let off: Fired = (run-plain $toggleRoot ['off'])
    assert equal $off.exit_code 0
    assert (not ((($toggleRoot | path join 'ENABLED') | path exists))) 'off removes the sentinel'

    rm -rf $root $toggleRoot
    print 'trace test: opt-in, correlation, timeline, session filter and prune all hold'
}
