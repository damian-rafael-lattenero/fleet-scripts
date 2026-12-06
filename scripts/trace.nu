#!/opt/homebrew/bin/nu
# trace.nu — the debug view of every prompt: what the hooks injected, denied,
# compiled and published, in the order it happened.
#
# Denotation (the ADR line): this script denotes «the decision log of one
# prompt» — a flat event stream written by lib/hook-trace.nu under the trace
# root, read back as a timeline. It adds no data of its own; `off` means the
# hooks write nothing and this reader answers honestly empty.
#
# usage:
#   fleet trace                       # newest prompts, all sessions
#   fleet trace list --limit 20 --session sess_abc
#   fleet trace show [promptId]       # latest when the id is omitted
#   fleet trace show --session sess_abc   # every event of one session
#   fleet trace show <id> --full      # untruncated injection/compiler text
#   fleet trace on | off | status
#   fleet trace prune --keep 200      # delete all but the newest N prompts
#
# The trace holds prompt text and compiler output, locally only; `off` stops
# new writes, `prune` deletes history.

use /Users/lattenero/Scripts/lib/hook-trace.nu [trace-root trace-enabled?]

type TraceEvent = record<at: string, sid: string, promptId: string, hook: string, kind: string, tool: string, target: string, chars: int, hits: int, latencyMs: int, ok: bool, text: string>

type TraceSummary = record<promptId: string, at: string, sid: string, prompt: string, events: int, injects: int, denials: int, compiles: int, chars: int>

const PREVIEW: int = 300

def clip [text: string, cap: int]: nothing -> string {
    if (($text | str length) <= $cap) { $text } else { $text | str substring 0..<$cap }
}

def read-events [dir: path]: nothing -> list<TraceEvent> {
    if not ($dir | path exists) { return [] }
    glob ($dir | path join '*.json')
    | each {|file| try { open --raw $file | from json } catch { null } }
    | where {|row| $row != null }
    | each {|row|
        {
            at: ($row | get -o at | default '' | into string)
            sid: ($row | get -o sid | default '' | into string)
            promptId: ($row | get -o promptId | default '' | into string)
            hook: ($row | get -o hook | default '' | into string)
            kind: ($row | get -o kind | default '' | into string)
            tool: ($row | get -o tool | default '' | into string)
            target: ($row | get -o target | default '' | into string)
            chars: ($row | get -o chars | default 0 | into int)
            hits: ($row | get -o hits | default 0 | into int)
            latencyMs: ($row | get -o latencyMs | default (-1) | into int)
            ok: ($row | get -o ok | default true | into bool)
            text: ($row | get -o text | default '' | into string)
        }
    }
    | sort-by at
}

def prompt-dirs []: nothing -> list<string> {
    let root: path = (trace-root)
    if not ($root | path exists) { return [] }
    glob ($root | path join 'sessions' '*' '*')
    | where {|entry| ($entry | path type) == 'dir' }
}

def blank-event [promptId: string]: nothing -> TraceEvent {
    {
        at: ''
        sid: ''
        promptId: $promptId
        hook: ''
        kind: ''
        tool: ''
        target: ''
        chars: 0
        hits: 0
        latencyMs: -1
        ok: true
        text: ''
    }
}

def summarize [dir: path]: nothing -> TraceSummary {
    let events: list<TraceEvent> = (read-events $dir)
    let promptId: string = ($dir | path basename)
    let fallback: TraceEvent = ($events | first | default (blank-event $promptId))
    let head: TraceEvent = ($events | where {|e| $e.kind == 'prompt'} | first | default $fallback)
    let injects: int = ($events | where {|e| $e.kind in ['inject' 'transform']} | length)
    let denials: int = ($events | where {|e| $e.kind == 'deny'} | length)
    let compiles: int = ($events | where {|e| $e.kind in ['compile' 'clean' 'timeout' 'error']} | length)
    let chars: int = (($events | where {|e| $e.kind == 'inject'} | get chars | append 0) | math sum)
    let preview: string = (if ($head.kind == 'prompt') { clip $head.text 90 } else { '(session or orphan events, no prompt anchor)' })
    {
        promptId: $promptId
        at: $head.at
        sid: $head.sid
        prompt: $preview
        events: ($events | length)
        injects: $injects
        denials: $denials
        compiles: $compiles
        chars: $chars
    }
}

def list-prompts [limit: int, session: string]: nothing -> list<TraceSummary> {
    prompt-dirs
    | each {|dir| summarize $dir }
    | where {|row| if ($session | is-empty) { true } else { $row.sid | str contains $session } }
    | sort-by promptId -r
    | first $limit
}

def resolve-dir [id: string]: nothing -> path {
    let dirs: list<string> = (prompt-dirs | sort -r)
    if ($id | is-empty) { return (($dirs | first | default '') | into string) }
    let hits: list<string> = ($dirs | where {|dir| (($dir | path basename) == $id) or (($dir | path basename) | str starts-with $id)})
    (($hits | first | default '') | into string)
}

def session-events [session: string]: nothing -> list<TraceEvent> {
    prompt-dirs
    | each {|dir| read-events $dir }
    | flatten
    | where {|event| $event.sid | str contains $session }
    | sort-by at
}

def render-event [event: TraceEvent, full: bool]: nothing -> nothing {
    let latency: string = (if $event.latencyMs < 0 { '-' } else { $"($event.latencyMs)ms" })
    let status: string = (if $event.ok { 'ok' } else { 'FAIL' })
    print $"($event.at) · ($event.hook) · ($event.kind) · ($event.target) · hits=($event.hits) chars=($event.chars) lat=($latency) ($status)"
    if not ($event.text | is-empty) {
        let body: string = (if $full { $event.text } else { clip $event.text $PREVIEW })
        for line in ($body | lines) { print $"    ($line)" }
    }
}

def show [id: string, session: string, full: bool, json: bool]: nothing -> nothing {
    let events: list<TraceEvent> = (if ($session | is-not-empty) {
        session-events $session
    } else {
        let dir: path = (resolve-dir $id)
        if ($dir | is-empty) { [] } else { read-events $dir }
    })
    if $json {
        print ($events | to json)
        return
    }
    if ($events | is-empty) {
        print 'trace: no events for that prompt'
        return
    }
    for event in $events { render-event $event $full }
}

def toggle [on: bool]: nothing -> nothing {
    let root: path = (trace-root)
    let flag: path = ($root | path join 'ENABLED')
    if $on {
        if not ($root | path exists) { mkdir $root }
        'enabled' | save -f $flag
        print $"trace ON — root ($root)"
    } else {
        rm --force $flag
        print $"trace OFF — root ($root) keeps the events already written"
    }
}

def status []: nothing -> nothing {
    let root: path = (trace-root)
    let state: string = (if (trace-enabled?) { 'ON' } else { 'OFF' })
    let events: int = (if ($root | path exists) { (glob ($root | path join 'sessions' '**' '*.json') | length) } else { 0 })
    let prompts: int = (prompt-dirs | length)
    print $"trace ($state)"
    print $"  root: ($root)"
    print $"  prompts: ($prompts) · events: ($events)"
    if not (trace-enabled?) { print '  turn it on: fleet trace on' }
}

def prune [keep: int]: nothing -> nothing {
    let dirs: list<string> = (prompt-dirs | sort-by {|dir| $dir | path basename} -r)
    let doomed: list<string> = ($dirs | skip $keep)
    if ($doomed | is-empty) {
        print $"nothing to prune — ($dirs | length) prompts on disk, keep=($keep)"
        return
    }
    rm --recursive --force ...$doomed
    print $"pruned ($doomed | length) prompts, kept the newest ($keep)"
}

def main [
    command?: string
    id?: string
    --limit: int = 20
    --session: string = ''
    --keep: int = 200
    --full
    --json
]: nothing -> nothing {
    let verb: string = ($command | default 'list')
    let promptId: string = ($id | default '')
    match $verb {
        'list' => {
            let rows: list<TraceSummary> = (list-prompts $limit $session)
            if $json { print ($rows | to json) } else { print ($rows | table) }
        }
        'show' => { show $promptId $session $full $json }
        'on' => { toggle true }
        'off' => { toggle false }
        'status' => { status }
        'prune' => { prune $keep }
        _ => {
            print -e $"trace: unknown command '($verb)' — list, show, on, off, status, prune"
            exit 2
        }
    }
}
