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
#  · TYPING: hyphenated variables, defs without an IO signature, params
#    without a type.
#  · HABITS: sleep and while/loop are FORBIDDEN (owner 2026-12-08, every
#    language): a wait binds to an event, a repetition composes over values.
#  · NO WEAK TYPES: `any` and a bare `list` are denied in every annotation.
#    `record`/`table` may never appear inline or unshaped: declare
#    `type FuncResult = record<value1: string, value2: int>` and bind
#    `let result: FuncResult`. Alias definitions may not nest record types:
#    name the inner shape, then refer to its alias.
#  · BOUNDARY: untrusted runtime data enters through ONE alias preceded by
#    `# boundary: <reason>` and is parsed into a typed record immediately.
#    That is the only place `any` is allowed to exist.
#  · STRICT: every owner file is strict by default — every binding and
#    signature carries a named alias, raw scalars included. A legacy file
#    opts out explicitly and visibly with a standalone `# aliases: loose`
#    line; `any` and record rules still apply there.
#  · ANTI-PATTERN: no else-if chains and no if-inside-if (AST), plus the
#    regex rules HIGH denies / MEDIUM-LOW advisories.
#  · ENGLISH: Spanish-looking comments warn on every source extension.
#  · deny = exit 2 + stderr; warn = ONE additionalContext JSON block.
#  · every check is total; the trace records hook=nu-law.

# ── named types: every value's role is in its signature ───────────────────
type SelfPath = path
type LogPath = path
type Budget = duration
type Ratio = float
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
type LangList = list<string>
type HabitRow = record<langs: LangList, sleep: Pattern, loop: Pattern, poll: Pattern, recipe: Message>
type HabitRows = list<HabitRow>
type HabitVerdict = record<when: Flag, rule: RuleId, says: Message>
type HabitVerdicts = list<HabitVerdict>
type StepRow = record<langs: LangList, effect: Pattern, log: Pattern>
type StepRows = list<StepRow>
type LineNumbers = list<int>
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
type ToolInput = record<file_path: FilePath, old_string: Body, new_string: Body, content: Body, replace_all: Flag>
type HookPayload = record<tool_name: ToolName, session_id: Sid, tool_input: ToolInput>
type SourceAttempt = record<ok: Flag, source: Body, reason: Message>
type NodePath = string
# Typed parse rows: parse -r answers a table or an empty list, and a
# list<record<...>> annotation accepts both (verified 0.117).
type NameRow = record<n: string>
type NameRows = list<NameRow>
type DefHeader = record<n: string, p: string>
type DefHeaders = list<DefHeader>
type ParamRow = record<p: string>
type ParamRows = list<ParamRow>
type ReturnRow = record<r: string>
type ReturnRows = list<ReturnRow>
type BindingRow = record<n: string, t: string>
type BindingRows = list<BindingRow>
type SleepRow = record<n: string, u: string>
type SleepRows = list<SleepRow>
type NumberedLine = record<line: SourceLine, n: LineNumber>
type NumberedLines = list<NumberedLine>
type DefBlock = record<name: Name, line: LineNumber, header: Body>
type DefBlocks = list<DefBlock>
type DefState = record<active: Flag, start: LineNumber, name: Name, buffer: Body, blocks: DefBlocks>
type HeaderPart = record<p: ParamText, r: ParamText>
type HeaderRows = list<HeaderPart>
# boundary: stdin JSON and job recv are untyped; parsed into HookPayload and JobAnswer immediately.
type JsonValue = any
type Position = int
type Probes = list<Count>
type ShapeRow = record<when: Flag, says: Message>
type ShapeRows = list<ShapeRow>
type RangePair = record<pair: Text, diff: Count>
type RangePairs = list<RangePair>
type PatBindRow = record<t: Text>
type PatBindRows = list<PatBindRow>

const DENIALS: LogPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The trace boundary: the merged verdict is one event per decision.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# The hub's proven top-level comma splitter (types may carry commas inside
# <...>): reuse before inventing a parser.
use /Users/lattenero/Scripts/lib/fleet.nu split-params

# The AST leg's deadline: a wedged node must never block a write past this
# bound — the regex fallback covers the AST-down case.
const AST_BUDGET: Budget = 5sec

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

# The marker is a line of its own, never a substring inside a fixture,
# message or interpolated string.
# Every owner file is STRICT BY DEFAULT. `# aliases: loose` is the explicit,
# reviewable opt-out for a legacy file; the record/any rules still apply there.
export def strict-marker? [source: Body]: nothing -> Flag {
    let loose: Flag = ($source | lines | any {|line| ($line | str trim) == '# aliases: loose'})
    not $loose
}

def no-finding []: nothing -> AliasFinding {
    {line: 0, name: '', type: '', kind: ''}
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
    let todos: DefHeaders = ($src | parse -r 'def\s+(?<n>[\w\-!]+)\s*\[(?<p>[^\]]*)\]' | uniq-by n)
    let withSig: ParamNames = ($src | parse -r 'def\s+(?<n>[\w\-!]+)\s*\[[^\]]*\]\s*:' | get -o n | default [])
    $todos | where {|d| not ($d.n in $withSig) } | get -o n | default []
}

def untyped-bindings [src: SourceText]: nothing -> ParamNames {
    let all: ParamNames = ($src | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*=' | get -o n | default [])
    let typed: ParamNames = ($src | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*:' | get -o n | default [])
    let untypedPat: ParamNames = ($src
        | lines
        | each {|l|
            let m: NameRows = ($l | parse -r '^\s*(?:let|const|mut)\s+(?<n>[\{\[].*?[\]\}])\s*=(?!=)')
            if ($m | is-empty) { return '' }
            $m | get 0.n
        }
        | where {|s| ($s | str length) > 0 })
    ($all ++ $untypedPat | where {|n| not ($n in $typed) } | uniq)
}

# Agent micro-errors: PROSE in literal parens inside $"..." is a command call.
def prose-in-interpolation [src: SourceText]: nothing -> Lines {
    $src
    | lines
    | where {|l| ($l =~ '\$\"') and (($l =~ '\((?!\$)[a-záéíóúüñ]+[,:;]') or ($l =~ '\((?!\$)[a-záéíóúüñ]+(?: [a-záéíóúüñ]+){2,}\)')) }
    | each {|l| $l | str substring 0..120 }
}

# HABIT LAW (owner 2026-12-08): a wait binds to an event, so ANY sleep in a
# .nu source denies. The pattern anchors at a statement start, so comments,
# strings and command names that merely say the word never trip it. The empty
# string means clean.
export def any-sleep [src: SourceText]: nothing -> Message {
    let hits: Lines = ($src | parse -r '(?im)(?:^|[;])\s*(?<h>sleep\b[^\n]*)$' | get -o h | default [])
    ($hits | first | default '')
}

# A predicate loop is a busy wait with the sleep removed: while/loop deny at
# statement start, and the same anchoring keeps prose and file names legal.
export def while-loop [src: SourceText]: nothing -> Message {
    let hits: Lines = ($src | parse -r '(?im)(?:^|[;{])\s*(?<h>(?:(?:while|until)\b|loop\s*\{)[^\n]*)$' | get -o h | default [])
    ($hits | first | default '')
}

# A repetition carrying an existence check is a poll of the creation event.
# Specific beats general: this verdict sits before while-loop, so an `until`
# that waits on a file teaches the subscription, not just the loop ban.
export def file-poll [src: SourceText]: nothing -> Message {
    let hits: Lines = ($src | parse -r '(?im)(?:^|[;{])\s*(?<h>(?:until|for)\b[^\n]*(?:path\s+exists|path\s+type)[^\n]*)$' | get -o h | default [])
    ($hits | first | default '')
}

# The language map for the habit law: one row per language family, each naming
# its sleep call and its loop keyword. Only languages the fleet writes; a file
# outside the map is out of this law's jurisdiction, never silently clean.
def habit-rows []: nothing -> HabitRows {
    [
        {langs: ['kt' 'kts' 'java' 'scala'] sleep: 'Thread\.sleep\s*\(' loop: '(?m)(^|[;{])\s*while\s*\(' poll: '(?m)for\s*\([^\n]*(File\(|exists\()' recipe: 'coroutines: collect the Flow, await the Deferred under withTimeout, kap recover — never Thread.sleep'}
        {langs: ['py'] sleep: '\btime\.sleep\s*\(' loop: '(?m)(^|[;])\s*while\b' poll: '(?m)for\b[^\n]*(os\.path\.exists|isfile|isdir)' recipe: 'asyncio: await the task or Future under asyncio.wait_for — never time.sleep'}
        {langs: ['ts' 'tsx' 'js' 'jsx'] sleep: '\bsleep\s*\(' loop: '(?m)(^|[;{])\s*while\s*\(' poll: '(?m)for\b[^\n]*(existsSync|accessSync)' recipe: 'await the Promise under an AbortSignal timeout — never a sleep helper'}
        {langs: ['go'] sleep: '\btime\.Sleep\s*\(' loop: '(?m)(^|[;{])\s*for\s*\{' poll: '(?m)for\b[^\n]*(os\.Stat|os\.IsNotExist)' recipe: 'channels with select and time.After — never time.Sleep'}
        {langs: ['rs'] sleep: '\bthread::sleep\s*\(' loop: '(?m)(^|[;{])\s*while\b' poll: '(?m)(for|while)\b[^\n]*exists\(' recipe: 'await the future under tokio::time::timeout — never thread::sleep'}
        {langs: ['hs'] sleep: '\bthreadDelay\b' loop: 'a^' poll: '(?m)(forever|forM_)[^\n]*doesFileExist' recipe: 'async and STM: await the Async or TVar under race with a timer — never threadDelay'}
    ]
}

# The habit verdict for a foreign-language edit: judged on the ADDED fragment
# only, because a legacy file is not re-judged by the law of a new touch. A
# table of rows keeps this a value, not a chain of else-if.
export def habits-verdict [file: FilePath, body: Body]: nothing -> GateVerdict {
    let lang: Language = ($file | path parse | get extension | default '' | str lowercase)
    let rows: HabitRows = (habit-rows | where {|r| $lang in $r.langs })
    if ($rows | is-empty) { return (empty-verdict) }
    let row: HabitRow = ($rows | first)
    let slept: Flag = ($body =~ $row.sleep)
    let looped: Flag = ($body =~ $row.loop)
    let polled: Flag = ($body =~ $row.poll)
    let verdicts: HabitVerdicts = [
        {when: $slept rule: 'any-sleep' says: $"⛔ Owner law since 2026-12-08 — sleep is FORBIDDEN in ($lang): the event is the only clock. ($row.recipe)."}
        {when: $looped rule: 'while-loop' says: $"⛔ Owner law since 2026-12-08 — while/loop is FORBIDDEN in ($lang): a predicate loop is a busy wait. Compose over values with fold, map or any, or subscribe to the event. ($row.recipe)."}
        {when: $polled rule: 'file-poll' says: $"⛔ Reactive subscription law since 2026-12-08 — a file creation is an EVENT, and a run of existence checks is a poll in ($lang): subscribe with `await-created <path> <budget>`, `await-created-by-backoff`, `watch | first` in a job, or `fleet tab await <label>`. ($row.recipe)."}
    ]
    let hit: HabitVerdict = ($verdicts | where when | first | default {when: false, rule: '', says: ''})
    if not $hit.when { return (empty-verdict) }
    {deny: true, rule: $hit.rule, message: $hit.says, warnings: []}
}

# The logging law's row table: what counts as an effectful step, and what
# counts as its log call, per language family. A language outside the map is
# out of this law's jurisdiction, never silently clean.
def step-rows []: nothing -> StepRows {
    [
        # log-step: the nu effect row matches the builtin save, not save-section
        {langs: ['nu'] effect: '(?m)(^|[|;]\s*)(\^[A-Za-z]|save(?![\w-])|rm\b|mv\b|http\s+(get|post)|job\s+spawn|watch\b|await-created|fleet\s)' log: '\blog-step\b'}
        {langs: ['kt' 'kts' 'java' 'scala'] effect: '\b(File\(|\.execute\(|client\.|http\.)' log: '\b(log\.(info|debug|warn|error)|Log\.[diew])\b'}
        {langs: ['py'] effect: '\b(open\(|requests\.|subprocess\.)' log: '\b(log(ger)?\.(info|debug|warning|error))\b'}
        {langs: ['ts' 'tsx' 'js' 'jsx'] effect: '\b(fetch\(|fs\.)' log: '\b(console\.log|log\.(info|debug|warn|error))\b'}
        # Go is deliberately absent: its effect law is errors-as-values plus the
        # go-law hook (ignored errors denied); requiring a log. call in every
        # os./http. fragment blocked editing the Go teaching lessons (owner GO 2027-01-02).
        {langs: ['rs'] effect: '(std::fs|reqwest)' log: '(log::|tracing::)'}
    ]
}

# The offender of the logging law: an effectful step with no log on it or in
# the three lines before it (nushell), or a fragment whose effects carry no
# log call at all (a foreign step's granularity is the fragment). Empty means
# clean.
export def unlogged-step [file: FilePath, body: Body]: nothing -> Message {
    let lang: Language = ($file | path parse | get extension | default '' | str lowercase)
    let rows: StepRows = (step-rows | where {|r| $lang in $r.langs })
    if ($rows | is-empty) { return '' }
    let row: StepRow = ($rows | first)
    # An import line declares a dependency and performs nothing, so it is
    # neither an effectful step nor a log: dropped for every language row,
    # because `import io.ktor.client.HttpClient` matches the Kotlin effect
    # pattern through its package name alone. The numbers stay those of the
    # original source lines.
    let lines: NumberedLines = ($body | lines | enumerate
    | where {|l| not (($l.item | str trim) | str starts-with 'import ') }
    | each {|l| {line: $l.item, n: ($l.index + 1)}})
    let steps: NumberedLines = ($lines | where {|l| $l.line =~ $row.effect })
    if ($steps | is-empty) { return '' }
    let logs: LineNumbers = ($lines | where {|l| $l.line =~ $row.log } | get n)
    let foreign: NumberedLines = (if ($logs | is-empty) { $steps } else { [] })
    let offenders: NumberedLines = (if $lang == 'nu' {
        $steps | where {|s| not ($logs | any {|n| ($n >= ($s.n - 3)) and ($n <= $s.n) })}
    } else {
        $foreign
    })
    if ($offenders | is-empty) { return '' }
    ($offenders | first | get line | str trim | str substring 0..100)
}

# A literal wait budget over a minute is a silent minute: the attempt ceiling
# is 60 s, and the overall deadline belongs in --max.
export def long-wait [body: Body]: nothing -> Message {
    let over: Lines = ($body
    | parse -r '(?i)(?:job\s+recv[^\n]*--timeout|await-created(?!-)[^\n]*?)\s(?<n>\d+)\s*(?<u>sec|secs|second|seconds|min|mins|minute|minutes)\b'
    | where {|r|
        let n: Count = ($r.n | into int)
        let minutes: Flag = (($r.u | str lowercase) | str starts-with 'min')
        (if $minutes { $n >= 2 } else { $n > 60 })
    }
    | each {|r| $'"($r.n)($r.u)"'})
    ($over | first | default '')
}

# The logging law's one verdict: the 60 s ceiling first, then the missing log.
export def logging-verdict [file: FilePath, body: Body]: nothing -> GateVerdict {
    let waited: Message = (long-wait $body)
    if not ($waited | is-empty) {
        let text: Message = $"⛔ Logging law since 2026-12-08 — a wait budget over a minute is a silent minute: ($waited). Cap the attempt at 60sec — the backoff schedule already does — log each attempt, and keep the overall deadline in --max."
        return {deny: true, rule: 'long-wait', message: $text, warnings: []}
    }
    let offender: Message = (unlogged-step $file $body)
    if not ($offender | is-empty) {
        let text: Message = $"⛔ Logging law since 2026-12-08 — an effectful step with no log: ($offender). Put log-step on the step or within the three lines before it: every step logs, in every language, and in nushell no more than a minute passes silent."
        return {deny: true, rule: 'unlogged-step', message: $text, warnings: []}
    }
    empty-verdict
}

# The def-shape half of the typing law, extracted so no if nests in another.
export def shape-verdict [body: Body]: nothing -> GateVerdict {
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

export def typing-verdict [file: FilePath, body: Body]: nothing -> GateVerdict {
    let hyphenVars: ParamNames = ($body | parse -r '(?m)^\s*(?:let|const|mut)\s+(?<n>[\w]+-[\w\-]*)\s*[=:]' | get -o n | default [])
    if not ($hyphenVars | is-empty) {
        let text: Message = $"⛔ Nushell law — hyphenated variables are INVALID: ($hyphenVars | str join ', '). Rename them camelCase: hyphens are for commands, not variables."
        return {deny: true, rule: 'hyphenated-variable', message: $text, warnings: []}
    }

    let sl: Message = (any-sleep $body)
    if not ($sl | is-empty) {
        let text: Message = $"⛔ Owner law since 2026-12-08 — sleep is FORBIDDEN: ($sl). The event is the only clock. Replace it with `cmd | complete` for a child's exit, `job spawn` + `job recv --timeout` — the timeout raises, try/catch is the error branch —, `watch` + `first` for a file event, or `fleet tab await <label>` with exponential budgets and no sleep."
        return {deny: true, rule: 'any-sleep', message: $text, warnings: []}
    }
    let polled: Message = (file-poll $body)
    if not ($polled | is-empty) {
        let text: Message = $"⛔ Reactive subscription law since 2026-12-08 — a file creation is an EVENT, and a repetition carrying an existence check is a poll: ($polled). Subscribe instead: `await-created <path> <budget>` — watch + job recv --timeout, the deadline is the failure branch —, `watch <dir> | first` inside `job spawn`, or `fleet tab await <label>`. `path exists` stays legal as a one-shot precondition, never as a wait."
        return {deny: true, rule: 'file-poll', message: $text, warnings: []}
    }
    let wl: Message = (while-loop $body)
    if not ($wl | is-empty) {
        let text: Message = $"⛔ Owner law since 2026-12-08 — while/loop/until is FORBIDDEN: ($wl). A predicate loop is a busy wait with the sleep removed. Compose over the value: each, reduce, any and fold — early exit is any —, a stream with first/take, or an event subscription with `job recv --timeout` as the deadline."
        return {deny: true, rule: 'while-loop', message: $text, warnings: []}
    }

    let shape: GateVerdict = (shape-verdict $body)
    if $shape.deny { return $shape }

    let looseBindings: ParamNames = (untyped-bindings $body)
    let proseLines: Lines = (prose-in-interpolation $body)
    # The parts are computed OUTSIDE the branch: an if-expression is legal at
    # depth 0, and the owner's law forbids an if inside an if.
    let part1: Message = (if ($looseBindings | is-empty) { '' } else { 'untyped bindings: ' + ($looseBindings | first 4 | str join ', ') + ' — annotate with a named alias like `let n: Row` or pattern annotation `let {$a}: Row` unless the type is evident on the line. ' })
    let part2: Message = (if ($proseLines | is-empty) { '' } else { $"possible LITERAL PARENS in interpolation — they are command calls: ($proseLines | str join ' ⏎ ') — escape them or drop the prose parens. " })
    let ctx: Message = $"⚖️ Nushell law on ($file | path basename): ($part1)($part2)"
    if (not ($looseBindings | is-empty)) or (not ($proseLines | is-empty)) {
        return {deny: false, rule: '', message: '', warnings: [$ctx]}
    }
    empty-verdict
}

# ── 0.118 laws: support destructuring, hard-DENY every 0.118 trap ──

def non-comment-body [body: Body]: nothing -> Body {
    $body | lines | where {|l| not (($l | str trim) | str starts-with '#') } | str join (char nl)
}

# Literal integer ranges with start > end outside slice commands (0.118 counts up only).
export def descending-ranges [src: SourceText]: nothing -> ParamNames {
    let sliceRe: Pattern = '\b(slice|str\s+substring|bytes\s+at|drop\s+nth|str\s+index-of|detect\s+columns)\b'
    let rangeRe: Pattern = '(?<![.\w])(?<a>\d{1,9})\.\.(?<b>\d{1,9})(?![\d.])'
    let cleanLines: Lines = ((non-comment-body $src) | lines | where {|l| not ($l =~ $sliceRe) })
    let pairs: RangePairs = ($cleanLines
        | each {|l|
            $l | parse -r $rangeRe | each {|r|
                let a: Count = ($r.a | into int)
                let b: Count = ($r.b | into int)
                {pair: $"($a)..($b)", diff: ($a - $b)}
            }
        }
        | flatten)
    $pairs | where {|p| $p.diff > 0 } | get pair | uniq
}

type TrapRow = record<rule: RuleId, when: Flag, says: Message>
type TrapRows = list<TrapRow>

# Per-line CSV/TSV gate: an explicit --infer or conversion on one line never
# exempts a different bare CSV/TSV read on another line of the same file.
def csv-untyped [src: SourceText]: nothing -> Flag {
    $src | lines | any {|l|
        let raw: Flag = ($l =~ '(?:from\s+(?:csv|tsv)|open\s+[^\s|\n]+\.(?:csv|tsv))')
        let infer: Flag = ($l =~ '--infer\b')
        let convert: Flag = ($l =~ '\binto\s+(?:int|float|decimal)\b') or ($l =~ 'detect\s+type')
        $raw and (not $infer) and (not $convert)
    }
}

# Integer literal or pure numeric literal arithmetic piped into datetime with
# no --unit flag: 0.118 reads it as nanoseconds. Variable/string pipes are not
# guessed here; `$var * 1000` never matches because the literal must start the
# pipeline stage.
def int-datetime-ns [src: SourceText]: nothing -> Flag {
    let re: Pattern = '(?:^|[|;(=])\s*\d[\d_]*(?:\s*[+*]\s*[\d_]+)*\s*\|\s*into\s+datetime(?![^\n]*--unit)'
    $src =~ $re
}

# def parameters cannot be patterns on 0.118 (parse error, caught pre-write).
def def-param-pattern [src: SourceText]: nothing -> Flag {
    ($src =~ 'def\s+[\w\-!]+\s*\[\s*\{\s*\$') or ($src =~ 'def\s+[\w\-!]+\s*\[[^\]\n]*,\s*\{\s*\$')
}

# Membership `in` on a stepped range fails at runtime (nu::shell::range_with_step).
def range-step-in [src: SourceText]: nothing -> Flag {
    $src =~ '\bin\s+\d+\.\.\d+\.\.\d+'
}

# Pattern default bound to a runtime variable: nu::shell::not_a_constant.
def pat-default-var [src: SourceText]: nothing -> Flag {
    $src =~ '\b(?:let|const|mut)\s*\{[^}\n]*=\s*\$'
}

# Hard 0.118 traps: every 0.118 footgun that changes semantics silently, runs
# insecure SQL, or fails at parse/runtime after passing a casual glance is a
# hard DENY (owner order 2026-12-29: harden to the max, no contextual warnings).
# Priority table: first matching row wins; pure verdict.
export def verdict-0118 [body: Body]: nothing -> GateVerdict {
    let src: Body = (non-comment-body $body)
    let envDot: Pattern = 'env_change\.pwd\b'
    let envRec: Pattern = 'env_change\s*:\s*\{[^}]*\bpwd\s*:'
    let badEnv: Flag = ($src =~ $envDot) or ($src =~ $envRec)
    let ranges: ParamNames = (descending-ranges $src)
    let pPat: Pattern = '\$env\.(?:PROMPT_[A-Z_]+|TRANSIENT_PROMPT_[A-Z_]+)(?!\w)(?!\s*[=?:])'
    let rPat: Pattern = '\$env\.config\.render_right_prompt_on_last_line(?!\w)(?!\s*[=+])'
    let badPrompt: Flag = ($src =~ $pPat) or ($src =~ $rPat)
    let noInferRe: Pattern = ('--no' + '-infer\b')
    let noInferHit: Flag = ($src =~ $noInferRe)
    let csvHit: Flag = (csv-untyped $src)
    let sqliteHit: Flag = ($src =~ '\binto\s+sqlite\b') or ($src =~ '\bstor\s+update\b')
    let envCaseHit: Flag = ($src =~ '\$env\.(?:Config|Pwd|pwd|Home|home|Term|term|User|user|Lang)\b')
    let dateZHit: Flag = ($src =~ 'format\s+date\s+["\x27][^"\x27\n]*%Z')
    let dtNsHit: Flag = (int-datetime-ns $src)
    let checkExHit: Flag = ($src =~ '\bnu-check\s+examples(?:\s|$)')
    let stepInHit: Flag = (range-step-in $src)
    let cellOptOut: Flag = ($src =~ 'cell-path-types\s*=\s*false')
    let patVarDef: Flag = (pat-default-var $src)
    let defPat: Flag = (def-param-pattern $src)
    let rows: TrapRows = [
        {rule: 'env-change-pwd-case' when: $badEnv says: '⛔ 0.118 env_change key case — environment names are case-sensitive on macOS: the lowercase `pwd` key in `env_change` never runs on directory changes and prints an error on 0.118. Use capital `PWD` (`$env.config.hooks.env_change.PWD`).'}
        {rule: 'descending-range-countdown' when: (not ($ranges | is-empty)) says: $"⛔ 0.118 ranges count UP only — these literal ranges are now EMPTY instead of counting down: ($ranges | str join ', '). To count down, count up and reverse: `1..5 | reverse`."}
        {rule: 'prompt-var-unseeded' when: $badPrompt says: '⛔ 0.118 prompt variables are no longer seeded at startup — reading an unset legacy `PROMPT` variable fails. Read `$env.config.prompt.left` (or `.right`, `.indicator`, `.transient.*`) instead, or probe with optional access (append `?` after the variable name) when checking a user override. For right-prompt placement use `prompt.render_right_on_last_line` (the old last-line key can no longer be read).'}
        {rule: 'sqlite-key-cve' when: $sqliteHit says: '⛔ Open SQLite SQL injection CVEs on Nushell 0.118.0 (CVE-2026-160827 in the into-sqlite path and CVE-2026-160828 in the stor-update path; upstream fix PR #20113 is not in any stable release yet). Crafted record keys rewrite the SQL statement. Hard-blocked: write via parameterized psql or the sqlite3 CLI with an explicit identifier allowlist, or exchange CSV/JSON until a patched Nushell ships.'}
        {rule: 'csv-no-infer-flag' when: $noInferHit says: '⛔ 0.118 deprecated CSV/TSV no-infer flag — the legacy inference opt-out flag is deprecated and prints a parser deprecation warning on every run. Drop the flag (0.118 defaults to string fields) and convert numeric columns explicitly, or pass `--infer` to opt into type inference.'}
        {rule: 'csv-string-fields' when: $csvHit says: '⛔ 0.118 CSV/TSV fields default to strings — reading CSV/TSV without explicit type intent silently breaks numeric math, sort and typed joins (join keys now require matching types). Pass `--infer` on that read line to opt into inference, or run `into int` / `into float` / `detect type` on that line; each CSV read line must state its own intent.'}
        {rule: 'env-name-case' when: $envCaseHit says: '⛔ 0.118 environment names are case-sensitive on macOS — wrong-case env reads fail or return nothing. Only PATH, NO_COLOR, FORCE_COLOR and CLICOLOR stay case-insensitive. Use uppercase PWD, HOME, TERM, USER, LANG and lowercase `$env.config`, spelling each environment variable in its exact defined case.'}
        {rule: 'date-format-zone-abbr' when: $dateZHit says: '⛔ 0.118 zone abbreviation format `%Z` — on zoned dates `%Z` prints an abbreviation like EDT rather than an unambiguous offset, and `%Z` changed meaning from 0.117. Format the numeric offset with `%:z` (for example -04:00) or the IANA zone name with `%:Q` (like America/New_York).'}
        {rule: 'into-datetime-ns-default' when: $dtNsHit says: '⛔ 0.118 integer into datetime needs `--unit` — a bare integer piped into datetime is read as NANOSECONDS (off by 1000x for epoch ms and 1000000x for epoch sec). Pass `--unit sec`, `--unit ms` or `--unit ns` explicitly, pipe a duration with a unit suffix, or parse a string with `--format`.'}
        {rule: 'nucheck-examples-exec' when: $checkExHit says: '⛔ nu-check bare-word examples argument trap — passing that bare word to nu-check imports the target and EXECUTES its export-env blocks on import, and exits 0 even when examples fail. Pass an explicit path with a slash prefix (for example ./examples or an absolute file path) and assert example statuses in a test.'}
        {rule: 'range-step-interval' when: $stepInHit says: '⛔ 0.118 stepped range is not an interval — testing membership with `in` on a range that has a step fails at runtime with nu::shell::range_with_step (ranges with `in` are continuous intervals). Spread the stepped range into a list first with [...(start..end..step)] or use an unstepped interval.'}
        {rule: 'cell-path-types-disabled' when: $cellOptOut says: '⛔ 0.118 cell-path-types opt-out is forbidden here — turning `cell-path-types` to `false` restores silent unchecked cell paths and hides missing-field and type errors. Keep the default strict typecheck and use optional cell paths (`?`) plus explicit `default` where a field can be absent.'}
        {rule: 'pattern-default-non-const' when: $patVarDef says: '⛔ 0.118 pattern default must be a parse-time constant — a runtime variable after `=` inside a destructuring pattern fails to parse (nu::shell::not_a_constant). Bind a `const` literal value for the default, or destructure with `?` and apply `default` on the binding in the body.'}
        {rule: 'def-param-pattern' when: $defPat says: '⛔ 0.118 command parameters cannot be patterns — a destructuring pattern in a `def` parameter list is a parse error (a command parameter must be a name). Take a named parameter annotated with a record alias and destructure it in the body.'}
    ]
    let hits: TrapRows = ($rows | where when)
    if ($hits | is-empty) { return (empty-verdict) }
    let hit: TrapRow = ($hits | first)
    {deny: true, rule: $hit.rule, message: $hit.says, warnings: []}
}

# ── the alias law: no weak types, no inline shapes, no nesting ────────────

# Classify ONE annotation. The zero finding means clean; nothing here is null
# or any, so the whole pipeline stays typed.
export def annotation-finding [n: LineNumber, name: Name, ty: TypeText, strict: Flag]: nothing -> AliasFinding {
    let t: TypeText = ($ty | str trim)
    if ($t | is-empty) { return (no-finding) }
    if ($t =~ '\bany\b') {
        return {line: $n, name: $name, type: $t, kind: 'weak'}
    }
    if (($t =~ '\brecord\b') or ($t =~ '\btable\b')) {
        return {line: $n, name: $name, type: $t, kind: 'record'}
    }
    if ($t =~ '\blist\b(?!\s*<)') {
        return {line: $n, name: $name, type: $t, kind: 'weak'}
    }
    if not $strict { return (no-finding) }
    if $t == 'nothing' { return (no-finding) }
    let primitives: Primitives = ['string' 'int' 'float' 'bool' 'path' 'duration' 'datetime' 'any' 'closure' 'list' 'record' 'table']
    if ($t in $primitives) {
        return {line: $n, name: $name, type: $t, kind: 'scalar'}
    }
    if ($t =~ '^[A-Za-z_][\w\-]*$') { return (no-finding) }
    {line: $n, name: $name, type: $t, kind: 'scalar'}
}

def binding-findings [body: Body, strict: Flag]: nothing -> AliasFindings {
    $body
    | lines
    | enumerate
    | each {|row|
        let line: SourceLine = $row.item
        let n: LineNumber = ($row.index + 1)
        let plain: BindingRows = ($line | parse -r '^\s*(?:let|const|mut)\s+(?<n>[\w\-]+)\s*:\s*(?<t>[^=]+?)\s*=(?!=)')
        if not ($plain | is-empty) { return (annotation-finding $n ($plain | get 0.n) ($plain | get 0.t) $strict) }
        let pat: PatBindRows = ($line | parse -r '^\s*(?:let|const|mut)\s+[\{\[].*?[\]\}]\s*:\s*(?<t>[^=]+?)\s*=(?!=)')
        if ($pat | is-empty) { return (no-finding) }
        annotation-finding $n 'pattern' ($pat | get 0.t) $strict
    }
    | where {|f| $f.line > 0 }
}

def param-finding [decl: ParamText, n: LineNumber, strict: Flag]: nothing -> AliasFinding {
    let d: ParamText = ($decl | str replace --regex '\s+=.*$' '' | str trim)
    if ($d | str starts-with '--') { return (no-finding) }
    if ($d | str starts-with '...') { return (no-finding) }
    if not ($d | str contains ':') { return (no-finding) }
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
    | where {|f| $f.line > 0 }
}

def emit-block [name: Name, line: LineNumber, header: Body, blocks: DefBlocks]: nothing -> DefState {
    let block: DefBlock = {name: $name, line: $line, header: $header}
    {active: false, start: 0, name: '', buffer: '', blocks: ($blocks | append [$block])}
}

def def-step [row: NumberedLine, state: DefState]: nothing -> DefState {
    if $state.active and ($row.line =~ '\]\s*:') {
        return (emit-block $state.name $state.start ($state.buffer + "\n" + $row.line) $state.blocks)
    }
    if $state.active {
        return {active: true, start: $state.start, name: $state.name, buffer: ($state.buffer + "\n" + $row.line), blocks: $state.blocks}
    }
    let head: NameRows = ($row.line | parse -r '^\s*(?:export\s+)?def\s+(?<n>[\w\-!]+)\s*\[')
    if ($head | is-empty) { return $state }
    let name: Name = ($head | get 0.n)
    if ($row.line =~ '\]\s*:') {
        return (emit-block $name $row.n $row.line $state.blocks)
    }
    {active: true, start: $row.n, name: $name, buffer: $row.line, blocks: $state.blocks}
}

# Assemble every def header across lines before any parameter or return check:
# a multiline signature is still one signature. The header ends at `]:`; the
# body is never included.
def def-blocks [body: Body]: nothing -> DefBlocks {
    let numbered: NumberedLines = ($body | lines | enumerate | each {|row| {line: $row.item, n: ($row.index + 1)}})
    let state: DefState = ($numbered | reduce --fold {active: false, start: 0, name: '', buffer: '', blocks: []} {|row, acc| def-step $row $acc})
    $state.blocks
}

def def-findings [body: Body, strict: Flag]: nothing -> AliasFindings {
    let blocks: DefBlocks = (def-blocks $body)
    $blocks
    | each {|block|
        # A multiline signature separates its parameters by NEWLINE, not by
        # commas: flatten with a top-level comma so split-params keeps every
        # parameter distinct (measured 6/12 — a strict def with one param per
        # line was read as one raw type). Signature comments are stripped
        # first: their prose would otherwise become part of a type.
        let flat: Body = ($block.header | lines | each {|l| $l | str replace --regex '\s+#.*$' ''} | str join ',')
        let head: HeaderRows = ($flat | parse -r '\[(?<p>[^\]]*)\]\s*:\s*(?<r>[^{]+)')
        let params: ParamText = (if ($head | is-empty) { '' } else { $head | get 0.p })
        let sig: ParamText = (if ($head | is-empty) { '' } else { $head | get 0.r })
        let declarations: Declarations = (split-params $params)
        let fromParams: AliasFindings = ($declarations | each {|p| param-finding $p $block.line $strict } | where {|f| $f.line > 0 })
        let fromReturn: AliasFindings = (if ($sig | is-empty) { [] } else { return-findings $sig $block.line $strict })
        ($fromParams ++ $fromReturn)
    }
    | flatten
}

# Alias DEFINITIONS are code too: no `any` without a # boundary: reason on
# the line above, no unshaped record/table/list, no nested record types.
def alias-def-findings [body: Body]: nothing -> AliasFindings {
    let lines: Lines = ($body | lines)
    $lines
    | enumerate
    | each {|row|
        let line: SourceLine = ($row.item | str trim)
        let n: LineNumber = ($row.index + 1)
        if not (($line | str starts-with 'type ') or ($line | str starts-with 'export type ')) { return [] }
        let head: NameRows = ($line | parse -r '^(?:export\s+)?type\s+(?<n>[A-Za-z_][\w\-]*)')
        let name: Name = (if ($head | is-empty) { 'alias' } else { $head | get 0.n })
        let rhs: TypeText = ($line | str replace --regex '^(?:export\s+)?type\s+[A-Za-z_][\w\-]*\s*=\s*' '' | str trim)
        let priorIndex: LineNumber = ($row.index - 1)
        let prior: SourceLine = (if $priorIndex >= 0 { ($lines | get $priorIndex | str trim) } else { '' })
        let isBoundary: Flag = ($prior | str starts-with '# boundary:')
        let weak: AliasFindings = (if (($rhs =~ '\bany\b') and (not $isBoundary)) { [{line: $n, name: $name, type: $rhs, kind: 'weak'}] } else { [] })
        let unshaped: AliasFindings = (if ($rhs in ['record' 'table' 'list']) { [{line: $n, name: $name, type: $rhs, kind: 'record'}] } else { [] })
        let nesting: Count = ($rhs | parse -r 'record<' | length)
        let nested: AliasFindings = (if $nesting > 1 { [{line: $n, name: $name, type: $rhs, kind: 'nested'}] } else { [] })
        ($weak ++ $unshaped ++ $nested)
    }
    | flatten
}

# One alias, one declaration: a second `type Name` in the same file silently
# shadows the first and the file loses a shape (the merged 7/12 candidate-recall
# shipped MatchRow/MatchRows twice; every gate passed). The scan shares the
# alias-definition line shape, so comments and strings keep their exemption.
def duplicate-alias-findings [body: Body]: nothing -> AliasFindings {
    let decls: AliasFindings = ($body
        | lines
        | enumerate
        | each {|row|
            let line: SourceLine = ($row.item | str trim)
            if not (($line | str starts-with 'type ') or ($line | str starts-with 'export type ')) { return (no-finding) }
            let head: NameRows = ($line | parse -r '^(?:export\s+)?type\s+(?<n>[A-Za-z_][\w\-]*)')
            if ($head | is-empty) { return (no-finding) }
            {line: ($row.index + 1), name: ($head | get 0.n), type: '', kind: 'duplicate'}
        }
        | where {|f| $f.line > 0 })
    let dupNames: ParamNames = ($decls | group-by name --to-table | where {|g| ($g.items | length) > 1 } | get name)
    $decls | where {|f| $f.name in $dupNames }
}

export def alias-verdict [body: Body]: nothing -> GateVerdict {
    let strict: Flag = (strict-marker? $body)
    let annotations: AliasFindings = ((binding-findings $body $strict) ++ (def-findings $body $strict))
    let findings: AliasFindings = ($annotations ++ (alias-def-findings $body))
    let duplicates: AliasFindings = (duplicate-alias-findings $body)
    if not ($duplicates | is-empty) {
        let detail: Message = ($duplicates | each {|f| $"line ($f.line): ($f.name)" } | str join ' · ')
        let text: Message = $"⛔ Duplicate type alias — ($detail). One name, one declaration: the second silently shadows the first and the file loses a shape. Remove the copy or rename it."
        return {deny: true, rule: 'duplicate-alias', message: $text, warnings: []}
    }
    let weak: AliasFindings = ($findings | where {|f| $f.kind == 'weak' })
    if not ($weak | is-empty) {
        let detail: Message = ($weak | first 3 | each {|f| $"line ($f.line) ($f.name): ($f.type)" } | str join ' · ')
        let text: Message = $"⛔ No weak types — ($detail). We own this code end to end: every value has a named shape and an intent. `any` and unbounded list are denied. Untrusted data enters through ONE alias preceded by `# boundary: reason` and is parsed into a typed record immediately."
        return {deny: true, rule: 'weak-type', message: $text, warnings: []}
    }
    let records: AliasFindings = ($findings | where {|f| $f.kind == 'record' })
    if not ($records | is-empty) {
        let detail: Message = ($records | first 3 | each {|f| $"line ($f.line) ($f.name): ($f.type)" } | str join ' · ')
        let text: Message = $"⛔ Alias law — a record or table is spelled inline or unshaped: ($detail). Declare the shape once above — type FuncResult = record<value1: string, value2: int> — then bind let result: FuncResult. No anonymous or unshaped record/table in a binding, parameter, return or alias definition."
        return {deny: true, rule: 'record-without-alias', message: $text, warnings: []}
    }
    let nested: AliasFindings = ($findings | where {|f| $f.kind == 'nested' })
    if not ($nested | is-empty) {
        let detail: Message = ($nested | first 2 | each {|f| $"line ($f.line) ($f.name): ($f.type)" } | str join ' · ')
        let text: Message = $"⛔ Nested record type — ($detail). Name the inner shape first, then refer to its alias: type Data = record<...>, type Event = record<data: Data>. Signatures stay one level deep."
        return {deny: true, rule: 'nested-record', message: $text, warnings: []}
    }
    let scalars: AliasFindings = ($findings | where {|f| $f.kind == 'scalar' })
    if not ($scalars | is-empty) {
        let detail: Message = ($scalars | first 3 | each {|f| $"line ($f.line) ($f.name): ($f.type)" } | str join ' · ')
        let text: Message = $"⛔ Alias law — raw type annotations: ($detail). Every owner file is strict by default: declare the role above — type Name = string, type Count = int, type Items = list<string> — then annotate with the alias. The standalone backticked line `# aliases: loose` is the explicit opt-out for a legacy file; record/any rules still apply."
        return {deny: true, rule: 'scalar-without-alias', message: $text, warnings: []}
    }
    empty-verdict
}

# ── the anti-pattern lint ─────────────────────────────────────────────────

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
        msg: "anti-pattern dispatch-chain (law entry 1): 3+ arms is a dispatch chain — the chain must DIE, not relocate. Classify the flags once into a mode record (the priority-ordered predicate table picks the winner) and dispatch via a table of closures."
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

def node-bin []: nothing -> NodePath {
    let mise: NodePath = '/Users/lattenero/.local/share/mise/shims/node'
    let candidates: Declarations = [$mise 'node']
    let usable: Declarations = ($candidates | where {|c|
        if $c == 'node' { (which node | is-not-empty) } else { $c | path exists }
    })
    ($usable | first | default '')
}

def ast-findings [text: Body]: nothing -> AstFindings {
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
    $parsed
    | get -o findings
    | default []
    | each {|f| {
        kind: ($f | get -o kind | default '' | into string)
        line: ($f | get -o line | default 0 | into int)
        text: ($f | get -o text | default '' | into string)
    }}
}

def chain-verdict [findings: AstFindings]: nothing -> GateVerdict {
    let chains: AstFindings = ($findings | where {|f| $f.kind == 'chain' })
    if ($chains | is-empty) { return (empty-verdict) }
    let detail: Message = ($chains | each {|f| $"  line ($f.line): ($f.text)" } | str join (char nl))
    let text: Message = $"⛔ anti-pattern dispatch-chain · AST — the else-if chain is REAL SYNTAX, the chain must DIE not relocate. Classify once into a mode record + dispatch via a table of closures:\n($detail)"
    {deny: true, rule: 'dispatch-chain', message: $text, warnings: []}
}

def nested-verdict [findings: AstFindings]: nothing -> GateVerdict {
    let nested: AstFindings = ($findings | where {|f| $f.kind == 'nested' })
    if ($nested | is-empty) { return (empty-verdict) }
    let detail: Message = ($nested | each {|f| $"  line ($f.line): ($f.text)" } | str join (char nl))
    let text: Message = $"⛔ anti-pattern nested-if · AST — an if sits inside another if. Flatten with and, take a guard return, extract a helper, or pick a strategy row from a predicate table:\n($detail)"
    {deny: true, rule: 'nested-if', message: $text, warnings: []}
}

export def regex-verdict [body: Body]: nothing -> GateVerdict {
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

export def spanish-comment-lines [src: SourceText]: nothing -> Lines {
    $src
    | lines
    | where {|l| (is-comment-line $l) and (($l =~ '[áéíóúñü¿¡]') or ($l =~ '(?i)\b(que|para|pero|porque|también|además|archivo|función|devuelve|permite|corré|según|versión|código|opción|entonces|cuando|solamente|hacer)\b')) }
    | each {|l| $l | str trim | str substring 0..110 }
}

export def english-warnings [file: FilePath, body: Body]: nothing -> Warnings {
    if not ($file =~ '\.(kt|kts|ts|tsx|js|jsx|java|rs|py|nu|scala|go|rb|sh|sql|md|yaml|yml|toml)$') { return [] }
    let malas: Lines = (spanish-comment-lines $body)
    if ($malas | is-empty) { return [] }
    [$"⚖️ English law on ($file | path basename) — these comment lines look Spanish: ($malas | str join ' ⏎ '). ALL work output is English by default — top-level maxim: code, names, comments, docs, commits. Rewrite them in English."]
}

# ── the dispatcher ────────────────────────────────────────────────────────

# ── the strict-mismatch diagnosis ─────────────────────────────────────────

# The descending powers of two: the fixed probe schedule of a binary search
# written as a fold, so no loop exists anywhere.
def probe-descents []: nothing -> Probes {
    1..20 | each {|k| 2 ** ($k - 1) } | reverse
}

# The longest prefix of old that occurs in source, in bytes: «this much of old
# occurs» is monotone in the length, so the descending powers of two land on
# the greatest true length. Zero means nothing of old occurs at all.
def longest-prefix [source: SourceText, old: Body]: nothing -> Count {
    let size: Count = ($old | str length)
    probe-descents
    | reduce --fold 0 {|w, acc|
        let k: Count = ($acc + $w)
        let piece: Body = ($old | str substring 0..<$k)
        if ($k <= $size) and ($source | str contains $piece) { $k } else { $acc }
    }
}

# The longest tail of old the file still shares after the divergence, in
# bytes, capped so head and tail never overlap: the shared tail picks the best
# occurrence among the places the head matches.
def longest-suffix [source: SourceText, old: Body, cap: Count]: nothing -> Count {
    let size: Count = ($old | str length)
    probe-descents
    | reduce --fold 0 {|w, acc|
        let r: Count = ($acc + $w)
        let piece: Body = (if $r == 0 { '' } else { $old | str substring (($size - $r)..($size - 1)) })
        if ($r <= $cap) and ($source | str contains $piece) { $r } else { $acc }
    }
}

# A text rendered the way the tool call must carry it: JSON escaping, a
# literal backslash as two characters and a line break as backslash + n, with
# the characters JSON leaves raw but a reader cannot see named.
def shown [text: Text]: nothing -> Text {
    $text
    | to json -r
    | str substring 1..<-1
    | str replace -a "\u{a0}" '<non-breaking space>'
    | str replace -a "\u{200b}" '<zero-width space>'
    | str replace -a "\u{3000}" '<ideographic space>'
    | str replace -r -a '[\x{7F}\x{1680}\x{2000}-\x{200F}\x{2028}-\x{202F}\x{205F}\x{FEFF}]' '<an invisible character>'
}

# A short, boundary-safe window of text starting at a byte offset: the window
# over-provisions bytes (four per character) and the char split drops the cut
# tail, so no replacement character can enter a shown slice.
def window [text: Text, at: Count, width: Count]: nothing -> Text {
    $text | str substring ($at)..($at + ($width * 4)) | split chars | first $width | str join
}

# The occurrence of the matching head that the shared tail explains best: the
# last occurrence of the head that sits before the first occurrence of the
# tail; the first occurrence when the tail is absent or sits too early.
def divergence-site [source: SourceText, head: Body, tail: Body]: nothing -> Position {
    let first: Position = ($source | str index-of $head)
    if ($tail | is-empty) { return $first }
    let join: Position = ($source | str index-of $tail)
    let headEnd: Count = ($first + ($head | str length))
    if ($join < $headEnd) { return $first }
    let back: Position = ($source | str index-of -e -r 0..($join - 1) $head)
    if $back < 0 { return $first }
    $back
}

# The strict-mismatch diagnosis: where the received old_string stops matching
# the file's best occurrence, with a short escaped slice of both sides there.
# The two measured shapes (a literal backslash sent as one JSON escape) get
# their own teaching; every other divergence gets the generic slice line.
export def mismatch-lesson [source: SourceText, old: Body]: nothing -> Message {
    let size: Count = ($old | str length)
    let chars: Count = ($old | split chars | length)
    let matched: Count = (longest-prefix $source $old)
    if $matched == 0 {
        let fFirst: Text = (shown (window $old 0 16))
        let fFirstQuote: Text = ('"' + $fFirst + '"')
        return $"not one character of old_string occurs in the file — its first characters ($fFirstQuote) are absent: read the file again and copy the exact text"
    }
    if $matched == $size {
        return 'the whole old_string occurs in the file, so the text is not what fails here'
    }
    let head: Body = ($old | str substring 0..<$matched)
    let tailLen: Count = (longest-suffix $source $old ($size - $matched))
    let tail: Body = (if $tailLen == 0 { '' } else { $old | str substring (($size - $tailLen)..($size - 1)) })
    let site: Position = (divergence-site $source $head $tail)
    let at: Count = ($site + $matched)
    let headLines: Lines = ($head | split row (char nl))
    let line: Count = ($headLines | length)
    let column: Count = (($headLines | last | split chars | length) + 1)
    let atChars: Count = ($head | split chars | length)
    let locator: Message = $"diverges at character ($atChars) of ($chars) in old_string \(line ($line), column ($column)\)"
    let fShown: Text = (shown (window $source $at 16))
    let eShown: Text = (shown (window $old $matched 16))
    let fQuote: Text = ('"' + $fShown + '"')
    let eQuote: Text = ('"' + $eShown + '"')
    let f0: Text = (window $source $at 1)
    let f1: Text = (window $source ($at + 1) 1)
    let e0: Text = (window $old $matched 1)
    let backslash: Flag = ($f0 == '\')
    # The sole-difference check: after the two file bytes the backslash costs,
    # does the rest of the edit still match the file?
    let restLen: Count = ($size - $matched - 1)
    let editRest: Body = (if $restLen <= 0 { '' } else { $old | str substring ($matched + 1).. })
    let fileRest: Body = (if $restLen <= 0 { '' } else { $source | str substring ($at + 2)..($at + 1 + $restLen) })
    let sole: Flag = ($editRest == $fileRest)
    let lesson: Message = 'a literal backslash in old_string must be sent as two characters (\\) in the tool call'
    let namedF1: Text = (shown $f1)
    let nQuote: Text = ('"' + $namedF1 + '"')
    let shapeA: Flag = ($backslash and ($e0 == (char nl)))
    let shapeB: Flag = ($backslash and ($f1 == $e0))
    let rows: ShapeRows = [
        {when: $shapeA says: $"the file has ($fQuote) \(backslash + ($namedF1), two characters\), the edit has a line break there — ($lesson)"}
        {when: $shapeB says: $"the file has ($fQuote) \(backslash + ($nQuote), two characters\), the edit has only ($nQuote) there — ($lesson)"}
        {when: $backslash says: $"the file has ($fQuote), the edit has ($eQuote) — ($lesson)"}
        {when: true says: $"the file has ($fQuote), the edit has ($eQuote) — copy the text from the file exactly"}
    ]
    let hit: ShapeRow = ($rows | where when | first | default {when: false, says: ''})
    let soleNote: Message = (if (($shapeA or $shapeB) and $sole) { ', and that is the only difference' } else { '' })
    $"($locator): ($hit.says)($soleNote)"
}

# The strict mismatch's reason: the count alone for 2+ occurrences (the fix is
# a longer, unique old_string), and for none the count plus the diagnosis that
# teaches where the text diverges.
def mismatch-reason [source: SourceText, old: Body, occurrences: Count]: nothing -> Message {
    let head: Message = $"old_string matches ($occurrences) times; a strict file needs exactly one match"
    if $occurrences != 0 { return $head }
    let why: Message = (mismatch-lesson $source $old)
    $"($head). ($why)"
}

def read-old-source [file: FilePath]: nothing -> SourceAttempt {
    if not ($file | path exists) {
        return {ok: false, source: '', reason: 'the edited file does not exist'}
    }
    try {
        {ok: true, source: (open --raw $file), reason: ''}
    } catch {
        {ok: false, source: '', reason: 'the edited file is unreadable, so the strict law fails closed'}
    }
}

def prospective-source [file: FilePath, old: Body, new: Body, replaceAll: Flag]: nothing -> SourceAttempt {
    if not ($file | path exists) {
        return {ok: false, source: '', reason: 'the edited file does not exist, so the full source cannot be checked'}
    }
    let read: SourceAttempt = (try {
        {ok: true, source: (open --raw $file), reason: ''}
    } catch {
        {ok: false, source: '', reason: 'the edited file is unreadable, so the full source cannot be checked'}
    })
    if not $read.ok { return $read }
    if ($old | is-empty) {
        return {ok: false, source: '', reason: 'the edit carries no old_string'}
    }
    let occurrences: Count = (($read.source | split row $old | length) - 1)
    if (not $replaceAll) and ($occurrences != 1) {
        return {ok: false, source: '', reason: (mismatch-reason $read.source $old $occurrences)}
    }
    let next: Body = (if $replaceAll {
        $read.source | str replace -a $old $new
    } else {
        $read.source | str replace $old $new
    })
    {ok: true, source: $next, reason: ''}
}

def parse-payload [raw: JsonValue]: nothing -> HookPayload {
    let inputRaw: JsonValue = ($raw | get -o tool_input | default {})
    let input: ToolInput = {
        file_path: ($inputRaw | get -o file_path | default '' | into string)
        old_string: ($inputRaw | get -o old_string | default '' | into string)
        new_string: ($inputRaw | get -o new_string | default '' | into string)
        content: ($inputRaw | get -o content | default '' | into string)
        replace_all: ($inputRaw | get -o replace_all | default false | into bool)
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
    let fragment: Body = (if $tool == "Edit" { $payload.tool_input.new_string } else { $payload.tool_input.content })
    if ($fragment | is-empty) { exit 0 }
    let sid: Sid = $payload.session_id
    let lang: Language = ($file | path parse | get extension | default '')
    let isNu: Flag = ($file | str lowercase | str ends-with '.nu')
    let isEdit: Flag = ($tool == "Edit")

    let oldAttempt: SourceAttempt = (if ($isEdit and $isNu) {
        read-old-source $file
    } else {
        {ok: true, source: '', reason: ''}
    })
    if $isNu and $isEdit and (not $oldAttempt.ok) {
        let denied: GateVerdict = {deny: true, rule: 'edit-source-unreadable', message: $"⛔ ($oldAttempt.reason). A whole-file law cannot be bypassed with a partial edit.", warnings: []}
        deny-and-stop $denied $file $lang $tool $sid $log
    }

    # Every .nu Edit is judged against the whole prospective file: a partial
    # edit can never smuggle pre-existing debt past the law.
    let needsFull: Flag = ($isNu and $isEdit)
    let editAttempt: SourceAttempt = (if $needsFull {
        (prospective-source $file $payload.tool_input.old_string $fragment $payload.tool_input.replace_all)
    } else {
        {ok: true, source: $fragment, reason: ''}
    })
    if not $editAttempt.ok {
        let denied: GateVerdict = {deny: true, rule: 'strict-source-assembly', message: $"⛔ ($editAttempt.reason).", warnings: []}
        deny-and-stop $denied $file $lang $tool $sid $log
    }

    let checkBody: Body = (if $needsFull { $editAttempt.source } else { $fragment })

    let typing: GateVerdict = (if $isNu { typing-verdict $file $checkBody } else { empty-verdict })
    if $typing.deny { deny-and-stop $typing $file $lang $tool $sid $log }

    let habits: GateVerdict = (if $isNu { empty-verdict } else { habits-verdict $file $fragment })
    if $habits.deny { deny-and-stop $habits $file $lang $tool $sid $log }

    let logs: GateVerdict = (logging-verdict $file $fragment)
    if $logs.deny { deny-and-stop $logs $file $lang $tool $sid $log }

    let aliases: GateVerdict = (if $isNu { alias-verdict $checkBody } else { empty-verdict })
    if $aliases.deny { deny-and-stop $aliases $file $lang $tool $sid $log }

    let lint: GateVerdict = (if $isNu { lint-verdict $checkBody } else { empty-verdict })
    if $lint.deny { deny-and-stop $lint $file $lang $tool $sid $log }

    let v0118: GateVerdict = (if $isNu { verdict-0118 $checkBody } else { empty-verdict })
    if $v0118.deny { deny-and-stop $v0118 $file $lang $tool $sid $log }

    let english: Warnings = (english-warnings $file $checkBody)
    let warnings: Warnings = ($typing.warnings ++ $aliases.warnings ++ $lint.warnings ++ $english)
    if not ($warnings | is-empty) {
        let ctx: Message = ($warnings | str join "\n\n")
        trace-event $sid 'nu-law' 'warn' $file --tool $tool --chars ($ctx | str length) --text $ctx
        { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: $ctx } } | to json -r | print
    }
    exit 0
}
