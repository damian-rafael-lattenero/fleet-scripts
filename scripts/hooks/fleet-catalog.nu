#!/opt/homebrew/bin/nu
# fleet-catalog.nu — deterministic fleet-verb matcher for every prompt.
#
# On UserPromptSubmit, tokenize the prompt and rank the hub's verb catalogue by
# pure lexical rules (lib/fleet.nu match-catalog: name/argument/description
# token hits, no model call). When a strong match exists, inject a short hint
# block with the candidate verbs so the model can call `fleet <verb> --help` —
# suggestions only, never an automatic command. Silence looks the same as no
# match: nothing printed, exit 0.
#
# Contract: stdin JSON carries prompt, session_id, hook_event_name; stdout is
# the hook JSON answer with additionalContext. Same law as english-coach: never
# break a prompt (every failure swallowed, exit 0 always); read-only, no files.
#
# aliases: strict
# purity: strict

use /Users/lattenero/Scripts/lib/fleet.nu [hint-block, match-catalog, CatalogRows, MatchRows]
use /Users/lattenero/Scripts/lib/catalog.nu [catalog-all]

export type PromptText = string
export type EventName = string
export type HookInput = string
export type HintText = string
export type Description = string
export type HintLimit = int

# boundary: the harness's hook event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

const HINTS: HintLimit = 3

# effect: filesystem — reads the hub scripts; the caller swallows any failure
def hint-for [prompt: PromptText]: nothing -> HintText {
    let rows: CatalogRows = (catalog-all)
    let matches: MatchRows = (match-catalog $rows $prompt)
    (hint-block $matches $HINTS)
}

# effect: stdout — the hook contract's JSON answer
def emit [event: EventName, body: HintText]: nothing -> nothing {
    { hookSpecificOutput: { hookEventName: $event, additionalContext: $body } } | to json -r | print
}

# effect: stdin, stdout — the hook contract: always exit 0, silent on any failure
def main []: HookInput -> nothing {
    let raw: HookPayload = (try { $in | from json } catch { null })
    let d: Description = ($raw | describe)
    if not ($d starts-with 'record') { exit 0 }
    let event: EventName = ($raw | get -o hook_event_name | default '')
    if $event != 'UserPromptSubmit' { exit 0 }
    let prompt: PromptText = ($raw | get -o prompt | default '')
    if (($prompt | str trim) | is-empty) { exit 0 }
    let block: HintText = (try { hint-for $prompt } catch { '' })
    if ($block | is-empty) { exit 0 }
    emit 'UserPromptSubmit' $block
    exit 0
}
