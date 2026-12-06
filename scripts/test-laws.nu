#!/usr/local/bin/nu
# test-laws.nu — the mandatory unit + e2e test law.
#
# A production .nu file must be claimed by tests that declare their kind:
# `# kind: unit` and/or `# kind: e2e`. A file with `def main` needs BOTH; a pure
# module needs unit. A test can never claim itself. Coverage comes from
# `# covers:` globs or the same-root same-basename convention.
#
# The full battery runs this with a RATCHET: `--ratchet N` exits 1 when the
# gap count exceeds N, so a new production file cannot land without tests.
# Each migration lowers the ceiling; `--check` (zero gaps) flips when it
# reaches zero.
#
#   fleet test-laws                    # summary + first gaps
#   fleet test-laws --json             # every gap
#   fleet test-laws --ratchet 214      # gate: fail only above the ceiling
#   fleet test-laws --check            # gate: fail on any gap
#   fleet test-laws <root>...          # fixture roots instead of the census roots
#
# aliases: strict

use ../lib/census.nu *
use ../lib/test-laws.nu *

export type Text = string
export type Count = int
export type ScriptName = string
export type Decls = list<TestDecl>
export type Paths = list<string>
export type CoverRow = record<test: string, script: string>
export type CoverRows = list<CoverRow>
export type CheckRows = list<CoverageCheck>
export type GapRows = list<CoverageGap>
export type Flags = record<json: bool, check: bool, ratchet: Count>

def test-decls [tests: Paths]: nothing -> Decls {
    $tests | each {|path|
        let source: Text = (try { open --raw $path } catch { '' })
        let flags: KindFlags = (kind-flags $source)
        {path: $path, unit: $flags.unit, e2e: $flags.e2e}
    }
}

def cover-rows [decls: Decls]: nothing -> CoverRows {
    $decls | each {|decl|
        expanded-covers $decl.path | each {|script| {test: $decl.path, script: $script}}
    } | flatten
}

def name-claims [script: ScriptName, decls: Decls, roots: Paths]: nothing -> Paths {
    let root: Text = (root-of $script $roots)
    $decls
    | where {|decl|
        (($decl.path | path basename) == ($script | path basename)) and ($decl.path | str starts-with $root)
    }
    | get path
}

def claimed [script: ScriptName, decls: Decls, covers: CoverRows, roots: Paths]: nothing -> Decls {
    let byCovers: Paths = ($covers | where {|row| $row.script == $script} | get test)
    let byName: Paths = (name-claims $script $decls $roots)
    let paths: Paths = (($byCovers ++ $byName) | uniq | where {|p| $p != $script})
    $decls | where {|decl| $decl.path in $paths}
}

def production-scripts [roots: Paths]: nothing -> Paths {
    scripts-under $roots
    | where {|p| not ($p | str contains '/tests/')}
    | where {|p| ($p | path basename) != 'test.nu'}
}

def check-all [roots: Paths]: nothing -> CheckRows {
    let tests: Paths = (tests-under $roots)
    let decls: Decls = (test-decls $tests)
    let covers: CoverRows = (cover-rows $decls)
    let scripts: Paths = (production-scripts $roots)
    $scripts | each {|script|
        let source: Text = (try { open --raw $script } catch { '' })
        let testsFor: Decls = (claimed $script $decls $covers $roots)
        check-row $script (need-e2e $source) $testsFor
    }
}

def summary [rows: CheckRows, gaps: GapRows]: nothing -> nothing {
    let unit: Count = ($gaps | where {|g| $g.missing | str contains 'unit'} | length)
    let e2e: Count = ($gaps | where {|g| $g.missing | str contains 'e2e'} | length)
    print 'Test coverage law — report only'
    print ''
    print $"production files: ($rows | length) · clean: ($rows | where clean | length) · gaps: ($gaps | length)"
    print $"missing unit: ($unit) · missing e2e: ($e2e)"
    print ''
    for gap in ($gaps | first 40) {
        print $"($gap.missing) · ($gap.path) · tests: ($gap.tests | length)"
    }
    if ($gaps | length) > 40 { print $"... and (($gaps | length) - 40) more" }
}

def main [--json, --check, --ratchet: Count = 0, ...roots: string]: nothing -> nothing {
    let chosen: Paths = (if ($roots | is-empty) { $ROOTS } else { $roots | each {|r| $r | path expand} })
    let rows: CheckRows = (check-all $chosen)
    let gaps: GapRows = (gaps $rows)
    let flags: Flags = {json: $json, check: $check, ratchet: $ratchet}

    if $flags.json {
        print ($gaps | to json)
    } else {
        summary $rows $gaps
    }
    if $flags.ratchet > 0 and (($gaps | length) > $flags.ratchet) {
        print -e $"test coverage law: ($gaps | length) gaps exceed the ratchet ($flags.ratchet) — a production file landed without tests"
        exit 1
    }
    if $flags.check and (not ($gaps | is-empty)) { exit 1 }
}
