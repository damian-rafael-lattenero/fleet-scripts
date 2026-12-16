# tests/lib/close-inactive.nu — the pure core of `fleet close-inactive`: the
# idle predicate, the ps parse, the per-tab verdict table and the close
# AppleScript text. Nothing here calls osascript or touches Ghostty.
# kind: unit
use std/assert
use ../../lib/close-inactive.nu *

export type PidText = string
export type ScriptList = list<string>
export type Position = int

# ── the JXA snapshot text: front window, typed fields ─────────────────────
let js: JsText = (enum-script)
assert ($js | str contains 'app.frontWindow()')
assert ($js | str contains 'JSON.stringify')
assert ($js | str contains 'selected: t.selected()')

# ── at-prompt?: Ghostty's shell-integration marker is the idle test ───────
assert (at-prompt? '-/opt/homebrew/bin/nu --execute use ghostty *') 'the parked shell carries the marker'
assert (not (at-prompt? '/Users/lattenero/.local/bin/nu-nightly /Users/lattenero/Scripts/scripts/tab-run.nu --label e2e45e')) 'a script runner is work'
assert (not (at-prompt? '/bin/sleep 300'))
assert (not (at-prompt? ''))

# ── safe-id?: Ghostty scripting ids only ─────────────────────────────────
assert (safe-id? 'tab-7a6fef6400')
assert (safe-id? 'tab-group-7a708f95e0')
assert (not (safe-id? 'tab-a"b'))
assert (not (safe-id? ''))
assert (not (safe-id? "tab-a\nb"))

# ── parse-procs: padded ps rows survive, malformed lines drop ────────────
let ps_out: ProcText = "94851 -/opt/homebrew/bin/nu --execute use ghostty *\n 7133 /Users/lattenero/.local/bin/nu-nightly tab-run.nu --label api-error-tests\nnot a row\ngarbage\n"
let parsed: Procs = (parse-procs $ps_out)
assert equal ($parsed | length) 2
assert equal $parsed.0.pid 94851
assert equal $parsed.0.args '-/opt/homebrew/bin/nu --execute use ghostty *'
assert equal $parsed.1.pid 7133
assert equal $parsed.1.args '/Users/lattenero/.local/bin/nu-nightly tab-run.nu --label api-error-tests'
let none: Procs = (parse-procs '')
assert equal ($none | length) 0

# ── classify-tabs: the priority table ─────────────────────────────────────
let marker: ProcArgs = '-/opt/homebrew/bin/nu --execute use ghostty *'
let procs_fixture: Procs = [
    {pid: 10, args: $marker}
    {pid: 11, args: $marker}
    {pid: 12, args: '/bin/sleep 300'}
]
let tabs_fixture: Tabs = [
    {id: 'tab-current', selected: true, index: 1, name: 'cur', terminals: [{id: 't1', pid: 10, tty: '/dev/ttys001', cwd: '/tmp'}]}
    {id: 'tab-idle', selected: false, index: 2, name: 'idle', terminals: [{id: 't2', pid: 11, tty: '/dev/ttys002', cwd: '/tmp'}]}
    {id: 'tab-busy', selected: false, index: 3, name: 'busy', terminals: [{id: 't3', pid: 12, tty: '/dev/ttys003', cwd: '/tmp'}]}
    {id: 'tab-missing', selected: false, index: 4, name: 'gone', terminals: [{id: 't4', pid: 99, tty: '/dev/ttys004', cwd: '/tmp'}]}
    {id: 'tab-split', selected: false, index: 5, name: 'split', terminals: [
        {id: 't5a', pid: 10, tty: '/dev/ttys005', cwd: '/tmp'}
        {id: 't5b', pid: 12, tty: '/dev/ttys006', cwd: '/tmp'}
    ]}
    {id: 'tab-empty', selected: false, index: 6, name: 'empty', terminals: []}
    {id: 'tab-7a6fef6400', selected: false, index: 7, name: 'real-id', terminals: [{id: 't7', pid: 11, tty: '/dev/ttys007', cwd: '/tmp'}]}
    {id: 'tab-sel-busy', selected: true, index: 8, name: 'sel-busy', terminals: [{id: 't8', pid: 12, tty: '/dev/ttys009', cwd: '/tmp'}]}
]
let verdicts: TabVerdicts = (classify-tabs $tabs_fixture $procs_fixture)
assert equal ($verdicts | length) 8
assert equal ($verdicts | where {|v| $v.id == 'tab-current'} | get state | first) 'idle' 'the selected idle tab is closable'
assert equal ($verdicts | where {|v| $v.id == 'tab-idle'} | get state | first) 'idle'
assert equal ($verdicts | where {|v| $v.id == 'tab-busy'} | get state | first) 'busy'
assert equal ($verdicts | where {|v| $v.id == 'tab-missing'} | get state | first) 'busy'
assert equal ($verdicts | where {|v| $v.id == 'tab-split'} | get state | first) 'busy' 'one busy split keeps the tab'
assert equal ($verdicts | where {|v| $v.id == 'tab-empty'} | get state | first) 'busy'
assert equal ($verdicts | where {|v| $v.id == 'tab-7a6fef6400'} | get state | first) 'idle'
assert equal ($verdicts | where {|v| $v.id == 'tab-sel-busy'} | get state | first) 'busy' 'a selected busy tab is kept'

let bad_tab: Tabs = [{id: 'tab-x"y', selected: false, index: 1, name: 'bad', terminals: [{id: 'tb', pid: 10, tty: '/dev/ttys008', cwd: '/tmp'}]}]
let bad_verdicts: TabVerdicts = (classify-tabs $bad_tab $procs_fixture)
assert equal ($bad_verdicts | get state | first) 'busy' 'an unsafe id is never closed'

# ── idle-ids: the idle verdicts only, in tab order ───────────────────────
let ids: TabIds = (idle-ids $verdicts)
assert equal $ids ['tab-current' 'tab-idle' 'tab-7a6fef6400']
let no_ids: TabIds = (idle-ids [])
assert equal ($no_ids | length) 0

# ── reset-script: the clean tab opens first, snapshot first, ids quoted ──
let script: ScriptText = (reset-script 'tab-group-7a708f95e0' ['tab-a' 'tab-b'] '/Users/lattenero')
assert ($script | str contains 'set w to first window whose id is "tab-group-7a708f95e0"')
assert ($script | str contains 'set initial working directory of cfg to "/Users/lattenero"')
assert ($script | str contains 'set t to new tab in w with configuration cfg')
assert ($script | str contains 'set targets to {"tab-a", "tab-b"}')
assert ($script | str contains 'repeat with tid in targets') 'every target id gets its own fresh resolve'
assert ($script | str contains 'if (id of tt) is tidText then')
assert ($script | str contains 'close tab tt')
assert (not ($script | str contains 'tab-idle'))
let open_at: Position = ($script | str index-of 'new tab in w')
let close_at: Position = ($script | str index-of 'close tab tt')
assert ($open_at < $close_at) 'the clean tab must open before any tab closes'

print 'lib/close-inactive ok — marker, ps parse, verdict table, reset script'
