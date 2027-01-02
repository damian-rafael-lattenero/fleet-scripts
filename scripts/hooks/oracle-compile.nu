#!/opt/homebrew/bin/nu
# oracle-compile.nu — U9's ORACLE: the compiler speaks right after a write.
#
# PostToolUse (advisory only — a hook of this class CANNOT block, the fork's
# law): after a .kt, .hs or .nu file lands, the oracle runs the language's
# own truth — the project's gradle compile for Kotlin, ghc -fno-code for
# Haskell, the parser itself for Nushell (ide-check: EVERY diagnostic in one
# pass, locations included — 12–36 ms, measured 28/11) — and speaks the
# errors the writer would otherwise meet only at run or CI time. The live
# receipt it exists for: a compile failure caught seconds after the write
# that caused it.
#
# LAWS:
#  · ADVISORY: exit 0 always; the errors ride as additionalContext, never a
#    refusal. The oracle measures, it never blocks (the plan's own wording).
#  · TIME-CAPPED: gradle ≤ 45 s, ghc ≤ 20 s — a REAL deadline since 29/11:
#    job spawn + job recv --timeout + job kill (the rag-guard idiom). Before
#    that the cap was a label: `complete` blocked past any bound and the
#    cap only relabeled a slow failure afterward. The nu leg is a 12–36 ms
#    parse check — no cap, no cooldown.
#  · COUNTED: every run lands one row in ~/.zcode/hooks/state/oracles.tsv —
#    spoke | clean | timeout | error — the oracle ledger beside denials.tsv.
#  · COOLED BY KIND: kt and hs judge a file once per COOLDOWN (compilers are
#    expensive; an Edit-Write pair costs one compile, not two). The nu leg
#    judges EVERY write — a cooldown would skip the re-check after a
#    fix-edit, and the fix changed the content.
#  · CLASSIFY ONCE, DISPATCH BY TABLE: the extension picks the leg from a
#    record; the legs return verdict VALUES; main is the single voice.
#
# aliases: strict
# purity: strict
use std/assert
use /Users/lattenero/Scripts/lib/run-nu.nu *
use /Users/lattenero/Scripts/lib/log.nu log-step
# the deadline law's one home (absolute: hooks live-link out of
# ~/.zcode/hooks, a relative use resolves against the deployed path)
use /Users/lattenero/Scripts/nushell-fp/mods/async.nu run-capped

export type LedgerPath = string
export type CustomCap = duration
export type CooldownSeconds = int
export type ErrorLineLimit = int
export type SelfPath = path
export type FilePath = string
export type KindText = string
export type DetailText = string
export type StatusText = string
export type VoiceText = string
export type HookInput = string
export type SessionId = string
export type ToolName = string
export type LatencyMs = int
export type StartedAt = datetime
export type EpochSeconds = int
export type Description = string
export type OutputText = string
export type RestText = string
export type SourceText = string
export type DirPath = string
export type DirPaths = list<DirPath>
export type ExtensionText = string
export type Lines = list<string>
export type ErrorLine = string
export type ErrorLines = list<ErrorLine>
export type Part = string
export type Parts = list<Part>
export type TaskText = string
export type GhcPath = string
export type GoPath = string
export type OutDir = string
export type StampPath = string
export type Line = string
export type HookText = string
export type CooledFlag = bool
export type ProcessResult = record<exit_code: int, stdout: string, stderr: string>
export type CappedResult = oneof<ProcessResult, nothing>
export type LegVerdict = record<status: StatusText, detail: DetailText>
export type Leg = closure
export type LegTable = record<hs: Leg, kt: Leg, nu: Leg, go: Leg>
export type ExtensionTable = record<kt: ExtensionText, hs: ExtensionText, nu: ExtensionText, go: ExtensionText>
export type CooledTable = record<hs: CooledFlag, kt: CooledFlag, nu: CooledFlag, go: CooledFlag>
export type VoiceTable = record<hs: VoiceText, kt: VoiceText, nu: VoiceText, go: VoiceText>

# boundary: the harness's PostToolUse event is JSON on stdin; the record shape is checked before any field is read.
export type HookPayload = any

# boundary: ide-check's diagnostic rows are untrusted JSON Lines with optional fields; locate-diags drops non-Error rows.
export type DiagRows = list<any>

const LEDGER: LedgerPath = '/Users/lattenero/.zcode/hooks/state/oracles.tsv'
const GRADLE_CAP: CustomCap = 45sec
const GHC_CAP: CustomCap = 20sec
const GO_CAP: CustomCap = 45sec
const COOLDOWN_SEC: CooldownSeconds = 60
const ERROR_LINES: ErrorLineLimit = 6

# The trace boundary: the compiler's verdict changes what the model fixes
# next, so the prompt timeline carries the exact diagnostic text.
const SELF: SelfPath = (path self)
source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'lib' 'hook-trace.nu')

# The extension → leg map (a record IS the table; '' means off duty).
const EXTENSIONS: ExtensionTable = {kt: 'kt', hs: 'hs', nu: 'nu', go: 'go'}

# Which legs pay the cooldown: the compilers are expensive, the parser is
# not — a nu re-check after a fix-edit must always run. Go build+vet is a
# compiler leg too (cached, but still expensive on a cold module).
const COOLED: CooledTable = {hs: true, kt: true, nu: false, go: true}

# The single voice, per kind: main speaks once, the verb is the leg's.
const VOICE: VoiceTable = {
    hs: 'does not compile — fix before moving on'
    kt: 'does not compile — fix before moving on'
    nu: 'does not parse — fix before running'
    go: 'does not build or vet clean — fix before moving on'
}

# The language an extension hands the oracle.
# pure
export def file-kind [path: FilePath]: nothing -> KindText {
    let ext: ExtensionText = ($path | path parse | get extension | default '' | str lowercase)
    $EXTENSIONS | get -o $ext | default ''
}

# The gradle project root above a file (settings.gradle or .kts), else ''.
# effect: filesystem — walks up at most twelve levels
def gradle-root [path: FilePath]: nothing -> DirPath {
    let start: DirPath = ($path | path dirname)
    # 12 levels: a Kotlin file in this fleet sits up to nine directories deep
    # (modules/<m>/src/main/kotlin/<pkg>/…), and the cap must never be the
    # reason an oracle goes quiet.
    let dirs: DirPaths = (1..11 | reduce --fold [$start] {|_, acc|
        let d: DirPath = ($acc | last)
        let parent: DirPath = ($d | path dirname)
        if $parent == $d { $acc } else { $acc | append $parent }
    })
    let hit: DirPaths = ($dirs | where {|d| (($d | path join 'settings.gradle.kts') | path exists) or (($d | path join 'settings.gradle') | path exists) })
    if ($hit | is-empty) { return '' }
    ($hit | first)
}

# The module task prefix for a file under modules/<name>/src: ':modules:daemon'.
# Anything outside that layout is the root project's own compileKotlin.
# pure
export def module-of [path: FilePath, root: DirPath]: nothing -> TaskText {
    let rest: RestText = ($path | str substring (($root | str length) + 1)..)
    let parts: Parts = ($rest | split row '/' | where {|p| $p != '' })
    if (($parts | length) >= 2) and ($parts.0 == 'modules') { $':modules:($parts.1)' } else { '' }
}

# The Kotlin compiler's error lines from gradle output.
# pure
export def error-lines [out: OutputText]: nothing -> ErrorLines {
    $out | lines | where {|l| ($l | str trim | str starts-with 'e: ') } | first $ERROR_LINES
}

# The ghc error lines from stderr.
# pure
export def ghc-lines [out: OutputText]: nothing -> ErrorLines {
    $out | lines | where {|l| $l | str contains 'error:' } | first $ERROR_LINES
}

# One tsv row, clipped, NEWLINE-TERMINATED (save -a appends no newline —
# measured: unfused rows are the whole point of a tsv).
# effect: filesystem, date — the oracle ledger
def ledger-row [hook: HookText, file: FilePath, status: StatusText, detail: DetailText]: nothing -> nothing {
    mkdir ($LEDGER | path dirname)
    let clipped: DetailText = ($detail | str replace -a "\n" ' ' | str substring 0..160)
    let row: Line = ([$"(date now | format date '%Y-%m-%dT%H:%M:%S')", $hook, $"($file | path basename)", $status, $clipped]
        | str join "\t")
    $"($row)\n" | save -a $LEDGER
}

# The cooldown CHECK is read-only; the stamp is written by the caller AFTER
# a real judgment — a crashed leg must not consume the file's judgment.
# effect: filesystem, date — reads the per-file stamp
def cooled? [file: FilePath]: nothing -> CooledFlag {
    let stamp: StampPath = ('/Users/lattenero/.zcode/hooks/state/oracle-last-' + ($file | hash md5))
    let now: EpochSeconds = (date now | format date '%s' | into int)
    let last: EpochSeconds = (try { open --raw $stamp | into int } catch { 0 })
    ($now - $last) >= $COOLDOWN_SEC
}

# effect: filesystem, date — writes the per-file stamp
def stamp [file: FilePath]: nothing -> nothing {
    let stamp: StampPath = ('/Users/lattenero/.zcode/hooks/state/oracle-last-' + ($file | hash md5))
    try { date now | format date '%s' | save -f $stamp }
}

# The HASKELL leg: ghc -fno-code on the file, DEADLINE-capped (run-capped
# rides async.nu — the idiom's one home). A verdict VALUE.
# effect: shell — ghc -fno-code
def hs-leg [file: FilePath]: nothing -> LegVerdict {
    let ghc: GhcPath = (if ('/Users/lattenero/.ghcup/bin/ghc' | path exists) { '/Users/lattenero/.ghcup/bin/ghc' } else { 'ghc' })
    let outdir: OutDir = ('/tmp/ghc-oracle-' + ($file | hash md5))
    let run: CappedResult = (run-capped $GHC_CAP {||
        do { ^$ghc -fno-code -outputdir $outdir $file } | complete
    })
    if $run == null {
        return {status: 'timeout', detail: 'ghc hit the 20 s cap'}
    }
    if $run.exit_code == 0 { return {status: 'clean', detail: ''} }
    let errs: ErrorLines = (ghc-lines $run.stderr)
    {status: 'spoke', detail: ($errs | default [$'ghc failed: ($run.exit_code)'] | str join ' ')}
}

# The KOTLIN leg: the project's own compiler, module-aware, DEADLINE-capped.
# effect: filesystem, shell — the project's gradle compile
def kt-leg [file: FilePath]: nothing -> LegVerdict {
    let root: DirPath = (gradle-root $file)
    if ($root | is-empty) { return {status: 'error', detail: 'no gradle project above the file'} }
    let mod: TaskText = (module-of $file $root)
    let task: TaskText = (if ($mod | is-empty) { 'compileKotlin' } else { ($mod + ':compileKotlin') })
    let run: CappedResult = (run-capped $GRADLE_CAP {||
        do { cd $root; ^./gradlew -q --offline $task } | complete
    })
    if $run == null {
        return {status: 'timeout', detail: $"gradle hit the 45 s cap on ($task) — the hook moved on; the daemon may finish alone"}
    }
    if $run.exit_code == 0 { return {status: 'clean', detail: ''} }
    let errs: ErrorLines = (error-lines ($run.stdout + "\n" + $run.stderr))
    {status: 'spoke', detail: ($errs | default [$'gradle failed: ($run.exit_code) — ($task)'] | str join ' ')}
}

# The NU leg: the parser speaks right after a write — ide-check (lib/run-nu:
# every diagnostic in one pass, located), 12–36 ms, so it judges EVERY write.
# effect: shell, filesystem — the static parser
def nu-leg [file: FilePath]: nothing -> LegVerdict {
    let errs: ErrorLines = (ide-errors $file)
    if ($errs | is-empty) {
        {status: 'clean', detail: ''}
    } else {
        {status: 'spoke', detail: ($errs | str join "\n")}
    }
}

# The Go module root above a file (go.mod), else ''. Walks up at most twelve levels.
# effect: filesystem — walks up at most twelve levels
def go-root [path: FilePath]: nothing -> DirPath {
    let start: DirPath = ($path | path dirname)
    let dirs: DirPaths = (1..11 | reduce --fold [$start] {|_, acc|
        let d: DirPath = ($acc | last)
        let parent: DirPath = ($d | path dirname)
        if $parent == $d { $acc } else { $acc | append $parent }
    })
    let hit: DirPaths = ($dirs | where {|d| (($d | path join 'go.mod') | path exists) })
    if ($hit | is-empty) { return '' }
    ($hit | first)
}

# The Go compiler/vet error lines from combined output.
# pure
export def go-lines [out: OutputText]: nothing -> ErrorLines {
    $out | lines | where {|l| ($l =~ '\.go:\d+') or ($l | str starts-with 'go: ') } | first $ERROR_LINES
}

# The GO leg: go build then go vet at the module root, DEADLINE-capped.
# effect: filesystem, shell — go build + go vet
def go-leg [file: FilePath]: nothing -> LegVerdict {
    let root: DirPath = (go-root $file)
    if ($root | is-empty) { return {status: 'error', detail: 'no go.mod above the file'} }
    let go: GoPath = (if ('/Users/lattenero/sdk/go/bin/go' | path exists) { '/Users/lattenero/sdk/go/bin/go' } else { 'go' })
    log-step $"oracle go: build ($root)"
    let built: CappedResult = (run-capped $GO_CAP {||
        do { cd $root; ^$go build ./... } | complete
    })
    if $built == null {
        return {status: 'timeout', detail: 'go build hit the 45 s cap'}
    }
    if $built.exit_code != 0 {
        let berrs: ErrorLines = (go-lines ($built.stdout + "\n" + $built.stderr))
        return {status: 'spoke', detail: ($berrs | default [$'go build failed: ($built.exit_code)'] | str join ' ')}
    }
    log-step $"oracle go: vet ($root)"
    let vetted: CappedResult = (run-capped $GO_CAP {||
        do { cd $root; ^$go vet ./... } | complete
    })
    if $vetted == null {
        return {status: 'timeout', detail: 'go vet hit the 45 s cap'}
    }
    if $vetted.exit_code != 0 {
        let verrs: ErrorLines = (go-lines ($vetted.stdout + "\n" + $vetted.stderr))
        return {status: 'spoke', detail: ($verrs | default [$'go vet failed: ($vetted.exit_code)'] | str join ' ')}
    }
    {status: 'clean', detail: ''}
}

# effect: stdin, shell, filesystem, trace, stdout — the PostToolUse hook contract
def main []: HookInput -> nothing {
    let raw: HookPayload = (try { $in | from json } catch { null })
    let d: Description = ($raw | describe)
    if not ($d starts-with 'record') { exit 0 }
    let file: FilePath = ($raw | get -o tool_input.file_path | default '')
    let kind: KindText = (if ($file | is-empty) { '' } else { file-kind $file })
    if ($kind | is-empty) { exit 0 }
    let sid: SessionId = ($raw | get -o session_id | default '')
    let tool: ToolName = ($raw | get -o tool_name | default '')
    let cooled: CooledFlag = ($COOLED | get $kind)
    if $cooled and (not (cooled? $file)) {
        trace-event $sid 'oracle-compile' 'skip' ($file | path basename) --tool $tool --latency 0 --text $"cooldown ($COOLDOWN_SEC)s: this file was judged recently"
        exit 0
    }

    let legs: LegTable = {hs: {|f| hs-leg $f }, kt: {|f| kt-leg $f }, nu: {|f| nu-leg $f }, go: {|f| go-leg $f }}
    let started: StartedAt = (date now)
    let verdict: LegVerdict = (do ($legs | get $kind) $file)
    let latencyMs: LatencyMs = ((((date now) - $started) / 1ms) | math floor)
    if $cooled { stamp $file }
    ledger-row $"oracle-($kind)" $file $verdict.status $verdict.detail
    let detail: DetailText = (if ($verdict.detail | is-empty) { 'no diagnostics' } else { $verdict.detail })
    trace-event $sid 'oracle-compile' $verdict.status ($file | path basename) --tool $tool --chars ($detail | str length) --latency $latencyMs --failed=(not ($verdict.status == 'clean')) --text $detail
    if $verdict.status == 'spoke' {
        {
            hookSpecificOutput: {
                hookEventName: 'PostToolUse'
                additionalContext: $"[oracle-($kind)] ($file | path basename) ($VOICE | get $kind):
($verdict.detail)"
            }
        } | to json -r | print
    }
    exit 0
}

# The hook's own laws, runnable: source this file, then call `selftest`
# (main has no --selftest flag — the payload rides $in).
# effect: stdout — the oracle's own proof
def selftest []: nothing -> nothing {
    assert equal (file-kind 'a/B.kt') 'kt'
    assert equal (file-kind 'a/B.hs') 'hs'
    assert equal (file-kind 'a/B.kts') ''
    assert equal (file-kind 'a/B.ts') ''
    assert equal (file-kind 'a/B.nu') 'nu'
    assert equal (file-kind 'a/B.go') 'go'
    assert equal (gradle-root '/tmp/nowhere/x.kt') ''
    assert equal (go-root '/tmp/nowhere/x.go') ''
    assert equal (module-of '/r/modules/daemon/src/main/kotlin/A.kt' '/r') ':modules:daemon'
    assert equal (module-of '/r/app/src/A.kt' '/r') ''
    let errs: ErrorLines = (error-lines "e: a.kt:1:1 x
w: warn
e: b.kt:2:2 y
plain")
    assert equal ($errs | length) 2
    assert equal ($errs.0) 'e: a.kt:1:1 x'
    let gerrs: ErrorLines = (ghc-lines "a.hs:3:1 error: [GHC-87087] x
a.hs:1:1 warning: [GHC-0000] w")
    assert equal ($gerrs | length) 1
    let goerrs: ErrorLines = (go-lines "./x.go:3:4 undefined: y
go: updates to go.mod needed
plain line")
    assert equal ($goerrs | length) 2
    assert equal ($goerrs.0) './x.go:3:4 undefined: y'
    # the nu leg's located errors: sorted by position, duplicates collapsed,
    # non-Error rows dropped — pinned without spawning nu
    let src: SourceText = ("print (1 + )\nopen --zzz\nprint (1 + )")
    let diags: DiagRows = [
        {type: 'diagnostic', severity: 'Error', message: "The `open` command doesn't have flag `zzz`.", span: {start: 20, end: 21}}
        {type: 'diagnostic', severity: 'Warning', message: 'a warn is dropped', span: {start: 5, end: 6}}
        {severity: 'Error', message: 'shape mismatch', span: {start: 40, end: 41}}
        {type: 'diagnostic', severity: 'Error', message: 'Incomplete math expression.', span: {start: 9, end: 10}}
        {type: 'diagnostic', severity: 'Error', message: 'Incomplete math expression.', span: {start: 33, end: 34}}
        {type: 'diagnostic', severity: 'Error', message: 'Incomplete math expression.', span: {start: 33, end: 34}}
    ]
    assert equal (locate-diags $diags $src) [
        'line 1, col 11: Incomplete math expression.'
        "line 2, col 9: The `open` command doesn't have flag `zzz`."
        'line 3, col 11: Incomplete math expression.'
    ]
    print 'oracle-compile selftest: every law holds'
}
