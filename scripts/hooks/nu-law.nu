#!/opt/homebrew/bin/nu
# nu-law.nu — ONE process for every .nu edit gate: the typing law, the alias
# law, the anti-pattern lint and the English law, in that precedence order.
#
# aliases: strict
#
# Denotation: this hook denotes «the verdict of this write against the code
# laws» — a deny carrying one law citation, or a merged advisory block.
#
# LAWS:
#  · TYPING: hyphenated variables, blind sleeps >= 10s, defs without an IO
#    signature, params without a type.
#  · ALIAS: no annotation may spell `record` or `table` inline — declare
#    `type ReturnValue = record<name: string, cantidad: int>` above and bind
#    `let result: ReturnValue`. A file marked `# aliases: strict` must
#    annotate EVERY binding and signature with a named alias: raw string,
#    int, list<...> and compounds are denied there. Scalar aliases are
#    always allowed, never required outside a strict file.
#  · ANTI-PATTERN: no else-if chains and no if-inside-if (AST), plus the
#    regex rules HIGH denies / MEDIUM-LOW advisories.
#  · ENGLISH: Spanish-looking comments warn on every source extension.
#  · deny = exit 2 + stderr (the model reads the reason); warn = ONE
#    additionalContext JSON block carrying every advisory of this write.
#  · every check is total: a fragment that cannot be judged passes to the
#    next check, never a crash. The trace records hook=nu-law.

# ── named types: every value's role is in its signature ───────────────────
type SelfPath = path
type LogPath = path
type Budget = duration
type Tick = datetime
type Ratio = float
type JsonValue = any
type MaybeFinding = any
type Flag = bool
type Count = int
type LineNumber = int
type ExitCode = int
type Tag = int
type JobId = int
type FilePath = string
type Body = string
type Sid = string
type HookName = string
type RuleId = string
type Severity = string
type Pattern = string
type Message = string
type Target = string
type ToolName = string
type Language = string
type SourceText = string
type SourceLine = string
type LineText = string
type Text = string
type Name = string
type TypeText = string
type ParamText = string
type ParamName = string
type ParamNames = list<ParamName>
type Declarations = list<string>
type Primitives = list<string>
type Lines = list<SourceLine>
type Parsed = table
type AstKind = string
type AstFinding = record<kind: AstKind, line: LineNumber, text: Text>
type AstFindings = list<AstFinding>
type JobAnswer = record<exit_code: ExitCode, stdout: Text, stderr: Text>
type Rule = record<id: RuleId, severity: Severity, pattern: Pattern, msg: Message, minHits: Count>
type RuleList = list<Rule>
type Warnings = list<Message>
type GateVerdict = record<deny: Flag, rule: RuleId, message: Message, warnings: Warnings>
type AliasKind = string
type AliasFinding = record<line: LineNumber, name: Name, type: TypeText, kind: AliasKind>
type AliasFindings = list<AliasFinding>
type ToolInput = record<file_path: FilePath, new_string: Body, content: Body>
type HookPayload = record<tool_name: ToolName, session_id: Sid, tool_input: ToolInput>
type NodePath = string

const DENIALS: LogPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The trace boundary: the merged verdict is one event per decision.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# The hub's proven top-level comma splitter (types may carry commas inside
# <...>): reuse before inventing a parser.
use /Users/lattenero/Scripts/lib/fleet.nu split-params

# The AST leg's deadline (the event-bound law): a wedged node must never
# block a write past this bound — the regex fallback covers the AST-down case.
const AST_BUDGET: Budget = 5sec

# The denial ledger: ONE tab-separated line per deny (ts, session, hook, rule,
# language, target), written right before the deny. It never moves the
# verdict: a failed write is dropped and the deny goes out unchanged.
def log-denial [log: LogPath, sid: Sid, hook: HookName, rule: RuleId, language: Language, target: Target]: nothing -> nothing {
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

def blank-finding []: nothing -> AstFinding {
    {kind: '', line: 0, text: ''}
}

def blank-rule []: nothing -> Rule {
    {id: '', severity: '', pattern: 'a^', msg: '', minHits: 1}
}

# ── the typing law ────────────────────────────────────────────────────────

def untyped-params [params: ParamText]: nothing -> ParamNames {
    $params
    | split row ','
    | each {|p| $p | str trim }
    | where {|p| (not ($p | is-empty)) and (not ($p | str starts-with '--')) and (not ($p =~ ':')) }
}

def defs-without-signature [src: SourceText]: nothing -> ParamNames {
    let todos: Parsed = ($src | parse -r 'def\s+(?<n>[\w\-!]+)\s*\[(?<p>[^\]]*)\]' | uniq-by n)
    let withSig: ParamNames = ($src | parse -r 'def\s+(?<n>[\w\-!]+)\s*\[[^\]]*\]\s*:' | get -o n | default [])
    $todos | where {|d| not ($d.n in $withSig) } | get -o n | default []
}

def untyped-bindings [src: SourceText]: nothing -> ParamNames {
    let all: ParamNames = ($src | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*=' | get -o n | default [])
    let typed: ParamNames = ($src | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*:' | get -o n | default [])
    $all | where {|n| not ($n in $typed) } | uniq
}

# Agent micro-errors (6/11, x4 that day): PROSE in literal parens inside
# $"..." — the parser reads it as a command call and it explodes at runtime.
# 11/11 (fork.nu: prose parens ate a deploy announce): comma-less prose
# counts too — 3+ consecutive lowercase words with no $, | or digits is not
# a legal subexpression. Real ones: ($var), (cmd), (cmd | pipeline),
# (ansi cyan) — none match.
def prose-in-interpolation [src: SourceText]: nothing -> Lines {
    $src
    | lines
    | where {|l| ($l =~ '\$\"') and (($l =~ '\((?!\$)[a-záéíóúüñ]+[,:;]') or ($l =~ '\((?!\$)[a-záéíóúüñ]+(?: [a-záéíóúüñ]+){2,}\)')) }
    | each {|l| $l | str substring 0..120 }
}

# REACTIVE LAW: a blind sleep of 10s or more is forbidden (job spawn/send/recv
# --timeout, or watch). Shorter sleeps stay legal as measured retry-gaps.
def long-sleep [src: SourceText]: nothing -> Message {
    let matches: Parsed = ($src | parse -r '(?i)\bsleep\s+(?<n>\d+(?:\.\d+)?)\s*(?<u>seconds?|secs?|min(?:ute)?s?|m|hours?|hr|h)?\b')
    let offender: Message = ($matches
    | where {|mm|
        let f: Ratio = (match $mm.u {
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
def sleep-in-loop [src: SourceText]: nothing -> Flag {
    ($src =~ '(?i)(while|loop)[^\n]{0,80}\bsleep\b') or ($src =~ '(?i)^\s*(while|loop)\s*\{[^}]*\bsleep\b')
}

# The def-shape half of the typing law, extracted so the caller never nests
# one if inside another (the owner's law).
def shape-verdict [body: Body]: nothing -> GateVerdict {
    let openDef: Flag = ($body =~ 'def\s+[\w\-!]+\s*\[[^\]]*$')
    if $openDef { return (empty-verdict) }
    let missingSig: ParamNames = (defs-without-signature $body)
    if not ($missingSig | is-empty) {
        let text: Message = $"⛔ Typing law — defs WITHOUT an IO signature: ($missingSig | str join ', '). Add `]: type -> type`, e.g.: nothing -> nothing."
        return {deny: true, rule: 'def-without-signature', message: $text, warnings: []}
    }
    let badParams: ParamNames = ($body
    | parse -r 'def\s+[\w\-!]+\s*\[(?<p>[^\]]*)\]'
    | get -o p | default []
    | each {|p| untyped-params $p }
    | flatten
    | uniq)
    if not ($badParams | is-empty) {
        let text: Message = $"⛔ Typing law — params WITHOUT a type: ($badParams | str join ', '). Annotate `name: type`; bare --flags are bool, ok."
        return {deny: true, rule: 'untyped-params', message: $text, warnings: []}
    }
    empty-verdict
}

def typing-verdict [file: FilePath, body: Body]: nothing -> GateVerdict {
    # DENY always: hyphenated variable (invalid in nu — hyphens are for
    # COMMANDS, not variables)
    let hyphenVars: ParamNames = ($body | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w]+-[\w\-]*)\s*[=:]' | get -o n | default [])
    if not ($hyphenVars | is-empty) {
        let text: Message = $"⛔ Nushell law — hyphenated variables are INVALID: ($hyphenVars | str join ', '). Rename them camelCase: hyphens are for commands, not variables."
        return {deny: true, rule: 'hyphenated-variable', message: $text, warnings: []}
    }

    # DENY reactive: blind sleep >= 10s
    let sl: Message = (long-sleep $body)
    if not ($sl | is-empty) {
        let text: Message = $"⛔ Reactive law — blind sleep ($sl) FORBIDDEN: be event-driven with `job spawn` + `job send 0` + `job recv --timeout` — the timeout raises and goes in try/catch — or `watch` as a stream. Recipe: KB notes/reactive-jobs.md. Sleeps <10s as measured retry-gaps are fine."
        return {deny: true, rule: 'blind-sleep', message: $text, warnings: []}
    }

    let shape: GateVerdict = (shape-verdict $body)
    if $shape.deny { return $shape }

    let looseBindings: ParamNames = (untyped-bindings $body)
    let proseLines: Lines = (prose-in-interpolation $body)
    let inLoop: Flag = (sleep-in-loop $body)
    # The three parts are computed OUTSIDE the branch: an if-expression is
    # legal at depth 0, and the owner's law forbids an if inside an if.
    let part1: Message = (if ($looseBindings | is-empty) { '' } else { $"untyped bindings: ($looseBindings | first 4 | str join ', ') — annotate as `let n: int = ...` unless the type is evident on the line. " })
    let part2: Message = (if ($proseLines | is-empty) { '' } else { $"possible LITERAL PARENS in interpolation — they are command calls: ($proseLines | str join ' ⏎ ') — escape them or drop the prose parens. " })
    let part3: Message = (if $inLoop { 'polling shape detected — a repetition carrying a sleep: replace it with `job recv --timeout` or `watch` (reactive, zero busy-wait).' } else { '' })
    let ctx: Message = $"⚖️ Nushell law on ($file | path basename): ($part1)($part2)($part3)"
    if (not ($looseBindings | is-empty)) or (not ($proseLines | is-empty)) or $inLoop {
        return {deny: false, rule: '', message: '', warnings: [$ctx]}
    }
    empty-verdict
}

# ── the alias law ─────────────────────────────────────────────────────────

# `record` or `table` anywhere in an annotation means the shape was spelled
# inline. In a strict file every annotation must be a bare alias name.
def annotation-finding [n: LineNumber, name: Name, ty: TypeText, strict: Flag]: nothing -> MaybeFinding {
    let t: TypeText = ($ty | str trim)
    if ($t | is-empty) { return null }
    if (($t =~ '\brecord\b') or ($t =~ '\btable\b')) {
        return {line: $n, name: $name, type: $t, kind: 'record'}
    }
    if not $strict { return null }
    if $t == 'nothing' { return null }
    let primitives: Primitives = ['string' 'int' 'float' 'bool' 'path' 'duration' 'datetime' 'any' 'closure' 'list' 'record' 'table']
    if ($t in $primitives) {
        return {line: $n, name: $name, type: $t, kind: 'scalar'}
    }
    if ($t =~ '^[A-Za-z_][\w\-]*$') { return null }
    {line: $n, name: $name, type: $t, kind: 'scalar'}
}

def binding-findings [body: Body, strict: Flag]: nothing -> AliasFindings {
    $body
    | lines
    | enumerate
    | each {|row|
        let line: SourceLine = $row.item
        let n: LineNumber = ($row.index + 1)
        let m: Parsed = ($line | parse -r '^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*:\s*(?<t>[^=]+?)\s*=(?!=)')
        if ($m | is-empty) { return null }
        annotation-finding $n ($m | get 0.n) ($m | get 0.t) $strict
    }
    | where {|f| $f != null }
}

def param-finding [decl: ParamText, n: LineNumber, strict: Flag]: nothing -> MaybeFinding {
    let d: ParamText = ($decl | str replace --regex '\s+=.*$' '' | str trim)
    if ($d | str starts-with '--') { return null }
    if ($d | str starts-with '...') { return null }
    if not ($d | str contains ':') { return null }
    let name: Name = ($d | str replace --regex ':.*$' '' | str trim)
    let ty: TypeText = ($d | str replace --regex '^[^:]*:\s*' '' | str trim)
    annotation-finding $n $name $ty $strict
}

def return-findings [sig: ParamText, n: LineNumber, strict: Flag]: nothing -> AliasFindings {
    let sides: Lines = ($sig | split row '->' | each {|p| $p | str trim })
    $sides
    | enumerate
    | each {|row|
        let label: Name = (if $row.index == 0 { 'input' } else { 'output' })
        annotation-finding $n $label $row.item $strict
    }
    | where {|f| $f != null }
}

def def-findings [body: Body, strict: Flag]: nothing -> AliasFindings {
    $body
    | lines
    | enumerate
    | each {|row|
        let line: SourceLine = $row.item
        let n: LineNumber = ($row.index + 1)
        if not ($line =~ '^\s*(?:export\s+)?def\s') { return null }
        let head: Parsed = ($line | parse -r 'def\s+[\w\-!]+\s*\[(?<p>[^\]]*)\]')
        let params: ParamText = (if ($head | is-empty) { '' } else { $head | get 0.p })
        let declarations: Declarations = (split-params $params)
        let fromParams: AliasFindings = ($declarations | each {|p| param-finding $p $n $strict } | where {|f| $f != null })
        let ret: Parsed = ($line | parse -r '\]\s*:\s*(?<r>[^{]+?)\s*\{')
        let fromReturn: AliasFindings = (if ($ret | is-empty) { [] } else { return-findings ($ret | get 0.r) $n $strict })
        ($fromParams ++ $fromReturn)
    }
    | where {|f| $f != null }
    | flatten
}

def alias-verdict [body: Body]: nothing -> GateVerdict {
    let strict: Flag = ($body | str contains '# aliases: strict')
    let findings: AliasFindings = ((binding-findings $body $strict) ++ (def-findings $body $strict))
    let records: AliasFindings = ($findings | where {|f| $f.kind == 'record' })
    if not ($records | is-empty) {
        let detail: Message = ($records | first 3 | each {|f| $"line ($f.line) ($f.name): ($f.type)" } | str join ' · ')
        let text: Message = $"⛔ Alias law — an annotation spells a record or table inline: ($detail). Declare the shape once above — type ReturnValue = record<name: string, cantidad: int> — then bind let result: ReturnValue. No anonymous record or table in any binding, parameter or return."
        return {deny: true, rule: 'record-without-alias', message: $text, warnings: []}
    }
    let scalars: AliasFindings = ($findings | where {|f| $f.kind == 'scalar' })
    if not ($scalars | is-empty) {
        let detail: Message = ($scalars | first 3 | each {|f| $"line ($f.line) ($f.name): ($f.type)" } | str join ' · ')
        let text: Message = $"⛔ Alias law, STRICT file # aliases: strict — raw type annotations: ($detail). Declare the role above — type Name = string, type Count = int, type Items = list<string> — then annotate with the alias."
        return {deny: true, rule: 'scalar-without-alias', message: $text, warnings: []}
    }
    empty-verdict
}

# ── the anti-pattern lint ─────────────────────────────────────────────────

# Only these rules run; each carries its law citation + the Semgrep-style
# severity (HIGH denies the write, MEDIUM/LOW warn and let it through).
const RULES: RuleList = [
    {
        id: "orphaned-branch"
        severity: "HIGH"
        pattern: '(?m)^\s*(else\b|or\b|and\b)'
        minHits: 1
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
        minHits: 1
        msg: "paren-wrapped let: `let` is a statement — wrapping it in parentheses is always a parse error. Keep let top-level; the second binding means a .nu script file."
    }
    {
        id: "last-one"
        severity: "MEDIUM"
        pattern: '\|\s*last\s+1\b'
        minHits: 1
        msg: "nu trap `last 1`: it returns a LIST, not the element. The value form is `| last`."
    }
    {
        id: "downcase"
        severity: "LOW"
        pattern: 'str downcase'
        minHits: 1
        msg: "deprecated `str downcase` — use `str lowercase`."
    }
]

# THE AST LAYER (tree-sitter-nu via web-tree-sitter, zero native deps):
# finds else-if chains and if-inside-if at SYNTAX level. Fragment-safe: only
# a real structure produces the node shape; a partial Edit payload does not.
def node-bin []: nothing -> NodePath {
    let mise: NodePath = '/Users/lattenero/.local/share/mise/shims/node'
    let candidates: Declarations = [$mise 'node']
    let usable: Declarations = ($candidates | where {|c|
        if $c == 'node' { (which node | is-not-empty) } else { $c | path exists }
    })
    ($usable | first | default '')
}

def ast-findings [text: Body]: nothing -> AstFindings {
    # node rides the MISE SHIM at an ABSOLUTE path: the hook's env is the
    # app's, whose PATH may not carry the shims.
    let nodeBin: NodePath = (node-bin)
    if ($nodeBin | is-empty) { return [] }
    let astFile: FilePath = ($"/tmp/nu-ast-($nu.pid).nu")
    $text | save -f $astFile
    # The AST leg under a REAL deadline: the child job blocks on node and
    # mails the complete record under a per-call tag; on expiry the job is
    # killed and the regex rules cover the AST-down case.
    let tag: Tag = (random int 1..100000)
    let id: JobId = (job spawn --description 'nu-law ast' {
        do { ^$nodeBin $"($env.HOME)/.zcode/hooks/ast/ast-nu.mjs" $astFile } | complete | job send 0 --tag $tag
    })
    let raw: JsonValue = (try { job recv --tag $tag --timeout $AST_BUDGET } catch {
        job kill $id
        { exit_code: 124, stdout: '', stderr: 'deadline exceeded' }
    })
    ^rm -f $astFile
    let answer: JobAnswer = {
        exit_code: ($raw | get -o exit_code | default 124 | into int)
        stdout: ($raw | get -o stdout | default '' | into string)
        stderr: ($raw | get -o stderr | default '' | into string)
    }
    if $answer.exit_code != 0 { return [] }
    let parsed: JsonValue = (try { $answer.stdout | from json } catch { {} })
    let items: JsonValue = ($parsed | get -o findings | default [])
    $items | each {|f| {
        kind: ($f | get -o kind | default '' | into string)
        line: ($f | get -o line | default 0 | into int)
        text: ($f | get -o text | default '' | into string)
    }}
}

def chain-verdict [findings: AstFindings]: nothing -> GateVerdict {
    let chains: AstFindings = ($findings | where {|f| $f.kind == 'chain' })
    if ($chains | is-empty) { return (empty-verdict) }
    let detail: Message = ($chains | each {|f| $"  line ($f.line): ($f.text)" } | str join (char nl))
    let text: Message = $"⛔ anti-pattern dispatch-chain · AST — the else-if chain is REAL SYNTAX, the chain must DIE not relocate. Classify once into a mode record + dispatch via a table of closures, the brain.nu pick-mode pattern:\n($detail)"
    {deny: true, rule: 'dispatch-chain', message: $text, warnings: []}
}

def nested-verdict [findings: AstFindings]: nothing -> GateVerdict {
    let nested: AstFindings = ($findings | where {|f| $f.kind == 'nested' })
    if ($nested | is-empty) { return (empty-verdict) }
    let detail: Message = ($nested | each {|f| $"  line ($f.line): ($f.text)" } | str join (char nl))
    let text: Message = $"⛔ anti-pattern nested-if · AST — an if sits inside another if. Flatten with and, take a guard return, extract a helper, or pick a strategy row from a predicate table:\n($detail)"
    {deny: true, rule: 'nested-if', message: $text, warnings: []}
}

def regex-verdict [body: Body]: nothing -> GateVerdict {
    let eligible: RuleList = ($RULES
    | sort-by severity
    | where {|rule| ($body | parse -r $rule.pattern | length) >= $rule.minHits })
    let warnings: Warnings = ($eligible
    | each {|rule|
        let hits: Count = ($body | parse -r $rule.pattern | length)
        $"anti-pattern-lint · ($rule.id) · ($rule.severity) · ($hits) hit\(s\) — ($rule.msg)"
    })
    let high: Rule = ($eligible | where {|rule| $rule.severity == "HIGH"} | first | default (blank-rule))
    if not ($high.id | is-empty) {
        let hits: Count = ($body | parse -r $high.pattern | length)
        let line: Message = $"anti-pattern-lint · ($high.id) · ($high.severity) · ($hits) hit\(s\) — ($high.msg)"
        return {deny: true, rule: $high.id, message: $"⛔ ($line)", warnings: []}
    }
    let warns: Warnings = ($warnings | each {|w| $"⚠️ ($w)" })
    {deny: false, rule: '', message: '', warnings: $warns}
}

def lint-verdict [body: Body]: nothing -> GateVerdict {
    let findings: AstFindings = (ast-findings $body)
    let chain: GateVerdict = (chain-verdict $findings)
    if $chain.deny { return $chain }
    let nested: GateVerdict = (nested-verdict $findings)
    if $nested.deny { return $nested }
    regex-verdict $body
}

# ── the English law ───────────────────────────────────────────────────────

def is-comment-line [l: LineText]: nothing -> Flag {
    $l =~ '^\s*(//|#|--|/\*|\*|<!--|;;)'
}

def spanish-comment-lines [src: SourceText]: nothing -> Lines {
    $src
    | lines
    | where {|l| (is-comment-line $l) and (($l =~ '[áéíóúñü¿¡]') or ($l =~ '(?i)\b(que|para|pero|porque|también|además|archivo|función|devuelve|permite|corré|según|versión|código|opción|entonces|cuando|solamente|hacer)\b')) }
    | each {|l| $l | str trim | str substring 0..110 }
}

def english-warnings [file: FilePath, body: Body]: nothing -> Warnings {
    if not ($file =~ '\.(kt|kts|ts|tsx|js|jsx|java|rs|py|nu|scala|go|rb|sh|sql|md|yaml|yml|toml)$') { return [] }
    let malas: Lines = (spanish-comment-lines $body)
    if ($malas | is-empty) { return [] }
    [$"⚖️ English law on ($file | path basename) — these comment lines look Spanish: ($malas | str join ' ⏎ '). ALL work output is English by default — top-level maxim: code, names, comments, docs, commits. Rewrite them in English."]
}

# ── the dispatcher ────────────────────────────────────────────────────────

def parse-payload [raw: JsonValue]: nothing -> HookPayload {
    let inputRaw: JsonValue = ($raw | get -o tool_input | default {})
    let input: ToolInput = {
        file_path: ($inputRaw | get -o file_path | default '' | into string)
        new_string: ($inputRaw | get -o new_string | default '' | into string)
        content: ($inputRaw | get -o content | default '' | into string)
    }
    {
        tool_name: ($raw | get -o tool_name | default '' | into string)
        session_id: ($raw | get -o session_id | default '' | into string)
        tool_input: $input
    }
}

def deny-and-stop [verdict: GateVerdict, file: FilePath, lang: Language, tool: ToolName, sid: Sid, log: LogPath]: nothing -> nothing {
    log-denial $log $sid 'nu-law' $verdict.rule $lang $file
    trace-event $sid 'nu-law' 'deny' $file --tool $tool --failed --text $verdict.message
    print -e $verdict.message
    exit 2
}

def main [--log: LogPath = $DENIALS]: Body -> nothing {
    let raw: JsonValue = (try { $in | from json } catch { {} })
    let payload: HookPayload = (parse-payload $raw)
    let tool: ToolName = $payload.tool_name
    if not ($tool in ["Edit" "Write"]) { exit 0 }
    let file: FilePath = $payload.tool_input.file_path
    if ($file | is-empty) { exit 0 }
    # Edit judges the INCOMING text (new_string); Write judges the content.
    let body: Body = (if $tool == "Edit" { $payload.tool_input.new_string } else { $payload.tool_input.content })
    if ($body | is-empty) { exit 0 }
    let sid: Sid = $payload.session_id
    let lang: Language = ($file | path parse | get extension | default '')
    let isNu: Flag = ($file | str lowercase | str ends-with '.nu')

    let typing: GateVerdict = (if $isNu { typing-verdict $file $body } else { empty-verdict })
    if $typing.deny { deny-and-stop $typing $file $lang $tool $sid $log }

    let aliases: GateVerdict = (if $isNu { alias-verdict $body } else { empty-verdict })
    if $aliases.deny { deny-and-stop $aliases $file $lang $tool $sid $log }

    let lint: GateVerdict = (if $isNu { lint-verdict $body } else { empty-verdict })
    if $lint.deny { deny-and-stop $lint $file $lang $tool $sid $log }

    let english: Warnings = (english-warnings $file $body)
    let warnings: Warnings = ($typing.warnings ++ $aliases.warnings ++ $lint.warnings ++ $english)
    if not ($warnings | is-empty) {
        let ctx: Message = ($warnings | str join "\n\n")
        trace-event $sid 'nu-law' 'warn' $file --tool $tool --chars ($ctx | str length) --text $ctx
        { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: $ctx } } | to json -r | print
    }
    exit 0
}
