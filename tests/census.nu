#!/usr/bin/env nu
# census.nu — THE LAW (owner, 24/11): every operational Nushell script on this
# machine has an associated test. This file is the mechanical half: it walks
# the known roots (lib/census.nu holds the map), applies the exemption
# PATTERNS (generated, archived, vendored, the fp subtree's own gate), and
# fails naming every script that no test claims — via a `# covers: <absolute
# glob>` line or its same-named test in the same root.
#
#   nu ~/Scripts/tests/census.nu
# kind: e2e
use std/assert
use ../lib/census.nu *

type ScriptPaths = list<string>
type TestPaths = list<string>
type CoveredPaths = list<string>
type MissingPaths = list<string>
type ReportText = string

def main []: nothing -> nothing {
    let scripts: ScriptPaths = (scripts-under $ROOTS)
    let tests: TestPaths = (tests-under $ROOTS)
    let covered: CoveredPaths = (covered-set $scripts $tests $ROOTS)
    let missing: MissingPaths = (uncovered $scripts $covered)

    if not ($missing | is-empty) {
        let report: ReportText = ($missing | each {|m| '  ' + $m} | str join (char nl))
        print -e $"CENSUS FAILED — ($missing | length) of ($scripts | length) scripts have no test:\n($report)"
        exit 1
    }

    print $"census ok — ($scripts | length) scripts, ($tests | length) test files, law held"
}
