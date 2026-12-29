#!/opt/homebrew/bin/nu
# english-coach.nu — THE OWNER’S ENGLISH COACHING LAW (owner’s order, 2026-12-12;
# format revised 2026-12-13).
#
# The owner is not a native English speaker and trains every day. Every prompt
# is therefore also a lesson: before any other content, the reply opens with a
# Markdown table — one bullet per correction, the section title in the first
# column (Correct, Grammar, American, Better) — that fixes punctuation and
# grammar with the corrected characters in bold, names the one rule behind the
# fix, gives the most common American phrasing, and one upgraded sentence. The
# prompt is never echoed: the owner knows what they wrote.
#
# This hook is the mechanic: it injects that law into every UserPromptSubmit.
# It carries no linguistics (the model does that); it guarantees the law is
# never forgotten — the same way design-guard serves the Ladder.
#
# Contract: stdin JSON carries `prompt`, `session_id`, `hook_event_name`;
# stdout is the hook JSON answer with `additionalContext`.
# Laws: never break a prompt (every failure swallowed, exit 0 always); the
# hook is read-only — it writes no file and logs nothing, so no prompt
# content can leak and no per-turn noise reaches the session.
#
# aliases: strict
# purity: strict

export type CoachText = string
export type PromptText = string
export type EventName = string
export type HookInput = string
export type IsSubstantive = bool
export type SelftestFlag = bool
export type SelftestRow = record<name: string, got: bool, want: bool>
export type SelftestRows = list<SelftestRow>
export type Fails = list<SelftestRow>
export type Description = string

# boundary: the harness’s hook event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

# THE LAW (static, ~390 tokens, zero external calls — the owner chose
# quality over brevity, 2026-12-12). Single-quoted: the parentheses and
# quotes are literal text here, never subexpressions.
const LAW: CoachText = '✍️ ENGLISH COACH — the owner’s standing rule, EVERY prompt (2026-12-12; format revised 2026-12-13). Open the reply with this block, BEFORE any other content, then a bare `---` line, then the answer. Never echo the owner’s prompt and never write "You said": the owner knows what they wrote — give the correction. A Markdown table, one bullet per correction, American English, the corrected characters in **bold**: a Section/Correction header, then one row per bullet — the section title in the first column (**Correct**, **Grammar**, **American**, **Better**) and the • bullet in the second; a section with two corrections takes two rows. **Correct** — the full corrected sentence, punctuation and grammar fixed, the corrected characters in **bold**; **Grammar** — the error type, *wrong* → **right**, the rule in one line; **American** — the most common everyday American way to say the same idea; **Better** — one upgraded natural sentence to reuse (idiom, collocation or synonym). Rules: pick the ONE most instructive error, not every nit — a second tiny nit only when it is unmistakable (a misspelling, "let’s", capitalization). Judge against these Spanish→English transfer traps: missing subject ("For me, it’s difficult", never "For me is difficult"), adverb placement ("improve my English every day"), adjective order ("native English speaker"), false friends (actually/actualmente, library/librería, embarrassed/embarazada, realize/realizar), verb patterns (want to, avoid -ing, look forward to -ing), verb prepositions (depends on, listen to, think about), "everyday" (adjective) vs "every day" (time phrase). If the prompt is already clean: a **Correct** row with "Natural — no correction." and one **Better** row with ONE upgrade. If there is no English to judge (a bare command, a path, "ok"): one short line only, never invent a correction. Use American spellings (analyze, color, center, organize), never British variants. Tone: didactic, warm, never condescending; name what was already correct when it is. The block is the first lines, the work follows.'

# pure: an empty or whitespace-only prompt is not a prompt
export def substantive? [prompt: PromptText]: nothing -> IsSubstantive {
    ($prompt | str trim | str length) > 0
}

# effect: stdout — the hook contract’s JSON answer
def emit [event: EventName, body: CoachText]: nothing -> nothing {
    { hookSpecificOutput: { hookEventName: $event, additionalContext: $body } } | to json -r | print
}

# effect: stdout — the law’s own proof
def selftest []: nothing -> nothing {
    let cases: SelftestRows = [
        {name: "normal-prompt", got: (substantive? "add the hook now"), want: true}
        {name: "spaced-prompt", got: (substantive? "   hook   "), want: true}
        {name: "empty-prompt", got: (substantive? ""), want: false}
        {name: "blank-prompt", got: (substantive? "   "), want: false}
    ]
    let fails: Fails = ($cases | where {|c| $c.got != $c.want })
    $fails | each {|f| print $"FAIL ($f.name)"} | ignore
    print $"english-coach selftest: ($cases | length) cases, ($fails | length) failures"
    if ($fails | is-not-empty) { exit 1 }
}

# effect: stdin, stdout — the hook contract
def main []: HookInput -> nothing {
    let raw: HookPayload = (try { $in | from json } catch { null })
    let d: Description = ($raw | describe)
    if not ($d starts-with 'record') { exit 0 }
    let isSelftest: SelftestFlag = ($raw | get -o selftest | default false)
    if $isSelftest { selftest; exit 0 }
    let event: EventName = ($raw | get -o hook_event_name | default '')
    if $event != 'UserPromptSubmit' { exit 0 }
    let prompt: PromptText = ($raw | get -o prompt | default '')
    if not (substantive? $prompt) { exit 0 }
    emit 'UserPromptSubmit' $LAW
    exit 0
}
