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

# THE LADDER (static, ~350 tokens, zero external calls — prompt-laws' own
# economy). Single-quoted: parens are literal text here, never subexprs.
const LADDER: string = '🪜 DENOTATIONAL LADDER — design this, do not code it yet. (0) FORM FIRST: name the values and operations before any implementation; if the form is hard to say, the design is wrong. (1) THE MEANING: what does each type DENOTE, stripped of implementation? Say it in one sentence — that sentence becomes the file header ADR line. (2) THE EIGHT QUESTIONS — every answer is an existing stdlib piece, compose it, new code is the LAST resort: · can it fail → Result as VALUE (nushell-fp attempt/ok/err; Kotlin CE channel) — never thrown across logic, never null-probed · many shapes of one thing → ADT: tagged record + type alias (Opt/Res; Kotlin sealed) · dispatch on data → PRIORITY TABLE: predicate rows, payload closures AS THUNKS — rows pick the branch, only the winner pays · independent pieces → applicative parallelism (traverse-jobs / build-record-jobs; kap .with) · combining n things → monoid: define empty+combine, fold-map does the rest · expensive or conditional work → defer it (closures are thunks, lazy.nu; guards before builds; filter EARLY in pipelines) · effects → the EDGES only (complete records at the boundary, emit-to for the voice) — the core stays pure · external data → parse-don-t-validate: parse ONCE into tagged records; traverse-validated collects ALL errors. (3) THE HOMOMORPHISM CHECK: the meaning of the whole must follow from the meanings of the parts — a failing law is a DESIGN SIGNAL: redesign the denotation, never patch the code. (4) Then, and only then, code — minimal, typed, tested.'

# The new-file extensions worth a Ladder (the fleet's source surfaces).
const SOURCE_EXT: list<string> = [".nu" ".kt" ".kts" ".ts" ".tsx" ".mjs" ".js" ".py" ".hs"]

# The shared query helper owns the HTTP deadline and the fail-silent boundary.
const SELF: path = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'brain-query.nu')
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

const CANON_BUDGET: duration = 12sec
const PROMPT_BUDGET: duration = 12sec
const LEDGER: path = '/Users/lattenero/.zcode/hooks/state/rag-guard.tsv'

def canon-hits [stem: string]: nothing -> string {
    let words: string = ($stem | str replace -a -r '(?<=[a-z])(?=[A-Z])' ' ' | str lowercase)
    let hits: list<LawHit> = (query-brain $"($words) law canon" 3 $CANON_BUDGET)
    let titles: string = (format-titles $hits)
    if ($titles | is-empty) { '' } else {
        $"CANON NOW — top hits for this concept:
($titles)"
    }
}

# At the design prompt itself, retrieve the laws that match the question.
# The prompt is never logged; the audit target is the literal word "prompt".
def design-laws [prompt: string]: nothing -> LawAnswer {
    let started: datetime = (date now)
    let hits: list<LawHit> = (law-hits $prompt 12 2 $PROMPT_BUDGET)
    let latencyMs: int = ((((date now) - $started) / 1ms) | math floor)
    audit $LEDGER 'prompt' ($hits | length) $latencyMs (not ($hits | is-empty))
    {text: (format-laws $hits), hits: ($hits | length), latencyMs: $latencyMs}
}

# THE design-intent classifier, PURE (testable without a prompt): the
# creation of a new artifact or an architecture/refactor ask. Bug fixes,
# status questions and plain conversations do NOT fire — the Ladder is
# served at design moments, not everywhere.
def design-intent? [prompt: string]: nothing -> bool {
    let p: string = ($prompt | str lowercase)
    let asks: list<string> = [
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
def needs-prompt-rag? [prompt: string]: nothing -> bool {
    ($prompt | str trim | str length) >= 12
}

def emit [event: string, body: string]: nothing -> nothing {
    { hookSpecificOutput: { hookEventName: $event, additionalContext: $body } } | to json -r | print
}

# The exact body a design moment receives: the Ladder for a design ask, the
# retrieved laws alone for a work prompt, both when a design has hits.
def body-of [design: bool, canon: string]: nothing -> string {
    if ($canon | is-empty) {
        if $design { $LADDER } else { '' }
    } else {
        if $design { $LADDER + "\n\n" + $canon } else { $canon }
    }
}

def selftest []: nothing -> nothing {
    let cases: list<record<name: string, got: bool, want: bool>> = [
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
    let fails: list<record> = ($cases | where {|c| $c.got != $c.want })
    for f in $fails { print $"FAIL ($f.name)" }
    print $"design-guard selftest: ($cases | length) cases, ($fails | length) failures"
    if ($fails | is-not-empty) { exit 1 }
}

def main []: string -> nothing {
    let payload: record = ($in | from json)
    if ($payload | get -o selftest | default false) { selftest; return }
    let event: string = ($payload | get -o hook_event_name | default '')
    let sid: string = ($payload | get -o session_id | default '')
    if $event == 'UserPromptSubmit' {
        let prompt: string = ($payload | get -o prompt | default '')
        trace-start $sid $prompt | ignore
        if (needs-prompt-rag? $prompt) {
            let answer: LawAnswer = (design-laws $prompt)
            let design: bool = (design-intent? $prompt)
            let body: string = (body-of $design $answer.text)
            if not ($body | is-empty) {
                emit 'UserPromptSubmit' $body
                trace-event $sid 'design-guard' 'inject' 'prompt' --chars ($body | str length) --hits $answer.hits --latency $answer.latencyMs --text $body
            } else {
                trace-event $sid 'design-guard' 'silence' 'prompt' --hits 0 --latency $answer.latencyMs --text 'no law hit'
            }
        } else {
            trace-event $sid 'design-guard' 'skip' 'prompt' --latency 0 --text 'shorter than 12 chars'
        }
        exit 0
    }
    if $event == 'PreToolUse' {
        let tool: string = ($payload | get -o tool_name | default '')
        if $tool != 'Write' { exit 0 }
        let input: record = ($payload | get -o tool_input | default {})
        let path: string = ($input | get -o file_path | default '')
        let isSource: bool = ($SOURCE_EXT | any {|e| $path | str ends-with $e })
        # THE NEW-FILE MOMENT: the design fires when the module is BEING
        # BORN — an existing file's edit is write-time, the other halves'
        # territory
        if $isSource and (not ($path | path exists)) {
            # U9: for a HASKELL module being born, the Canon speaks live —
            # its top hits for the concept join the Ladder (5 s budget,
            # fail-open: a slow brain delays no design). The other languages
            # keep the static Ladder alone.
            let canon: string = (if ($path | str ends-with '.hs') {
                canon-hits ($path | path parse | get stem)
            } else { '' })
            let body: string = (body-of true $canon)
            emit 'PreToolUse' $body
            trace-event $sid 'design-guard' 'inject' $path --tool 'Write' --chars ($body | str length) --hits 0 --text $body
        }
        exit 0
    }
    exit 0
}
