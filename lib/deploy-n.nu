# lib/deploy-n.nu — the pure core of the interactive deploy picker: the
# catalog, the selection state (one Pick per app, one cursor), the key table,
# the frame and the picked verbs. A State denotes the whole screen and the
# whole deploy plan: the marked rows, in catalog order, ARE the plan.
#
# aliases: strict
# purity: strict

export type AppName = string
export type AppVerb = string
export type AppNote = string
export type App = record<name: AppName, verb: AppVerb, note: AppNote>
export type Apps = list<App>
export type Cursor = int
export type Delta = int
export type Count = int
export type Code = int
export type OnFlag = bool
export type Pick = record<app: App, on: OnFlag>
export type Picks = list<Pick>
export type State = record<cursor: Cursor, picks: Picks>
export type KeyCode = string
export type ModText = string
export type Mods = list<ModText>
export type Action = string
export type Predicate = closure
export type KeyRule = record<when: Predicate, act: Action>
export type KeyRules = list<KeyRule>
export type LineText = string
export type Lines = list<LineText>
export type VerbText = string
export type VerbTexts = list<VerbText>
export type Failure = record<name: AppName, verb: AppVerb, code: Code>
export type Failures = list<Failure>
export type MessageText = string

# The catalog IS the screen order AND the deploy order: the fork first (its
# swap is the one leg that interrupts an open app), then the three daemons.
# Each verb is the hub's own thin wrapper — the picker never re-implements a
# deploy, it only sequences them.
export const APPS: Apps = [
    {name: 'zcode', verb: 'deploy-fork', note: 'ZCode fork — build, quit, swap, reopen'}
    {name: 'brain', verb: 'deploy-brain', note: 'agent-brain — build, installDist, restart, /ready'}
    {name: 'bot', verb: 'deploy-bot', note: 'ZCode mirror bot — build, install, relaunch'}
    {name: 'whatsdigest', verb: 'deploy-whatsapp', note: 'WhatsApp bot — build, install, relaunch'}
]

# Every app enters as one Pick, in catalog order, all off: the screen and the
# plan share one shape, so a missing or extra row is unrepresentable.
# pure
export def initial [apps: Apps]: nothing -> State {
    {cursor: 0, picks: ($apps | each {|app| {app: $app, on: false}})}
}

# pure
export def toggle [state: State]: nothing -> State {
    let picks: Picks = ($state.picks | enumerate | each {|row|
        let on: OnFlag = (if $row.index == $state.cursor { not $row.item.on } else { $row.item.on })
        {app: $row.item.app, on: $on}
    })
    {cursor: $state.cursor, picks: $picks}
}

# pure
export def move [state: State, delta: Delta]: nothing -> State {
    let count: Count = ($state.picks | length)
    if $count == 0 { return $state }
    let raw: Cursor = ($state.cursor + $delta)
    let cursor: Cursor = ((($raw mod $count) + $count) mod $count)
    {cursor: $cursor, picks: $state.picks}
}

# The key table: one row per accepted key, first match wins, anything else is
# 'ignore' — a plain function of the event's two fields.
# pure
export def action-of [code: KeyCode, mods: Mods]: nothing -> Action {
    let ctrl: OnFlag = ('keymodifiers(control)' in $mods)
    let rows: KeyRules = [
        {when: {|| $code == ' '}, act: 'toggle'}
        {when: {|| $code == 'up'}, act: 'up'}
        {when: {|| $code == 'down'}, act: 'down'}
        {when: {|| $code == 'enter'}, act: 'commit'}
        {when: {|| ($code == 'esc') or ($code == 'q')}, act: 'cancel'}
        {when: {|| ($code == 'c') and $ctrl}, act: 'cancel'}
    ]
    let hits: KeyRules = ($rows | where {|row| do $row.when })
    ($hits | get -o 0.act | default 'ignore')
}

# pure
export def apply [state: State, act: Action]: nothing -> State {
    match $act {
        'up' => (move $state (-1))
        'down' => (move $state 1)
        'toggle' => (toggle $state)
        _ => $state
    }
}

# pure
export def chosen [state: State]: nothing -> Apps {
    ($state.picks | where {|pick| $pick.on} | get app)
}

# pure
export def picked-verbs [state: State]: nothing -> VerbTexts {
    (chosen $state) | get verb
}

# The frame is one screen: help, the four rows with the cursor mark and the
# box, and the footer that spells the deploy plan out loud.
# pure
export def frame [state: State]: nothing -> Lines {
    let help: LineText = 'deploy-n — space toggles · ↑/↓ move · enter deploys · esc cancels'
    let rows: Lines = ($state.picks | enumerate | each {|row|
        let mark: LineText = (if $row.index == $state.cursor { '>' } else { ' ' })
        let box: LineText = (if $row.item.on { '[x]' } else { '[ ]' })
        $"($mark) ($box) ($row.item.app.name)"
    })
    let verbs: VerbTexts = (picked-verbs $state)
    let foot: LineText = (if ($verbs | is-empty) { 'picked: nothing' } else { 'picked: ' + ($verbs | str join ' ') })
    [$help '' ...$rows '' $foot]
}

# pure
export def summary [total: Count, failures: Failures]: nothing -> LineText {
    let failed: Count = ($failures | length)
    if $failed == 0 { $"✅ deploy-n done — ($total) deploys green" } else { $"🛑 deploy-n: ($failed) of ($total) failed" }
}

# pure
export def failure-line [failure: Failure]: nothing -> MessageText {
    $"❌ ($failure.name) ($failure.verb) exit code ($failure.code)"
}
