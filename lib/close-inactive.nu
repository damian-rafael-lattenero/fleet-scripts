# lib/close-inactive.nu — the pure core of `fleet close-inactive`: the JXA
# snapshot of the front Ghostty window, the idle-shell predicate, the per-tab
# verdict table and the close AppleScript. The script keeps the edges:
# osascript, ps and the close call.
#
# The denotation: a tab is idle when every terminal in it has the parked
# interactive shell in the foreground — Ghostty's own shell-integration marker
# on the foreground process (`--execute use ghostty`). Anything else is work
# in progress. The reset opens one fresh clean tab (home) and closes every
# idle tab — the selected one included; busy tabs stay open.
#
# aliases: strict
# purity: strict

use ./tab.nu [apple-quote]

export type TabId = string
export type TabIds = list<TabId>
export type WindowId = string
export type TabName = string
export type TabIndex = int
export type Pid = int
export type Pids = list<Pid>
export type ProcArgs = string
export type ProcText = string
export type ProcHit = record<pid: string, args: string>
export type ProcHits = list<ProcHit>
export type TtyName = string
export type CwdText = string
export type TerminalRow = record<id: string, pid: Pid, tty: TtyName, cwd: CwdText>
export type Terminals = list<TerminalRow>
export type TabRow = record<id: TabId, selected: bool, index: TabIndex, name: TabName, terminals: Terminals>
export type Tabs = list<TabRow>
export type Snapshot = record<window: string, tabs: Tabs>
export type ProcRow = record<pid: Pid, args: ProcArgs>
export type Procs = list<ProcRow>
export type TabState = string
export type TabVerdict = record<id: TabId, index: TabIndex, name: TabName, state: TabState>
export type TabVerdicts = list<TabVerdict>
export type ScriptText = string
export type JsText = string
export type Lines = list<string>
export type QuotedIds = list<string>
export type Closure = closure
export type TabRule = record<when: Closure, keep: Closure>
export type TabRules = list<TabRule>

# The JXA snapshot of the front Ghostty window: its id and every tab with its
# selected flag, index, title and terminals (id, foreground pid, tty, cwd).
# No window answers an empty snapshot, never an error.
# pure
export def enum-script []: nothing -> JsText {
    let lines: Lines = [
        'const app = Application("Ghostty");'
        'let out = {window: "", tabs: []};'
        'if (app.windows().length > 0) {'
        '  const w = app.frontWindow();'
        '  out = {'
        '    window: w.id(),'
        '    tabs: w.tabs().map(t => ({'
        '      id: t.id(),'
        '      selected: t.selected(),'
        '      index: t.index(),'
        '      name: t.name(),'
        '      terminals: t.terminals().map(x => ({'
        '        id: x.id(),'
        '        pid: x.pid(),'
        '        tty: x.tty(),'
        '        cwd: x.workingDirectory()'
        '      }))'
        '    }))'
        '  };'
        '}'
        'JSON.stringify(out);'
    ]
    ($lines | str join (char nl))
}

# The idle test: a foreground process carrying Ghostty's shell-integration
# marker (`--execute use ghostty`) is the interactive shell parked at its
# prompt. Anything else is work in progress.
# pure
export def at-prompt? [args: ProcArgs]: nothing -> bool {
    ($args | str contains '--execute use ghostty')
}

# Ghostty's scripting ids are `tab-<hex>`; the safe charset keeps an id literal
# inside the AppleScript text. An id outside it is never closed.
# pure
export def safe-id? [id: string]: nothing -> bool {
    ($id =~ '^[A-Za-z0-9-]+$')
}

# `ps -ww -p <pids> -o pid=,args=` output as typed rows: pid and the full
# command line. Lines without a numeric pid are dropped, never an error.
# pure
export def parse-procs [output: ProcText]: nothing -> Procs {
    $output
    | lines
    | each {|line|
        let hit: ProcHits = ($line | parse -r '^\s*(?<pid>\d+)\s+(?<args>.+)$')
        if ($hit | is-empty) { null } else { {pid: ($hit.0.pid | into int), args: ($hit.0.args | str trim)} }
    }
    | compact
}

# One verdict per tab, by a priority table with thunk payloads: an id that
# cannot enter the AppleScript, a tab with no terminal, or a tab with any
# terminal whose foreground process is not the parked shell is `busy`; the
# rest are `idle`. The selected tab gets no special verdict: it is replaced by
# the fresh tab the reset opens.
# pure
export def classify-tabs [tabs: Tabs, procs: Procs]: nothing -> TabVerdicts {
    $tabs | each {|tab|
        let pids: Pids = ($tab.terminals | each {|t| $t.pid})
        let parked: Closure = {||
            $pids | all {|pid|
                let args: ProcArgs = ($procs | where {|p| $p.pid == $pid} | each {|p| $p.args} | first | default '')
                at-prompt? $args
            }
        }
        let rows: TabRules = [
            {when: {|| not (safe-id? $tab.id)}, keep: {|| 'busy'}}
            {when: {|| ($pids | is-empty)}, keep: {|| 'busy'}}
            {when: $parked, keep: {|| 'idle'}}
            {when: {|| true}, keep: {|| 'busy'}}
        ]
        let state: TabState = ($rows | where {|row| do $row.when} | first | get keep | do $in)
        {id: $tab.id, index: $tab.index, name: $tab.name, state: $state}
    }
}

# The tab ids to close: the verdicts whose state is `idle`, in tab order.
# pure
export def idle-ids [verdicts: TabVerdicts]: nothing -> TabIds {
    $verdicts | where {|v| $v.state == 'idle'} | each {|v| $v.id}
}

# The window reset script: open one fresh clean tab (home as its working
# directory) in the named window FIRST, then close the given tabs by scripting
# id. Each id is resolved against the live tab list just before its own close:
# a tab reference collected up front is positional, so after one close the
# next would hit the wrong tab.
# pure
export def reset-script [window: WindowId, ids: TabIds, home: CwdText]: nothing -> ScriptText {
    let quoted: QuotedIds = ($ids | each {|id| '"' + (apple-quote $id) + '"' })
    let win: WindowId = (apple-quote $window)
    let dir: CwdText = (apple-quote $home)
    let lines: Lines = [
        'tell application "Ghostty"'
        ('  set w to first window whose id is "' + $win + '"')
        '  set cfg to new surface configuration'
        ('  set initial working directory of cfg to "' + $dir + '"')
        '  set t to new tab in w with configuration cfg'
        ('  set targets to {' + ($quoted | str join ', ') + '}')
        '  set closed to 0'
        '  repeat with tid in targets'
        '    set tidText to (tid as text)'
        '    set done to false'
        '    repeat with ww in windows'
        '      if not done then'
        '        repeat with tt in (tabs of ww)'
        '          if not done then'
        '            if (id of tt) is tidText then'
        '              close tab tt'
        '              set closed to closed + 1'
        '              set done to true'
        '            end if'
        '          end if'
        '        end repeat'
        '      end if'
        '    end repeat'
        '  end repeat'
        '  return closed'
        'end tell'
    ]
    ($lines | str join (char nl))
}
