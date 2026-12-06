#!/usr/bin/env nu
# test.nu — THE hub gate, and the fleet's ONE verification command:
#   nu-check every hub script, lib core, hook and nushell-fp module,
#   run every hub test (tests/**) and the fp suite, then every repo's tests
#   found on the machine (lib/census.nu holds the root map), and finally the
#   census itself — the law that every script has a test.
# Offenders are named; any failure makes the gate exit non-zero.
#
#   nu ~/Scripts/test.nu          the whole machine contract
#   nu ~/Scripts/test.nu --ci     hub + fp only (no machine paths, no symlinks,
#                                 no config.nu — what a CI runner can prove)
#
# aliases: strict
use lib/census.nu *
use lib/run-nu.nu ide-errors

export type SelfPath = path
export type RootPath = path
export type RelativePath = string
export type Text = string
export type Count = int
export type ScriptPaths = list<string>
export type TextLines = list<string>
export type ShellRun = record<exit_code: int, stdout: string, stderr: string>

# boundary: the coverage command answers JSON gaps; only the row count is read.
export type CoverageAnswer = any

const SELF: SelfPath = (path self)
const COVERAGE_RATCHET: Count = 214

def local-path [root: RootPath, relative: RelativePath]: nothing -> RootPath {
    ($root | path join $relative)
}

# pure
def failure-text [text: Text]: nothing -> Text {
    if ($text | str trim | is-empty) { return 'coverage ratchet failed' }
    ($text | str trim)
}

def run-all [tests: ScriptPaths]: nothing -> ScriptPaths {
    $tests | each {|script|
        let run: ShellRun = (nu $script | complete)
        if $run.exit_code == 0 {
            print ($run.stdout | str trim)
            null
        } else {
            print ($run.stderr | str trim)
            $script
        }
    } | where {|s| $s != null}
}

# The unit+e2e coverage law gate: the battery runs it with a ratchet — a new
# production file cannot land without tests, and each migration lowers the
# ceiling until --check (zero gaps) can flip.
def coverage-report [root: RootPath]: nothing -> nothing {
    let script: RootPath = (local-path $root 'scripts/test-laws.nu')
    let run: ShellRun = (do { ^$nu.current-exe $script --json --ratchet ($COVERAGE_RATCHET | into string) } | complete)
    if $run.exit_code != 0 {
        error make {msg: (failure-text $run.stderr)}
    }
    let gaps: CoverageAnswer = (try { $run.stdout | from json } catch { [] })
    let desc: Text = ($gaps | describe)
    let rows: Text = (if (($desc | str starts-with 'list') or ($desc | str starts-with 'table')) { ($gaps | get -o path | default [] | length | into string) } else { '?' })
    print $"test coverage law: ($rows) production gap\(s\) — ratchet ($COVERAGE_RATCHET); each migration lowers it"
}

def main [--ci]: nothing -> nothing {
    let root: RootPath = (($SELF | path expand) | path dirname)
    let fp: RootPath = (local-path $root 'nushell-fp')

    let scripts: ScriptPaths = (glob (local-path $root 'scripts/**/*.nu') | sort)
    let modules: ScriptPaths = ((glob (local-path $root 'lib/**/*.nu')) ++ (glob (local-path $fp 'mods/*.nu')) | sort)
    let aux: ScriptPaths = ((glob (local-path $fp 'scripts/*.nu')) | sort)
    let hub_tests: ScriptPaths = (glob (local-path $root 'tests/**/*.nu') | sort)
    let fp_tests: ScriptPaths = (glob (local-path $fp 'tests/*.nu') | sort)

    let bad: ScriptPaths = (($scripts | append $modules | append $aux) | where {|m| not (nu-check $m)})
    if not ($bad | is-empty) {
        # the offenders' own diagnostics, located (28/11: ide-check lists ALL
        # parse errors, not just the first the caret would show)
        let details: TextLines = ($bad | each {|m|
            $"($m): ((ide-errors $m | str join ' | '))"
        })
        error make {msg: ("nu-check failed:\n" + ($details | str join "\n"))}
    }

    let runnable: ScriptPaths = (if $ci {
        $hub_tests | where {|t| not ($t | str contains '/tests/scripts/')}
    } else {
        $hub_tests
    })
    let own_tests: ScriptPaths = ($runnable | append $fp_tests)

    let failures: ScriptPaths = (run-all $own_tests)
    if not ($failures | is-empty) {
        error make {msg: ("failing test scripts: " + ($failures | str join ", "))}
    }

    # The machine leg: every repo's tests, run from here. Skipped on --ci (the
    # paths are this Mac's) and always AFTER the hub's own, so a broken hub
    # fails before 213 scripts are walked.
    let machine_tests: ScriptPaths = (if $ci { [] } else {
        tests-under $ROOTS | where {|t| not ($t | str starts-with $root)}
    })
    let machine_failures: ScriptPaths = (run-all $machine_tests)
    if not ($machine_failures | is-empty) {
        error make {msg: ("failing repo test scripts: " + ($machine_failures | str join ", "))}
    }

    if not $ci { coverage-report $root }

    print $"ALL GREEN — ($own_tests | length) hub+fp tests, ($machine_tests | length) repo tests, ($modules | length) modules, ($scripts | length) scripts"
}
