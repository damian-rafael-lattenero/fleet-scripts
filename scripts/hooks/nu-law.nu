#!/opt/homebrew/bin/nu
# nu-law.nu — ONE process for every .nu edit gate: the typing law, the
# anti-pattern lint and the English law, in that precedence order.
#
# Denotation: this hook denotes «the verdict of this write against the code
# laws» — a deny carrying one law citation, or a merged advisory block. The
# three checks share the same payload and the same incoming text, so one
# dispatcher removes two process spawns per write without losing a rule.
#
# Laws:
#  · .nu files: typing denies first, then the lint (AST + regex). The English
#    law advises on every source extension the old hook covered.
#  · deny = exit 2 + stderr (the model reads the reason); warn = ONE
#    additionalContext JSON block carrying every advisory of this write.
#  · every check is total: a fragment that cannot be judged passes to the
#    next check, never a crash.
#  · the trace records hook=nu-law, with the rule's exact text.

const DENIALS: path = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The trace boundary: the merged verdict is one event per decision.
const SELF: path = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# The AST leg's deadline (the event-bound law): a wedged node must never
# block a write past this bound — the regex fallback covers the AST-down case.
const AST_BUDGET: duration = 5sec

# One gate's answer, flat: the deny (rule + exact message) or the advisories
# this write earned. The dispatcher owns the exit code and the one voice.
type GateVerdict = record<deny: bool, rule: string, message: string, warnings: list<string>>

# The denial ledger: ONE tab-separated line per deny (ts, session, hook, rule,
# language, target), written right before the deny. It never moves the
# verdict: a failed write is dropped and the deny goes out unchanged.
def log-denial [log: path, sid: string, hook: string, rule: string, language: string, target: string]: nothing -> nothing {
    try {
        mkdir ($log | path dirname)
        [(date now | format date '%FT%T%:z') $sid $hook $rule $language ($target | str replace -a "\t" ' ' | str replace -a "\n" ' ' | str replace -a "\r" ' ' | str substring 0..119)]
        | str join "\t"
        | $"($in)\n"
        | save --append $log
    } catch { }
}

def empty-verdict []: nothing -> GateVerdict {
    {deny: false, rule: '', message: '', warnings: []}
}

# ── the typing law (was nushell-typing.nu) ────────────────────────────────

def untyped-params [params: string]: nothing -> list<string> {
    $params
    | split row ','
    | each {|p| $p | str trim }
    | where {|p| (not ($p | is-empty)) and (not ($p | str starts-with '--')) and (not ($p =~ ':')) }
}

def defs-without-signature [src: string]: nothing -> list<string> {
    let todos: table = ($src | parse -r 'def\s+(?<n>[\w\-!]+)\s*\[(?<p>[^\]]*)\]' | uniq-by n)
    let withSig: list<string> = ($src | parse -r 'def\s+(?<n>[\w\-!]+)\s*\[[^\]]*\]\s*:' | get -o n | default [])
    $todos | where {|d| not ($d.n in $withSig) } | get -o n | default []
}

def untyped-bindings [src: string]: nothing -> list<string> {
    let all: list<string> = ($src | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*=' | get -o n | default [])
    let typed: list<string> = ($src | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*:' | get -o n | default [])
    $all | where {|n| not ($n in $typed) } | uniq
}

# Agent micro-errors (6/11, x4 that day): PROSE in literal parens inside
# $"..." — the parser reads it as a command call and it explodes at runtime.
# 11/11 (fork.nu: prose parens ate a deploy announce): comma-less prose
# counts too — 3+ consecutive lowercase words with no $, | or digits is not
# a legal subexpression. Real ones: ($var), (cmd), (cmd | pipeline),
# (ansi cyan) — none match.
def prose-in-interpolation [src: string]: nothing -> list<string> {
    $src
    | lines
    | where {|l| ($l =~ '\$\"') and (($l =~ '\((?!\$)[a-záéíóúüñ]+[,:;]') or ($l =~ '\((?!\$)[a-záéíóúüñ]+(?: [a-záéíóúüñ]+){2,}\)')) }
    | each {|l| $l | str substring 0..120 }
}

# REACTIVE LAW: a blind sleep of 10s or more is forbidden (job spawn/send/recv
# --timeout, or watch). Shorter sleeps stay legal as measured retry-gaps
# (e.g. the 2s bootout->bootstrap race gap).
def long-sleep [src: string]: nothing -> string {
    let matches: table = ($src | parse -r '(?i)\bsleep\s+(?<n>\d+(?:\.\d+)?)\s*(?<u>seconds?|secs?|min(?:ute)?s?|m|hours?|hr|h)?\b')
    let offender: string = ($matches
    | where {|mm|
        let f: float = (match $mm.u {
            null => 1.0
            's' => 1.0
            'sec' => 1.0
            'secs' => 1.0
            'second' => 1.0
            'seconds' => 1.0
            'm' => 60.0
            'min' => 60.0
            'mins' => 60.0
            'minute' => 60.0
            'minutes' => 60.0
            'h' => 3600.0
            'hr' => 3600.0
            'hrs' => 3600.0
            'hour' => 3600.0
            'hours' => 3600.0
        })
        (($mm.n | into float) * $f) >= 10.0
    }
    | each {|mm| $"($mm.n)($mm.u | default '')" }
    | first
    | default '')
    $offender
}

# A repetition carrying a sleep is the busy-wait shape — warn even when the
# sleep is short.
def sleep-in-loop [src: string]: nothing -> bool {
    ($src =~ '(?i)(while|loop)[^\n]{0,80}\bsleep\b') or ($src =~ '(?i)^\s*(while|loop)\s*\{[^}]*\bsleep\b')
}

# THE TYPE-ALIAS LAW (owner, 22/11) as mechanics: a def signature or binding
# inlining a DEEP ANONYMOUS record (3+ fields = 2+ commas inside record<...>)
# should carry a `type` alias instead. Alias DEFINITIONS (`type X =
# record<...>`, exported or not) are the fix, not the crime — lines starting
# with `type` are exempt. Single-line detection: multi-line record spans pass
# (the tree-sitter-nu upgrade will see them).
def anon-record-shapes [src: string]: nothing -> list<string> {
    $src
    | lines
    | where {|l|
        (not (($l | str trim | str replace -r '^export\s+' '') | str starts-with 'type ')) and ($l =~ 'record<[^>,]+,[^>,]+,[^>]*>')
    }
    | each {|l| $l | str substring 0..100 }
}

def typing-verdict [file: string, body: string]: nothing -> GateVerdict {
    # DENY always: hyphenated variable (invalid in nu — hyphens are for
    # COMMANDS, not variables)
    let hyphenVars: list<string> = ($body | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w]+-[\w\-]*)\s*[=:]' | get -o n | default [])
    if not ($hyphenVars | is-empty) {
        let text: string = $"⛔ Nushell law — hyphenated variables are INVALID: ($hyphenVars | str join ', '). Rename them camelCase: hyphens are for commands, not variables."
        return {deny: true, rule: 'hyphenated-variable', message: $text, warnings: []}
    }

    # DENY reactive: blind sleep >= 10s
    let sl: string = (long-sleep $body)
    if not ($sl | is-empty) {
        let text: string = $"⛔ Reactive law — blind sleep ($sl) FORBIDDEN: be event-driven with `job spawn` + `job send 0` + `job recv --timeout` — the timeout raises and goes in try/catch — or `watch` as a stream. Recipe: KB notes/reactive-jobs.md. Sleeps <10s as measured retry-gaps are fine."
        return {deny: true, rule: 'blind-sleep', message: $text, warnings: []}
    }

    # a def with an open bracket (Edit fragment) → do not judge defs in this payload
    let openDef: bool = ($body =~ 'def\s+[\w\-!]+\s*\[[^\]]*$')
    if not $openDef {
        let missingSig: list<string> = (defs-without-signature $body)
        if not ($missingSig | is-empty) {
            let text: string = $"⛔ Typing law — defs WITHOUT an IO signature: ($missingSig | str join ', '). Add `]: type -> type`, e.g.: nothing -> nothing."
            return {deny: true, rule: 'def-without-signature', message: $text, warnings: []}
        }
        let badParams: list<string> = ($body
        | parse -r 'def\s+[\w\-!]+\s*\[(?<p>[^\]]*)\]'
        | get -o p | default []
        | each {|p| untyped-params $p }
        | flatten
        | uniq)
        if not ($badParams | is-empty) {
            let text: string = $"⛔ Typing law — params WITHOUT a type: ($badParams | str join ', '). Annotate `name: type`; bare --flags are bool, ok."
            return {deny: true, rule: 'untyped-params', message: $text, warnings: []}
        }
    }

    let looseBindings: list<string> = (untyped-bindings $body)
    let proseLines: list<string> = (prose-in-interpolation $body)
    let inLoop: bool = (sleep-in-loop $body)
    let anonRecords: list<string> = (anon-record-shapes $body)
    if (not ($looseBindings | is-empty)) or (not ($proseLines | is-empty)) or $inLoop or (not ($anonRecords | is-empty)) {
        let part1: string = (if ($looseBindings | is-empty) { '' } else { $"untyped bindings: ($looseBindings | first 4 | str join ', ') — annotate as `let n: int = ...` unless the type is evident on the line. " })
        let part2: string = (if ($proseLines | is-empty) { '' } else { $"possible LITERAL PARENS in interpolation — they are command calls: ($proseLines | str join ' ⏎ ') — escape them or drop the prose parens. " })
        let part3: string = (if $inLoop { 'polling shape detected — a repetition carrying a sleep: replace it with `job recv --timeout` or `watch` (reactive, zero busy-wait).' } else { '' })
        let part4: string = (if ($anonRecords | is-empty) { '' } else { $"deep anonymous record<...> in a signature — THE TYPE-ALIAS LAW, owner 22/11: name it with `type X = record<...>`. Evidence: ($anonRecords | first | str trim | str substring 0..80). " })
        let ctx: string = $"⚖️ Nushell law on ($file | path basename): ($part1)($part2)($part3)($part4)"
        return {deny: false, rule: '', message: '', warnings: [$ctx]}
    }
    empty-verdict
}

# ── the anti-pattern lint (was anti-pattern-lint.nu) ──────────────────────

# Only these rules run; each carries its law citation + the Semgrep-style
# severity (HIGH denies the write, MEDIUM/LOW warn and let it through).
const RULES: list<record> = [
    {
        id: "orphaned-branch"
        severity: "HIGH"
        pattern: '(?m)^\s*(else\b|or\b|and\b)'
        msg: "anti-pattern orphaned-branch (law entry 1+2): a line starting with else/or/and parses as a COMMAND. Glue it: `} else {` — or restructure into the mode table."
    }
    {
        id: "dispatch-chain"
        severity: "HIGH"
        pattern: '\}\s*else if\b'
        minHits: 2
        msg: "anti-pattern dispatch-chain (law entry 1): 3+ arms is a dispatch chain — the chain must DIE, not relocate. Classify the flags once into a mode record (the priority-ordered predicate table picks the winner) and dispatch via a table of closures. Reference: ~/Scripts/brain.nu pick-mode + dispatch-table."
    }
    {
        id: "paren-let"
        severity: "HIGH"
        pattern: '\(\s*let\b'
        msg: "paren-wrapped let: `let` is a statement — wrapping it in parentheses is always a parse error. Keep let top-level; the second binding means a .nu script file."
    }
    {
        id: "last-one"
        severity: "MEDIUM"
        pattern: '\|\s*last\s+1\b'
        msg: "nu trap `last 1`: it returns a LIST, not the element. The value form is `| last`."
    }
    {
        id: "downcase"
        severity: "LOW"
        pattern: 'str downcase'
        msg: "deprecated `str downcase` — use `str lowercase`."
    }
]

# THE AST LAYER (the 22/11 plan's upgrade — tree-sitter-nu via
# web-tree-sitter, zero native deps): the else-if chain detected at SYNTAX
# level. A ctrl_if whose `else if` is an ERROR child IS the chain — even ONE
# is the violation (the mode-table law never waits for three arms; the regex
# rule below keeps minHits 2 as the fallback when node/wasm are missing).
# Fragment-safe: a partial Edit payload parses as ERROR nodes everywhere, but
# only a real else-if produces the ctrl_if+ERROR signature.
def node-bin []: nothing -> string {
    let mise: string = '/Users/lattenero/.local/share/mise/shims/node'
    let candidates: list<string> = [$mise 'node']
    let usable: list<string> = ($candidates | where {|c|
        if $c == 'node' { (which node | is-not-empty) } else { $c | path exists }
    })
    ($usable | first | default '')
}

def ast-chains [text: string]: nothing -> list<any> {
    # node rides the MISE SHIM at an ABSOLUTE path: the hook's env is the
    # app's, whose PATH may not carry the shims (the 22/11 drill — the AST
    # layer silently skipped with `which node` empty).
    let nodeBin: string = (node-bin)
    if ($nodeBin | is-empty) { return [] }
    let astFile: string = ($"/tmp/nu-ast-($nu.pid).nu")
    $text | save -f $astFile
    # The AST leg under a REAL deadline (the event-bound law): the child job
    # blocks on node and mails the complete record under a per-call tag; on
    # expiry the job is killed and the regex rule below covers the AST-down
    # case (a wedged node used to block every .nu write past any bound —
    # measured 29/11).
    let tag: int = (random int 1..100000)
    let id: int = (job spawn --description 'nu-law ast' {
        do { ^$nodeBin $"($env.HOME)/.zcode/hooks/ast/ast-nu.mjs" $astFile } | complete | job send 0 --tag $tag
    })
    let ast: record = (try { job recv --tag $tag --timeout $AST_BUDGET } catch {
        job kill $id
        { exit_code: 124, stdout: '', stderr: 'deadline exceeded' }
    })
    ^rm -f $astFile
    if $ast.exit_code != 0 { return [] }
    do { $ast.stdout | from json } | get -o chains | default []
}

def lint-verdict [body: string]: nothing -> GateVerdict {
    let chains: list<any> = (ast-chains $body)
    if not ($chains | is-empty) {
        let lines: string = ($chains | each {|c| $"  line ($c.line): ($c.text)" } | str join (char nl))
        let text: string = $"⛔ anti-pattern dispatch-chain · AST · law entry 1 — the else-if chain is REAL SYNTAX, the chain must DIE not relocate. Classify once into a mode record + dispatch via a table of closures, the brain.nu pick-mode pattern:\n($lines)"
        return {deny: true, rule: 'dispatch-chain', message: $text, warnings: []}
    }

    # HIGH severity denies (exit 2, the model fixes before the write lands);
    # MEDIUM/LOW warn and let the write through. HIGH rules sort first
    # (alphabetical asc: HIGH < LOW < MEDIUM) so the deny wins immediately.
    # minHits gates the count rules (one else-if = 2 legit arms; two = the
    # chain).
    let eligible: list<any> = ($RULES
    | sort-by severity
    | where {|rule| ($body | parse -r $rule.pattern | length) >= ($rule.minHits? | default 1) })
    let warnings: list<string> = ($eligible
    | each {|rule|
        let hits: int = ($body | parse -r $rule.pattern | length)
        $"anti-pattern-lint · ($rule.id) · ($rule.severity) · ($hits) hit\(s\) — ($rule.msg)"
    })
    let high: any = ($eligible | where {|rule| $rule.severity == "HIGH"} | first)
    if $high != null {
        let hits: int = ($body | parse -r $high.pattern | length)
        let line: string = $"anti-pattern-lint · ($high.id) · ($high.severity) · ($hits) hit\(s\) — ($high.msg)"
        return {deny: true, rule: $high.id, message: $"⛔ ($line)", warnings: []}
    }
    let warns: list<string> = ($warnings | each {|w| $"⚠️ ($w)" })
    {deny: false, rule: '', message: '', warnings: $warns}
}

# ── the English law (was english-law.nu) ──────────────────────────────────

def is-comment-line [l: string]: nothing -> bool {
    $l =~ '^\s*(//|#|--|/\*|\*|<!--|;;)'
}

def spanish-comment-lines [src: string]: nothing -> list<string> {
    $src
    | lines
    | where {|l| (is-comment-line $l) and (($l =~ '[áéíóúñü¿¡]') or ($l =~ '(?i)\b(que|para|pero|porque|también|además|archivo|función|devuelve|permite|corré|según|versión|código|opción|entonces|cuando|solamente|hacer)\b')) }
    | each {|l| $l | str trim | str substring 0..110 }
}

def english-warnings [file: string, body: string]: nothing -> list<string> {
    if not ($file =~ '\.(kt|kts|ts|tsx|js|jsx|java|rs|py|nu|scala|go|rb|sh|sql|md|yaml|yml|toml)$') { return [] }
    let malas: list<string> = (spanish-comment-lines $body)
    if ($malas | is-empty) { return [] }
    [$"⚖️ English law on ($file | path basename) — these comment lines look Spanish: ($malas | str join ' ⏎ '). ALL work output is English by default — top-level maxim: code, names, comments, docs, commits. Rewrite them in English."]
}

# ── the dispatcher ────────────────────────────────────────────────────────

def deny-and-stop [verdict: GateVerdict, file: string, lang: string, tool: string, sid: string, log: path]: nothing -> nothing {
    log-denial $log $sid 'nu-law' $verdict.rule $lang $file
    trace-event $sid 'nu-law' 'deny' $file --tool $tool --failed --text $verdict.message
    print -e $verdict.message
    exit 2
}

def main [--log: path = $DENIALS]: string -> nothing {
    let payload: record = ($in | from json)
    let tool: string = ($payload | get -o tool_name | default '')
    if not ($tool in ["Edit" "Write"]) { exit 0 }
    let input: record = ($payload | get -o tool_input | default {})
    let file: string = ($input | get -o file_path | default '')
    if ($file | is-empty) { exit 0 }
    # Edit judges the INCOMING text (new_string); Write judges the content.
    let body: string = (if $tool == "Edit" {
        $input | get -o new_string | default ''
    } else {
        $input | get -o content | default ''
    })
    if ($body | is-empty) { exit 0 }
    let sid: string = ($payload | get -o session_id | default '')
    let lang: string = ($file | path parse | get extension | default '')
    let isNu: bool = ($file | str lowercase | str ends-with '.nu')

    let typing: GateVerdict = (if $isNu { typing-verdict $file $body } else { empty-verdict })
    if $typing.deny { deny-and-stop $typing $file $lang $tool $sid $log }

    let lint: GateVerdict = (if $isNu { lint-verdict $body } else { empty-verdict })
    if $lint.deny { deny-and-stop $lint $file $lang $tool $sid $log }

    let english: list<string> = (english-warnings $file $body)
    let warnings: list<string> = ($typing.warnings ++ $lint.warnings ++ $english)
    if not ($warnings | is-empty) {
        let ctx: string = ($warnings | str join "\n\n")
        trace-event $sid 'nu-law' 'warn' $file --tool $tool --chars ($ctx | str length) --text $ctx
        { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: $ctx } } | to json -r | print
    }
    exit 0
}
