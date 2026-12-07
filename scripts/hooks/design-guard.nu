#!/opt/homebrew/bin/nu
# design-guard.nu — THE DENOTATIONAL LADDER, served at the design moment.
#
# The giant linter's two existing halves fire at WRITE time (rag-guard
# retrieval + anti-pattern-lint mechanics); the semantic decisions — curry
# vs functor vs applicative vs ADT — happen BEFORE, when the design is
# born. This hook is that third half (owner's order, 22/11: make it shine
# — the ecosystem must tell the LLM to build with denotational structure).
#
# The two design moments it watches:
#   · PreToolUse(Write) where the file DOES NOT EXIST — a new module is
#     being born; the Ladder rides as additionalContext before the first
#     line lands.
#   · UserPromptSubmit carrying design intent (a new script/module/command
#     asked, a refactor designed) — the Ladder joins the prompt's context.
#     EVERY substantive prompt (>= 12 trimmed chars) also gets a bounded
#     corpus-law attempt; a non-design work prompt receives law hits only,
#     never the unrelated Ladder.
#
# The method is Conal Elliott's denotational design (LambdaJam 2015, "from
# meanings to programs"): form first, choose the denotation, specify by
# equations, check the homomorphism — a failing law is a DESIGN SIGNAL.
# The answers map onto OUR stdlib (nushell-fp, kap, fp-kb), so the Ladder
# names the piece instead of the theory.
#
# aliases: strict
# purity: strict

export type LadderText = string
export type SourceExt = string
export type SourceExts = list<SourceExt>
export type SelfPath = path
export type QueryBudget = duration
export type LedgerPath = path
export type StemText = string
export type PromptText = string
export type HookInput = string
export type EventName = string
export type SessionId = string
export type ToolName = string
export type FilePath = string
export type BodyText = string
export type CanonText = string
export type TitleText = string
export type WordText = string
export type StartedAt = datetime
export type LatencyMs = int
export type Description = string
export type PromptPattern = string
export type Patterns = list<PromptPattern>
export type DesignFlag = bool
export type NeedsRagFlag = bool
export type IsSourceFlag = bool
export type SelftestFlag = bool
export type SelftestRow = record<name: string, got: bool, want: bool>
export type SelftestRows = list<SelftestRow>
export type Fails = list<SelftestRow>
export type Lines = list<BodyText>

# boundary: the harness's hook event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

# THE LADDER (static, ~350 tokens, zero external calls — prompt-laws' own
# economy). Single-quoted: parens are literal text here, never subexprs.
const LADDER: LadderText = '🪜 DENOTATIONAL LADDER — design this, do not code it yet. (0) FORM FIRST: name the values and operations before any implementation; if the form is hard to say, the design is wrong. (1) THE MEANING: what does each type DENOTE, stripped of implementation? Say it in one sentence — that sentence becomes the file header ADR line. (2) THE EIGHT QUESTIONS — every answer is an existing stdlib piece, compose it, new code is the LAST resort: · can it fail → Result as VALUE (nushell-fp attempt/ok/err; Kotlin CE channel) — never thrown across logic, never null-probed · many shapes of one thing → ADT: tagged record + type alias (Opt/Res; Kotlin sealed) · dispatch on data → PRIORITY TABLE: predicate rows, payload closures AS THUNKS — rows pick the branch, only the winner pays · independent pieces → applicative parallelism (traverse-jobs / build-record-jobs; kap .with) · combining n things → monoid: define empty+combine, fold-map does the rest · expensive or conditional work → defer it (closures are thunks, lazy.nu; guards before builds; filter EARLY in pipelines) · effects → the EDGES only (complete records at the boundary, emit-to for the voice) — the core stays pure · external data → parse-don-t-validate: parse ONCE into tagged records; traverse-validated collects ALL errors. (3) THE HOMOMORPHISM CHECK: the meaning of the whole must follow from the meanings of the parts — a failing law is a DESIGN SIGNAL: redesign the denotation, never patch the code. (4) Then, and only then, code — minimal, typed, tested.'

# The new-file extensions worth a Ladder (the fleet's source surfaces).
const SOURCE_EXT: SourceExts = [".nu" ".kt" ".kts" ".ts" ".tsx" ".mjs" ".js" ".py" ".hs"]

# The shared query helper owns the HTTP deadline and the fail-silent boundary.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'brain-query.nu')
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

export type LawHits = list<LawHit>

const CANON_BUDGET: QueryBudget = 5sec
const PROMPT_BUDGET: QueryBudget = 5sec
const LEDGER: LedgerPath = '/Users/lattenero/.zcode/hooks/state/rag-guard.tsv'

# effect: shell — the brain query for the concept's Canon hits
def canon-hits [stem: StemText]: nothing -> CanonText {
    let words: WordText = ($stem | str replace -a -r '(?<=[a-z])(?=[A-Z])' ' ' | str lowercase)
    let hits: LawHits = (query-brain $"($words) law canon" 3 $CANON_BUDGET)
    let titles: TitleText = (format-titles $hits)
    if ($titles | is-empty) { return '' }
    $"CANON NOW — top hits for this concept:
($titles)"
}

# At the design prompt itself, retrieve the laws that match the question.
# The prompt is never logged; the audit target is the literal word "prompt".
# effect: shell, filesystem — query and audit row
def design-laws [prompt: PromptText]: nothing -> LawAnswer {
    let started: StartedAt = (date now)
    let hits: LawHits = (law-hits $prompt 12 2 $PROMPT_BUDGET)
    let latencyMs: LatencyMs = ((((date now) - $started) / 1ms) | math floor)
    audit $LEDGER 'prompt' ($hits | length) $latencyMs (not ($hits | is-empty))
    {text: (format-laws $hits), hits: ($hits | length), latencyMs: $latencyMs}
}

# THE design-intent classifier, PURE (testable without a prompt): the
# creation of a new artifact or an architecture/refactor ask. Bug fixes,
# status questions and plain conversations do NOT fire — the Ladder is
# served at design moments, not everywhere.
# pure
export def design-intent? [prompt: PromptText]: nothing -> DesignFlag {
    let p: PromptText = ($prompt | str lowercase)
    let asks: Patterns = [
        'nuev[oa] (script|módulo|module|comando|command|librería|lib|helper|daemon|skill)'
        '(cre|hac)[eéaá]+(te|me)? ?(un|una|el|la)? ?(script|módulo|module|comando|command|librería|lib|helper|daemon)'
        '(write|create|build) (me )?(a |an )?(new )?(script|module|command|library|helper|daemon)'
        'refactor'
        'redise'
        'redesign'
        'arquitect'
        'architect'
        'denotacion'
        'denotational'
        'diseñ'
        'design'
    ]
    ($asks | any {|a| $p =~ $a })
}

# A prompt longer than 12 trimmed characters is a substantive retrieval
# candidate. The gate is NOT a keyword list: an engineering prompt that never
# says "design" still gets the same bounded corpus attempt.
# pure
export def needs-prompt-rag? [prompt: PromptText]: nothing -> NeedsRagFlag {
    ($prompt | str trim | str length) >= 12
}

# effect: stdout — the hook contract's JSON answer
def emit [event: EventName, body: BodyText]: nothing -> nothing {
    { hookSpecificOutput: { hookEventName: $event, additionalContext: $body } } | to json -r | print
}

# The exact body a design moment receives: the Ladder for a design ask, the
# retrieved laws alone for a work prompt, both when a design has hits.
# pure
export def body-of [design: DesignFlag, canon: CanonText]: nothing -> BodyText {
    let ladder: Lines = (if $design { [$LADDER] } else { [] })
    let law: Lines = (if ($canon | is-empty) { [] } else { [$canon] })
    ($ladder | append $law | str join "\n\n")
}

# effect: stdout — the classifier's own proof
def selftest []: nothing -> nothing {
    let cases: SelftestRows = [
        {name: "new-script-es", got: (design-intent? "haceme un nuevo script que limpie ram"), want: true}
        {name: "create-module-es", got: (design-intent? "creá un módulo de parsing"), want: true}
        {name: "refactor", got: (design-intent? "refactoré el dispatcher"), want: true}
        {name: "design-en", got: (design-intent? "design the new ingestion module"), want: true}
        {name: "redesign", got: (design-intent? "rediseñá la ingesta"), want: true}
        {name: "bugfix-NOT-design", got: (design-intent? "arreglá el bug del scroll"), want: false}
        {name: "status-NOT_design", got: (design-intent? "cómo va el deploy?"), want: false}
        {name: "chat-NOT_design", got: (design-intent? "me encanta como quedó"), want: false}
        {name: "work-prompt-rag", got: (needs-prompt-rag? "improve retrieval rank 1 in the current code"), want: true}
        {name: "short-prompt-no-rag", got: (needs-prompt-rag? "ok"), want: false}
        {name: "short-thanks-no-rag", got: (needs-prompt-rag? "thanks"), want: false}
    ]
    let fails: Fails = ($cases | where {|c| $c.got != $c.want })
    $fails | each {|f| print $"FAIL ($f.name)"} | ignore
    print $"design-guard selftest: ($cases | length) cases, ($fails | length) failures"
    if ($fails | is-not-empty) { exit 1 }
}

# effect: shell, trace, stdout — one substantive prompt's design moment
def prompt-moment [sid: SessionId, prompt: PromptText]: nothing -> nothing {
    trace-start $sid $prompt | ignore
    if not (needs-prompt-rag? $prompt) {
        trace-event $sid 'design-guard' 'skip' 'prompt' --latency 0 --text 'shorter than 12 chars'
        return
    }
    let answer: LawAnswer = (design-laws $prompt)
    let design: DesignFlag = (design-intent? $prompt)
    let body: BodyText = (body-of $design $answer.text)
    if ($body | is-empty) {
        trace-event $sid 'design-guard' 'silence' 'prompt' --hits 0 --latency $answer.latencyMs --text 'no law hit'
        return
    }
    emit 'UserPromptSubmit' $body
    trace-event $sid 'design-guard' 'inject' 'prompt' --chars ($body | str length) --hits $answer.hits --latency $answer.latencyMs --text $body
}

# effect: shell, trace, stdout — the new-file moment of a Write
def tool-moment [sid: SessionId, payload: HookPayload]: nothing -> nothing {
    let tool: ToolName = ($payload | get -o tool_name | default '')
    if $tool != 'Write' { return }
    let path: FilePath = ($payload | get -o tool_input.file_path | default '')
    let isSource: IsSourceFlag = ($SOURCE_EXT | any {|e| $path | str ends-with $e })
    if not $isSource { return }
    # THE NEW-FILE MOMENT: the design fires when the module is BEING BORN —
    # an existing file's edit is write-time, the other halves' territory.
    if ($path | path exists) { return }
    # U9: for a HASKELL module being born, the Canon speaks live — its top
    # hits for the concept join the Ladder (5 s budget, fail-open: a slow
    # brain delays no design). The other languages keep the Ladder alone.
    let canon: CanonText = (if ($path | str ends-with '.hs') {
        canon-hits ($path | path parse | get stem)
    } else { '' })
    let body: BodyText = (body-of true $canon)
    emit 'PreToolUse' $body
    trace-event $sid 'design-guard' 'inject' $path --tool 'Write' --chars ($body | str length) --hits 0 --text $body
}

# effect: stdin, shell, trace, stdout — the hook contract
def main []: HookInput -> nothing {
    let raw: HookPayload = (try { $in | from json } catch { null })
    let d: Description = ($raw | describe)
    if not ($d starts-with 'record') { exit 0 }
    let isSelftest: SelftestFlag = ($raw | get -o selftest | default false)
    if $isSelftest { selftest; exit 0 }
    let event: EventName = ($raw | get -o hook_event_name | default '')
    let sid: SessionId = ($raw | get -o session_id | default '')
    if $event == 'UserPromptSubmit' {
        let prompt: PromptText = ($raw | get -o prompt | default '')
        prompt-moment $sid $prompt
        exit 0
    }
    if $event == 'PreToolUse' {
        tool-moment $sid $raw
        exit 0
    }
    exit 0
}
