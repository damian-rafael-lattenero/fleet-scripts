#!/opt/homebrew/bin/nu
# PreToolUse(Write|Edit) on .kt/.kts — Kotlin's gate. Three laws:
#
# 1. THE CLOSED-VOCABULARY LAW (plan U11, rung 1): a taxonomy of wire values
#    is a SUM TYPE — an enum with a `wire` property and a TOTAL parse (byWire
#    map + degraded constructor, the fleet's compiled example: CorrectionKind).
#    A Set/List/array of string literals under a KINDS/VOCAB/STATES/TYPES
#    constant re-declares the taxonomy by hand — DENIED from day 1.
# 2. THE FORCE-UNWRAP LAW (plan U12, rung 2, the totality law): `!!` throws a
#    bare NPE with no context. Replace: `?: return` at the edge,
#    requireNotNull with a message, assertNotNull in tests.
# 3. THE SILENT-SKIP LAW (plan U12, rung 2): an expression-bodied @Test
#    without an explicit `: Unit` infers the tail's type — a nullable tail
#    makes the method not-void and JUnit silently SKIPS the test (measured in
#    U8: a guard law that never ran). Declare `: Unit` or `runBlocking<Unit>`.
# 4. THE IMMUTABILITY LAW (plan U13, rung 3): a `var` declaration added to a
#    MAIN source is denied — bind `val` and produce a new value (a fold for
#    accumulators, a persistent copy for updates, a holder for late wiring).
#    TEST sources are exempt (fixtures and lateinit measured there). The same
#    law covers MUTABLE CONTAINERS (mutableMapOf/Set/List, MutableStateFlow):
#    state is a value, replaced whole; a Channel is the one mutable primitive,
#    and it lives at the concurrency edge, never in domain data.
# 5. THE CE LAW (plan U15, rung 5): CancellationException is a channel, never
#    a value. DENIED in main sources: runCatching (or a bare
#    `catch (e: Exception|Throwable)`) whose added fragment carries no
#    CancellationException arm — over suspend code that launders cancellation
#    into a value; the ladder is the CE arm FIRST, then the narrow arm, then
#    the edge conversion (kap catching/settled). The measured census: the
#    17/11 audit's 7 laundering sites are all fixed; the rule keeps them from
#    coming back. Pure parse conversions (runCatching { json.parse... }) are
#    the honest shape and stay legal.
# 6. THE HABIT LAW (owner 2026-12-08): Thread.sleep and `while` are FORBIDDEN
#    in Kotlin sources — main and test alike. A wait binds to an event (Flow
#    collect, Deferred.await under withTimeout, kap recover/Schedule); a
#    repetition composes over a value (fold, map, any). No sleep, no predicate
#    loop, no exception.
# 7. THE CAST LAW (owner 2026-12-10): `as` / `as?` is DENIED — main and test
#    alike. A cast is a runtime assertion the compiler cannot check (`as`
#    throws a context-free ClassCastException; `as?` hides the failed
#    invariant as null), and upcasts need no syntax in Kotlin. Get the type
#    safely: an `is` check with a smart cast, a typed parse at the boundary,
#    or a sum type. Static twin: the NoDowncast detekt rule.
# 8. THE NO-LOOSE-STRING LAW (owner 2026-12-11): no string literal may appear
#    loose in code. Every string is a NAMED value with ONE HOME PER CONCEPT: a
#    typed, documented vocabulary (an enum entry with its meaning, a value or
#    sealed type for a role, a property for a single case) that every user
#    shares — so the type states why the value exists, a wrong pick is a
#    compile error, and changing the text is one edit. Scattered copies are
#    defects: a local `val v = "…"` next to its use is NOT a home (owner, same
#    day), a generic `private const val SEPARATOR/PLUS/UNKNOWN` outside a
#    vocabulary file is DENIED, and the audit reports one literal declared in
#    more than one file. The legal homes are a DECLARATION line — a property
#    (`const val` / `private val` / `public val`), an enum entry `Name("…")`,
#    an expression-bodied String function (the phrase's own home), or an
#    annotation argument. A literal at a call site, a branch arm, a `put(...)`
#    key, a `return`, an `error(...)` or a concatenation is DENIED. The EMPTY
#    string is absence, not a value, and stays legal; raw triple-quoted strings
#    are code artifacts whose declaration is their name. Test sources and the
#    black-box e2e harness are exempt (they pin exact strings on purpose);
#    `js(...)` foreign code is stripped before the scan. Audit a whole tree
#    with `--audit DIR`.
#
# Scope honesty: the gate judges what the edit ADDS (Write: whole content;
# Edit: new_string). Legacy mapOf translation tables are parse tables, not
# vocabularies: allowed. Strings and comments are stripped before the
# totality scan — a "Hello!!" in prose is never denied. Fail-open: any crash
# exits nonzero-but-not-2 and never blocks.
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
export type HookInput = string
export type Description = string
export type MessageText = string
export type ContentText = string
export type CodeText = string
export type NameText = string
export type KindText = string
export type NameRuns = list<NameText>
export type RuleNames = list<RuleName>
export type RowBool = bool
export type HomeHits = list<bool>
export type AuditRoot = string
export type AuditRows = list<string>
export type KotlinFiles = list<string>
export type LiteralText = string
export type FileName = string
export type DeclaredLiteral = record<file: FileName, name: NameText, literal: LiteralText>
export type DeclaredLiterals = list<DeclaredLiteral>
export type LiteralGroup = record<name: NameText, rows: DeclaredLiterals>
export type LiteralGroups = list<LiteralGroup>
export type LiteralCount = int
export type CeFlag = bool
export type TestFlag = bool
export type Finding = record<rule: RuleName, name: NameText, kind: KindText>
export type Findings = table<rule: RuleName, name: NameText, kind: KindText>

# boundary: the harness's PreToolUse event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

const DENIALS: DenialsPath = '/Users/lattenero/.zcode/hooks/state/denials.tsv'

# The trace boundary: a Kotlin-law deny is a decision; the prompt timeline
# carries the rule and the exact teaching text.
use /Users/lattenero/Scripts/lib/hook-trace.nu trace-event

# The vocabulary name runs that mark a taxonomy constant (measured census:
# CORRECTION_KINDS, BREAKER_STATES — and zero false positives fleet-wide).
const NAME_RUNS: NameRuns = ['KINDS' 'VOCAB' 'STATES' 'TYPES']

# The laws a TEST source still obeys: the immutability and CE laws are
# exempt there (fixtures, lateinit and test-time catching live there).
const TEST_SCOPE_RULES: RuleNames = ['closed-vocabulary' 'force-unwrap' 'silent-skip-test' 'while-loop' 'blind-sleep' 'downcast']

# The code face of an edit: triple-quoted strings, strings, block comments
# and line comments removed, so prose bangs never trip the totality scan.
# pure
def code-only [content: ContentText]: nothing -> CodeText {
    $content
    | str replace -a -r '(?s)""".*?"""' ''
    | str replace -a -r '"(?:[^"\\]|\\.)*"' ''
    | str replace -a -r '(?s)/\*.*?\*/' ''
    | str replace -a -r '(?m)^\s*\*[^\n]*' ''
    | str replace -a -r '(?m)//[^\n]*' ''
}

# The loose-string face: comments removed, single-line literals KEPT; raw
# triple-quoted strings are code artifacts (regexes, JS, SQL) whose declaration
# IS the name, so they are removed from this scan.
# pure
def comment-free [content: ContentText]: nothing -> CodeText {
    $content
    | str replace -a -r '(?s)/\*.*?\*/' ''
    | str replace -a -r '(?m)^\s*\*[^\n]*' ''
    | str replace -a -r '(?m)//[^\n]*' ''
    | str replace -a -r '(?s)""".*?"""' ''
}

# Foreign JavaScript inside js(...) is code, not an app string: removed before
# the literal scan, both the quoted and the raw forms.
# pure
def js-free [content: CodeText]: nothing -> CodeText {
    $content
    | str replace -a -r '(?s)js\(\s*""".*?"""\s*,?\s*\)' ''
    | str replace -a -r '(?s)js\(\s*"(?:[^"\\]|\\.)*"\s*,?\s*\)' ''
}

# A literal's line is a legal home only when it NAMES the value at DECLARATION
# level: a property (`const val` / `private val` / `public val` — a visibility
# or override modifier is required), an enum entry Name("…"), an
# expression-bodied String function (a phrase's own home), or an annotation
# argument. A LOCAL `val v = "…"` hoisted next to its use is NOT a home: the
# string belongs in a named constant, an object, an enum or configuration.
# pure
def declared-line [line: Line]: nothing -> RowBool {
    let homes: HomeHits = [
        ($line =~ '^\s*(?:@\w+\s+)*(?:(?:public|private|internal|protected|override|const|lateinit|inline|actual|expect|suspend)\s+)+val\s+[A-Za-z_]\w*(?:\s*:\s*[^=]+)?\s*=\s*"'),
        ($line =~ '^\s*[A-Z][A-Za-z0-9_]*\("[^"]*"\),?\s*$'),
        ($line =~ '^\s*[A-Z][A-Za-z0-9_]*\([A-Za-z][\w.]*\("[^"]*"\)\),?\s*$'),
        ($line =~ '\bfun\s+(?:[\w.]+\.)?[A-Za-z_]\w*\s*\([^)]*\)\s*(?::\s*[A-Za-z<>?]+)?\s*=\s*"'),
        ($line =~ '^\s*@(?:\w+|file:\w+)\("')
    ]
    $homes | any {|hit| $hit }
}

# The empty string is absence, not a value: a line whose only literals are ""
# asks for nothing to be named.
# pure
def names-only-empty [line: Line]: nothing -> RowBool {
    let stripped: CodeText = ($line | str replace -a -r '""' '')
    not ($stripped =~ '"')
}

# The loose-string findings: every line carrying a non-empty string literal
# whose line does not declare it; the name carries the line, taught back.
# pure
def loose-strings [content: ContentText]: nothing -> Findings {
    let face: CodeText = (js-free (comment-free $content))
    $face
    | lines
    | where {|line| ($line =~ '"') and (not (declared-line $line)) and (not (names-only-empty $line))}
    # The taught-back snippet carries single quotes: a double quote in the name
    # would break the interpolated denial message.
    | each {|line| {rule: 'loose-string', name: ($line | str replace -a '"' "'" | str trim | str substring 0..99), kind: 'literal'}}
}

# The one-home law's fragment check: a generic marker name re-declared as a
# private const outside a vocabulary file (RowMark/Vocabulary/Text/Labels) is
# the defect — the marker belongs to ONE documented vocabulary every user
# shares, never to a file that happens to need it.
# pure
def marker-consts [content: ContentText]: nothing -> Findings {
    let face: CodeText = (comment-free $content)
    $face
    | lines
    | where {|line| $line =~ '^\s*private const val (SEPARATOR|ARROW|PLUS|MINUS|UNKNOWN|MESSAGE|TEXT)\s*=\s*"' }
    | each {|line| {rule: 'generic-const', name: ($line | str replace -a '"' "'" | str trim | str substring 0..99), kind: 'marker'}}
}

# The law's one predicate. Returns one row per finding:
# {rule, name, kind} — rule is the dispatch key, name the offender.
# pure
export def findings-of [content: ContentText]: nothing -> Findings {
    let vocab: Findings = ($content
        | parse -r '(?s)(?:const\s+)?val\s+(?<name>[A-Z][A-Za-z0-9_]*)\s*(?::[^=\n]+)?=\s*(?<init>setOf|listOf|arrayOf)\s*\((?<args>[^)]*)\)'
        | where {|row|
            let named: RowBool = ($NAME_RUNS | any {|run| ($row.name | str contains $run)})
            let literals: LiteralCount = ($row.args | parse -r '"[^"]*"' | length)
            $named and ($literals >= 2)
        }
        | each {|row| {rule: 'closed-vocabulary', name: $row.name, kind: $row.init}})
    let code: CodeText = (code-only $content)
    let bangs: Findings = ($code
        | parse -r '(?<prev>\S)\s*!!'
        | each {|row| {rule: 'force-unwrap', name: '!!', kind: ($row.prev | str trim)}})
    let skips: Findings = ($code
        | parse -r '@Test\s+(?:override\s+)?fun\s+(?<name>\w+)\s*\([^)]*\)\s*=\s*(?<fam>runBlocking|runTest|runBlockingTest)\s*(?<gen><[^>]+>)?'
        | where {|row| ($row.gen | is-empty)}
        | each {|row| {rule: 'silent-skip-test', name: $row.name, kind: $row.fam}})
    let vars: Findings = ($code
        | parse -r '\bvar\s+(?<name>[A-Za-z_]\w*)'
        | each {|row| {rule: 'var-in-main', name: $row.name, kind: 'var'}})
    # The pure-values law (owner 2026-12-10): a mutable container is state that
    # changes under its readers. State is a VALUE — bind val, derive a new
    # Set/List/Map with + or copy(), fold an accumulator; a Channel is the one
    # mutable primitive, and it lives at the concurrency edge, never in domain
    # data.
    let mutables: Findings = ($code
        | parse -r '\b(?<name>mutableMapOf|mutableSetOf|mutableListOf|MutableStateFlow|MutableSharedFlow|MutableList|MutableMap|MutableSet)\b'
        | each {|row| {rule: 'mutable-container', name: $row.name, kind: 'mutable'}})
    # The habit law: the code-only face, so prose and strings never trip it.
    let loops: Findings = ($code
        | parse -r '(?m)(?:^|[;{])\s*(?<name>while)\s*\('
        | each {|row| {rule: 'while-loop', name: 'while', kind: 'loop'}})
    let sleeps: Findings = ($code
        | parse -r '(?<name>Thread\.sleep)\s*\('
        | each {|row| {rule: 'blind-sleep', name: $row.name, kind: 'sleep'}})
    # The cast law: every `as`/`as?` operator. Import lines carry their own
    # `as` (an alias, not a cast) and are removed before the scan; so is a
    # backticked name (a raw identifier — a test name may say "as").
    let importFree: CodeText = ($code
        | str replace -a -r '`[^`]*`' ''
        | lines
        | where {|line| not (($line | str trim) | str starts-with 'import ')}
        | str join "\n")
    let casts: Findings = ($importFree
        | parse -r '\b(?<name>as\??)\s'
        | each {|row| {rule: 'downcast', name: $row.name, kind: 'cast'}})
    # The CE law: runCatching over a suspend-family call, or a wide catch arm
    # with no CancellationException arm anywhere in the fragment. The suspend
    # list is name-based and evidenced (the 17/11 audit's laundering shapes).
    let ceArmed: CeFlag = ($code =~ 'catch \(\w+: CancellationException\)')
    let laundering: Findings = (if $ceArmed {
        []
    } else {
        let wrapping: Findings = ($code
            | parse -r '(?s)runCatching\s*\{(?<body>[^}]{0,300})\}'
            | where {|row| ($row.body =~ '\b(withContext|withLock|delay\(|await|\.call\(|client\.query|\.send\(|\.steer\()')}
            | each {|row| {rule: 'ce-laundering', name: 'runCatching', kind: 'suspend-body'}})
        let wide: Findings = ($code
            | parse -r 'catch \(\w+: (?:Exception|Throwable)\)'
            | each {|row| {rule: 'ce-laundering', name: 'catch Exception', kind: 'wide arm'}})
        [$wrapping $wide] | flatten
    })
    # The no-loose-string law: literals whose line names no value, and generic
    # marker consts that fragment a vocabulary.
    let loose: Findings = (loose-strings $content)
    let markers: Findings = (marker-consts $content)
    [$vocab $bangs $skips $vars $mutables $loops $sleeps $casts $laundering $loose $markers] | flatten
}

# The denial ledger: same shape and same law as the nushell hooks' (the row is
# written right before the deny; a failed write never moves the verdict).
# effect: filesystem, date — appends the denial ledger
def log-denial [log: LogPath, sid: SessionId, hook: HookName, rule: RuleName, language: Language, target: TargetText]: nothing -> nothing {
    try {
        mkdir ($log | path dirname)
        let line: Line = ([(date now | format date '%FT%T%:z') $sid $hook $rule $language ($target | str replace -a "\t" ' ' | str replace -a "\n" ' ' | str replace -a "\r" ' ' | str substring 0..119)]
          | str join "\t")
        $"($line)\n" | save --append $log
    } catch { }
}

# Whole-tree loose-string audit: main Kotlin files under a root, test dirs,
# the black-box e2e harness and build output excluded. Prints one line per
# finding and raises on any.
# effect: filesystem, stdout
def audit-tree [root: AuditRoot]: nothing -> nothing {
    let files: KotlinFiles = (glob ($root + '/**/*.kt'))
    let scoped: KotlinFiles = ($files | where {|file| not ($file =~ '/(?:commonTest|jsTest|jvmTest|androidTest|test|diff-ask-e2e|build)/')})
    let rows: AuditRows = ($scoped | each {|file|
        let hits: Findings = (loose-strings (open --raw $file))
        let markers: Findings = (if ($file =~ '(?:Vocabulary|Mark|Labels|Text|Sentences)\.kt$') {
            []
        } else {
            marker-consts (open --raw $file)
        })
        [$hits $markers] | flatten | each {|hit| $"($file): ($hit.name)"}
    } | flatten)
    let declared: DeclaredLiterals = ($scoped | each {|file|
        (comment-free (open --raw $file))
        | lines
        | where {|line| $line =~ '^\s*(?:private|public|internal) const val \w+\s*=\s*"' }
        | each {|line|
            let name: NameText = ($line | parse -r 'const val (?<name>\w+)' | reduce --fold '' {|row, acc| $row.name})
            let literal: LiteralText = ($line | parse -r '=\s*"(?<lit>[^"]*)"' | reduce --fold '' {|row, acc| $row.lit})
            {file: ($file | path basename), name: $name, literal: $literal}
        }
    } | flatten)
    # The one-home signal is a NAME declared in several files: the same role
    # re-declared per file instead of shared. Different names that happen to
    # share a glyph are different concepts.
    let duplicates: LiteralGroups = ($declared
        | group-by name
        | transpose name rows
        | where {|group| (($group.rows | get file | uniq | length) > 1)})
    let dupRows: AuditRows = ($duplicates | each {|group|
        $"duplicate constant ($group.name) declared in ($group.rows | get file | uniq | str join ', ')"
    })
    let all: AuditRows = ([$rows $dupRows] | flatten)
    if ($all | is-empty) {
        print $"no-loose-string audit: clean \(($scoped | length) main Kotlin files\)"
    } else {
        $all | each {|row| print -e $row }
        error make { msg: $"no-loose-string audit: ($all | length) finding\(s\) across ($scoped | length) files" }
    }
}

# effect: stdin, filesystem, trace, stdout — the Kotlin write gate
def main [--log: LogPath = $DENIALS, --audit: AuditRoot = '']: HookInput -> nothing {
    if not ($audit | is-empty) { audit-tree $audit; exit 0 }
    # $in is the main's input; capture it before try, whose block does not
    # inherit the pipeline (a try { $in } reads the block's own empty input).
    let payloadText: HookInput = $in
    let raw: HookPayload = (try { $payloadText | from json } catch { null })
    let d: Description = ($raw | describe)
    if not ($d starts-with 'record') { exit 0 }
    let path: TargetText = ($raw | get -o tool_input.file_path | default '')
    if not (($path | str ends-with '.kt') or ($path | str ends-with '.kts')) { exit 0 }
    let added: ContentText = ($raw
        | get -o tool_input.content
        | default ($raw | get -o tool_input.new_string | default ''))
    if ($added | is-empty) { exit 0 }
    let sid: SessionId = ($raw | get -o session_id | default '')

    let hits: Findings = (findings-of $added)
    # The immutability + CE laws' jurisdiction: test sources are exempt —
    # fixtures, lateinit and test-time catching live there. KMP lays its tests
    # in commonTest/jsTest/jvmTest beside the main sources; the black-box e2e
    # harness pins exact strings by nature and is exempt like a test.
    let isTest: TestFlag = (($path =~ '/(?:commonTest|jsTest|jvmTest|androidTest|test)/') or ($path | str contains '/diff-ask-e2e/'))
    let relevant: Findings = (if $isTest {
        $hits | where rule in $TEST_SCOPE_RULES
    } else {
        $hits
    })
    # A vocabulary file is the one legal home for its generic marker names.
    let isVocabulary: RowBool = ($path =~ '(?:Vocabulary|Mark|Labels|Text|Sentences)\.kt$')
    let scoped: Findings = (if $isVocabulary {
        $relevant | where rule != 'generic-const'
    } else {
        $relevant
    })
    if ($scoped | is-not-empty) {
        let hit: Finding = ($scoped | first)
        log-denial $log $sid 'kotlin-law' $hit.rule 'kotlin' $path
        let msg: MessageText = (match $hit.rule {
            'closed-vocabulary' => $"⛔ The closed-vocabulary law, plan U11: ($hit.name) re-declares a taxonomy as a collection of string literals via ($hit.kind). Declare the SUM TYPE instead: an enum with a `wire` property and a TOTAL parse — byWire map + degraded constructor, never enumValueOf, which throws on an unknown wire. The fleet's compiled example: dev.lattenero.brain.bus.CorrectionKind. Map: ~/Projects/kotlin-kb/notes/canon-map.md, section sum-product-types."
            'force-unwrap' => $"⛔ The totality law, plan U12: `!!` throws a bare NPE with no context — the failure says nothing about which row was null. Replace it: `?: return` at the edge, `requireNotNull x { message }` when the invariant is real, or `assertNotNull x` before the use in a test, so the failure NAMES its row. Map: ~/Projects/kotlin-kb/notes/canon-map.md, section total-functions."
            'silent-skip-test' => $"⛔ The totality law, plan U12: ($hit.name) is an expression-bodied @Test without an explicit `: Unit` — the inferred tail type can be nullable, and a not-void JUnit method is SILENTLY SKIPPED, measured in U8: a guard law that never ran. Declare `fun ($hit.name): Unit = runBlocking { ... }` and end the block with an explicit Unit statement, or pin the type with `($hit.kind)<Unit> { ... }`."
            'var-in-main' => $"⛔ The immutability law, plan U13: ($hit.name) is a var declared in a MAIN source — mutable state is the bug budget. Bind `val` and produce a NEW value instead: a fold or reduce for accumulators, a persistent copy for updates, a holder class for late wiring. The fleet's own shape: state records snapshot without deep copies, so a new value costs nothing. Map: ~/Projects/kotlin-kb/notes/canon-map.md, section immutable-data."
            'mutable-container' => $"⛔ Owner law 2026-12-10: ($hit.name) is a mutable container — state that changes under its readers. Bind `val` and produce a NEW value instead: `set + element`, `map - key`, `list + item`, or `data.copy`; a fold for accumulators. The one mutable primitive allowed is a Channel at the concurrency edge, never domain data."
            'while-loop' => $"⛔ Owner law since 2026-12-08: a while loop is FORBIDDEN in Kotlin — a predicate loop is a busy wait. Compose over the collection with fold, map or any, or subscribe to the event: Flow collect, Deferred.await under withTimeout, kap recover and Schedule. A wait always carries its deadline."
            'blind-sleep' => $"⛔ Owner law since 2026-12-08: Thread.sleep is FORBIDDEN in Kotlin — the event is the only clock. Wait on the event: collect the Flow, await the Deferred under withTimeout, or use kap recover and Schedule; in a test use virtual time with runTest, never a real sleep."
            'ce-laundering' => $"⛔ The CE law, plan U15: ($hit.name) over suspend code launders CancellationException into a value — the rescue leg then runs after the caller cancelled, and structured scopes hang or lose work. The ladder: the CancellationException arm rethrown FIRST, then the narrow arm, then the edge conversion, kap catching or settled. Pure parse conversions stay legal — runCatching over json.parse is honest. Companion: ~/Projects/fp-kb/notes/kotlin-error-taxonomy.md. Map: ~/Projects/kotlin-kb/notes/canon-map.md, section errors-as-values-in-coroutines."
            'downcast' => '⛔ Owner law 2026-12-10: a cast is FORBIDDEN — never downcast. `as` throws a context-free ClassCastException and `as?` hides the failed invariant as null; upcasts need no syntax in Kotlin. Get the type safely: dispatch through the ADT (a sum type with an exhaustive when), a typed parse at the boundary, or a typed accessor for a foreign hierarchy (PsiTreeUtil.getParentOfType, the library''s own asT) — never a hand-written cast; an `is` narrowing is the last resort and needs a justification comment. Static twin: the NoDowncast detekt rule (kap-detekt-rules).'
            'loose-string' => $"⛔ Owner law 2026-12-11: a string literal is loose — ($hit.name) names no value. Every string in the app is a NAMED value: an enum entry for a closed set, a value or sealed type for a structure or choice, a typed const or val alias for one case. Declare it once and refer to it; a literal at a call site, a branch, a key, a return, an error call or a concatenation is the defect. See ~/Projects/kotlin-kb/notes/canon-map.md, section newtype, and the app's vocabulary homes."
            'generic-const' => $"⛔ Owner law 2026-12-11, one home per concept: ($hit.name) fragments a vocabulary — a generic marker name declared privately in a file that merely needs it. The marker belongs to ONE typed, documented vocabulary every user shares — an enum entry with its meaning, a value type, or a named object in a Vocabulary/Mark/Text file — so the type states its role, a wrong pick is a compile error, and one edit changes every use. Move it there and refer to the entry."
            _ => ''
        })
        trace-event $sid 'kotlin-law' 'deny' $path --tool ($raw | get -o tool_name | default '') --failed --text $msg
        print -e $msg
        exit 2
    }
    exit 0
}
