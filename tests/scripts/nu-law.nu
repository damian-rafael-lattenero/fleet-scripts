# nu-law unit: the hook's pure verdicts — the strict/loose marker, the typing
# gate (hyphen, sleep, def shape), the alias classification table and its
# precedence, the regex lint with HIGH/MEDIUM ordering, and the English law's
# comment scanner. The whole-file Edit path and the live ledger are covered by
# nu-law-strict and denial-ledger.
#
# aliases: strict
# kind: unit
use std/assert

type SelfPath = path
type TestText = string
type TestFlag = bool
type TestLines = list<TestText>
type FixtureBody = string
type GateRule = string
type Finding = record<line: int, name: TestText, type: TestText, kind: TestText>
type Verdict = record<deny: bool, rule: TestText, message: TestText, warnings: list<TestText>>

const SELF: SelfPath = (path self)

def rule-of [verdict: Verdict]: nothing -> GateRule {
    $verdict.rule
}

def verdict-deny [verdict: Verdict]: nothing -> TestFlag {
    $verdict.deny
}

def verdict-clean [verdict: Verdict]: nothing -> TestFlag {
    ($verdict.deny == false) and ($verdict.warnings | is-empty)
}

def core-suite []: nothing -> nothing {
    source ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'hooks' 'nu-law.nu')

    # ── strict-marker?: the loose opt-out is one standalone line ──────────
    assert equal (strict-marker? '') true 'a file with no marker is strict'
    assert equal (strict-marker? '# aliases: loose') false 'the standalone marker opts out'
    assert equal (strict-marker? '   # aliases: loose   ') false 'surrounding spaces do not weaken the marker'
    assert equal (strict-marker? '# aliases: loose is the opt-out') true 'prose around the marker is not the marker'
    assert equal (strict-marker? "print '# aliases: loose'") true 'a quoted marker is not a line of its own'
    assert equal (strict-marker? '# aliases: strict') true 'the strict marker is strict'

    # ── the habit law: any sleep and any while/loop deny ────────────────
    let short: FixtureBody = ('sl' + 'eep 2sec')
    let long: FixtureBody = ('sl' + 'eep 10sec')
    let dynamic: FixtureBody = ('sl' + 'eep ($gap * 1sec)')
    assert equal (any-sleep $short) 'sleep 2sec' 'a short sleep is still the denial'
    assert equal (any-sleep $long) 'sleep 10sec' 'a long sleep is the denial'
    assert equal (any-sleep $dynamic) 'sleep ($gap * 1sec)' 'a dynamic sleep is caught too'
    assert equal (any-sleep '# a comment about sleep stays legal') '' 'a comment is not a sleep statement'
    let loop: FixtureBody = ('whi' + 'le $true { print 1 }')
    let block: FixtureBody = ('lo' + 'op { print 1 }')
    assert equal (while-loop $loop) 'while $true { print 1 }' 'a while loop denies'
    assert equal (while-loop $block) 'loop { print 1 }' 'a loop block denies'
    assert equal (while-loop '# a comment about a loop') '' 'a comment is not a loop'

    # ── typing-verdict: deny first, then warn on the soft debts ────────
    let hyphen: FixtureBody = 'let my-var = 1'
    assert equal (rule-of (typing-verdict '/tmp/x.nu' $hyphen)) 'hyphenated-variable' 'hyphens are not variable names'
    let sleepy: FixtureBody = ('sl' + 'eep 20sec')
    assert equal (rule-of (typing-verdict '/tmp/x.nu' $sleepy)) 'any-sleep' 'any sleep denies the write'
    let bareDef: FixtureBody = ('de' + 'f g [] { 2 }')
    assert equal (rule-of (typing-verdict '/tmp/x.nu' $bareDef)) 'def-without-signature' 'a def without an IO signature denies'
    let untypedDef: FixtureBody = ('de' + 'f h [a b]: nothing -> nothing { }')
    assert equal (rule-of (typing-verdict '/tmp/x.nu' $untypedDef)) 'untyped-params' 'bare params deny'
    let openDef: FixtureBody = ('def pa' + 'ir [')
    assert equal (verdict-deny (typing-verdict '/tmp/x.nu' $openDef)) false 'an unfinished header is not judged yet'
    let clean: FixtureBody = 'let n: Count = 1'
    assert equal (verdict-clean (typing-verdict '/tmp/x.nu' $clean)) true 'a typed binding with no debt passes'
    let soft: FixtureBody = 'let x = 1'
    let softVerdict: Verdict = (typing-verdict '/tmp/x.nu' $soft)
    assert equal $softVerdict.deny false 'an untyped binding teaches, never denies'
    assert equal ($softVerdict.warnings | length) 1 'one advisory block for one soft debt'
    assert ($softVerdict.warnings.0 | str contains 'untyped bindings') 'the advisory names the debt'

    # ── annotation-finding: the classification table ───────────────────
    assert equal (annotation-finding 7 'x' 'any' true).kind 'weak' 'any is always weak'
    assert equal (annotation-finding 7 'x' ' any ' true).kind 'weak' 'the type is trimmed first'
    assert equal (annotation-finding 7 'x' 'record<a: int>' true).kind 'record' 'an inline record is a record finding'
    assert equal (annotation-finding 7 'x' 'table<a: int>' true).kind 'record' 'an inline table is a record finding'
    assert equal (annotation-finding 7 'x' 'list' true).kind 'weak' 'a bare list is weak'
    assert equal (annotation-finding 7 'x' 'list<string>' true).kind 'scalar' 'a shaped list is a scalar annotation'
    assert equal (annotation-finding 7 'x' 'string' true).kind 'scalar' 'a raw scalar needs an alias'
    assert equal (annotation-finding 7 'x' 'string' false).kind '' 'the loose opt-out allows raw scalars'
    assert equal (annotation-finding 7 'x' 'any' false).kind 'weak' 'any stays weak even when loose'
    assert equal (annotation-finding 7 'x' 'record<a: int>' false).kind 'record' 'records stay named even when loose'
    assert equal (annotation-finding 7 'x' 'nothing' true).kind '' 'nothing is not a scalar'
    assert equal (annotation-finding 7 'x' 'Name' true).kind '' 'an alias is the fix'
    assert equal (annotation-finding 7 'x' '' true).kind '' 'an absent type is not a finding'

    # ── alias-verdict: weak > record > nested > scalar ─────────────────
    let weakFirst: FixtureBody = ([
        'let a: any = 1'
        'let b: record<a: int> = {a: 1}'
    ] | str join (char nl))
    assert equal (rule-of (alias-verdict $weakFirst)) 'weak-type' 'weak beats record in the precedence'
    let recordOnly: FixtureBody = 'let r: record<a: int> = {a: 1}'
    assert equal (rule-of (alias-verdict $recordOnly)) 'record-without-alias' 'an inline record names its shape'
    let nested: FixtureBody = 'type Event = record<data: record<a: int>>'
    assert equal (rule-of (alias-verdict $nested)) 'nested-record' 'a nested record alias denies'
    let scalar: FixtureBody = 'let n: string = "x"'
    assert equal (rule-of (alias-verdict $scalar)) 'scalar-without-alias' 'a raw scalar denies under strict'
    let loose: FixtureBody = ([
        '# aliases: loose'
        'let n: string = "x"'
    ] | str join (char nl))
    assert equal (verdict-clean (alias-verdict $loose)) true 'the loose opt-out allows legacy scalars'
    let boundary: FixtureBody = ([
        '# boundary: untrusted JSON'
        'type JsonShape = any'
    ] | str join (char nl))
    assert equal (verdict-clean (alias-verdict $boundary)) true 'a documented boundary alias may be any'
    let badAlias: FixtureBody = 'type Bad = any'
    assert equal (rule-of (alias-verdict $badAlias)) 'weak-type' 'an alias to any is weak'
    let unshaped: FixtureBody = 'type Rows = list'
    assert equal (rule-of (alias-verdict $unshaped)) 'record-without-alias' 'an unshaped list alias denies'
    let aliased: FixtureBody = ([
        'type Name = string'
        'let n: Name = "x"'
    ] | str join (char nl))
    assert equal (verdict-clean (alias-verdict $aliased)) true 'a named alias is the clean path'

    # ── regex-verdict: HIGH denies, MEDIUM/LOW advise ──────────────────
    let orphan: FixtureBody = (['if $a { 1 }' 'else { 2 }'] | str join (char nl))
    assert equal (rule-of (regex-verdict $orphan)) 'orphaned-branch' 'a line-opening else denies'
    let oneChain: FixtureBody = ('} else ' + 'if $a { 1 }')
    let one: Verdict = (regex-verdict $oneChain)
    assert equal $one.deny false 'one else-if is not a chain'
    assert equal $one.warnings [] 'one else-if is below the chain threshold'
    let twoChains: FixtureBody = ([
        ('} else ' + 'if $a { 1 }')
        ('} else ' + 'if $b { 2 }')
    ] | str join (char nl))
    assert equal (rule-of (regex-verdict $twoChains)) 'dispatch-chain' 'two else-ifs are a dispatch chain'
    let lastOne: FixtureBody = ('$xs | last' + ' 1')
    let lastVerdict: Verdict = (regex-verdict $lastOne)
    assert equal $lastVerdict.deny false 'last-one is advisory'
    assert ($lastVerdict.warnings | any {|w| $w | str contains 'last-one' }) 'last-one is named'
    let downcase: FixtureBody = ('str down' + 'case')
    let downVerdict: Verdict = (regex-verdict $downcase)
    assert equal $downVerdict.deny false 'the deprecated command only advises'
    assert ($downVerdict.warnings | any {|w| $w | str contains 'downcase' }) 'the deprecated command is named'
    let precedence: FixtureBody = ([
        'if $a { 1 }'
        'else { 2 }'
        ('$xs | last' + ' 1')
    ] | str join (char nl))
    assert equal (rule-of (regex-verdict $precedence)) 'orphaned-branch' 'HIGH outranks MEDIUM'
    assert equal (verdict-clean (regex-verdict 'print 1')) true 'clean code produces no warning'

    # ── the English law: comments only, known extensions only ──────────
    let source: FixtureBody = ([
        '# esto es para el parser'
        'let file = 1'
        '// archivo nuevo'
        'print "para el parser"'
    ] | str join (char nl))
    let spanish: TestLines = (spanish-comment-lines $source)
    assert equal ($spanish | length) 2 'comments are read; code and strings are not'
    assert equal $spanish.0 '# esto es para el parser' 'the hash comment is kept in order'
    assert equal $spanish.1 '// archivo nuevo' 'the slash comment is kept in order'
    assert equal (spanish-comment-lines '# the file is for the parser') [] 'English prose is silent'

    let warned: TestLines = (english-warnings '/x/a.nu' '# esto es para el parser')
    assert equal ($warned | length) 1 'a Spanish comment in a source warns'
    assert ($warned.0 | str contains 'English law') 'the advisory names the law'
    assert ($warned.0 | str contains 'a.nu') 'the advisory names the file'
    assert ($warned.0 | str contains 'ALL work output is English') 'the advisory states the maxim'
    assert equal (english-warnings '/x/a.txt' '# esto es para el parser') [] 'an unknown extension is not judged'
    assert equal (english-warnings '/x/a.kt' '# the comment is English') [] 'an English source is silent'
    assert equal ((english-warnings '/x/a.md' '# archivo') | length) 1 'markdown is a judged source'

    # ── the logging law: an import line is never an effectful step ────────
    let ktorImports: FixtureBody = (['import io.ktor.client.HttpClient' 'import io.ktor.http.HttpStatusCode'] | str join (char nl))
    assert equal (unlogged-step '/x/Client.kt' $ktorImports) '' 'an import declares a dependency, not an effect'
    assert equal (verdict-clean (logging-verdict '/x/Client.kt' $ktorImports)) true 'an import-only fragment passes the logging law'
    let callSite: FixtureBody = (['import io.ktor.client.HttpClient' 'val response = client.get("https://example.org")'] | str join (char nl))
    assert equal (rule-of (logging-verdict '/x/Client.kt' $callSite)) 'unlogged-step' 'a real effect beside the import still denies'
    let loggedCall: FixtureBody = (['import io.ktor.client.HttpClient' 'log.info("fetched")' 'val response = client.get("https://example.org")'] | str join (char nl))
    assert equal (unlogged-step '/x/Client.kt' $loggedCall) '' 'a fragment whose effects carry a log call stays clean'
    let pyImport: FixtureBody = 'import subprocess.check_output'
    assert equal (unlogged-step '/x/run.py' $pyImport) '' 'the import exemption holds for every language row'
    assert equal (unlogged-step '/x/a.nu' ('print 1 | sa' + 've-section "x"')) '' 'a custom save-prefixed command is not the builtin save effect'
    let goHttp: FixtureBody = 'resp, err := http.Get(url)'
    assert equal (unlogged-step '/x/main.go' $goHttp) '' 'Go effects are governed by go-law + errors-as-values, not the logging row'
    assert equal (verdict-clean (logging-verdict '/x/main.go' 'os.ReadFile("x")')) true 'a Go os. effect without a log. call stays clean'

    # ── the strict-mismatch diagnosis: the escape failure teaches itself ──
    let backslashed: FixtureBody = 'print "\n")'
    let lineBroken: FixtureBody = "print \"\n\")"
    let escapeLesson: FixtureBody = (mismatch-lesson $backslashed $lineBroken)
    assert ($escapeLesson | str contains 'diverges at character 7 of 10') 'the lesson points at the divergence'
    assert ($escapeLesson | str contains 'backslash + n') 'the lesson names the file side'
    assert ($escapeLesson | str contains 'a line break there') 'the lesson names the edit side'
    assert ($escapeLesson | str contains 'two characters (\\)') 'the lesson states the fix'
    assert ($escapeLesson | str contains 'the only difference') 'the lesson bounds the damage'
    let escapedParen: FixtureBody = 'let n = \(y)'
    let bareParen: FixtureBody = 'let n = (y)'
    let parenLesson: FixtureBody = (mismatch-lesson $escapedParen $bareParen)
    assert ($parenLesson | str contains 'diverges at character 8 of 11') 'the lesson points at the dropped backslash'
    assert ($parenLesson | str contains 'backslash + "("') 'the lesson names the pair'
    assert ($parenLesson | str contains 'the edit has only "(" there') 'the lesson names the edit side'
    let fileText: FixtureBody = 'let n: Name = "x"'
    let typoText: FixtureBody = 'let n: Nam = "x"'
    let typoLesson: FixtureBody = (mismatch-lesson $fileText $typoText)
    assert ($typoLesson | str contains 'diverges at character 10 of 16') 'the lesson points at the typo'
    assert ($typoLesson | str contains 'copy the text from the file exactly') 'the generic divergence says to copy the text'
    let twoSites: FixtureBody = "x foo\ny foo\nz bar"
    let offSite: FixtureBody = 'foo bar'
    let siteLesson: FixtureBody = (mismatch-lesson $twoSites $offSite)
    assert ($siteLesson | str contains 'z bar') 'the slice shows the file around the best site'
    assert equal ($siteLesson | str contains 'y foo') false 'the shared tail skips the earlier site'
    let absentLesson: FixtureBody = (mismatch-lesson 'abc' 'zzz')
    assert ($absentLesson | str contains 'not one character of old_string occurs') 'nothing matching is said plainly'
    let wholeLesson: FixtureBody = (mismatch-lesson 'abc abc' 'abc')
    assert ($wholeLesson | str contains 'the whole old_string occurs') 'the whole text matching is said plainly'

    # ── 0.118: destructuring patterns and the 0.118 verdict/warn tables ──
    let typedPat: FixtureBody = ('type Pt = record<x: int>' + (char nl) + 'let {$x}: Pt = {x: 1}' + (char nl) + 'print $x')
    assert equal (verdict-clean (alias-verdict $typedPat)) true 'a named-alias pattern annotation passes'
    assert equal (verdict-clean (typing-verdict '/tmp/x.nu' $typedPat)) true 'a typed pattern is clean under typing law'
    let rawPatType: FixtureBody = 'let {$x}: record<x: int> = {x: 1}'
    assert equal (rule-of (alias-verdict $rawPatType)) 'record-without-alias' 'an inline record after a pattern is still judged'
    let rawScalarPat: FixtureBody = 'let {$x}: string = "a"'
    assert equal (rule-of (alias-verdict $rawScalarPat)) 'scalar-without-alias' 'a raw scalar after a pattern needs a named alias under strict'
    let loosePat: FixtureBody = 'let {$a, $b} = {a: 1, b: 2}'
    let loosePatV: Verdict = (typing-verdict '/tmp/x.nu' $loosePat)
    assert equal $loosePatV.deny false 'an untyped pattern warns, never denies'
    assert ($loosePatV.warnings.0 | str contains '{$a, $b}') 'the advisory names the untyped pattern'

    let downRange: FixtureBody = ('7' + '..2')
    assert equal (descending-ranges ('for x in ' + $downRange + ' { print $x }')) [$downRange] 'a literal countdown in for is found'
    assert equal (descending-ranges ('# 7' + '..2 comment')) [] 'comment ranges are ignored'
    assert equal (descending-ranges '[a b c d] | slice 3..1') [] 'slice ranges with descending bounds are legal'
    assert equal (descending-ranges '1..5 | each {|i| print $i }') [] 'ascending ranges are clean'

    assert equal (rule-of (verdict-0118 ('$env.config.hooks.env_' + 'change.pwd = [{|| null}]'))) 'env-change-pwd-case' 'lowercase env_change pwd key denies'
    assert equal (rule-of (verdict-0118 '$env.config.hooks.env_change.PWD = [{|| null}]')) '' 'uppercase PWD in env_change passes'
    assert equal (rule-of (verdict-0118 ('for x in ' + $downRange + ' { print $x }'))) 'descending-range-countdown' 'descending literal range denies'
    assert equal (rule-of (verdict-0118 ('$env.PROMPT_' + 'COMMAND'))) 'prompt-var-unseeded' 'reading an unseeded prompt variable denies'
    assert equal (rule-of (verdict-0118 '$env.PROMPT_COMMAND = "ok"')) '' 'assigning a prompt variable is legal'
    assert equal (rule-of (verdict-0118 '$env.PROMPT_COMMAND?')) '' 'optional prompt variable read is legal'

    # 0.118 hard lockdown (owner 2026-12-29): every 0.118 trap denies, never warns.
    assert equal (rule-of (verdict-0118 'print 1')) '' 'plain code gets no 0.118 denial'
    assert equal (rule-of (verdict-0118 ('into ' + 'sqlite db.db'))) 'sqlite-key-cve' 'into-sqlite writer is hard-blocked while the CVE is open'
    assert equal (rule-of (verdict-0118 ('stor ' + 'update t'))) 'sqlite-key-cve' 'stor-update writer is hard-blocked while the CVE is open'
    assert equal (rule-of (verdict-0118 ('--no' + '-infer flag'))) 'csv-no-infer-flag' 'deprecated no-infer flag denies'
    assert equal (rule-of (verdict-0118 ('from ' + 'csv'))) 'csv-string-fields' 'bare csv parse without type intent denies'
    assert equal (rule-of (verdict-0118 ('from ' + 'csv' + (char nl) + 'from ' + 'csv --infer'))) 'csv-string-fields' 'one --infer line never exempts another bare csv line'
    assert equal (rule-of (verdict-0118 ('from ' + 'csv --infer | get 0.a'))) '' 'explicit --infer on the csv read line is clean'
    assert equal (rule-of (verdict-0118 ('from ' + 'csv | into ' + 'int qty'))) '' 'explicit numeric conversion on the csv read line is clean'
    assert equal (rule-of (verdict-0118 ('$env.' + 'pwd'))) 'env-name-case' 'lowercase env pwd spelling denies'
    assert equal (rule-of (verdict-0118 ('$env.' + 'Config'))) 'env-name-case' 'capitalized env Config spelling denies'
    assert equal (rule-of (verdict-0118 '$env.PWD')) '' 'uppercase env PWD is clean'
    assert equal (rule-of (verdict-0118 '$env.config')) '' 'lowercase env.config is clean'
    assert equal (rule-of (verdict-0118 ('date now | format ' + 'date "%Z"'))) 'date-format-zone-abbr' 'zone abbreviation directive denies'
    assert equal (rule-of (verdict-0118 'date now | format date "%:z"')) '' 'numeric offset directive %:z is clean'
    assert equal (rule-of (verdict-0118 'date now | format date "%:Q"')) '' 'IANA zone directive %:Q is clean'
    assert equal (rule-of (verdict-0118 ('1744992000 | into ' + 'datetime'))) 'into-datetime-ns-default' 'integer literal into datetime without unit denies'
    assert equal (rule-of (verdict-0118 ('1000 * 1000 | into ' + 'datetime'))) 'into-datetime-ns-default' 'literal arithmetic into datetime without unit denies'
    assert equal (rule-of (verdict-0118 '1744992000 | into datetime --unit sec')) '' 'integer into datetime with explicit --unit sec is clean'
    assert equal (rule-of (verdict-0118 '$tMs * 1_000_000 | into datetime')) '' 'variable arithmetic into datetime is not guessed as a literal'
    assert equal (rule-of (verdict-0118 '$ts | into datetime')) '' 'variable string timestamp into datetime stays legal'
    assert equal (rule-of (verdict-0118 ('nu-check ' + 'examples mod.nu'))) 'nucheck-examples-exec' 'bare-word examples arg to nu-check denies'
    assert equal (rule-of (verdict-0118 ('nu-check ' + 'examples/sub.nu'))) '' 'nu-check on an examples subpath with slash is clean'
    assert equal (rule-of (verdict-0118 'nu-check ./examples')) '' 'nu-check with explicit ./examples path is clean'
    assert equal (rule-of (verdict-0118 ('2 in 1' + '..6..2'))) 'range-step-interval' 'stepped range in membership in denies'
    assert equal (rule-of (verdict-0118 '2.5 in 1..3')) '' 'plain interval membership is clean'
    assert equal (rule-of (verdict-0118 ('cell-path' + '-types=false'))) 'cell-path-types-disabled' 'disabling cell-path-types denies'
    assert equal (rule-of (verdict-0118 ('let {$port = ' + '$x} = {port: 1}'))) 'pattern-default-non-const' 'variable default inside pattern denies pre-write'
    assert equal (rule-of (verdict-0118 ('const Port = 80' + (char nl) + 'let {$port = 80} = {port: 1}; print $port'))) '' 'literal constant default in pattern is clean'
    assert equal (rule-of (verdict-0118 ('de' + 'f f [{$a}: Pt]: nothing -> nothing { $a }'))) 'def-param-pattern' 'pattern in def params denies pre-write'
    assert equal (rule-of (verdict-0118 ('de' + 'f f [p: Pt]: nothing -> Pt { let {$x}: Pt = $p; $p }'))) '' 'destructuring a named param in the def body is clean'
}

core-suite
print 'nu-law core ok — marker, typing, alias table, regex precedence and English law hold'
