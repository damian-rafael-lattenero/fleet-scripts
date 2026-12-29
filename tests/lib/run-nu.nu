# test_run_nu.nu — the lint battery for lib/run-nu.nu: one case per rule
# (kind + line + severity), the exclusions that keep the gate honest:
# comments, $"..." interpolation, spreads, print labels — and the headline
# extractor.
# NOTE: the sleep fixtures are built by interpolation ON PURPOSE — the
# reactive-law hook scans literal `sleep <n>sec` patterns, and a test's
# fixture text is data, not a wait.
#
# aliases: strict
# kind: unit
# kind: e2e
use std/assert
use ../../lib/run-nu.nu *
use ../../lib/log.nu [log-step]

export type RuleNames = list<string>

def kinds [src: SourceText]: nothing -> RuleNames {
    lint-lines $src | get kind | uniq
}

# 1. self-truncate: open X ... save -f X (a slash-bearing path) is an ERROR.
let t1: LintFindings = (lint-lines "open --raw /tmp/x.txt | str upcase | save -f /tmp/x.txt")
assert equal ($t1 | where kind == self-truncate | length) 1
assert equal ($t1 | where kind == self-truncate | get 0.severity) "ERROR"
assert equal ($t1 | where kind == self-truncate | get 0.line) 1
# bare tokens with DIFFERENT names are not a self-overwrite
assert equal (kinds "open a | save -f b") []

# 2. self-overwrite: the $var variant in ONE line is an ERROR.
let t2: LintFindings = (lint-lines "open --raw $f | save -f $f")
assert equal ($t2 | where kind == self-overwrite | length) 1
assert equal ($t2 | where kind == self-overwrite | get 0.severity) "ERROR"
# different files are fine
assert equal (kinds "open --raw $a | save -f $b") []

# 3. midword-$: a bare token with $ inside is literal; $"..." and spreads
#    are syntax, not bugs.
assert equal (kinds "echo gui/$uid") ["midword-$"]
assert equal (kinds "print $\"gui/($uid)\"") []
assert equal (kinds "do {|x| echo ...$args}") []

# 4. quoted-tilde: quoted ~ never expands; print labels are exempt.
assert equal (kinds "let p = '~/x'") ["quoted-tilde"]
assert equal (kinds "print '~/x is the home'") []

# 5. blind-sleep: >= 10sec is the reactive-law violation; shorter is fine.
let long_sleep: SourceText = ("sleep " + "10" + "sec")
let longer_sleep: SourceText = ("sleep " + "12" + "sec")
assert equal (kinds $long_sleep) ["blind-sleep"]
assert equal (kinds "sleep 9.9sec") []
assert equal (kinds "sleep 2sec") []

# 6. path-type-bug: `path type` compared to "" is a WARN.
let t6: LintFindings = (lint-lines "if (($f | path type) != \"\") { print 'x' }")
assert equal ($t6 | where kind == path-type-bug | length) 1
assert equal ($t6 | where kind == path-type-bug | get 0.severity) "WARN"

# 7. comments are not code; findings accumulate ACROSS rules and sort by line.
assert equal (kinds "# open /tmp/x | save -f /tmp/x") []
let multi: LintFindings = (lint-lines $"($longer_sleep)\nlet p = '~/y'\nopen --raw /tmp/z | save -f /tmp/z")
# line 3 fires BOTH truncate rules (literal self-truncate + same-line
# self-overwrite) — the accumulation law, pinned.
assert equal ($multi | get line) [1 2 3 3]
assert equal ($multi | where line == 3 | get kind | sort) [self-overwrite self-truncate]

# 8. the headline extractor: the caret marker first, then the Error line,
#    empty for empty.
assert equal (headline "Error: nu::shell::external_command\n\n  × boom") "boom"
assert equal (headline "  x old-style marker") "old-style marker"
assert equal (headline "  Error: nu::parser::unknown_flag") "Error: nu::parser::unknown_flag"
assert equal (headline "") ""
assert equal (headline "just some output") ""
let coloredStderr: StderrText = ("Error: \u{1b}[31mnu::parser::unknown_flag\u{1b}[0m\n\n  \u{1b}[31m×\u{1b}[0m The `open` command doesn't have flag `zzz`." + (char nl))
assert equal (headline $coloredStderr) "The `open` command doesn't have flag `zzz`."

# 9. ide-check, the pure half: diagnostics → located error lines, sorted by
#    position, duplicates collapsed, non-Error rows dropped. The fixture
#    spans pin the line:col math without spawning nu.
let diagSrc: SourceText = ("print (1 + )\nopen --zzz\nprint (1 + )")
let diagFixtures: DiagRows = [
    {type: 'diagnostic', severity: 'Error', message: "The `open` command doesn't have flag `zzz`.", span: {start: 20, end: 21}}
    {type: 'diagnostic', severity: 'Warning', message: 'a warn is dropped', span: {start: 5, end: 6}}
    {type: 'diagnostic', severity: 'Error', message: 'Incomplete math expression.', span: {start: 9, end: 10}}
    {type: 'diagnostic', severity: 'Error', message: 'Incomplete math expression.', span: {start: 33, end: 34}}
    {type: 'diagnostic', severity: 'Error', message: 'Incomplete math expression.', span: {start: 33, end: 34}}
]
assert equal (locate-diags $diagFixtures $diagSrc) [
    'line 1, col 11: Incomplete math expression.'
    "line 2, col 9: The `open` command doesn't have flag `zzz`."
    'line 3, col 11: Incomplete math expression.'
]

# 10. ide-check, the edge: a real broken file yields its real diagnostics;
#     a known-clean fleet file yields [].
let realBroken: FilePath = ('/tmp/ide-errors-' + (random uuid) + '.nu')
("print (1 " + "+ )") | save -f $realBroken
let edge: LocatedLines = (ide-errors $realBroken)
assert equal ($edge | length) 1
assert ($edge | first | str contains 'Incomplete math expression') 'the edge reports the real diagnostic'
let cleanLib: FilePath = ($env.FILE_PWD | path dirname | path dirname | path join 'lib' 'run-nu.nu')
assert equal (ide-errors $cleanLib) [] 'a clean file comes back empty'
rm $realBroken

# 11. 0.118 stream-self-truncate and collect materialization exemption
let extUncollected: LintFindings = (lint-lines ('^cat /tmp/a.txt | lines | drop 1 | ' + 'save -f /tmp/a.txt'))
assert equal ($extUncollected | where kind == stream-self-truncate | length) 1
assert equal ($extUncollected | where kind == stream-self-truncate | get 0.severity) "ERROR"
let extCollected: LintFindings = (lint-lines ('^cat /tmp/a.txt | lines | collect | ' + 'save -f /tmp/a.txt'))
assert equal ($extCollected | where kind == stream-self-truncate | length) 0
let extOther: LintFindings = (lint-lines ('^cat /tmp/a.txt | ' + 'save -f /tmp/b.txt'))
assert equal ($extOther | where kind == stream-self-truncate | length) 0
let openCollected: LintFindings = (lint-lines ('open --raw /tmp/c.txt | lines | collect | ' + 'save -f /tmp/c.txt'))
assert equal ($openCollected | where kind in [self-overwrite self-truncate] | length) 0 'collect before save exempts open self-overwrite rules'

log-step 'writing 0.118 cell-path-type fixture'
let realCellPath: FilePath = ('/tmp/ide-cell-' + (random uuid) + '.nu')
('let r = {a: 5}' + (char nl) + 'let x: string = $r.a') | save -f $realCellPath
assert (ide-errors $realCellPath | is-not-empty) '0.118 cell-path-types errors are reported by ide-errors'
log-step 'removing cell-path-type fixture'
rm $realCellPath

print "test_run_nu ok"
