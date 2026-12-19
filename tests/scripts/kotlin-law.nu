#!/usr/bin/env nu
# kotlin-law test — the three laws: 8 rung-1 cases (closed vocabulary), 8
# rung-2 cases (force-unwrap + silent-skip), the end-to-end stdin deny with
# its ledger row, and the census: closed-vocabulary must stay exactly the
# three known sites fleet-wide; the totality counts are printed as the live
# debt numbers (tripwire by rerun, not by assertion).
# kind: unit
# kind: e2e

use std/assert
use /Users/lattenero/Scripts/lib/log.nu log-step
use /Users/lattenero/Scripts/scripts/hooks/kotlin-law.nu

type FindingRow = record<rule: string, name: string>
type FindingRows = list<FindingRow>
type CensusRow = record<file: string, hits: FindingRows>
type CensusRows = list<CensusRow>
type VocabRow = record<file: string, rules: list<string>>
type VocabRows = list<VocabRow>
type ToolInput = record<file_path: string, content: string>
type Payload = record<session_id: string, tool_input: ToolInput>
type ShellRun = record<exit_code: int, stdout: string, stderr: string>
type LogPath = string
type LogLines = list<string>
type FilePaths = list<string>
type Debt = record<bang: int, skips: int, vars: int, ce: int>
type Rule = string

# One rule's findings, so an overlapping rule (a literal list is also a loose
# string) never breaks a case about another law.
def by-rule [rows: FindingRows, rule: Rule]: nothing -> FindingRows {
    $rows | where rule == $rule
}

# The end-to-end leg fires the real hook; keep its trace out of the live log.
$env.ZCODE_TRACE = '0'

def main []: nothing -> nothing {
    # ── rung 1: the closed vocabulary ──
    let deny1: FindingRows = (kotlin-law findings-of 'private val CORRECTION_KINDS = setOf("steer", "stop", "cancel", "explicit")')
    assert equal (by-rule $deny1 'closed-vocabulary' | length) 1 "the real BusProducer offender denies"
    assert equal ($deny1 | get 0.rule) 'closed-vocabulary' "the finding names its rule"
    assert equal ($deny1 | get 0.name) 'CORRECTION_KINDS' "the finding names the constant"

    let deny2: FindingRows = (kotlin-law findings-of 'private val BREAKER_STATES = listOf("Closed", "Open", "HalfOpen")')
    assert equal (by-rule $deny2 'closed-vocabulary' | length) 1 "the real MetricsInventory offender denies"

    let deny3: FindingRows = (kotlin-law findings-of 'const val MIME_VOCAB: Set<String> = setOf("a", "b")')
    assert equal (by-rule $deny3 'closed-vocabulary' | length) 1 "const val with a type annotation denies"

    let allow1: FindingRows = (kotlin-law findings-of 'val LEGACY_KINDS = mapOf("a" to "b")')
    assert equal (by-rule $allow1 'closed-vocabulary' | length) 0 "a legacy mapOf parse table is allowed by design"

    let allow2: FindingRows = (kotlin-law findings-of 'val kinds = listOf("a", "b")')
    assert equal (by-rule $allow2 'closed-vocabulary' | length) 0 "a lowercase local is not a taxonomy constant"

    let allow3: FindingRows = (kotlin-law findings-of 'val KINDS = entries.associateBy { it.wire }')
    assert equal (by-rule $allow3 'closed-vocabulary' | length) 0 "a derived set with no literals is allowed"

    let allow4: FindingRows = (kotlin-law findings-of 'val DEFAULT_PATHS = listOf("/a", "/b")')
    assert equal (by-rule $allow4 'closed-vocabulary' | length) 0 "a name without a vocabulary run is allowed"
    assert equal (by-rule $allow4 'loose-string' | length) 1 "but the loose law still denies its literals"

    let allow5: FindingRows = (kotlin-law findings-of 'val SINGLE_KINDS = setOf("only")')
    assert equal (by-rule $allow5 'closed-vocabulary' | length) 0 "a single literal sits below the >=2 threshold"

    # ── rung 2: force-unwrap + silent-skip ──
    let b1: FindingRows = (kotlin-law findings-of 'val x = row.file!!')
    assert equal ($b1 | length) 1 "a force-unwrap denies"
    assert equal ($b1 | get 0.rule) 'force-unwrap' "the bang finding names its rule"

    let b2: FindingRows = (kotlin-law findings-of 'list.map { it.id!! }')
    assert equal ($b2 | length) 1 "a bang inside a lambda denies"

    let b3: FindingRows = (kotlin-law findings-of '@Test fun g() = runBlocking { }')
    assert equal ($b3 | length) 1 "an expression-bodied @Test without Unit denies"
    assert equal ($b3 | get 0.rule) 'silent-skip-test' "the skip finding names its rule"

    let b4: FindingRows = (kotlin-law findings-of '@Test fun h() = runTest { }')
    assert equal ($b4 | length) 1 "runTest bodies deny too"

    let a6: FindingRows = (kotlin-law findings-of 'private val s = "Hello!! world"')
    assert equal ($a6 | length) 0 "a bang inside a string literal is never denied"

    let a7: FindingRows = (kotlin-law findings-of '// this!! stays a comment')
    assert equal ($a7 | length) 0 "a bang inside a comment is never denied"

    let a8: FindingRows = (kotlin-law findings-of '@Test fun g(): Unit = runBlocking { }')
    assert equal ($a8 | length) 0 "an explicit `: Unit` body is the fix shape"

    let a9: FindingRows = (kotlin-law findings-of '@Test fun g() = runBlocking<Unit> { }')
    assert equal ($a9 | length) 0 "a pinned runBlocking<Unit> is the fix shape"

    # ── rung 3: var in main sources ──
    let v1: FindingRows = (kotlin-law findings-of 'fun parse(wire: String?): Int { var n = 0; return n }')
    assert equal ($v1 | length) 1 "a local var declares a finding"
    assert equal ($v1 | get 0.rule) 'var-in-main' "the var finding names its rule"

    let v2: FindingRows = (kotlin-law findings-of 'private var count = 0')
    assert equal ($v2 | length) 1 "a private var property denies"

    let v3: FindingRows = (kotlin-law findings-of 'lateinit var client: HttpClient')
    assert equal ($v3 | length) 1 "a lateinit var denies in main"

    let a10: FindingRows = (kotlin-law findings-of 'fun f(vararg xs: String): Int = xs.size')
    assert equal ($a10 | length) 0 "vararg is not a var declaration"

    let a11: FindingRows = (kotlin-law findings-of 'val only = 1')
    assert equal ($a11 | length) 0 "a val binds no finding"

    # ── rung 5: the CE law ──
    let c1: FindingRows = (kotlin-law findings-of "suspend fun go() { runCatching { client.query() }.getOrNull() }")
    assert equal (by-rule $c1 'ce-laundering' | length) 1 "runCatching over a suspend call denies"
    assert equal ($c1 | get 0.rule) 'ce-laundering' "the laundering finding names its rule"

    let c2: FindingRows = (kotlin-law findings-of "runCatching { mutex.withLock { send() } }")
    assert equal (by-rule $c2 'ce-laundering' | length) 1 "runCatching over withLock denies"

    let c3: FindingRows = (kotlin-law findings-of "try { go() } catch (e: Exception) { log.warn(\"x\", e) }")
    assert equal (by-rule $c3 'ce-laundering' | length) 1 "a wide Exception arm with no CE arm denies"

    let c4: FindingRows = (kotlin-law findings-of "try { go() } catch (t: Throwable) { log.warn(\"x\", t) }")
    assert equal (by-rule $c4 'ce-laundering' | length) 1 "a wide Throwable arm denies too"

    let a12: FindingRows = (kotlin-law findings-of "catch (ce: CancellationException) throw ce\ntry { go() } catch (e: Exception) { log.warn(\"x\", e) }")
    assert equal (by-rule $a12 'ce-laundering' | length) 0 "a fragment carrying the CE arm first is the fix shape"

    let a13: FindingRows = (kotlin-law findings-of 'runCatching { Json.parseToJsonElement(raw) }.getOrNull()')
    assert equal ($a13 | length) 0 "a pure parse conversion stays legal"

    let a14: FindingRows = (kotlin-law findings-of 'catch (e: IOException) { return null }')
    assert equal ($a14 | length) 0 "a narrow arm is not a wide catch"

    let a15: FindingRows = (kotlin-law findings-of '// catch (e: Exception) { } in a comment stays prose')
    assert equal ($a15 | length) 0 "a catch in a comment is never denied"

    # ── rung 7: the cast law ──
    let k1: FindingRows = (kotlin-law findings-of 'val obj = u as? JsonObject')
    assert equal (by-rule $k1 'downcast' | length) 1 "a real safe cast denies"

    let k2: FindingRows = (kotlin-law findings-of 'val obj = u as JsonObject')
    assert equal (by-rule $k2 'downcast' | length) 1 "a real cast denies"

    let a16: FindingRows = (kotlin-law findings-of 'import io.ktor.client.request.get as httpGet')
    assert equal (by-rule $a16 'downcast' | length) 0 "an import alias is not a cast"

    let a17: FindingRows = (kotlin-law findings-of '@Test fun `a counter written as text still parses`() { }')
    assert equal (by-rule $a17 'downcast' | length) 0 "the word as inside a backticked test name is a name, not a cast"

    let a18: FindingRows = (kotlin-law findings-of '@Test fun `x`() { val obj = u as JsonObject }')
    assert equal (by-rule $a18 'downcast' | length) 1 "a real cast beside a backticked name still denies"

    # ── rung 8: no loose strings (owner 2026-12-11) ──
    let l1: FindingRows = (kotlin-law findings-of 'require(x > 0) { "loose message" }')
    assert equal ($l1 | length) 1 "a literal at a call site denies"
    assert equal ($l1 | get 0.rule) 'loose-string' "the loose finding names its rule"

    let l2: FindingRows = (kotlin-law findings-of 'private const val EMPTY_HASH = "named"')
    assert equal ($l2 | length) 0 "a named const is the fix shape"

    let l3: FindingRows = (kotlin-law findings-of 'return ""')
    assert equal ($l3 | length) 0 "the empty string is absence, not a value"

    let l4: FindingRows = (kotlin-law findings-of '@Suppress("SwallowedException")')
    assert equal ($l4 | length) 0 "an annotation argument is a home"

    let l5: FindingRows = (kotlin-law findings-of 'val entry = Some(name = "x", kind = "k")')
    assert equal ($l5 | length) 1 "a construction with literals denies"

    let l6: FindingRows = (kotlin-law findings-of 'val spec = LanguageSpec("Kotlin", null)')
    assert equal ($l6 | length) 1 "a factory call with a literal denies"

    let l7: FindingRows = (kotlin-law findings-of 'override fun render(): String = "Turns deleted."')
    assert equal ($l7 | length) 0 "an expression-bodied phrase is its own home"

    let l8: FindingRows = (kotlin-law findings-of 'js("return {ok: true}")')
    assert equal ($l8 | length) 0 "foreign js code is stripped from the scan"

    let l9: FindingRows = (kotlin-law findings-of '"wire" -> handle(wire)')
    assert equal ($l9 | length) 1 "a branch arm carrying a literal denies"

    let l10: FindingRows = (kotlin-law findings-of '    GetDiff(ToolName("get_diff")),')
    assert equal ($l10 | length) 0 "an enum entry wrapping a named value is a home"

    let l11: FindingRows = (kotlin-law findings-of 'private val ISO = Regex("""^(?<year>\d{4})$""")')
    assert equal ($l11 | length) 0 "a raw string is an artifact whose declaration is its name"

    let l12: FindingRows = (kotlin-law findings-of 'fun f() { val message = "a local alias"; require(true) { message } }')
    assert equal ($l12 | length) 1 "a local val hoisted next to its use is still a loose string"

    let l13: FindingRows = (kotlin-law findings-of 'private const val DECLARED_HOME = "a declared home"')
    assert equal ($l13 | length) 0 "a property with a visibility modifier is a home"

    let l14: FindingRows = (kotlin-law findings-of 'private const val SEPARATOR = " · "')
    assert equal (by-rule $l14 'generic-const' | length) 1 "a generic marker const fragments the vocabulary"

    # ── the end-to-end deny: stdin payload -> exit 2 + ledger row ──
    let payload: Payload = {
        session_id: 'kotlin-law-test',
        tool_input: {
            file_path: '/tmp/ScratchVocab.kt',
            content: "val NEW_KINDS = setOf(\"x\", \"y\")\n",
        },
    }
    let log: LogPath = ('/tmp' | path join 'kotlin-law-test.tsv')
    ^rm -f $log
    let res: ShellRun = (do { $payload | to json -r | ^nu --stdin /Users/lattenero/Scripts/scripts/hooks/kotlin-law.nu --log $log } | complete)
    assert equal $res.exit_code 2 "the deny exits 2"
    assert ($res.stderr | str contains 'closed-vocabulary law') "the stderr names the law"
    let rows: LogLines = (open --raw $log | lines)
    assert equal ($rows | length) 1 "exactly one ledger row"
    assert ($rows | first | str contains 'closed-vocabulary') "the row names the rule"

    # ── the exemption: the same var content in a TEST path passes ──
    let testPayload: Payload = {
        session_id: 'kotlin-law-test',
        tool_input: {
            file_path: '/tmp/proj/src/test/kotlin/ScratchVocab.kt',
            content: "var fixtureState = 1\n",
        },
    }
    log-step 'kotlin-law test: the test-exemption case'
    let resTest: ShellRun = (do { $testPayload | to json -r | ^nu --stdin /Users/lattenero/Scripts/scripts/hooks/kotlin-law.nu --log $log } | complete)
    assert equal $resTest.exit_code 0 "a var in a test source is exempt"

    # ── one home per concept: the vocabulary file may declare the marker, a
    #    file that merely needs it may not ──
    let vocabPayload: Payload = {
        session_id: 'kotlin-law-test',
        tool_input: {
            file_path: '/tmp/proj/RowMark.kt',
            content: "private const val SEPARATOR = \" · \"\n",
        },
    }
    log-step 'kotlin-law test: the vocabulary-file case'
    let resVocab: ShellRun = (do { $vocabPayload | to json -r | ^nu --stdin /Users/lattenero/Scripts/scripts/hooks/kotlin-law.nu --log $log } | complete)
    assert equal $resVocab.exit_code 0 "a vocabulary file may own the marker"

    let randomPayload: Payload = {
        session_id: 'kotlin-law-test',
        tool_input: {
            file_path: '/tmp/proj/Helpers.kt',
            content: "private const val SEPARATOR = \" · \"\n",
        },
    }
    log-step 'kotlin-law test: the random-file case'
    let resRandom: ShellRun = (do { $randomPayload | to json -r | ^nu --stdin /Users/lattenero/Scripts/scripts/hooks/kotlin-law.nu --log $log } | complete)
    assert equal $resRandom.exit_code 2 "another file that needs the marker must import the vocabulary"

    # ── the census ──
    let files: FilePaths = (do { ^rg --files --glob '*.kt' /Users/lattenero/Projects/agent-brain /Users/lattenero/Projects/zcode-bot-kotlin } | complete | get stdout | lines)
    let census: CensusRows = ($files
        | each {|f| {file: $f, hits: (kotlin-law findings-of (open --raw $f))} }
        | where {|r| ($r.hits | is-not-empty)})
    let vocabSites: VocabRows = ($census
        | each {|r| {file: ($r.file | path basename), rules: ($r.hits | get rule | uniq)}})
    let vocabOnly: FilePaths = ($vocabSites | where {|r| ($r.rules | any {|x| $x == 'closed-vocabulary'})} | get file | sort)
    assert equal $vocabOnly ['BusEvent.kt' 'BusProducer.kt' 'MetricsInventory.kt'] "the vocabulary census stays at the three known files"

    let mainFiles: CensusRows = ($census | where {|r| ($r.file | str contains '/src/main/')})
    let debt: Debt = {
        bang: ($census | each {|r| ($r.hits | where rule == 'force-unwrap' | length)} | math sum),
        skips: ($census | each {|r| ($r.hits | where rule == 'silent-skip-test' | length)} | math sum),
        vars: ($mainFiles | each {|r| ($r.hits | where rule == 'var-in-main' | length)} | math sum),
        ce: ($mainFiles | each {|r| ($r.hits | where rule == 'ce-laundering' | length)} | math sum),
    }
    print $"kotlin-law census: vocabulary sites 3 of 3 pinned; live debt: ($debt.bang) force-unwraps, ($debt.skips) silent-skip tests, ($debt.vars) var in main sources, ($debt.ce) ce-laundering sites — rerun prints the trend"

    print "kotlin-law test: all laws + end-to-end + census green"
}
