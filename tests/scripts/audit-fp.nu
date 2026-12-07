# audit-fp.nu end to end over a planted Kotlin tree: the REAL script walks its
# four suspect categories under the house scope, anchors the rg glob under an
# absolute root, and prints the banner, one counts line per category and the
# markdown table with the hit. The inventory never gates: exit is 0 even with
# hits, and every path is reported relative to the repo.
# aliases: strict
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type FixtureRoot = path
type ScopeText = string
type LineText = string
type Lines = list<LineText>
type Label = string
type Run = record<exit_code: int, stdout: string, stderr: string>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'audit-fp.nu')

def fire [repo: FixtureRoot, scope: ScopeText]: nothing -> Run {
    do { ^$nu.current-exe $SCRIPT $repo $scope } | complete
}

let root: FixtureRoot = (mktemp -d -t 'audit-fp.XXXXXX')
mkdir ($root | path join 'modules' 'core' 'src' 'main')
"synchronized (lock) {\n    count += 1\n}\n" | save --force ($root | path join 'modules' 'core' 'src' 'main' 'A.kt')
"val clean = 1\n" | save --force ($root | path join 'modules' 'core' 'src' 'main' 'B.kt')

let run: Run = (fire $root 'modules/*/src/main/**')
assert equal ($run.stderr | str trim) '' $"the script must answer, never error: ($run.stderr)"
assert equal $run.exit_code 0 'the inventory never gates, even with a hit'
let lines: Lines = ($run.stdout | lines)
let banner: Label = ($root | path basename)
assert equal ($lines | first) $"# Concurrency/FP audit — U0 mechanical inventory for ($banner)"
assert (($lines | any {|l| $l == 'Scope: modules/*/src/main/** (tests excluded).'})) 'the scope line names the argument'
assert (($lines | any {|l| $l == '- **forbidden**: 0'})) 'forbidden count line'
assert (($lines | any {|l| $l == '- **handrolled**: 1'})) 'handrolled count line'
assert (($lines | any {|l| $l == '- **impure**: 0'})) 'impure count line'
assert (($lines | any {|l| $l == '- **errors**: 0'})) 'errors count line'
assert (($lines | any {|l| $l == '## handrolled'})) 'the hit category section'
assert (($lines | any {|l| $l | str contains '| `modules/core/src/main/A.kt` | 1 |'})) 'the hit row carries the repo-relative path and line'
assert (($lines | any {|l| $l == '(none)'})) 'a clean category prints (none)'
assert (not ($run.stdout | str contains 'B.kt')) 'the clean file is never a row'
rm -r -f $root
print 'scripts/audit-fp ok — banner, four counts, the hit row, exit 0 without gating'
