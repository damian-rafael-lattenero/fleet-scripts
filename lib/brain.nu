# lib/brain.nu — the pure core of brain.nu: the flag→mode classification
# (a priority table, never a branch chain), the cover set of memory kinds,
# and the two render projections (hits, memories). The script keeps the
# effects (curl, the CLI, the log voice).
#
# aliases: strict

export type ModeName = string
export type KindName = string
export type KindNames = list<KindName>
export type MaybeText = oneof<string, nothing>
export type Predicate = closure
export type Flag = bool
export type Score = float
export type TitleText = string
export type WhatText = string
export type MemoryId = int
export type MemoryText = string

export type ModeRow = record<mode: ModeName, when: Predicate>
export type ModeRows = list<ModeRow>
export type Flags = record<question: MaybeText, search: MaybeText, save: MaybeText, kind: KindName, recent: Flag, iterate: Flag>
export type ModeCmd = record<mode: ModeName, text: MaybeText, kind: KindName, iterate: Flag>
export type HitRow = record<score: Score, title: TitleText, what: WhatText>
export type HitRows = list<HitRow>
export type MemoryRow = record<id: MemoryId, kind: KindName, memory: MemoryText>
export type MemoryRows = list<MemoryRow>

# boundary: the brain CLI's RAG hits and memories are untrusted JSON; each field is projected once below.
export type BrainRows = list<any>

export const KINDS: KindNames = [fact decision preference summary]

# The mode table: priority-ordered predicates — the FIRST row whose predicate
# holds wins. The precedence lives in the ROW ORDER, not in nested branches;
# adding a mode = adding a row (search > save > recent > rag > usage).
export def mode-table []: nothing -> ModeRows {
    [
        {mode: "search", when: {|f| $f.search != null}}
        {mode: "save", when: {|f| $f.save != null}}
        {mode: "recent", when: {|f| $f.recent}}
        {mode: "rag", when: {|f| $f.question != null}}
        {mode: "usage", when: {|f| true}}
    ]
}

# parse-don't-validate: flags classified ONCE into one uniform payload —
# text is the mode's primary input (question ?? search ?? save).
export def pick-mode [f: Flags]: nothing -> ModeCmd {
    let winner: ModeRow = (mode-table | where {|row| do $row.when $f } | first)
    {
        mode: $winner.mode
        text: ($f.question? | default ($f.search? | default $f.save?))
        kind: $f.kind
        iterate: $f.iterate
    }
}

# The RAG hit projection: score rounded to 3 decimals (missing → 0.0),
# newlines flattened, content cut at 70 chars.
export def hit-rows [hits: BrainRows]: nothing -> HitRows {
    $hits | each {|h|
        {
            score: ($h.score? | default 0.0 | math round --precision 3)
            title: ($h.title? | default "")
            what: ($h.content? | default "" | str replace -a "\n" " " | str substring 0..69)
        }
    }
}

# The memory projection: content cut at 80 chars, id/kind passthrough.
export def memory-rows [memories: BrainRows]: nothing -> MemoryRows {
    $memories | each {|m| {id: $m.id, kind: $m.kind, memory: ($m.content | str substring 0..79)} }
}
