# test-laws script — a fixture tree proves the report: an executable with a
# unit-only test is missing e2e, a pure module with unit coverage is clean,
# and adding the e2e declaration turns `--check` green.
# kind: e2e
use std/assert

type SelfPath = path
type ScriptPath = path
type RootPath = string
type Args = list<string>

const SELF: SelfPath = (path self)
const SCRIPT: ScriptPath = ($SELF | path expand | path dirname | path dirname | path dirname | path join 'scripts' 'test-laws.nu')

type Fired = record<exit_code: int, stdout: string, stderr: string>
# boundary: test-laws --json stdout is untrusted process output; parsed into GapRows immediately.
type GapRow = record<path: string, missing: string, tests: list<string>>
type GapRows = list<GapRow>

def fire [root: RootPath, args: Args]: nothing -> Fired {
    let answer: Fired = (do { ^$nu.current-exe $SCRIPT ...$args $root } | complete)
    {exit_code: $answer.exit_code, stdout: $answer.stdout, stderr: $answer.stderr}
}

def main []: nothing -> nothing {
    let root: RootPath = (mktemp -d)
    mkdir ($root | path join 'scripts') ($root | path join 'tests' 'scripts') ($root | path join 'lib') ($root | path join 'tests' 'lib')

    'def main []: nothing -> nothing { }' | save -f ($root | path join 'scripts' 'app.nu')
    "# kind: unit\nprint 'unit'" | save -f ($root | path join 'tests' 'scripts' 'app.nu')
    'def pure [x: int]: nothing -> int { $x }' | save -f ($root | path join 'lib' 'pure.nu')
    "# kind: unit\nprint 'unit'" | save -f ($root | path join 'tests' 'lib' 'pure.nu')

    let report: Fired = (fire $root ['--json'])
    assert equal $report.exit_code 0 'report mode exits 0'
    let gaps: GapRows = ($report.stdout | from json)
    assert equal ($gaps | length) 1 'only the executable is missing a kind'
    let appGap: GapRow = ($gaps | first)
    assert ($appGap.path | str ends-with '/scripts/app.nu')
    assert equal $appGap.missing 'e2e'
    assert equal ($appGap.tests | length) 1

    "# kind: unit\n# kind: e2e\nprint 'both'" | save -f ($root | path join 'tests' 'scripts' 'app.nu')
    let checked: Fired = (fire $root ['--check'])
    assert equal $checked.exit_code 0 'check goes green once both kinds are declared'

    rm -rf $root
    print 'scripts/test-laws ok — fixture report, missing e2e and green check hold'
}
