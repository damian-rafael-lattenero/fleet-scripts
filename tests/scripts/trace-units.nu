# trace-units.nu — the reader's pure aggregation: given the event files the
# hooks wrote, what a prompt row MEANS — the event count, injects, denials,
# compiles, the injected chars, the prompt anchor and its 90-char preview —
# plus the preview clip's boundary. The fixture directory is the read
# boundary; no live trace root, no hook process.
# covers: /Users/lattenero/Scripts/scripts/trace.nu
# kind: unit
use std/assert

type SelfPath = path
type FixtureDir = path
type EventJson = record<at: string, sid: string, promptId: string, hook: string, kind: string, text: string, chars: int, ok: bool>
type Events = list<EventJson>
type SummaryRow = record<promptId: string, at: string, sid: string, prompt: string, events: int, injects: int, denials: int, compiles: int, chars: int>
type ClipText = string
type Count = int

const SELF: SelfPath = (path self)

# trace.nu keeps summarize/clip private; the do block scopes the sourced
# module so its main is never the test's entry point.
do {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'trace.nu')

    # 1. one prompt's timeline: inject+transform count as injects (only inject
    # and only its chars feed the byte total), deny as denials, and
    # compile/clean/timeout/error all as compiles. The prompt event is the
    # anchor, whether or not it is the first file read.
    let root: FixtureDir = (mktemp -d)
    let dir: FixtureDir = ($root | path join 'p1')
    mkdir $dir
    let longText: ClipText = (1..120 | each { 'y' } | str join '')
    let events: Events = [
        {at: '2026-01-01T00:00:05+00:00', sid: 's1', promptId: 'p1', hook: 'hook-a', kind: 'inject', text: 'ctx', chars: 100, ok: true}
        {at: '2026-01-01T00:00:01+00:00', sid: 's1', promptId: 'p1', hook: 'hook-b', kind: 'prompt', text: $longText, chars: 0, ok: true}
        {at: '2026-01-01T00:00:06+00:00', sid: 's1', promptId: 'p1', hook: 'hook-a', kind: 'inject', text: 'ctx', chars: 50, ok: true}
        {at: '2026-01-01T00:00:07+00:00', sid: 's1', promptId: 'p1', hook: 'hook-a', kind: 'transform', text: 'ctx', chars: 999, ok: true}
        {at: '2026-01-01T00:00:08+00:00', sid: 's1', promptId: 'p1', hook: 'nu-law', kind: 'deny', text: 'no', chars: 0, ok: false}
        {at: '2026-01-01T00:00:09+00:00', sid: 's1', promptId: 'p1', hook: 'oracle', kind: 'compile', text: '', chars: 0, ok: true}
        {at: '2026-01-01T00:00:10+00:00', sid: 's1', promptId: 'p1', hook: 'oracle', kind: 'clean', text: '', chars: 0, ok: true}
        {at: '2026-01-01T00:00:11+00:00', sid: 's1', promptId: 'p1', hook: 'oracle', kind: 'timeout', text: '', chars: 0, ok: false}
        {at: '2026-01-01T00:00:12+00:00', sid: 's1', promptId: 'p1', hook: 'oracle', kind: 'error', text: '', chars: 0, ok: false}
        {at: '2026-01-01T00:00:13+00:00', sid: 's1', promptId: 'p1', hook: 'stop', kind: 'stop', text: '', chars: 0, ok: true}
    ]
    $events | enumerate | each {|row| $row.item | to json -r | save -f ($dir | path join $"($row.index).json") }
    let row: SummaryRow = (summarize $dir)
    assert equal $row.promptId 'p1'
    assert equal $row.at '2026-01-01T00:00:01+00:00' 'the prompt event anchors at/sid, not the first file read'
    assert equal $row.sid 's1'
    assert equal $row.events 10
    assert equal $row.injects 3 'inject and transform both count as injections'
    assert equal $row.denials 1
    assert equal $row.compiles 4 'compile, clean, timeout and error are all compiler outcomes'
    assert equal $row.chars 150 'only inject chars sum; transform is not injection'
    assert equal ($row.prompt | str length) 90 'the preview clips at 90 characters'
    assert equal $row.prompt (1..90 | each { 'y' } | str join '')

    # 2. no prompt event: the first event anchors the row and the preview says
    # so instead of pretending a prompt text.
    let orphanDir: FixtureDir = ($root | path join 'p2')
    mkdir $orphanDir
    let orphanEvents: Events = [
        {at: '2026-01-02T00:00:02+00:00', sid: 's2', promptId: 'p2', hook: 'hook-a', kind: 'inject', text: 'hello', chars: 5, ok: true}
    ]
    $orphanEvents | enumerate | each {|row| $row.item | to json -r | save -f ($orphanDir | path join $"($row.index).json") }
    let orphan: SummaryRow = (summarize $orphanDir)
    assert equal $orphan.prompt '(session or orphan events, no prompt anchor)'
    assert equal $orphan.at '2026-01-02T00:00:02+00:00'
    assert equal $orphan.sid 's2'
    assert equal $orphan.events 1
    assert equal $orphan.injects 1
    assert equal $orphan.chars 5

    # 3. no events at all: the blank row is honest zeros with the directory's
    # own id, never an error and never a fabricated prompt.
    let emptyDir: FixtureDir = ($root | path join 'empty')
    mkdir $emptyDir
    let empty: SummaryRow = (summarize $emptyDir)
    assert equal $empty.promptId ($emptyDir | path basename)
    assert equal $empty.events 0
    assert equal $empty.injects 0
    assert equal $empty.denials 0
    assert equal $empty.compiles 0
    assert equal $empty.chars 0
    assert equal $empty.at ''
    assert equal $empty.prompt '(session or orphan events, no prompt anchor)'

    # 4. the clip boundary: cap keeps cap, one over clips to cap.
    assert equal (clip 'abcdefgh' 4) 'abcd'
    assert equal (clip 'abcd' 4) 'abcd' 'exactly cap is untouched'
    assert equal (clip 'abc' 4) 'abc'

    rm -rf $root
}

print 'scripts/trace ok — timeline aggregation, anchor, orphan fallback, blank row, clip'
