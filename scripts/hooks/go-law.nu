#!/opt/homebrew/bin/nu
# go-law.nu — Go's PreToolUse(Write|Edit) gate. Seven laws (owner 2/1/2027):
#
# 1. THE IGNORED-ERROR LAW: `_ = f()` and any assignment that drops a call's
#    final result with `_` is DENIED — errors are values; check them or return
#    them. `must` belongs in main/tests.
# 2. THE TYPE-ASSERTION LAW (the cast law in Go shape): `x.(T)` without
#    comma-ok is DENIED — use `v, ok := x.(T)` or a type switch with default.
# 3. THE PANIC-EXIT LAW: `panic(`, `log.Fatal*` and `os.Exit(` outside
#    func main are DENIED — return an error; main is the one exit point.
# 4. THE INIT LAW: `func init()` is DENIED — explicit construction in main.
# 5. THE REACTIVE LAW: `time.Sleep(` and bare `for {` busy loops are DENIED —
#    select on ctx.Done()/timers/channels; testing/synctest in tests.
# 6. THE STRUCTURED-CONCURRENCY LAW: a `go` launch in a file with no join or
#    cancel evidence (Wait(), errgroup, channel receive, ctx.Done) is DENIED.
# 7. THE NO-LOOSE-STRING LAW: string literals outside their declaration home
#    (const/var blocks, imports) are DENIED — named constants / the phrase's
#    own declaration. Tests are exempt; raw backtick strings are artifacts.
#
# Exemption: a file that deliberately demonstrates a forbidden form declares
#   // go-law: exempt <rule>[,<rule>...]   (or `*` for all rules)
# anywhere in the file. Comments are stripped before every scan. Per the
# owner's 2/1/2027 decision: narrow exemptions only — a teaching file that
# shows a banned form declares it in-line; everything else is enforced.
#
# Scope honesty: the gate judges what the edit ADDS (Write: whole content;
# Edit: new_string). File-scoped checks (bare-go) look at that fragment.
# Fail-open: a crash exits nonzero-but-not-2 and never blocks.
#
# aliases: strict
# purity: strict

export type DenialsPath = path
export type LogPath = path
export type SessionId = string
export type HookName = string
export type RuleName = string
export type Language = string
export type TargetText = string
export type Line = string
export type Lines = list<Line>
export type Text = string
export type HookInput = string
export type Description = string
export type MessageText = string
export type ContentText = string
export type CodeText = string
export type NameText = string
export type KindText = string
export type RuleNames = list<RuleName>
export type RowBool = bool
export type TestFlag = bool
export type Count = int
export type Counts = list<Count>
export type Indices = list<Count>
export type LineNumber = int
export type Finding = record<rule: RuleName, name: NameText, kind: KindText>
export type Findings = table<rule: RuleName, name: NameText, kind: KindText>
export type MainState = record<start: LineNumber, end: LineNumber, depth: Count, active: RowBool>
export type MainRange = record<start: LineNumber, end: LineNumber>
export type BlockState = record<inConst: RowBool, inImport: RowBool, inVar: RowBool>
export type RowStep = record<n: LineNumber, flagged: RowBool, state: BlockState>
export type RowSteps = list<RowStep>
export type TailLines = list<Line>

# boundary: the harness's PreToolUse event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

const DENIALS: DenialsPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'
const TURBO: RuleName = '*'

# The trace boundary: a go-law deny is a decision; the prompt timeline carries
# the rule and the exact teaching text.
use /Users/lattenero/Scripts/lib/hook-trace.nu trace-event
use /Users/lattenero/Scripts/lib/log.nu log-step

# The code face: comments and every string literal removed (raw backtick
# strings first because they may span lines; then single-line interpreted
# strings; then block and line comments). Prose never trips a rule.
# pure
def code-only [content: ContentText]: nothing -> CodeText {
    $content
    | str replace -a -r '(?s)`[^`]*`' ''
    | str replace -a -r '"(?:[^"\\\n]|\\.)*"' ''
    | str replace -a -r '(?s)/\*.*?\*/' ''
    | str replace -a -r '(?m)//[^\n]*' ''
}

# The loose-string face: comments and raw backtick strings removed,
# interpreted string literals KEPT. Backtick strings are code artifacts
# (regexes, SQL, JSON) whose declaration is their name.
# pure
def comment-free [content: ContentText]: nothing -> CodeText {
    $content
    | str replace -a -r '(?s)`[^`]*`' ''
    | str replace -a -r '(?s)/\*.*?\*/' ''
    | str replace -a -r '(?m)//[^\n]*' ''
}

# A finding's taught-back snippet: quotes folded to single quotes, clipped.
# pure
def snippet [line: Line]: nothing -> NameText {
    $line | str replace -a '"' "'" | str trim | str substring 0..99
}

# The explicit per-file exemptions: `// go-law: exempt rule[,rule]` comments.
# pure
def exempt-rules [content: ContentText]: nothing -> RuleNames {
    let rows: RuleNames = (try {
        $content
        | parse -r '(?m)//\s*go-law:\s*exempt\s+(?<rules>[A-Za-z0-9_,\- \t*]*)'
        | get rules
        | split row ','
        | each {|r| $r | str trim }
        | where {|r| $r | is-not-empty }
    } catch { [] })
    $rows
}

# Whether a rule is exempted by the file's pragma (`*` exempts all).
# pure
def rule-exempt [rule: RuleName, exempt: RuleNames]: nothing -> RowBool {
    ($exempt | any {|e| ($e == $TURBO) or ($e == $rule)})
}

# Opening minus closing braces on one code line.
# pure
def brace-count [line: Line]: nothing -> Count {
    let opens: Count = (($line | str replace -a -r '[^{]' '' | str length) | into int)
    let closes: Count = (($line | str replace -a -r '[^}]' '' | str length) | into int)
    ($opens - $closes)
}

# The start line (1-based) of func main in a comment/string-free file, 0 if none.
# pure
def main-start [lines: Lines]: nothing -> LineNumber {
    let hits: Indices = ($lines | enumerate | where {|row| ($row.item =~ '^\s*func\s+main\s*\(\s*\)') and ($row.item =~ '\{') } | get index)
    if ($hits | is-empty) { return 0 }
    (($hits | first) + 1)
}

# The line range of func main's body in a comment/string-free file.
# pure
def main-range [code: CodeText]: nothing -> MainRange {
    let lines: Lines = ($code | lines)
    let start: LineNumber = (main-start $lines)
    if $start == 0 { return {start: 0, end: 0} }
    let tail: Lines = ($lines | skip ($start - 1))
    let deltas: Counts = ($tail | each {|line| brace-count $line})
    let depths: Counts = ($deltas | reduce --fold [] {|d, acc| $acc | append (($acc | last | default 0) + $d)})
    let closes: Indices = ($depths | enumerate | where {|r| $r.item <= 0 } | get index)
    if ($closes | is-empty) { return {start: $start, end: ($lines | length)} }
    {start: $start, end: ($start + ($closes | first))}
}

# The seven law scans. Each takes the proper face (code or comment-free).
# pure
def ignored-errors [code: CodeText]: nothing -> Findings {
    $code
    | lines
    | where {|line| $line =~ '(?:^|[;{}])\s*(?:\w+(?:\s*,\s*\w+)*\s*,\s*)?_\s*:?=.*\(' }
    | each {|line| {rule: 'ignored-error', name: (snippet $line), kind: 'blank-assign'}}
}

# pure
def type-assertions [code: CodeText]: nothing -> Findings {
    $code
    | lines
    | where {|line| ($line =~ '\.\(') and (not ($line =~ '\.\(type\)')) }
    | where {|line| not ($line =~ '(?:^|\W)[A-Za-z][A-Za-z0-9_]*\s*,\s*[A-Za-z][A-Za-z0-9_]*\s*:?=.*\.\(') }
    | each {|line| {rule: 'type-assertion', name: (snippet $line), kind: 'bare-assertion'}}
}

# pure
def panic-exits [code: CodeText]: nothing -> Findings {
    let range: MainRange = (main-range $code)
    $code
    | lines
    | enumerate
    | where {|row| $row.item =~ '\b(?:panic|log\.Fatal(?:f|ln)?|os\.Exit)\s*\(' }
    | where {|row|
        let n: LineNumber = ($row.index + 1)
        not (($range.start > 0) and ($n >= $range.start) and ($n <= $range.end))
    }
    | each {|row| {rule: 'panic-exit', name: (snippet $row.item), kind: 'panic'}}
}

# pure
def init-funcs [code: CodeText]: nothing -> Findings {
    $code
    | lines
    | where {|line| $line =~ '^\s*func\s+init\s*\(\s*\)' }
    | each {|line| {rule: 'init-func', name: (snippet $line), kind: 'init'}}
}

# pure
def bare-forever [line: Line]: nothing -> RowBool {
    ($line =~ '^\s*for\s*\{\s*$') or ($line =~ '^\s*for\s*;\s*;\s*\{')
}

# pure
def sleep-loops [code: CodeText]: nothing -> Findings {
    let lines: Lines = ($code | lines)
    let sleeps: Findings = ($lines
        | where {|line| $line =~ '\btime\.Sleep\s*\(' }
        | each {|line| {rule: 'sleep-loop', name: (snippet $line), kind: 'sleep'}})
    let loops: Findings = ($lines
        | enumerate
        | where {|row| bare-forever $row.item }
        | where {|row|
            let tail: TailLines = ($lines | skip ($row.index + 1) | first 14)
            let body: Text = ($tail | str join "\n")
            not ($body =~ '(?s)\bselect\s*\{|<-|\.Done\(\)')
        }
        | each {|row| {rule: 'sleep-loop', name: (snippet $row.item), kind: 'busy-loop'}})
    [$sleeps $loops] | flatten
}

# pure
def bare-gos [code: CodeText]: nothing -> Findings {
    let lines: Lines = ($code | lines)
    let launches: Lines = ($lines
        | where {|line| $line =~ '\bgo\s+(?:func\b|[A-Za-z_][\w.]*\s*\()' })
    if ($launches | is-empty) { return [] }
    let joined: RowBool = (($code =~ '\.Wait\s*\(') or ($code =~ '\berrgroup\b') or ($code =~ '<-') or ($code =~ '\.Done\(\)'))
    if $joined { return [] }
    $launches | each {|line| {rule: 'bare-go', name: (snippet $line), kind: 'goroutine'}}
}

# State transitions for const/import/var blocks; a line's string is legal
# when it is owned by a declaration or an import path.
# pure
def block-next [state: BlockState, line: Line]: nothing -> BlockState {
    if ($line =~ '^\s*const\s*\(') { return {inConst: true, inImport: $state.inImport, inVar: $state.inVar} }
    if ($line =~ '^\s*import\s*\(') { return {inConst: $state.inConst, inImport: true, inVar: $state.inVar} }
    if ($line =~ '^\s*var\s*\(') { return {inConst: $state.inConst, inImport: $state.inImport, inVar: true} }
    if ($line =~ '^\s*\)\s*$') { return {inConst: false, inImport: false, inVar: false} }
    $state
}

# pure
def literal-home [line: Line, state: BlockState]: nothing -> RowBool {
    let ownConst: RowBool = ($line =~ '^\s*const\s+[A-Za-z_]\w*')
    let ownVar: RowBool = ($line =~ '^\s*var\s+[A-Za-z_]\w*')
    let ownImport: RowBool = ($line =~ '^\s*import\s+"')
    if ($line | str trim | is-empty) { return true }
    if $state.inConst { return true }
    if $state.inVar { return true }
    if $state.inImport { return true }
    ($ownConst or $ownVar or $ownImport)
}

# pure
def empty-only [line: Line]: nothing -> RowBool {
    let stripped: Text = ($line | str replace -a '""' '')
    not ($stripped =~ '"')
}

# pure
def loose-strings [content: ContentText]: nothing -> Findings {
    let face: CodeText = (comment-free $content)
    let lines: Lines = ($face | lines)
    let init: BlockState = {inConst: false, inImport: false, inVar: false}
    let rows: RowSteps = ($lines
        | reduce --fold [] {|line, acc|
            let state: BlockState = (if ($acc | is-empty) { $init } else { $acc | last | get state })
            let next: BlockState = (block-next $state $line)
            let hasLiteral: RowBool = (($line =~ '"') and (not (empty-only $line)))
            let allowed: RowBool = (literal-home $line $next)
            let flagged: RowBool = ($hasLiteral and (not $allowed))
            let row: RowStep = {n: (($acc | length) + 1), flagged: $flagged, state: $next}
            $acc | append $row
        })
    $rows
    | where {|r| $r.flagged }
    | each {|r| {rule: 'loose-string', name: (snippet ($lines | get ($r.n - 1))), kind: 'literal'}}
}

# The law's one predicate: one row per finding {rule, name, kind}; the file's
# pragma exemptions are applied here.
# pure
export def findings-of [content: ContentText]: nothing -> Findings {
    let exempt: RuleNames = (exempt-rules $content)
    let code: CodeText = (code-only $content)
    let all: Findings = ([
        (ignored-errors $code)
        (type-assertions $code)
        (panic-exits $code)
        (init-funcs $code)
        (sleep-loops $code)
        (bare-gos $code)
        (loose-strings $content)
    ] | flatten)
    $all | where {|f| not (rule-exempt $f.rule $exempt) }
}

# The denial ledger: same shape and same law as the other hooks' (the row is
# written right before the deny; a failed write never moves the verdict).
# effect: filesystem, date — appends the denial ledger
def log-denial [log: LogPath, sid: SessionId, hook: HookName, rule: RuleName, language: Language, target: TargetText]: nothing -> nothing {
    try {
        mkdir ($log | path dirname)
        let line: Line = ([(date now | format date '%FT%T%:z') $sid $hook $rule $language ($target | str replace -a "\t" ' ' | str replace -a "\n" ' ' | str replace -a "\r" ' ' | str substring 0..119)]
          | str join "\t")
        log-step $"go-law deny: ($rule) ($target)"
        $"($line)\n" | save --append $log
    } catch { }
}

# effect: stdin, filesystem, trace, stdout — the Go write gate
def main [--log: LogPath = $DENIALS]: HookInput -> nothing {
    # $in is the main's input; capture it before try, whose block does not
    # inherit the pipeline (a try { $in } reads the block's own empty input).
    let payloadText: HookInput = $in
    let raw: HookPayload = (try { $payloadText | from json } catch { null })
    let d: Description = ($raw | describe)
    if not ($d starts-with 'record') { exit 0 }
    let path: TargetText = ($raw | get -o tool_input.file_path | default '')
    if not ($path | str ends-with '.go') { exit 0 }
    let added: ContentText = ($raw
        | get -o tool_input.content
        | default ($raw | get -o tool_input.new_string | default ''))
    if ($added | is-empty) { exit 0 }
    let sid: SessionId = ($raw | get -o session_id | default '')

    let hits: Findings = (findings-of $added)
    # Test sources pin exact strings on purpose; every other law still applies.
    let isTest: TestFlag = ($path | str ends-with '_test.go')
    let relevant: Findings = (if $isTest {
        $hits | where rule != 'loose-string'
    } else {
        $hits
    })
    if ($relevant | is-not-empty) {
        let hit: Finding = ($relevant | first)
        log-denial $log $sid 'go-law' $hit.rule 'go' $path
        let msg: MessageText = (match $hit.rule {
            'ignored-error' => $"⛔ The ignored-error law \(Go 2/1/2027\): ($hit.name) drops a call's result into `_` — the error is invisible downstream. Check it and return fmt.Errorf with %w, or return it unchanged; must belongs in main/tests only. Map: ~/Projects/go-kb/notes/antipatterns-go.md, section 5."
            'type-assertion' => $"⛔ The type-assertion law \(Go 2/1/2027\): ($hit.name) asserts x.\(T\) without comma-ok — a wrong dynamic type panics with no context. Use comma-ok `v, ok := x.\(T\)` or a type switch with a default arm; errors.AsType for the error tree. Map: ~/Projects/go-kb/notes/type-system-go.md, section 3."
            'panic-exit' => $"⛔ The panic-exit law \(Go 2/1/2027\): ($hit.name) panics or exits outside func main — only main decides the process exit; libraries return errors. Return an error, wrap with %w, let main print and exit. Map: ~/Projects/go-kb/notes/canon-map.md, section io-effects-edge."
            'init-func' => $"⛔ The init law \(Go 2/1/2027\): ($hit.name) is an init\(\) function — hidden startup order and package-level side effects. Construct explicitly in main or a NewX\(config\) constructor. Map: ~/Projects/go-kb/notes/antipatterns-go.md, section 1."
            'sleep-loop' => $"⛔ The reactive law \(owner 2026-12-08\) in Go: ($hit.name) sleeps or busy-loops on a guessed duration. Bind to the event: select on ctx.Done\(\)/timer/channel; in tests use testing/synctest \(Test, Wait, Sleep\). Map: ~/Projects/go-kb/notes/concurrency-structured-go.md."
            'bare-go' => $"⛔ The structured-concurrency law: ($hit.name) launches a goroutine with no join or cancel evidence in the file — every goroutine has an owner. Use sync.WaitGroup.Go + wg.Wait\(\), errgroup, or channels with ctx.Done\(\). Map: ~/Projects/go-kb/notes/concurrency-structured-go.md."
            'loose-string' => $"⛔ The no-loose-string law \(owner 2026-12-11\): ($hit.name) is a string literal with no home. Declare it once — a const \(or const block\) entry, an errors.New sentinel var, or the type's own declaration — and refer to the name. Imports and empty strings are legal; tests are exempt. Map: ~/Projects/go-kb/notes/no-opaque-types-go.md."
            _ => ''
        })
        trace-event $sid 'go-law' 'deny' $path --tool ($raw | get -o tool_name | default '') --failed --text $msg
        print -e $msg
        exit 2
    }
    exit 0
}
