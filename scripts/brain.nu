#!/opt/homebrew/bin/nu
# brain.nu — the brain at terminal speed: the ergonomics layer over the
# agent-brain CLI (which already does the heavy lifting — REUSE over
# rebuild). One command from any terminal, in place of the full binary path
# and error-prone raw JSON:
#   brain "question"            RAG over the corpus with citations
#   brain "question" --iterate  agentic multi-hop (decompose + fuse; a chat call)
#   brain "question" --k 10     more hits
#   brain --search "text"       search the brain's OWN memories
#   brain --recent              the latest memories
#   brain --save "text" --kind fact   write a memory (fact|decision|preference|summary)
#
# THE TWO-SIDED BRAIN (measured 21/11, the missed tool question): the
# default mode retrieves over the INDEXED CORPUS (docs + code — atemporal
# reference: "how does X work"); event and conversation questions live on
# the MEMORY side (--search / --recent). The memories are ENGLISH (the
# 19/11 normalization) — Spanish memory queries embed against language,
# not content; query them in English. And it NEVER synthesizes prose:
# retrieval only — for a spoken answer ask Z or the bot.
# Every run appends to ~/Library/Logs/brain.log.
#
# aliases: strict

use /Users/lattenero/Scripts/nushell-fp/mods/log.nu *
use /Users/lattenero/Scripts/nushell-fp/mods/proc.nu *
use ../lib/brain.nu *
use ../lib/json-lines.nu *

export type LogPath = string
export type BrainPath = string
export type LineText = string
export type QuestionText = string
export type SearchText = string
export type SaveText = string
export type KindText = string
export type HitsLimit = int
export type IterateFlag = bool
export type Similarity = float
export type RunOut = record<exit_code: int, stdout: string, stderr: string>
export type HitRows = list<HitRow>
export type MemoryRows = list<MemoryRow>
export type RagHits = list<JsonValue>

# The flags→mode classification, the kind cover and the render projections
# live in the pure core (lib/brain.nu, tested); the script keeps the effects.
type Dispatch = record<rag: closure, search: closure, save: closure, recent: closure, usage: closure>

const LOG_FILE: LogPath = "/Users/lattenero/Library/Logs/brain.log"
const BRAIN: BrainPath = "/Users/lattenero/Projects/agent-brain/core/build/install/agent-brain/bin/agent-brain"

$env.config.table.mode = "thin"

# One voice for stdout AND the run log — the shared mod does the work.
def emit [line: LineText]: nothing -> nothing {
    emit-to $LOG_FILE $line
}

def rag-section [q: QuestionText, k: HitsLimit, iterate: IterateFlag]: nothing -> nothing {
    emit $"== rag — ($q) =="
    # The HTTP /rag/query over the CLI `query`: it carries the bilingual
    # ES→EN QueryExpansion leg + RRF fusion the CLI lacks — Spanish corpus
    # questions were score-floor noise through the CLI (measured 21/11).
    let body: LineText = ({query: $q, k: $k, iterate: $iterate} | to json)
    let out: RunOut = (do { ^curl -s -X POST -H 'Content-Type: application/json' -d $body http://127.0.0.1:8765/rag/query } | complete)
    if $out.exit_code != 0 {
        emit $"query failed — (fold-stderr $out | str substring 0..119)"
        return
    }
    let parsed: JsonValue = ($out.stdout | json-or-null "record")
    if ($parsed | describe) == "nothing" {
        emit "query failed — the brain answered a non-JSON body"
        return
    }
    let hits: RagHits = ($parsed | get -o hits | default [])
    if (not ($parsed.relevant? | default true)) {
        let topSim: Similarity = ($parsed.topSimilarity? | default 0 | math round --precision 2)
        emit $"nothing relevant in the corpus — top similarity ($topSim) under the 0.55 floor — measured 22/11: relevant 0.57-0.79, noise 0.43-0.57"
        emit "try `brain --search` for the memory side, or rephrase with the law's own vocabulary"
        return
    }
    if ($hits | is-empty) {
        emit "no hits"
        return
    }
    let rows: HitRows = (hit-rows $hits)
    emit ($rows | table)
    emit $"($hits | length) hits · top source: ($hits | first | get uri)"
}

def search-section [text: SearchText, k: HitsLimit]: nothing -> nothing {
    emit $"== memory search — ($text) =="
    let out: RunOut = (do { ^$BRAIN memory search $text --k $k } | complete)
    if $out.exit_code != 0 {
        emit $"search failed — (fold-stderr $out | str substring 0..119)"
        return
    }
    let rows: MemoryRows = (memory-rows ($out.stdout | from json | get memories))
    if ($rows | is-empty) {
        emit "no memories match"
    } else {
        emit ($rows | table)
    }
}

def recent-section [k: HitsLimit]: nothing -> nothing {
    emit $"== recent memories — last ($k) =="
    let {exit_code: $code, stdout: $stdout}: RunOut = (do { ^$BRAIN memory recent --k $k } | complete)
    if $code != 0 {
        emit "brain degraded: recent unavailable"
        return
    }
    let rows: MemoryRows = (memory-rows ($stdout | from json))
    emit ($rows | table)
}

def save-section [kind: KindText, text: SaveText]: nothing -> nothing {
    if (not ($kind in $KINDS)) {
        emit $"invalid kind '($kind)' — valid: ($KINDS | str join ', ')"
        return
    }
    let out: RunOut = (do { ^$BRAIN memory save $kind $text } | complete)
    if $out.exit_code == 0 {
        emit $"memory saved: ($out.stdout | str trim | str substring 0..119)"
    } else {
        emit $"save failed — (fold-stderr $out | str substring 0..119)"
    }
}

# The dispatch table: mode → closure over the mode record. Data, not flow —
# the same shape as the owner's `commands` map in config.nu. (mode-table and
# pick-mode live in lib/brain.nu: the pure classification, tested.)
def dispatch-table [k: HitsLimit]: nothing -> Dispatch {
    {
        rag: {|c| rag-section $c.text $k $c.iterate}
        search: {|c| search-section $c.text $k}
        save: {|c| save-section $c.kind $c.text}
        recent: {|c| recent-section $k}
        usage: {|c| emit 'corpus reference lookups: brain "how does X work" · event/conversation lookups: brain --search "what happened" (memories are ENGLISH — query in English) · --save t --kind K · --recent'}
    }
}

def main [
    question?: QuestionText  # RAG query with citations (the default mode)
    --k: HitsLimit = 5       # hits/rows to return
    --iterate                # agentic multi-hop: decompose + fuse (spends a chat call)
    --search: SearchText     # search the brain's OWN memories
    --save: SaveText         # save a memory (pair with --kind)
    --kind: KindText = "fact"  # memory kind: fact|decision|preference|summary
    --recent                 # the latest memories
]: nothing -> nothing {
    let flags: Flags = {question: $question, search: $search, save: $save, kind: $kind, recent: $recent, iterate: $iterate}
    let cmd: ModeCmd = (pick-mode $flags)
    let dispatch: Dispatch = (dispatch-table $k)
    do ($dispatch | get $cmd.mode) $cmd
}
